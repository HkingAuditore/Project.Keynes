// Same roster, different delivery cadence. Check actual allocations and path
// requests, independent of machine speed and the population of a shipment.
bool test_corps_delivery_scale(const MilitaryTerrainInput &t, std::string &report) {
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
