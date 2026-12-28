#include "economy_trade_profile.h"
#include "economy_runtime_trade_includes.inc"
#include "parallel_dispatcher.h"

namespace pk {

namespace {
using Clock = std::chrono::steady_clock;
double elapsed_ms(const Clock::time_point &start) {
    return std::chrono::duration<double, std::milli>(Clock::now() - start).count();
}
} // namespace

#include "economy_runtime_trade_lane_quote.inc"
#include "economy_runtime_trade_lanes.inc"

bool NativeEconomyRuntime::route_trade_source(
        int32_t source_index, int32_t expansion_budget,
        const TradeDemandIndex &by_good,
        int32_t &expansions_done, bool &source_done, std::string &error) {
    expansions_done = 0;
    source_done = false;
    if (source_index < 0 || source_index >= static_cast<int32_t>(_trade_plan.sources.size())) {
        error = "trade_source_cursor_invalid";
        return false;
    }
    if (_trade_plan.route_search_active &&
        _trade_plan.route_search_source != source_index) {
        error = "trade_route_search_source_mismatch";
        return false;
    }
    const TradeSignal &source = _trade_plan.sources[source_index];
    const int32_t source_market = source.market >= 0
        ? source.market
        : (source.cell >= 0 && static_cast<size_t>(source.cell) < market_store().cell_to_market.size()
            ? market_store().cell_to_market[static_cast<size_t>(source.cell)]
            : source.cell);
    auto greater_node = [](const auto &a, const auto &b) {
        return a.first != b.first ? a.first > b.first : a.second > b.second;
    };


    if (!_trade_plan.route_search_active) {
        const auto prepare_started = Clock::now();
        ++_trade_plan_route_sources_prepared_slice;
        _trade_plan.route_search_active = true;
        _trade_plan.route_search_source = source_index;
        _trade_plan.route_search_accepted = 0;
        _trade_plan.route_search_pending_targets = 0;
        _trade_plan.route_search_expansions = 0;
        const uint8_t cap = water_capability_for_country(source.country, true);
        const int32_t layer = water_layer_index(cap);
        const int32_t source_component = trade_component_for(source.cell, cap);
        if (_trade_plan.route_cache_keys.empty() || source_component < 0) {
            _trade_plan.route_search_active = false;
            _trade_plan.route_search_source = -1;
            source_done = true;
            _trade_plan_route_prepare_ms += elapsed_ms(prepare_started);
            return true;
        }
        if (++_trade_plan.search_stamp == 0) {
            std::fill(_trade_plan.distance_stamp.begin(), _trade_plan.distance_stamp.end(), 0);
            std::fill(_trade_plan.target_stamp.begin(), _trade_plan.target_stamp.end(), 0);
            std::fill(_trade_plan.dest_hit_stamp.begin(), _trade_plan.dest_hit_stamp.end(), 0);
            _trade_plan.search_stamp = 1;
        }
        if (_trade_plan.dest_hit_stamp.size() < _trade_plan.destinations.size()) {
            _trade_plan.dest_hit_stamp.assign(_trade_plan.destinations.size(), 0);
        }
        const uint32_t stamp = _trade_plan.search_stamp;
        // Build source portal set: anchor, navigable shores and national land borders.
        std::vector<int32_t> source_portals;
        collect_market_water_portals(source_market, cap, source_portals);
        source_portals.push_back(source.cell);
        std::sort(source_portals.begin(), source_portals.end());
        source_portals.erase(
            std::unique(source_portals.begin(), source_portals.end()),
            source_portals.end());
        std::vector<int32_t> source_components;
        source_components.reserve(source_portals.size());
        for (int32_t sp : source_portals) {
            const int32_t comp = trade_component_for(sp, cap);
            if (comp >= 0) source_components.push_back(comp);
        }
        std::sort(source_components.begin(), source_components.end());
        source_components.erase(
            std::unique(source_components.begin(), source_components.end()),
            source_components.end());

        std::vector<int32_t> dest_portals;
        auto &disconnected = _trade_plan.disconnected;
        if (_trade_plan.disconnected_owners != _epoch_country_topology_hash ||
            _trade_plan.disconnected_generation != _trade_topology.topology_generation) {
            disconnected.clear();
            _trade_plan.disconnected_owners = _epoch_country_topology_hash;
            _trade_plan.disconnected_generation = _trade_topology.topology_generation;
        }
        // One search covers the union of all goods offered by this market.
        // Mark positions in the original queue. Visiting them in order preserves
        // urgency, rotation, portal tie breaks and the shortlist limit.
        const size_t n = _trade_plan.destinations.size();
        std::vector<uint64_t> matches((n + 63) / 64, by_good.empty() ? UINT64_MAX : 0);
        if (!by_good.empty()) {
            for (size_t i = source_index; i < _trade_plan.sources.size(); ++i) {
                const auto &item = _trade_plan.sources[i];
                if (item.market != source_market) break;
                for (int32_t pos : by_good[item.good])
                    matches[pos / 64] |= uint64_t{1} << (pos % 64);
                if (!_trade_plan.market_search) break;
            }
        }
        std::vector<uint8_t> scheduled(market_store().market_count.get(), 0);
        // Alternate cost-first passes with an urgent/rotating shortlist. The
        // latter can reach a distant shortage even when nearer targets fill up.
        const bool shortlist = _trade_plan.market_search && (_trade_plan.completed_scans & 1);
        int32_t remaining = _trade_target_count.get();
        for (size_t pos = 0; pos < n; ++pos) {
            if (!matches[pos / 64]) {
                pos |= 63;
                continue;
            }
            if (!(matches[pos / 64] & (uint64_t{1} << (pos % 64)))) continue;
            if (trade_profile.enabled) ++trade_profile.visited;
            const TradeSignal &destination = _trade_plan.destinations[pos];
            const int32_t dest_market = destination.market >= 0
                ? destination.market
                : (destination.cell >= 0 &&
                   static_cast<size_t>(destination.cell) < market_store().cell_to_market.size()
                    ? market_store().cell_to_market[static_cast<size_t>(destination.cell)]
                    : destination.cell);
            if (dest_market < 0 || dest_market >= market_store().market_count.get() ||
                dest_market == source_market || destination.cell == source.cell) continue;
            if (!national_market() && !trade_vision_allows_pair(source.cell, destination.cell)) {
                ++_trade_rejected_vision;
                record_trade_signal_attempt(
                    destination.cell, destination.good, TRADE_SIGNAL_DIAG_ROUTE);
                continue;
            }
            const uint64_t key = trade_route_cache_key(
                source_market, dest_market, layer);
            if (scheduled[dest_market]) continue;
            scheduled[dest_market] = 1;
            if (_trade_plan.lanes.count(key)) {
                ++_trade_route_cache_hits;
                continue;
            }
            const auto miss = disconnected.find(key);
            if (miss != disconnected.end() && miss->second.source == source.cell &&
                miss->second.destination == destination.cell && miss->second.cap == cap) {
                if (trade_profile.enabled) ++trade_profile.disconnected_hits;
                continue;
            }
            collect_market_water_portals(dest_market, cap, dest_portals);
            dest_portals.push_back(destination.cell);
            std::sort(dest_portals.begin(), dest_portals.end());
            dest_portals.erase(
                std::unique(dest_portals.begin(), dest_portals.end()),
                dest_portals.end());
            bool any_reachable = false;
            const int32_t dest_signal_idx =
                static_cast<int32_t>(pos);
            for (int32_t dp : dest_portals) {
                const int32_t dcomp = trade_component_for(dp, cap);
                if (dcomp < 0) continue;
                if (std::binary_search(source_components.begin(),
                                       source_components.end(), dcomp)) {
                    _trade_plan.target_stamp[static_cast<size_t>(dp)] = stamp;
                    _trade_plan.target_signal[static_cast<size_t>(dp)] = dest_signal_idx;
                    any_reachable = true;
                }
            }
            if (!any_reachable) {
                // Never cache budget exhaustion, visibility or quote failures.
                if (disconnected.size() < _trade_plan.route_cache_keys.size())
                    disconnected[key] = {source.cell, destination.cell, cap};
                continue;
            }
            ++_trade_route_cache_misses;
            ++_trade_plan.route_search_pending_targets;
            if (shortlist && --remaining == 0) break;
        }
        if (_trade_plan.route_search_accepted >= _trade_target_count.get() ||
            _trade_plan.route_search_pending_targets == 0) {
            _trade_plan.route_search_active = false;
            _trade_plan.route_search_source = -1;
            source_done = true;
            _trade_plan_route_prepare_ms += elapsed_ms(prepare_started);
            return true;
        }
        _trade_plan.heap.clear();
        if (_trade_plan.distance_route_flags.size() != _trade_plan.distance.size())
            _trade_plan.distance_route_flags.assign(_trade_plan.distance.size(), 0);
        if (_trade_plan.route_origin_cell.size() != _trade_plan.distance.size())
            _trade_plan.route_origin_cell.assign(_trade_plan.distance.size(), -1);
        for (int32_t sp : source_portals) {
            _trade_plan.distance[static_cast<size_t>(sp)] = 0;
            _trade_plan.distance_stamp[static_cast<size_t>(sp)] = stamp;
            _trade_plan.distance_route_flags[static_cast<size_t>(sp)] = 0;
            _trade_plan.route_origin_cell[static_cast<size_t>(sp)] = sp;
            _trade_plan.heap.push_back({0, sp});
            std::push_heap(_trade_plan.heap.begin(), _trade_plan.heap.end(), greater_node);
        }
        _trade_plan_route_prepare_ms += elapsed_ms(prepare_started);
    }

    const uint32_t stamp = _trade_plan.search_stamp;
    const size_t mask = _trade_plan.route_cache_keys.size() - 1;
    const uint8_t cap = water_capability_for_country(source.country, true);
    const int32_t layer = water_layer_index(cap);
    const int32_t bounded_expansion_budget = std::max(0, expansion_budget);
    const auto expand_started = Clock::now();
    while (!_trade_plan.heap.empty() &&
           expansions_done < bounded_expansion_budget &&
           _trade_plan.route_search_expansions < _trade_max_route_expansions.get() &&
           _trade_plan.route_search_accepted < _trade_target_count.get() &&
           _trade_plan.route_search_pending_targets > 0) {
        std::pop_heap(_trade_plan.heap.begin(), _trade_plan.heap.end(), greater_node);
        const auto current = _trade_plan.heap.back();
        _trade_plan.heap.pop_back();
        const int32_t cell = current.second;
        if (_trade_plan.distance_stamp[cell] != stamp ||
            _trade_plan.distance[cell] != current.first) continue;
        ++expansions_done;
        ++_trade_plan.route_search_expansions;
        if (_trade_plan.target_stamp[cell] == stamp) {
            _trade_plan.target_stamp[cell] = 0;
            const int32_t destination_index = _trade_plan.target_signal[cell];
            const bool already_hit = destination_index >= 0 &&
                static_cast<size_t>(destination_index) < _trade_plan.dest_hit_stamp.size() &&
                _trade_plan.dest_hit_stamp[static_cast<size_t>(destination_index)] == stamp;
            if (!already_hit && destination_index >= 0 &&
                destination_index < static_cast<int32_t>(_trade_plan.destinations.size())) {
                _trade_plan.dest_hit_stamp[static_cast<size_t>(destination_index)] = stamp;
                --_trade_plan.route_search_pending_targets;
                const TradeSignal &dest_sig = _trade_plan.destinations[destination_index];
                const int32_t dest_market = dest_sig.market >= 0
                    ? dest_sig.market
                    : (cell >= 0 && static_cast<size_t>(cell) < market_store().cell_to_market.size()
                        ? market_store().cell_to_market[static_cast<size_t>(cell)] : cell);
                const int32_t route_cost = current.first > std::numeric_limits<int32_t>::max()
                    ? -1 : static_cast<int32_t>(current.first);
                const int32_t origin_cell =
                    static_cast<size_t>(cell) < _trade_plan.route_origin_cell.size() &&
                    _trade_plan.route_origin_cell[static_cast<size_t>(cell)] >= 0
                        ? _trade_plan.route_origin_cell[static_cast<size_t>(cell)]
                        : source.cell;
                if (route_cost > 0) {
                    const uint64_t key = trade_route_cache_key(source_market, dest_market, layer);
                    size_t slot = static_cast<size_t>(
                        (key ^ (key >> 33) ^ (key >> 17)) & mask);
                    size_t insert_slot = slot;
                    for (size_t probe = 0; probe < 8; ++probe, slot = (slot + 1) & mask) {
                        insert_slot = slot;
                        if (_trade_plan.route_cache_keys[slot] ==
                                std::numeric_limits<uint64_t>::max() ||
                            _trade_plan.route_cache_keys[slot] == key) break;
                    }
                    const uint8_t route_flags =
                        static_cast<size_t>(cell) < _trade_plan.distance_route_flags.size()
                        ? _trade_plan.distance_route_flags[static_cast<size_t>(cell)] : 0;
                    _trade_plan.route_cache_keys[insert_slot] = key;
                    _trade_plan.route_cache_costs[insert_slot] =
                        encode_route_cache_entry(route_cost, route_flags);
                    if (insert_slot < _trade_plan.route_cache_src_cells.size())
                        _trade_plan.route_cache_src_cells[insert_slot] = origin_cell;
                    if (insert_slot < _trade_plan.route_cache_dst_cells.size())
                        _trade_plan.route_cache_dst_cells[insert_slot] = cell;
                    _trade_plan.lanes[key] = {origin_cell, cell, _trade_plan.route_cache_costs[insert_slot]};
                    ++_trade_plan.route_search_accepted;
                }
            }
        }
        if (_trade_plan.distance_route_flags.size() != _trade_plan.distance.size())
            _trade_plan.distance_route_flags.assign(_trade_plan.distance.size(), 0);
        if (_trade_plan.route_origin_cell.size() != _trade_plan.distance.size())
            _trade_plan.route_origin_cell.assign(_trade_plan.distance.size(), -1);
        const uint8_t cell_route_flags =
            _trade_plan.distance_route_flags[static_cast<size_t>(cell)];
        const int32_t cell_origin =
            _trade_plan.route_origin_cell[static_cast<size_t>(cell)];
        const bool cell_has_river = static_cast<size_t>(cell) < _trade_topology.has_river.size() &&
            _trade_topology.has_river[static_cast<size_t>(cell)] != 0;
        collect_transport_successors(cell, cap, false);
        for (size_t i = 0; i < _transport_succ_cells.size(); ++i) {
            const int32_t neighbor = _transport_succ_cells[i];
            const int64_t next = current.first + std::max(1, _transport_succ_costs[i]);
            if (_trade_plan.distance_stamp[neighbor] == stamp &&
                _trade_plan.distance[neighbor] <= next) continue;
            uint8_t next_flags = cell_route_flags;
            if (static_cast<size_t>(neighbor) < _trade_topology.water_class.size()) {
                const uint8_t wc = _trade_topology.water_class[static_cast<size_t>(neighbor)];
                if (wc != WATER_CLASS_NONE) {
                    next_flags |= TRADE_LINE_WATER_ROUTE;
                    if (wc >= WATER_CLASS_SHALLOW)
                        next_flags |= TRADE_LINE_MARITIME_ROUTE;
                }
            }
            if ((cap & WATER_CAP_RIVER) != 0 && cell_has_river &&
                static_cast<size_t>(neighbor) < _trade_topology.has_river.size() &&
                _trade_topology.has_river[static_cast<size_t>(neighbor)] != 0) {
                next_flags |= TRADE_LINE_WATER_ROUTE;
            }
            _trade_plan.distance_stamp[neighbor] = stamp;
            _trade_plan.distance[neighbor] = next;
            _trade_plan.distance_route_flags[static_cast<size_t>(neighbor)] = next_flags;
            _trade_plan.route_origin_cell[static_cast<size_t>(neighbor)] = cell_origin;
            _trade_plan.heap.push_back({next, neighbor});
            std::push_heap(_trade_plan.heap.begin(), _trade_plan.heap.end(), greater_node);
        }
    }
    _trade_plan_route_expand_ms += elapsed_ms(expand_started);
    _trade_plan_route_expansions_slice += expansions_done;
    _trade_route_expansions += expansions_done;
    const auto finalize_started = Clock::now();
    const bool search_complete = _trade_plan.heap.empty() ||
        _trade_plan.route_search_expansions >= _trade_max_route_expansions.get() ||
        _trade_plan.route_search_accepted >= _trade_target_count.get() ||
        _trade_plan.route_search_pending_targets <= 0;
    if (!search_complete) {
        _trade_plan_route_finalize_ms += elapsed_ms(finalize_started);
        return true;
    }
    if (_trade_plan.route_search_accepted == 0 &&
        _trade_plan.route_search_expansions >= _trade_max_route_expansions.get()) {
        ++_trade_rejected_route;
    }
    _trade_plan.route_search_active = false;
    _trade_plan.route_search_source = -1;
    source_done = true;
    _trade_plan_route_finalize_ms += elapsed_ms(finalize_started);
    return true;
}

bool NativeEconomyRuntime::run_trade_planner_slice(
        int64_t &work_done, std::string &error) {
    const auto started = Clock::now();
    if (_trade_plan.phase == TradePlanStore::SCAN) {
        const auto scan_started = Clock::now();
        const int64_t scan_cursor_start = _trade_plan.scan_cursor;
        const int64_t end = std::min(_trade_plan.scan_total,
            _trade_plan.scan_cursor + _trade_signal_pairs_per_slice.get());
        for (; _trade_plan.scan_cursor < end; ++_trade_plan.scan_cursor) {
            const int32_t market = _trade_plan.scan_cells[_trade_plan.scan_cursor];
            const int32_t good = _trade_plan.scan_goods[_trade_plan.scan_cursor];
            ++work_done;
            int32_t anchor = -1;
            if (!trade_market_good_eligible(market, good, anchor)) {
                if (anchor >= 0) clear_trade_signal_clock(anchor, good, true);
                continue;
            }
            const int32_t country = _epoch_cell_country[anchor];
            const int64_t index = market_store().index(market, good);
            int64_t sat = 0;
            const int64_t target = trade_local_stock_target(market, good, sat);
            const int64_t arbitrage_cap = trade_arbitrage_stock_cap(market, good, sat);
            const int64_t export_floor = trade_export_floor(market, good, sat);
            const int64_t stock = market_store().stock[index];
            const int64_t inbound = _trade_plan.scan_inbound[_trade_plan.scan_cursor];
            const int64_t stock_plus_inbound = saturating_add(stock, inbound, sat);
            if (stock > export_floor && static_cast<int32_t>(_trade_plan.sources.size()) <
                    _trade_max_signals.get()) {
                const int64_t cap = mul_div_sat(
                    stock, _trade_max_stock_share_q16.get(), Q16_ONE, sat);
                const int64_t quantity = std::min(stock - export_floor, cap);
                if (quantity > 0) _trade_plan.sources.push_back(
                    {anchor, good, country, market_store().price[index], quantity, 0, 0, market});
            }
            if (target > stock_plus_inbound &&
                static_cast<int32_t>(_trade_plan.destinations.size()) <
                    _trade_max_signals.get()) {
                const int32_t signal_clock = ensure_trade_signal_clock_index(anchor, good);
                if (signal_clock >= 0 && signal_clock < static_cast<int32_t>(
                        _trade_signal_first_seen_day.size()) &&
                    _trade_signal_first_seen_day[signal_clock] < 0) {
                    _trade_signal_first_seen_day[signal_clock] = _sample_day;
                    ++_trade_deficit_episodes_started;
                    _trade_signal_first_dispatch_day[signal_clock] = -1;
                    _trade_signal_last_attempt_day[signal_clock] = -1;
                    _trade_signal_last_rejection_reason[signal_clock] =
                        TRADE_SIGNAL_DIAG_NONE;
                    _trade_signal_deadline_reported[signal_clock] = 0;
                }
                const int64_t first_seen = signal_clock >= 0 && signal_clock < static_cast<int32_t>(
                        _trade_signal_first_seen_day.size())
                    ? _trade_signal_first_seen_day[signal_clock] : -1;
                const int32_t age = first_seen >= 0 ? static_cast<int32_t>(
                    std::clamp<int64_t>(_sample_day - first_seen, 0,
                                        std::numeric_limits<int32_t>::max())) : 0;
                _trade_signal_max_age_days = std::max<int64_t>(
                    _trade_signal_max_age_days, age);
                int32_t response_priority = 0;
                if (signal_clock >= 0 && signal_clock < static_cast<int32_t>(
                        _trade_signal_last_attempt_day.size()) &&
                    _trade_signal_last_attempt_day[signal_clock] >= 0) {
                    response_priority = 1;
                }
                if (signal_clock >= 0 && signal_clock < static_cast<int32_t>(
                        _trade_signal_first_dispatch_day.size()) &&
                    _trade_signal_first_dispatch_day[signal_clock] >= 0) {
                    response_priority = 2;
                }
                const int64_t effective_target = std::max(target, arbitrage_cap);
                _trade_plan.destinations.push_back(
                    {anchor, good, country, market_store().price[index],
                     effective_target - stock_plus_inbound, age,
                     response_priority, market});
            } else {
                clear_trade_signal_clock(anchor, good, true);
                if (arbitrage_cap > stock_plus_inbound &&
                    static_cast<int32_t>(_trade_plan.destinations.size()) <
                        _trade_max_signals.get()) {
                    _trade_plan.destinations.push_back(
                        {anchor, good, country, market_store().price[index],
                         arbitrage_cap - stock_plus_inbound, 0, 0, market});
                }
            }
        }
        _trade_plan_scan_body_ms += elapsed_ms(scan_started);
        _trade_plan_scan_pairs_slice += _trade_plan.scan_cursor - scan_cursor_start;
        if (_trade_plan.scan_cursor >= _trade_plan.scan_total) {
            const auto finalize_started = Clock::now();
            std::stable_sort(_trade_plan.sources.begin(), _trade_plan.sources.end(),
                [](const TradeSignal &a, const TradeSignal &b) {
                    if (a.good != b.good) return a.good < b.good;
                    if (a.country != b.country) return a.country < b.country;
                    if (a.price != b.price) return a.price < b.price;
                    if (a.quantity != b.quantity) return a.quantity > b.quantity;
                    return a.cell < b.cell;
                });
            std::stable_sort(_trade_plan.destinations.begin(), _trade_plan.destinations.end(),
                [this](const TradeSignal &a, const TradeSignal &b) {
                    if (a.good != b.good) return a.good < b.good;
                    if (a.country != b.country) return a.country < b.country;
                    // Prioritize genuinely starved destinations (active shortage
                    // or zero stock) ahead of long-aged routine restock signals.
                    const auto urgency = [this](const TradeSignal &s) -> int32_t {
                        if (s.market < 0 || s.market >= market_store().market_count.get() ||
                            s.good < 0 || s.good >= market_store().good_count.get())
                            return 0;
                        const int64_t idx = market_store().index(s.market, s.good);
                        if (market_store().last_shortage_q16[idx] > 0) return 2;
                        if (market_store().stock[idx] <= 0) return 1;
                        return 0;
                    };
                    const int32_t ua = urgency(a);
                    const int32_t ub = urgency(b);
                    if (ua != ub) return ua > ub;
                    if (a.response_priority != b.response_priority)
                        return a.response_priority < b.response_priority;
                    if (a.age_days != b.age_days) return a.age_days > b.age_days;
                    if (a.price != b.price) return a.price > b.price;
                    if (a.quantity != b.quantity) return a.quantity > b.quantity;
                    return a.cell < b.cell;
                });
            for (const TradeSignal &destination : _trade_plan.destinations) {
                const auto source = std::lower_bound(
                    _trade_plan.sources.begin(), _trade_plan.sources.end(), destination,
                    [](const TradeSignal &candidate, const TradeSignal &wanted) {
                        return candidate.good < wanted.good;
                    });
                if (source == _trade_plan.sources.end() ||
                    source->good != destination.good) {
                    record_trade_signal_attempt(destination.cell, destination.good,
                                                TRADE_SIGNAL_DIAG_STOCK);
                }
            }
            prepare_trade_discovery();
            _trade_plan.phase = TradePlanStore::ROUTE;
            _trade_plan.route_cursor = 0;
            _trade_plan.route_search_active = false;
            _trade_plan.route_search_source = -1;
            _trade_plan.route_search_accepted = 0;
            _trade_plan.route_search_pending_targets = 0;
            _trade_plan.route_search_expansions = 0;
            _trade_plan_scan_finalize_ms += elapsed_ms(finalize_started);
        }
    } else if (_trade_plan.phase == TradePlanStore::ROUTE) {
        // Rebuilt from the sealed discovery queue, including after cold load.
        // Bootstrap intentionally considers destinations without a matching good.
        TradeDemandIndex by_good;
        if (!_trade_plan.market_search || _trade_plan.completed_scans != 0) {
            by_good.resize(market_store().good_count.get());
            for (size_t i = 0; i < _trade_plan.destinations.size(); ++i)
                by_good[_trade_plan.destinations[i].good].push_back(static_cast<int32_t>(i));
        }
        int32_t completed_sources = 0;
        int32_t expansion_budget = TRADE_ROUTE_EXPANSIONS_PER_SLICE;
        while (_trade_plan.route_cursor <
                   static_cast<int32_t>(_trade_plan.sources.size()) &&
               completed_sources < _trade_route_searches_per_slice.get()) {
            int32_t expansions_done = 0;
            bool source_done = false;
            if (!route_trade_source(
                    _trade_plan.route_cursor, expansion_budget, by_good,
                    expansions_done, source_done, error)) return false;
            work_done += expansions_done;
            expansion_budget -= expansions_done;
            if (!source_done) break;
            if (expansions_done == 0) ++work_done;
            const int32_t market = _trade_plan.sources[_trade_plan.route_cursor].market;
            do { ++_trade_plan.route_cursor; }
            while (_trade_plan.market_search &&
                   _trade_plan.route_cursor < static_cast<int32_t>(_trade_plan.sources.size()) &&
                   _trade_plan.sources[_trade_plan.route_cursor].market == market);
            ++completed_sources;
            if (expansion_budget <= 0) break;
        }
        if (_trade_plan.route_cursor >= static_cast<int32_t>(_trade_plan.sources.size())) {
            const auto finalize_started = Clock::now();
            _trade_plan.phase = TradePlanStore::IDLE;
            _trade_plan.route_search_active = false;
            _trade_plan.route_search_source = -1;
            ++_trade_plan.completed_scans;
            _trade_plan_route_finalize_ms += elapsed_ms(finalize_started);
        }
    }
    const double duration = elapsed_ms(started);
    _trade_plan_ms += duration;
    if (trade_profile.enabled) {
        EconomyCostProbe::record("trade.discovery", _sample_day, duration, trade_profile.visited);
        EconomyCostProbe::record("trade.disconnected_hits", _sample_day, 0, trade_profile.disconnected_hits);
        trade_profile.disconnected_hits = 0;
        trade_profile.visited = 0;
    }
    return true;
}

} // namespace pk
