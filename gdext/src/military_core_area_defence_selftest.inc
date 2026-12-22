// A defended cell is one position, whatever number of edges it is attacked
// from. Each case runs one day over many seeds so rounding cannot decide it.
struct AreaDefence {
    Sim sim;
    int target = cell_at(16, 10);
    std::vector<int> from;
    std::vector<MilitaryIntent> out;
    bool init(const MilitaryTerrainInput &t, uint64_t seed) {
        if (!sim.init(t, seed)) return false;
        for (int dir = 0; dir < 6; ++dir) from.push_back(sim.core._terrain.neighbors[target * 6 + dir]);
        for (int cell : from) sim.dg.cell_owner_slot[cell] = 0;
        sim.dg.cell_owner_slot[target] = 1;
        sim.dg.cell_population[target] = 0;
        sim.dg.day = sim.core._last_day = 3;
        return true;
    }
    int army(int country, int cell, int unit, int64_t heads) {
        const int slot = sim.core.create_army(country, cell);
        const int lot = sim.core.lot_find_or_create(MILITARY_LOT_ARMY, slot, country, unit, 256);
        sim.core._lots.count[lot] = heads;
        sim.core.refresh_army_cache(slot);
        return slot;
    }
    void garrison(int64_t heads) {
        const int lot = sim.core.lot_find_or_create(MILITARY_LOT_GARRISON, target, 1, 0, 256);
        sim.core._lots.count[lot] = heads;
        sim.dg.cell_population[target] = heads;
        sim.dg.cell_soldiers[target] = heads;
    }
    int attack(int side, int unit, int64_t heads) {
        const int slot = army(0, from[side], unit, heads);
        sim.core.open_engagement(from[side], target, slot, 1);
        return slot;
    }
    void run() { sim.dg.day = sim.core._last_day; sim.core.run_engagements(sim.dg, out); }
    int64_t progress(size_t edge) const { return sim.core._engagements[edge].progress_q16; }
};

bool test_area_defence(const MilitaryTerrainInput &t, std::string &report) {
    // Main force on one side, a feint on the other. The feint must not pull
    // the whole garrison away from the main attack.
    int64_t main_alone = 0, main_feint = 0, feint = 0, halves = 0, whole = 0;
    int64_t losses = 0, single_losses = 0;
    for (uint64_t seed = 1; seed <= 64; ++seed) {
        AreaDefence alone, split, twin, one;
        ST_CHECK(alone.init(t, seed) && split.init(t, seed) && twin.init(t, seed) && one.init(t, seed), "area defence fixture");
        for (auto *f : {&alone, &split, &twin, &one}) f->army(1, f->target, 0, 10000);
        split.attack(1, 0, 1000);          // opened first: used to claim every defender
        split.attack(0, 0, 9000);
        alone.attack(0, 0, 9000);
        twin.attack(0, 0, 5000);
        twin.attack(1, 0, 5000);
        one.attack(0, 0, 10000);
        for (auto *f : {&alone, &split, &twin, &one}) f->run();
        main_alone += alone.progress(0) - 32768;
        feint += split.progress(0) - 32768;
        main_feint += split.progress(1) - 32768;
        halves += twin.progress(0) - 32768; // same edge and draws as `whole`
        whole += one.progress(0) - 32768;
        losses += twin.sim.core._engagements[0].casualties_defender + twin.sim.core._engagements[1].casualties_defender;
        single_losses += one.sim.core._engagements[0].casualties_defender;
        ST_CHECK(10000 - twin.sim.core._armies.cached_headcount[0] ==
            twin.sim.core._engagements[0].casualties_defender + twin.sim.core._engagements[1].casualties_defender,
            "area defence losses are booked once across every edge");
    }
    const auto text = " alone=" + std::to_string(main_alone) + " main=" + std::to_string(main_feint) +
        " feint=" + std::to_string(feint) + " halves=" + std::to_string(halves) + " whole=" + std::to_string(whole) +
        " losses=" + std::to_string(losses) + "/" + std::to_string(single_losses);
    report += "Area defence:" + text + "\n";
    // 9000 against its 90% share of 10000 has the odds of 10000 against 10000
    // on the same edge and seeds. A 10% feint earns no flanking bonus.
    ST_CHECK(std::llabs(main_feint - whole) < 64, "a feint draws only its own share of the defence" + text);
    ST_CHECK(halves > whole && losses > single_losses / 2 && losses < single_losses * 2,
        "a pincer gains ground without multiplying the defence or its losses" + text);

    // One gunner in a column of a hundred lends one per cent, not the lot.
    int64_t column = 0, infantry = 0;
    for (uint64_t seed = 1; seed <= 64; ++seed) for (int guns : {0, 1}) {
        AreaDefence f;
        ST_CHECK(f.init(t, seed), "siege weight fixture");
        f.sim.core._terrain.settlement_tier[f.target] = 4;
        f.sim.core._catalog.units[2].fortification_ignore_q16 = MILITARY_Q16;
        f.sim.core._catalog.units[2].attack_q16 = MILITARY_Q16;
        f.army(1, f.target, 0, 100);
        f.attack(0, 0, 99);
        f.attack(0, guns ? 2 : 0, 1);
        f.run();
        (guns ? column : infantry) += f.progress(0) - 32768;
    }
    ST_CHECK(std::llabs(column - infantry) < 64 * 200, "siege guns weigh by their share of the column " +
        std::to_string(column) + "/" + std::to_string(infantry));
    return true;
}

