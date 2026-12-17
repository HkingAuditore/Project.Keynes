// Exercise the same order planner as the independent-market network fixture.
// One national quote has two physical pickups. Neither is the logical anchor.
bool test_national_pickups(const Sim &base, int32_t depot, std::string &report) {
    auto sim = base;
    auto &world = sim.core;
    auto &view = sim.dg;
    const int32_t anchor = cell_at(1, 1);
    const int32_t a = cell_at(9, 10), b = cell_at(9, 14);
    view.market_cell = {anchor};
    view.market_sellable = {800};  // one daily allowance of 400, each local buffer wants 250
    view.cell_has_merchant.assign(view.cell_owner_slot.size(), 0);
    view.pickup_market_anchor.assign(view.cell_owner_slot.size(), -1);
    std::vector<MilitaryIntent> issued;
    {
        auto empty = world;
        empty.run_procurement(view, issued);
        ST_CHECK(empty.purchase_orders().empty(), "national quote alone cannot supply a pickup");
    }
    for (int32_t cell : {a, b}) {
        view.cell_has_merchant[cell] = 1;
        view.pickup_market_anchor[cell] = anchor;
    }
    issued.clear();
    world.run_procurement(view, issued);
    int64_t first = 0, second = 0;
    std::vector<MilitaryIntent> requests;
    for (const auto &order : world.purchase_orders()) {
        const auto &intent = order.intent;
        ST_CHECK(intent.good == 0 && intent.amount == intent.count &&
            (intent.cell == a || intent.cell == b) && order.destination_cell != depot,
            "national purchase uses a physical merchant and the common price");
        (intent.cell == a ? first : second) += intent.count;
        requests.push_back(intent);
    }
    ST_CHECK(first > 0 && second > 0 && first + second == 400 && world.ledger_stock_total() == 0 &&
        world.ledger_transit_total() == 0 && world.inventory_by_good(0).at(0).ordered == 400,
        "two local requests share exactly one national sale allowance before payment: " +
            std::to_string(first) + "/" + std::to_string(second));
    auto loaded = base.core;
    const auto pending = world.encode();
    ST_CHECK(loaded.restore(pending.data(), pending.size(), sim.error, nullptr, &requests) &&
        loaded.encode() == pending, "national pending orders restore with matching bridge: " + sim.error);
    auto wrong = requests;
    wrong.front().cell = anchor;
    ST_CHECK(!loaded.restore(pending.data(), pending.size(), sim.error, nullptr, &wrong) &&
        loaded.encode() == pending, "substituting the capital for a pickup is rejected atomically");
    for (const auto &request : requests) {
        MilitaryIntentReceipt receipt;
        receipt.kind = MILITARY_INTENT_PROCURE_GOOD;
        receipt.source_id = request.source_id;
        receipt.ok = 1;
        receipt.committed_count = request.count;
        receipt.committed_amount = request.amount;
        world.settle_purchase(receipt);
        loaded.settle_purchase(receipt);
        loaded.settle_purchase(receipt);
        ST_CHECK(world.encode() == loaded.encode() && !world.shipments().empty() &&
            world.shipments().back().origin_cell == request.cell,
            "each receipt ships once from its own merchant");
    }
    const auto paid = world.encode();
    ST_CHECK(world.purchase_orders().empty() && world.ledger_transit_total() == 400 &&
        loaded.restore(paid.data(), paid.size(), sim.error) && loaded.encode() == paid,
        "paid national purchases restore in transit: " + sim.error);
    world.build_threat_fields(view);
    loaded.build_threat_fields(view);
    for (int day = 0; day < 8; ++day) {
        ++view.day;
        world._last_day = loaded._last_day = view.day;
        std::vector<MilitaryIntent> live, cold;
        world.run_convoys(view, live);
        loaded.run_convoys(view, cold);
        world.reconcile_ledger();
        loaded.reconcile_ledger();
        ST_CHECK(!world.report().reconcile_delta && !loaded.report().reconcile_delta &&
            world.ledger_transit_total() + world.ledger_stock_total() == 400 &&
            world.encode() == loaded.encode() && world.state_hash() == loaded.state_hash(),
            "eight convoy passes conserve national purchases across restore");
    }
    ST_CHECK(world.shipments().empty() && world.ledger_stock_total() == 400,
        "national purchases arrive at their actual destinations");
    return true;
}
