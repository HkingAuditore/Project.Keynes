// Regression tests for military review P0 fixes:
// 1. Field army procurement settles via army_handle (supply > 0%, never stuck at 0%).
// 2. Pathfinding/preview routes around mountains, glaciers, flooding, and neutral foreign borders.
// 3. War declaration immediately builds border front lines.
// 4. Peace willingness does not overflow 65536x, acceptance_band checks willing vs price,
//    and AI cannot force-sign peace on a human country.
bool test_military_review_p0_fixes(const MilitaryTerrainInput &base_t, std::string &report) {
    // --- 1. Field army supply delivery & non-zero supply ratio ---
    {
        Sim sim;
        ST_CHECK(sim.init(base_t, 202612051), "review_p0 supply: init");
        // Find a country-0 cell that has a merchant right on it.
        int32_t market_cell = -1;
        for (int32_t c = 0; c < base_t.cell_count; ++c) {
            if (sim.dg.cell_owner_slot[(size_t)c] == 0 && sim.dg.cell_has_merchant[(size_t)c]) {
                market_cell = c;
                break;
            }
        }
        ST_CHECK(market_cell >= 0, "review_p0 supply: own market cell exists");
        {
            MilitaryCommand b;
            b.cell = market_cell;
            b.unit_to = 0;
            ST_CHECK(sim.submit(MCMD_STATE_BUILD, 0, b), "review_p0 supply: build barracks");
            MilitaryCommand tgt;
            tgt.value = 100;
            ST_CHECK(sim.submit(MCMD_FORCE_SET_TARGET, 0, tgt), "review_p0 supply: target 100");
        sim.seed_local_personnel(market_cell, 100);
        }
        ST_STEP(sim, 20);
        {
            MilitaryCommand form;
            form.cell = market_cell;
            form.ints = {0, 80};
            ST_CHECK(sim.submit(MCMD_ARMY_CREATE, 0, form), "review_p0 supply: form field army");
        }
        ST_STEP(sim, sim.day + 10);
        const int32_t army = sim.army_of(0);
        ST_CHECK(army >= 0, "review_p0 supply: field army exists");
        const int64_t stock = sim.core.stock_units(0, MILITARY_LOT_ARMY, army, MILITARY_SUPPLY_RATION);
        const int32_t supply_q16 = sim.core._armies.supply_ratio_q16[(size_t)army];
        const int32_t ration_q16 = sim.core._armies.ration_ratio_q16[(size_t)army];
        ST_CHECK(stock > 0 && supply_q16 >= MILITARY_Q16 / 2 && ration_q16 >= MILITARY_Q16 / 2,
                 "review_p0 supply: field army receives rations and keeps supply >= 50% (was 0%)");
        ST_CHECK(sim.max_abs_reconcile == 0, "review_p0 supply: ledger conservation holds");
    }

    // --- 2. Pathfinding around mountain / glacier / flooding / neutral borders ---
    {
        MilitaryTerrainInput t = base_t;
        const int32_t start = cell_at(4, 10);
        const int32_t mid_mtn = cell_at(5, 10);
        const int32_t mid_glac = cell_at(6, 10);
        const int32_t mid_flood = cell_at(7, 10);
        const int32_t goal = cell_at(8, 10);
        t.landform[(size_t)mid_mtn] = 7;     // MOUNTAIN
        t.cover[(size_t)mid_glac] = 2;       // GLACIER
        t.cover[(size_t)mid_flood] = 5;      // FLOODING
        Sim sim;
        ST_CHECK(sim.init(t, 202612052), "review_p0 path: init");
        // Put a neutral country-1 cell blocking (5, 11) and test routing around it too.
        const int32_t neutral_block = cell_at(5, 11);
        sim.dg.cell_owner_slot[(size_t)neutral_block] = 1;
        sim.core._last_digest = sim.dg;
        const int32_t army = sim.core.create_army(0, start);
        const int32_t lot = sim.core.lot_find_or_create(MILITARY_LOT_ARMY, army, 0, 0, 256);
        sim.core._lots.count[(size_t)lot] = 50;
        sim.core.refresh_army_cache(army);
        std::vector<int32_t> route;
        int32_t days = 0;
        ST_CHECK(!sim.core.preview_path(sim.core.army_handle(army), mid_mtn, route, days),
                 "review_p0 path: mountain target refused");
        ST_CHECK(!sim.core.preview_path(sim.core.army_handle(army), mid_glac, route, days),
                 "review_p0 path: glacier target refused");
        ST_CHECK(!sim.core.preview_path(sim.core.army_handle(army), mid_flood, route, days),
                 "review_p0 path: flooding target refused");
        ST_CHECK(!sim.core.preview_path(sim.core.army_handle(army), neutral_block, route, days),
                 "review_p0 path: neutral foreign cell refused");
        ST_CHECK(sim.core.preview_path(sim.core.army_handle(army), goal, route, days) && !route.empty(),
                 "review_p0 path: detours around impassable terrain and neutral borders");
        bool stepped_blocked = false;
        for (int32_t c : route) {
            if (c == mid_mtn || c == mid_glac || c == mid_flood || c == neutral_block) {
                stepped_blocked = true;
            }
        }
        ST_CHECK(!stepped_blocked, "review_p0 path: route contains zero impassable or neutral cells");
    }

    // --- 3. War declaration immediately builds border front edges & peace guards ---
    {
        Sim sim;
        ST_CHECK(sim.init(base_t, 202612053), "review_p0 war/peace: init");
        sim.core.set_ai_country(0, false); // human player
        sim.core.set_ai_country(1, true);  // AI opponent
        const int32_t army0 = sim.core.create_army(0, cell_at(13, 10));
        const int32_t lot0 = sim.core.lot_find_or_create(MILITARY_LOT_ARMY, army0, 0, 0, 256);
        sim.core._lots.count[(size_t)lot0] = 100;
        sim.core.refresh_army_cache(army0);
        ST_STEP(sim, 1);
        {
            MilitaryCommand w;
            w.other = handle_for(1);
            ST_CHECK(sim.submit(MCMD_WAR_DECLARE, 0, w), "review_p0 war: declare 0 -> 1");
        }
        ST_STEP(sim, sim.day + 1);
        ST_CHECK(sim.core.at_war(0, 1) && !sim.core.front_edges().empty(),
                 "review_p0 war: front edges populated immediately upon war declaration");
        const int32_t war_id = sim.core.war_between(0, 1);
        {
            auto &war = sim.core._wars.front();
            const MilitaryWar before = war;
            war.attacker_losses = 10;
            war.defender_losses = 30;
            war.archived_battle_q16 = 22 * MILITARY_Q16;
            war.score_battle_q16 = 22 * MILITARY_Q16;
            war.score_occupation_q16 = 0;
            const int64_t expected_cas = (30 - 10) * 10 * int64_t(MILITARY_Q16) / (40 + std::max<int64_t>(200, war.casualty_baseline));
            ST_CHECK(sim.core.war_score(war_id, 0) == 22 * MILITARY_Q16 + expected_cas &&
                     sim.core.war_score(war_id, 1) == -(22 * MILITARY_Q16 + expected_cas),
                     "war score: casualties change both perspectives by opposite signed points");
            war = before;
        }
        // Set a modest war score gap (+20 points) and check willing_q16 does not overflow to 400.
        sim.core.with_war_score(war_id, 20 * MILITARY_Q16);
        const auto ev_white = sim.core.evaluate_peace(war_id, handle_for(0), {MPEACE_WHITE, 0, 0}, {0});
        ST_CHECK(ev_white.valid && ev_white.willing_q16 > 0 && ev_white.willing_q16 < 50 * MILITARY_Q16,
                 "review_p0 peace: willing_q16 is not blown up 65536x");
        ST_CHECK(ev_white.acceptance_band == 2,
                 "review_p0 peace: white peace with positive willingness shows high acceptance");
        const auto ev_annex = sim.core.evaluate_peace(war_id, handle_for(0), {MPEACE_ANNEX, 0, 0}, {0});
        ST_CHECK(ev_annex.valid && ev_annex.price_q16 > ev_annex.willing_q16 && ev_annex.acceptance_band == 0,
                 "review_p0 peace: unaffordable annex shows low acceptance band");
        // AI proposing peace against human player 0 must NOT unilaterally close the war.
        sim.core.with_war_score(war_id, -40 * MILITARY_Q16);
        {
            MilitaryCommand ai_peace;
            ai_peace.other = (uint64_t)(uint32_t)war_id;
            ai_peace.ints = {MPEACE_WHITE, 0, 0};
            ai_peace.longs = {0};
            ST_CHECK(sim.submit(MCMD_PEACE_PROPOSE, 1, ai_peace), "review_p0 peace: AI propose submitted");
        }
        ST_STEP(sim, sim.day + 1);
        ST_CHECK(sim.core.at_war(0, 1),
                 "review_p0 peace: AI cannot unilaterally force-sign peace against human country");
    }

    // --- 4. Embark/split carry-along supplies & convoys entering neutral unowned cells ---
    {
        Sim sim;
        ST_CHECK(sim.init(base_t, 202612054), "expedition supply: init");
        const int32_t home = cell_at(6, 10);
        const int32_t neutral_step = cell_at(7, 10);
        const int32_t neutral_dest = cell_at(8, 10);
        const int32_t foreign_dest = cell_at(9, 10);
        sim.dg.cell_owner_slot[(size_t)home] = 0;
        sim.dg.cell_owner_slot[(size_t)neutral_step] = -1;
        sim.dg.cell_owner_slot[(size_t)neutral_dest] = -1;
        sim.dg.cell_owner_slot[(size_t)foreign_dest] = 1;
        sim.core._last_digest = sim.dg;

        const int32_t glot = sim.core.lot_find_or_create(MILITARY_LOT_GARRISON, home, 0, 0, 256);
        sim.core._lots.count[(size_t)glot] = 100;
        // Seed 1000 rations (good 0) and 400 non-consumable equipment (good 1) in garrison.
        sim.core.stock_add(MILITARY_LOT_GARRISON, home, 0, 0, 1000);
        sim.core.stock_add(MILITARY_LOT_GARRISON, home, 0, 1, 400);
        sim.core._ledger_received += 1400;

        // Embark 60 of 100 soldiers: army carries 600 rations, garrison keeps 400 rations and all equipment.
        {
            MilitaryCommand form;
            form.cell = home;
            form.ints = {0, 60};
            ST_CHECK(sim.submit(MCMD_ARMY_CREATE, 0, form), "expedition supply: embark 60");
        }
        sim.core.apply_due_commands(sim.day + 1);
        const int32_t army = sim.army_of(0);
        ST_CHECK(army >= 0, "expedition supply: army created");
        ST_CHECK(sim.core.stock_get(MILITARY_LOT_ARMY, army, 0, 0) == 600 &&
                 sim.core.stock_get(MILITARY_LOT_GARRISON, home, 0, 0) == 400 &&
                 sim.core.stock_get(MILITARY_LOT_ARMY, army, 0, 1) == 0 &&
                 sim.core.stock_get(MILITARY_LOT_GARRISON, home, 0, 1) == 400,
                 "expedition supply: embark transfers proportional consumables only");

        // Split 20 of 60 soldiers into a detached army: 200 rations follow, 400 stay.
        {
            MilitaryCommand split;
            split.army = sim.core.army_handle(army);
            split.ints = {0, 20};
            ST_CHECK(sim.submit(MCMD_ARMY_SPLIT, 0, split), "expedition supply: split 20");
        }
        sim.core.apply_due_commands(sim.day + 1);
        int32_t detached = -1;
        for (size_t i = 0; i < sim.core._armies.active.size(); ++i) {
            if (sim.core._armies.active[i] && (int32_t)i != army) detached = (int32_t)i;
        }
        ST_CHECK(detached >= 0 &&
                 sim.core.stock_get(MILITARY_LOT_ARMY, detached, 0, 0) == 200 &&
                 sim.core.stock_get(MILITARY_LOT_ARMY, army, 0, 0) == 400,
                 "expedition supply: split transfers proportional consumables");
        sim.core.reconcile_ledger();
        ST_CHECK(sim.core._report.reconcile_delta == 0,
                 "expedition supply: carry-along handover is ledger-neutral");

        // Move army onto neutral unowned land 2 hexes away and dispatch a convoy from home.
        sim.core.index_remove(army);
        sim.core._armies.cell[(size_t)army] = neutral_dest;
        sim.core.index_insert(army, neutral_dest);
        sim.core._cell_controller.assign((size_t)base_t.cell_count, -1);
        sim.core._cell_controller[(size_t)home] = 0;
        sim.core._cell_controller[(size_t)foreign_dest] = 1;
        sim.core.build_threat_fields(sim.dg);

        MilitaryShipment s;
        s.id = sim.core._next_id++;
        s.country_slot = 0;
        s.dest_kind = MILITARY_LOT_ARMY;
        s.dest = army;
        s.dest_handle = sim.core.army_handle(army);
        s.origin_cell = home;
        s.current_cell = home;
        s.good = 0;
        s.real_good = -1;
        s.qty = 300;
        s.departure_day = sim.dg.day;
        s.eta_day = sim.dg.day + 2;
        sim.core._shipments.push_back(s);
        sim.core._ledger_received += 300;

        std::vector<MilitaryIntent> out;
        for (int step = 0; step < 4 && !sim.core._shipments.empty(); ++step) {
            ++sim.dg.day;
            sim.core.run_convoys(sim.dg, out);
        }
        ST_CHECK(sim.core._shipments.empty() &&
                 sim.core.stock_get(MILITARY_LOT_ARMY, army, 0, 0) == 700,
                 "expedition supply: convoy traverses neutral unowned cells and delivers to army");

        // Legacy save shipments drain cleanly into custody while preserving ledger conservation.
        sim.core.index_remove(army);
        sim.core._armies.cell[(size_t)army] = foreign_dest;
        sim.core.index_insert(army, foreign_dest);
        MilitaryShipment legacy_s = s;
        legacy_s.id = sim.core._next_id++;
        legacy_s.current_cell = neutral_dest;
        legacy_s.departure_day = sim.dg.day;
        legacy_s.eta_day = sim.dg.day + 1;
        sim.core._shipments.push_back(legacy_s);
        sim.core._ledger_received += 300;
        ++sim.dg.day;
        sim.core.run_convoys(sim.dg, out);
        ST_CHECK(sim.core._shipments.empty() &&
                 sim.core.stock_get(MILITARY_LOT_ARMY, army, 0, 0) == 1000,
                 "expedition supply: legacy shipment drains cleanly into army stock");
        sim.core.reconcile_ledger();
        ST_CHECK(sim.core._report.reconcile_delta == 0,
                 "expedition supply: convoy delivery preserves ledger conservation");
    }
    return true;
}
