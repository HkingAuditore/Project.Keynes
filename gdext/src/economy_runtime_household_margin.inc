// Shared by the serial boundary and the batch settlement. Only the caller
// applies the two outputs to the tracked columns after all readers finish.
    struct HouseholdMargin {
        int64_t in_kind;
        int32_t profit_q16;
    };
    const auto household_margin = [&](int32_t cell, int32_t g, int64_t &saturation) {
        const auto &columns = buildings_store();
        const int64_t livelihood = saturating_mul(saturating_mul(
            living_cost_for_signature(cell, columns.owner_signature_id[g], -1,
                                      saturation),
            std::max<int64_t>(0, columns.filled_owner[g]), saturation),
            std::max(1, _epoch_days.get()), saturation);
        const int64_t raw_in_kind_value = g < static_cast<int32_t>(
                _building_owner_livelihood_credit.size())
            ? std::max<int64_t>(0, _building_owner_livelihood_credit[g]) : 0;
        const int64_t credit = std::min<int64_t>(livelihood, raw_in_kind_value);
        // `credit` offsets only this building's own owner livelihood cost in
        // `realized_cost` so it never goes negative.  `last_in_kind_livelihood_value`
        // records the full market-price value already computed by
        // `record_in_kind_value` (quantity * market_price / GOODS_SCALE), so
        // non-food retained output consumed by the owner cohort is not capped
        // down to the building's own living cost.
        const int64_t realized_cost = saturating_add(saturating_add(
            saturating_add(columns.last_input_cost[g], columns.last_base_wages_due[g],
                saturation), columns.last_maintenance_cost[g], saturation),
            livelihood - credit, saturation);
        const int64_t margin = realized_cost <= 0
            ? (columns.last_revenue[g] > 0 ? Q16_ONE : 0)
            : mul_div_sat(saturating_sub(
                columns.last_revenue[g], realized_cost, saturation),
                Q16_ONE, std::max<int64_t>(MONEY_SCALE, realized_cost),
                saturation);
        return HouseholdMargin{raw_in_kind_value, static_cast<int32_t>(
            std::clamp<int64_t>(margin, -Q16_ONE, Q16_ONE))};
    };
    const auto apply_household_margin = [&](int32_t g, const HouseholdMargin &value) {
        buildings_store().last_in_kind_livelihood_value.write_scalar(
            g, value.in_kind, market_mutation_sink());
        buildings_store().realized_profit_margin_q16.write_scalar(
            g, value.profit_q16, market_mutation_sink());
    };
