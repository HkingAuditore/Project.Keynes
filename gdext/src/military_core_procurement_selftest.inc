// Private self-test using the enclosing TU synthetic Sim bridge.
// --- 11. 3-cell procurement (design 9.3): only markets of the same country in
// the demander's ring, nothing in range is unmet demand, and a delivered
// quantity is booked in the sec 9.7 ledger.
// The synthetic digest carries a market every 37th cell, so a garrison on its
// own ring sources locally; a garrison far from any own market records unmet
// demand instead of scanning the map.
bool test_stock_procurement(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 9091), "procurement sim init");
    // Markets of the synthetic digest sit on every 37th cell of the map. A cell
    // whose 3-ring holds no market sees only unmet demand (no global scan).
    int32_t far_cell = -1;
    int32_t near_cell = -1;
    for (int32_t c = 0; c < t.cell_count; ++c) {
        const int32_t col = c % kW;
        if (col >= 14) continue;   // country 0 owns columns 0..13
        bool has_market = false;
        for (int32_t m = 0; m < t.cell_count; m += 37) {
            if (sim.core.cell_distance(c, m) <= MILITARY_SUPPLY_RADIUS) has_market = true;
        }
        if (c % 37 == 0 && near_cell < 0 && has_market) near_cell = c;
        if (!has_market && far_cell < 0) far_cell = c;
    }
    ST_CHECK(near_cell >= 0, "procurement: a market cell of country 0 exists");
    ST_CHECK(far_cell >= 0, "procurement: a country 0 cell with no market in its ring exists");
    {
        MilitaryCommand c;
        c.cell = near_cell;
        c.unit_to = 0;
        ST_CHECK(sim.submit(MCMD_STATE_BUILD, 0, c), "procurement: barracks on a market cell");
        MilitaryCommand target;
        target.count = 0;
        target.value = 50;
        ST_CHECK(sim.submit(MCMD_FORCE_SET_TARGET, 0, target), "procurement: target 50");
    }
    for (int32_t day = 0; day < 60; ++day) ST_STEP(sim, sim.day + 1);
    ST_CHECK(garrison_at(sim.core, near_cell) > 0, "procurement: garrison recruited on the market cell");
    int64_t held = 0;
    for (const MilitaryStockRow &row : sim.core.stocks()) {
        if (row.holder_kind == MILITARY_LOT_GARRISON && row.holder == near_cell && row.qty > 0) held += row.qty;
    }
    ST_CHECK(held > 0, "procurement: garrison stock was bought from its own 3-cell ring");
    // Physical maintenance (design §2): the barracks the harness placed must be
    // tracked as its own repair object, with a positive daily recipe demand and
    // a satisfaction ratio in range - not a per-country cash verdict.
    ST_CHECK(!sim.core.maintenance_rows().empty(),
             "maintenance: a state building group is tracked as a repair object");
    bool saw_building_row = false;
    for (const MilitaryMaintenanceRow &row : sim.core.maintenance_rows()) {
        if (row.kind != 0) continue;
        saw_building_row = true;
        ST_CHECK(row.ratio_bp >= 0 && row.ratio_bp <= 10000,
                 "maintenance: satisfaction ratio is basis points");
        ST_CHECK(row.cell >= 0 && row.holder_kind == MILITARY_LOT_MAINTENANCE,
                 "maintenance: building inventory is its own composite holder");
    }
    ST_CHECK(saw_building_row, "maintenance: at least one building repair row exists");
    ST_CHECK(sim.max_abs_reconcile == 0, "procurement: ledger reconcile_delta == 0 every day");
    // A far garrison cell (no market in range) must not invent goods: build a
    // barracks there and confirm nothing arrives from outside the ring.
    MilitaryCommand far;
    far.cell = far_cell;
    far.unit_to = 0;
    ST_CHECK(sim.submit(MCMD_STATE_BUILD, 0, far), "procurement: barracks with no market in range");
    for (int32_t day = 0; day < 20; ++day) ST_STEP(sim, sim.day + 1);
    int64_t far_held = 0;
    for (const MilitaryStockRow &row : sim.core.stocks()) {
        if (row.holder_kind == MILITARY_LOT_GARRISON && row.holder == far_cell && row.qty > 0) far_held += row.qty;
    }
    ST_CHECK(far_held == 0, "procurement: nothing supplied outside the 3-cell ring (no fallback scan)");
    MilitaryCommand train;
    train.cell = near_cell;
    train.unit_from = 0;
    train.unit_to = 1;
    train.count = 50;
    ST_CHECK(sim.submit(MCMD_TRAIN, 0, train), "equipment procurement training order");
    bool bought_equipment = false;
    for (int32_t day = 0; day < 10; ++day) {
        ST_STEP(sim, sim.day + 1);
        for (const MilitaryIntent &intent : sim.last) {
            if (intent.kind != MILITARY_INTENT_PROCURE_GOOD) continue;
            ST_CHECK(intent.good >= 0, "purchase bridge always names a real market SKU");
            bought_equipment |= intent.good == 1;
        }
    }
    ST_CHECK(bought_equipment, "training equipment purchase reaches the market bridge");
    Sim cold;
    ST_CHECK(cold.init(t, 9092), "empty-market demand fixture init");
    std::fill(cold.dg.market_sellable.begin(), cold.dg.market_sellable.end(), 0);
    MilitaryCommand barracks;
    barracks.cell = near_cell;
    barracks.unit_to = 0;
    ST_CHECK(cold.submit(MCMD_STATE_BUILD, 0, barracks), "empty-market barracks");
    MilitaryCommand target;
    target.count = 0;
    target.value = 50;
    ST_CHECK(cold.submit(MCMD_FORCE_SET_TARGET, 0, target), "empty-market recruitment target");
    bool forecast = false, bought = false;
    for (int32_t day = 0; day < 20; ++day) {
        ST_STEP(cold, cold.day + 1);
        for (const MilitaryIntent &intent : cold.last) {
            if (intent.kind == MILITARY_INTENT_PROCUREMENT_DEMAND && intent.count > 0) {
                forecast = true;
                ST_CHECK(intent.good >= 0 && intent.cell >= 0 && intent.amount == 10,
                    "empty-market forecast names real SKU, source market and normalization");
            }
            bought |= intent.kind == MILITARY_INTENT_PROCURE_GOOD && intent.count > 0;
        }
    }
    ST_CHECK(forecast && !bought && cold.core.stocks().empty(),
        "zero stock publishes military demand without inventing purchases or cargo");
    MilitaryCommand policy;
    policy.count = 4;
    ST_CHECK(!cold.submit(MCMD_POLICY_SET_RESERVE, 0, policy) && cold.error == "command_bad_reserve_policy",
        "unknown reserve tier rejected");
    auto economical = cold, prepared = cold;
    policy.count = 0;
    ST_CHECK(economical.submit(MCMD_POLICY_SET_RESERVE, 0, policy), "economical policy admitted");
    policy.count = 3;
    ST_CHECK(prepared.submit(MCMD_POLICY_SET_RESERVE, 0, policy), "prepared policy admitted");
    const auto demand = [](const Sim &world, int days) {
        int64_t total = 0;
        for (const auto &intent : world.last)
            if (intent.kind == MILITARY_INTENT_PROCUREMENT_DEMAND && intent.good == 0 && intent.amount == days)
                total += intent.count;
        return total;
    };
    ST_STEP(economical, economical.day + 1);
    ST_STEP(prepared, prepared.day + 1);
    ST_CHECK(demand(economical, 5) > 0 && demand(economical, 5) * 6 == demand(prepared, 30) &&
        economical.core.stocks().empty() && prepared.core.stocks().empty(),
        "reserve tiers change funded forecast without minting physical goods");
    const auto &shortfall = prepared.core._policies[0].coverage[MILITARY_SUPPLY_RATION];
    ST_CHECK(shortfall.daily_need > 0 && shortfall.fulfilled == 0 && shortfall.remaining == 0 &&
        shortfall.least_days == 0 && shortfall.weakest_cell == near_cell,
        "funded forecast cannot disguise an empty post in the coverage report");
    const auto valid = prepared.core.encode();
    ST_CHECK(economical.core.restore(valid.data(), valid.size(), economical.error) &&
        economical.core._policies[0].reserve_policy == 3 && economical.core.encode() == valid,
        "reserve policy is continuation state");
    prepared.core._policies[0].reserve_policy = 4;
    const auto invalid = prepared.core.encode();
    ST_CHECK(!economical.core.restore(invalid.data(), invalid.size(), economical.error) &&
        economical.error == "pkmi_bad_reserve_policy" && economical.core.encode() == valid,
        "invalid reserve policy rejected without partial install");
    MilitaryCatalog bad = make_catalog(); bad.reserve_days = {4, 12, 12, 35};
    MilitaryCore custom;
    ST_CHECK(!custom.configure(bad, 9092, cold.error) && cold.error == "military_bad_reserve_days",
        "catalog rejects duplicate horizons");
    bad.reserve_days[2] = 25;
    ST_CHECK(custom.configure(bad, 9092, cold.error) && custom.catalog().hash != cold.core.catalog().hash,
        "reserve horizon participates in the catalog hash");
    // Two independent posts compete for the same national balance. The
    // receipt arrives later; neither outstanding claims nor cargo are food.
    Sim shared;
    ST_CHECK(shared.init(t, 9093), "shared procurement cash fixture");
    const int32_t market = cell_at(6, 12), post = t.neighbors[market * 6];
    auto &d = shared.dg;
    d.market_cell = {market}; d.market_good = {0}; d.market_sellable = {1000000}; d.market_price = {1000};
    d.cell_has_merchant[market] = 1;
    d.day = shared.core._last_day = 1;
    d.country_cash[0] = 600;
    for (auto cell : {market, post}) {
        const auto lot = shared.core.lot_find_or_create(MILITARY_LOT_GARRISON, cell, 0, 0, 256);
        shared.core._lots.count[lot] = 50;
    }
    {
        auto separate = shared;
        const auto remote = cell_at(23, 12);
        const auto lot = separate.core.lot_find_or_create(MILITARY_LOT_GARRISON, remote, 1, 0, 256);
        separate.core._lots.count[lot] = 1;
        auto &view = separate.dg;
        view.market_cell.push_back(remote); view.market_good.push_back(0);
        view.market_sellable.push_back(1000000); view.market_price.push_back(1000);
        view.cell_has_merchant[remote] = 1;
        std::vector<MilitaryIntent> requests;
        separate.core.run_procurement(view, requests);
        bool domestic = false;
        for (const auto &r : requests) {
            if (r.kind != MILITARY_INTENT_PROCURE_GOOD || r.country_a != handle_for(1)) continue;
            ST_CHECK(r.cell == remote, "a later buyer cannot use another country's reachable-market slice");
            domestic = true;
        }
        ST_CHECK(domestic, "second country receives its own local offers");
    }
    {
        auto fractional = shared;
        fractional.dg.country_cash[0] = 1;
        fractional.dg.market_price[0] = 333;
        std::vector<MilitaryIntent> requests;
        fractional.core.run_procurement(fractional.dg, requests);
        const auto &claims = fractional.core._purchase_orders;
        ST_CHECK(claims.size() == 1 && claims[0].intent.count == 3 && claims[0].intent.amount == 1,
            "fractional prices round up once per order like the economy wallet");
    }
    {
        auto training = shared;
        MilitaryTrainingOrder trainee;
        trainee.id = 77; trainee.country_slot = 0; trainee.cell = post;
        trainee.days_total = 20; trainee.count = 50; trainee.from_unit = 0; trainee.to_unit = 1;
        training.core._training.push_back(trainee);
        training.dg.market_good[0] = 1;
        training.dg.country_cash[0] = 10000000;
        std::vector<MilitaryIntent> requests;
        training.core.run_procurement(training.dg, requests);
        ST_CHECK(training.core._purchase_orders.size() == 1 && training.core._purchase_orders.front().dest_handle == 77,
            "one training requirement uses its own market category");
        training.core.run_procurement(training.dg, requests);
        ST_CHECK(training.core._purchase_orders.size() == 1, "pending training purchase cannot repeat");
        auto intent = training.core._purchase_orders.front().intent;
        ST_CHECK(intent.count == 500, "50 of 100 trainees need 500 milli-goods, not one milli-good: " + std::to_string(intent.count));
        MilitaryIntentReceipt r;
        r.kind = intent.kind; r.source_id = intent.source_id; r.ok = 1;
        r.committed_count = 125; r.committed_amount = 125;
        {
            auto cancelled = training;
            auto &purchase = cancelled.core._purchase_orders.front();
            purchase.intent.cell = post;
            cancelled.core._training.clear();
            cancelled.core.settle_purchase(r);
            cancelled.core.settle_purchase(r);
            cancelled.core.reconcile_ledger();
            ST_CHECK(cancelled.core._ledger_received == 125 && cancelled.core._ledger_returned == 0 &&
                cancelled.core.stock_get(MILITARY_LOT_GARRISON, post, 0, 1) == 125 &&
                !cancelled.core.report().reconcile_delta, "cancelled training stores real paid goods without a fictitious return");
            cancelled.core._training.push_back(trainee);
            cancelled.core.run_procurement(cancelled.dg, requests);
            cancelled.core.reconcile_ledger();
            ST_CHECK(cancelled.core._training.front().issued_goods[0] == 125 &&
                cancelled.core._ledger_consumed == 125 && cancelled.core._purchase_orders.size() == 1 &&
                cancelled.core._purchase_orders.front().intent.count == 375 && !cancelled.core.report().reconcile_delta,
                "next training draws recovered goods before purchasing only the deficit");
        }
        {
            auto forged = training.core;
            forged._purchase_orders.front().real_good = 0;
            const auto bad = forged.encode(), before = training.core.encode();
            ST_CHECK(!training.core.restore(bad.data(), bad.size(), training.error) &&
                training.error == "pkmi_training_order_good_invalid" && training.core.encode() == before,
                "training purchase cannot change the original good across a checkpoint");
        }
        training.core.settle_purchase(r);
        training.core.run_procurement(training.dg, requests);
        ST_CHECK(training.core._purchase_orders.empty() && training.core._shipments.size() == 1,
            "travelling training purchase cannot repeat");
        {
            // A paid training shipment, not a synthetic ration convoy. Seed 9093,
            // batch 1 on day 2 rolls 22796 against an unguarded hostile cell.
            Sim captured;
            auto &c = captured.core;
            const auto transit = training.core.encode();
            ST_CHECK(captured.init(t, 9093) && c.restore(transit.data(), transit.size(), captured.error) &&
                c.encode() == transit && c._shipments.front().good == -1 && c._shipments.front().real_good == 1,
                "cold training cargo preserves category zero and its actual SKU");
            MilitaryWar war;
            war.id = 1; war.active = 1; war.attacker_slot = 0; war.defender_slot = 1;
            war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
            c._wars.push_back(war);
            const int army = c.create_army(1, post);
            ST_CHECK(army >= 0, "training interception holder");
            c._armies.cached_attack_q16[army] = MILITARY_Q16;
            captured.dg.day = c._last_day = 2;
            c.build_threat_fields(captured.dg);
            c.run_convoys(captured.dg, requests);
            c.reconcile_ledger();
            ST_CHECK(has_event(c, MILITARY_EVENT_CONVOY_INTERCEPTED) && c._shipments.empty() &&
                c._ledger_intercepted_out == 125 && c._ledger_intercepted_in == 125 && !c.report().reconcile_delta &&
                c.stock_get(MILITARY_LOT_ARMY, army, 1, 1) == 125 && !c.stock_get(MILITARY_LOT_ARMY, army, 1, -1) &&
                !c._training.front().issued_goods[0], "capture transfers the paid SKU once, never the category");
            const auto landed = c.encode();
            ST_CHECK(c.restore(landed.data(), landed.size(), captured.error) && c.encode() == landed &&
                c.stock_get(MILITARY_LOT_ARMY, army, 1, 1) == 125, "captured training SKU survives restore");
        }
        training.core.build_threat_fields(training.dg);
        auto &cargo = training.core._shipments.front();
        cargo.eta_day = 4;
        training.dg.day = 2;
        training.core.run_convoys(training.dg, requests);
        ST_CHECK(training.core._shipments.size() == 1 && training.core._training.front().equipment_ready == 0,
            "arrival does not bypass scheduled transport time");
        {
            auto forged = training.core;
            forged._shipments.front().quality = 5;
            const auto bad = forged.encode(), before = training.core.encode();
            ST_CHECK(!training.core.restore(bad.data(), bad.size(), training.error) &&
                training.error == "pkmi_training_shipment_good_invalid" && training.core.encode() == before,
                "training shipment cannot upgrade quality across a checkpoint");
            auto reduced = training.core;
            reduced._training.front().count = 10;
            auto arrival = training.dg;
            arrival.day = 4;
            reduced.run_convoys(arrival, requests);
            reduced.reconcile_ledger();
            ST_CHECK(reduced._ledger_consumed == 100 && reduced._ledger_returned == 0 &&
                reduced.stock_get(MILITARY_LOT_GARRISON, post, 0, 1) == 25 &&
                reduced._shipments.empty() && !reduced.report().reconcile_delta,
                "shrinking a trainee group during transit leaves the surplus in physical custody");
        }
        training.dg.day = 4;
        training.core.run_convoys(training.dg, requests);
        ST_CHECK(training.core._shipments.empty() && training.core._training.front().equipment_ready == 0 &&
            training.core._ledger_consumed == 125, "partial delivery reaches the actual training cell without completing the order");
        const auto checkpoint = training.core.encode();
        ST_CHECK(training.core.restore(checkpoint.data(), checkpoint.size(), training.error) &&
            training.core.encode() == checkpoint, "partial training survives a cold restore: " + training.error);
        auto corrupt = training.core;
        corrupt._training.front().issued_goods[0] = 501;
        const auto invalid_qty = corrupt.encode();
        ST_CHECK(!training.core.restore(invalid_qty.data(), invalid_qty.size(), training.error) &&
            training.error == "pkmi_bad_training_quantity" && training.core.encode() == checkpoint,
            "overfilled training slot rejected without a partial install");
        training.core.run_procurement(training.dg, requests);
        ST_CHECK(training.core._purchase_orders.size() == 1 && training.core._purchase_orders.front().intent.count == 375,
            "training buys only the outstanding quantity after restore");
        r.source_id = training.core._purchase_orders.front().intent.source_id;
        r.committed_count = r.committed_amount = 375;
        training.core.settle_purchase(r);
        training.core.settle_purchase(r);
        for (int left : {10, 0}) {
            auto reduced = training.core;
            auto arrival = training.dg;
            reduced._policies[0].auto_retrain = 0;
            reduced.lot_remove_casualties(MILITARY_LOT_GARRISON, post, 50 - left);
            reduced.run_training(arrival);
            const auto &rows = reduced.training();
            ST_CHECK(left ? (rows.size() == 1 && rows.front().count == 10 && rows.front().issued_goods[0] == 100 &&
                (rows.front().equipped_slot_mask & 1) && rows.front().days_done == 1) : rows.empty(),
                "only remaining local trainees can use previously fitted goods");
            const auto bytes = reduced.encode();
            ST_CHECK(reduced.restore(bytes.data(), bytes.size(), training.error) && reduced.encode() == bytes,
                "downsized training and incoming cargo survive restore: " + training.error);
            arrival.day = reduced._shipments.front().eta_day;
            reduced.build_threat_fields(arrival);
            reduced.run_convoys(arrival, requests);
            reduced.reconcile_ledger();
            ST_CHECK(reduced._ledger_consumed == 125 && reduced._ledger_received == 500 && !reduced._ledger_returned &&
                reduced._shipments.empty() && !reduced.report().reconcile_delta &&
                reduced.stock_get(MILITARY_LOT_GARRISON, post, 0, 1) == (left ? 375 : 0) &&
                reduced.stock_get(MILITARY_LOT_GARRISON, market, 0, 1) == (left ? 0 : 375),
                "downsizing never refunds fitted goods or consumes excess delivery");
        }
        training.dg.day = training.core._shipments.front().eta_day;
        training.core.build_threat_fields(training.dg);
        training.core.run_convoys(training.dg, requests);
        ST_CHECK(training.core._training.front().equipment_ready && training.core._ledger_consumed == 500 &&
            training.core._ledger_received == 500 && training.core._stocks.empty() && training.core._shipments.empty(),
            "exactly two paid deliveries fit one full training batch, no duplicate stock");
    }
    std::vector<MilitaryIntent> offers;
    shared.core.run_procurement(d, offers);
    int64_t promised = 0;
    for (auto &o : offers) if (o.kind == MILITARY_INTENT_PROCURE_GOOD) promised += o.amount;
    ST_CHECK(promised == 600, "two holders may promise the 600 cash balance only once: " + std::to_string(promised));
    {
        auto unpaid = shared;
        for (const auto &claim : shared.core._purchase_orders) {
            MilitaryIntentReceipt r;
            r.kind = MILITARY_INTENT_PROCURE_GOOD; r.source_id = claim.intent.source_id;
            r.ok = 1; r.committed_count = claim.intent.count;
            unpaid.core.settle_purchase(r);
        }
        ST_CHECK(unpaid.core.stocks().empty() && unpaid.core._shipments.empty() &&
            unpaid.core._ledger_received == 0, "unpaid receipts cannot create stock or cargo");
    }
    offers.clear();
    shared.core.run_procurement(d, offers);
    ST_CHECK(shared.core._purchase_orders.size() == 2, "unsettled commitments still reserve cash");
    d.country_cash[0] = 10000;
    offers.clear();
    shared.core.run_procurement(d, offers);
    int64_t incremental = 0;
    for (auto &o : offers) if (o.kind == MILITARY_INTENT_PROCURE_GOOD) incremental += o.amount;
    ST_CHECK(incremental == 400 && shared.core.stocks().empty(),
        "outstanding orders suppress duplicate purchasing without counting as supplies");
    // Keep quantities balanced and change only the identity, never the live world.
    const auto rejects_good = [&](auto mutate, const char *reason) {
        auto forged = shared.core;
        mutate(forged);
        const auto bytes = forged.encode(), before = shared.core.encode();
        return !shared.core.restore(bytes.data(), bytes.size(), shared.error) && shared.error == reason &&
            shared.core.encode() == before;
    };
    ST_CHECK(rejects_good([](MilitaryCore &c) { c._purchase_orders.front().stock_good = 1; },
        "pkmi_bad_purchase_orders"), "ordinary order cannot substitute another valid SKU");
    ST_CHECK(rejects_good([](MilitaryCore &c) { c._purchase_orders.front().real_good = 1; },
        "pkmi_bad_purchase_orders"), "ordinary order cannot preselect another return SKU");
    ST_CHECK(rejects_good([](MilitaryCore &c) {
        auto &o = c._purchase_orders.front(); o.intent.good = o.stock_good = c.catalog().economy_good_count;
    }, "pkmi_bad_purchase_orders"), "matching out-of-catalog order identities rejected");
    {
        auto repair = shared.core;
        auto &order = repair._purchase_orders.front();
        order.channel = 1;
        order.real_good = order.stock_good;
        const auto bytes = repair.encode();
        ST_CHECK(repair.restore(bytes.data(), bytes.size(), shared.error) && repair.encode() == bytes,
            "maintenance and ordinary procurement encodings survive restore together");
    }
    auto saved_claims = shared.core._purchase_orders;
    for (const auto &pending : saved_claims) {
        MilitaryIntentReceipt received;
        received.kind = MILITARY_INTENT_PROCURE_GOOD; received.source_id = pending.intent.source_id;
        received.ok = 1; received.committed_count = pending.intent.count; received.committed_amount = pending.intent.amount;
        shared.core.settle_purchase(received);
    }
    offers.clear();
    shared.core.run_procurement(d, offers);
    ST_CHECK(!shared.core._shipments.empty() && shared.core._purchase_orders.empty() &&
        shared.core.stock_units(0, MILITARY_LOT_GARRISON, post, MILITARY_SUPPLY_RATION) == 0,
        "settled but travelling supply blocks duplicate orders, not available for consumption");
    ST_CHECK(rejects_good([](MilitaryCore &c) { c._shipments.front().real_good = 1; },
        "pkmi_bad_freight"), "stranded cargo cannot change SKU on unload");
    ST_CHECK(rejects_good([](MilitaryCore &c) { c._shipments.front().good = -1; },
        "pkmi_bad_freight"), "only training cargo may encode a category");
    ST_CHECK(rejects_good([](MilitaryCore &c) { c._shipments.front().good = c.catalog().economy_good_count; },
        "pkmi_bad_freight"), "ordinary cargo rejects an out-of-catalog SKU");
    ST_CHECK(rejects_good([](MilitaryCore &c) { c._shipments.front().real_good = -2; },
        "pkmi_bad_freight"), "unknown absent-good sentinel rejected");
    {
        auto repair = shared.core;
        auto &batch = repair._shipments.front();
        batch.real_good = batch.good; // Maintenance repeats the SKU; regular supply uses -1.
        const auto bytes = repair.encode();
        ST_CHECK(repair.restore(bytes.data(), bytes.size(), shared.error) && repair.encode() == bytes,
            "implicit and explicit matching transport SKUs survive restore");
    }
    shared.core.build_threat_fields(d);
    shared.core._cell_controller[post] = 1;
    d.day = 200;
    shared.core.run_convoys(d, offers);
    ST_CHECK(shared.core._shipments.size() == 2 && shared.core._shipments.front().blocked_days == 1 &&
        shared.core.stock_get(MILITARY_LOT_GARRISON, post, 0, 0) == 0,
        "overdue cargo cannot teleport through a lost destination");
    shared.core._cell_controller[post] = 0;
    ++d.day;
    shared.core.run_convoys(d, offers);
    ST_CHECK(shared.core._shipments.empty() && shared.core.stock_get(MILITARY_LOT_GARRISON, post, 0, 0) == 500,
        "restored access delivers paid cargo once");
    ST_CHECK(rejects_good([](MilitaryCore &c) { c._stocks.front().good = -1; },
        "pkmi_bad_stock_row"), "physical stock cannot contain a training category");
    ST_CHECK(rejects_good([](MilitaryCore &c) { c._stocks.front().good = c.catalog().economy_good_count; },
        "pkmi_bad_stock_row"), "ordinary stock rejects an out-of-catalog SKU");
    return true;
}

