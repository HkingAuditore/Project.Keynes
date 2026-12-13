// Standalone C++17. Link military_core*.cpp except military_core_selftest.cpp.
// Run the real procurement pass, not a test implementation of dispatch().
#include "../src/military_core_selftest.cpp"
#include <iostream>
#include <memory>

namespace {
using namespace pk;

struct DepotCase {
    const char *name;
    int64_t opening[2];  // indexed by physical site, never by claim order
    bool reverse_fronts;
    int priority[2];
    int64_t share[2];    // expected entitlement BEFORE choosing the supplying depot
};

#define CHECK_DEPOT(expr) do { if (!(expr)) { \
    std::cerr << test.name << ':' << __LINE__ << " failed: " #expr "\n"; return false; \
} } while (false)

bool check_depots(const DepotCase &test) {
    // Same one-to-one ration yield and distinct carrier good as test_supply_network.
    auto catalog = make_catalog();
    MilitaryStateBuilding warehouse;
    warehouse.id = "warehouse";
    warehouse.role = MILITARY_STATE_WAREHOUSE;
    warehouse.economy_building_id = 5;
    warehouse.capacity = 1000;
    warehouse.build_days = 1;
    warehouse.repair_materials.push_back({0, 1LL << 32});
    catalog.state_buildings.push_back(warehouse);
    catalog.supply_goods[MILITARY_SUPPLY_FODDER] = {1};
    catalog.supply_yield_q16[MILITARY_SUPPLY_FODDER] = {MILITARY_Q16};
    auto sim = std::make_unique<Sim>();
    CHECK_DEPOT(sim->init(make_hex_terrain(kW, kH), 9124, catalog));
    auto &c = sim->core;
    auto &d = sim->dg;
    const int cell[2] = {cell_at(10, 10), cell_at(10, 14)};
    for (int site : {0, 1}) sim->record_lot(cell[site], 1);
    sim->day = d.day = c._last_day = 2;
    sim->publish_state_ledger();
    c.refresh_state_building_cache(d);
    c.rebuild_maintenance_rows(d);
    d.market_cell.clear(); d.market_good.clear();
    d.market_price.clear(); d.market_sellable.clear();
    d.cell_has_merchant.assign(d.cell_owner_slot.size(), 0);
    c._policies[0].reserve_policy = 1; // 50 heads x 10 days = 500 per site
    MilitaryWar war;
    war.id = 1; war.active = 1; war.attacker_slot = 0; war.defender_slot = 1;
    war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
    c._wars.push_back(war);
    int army[2], line[2];
    constexpr int64_t provisions = 50; // 20 handling points each, enough for a full site
    for (int site : {0, 1}) {
        army[site] = make_exploration_army(c, 0, cell[site], 50);
        CHECK_DEPOT(army[site] >= 0 && c.armies().cell[army[site]] == cell[site]);
        // Opening custody only. No market, paid orders, or pre-existing shipments.
        c.stock_add(MILITARY_LOT_WAREHOUSE, cell[site], 0, 0, test.opening[site]);
        c.stock_add(MILITARY_LOT_HAULAGE, cell[site], 0, 1, provisions);
        c._ledger_received += test.opening[site] + provisions;
    }
    // Keep front IDs sorted as required by collect_claims' lower_bound. Only
    // change which physical site owns the earlier claim, not army creation order.
    for (int i : {0, 1}) {
        const int site = test.reverse_fronts ? 1 - i : i;
        line[site] = i;
        MilitaryFront f;
        f.id = c._next_front_id++; f.war = war.id; f.last_contact = d.day;
        f.edges = {uint32_t(cell_at(13, 10 + site * 4) * 6)};
        f.supply_priority[0] = test.priority[site];
        c._fronts.push_back(f);
        MilitaryCorps group;
        group.id = c._next_corps_id++; group.country = handle_for(0); group.front = f.id;
        group.armies = {c.army_handle(army[site])};
        c._corps.push_back(group);
    }
    c.reconcile_ledger();
    CHECK_DEPOT(!c.report().reconcile_delta && !c.ledger_transit_total());
    std::vector<MilitaryIntent> out;
    c.run_procurement(d, out);
    c.reconcile_ledger();
    const auto &net = c.policies()[0].network;
    CHECK_DEPOT(net.warehouses == 2 && net.facilities.size() == 2 && net.capacity == 2000);
    CHECK_DEPOT(c.purchase_orders().empty() && !net.committed && !c.report().reconcile_delta);

    int64_t inbound[2]{}, local[2]{};
    for (const auto &s : c.shipments()) {
        const int to = s.dest == army[0] ? 0 : 1;
        CHECK_DEPOT(s.dest_kind == MILITARY_LOT_ARMY && s.dest == army[to] && s.country_slot == 0);
        CHECK_DEPOT(s.dest_handle == c.army_handle(army[to]) && s.origin_cell == cell[1 - to]);
        CHECK_DEPOT(s.current_cell == s.origin_cell && s.departure_day == d.day && s.eta_day > d.day);
        CHECK_DEPOT(s.good == 0 && s.qty > 0 && s.freight == s.qty);
        inbound[to] += s.qty;
    }
    for (int i : {0, 1}) local[i] = c.stock_get(MILITARY_LOT_ARMY, army[i], 0, 0);
    std::cout << test.name << " local=" << local[0] << '/' << local[1]
              << " inbound=" << inbound[0] << '/' << inbound[1]
              << " dispatched=" << net.dispatched << " occupied=" << net.occupied << '\n';
    int64_t burned = 0, left = 0;
    for (int i : {0, 1}) {
        const auto &flow = c._fronts[line[i]].supply[0][MILITARY_SUPPLY_RATION];
        CHECK_DEPOT(flow.requested == 500 && !flow.local_orders && flow.dispatched == test.share[i]);
        CHECK_DEPOT(flow.remaining == 500 - test.share[i] && flow.dispatched == local[i] + inbound[i]);
        int64_t blocked = 0;
        for (auto qty : flow.blocked) blocked += qty;
        CHECK_DEPOT(blocked == flow.remaining);
        const auto competition = flow.blocked[MilitaryFront::SupplyFlow::COMPETITION];
        CHECK_DEPOT(competition == (test.share[i] == 110 ? 90 : 0));
        CHECK_DEPOT(local[i] == std::min(test.opening[i], test.share[i]));
        CHECK_DEPOT(inbound[i] == test.share[i] - local[i]);
        const int64_t handled = local[i] + inbound[1 - i];
        const auto &site = net.facilities.at(cell[i]);
        CHECK_DEPOT(site.depot == cell[i] && site.capacity == 1000 && site.allocated == handled);
        CHECK_DEPOT(handled <= site.capacity && handled <= test.opening[i]);
        const auto stock = c.stock_get(MILITARY_LOT_WAREHOUSE, cell[i], 0, 0);
        CHECK_DEPOT(stock + handled == test.opening[i]);
        left += stock;
        const int64_t debit = (handled + 19) / 20;
        CHECK_DEPOT(c.stock_get(MILITARY_LOT_HAULAGE, cell[i], 0, 1) == provisions - debit);
        burned += debit;
    }
    // Same-cell handoff spends handling and carrier provisions, but does not
    // occupy a route. Only actual remote cargo remains in the transit ledger.
    CHECK_DEPOT(net.dispatched == test.share[0] + test.share[1] && net.used == left);
    CHECK_DEPOT(net.occupied == inbound[0] + inbound[1] && c.ledger_transit_total() == net.occupied);
    CHECK_DEPOT(c._ledger_consumed == burned && c.ledger_stock_total() + net.occupied + burned == c._ledger_received);
    return true;
}

bool local_depot_suite() {
    // After each 50-unit survival floor, 300 scarce units split 1:4 (60/240).
    // A depot must serve its own *allocated* share, not its entire raw request.
    const DepotCase cases[] = {
        {"aligned control", {500, 500}, false, {0, 3}, {500, 500}},
        {"reversed claims", {500, 500}, true, {0, 3}, {500, 500}},
        {"early depot surplus", {800, 500}, false, {0, 3}, {500, 500}},
        {"late depot short", {800, 200}, true, {0, 3}, {500, 500}},
        {"early depot short", {200, 800}, true, {3, 0}, {500, 500}},
        {"equal scarce", {200, 200}, true, {1, 1}, {200, 200}},
        {"priority late", {200, 200}, true, {0, 3}, {110, 290}},
        {"priority early", {200, 200}, true, {3, 0}, {290, 110}},
    };
    int failures = 0;
    for (const auto &test : cases) if (!check_depots(test)) ++failures;
    std::cout << "local depot: " << failures << " failures in " << sizeof(cases) / sizeof(cases[0]) << " cases\n";
    return failures == 0;
}
} // namespace

int main() { return local_depot_suite() ? 0 : 1; }
