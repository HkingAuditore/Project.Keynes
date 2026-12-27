// Included once by military_core_selftest.cpp.
// How long one cell takes at 6:4 strength, with the daily order of the real
// settlement: front, corps orders, march, engagement, front push.
bool test_front_pace(const MilitaryTerrainInput &t, std::string &report) {
    std::vector<int64_t> days, early, late;
    for (uint64_t seed = 1; seed <= 60; ++seed) {
        AreaDefence f;
        if (!f.init(t, seed)) { report += "FAIL pace fixture " + f.sim.error + "\n"; return false; }
        auto &core = f.sim.core;
        for (auto &owner : f.sim.dg.cell_owner_slot) owner = -1;
        f.sim.dg.cell_owner_slot[f.from[0]] = 0;
        f.sim.dg.cell_owner_slot[f.target] = 1;
        core._terrain.landform[f.target] = 4;
        core._terrain.settlement_tier[f.target] = 0;
        f.army(1, f.target, 0, 600);
        MilitaryWar war;
        war.id = 1; war.active = 1; war.start_day = -100; war.attacker_slot = 0; war.defender_slot = 1;
        war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
        core._wars.push_back(war);
        const int army = f.army(0, f.from[0], 0, 900);
        MilitaryCorps group;
        group.id = core._next_corps_id++; group.country = handle_for(0); group.quotas = {0, 900};
        group.armies = {core.army_handle(army)};
        core._corps.push_back(group);
        core._last_digest = f.sim.dg;
        std::vector<MilitaryIntent> out;
        core._front_recompute = 1;
        core.sync_fronts(f.sim.dg, true);
        if (core._fronts.size() != 1) { report += "FAIL pace front\n"; return false; }
        // Start with an intact, stationary garrison before the first clash.
        core._fronts[0].orders[1] = 0;
        core._corps[0].front = core._fronts[0].id;
        core._fronts[0].orders[0] = 1;
        const auto view = core.assess_front(core._fronts[0], 0, core.military_sight(0));
        early.push_back(view.days_min);
        late.push_back(view.days_max < 0 ? 365 : view.days_max);
        int64_t day = 0;
        while (core.controller_of(f.target) != 0 && day < 365) {
            ++day;
            f.sim.dg.day = core._last_day = 3 + day;
            core._last_digest = f.sim.dg;
            out.clear();
            core.sync_fronts(f.sim.dg, true);
            if (!core._corps.empty()) core.prepare_corps_orders(core._corps[0], f.sim.dg);
            core.run_movement(f.sim.dg);
            core.run_engagements(f.sim.dg, out);
            core.run_wars(f.sim.dg, out);
        }
        days.push_back(day);
    }
    int64_t inside = 0;
    for (size_t i = 0; i < days.size(); ++i) inside += days[i] >= early[i] && days[i] <= late[i];
    std::sort(days.begin(), days.end());
    std::sort(early.begin(), early.end());
    std::sort(late.begin(), late.end());
    const std::string measured = "median " + std::to_string(days[30]) + "d p10 " + std::to_string(days[6]) + " p90 " +
        std::to_string(days[54]) + ", forecast " + std::to_string(early[30]) + "-" + std::to_string(late[30]) +
        "d holds " + std::to_string(inside) + "/60";
    report += "Front pace 6:4: " + measured + "\n";
    ST_CHECK(days[30] >= 15 && days[30] <= 25, "one cell at 6:4 takes 15 to 25 days: " + measured);
    ST_CHECK(inside * 100 >= 60 * 80, "the forecast follows the front rules: " + measured);
    return true;
}
