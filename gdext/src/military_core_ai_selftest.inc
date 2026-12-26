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
        for (const auto &front : sim.core._fronts) ordered |= front.orders[0] != 0 || front.orders[1] != 0;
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