bool test_training_with_empty_slot(const MilitaryTerrainInput &t, std::string &report) {
    MilitaryCatalog catalog = make_catalog();
    catalog.economy_good_count = 3;
    catalog.categories.push_back({"armor", {2}, {1}});
    MilitaryUnitType &infantry = catalog.units[1];
    infantry.training_days = 3;
    infantry.slot_count = 2;
    infantry.slot_category[1] = 1;
    infantry.slot_min_quality[1] = 1;
    infantry.slot_qty_per_100[0] = 10 * MILITARY_GOODS_SCALE;
    infantry.slot_qty_per_100[1] = 10 * MILITARY_GOODS_SCALE;
    infantry.slot_power_weight_q16[0] = 3 * MILITARY_Q16 / 4;
    infantry.slot_power_weight_q16[1] = MILITARY_Q16 / 4;
    const int32_t attack = infantry.attack_q16;
    Sim sim;
    ST_CHECK(sim.init(t, 9490, std::move(catalog)), "empty slot: world configured");
    sim.dg.country_equipment_available.assign(9, 0);
    sim.dg.country_equipment_available[1] = 1; // producible arms, no inventory
    for (size_t row = 0; row < sim.dg.market_good.size(); ++row) {
        if (sim.dg.market_good[row] == 1) sim.dg.market_sellable[row] = 0;
    }
    const int32_t cell = sim.dg.market_cell.front();
    MilitaryCommand barracks;
    barracks.cell = cell;
    barracks.unit_to = 0;
    ST_CHECK(sim.submit(MCMD_STATE_BUILD, 0, barracks), "empty slot: build barracks");
    MilitaryCommand target;
    target.value = 30;
    ST_CHECK(sim.submit(MCMD_FORCE_SET_TARGET, 0, target), "empty slot: recruit");
    ST_STEP(sim, 20);
    ST_CHECK(garrison_at(sim.core, cell) == 30, "empty slot: exactly 30 recruits");
    MilitaryCommand train;
    train.cell = cell;
    train.unit_from = 0;
    train.unit_to = 1;
    train.count = 30;
    ST_CHECK(sim.submit(MCMD_TRAIN, 0, train), "empty slot: training accepts the order");
    ST_STEP(sim, 27);
    ST_CHECK(sim.core.training().size() == 1 && sim.core.training()[0].days_done == 0,
        "empty slot: zero inventory of unlocked arms still blocks training");
    sim.dg.market_sellable[1] = 500000;
    ST_STEP(sim, 34);
    ST_CHECK(sim.core.training().empty(), "empty slot: training graduates without locked armor");
    MilitaryCommand form;
    form.cell = cell;
    form.ints = {1, 30};
    ST_CHECK(sim.submit(MCMD_ARMY_CREATE, 0, form), "empty slot: form the trained unit");
    ST_STEP(sim, 35);
    const int32_t army = sim.army_of(0);
    ST_CHECK(army >= 0 && sim.core.armies().cached_headcount[army] == 30,
        "empty slot: all 30 trained soldiers form the army");
    const int32_t lot = military_lot_head(sim.core, MILITARY_LOT_ARMY, army);
    ST_CHECK(lot >= 0 && sim.core.lots().count[lot] == 30 && sim.core.lots().partial_equipment[lot] != 0,
        "empty slot: the unfilled kit follows the soldiers into the army");
    sim.core.refresh_army_cache(army);
    const int64_t condition = std::clamp<int64_t>(sim.core.lots().condition_q16[lot],
        MILITARY_Q16 / 2, MILITARY_Q16);
    const int64_t strength = 30 * 3 * MILITARY_Q16 / 4;
    const int64_t expected = (strength * (MILITARY_Q16 / 2 + condition / 2) /
        MILITARY_Q16) * attack / MILITARY_Q16;
    const auto observed = sim.core.armies().cached_attack_q16[army];
    ST_CHECK(observed == expected,
        "empty slot: only the delivered 75-percent equipment weight contributes to attack (actual=" +
        std::to_string(observed) + ", expected=" + std::to_string(expected) +
        ", kit=" + std::to_string(sim.core.lots().partial_equipment[lot]) + ")");
    const auto saved = sim.core.encode();
    ST_CHECK(sim.core.restore(saved.data(), saved.size(), sim.error) && sim.core.encode() == saved,
        "empty slot: exact PKMI round trip preserves the missing equipment");
    MilitaryCommand disband;
    disband.army = sim.core.army_handle(army);
    ST_CHECK(sim.submit(MCMD_ARMY_DISBAND, 0, disband), "empty slot: return the lot to garrison");
    sim.dg.country_equipment_available[2] = 1;
    sim.dg.market_cell.push_back(cell);
    sim.dg.market_good.push_back(2);
    sim.dg.market_sellable.push_back(500000);
    sim.dg.market_price.push_back(20000);
    bool bought_armor = false;
    for (int32_t day = 0; day < 12; ++day) {
        ST_STEP(sim, sim.day + 1);
        for (const MilitaryIntent &intent : sim.last) {
            if (intent.kind == MILITARY_INTENT_PROCURE_GOOD && intent.good == 2) bought_armor = true;
        }
    }
    ST_CHECK(bought_armor, "empty slot: newly unlocked armor is procured through the market");
    const MilitaryLotStore &lots = sim.core.lots();
    int64_t filled = 0;
    for (size_t row = 0; row < lots.active.size(); ++row) {
        if (lots.active[row] && lots.unit_type[row] == 1 && lots.partial_equipment[row] == 0)
            filled += lots.count[row];
    }
    ST_CHECK(filled == 30, "empty slot: re-equipment fills the 30 missing armor slots");

    std::fill(sim.dg.country_equipment_available.begin(), sim.dg.country_equipment_available.end(), 0);
    for (size_t row = 0; row < sim.dg.market_good.size(); ++row) {
        if (sim.dg.market_good[row] >= 1) sim.dg.market_sellable[row] = 0;
    }
    MilitaryCommand quality;
    quality.value = 0;
    ST_CHECK(sim.submit(MCMD_CONFIG_SET_QUALITY_POLICY, 0, quality),
        "quality upgrade: request better equipment for a complete kit");
    ST_STEP(sim, sim.day + 14);
    int64_t retained = 0;
    for (size_t row = 0; row < lots.active.size(); ++row) {
        if (lots.active[row] && lots.unit_type[row] == 1 && lots.partial_equipment[row] == 0)
            retained += lots.count[row];
    }
    ST_CHECK(retained == 30 && sim.core.training().empty(),
        "quality upgrade: unavailable replacements leave all 30 complete kits in service");
    return true;
}

