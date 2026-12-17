#include "military_core_national_pickup_selftest.inc"

// One domestic warehouse, two independent front commands and no local offers.
bool test_supply_network(const MilitaryTerrainInput &t, std::string &report) {
    auto catalog = make_catalog();
    MilitaryStateBuilding b;
    b.id = "warehouse"; b.role = MILITARY_STATE_WAREHOUSE;
    b.economy_building_id = 5; b.capacity = 400; b.build_days = 1;
    b.repair_materials.push_back({0, 1LL << 32});
    catalog.state_buildings.push_back(b);
    catalog.supply_goods[MILITARY_SUPPLY_FODDER] = {1};
    catalog.supply_yield_q16[MILITARY_SUPPLY_FODDER] = {MILITARY_Q16};
    Sim sim;
    ST_CHECK(sim.init(t, 9124, catalog), "shared supply network");
    auto &c = sim.core;
    auto &d = sim.dg;
    const int32_t source = cell_at(5, 12);
    sim.record_lot(source, 1);
    sim.day = d.day = c._last_day = 2;
    sim.publish_state_ledger();
    c.refresh_state_building_cache(d);
    c.rebuild_maintenance_rows(d);
    d.market_cell = {source}; d.market_good = {0}; d.market_price = {1000}; d.market_sellable = {800};
    d.cell_has_merchant[source] = 1;
    MilitaryWar war;
    war.id = 1; war.active = 1; war.attacker_slot = 0; war.defender_slot = 1;
    war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
    c._wars.push_back(war);
    for (int i : {0, 1}) {
        const auto army = make_exploration_army(c, 0, cell_at(10, 10 + i * 4), 50);
        ST_CHECK(army >= 0, "network field holder");
        MilitaryFront f;
        f.edges = {uint32_t(cell_at(13, 10 + i * 4) * 6)};
        f.id = c._next_front_id++; f.war = 1; f.last_contact = d.day;
        f.supply_priority[0] = i ? 3 : 0;
        c._fronts.push_back(f);
        MilitaryCorps group;
        group.id = c._next_corps_id++; group.country = handle_for(0); group.front = f.id;
        group.armies = {c.army_handle(army)}; c._corps.push_back(group);
    }
    std::vector<MilitaryIntent> out;
    {
        // Only the extra combat demand disappears at peace. An ordinary
        // holder continues eating, and a previously funded order settles once.
        auto battle = sim;
        auto &world = battle.core;
        auto &view = battle.dg;
        const int cell = world._armies.cell[0];
        battle.lots.clear(); battle.publish_state_ledger();
        world.refresh_state_building_cache(view); world.rebuild_maintenance_rows(view);
        view.market_cell = {cell}; view.market_sellable = {0}; view.cell_has_merchant[cell] = 1;
        auto &engaged = world._engagements.emplace_back();
        engaged.active = 1; engaged.war_id = 1;
        engaged.cell_a = cell; engaged.cell_b = cell + 1;
        world.invalidate_engagement_members(); world.set_army_engagement(0, 0);
        auto forecast = [](MilitaryCore &w, const MilitaryWorldDigest &v) {
            std::vector<MilitaryIntent> rows;
            w.run_procurement(v, rows);
            int64_t qty = 0;
            for (const auto &r : rows) if (r.kind == MILITARY_INTENT_PROCUREMENT_DEMAND && r.good == 0) qty += r.count;
            return qty;
        };
        auto funded = world;
        const auto wartime = forecast(world, view);
        MilitaryCommand treaty;
        treaty.op = MCMD_PEACE_RESPOND; treaty.other = 1; treaty.country = handle_for(0); treaty.count = 1;
        world.apply_command(treaty, view.day); world.sync_fronts(view, false);
        const auto normal = forecast(world, view);
        ST_CHECK(world._armies.engagement[0] < 0 && normal > 0 && wartime - normal == 120,
            "peace removes only combat ration forecast: " + std::to_string(wartime) + " -> " + std::to_string(normal));
        view.market_sellable[0] = 200; // half remains outside the military purchase quota
        forecast(funded, view);
        ST_CHECK(funded._purchase_orders.size() == 1, "paid order in flight at armistice");
        const auto order = funded._purchase_orders.front().intent;
        funded.apply_command(treaty, view.day); funded.sync_fronts(view, false);
        MilitaryIntentReceipt fill;
        fill.kind = order.kind; fill.source_id = order.source_id; fill.ok = 1;
        fill.committed_count = order.count; fill.committed_amount = order.amount;
        funded.settle_purchase(fill); funded.settle_purchase(fill);
        funded.reconcile_ledger();
        ST_CHECK(order.count == 100 && funded._policies[0].spend_procurement_30 == order.amount &&
            funded._policies[0].paid_window().procurement == order.amount &&
            funded._purchase_orders.empty() && funded.ledger_transit_total() + funded.ledger_stock_total() == 100 &&
            !funded.report().reconcile_delta, "armistice honors the prior purchase exactly once: qty=" + std::to_string(order.count) +
            " cash=" + std::to_string(order.amount) + " stock=" + std::to_string(funded.ledger_stock_total()) +
            " delta=" + std::to_string(funded.report().reconcile_delta));
    }
    using Flow = MilitaryFront::SupplyFlow;
    auto reasons = [](const MilitaryCore &world, int reason) {
        int64_t sum = 0;
        for (const auto &f : world._fronts) for (auto &flow : f.supply[0]) {
            int64_t accounted = 0;
            for (auto amount : flow.blocked) accounted += amount;
            if (accounted != flow.remaining) return int64_t(-1);
            sum += flow.blocked[reason];
        }
        return sum;
    };
    {
        // A stocked local market must cover the field buffer, not silently
        // transport an entire national war reserve around the supply network.
        auto stocked = sim;
        auto &world = stocked.core;
        auto &view = stocked.dg;
        world._policies[0].reserve_policy = 3;
        for (int army : {0, 1}) {
            auto cell = world._armies.cell[army];
            view.cell_has_merchant[cell] = 1;
            view.market_cell.push_back(cell); view.market_good.push_back(0);
            view.market_price.push_back(1000); view.market_sellable.push_back(10000);
        }
        auto independent = stocked;
        independent.lots.clear(); independent.publish_state_ledger();
        independent.core.refresh_state_building_cache(independent.dg);
        independent.core.rebuild_maintenance_rows(independent.dg);
        std::vector<MilitaryIntent> issued;
        independent.core.run_procurement(independent.dg, issued);
        for (const auto &line : independent.core._fronts)
            ST_CHECK(line.supply[0][0].local_orders == 1500 && !line.supply[0][0].remaining,
                "without a depot, ordinary field procurement remains available");
        issued.clear();
        world.run_procurement(view, issued);
        for (const auto &line : world._fronts) {
            const auto &flow = line.supply[0][0];
            ST_CHECK(flow.requested == 1500 && flow.local_orders == 250 && flow.remaining == 1250,
                "local field buffer versus network reserve: " + std::to_string(flow.local_orders) + "/" +
                    std::to_string(flow.remaining));
        }
        int64_t forecast = 0;
        for (const auto &intent : issued)
            if (intent.kind == MILITARY_INTENT_PROCUREMENT_DEMAND) forecast += intent.count;
        ST_CHECK(reasons(world, Flow::ORDERED) == 400 && reasons(world, Flow::STORAGE) == 2100 &&
            !forecast && !world.ledger_stock_total() && world.inventory_by_good(0).at(0).ordered == 900,
            "bulk orders reserve space and never duplicate local demand or mint unpaid goods");
    }
    if (!test_national_pickups(sim, source, report)) return false;
    auto remote = sim;
    auto &r = remote.core;
    auto &rd = remote.dg;
    const int merchant = cell_at(4, 12);
    rd.market_cell[0] = merchant;
    rd.cell_has_merchant[source] = 0; rd.cell_has_merchant[merchant] = 1;
    r.run_procurement(rd, out);
    ST_CHECK(r.purchase_orders().size() == 1 && r.purchase_orders()[0].intent.cell == merchant &&
        r.purchase_orders()[0].destination_cell == source && r.purchase_orders()[0].intent.count == 400,
        "warehouse without merchant buys from a reachable domestic neighbor");
    ST_CHECK(reasons(r, Flow::ORDERED) == 400 && reasons(r, Flow::STORAGE) == 600 &&
        r.inventory_by_good(0).at(0).ordered == 400 && !r.inventory_by_good(0).at(0).warehouse,
        "unpaid refill covers only 400 of the 1000 units, not inventory");
    auto pending = r.encode();
    ST_CHECK(r.restore(pending.data(), pending.size(), remote.error) && r.encode() == pending,
        "remote order survives restore before settlement: " + remote.error);
    const auto request = r.purchase_orders()[0].intent;
    std::vector<MilitaryIntent> bridge{request};
    ST_CHECK(r.restore(pending.data(), pending.size(), remote.error, nullptr, &bridge) && r.encode() == pending,
        "one matching pending purchase restores exactly once");
    for (int fault = 0; fault < 8; ++fault) {
        bridge = {request};
        switch (fault) {
            case 0: bridge.clear(); break;
            case 1: bridge.push_back(request); break;
            case 2: ++bridge[0].source_id; break;
            case 3: ++bridge[0].country_a; break;
            case 4: ++bridge[0].good; break;
            case 5: ++bridge[0].cell; break;
            case 6: ++bridge[0].count; break;
            case 7: ++bridge[0].amount; break;
        }
        ST_CHECK(!r.restore(pending.data(), pending.size(), remote.error, nullptr, &bridge) &&
            remote.error == "pkmi_purchase_receipt_invalid" && r.encode() == pending,
            "reject mismatched pending purchase atomically " + std::to_string(fault));
    }
    {
        auto twins = r;
        std::vector<MilitaryIntent> issued;
        const auto destination = twins.purchase_orders().front();
        twins.queue_purchase(request, destination, issued);
        const auto wire = twins.encode();
        bridge = {request, issued.front()};
        ST_CHECK(bridge[0].source_id != bridge[1].source_id &&
            twins.restore(wire.data(), wire.size(), remote.error, nullptr, &bridge) && twins.encode() == wire,
            "distinct identities for equal purchases survive a checkpoint");
        bridge[1] = request;
        ST_CHECK(!twins.restore(wire.data(), wire.size(), remote.error, nullptr, &bridge) &&
            remote.error == "pkmi_purchase_receipt_invalid" && twins.encode() == wire,
            "equal-sized bridge cannot substitute a duplicate for the other order");
    }
    MilitaryIntentReceipt delivery;
    delivery.kind = MILITARY_INTENT_PROCURE_GOOD; delivery.ok = 1;
    delivery.source_id = r.purchase_orders()[0].intent.source_id;
    delivery.committed_count = delivery.committed_amount = 400;
    r.settle_purchase(delivery);
    r.run_procurement(rd, out); r.reconcile_ledger();
    ST_CHECK(r.purchase_orders().empty() && !r.ledger_stock_total() && r.ledger_transit_total() == 400 &&
        r._policies[0].network.committed == 400 && !r.report().reconcile_delta,
        "paid incoming cargo reserves space and cannot be resold or dispatched");
    const auto incoming = r.inventory_by_good(0).at(0);
    ST_CHECK(reasons(r, Flow::TRANSIT) == 400 && !reasons(r, Flow::ORDERED) && incoming.transit == 400 &&
        incoming.earliest == r.shipments()[0].eta_day && !incoming.ordered && r.inventory_by_good(1).empty(),
        "paid inbound cargo is not a second unfilled order or another country's stock");
    auto late = r;
    late._last_day = incoming.earliest;
    ST_CHECK(late.inventory_by_good(0).at(0).delayed == 400 && late.inventory_by_good(0).at(0).earliest == -1,
        "a missed arrival never promises a date in the past");
    late._shipments[0].blocked_days = 1;
    ST_CHECK(late.inventory_by_good(0).at(0).blocked == 400 && !late.inventory_by_good(0).at(0).delayed,
        "blocked is exclusive of delayed");
    pending = r.encode();
    ST_CHECK(r.restore(pending.data(), pending.size(), remote.error) && r.encode() == pending,
        "incoming warehouse convoy survives restore: " + remote.error);
    r.build_threat_fields(rd);
    for (int n = 0; n < 10 && !r.shipments().empty(); ++n) { ++rd.day; r.run_convoys(rd, out); }
    r.reconcile_ledger();
    ST_CHECK(r.stock_get(MILITARY_LOT_WAREHOUSE, source, 0, 0) == 400 && !r.ledger_transit_total() &&
        !r._policies[0].network.committed && !r.report().reconcile_delta, "arrival frees exactly one inbound reservation");
    auto poor = sim;
    poor.dg.country_cash[0] = 100;
    poor.core.run_procurement(poor.dg, out);
    ST_CHECK(reasons(poor.core, Flow::FUNDS) == 900 && reasons(poor.core, Flow::ORDERED) == 100 &&
        !poor.core._policies[0].network.short_supply, "partial purchase with sellable stock is a funding gap");
    auto empty = sim;
    empty.dg.market_sellable[0] = 0;
    empty.core.run_procurement(empty.dg, out);
    ST_CHECK(reasons(empty.core, Flow::MARKET) == 1000, "unavailable supply assigned exactly once");
    ST_CHECK(empty.core._policies[0].network.short_supply && !empty.core._policies[0].network.short_lift,
        "empty markets do not claim transport congestion");
    c.run_procurement(d, out);
    ST_CHECK(c._purchase_orders.size() == 1 && c._purchase_orders[0].destination_cell == source &&
        c._purchase_orders[0].intent.count == 400 && c.stocks().empty() && c.shipments().empty(),
        "remote corps request one warehouse refill within physical storage capacity");
    ST_CHECK(c._policies[0].network.short_storage && !c._policies[0].network.short_supply,
        "a full warehouse does not misreport missing goods");
    c.run_procurement(d, out);
    ST_CHECK(c._purchase_orders.size() == 1, "pending warehouse orders reserve space without creating goods");
    MilitaryIntentReceipt paid;
    paid.kind = MILITARY_INTENT_PROCURE_GOOD; paid.source_id = c._purchase_orders[0].intent.source_id;
    paid.ok = 1; paid.committed_count = paid.committed_amount = 400;
    c.settle_purchase(paid);
    ST_CHECK(c.ledger_stock_total() == 400 && c.shipments().empty(), "paid goods first enter warehouse custody");
    d.market_sellable[0] = 0;
    d.market_cell.push_back(source); d.market_good.push_back(1);
    d.market_sellable.push_back(1000); d.market_price.push_back(1000);
    auto unfunded = sim;
    unfunded.core._policies[0].transport_policy = 0;
    unfunded.core.run_procurement(unfunded.dg, out);
    ST_CHECK(unfunded.core.shipments().empty() && unfunded.core._purchase_orders.empty() &&
        unfunded.core.ledger_stock_total() == 400, "no free transport when carrier budget is zero");
    c.run_procurement(d, out);
    ST_CHECK(c.shipments().empty() && c._purchase_orders.size() == 1 && c._purchase_orders.front().intent.good == 1,
        "transport resources must be purchased and paid before loading");
    auto provision = c._purchase_orders.front().intent;
    paid.source_id = provision.source_id; paid.committed_amount = provision.amount; paid.committed_count = provision.count;
    c.settle_purchase(paid);
    auto closed = sim;
    closed.lots.clear(); closed.publish_state_ledger();
    closed.core.refresh_state_building_cache(closed.dg); closed.core.rebuild_maintenance_rows(closed.dg);
    closed.core.run_procurement(closed.dg, out); closed.core.reconcile_ledger();
    ST_CHECK(!closed.core._policies[0].network.warehouses && !closed.core._policies[0].network.used &&
        closed.core.stock_get(MILITARY_LOT_GARRISON, source, 0, 0) == 400 &&
        closed.core.stock_get(MILITARY_LOT_GARRISON, source, 0, 1) == provision.count &&
        !closed.core.report().reconcile_delta, "demolition keeps paid cargo and provisions at the former warehouse");
    auto pooled = sim;
    pooled.record_lot(cell_at(9, 12), 1); pooled.lots.back().ready_day = pooled.day;
    pooled.publish_state_ledger(); pooled.core.refresh_state_building_cache(pooled.dg);
    pooled.core.rebuild_maintenance_rows(pooled.dg);
    pooled.dg.market_cell.clear(); pooled.dg.market_price.clear();
    pooled.dg.market_good.clear(); pooled.dg.market_sellable.clear();
    pooled.core.run_procurement(pooled.dg, out); pooled.core.reconcile_ledger();
    ST_CHECK(pooled.core._policies[0].network.warehouses == 2 && pooled.core.ledger_transit_total() == 400 &&
        pooled.core.shipments().size() == 2 && !pooled.core.report().reconcile_delta,
        "a nearer empty store never strands a stocked store on the same land network without markets");
    auto congested = sim;
    auto &limited = congested.core;
    limited._policies[0].reserve_policy = 3;
    congested.lots.front().units = 5;
    congested.publish_state_ledger(); limited.refresh_state_building_cache(congested.dg);
    limited.rebuild_maintenance_rows(congested.dg);
    limited.stock_add(MILITARY_LOT_WAREHOUSE, source, 0, 0, 1600);
    limited.stock_add(MILITARY_LOT_HAULAGE, source, 0, 1, 80);
    limited._ledger_received += 1680;
    {
        auto rolling = congested;
        auto &fleet = rolling.core;
        fleet.stock_add(MILITARY_LOT_HAULAGE, source, 0, 1, -80);
        fleet._ledger_consumed += 80;
        fleet.run_procurement(rolling.dg, out);
        fleet.reconcile_ledger();
        const auto &route = fleet._policies[0].network;
        const auto next_load = std::min(route.capacity, route.used);
        ST_CHECK(route.dispatched == 400 && next_load > 0 && fleet._purchase_orders.size() == 1 &&
            fleet._purchase_orders.front().intent.good == 1 &&
            fleet._purchase_orders.front().intent.count == (next_load + 19) / 20 &&
            !fleet.stock_get(MILITARY_LOT_HAULAGE, source, 0, 1) && !fleet.report().reconcile_delta,
            "spent provisions cannot cover the next paid cargo: orders=" + std::to_string(fleet._purchase_orders.size()) +
            " moved=" + std::to_string(route.dispatched) + " next=" + std::to_string(next_load));
    }
    auto double_block = congested;
    auto &stalled = double_block.core;
    stalled.stock_add(MILITARY_LOT_HAULAGE, source, 0, 1, -100);
    stalled._ledger_consumed += 100;
    stalled._policies[0].transport_policy = 0;
    stalled.run_procurement(double_block.dg, out); stalled.reconcile_ledger();
    const auto &block = stalled._policies[0].network;
    ST_CHECK(reasons(stalled, Flow::CARRIERS) == 2000 && !reasons(stalled, Flow::LIFT),
        "stocked but unprovisioned cargo is not attributed to the market or outbound capacity");
    ST_CHECK(!block.short_lift && block.short_carriers && !block.short_funds && !block.dispatched &&
        !stalled.report().reconcile_delta, "no cargo competes for lift until actual carrier provisions exist");
    auto over = congested;
    auto &crowd = over.core;
    const auto many = make_exploration_army(crowd, 0, cell_at(11, 10), 2000);
    ST_CHECK(many >= 0, "overload holder");
    crowd._corps[0].armies.push_back(crowd.army_handle(many));
    crowd.run_procurement(over.dg, out);
    ST_CHECK(reasons(crowd, Flow::OVERLOAD) > 0, "daily minimum above full ration throughput identifies overload");
    limited.run_procurement(congested.dg, out); limited.reconcile_ledger();
    ST_CHECK(!reasons(limited, Flow::OVERLOAD), "thirty days of reserve are not one day of deployment");
    auto &traffic = limited._policies[0].network;
    ST_CHECK(traffic.short_lift && !traffic.short_carriers && traffic.dispatched == traffic.capacity &&
        traffic.occupied == traffic.capacity && traffic.used == 2000 - traffic.dispatched && !limited.report().reconcile_delta,
        "surplus paid goods wait when outbound capacity is full");
    const auto in_transit = limited.ledger_transit_total();
    limited.run_procurement(congested.dg, out); limited.reconcile_ledger();
    ST_CHECK(!traffic.dispatched && traffic.short_lift && traffic.occupied == traffic.capacity &&
        limited.ledger_transit_total() == in_transit && !limited.report().reconcile_delta,
        "an occupied route cannot spend its freight allowance twice");
    auto split = sim;
    auto &parts = split.core;
    for (int i : {0, 1}) {
        parts._fronts[i].supply_priority[0] = 1;
        const auto extra = make_exploration_army(parts, 0, cell_at(11, 10 + i * 4), 50);
        ST_CHECK(extra >= 0, "second corps on a front");
        MilitaryCorps other;
        other.id = parts._next_corps_id++; other.country = handle_for(0); other.front = parts._fronts[i].id;
        other.armies = {parts.army_handle(extra)}; parts._corps.push_back(other);
    }
    parts.stock_add(MILITARY_LOT_WAREHOUSE, source, 0, 0, -198);
    parts._ledger_consumed += 198;
    parts.run_procurement(split.dg, out);
    int64_t shares[4] = {};
    for (const auto &cargo : parts.shipments()) if (size_t(cargo.dest) < 4) shares[cargo.dest] += cargo.qty;
    ST_CHECK(shares[0] == 51 && shares[1] == 51 && shares[2] == 50 && shares[3] == 50,
        "equal lines receive one residual each before the stable first corps on each line");
    auto reverse = sim;
    std::swap(reverse.core._fronts[0].supply_priority[0], reverse.core._fronts[1].supply_priority[0]);
    auto check = [&](Sim &branch, int winner) {
        auto &core = branch.core;
        core.run_procurement(branch.dg, out);
        int64_t qty[2] = {};
        for (const auto &shipment : core.shipments()) {
            if (shipment.dest_kind != MILITARY_LOT_ARMY || shipment.origin_cell != source ||
                shipment.dest < 0 || shipment.dest > 1 || shipment.qty <= 0) return false;
            qty[shipment.dest] += shipment.qty;
        }
        for (int i : {0, 1}) {
            const auto &flow = core._fronts[i].supply[0][0];
            if (flow.requested != 500 || flow.dispatched != qty[i] || flow.local_orders ||
                flow.remaining != flow.requested - qty[i] || core._fronts[i].supply[1][0].requested) return false;
        }
        return qty[winner] > qty[1-winner] && qty[1-winner] >= 50 &&
            qty[0] + qty[1] == 400 && core._ledger_consumed > 0 &&
            core.ledger_transit_total() + core.ledger_stock_total() + core._ledger_consumed == core._ledger_received;
    };
    ST_CHECK(check(sim, 1) && check(reverse, 0), "reversing priority changes real shipments but protects both daily minimums");
    c.reconcile_ledger();
    ST_CHECK(reasons(c, Flow::COMPETITION) == 90 && reasons(reverse.core, Flow::COMPETITION) == 90 &&
        c._fronts[0].supply[0][0].blocked[Flow::COMPETITION] == 90 &&
        reverse.core._fronts[1].supply[0][0].blocked[Flow::COMPETITION] == 90,
        "only the 90 displaced units follow the priority reversal; no shortage is counted twice");
    ST_CHECK(c._policies[0].network.occupied == 400 && c._policies[0].network.used == 0 &&
        c._policies[0].network.dispatched == 400 && c.report().reconcile_delta == 0,
        "published handling points distinguish stock from occupied freight");
    const auto &facilities = c._policies[0].network.facilities;
    ST_CHECK(facilities.size() == 1 && facilities.count(source) && facilities.at(source).depot == source &&
        facilities.at(source).storage == 400 && facilities.at(source).capacity == c._policies[0].network.capacity &&
        facilities.at(source).allocated == 400 && c._policies[1].network.facilities.empty(),
        "regional dispatch map is observer-local, counts both shipments once and reports physical capacity");
    auto consumption = c;
    consumption.stock_add(MILITARY_LOT_ARMY, 1, 0, 0, 23);
    consumption.run_consumption(d, out);
    const auto &lines = consumption._fronts;
    ST_CHECK(lines[0].supply[0][0].daily_need == 50 && !lines[0].supply[0][0].fulfilled &&
        lines[1].supply[0][0].daily_need == 50 && lines[1].supply[0][0].fulfilled == 23 &&
        !lines[1].supply[1][0].daily_need, "only actual consumption satisfies the appropriate front, not cargo in transit");
    {
        auto journal = consumption;
        journal._last_day = 40;
        auto &line = journal._fronts[0];
        for (int day : {12, 13, 26, 27, 28, 40}) {
            MilitaryFront::Day sample;
            sample.day = day;
            sample.control = day == 40 ? -1 : 1;
            sample.side[0].heads = day * 2;
            sample.side[0].arrivals = 4;
            sample.side[0].losses = 1;
            sample.side[0].organization = 32768;
            sample.side[0].ration = day == 40 ? -1 : (day == 27 ? 0 : MILITARY_Q16);
            line.journal.push_back(sample);
        }
        military_prepare_briefing(journal);
        const auto &now = line.brief[0].periods[0], &then = line.brief[0].periods[1];
        ST_CHECK(now.first == 27 && now.last == 40 && now.samples == 3 && now.heads == 80 &&
            now.control == 1 && now.arrivals == 12 && now.losses == 3 && now.ration_days == 2 &&
            now.short_days == 1 && now.ration_sum == MILITARY_Q16 && then.first == 13 && then.last == 26 &&
            then.samples == 2 && then.heads == 52 && then.arrivals == 8 && then.losses == 2 &&
            line.brief[1].periods[0].control == -1 && !line.brief[1].periods[0].arrivals && !line.brief[1].periods[0].ration_days,
            "two 14-day reports exclude expired observations, no-demand days and opposing personnel");
    }
    const auto before_briefing = consumption.encode();
    military_prepare_briefing(consumption);
    ST_CHECK(lines[0].brief[0].supply_level == 2 && lines[1].brief[0].supply_level == 1 &&
        lines[0].brief[1].staff_level == 2 && !lines[0].brief[1].supply_level && consumption.encode() == before_briefing,
        "briefing distinguishes starvation, partial use and uncovered opposite side without changing continuation");
    consumption._fronts[1].supply[0][1].daily_need = 30;
    military_prepare_briefing(consumption);
    ST_CHECK(lines[1].brief[0].short_classes == 2 && lines[1].brief[0].focus == 0,
        "multiple unmet classes share one front supply warning with a stable focus");
    consumption._fronts[1].last_contact--;
    military_prepare_briefing(consumption);
    ST_CHECK(!lines[1].brief[0].short_classes && !lines[1].brief[1].staff_level,
        "dormant contacts retain no warning on either side");
    const auto save = c.encode();
    ST_CHECK(c.restore(save.data(), save.size(), sim.error) && c.encode() == save && c.ledger_transit_total() == 400,
        "in-transit priority and freight survive restore: " + sim.error);
    auto invalid = c;
    invalid._shipments.front().freight = -1;
    auto bad = invalid.encode();
    ST_CHECK(!c.restore(bad.data(), bad.size(), sim.error) && c.encode() == save, "negative freight rejected atomically");
    invalid = c; invalid._shipments.back().id = invalid._shipments.front().id; bad = invalid.encode();
    ST_CHECK(!c.restore(bad.data(), bad.size(), sim.error) && sim.error == "pkmi_shipment_identity_invalid" &&
        c.encode() == save, "duplicate shipment rejected even when the custody balance is unchanged");
    invalid = c; invalid.stock_add(MILITARY_LOT_GARRISON, source, 0, 0, 1); bad = invalid.encode();
    ST_CHECK(!c.restore(bad.data(), bad.size(), sim.error) && sim.error == "pkmi_custody_balance_invalid" &&
        c.encode() == save, "unfunded inventory rejected atomically");
    invalid = c; invalid.stock_add(MILITARY_LOT_GARRISON, source, 0, 0, 1);
    invalid._stocks.push_back(invalid._stocks.back()); invalid._ledger_received += 2; bad = invalid.encode();
    ST_CHECK(!c.restore(bad.data(), bad.size(), sim.error) && sim.error == "pkmi_stock_duplicate" &&
        c.encode() == save, "duplicate inventory key rejected even when totals balance");
    invalid = c; invalid._ledger_consumed = INT64_MAX; bad = invalid.encode();
    ST_CHECK(!c.restore(bad.data(), bad.size(), sim.error) && sim.error == "pkmi_custody_balance_invalid" &&
        c.encode() == save, "custody sum cannot wrap");
    invalid = c; invalid._fronts.front().supply_priority[0] = 4; bad = invalid.encode();
    ST_CHECK(!c.restore(bad.data(), bad.size(), sim.error) && c.encode() == save, "unknown priority rejected atomically");
    invalid = c; invalid._policies[0].transport_policy = 9; bad = invalid.encode();
    ST_CHECK(!c.restore(bad.data(), bad.size(), sim.error) && c.encode() == save, "unknown haulage budget rejected atomically");
    {
        auto peace = c;
        auto day = d;
        MilitaryCommand accept;
        accept.country = handle_for(0); accept.op = MCMD_PEACE_RESPOND; accept.other = 1; accept.count = 1;
        peace.apply_command(accept, day.day);
        peace.sync_fronts(day, false);
        ST_CHECK(!peace._wars.front().active && peace._fronts.empty() && peace._corps[0].recalling &&
            peace._corps[1].recalling && peace.ledger_transit_total() == 400, "peace never erases paid convoys");
        peace.build_threat_fields(day);
        for (int elapsed = 0; elapsed < 30; ++elapsed) {
            ++day.day;
            peace.run_convoys(day, out);
            peace.reconcile_ledger();
            if (peace.report().reconcile_delta || peace.ledger_stock_total() + peace.ledger_transit_total() != 400)
                ST_CHECK(false, "postwar freight custody changed");
        }
        ST_CHECK(peace.shipments().empty() && !peace._policies[0].network.occupied &&
            peace.stock_get(MILITARY_LOT_ARMY, 0, 0, 0) + peace.stock_get(MILITARY_LOT_ARMY, 1, 0, 0) == 400,
            "both convoys unload once after peace and release lift");
    }
    auto stranded = c;
    stranded.build_threat_fields(d);
    for (auto a : {0,1}) stranded._cell_controller[stranded._armies.cell[a]] = 1;
    for (int day = 0; day < 30; ++day) {
        ++d.day;
        stranded.run_convoys(d, out);
        stranded.reconcile_ledger();
        if (stranded.report().reconcile_delta || stranded.ledger_transit_total() != (day < 29 ? 400 : 0) ||
            stranded.ledger_stock_total() != (day < 29 ? 0 : 400) || stranded._ledger_returned != 0)
            ST_CHECK(false, "blocked shipment must stay in custody on every day through local unloading");
    }
    stranded.reconcile_ledger();
    ST_CHECK(stranded.shipments().empty() && stranded.ledger_stock_total() == 400 &&
        stranded._policies[0].network.occupied == 0 && !stranded.report().reconcile_delta,
        "blocked cargo releases transport and unloads once into real local custody");
    c.build_threat_fields(d);
    for (int day = 0; day < 100 && !c.shipments().empty(); ++day) { ++d.day; c.run_convoys(d, out); }
    c.reconcile_ledger();
    const auto &received = c.report().deliveries;
    ST_CHECK(stranded.report().deliveries.empty() && received.size() == 2 && received[0].batch != received[1].batch &&
        received[0].army != received[1].army && received[0].quantity + received[1].quantity == 400 &&
        received[0].supply_class == 0 && received[1].supply_class == 0,
        "only actual depot unloads produce distinct army delivery receipts");
    ST_CHECK(c.shipments().empty() && c.ledger_stock_total() == 400 && !c.report().reconcile_delta &&
        c.stock_get(MILITARY_LOT_ARMY, 1, 0, 0) > c.stock_get(MILITARY_LOT_ARMY, 0, 0, 0),
        "priority changes actual delivered army stocks, not just forecast");
    return true;
}
