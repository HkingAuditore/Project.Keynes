// Self-test covering bilateral diplomacy, opinion, open borders, non-aggression,
// Route-A alliance call-to-arms (with mutual-ally neutrality & Route-B metadata),
// trade embargo, bilateral/good-specific tariff multipliers, and PKMI round-trip.

// Marks opponents as AI without letting their own agenda disturb the case.
void answer_as_ai(MilitaryCore &core, int32_t first, int32_t last) {
    for (int32_t slot = first; slot <= last; ++slot) {
        core.set_ai_country(slot, true);
        core._ai_next_decision_day[(size_t)slot] = 1000000;
    }
}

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
    answer_as_ai(sim.core, 1, 3);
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
    ST_CHECK(sim.core.nap_treaty_active(0, 1, sim.day), "diplomacy: NAP active 0<->1");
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
    ST_CHECK(!sim.core.nap_treaty_active(0, 1, sim.day) &&
                 sim.core.war_eligibility(0, 1, sim.day).barrier == DIPLO_WAR_NAP_COOLDOWN,
             "diplomacy: a broken NAP is no treaty but still blocks war");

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
    // 4b. Independent import vs export bilateral tariffs (default + per-good).
    {
        MilitaryCommand exp_def;
        exp_def.other = h1;
        exp_def.count = DIPLO_TARIFF_EXPORT;
        exp_def.value = 5000;
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_TARIFF_DEFAULT, 0, exp_def), "diplomacy: set export default 0.5x");
        MilitaryCommand imp_g;
        imp_g.other = h1;
        imp_g.count = 4;
        imp_g.value = 20000;
        imp_g.ints.push_back(DIPLO_TARIFF_IMPORT);
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_TARIFF_GOOD, 0, imp_g), "diplomacy: set good-4 import 2.0x");
        MilitaryCommand exp_g;
        exp_g.other = h1;
        exp_g.count = 4;
        exp_g.value = 0;
        exp_g.ints.push_back(DIPLO_TARIFF_EXPORT);
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_TARIFF_GOOD, 0, exp_g), "diplomacy: set good-4 export 0.0x");
    }
    if (!sim.step()) { report += "FAIL diplomacy: step split import/export tariff\n"; return false; }
    {
        const DiplomacyTradePolicySnapshot snap = sim.core.build_diplomacy_trade_policy();
        ST_CHECK(snap.import_tariff_mult_bp(0, 1, 0) == 15000, "diplomacy: import default stays 1.5x");
        ST_CHECK(snap.export_tariff_mult_bp(0, 1, 0) == 5000, "diplomacy: export default updated to 0.5x");
        ST_CHECK(snap.import_tariff_mult_bp(0, 1, 4) == 20000, "diplomacy: good-4 import override is 2.0x");
        ST_CHECK(snap.export_tariff_mult_bp(0, 1, 4) == 0, "diplomacy: good-4 export override is 0.0x");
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

    {
        MilitaryCore preview = sim.core;
        auto calls = preview.war_call_candidates(0, 1, sim.day + 1);
        ST_CHECK(calls.size() == 1 && calls.front() == std::make_pair(3, false),
                 "war preview: only exclusive attacking ally is called");
        auto &partner = preview.ensure_diplo_treaty(h0, h3);
        partner.alliance = 0;
        partner.defensive_pact = 1;
        ST_CHECK(preview.war_call_candidates(0, 1, sim.day + 1).empty(),
                 "war preview: defensive pact does not support aggression");
        calls = preview.war_call_candidates(1, 0, sim.day + 1);
        ST_CHECK(calls.size() == 1 && calls.front() == std::make_pair(3, true),
                 "war preview: defender can call a defensive pact partner");
        preview.ensure_diplo_treaty(h1, h3).nap_cooldown_until = sim.day + 5;
        ST_CHECK(preview.war_call_candidates(1, 0, sim.day + 1).empty(),
                 "war preview: cooldown prevents joining");
    }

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

// Rules that a player can probe repeatedly: cooldown edges, tariff cycling,
// skipped days, fallen countries, receipts and damaged saves.
bool test_diplomacy_rules(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 777), "diplomacy rules: harness");
    answer_as_ai(sim.core, 1, 2);
    sim.enlist_by_cell[(size_t)cell_at(4, 10)] = 200;
    ST_CHECK(sim.step(), "diplomacy rules: opening day");
    const uint64_t h0 = handle_for(0), h1 = handle_for(1), h2 = handle_for(2);
    int64_t sequence = 0;
    const auto order = [&](uint16_t op, int64_t count, int64_t value) {
        MilitaryCommand cmd;
        cmd.other = h1; cmd.count = count; cmd.value = value; cmd.longs = {++sequence};
        return sim.submit(op, 0, cmd) && sim.step();
    };
    const auto receipt = [&](const char *name, bool ok, const char *reason) {
        const auto rows = sim.core.take_player_command_rejections();
        return rows.size() == 1 && std::string(rows[0].command) == name && rows[0].caller_sequence == sequence &&
            rows[0].ok == ok && std::string(rows[0].reason) == reason;
    };
    const auto memory = [&](uint64_t from, uint64_t to) {
        const auto *row = sim.core.find_diplo_directed(from, to);
        return row ? row->opinion_dynamic_x100 : 0;
    };

    // Tariffs: the relation follows the rate in force, not the path to it.
    const int32_t start = sim.core.compute_opinion(1, 0, sim.dg).trade_and_tariff;
    for (int32_t round = 0; round < 6; ++round)
        for (int64_t bp : {12500, 15000, 10000}) {
            ST_CHECK(order(MCMD_DIPLOMACY_TARIFF_DEFAULT, 0, bp), "diplomacy rules: tariff order");
            ST_CHECK(receipt("diplomacy.tariff_default", true, "ok"), "diplomacy rules: tariff receipt keeps the player's sequence");
        }
    ST_CHECK(memory(h1, h0) == 0 && sim.core.compute_opinion(1, 0, sim.dg).trade_and_tariff == start,
        "diplomacy rules: cycling a tariff earns nothing");
    ST_CHECK(order(MCMD_DIPLOMACY_TARIFF_DEFAULT, 0, 0) &&
        sim.core.compute_opinion(1, 0, sim.dg).trade_and_tariff == 10, "diplomacy rules: duty-free trade is welcome");
    ST_CHECK(order(MCMD_DIPLOMACY_TARIFF_GOOD, 2, 50000) &&
        sim.core.compute_opinion(1, 0, sim.dg).trade_and_tariff == -2, "diplomacy rules: one punitive good voids the bonus");
    for (int64_t good = 3; good < 20; ++good)
        ST_CHECK(order(MCMD_DIPLOMACY_TARIFF_GOOD, good, 50000), "diplomacy rules: punitive good");
    ST_CHECK(sim.core.compute_opinion(1, 0, sim.dg).trade_and_tariff == -20, "diplomacy rules: tariff penalty is capped");
    sim.core._diplo_directed.clear();
    sim.core.take_player_command_rejections();

    // Alliance: leaving it bars war for 180 days, to the day.
    sim.core.adjust_dynamic_opinion(h1, h0, 100);
    ST_CHECK(order(MCMD_DIPLOMACY_ALLIANCE, 1, 0) && sim.core.are_allies(0, 1) &&
        receipt("diplomacy.alliance", true, "ok"), "diplomacy rules: alliance signed and answered");
    const int32_t before = memory(h1, h0);
    ST_CHECK(order(MCMD_DIPLOMACY_ALLIANCE, 0, 0) && !sim.core.are_allies(0, 1), "diplomacy rules: alliance left");
    ST_CHECK(memory(h1, h0) == before - DIPLOMACY_DYNAMIC_DECAY - 30 * DIPLOMACY_DYNAMIC_SCALE,
        "diplomacy rules: leaving costs 30 opinion");
    const int64_t until = sim.core.alliance_cooldown_until(0, 1);
    ST_CHECK(until == sim.core.last_day() + 180 &&
        sim.core.war_eligibility(0, 1, until - 1).barrier == DIPLO_WAR_ALLIANCE_COOLDOWN &&
        sim.core.war_eligibility(1, 0, until - 1).until_day == until &&
        sim.core.war_eligibility(0, 1, until).barrier == DIPLO_WAR_ALLOWED,
        "diplomacy rules: alliance cooldown binds both sides until its last day");
    sim.core.take_player_command_rejections();
    ST_CHECK(order(MCMD_WAR_DECLARE, 0, 0) && !sim.core.at_war(0, 1) &&
        receipt("military.war.declare", false, "war_alliance_cooldown"), "diplomacy rules: refused war is explained");
    {
        // Embargoing an ally must not be a cheaper way out.
        auto world = sim.core;
        auto &tr = world.ensure_diplo_treaty(h0, h1);
        tr.alliance = 1; tr.alliance_cooldown_until = -1;
        world._diplo_directed.clear();
        MilitaryCommand embargo;
        embargo.op = MCMD_DIPLOMACY_EMBARGO; embargo.country = h0; embargo.other = h1; embargo.count = 1;
        world.apply_diplomacy_command(embargo, sim.day);
        ST_CHECK(!world.are_allies(0, 1) && world.alliance_cooldown_until(0, 1) == sim.day + 180 &&
            world.find_diplo_directed(h1, h0)->opinion_dynamic_x100 == -5000 &&
            world.take_player_command_rejections().empty(),
            "diplomacy rules: embargo leaves the alliance at full price, silently for internal orders");
    }

    // A broken pact must not count as goodwill.
    {
        auto world = sim.core;
        auto &tr = world.ensure_diplo_treaty(h0, h1);
        const auto goodwill = [&] {
            for (const auto &factor : world.evaluate_treaty_acceptance(0, 1, DIPLO_TREATY_ALLIANCE, sim.dg).factors)
                if (std::string(factor.code) == "non_aggression") return factor.delta;
            return 0;
        };
        tr.non_aggression = 1; tr.non_aggression_until = sim.day + 100;
        ST_CHECK(goodwill() == 15, "diplomacy rules: a pact in force helps an alliance");
        tr.non_aggression = 0; tr.non_aggression_until = -1; tr.nap_cooldown_until = sim.day + 100;
        ST_CHECK(goodwill() == 0, "diplomacy rules: a broken pact does not");
        const auto near = world.neighbour_slots(0, sim.dg);
        ST_CHECK(world.compute_opinion(1, 0, sim.dg, &near).total == world.compute_opinion(1, 0, sim.dg).total &&
            world.compute_opinion(0, 1, sim.dg, &near).total == world.compute_opinion(0, 1, sim.dg).total &&
            world.compute_opinion(0, 2, sim.dg, &near).total == world.compute_opinion(0, 2, sim.dg).total,
            "diplomacy rules: shared border scan changes no opinion");
    }

    // Skipping idle days and running them must agree.
    {
        auto daily = sim.core, skipped = sim.core;
        const int64_t from = sim.core.last_day();
        for (int64_t day = from + 1; day <= from + 40; ++day) daily.run_diplomacy_daily(day, day - 1, sim.dg);
        skipped.run_diplomacy_daily(from + 40, from, sim.dg);
        ST_CHECK(daily.state_hash() == skipped.state_hash() &&
            daily.find_diplo_directed(h1, h0)->opinion_dynamic_x100 != memory(h1, h0),
            "diplomacy rules: memory fades by calendar, not by executed steps");
        auto dg = sim.dg;
        dg.country_handle[1] = 0;
        skipped.ensure_diplo_treaty(h0, h2);
        skipped.run_diplomacy_daily(from + 41, from + 40, dg);
        ST_CHECK(!skipped.find_diplo_treaty(h0, h1) && !skipped.find_diplo_directed(h1, h0) &&
            skipped.find_diplo_treaty(h0, h2), "diplomacy rules: a fallen country leaves no relations");
    }

    // Saves: new state survives; damaged or outdated sections install nothing.
    {
        MilitaryCommand pending;
        pending.other = h1; pending.value = 9000; pending.longs = {99};
        ST_CHECK(sim.submit(MCMD_DIPLOMACY_TARIFF_DEFAULT, 0, pending), "diplomacy rules: order waiting in the save");
        const auto good = sim.core.encode();
        const auto original = sim.core.state_hash();
        MilitaryCore cold;
        ST_CHECK(cold.configure(sim.core.catalog(), 777, sim.error) && cold.set_terrain(t, sim.error) &&
            cold.restore(good.data(), good.size(), sim.error) && cold.state_hash() == original &&
            cold.encode() == good && cold.alliance_cooldown_until(0, 1) == until,
            "diplomacy rules: cooldown and waiting order round-trip");
        const auto refused = [&](const auto &damage, const char *reason) {
            auto world = sim.core;
            damage(world);
            const auto bytes = world.encode();
            return !cold.restore(bytes.data(), bytes.size(), sim.error) && sim.error == reason &&
                cold.state_hash() == original;
        };
        const char *invalid = "pkmi_diplomacy_invalid";
        ST_CHECK(refused([](auto &w) { w._diplo_treaties.push_back(w._diplo_treaties.front()); }, invalid),
            "diplomacy rules: duplicate treaty refused");
        ST_CHECK(refused([](auto &w) { w._diplo_treaties.front().handle_b += uint64_t(1) << 40; }, invalid),
            "diplomacy rules: unknown country refused");
        ST_CHECK(refused([](auto &w) { w._diplo_treaties.front().alliance = 1; }, invalid),
            "diplomacy rules: ally in cooldown refused");
        ST_CHECK(refused([](auto &w) { w._diplo_directed.front().tariff_default_bp = 50001; }, invalid),
            "diplomacy rules: impossible tariff refused");
        ST_CHECK(refused([](auto &w) { w._pending.back().longs = {1, 2}; }, "pkmi_bad_pending_receipt"),
            "diplomacy rules: malformed receipt refused");
        // The section starts with its schema byte; section_length is a u32
        // behind the u16 id, so scan for the one header that spans to the end.
        auto old = good;
        size_t at = 0;
        for (size_t i = 0; i + 6 < old.size(); ++i) {
            const uint32_t id = old[i] | uint32_t(old[i + 1]) << 8;
            uint32_t size = 0;
            for (int k = 0; k < 4; ++k) size |= uint32_t(old[i + 2 + (size_t)k]) << (8 * k);
            if (id == 29 && i + 6 + size + 6 == old.size()) at = i + 6;
        }
        ST_CHECK(at && old[at] == DIPLOMACY_SCHEMA, "diplomacy rules: schema byte located");
        old[at] = DIPLOMACY_SCHEMA - 1;
        ST_CHECK(!cold.restore(old.data(), old.size(), sim.error) && sim.error == invalid &&
            cold.state_hash() == original, "diplomacy rules: older schemas are refused");
        MilitaryCore live = sim.core;
        std::vector<MilitaryIntent> a, b;
        for (int64_t day = sim.day; day < sim.day + 8; ++day) {
            sim.dg.day = day; a.clear(); b.clear();
            ST_CHECK(live.step_day(day, sim.dg, {}, a, sim.error) && cold.step_day(day, sim.dg, {}, b, sim.error) &&
                live.state_hash() == cold.state_hash(), "diplomacy rules: cold load stays on the live timeline");
        }
        const auto rows = cold.take_player_command_rejections();
        ST_CHECK(rows.size() == 1 && rows[0].caller_sequence == 99 && rows[0].ok,
            "diplomacy rules: a restored order still answers its player");
    }

    // 7. Defensive pact, trade agreement, reputation, and bilateral trade table.
    {
        auto world = sim.core;
        world._diplo_treaties.clear();
        world._diplo_directed.clear();
        world._diplo_reputations.clear();
        world._diplo_payments.clear();
        world._diplo_proposals.clear();
        world.adjust_dynamic_opinion(h1, h0, 80);

        // Trade agreement caps bilateral tariff in snapshot and penalizes reputation on breach.
        const int64_t wday = world.last_day();
        MilitaryCommand ta;
        ta.op = MCMD_DIPLOMACY_TRADE_AGREEMENT; ta.country = h0; ta.other = h1; ta.count = 1;
        ta.effective_day = wday;
        ST_CHECK(world.submit(ta, sim.error), "diplomacy trade: submit trade agreement");
        world.apply_due_commands(wday);
        ST_CHECK(world.has_trade_agreement(0, 1, wday), "diplomacy trade: trade agreement signed");
        const auto pol = world.build_diplomacy_trade_policy();
        ST_CHECK(pol.tariff_mult_bp(0, 1, 0) <= DIPLOMACY_TRADE_AGREEMENT_TARIFF_BP &&
                 pol.tariff_mult_bp(1, 0, 0) <= DIPLOMACY_TRADE_AGREEMENT_TARIFF_BP,
                 "diplomacy trade: trade agreement enforces preferential tariff cap");
        ta.count = 0;
        world.apply_diplomacy_command(ta, wday);
        ST_CHECK(!world.has_trade_agreement(0, 1, wday) && world.country_reputation(h0) < 0,
                 "diplomacy trade: breaking trade agreement lowers reputation");

        // Defensive pact blocks war and drops reputation when broken.
        world._diplo_reputations.clear();
        world.adjust_dynamic_opinion(h1, h0, 80);
        MilitaryCommand dp;
        dp.op = MCMD_DIPLOMACY_DEFENSIVE_PACT; dp.country = h0; dp.other = h1; dp.count = 1;
        dp.effective_day = wday;
        ST_CHECK(world.submit(dp, sim.error), "diplomacy trade: submit defensive pact");
        world.apply_due_commands(wday);
        ST_CHECK(world.has_defensive_pact(0, 1) &&
                 world.war_eligibility(0, 1, wday).barrier == DIPLO_WAR_DEFENSIVE_PACT,
                 "diplomacy trade: defensive pact signed and bars war");
        dp.count = 0;
        world.apply_diplomacy_command(dp, wday);
        ST_CHECK(!world.has_defensive_pact(0, 1) && world.country_reputation(h0) < 0 &&
                 world.war_eligibility(0, 1, wday).barrier == DIPLO_WAR_DEFENSIVE_COOLDOWN,
                 "diplomacy trade: breaking defensive pact triggers cooldown and reputation penalty");

        // Bilateral trade table valuation & refusal checks.
        world._diplo_treaties.clear();
        world._diplo_directed.clear();
        world._diplo_reputations.clear();
        world.adjust_dynamic_opinion(h1, h0, 40);
        int32_t target_cell = -1;
        const int32_t cap1 = sim.dg.country_capital_cell.size() > 1 ? sim.dg.country_capital_cell[1] : -1;
        for (size_t c = 0; c < sim.dg.cell_owner_slot.size(); ++c) {
            if (sim.dg.cell_owner_slot[c] == 1 && (int32_t)c != cap1) { target_cell = (int32_t)c; break; }
        }
        ST_CHECK(target_cell >= 0, "diplomacy trade: found non-capital cell");
        // Refuses capital cell.
        if (cap1 >= 0) {
            const auto ev_cap = world.evaluate_trade_offer(0, 1, {{DIPLO_ITEM_CELL, 1, cap1, 0}}, sim.dg);
            ST_CHECK(!ev_cap.valid && std::string(ev_cap.reason) == "trade_cell_is_capital",
                     "diplomacy trade: capital cell refused");
        }
        // Refuses both-sides cash.
        const auto ev_both = world.evaluate_trade_offer(0, 1,
            {{DIPLO_ITEM_CASH, 0, 0, MILITARY_MONEY_SCALE * 10}, {DIPLO_ITEM_CASH, 1, 0, MILITARY_MONEY_SCALE * 5}}, sim.dg);
        ST_CHECK(!ev_both.valid && std::string(ev_both.reason) == "trade_both_sides_cash",
                 "diplomacy trade: both-sides cash refused");
        // Cash-for-cell balance quote makes AI accept.
        const auto ev_probe = world.evaluate_trade_offer(0, 1, {{DIPLO_ITEM_CELL, 1, target_cell, 0}}, sim.dg);
        ST_CHECK(ev_probe.valid && !ev_probe.accepted && ev_probe.cash_to_balance > 0,
                 "diplomacy trade: unbalanced cell demand quotes cash_to_balance");
        std::vector<DiplomacyTradeItem> balanced = {
            {DIPLO_ITEM_CASH, 0, 0, ev_probe.cash_to_balance},
            {DIPLO_ITEM_CELL, 1, target_cell, 0},
        };
        const auto ev_ok = world.evaluate_trade_offer(0, 1, balanced, sim.dg);
        ST_CHECK(ev_ok.valid && ev_ok.accepted && ev_ok.net_score >= 0,
                 "diplomacy trade: balanced cash-for-cell offer accepted");

        // Opinion too low refuses trade talks.
        world.adjust_dynamic_opinion(h1, h0, -150);
        const auto ev_hostile = world.evaluate_trade_offer(0, 1, balanced, sim.dg);
        ST_CHECK(ev_hostile.valid && !ev_hostile.accepted && std::string(ev_hostile.reason) == "opinion_too_low",
                 "diplomacy trade: hostile opinion refuses trade");

        // Commit bundle emits territory transfer intent and survives PKMI round-trip with pending trade payment.
        world._diplo_directed.clear();
        world.adjust_dynamic_opinion(h1, h0, 40);
        world._last_digest = sim.dg;
        if (world._last_digest.country_cash.size() > 0)
            world._last_digest.country_cash[0] = std::max(world._last_digest.country_cash[0], ev_probe.cash_to_balance * 2);
        MilitaryCommand tr_cmd;
        tr_cmd.op = MCMD_DIPLOMACY_TRADE_PROPOSE;
        tr_cmd.country = h0;
        tr_cmd.other = h1;
        tr_cmd.value = 1234;
        ST_CHECK(MilitaryCore::encode_trade_items(balanced, tr_cmd.ints, tr_cmd.longs), "diplomacy trade: encode items");
        tr_cmd.effective_day = wday;
        {
            auto offer = tr_cmd;
            auto ally = world;
            ally.take_player_command_rejections();
            std::vector<DiplomacyTradeItem> bundle = {{DIPLO_ITEM_TREATY, 0, DIPLO_TREATY_ALLIANCE, 0}};
            const auto quote = ally.evaluate_trade_offer(0, 1, bundle, sim.dg);
            ST_CHECK(quote.valid && quote.cash_to_balance > 0, "diplomacy trade: alliance requires cash");
            bundle.push_back({DIPLO_ITEM_CASH, 0, 0, quote.cash_to_balance});
            ST_CHECK(ally.evaluate_trade_offer(0, 1, bundle, sim.dg).accepted &&
                     MilitaryCore::encode_trade_items(bundle, offer.ints, offer.longs),
                     "diplomacy trade: alliance plus cash preview accepted");
            auto bad = offer;
            bad.longs.pop_back();
            ST_CHECK(!ally.submit(bad, sim.error) && sim.error == "trade_bad_arguments",
                     "diplomacy trade: reject missing amount before queueing");
            bad = offer;
            bad.other = h0;
            ST_CHECK(!ally.submit(bad, sim.error) && sim.error == "command_country_unknown",
                     "diplomacy trade: reject self as target");
            bad = offer;
            bad.value = -1;
            ST_CHECK(!ally.submit(bad, sim.error) && sim.error == "trade_bad_arguments",
                     "diplomacy trade: reject negative caller sequence");
            MilitaryCommand reply;
            reply.op = MCMD_DIPLOMACY_RESPOND;
            reply.effective_day = wday;
            reply.country = h1; reply.army = h0; reply.other = 1; reply.count = 1;
            reply.value = DIPLO_PROPOSE_TRADE;
            ST_CHECK(ally.validate_command(reply, sim.error), "diplomacy trade: allow trade envoy response");
            ++reply.value;
            ST_CHECK(!ally.validate_command(reply, sim.error) && sim.error == "command_bad_response",
                     "diplomacy trade: reject unknown envoy response kind");
            ST_CHECK(ally.submit(offer, sim.error), "diplomacy trade: submit paid alliance");
            const auto queued = ally.encode();
            auto broken = ally;
            broken._pending.back().longs.pop_back();
            const auto corrupt = broken.encode();
            ST_CHECK(!ally.restore(corrupt.data(), corrupt.size(), sim.error) && sim.error == "pkmi_bad_pending_trade" &&
                     ally.encode() == queued, "diplomacy trade: reject malformed pending trade atomically");
            ST_CHECK(ally.restore(queued.data(), queued.size(), sim.error) && ally.encode() == queued,
                     "diplomacy trade: pending alliance survives save before execution");
            ally._last_digest = world._last_digest;
            ally._last_digest.country_cash[0] = quote.cash_to_balance;
            ally.apply_due_commands(wday);
            ST_CHECK(!ally.are_allies(0, 1) && ally._diplo_payments.size() == 1 &&
                     ally._diplo_payments.front().amount == quote.cash_to_balance,
                     "diplomacy trade: alliance waits for payment");
            MilitaryIntentReceipt payment;
            payment.source_id = ally._diplo_payments.front().source();
            payment.kind = MILITARY_INTENT_TRANSFER_CASH;
            payment.country_handle = h0;
            payment.ok = true;
            auto unpaid = ally;
            payment.committed_amount = quote.cash_to_balance - 1;
            unpaid.settle_diplomacy_payment(payment);
            ST_CHECK(!unpaid.are_allies(0, 1) && unpaid._diplo_payments.empty(),
                     "diplomacy trade: partial payment cannot sign alliance");
            payment.committed_amount = quote.cash_to_balance;
            ally.settle_diplomacy_payment(payment);
            const auto answers = ally.take_player_command_rejections();
            ST_CHECK(ally.are_allies(0, 1) && answers.size() == 1 && answers.front().ok &&
                     answers.front().caller_sequence == offer.value, "diplomacy trade: paid alliance answers player");
        }
        ST_CHECK(world.submit(tr_cmd, sim.error), "diplomacy trade: submit multi-item trade through command validation");
        world.apply_due_commands(wday);
        ST_CHECK(world._diplo_payments.size() == 1 && world._diplo_payments[0].treaty == DIPLO_PAYMENT_TRADE_BUNDLE,
                 "diplomacy trade: pending trade payment created");
        // PKMI round-trip with pending trade payment.
        const auto tbytes = world.encode();
        MilitaryCore restored_trade;
        ST_CHECK(restored_trade.configure(sim.core.catalog(), 777, sim.error) &&
                 restored_trade.set_terrain(t, sim.error) &&
                 restored_trade.restore(tbytes.data(), tbytes.size(), sim.error) &&
                 restored_trade.state_hash() == world.state_hash(),
                 "diplomacy trade: pending trade bundle round-trips in PKMI");
        // Settle payment receipt -> emits territory transfer intent and answers caller.
        MilitaryIntentReceipt rec;
        rec.kind = MILITARY_INTENT_TRANSFER_CASH;
        rec.source_id = restored_trade._diplo_payments[0].source();
        rec.country_handle = h0;
        rec.ok = true;
        rec.committed_amount = ev_probe.cash_to_balance;
        restored_trade._war_intents.clear();
        restored_trade.settle_diplomacy_payment(rec);
        bool saw_terr = false;
        for (const MilitaryIntent &mi : restored_trade._war_intents)
            if (mi.kind == MILITARY_INTENT_TRANSFER_TERRITORY && mi.cell == target_cell && mi.country_b == h0) saw_terr = true;
        ST_CHECK(saw_terr && restored_trade._diplo_payments.empty(),
                 "diplomacy trade: cash receipt atomically emits territory transfer intent");
    }
    return true;
}