// --- 12. Physical maintenance (design §2/§3, plan S2-4/S3): the demand carry,
// the min-ratio consumption rule and the buy/settle handover.
//
// The synthetic digest publishes dense goods 0 and 1 on every 37th cell, so the
// recipe below is expressible without touching the harness market.
bool test_maintenance(const MilitaryTerrainInput &t, std::string &report) {
    // ---- (a) fixed-point carry: a rate that is not a whole milli-good/day ----
    // 2^32/3 = one third of a milli-good per day. A truncating implementation
    // consumes 0 every day; a carrying one consumes 1 milli-good every third
    // day, i.e. exactly 100 over 300 days.
    MilitaryCatalog carry_catalog = make_catalog();
    ST_CHECK(!carry_catalog.state_buildings.empty(), "maintenance: synthetic catalog has a barracks");
    carry_catalog.state_buildings[0].repair_materials.clear();
    carry_catalog.state_buildings[0].repair_materials.push_back({0, 1431655765ll});
    int32_t near_cell = -1;
    for (int32_t c = 0; c < t.cell_count && near_cell < 0; ++c) {
        if (c % kW >= 14) continue;                 // country 0 owns columns 0..13
        if (c % 37 == 0) near_cell = c;             // a market cell of its own
    }
    ST_CHECK(near_cell >= 0, "maintenance: a market cell of country 0 exists");
    {
        Sim sim;
        ST_CHECK(sim.init(t, 9401, carry_catalog), "maintenance carry fixture init");
        MilitaryCommand c;
        c.cell = near_cell;
        c.unit_to = 0;
        ST_CHECK(sim.submit(MCMD_STATE_BUILD, 0, c), "maintenance carry: barracks accepted");
        // The barracks needs a few days to finish, so count only the days that
        // actually produced demand: with a rate of exactly one third of a
        // milli-good per day, `active` such days must sum to floor(active / 3).
        // A truncating implementation would sum to 0 - that is the whole point of
        // the persisted carry.
        int64_t need_total = 0;
        int64_t row_days = 0;      // days the repair object existed (demand days)
        int64_t emit_days = 0;     // days a whole milli-good was actually due
        for (int32_t day = 0; day < 300; ++day) {
            if (!sim.step()) { ST_CHECK(false, "maintenance carry: day failed"); break; }
            const MilitaryReport &rep = sim.core.report();
            const int64_t need = rep.maintenance_need_goods;
            need_total += need;
            if (rep.maintenance_rows > 0) ++row_days;
            if (need > 0) ++emit_days;
        }
        const int64_t expected = row_days / 3;
        ST_CHECK(row_days > 250,
                 ("maintenance carry: the repair object existed for most of the run ("
                  + std::to_string(row_days) + " days)").c_str());
        ST_CHECK(emit_days == expected,
                 ("maintenance carry: one milli-good falls due every third day (" +
                  std::to_string(emit_days) + " vs " + std::to_string(expected) + ")").c_str());
        ST_CHECK(need_total == expected,
                 ("maintenance carry: one third of a milli-good per day accumulates to "
                  "floor(days/3) (expected " + std::to_string(expected) + ", got " +
                  std::to_string(need_total) + ")").c_str());
    }
    // ---- (b) min-ratio consumption + buy/settle handover --------------------
    MilitaryCatalog trade_catalog = make_catalog();
    trade_catalog.state_buildings[0].repair_materials.clear();
    trade_catalog.state_buildings[0].repair_materials.push_back({0, 42949672960ll});  // 10/day
    trade_catalog.state_buildings[0].repair_materials.push_back({1, 85899345920ll});  // 20/day
    Sim sim;
    ST_CHECK(sim.init(t, 9402, trade_catalog), "maintenance trade fixture init");
    {
        MilitaryCommand c;
        c.cell = near_cell;
        c.unit_to = 0;
        ST_CHECK(sim.submit(MCMD_STATE_BUILD, 0, c), "maintenance trade: barracks accepted");
    }
    int64_t need_total = 0, met_total = 0;
    for (int32_t day = 0; day < 60; ++day) {
        if (!sim.step()) { ST_CHECK(false, "maintenance trade: day failed"); break; }
        need_total += sim.core.report().maintenance_need_goods;
        met_total += sim.core.report().maintenance_met_goods;
    }
    ST_CHECK(need_total > 0, "maintenance trade: the recipe produces demand");
    ST_CHECK(met_total > 0, "maintenance trade: bought materials were consumed");
    ST_CHECK(sim.max_abs_reconcile == 0, "maintenance trade: ledger reconcile_delta == 0");
    // A financed country must never let a stocked building starve: the buy pass
    // keeps a 10-day cover, so by the end of the window the building is repaired.
    bool found_building = false;
    for (const MilitaryMaintenanceRow &row : sim.core.maintenance_rows()) {
        if (row.kind != 0) continue;
        found_building = true;
        ST_CHECK(row.ratio_bp >= 5000,
                 ("maintenance trade: a financed building stays repaired (ratio_bp=" +
                  std::to_string(row.ratio_bp) + ")").c_str());
    }
    ST_CHECK(found_building, "maintenance trade: the barracks is a repair object");
    return true;
}

