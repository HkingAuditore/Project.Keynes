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

bool NativeEconomyRuntime::valid_family_effect_entity_handle(
        uint64_t handle) const {
    int32_t index = -1;
    return families_store().valid_handle(handle, index) ||
        family_influences().valid_handle(handle, index);
}

bool NativeEconomyRuntime::valid_family_effect_target_handle(
        uint64_t handle) const {
    int32_t index = -1;
    return families_store().valid_handle(handle, index);
}

void NativeEconomyRuntime::collect_family_effect_target_handles(
        int32_t country_slot, int32_t min_branches, int32_t cap,
        std::vector<uint64_t> &out_handles) const {
    out_handles.clear();
    if (country_slot < 0 || min_branches < 1 || cap < 1) return;
    const auto &families = families_store();
    const auto &influences = family_influences();
    std::vector<int32_t> branch_counts(families.active.size(), 0);
    for (int32_t branch = 0; branch < static_cast<int32_t>(
            influences.active.size()); ++branch) {
        if (influences.active[branch] == 0) continue;
        int32_t family = -1;
        if (!families.valid_handle(influences.family_handle[branch], family) ||
            family < 0 || family >= static_cast<int32_t>(
                branch_counts.size()))
            continue;
        if (cell_country_slot(influences.cell[branch]) != country_slot)
            continue;
        ++branch_counts[static_cast<size_t>(family)];
    }
    for (int32_t family = 0; family < static_cast<int32_t>(
            families.active.size()); ++family) {
        if (families.active[family] == 0 ||
            branch_counts[static_cast<size_t>(family)] < min_branches)
            continue;
        const uint64_t handle = families.handle_for_index(family);
        if (family_owned_buildings(handle) <= 0)
            continue;
        out_handles.push_back(handle);
        if (static_cast<int32_t>(out_handles.size()) >= cap) break;
    }
}

void NativeEconomyRuntime::set_family_target_min_branches_override_for_test(
        int32_t min_branches) {
    _family_target_min_branches_override_for_test = std::max(0, min_branches);
}

bool NativeEconomyRuntime::cell_has_requirements(
        int32_t cell, int32_t begin, int32_t end,
        const std::vector<int32_t> &requirements, bool frozen) const {
    if (begin < 0 || end < begin || end > static_cast<int32_t>(requirements.size())) return false;
    if (begin == end) return true;
    for (int32_t i = begin; i < end; ++i) {
        if (cell_has_technology(cell, requirements[i], frozen)) return true;
    }
    return false;
}

bool NativeEconomyRuntime::cell_has_all_requirements(
        int32_t cell, int32_t begin, int32_t end,
        const std::vector<int32_t> &requirements, bool frozen) const {
    if (begin < 0 || end < begin || end > static_cast<int32_t>(requirements.size())) return false;
    for (int32_t i = begin; i < end; ++i) {
        if (!cell_has_technology(cell, requirements[i], frozen)) return false;
    }
    return true;
}

bool NativeEconomyRuntime::good_production_available(
        int32_t cell, int32_t good_id, bool frozen) const {
    if (frozen && _epoch_active && cell >= 0 && cell < _cell_count.get() &&
        good_id >= 0 && good_id < static_cast<int32_t>(_good_ids.size()) &&
        _epoch_cell_country.size() == static_cast<size_t>(_cell_count.get())) {
        const int32_t country = _epoch_cell_country[static_cast<size_t>(cell)];
        const size_t index = static_cast<size_t>(std::max(0, country)) *
            _good_ids.size() + static_cast<size_t>(good_id);
        if (country >= 0 && country < _epoch_country_count &&
            index < _epoch_country_good_available.size() &&
            _epoch_country_good_available[index] != 0)
            return true;
        // A country capability snapshot can legitimately lag a catalog or
        // fixture mutation by one epoch. Preserve the snapshot's positive
        // authority, but do not turn a locally valid, already unlocked good
        // into a permanent false solely because its frozen bit is stale.
    }
    std::vector<uint8_t> good_state(_good_ids.size(), 0);
    return good_production_available_recursive(cell, good_id, frozen, good_state);
}

