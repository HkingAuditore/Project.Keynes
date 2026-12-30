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
    AreaDefence captured, ceded;
    ST_CHECK(captured.init(t, 7) && ceded.init(t, 8), "occupation fixture");
    captured.garrison(6);
    captured.attack(0, 0, 1000);
    captured.sim.core.capture_cell(0, captured.sim.dg, captured.out);
    ceded.garrison(9);
    ceded.sim.core.on_cells_ceded_or_annexed({ceded.target}, 0);
    const auto inherited = ceded.sim.core.garrison_heads_at(ceded.target, 0);
    int64_t embarked = 0;
    for (const auto &intent : captured.out)
        if (intent.kind == MILITARY_INTENT_ARMY_EMBARK) embarked += intent.count;
    ST_CHECK(embarked == 0 && inherited == 0, "no independent recruits on loss or cession: embarked=" +
        std::to_string(embarked) + " inherited=" + std::to_string(inherited));
    AreaDefence annex;
    ST_CHECK(annex.init(t, 17), "annexation fixture");
    auto &core = annex.sim.core;
    const int away = annex.army(1, annex.from.front(), 0, 9);
    MilitaryCorps g;
    g.id = core._next_corps_id++; g.country = core.country_handle_for_slot(1);
    g.armies.push_back(core.army_handle(away));
    core._corps.push_back(g);
    core.demobilize_annexed(1, 0, annex.sim.dg);
    core.demobilize_annexed(1, 0, annex.sim.dg);
    ST_CHECK(core._corps.empty() && !core._armies.active[away] && core._lane_intents.size() == 1 &&
        core._lane_intents.front().kind == MILITARY_INTENT_ARMY_DISEMBARK && core._lane_intents.front().reserved &&
        core._lane_intents.front().count == 9 && core._lane_intents.front().source_id == g.armies.front(),
        "annexation demobilizes the overseas formation exactly once");
    // Regression: ceding a cell or annexing a country when the receiver already
    // holds the same garrison good must merge rows rather than emit duplicate
    // (holder_kind, holder, country_slot, good) keys that fail pkmi_stock_duplicate.
    {
        AreaDefence merge_cede;
        ST_CHECK(merge_cede.init(t, 19), "stock merge cession fixture");
        auto &mc = merge_cede.sim.core;
        const int32_t g_cell = merge_cede.target;
        mc.stock_add(MILITARY_LOT_GARRISON, g_cell, 0, 0, 100);
        mc.stock_add(MILITARY_LOT_GARRISON, g_cell, 1, 0, 250);
        mc._ledger_received = 350;
        mc.on_cells_ceded_or_annexed({g_cell}, 0);
        int64_t total_rows = 0;
        for (const auto &s : mc._stocks)
            if (s.holder_kind == MILITARY_LOT_GARRISON && s.holder == g_cell && s.good == 0) ++total_rows;
        ST_CHECK(total_rows == 1 && mc.stock_get(MILITARY_LOT_GARRISON, g_cell, 0, 0) == 350 &&
            mc.stock_get(MILITARY_LOT_GARRISON, g_cell, 1, 0) == 0,
            "ceded garrison stock merges duplicate country keys and conserves qty");
        const auto encoded = mc.encode();
        MilitaryCore restored;
        std::string restore_error;
        ST_CHECK(restored.configure(mc.catalog(), 19, restore_error) &&
            restored.set_terrain(t, restore_error) &&
            restored.restore(encoded.data(), encoded.size(), restore_error),
            "ceded merged stock restores without pkmi_stock_duplicate: " + restore_error);
    }
    {
        AreaDefence merge_annex;
        ST_CHECK(merge_annex.init(t, 23), "stock merge annexation fixture");
        auto &ma = merge_annex.sim.core;
        const int32_t g_cell = merge_annex.from.front();
        ma.stock_add(MILITARY_LOT_GARRISON, g_cell, 0, 0, 70);
        ma.stock_add(MILITARY_LOT_GARRISON, g_cell, 1, 0, 130);
        ma._ledger_received = 200;
        ma.demobilize_annexed(1, 0, merge_annex.sim.dg);
        int64_t total_rows = 0;
        for (const auto &s : ma._stocks)
            if (s.holder_kind == MILITARY_LOT_GARRISON && s.holder == g_cell && s.good == 0) ++total_rows;
        ST_CHECK(total_rows == 1 && ma.stock_get(MILITARY_LOT_GARRISON, g_cell, 0, 0) == 200 &&
            ma.stock_get(MILITARY_LOT_GARRISON, g_cell, 1, 0) == 0,
            "annexed garrison stock merges duplicate country keys and conserves qty");
        const auto encoded = ma.encode();
        MilitaryCore restored;
        std::string restore_error;
        ST_CHECK(restored.configure(ma.catalog(), 23, restore_error) &&
            restored.set_terrain(t, restore_error) &&
            restored.restore(encoded.data(), encoded.size(), restore_error),
            "annexed merged stock restores without pkmi_stock_duplicate: " + restore_error);
    }
    int64_t baseline = 0;
    for (uint64_t seed = 1; seed <= 64; ++seed) for (int64_t heads : {int64_t(0), int64_t(1000)}) {
        AreaDefence f;
        ST_CHECK(f.init(t, seed), "garrison defence fixture");
        // Keep settlement resistance fixed across the pair.
        if (heads) f.garrison(heads);
        f.sim.dg.cell_population[f.target] = 1000 + heads;
        f.sim.dg.cell_soldiers[f.target] = heads;
        f.attack(0, 0, 1000);
        f.run();
        if (!heads) baseline = f.progress(0);
        else ST_CHECK(f.progress(0) == baseline, "unattached personnel cannot change battle progress");
        ST_CHECK(f.sim.core.garrison_heads_at(f.target, 1) == heads &&
                 f.sim.core._engagements[0].casualties_defender == 0, "no local soldiers charged as defenders");
    }
    AreaDefence busy;
    ST_CHECK(busy.init(t, 7), "reduced defender fixture");
    const int sortie = busy.army(1, busy.target, 0, 11);
    ST_CHECK(busy.sim.core.defending_heads(sortie, busy.target) == 11, "an idle formation defends in full");
    busy.sim.core.open_engagement(busy.target, busy.from[0], sortie, 0);
    ST_CHECK(busy.sim.core.defending_heads(sortie, busy.target) == 6, "a sortie leaves half at home");
    return true;
}