bool test_supply_facilities(const MilitaryTerrainInput &t, std::string &report) {
    auto catalog = make_catalog();
    for (int role = 3; role <= 5; ++role) {
        MilitaryStateBuilding b;
        b.id = "network_" + std::to_string(role);
        b.economy_building_id = role;
        b.role = (uint8_t)role;
        b.capacity = 1000 * role;
        b.build_days = 2;
        b.repair_materials.push_back({0, 1LL << 32});
        catalog.state_buildings.push_back(b);
    }
    Sim sim;
    ST_CHECK(sim.init(t, 9087, catalog), "network facility fixture");
    const auto cell = cell_at(5, 12);
    for (int i = 1; i <= 3; ++i) sim.record_lot(cell, i);
    sim.record_lot(cell, 1);
    ST_STEP(sim, 1);
    ST_CHECK(sim.core.maintenance_rows().empty(), "unbuilt supply facilities have no capacity or upkeep");
    ST_STEP(sim, 2);
    ST_STEP(sim, 3);
    const auto *state = sim.core.cell_state(cell, false);
    ST_CHECK(state && state->college_tier == -1 && state->fort_tier == -1 && sim.core.posts_for_cell(cell, 0) == 0,
        "supply facilities never grant college, fort or barracks benefits");
    const auto &rows = sim.core.maintenance_rows();
    ST_CHECK(rows.size() == 3 && rows[0].units == 2 && rows[1].units == 1 && rows[2].units == 1,
        "completed facilities stack by building type and own a maintenance window each");
    const auto &network = sim.core._policies[0].network;
    ST_CHECK(network.facilities.size() == 1 && network.facilities.count(cell) &&
        network.facilities.at(cell).storage == 6000 && network.facilities.at(cell).handling == 4000 &&
        network.facilities.at(cell).receiving == 5000 && network.facilities.at(cell).depot == cell &&
        network.facilities.at(cell).capacity == network.capacity && network.capacity >= 5000,
        "idle logistics map co-locates all three roles, preserving regional throughput without demand");
    auto isolated = sim;
    isolated.lots.clear();
    isolated.record_lot(cell, 2);
    ST_STEP(isolated, 4);
    ST_STEP(isolated, 5);
    ST_STEP(isolated, 6);
    const auto &alone = isolated.core._policies[0].network;
    ST_CHECK(alone.facilities.count(cell) && alone.facilities.at(cell).depot == -1 && !alone.capacity,
        "orphan hub stays visible without inventing a depot connection");
    sim.lots.clear();
    ST_STEP(sim, 4);
    ST_CHECK(sim.core._policies[0].network.facilities.empty(), "demolition removes the map site immediately");
    ST_CHECK(sim.core.maintenance_rows().empty() && sim.core.report().state_cache_repairs == 0,
        "demolition clears network capacity without a stale-cache repair");
    catalog.state_buildings.back().role = 6;
    ST_CHECK(!sim.core.configure(catalog, 9087, sim.error), "unknown facility role rejected, never a college");
    return true;
}

bool test_procurement(const MilitaryTerrainInput &terrain, std::string &report) {
    return test_supply_facilities(terrain, report) && test_stock_procurement(terrain, report) &&
           test_training_with_empty_slot(terrain, report);
}
