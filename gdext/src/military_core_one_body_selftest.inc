// Same roster, different delivery cadence. Check actual allocations and path
// requests, independent of machine speed and the population of a shipment.
bool test_corps_delivery_scale(const MilitaryTerrainInput &t, std::string &report) {
    {
        Sim sim;
        ST_CHECK(sim.init(t, 948), "civilian course fixture");
        ST_STEP(sim, 1);
        auto &c = sim.core;
        auto &d = sim.dg;
        const int home = d.country_capital_cell[0];
        c.cell_state(home, true)->barracks_count[0] = 10;
        MilitaryCorps group;
        group.id = c._next_corps_id++; group.country = handle_for(0); group.quotas = {0, 100};
        c._corps.push_back(group);
        c._policies[0].effective_target = 100;
        c._policies[0].levy_enabled = 0;
        d.cell_unemployed[home] = 60;
        d.cell_population[home] = 150;
        MilitaryTrainingOrder order;
        order.id = c._next_id++; order.country_slot = 0; order.corps = group.id;
        order.to_unit = 0; order.cell = home; order.count = 100; order.days_total = 1;
        c._training.push_back(order);
        c.set_controller(home, 1);
        c.run_training(d);
        ST_CHECK(c._training.size() == 1 && !c._training[0].days_done && !c.country_soldiers(0),
            "occupied barracks freeze without reserving a civilian");
        c.clear_controller(home);
        c.run_training(d);
        std::vector<MilitaryIntent> intents;
        c.plan_inductions(d, intents);
        ST_CHECK(intents.size() == 1 && intents.front().count == 60 && !c.country_soldiers(0),
            "100 completed seats, only 60 volunteers, no soldiers before settlement");
        {
            auto shared = c;
            shared._corps.front().transfers.clear();
            shared._corps.front().quotas[1] = 50;
            auto second = shared._corps.front();
            second.id = shared._next_corps_id++;
            shared._corps.push_back(second);
            shared._training.front().count = 50;
            auto other = shared._training.front();
            other.id = shared._next_id++; other.corps = second.id;
            shared._training.push_back(other);
            std::vector<MilitaryIntent> requests;
            shared.plan_inductions(d, requests);
            ST_CHECK(requests.size() == 2 && requests[0].count == 50 && requests[1].count == 10 &&
                requests[0].source_id != requests[1].source_id, "two corps claim only 60 available civilians in stable order");
        }
        auto bytes = c.encode();
        const std::vector<MilitaryIntent> empty;
        auto rogue = c;
        const auto body = rogue.create_army(0, home);
        auto stray = rogue.lot_find_or_create(MILITARY_LOT_ARMY, body, 0, 0, 256);
        rogue._lots.count[stray] = 6;
        rogue.refresh_army_cache(body);
        const auto detached = rogue.encode();
        ST_CHECK(!c.restore(detached.data(), detached.size(), sim.error, &empty, &empty, &empty) &&
            sim.error == "pkmi_unassigned_army" && c.encode() == bytes, "game archive refuses an invisible sixth soldier unit");
        auto bad = c;
        bad._training[0].corps += 100;
        const auto bogus = bad.encode();
        ST_CHECK(!c.restore(bogus.data(), bogus.size(), sim.error) && c.encode() == bytes,
            "reject an orphan course without replacing the live roster");
        ST_CHECK(c.restore(bytes.data(), bytes.size(), sim.error), "restore pending induction: " + sim.error);
        for (const int fill : {60, 15}) {
            MilitaryIntentReceipt r;
            r.kind = MILITARY_INTENT_ARMY_EMBARK; r.cell = home; r.country_handle = group.country;
            r.source_id = intents.front().source_id; r.ok = 1; r.committed_count = fill;
            c.reconcile_receipts({r, r});
            c.run_corps_reinforcement(d);
            ST_CHECK(c._corps.front().armies.size() == 1 && c.country_soldiers(0) == (fill == 60 ? 60 : 75) &&
                c._training.size() == 1 && c._training[0].days_done == 1 && c._training[0].count == (fill == 60 ? 40 : 25),
                "a duplicate receipt cannot spend progress twice");
            if (fill == 60) {
                auto partial = c.encode();
                ST_CHECK(c.restore(partial.data(), partial.size(), sim.error) && c._training.front().count == 40,
                    "40 ready seats survive a partial-fill cold load: " + sim.error);
                d.cell_unemployed[home] = 15;
                intents.clear();
                c.plan_inductions(d, intents);
                ST_CHECK(intents.size() == 1 && intents.front().count == 15, "15 further volunteers need no retraining");
            }
        }
        {
            auto rebuilt = c;
            auto field = d;
            const int alternate = cell_at(6, 12);
            field.cell_owner_slot[alternate] = 0;
            field.cell_population[alternate] = 100;
            auto &g = rebuilt._corps.front();
            g.rally_cell = alternate;
            const auto old = g.armies.front();
            int slot = -1;
            ST_CHECK(rebuilt.resolve_army(old, slot), "formation exists before destruction");
            rebuilt.destroy_army(slot);
            ST_CHECK(g.armies.empty() && g.id == group.id && g.quotas == group.quotas && !rebuilt.country_soldiers(0),
                "annihilation preserves identity and opens the whole establishment");
            rebuilt.set_controller(alternate, 1);
            ST_CHECK(rebuilt.corps_rally(g, field) == home, "occupied rally point falls back to capital");
            rebuilt.clear_controller(alternate);
            intents.clear();
            rebuilt.plan_inductions(field, intents);
            ST_CHECK(!intents.empty() && intents.front().count == 15 && g.armies.empty(), "empty corps orders replacements automatically");
            MilitaryIntentReceipt r;
            r.kind = MILITARY_INTENT_ARMY_EMBARK; r.cell = home; r.country_handle = group.country;
            r.source_id = intents.front().source_id; r.ok = 1; r.committed_count = 15;
            rebuilt.reconcile_receipts({r});
            rebuilt.run_corps_reinforcement(field);
            ST_CHECK(g.armies.size() == 1 && g.id == group.id && g.armies.front() != old &&
                rebuilt.resolve_army(g.armies.front(), slot) && rebuilt._armies.cell[slot] == alternate &&
                rebuilt._armies.cached_headcount[slot] == 15, "new body assembles at the designated rally point under the old identity");
        }
        d.cell_owner_slot[home] = 1;
        c.run_training(d);
        ST_CHECK(c._training.empty() && c.country_soldiers(0) == 75 && !c.country_soldiers(1),
            "cession cancels the final 25 seats without passing on personnel");
    }
    for (int batches : {1, 10, 100}) {
        Sim sim;
        ST_CHECK(sim.init(t, 941), "delivery fixture");
        ST_STEP(sim, 1);
        auto &core = sim.core;
        auto &d = sim.dg;
        const int home = d.country_capital_cell[0];
        const auto lot = core.lot_find_or_create(MILITARY_LOT_GARRISON, home, 0, 0, 0, MILITARY_Q16, 0);
        core._lots.count[lot] = 120;
        core._corps.emplace_back();
        auto &row = core._corps.front();
        row.country = handle_for(0);
        row.id = core._next_corps_id++;
        std::vector<MilitaryIntentReceipt> receipts;
        for (int n = 1; n <= batches + 2; ++n) {
            core.reconcile_receipts(receipts);
            receipts.clear();
            row.quotas = {0, std::min(n, batches) * (100 / batches)};
            d.cell_soldiers[home] = core._lots.count[lot];
            core.run_corps_reinforcement(d);
            for (const auto &intent : core._lane_intents) {
                MilitaryIntentReceipt r;
                r.kind = intent.kind; r.source_id = intent.source_id; r.cell = intent.cell;
                r.committed_count = intent.count; r.ok = 1;
                receipts.push_back(r);
            }
            core._lane_intents.clear();
        }
        int32_t slot = -1;
        ST_CHECK(row.armies.size() == 1 && row.transfers.empty() && row.incoming.empty() &&
            core.resolve_army(row.armies.front(), slot) &&
            std::count(core._armies.active.begin(), core._armies.active.end(), 1) == 1 &&
            core._armies.cached_headcount[slot] == 100 && core._lots.count[lot] == 20,
            std::to_string(batches) + " deliveries: one active slot, 100 present, 20 at home");
        core._path_daily_requests.assign(3, 0);
        MilitaryCommand order;
        order.op = MCMD_CORPS_MOVE; order.country = row.country; order.other = row.id;
        order.cell = cell_at(6, 12);
        core.apply_field_order(order, 1);
        ST_CHECK(core._path_daily_requests[0] == 1 && core._armies.path_len[slot] > 0,
            "one march request independent of delivery count");
    }
    return true;
}
