// Long AI run: building up, declaring and fighting on its own.
bool test_ai(const MilitaryTerrainInput &t, std::string &report, uint64_t &hash_out, std::string &stats) {
    Sim sim;
    // Cannon are equipment of a corps, not a troop type.
    MilitaryCatalog catalog = make_catalog();
    catalog.units.pop_back();
    MilitaryGear cannon;
    cannon.id = "cannon";
    cannon.gun = 1;
    cannon.category = 0;
    cannon.unlock_bit = 0;
    cannon.per_100 = 5 * MILITARY_GOODS_SCALE;
    cannon.attack_q16 = MILITARY_Q16 * 3;
    cannon.defense_q16 = MILITARY_Q16;
    cannon.fort_ignore_q16 = MILITARY_Q16 / 2;
    catalog.gear = {cannon};
    ST_CHECK(sim.init(t, 4242, std::move(catalog)), "ai sim init");
    sim.dg.country_soldier_living_cost = {50000, 50000, 50000};
    // Revenue so the peace budget buys ~400 / ~250 / ~40 soldiers.
    const int64_t per_soldier = 65000;   // 1.3 x living cost
    sim.dg.country_annual_revenue = {400 * per_soldier * 365 * 10000 / 800, 250 * per_soldier * 365 * 10000 / 800,
                                     40 * per_soldier * 365 * 10000 / 800};
    for (int32_t s = 0; s < 3; ++s) sim.core.set_ai_country(s, true);
    bool deployed = false, ordered = false, objective = false;
    for (int day = 1; day <= 1500; ++day) {
        ST_STEP(sim, day);
        for (const auto &group : sim.core._corps) {
            if (!group.front || group.armies.empty()) continue;
            deployed = true;
            for (auto handle : group.armies) {
                int32_t slot = -1;
                if (!sim.core.resolve_army(handle, slot) || sim.core._armies.area_id[slot] >= 0) {
                    ST_CHECK(false, "AI may not bypass fronts through legacy area missions");
                }
            }
        }
        for (const auto &front : sim.core._fronts) ordered |= front.orders[0] != 1 || front.orders[1] != 1;
        for (const auto &war : sim.core._wars) objective |= war.aims[0].kind == MPEACE_CEDE_CELL;
    }
    ST_CHECK(objective, "AI declares a concrete border claim");
    ST_CHECK(deployed && ordered, "AI deploys staffed corps and sets standing front orders");
    const MilitaryCore &c = sim.core;
    bool modes = true, configs = true;
    for (int32_t s = 0; s < 3; ++s) {
        modes = modes && c.policies()[(size_t)s].target_mode == 1 && c.policies()[(size_t)s].effective_target > 0;
        int64_t trained_quota = 0;
        int32_t gun_bp = 0;
        for (const auto &group : c._corps) if (group.country == handle_for(s) && !group.closing) {
            for (size_t i = 0; i < group.quotas.size(); i += 2) if (group.quotas[i] == 1) trained_quota += group.quotas[i + 1];
            for (size_t i = 0; i < group.mix.size(); i += 2) gun_bp = std::max(gun_bp, group.mix[i + 1]);
        }
        // Only country 1 knows cannon; each fields what it can equip.
        for (const auto &group : c._corps) configs = configs && group.quotas.size() <= 2;
        configs = configs && trained_quota > 0 && (gun_bp > 0) == (s == 1) && gun_bp < 2500;
    }
    ST_CHECK(modes, "AI set BUDGET force targets for every country");
    ST_CHECK(configs, "every AI keeps an establishment of trained troops, guns only where unlocked");
    int64_t trained[3] = {};
    for (size_t i = 0; i < c._lots.active.size(); ++i)
        if (c._lots.active[i] && c._lots.unit_type[i] != c.catalog().militia_unit) trained[c._lots.country_slot[i]] += c._lots.count[i];
    ST_CHECK(trained[0] > 0 && trained[1] > 0, "AI trains regulars without national shares: " + std::to_string(trained[0]) + "/" + std::to_string(trained[1]));
    int32_t barracks = 0;
    for (const MilitaryCellState &st : c.cell_states()) barracks += st.barracks_count[0];
    ST_CHECK(barracks > 0 && c.country_soldiers(0) > 0, "AI built barracks and recruited");
    // The upkeep bill is per country, so its `disrepair` verdict has to stay
    // inside that country. Two things are checked, because the old writer broke
    // both at once by walking every cell state inside the per-country loop:
    //  - a flagged cell must actually hold a state building. `upkeep` is only
    //    ever charged for standing barracks / fortification / college, so a flag
    //    on an empty cell is a bill with no building behind it.
    //  - the flag may only appear on cells the billing country owns.
    {
        bool scope_ok = true;
        for (const MilitaryCellState &st : c.cell_states()) {
            if (st.disrepair == 0) continue;
            bool has_building = st.fort_tier >= 0 || st.college_tier >= 0;
            for (int32_t tier = 0; tier < MILITARY_STATE_BARRACKS_TIERS && !has_building; ++tier)
                has_building = st.barracks_count[tier] > 0;
            if (!has_building) { scope_ok = false; break; }
            if (st.cell < 0 || (size_t)st.cell >= sim.dg.cell_owner_slot.size()) { scope_ok = false; break; }
            if (sim.dg.cell_owner_slot[(size_t)st.cell] < 0) { scope_ok = false; break; }
        }
        ST_CHECK(scope_ok, "disrepair only marks cells that hold a state building");
    }
    // The cache is a derived read, so a rebuild that disagrees with the ledger
    // would already have been counted here.
    ST_CHECK(c.report().state_cache_repairs == 0 && c.report().state_ledger_unmapped == 0 &&
                 c.report().state_role_mismatch == 0,
             "state building cache tracks the ledger with no divergence");
    int32_t wars = 0, ended = 0;
    for (const MilitaryWar &w : c.wars()) {
        ++wars;
        if (!w.active) ++ended;
    }
    char buf[256];
    std::snprintf(buf, sizeof(buf),
                  "ai: day=%lld soldiers=[%lld,%lld,%lld] targets=[%lld,%lld,%lld] barracks=%d wars=%d ended=%d "
                  "armies=%d events=%zu reconcile_max=%lld\n",
                  (long long)sim.day, (long long)c.country_soldiers(0), (long long)c.country_soldiers(1),
                  (long long)c.country_soldiers(2), (long long)c.policies()[0].effective_target,
                  (long long)c.policies()[1].effective_target, (long long)c.policies()[2].effective_target, barracks,
                  wars, ended, c.report().armies_active, c.events_after(0, 100000).size(),
                  (long long)sim.max_abs_reconcile);
    stats = buf;
    if (sim.first_leak_day >= 0)
        stats += "first_leak_day=" + std::to_string(sim.first_leak_day) + " events=" + sim.first_leak_events + "\n";
    ST_CHECK(sim.max_abs_reconcile == 0, "ledger reconcile_delta == 0 in AI soak | " + stats);
    hash_out = c.state_hash();
    return true;
}

