Dictionary NativeEconomyRuntime::cell_mobilization_snapshot(int32_t cell) const {
    Dictionary out;
    out["ok"] = false;
    if (cell < 0 || cell >= _cell_count.get() ||
        _stratum_mobilization.cell_offsets.size() !=
            static_cast<size_t>(_cell_count.get()) + 1u) {
        out["reason"] = "cell_out_of_range_or_unavailable";
        return out;
    }
    Array rows;
    const int32_t begin = _stratum_mobilization.cell_offsets[static_cast<size_t>(cell)];
    const int32_t end = _stratum_mobilization.cell_offsets[static_cast<size_t>(cell) + 1u];
    for (int32_t i = begin; i < end; ++i) {
        const StratumMobilizationRow &row =
            _stratum_mobilization.rows[static_cast<size_t>(i)];
        Dictionary item;
        item["profession"] = static_cast<int32_t>(row.profession);
        item["mobilization_q16"] = static_cast<int32_t>(row.mobilization_q16);
        item["satisfaction_ema_q16"] = static_cast<int32_t>(row.satisfaction_ema_q16);
        item["share_q16"] = static_cast<int32_t>(row.share_q16);
        item["local_sat_q16"] = static_cast<int32_t>(row.local_sat_q16);
        item["stage"] = static_cast<int32_t>(row.stage);
        item["flags"] = static_cast<int32_t>(row.flags);
        item["cooldown_until_day"] = row.cooldown_until_day;
        item["next_check_day"] = row.next_check_day;
        item["trauma_q16"] = static_cast<int32_t>(row.trauma_q16);
        rows.push_back(item);
    }
    out["ok"] = true;
    out["cell_index"] = cell;
    out["rows"] = rows;
    out["row_count"] = rows.size();
    return out;
}

Dictionary NativeEconomyRuntime::country_mobilization_summary(
        int32_t country_slot) const {
    Dictionary out;
    out["ok"] = false;
    if (country_slot < 0 || country_slot >= _epoch_country_count) {
        out["reason"] = "country_slot_invalid";
        return out;
    }
    int32_t stage_counts[5] = {0, 0, 0, 0, 0};
    int32_t unrest_cell_count = 0, last_unrest_cell = -1;
    Array top_cells;
    int32_t total = 0;
    for (const StratumMobilizationRow &row : _stratum_mobilization.rows) {
        if (row.owner_slot != country_slot) continue;
        ++total;
        const int32_t stage = std::clamp<int32_t>(row.stage, 0, 4);
        ++stage_counts[stage];
        // The sparse table groups all professions in one cell together.
        if (stage >= 3 && row.cell != last_unrest_cell) {
            ++unrest_cell_count;
            last_unrest_cell = row.cell;
        }
        if (row.stage > 0 && top_cells.size() < 8) {
            Dictionary item;
            item["cell"] = row.cell;
            item["profession"] = static_cast<int32_t>(row.profession);
            item["stage"] = stage;
            item["mobilization_q16"] = static_cast<int32_t>(row.mobilization_q16);
            top_cells.push_back(item);
        }
    }
    out["ok"] = true;
    out["country_slot"] = country_slot;
    out["row_count"] = total;
    PackedInt32Array counts;
    for (int32_t i = 0; i < 5; ++i) counts.push_back(stage_counts[i]);
    out["stage_counts"] = counts;
    out["unrest_cell_count"] = unrest_cell_count;
    out["top_cells"] = top_cells;
    return out;
}

Dictionary NativeEconomyRuntime::mobilization_odds(
        int32_t cell, int32_t profession, int32_t action,
        int64_t spend_bp) const {
    Dictionary out;
    calculate_mobilization_odds(cell, profession, action, spend_bp, &out);
    return out;
}