bool test_garrison_defence(const MilitaryTerrainInput &t, std::string &report) {
    int64_t empty = 0, held = 0, dead = 0, captures = 0;
    for (uint64_t seed = 1; seed <= 64; ++seed) for (int64_t heads : {int64_t(0), int64_t(1000)}) {
        AreaDefence f;
        ST_CHECK(f.init(t, seed), "garrison defence fixture");
        if (heads) f.garrison(heads);
        f.attack(0, 0, 1000);
        f.run();
        (heads ? held : empty) += f.progress(0) - 32768;
        // A lost post marches out: its people board from the cell they held.
        int64_t left = f.sim.core.garrison_heads_at(f.target, 1), marched = 0, billed = 0, boarded = 0;
        for (size_t a = 0; a < f.sim.core._armies.active.size(); ++a)
            if (f.sim.core._armies.active[a] && f.sim.core._armies.owner_slot[a] == 1) marched += f.sim.core._armies.cached_headcount[a];
        for (const auto &row : f.out) {
            if (row.kind == MILITARY_INTENT_ARMY_EMBARK && row.cell == f.target) boarded += row.count;
            if (row.kind != MILITARY_INTENT_GARRISON_CASUALTY) continue;
            ST_CHECK(row.cell == f.target && row.country_a == handle_for(1), "garrison loss names its cell and country");
            billed += row.count;
        }
        const int64_t loss = heads - left - marched;
        captures += marched > 0;
        ST_CHECK(billed == loss && boarded == marched && loss == (heads ? f.sim.core._engagements[0].casualties_defender : 0),
            "garrison roster, edge and economic bill agree");
        dead += loss;
    }
    const auto text = " empty=" + std::to_string(empty) + " held=" + std::to_string(held) + " dead=" + std::to_string(dead) +
        " captures=" + std::to_string(captures);
    report += "Garrison defence:" + text + "\n";
    ST_CHECK(held < empty / 2 && dead > 0 && captures > 0, "a garrison resists, bleeds and withdraws" + text);
    // Surrounded: 40% die, 60% scatter into the population. Nobody vanishes.
    AreaDefence cut;
    ST_CHECK(cut.init(t, 7), "surrounded garrison fixture");
    for (auto &owner : cut.sim.dg.cell_owner_slot) if (owner == 1) owner = 0;
    cut.sim.dg.cell_owner_slot[cut.target] = 1;
    cut.garrison(100);
    cut.attack(0, 0, 1000);
    cut.sim.core.capture_cell(0, cut.sim.dg, cut.out);
    int64_t killed = 0, scattered = 0;
    for (const auto &row : cut.out) {
        if (row.kind == MILITARY_INTENT_GARRISON_CASUALTY) killed += row.count;
        if (row.kind == MILITARY_INTENT_DISCHARGE) scattered += row.count;
    }
    ST_CHECK(killed == 40 && scattered == 60 && !cut.sim.core.garrison_heads_at(cut.target, -1),
        "a surrounded garrison is settled in full " + std::to_string(killed) + "/" + std::to_string(scattered));
    // Trainees sit out; a formation attacking elsewhere lends half its heads.
    AreaDefence busy;
    ST_CHECK(busy.init(t, 7), "reduced defender fixture");
    busy.garrison(100);
    MilitaryTrainingOrder school;
    school.cell = busy.target; school.country_slot = 1; school.from_unit = 0; school.to_unit = 1; school.count = 30;
    busy.sim.core._training.push_back(school);
    const auto post = busy.sim.core.garrison_force(busy.target, 1);
    ST_CHECK(post.heads() == 70 && post.troops.attack == int64_t(70) * MILITARY_Q16 * 3 / 4 && post.troops.defence > post.troops.attack, "only trained soldiers man the walls");
    const int sortie = busy.army(1, busy.target, 0, 11);
    ST_CHECK(busy.sim.core.defending_heads(sortie, busy.target) == 11, "an idle formation defends in full");
    busy.sim.core.open_engagement(busy.target, busy.from[0], sortie, 0);
    ST_CHECK(busy.sim.core.defending_heads(sortie, busy.target) == 6, "a sortie leaves half at home");
    return true;
}
