// Standalone: compile with military_core*.cpp except military_core_selftest.cpp.
#include "../src/military_core_selftest.cpp"

int main() {
    using namespace pk;
    const auto terrain = make_hex_terrain(kW, kH);
    Sim sim;
    if (!sim.init(terrain, 9173)) return 1;
    auto &c = sim.core;
    auto &d = sim.dg;
    const int cell = cell_at(24, 12);
    d.day = c._last_day = 17;
    d.market_cell = {cell}; d.market_good = {0};
    d.market_sellable = {200}; d.market_price = {1000};
    c._cell_controller[cell] = 0;
    const int army = c.create_army(0, cell);
    if (army < 0) return 2;
    const int lot = c.lot_find_or_create(MILITARY_LOT_ARMY, army, 0, 0, 256);
    if (lot < 0) return 3;
    c._lots.count[lot] = c._armies.cached_headcount[army] = 100000;
    std::vector<MilitaryIntent> requests;
    c.run_requisition(d, requests);
    if (requests.size() != 1 || requests[0].kind != MILITARY_INTENT_REQUISITION ||
        requests[0].cell != cell || requests[0].count != 10) return 4;
    if (c.cell_state(cell, false)) return 5; // Request alone is not a withdrawal.

    MilitaryIntentReceipt r;
    r.kind = requests[0].kind; r.cell = cell; r.source_id = requests[0].source_id;
    r.country_handle = requests[0].country_a; r.request_sequence = 71;
    c._last_day = 18;
    r.committed_count = 4;
    c.reconcile_receipts({r}); // Refused, even with a stale positive count.
    r.ok = 1; r.committed_count = 0;
    c.reconcile_receipts({r});
    r.committed_count = -1;
    c.reconcile_receipts({r});
    if (c.cell_state(cell, false)) return 6;
    r.committed_count = 4; // Partial withdrawal, not the requested ten.
    c.reconcile_receipts({r});
    auto *state = c.cell_state(cell, false);
    if (!state || state->requisition_until_day != 48) return 7;
    const auto saved = c.encode();
    Sim cold;
    if (!cold.init(terrain, 9173) || !cold.core.restore(saved.data(), saved.size(), cold.error) ||
        cold.core.encode() != saved) return 8;
    cold.core._last_day = d.day = 19;
    requests.clear();
    cold.core.run_requisition(d, requests);
    if (requests.empty()) return 9;
    r.request_sequence = 72; r.ok = 0;
    cold.core.reconcile_receipts({r});
    state = cold.core.cell_state(cell, false);
    if (!state || state->requisition_until_day != 48) return 10;
    std::puts("requisition: only positive committed withdrawals start or extend the window");
    return 0;
}
