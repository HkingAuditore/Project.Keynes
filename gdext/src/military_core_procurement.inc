// Private implementation of military_core_logistics.cpp; included once inside namespace pk.
#include "military_core_procurement_scratch.inc"
#include "military_core_supply_field.inc"
namespace {
// Goods to buy so that `units` of need arrive after transit loss.
int64_t gross_goods(int64_t units, int32_t yield_q16, int32_t eta_q16) {
    const int64_t net = (units * MILITARY_Q16 + yield_q16 - 1) / yield_q16;
    return eta_q16 >= MILITARY_Q16 ? net : mul_div_ceil_safe(net, MILITARY_Q16, eta_q16);
}
} // namespace
void MilitaryCore::run_procurement(const MilitaryWorldDigest &digest,
                                   std::vector<MilitaryIntent> &out) {
    MilitaryIntent reset;
    reset.kind = MILITARY_INTENT_PROCUREMENT_DEMAND;
    reset.cell = -1;
    if (!_lots.active.empty() || !_training.empty()) out.push_back(reset);
    // The maintenance channel's unfunded gap (design S4-4) rides the same
    // forecast lane. It is appended after the reset row above so the reset cannot
    // wipe it, and it carries no custody or cash - it is a signal, never a sale.
    for (const MilitaryIntent &maint_signal : _maint_forecast) out.push_back(maint_signal);
    const int32_t cells = _terrain.cell_count;
    const int32_t capacity = digest.country_capacity;
    if (cells <= 0 || capacity <= 0) return;
    if ((int32_t)_cell_controller.size() < cells) _cell_controller.resize((size_t)cells, -1);
    const int32_t unit_count = (int32_t)_catalog.units.size();
    if (unit_count > MILITARY_MAX_UNIT_TYPES) return;
    // ---- 0. QUOTA (任务 8 / 需求 5.4, 7.1) --------------------------------
    // 采购量 = min(缺口, 预算配额). The quota is money, taken from the same
    // envelope split that pays wages and upkeep, so all three channels read one
    // arithmetic and cannot disagree about what the day's cash is.
    //
    // Procurement is a LOW-priority channel (需求 7.2): unlike 军饷 it never
    // overspends, it just stops. `-1` marks "no envelope" and leaves the legacy
    // full-gap purchase untouched, which is what every foreign AI country runs.
    //
    // Both outcome fields are reset here, before any early return, so a day with
    // no demanders or no markets reports zero instead of last pass's numbers.
    for (size_t slot = 0; slot < _policies.size(); ++slot) {
        _policies[slot].procurement_budget_used = 0;
        _policies[slot].procurement_deferred_units = 0;
    }
    DemandScratch &ds = demand_scratch();
    ds.clear();
    ds.quota_left.assign((size_t)capacity, -1);
    ds.cash_left.assign((size_t)capacity, 0);
    for (int32_t country = 0; country < capacity; ++country) {
        if ((size_t)country >= digest.country_cash.size()) continue;
        int64_t cash = std::max<int64_t>(0, digest.country_cash[(size_t)country]);
        // Payroll was planned first (design S4-1); this pass may only promise
        // what is left of the same frozen snapshot.
        if ((size_t)country < _policies.size()) {
            const MilitaryCountryPolicy &policy = _policies[(size_t)country];
            cash = std::max<int64_t>(0, cash - policy.wage_planned_today);
        }
        ds.cash_left[(size_t)country] = cash;
    }
    for (const auto &purchase : _purchase_orders) {
        const int32_t country = ensure_country_slot(purchase.intent.country_a);
        // Includes maintenance placed earlier today. Do not debit its policy counter again.
        if (country < 0 || country >= capacity) continue;
        auto &balance = ds.cash_left[(size_t)country];
        balance -= std::clamp<int64_t>(purchase.intent.amount, 0, balance);
        if (purchase.channel != 0 || purchase.dest_kind >= MILITARY_LOT_WAREHOUSE) continue;
        if (purchase.dest_kind == MILITARY_LOT_TRAINING) {
            ds.training_in_flight.emplace_back(purchase.dest_handle, purchase.category);
            continue;
        }
        if (purchase.dest_kind == MILITARY_LOT_ARMY &&
            army_handle(purchase.dest) != purchase.dest_handle) continue;
        const int32_t eta = (purchase.days > 0 && purchase.days < MILITARY_Q16)
                                ? purchase.days
                                : MILITARY_Q16;
        const int64_t net_count = (eta >= MILITARY_Q16)
                                      ? purchase.intent.count
                                      : ((purchase.intent.count * static_cast<int64_t>(eta)) >> 16);
        for (int32_t cls = 0; cls < MILITARY_MAX_SUPPLY_CLASSES; ++cls) {
            if (cls == STOCK_CLASS_EQUIPMENT) continue;
            const int32_t index = class_index_of_good(_catalog, cls, purchase.intent.good);
            if (index < 0) continue;
            const auto &yields = _catalog.supply_yield_q16[(size_t)cls];
            ds.in_flight.push_back({{country, purchase.dest_kind, purchase.dest, cls},
                class_units_of(net_count, (size_t)index < yields.size()
                    ? yields[(size_t)index] : MILITARY_Q16)});
        }
    }
    for (const MilitaryShipment &shipment : _shipments) {
        if (shipment.qty <= 0) continue;
        if (shipment.dest_kind == MILITARY_LOT_TRAINING) {
            ds.training_in_flight.emplace_back(shipment.dest_handle, -1 - shipment.good);
            continue;
        }
        if (shipment.dest_kind == MILITARY_LOT_ARMY &&
            army_handle(shipment.dest) != shipment.dest_handle) continue;
        for (int32_t cls = 0; cls < MILITARY_MAX_SUPPLY_CLASSES; ++cls) {
            if (cls == STOCK_CLASS_EQUIPMENT) continue;
            const int32_t index = class_index_of_good(_catalog, cls, shipment.good);
            if (index < 0) continue;
            const auto &yields = _catalog.supply_yield_q16[(size_t)cls];
            ds.in_flight.push_back({{shipment.country_slot, shipment.dest_kind, shipment.dest, cls},
                class_units_of(shipment.qty, (size_t)index < yields.size()
                    ? yields[(size_t)index] : MILITARY_Q16)});
        }
    }
    _report.procurement_inflight_rows += (int64_t)ds.in_flight.size();
    ds.flight_sums_ready = ds.flight_sums.build(ds.in_flight);
    if (ds.flight_sums_ready) {
        _report.procurement_inflight_keys += (int64_t)ds.flight_sums.size();
    } else {
        ++_report.procurement_inflight_sort_fallbacks;
        std::sort(ds.in_flight.begin(), ds.in_flight.end());
    }
    std::sort(ds.training_in_flight.begin(), ds.training_in_flight.end());
    for (size_t slot = 0; slot < _policies.size() && (int32_t)slot < capacity; ++slot) {
        if (_policies[slot].budget_share_bp <= 0) continue;
        const int64_t cash = (size_t)slot < digest.country_cash.size()
                                 ? digest.country_cash[slot] : 0;
        const MilitaryBudgetSplit split = budget_split((int32_t)slot, cash);
        if (!split.enabled) continue;
        ds.quota_left[slot] = std::max<int64_t>(0, split.procurement_ceiling);
    }
    // ---- 1. DEMAND --------------------------------------------------------
    const int64_t ration_per_head =
        _catalog.ration_need_per_head_q16 > 0 ? _catalog.ration_need_per_head_q16 : MILITARY_Q16;
    const int32_t category_count = (int32_t)_catalog.categories.size();
    auto scale_of = [&](int32_t slot, int32_t cell) {
        const int32_t landform = terrain_of_cell(_terrain, cell);
        const int64_t terrain_mult = landform_supply_mult_q16(_catalog, landform);
        const int64_t consume_mult = stat_or(digest, slot, MSTAT_SUPPLY_CONSUMPTION);
        return (int32_t)clamp_q16((terrain_mult * consume_mult) >> 16, 1, 8 * MILITARY_Q16);
    };
    const auto reserve_days = [&](int32_t country) {
        const auto tier = size_t(country) < _policies.size() ? _policies[country].reserve_policy : 1;
        return _catalog.reserve_days[tier];
    };
    auto add_demander = [&](uint8_t kind, int32_t holder, int32_t country, int32_t cell,
                            bool in_combat) {
        if (country < 0 || country >= capacity || cell < 0 || cell >= cells) return;
        // One walk over the holder's lot chain (no per-call chain copy).
        const bool army_kind = kind == (uint8_t)MILITARY_LOT_ARMY;
        const int32_t head = military_lot_head(*this, kind, holder);
        if (head < 0) return;
        bool seen[MILITARY_MAX_UNIT_TYPES] = {};
        int64_t heads[MILITARY_MAX_UNIT_TYPES] = {};
        bool any = false;
        for (int32_t i = head; i >= 0; i = (size_t)i < _lot_next.size() ? _lot_next[(size_t)i] : -1) {
            if (!_lots.active[(size_t)i]) continue;
            if (_lots.location_kind[(size_t)i] != kind) continue;
            if (_lots.location[(size_t)i] != holder) continue;
            const int64_t count = _lots.count[(size_t)i];
            if (count <= 0) continue;
            if (_lots.country_slot[(size_t)i] != country) continue;
            const int32_t unit = _lots.unit_type[(size_t)i];
            if (unit < 0 || unit >= unit_count) continue;
            seen[unit] = true;
            heads[unit] += count;
            any = true;
        }
        (void)army_kind;
        if (!any) return;
        Demander h;
        h.country = country;
        h.cell = cell;
        h.kind = kind;
        h.holder = holder;
        h.in_combat = in_combat ? 1 : 0;
        const int32_t scale = scale_of(country, cell);
        for (int32_t unit = 0; unit < unit_count; ++unit) {
            if (!seen[unit] || heads[unit] <= 0) continue;
            const MilitaryUnitType &type = _catalog.units[(size_t)unit];
            int64_t per_head = ration_per_head;
            if (in_combat) per_head = (per_head * 5) >> 2;
            h.want[MILITARY_SUPPLY_RATION] += mul_q16(mul_q16(heads[unit], (int32_t)per_head), scale);
            for (int32_t cls = MILITARY_SUPPLY_FODDER; cls < MILITARY_MAX_SUPPLY_CLASSES; ++cls) {
                if (cls == STOCK_CLASS_EQUIPMENT) continue;
                if (_catalog.supply_goods[(size_t)cls].empty()) continue;
                int64_t per_100 = type.idle_per_100_day[(size_t)cls];
                if (in_combat) per_100 += type.combat_per_100_day[(size_t)cls];
                if (per_100 <= 0) continue;
                int64_t units = (heads[unit] * per_100) / 100;
                if (units <= 0) units = 1;
                h.want[(size_t)cls] += mul_q16(units, scale);
            }
        }
        if (army_kind && !_catalog.gear.empty()) {
            std::array<int64_t, MILITARY_MAX_SUPPLY_CLASSES> extra{};
            int64_t total = 0;
            for (int32_t unit = 0; unit < unit_count; ++unit) total += heads[unit];
            add_gear_supply(holder, total, extra, true);
            for (size_t cls = 0; cls < extra.size(); ++cls) h.want[cls] += mul_q16(extra[cls], scale);
        }
        // Held stock (need units per class, equipment categories covered) through
        // the stock row index, so a holder never scans the whole row table.
        for (int32_t cls = 0; cls < MILITARY_MAX_SUPPLY_CLASSES; ++cls) {
            if (cls == STOCK_CLASS_EQUIPMENT) continue;
            const std::vector<int32_t> &goods = _catalog.supply_goods[(size_t)cls];
            const std::vector<int32_t> &yields = _catalog.supply_yield_q16[(size_t)cls];
            for (size_t g = 0; g < goods.size(); ++g) {
                const int32_t at = military_stock_row(*this, kind, holder, country, goods[g]);
                if (at < 0) continue;
                const int32_t y = g < yields.size() && yields[g] > 0 ? yields[g] : MILITARY_Q16;
                h.held[(size_t)cls] += class_units_of(_stocks[(size_t)at].qty, y);
            }
        }
        for (size_t cat = 0; cat < _catalog.categories.size() && cat < 64; ++cat) {
            if (military_stock_row(*this, kind, holder, country, -1 - (int32_t)cat) >= 0) {
                h.equip_covered |= (1ull << cat);
            }
        }
        bool below = false;
        for (int32_t cls = 0; cls < MILITARY_MAX_SUPPLY_CLASSES; ++cls) {
            if (cls == STOCK_CLASS_EQUIPMENT) continue;
            const int64_t daily = h.want[(size_t)cls];
            const int64_t want = daily * reserve_days(country);
            h.want[(size_t)cls] = want;
            if (want <= 0) continue;
            if (h.held[(size_t)cls] < (want + 1) / 2) below = true;
        }
        std::vector<std::pair<int32_t, int64_t>> short_gear;
        if (army_kind) gear_shortfalls(holder, short_gear);
        if (!below && short_gear.empty()) return;
        h.entry_begin = (int32_t)ds.entries.size();
        h.entry_count = 0;
        ds.holders.push_back(h);
    };
    for (int32_t a = 0; a < (int32_t)_armies.active.size(); ++a) {
        if (!_armies.active[(size_t)a]) continue;
        add_demander((uint8_t)MILITARY_LOT_ARMY, a, _armies.owner_slot[(size_t)a],
                     _armies.cell[(size_t)a], _armies.engagement[(size_t)a] >= 0);
    }
    auto add_garrison = [&](int32_t cell) {
        ++_report.procurement_garrison_heads_visited;
        if (_lot_cell_head[(size_t)cell] < 0) return;
        int32_t country = -1;
        military_for_each_lot(*this, (uint8_t)MILITARY_LOT_GARRISON, cell, [&](int32_t i) {
            if (_lots.count[(size_t)i] <= 0) return;
            const int32_t slot = _lots.country_slot[(size_t)i];
            if (country < 0 || slot < country) country = slot;
        });
        if (country < 0) return;
        add_demander((uint8_t)MILITARY_LOT_GARRISON, cell, country, cell, false);
    };
    static thread_local std::vector<int32_t> garrison_cells;
    if (military_garrison_candidate_cells(*this, garrison_cells)) {
        for (int32_t cell : garrison_cells) add_garrison(cell);
    } else {
        for (size_t c = 0; c < _lot_cell_head.size(); ++c) add_garrison((int32_t)c);
    }
    // Training orders waiting for equipment (design 5.6): one delivery each,
    // sourced from the same 3-cell market ring as the garrison that trains.
    for (size_t t = 0; t < _training.size(); ++t) {
        const MilitaryTrainingOrder &order = _training[t];
        if (order.equipment_ready != 0 || order.count <= 0) continue;
        const int32_t slot = order.country_slot;
        if (slot < 0 || slot >= capacity) continue;
        if (order.cell < 0 || order.cell >= cells) continue;
        if (order.to_unit < 0 || order.to_unit >= unit_count) continue;
        Demander h;
        h.country = slot;
        h.cell = order.cell;
        h.kind = MILITARY_LOT_TRAINING;
        h.holder = (int32_t)t;
        h.in_combat = 0;
        h.entry_begin = (int32_t)ds.entries.size();
        h.entry_count = 0;
        ds.holders.push_back(h);
    }
    // ---- 2. ENTRIES -------------------------------------------------------
    std::vector<DemandEntry> &entries = ds.entries;
    for (size_t hi = 0; hi < ds.holders.size(); ++hi) {
        Demander &h = ds.holders[hi];
        h.entry_begin = (int32_t)entries.size();
        if (h.kind == MILITARY_LOT_TRAINING) {
            MilitaryTrainingOrder &order = _training[(size_t)h.holder];
            const MilitaryUnitType &type = _catalog.units[(size_t)order.to_unit];
            for (int32_t si = 0; si < type.slot_count; ++si) {
                if (order.slot_delivered_quality[si] > 0 && order.issued_goods[si] == 0) continue;
                if (!equipment_slot_available(_catalog, digest, order.country_slot, type, si))
                    continue;
                const int64_t per_100 = type.slot_qty_per_100[(size_t)si];
                if (per_100 <= 0) continue;
                const int32_t category = type.slot_category[(size_t)si];
                if (category < 0 || category >= category_count) continue;
                if (std::binary_search(ds.training_in_flight.begin(), ds.training_in_flight.end(),
                        std::make_pair(order.id, category))) continue;
                const int64_t qty = training_requirement(order.count, per_100) - order.issued_goods[si];
                if (qty <= 0) continue;
                DemandEntry e;
                e.country = h.country;
                e.cell = h.cell;
                e.slot = (int32_t)hi;
                e.kind = MILITARY_LOT_TRAINING;
                e.cls = -1;
                e.category = category;
                e.min_quality = type.slot_min_quality[(size_t)si];
                e.core = type.slot_core[(size_t)si];
                e.want = qty;
                // Reuse this country's local returns before reserving market cash.
                // Catalog order is stable; no scan of unrelated stock rows.
                if (military_owns_cell(*this, digest, h.cell, h.country)) {
                    for (int32_t good : _catalog.categories[category].good_ids) {
                        const auto available = std::min(e.want, stock_get(MILITARY_LOT_GARRISON, h.cell, h.country, good));
                        if (!available || !equipment_candidate_allowed(_catalog, e, good)) continue;
                        const auto used = available - fit_training_goods(*this, order, category,
                            equip_good_quality(_catalog, good), available);
                        stock_add(MILITARY_LOT_GARRISON, h.cell, h.country, good, -used);
                        e.want -= used;
                        if (!e.want) break;
                    }
                }
                if (e.want > 0) entries.push_back(e);
            }
        } else {
            for (int32_t cls = 0; cls < MILITARY_MAX_SUPPLY_CLASSES; ++cls) {
                if (cls == STOCK_CLASS_EQUIPMENT) continue;
                const int64_t missing = h.want[(size_t)cls] - h.held[(size_t)cls];
                if (missing <= 0) continue;
                if (_catalog.supply_goods[(size_t)cls].empty()) continue;
                DemandEntry e;
                e.country = h.country;
                e.cell = h.cell;
                e.slot = (int32_t)hi;
                e.kind = h.kind;
                e.cls = cls;
                const DemandScratch::FlightKey key{h.country, h.kind, h.holder, cls};
                if (ds.flight_sums_ready) {
                    e.in_flight = ds.flight_sums.get(key);
                } else {
                    auto cargo = std::lower_bound(ds.in_flight.begin(), ds.in_flight.end(), key,
                        [](const auto &row, const auto &value) { return row.first < value; });
                    while (cargo != ds.in_flight.end() && cargo->first == key) {
                        e.in_flight += cargo->second;
                        ++cargo;
                    }
                }
                if (missing <= e.in_flight) continue;
                e.want = missing - e.in_flight;
                if (cls == MILITARY_SUPPLY_RATION)
                    e.today = h.want[(size_t)cls] / reserve_days(h.country) - h.held[(size_t)cls] - e.in_flight;
                entries.push_back(e);
            }
            if (h.kind == MILITARY_LOT_ARMY) {
                std::vector<std::pair<int32_t, int64_t>> short_gear;
                gear_shortfalls(h.holder, short_gear);
                for (const auto &[category, want] : short_gear) {
                    DemandEntry e;
                    e.country = h.country;
                    e.cell = h.cell;
                    e.slot = (int32_t)hi;
                    e.kind = h.kind;
                    e.cls = -1;
                    e.category = category;
                    e.min_quality = 1;
                    e.core = 1;
                    e.want = want;
                    entries.push_back(e);
                }
            }
        }
        h.entry_count = (int32_t)entries.size() - h.entry_begin;
    }
    for (auto &front : _fronts) for (auto &side : front.supply) side = {};
    if (entries.empty()) return;
    // ---- 2.5 WEIGHTED SUPPLY ROUTES (homeland -> holder) ------------------
    // Group holders by country so each country runs at most one bounded
    // multi-source Dijkstra from its owned & controlled homeland territory.
    static thread_local std::vector<std::vector<int32_t>> country_holders;
    if ((int32_t)country_holders.size() < capacity) country_holders.resize((size_t)capacity);
    for (int32_t c = 0; c < capacity; ++c) country_holders[(size_t)c].clear();
    for (size_t hi = 0; hi < ds.holders.size(); ++hi) {
        const Demander &h = ds.holders[hi];
        if (h.entry_count <= 0) continue;
        if (h.country >= 0 && h.country < capacity) {
            country_holders[(size_t)h.country].push_back((int32_t)hi);
        }
    }
    static thread_local std::vector<int32_t> country_targets;
    static thread_local std::vector<SupplyRouteResult> country_routes;
    for (int32_t country = 0; country < capacity; ++country) {
        const auto &hlist = country_holders[(size_t)country];
        if (hlist.empty()) continue;
        country_targets.clear();
        country_targets.reserve(hlist.size());
        for (int32_t hi : hlist) country_targets.push_back(ds.holders[(size_t)hi].cell);
        supply_route_solver().solve_country(*this, digest, country, country_targets, country_routes);
        for (size_t k = 0; k < hlist.size(); ++k) {
            const Demander &h = ds.holders[(size_t)hlist[k]];
            const SupplyRouteResult &route = country_routes[k];
            for (int32_t ei = h.entry_begin; ei < h.entry_begin + h.entry_count; ++ei) {
                DemandEntry &e = entries[(size_t)ei];
                e.anchor_cell = route.anchor_cell;
                e.route_cost_q16 = route.route_cost_q16;
                e.efficiency_q16 = route.efficiency_q16;
            }
        }
    }
    // ---- 3. WANT + SELL ---------------------------------------------------
    MarketDayScope day(*this);
    day.ensure(digest);
    const size_t live = _md_row_cell.size();
    ds.row_left.assign(live, 0);
    for (size_t r = 0; r < live; ++r) ds.row_left[r] = _md_row_sellable[r];
    auto &market_cache = homeland_market_cache();
    market_cache.clear();
    for (size_t ei = 0; ei < entries.size(); ++ei) {
        DemandEntry &e = entries[(size_t)ei];
        e.cursor = e.reach_begin = (int32_t)ds.reach.size();
        if (e.anchor_cell < 0 || e.efficiency_q16 <= 0) {
            e.reach_end = e.reach_begin;
            continue;
        }
        const auto &markets = market_cache.markets_from(
            *this, digest, _md_cell_off, e.country, e.anchor_cell);
        for (const auto &mc : markets) {
            const int32_t at = mc.cell;
            const int32_t first = _md_cell_off[(size_t)at];
            const int32_t last = _md_cell_off[(size_t)at + 1];
            if (first >= last) continue;
            for (int32_t k = first; k < last; ++k) {
                const int32_t row = _md_cell_rows[(size_t)k];
                if (row < 0 || (size_t)row >= live) continue;
                int64_t price = 0;
                if (e.cls >= 0) {
                    const int32_t good = _md_row_good[(size_t)row];
                    const int32_t index = class_index_of_good(_catalog, e.cls, good);
                    if (index < 0) continue;
                    const std::vector<int32_t> &yields = _catalog.supply_yield_q16[(size_t)e.cls];
                    const int32_t y = (size_t)index < yields.size() ? yields[(size_t)index] : MILITARY_Q16;
                    price = price_per_unit_q16(_md_row_price[(size_t)row], y);
                } else {
                    const int32_t good = _md_row_good[(size_t)row];
                    if (category_of_good(_catalog, good) != e.category) continue;
                    if (!equipment_candidate_allowed(_catalog, e, good)) continue;
                    price = _md_row_price[(size_t)row];
                }
                ReachRow rr;
                rr.row = row;
                rr.bfs_dist = mc.bfs_dist;
                rr.price_q16 = price;
                rr.quality_priority = equipment_quality_priority(
                    _catalog, e, _md_row_good[(size_t)row]);
                ds.reach.push_back(rr);
            }
        }
        e.reach_end = (int32_t)ds.reach.size();
        // Nearest homeland market first, then cheapest per need unit, then row id.
        std::sort(ds.reach.begin() + e.reach_begin, ds.reach.begin() + e.reach_end,
                  [](const ReachRow &a, const ReachRow &b) {
                      if (a.quality_priority != b.quality_priority) return a.quality_priority < b.quality_priority;
                      if (a.bfs_dist != b.bfs_dist) return a.bfs_dist < b.bfs_dist;
                      if (a.price_q16 != b.price_q16) return a.price_q16 < b.price_q16;
                      return a.row < b.row;
                  });
    }
    ds.row_share.assign(live, {});
    enum { FOOD_TODAY, SUPPLIES, TRAINING_KIT, PASSES };
    for (int pass = FOOD_TODAY; pass < PASSES; ++pass) {
        const bool today = pass == FOOD_TODAY, share = pass != TRAINING_KIT;
        ds.open.clear();
        for (size_t ei = 0; ei < entries.size(); ++ei) {
            DemandEntry &e = entries[ei];
            if ((e.kind == MILITARY_LOT_TRAINING) == share || !e.gap(today)) continue;
            e.cursor = e.reach_begin;
            e.markets = 0;
            ds.open.push_back((int32_t)ei);
        }
        // Every round, each open entry claims its next market. All claims are
        // known before any is served, so the split cannot depend on order.
        while (!ds.open.empty()) {
            ds.bids.clear();
            ds.purse_share.assign((size_t)capacity, {});
            size_t next_open = 0;
            for (const int32_t ei : ds.open) {
                DemandEntry &e = entries[(size_t)ei];
                if (!e.gap(today) || e.cursor >= e.reach_end || e.markets >= PROCURE_MARKETS) continue;
                ds.open[next_open++] = ei;
                const int32_t row = ds.reach[(size_t)e.cursor++].row;
                if (ds.row_left[market_source(row)] <= 0 || _md_row_price[(size_t)row] <= 0 ||
                    e.efficiency_q16 <= 0) continue;
                Bid bid;
                bid.entry = ei;
                bid.row = row;
                if (e.cls >= 0) {
                    const int32_t index = class_index_of_good(_catalog, e.cls, _md_row_good[(size_t)row]);
                    const auto &yields = _catalog.supply_yield_q16[(size_t)e.cls];
                    if (index >= 0 && (size_t)index < yields.size() && yields[index] > 0) bid.yield = yields[index];
                }
                bid.goods = gross_goods(e.gap(today), bid.yield, e.efficiency_q16);
                ds.row_share[market_source(row)].claim(bid.goods);
                ds.bids.push_back(bid);
            }
            ds.open.resize(next_open);
            for (Bid &bid : ds.bids) {
                const size_t source = market_source(bid.row);
                const int64_t left = ds.row_left[source];
                bid.goods = share ? ds.row_share[source].take(bid.goods, left) : bid.goods;
                ds.purse_share[(size_t)entries[(size_t)bid.entry].country].claim(
                    procurement_wallet(bid.goods, _md_row_price[(size_t)bid.row]));
            }
            // Snapshot: a purse must not shrink while it is being divided.
            ds.purse = ds.cash_left;
            for (size_t c = 0; c < ds.purse.size(); ++c)
                if (ds.quota_left[c] >= 0) ds.purse[c] = std::min(ds.purse[c], ds.quota_left[c]);
            for (const Bid &bid : ds.bids) {
                DemandEntry &e = entries[(size_t)bid.entry];
                const size_t country = (size_t)e.country, source = market_source(bid.row);
                const int64_t price = _md_row_price[(size_t)bid.row];
                int64_t &cash = ds.cash_left[country];
                int64_t &quota = ds.quota_left[country];
                int64_t goods = share ? bid.goods : std::min(bid.goods, ds.row_left[source]);
                const int64_t asked = procurement_wallet(goods, price);
                const int64_t money = share ? ds.purse_share[country].take(asked, ds.purse[country])
                    : quota >= 0 ? std::min(cash, quota) : cash;
                if (money < asked) {
                    (quota >= 0 && quota <= cash ? e.quota_hit : e.funds_hit) = 1;
                    goods = std::min(goods, mul_div(money, MILITARY_GOODS_SCALE, price));
                }
                const int64_t eta = std::min(e.efficiency_q16, MILITARY_Q16);
                const int64_t units = std::min(e.gap(today),
                    class_units_of((goods * eta) >> 16, bid.yield));
                if (units <= 0) continue;
                goods = std::min(goods, gross_goods(units, bid.yield, e.efficiency_q16));
                const int64_t cost = procurement_wallet(goods, price);
                cash -= cost;
                if (quota >= 0) quota -= cost;
                ds.row_left[source] -= goods;
                e.sourced += units;
                ++e.markets;
                ds.takes.push_back({bid.entry, bid.row, goods, cost});
            }
            for (const Bid &bid : ds.bids) ds.row_share[market_source(bid.row)] = {};
        }
    }
    // ---- 4. DELIVER -------------------------------------------------------
    // Takes are grouped by entry, and each entry's takes by market cell, so a
    // demander only walks its own deliveries and the order stays deterministic.
    static thread_local std::vector<int32_t> order;
    order.clear();
    for (size_t ti = 0; ti < ds.takes.size(); ++ti) order.push_back((int32_t)ti);
    std::stable_sort(order.begin(), order.end(), [&](int32_t a, int32_t b) {
        const Take &ta = ds.takes[(size_t)a];
        const Take &tb = ds.takes[(size_t)b];
        if (ta.entry != tb.entry) return ta.entry < tb.entry;
        const int32_t ca = _md_row_cell[(size_t)ta.row];
        const int32_t cb = _md_row_cell[(size_t)tb.row];
        if (ca != cb) return ca < cb;
        return ta.row < tb.row;
    });
    // Food for today and for the reserve may come from the same market: one bill.
    size_t kept = 0;
    for (const int32_t ti : order) {
        Take &take = ds.takes[(size_t)ti];
        Take *last = kept ? &ds.takes[(size_t)order[kept - 1]] : nullptr;
        if (last && last->entry == take.entry && last->row == take.row) {
            last->goods += take.goods;
            last->wallet = procurement_wallet(last->goods, _md_row_price[(size_t)take.row]);
        } else {
            order[kept++] = ti;
        }
    }
    order.resize(kept);
    // Entry -> its slice of `order`.
    static thread_local std::vector<int32_t> entry_first;
    static thread_local std::vector<int32_t> entry_last;
    entry_first.assign(entries.size() + 1, 0);
    for (size_t k = 0; k < order.size(); ++k) {
        ++entry_first[(size_t)ds.takes[(size_t)order[k]].entry + 1];
    }
    for (size_t i = 1; i < entry_first.size(); ++i) entry_first[i] += entry_first[i - 1];
    entry_last = entry_first;
    uint32_t unmet_holders = 0;
    int64_t unmet_units = 0;
    for (size_t hi = 0; hi < ds.holders.size(); ++hi) {
        const Demander &h = ds.holders[hi];
        bool any_take = false;
        int32_t delivered_markets = 0;
        for (int32_t ei = h.entry_begin; ei < h.entry_begin + h.entry_count; ++ei) {
            for (int32_t k = entry_first[(size_t)ei]; k < entry_first[(size_t)ei + 1]; ++k) {
                const Take &take = ds.takes[(size_t)order[(size_t)k]];
                any_take = true;
                const DemandEntry &e = entries[(size_t)ei];
                const int32_t market_cell = _md_row_cell[(size_t)take.row];
                const int32_t good_slot = _md_row_good[(size_t)take.row];
                const int64_t qty = take.goods;
                const int64_t cost = take.wallet;
                const int32_t good_id = e.cls >= 0 ? good_slot : -1 - e.category;
                const int32_t real_good = e.cls >= 0 ? -1 : good_slot;
                const int32_t delivered_quality = e.cls >= 0 ? 0 : equip_good_quality(_catalog, real_good);
                // 任务 8: how much of the channel QUOTA this pass consumed. Only
                // counted when a quota exists - `quota_left` stays -1 for a
                // country with no envelope, which is what makes "no envelope
                // reports nothing" a fact of the code rather than a convention.
                // Read from the same `cost` the intent carries, so the panel's
                // 已用配额 reconciles with the treasury one-for-one.
                if (h.country >= 0 && (size_t)h.country < _policies.size() &&
                    (size_t)h.country < ds.quota_left.size() &&
                    ds.quota_left[(size_t)h.country] >= 0) {
                    _policies[(size_t)h.country].procurement_budget_used += cost;
                }
                MilitaryIntent buy;
                buy.kind = MILITARY_INTENT_PROCURE_GOOD;
                buy.cell = market_cell;
                buy.good = real_good >= 0 ? real_good : (int32_t)good_id;
                buy.country_a = country_handle_for(digest, h.country);
                buy.count = qty;
                buy.amount = cost;
                buy.source_id = static_cast<uint64_t>(e.kind) << 32 |
                                static_cast<uint32_t>(e.slot < 0 ? 0 : e.slot);
                // Goods remain unavailable until the committed purchase receipt.
                ++_report.intents_emitted;
                ++_report.procure_markets_used;
                ++delivered_markets;
                // Nothing is created here: no convoy id is spent, no stock is
                // credited, no ledger term moves. The order below is only a
                // destination description; `settle_purchase` turns the real
                // filled quantity into custody on the receipt day.
                MilitaryPurchaseOrder order;
                order.channel = 0;
                order.destination_cell = h.cell;
                order.dest_kind = e.kind;
                order.dest = h.holder;
                order.dest_handle = e.kind == MILITARY_LOT_ARMY ? army_handle(h.holder)
                                                               : static_cast<uint64_t>(h.holder);
                order.stock_good = (int32_t)good_id;
                order.real_good = real_good;
                order.category = e.cls < 0 ? e.category : -1;
                order.quality = static_cast<int8_t>(delivered_quality);
                // Lock weighted route cost and delivery efficiency (`order.days`
                // carries `eta_q16`, 1..Q16) so D+1 settlement applies the exact
                // transit loss quoted when the purchase order was placed.
                order.route_cost_q16 = std::max(0, e.route_cost_q16);
                order.days = std::clamp<int32_t>(e.efficiency_q16, 1, MILITARY_Q16);
                if (e.kind == MILITARY_LOT_TRAINING && h.holder >= 0
                    && (size_t)h.holder < _training.size()) {
                    // Stable order id, not the compacting vector index.
                    order.dest_handle = _training[(size_t)h.holder].id;
                }
                queue_purchase(buy, order, out);
            }
        }
        int64_t missing = 0;
        int64_t deferred = 0;
        for (int32_t ei = h.entry_begin; ei < h.entry_begin + h.entry_count; ++ei) {
            const DemandEntry &e = entries[(size_t)ei];
            any_take |= e.sourced > 0;
            const int64_t gap = e.want - e.sourced;
            if (gap <= 0) continue;
            missing += gap;
            // 任务 8 / 需求 5.4: only the part the BUDGET refused counts as 待购.
            // A gap with no quota flag means no market in range could serve it,
            // which is a supply problem the panel must not blame on the budget.
            if (e.quota_hit != 0) deferred += e.gap();
        }
        if (missing <= 0) continue;
        if (deferred > 0 && h.country >= 0 && (size_t)h.country < _policies.size()) {
            _policies[(size_t)h.country].procurement_deferred_units += deferred;
        }
        unmet_units += missing;
        if (!any_take) ++unmet_holders;
        // Per-country unmet demand (report / UI / AI demand signal).
        if (h.country >= 0 && h.country < capacity) {
            if (_unmet_procure_units.size() < (size_t)capacity) {
                _unmet_procure_units.resize((size_t)capacity, 0);
            }
            _unmet_procure_units[(size_t)h.country] += missing;
        }
    }
    _report.unmet_procurement_holders += (int32_t)unmet_holders;
    _report.unmet_procurement_units += unmet_units;
    // Publish per-front supply flow and attribute every missing unit once:
    // DISCONNECTED / FUNDS / MARKET, after what was bought but lost on the road.
    if (!_fronts.empty()) {
        std::vector<MilitaryFront::SupplyFlow *> by_army(_armies.active.size(), nullptr);
        for (const auto &group : _corps) {
            if (!group.front || group.recalling || group.closing || group.is_template) continue;
            auto line = std::lower_bound(_fronts.begin(), _fronts.end(), group.front,
                [](const auto &f, uint64_t id) { return f.id < id; });
            if (line == _fronts.end() || line->id != group.front || line->last_contact != digest.day) continue;
            const auto *war = find_war_const(line->war);
            if (!war || !war->active ||
                (war->attacker_handle != group.country && war->defender_handle != group.country)) continue;
            const int side = war->attacker_handle == group.country ? 0 : 1;
            for (const uint64_t handle : group.armies) {
                int32_t army_slot = -1;
                if (resolve_army(handle, army_slot) && (size_t)army_slot < by_army.size()) {
                    by_army[(size_t)army_slot] = line->supply[side].data();
                }
            }
        }
        for (const DemandEntry &e : entries) {
            if (e.kind != MILITARY_LOT_ARMY || e.cls < 0 || e.cls >= STOCK_CLASS_EQUIPMENT) continue;
            const Demander &h = ds.holders[(size_t)e.slot];
            if (h.holder < 0 || (size_t)h.holder >= by_army.size()) continue;
            MilitaryFront::SupplyFlow *flows = by_army[(size_t)h.holder];
            if (!flows) continue;
            MilitaryFront::SupplyFlow &flow = flows[(size_t)e.cls];
            flow.requested += e.want;
            flow.local_orders += e.sourced;
            int64_t rem = std::max<int64_t>(0, e.want - e.sourced);
            flow.remaining += rem;
            if (rem > 0 && e.efficiency_q16 > 0 && e.efficiency_q16 < MILITARY_Q16) {
                const int64_t lost = std::min(rem, mul_div(e.sourced, MILITARY_Q16 - e.efficiency_q16, e.efficiency_q16));
                flow.blocked[MilitaryFront::SupplyFlow::TRANSPORT] += lost;
                rem -= lost;
            }
            if (rem > 0) {
                using Reason = MilitaryFront::SupplyFlow::Reason;
                if (e.anchor_cell < 0 || e.efficiency_q16 <= 0) {
                    flow.blocked[Reason::DISCONNECTED] += rem;
                } else if (e.quota_hit || e.funds_hit || ds.cash_left[(size_t)e.country] <= 0) {
                    flow.blocked[Reason::FUNDS] += rem;
                } else {
                    flow.blocked[Reason::MARKET] += rem;
                }
            }
        }
    }
    // Publish only the residual, funded gap, choosing one cheapest reachable
    // substitute even when every market has zero stock. This is a forecast,
    // never a sale, delivery, treasury debit or military stock credit.
    for (int32_t country = 0; country < capacity; ++country)
        if (ds.quota_left[(size_t)country] >= 0)
            ds.cash_left[(size_t)country] = std::min(ds.cash_left[(size_t)country], ds.quota_left[(size_t)country]);
    for (const DemandEntry &entry : entries) {
        if (!entry.gap() || entry.reach_begin >= entry.reach_end) continue;
        if (entry.kind == MILITARY_LOT_TRAINING && entry.sourced > 0) continue;
        int32_t candidate = entry.reach_begin;
        while (candidate < entry.reach_end &&
            !equipment_candidate_allowed(_catalog, entry,
                _md_row_good[(size_t)ds.reach[(size_t)candidate].row]))
            ++candidate;
        if (candidate >= entry.reach_end) continue;
        const int32_t row = ds.reach[(size_t)candidate].row;
        const int32_t good = _md_row_good[(size_t)row];
        const int64_t price = _md_row_price[(size_t)row];
        if (price <= 0) continue;
        int64_t quantity = entry.gap();
        if (entry.cls >= 0) {
            const int32_t index = class_index_of_good(_catalog, entry.cls, good);
            const auto &yields = _catalog.supply_yield_q16[(size_t)entry.cls];
            const int64_t yield = index >= 0 && (size_t)index < yields.size()
                ? std::max<int32_t>(1, yields[(size_t)index]) : MILITARY_Q16;
            quantity = (quantity * MILITARY_Q16 + yield - 1) / yield;
        }
        if (entry.efficiency_q16 > 0 && entry.efficiency_q16 < MILITARY_Q16) {
            quantity = mul_div_ceil_safe(quantity, MILITARY_Q16, entry.efficiency_q16);
        }
        int64_t &cash = ds.cash_left[(size_t)entry.country];
        quantity = std::min(quantity, mul_div(cash, MILITARY_GOODS_SCALE, price));
        if (quantity <= 0) continue;
        cash -= procurement_wallet(quantity, price);
        MilitaryIntent demand;
        demand.kind = MILITARY_INTENT_PROCUREMENT_DEMAND;
        demand.country_a = country_handle_for(digest, entry.country);
        demand.cell = _md_row_cell[(size_t)row];
        demand.good = good;
        demand.count = quantity;
        // Training is a one-off equipment order, not a consumable reserve.
        demand.amount = entry.kind == MILITARY_LOT_TRAINING ? _catalog.reserve_days[1] : reserve_days(entry.country);
        out.push_back(demand);
    }
}

#include "military_core_purchase_settlement.inc"
