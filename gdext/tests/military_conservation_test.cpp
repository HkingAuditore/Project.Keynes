// M4-A05 evidence: military_core_purchase_settlement.inc credits _ledger_received
// by quantity, but selects stock_good separately. Swapping two goods preserves
// reconcile_delta. Repro: two equally sized orders, unequal partial fills in
// reverse order, local stock vs remote shipment, then replay after cold load.
// Check each SKU and holder independently, not just the aggregate ledger.
// Standalone: link military_core*.cpp except military_core_selftest.cpp.
#include "../src/military_core_selftest.cpp"
#include <cstdio>

#define REQUIRE(expr) do { if (!(expr)) { std::fprintf(stderr, "line %d: %s\n", __LINE__, #expr); return 1; } } while (0)

int main() {
    using namespace pk;
    const auto terrain = make_hex_terrain(kW, kH);
    Sim live, cold;
    REQUIRE(live.init(terrain, 104172) && cold.init(terrain, 104172));
    const int source = cell_at(5, 12), target = cell_at(6, 12);
    auto &c = live.core;
    c._last_day = live.dg.day = 1;
    std::vector<MilitaryIntent> issued;
    for (int good : {0, 1, 0, 1}) {
        MilitaryIntent buy;
        buy.kind = MILITARY_INTENT_PROCURE_GOOD;
        buy.country_a = live.dg.country_handle[0];
        buy.cell = source; buy.good = good; buy.count = 1000; buy.amount = 50000;
        MilitaryPurchaseOrder order;
        order.stock_good = good;
        order.dest_kind = MILITARY_LOT_WAREHOUSE;
        order.destination_cell = order.dest = good ? target : source;
        order.days = good; order.route_cost_q16 = good * MILITARY_Q16;
        c.queue_purchase(buy, order, issued);
    }
    REQUIRE(issued.size() == 4 && c.ledger_stock_total() == 0 && c.ledger_transit_total() == 0);
    const auto pending = c.encode();
    auto &r = cold.core;
    auto wrong = issued;
    std::swap(wrong[0].good, wrong[1].good);
    const auto untouched = r.encode();
    REQUIRE(!r.restore(pending.data(), pending.size(), cold.error, nullptr, &wrong));
    REQUIRE(cold.error == "pkmi_purchase_receipt_invalid" && r.encode() == untouched);
    REQUIRE(r.restore(pending.data(), pending.size(), cold.error, nullptr, &issued));
    REQUIRE(r.encode() == pending);
    auto fill = [&](int index, int count, int cash, bool ok) {
        MilitaryIntentReceipt receipt;
        receipt.kind = MILITARY_INTENT_PROCURE_GOOD;
        receipt.source_id = issued[index].source_id;
        receipt.country_handle = issued[index].country_a;
        receipt.ok = ok; receipt.committed_count = count; receipt.committed_amount = cash;
        r.settle_purchase(receipt);
    };
    fill(3, 1000, 50000, false); // stale payload on refusal
    fill(2, 1000, 0, true);      // no transfer without payment
    REQUIRE(r.purchase_orders().size() == 2 && !r.ledger_stock_total() && !r.ledger_transit_total());
    fill(1, 317, 3170, true);
    fill(0, 641, 6410, true);
    r.reconcile_ledger();
    REQUIRE(r.purchase_orders().empty() && !r.report().reconcile_delta);
    REQUIRE(r.ledger_stock_total() == 641 && r.ledger_transit_total() == 317);
    REQUIRE(r.stock_get(MILITARY_LOT_WAREHOUSE, source, 0, 0) == 641);
    REQUIRE(r.shipments().size() == 1 && r.shipments()[0].good == 1 && r.shipments()[0].dest == target);
    const auto paid = r.encode();
    REQUIRE(r.restore(paid.data(), paid.size(), cold.error) && r.encode() == paid);
    for (int i = 0; i < 4; ++i) fill(i, 1000, 50000, true);
    REQUIRE(r.encode() == paid);
    cold.dg.day = r._last_day = 2;
    r.build_threat_fields(cold.dg);
    std::vector<MilitaryIntent> out;
    r.run_convoys(cold.dg, out);
    r.reconcile_ledger();
    REQUIRE(r.shipments().empty() && r.ledger_stock_total() == 958 && !r.report().reconcile_delta);
    REQUIRE(r.stock_get(MILITARY_LOT_WAREHOUSE, source, 0, 0) == 641);
    REQUIRE(r.stock_get(MILITARY_LOT_WAREHOUSE, target, 0, 1) == 317);
    REQUIRE(r.inventory_by_good(1).empty() && r.inventory_by_good(2).empty());
    std::puts("military conservation: SKU0=641 SKU1=317 transit=0 replay=0");
    return 0;
}