bool NativeEconomyRuntime::good_production_available_recursive(
        int32_t cell, int32_t good_id, bool frozen,
        std::vector<uint8_t> &good_state) const {
    if (good_id < 0 || good_id >= static_cast<int32_t>(_good_ids.size())) {
        return false;
    }
    const size_t g_idx = static_cast<size_t>(good_id);
    if (g_idx < good_state.size()) {
        if (good_state[g_idx] == 3) return true;
        if (good_state[g_idx] == 2 || good_state[g_idx] == 1) return false;
        good_state[g_idx] = 1; // visiting
    }
    const bool tag_available =
        good_id + 1 < static_cast<int32_t>(_good_technology_offsets.size()) &&
        cell_has_requirements(cell, _good_technology_offsets[good_id],
            _good_technology_offsets[good_id + 1], _good_required_technologies, frozen);
    if (!tag_available) {
        if (g_idx < good_state.size()) good_state[g_idx] = 2;
        return false;
    }
    bool available = true;
    if (_investment_good_type_offsets.size() == _good_ids.size() + 1) {
        const int32_t p_begin =
            _investment_good_type_offsets[g_idx];
        const int32_t p_end =
            _investment_good_type_offsets[g_idx + 1];
        if (p_begin < p_end) {
            available = false;
            for (int32_t edge = p_begin; edge < p_end; ++edge) {
                const int32_t type_id =
                    _investment_good_type_indices[static_cast<size_t>(edge)];
                if (building_available_recursive(cell, type_id, frozen, good_state)) {
                    available = true;
                    break;
                }
            }
        }
    }
    if (g_idx < good_state.size()) good_state[g_idx] = available ? 3 : 2;
    return available;
}

bool NativeEconomyRuntime::good_market_available(
        int32_t cell, int32_t good_id, bool frozen) const {
    if (frozen && _epoch_active && cell >= 0 && cell < _cell_count.get() &&
        good_id >= 0 && good_id < static_cast<int32_t>(_good_ids.size()) &&
        _epoch_cell_country.size() == static_cast<size_t>(_cell_count.get())) {
        const int32_t country = _epoch_cell_country[static_cast<size_t>(cell)];
        if (country < 0 || country >= _epoch_country_count) return false;
        const size_t index = static_cast<size_t>(country) * _good_ids.size() +
            static_cast<size_t>(good_id);
        // The frozen country market table is a permission snapshot, but it
        // must not hide a locally producible/input good. During bootstrap and
        // catalog-mutating fixtures the market lane can lag the production
        // capability by one epoch; retain the capability fallback below.
        if (index < _epoch_country_market_available.size() &&
            _epoch_country_market_available[index] != 0)
            return true;
    }
    if (good_production_available(cell, good_id, frozen)) return true;
    return good_id >= 0 && good_id < static_cast<int32_t>(_good_ids.size()) &&
        good_id < static_cast<int32_t>(_good_trade_enabled.size()) &&
        good_id < static_cast<int32_t>(_good_storage_modes.size()) &&
        _good_trade_enabled[good_id] != 0 && _good_storage_modes[good_id] == 0;
}

bool NativeEconomyRuntime::good_input_candidate_available(
        int32_t cell, int32_t good_id, bool frozen) const {
    if (cell < 0 || cell >= _cell_count.get() || good_id < 0 ||
        good_id >= static_cast<int32_t>(_good_ids.size())) return false;
    const int32_t market = market_store().cell_to_market[cell];
    if (market < 0 || market >= market_store().market_count.get()) return false;
    const int64_t stock = std::max<int64_t>(0,
        market_store().stock[market_store().index(market, good_id)]);
    if (stock > 0) return true;
    const int32_t signal = market_signal_index(cell, good_id);
    const int64_t offered = signal >= 0 &&
            signal < static_cast<int32_t>(_market_signals.offered_supply_ema.size())
        ? std::max<int64_t>(0, _market_signals.offered_supply_ema[signal]) : 0;
    if (offered > 0) return good_market_available(cell, good_id, frozen);
    // Empty shelf, no offer: only tech-unlocked producers. Otherwise stone-age
    // soft tools demand books onto metal `tools` solely because trade_enabled
    // makes every stock good "market available".
    return good_production_available(cell, good_id, frozen);
}

