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
    return true;
}
