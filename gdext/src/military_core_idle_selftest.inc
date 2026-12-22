// --- 1. peaceful empty world
bool test_idle(const MilitaryTerrainInput &t, std::string &report) {
    MilitaryCore core;
    std::string error;
    ST_CHECK(core.configure(make_catalog(), 11, error) && core.set_terrain(t, error), "configure + terrain");
    bool any = false;
    for (int64_t d = 0; d < 60; ++d) any = any || core.should_run(d);
    ST_CHECK(!any, "peaceful empty world: should_run false for 60 days");
    // Registered countries with no target, no AI, no armies: off-cadence days idle.
    MilitaryCore core2;
    core2.configure(make_catalog(), 11, error);
    core2.set_terrain(t, error);
    for (int32_t s = 0; s < 3; ++s) core2.ensure_country_slot(handle_for(s));
    ST_CHECK(!core2.should_run(1) && !core2.should_run(7), "peaceful registered world idle off the 5-day cadence");
    core2._policies[0].paid.back().payroll = 50;
    ST_CHECK(core2.should_run(1), "last payment expires on a quiet calendar day");
    core2.reconcile_receipts({});
    ST_CHECK(!core2.should_run(2), "empty military ledger returns to idle");
    return true;
}

// Economy owns construction. A decision on D must leave the core on D so
// a checkpoint cannot drop an unpublished request between D and D+1.
bool test_ai_construction_boundary(const MilitaryTerrainInput &terrain, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(terrain, 4242), "AI construction checkpoint fixture");
    sim.dg.country_annual_revenue[0] = 365000000;
    sim.dg.country_soldier_living_cost[0] = 50000;
    MilitaryCommand target; target.value = 50;
    ST_CHECK(sim.submit(MCMD_FORCE_SET_TARGET, 0, target), "initial target for AI review");
    ST_STEP(sim, 29);
    sim.core.set_ai_country(0, true);
    ST_STEP(sim, 31);
    const auto requests = [](const Sim &run) {
        std::vector<int32_t> cells;
        for (const auto &intent : run.last) if (intent.kind == MILITARY_INTENT_STATE_BUILD &&
            intent.country_a == handle_for(0) && intent.count == 0) cells.push_back(intent.cell);
        return cells;
    };
    const auto on_review = requests(sim);
    ST_CHECK(sim.lots.empty() && sim.scheduled_construction.size() == 1 &&
        sim.scheduled_construction.front().effective_day == 31, "no free standing lot on AI admission");
    const auto bytes = sim.core.encode();
    auto cold = sim;
    MilitaryCore fresh;
    ST_CHECK(fresh.configure(make_catalog(), 4242, cold.error) && fresh.set_terrain(terrain, cold.error) &&
        fresh.restore(bytes.data(), bytes.size(), cold.error), "AI day 30 restores: " + cold.error);
    cold.core = std::move(fresh);
    ST_STEP(sim, 32);
    ST_STEP(cold, 32);
    ST_CHECK(requests(sim) == requests(cold) && sim.core.encode() == cold.core.encode(),
        "first day after AI checkpoint matches: live requests=" + std::to_string(requests(sim).size()) +
        " restored=" + std::to_string(requests(cold).size()));
    ST_CHECK(sim.lots.size() == 1 && cold.lots.size() == 1 && sim.lots.front().ready_day == 36 &&
        cold.lots.front().ready_day == 36, "economy confirms one schedule on D31 in both runs");
    ST_CHECK(on_review.size() == 1 && on_review.front() >= 0 && requests(sim).empty(),
        "one index-zero order on review day, none reissued tomorrow");
    return true;
}

// Militia requires its unlock technology; without built/scheduled barracks the
// first local posts must come from a real corps order.
bool test_ai_local_muster(const MilitaryTerrainInput &terrain, std::string &report) {
    auto catalog = make_catalog();
    catalog.units[0].unlock_bit = 0;
    catalog.state_buildings[0].unlock_bit = 1;
    catalog.unlock_count = 2;
    Sim sim;
    ST_CHECK(sim.init(terrain, 4243, catalog), "local muster fixture");
    sim.dg.country_unlock_bits[0] = 1;
    sim.dg.country_soldier_living_cost[0] = 1000;
    sim.dg.country_annual_revenue[0] = 25000 * 365;
    for (int64_t &price : sim.dg.market_price) price = 500;
    ST_STEP(sim, 30);
    sim.core.set_ai_country(0, true);
    const auto home = sim.dg.country_capital_cell[0];
    for (int mode = 0; mode < 10; ++mode) {
        auto bad = sim;
        if (mode == 0) bad.dg.country_cash[0] = 0;
        if (mode == 1) bad.dg.country_annual_revenue[0] = 0;
        if (mode == 2) bad.dg.cell_population[home] = 5;
        if (mode == 3) bad.dg.country_annual_revenue[0] = 6000 * 365;
        if (mode == 4) bad.core.cell_state(home, true)->paused = 1;
        if (mode == 5) bad.core._policies[0].levy_enabled = 0;
        if (mode == 6) bad.dg.country_capital_cell[0] = -1;
        if (mode == 7) bad.dg.country_unlock_bits[0] = 0;
        if (mode == 8) bad.lots.push_back({home, 0, 0, 1});
        if (mode == 9) {
            bad.core.cell_state(home, true)->construction_building[0] = 0;
            bad.core.cell_state(home, true)->construction_done_day[0] = 40;
        }
        ST_STEP(bad, 32);
        ST_CHECK(bad.core._corps.empty(), "no unauthorized militia establishment: " + std::to_string(mode));
    }
    ST_STEP(sim, 31);
    ST_CHECK(sim.core._corps.empty() && !sim.core.country_soldiers(0), "review cannot grant troops");
    auto cold = sim;
    const auto wire = sim.core.encode();
    ST_CHECK(cold.core.restore(wire.data(), wire.size(), cold.error), "sealed AI muster restores");
    ST_STEP(sim, 32);
    const auto party = sim.core._corps.empty() ? std::vector<int32_t>() : sim.core._corps[0].quotas;
    // Five heads per hundred residents, whatever the alarm budget would allow.
    const int64_t most = std::accumulate(sim.dg.cell_population.begin(), sim.dg.cell_population.end(), int64_t(0),
        [&, i = size_t(0)](int64_t sum, int64_t people) mutable { return sum + (sim.dg.cell_owner_slot[i++] == 0 ? people : 0); }) / 20;
    ST_CHECK(sim.core._corps.size() == 1 && sim.core._corps[0].country == handle_for(0) && party.size() == 2 && party[0] == 0 &&
        party[1] >= 1 && party[1] < std::max<int64_t>(most, 3) && !sim.core.country_soldiers(0),
        "one paid militia party within budget and population, no free recruits: " + std::to_string(party.size() > 1 ? party[1] : 0) + "/" + std::to_string(most));
    ST_STEP(sim, 62); ST_STEP(cold, 62);
    ST_CHECK(sim.core._corps.size() == 1 && sim.core.country_soldiers(0) == party[1] + 1 &&
        sim.core.encode() == cold.core.encode() && sim.core.state_hash() == cold.core.state_hash(),
        "next review neither duplicates the party nor changes replay");
    return true;
}