bool NativeEconomyRuntime::good_available(
        int32_t cell, int32_t good_id, bool frozen) const {
    return good_production_available(cell, good_id, frozen);
}

bool NativeEconomyRuntime::good_has_local_feasible_producer(
        int32_t market, int32_t good_id, bool frozen,
        int64_t &saturation_count) const {
    std::vector<int8_t> memo(_good_ids.size(), int8_t{-1});
    return good_has_local_feasible_producer_memo(
        market, good_id, frozen, memo, saturation_count);
}

bool NativeEconomyRuntime::good_has_local_feasible_producer_memo(
        int32_t market, int32_t good_id, bool frozen,
        std::vector<int8_t> &memo, int64_t &saturation_count) const {
    if (market < 0 || market >= market_store().market_count.get() ||
        good_id < 0 || good_id >= static_cast<int32_t>(_good_ids.size())) {
        return false;
    }
    const size_t g_idx = static_cast<size_t>(good_id);
    if (g_idx < memo.size()) {
        if (memo[g_idx] >= 0) return memo[g_idx] != 0;
        if (memo[g_idx] == -2) return false; // cycle guard
        memo[g_idx] = -2;
    }
    if (_investment_good_type_offsets.size() != _good_ids.size() + 1 ||
        _market_cell_offsets.size() !=
            static_cast<size_t>(market_store().market_count.get() + 1)) {
        if (g_idx < memo.size()) memo[g_idx] = 1;
        return true;
    }
    const int32_t type_begin = _investment_good_type_offsets[g_idx];
    const int32_t type_end = _investment_good_type_offsets[g_idx + 1];
    if (type_begin >= type_end) {
        if (g_idx < memo.size()) memo[g_idx] = 0;
        return false;
    }
    const int32_t cell_begin = _market_cell_offsets[static_cast<size_t>(market)];
    const int32_t cell_end = _market_cell_offsets[static_cast<size_t>(market) + 1];
    const auto &stock_lanes = resource_stock_lanes();
    bool has_resource_lanes = false;
    for (const int64_t stock_value : stock_lanes) {
        if (stock_value > 0) {
            has_resource_lanes = true;
            break;
        }
    }
    const bool use_frozen_offer = frozen && _epoch_active &&
        _epoch_offered_supply_ema.size() == _market_signals.offered_supply_ema.size();
    const int32_t good_count = static_cast<int32_t>(_good_ids.size());
    const auto input_good_reachable = [&](int32_t input_good) -> bool {
        if (input_good < 0 || input_good >= good_count) return false;
        if (market_store().stock[market_store().index(market, input_good)] > 0) {
            return true;
        }
        for (int32_t k = cell_begin; k < cell_end; ++k) {
            const int32_t sig = market_signal_index(
                _market_cells[static_cast<size_t>(k)], input_good);
            if (sig < 0) continue;
            const int64_t offered = use_frozen_offer
                ? _epoch_offered_supply_ema[static_cast<size_t>(sig)]
                : (sig < static_cast<int32_t>(_market_signals.offered_supply_ema.size())
                    ? _market_signals.offered_supply_ema[static_cast<size_t>(sig)] : 0);
            if (offered > 0) return true;
        }
        return good_has_local_feasible_producer_memo(
            market, input_good, frozen, memo, saturation_count);
    };
    for (int32_t edge = type_begin; edge < type_end; ++edge) {
        const int32_t type_id = _investment_good_type_indices[static_cast<size_t>(edge)];
        if (type_id < 0 || type_id >= static_cast<int32_t>(_building_types.size()))
            continue;
        const BuildingType &type = _building_types[static_cast<size_t>(type_id)];
        // A manufacturing producer is only locally feasible when every strictly
        // required input (required_q16 >= Q16_ONE) has at least one candidate
        // that is stocked, offered, or transitively producible in this market.
        bool inputs_ok = true;
        if (type.input_count > 0 && type.input_begin >= 0 &&
            type.input_begin + type.input_count <=
                static_cast<int32_t>(_building_inputs.size())) {
            for (int32_t i = 0; i < type.input_count; ++i) {
                const ProductionInput &input = _building_inputs[
                    static_cast<size_t>(type.input_begin + i)];
                if (input.quantity <= 0 || input.required_q16 < Q16_ONE) continue;
                bool slot_ok = false;
                if (input.candidate_count > 0 &&
                    input.candidate_begin >= 0 &&
                    input.candidate_begin + input.candidate_count <=
                        static_cast<int32_t>(_building_input_candidates.size())) {
                    for (int32_t c = 0; c < input.candidate_count; ++c) {
                        const int32_t cand_good = _building_input_candidates[
                            static_cast<size_t>(input.candidate_begin + c)].good_id;
                        if (input_good_reachable(cand_good)) {
                            slot_ok = true;
                            break;
                        }
                    }
                } else if (input.preferred_good_id >= 0 &&
                           input.preferred_good_id < good_count) {
                    slot_ok = input_good_reachable(input.preferred_good_id);
                } else {
                    slot_ok = true;
                }
                if (!slot_ok) {
                    inputs_ok = false;
                    break;
                }
            }
        }
        if (!inputs_ok) continue;
        for (int32_t k = cell_begin; k < cell_end; ++k) {
            const int32_t cell = _market_cells[static_cast<size_t>(k)];
            if (cell < 0 || cell >= _cell_count.get()) continue;
            if (!building_available(cell, type_id, frozen)) continue;
            if (!evaluate_building_conditions(type_id, cell)) continue;
            if (production_climate_capacity_q16(
                    type, cell, nullptr, nullptr, saturation_count) <= 0) {
                continue;
            }
            bool resources_ok = true;
            if (has_resource_lanes && type.resource_count > 0) {
                for (int32_t r = 0; r < type.resource_count; ++r) {
                    const ResourceAmount &item = _building_resources[
                        static_cast<size_t>(type.resource_begin + r)];
                    if (item.quantity <= 0) continue;
                    if (available_resource_amount(item, cell) <= 0) {
                        resources_ok = false;
                        break;
                    }
                }
            }
            if (resources_ok) {
                if (g_idx < memo.size()) memo[g_idx] = 1;
                return true;
            }
        }
    }
    if (g_idx < memo.size()) memo[g_idx] = 0;
    return false;
}

