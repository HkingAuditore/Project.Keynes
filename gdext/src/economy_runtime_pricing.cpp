#include "economy_cost_probe.h"
#include "economy_runtime.h"
#include "economy_hash.h"
#include "runtime_switch_registry.h"
#include "economy_graph_kernels.h"
#include "economy_graph_live_ops.h"
#include "economy_graph_stage_dispatch.h"
#include "runtime_economy_pod.h"
#include "economy_runtime_variant_helpers.h"
#include "parallel_dispatcher.h"
#include "pk_log.h"

#include <algorithm>
#include <array>
#include <cassert>
#include <chrono>
#include <charconv>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <iterator>
#include <limits>
#include <map>
#include <numeric>
#include <tuple>
#include <type_traits>
#include <unordered_map>
#include <unordered_set>

#if defined(_MSC_VER) && defined(_M_X64)
#include <intrin.h>
#endif

#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/variant/variant.hpp>

namespace pk {
using namespace godot;
using namespace variant_helpers;

namespace {
bool derived_price_conduction_enabled() {
    static const bool value = [] {
        const char *flag = pk::runtime_switch_value(pk::RuntimeSwitch::PK_ECONOMY_DERIVED_PRICE_CONDUCTION);
        return !(flag && std::strcmp(flag, "0") == 0);
    }();
    return value;
}

constexpr int64_t price_adjustment_reference(
        int64_t current_price, int64_t adjustment_anchor_price,
        int64_t period_change_q16) {
    return period_change_q16 < 0
        ? std::max<int64_t>(NativeEconomyRuntime::PRICE_NUMERIC_GUARD_MIN,
                            current_price)
        : adjustment_anchor_price;
}

static_assert(price_adjustment_reference(100, 1000, -1) == 100);
static_assert(price_adjustment_reference(100, 1000, 1) == 1000);

} // namespace

int32_t NativeEconomyRuntime::monetary_face_value(int32_t good) const {
    if (good < 0 || good >= static_cast<int32_t>(_good_monetary_issue_values.size())) {
        return 0;
    }
    const int64_t issue_value = _good_monetary_issue_values[static_cast<size_t>(good)];
    if (issue_value <= 0) return 0;
    return static_cast<int32_t>(std::clamp<int64_t>(
        issue_value, PRICE_NUMERIC_GUARD_MIN, PRICE_NUMERIC_GUARD_MAX));
}

NativeEconomyRuntime::PricePressure NativeEconomyRuntime::price_pressure(
        int32_t market, int32_t good, int64_t household_demand, int64_t stock,
        int64_t shortage_q16, int32_t signal_index, int64_t &sat) const {
    const auto basis = price_basis(market, good, household_demand, stock, shortage_q16, signal_index, sat);
    const int64_t inventory = !basis.fixed && _good_storage_modes[good] == 0
        ? inventory_pressure(basis.pressure.inventory_target, stock, sat) : 0;
    return finish_pressure(basis, good, inventory, sat);
}

NativeEconomyRuntime::PriceBasis NativeEconomyRuntime::price_basis(
        int32_t market, int32_t good, int64_t household_demand, int64_t stock,
        int64_t shortage_q16, int32_t signal_index, int64_t &sat) const {
    PricePressure out;
    out.household_demand = std::max<int64_t>(0, household_demand);
    const bool frozen_signals =
        _epoch_business_demand_ema.size() == _market_signals.business_demand_ema.size() &&
        _epoch_offered_supply_ema.size() == _market_signals.offered_supply_ema.size();
    const bool frozen_cost_anchor =
        _epoch_cost_anchor_price.size() == _market_signals.cost_anchor_price.size();
    int64_t shadow_derived_quantity = 0;
    int64_t anchor_weighted_sum = 0;
    int64_t anchor_weight_total = 0;
    int64_t derived_anchor_max = 0;
    bool any_signal = false;
    auto accumulate_signal = [&](int32_t sig) {
        if (sig < 0) return;
        any_signal = true;
        const int64_t sig_business = frozen_signals
            ? _epoch_business_demand_ema[sig]
            : _market_signals.business_demand_ema[sig];
        const int64_t sig_supply = frozen_signals
            ? _epoch_offered_supply_ema[sig]
            : _market_signals.offered_supply_ema[sig];
        out.business_demand = saturating_add(
            out.business_demand, std::max<int64_t>(0, sig_business), sat);
        out.supply = saturating_add(
            out.supply, std::max<int64_t>(0, sig_supply), sat);
        if (sig < static_cast<int32_t>(_epoch_derived_business_demand.size())) {
            shadow_derived_quantity = saturating_add(
                shadow_derived_quantity,
                std::max<int64_t>(0, _epoch_derived_business_demand[sig]), sat);
        }
        if (sig < static_cast<int32_t>(_epoch_substitute_business_demand.size())) {
            shadow_derived_quantity = saturating_add(
                shadow_derived_quantity,
                std::max<int64_t>(0, _epoch_substitute_business_demand[sig]), sat);
        }
        const int64_t sig_anchor = frozen_cost_anchor
            ? _epoch_cost_anchor_price[sig]
            : _market_signals.cost_anchor_price[sig];
        if (sig_anchor > 0) {
            const int64_t w = std::max<int64_t>(1, sig_supply / GOODS_SCALE);
            anchor_weighted_sum = saturating_add(
                anchor_weighted_sum, saturating_mul(sig_anchor, w, sat), sat);
            anchor_weight_total = saturating_add(anchor_weight_total, w, sat);
        }
        if (sig < static_cast<int32_t>(_epoch_derived_anchor_price.size()) &&
            _epoch_derived_anchor_price[sig] > derived_anchor_max) {
            derived_anchor_max = _epoch_derived_anchor_price[sig];
        }
    };
    int64_t trade_export_demand = 0;
    int64_t trade_import_supply = 0;
    const bool has_trade_flows = !_trade_flows.cells.empty();
    auto accumulate_trade_flow = [&](int32_t cell) {
        if (!has_trade_flows || cell < 0) return;
        size_t lo = 0;
        size_t hi = _trade_flows.cells.size();
        while (lo < hi) {
            const size_t mid = lo + (hi - lo) / 2;
            if (_trade_flows.cells[mid] < cell ||
                (_trade_flows.cells[mid] == cell && _trade_flows.goods[mid] < good))
                lo = mid + 1;
            else
                hi = mid;
        }
        if (lo < _trade_flows.cells.size() &&
            _trade_flows.cells[lo] == cell &&
            _trade_flows.goods[lo] == good) {
            trade_export_demand = saturating_add(
                trade_export_demand,
                std::max<int64_t>(0, _trade_flows.export_ema[lo]), sat);
            trade_import_supply = saturating_add(
                trade_import_supply,
                std::max<int64_t>(0, _trade_flows.import_ema[lo]), sat);
        }
    };
    const bool has_market_cells =
        market >= 0 &&
        market < market_store().market_count.get() &&
        _market_cell_offsets.size() ==
            static_cast<size_t>(market_store().market_count.get()) + 1U;
    if (has_market_cells) {
        const int32_t c_begin = _market_cell_offsets[static_cast<size_t>(market)];
        const int32_t c_end = _market_cell_offsets[static_cast<size_t>(market) + 1U];
        for (int32_t k = c_begin; k < c_end; ++k) {
            const int32_t cell = _market_cells[static_cast<size_t>(k)];
            accumulate_signal(market_signal_index(cell, good));
            accumulate_trade_flow(cell);
        }
    } else if (has_trade_flows) {
        accumulate_trade_flow(market_anchor_cell(market));
    }
    if (!any_signal && signal_index >= 0) {
        accumulate_signal(signal_index);
    }
    // A mine supplying another market must also be able to quote the mint floor.
    const int32_t face = monetary_face_value(good);
    if (face > 0) {
        // Bullion uses the dedicated mint-export target rather than ordinary
        // goods trade flows.
        trade_export_demand = 0;
        trade_import_supply = 0;
        if (market >= 0 && market < static_cast<int32_t>(
                _epoch_bullion_export_target.size()) && _epoch_bullion_export_target[market] > 0) {
            const int64_t exports = std::max<int64_t>(1, _epoch_bullion_export_target[market] /
                std::max(1, _epoch_days.get()));
            out.business_demand = std::max(out.business_demand, exports);
        }
    }
    // Frozen government procurement also participates in price formation.
    const int64_t signal_business_demand = out.business_demand;
    const int64_t procurement_demand =
        epoch_procurement_demand_daily_for_market(market, good);
    out.business_demand = saturating_add(
        signal_business_demand, procurement_demand, sat);
    // Shadow derived demand is consumed by price formation and investment
    // ranking only. Keep it out of real business demand so it cannot change
    // stock targets, procurement, sales, or owner vacancy.
    int64_t shadow_derived_pressure_q16 = 0;
    // Open-market supply/demand balance: include cross-market export EMA in
    // effective demand and import EMA in effective supply so export hubs are
    // not misclassified as locally oversupplied and import markets see steady
    // external inflows. Keep local_supply separate for cost-anchor confidence.
    const int64_t local_supply = out.supply;
    const int64_t effective_supply = saturating_add(
        local_supply, trade_import_supply, sat);
    out.supply = effective_supply;
    // market_store().demand_ema (passed as household_demand) already folds in
    // desired business demand, but not government procurement or exports. Use
    // max on the business signal to avoid double-counting while adding
    // procurement and cross-market export demand.
    const int64_t local_demand = saturating_add(
        std::max<int64_t>(out.household_demand, signal_business_demand),
        procurement_demand, sat);
    const int64_t demand = saturating_add(
        local_demand, trade_export_demand, sat);
    // A mine alone does not create a retail market for bullion.
    if (face > 0 && demand == 0 && shortage_q16 == 0) {
        out.adjustment_anchor_price = face;
        return {out, true};
    }
    if (shadow_derived_quantity > 0) {
        const int64_t derived = shadow_derived_quantity;
        const int64_t real_flow = saturating_add(demand, effective_supply, sat);
        // Demand conduction only: normalize derived against local flow and
        // apply the configured weight. No stock-gated pressure floor and no
        // later change_q16 clamp — inventory/excess still clear a glut.
        // Relative-gap normalization keeps a small BOM requirement visible on
        // an otherwise empty lane while a real local glut still dilutes it.
        const int64_t derived_scale = derived_price_conduction_enabled()
            ? std::max<int64_t>(1, saturating_add(derived, real_flow, sat))
            : std::max<int64_t>(GOODS_SCALE, real_flow);
        shadow_derived_pressure_q16 = mul_div_sat(
            std::min<int64_t>(derived, derived_scale),
            Q16_ONE, derived_scale, sat);
        shadow_derived_pressure_q16 = mul_div_sat(
            shadow_derived_pressure_q16,
            std::clamp<int64_t>(_derived_business_demand_weight_q16, 0, Q16_ONE),
            Q16_ONE, sat);
    }
    out.derived_q16 = shadow_derived_pressure_q16;
    const int64_t clamped_shortage_q16 = std::clamp<int64_t>(shortage_q16, 0, Q16_ONE);
    bool suppress_low_stock_premium = false;
    int64_t shelf_daily_supply = 0;
    if (_good_storage_modes[good] == 0) {
        // Align pricing inventory horizon with the good's configured target
        // inventory days rather than clamping to _epoch_days, so equilibrium
        // pricing is cadence-independent and normal merchant buffers are not
        // misclassified as maximum glut.
        const int64_t price_inventory_days_q16 = std::max<int64_t>(
            0, static_cast<int64_t>(_good_target_inventory_days_q16[good]));
        // When a lane has no active local supply yet, a small remnant stock
        // below a downstream factory's build/input threshold would otherwise
        // lock inventory_q16 negative and overpower derived demand forever.
        // Include shadow derived demand in the pricing inventory target only
        // while supply == 0; real merchant stock targets stay untouched.
        const int64_t price_inventory_demand =
            (effective_supply <= 0 && shadow_derived_quantity > 0)
                ? saturating_add(demand, shadow_derived_quantity, sat)
                : demand;
        out.inventory_target = mul_div_sat(
            price_inventory_demand, price_inventory_days_q16, Q16_ONE, sat);
        out.shortage_q16 = clamped_shortage_q16;
        // Deliverable shelf stock above a working buffer acts as real short-term
        // supply when producers are halted/idle (effective_supply <= 0) or when
        // stock genuinely overhangs the 1.25x target during accumulation
        // (effective_supply >= demand). Inside the [0.5x, 1.25x] healthy band
        // with active balanced flow, leave excess_q16 governed by flow alone.
        if (stock > 0 && demand > 0 && clamped_shortage_q16 < Q16_ONE) {
            const int64_t five_day_demand = saturating_mul(demand, 5, sat);
            const int64_t safe_buffer = out.inventory_target > 0
                ? std::min<int64_t>(out.inventory_target / 2, five_day_demand)
                : five_day_demand;
            const int64_t severe_overhang_stock = out.inventory_target > 0
                ? saturating_mul(out.inventory_target, 2, sat) : saturating_mul(five_day_demand, 2, sat);
            if (effective_supply <= 0) {
                const int64_t excess_shelf = std::max<int64_t>(0, stock - safe_buffer);
                if (excess_shelf > 0) {
                    shelf_daily_supply = mul_div_sat(
                        excess_shelf / 15, Q16_ONE - clamped_shortage_q16, Q16_ONE, sat);
                }
            } else if (effective_supply >= demand && stock > severe_overhang_stock) {
                const int64_t excess_shelf = stock - severe_overhang_stock;
                shelf_daily_supply = mul_div_sat(
                    excess_shelf / 30, Q16_ONE - clamped_shortage_q16, Q16_ONE, sat);
            }
            if (clamped_shortage_q16 == 0 &&
                stock >= saturating_mul(demand, 10, sat) &&
                (out.inventory_target <= 0 || stock * 10 >= out.inventory_target * 3)) {
                suppress_low_stock_premium = true;
            }
        }
    }
    const int64_t pricing_supply = saturating_add(
        effective_supply, shelf_daily_supply, sat);
    const int64_t flow = saturating_add(demand, pricing_supply, sat);
    out.excess_q16 = std::clamp<int64_t>(mul_div_sat(
        saturating_sub(demand, pricing_supply, sat), Q16_ONE,
        std::max<int64_t>(GOODS_SCALE, flow), sat), -Q16_ONE, Q16_ONE);
    const int64_t price = std::max<int64_t>(1, market_store().price[market_store().index(market, good)]);
    const int64_t anchor = anchor_weight_total > 0
        ? anchor_weighted_sum / anchor_weight_total : 0;
    const int64_t default_price = std::max<int64_t>(
        1, static_cast<int64_t>(_good_default_price[good]));
    const int64_t shadow_price_cap = std::max<int64_t>(
        default_price, derived_anchor_max);
    const bool quiet_shadow_overprice = shadow_derived_quantity > 0 &&
        demand == 0 && effective_supply <= 0 && stock <= 0 &&
        std::clamp<int64_t>(shortage_q16, 0, Q16_ONE) == 0 &&
        price > shadow_price_cap;
    if (quiet_shadow_overprice) {
        // Shadow demand may lift an empty lane only as far as the value the
        // downstream chain can pay. Once price is above that value and there
        // is no real buyer, stock, or shortage, it must not keep compounding.
        out.derived_q16 = 0;
        out.inventory_target = 0;
    }
    const int64_t bounded_cost_anchor = std::min<int64_t>(
        anchor, saturating_mul(default_price, 4, sat));
    int64_t adjustment_anchor = std::max<int64_t>(
        default_price, bounded_cost_anchor);
    const bool no_active_supply = effective_supply <= 0 && stock <= 0;
    if (derived_price_conduction_enabled() && (anchor <= 0 || no_active_supply) &&
        derived_anchor_max > 0) {
        const int64_t shadow = derived_anchor_max;
        adjustment_anchor = std::max<int64_t>(adjustment_anchor,
            std::min<int64_t>(shadow, std::max<int64_t>(1, shadow - price)));
    }
    out.adjustment_anchor_price = std::max<int64_t>(1, adjustment_anchor);
    out.cost_anchor_price = anchor > 0 ? anchor : 0;
    if (any_signal && _good_monetary_issue_values[good] == 0 && anchor > 0) {
        // Cost-anchor confidence uses local_supply (excluding import_ema) so an
        // import-reliant market is not pulled up toward a tiny remnant of
        // high-cost local producers, allowing comparative advantage to clear.
        const int64_t supply_confidence = std::min<int64_t>(Q16_ONE, mul_div_sat(
            local_supply, Q16_ONE, std::max<int64_t>(GOODS_SCALE, demand), sat));
        // Upward cost anchoring requires active market supply so a stale anchor
        // cannot inflate an unsupplied lane. Downward anchoring keeps a floor
        // even when offered_supply_ema == 0 (e.g. all output is owner-retained)
        // so ghost high prices still feel gravity toward the known cost anchor.
        const int64_t confidence = anchor < price
            ? std::max<int64_t>(supply_confidence, Q16_ONE / 2)
            : supply_confidence;
        out.cost_q16 = mul_div_sat(std::clamp<int64_t>(mul_div_sat(
            anchor - price, Q16_ONE, std::max<int64_t>(anchor, price), sat),
            -Q16_ONE, Q16_ONE), confidence, Q16_ONE, sat);
    }
    // Idle reversion is for truly quiet lanes, plus residual-EMA no-supply
    // lanes with zero current shortage whose price sits above their anchor
    // (otherwise a decaying demand_ema < 0.1/day keeps idle_q16 off for weeks).
    const bool residual_unsupplied_overprice =
        demand > 0 && demand < GOODS_SCALE / 10 &&
        out.shortage_q16 == 0 && price > out.adjustment_anchor_price;
    if ((demand == 0 || residual_unsupplied_overprice) &&
        effective_supply == 0 && stock == 0 &&
        (shadow_derived_quantity <= 0 || quiet_shadow_overprice)) {
        const int64_t reversion_target = demand == 0
            ? static_cast<int64_t>(_good_default_price[good])
            : out.adjustment_anchor_price;
        out.idle_q16 = std::clamp<int64_t>(mul_div_sat(
            reversion_target - price, Q16_ONE,
            std::max<int64_t>(1, std::max<int64_t>(reversion_target, price)), sat),
            -Q16_ONE, Q16_ONE);
    }
    return {out, false, suppress_low_stock_premium};
}

int64_t NativeEconomyRuntime::inventory_pressure(int64_t target, int64_t stock, int64_t &sat) const {
    int64_t inventory = 0;
    // Segmented inventory pressure curve based on stock / target_stock:
    //   [0, 0.5)     : low-stock warning, linearly +1.0 -> 0.0
    //   [0.5, 1.25]  : healthy buffer deadband, 0.0 (flow & cost govern price)
    //   (1.25, 2.5]  : mild-to-moderate overstock, linearly 0.0 -> -0.5
    //   (2.5, 4.0+]  : deep glut clearance, linearly -0.5 -> -1.0 (clamped)
    const int64_t clamped_stock = std::max<int64_t>(0, stock);
    if (target <= 0) {
        inventory = clamped_stock <= 0 ? 0 : std::clamp<int64_t>(
            mul_div_sat(-clamped_stock, Q16_ONE, GOODS_SCALE, sat),
            -Q16_ONE, 0);
    } else {
        constexpr int64_t LOW_BAND_Q16 = Q16_ONE / 2;
        constexpr int64_t HIGH_BAND_Q16 = (Q16_ONE * 5) / 4;
        constexpr int64_t MILD_GLUT_Q16 = (Q16_ONE * 5) / 2;
        constexpr int64_t DEEP_GLUT_SPAN_Q16 = (Q16_ONE * 3) / 2;
        const int64_t denom = std::max<int64_t>(GOODS_SCALE, target);
        const int64_t ratio_q16 = mul_div_sat(clamped_stock, Q16_ONE, denom, sat);
        if (ratio_q16 < LOW_BAND_Q16) {
            inventory = std::clamp<int64_t>(
                mul_div_sat(LOW_BAND_Q16 - ratio_q16, Q16_ONE, LOW_BAND_Q16, sat),
                0, Q16_ONE);
        } else if (ratio_q16 <= HIGH_BAND_Q16) {
            inventory = 0;
        } else if (ratio_q16 <= MILD_GLUT_Q16) {
            inventory = -std::clamp<int64_t>(
                mul_div_sat(ratio_q16 - HIGH_BAND_Q16, Q16_ONE / 2,
                            MILD_GLUT_Q16 - HIGH_BAND_Q16, sat),
                0, Q16_ONE / 2);
        } else {
            const int64_t extra = mul_div_sat(
                ratio_q16 - MILD_GLUT_Q16, Q16_ONE / 2, DEEP_GLUT_SPAN_Q16, sat);
            inventory = -std::min<int64_t>(Q16_ONE, (Q16_ONE / 2) + extra);
        }
    }
    return inventory;
}

NativeEconomyRuntime::PricePressure NativeEconomyRuntime::finish_pressure(
        const PriceBasis &basis, int32_t good, int64_t inventory, int64_t &sat) const {
    PricePressure out = basis.pressure;
    if (basis.fixed) return out;
    out.inventory_q16 = (basis.suppress_low_stock_premium && inventory > 0)
        ? 0 : inventory;
    // Inventory overhang weakens only upward cost anchoring. This reuses the
    // existing normalized inventory signal, with no new per-market history.
    if (out.cost_q16 > 0 && out.inventory_q16 < 0) {
        out.cost_q16 = inventory_adjusted_cost_pressure(
            out.cost_q16, out.inventory_q16, sat);
        out.glut_cost_damped = true;
    }
    out.total_q16 = 0;
    out.total_q16 = saturating_add(out.total_q16, mul_div_sat(
        out.excess_q16, _good_excess_demand_weight_q16[good], Q16_ONE, sat), sat);
    out.total_q16 = saturating_add(out.total_q16, mul_div_sat(
        out.inventory_q16, _good_inventory_weight_q16[good], Q16_ONE, sat), sat);
    out.total_q16 = saturating_add(out.total_q16, mul_div_sat(
        out.shortage_q16, _good_shortage_weight_q16[good], Q16_ONE, sat), sat);
    out.total_q16 = saturating_add(out.total_q16, mul_div_sat(
        out.cost_q16, _good_cost_anchor_weight_q16[good], Q16_ONE, sat), sat);
    out.total_q16 = saturating_add(out.total_q16, mul_div_sat(
        out.derived_q16, _good_excess_demand_weight_q16[good],
        Q16_ONE, sat), sat);
    const int64_t raw_elast = mul_div_sat(
        _good_demand_price_elasticity_q16[good],
        _elasticity_scales_q16[ELASTICITY_GOOD_PRICE], Q16_ONE, sat);
    const int64_t elasticity = std::clamp<int64_t>(
        raw_elast, Q16_ONE / 4, Q16_ONE * 4);
    const int64_t adjusted = mul_div_sat(out.total_q16, Q16_ONE, elasticity, sat);
    out.change_q16 = mul_div_sat(adjusted, _good_price_adjust_q16[good], Q16_ONE, sat);
    out.inactive_reversion_alpha_q16 = mul_div_sat(mul_div_sat(
        _good_inactive_reversion_weight_q16[good], Q16_ONE, elasticity, sat),
        _good_price_adjust_q16[good], Q16_ONE, sat);
    return out;
}

int32_t NativeEconomyRuntime::market_price_ceiling(
        int32_t market, int32_t good, int64_t cost_anchor) const {
    int32_t limit = base_price_ceiling(_good_reference_max_price[good],
                                      _good_default_price[good], cost_anchor);
    const auto &rows = market_store().price_ceilings[market];
    const auto it = std::lower_bound(rows.begin(), rows.end(), good,
        [](const PriceCeilingState &row, int32_t id) { return row.good < id; });
    if (it != rows.end() && it->good == good) limit = std::max(limit, it->limit);
    return limit;
}

int64_t NativeEconomyRuntime::price_ceiling_state_count() const {
    int64_t count = 0;
    for (const auto &row : market_store().price_ceilings) count += row.size();
    return count;
}

void NativeEconomyRuntime::commit_price_ceilings() {
    // All household/building work is joined and actual research delivery is now
    // known. Query and trade prediction never enter this state transition.
    std::sort(_epoch_price_ceiling_observations.begin(), _epoch_price_ceiling_observations.end(),
        [](const auto &a, const auto &b) { return std::pair{a.market,a.good} < std::pair{b.market,b.good}; });
    size_t begin = 0;
    while (begin < _epoch_price_ceiling_observations.size()) {
        const int32_t market = _epoch_price_ceiling_observations[begin].market;
        size_t end = begin + 1;
        while (end < _epoch_price_ceiling_observations.size() &&
               _epoch_price_ceiling_observations[end].market == market) ++end;
        auto ceiling_write = market_store().price_ceilings.edit_row(market);
        auto &old = ceiling_write[0];
        // Reuse the previous row's storage at the serial merge boundary.
        // Once active rows have warmed up this performs no allocation.
        auto &next = _price_ceiling_merge_scratch;
        next.clear();
        next.reserve(end - begin);
        size_t cursor = 0;
        for (size_t i = begin; i < end; ++i) {
            const auto &observation = _epoch_price_ceiling_observations[i];
            while (cursor < old.size() && old[cursor].good < observation.good) ++cursor;
            PriceCeilingState state = cursor < old.size() && old[cursor].good == observation.good
                ? old[cursor] : PriceCeilingState{observation.good, observation.base, 0};
            int64_t requested = observation.requested, unfilled = observation.unfilled;
            if (observation.good == _epoch_research_good_id) {
                requested = saturating_add(requested, _epoch_ceiling_research_requested[market], _saturation_count);
                unfilled = saturating_add(unfilled, std::max<int64_t>(0,
                    _epoch_ceiling_research_requested[market] - _epoch_ceiling_research_delivered[market]), _saturation_count);
            }
            const int64_t shortage = requested > 0 ? std::clamp<int64_t>(
                mul_div_sat(unfilled, Q16_ONE, requested, _saturation_count), 0, Q16_ONE) : 0;
            const int32_t before = std::max(state.limit, observation.base);
            state = advance_price_ceiling(state, observation.base, observation.price, shortage,
                observation.days, _price_ceiling_confirm_days.get(), _price_ceiling_expand_bp.get(), _price_ceiling_recover_bp.get());
            if (state.limit > before) ++_price_ceiling_expansions;
            if (state.limit < before) ++_price_ceiling_recoveries;
            if (state.limit > observation.base || state.confirmation_days > 0 ||
                int64_t(observation.price) * 10 >= int64_t(observation.base) * 7) next.push_back(state);
        }
        old.swap(next);
        begin = end;
    }
    _epoch_price_ceiling_observations.clear();
}

int64_t NativeEconomyRuntime::next_price_v6(
        int32_t good, int64_t current_price, const PricePressure &pressure,
        int32_t days, int64_t &sat, bool &rate_clamped, bool &rise_damped, bool *minimum_tick) const {
    if (minimum_tick) *minimum_tick = false;
    const int32_t face = monetary_face_value(good);
    if (face > 0 && ((pressure.household_demand == 0 && pressure.business_demand == 0 &&
            pressure.shortage_q16 == 0) || _good_merchant_buy_factor_q16[good] <= 0)) {
        rate_clamped = false;
        rise_damped = false;
        return face;
    }
    const int64_t unclamped_change_q16 = pressure.change_q16;
    const int64_t change_q16 = std::clamp<int64_t>(unclamped_change_q16,
        -static_cast<int64_t>(_good_max_price_fall_q16[good]),
        static_cast<int64_t>(_good_max_price_rise_q16[good]));
    rate_clamped = unclamped_change_q16 != change_q16;
    rise_damped = false;
    int64_t period_change_q16 = saturating_mul(
        change_q16, std::max(1, days), sat);
    // Positive pressure uses the stable default/cost anchor so repeated
    // shortages do not compound exponentially. Negative pressure uses the
    // current market price: a high cost anchor must not amplify a glut-driven
    // markdown into a collapse below the producer's economic scale.
    const int64_t adjustment_reference = price_adjustment_reference(
        current_price, pressure.adjustment_anchor_price, period_change_q16);
    int64_t delta = mul_div_sat(
        adjustment_reference, period_change_q16, Q16_ONE, sat);
    // Below production cost anchor, damp further markdowns smoothly without
    // imposing an artificial hard floor: above-cost bubbles deflate quickly,
    // while below-cost clearance decelerates to give producers time to adjust.
    if (delta < 0 && pressure.cost_anchor_price > 0 &&
        current_price < pressure.cost_anchor_price) {
        const int64_t cost_ratio_q16 = std::clamp<int64_t>(
            mul_div_sat(current_price, Q16_ONE, pressure.cost_anchor_price, sat),
            Q16_ONE / 4, Q16_ONE);
        delta = mul_div_sat(delta, cost_ratio_q16, Q16_ONE, sat);
    }
    // Preserve a nonzero rate through price quantization, at the numeric floor.
    if (delta == 0 && change_q16 != 0) {
        delta = change_q16 > 0 ? 1 : -1;
        if (minimum_tick) *minimum_tick = true;
    }
    int64_t next = saturating_add(current_price, delta, sat);
    // When a market is overpriced above its adjustment anchor under net
    // downward pressure and not in shortage (either overstocked or back in the
    // healthy inventory band), converge smoothly toward the anchor without
    // crossing below it.
    if (period_change_q16 < 0 && pressure.inventory_q16 <= 0 &&
        pressure.shortage_q16 == 0 &&
        current_price > pressure.adjustment_anchor_price &&
        pressure.adjustment_anchor_price > 0) {
        const int64_t overprice = next - pressure.adjustment_anchor_price;
        if (overprice > 0) {
            const int64_t pull_strength_q16 = pressure.inventory_q16 < 0
                ? std::min<int64_t>(Q16_ONE, -pressure.inventory_q16)
                : (Q16_ONE / 4);
            // Up to ~8% of the excess above anchor per day at full glut
            // (~2%/day in healthy stock), capped at 35% per epoch step.
            const int64_t pull_rate_q16 = std::min<int64_t>(
                (Q16_ONE * 35) / 100,
                mul_div_sat((Q16_ONE * 8) / 100,
                    saturating_mul(pull_strength_q16, std::max(1, days), sat),
                    Q16_ONE, sat));
            const int64_t pull = mul_div_sat(
                overprice, pull_rate_q16, Q16_ONE, sat);
            if (pull > 0) {
                next = std::max<int64_t>(
                    pressure.adjustment_anchor_price, next - pull);
            }
        }
    }
    if (pressure.idle_q16 != 0 && pressure.inactive_reversion_alpha_q16 > 0) {
        const int64_t alpha_q16 = std::min<int64_t>(Q16_ONE, saturating_mul(
            pressure.inactive_reversion_alpha_q16, std::max(1, days), sat));
        const int64_t reversion_target =
            (pressure.household_demand == 0 && pressure.business_demand == 0)
                ? static_cast<int64_t>(_good_default_price[good])
                : pressure.adjustment_anchor_price;
        next = saturating_add(next, mul_div_sat(
            reversion_target - next,
            alpha_q16, Q16_ONE, sat), sat);
    }
    if (face > 0) {
        // Round up so truncating the merchant bid still pays the mint value.
        const int64_t factor = std::clamp<int64_t>(_good_merchant_buy_factor_q16[good], 1, Q16_ONE);
        const int64_t retail_floor = (int64_t(face) * Q16_ONE + factor - 1) / factor;
        next = std::max(next, retail_floor);
    }
    return next;
}

bool NativeEconomyRuntime::evaluate_building_conditions(int32_t type_id, int32_t cell) const {
    if (type_id < 0 || type_id >= static_cast<int32_t>(_building_types.size()) ||
        cell < 0 || cell >= _cell_count.get()) return false;
    const BuildingType &type = _building_types[type_id];
    if (type.condition_count == 0) return true;
    if (type.condition_count > 64) return false;
    if (type.condition_begin < 0 ||
        static_cast<size_t>(type.condition_begin) +
            static_cast<size_t>(type.condition_count) >
            _building_conditions.size())
        return false;
    bool stack[64]{};
    int32_t top = 0;
    auto compare = [](int64_t lhs, int32_t op, int64_t rhs) {
        switch (op) {
            case 0: return lhs == rhs;
            case 1: return lhs != rhs;
            case 2: return lhs < rhs;
            case 3: return lhs <= rhs;
            case 4: return lhs > rhs;
            case 5: return lhs >= rhs;
            default: return false;
        }
    };
    // Environment and building-context lanes are captured per day, so a cold
    // query that runs before the first capture (UI inspector, colonization
    // preview) sees empty vectors. Report "conditions unmet" for the missing
    // signal instead of indexing past the lane.
    bool lanes_ready = true;
    auto lane = [&](const auto &values) -> int64_t {
        if (static_cast<size_t>(cell) >= values.size()) {
            lanes_ready = false;
            return 0;
        }
        return static_cast<int64_t>(values[static_cast<size_t>(cell)]);
    };
    for (int32_t i = 0; i < type.condition_count; ++i) {
        const ConditionToken &token = _building_conditions[type.condition_begin + i];
        if (token.opcode == 1) {
            int64_t lhs = 0;
            switch (token.signal) {
                case 0: lhs = lane(_environment_temperature_q16); break;
                case 1: lhs = lane(_environment_moisture_q16); break;
                case 2: lhs = lane(_environment_snow_q16); break;
                case 3: lhs = lane(_environment_weather_q16); break;
                case 4: lhs = lane(_building_elevation_q16); break;
                case 5: lhs = lane(_building_terrain); break;
                case 6: lhs = lane(_building_landform); break;
                case 7: lhs = lane(_building_vegetation); break;
                case 8: lhs = lane(_building_is_water); break;
                case 9: lhs = lane(_building_has_river); break;
                case 10: {
                    if (token.reference < 0 || token.reference >=
                            static_cast<int32_t>(_resource_ids.size()))
                        return false;
                    const size_t index =
                        static_cast<size_t>(token.reference) *
                            static_cast<size_t>(_cell_count.get()) +
                        static_cast<size_t>(cell);
                    if (index >= resource_stock_lanes().size()) return false;
                    lhs = resource_stock_lanes()[index];
                    break;
                }
                default: return false;
            }
            if (!lanes_ready) return false;
            if (top >= 64) return false;
            stack[top++] = compare(lhs, token.compare, token.value);
        } else if (token.opcode == 4) {
            if (top < 1) return false;
            stack[top - 1] = !stack[top - 1];
        } else {
            if (top < 2) return false;
            const bool rhs = stack[--top];
            const bool lhs = stack[top - 1];
            stack[top - 1] = token.opcode == 2 ? lhs && rhs : lhs || rhs;
        }
    }
    return top == 1 && stack[0];
}

} // namespace pk
