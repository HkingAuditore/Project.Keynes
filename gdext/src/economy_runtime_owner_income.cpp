#include "economy_merchant_retail.h"
#include "economy_runtime_includes.inc"

namespace pk {

using namespace godot;
using namespace variant_helpers;

bool NativeEconomyRuntime::is_merchant_service_post(const BuildingType &type) const {
    // A merchant post sells no good, so every goods-receipt gate in the
    // investment and employment paths reads zero for it. Its owner income is
    // the market's household retail pool instead.
    return type.output_count <= 0 && type.owner_profession_id >= 0 &&
        type.owner_profession_id == _merchant_profession_id;
}

int64_t NativeEconomyRuntime::market_trade_capacity_shortfall_ratio_q16(
        int32_t market) const {
    if (market < 0 ||
        static_cast<size_t>(market) >= _trade_market_capacity_demand.size() ||
        static_cast<size_t>(market) >= _trade_market_capacity_shortfall.size()) {
        return 0;
    }
    const int64_t demand = _trade_market_capacity_demand[static_cast<size_t>(market)];
    const int64_t shortfall = _trade_market_capacity_shortfall[static_cast<size_t>(market)];
    if (demand <= 0 || shortfall <= 0) return 0;
    int64_t sat = 0;
    return std::clamp<int64_t>(
        mul_div_sat(shortfall, Q16_ONE, demand, sat), 0, Q16_ONE);
}

int64_t NativeEconomyRuntime::merchant_retail_owner_income_per_day(
        int32_t cell, int64_t owner_slots, int64_t extra_slots,
        int64_t &sat, int32_t building_type_id) const {
    if (cell < 0 || cell >= _cell_count.get() || owner_slots <= 0) return 0;
    const int32_t market = market_store().cell_to_market[cell];
    if (market < 0 || market >= market_store().market_count.get()) return 0;
    const auto basis = merchant_retail_basis(market, cell,
        _merchant_household_retail_by_market, _market_merchant_population,
        _market_merchant_offsets, _market_merchant_slots, _merchant_offsets, _merchant_slots,
        population_store().population,
        [&](int64_t a, int64_t b) { return saturating_add(a, b, sat); });
    const int64_t merchant_population = basis.population;
    int64_t pool_per_day = basis.settled_pool;
    const bool used_settled_retail = pool_per_day > 0;
    if (pool_per_day <= 0) {
        // Before STAGE_HOUSEHOLD_MARKET populates the per-day retail cache
        // (including during STAGE_BUILDING_EMPLOYMENT and cold-load day 1),
        // derive the deterministic retail pool from persisted market state
        // so merchant posts keep a non-zero opportunity quote across stages.
        const int32_t good_count = static_cast<int32_t>(_good_ids.size());
        for (int32_t g = 0; g < good_count; ++g) {
            const int32_t lane = market_store().index(market, g);
            if (lane < 0 || lane >= static_cast<int32_t>(
                    market_store().demand_ema.size())) continue;
            const int64_t demand = std::max<int64_t>(
                0, market_store().demand_ema[lane]);
            const int64_t stock = std::max<int64_t>(
                0, market_store().stock[lane]);
            const int64_t price = std::max<int64_t>(
                0, market_store().price[lane]);
            const int64_t traded = std::min(demand, stock);
            if (traded <= 0 || price <= 0) continue;
            pool_per_day = saturating_add(
                pool_per_day,
                mul_div_sat(traded, price, GOODS_SCALE, sat),
                sat);
        }
    }
    const bool has_market_cells =
        _market_cell_offsets.size() ==
            static_cast<size_t>(market_store().market_count.get()) + 1U;
    // Include steady-state B2B input procurement turnover handled through the
    // market (absent from `_merchant_household_retail_by_market`, which tracks
    // household retail only).
    if (_market_signals.cell_offsets.size() ==
            static_cast<size_t>(_cell_count.get() + 1)) {
        int64_t b2b_turnover_per_day = 0;
        auto scan_cell_b2b = [&](int32_t member_cell) {
            if (member_cell < 0 || member_cell >= _cell_count.get()) return;
            for (int32_t sig = _market_signals.cell_offsets[member_cell];
                 sig < _market_signals.cell_offsets[member_cell + 1]; ++sig) {
                const int32_t good = _market_signals.good_ids[sig];
                if (good < 0 || good >= market_store().good_count.get()) continue;
                const int64_t b2b = std::max<int64_t>(
                    0, _market_signals.business_demand_ema[sig]);
                if (b2b <= 0) continue;
                const int64_t lane = market_store().index(market, good);
                const int64_t price = std::max<int64_t>(0, market_store().price[lane]);
                const int64_t stock = std::max<int64_t>(0, market_store().stock[lane]);
                if (price <= 0 || stock <= 0) continue;
                // When falling back to market demand_ema, avoid double-counting
                // business demand already folded into demand_ema.
                const int64_t extra_b2b = used_settled_retail
                    ? b2b
                    : std::max<int64_t>(0, b2b - std::max<int64_t>(0, market_store().demand_ema[lane]));
                const int64_t traded = std::min(extra_b2b, stock);
                if (traded <= 0) continue;
                b2b_turnover_per_day = saturating_add(
                    b2b_turnover_per_day,
                    mul_div_sat(traded, price, GOODS_SCALE, sat), sat);
            }
        };
        if (has_market_cells) {
            const int32_t c_begin = _market_cell_offsets[static_cast<size_t>(market)];
            const int32_t c_end = _market_cell_offsets[static_cast<size_t>(market) + 1U];
            for (int32_t k = c_begin; k < c_end; ++k) {
                scan_cell_b2b(_market_cells[static_cast<size_t>(k)]);
            }
        } else {
            scan_cell_b2b(cell);
        }
        pool_per_day = saturating_add(pool_per_day, b2b_turnover_per_day, sat);
    }
    // Include steady-state cross-market trade turnover (export + import EMA)
    // in the merchant commercial pool, plus a scarcity premium when country
    // trade capacity is bottlenecked so merchant posts expand endogenously.
    if (!_trade_flows.cells.empty()) {
        int64_t trade_turnover_per_day = 0;
        auto scan_cell_flows = [&](int32_t member_cell) {
            auto lo = std::lower_bound(
                _trade_flows.cells.begin(), _trade_flows.cells.end(), member_cell);
            for (size_t idx = static_cast<size_t>(lo - _trade_flows.cells.begin());
                 idx < _trade_flows.cells.size() &&
                 _trade_flows.cells[idx] == member_cell; ++idx) {
                const int32_t good = _trade_flows.goods[idx];
                if (good < 0 || good >= market_store().good_count.get()) continue;
                const int64_t volume = saturating_add(
                    std::max<int64_t>(0, _trade_flows.export_ema[idx]),
                    std::max<int64_t>(0, _trade_flows.import_ema[idx]), sat);
                if (volume <= 0) continue;
                const int64_t price = std::max<int64_t>(
                    0, market_store().price[market_store().index(market, good)]);
                if (price <= 0) continue;
                trade_turnover_per_day = saturating_add(
                    trade_turnover_per_day,
                    mul_div_sat(volume, price, GOODS_SCALE, sat), sat);
            }
        };
        if (has_market_cells) {
            const int32_t c_begin = _market_cell_offsets[static_cast<size_t>(market)];
            const int32_t c_end = _market_cell_offsets[static_cast<size_t>(market) + 1U];
            for (int32_t k = c_begin; k < c_end; ++k) {
                scan_cell_flows(_market_cells[static_cast<size_t>(k)]);
            }
        } else {
            scan_cell_flows(cell);
        }
        if (trade_turnover_per_day > 0) {
            const int64_t shortfall_q16 = market_trade_capacity_shortfall_ratio_q16(market);
            const int64_t weighted_turnover = shortfall_q16 > 0
                ? mul_div_sat(trade_turnover_per_day,
                              saturating_add(Q16_ONE, shortfall_q16, sat),
                              Q16_ONE, sat)
                : trade_turnover_per_day;
            pool_per_day = saturating_add(pool_per_day, weighted_turnover, sat);
        }
    }
    if (pool_per_day <= 0) return 0;
    // Only a share of the market pool is attributable to posts; the rest is
    // itinerant trade no post may claim. This is the free-entry cap and the
    // single tuning knob for how commercial a settlement can become.
    const int64_t shared_pool = mul_div_sat(pool_per_day,
        std::clamp<int64_t>(_merchant_service_post_share_q16, 1, Q16_ONE),
        Q16_ONE, sat);
    // Marginal dilution: a new seat competes with the merchants who already
    // live here, so the projection never promises a new post the incumbent
    // per-capita income. At equilibrium this equals the living floor and
    // investment stops on its own -- no hard population cap needed.
    const int64_t denominator = std::max<int64_t>(1, saturating_add(
        merchant_population, std::max<int64_t>(0, extra_slots), sat));
    int64_t base_income = mul_div_sat(shared_pool, owner_slots, denominator, sat);
    // When multiple tiers of merchant service posts coexist in the same cell,
    // weight commercial pool attribution by service tier maturity so modern
    // exchanges/logistics hubs capture a higher share and naturally retire
    // obsolete primitive merchant posts. Single-tier cells keep ratio 1.0.
    if (building_type_id >= 0 &&
        building_type_id < static_cast<int32_t>(_building_types.size()) &&
        cell >= 0 && cell + 1 < static_cast<int32_t>(_building_cell_offsets.size())) {
        auto tier_weight = [&](int32_t tid) -> int64_t {
            const int32_t rank = (tid >= 0 &&
                    static_cast<size_t>(tid) < _investment_maturity_ranks.size())
                ? std::max<int32_t>(0, _investment_maturity_ranks[static_cast<size_t>(tid)])
                : 0;
            return int64_t{1} << std::min<int32_t>(4, rank);
        };
        const int64_t my_weight = tier_weight(building_type_id);
        int64_t total_slots = std::max<int64_t>(0, extra_slots);
        int64_t total_weighted_slots = saturating_mul(
            std::max<int64_t>(0, extra_slots), my_weight, sat);
        bool has_multiple_tiers = false;
        for (int32_t g = _building_cell_offsets[cell];
             g < _building_cell_offsets[cell + 1]; ++g) {
            const auto bg = building_view(static_cast<size_t>(g));
            if (bg.count <= 0 || bg.operating_state != 0 || bg.type_id < 0 ||
                bg.type_id >= static_cast<int32_t>(_building_types.size())) continue;
            const BuildingType &bt = _building_types[bg.type_id];
            if (!is_merchant_service_post(bt)) continue;
            const int64_t w = tier_weight(bg.type_id);
            if (w != my_weight) has_multiple_tiers = true;
            const int64_t seats = bg.filled_owner > 0
                ? bg.filled_owner
                : saturating_mul(bg.count,
                    std::max<int64_t>(1, bt.owner_slots_per_building), sat);
            total_slots = saturating_add(total_slots, seats, sat);
            total_weighted_slots = saturating_add(
                total_weighted_slots, saturating_mul(seats, w, sat), sat);
        }
        if (has_multiple_tiers && total_slots > 0 && total_weighted_slots > 0) {
            base_income = mul_div_sat(
                saturating_mul(base_income, my_weight, sat),
                total_slots, total_weighted_slots, sat);
        }
    }
    return base_income;
}

int64_t NativeEconomyRuntime::projected_owner_income_per_day(
        BuildingGroupConstRef group, int64_t &sat) const {
    if (group.type_id < 0 ||
        group.type_id >= static_cast<int32_t>(_building_types.size()) ||
        group.count <= 0) return 0;
    const BuildingType &type = _building_types[group.type_id];
    const bool service_post = is_merchant_service_post(type);
    const int64_t days = cell_elapsed_days(group.cell);
    // Owner mobility is based on people actually attached to this lot. The
    // former max(planned, filled) fallback made an empty lot look profitable
    // at full nameplate capacity and pulled population into phantom income.
    int64_t owner_jobs = std::max<int64_t>(0, group.filled_owner);
    // A lot can be vacated by the current employment pass after producing a
    // factual period. Keep that realized receipt visible as the opportunity
    // signal for the next pass; only wholly unobserved vacant lots remain at
    // zero and cannot attract labor from phantom income. Merchant posts have
    // no good output, so a vacant post prices its open seats against the
    // market commercial pool with marginal dilution.
    if (owner_jobs <= 0 && (service_post || group.last_output > 0 ||
                            group.last_sold > 0 ||
                            group.last_market_receipt > 0)) {
        owner_jobs = service_post
            ? std::max<int64_t>(1, saturating_mul(
                group.count, std::max<int64_t>(1, type.owner_slots_per_building), sat))
            : std::max<int64_t>(0, planned_owner_demand(group, sat));
    }
    if (owner_jobs <= 0) return 0;
    const bool observed_capacity = group.last_observed_capacity_days_q16 > 0;
    int64_t fact_scale_q16 = Q16_ONE;
    if (observed_capacity) {
        int64_t workforce_q16 = Q16_ONE;
        const int64_t owner_slots = saturating_mul(
            group.count, type.owner_slots_per_building, sat);
        workforce_q16 = owner_slots > 0
            ? std::clamp<int64_t>(mul_div_sat(
                owner_jobs, Q16_ONE, owner_slots, sat), 0, Q16_ONE)
            : Q16_ONE;
        for (int32_t r = 0; r < type.employee_count; ++r) {
            const JobRole &role = _building_employee_roles[type.employee_begin + r];
            const int64_t role_slots = saturating_mul(
                group.count, role.slots_per_building, sat);
            const int32_t role_index = group.employee_fill_begin + r;
            const int64_t filled = role_index >= 0 && role_index <
                    static_cast<int32_t>(_building_employee_filled.size())
                ? std::max<int64_t>(0, _building_employee_filled[role_index]) : 0;
            const int64_t role_capacity = role_slots > 0
                ? std::clamp<int64_t>(mul_div_sat(
                    filled, Q16_ONE, role_slots, sat), 0, Q16_ONE)
                : Q16_ONE;
            workforce_q16 = std::min(workforce_q16, role_capacity);
        }
        const int64_t current_capacity_days_q16 = saturating_mul(
            workforce_q16,
            saturating_mul(std::max<int64_t>(1, group.count), days, sat), sat);
        // This is a capacity-days multiplier, not a utilization ratio. It may
        // legitimately exceed Q16 when the current period is longer or has
        // more staffed capacity than the observed period.
        fact_scale_q16 = current_capacity_days_q16 > 0
            ? mul_div_sat(current_capacity_days_q16, Q16_ONE,
                std::max<int64_t>(1, group.last_observed_capacity_days_q16), sat)
            : 0;
    }
    auto scale_fact = [&](int64_t value) -> int64_t {
        return observed_capacity
            ? mul_div_sat(std::max<int64_t>(0, value), fact_scale_q16,
                          Q16_ONE, sat)
            : std::max<int64_t>(0, value);
    };
    int64_t input_cost = 0;
    int64_t maintenance_cost = 0;
    int64_t wage_cost = 0;
    if (observed_capacity) {
        // These are the previous committed period's actual cash outflows.
        // They remain authoritative even when the next plan is forced to a
        // lower utilization by a newly scarce input or resource.
        input_cost = scale_fact(group.last_input_cost);
        maintenance_cost = scale_fact(group.last_maintenance_cost);
        wage_cost = scale_fact(group.last_wages_paid);
    } else {
        const int64_t utilization = service_post
            ? Q16_ONE
            : std::clamp<int64_t>(group.planned_utilization_q16, 0, Q16_ONE);
        if (utilization <= 0) return 0;
        input_cost = saturating_mul(
            saturating_mul(group.sample_unit_input_cost, group.count,
                           sat),
            days, sat);
        input_cost = mul_div_sat(input_cost, utilization, Q16_ONE, sat);
        maintenance_cost = saturating_mul(
            saturating_mul(group.sample_unit_maintenance_cost, group.count,
                           sat),
            days, sat);
        maintenance_cost = mul_div_sat(maintenance_cost, utilization, Q16_ONE,
                                       sat);
        for (int32_t r = 0; r < type.employee_count; ++r) {
            const JobRole &role = _building_employee_roles[type.employee_begin + r];
            const int32_t role_index = group.employee_fill_begin + r;
            const int64_t wage = role_index >= 0 && role_index <
                    static_cast<int32_t>(_building_role_contract_wage.size())
                ? _building_role_contract_wage[role_index]
                : 0;
            const int64_t filled = role_index >= 0 && role_index <
                    static_cast<int32_t>(_building_employee_filled.size())
                ? std::max<int64_t>(0, _building_employee_filled[role_index]) : 0;
            int64_t role_cost = saturating_mul(
                saturating_mul(filled, wage, sat), days, sat);
            role_cost = mul_div_sat(role_cost, utilization, Q16_ONE, sat);
            wage_cost = saturating_add(wage_cost, role_cost, sat);
        }
    }
    // Owner subsistence is not a business cost here: callers compare this
    // income against the owner living cost (investment viability, job
    // mobility), so netting it out would double-count it.
    const int64_t owner_living_cost = saturating_mul(
        saturating_mul(living_cost_for_signature(
            group.cell, group.owner_signature_id, _living_cost_base_plan_id,
            sat), owner_jobs, sat), days, sat);
    // Keep the owner opportunity quote on the same realized-income basis as
    // the production plan: cash receipts, support, and retained owner output
    // are all income.  Otherwise a cashless subsistence cycle is reported as
    // a loss even when it covered the owner's food needs.
    const int64_t observed_receipts = scale_fact(saturating_add(
        std::max<int64_t>(0, group.last_market_receipt),
        std::max<int64_t>(0, group.last_producer_support_receipt), sat));
    // The owner consumed only what the household settlement credited.
    // last_output also includes sold, discarded and unrelated joint goods.
    // Once a period has settled, mobility uses its actual cash receipts.
    // A production-plan quote can outlive both a price change and a workforce
    // move. Scaling that stale quote again invents income and causes workers
    // to oscillate between otherwise equivalent lots. In-kind income is added
    // exactly once below and is never a cash tax base.
    int64_t quoted_revenue = observed_capacity
        ? observed_receipts : std::max<int64_t>(0, group.last_expected_revenue);
    // Merchant posts book no building receipt at all: their owner income is
    // the market retail pool, which `process_market_cell` already settled as
    // cash to the merchant cohort. Attribute a share of it to the owner seats
    // this lot actually staffs. Pure attribution -- no cash is created -- so
    // funds, conservation and the cashflow ledger are untouched.
    if (service_post && owner_jobs > 0) {
        const int64_t unfilled_seats = std::max<int64_t>(0,
            saturating_sub(owner_jobs, std::max<int64_t>(0, group.filled_owner), sat));
        const int64_t post_daily = merchant_retail_owner_income_per_day(
            group.cell, owner_jobs, unfilled_seats, sat, group.type_id);
        quoted_revenue = saturating_add(
            quoted_revenue, saturating_mul(post_daily, std::max<int64_t>(1, days), sat), sat);
    }
    const uint8_t owner_tax_mask = static_cast<uint8_t>(
        (1U << CountryApi::TAX_INCOME) |
        (1U << CountryApi::TAX_BUSINESS));
    // Retained goods and cash share the same input bill. Floor the combined
    // return only after subtracting that bill and the cash-only tax transfers.
    const auto daily_owner_return = [&](int64_t cash) {
        const int64_t value = saturating_add(
            cash, scale_fact(group.last_in_kind_livelihood_value), sat);
        return std::max<int64_t>(0, value) / std::max<int64_t>(1, days) / owner_jobs;
    };
    const int64_t eligible_business_cost = saturating_add(
        saturating_add(input_cost, wage_cost, sat), maintenance_cost, sat);
    const int64_t operating_income = saturating_sub(quoted_revenue, eligible_business_cost, sat);
    if ((_epoch_active_tax_mask & owner_tax_mask) == 0)
        return daily_owner_return(operating_income);
    const int32_t business_rate = frozen_tax_rate(
        group.cell, CountryApi::TAX_BUSINESS, group.type_id);
    const int64_t business_base = business_rate < 0
        ? std::max(eligible_business_cost, owner_living_cost)
        : std::max<int64_t>(0, quoted_revenue);
    const int64_t absolute_building_days = saturating_mul(
        group.count, std::max<int64_t>(1, days), sat);
    // business_transfer uses the fiscal convention (positive = tax paid,
    // negative = subsidy received) because owner_pool subtracts it below.
    const int64_t business_transfer = observed_capacity
        ? saturating_sub(scale_fact(group.last_business_tax_paid),
                         scale_fact(group.last_business_subsidy_received), sat)
        : expected_resolved_fiscal_transfer(
            group.cell, CountryApi::TAX_BUSINESS, group.type_id,
            business_base, absolute_building_days, sat);
    const int64_t taxable_income = std::max<int64_t>(0, saturating_sub(
        operating_income, std::max<int64_t>(0, business_transfer), sat));
    const int32_t profession = group.owner_signature_id >= 0 &&
            group.owner_signature_id < static_cast<int32_t>(_signatures.size())
        ? _signatures[group.owner_signature_id].profession_id : -1;
    const int32_t income_rate = frozen_tax_rate(
        group.cell, CountryApi::TAX_INCOME, profession);
    int64_t income_subsidy_base = taxable_income;
    if (income_rate < 0) {
        income_subsidy_base = std::max(
            income_subsidy_base, owner_living_cost);
    }
    const int64_t absolute_owner_days = saturating_mul(
        owner_jobs, std::max<int64_t>(1, days), sat);
    const int64_t income_transfer = expected_resolved_fiscal_transfer(
        group.cell, CountryApi::TAX_INCOME, profession,
        income_subsidy_base, absolute_owner_days, sat);
    return daily_owner_return(saturating_sub(
        saturating_sub(operating_income, business_transfer, sat),
        income_transfer, sat));
}

int64_t NativeEconomyRuntime::building_display_revenue(
        BuildingGroupConstRef group, int64_t &sat) const {
    if (group.last_revenue > 0 || group.type_id < 0 ||
        group.type_id >= static_cast<int32_t>(_building_types.size()) ||
        group.count <= 0) {
        return group.last_revenue;
    }
    const BuildingType &type = _building_types[group.type_id];
    if (!is_merchant_service_post(type)) return group.last_revenue;
    const int64_t seats = group.filled_owner > 0
        ? group.filled_owner
        : std::max<int64_t>(1, saturating_mul(
            group.count, std::max<int64_t>(1, type.owner_slots_per_building), sat));
    const int64_t unfilled = std::max<int64_t>(0,
        saturating_sub(seats, std::max<int64_t>(0, group.filled_owner), sat));
    const int64_t daily = merchant_retail_owner_income_per_day(
        group.cell, seats, unfilled, sat, group.type_id);
    return saturating_mul(daily, std::max<int64_t>(1, cell_elapsed_days(group.cell)), sat);
}

} // namespace pk