void NativeEconomyRuntime::prune_substituted_variant_scores(
        int32_t market, const std::vector<int64_t> *stock_floor,
        const std::vector<int32_t> *price_override, bool frozen,
        std::vector<int64_t> &variant_scores,
        const std::vector<int64_t> *variant_prices,
        std::vector<int64_t> &need_score_sums,
        int64_t &saturation_count) const {
    if (market < 0 || market >= market_store().market_count.get()) return;
    const int32_t good_count = market_store().good_count.get();
    if (good_count <= 0) return;

    constexpr int64_t IN_STOCK_SUBSTITUTE_RATIO_Q16 = 4 * Q16_ONE;
    constexpr int64_t UNSTOCKED_VARIANT_SUBSTITUTE_RATIO_Q16 = 2 * Q16_ONE;
    constexpr int64_t UNSTOCKED_COMPONENT_PRICE_RATIO_Q16 = 4 * Q16_ONE;

    thread_local std::vector<int8_t> local_feasible_cache;
    local_feasible_cache.assign(static_cast<size_t>(good_count), int8_t{-1});

    const auto good_floor = [&](int32_t good_id) -> int64_t {
        if (stock_floor != nullptr && good_id >= 0 &&
            good_id < static_cast<int32_t>(stock_floor->size())) {
            return std::max<int64_t>(0, (*stock_floor)[static_cast<size_t>(good_id)]);
        }
        return 0;
    };
    const auto good_in_stock = [&](int32_t good_id) -> bool {
        if (good_id < 0 || good_id >= good_count) return false;
        if (market_store().stock[market_store().index(market, good_id)] >
            good_floor(good_id)) {
            return true;
        }
        // Cycle-flow services (storage_mode == 1, e.g. electricity) clear their
        // shelf at the end of every market settlement, so opening/query stock is
        // zero even when active producers supply them each cycle.
        if (good_id < static_cast<int32_t>(_good_storage_modes.size()) &&
            _good_storage_modes[static_cast<size_t>(good_id)] == 1) {
            return stock_floor == nullptr;
        }
        return false;
    };
    const auto good_price = [&](int32_t good_id) -> int64_t {
        if (price_override != nullptr && good_id >= 0 &&
            good_id < static_cast<int32_t>(price_override->size())) {
            return std::max<int64_t>(1, (*price_override)[static_cast<size_t>(good_id)]);
        }
        return std::max<int64_t>(
            1, market_store().price[market_store().index(market, good_id)]);
    };
    const int32_t anchor_cell = market_anchor_cell(market);
    const auto good_has_supply = [&](int32_t good_id) -> bool {
        const bool use_frozen = frozen && _epoch_active &&
            _epoch_offered_supply_ema.size() == _market_signals.offered_supply_ema.size();
        const auto cell_offered = [&](int32_t cell) -> int64_t {
            const int32_t signal = market_signal_index(cell, good_id);
            if (signal < 0) return 0;
            return use_frozen
                ? _epoch_offered_supply_ema[static_cast<size_t>(signal)]
                : (signal < static_cast<int32_t>(_market_signals.offered_supply_ema.size())
                    ? _market_signals.offered_supply_ema[static_cast<size_t>(signal)] : 0);
        };
        if (static_cast<size_t>(market + 1) < _market_cell_offsets.size()) {
            const int32_t c_begin = _market_cell_offsets[static_cast<size_t>(market)];
            const int32_t c_end = _market_cell_offsets[static_cast<size_t>(market) + 1];
            for (int32_t k = c_begin; k < c_end; ++k) {
                if (cell_offered(_market_cells[static_cast<size_t>(k)]) > 0) return true;
            }
            return false;
        }
        return cell_offered(anchor_cell) > 0;
    };
    const auto good_locally_producible = [&](int32_t good_id) -> bool {
        if (good_id < 0 || good_id >= good_count) return false;
        return good_has_local_feasible_producer_memo(
            market, good_id, frozen, local_feasible_cache, saturation_count);
    };
    const auto compute_variant_price = [&](int32_t variant_id) -> int64_t {
        if (variant_prices != nullptr && variant_id >= 0 &&
            variant_id < static_cast<int32_t>(variant_prices->size())) {
            return std::max<int64_t>(1, (*variant_prices)[static_cast<size_t>(variant_id)]);
        }
        const VariantChoice &variant = _variants[static_cast<size_t>(variant_id)];
        GoodsBill bill;
        for (int32_t c = 0; c < variant.component_count; ++c) {
            const NeedComponent &component =
                _components[static_cast<size_t>(variant.component_begin + c)];
            bill.add(effective_household_good_quantity(
                         anchor_cell, component.good_id, component.qty_per_need,
                         saturation_count),
                     good_price(component.good_id), saturation_count);
        }
        return std::max<int64_t>(1, bill.total(saturation_count));
    };

    std::array<uint8_t, MAX_VARIANTS_PER_NEED> variant_in_stock{};
    std::array<int64_t, MAX_VARIANTS_PER_NEED> variant_index_q16{};
    for (int32_t need_index = 0;
         need_index < static_cast<int32_t>(_needs.size()); ++need_index) {
        const Need &need = _needs[static_cast<size_t>(need_index)];
        if (need.variant_count <= 1 ||
            need_index >= static_cast<int32_t>(need_score_sums.size()) ||
            need_score_sums[static_cast<size_t>(need_index)] <= 0) {
            continue;
        }
        const int32_t v_count = std::min<int32_t>(
            need.variant_count, MAX_VARIANTS_PER_NEED);
        int64_t cheapest_in_stock_index_q16 = 0;
        int32_t cheapest_in_stock_grade_q16 = 0;
        int32_t best_in_stock_clothing_grade_q16 = 0;
        int64_t best_in_stock_clothing_index_q16 = 0;
        const bool is_clothing_need =
            need.stable_id >= 0 &&
            need.stable_id == _survival_clothing_need_stable_id;
        for (int32_t v = 0; v < v_count; ++v) {
            const int32_t variant_id = need.variant_begin + v;
            variant_in_stock[static_cast<size_t>(v)] = 0;
            variant_index_q16[static_cast<size_t>(v)] = 0;
            if (variant_scores[static_cast<size_t>(variant_id)] <= 0) continue;
            const VariantChoice &variant = _variants[static_cast<size_t>(variant_id)];
            bool in_stock = variant.component_count > 0;
            for (int32_t c = 0; c < variant.component_count && in_stock; ++c) {
                const int32_t good_id =
                    _components[static_cast<size_t>(variant.component_begin + c)].good_id;
                in_stock = good_in_stock(good_id);
            }
            const int64_t unit_price = compute_variant_price(variant_id);
            const int64_t price_index_q16 = std::max<int64_t>(1, mul_div_sat(
                unit_price, Q16_ONE,
                std::max<int64_t>(1, variant.reference_unit_price),
                saturation_count));
            variant_in_stock[static_cast<size_t>(v)] = in_stock ? 1 : 0;
            variant_index_q16[static_cast<size_t>(v)] = price_index_q16;
            if (in_stock && (cheapest_in_stock_index_q16 == 0 ||
                             price_index_q16 < cheapest_in_stock_index_q16)) {
                cheapest_in_stock_index_q16 = price_index_q16;
                cheapest_in_stock_grade_q16 = variant.satisfaction_grade_q16;
            }
            if (is_clothing_need && in_stock &&
                (variant.satisfaction_grade_q16 > best_in_stock_clothing_grade_q16 ||
                 (variant.satisfaction_grade_q16 == best_in_stock_clothing_grade_q16 &&
                  (best_in_stock_clothing_index_q16 == 0 ||
                   price_index_q16 < best_in_stock_clothing_index_q16)))) {
                best_in_stock_clothing_grade_q16 = variant.satisfaction_grade_q16;
                best_in_stock_clothing_index_q16 = price_index_q16;
            }
        }
        if (cheapest_in_stock_index_q16 <= 0) continue;

        constexpr int64_t FINISHED_CLOTHING_GRADE_THRESHOLD_Q16 = 52429; // 0.80
        constexpr int64_t RAW_CLOTHING_GRADE_GAP_Q16 = Q16_ONE / 2;      // 0.50
        constexpr int64_t FINISHED_CLOTHING_AFFORDABLE_INDEX_Q16 = 2 * Q16_ONE;
        const bool suppress_raw_clothing =
            is_clothing_need &&
            best_in_stock_clothing_grade_q16 >= FINISHED_CLOTHING_GRADE_THRESHOLD_Q16 &&
            best_in_stock_clothing_index_q16 > 0 &&
            best_in_stock_clothing_index_q16 <= FINISHED_CLOTHING_AFFORDABLE_INDEX_Q16;

        const int64_t in_stock_cap_q16 = mul_div_sat(
            cheapest_in_stock_index_q16, IN_STOCK_SUBSTITUTE_RATIO_Q16,
            Q16_ONE, saturation_count);
        const int64_t unstocked_cap_q16 = mul_div_sat(
            cheapest_in_stock_index_q16, UNSTOCKED_VARIANT_SUBSTITUTE_RATIO_Q16,
            Q16_ONE, saturation_count);
        const int64_t component_price_cap_q16 = mul_div_sat(
            std::max<int64_t>(cheapest_in_stock_index_q16, Q16_ONE),
            UNSTOCKED_COMPONENT_PRICE_RATIO_Q16, Q16_ONE, saturation_count);

        int64_t pruned_sum = 0;
        for (int32_t v = 0; v < v_count; ++v) {
            const int32_t variant_id = need.variant_begin + v;
            const int64_t score = variant_scores[static_cast<size_t>(variant_id)];
            if (score <= 0) continue;
            bool prune = false;
            const VariantChoice &variant = _variants[static_cast<size_t>(variant_id)];
            const bool is_raw_clothing_variant =
                suppress_raw_clothing &&
                variant.satisfaction_grade_q16 + RAW_CLOTHING_GRADE_GAP_Q16 <=
                    best_in_stock_clothing_grade_q16;
            if (variant_in_stock[static_cast<size_t>(v)] != 0) {
                prune = variant_index_q16[static_cast<size_t>(v)] > in_stock_cap_q16 ||
                    (is_raw_clothing_variant &&
                     variant_index_q16[static_cast<size_t>(v)] >
                         best_in_stock_clothing_index_q16);
            } else if (is_raw_clothing_variant) {
                prune = true;
            } else {
                const bool higher_grade_upgrade =
                    variant.satisfaction_grade_q16 >
                    cheapest_in_stock_grade_q16 + (Q16_ONE / 8);
                if (!higher_grade_upgrade &&
                    variant_index_q16[static_cast<size_t>(v)] > unstocked_cap_q16) {
                    prune = true;
                } else {
                    for (int32_t c = 0; c < variant.component_count; ++c) {
                        const int32_t good_id = _components[
                            static_cast<size_t>(variant.component_begin + c)].good_id;
                        if (good_in_stock(good_id)) continue;
                        const int64_t default_price = std::max<int64_t>(
                            1, good_id >= 0 && good_id < static_cast<int32_t>(_good_default_price.size())
                                ? static_cast<int64_t>(_good_default_price[static_cast<size_t>(good_id)])
                                : 1);
                        const int64_t good_index_q16 = std::max<int64_t>(1, mul_div_sat(
                            good_price(good_id), Q16_ONE, default_price, saturation_count));
                        if (good_index_q16 > component_price_cap_q16 ||
                            (!good_has_supply(good_id) && !good_locally_producible(good_id))) {
                            prune = true;
                            break;
                        }
                    }
                }
            }
            if (prune) {
                variant_scores[static_cast<size_t>(variant_id)] = 0;
            } else {
                pruned_sum = saturating_add(pruned_sum, score, saturation_count);
            }
        }
        need_score_sums[static_cast<size_t>(need_index)] = pruned_sum;
    }
}

bool NativeEconomyRuntime::profession_available(int32_t cell, int32_t profession_id,
                                                bool frozen) const {
    if (frozen && _epoch_active && cell >= 0 && cell < _cell_count.get() &&
        profession_id >= 0 &&
        profession_id < static_cast<int32_t>(_profession_ids.size()) &&
        _epoch_cell_country.size() == static_cast<size_t>(_cell_count.get())) {
        const int32_t country = _epoch_cell_country[static_cast<size_t>(cell)];
        const size_t index = static_cast<size_t>(std::max(0, country)) *
            _profession_ids.size() + static_cast<size_t>(profession_id);
        return country >= 0 && country < _epoch_country_count &&
            index < _epoch_country_profession_available.size() &&
            _epoch_country_profession_available[index] != 0;
    }
    return profession_id >= 0 &&
        profession_id + 1 < static_cast<int32_t>(_profession_technology_offsets.size()) &&
        cell_has_requirements(cell, _profession_technology_offsets[profession_id],
            _profession_technology_offsets[profession_id + 1],
            _profession_required_technologies, frozen);
}

} // namespace pk
