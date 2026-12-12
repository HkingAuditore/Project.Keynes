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
            war.score_battle_q16 = 22 * MILITARY_Q16;
            war.score_annihilation_q16 = war.score_attrition_q16 = 0;
            ST_CHECK(sim.core.war_score(war_id, 0) == 27 * MILITARY_Q16 &&
                     sim.core.war_score(war_id, 1) == -27 * MILITARY_Q16,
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
    return true;
}
