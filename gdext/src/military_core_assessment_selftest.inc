// The published outlook of a front: right about the outcome, silent about what
// the country cannot see, and without effect on the world.
bool test_front_assessment(const MilitaryTerrainInput &t, std::string &report) {
    struct Case { int64_t ours, theirs; int landform; int tier; int order; const char *name; };
    const Case cases[] = {
        {900, 300, 4, 0, 2, "3:1 plain"}, {600, 300, 4, 0, 2, "2:1 plain"}, {900, 300, 6, 0, 1, "3:1 hills"},
        {600, 250, 4, 2, 2, "town"}, {450, 300, 4, 0, 1, "1.5:1 plain"},
    };
    int64_t inside = 0, fights = 0;
    std::string table;
    for (const auto &c : cases) {
        int64_t hit = 0, days = 0;
        int32_t low = 0, high = 0;
        for (uint64_t seed = 1; seed <= 60; ++seed) {
            AreaDefence f;
            ST_CHECK(f.init(t, seed), "assessment fixture " + f.sim.error);
            auto &core = f.sim.core;
            for (auto &owner : f.sim.dg.cell_owner_slot) owner = -1;
            f.sim.dg.cell_owner_slot[f.from[0]] = 0;
            f.sim.dg.cell_owner_slot[f.target] = 1;
            core._terrain.landform[f.target] = uint8_t(c.landform);
            core._terrain.settlement_tier[f.target] = uint8_t(c.tier);
            f.army(1, f.target, 0, c.theirs);
            MilitaryWar war;
            war.id = 1; war.active = 1; war.start_day = -100; war.attacker_slot = 0; war.defender_slot = 1;
            war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
            core._wars.push_back(war);
            const int a = f.army(0, f.from[0], 0, c.ours);
            MilitaryCorps group;
            group.id = core._next_corps_id++; group.country = handle_for(0); group.quotas = {0, int32_t(c.ours)};
            group.armies = {core.army_handle(a)};
            core._corps.push_back(group);
            core._last_digest = f.sim.dg;
            std::vector<MilitaryIntent> out;
            core._front_recompute = 1;
            core.run_wars(f.sim.dg, out);
            ST_CHECK(core._fronts.size() == 1, "assessment front");
            core._corps[0].front = core._fronts[0].id;
            core._fronts[0].orders[0] = uint8_t(c.order);
            core._armies.stance[a] = c.order == 2 ? MILITARY_STANCE_ASSAULT : MILITARY_STANCE_ADVANCE;
            const auto before = core.encode();
            const auto view = core.assess_front(core._fronts[0], 0, core.military_sight(0));
            ST_CHECK(core.encode() == before && view.target_cell == f.target && view.enemy_heads_min == c.theirs &&
                view.own_heads == c.ours && view.enemy_known == FRONT_ENEMY_SEEN && view.attacking && view.days_min > 0,
                std::string("outlook names the target and the seen garrison, touching nothing: ") + c.name);
            low = view.days_min; high = view.days_max < 0 ? 365 : view.days_max;
            const int32_t crossing = core.route_days(a, {f.target});
            ST_CHECK(crossing == (c.landform == 6 ? 7 : 3), "rough ground takes longer to reach");
            // Fight on until the ground is taken; a broken attack starts over.
            int64_t day = 0;
            while (core.controller_of(f.target) != 0 && day < 400) {
                ++day;
                core._last_day = f.sim.dg.day = 3 + day;
                if (day < crossing) continue; // still on the way
                if (core._armies.engagement[a] < 0) core.open_engagement(f.from[0], f.target, a, 1);
                core.run_engagements(f.sim.dg, f.out);
            }
            ++fights;
            days += day;
            hit += day >= low && day <= high;
        }
        inside += hit;
        table += std::string(" ") + c.name + "=" + std::to_string(low) + "-" + std::to_string(high) + "d mean " +
            std::to_string(days / 60) + " in " + std::to_string(hit) + "/60;";
    }
    report += "Front outlook:" + table + "\n";
    ST_CHECK(inside * 100 >= fights * 80, "four outcomes in five fall inside the published range:" + table);

    // Before a war: the same troops can break into open ground, not into a city.
    for (int tier : {0, 4}) {
        AreaDefence f;
        ST_CHECK(f.init(t, 9), "invasion fixture");
        auto &core = f.sim.core;
        for (auto &owner : f.sim.dg.cell_owner_slot) owner = -1;
        f.sim.dg.cell_owner_slot[f.from[0]] = 0;
        f.sim.dg.cell_owner_slot[f.target] = 1;
        core._terrain.settlement_tier[f.target] = uint8_t(tier);
        f.army(0, f.from[0], 0, 160);
        f.army(1, f.target, 0, 80);
        core._last_digest = f.sim.dg;
        const auto before = core.encode();
        const int32_t odds = core.invasion_odds_bp(0, 1);
        ST_CHECK((tier ? odds > 0 && odds < 5000 : odds > 5500) && core.invasion_odds_bp(0, 2) == 0 && core.encode() == before,
            "odds of a break-in at tier " + std::to_string(tier) + ": " + std::to_string(odds));
    }

    // Sight. Two enemy cells, only one of them visible to the player.
    AreaDefence f;
    ST_CHECK(f.init(t, 5), "sight fixture");
    auto &core = f.sim.core;
    for (auto &owner : f.sim.dg.cell_owner_slot) owner = 1;
    f.sim.dg.cell_owner_slot[f.from[0]] = 0;
    MilitaryWar war;
    war.id = 1; war.active = 1; war.attacker_slot = 0; war.defender_slot = 1;
    war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
    core._wars.push_back(war);
    f.army(1, f.target, 0, 300);
    const int32_t hidden_cell = core._terrain.neighbors[f.from[0] * 6 + 1] == f.target ? core._terrain.neighbors[f.from[0] * 6 + 2] : core._terrain.neighbors[f.from[0] * 6 + 1];
    const int lurking = f.army(1, hidden_cell, 0, 100);
    std::vector<MilitaryIntent> out;
    core._front_recompute = 1;
    core.run_wars(f.sim.dg, out);
    core._last_digest = f.sim.dg;
    std::vector<uint8_t> explored(t.cell_count, 1), visible(t.cell_count, 0);
    visible[f.from[0]] = visible[f.target] = 1;
    core.set_exploration_view(0, explored.data(), explored.size(), 3, 1, &visible);
    const auto look = [&] {
        auto copy = core;
        copy.prepare_front_assessments(0);
        const auto &a = copy._fronts.front().assessment;
        std::vector<int64_t> row{a.own_heads, a.own_engaged, a.enemy_heads_min, a.enemy_known, a.verdict, a.attacking,
            a.target_cell, a.days_min, a.days_max, a.share_bp};
        for (const auto &factor : a.factors) { row.push_back(factor.code); row.push_back(factor.effect_bp); row.push_back(factor.side); }
        return row;
    };
    const auto first = look();
    ST_CHECK(first[2] == 300 && first[3] == FRONT_ENEMY_PARTIAL, "part of the enemy line is out of sight");
    core._lots.count[military_lot_head(core, MILITARY_LOT_ARMY, lurking)] = 99999;
    core.refresh_army_cache(lurking);
    ST_CHECK(look() == first, "an unseen army changes nothing that is published");
    const auto outlook = [&] {
        auto copy = core;
        copy._cell_controller[f.from[0]] = 0;
        copy.prepare_neighbor_outlooks(0);
        std::vector<int64_t> row;
        for (const auto &view : copy._neighbor_outlooks)
            for (int64_t value : {int64_t(view.slot), view.enemy_heads_min, int64_t(view.enemy_known), int64_t(view.verdict)}) row.push_back(value);
        return row;
    };
    const auto calm = outlook();
    ST_CHECK(calm.size() == 4 && calm[0] == 1 && calm[1] == 300 && calm[2] == FRONT_ENEMY_PARTIAL && calm[3] == FRONT_WEAK,
        "before a war only the troops in sight are counted");
    core._lots.count[military_lot_head(core, MILITARY_LOT_ARMY, lurking)] = 7;
    core.refresh_army_cache(lurking);
    ST_CHECK(outlook() == calm, "an unseen army changes no outlook");
    visible.assign(t.cell_count, 0);
    core.set_exploration_view(0, explored.data(), explored.size(), 3, 2, &visible);
    const auto blind = look();
    ST_CHECK(blind[2] == 0 && blind[3] == FRONT_ENEMY_HIDDEN && blind[4] == FRONT_UNKNOWN && blind[6] == -1 && blind[7] == -1 && blind[8] == -1,
        "no sight, no verdict and no days");
    ST_CHECK(outlook().empty(), "a country out of sight is not judged at all");
    return true;
}
