bool test_mobilization(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 1772, make_catalog(2000)), "mobilization: two independent budgets");
    const int post = cell_at(5, 12), foreign = cell_at(24, 12);
    sim.record_lot(post, 0);
    MilitaryCommand standing;
    standing.value = 20;
    ST_CHECK(sim.submit(MCMD_FORCE_SET_TARGET, 0, standing), "twenty standing personnel");
    auto other = sim;
    other.record_lot(foreign, 0);
    ST_STEP(sim, 13); ST_STEP(other, 13);
    const auto &p = sim.core._policies[0];
    ST_CHECK(sim.core.country_soldiers(0) == 20 && p.per_soldier_cost == 1 && p.per_soldier_cost == other.core._policies[0].per_soldier_cost,
        "foreign barracks do not change our personnel estimate: " + std::to_string(p.per_soldier_cost) +
        " versus " + std::to_string(other.core._policies[0].per_soldier_cost));
    sim.core._policies[0].spend_upkeep_30 = 6000;
    sim.core.update_force_targets(sim.dg);
    ST_CHECK(p.per_soldier_cost == 10, "only settled national repairs enter the estimate");
    MilitaryCommand order;
    for (int64_t invalid : {-1LL, 4LL, 4294967296LL}) {
        order.count = invalid;
        ST_CHECK(!sim.submit(MCMD_SET_MOBILIZATION, 0, order) && sim.error == "command_bad_mobilization",
            "invalid mobilization never enters the sealed queue");
    }
    order.count = 3;
    ST_CHECK(sim.submit(MCMD_SET_MOBILIZATION, 0, order) && !p.mobilization,
        "queue does not mobilize immediately");
    auto cold = sim;
    const auto pending = sim.core.encode();
    ST_CHECK(cold.core.restore(pending.data(), pending.size(), cold.error), "pending mobilization restores");
    ST_STEP(sim, 14);
    ST_CHECK(p.effective_target == 40 && p.standing_target == 20 && sim.core.country_soldiers(0) == 20,
        "mobilization raises demand, not soldiers");
    ST_STEP(sim, 19); ST_STEP(cold, 19);
    ST_CHECK(sim.core.state_hash() == cold.core.state_hash() && sim.core.country_soldiers(0) == 40 &&
        sim.enlist_by_cell[post] == 40 && sim.dg.cell_unemployed[post] == 160,
        "mobilized posts debit the labor pool once after cold load");
    auto bad = sim.core;
    bad._policies[0].mobilization = 4;
    auto bytes = bad.encode();
    const auto hash = sim.core.state_hash();
    ST_CHECK(!sim.core.restore(bytes.data(), bytes.size(), sim.error) && sim.core.state_hash() == hash,
        "bad policy refuses atomic installation");
    bad = sim.core; order.count = -1; order.op = MCMD_SET_MOBILIZATION;
    bad._pending.push_back(order); bytes = bad.encode();
    ST_CHECK(!sim.core.restore(bytes.data(), bytes.size(), sim.error) && sim.core.state_hash() == hash,
        "bad queued order refuses atomic installation");
    order.count = 0;
    ST_CHECK(sim.submit(MCMD_SET_MOBILIZATION, 0, order), "stand down");
    ST_STEP(sim, 31);
    ST_CHECK(sim.core.country_soldiers(0) == 20 && sim.enlist_by_cell[post] == 20 &&
        sim.dg.cell_unemployed[post] == 180 && !sim.core._policies[0].demobilizing,
        "standing target restored without duplicate labor refunds");
    MilitaryCommand group, war, treaty;
    group.ints = {0, 40}; group.longs = {65};
    order.count = 3; war.other = handle_for(2);
    ST_CHECK(sim.submit(MCMD_CORPS_CREATE, 0, group) && sim.submit(MCMD_SET_MOBILIZATION, 0, order) &&
        sim.submit(MCMD_WAR_DECLARE, 0, war), "same-day wartime posture and corps");
    war.other = handle_for(1);
    ST_CHECK(sim.submit(MCMD_WAR_DECLARE, 0, war), "second independent conflict");
    ST_STEP(sim, 44);
    ST_CHECK(sim.core.country_soldiers(0) == 40 && sim.enlist_by_cell[post] == 1 && sim.core._policies[0].wartime,
        "39 soldiers in the field and one mandatory local reserve");
    treaty.other = sim.core.war_between(0, 2);
    ST_CHECK(sim.submit(MCMD_PEACE_PROPOSE, 0, treaty), "end first conflict");
    ST_STEP(sim, 45);
    ST_CHECK(sim.core._policies[0].mobilization == 3 && sim.core.at_war(0, 1), "no premature stand-down");
    treaty.other = sim.core.war_between(0, 1);
    ST_CHECK(sim.submit(MCMD_PEACE_PROPOSE, 0, treaty), "end final conflict");
    ST_STEP(sim, 46);
    ST_CHECK(!sim.core._policies[0].mobilization && sim.core._policies[0].demobilizing &&
        !sim.core._corps.front().returns.empty(), "last peace orders surplus personnel home");
    auto branch = sim;
    bytes = sim.core.encode();
    ST_CHECK(branch.core.restore(bytes.data(), bytes.size(), branch.error), "restore outstanding field return");
    while (sim.day < 62) {
        ST_CHECK(sim.step() && branch.step() && sim.core.state_hash() == branch.core.state_hash(),
            "demobilization replay follows the same receipts");
    }
    ST_CHECK(sim.core.country_soldiers(0) == 20 && sim.dg.cell_unemployed[post] == 180 &&
        sim.core._corps.front().quotas == group.ints && sim.enlist_by_cell[post] == 0 && !sim.max_abs_reconcile,
        "stand-down preserves establishment, refunds surplus labor exactly once and never reboards it");
    return true;
}
