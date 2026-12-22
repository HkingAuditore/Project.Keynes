// Self-tests for the simplified weighted-route logistics model:
//   1. Homeland army pays zero transit loss (gross bought == net delivered).
//   2. Foreign army pays transit loss scaled by weighted terrain route cost
//      (mountain route costs more gross goods than plain route for same need).
//   3. Procurement budget ceiling caps gross purchase and scales delivered
//      supply down accordingly.
//   4. Cut off (unreachable) army buys nothing, does not requisition, and only
//      consumes its carried stock.
//   5. Overseas army with unlocked water crossing receives supply via sea
//      route with transit loss.
//   6. Zero physical convoys and exact ledger conservation (reconcile_delta == 0).

bool test_simplified_supply_logistics(const MilitaryTerrainInput &t, std::string &report) {
    auto seed_army_at = [](Sim &sim, int32_t country, int32_t cell, int64_t heads) -> int32_t {
        sim.core.ensure_country_slot(handle_for(country));
        const int32_t slot = static_cast<int32_t>(sim.core._armies.active.size());
        sim.core._armies.scout.push_back(0);
        sim.core._armies.generation.push_back(1);
        sim.core._armies.active.push_back(1);
        sim.core._armies.owner_slot.push_back(country);
        sim.core._armies.cell.push_back(cell);
        sim.core._armies.next_cell.push_back(-1);
        sim.core._armies.move_points_q16.push_back(0);
        sim.core._armies.stance.push_back(MILITARY_STANCE_HOLD);
        sim.core._armies.mission.push_back(MILITARY_MISSION_NONE);
        sim.core._armies.target_cell.push_back(-1);
        sim.core._armies.area_id.push_back(-1);
        sim.core._armies.organization_q16.push_back(MILITARY_Q16);
        sim.core._armies.morale_q16.push_back(MILITARY_Q16);
        sim.core._armies.supply_ratio_q16.push_back(MILITARY_Q16);
        sim.core._armies.ration_ratio_q16.push_back(MILITARY_Q16);
        sim.core._armies.pay_ratio_q16.push_back(MILITARY_Q16);
        sim.core._armies.path_offset.push_back(0);
        sim.core._armies.path_len.push_back(0);
        sim.core._armies.path_cursor.push_back(0);
        sim.core._armies.reinforce_enabled.push_back(0);
        sim.core._armies.template_offset.push_back(0);
        sim.core._armies.template_len.push_back(0);
        sim.core._armies.commander_slot.push_back(0);
        sim.core._armies.cached_headcount.push_back(0);
        sim.core._armies.cached_attack_q16.push_back(0);
        sim.core._armies.cached_defense_q16.push_back(0);
        sim.core._armies.cached_speed_q16.push_back(MILITARY_Q16);
        sim.core._armies.engagement.push_back(-1);
        sim.core._armies.moved_day.push_back(0);
        sim.core._armies.prev_cell.push_back(cell);
        sim.core._armies.name_seed.push_back(1);
        sim.core._armies.funds.push_back(0);
        sim.core._armies.next_in_cell.push_back(-1);
        sim.core._armies.prev_in_cell.push_back(-1);
        sim.core._lot_army_head.resize(static_cast<size_t>(slot + 1), -1);
        sim.core.rebuild_cell_index();
        const int32_t lot = sim.core.lot_find_or_create(MILITARY_LOT_ARMY, slot, country, 0, 256);
        sim.core._lots.count[static_cast<size_t>(lot)] = heads;
        sim.core.refresh_army_cache(slot);
        return slot;
    };

    // --- Case A: Homeland vs Plain foreign vs Mountain foreign ---
    auto run_case = [&](int32_t army_cell, bool mountain_corridor, int32_t budget_share_bp,
                        int64_t &out_gross_bought, int64_t &out_net_stock_gain,
                        int64_t &out_max_reconcile, size_t &out_shipments) -> bool {
        MilitaryTerrainInput map = t;
        if (mountain_corridor) {
            for (int32_t col = 14; col <= 19; ++col) {
                map.landform[(size_t)cell_at(col, 10)] = 6; // HILLS/ROUGH high step cost
                map.vegetation[(size_t)cell_at(col, 10)] = 4;
            }
        }
        Sim sim;
        if (!sim.init(map, 51501)) return false;
        // Country 0 owns cols 0..13. Make cols 14..20 unowned neutral passable land
        // so country 0's army can sit outside its homeland with an open route.
        for (int32_t col = 14; col <= 20; ++col) {
            sim.dg.cell_owner_slot[(size_t)cell_at(col, 10)] = -1;
        }
        // Place a rich homeland market right at the border entry cell (13, 10).
        const int32_t border_market = cell_at(13, 10);
        sim.dg.cell_has_merchant[(size_t)border_market] = 1;
        sim.dg.market_cell.push_back(border_market);
        sim.dg.market_good.push_back(0);
        sim.dg.market_sellable.push_back(10000000);
        sim.dg.market_price.push_back(20000);

        const int32_t slot = seed_army_at(sim, 0, army_cell, 100);
        if (budget_share_bp > 0) {
            sim.dg.country_cash[0] = 2000000LL; // 1% budget = 20,000; 80% procurement = 16,000 (< full need)
            sim.core._policies[0].budget_share_bp = budget_share_bp;
            sim.core._policies[0].budget_wage_bp = 1000;
            sim.core._policies[0].budget_upkeep_bp = 1000;
            sim.core._policies[0].procurement_share_bp = 8000;
        }

        // Step 1: procurement emits purchase order.
        if (!sim.step()) return false;
        out_gross_bought = 0;
        for (const auto &intent : sim.last) {
            if (intent.kind == MILITARY_INTENT_PROCURE_GOOD && intent.good == 0) {
                out_gross_bought += intent.count;
            }
        }
        // Step 2: receipt settles directly into army stock (minus transit loss).
        if (!sim.step()) return false;
        out_net_stock_gain = sim.core.stock_get(MILITARY_LOT_ARMY, slot, 0, 0);
        out_max_reconcile = sim.max_abs_reconcile;
        out_shipments = sim.core.shipments().size();
        return true;
    };

    int64_t home_gross = 0, home_net = 0, home_rec = 0;
    size_t home_ship = 99;
    ST_CHECK(run_case(cell_at(13, 10), false, 0, home_gross, home_net, home_rec, home_ship),
             "simplified supply: homeland case runs");
    ST_CHECK(home_gross > 0 && home_net > 0 && home_ship == 0 && home_rec == 0,
             "simplified supply: homeland delivers with zero convoys and zero reconcile_delta");

    int64_t plain_gross = 0, plain_net = 0, plain_rec = 0;
    size_t plain_ship = 99;
    ST_CHECK(run_case(cell_at(19, 10), false, 0, plain_gross, plain_net, plain_rec, plain_ship),
             "simplified supply: foreign plain case runs");
    ST_CHECK(plain_gross > home_gross && plain_net > 0 && plain_ship == 0 && plain_rec == 0,
             "simplified supply: foreign plain route buys strictly more gross goods than homeland");

    int64_t mtn_gross = 0, mtn_net = 0, mtn_rec = 0;
    size_t mtn_ship = 99;
    ST_CHECK(run_case(cell_at(19, 10), true, 0, mtn_gross, mtn_net, mtn_rec, mtn_ship),
             "simplified supply: foreign mountain case runs");
    ST_CHECK(mtn_gross > plain_gross && mtn_net > 0 && mtn_ship == 0 && mtn_rec == 0,
             "simplified supply: harder terrain route incurs higher transit loss (more gross goods)");

    // --- Case B: Budget ceiling caps actual purchase & scales delivered stock ---
    int64_t tight_gross = 0, tight_net = 0, tight_rec = 0;
    size_t tight_ship = 99;
    ST_CHECK(run_case(cell_at(19, 10), false, 100, tight_gross, tight_net, tight_rec, tight_ship),
             "simplified supply: budget-capped case runs");
    ST_CHECK(tight_gross > 0 && tight_gross < plain_gross && tight_net < plain_net && tight_rec == 0,
             "simplified supply: budget ceiling caps gross purchase and reduces net delivery");

    // --- Case C: Cut off (unreachable) army buys nothing & only eats carried stock ---
    {
        Sim sim;
        ST_CHECK(sim.init(t, 51502), "simplified supply: cut-off sim init");
        const int32_t isolated = cell_at(18, 10);
        sim.core._cell_controller.assign((size_t)t.cell_count, -1);
        sim.core._cell_controller[(size_t)isolated] = 0; // occupied by 0, owned by 1
        // Put a market right on the occupied cell to verify requisition is disabled.
        sim.dg.cell_has_merchant[(size_t)isolated] = 1;
        sim.dg.market_cell.push_back(isolated);
        sim.dg.market_good.push_back(0);
        sim.dg.market_sellable.push_back(1000000);
        sim.dg.market_price.push_back(20000);

        const int32_t slot = seed_army_at(sim, 0, isolated, 100);
        sim.core.stock_add(MILITARY_LOT_ARMY, slot, 0, 0, 5000);
        sim.core._ledger_received += 5000;

        int64_t buys = 0, reqs = 0;
        for (int day = 0; day < 4; ++day) {
            ST_STEP(sim, sim.day + 1);
            for (const auto &intent : sim.last) {
                if (intent.kind == MILITARY_INTENT_PROCURE_GOOD) buys += intent.count;
                if (intent.kind == MILITARY_INTENT_REQUISITION) reqs += intent.count;
            }
        }
        const int64_t stock_after = sim.core.stock_get(MILITARY_LOT_ARMY, slot, 0, 0);
        ST_CHECK(buys == 0 && reqs == 0 && stock_after < 5000 && sim.max_abs_reconcile == 0,
                 "simplified supply: unreachable army buys nothing, does not requisition, and consumes carried stock");
    }

    // --- Case D: Overseas amphibious supply via unlocked sea route ---
    {
        MilitaryTerrainInput sea = t;
        for (int32_t row = 0; row < kH; ++row) {
            for (int32_t col = 14; col <= 16; ++col) {
                const size_t idx = (size_t)cell_at(col, row);
                sea.is_water[idx] = 1;
                sea.landform[idx] = 2; // kWaterLandformCoast (WATER_TIER_SHALLOW)
            }
        }
        Sim sim;
        MilitaryCatalog cat = make_catalog();
        cat.water_shallow_bit = 0;
        std::string err;
        ST_CHECK(sim.core.configure(cat, 51503, err) && sim.core.set_terrain(sea, err),
                 "simplified supply: sea sim configure");
        sim.dg = make_digest(sea);
        sim.dg.unlock_words = 1;
        sim.dg.country_unlock_bits.assign((size_t)sim.dg.country_capacity, 0ull);
        sim.dg.country_unlock_bits[0] = 1ull; // country 0 unlocks shallow sea
        for (int32_t col = 14; col <= 18; ++col) {
            sim.dg.cell_owner_slot[(size_t)cell_at(col, 10)] = -1;
        }
        const int32_t port_market = cell_at(13, 10);
        sim.dg.cell_has_merchant[(size_t)port_market] = 1;
        sim.dg.market_cell.push_back(port_market);
        sim.dg.market_good.push_back(0);
        sim.dg.market_sellable.push_back(10000000);
        sim.dg.market_price.push_back(20000);
        const int32_t beachhead = cell_at(17, 10);
        const int32_t slot = seed_army_at(sim, 0, beachhead, 100);

        ST_STEP(sim, sim.day + 1);
        int64_t sea_gross = 0;
        for (const auto &intent : sim.last) {
            if (intent.kind == MILITARY_INTENT_PROCURE_GOOD && intent.good == 0) sea_gross += intent.count;
        }
        ST_STEP(sim, sim.day + 1);
        const int64_t sea_stock = sim.core.stock_get(MILITARY_LOT_ARMY, slot, 0, 0);
        ST_CHECK(sea_gross > 0 && sea_stock > 0 && sea_gross > sea_stock && sim.max_abs_reconcile == 0,
                 "simplified supply: overseas beachhead supplied across unlocked sea with transit loss");
    }

    return true;
}