// Non-adjacent AI countries separated by unclaimed land declare war when in
// diplomatic contact range and reachable, pick a valid outer-border claim,
// and refuse when blocked or out of contact range.
bool test_ai_non_adjacent_war(const MilitaryTerrainInput &t, std::string &report) {
    auto setup = [&](int32_t cap0, int32_t cap1, bool wall, Sim &sim) -> bool {
        if (!sim.init(t, 4343)) return false;
        sim.dg.cell_owner_slot.assign((size_t)t.cell_count, -1);
        sim.dg.cell_owner_slot[(size_t)cap0] = 0;
        sim.dg.cell_owner_slot[(size_t)cap1] = 1;
        sim.dg.country_capital_cell = {cap0, cap1, -1};
        sim.dg.country_handle = {handle_for(0), handle_for(1), 0};
        sim.dg.country_annual_revenue = {100000 * MILITARY_MONEY_SCALE, 10000 * MILITARY_MONEY_SCALE, 0};
        sim.dg.country_cash = {1000000 * MILITARY_MONEY_SCALE, 100000 * MILITARY_MONEY_SCALE, 0};
        sim.dg.cell_population.assign((size_t)t.cell_count, 100);
        sim.dg.cell_population[(size_t)cap0] = 1000;
        sim.dg.cell_population[(size_t)cap1] = 100;
        if (wall) {
            for (int32_t row = 0; row < kH; ++row) {
                sim.core._terrain.cover[(size_t)cell_at(0, row)] = 2;  // seal west wrap
                sim.core._terrain.cover[(size_t)cell_at(10, row)] = 2; // seal east path
            }
        }
        const int32_t lot = sim.core.lot_find_or_create(MILITARY_LOT_GARRISON, cap0, 0, 0, 256);
        if (lot < 0) return false;
        sim.core._lots.count[(size_t)lot] = 100;
        sim.core._last_digest = sim.dg;
        sim.core.set_ai_country(0, true);
        sim.core._last_day = 30;
        sim.dg.day = 30;
        sim.core._ai_next_decision_day[0] = 30;
        return true;
    };

    // 1. Reachable across unclaimed land within contact range => declares war.
    {
        Sim sim;
        ST_CHECK(setup(cell_at(4, 12), cell_at(12, 12), false, sim), "non-adj setup reachable");
        ST_CHECK(sim.core.cell_distance(cell_at(4, 12), cell_at(12, 12)) <= 24, "non-adj within contact range");
        ST_CHECK(sim.core.invasion_odds_bp(0, 1) == 0, "invasion_odds_bp remains 0 without shared border");
        std::vector<MilitaryIntent> intents;
        sim.core.run_country_ai(sim.dg, intents);
        bool declared = false;
        for (const auto &cmd : sim.core._pending) {
            if (cmd.op == MCMD_WAR_DECLARE && cmd.other == handle_for(1)) {
                declared = true;
                ST_CHECK(cmd.count == MPEACE_CEDE_CELL && cmd.value == cell_at(12, 12),
                         "non-adj war claims reachable enemy outer border cell");
            }
        }
        ST_CHECK(declared, "non-adj reachable AI declares war across unclaimed land");
    }

    // 2. Blocked by an impassable wall => does not declare war.
    {
        Sim sim;
        ST_CHECK(setup(cell_at(4, 12), cell_at(12, 12), true, sim), "non-adj setup walled");
        std::vector<MilitaryIntent> intents;
        sim.core.run_country_ai(sim.dg, intents);
        bool declared = false;
        for (const auto &cmd : sim.core._pending)
            declared |= cmd.op == MCMD_WAR_DECLARE;
        ST_CHECK(!declared, "non-adj blocked AI does not declare war");
    }

    // 3. Beyond diplomatic contact range (> 24) => does not declare war.
    {
        const MilitaryTerrainInput wide = make_hex_terrain(60, 24);
        const int32_t c0 = 12 * 60 + 2;
        const int32_t c1 = 12 * 60 + 30;
        Sim sim;
        ST_CHECK(sim.init(wide, 4344), "non-adj setup far");
        sim.dg.cell_owner_slot.assign((size_t)wide.cell_count, -1);
        sim.dg.cell_owner_slot[(size_t)c0] = 0;
        sim.dg.cell_owner_slot[(size_t)c1] = 1;
        sim.dg.country_capital_cell = {c0, c1, -1};
        sim.dg.country_handle = {handle_for(0), handle_for(1), 0};
        sim.dg.country_annual_revenue = {100000 * MILITARY_MONEY_SCALE, 10000 * MILITARY_MONEY_SCALE, 0};
        sim.dg.country_cash = {1000000 * MILITARY_MONEY_SCALE, 100000 * MILITARY_MONEY_SCALE, 0};
        sim.dg.cell_population.assign((size_t)wide.cell_count, 100);
        sim.dg.cell_population[(size_t)c0] = 1000;
        sim.dg.cell_population[(size_t)c1] = 100;
        const int32_t lot = sim.core.lot_find_or_create(MILITARY_LOT_GARRISON, c0, 0, 0, 256);
        ST_CHECK(lot >= 0, "non-adj far lot");
        sim.core._lots.count[(size_t)lot] = 100;
        sim.core._last_digest = sim.dg;
        sim.core.set_ai_country(0, true);
        sim.core._last_day = 30;
        sim.dg.day = 30;
        sim.core._ai_next_decision_day[0] = 30;
        ST_CHECK(sim.core.cell_distance(c0, c1) > 24, "non-adj beyond contact range");
        std::vector<MilitaryIntent> intents;
        sim.core.run_country_ai(sim.dg, intents);
        bool declared = false;
        for (const auto &cmd : sim.core._pending)
            declared |= cmd.op == MCMD_WAR_DECLARE;
        ST_CHECK(!declared, "non-adj out-of-range AI does not declare war");
    }
    return true;
}
