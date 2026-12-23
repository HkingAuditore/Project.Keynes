// An attacked country does not wait for its monthly review.
bool test_ai_reaction(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 5150), "reaction fixture");
    auto &core = sim.core;
    const int64_t per_soldier = 65000;
    sim.dg.country_soldier_living_cost = {50000, 50000, 50000};
    sim.dg.country_annual_revenue.assign(3, 300 * per_soldier * 365 * 10000 / 800);
    core.set_ai_country(1, true);
    core._truces.push_back({0, 1, 60});
    core._truces.push_back({1, 2, 100000}); // it has nobody of its own to attack
    // Through the day-59 review, while the truce still binds: the victim has
    // nobody to attack and will not meet again for a month.
    ST_STEP(sim, 60);
    core._truces.erase(core._truces.begin(), core._truces.end() - 1);
    const auto organised = [&](const MilitaryCore &world) {
        int64_t heads = 0;
        for (const auto &group : world._corps) if (group.country == handle_for(1) && !group.closing)
            for (size_t i = 1; i < group.quotas.size(); i += 2) heads += group.quotas[i];
        return heads;
    };
    ST_CHECK(organised(core) > 0 && core.country_soldiers(1) > 0, "a peaceful AI keeps an establishment");
    // Attack it in the first half of its monthly cycle, long before the next review.
    ST_CHECK(core._ai_next_decision_day[1] - core.last_day() >= 28, "the review is weeks away");
    ST_CHECK(!core.at_war(1, 0) && !core.at_war(1, 2), "the victim is at peace");
    MilitaryCommand declare;
    declare.other = handle_for(1);
    ST_CHECK(sim.submit(MCMD_WAR_DECLARE_FORCED, 0, declare), "surprise attack " + sim.error);
    for (int i = 0; i < 3 && !core.at_war(0, 1); ++i) ST_STEP(sim, sim.day + 1);
    ST_CHECK(core.at_war(0, 1), "the attack took effect");
    ST_CHECK(core._ai_next_decision_day[1] == core.last_day() + 1, "the alarm sets tomorrow as decision day");
    auto cold = sim;
    const auto bytes = core.encode();
    ST_CHECK(cold.core.restore(bytes.data(), bytes.size(), cold.error), "alarm restores " + cold.error);
    ST_STEP(sim, sim.day + 1);
    ST_STEP(cold, sim.day);
    bool acted = false, declared = false;
    for (const auto &cmd : core._pending) if (cmd.country == handle_for(1)) {
        acted |= cmd.op == MCMD_CORPS_ASSIGN_FRONT || cmd.op == MCMD_SET_MOBILIZATION || cmd.op == MCMD_CORPS_CREATE;
        declared |= cmd.op == MCMD_WAR_DECLARE;
    }
    ST_CHECK(acted && !declared, "one day after the attack it mobilises and posts troops, and starts no war of its own");
    ST_CHECK(core.encode() == cold.core.encode(), "a loaded world reacts on the same day");
    const int64_t end = core.last_day() + 40;
    for (int64_t reviewed = core.last_day(); core.last_day() < end;) {
        const int64_t due = core._ai_next_decision_day[1];
        ST_CHECK(due > core.last_day() && due <= reviewed + 7, "at war it reviews at least every seven days");
        ST_STEP(sim, sim.day + 1);
        if (core.last_day() == due) reviewed = due;
    }
    return true;
}
