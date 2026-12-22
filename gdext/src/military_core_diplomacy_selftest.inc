// Self-test covering bilateral diplomacy, opinion, open borders, non-aggression,
// Route-A alliance call-to-arms (with mutual-ally neutrality & Route-B metadata),
// trade embargo, bilateral/good-specific tariff multipliers, and PKMI round-trip.

bool test_diplomacy_and_opinion(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    if (!sim.init(t, 4242)) {
        report += "FAIL diplomacy: harness init\n";
        return false;
    }
    // Expand harness digest to 4 countries (slots 0, 1, 2, 3) so we can test
    // A(0), B(1), C(2 = mutual ally of A & B), D(3 = exclusive ally of A).
    sim.dg.country_handle.push_back(handle_for(3));
    sim.dg.country_cash.push_back(1000000000000ll);
    sim.dg.country_annual_revenue.push_back(100000 * MILITARY_MONEY_SCALE);
    sim.dg.country_tax_received.push_back(0);
    sim.dg.country_era.push_back(0);
    sim.dg.country_capital_cell.push_back(cell_at(24, 18));
    sim.core.ensure_country_slot(handle_for(3));
    for (int32_t r = 16; r <= 20; ++r) {
        for (int32_t c = 22; c <= 26; ++c) {
            sim.dg.cell_owner_slot[(size_t)cell_at(c, r)] = 3;
        }
    }
    // Give country 0 soldiers so war declarations succeed.
    sim.enlist_by_cell[(size_t)cell_at(4, 10)] = 200;
    if (!sim.step()) {
        report += "FAIL diplomacy: step 0\n";
        return false;
    }

    const uint64_t h0 = sim.dg.country_handle[0];
    const uint64_t h1 = sim.dg.country_handle[1];
    const uint64_t h2 = sim.dg.country_handle[2];
    const uint64_t h3 = sim.dg.country_handle[3];

    // 1. Boost dynamic opinion so treaty proposals are accepted deterministically.
    sim.core.adjust_dynamic_opinion(h1, h0, 80);
    sim.core.adjust_dynamic_opinion(h0, h1, 80);
    sim.core.adjust_dynamic_opinion(h2, h0, 80);
    sim.core.adjust_dynamic_opinion(h0, h2, 80);
    sim.core.adjust_dynamic_opinion(h2, h1, 90);
    sim.core.adjust_dynamic_opinion(h1, h2, 90);
    sim.core.adjust_dynamic_opinion(h3, h0, 80);
    sim.core.adjust_dynamic_opinion(h0, h3, 80);

    const DiplomacyOpinionBreakdown op10 = sim.core.compute_opinion(1, 0, sim.dg);
    ST_CHECK(op10.total > 20 && op10.dynamic_events == 80, "diplomacy: opinion breakdown tracks dynamic modifier");

    // 2. Open borders unlocks passable_for across foreign territory.
    const int32_t cell_c1 = cell_at(16, 10); // owned by slot 1 (col >= 14)
    ST_CHECK(sim.dg.cell_owner_slot[(size_t)cell_c1] == 1, "diplomacy: test cell belongs to slot 1");
    ST_CHECK(!sim.core.passable_for(cell_c1, 0, sim.dg), "diplomacy: foreign land blocked before open borders");
    {
        MilitaryCommand cmd;
        cmd.other = h1;
        cmd.count = 1;
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_OPEN_BORDERS, 0, cmd), "diplomacy: submit open borders 0<->1");
    }
    if (!sim.step()) { report += "FAIL diplomacy: step open borders\n"; return false; }
    ST_CHECK(sim.core.has_open_borders(0, 1), "diplomacy: open borders active 0<->1");
    ST_CHECK(sim.core.passable_for(cell_c1, 0, sim.dg), "diplomacy: foreign land passable with open borders");

    // Cancel open borders -> blocked again.
    {
        MilitaryCommand cmd;
        cmd.other = h1;
        cmd.count = 0;
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_OPEN_BORDERS, 0, cmd), "diplomacy: cancel open borders 0<->1");
    }
    if (!sim.step()) { report += "FAIL diplomacy: step cancel open borders\n"; return false; }
    ST_CHECK(!sim.core.has_open_borders(0, 1), "diplomacy: open borders cancelled");
    ST_CHECK(!sim.core.passable_for(cell_c1, 0, sim.dg), "diplomacy: foreign land blocked after cancel");

    // 3. Non-aggression pact blocks war declaration and imposes cooldown on breach.
    {
        MilitaryCommand cmd;
        cmd.other = h1;
        cmd.count = 1;
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_NON_AGGRESSION, 0, cmd), "diplomacy: submit NAP 0<->1");
    }
    if (!sim.step()) { report += "FAIL diplomacy: step NAP\n"; return false; }
    ST_CHECK(sim.core.non_aggression_active(0, 1, sim.day), "diplomacy: NAP active 0<->1");
    {
        MilitaryCommand war;
        war.other = h1;
        ST_CHECK(sim.submit(MCMD_WAR_DECLARE, 0, war), "diplomacy: submit war during NAP");
    }
    if (!sim.step()) { report += "FAIL diplomacy: step war blocked by NAP\n"; return false; }
    ST_CHECK(!sim.core.at_war(0, 1), "diplomacy: NAP prevents war declaration");

    // Break NAP -> still blocked by 1-year breach cooldown.
    {
        MilitaryCommand cmd;
        cmd.other = h1;
        cmd.count = 0;
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_NON_AGGRESSION, 0, cmd), "diplomacy: break NAP 0<->1");
    }
    if (!sim.step()) { report += "FAIL diplomacy: step break NAP\n"; return false; }
    ST_CHECK(sim.core.non_aggression_active(0, 1, sim.day), "diplomacy: NAP breach cooldown still active");

    // 4. Trade embargo & bilateral + good-specific tariff multipliers.
    {
        MilitaryCommand emb;
        emb.other = h1;
        emb.count = 1;
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_EMBARGO, 0, emb), "diplomacy: impose embargo 0->1");
        MilitaryCommand td;
        td.other = h1;
        td.value = 15000; // 1.5x
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_TARIFF_DEFAULT, 0, td), "diplomacy: set bilateral tariff 1.5x");
        MilitaryCommand tg;
        tg.other = h1;
        tg.count = 2;     // good 2
        tg.value = 30000; // 3.0x
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_TARIFF_GOOD, 0, tg), "diplomacy: set good-2 tariff 3.0x");
    }
    if (!sim.step()) { report += "FAIL diplomacy: step trade policy\n"; return false; }
    {
        const DiplomacyTradePolicySnapshot snap = sim.core.build_diplomacy_trade_policy();
        ST_CHECK(snap.is_embargoed(0, 1) && snap.is_embargoed(1, 0), "diplomacy: embargo blocks both directions in snapshot");
        ST_CHECK(snap.tariff_mult_bp(0, 1, 0) == 15000, "diplomacy: default bilateral tariff multiplier applied");
        ST_CHECK(snap.tariff_mult_bp(0, 1, 2) == 30000, "diplomacy: good-specific tariff override applied");
        ST_CHECK(snap.tariff_mult_bp(1, 0, 2) == 10000, "diplomacy: reverse direction remains 1.0x");
    }
    // Clear good override and lift embargo.
    {
        MilitaryCommand clr;
        clr.other = h1;
        clr.count = 2;
        clr.value = -1;
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_TARIFF_GOOD, 0, clr), "diplomacy: clear good-2 tariff");
        MilitaryCommand lift;
        lift.other = h1;
        lift.count = 0;
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_EMBARGO, 0, lift), "diplomacy: lift embargo 0->1");
    }
    if (!sim.step()) { report += "FAIL diplomacy: step clear trade policy\n"; return false; }
    {
        const DiplomacyTradePolicySnapshot snap = sim.core.build_diplomacy_trade_policy();
        ST_CHECK(!snap.is_embargoed(0, 1), "diplomacy: embargo lifted");
        ST_CHECK(snap.tariff_mult_bp(0, 1, 2) == 15000, "diplomacy: cleared good falls back to default 1.5x");
    }

    // 5. Alliance call-to-arms + mutual-ally neutrality + Route-B coalition metadata.
    // Form alliances: 0<->3 (exclusive ally of 0), 0<->2 and 1<->2 (2 is mutual ally of 0 and 1).
    {
        MilitaryCommand a03; a03.other = h3; a03.count = 1;
        MilitaryCommand a02; a02.other = h2; a02.count = 1;
        MilitaryCommand a12; a12.other = h2; a12.count = 1;
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_ALLIANCE, 0, a03), "diplomacy: form alliance 0<->3");
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_ALLIANCE, 0, a02), "diplomacy: form alliance 0<->2");
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_ALLIANCE, 1, a12), "diplomacy: form alliance 1<->2");
    }
    if (!sim.step()) { report += "FAIL diplomacy: step alliances\n"; return false; }
    ST_CHECK(sim.core.are_allies(0, 3) && sim.core.are_allies(0, 2) && sim.core.are_allies(1, 2),
             "diplomacy: all three alliances established");

    // Advance past NAP breach cooldown (use forced declaration to test alliance call-to-arms cleanly).
    {
        MilitaryCommand w;
        w.other = h1;
        ST_CHECK(sim.submit(MCMD_WAR_DECLARE_FORCED, 0, w), "diplomacy: 0 declares war on 1");
    }
    if (!sim.step()) { report += "FAIL diplomacy: step alliance war\n"; return false; }
    ST_CHECK(sim.core.at_war(0, 1), "diplomacy: direct war 0 vs 1 active");
    ST_CHECK(sim.core.at_war(3, 1), "diplomacy: exclusive ally 3 joins war against 1");
    ST_CHECK(!sim.core.at_war(2, 0) && !sim.core.at_war(2, 1),
             "diplomacy: mutual ally 2 stays neutral toward both 0 and 1");

    // Verify Route-B coalition metadata links the direct war and ally war.
    uint64_t lead_coalition = 0;
    int32_t lead_id = -1;
    bool ally_war_linked = false;
    for (const MilitaryWar &w : sim.core.wars()) {
        if (!w.active) continue;
        if (w.attacker_slot == 0 && w.defender_slot == 1) {
            lead_coalition = w.coalition_id;
            lead_id = w.id;
        }
    }
    for (const MilitaryWar &w : sim.core.wars()) {
        if (!w.active) continue;
        if (w.attacker_slot == 3 && w.defender_slot == 1 &&
            w.coalition_id == lead_coalition && lead_coalition != 0 &&
            w.lead_war_id == lead_id && w.join_reason == WAR_JOIN_ALLY_OFFENSIVE) {
            ally_war_linked = true;
        }
    }
    ST_CHECK(ally_war_linked, "diplomacy: Route-B coalition_id & lead_war_id link ally war");

    // 6. PKMI save / restore round-trip preserves diplomacy state & state_hash.
    const uint64_t hash_before = sim.core.state_hash();
    const std::vector<uint8_t> bytes = sim.core.encode();
    MilitaryCore restored;
    std::string restore_err;
    ST_CHECK(restored.configure(sim.core.catalog(), 4242, restore_err) && restored.set_terrain(t, restore_err) &&
             restored.restore(bytes.data(), bytes.size(), restore_err),
             "diplomacy: PKMI save/restore succeeds");
    ST_CHECK(restored.state_hash() == hash_before, "diplomacy: PKMI restore reproduces identical state_hash");
    ST_CHECK(restored.are_allies(0, 3) && restored.bilateral_tariff_default_bp(0, 1) == 15000,
             "diplomacy: PKMI restore preserves treaties & tariffs");
    return true;
}