NarrativeUnrestOdds NativeEconomyRuntime::calculate_mobilization_odds(
        int32_t cell, int32_t profession, int32_t action, int64_t spend_bp,
        Dictionary *details) const {
    const int32_t row_index =
        _stratum_mobilization.find(cell, profession);
    if (row_index < 0 ||
        row_index >= static_cast<int32_t>(_stratum_mobilization.rows.size())) {
        if (details) {
            (*details)["ok"] = false;
            (*details)["reason"] = "mobilization_row_missing";
        }
        return {};
    }
    const StratumMobilizationRow &row =
        _stratum_mobilization.rows[static_cast<size_t>(row_index)];
    const int32_t stage = std::clamp<int32_t>(row.stage, 0, 4);
    int64_t cell_population = 0;
    if (cell >= 0 && static_cast<size_t>(cell) < _committed_cells.size())
        cell_population = std::max<int64_t>(
            0, _committed_cells[static_cast<size_t>(cell)].population);
    if (cell_population <= 0) {
        population_store().for_each_in_cell(cell, [&](int32_t slot) {
            cell_population += std::max<int64_t>(
                0, population_store().population[static_cast<size_t>(slot)]);
        });
    }
    const int64_t share = row.share_q16;
    const int64_t rebel_pop = cell_population * share / kMobQ16;
    const int64_t need = std::max<int64_t>(1, rebel_pop * 5 / 100);
    int64_t garrison = 0;
    if (cell >= 0 &&
        static_cast<size_t>(cell) < _cell_garrison_heads.size())
        garrison = std::max<int64_t>(0, _cell_garrison_heads[
            static_cast<size_t>(cell)]);
    const int64_t ration = cell >= 0 &&
            static_cast<size_t>(cell) < _military_ration_sat_q16.size()
        ? _military_ration_sat_q16[static_cast<size_t>(cell)] : kMobQ16;
    int64_t g_strength = std::min<int64_t>(
        kMobQ16, garrison * kMobQ16 / need);
    g_strength = g_strength *
        (32768 + 32768 * std::clamp<int64_t>(ration, 0, kMobQ16) / kMobQ16) /
        kMobQ16;
    const bool soldier_revolt =
        profession >= 0 && profession < static_cast<int32_t>(
            profession_ids().size()) &&
        profession_ids()[static_cast<size_t>(profession)] == "soldier";
    if (soldier_revolt) {
        // The garrison is the rebels: it neither suppresses nor stays neutral.
        g_strength = 0;
    }

    const int64_t family_backing = mobilization_family_backing_q16(cell);

    // Cost is expressed as a share of the treasury so it scales with the
    // economy; the service converts cost_bp to cash with the same coefficient.
    static constexpr int64_t kCostBp[5] = {0, 50, 125, 250, 500};
    const int64_t cost_bp = kCostBp[stage];
    int64_t base = 0;
    switch (action) {
        case 0: base = 36045; break;   // concede
        case 1: base = 29491; break;   // bribe
        case 2: base = 22938; break;   // repress
        case 4: base = 32768; break;   // amnesty
        default: base = -1; break;     // ignore/abandon have no roll
    }
    if (base < 0) {
        if (details) {
            (*details)["ok"] = true;
            (*details)["no_roll"] = true;
            (*details)["p_success_q16"] = 0;
            (*details)["cost_bp"] = cost_bp;
            (*details)["stage"] = stage;
            (*details)["terms"] = Dictionary();
        }
        return {0, static_cast<int32_t>(cost_bp)};
    }
    const int64_t local_term =
        (static_cast<int64_t>(row.local_sat_q16) - 32768) * 70 / 100;
    const int64_t garrison_term = g_strength * 25 / 100;
    const int64_t family_term = family_backing * 25 / 100;
    const int64_t spend_ratio = cost_bp > 0
        ? std::min<int64_t>(kMobQ16, spend_bp * kMobQ16 / cost_bp)
        : 0;
    int64_t cost_term = spend_ratio * 15 / 100;
    cost_term = std::min<int64_t>(16384, cost_term);
    const int64_t org_term = static_cast<int64_t>(row.mobilization_q16) * 35 / 100;
    const int64_t share_term = std::min<int64_t>(kMobQ16, share * 4) * 15 / 100;
    int64_t probability = base + local_term + garrison_term + family_term +
        cost_term - org_term - share_term;
    if (soldier_revolt) {
        // A garrison revolt is the one case where local troops make it worse.
        probability -= 16384;
    }
    probability = std::clamp<int64_t>(probability, 3277, 62259);

    const NarrativeUnrestOdds result{static_cast<int32_t>(probability), static_cast<int32_t>(cost_bp)};
    if (!details) return result;
    Dictionary &out = *details;
    Dictionary terms;
    terms["base_q16"] = base;
    terms["local_sat_q16"] = local_term;
    terms["garrison_q16"] = garrison_term;
    terms["family_q16"] = family_term;
    terms["cost_q16"] = cost_term;
    terms["org_q16"] = -org_term;
    terms["share_q16"] = -share_term;
    out["ok"] = true;
    out["no_roll"] = false;
    out["p_success_q16"] = probability;
    out["cost_bp"] = cost_bp;
    out["stage"] = stage;
    out["mobilization_q16"] = static_cast<int32_t>(row.mobilization_q16);
    out["family_backing_q16"] = static_cast<int32_t>(family_backing);
    out["garrison_strength_q16"] = static_cast<int32_t>(g_strength);
    out["soldier_revolt"] = soldier_revolt;
    out["terms"] = terms;
    return result;
}
