// Day-local projection of committed facilities. No demand, quota, or assignment
// here survives the pass: only paid stock, purchase orders and convoys do.
namespace {
struct SupplyNetwork {
    MilitaryCore &core;
    const MilitaryWorldDigest &view;
    DemandScratch &ds;
    using Flow = MilitaryFront::SupplyFlow;
    struct Assignment {
        int entry;
        MilitaryFront::SupplyFlow *flow;
        bool disconnected;
    };
    std::vector<Assignment> assignments;
    struct Claim {
        uint64_t front, corps;
        int32_t entry, priority;
        int64_t minimum, gap, share = 0, displaced = 0;
        Flow *flow = nullptr;
    };
    struct Depot {
        int32_t cell = -1, owner = -1, component = -1;
        std::vector<int32_t> offers;
        bool carrier_limited = false;
        int64_t space = 0, lift = 0, handling = 0, receiving = 0;
        int64_t ready_points = 0, provision_target = 0, provisions = 0, spent_lift = 0;
    };
    struct Component {
        std::vector<int> stores;
        std::array<std::vector<Claim>, MILITARY_MAX_SUPPLY_CLASSES> claims;
        std::array<int64_t, MILITARY_MAX_SUPPLY_CLASSES> pending{};
        std::array<std::array<int64_t, Flow::REASONS>, MILITARY_MAX_SUPPLY_CLASSES> blocked{};
    };
    std::vector<Depot> nodes;
    std::vector<Component> networks;
    std::vector<int32_t> region;
    static constexpr int64_t points_per_provision = 20;
    static constexpr int64_t percentages[] = {0, 5, 10, 20};
    // Handling points per milli-good, separate from its food yield or price.
    static constexpr int32_t weights[] = {1, 2, 2, 3, 1, 4};
    int32_t yield_for(int cls, int good) const {
        const auto &ys = core.catalog().supply_yield_q16[cls];
        int i = class_index_of_good(core.catalog(), cls, good);
        return size_t(i) < ys.size() && ys[i] > 0 ? ys[i] : MILITARY_Q16;
    }
    SupplyNetwork(MilitaryCore &c, const MilitaryWorldDigest &d, DemandScratch &scratch)
        : core(c), view(d), ds(scratch) {
        const auto &t = c.terrain();
        const auto &buildings = c.catalog().state_buildings;
        std::map<int32_t, int64_t> storage, handling, receiving;
        for (const auto &row : c.maintenance_rows()) {
            if (row.kind || size_t(row.object_id) >= buildings.size() || row.units <= 0) continue;
            const auto &b = buildings[row.object_id];
            if (b.role < MILITARY_STATE_WAREHOUSE || !military_owns_cell(c, d, row.cell, row.country_slot) ||
                t.is_water[row.cell] || !c.passable_for(row.cell, row.country_slot, d)) continue;
            const int64_t amount = int64_t(b.capacity) * row.units / (row.disrepair ? 2 : 1);
            if (size_t(row.country_slot) >= c._policies.size() || row.country_slot >= d.country_capacity) continue;
            auto &report = c._policies[row.country_slot].network;
            auto &site = report.facilities[row.cell];
            site.disrepair |= row.disrepair != 0;
            if (b.role == MILITARY_STATE_WAREHOUSE) {
                site.storage += amount;
                storage[row.cell] += amount;
                report.warehouses += row.units;
                report.storage += amount;
            } else if (b.role == MILITARY_STATE_TRANSPORT_HUB) {
                site.handling += amount;
                handling[row.cell] += amount;
                report.hubs += row.units;
            } else {
                site.receiving += amount;
                receiving[row.cell] += amount;
                report.stations += row.units;
            }
        }
        // Snapshot rows before stock_add: deleting a row swaps in the last row.
        // Keep country and physical location even after loss of control.
        std::vector<MilitaryStockRow> released;
        for (const auto &row : c.stocks()) {
            if (row.holder_kind != MILITARY_LOT_WAREHOUSE && row.holder_kind != MILITARY_LOT_HAULAGE) continue;
            if (!storage.count(row.holder) || d.cell_owner_slot[row.holder] != row.country_slot) released.push_back(row);
        }
        for (const auto &row : released) {
            c.stock_add(row.holder_kind, row.holder, row.country_slot, row.good, -row.qty);
            c.stock_add(MILITARY_LOT_GARRISON, row.holder, row.country_slot, row.good, row.qty);
        }
        for (auto &front : c._fronts) for (auto &side : front.supply) side = {};
        if (!storage.empty()) build_regions(storage, handling, receiving);
        collect_claims();
    }
    using Capacities = std::map<int32_t, int64_t>;
    void build_regions(const Capacities &storage, const Capacities &handling, const Capacities &receiving) {
        auto &c = core;
        const auto &d = view;
        const auto &t = c.terrain();
        // One stable multi-source flood; no corps x warehouse distance matrix.
        region.assign(t.cell_count, -1);
        std::vector<int32_t> queue;
        for (auto [cell, space] : storage) {
            region[cell] = (int32_t)nodes.size();
            nodes.emplace_back();
            auto &node = nodes.back();
            node.cell = cell; node.owner = d.cell_owner_slot[cell]; node.space = space;
            node.handling = 1000 * (1 + (size_t(cell) < t.settlement_tier.size() ? t.settlement_tier[cell] : 0));
            node.receiving = 1500;
            queue.push_back(cell);
        }
        // Regions assign facility capacity to one nearby store. Join regions
        // that touch on passable land to share demand, not physical inventory.
        std::vector<int> parent;
        for (int i = 0; i < (int)nodes.size(); ++i) parent.push_back(i);
        auto root = [&](int i) {
            while (parent[i] != i) { parent[i] = parent[parent[i]]; i = parent[i]; }
            return i;
        };
        for (size_t head = 0; head < queue.size(); ++head) {
            const int cell = queue[head], owner = nodes[region[cell]].owner;
            for (int dir = 0; dir < 6; ++dir) {
                const int next = t.neighbors[cell * 6 + dir];
                if (size_t(next) >= region.size()) continue;
                if (region[next] >= 0) {
                    if (region[cell] != region[next] && nodes[region[next]].owner == owner) {
                        const int a = root(region[cell]), b = root(region[next]);
                        parent[std::max(a, b)] = std::min(a, b);
                    }
                    continue;
                }
                if (t.is_water[next] ||
                    controller_of_cell(c, d, next) != owner || !c.passable_for(next, owner, d)) continue;
                region[next] = region[cell];
                queue.push_back(next);
            }
        }
        for (int i = 0; i < (int)nodes.size(); ++i) {
            const int first = root(i);
            if (first == i) { nodes[i].component = (int)networks.size(); networks.emplace_back(); }
            nodes[i].component = nodes[first].component;
            networks[nodes[i].component].stores.push_back(i);
        }
        for (auto [cell, amount] : handling) if (region[cell] >= 0) nodes[region[cell]].handling += amount;
        for (auto [cell, amount] : receiving) if (region[cell] >= 0) nodes[region[cell]].receiving += amount;
        for (auto &policy : c._policies) for (auto &[cell, site] : policy.network.facilities) {
            if (region[cell] >= 0) site.depot = nodes[region[cell]].cell;
        }
        for (auto &node : nodes) {
            node.lift = std::min(node.handling, node.receiving);
            auto &report = c._policies[node.owner].network;
            report.facilities.at(node.cell).capacity = node.lift;
            report.capacity += node.lift;
        }
        for (const auto &s : c.shipments()) {
            if (!s.freight || size_t(s.origin_cell) >= region.size() || region[s.origin_cell] < 0) continue;
            auto &node = nodes[region[s.origin_cell]];
            if (node.owner != s.country_slot) continue;
            c._policies[node.owner].network.facilities.at(node.cell).allocated += s.freight;
            node.lift = std::max<int64_t>(0, node.lift - s.freight);
        }
    }
    void collect_claims() {
        auto &c = core;
        const auto &d = view;
        if (ds.entries.empty() || c._fronts.empty()) return;
        std::map<int, const MilitaryCorps *> groups;
        for (const auto &g : c._corps) {
            if (!g.front || g.closing || g.recalling || g.is_template) continue;
            for (auto handle : g.armies) {
                int32_t a;
                if (c.resolve_army(handle, a)) groups.emplace(a, &g);
            }
        }
        for (size_t i = 0; i < ds.entries.size(); ++i) {
            auto &e = ds.entries[i];
            if (e.kind != MILITARY_LOT_ARMY || e.cls < 0 || size_t(e.country) >= c._policies.size()) continue;
            const auto &holder = ds.holders[e.slot];
            auto member = groups.find(holder.holder);
            if (member == groups.end()) continue;
            const auto &g = *member->second;
            auto f = std::lower_bound(c._fronts.begin(), c._fronts.end(), g.front,
                [](const auto &front, uint64_t id) { return front.id < id; });
            if (f == c._fronts.end() || f->id != g.front || f->last_contact != d.day) continue;
            const auto *war = c.find_war_const(f->war);
            if (!war || !war->active || (war->attacker_handle != g.country && war->defender_handle != g.country)) continue;
            const int side = war->attacker_handle == g.country ? 0 : 1;
            const bool disconnected = size_t(e.cell) >= region.size() || region[e.cell] < 0 ||
                nodes[region[e.cell]].owner != e.country;
            assignments.push_back({(int)i, &f->supply[side][e.cls], disconnected});
            if (disconnected) continue;
            auto &node = nodes[region[e.cell]];
            const int priority = f->supply_priority[side];
            const auto days = c.catalog().reserve_days[c._policies[e.country].reserve_policy];
            // Local purchases protect the field buffer. Count paid stock, inbound
            // supplies and today's dispatch before reserving any market goods.
            e.local_limit = std::max<int64_t>(0, holder.want[e.cls] / days * c.catalog().reserve_days.front()
                - holder.held[e.cls] - e.in_flight);
            const int64_t minimum = e.cls == MILITARY_SUPPLY_RATION ? std::max<int64_t>(0,
                holder.want[e.cls] / days - holder.held[e.cls] - e.in_flight) : 0;
            networks[node.component].claims[e.cls].push_back({f->id, g.id, (int)i, priority, std::min(e.want, minimum), e.want, 0, 0, assignments.back().flow});
        }
    }
    // Capped weighted proportional shares. Distribute integer residuals in
    // stable front / corps / holder order, never by container iteration order.
    static void divide(Claim *first, Claim *last, int64_t available) {
        for (bool survival : {true, false}) {
            auto room = [&](const Claim &a) { return std::max<int64_t>(0, (survival ? a.minimum : a.gap) - a.share); };
            auto weight = [&](const Claim &a) { return room(a) * (survival ? 1 : 1 + a.priority); };
            while (available > 0) {
                int64_t total = 0;
                for (auto *a = first; a != last; ++a) total += weight(*a);
                if (total <= 0) break;
                const auto pool = available;
                for (auto *a = first; a != last; ++a) {
                    const auto add = std::min(room(*a), mul_div(pool, weight(*a), total));
                    a->share += add; available -= add;
                }
                for (auto *a = first; a != last && available; ++a) if (room(*a)) { ++a->share; --available; }
            }
        }
    }
    // Settle each rounding boundary once. Splitting a corps into more internal
    // holders must not increase its share of a front, or the front's share.
    static void allocate(std::vector<Claim> &claims, int64_t available) {
        if (available <= 0 || claims.empty()) return;
        std::vector<Claim> lines, groups;
        for (size_t i = 0; i < claims.size(); ++i) {
            const auto &a = claims[i];
            if (lines.empty() || lines.back().front != a.front)
                lines.push_back({a.front, 0, (int)groups.size(), a.priority, 0, 0});
            if (groups.empty() || groups.back().front != a.front || groups.back().corps != a.corps)
                groups.push_back({a.front, a.corps, (int)i, 0, 0, 0});
            lines.back().minimum += a.minimum; lines.back().gap += a.gap;
            groups.back().minimum += a.minimum; groups.back().gap += a.gap;
        }
        divide(lines.data(), lines.data() + lines.size(), available);
        auto subdivide = [](const auto &parents, auto &children) {
            for (size_t i = 0; i < parents.size(); ++i) {
                const size_t end = i + 1 < parents.size() ? parents[i + 1].entry : children.size();
                divide(children.data() + parents[i].entry, children.data() + end, parents[i].share);
            }
        };
        subdivide(lines, groups);
        subdivide(groups, claims);
    }
    // A carrier load is not cash and not army inventory. The distinct holder
    // keeps a dual-use good from being eaten and expended on transport twice.
    const std::vector<int32_t> &carrier_goods() const {
        const auto &fodder = core.catalog().supply_goods[MILITARY_SUPPLY_FODDER];
        return fodder.empty() ? core.catalog().supply_goods[MILITARY_SUPPLY_RATION] : fodder;
    }
    void dispatch() {
        for (auto &node : nodes) {
            int64_t ready = 0;
            for (int cls = 0; cls < STOCK_CLASS_EQUIPMENT; ++cls) {
                if (networks[node.component].claims[cls].empty()) continue;
                int64_t gap = 0;
                for (const auto &a : networks[node.component].claims[cls]) gap += a.gap;
                for (const auto good : core.catalog().supply_goods[cls]) {
                    const int y = yield_for(cls, good);
                    const auto qty = std::min(core.stock_get(MILITARY_LOT_WAREHOUSE, node.cell, node.owner, good),
                        (gap * MILITARY_Q16 + y - 1) / y);
                    ready += qty * weights[cls];
                    gap -= std::min(gap, class_units_of(qty, y));
                }
            }
            for (const auto good : carrier_goods())
                node.provisions += core.stock_get(MILITARY_LOT_HAULAGE, node.cell, node.owner, good);
            node.ready_points = ready;
            node.provision_target = (std::min(ready, node.lift) + points_per_provision - 1) / points_per_provision;
            // Report only the tighter bound, and only if cargo is left after
            // the other stores and local purchases have served this demand.
            node.carrier_limited = node.provisions * points_per_provision < node.lift;
            node.lift = std::min(node.lift, node.provisions * points_per_provision);
        }
        for (auto &net : networks) for (int cls = 0; cls < STOCK_CLASS_EQUIPMENT; ++cls) {
            auto &claims = net.claims[cls];
            if (claims.empty()) continue;
            std::sort(claims.begin(), claims.end(), [](const Claim &a, const Claim &b) {
                return std::tie(a.front, a.corps, a.entry) < std::tie(b.front, b.corps, b.entry);
            });
            int64_t available = 0;
            for (int index : net.stores) {
                auto &node = nodes[index];
                int64_t lift = node.lift;
                for (auto good : core.catalog().supply_goods[cls]) {
                    const auto qty = std::min(core.stock_get(MILITARY_LOT_WAREHOUSE, node.cell, node.owner, good), lift / weights[cls]);
                    available += class_units_of(qty, yield_for(cls, good)); lift -= qty * weights[cls];
                }
            }
            allocate(claims, available);
            // Counterfactual uses the very same minima and rounding boundaries;
            // it is diagnostic only and cannot change dispatch or procurement.
            if (available > 0 && std::any_of(claims.begin(), claims.end(), [&](const Claim &a) {
                    return a.priority != claims.front().priority;
                })) {
                auto equal = claims;
                for (auto &a : equal) { a.priority = 0; a.share = 0; }
                allocate(equal, available);
                for (size_t i = 0; i < claims.size(); ++i)
                    claims[i].displaced = std::max<int64_t>(0, equal[i].share - claims[i].share);
            }
            // Keep the weighted allocation intact. Matching depots by numeric
            // ID first can send two identical loads past one another, leaving
            // both armies hungry despite enough stock on their own cells.
            const auto issue = [&](Depot &node, Claim &a) {
                if (!a.share || node.lift < weights[cls]) return;
                auto &e = ds.entries[a.entry];
                const int army = ds.holders[e.slot].holder;
                for (int good : core.catalog().supply_goods[cls]) {
                    if (a.share <= 0) break;
                    const auto y = yield_for(cls, good);
                    const auto qty = std::min({core.stock_get(MILITARY_LOT_WAREHOUSE, node.cell, node.owner, good),
                        node.lift / weights[cls], (a.share * MILITARY_Q16 + y - 1) / y});
                    const auto units = std::min(a.share, class_units_of(qty, y));
                    if (units <= 0) continue;
                    core.stock_add(MILITARY_LOT_WAREHOUSE, node.cell, node.owner, good, -qty);
                    node.lift -= qty * weights[cls];
                    node.spent_lift += qty * weights[cls];
                    a.share -= units; e.sourced += units;
                    if (node.cell == e.cell) {
                        core.stock_add(MILITARY_LOT_ARMY, army, node.owner, good, qty);
                        continue;
                    }
                    MilitaryShipment s;
                    s.id = core._next_id++; s.country_slot = node.owner;
                    s.dest_kind = MILITARY_LOT_ARMY; s.dest = army; s.dest_handle = core.army_handle(army);
                    s.current_cell = s.origin_cell = node.cell; s.good = good; s.qty = qty;
                    s.freight = qty * weights[cls]; s.departure_day = view.day;
                    s.route_cost_q16 = core.supply_route_cost_q16(node.cell, e.cell, node.owner, view);
                    const int speed = std::max(1, stat_or(view, node.owner, MSTAT_SUPPLY_TRANSPORT));
                    s.eta_day = view.day + std::max<int64_t>(1, (int64_t(s.route_cost_q16) + speed - 1) / speed);
                    core._shipments.push_back(s);
                }
            };
            // Use the existing multi-source flood: no new army x depot search.
            // Hand over local shares before exporting any surplus, then try the
            // nearest depot and finally the stable connected fallback order.
            for (bool local : {true, false}) for (auto &a : claims) {
                const int cell = ds.entries[a.entry].cell;
                auto &node = nodes[region[cell]];
                if ((node.cell == cell) == local) issue(node, a);
            }
            for (int index : net.stores) {
                auto &node = nodes[index];
                if (node.lift < weights[cls]) continue;
                for (auto &a : claims) {
                    if (node.lift < weights[cls]) break;
                    if (a.share && region[ds.entries[a.entry].cell] != index) issue(node, a);
                }
            }
        }
        for (auto &node : nodes) {
            auto debit = (node.spent_lift + points_per_provision - 1) / points_per_provision;
            auto &report = core._policies[node.owner].network;
            report.dispatched += node.spent_lift;
            auto &site = report.facilities.at(node.cell);
            site.allocated += node.spent_lift;
            site.carrier_shortage = node.provisions < node.provision_target;
            for (auto good : carrier_goods()) {
                if (!debit) break;
                const auto take = std::min(debit, core.stock_get(MILITARY_LOT_HAULAGE, node.cell, node.owner, good));
                core.stock_add(MILITARY_LOT_HAULAGE, node.cell, node.owner, good, -take);
                core.record_consumption(node.owner, take);
                node.provisions -= take;
                debit -= take;
            }
        }
    }
    void record_dispatch() {
        for (const auto &a : assignments) a.flow->dispatched += ds.entries[a.entry].sourced;
    }
    void record_orders() {
        for (const auto &a : assignments) {
            const auto &e = ds.entries[a.entry];
            a.flow->requested += e.want;
            a.flow->remaining += e.want - e.sourced;
            if (!a.disconnected || e.want <= e.sourced) continue;
            auto &report = core._policies[e.country].network;
            if (report.warehouses) {
                a.flow->blocked[Flow::DISCONNECTED] += e.want - e.sourced;
                ++report.disconnected;
            } else {
                bool priced_out = false;
                const auto quota = ds.quota_left[e.country], cash = ds.cash_left[e.country];
                for (int i = e.reach_begin; i < e.reach_end; ++i) {
                    const auto row = ds.reach[i].row;
                    if (ds.row_left[core.market_source(row)] > 0 && procurement_wallet(1, core._md_row_price[row]) >
                        (quota < 0 ? cash : std::min(cash, quota))) priced_out = true;
                }
                a.flow->blocked[priced_out ? Flow::FUNDS : Flow::MARKET] += e.want - e.sourced;
                if (priced_out) ++report.short_funds;
                else ++report.short_supply;
            }
        }
        for (const auto &a : assignments)
            a.flow->local_orders = a.flow->requested - a.flow->remaining - a.flow->dispatched;
    }
    void inbound(const Depot &node, MilitaryIntent &buy, uint8_t kind, std::vector<MilitaryIntent> &out) {
        MilitaryPurchaseOrder order;
        order.dest_kind = kind; order.dest = order.destination_cell = node.cell;
        order.stock_good = buy.good;
        if (buy.cell != node.cell) {
            order.route_cost_q16 = core.supply_route_cost_q16(buy.cell, node.cell, node.owner, view);
            const int speed = std::max(1, stat_or(view, node.owner, MSTAT_SUPPLY_TRANSPORT));
            order.days = std::max<int64_t>(1, (int64_t(order.route_cost_q16) + speed - 1) / speed);
        }
        core.queue_purchase(buy, order, out);
        ++core._report.intents_emitted;
    }
    void replenish(std::vector<MilitaryIntent> &out) {
        if (nodes.empty()) return;
        auto reserve = [&](int cell, int country, int good, int64_t qty, int reason) {
            if (size_t(cell) >= region.size() || region[cell] < 0) return;
            auto &node = nodes[region[cell]];
            if (node.owner != country || node.cell != cell) return;
            for (int cls = 0; cls < STOCK_CLASS_EQUIPMENT; ++cls) {
                if (class_index_of_good(core.catalog(), cls, good) < 0) continue;
                node.space -= qty * weights[cls];
                auto &net = networks[node.component];
                const auto units = class_units_of(qty, yield_for(cls, good));
                net.pending[cls] += units;
                if (reason < 0) reason = node.carrier_limited ? Flow::CARRIERS : Flow::LIFT;
                net.blocked[cls][reason] += units;
                break;
            }
        };
        for (const auto &row : core.stocks()) if (row.holder_kind == MILITARY_LOT_WAREHOUSE)
            reserve(row.holder, row.country_slot, row.good, row.qty, -1);
        for (const auto &s : core.shipments()) {
            if (s.dest_kind == MILITARY_LOT_WAREHOUSE) reserve(s.dest, s.country_slot, s.good, s.qty, Flow::TRANSIT);
            if (s.dest_kind == MILITARY_LOT_HAULAGE && size_t(s.dest) < region.size() && region[s.dest] >= 0) {
                auto &node = nodes[region[s.dest]];
                if (node.cell == s.dest && node.owner == s.country_slot) node.provisions += s.qty;
            }
        }
        for (const auto &order : core.purchase_orders()) {
            const auto slot = core.country_slot_for_handle(order.intent.country_a);
            if (order.dest_kind == MILITARY_LOT_WAREHOUSE)
                reserve(order.dest, slot, order.stock_good, order.intent.count, Flow::ORDERED);
            if (order.dest_kind == MILITARY_LOT_HAULAGE && size_t(order.dest) < region.size() && region[order.dest] >= 0) {
                auto &node = nodes[region[order.dest]];
                if (node.cell == order.dest && node.owner == slot) node.provisions += order.intent.count;
            }
        }
        std::vector<int64_t> budgets(ds.cash_left.size());
        for (size_t i = 0; i < std::min(budgets.size(), core._policies.size()); ++i) {
            const auto available = ds.quota_left[i] < 0 ? ds.cash_left[i] : std::min(ds.cash_left[i], ds.quota_left[i]);
            budgets[i] = mul_div(available, percentages[core._policies[i].transport_policy], 100);
        }
        for (auto &node : nodes) {
            // Share the local procurement ring and remaining merchant quotas.
            // A remote receipt starts a convoy; it never credits this store directly.
            int32_t begin = 0, end = 0;
            military_supply_ring(core, node.cell, begin, end);
            for (int i = begin; i < end; ++i) {
                const int cell = core._ring_cells[i];
                if (size_t(cell) >= region.size() || region[cell] < 0 || nodes[region[cell]].component != node.component ||
                    !military_owns_cell(core, view, cell, node.owner)) continue;
                for (int k = core._md_cell_off[cell]; k < core._md_cell_off[cell + 1]; ++k)
                    node.offers.push_back(core._md_cell_rows[k]);
            }
            auto &budget = budgets[node.owner];
            auto &policy = core._policies[node.owner];
            auto &quota = ds.quota_left[node.owner];
            // Refill for the next load of paid, still-needed cargo only. Count
            // inbound orders once, but never reuse provisions burned at dispatch.
            const auto next_load = std::min(std::min(node.handling, node.receiving),
                std::max<int64_t>(0, node.ready_points - node.spent_lift));
            int64_t need = (next_load + points_per_provision - 1) / points_per_provision - node.provisions;
            if (need <= 0) continue;
            if (!budget) continue;
            for (int row : node.offers) {
                if (need <= 0) break;
                const int good = core._md_row_good[row];
                if (std::find(carrier_goods().begin(), carrier_goods().end(), good) == carrier_goods().end()) continue;
                const int64_t price = core._md_row_price[row];
                if (price <= 0) continue;
                const auto qty = std::min({need, ds.row_left[core.market_source(row)], mul_div(budget, MILITARY_GOODS_SCALE, price)});
                if (qty <= 0) continue;
                MilitaryIntent buy;
                buy.kind = MILITARY_INTENT_PROCURE_GOOD; buy.country_a = country_handle_for(view, node.owner);
                buy.cell = core._md_row_cell[row]; buy.good = good; buy.count = qty; buy.amount = procurement_wallet(qty, price);
                budget -= buy.amount; ds.cash_left[node.owner] -= buy.amount; ds.row_left[core.market_source(row)] -= qty; need -= qty;
                if (quota >= 0) { quota -= buy.amount; policy.procurement_budget_used += buy.amount; }
                policy.network.carrier_cost += buy.amount;
                inbound(node, buy, MILITARY_LOT_HAULAGE, out);
            }
        }
        for (auto &net : networks) for (int cls = 0; cls < STOCK_CLASS_EQUIPMENT; ++cls) {
            int64_t gap = -net.pending[cls];
            for (const auto &a : net.claims[cls]) {
                const auto &e = ds.entries[a.entry];
                gap += e.want - e.sourced;
            }
            if (net.claims[cls].empty()) continue;
            const int owner = nodes[net.stores.front()].owner;
            bool room = false;
            bool unaffordable = false;
            auto &cash = ds.cash_left[owner], &quota = ds.quota_left[owner];
            for (int index : net.stores) {
                auto &node = nodes[index];
                if (gap <= 0) break;
                if (node.space < weights[cls]) continue;
                for (int row : node.offers) {
                    if (gap <= 0) break;
                    const int good = core._md_row_good[row];
                    const int64_t price = core._md_row_price[row];
                    if (price <= 0 || class_index_of_good(core.catalog(), cls, good) < 0) continue;
                    const auto y = yield_for(cls, good);
                    const auto budget = quota < 0 ? cash : std::min(cash, quota);
                    const auto minimum = (MILITARY_Q16 + int64_t(y) - 1) / y;
                    const auto affordable = mul_div(budget, MILITARY_GOODS_SCALE, price);
                    if (ds.row_left[core.market_source(row)] >= minimum && affordable < ds.row_left[core.market_source(row)] &&
                        affordable < node.space / weights[cls]) unaffordable = true;
                    const auto qty = std::min({ds.row_left[core.market_source(row)], node.space / weights[cls],
                        affordable, (gap * MILITARY_Q16 + y - 1) / y});
                    const auto units = class_units_of(qty, y);
                    if (units <= 0) continue;
                    MilitaryIntent buy;
                    buy.kind = MILITARY_INTENT_PROCURE_GOOD; buy.cell = core._md_row_cell[row]; buy.good = good;
                    buy.country_a = country_handle_for(view, node.owner); buy.count = qty;
                    buy.amount = procurement_wallet(qty, price);
                    cash -= buy.amount; ds.row_left[core.market_source(row)] -= qty; gap -= units; node.space -= qty * weights[cls];
                    if (quota >= 0) {
                        quota -= buy.amount;
                        core._policies[node.owner].procurement_budget_used += buy.amount;
                    }
                    net.blocked[cls][Flow::ORDERED] += units;
                    inbound(node, buy, MILITARY_LOT_WAREHOUSE, out);
                }
                room |= node.space >= weights[cls];
                if (gap <= 0) break;
            }
            // Attribute once after every source had its chance. Allocate each
            // obstruction in stable claim order; no store can count a second
            // store's fulfilled demand, and paid transit is never a new order.
            auto &report = core._policies[owner].network;
            auto &pool = net.blocked[cls];
            // Attribute overload only when even an empty network dedicated
            // entirely to the highest-yield ration cannot cover one day. Do
            // not use the multi-day reserve target as a daily requirement.
            int64_t overload = 0;
            if (cls == MILITARY_SUPPLY_RATION && pool[Flow::LIFT]) {
                int best = 0;
                for (auto good : core.catalog().supply_goods[cls]) best = std::max(best, yield_for(cls, good));
                int64_t unmet = 0;
                for (const auto &a : net.claims[cls]) {
                    overload += a.minimum;
                    unmet += std::max<int64_t>(0, a.minimum - ds.entries[a.entry].sourced);
                }
                for (int index : net.stores) {
                    const auto &node = nodes[index];
                    overload -= class_units_of(std::min(node.handling, node.receiving) / weights[cls], best);
                }
                overload = std::clamp<int64_t>(overload, 0, std::min(unmet, pool[Flow::LIFT]));
                pool[Flow::LIFT] -= overload;
            }
            const auto missing = !room ? Flow::STORAGE : unaffordable ? Flow::FUNDS : Flow::MARKET;
            for (const auto &a : net.claims[cls]) {
                const auto &e = ds.entries[a.entry];
                int64_t left = e.want - e.sourced;
                auto &reasons = a.flow->blocked;
                const auto excess = std::min(overload, std::max<int64_t>(0, a.minimum - e.sourced));
                reasons[Flow::OVERLOAD] += excess; left -= excess; overload -= excess;
                for (auto reason : {Flow::CARRIERS, Flow::LIFT, Flow::TRANSIT, Flow::ORDERED}) {
                    const auto take = std::min(left, pool[reason]);
                    if (!take) continue;
                    reasons[reason] += take; pool[reason] -= take; left -= take;
                    if (reason == Flow::CARRIERS) ++report.short_carriers;
                    if (reason == Flow::LIFT) ++report.short_lift;
                }
                const auto displaced = std::min(left, a.displaced);
                reasons[Flow::COMPETITION] += displaced; left -= displaced;
                if (!left) continue;
                reasons[missing] += left;
                if (missing == Flow::STORAGE) ++report.short_storage;
                else if (missing == Flow::FUNDS) ++report.short_funds;
                else ++report.short_supply;
            }
        }
    }
};
} // namespace
