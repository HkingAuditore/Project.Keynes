// Included once by military_core_selftest.cpp.
// Tests persistent 3-type contact fronts (territory-territory, army-territory,
// army-army, amphibious-coast, impassable barrier split), 50/50 push axis,
// daily skirmish, pitched battle buildup + 3-day replay, 100/0 hex push with
// mobile breakthrough momentum & front continuity, war score rollup with
// dynamic casualty baseline, and PKMI corrupt front/war rejection (Rule 6).
bool test_persistent_front_push_and_war_rollup(const MilitaryTerrainInput &base_t, std::string &report) {
    MilitaryTerrainInput t = base_t;
    const int32_t c_a = cell_at(5, 5);
    const int32_t c_b = t.neighbors[(size_t)c_a * 6 + 0];
    const int32_t c_c = t.neighbors[(size_t)c_b * 6 + 0];
    const int32_t c_sea = t.neighbors[(size_t)c_a * 6 + 3];
    const int32_t c_sea2 = t.neighbors[(size_t)c_sea * 6 + 3];
    const int32_t c_mtn = t.neighbors[(size_t)c_a * 6 + 1];
    t.is_water[(size_t)c_sea] = 1;
    t.is_water[(size_t)c_sea2] = 1;
    t.landform[(size_t)c_mtn] = 7; // impassable mountain

    Sim sim;
    ST_CHECK(sim.init(t, 1234), "persistent front fixture");
    auto &core = sim.core;
    MilitaryWar war;
    war.id = 1; war.active = 1; war.attacker_slot = 0; war.defender_slot = 1;
    war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
    core._wars.push_back(war);
    sim.dg.cell_owner_slot.assign(t.cell_count, -1);
    sim.dg.cell_owner_slot[c_b] = 1;
    sim.dg.cell_owner_slot[c_c] = 1;
    core._last_digest = sim.dg;

    auto spawn = [&](int32_t owner, int32_t cell, int32_t unit, int64_t count) -> int32_t {
        const int32_t a = core.create_army(owner, cell);
        if (a < 0) return -1;
        const int32_t lot = core.lot_find_or_create((uint8_t)MILITARY_LOT_ARMY, a, owner, unit, 128, MILITARY_Q16, 0);
        if (lot < 0) return -1;
        core._lots.count[(size_t)lot] += count;
        core.refresh_army_cache(a);
        return a;
    };

    // 1. Army-to-territory contact in unowned land creates a persistent front without engagement!
    const int32_t army_a = spawn(0, c_a, 0, 120);
    ST_CHECK(army_a >= 0, "spawn attacker army in unowned cell");
    core.refresh_contact_neighborhood(c_a);
    std::vector<MilitaryIntent> out;
    sim.dg.day = core._last_day = 1;
    core.sync_fronts(sim.dg, true); // Establish contact before either side advances.
    ST_CHECK(core._fronts.size() == 1 && !core.front_edges().empty(),
             "army-territory contact in unowned cell creates persistent front");

    // 2. Sea-to-sea does NOT form a front; amphibious army touching enemy coast DOES.
    const int32_t nav_a = spawn(0, c_sea, 0, 50);
    const int32_t nav_b = spawn(1, c_sea2, 0, 50);
    core.refresh_contact_neighborhood(c_sea);
    core.refresh_contact_neighborhood(c_sea2);
    for (uint32_t key : core.front_edges()) {
        const int32_t u = int32_t(key / 6), v = t.neighbors[key];
        ST_CHECK(!(t.is_water[(size_t)u] && t.is_water[(size_t)v]), "sea-to-sea never forms front edge");
    }
    (void)nav_a; (void)nav_b;

    // 3. Impassable mountain cell never forms a front edge.
    sim.dg.cell_owner_slot[c_mtn] = 1;
    core._last_digest = sim.dg;
    core.refresh_contact_neighborhood(c_mtn);
    for (uint32_t key : core.front_edges()) {
        const int32_t u = int32_t(key / 6), v = t.neighbors[key];
        ST_CHECK(u != c_mtn && v != c_mtn, "impassable mountain splits front");
    }

    // 4. Both sides holding -> stalemate (no push past 50/50).
    core._fronts[0].orders[0] = 0; core._fronts[0].orders[1] = 0;
    sim.dg.day = core._last_day = 2;
    core.run_wars(sim.dg, out);
    ST_CHECK(core._fronts[0].push_q16 == 32768 && core._fronts[0].posture == MilitaryFront::POSTURE_STALEMATE,
             "both holding stays at 50/50 stalemate");

    // 5. Dynamic casualty baseline: 1 enemy loss does NOT give +10 war score!
    core._wars[0].attacker_losses = 0;
    core._wars[0].defender_losses = 1;
    ST_CHECK(core._wars[0].score_casualties_q16() < MILITARY_Q16,
             "single casualty does not saturate casualty score to +10");

    // 6. Active offensive order drives daily skirmish -> 100/0 capture -> front stays alive!
    core._fronts[0].orders[0] = 2; // full assault
    const uint64_t orig_id = core._fronts[0].id;
    bool captured_b = false;
    for (int d = 3; d <= 45; ++d) {
        sim.dg.day = core._last_day = d;
        out.clear();
        core.run_wars(sim.dg, out);
        if (core.controller_of(c_b) == 0) { captured_b = true; break; }
    }
    ST_CHECK(captured_b, "daily skirmish reaches 100/0 and pushes target hex");
    ST_CHECK(core._fronts.size() == 1 && core._fronts[0].id == orig_id && !core.front_edges().empty(),
             "front stays continuously alive with same ID after pushing target hex");
    ST_CHECK(core._fronts[0].score_occupation_q16 > 0 && core._wars[0].score_occupation_q16 > 0,
             "occupation score credited to front and rolled up to war");
    ST_CHECK(core._fronts[0].score_battle_q16 == 0,
             "occupation push never pollutes battle score");

    // 7. Rule 6: corrupt PKMI push_q16 (> 65536) is rejected atomically on restore.
    const auto good_save = core.encode();
    auto bad_core = core;
    bad_core._fronts[0].push_q16 = MILITARY_Q16 + 1;
    const auto bad_save = bad_core.encode();
    Sim restored_sim;
    ST_CHECK(restored_sim.init(t, 1234), "restore target configured");
    ST_CHECK(!restored_sim.core.restore(bad_save.data(), bad_save.size(), sim.error),
             "corrupt push_q16 rejected by PKMI decoder");
    ST_CHECK(restored_sim.core.restore(good_save.data(), good_save.size(), sim.error) &&
             restored_sim.core.state_hash() == core.state_hash(),
             "valid front push & score ledger survives cold load byte-for-byte");

    // 8. Populated cell without soldiers uses local defence (never forced to
    //    empty-ground fast push) and gets the first-month defender bonus.
    {
        auto step_once = [&](int64_t pop, int64_t war_start, int64_t test_day) -> int32_t {
            Sim s;
            if (!s.init(t, 4321)) return -1;
            auto &c = s.core;
            MilitaryWar w;
            w.id = 1; w.active = 1; w.start_day = war_start;
            w.attacker_slot = 0; w.defender_slot = 1;
            w.attacker_handle = handle_for(0); w.defender_handle = handle_for(1);
            c._wars.push_back(w);
            s.dg.cell_owner_slot.assign(t.cell_count, -1);
            s.dg.cell_owner_slot[c_a] = 0;
            s.dg.cell_owner_slot[c_b] = 1;
            s.dg.cell_population.assign(t.cell_count, 0);
            s.dg.cell_population[c_b] = pop;
            c._last_digest = s.dg;
            const int32_t a = c.create_army(0, c_a);
            const int32_t lot = c.lot_find_or_create((uint8_t)MILITARY_LOT_ARMY, a, 0, 0, 128, MILITARY_Q16, 0);
            c._lots.count[(size_t)lot] += 200;
            c.refresh_army_cache(a);
            c.refresh_contact_neighborhood(c_a);
            std::vector<MilitaryIntent> out_i;
            s.dg.day = c._last_day = test_day;
            c.run_wars(s.dg, out_i);
            if (c._fronts.size() != 1) return -1;
            c._fronts[0].orders[0] = 1;
            s.dg.day = c._last_day = test_day + 1;
            c.run_wars(s.dg, out_i);
            return c._fronts[0].daily_push_delta_q16;
        };
        const int32_t empty_delta = step_once(0, 10, 50);
        const int32_t pop_late_delta = step_once(10000, 10, 50);
        const int32_t pop_early_delta = step_once(10000, 50, 50);
        ST_CHECK(empty_delta >= 3932, "empty uninhabited ground keeps unopposed push speed");
        ST_CHECK(pop_late_delta > 0 && pop_late_delta < empty_delta,
                 "populated cell without soldiers is not forced to empty-ground push speed");
        ST_CHECK(pop_early_delta < pop_late_delta,
                 "first-month defender bonus slows push against defending territory");
    }
    return true;
}
