#include "economy_authority_transfer.h"
#include "economy_runtime.h"
#include "runtime_checkpoint_wire.h"
#include <map>
#include <limits>
#include <algorithm>

namespace pk {
namespace {
constexpr uint32_t TRADE_LANES_V1 = 0x314e4c54; // TLN1


template<class... Value>
bool fields(CheckpointWriter &out, const Value &...value) {
    return out.fields(value...);
}

template<class... Value>
bool fields(CheckpointReader &io, Value &...value) {
    return (io.field(value) && ...);
}

template<class IO, class... Column>
bool columns(IO &io, Column &...column) {
    return (io.rows(column, checkpoint_scalar) && ...);
}

constexpr auto trade_signal = [](auto &io, auto &signal) {
    return fields(io, signal.cell, signal.good, signal.country, signal.price,
        signal.quantity, signal.age_days, signal.response_priority);
};

constexpr auto trade_candidate = [](auto &io, auto &candidate) {
    return fields(io, candidate.source, candidate.destination, candidate.good,
        candidate.country, candidate.source_country, candidate.destination_country,
        candidate.source_country_handle, candidate.destination_country_handle,
        candidate.route_cost, candidate.source_price, candidate.destination_price,
        candidate.quantity, candidate.expected_profit, candidate.base_value,
        candidate.retail_value, candidate.import_transfer, candidate.export_transfer,
        candidate.transaction_transfer, candidate.capacity_work, candidate.density_q16,
        candidate.signal_age_days, candidate.response_priority,
        candidate.source_price_stock_generation, candidate.destination_price_stock_generation,
        candidate.planned_day, candidate.topology_generation,
        candidate.country_topology_hash, candidate.flags);
};

constexpr auto pair_fields = [](auto &io, auto &row) {
    return fields(io, row.first, row.second);
};

// Keep the exact open-addressing layout. A cache with no routes used to
// contribute 320 KiB of sentinel values on every save and whole-state hash.
template<class Plan>
bool cached_routes(CheckpointWriter &out, const Plan &plan, uint32_t) {
    const uint32_t size = static_cast<uint32_t>(plan.route_cache_keys.size());
    out.field(size);
    for (uint32_t slot = 0; slot < size; ++slot) {
        const uint64_t key = plan.route_cache_keys[slot];
        if (key == std::numeric_limits<uint64_t>::max() && plan.route_cache_costs[slot] == -1 &&
            plan.route_cache_src_cells[slot] == -1 && plan.route_cache_dst_cells[slot] == -1) continue;
        fields(out, slot, key, plan.route_cache_costs[slot], plan.route_cache_src_cells[slot],
               plan.route_cache_dst_cells[slot]);
    }
    return out.field(size);
}

template<class Plan>
bool cached_routes(CheckpointReader &in, Plan &plan, uint32_t entries) {
    uint32_t size = 0;
    uint32_t capacity = 1;
    while (capacity < entries && capacity < (1u << 31)) capacity <<= 1;
    if (!in.field(size) || (size != 0 && size != capacity)) return false;
    plan.route_cache_keys.assign(size, std::numeric_limits<uint64_t>::max());
    plan.route_cache_costs.assign(size, -1);
    plan.route_cache_src_cells.assign(size, -1);
    plan.route_cache_dst_cells.assign(size, -1);
    uint32_t next = 0, slot = 0;
    while (in.field(slot)) {
        if (slot == size) return true;
        if (slot < next || slot >= size || !fields(in, plan.route_cache_keys[slot],
                plan.route_cache_costs[slot], plan.route_cache_src_cells[slot],
                plan.route_cache_dst_cells[slot])) return false;
        next = slot + 1;
    }
    return false;
}

template<class IO, class Plan>
bool search_columns(IO &io, Plan &plan) {
    return columns(io, plan.distance, plan.distance_stamp, plan.target_signal, plan.target_stamp,
                   plan.distance_route_flags, plan.route_origin_cell, plan.dest_hit_stamp) &&
        io.field(plan.search_stamp) && io.rows(plan.heap, pair_fields);
}

// The stamp counts searches since this process started, and cells it does not
// cover hold leftovers of older searches. Neither is simulation state: archive
// the open search as search 1 over a blank workspace, so a loaded world and
// the world it was saved from produce the same bytes.
template<class Plan>
bool search_workspace(CheckpointWriter &out, const Plan &plan) {
    struct {
        decltype(plan.distance) distance;
        decltype(plan.distance_stamp) distance_stamp;
        decltype(plan.target_signal) target_signal;
        decltype(plan.target_stamp) target_stamp;
        decltype(plan.distance_route_flags) distance_route_flags;
        decltype(plan.route_origin_cell) route_origin_cell;
        decltype(plan.dest_hit_stamp) dest_hit_stamp;
        decltype(plan.heap) heap;
        uint32_t search_stamp = 1;
    } open;
    const size_t cells = plan.distance.size();
    open.distance.assign(cells, 0);
    open.distance_stamp.assign(cells, 0);
    open.target_signal.assign(cells, -1);
    open.target_stamp.assign(cells, 0);
    open.distance_route_flags.assign(cells, 0);
    open.route_origin_cell.assign(cells, -1);
    open.dest_hit_stamp.assign(plan.destinations.size(), 0);
    for (size_t cell = 0; cell < cells; ++cell) {
        if (plan.distance_stamp[cell] == plan.search_stamp) {
            open.distance[cell] = plan.distance[cell];
            open.distance_stamp[cell] = 1;
            open.distance_route_flags[cell] = plan.distance_route_flags[cell];
            open.route_origin_cell[cell] = plan.route_origin_cell[cell];
        }
        if (plan.target_stamp[cell] == plan.search_stamp) {
            open.target_signal[cell] = plan.target_signal[cell];
            open.target_stamp[cell] = 1;
        }
    }
    for (size_t i = 0; i < open.dest_hit_stamp.size(); ++i)
        open.dest_hit_stamp[i] = plan.dest_hit_stamp[i] == plan.search_stamp;
    open.heap = plan.heap;
    return search_columns(out, open);
}

template<class Plan>
bool search_workspace(CheckpointReader &in, Plan &plan) { return search_columns(in, plan); }

template<class IO, class Plan>
bool plan_fields(IO &io, Plan &plan, uint32_t entries) {
    if (!fields(io, plan.phase, plan.scan_cursor, plan.route_cursor,
                plan.country_topology_hash, plan.topology_generation,
                plan.route_cache_country_topology_hash, plan.route_cache_topology_generation,
                plan.route_search_active, plan.route_search_source, plan.route_search_accepted,
                plan.route_search_pending_targets, plan.route_search_expansions,
                plan.completed_scans) ||
        !columns(io, plan.scan_cells, plan.scan_goods, plan.scan_inbound) ||
        !cached_routes(io, plan, entries) ||
        !io.rows(plan.sources, trade_signal) || !io.rows(plan.destinations, trade_signal) ||
        !io.rows(plan.working_candidates, trade_candidate) ||
        !io.rows(plan.ready_candidates, trade_candidate) ||
        !io.rows(plan.deferred_subsidy_candidates, trade_candidate)) return false;
    // Finished searches need only an empty workspace for the next source.
    return !plan.route_search_active || search_workspace(io, plan);
}

struct SignalHistory {
    uint64_t key;
    int64_t seen;
    int64_t dispatched;
    int64_t attempted;
    int32_t rejection;
    uint8_t deadline_reported;
};

constexpr auto signal_history = [](auto &io, auto &row) {
    return fields(io, row.key, row.seen, row.dispatched, row.attempted,
                  row.rejection, row.deadline_reported);
};

} // namespace

std::vector<uint8_t> EconomyAuthorityTransfer::capture_trade_continuation(
        const NativeEconomyRuntime &runtime) {

    CheckpointWriter out;
    fields(out, runtime._trade_topology.topology_hash, runtime._trade_topology.topology_generation);
    plan_fields(out, runtime._trade_plan, runtime._trade_route_cache_entries.get());
    out.field(static_cast<uint32_t>(runtime._trade_active_keys.size()));
    for (const uint64_t key : runtime._trade_active_keys) {
        const auto idle = runtime._trade_active_key_idle_cycles.find(key);
        out.fields(key, idle == runtime._trade_active_key_idle_cycles.end() ? uint8_t{0} : idle->second);
    }
    const auto &keys = runtime._trade_signal_clock_keys;
    out.field(static_cast<uint32_t>(keys.size()));
    for (size_t i = 0; i < keys.size(); ++i) {
        const SignalHistory row{keys[i], runtime._trade_signal_first_seen_day[i],
            runtime._trade_signal_first_dispatch_day[i], runtime._trade_signal_last_attempt_day[i],
            runtime._trade_signal_last_rejection_reason[i], runtime._trade_signal_deadline_reported[i]};
        signal_history(out, row);
    }
    // SCAN/ROUTE run before the next epoch freezes purchases. Archive the last
    // frozen cell requests, not another copy of cash, orders or market stock.
    out.rows(runtime._epoch_colonization_demand_by_cell, pair_fields);
    out.rows(runtime._epoch_era_demand_by_cell, pair_fields);
    out.rows(runtime._epoch_military_demand_by_cell, pair_fields);
    out.field(runtime._epoch_research_good_id);
    out.rows(runtime._epoch_research_demand_by_cell, checkpoint_scalar);
    // Contact outlives the borders that created it, so today's map cannot
    // rebuild it after two countries have drifted apart.
    out.field(runtime._country_trade_contact_stride);
    out.rows(runtime._country_trade_contact, checkpoint_scalar);
    const auto &p = runtime._trade_plan;
    // An untouched legacy save must still hash byte-for-byte before its first tick.
    if (p.lanes_initialized || p.market_search || !p.lanes.empty()) {
        fields(out, TRADE_LANES_V1, p.lanes_initialized, p.market_search,
               static_cast<uint32_t>(p.lanes.size()));
        for (const auto &[key, lane] : p.lanes)
            fields(out, key, lane.from, lane.to, lane.encoded_cost);
    }
    return std::move(out.bytes);
}

bool EconomyAuthorityTransfer::restore_trade_continuation(
        NativeEconomyRuntime &runtime, const std::vector<uint8_t> &wire) {
    using Plan = NativeEconomyRuntime::TradePlanStore;
    CheckpointReader in{wire.data(), wire.size()};
    uint64_t topology_hash = 0, topology_generation = 0;
    Plan plan;
    std::vector<std::pair<uint64_t, uint8_t>> keys;
    std::vector<SignalHistory> history;
    if (!fields(in, topology_hash, topology_generation) ||
        !plan_fields(in, plan, runtime._trade_route_cache_entries.get()) ||
        !in.rows(keys, pair_fields) || !in.rows(history, signal_history))
        return false;
    const auto &market = runtime.market_store();
    const size_t cells = static_cast<size_t>(runtime._cell_count.get());
    const auto valid_pair = [&](int32_t cell, int32_t good) {
        return cell >= 0 && cell < market.market_count.get() &&
            good >= 0 && good < market.good_count.get();
    };
    const auto valid_cell_good = [&](uint64_t key) {
        return (key >> 32) < cells && static_cast<uint32_t>(key) < static_cast<uint32_t>(market.good_count.get());
    };
    const auto add_quantity = [](int64_t &sum, int64_t value) {
        sum += std::min(value, std::numeric_limits<int64_t>::max() - sum);
    };
    const auto read_demand = [&](auto &local, auto &shared) {
        local.clear();
        if (!in.rows(local, pair_fields)) return false;
        std::map<uint64_t, int64_t> totals;
        uint64_t previous = 0;
        for (const auto &[key, quantity] : local) {
            if (!valid_cell_good(key) || quantity <= 0 || (!totals.empty() && key <= previous)) return false;
            previous = key;
            const int32_t m = market.cell_to_market[key >> 32];
            if (!valid_pair(m, static_cast<int32_t>(key))) return false;
            add_quantity(totals[(static_cast<uint64_t>(m) << 32) | static_cast<uint32_t>(key)], quantity);
        }
        shared.assign(totals.begin(), totals.end());
        return true;
    };
    // Stage all columns. Even a malformed last lane must leave the live
    // demand, clock and route state untouched.
    std::vector<int64_t> research, by_market;
    std::vector<std::pair<uint64_t, int64_t>> colonization, shared_colonization,
        era, shared_era, military, shared_military;
    int32_t good = -1;
    if (!read_demand(colonization, shared_colonization) ||
        !read_demand(era, shared_era) || !read_demand(military, shared_military) ||
        !in.field(good) || good < -1 || good >= market.good_count.get() ||
        !in.rows(research, checkpoint_scalar) || (!research.empty() && research.size() != cells)) return false;
    int32_t countries = 0;
    std::vector<uint8_t> contact;
    if (!in.field(countries) || !in.rows(contact, checkpoint_scalar) ||
        countries < 0 || static_cast<size_t>(countries) > cells ||
        contact.size() != static_cast<size_t>(countries) * static_cast<size_t>(countries)) return false;
    if (in.cursor < in.size) {
        uint32_t version = 0, count = 0;
        if (!fields(in, version, plan.lanes_initialized, plan.market_search, count) ||
            version != TRADE_LANES_V1 || count > (in.size - in.cursor) / 20) return false;
        for (uint32_t i = 0; i < count; ++i) {
            uint64_t key = 0;
            NativeEconomyRuntime::TradeLane lane;
            if (!fields(in, key, lane.from, lane.to, lane.encoded_cost) ||
                lane.from < 0 || lane.to < 0 || static_cast<size_t>(lane.from) >= cells ||
                static_cast<size_t>(lane.to) >= cells || key >> 63 ||
                NativeEconomyRuntime::decode_route_cache_cost(lane.encoded_cost) <= 0 ||
                (!plan.lanes.empty() && key <= plan.lanes.rbegin()->first)) return false;
            const int32_t a = market.cell_to_market[lane.from], b = market.cell_to_market[lane.to];
            if (a < 0 || b < 0 || a == b || a >= market.market_count.get() || b >= market.market_count.get() ||
                NativeEconomyRuntime::trade_route_cache_key(a, b, static_cast<int32_t>(key >> 60)) != key)
                return false;
            plan.lanes.emplace_hint(plan.lanes.end(), key, lane);
        }
        if (in.cursor != in.size) return false;
    }
    for (size_t a = 0; a < static_cast<size_t>(countries); ++a) {
        if (contact[a * countries + a] != 1) return false;
        for (size_t b = 0; b < a; ++b)
            if (contact[a * countries + b] > 1 || contact[a * countries + b] != contact[b * countries + a]) return false;
    }
    by_market.assign(market.market_count.get(), 0);
    for (size_t cell = 0; cell < research.size(); ++cell) {
        if (research[cell] == 0) continue;
        const auto m = market.cell_to_market[cell];
        if (research[cell] < 0 || !valid_pair(m, good)) return false;
        add_quantity(by_market[m], research[cell]);
    }
    plan.scan_total = static_cast<int64_t>(plan.scan_cells.size());
    if (plan.phase < Plan::IDLE || plan.phase > Plan::ROUTE ||
        plan.scan_goods.size() != plan.scan_cells.size() ||
        plan.scan_inbound.size() != plan.scan_cells.size() ||
        plan.scan_cursor < 0 || plan.scan_cursor > plan.scan_total ||
        plan.route_cursor < 0 || static_cast<size_t>(plan.route_cursor) > plan.sources.size() ||
        plan.route_cache_keys.size() != plan.route_cache_costs.size() ||
        plan.route_cache_keys.size() != plan.route_cache_src_cells.size() ||
        plan.route_cache_keys.size() != plan.route_cache_dst_cells.size() ||
        (plan.route_cache_keys.size() & (plan.route_cache_keys.size() - 1)) != 0) return false;
    for (size_t i = 0; i < plan.scan_cells.size(); ++i) {
        if (!valid_pair(plan.scan_cells[i], plan.scan_goods[i])) return false;
    }
    for (auto *signals : {&plan.sources, &plan.destinations}) {
        for (auto &signal : *signals) {
            if (signal.cell < 0 || static_cast<size_t>(signal.cell) >= cells ||
                signal.good < 0 || signal.good >= market.good_count.get()) return false;
            signal.market = static_cast<size_t>(signal.cell) < market.cell_to_market.size()
                ? market.cell_to_market[static_cast<size_t>(signal.cell)]
                : signal.cell;
        }
    }
    const auto valid_endpoint = [cells](int32_t cell) {
        return cell == -1 || (cell >= 0 && static_cast<size_t>(cell) < cells);
    };
    for (size_t i = 0; i < plan.route_cache_keys.size(); ++i) {
        if (!valid_endpoint(plan.route_cache_src_cells[i]) ||
            !valid_endpoint(plan.route_cache_dst_cells[i])) return false;
    }
    for (auto *candidates : {&plan.working_candidates, &plan.ready_candidates,
                                   &plan.deferred_subsidy_candidates}) {
        for (auto &candidate : *candidates) {
            if (candidate.source < 0 || !valid_endpoint(candidate.source) ||
                candidate.destination < 0 || !valid_endpoint(candidate.destination) ||
                candidate.good < 0 || candidate.good >= market.good_count.get() ||
                candidate.quantity < 0) return false;
            candidate.source_market = market.cell_to_market[candidate.source];
            candidate.destination_market = market.cell_to_market[candidate.destination];
        }
    }
    if (plan.route_search_active) {
        if (plan.route_search_source != plan.route_cursor || plan.route_cache_keys.empty() ||
            static_cast<size_t>(plan.route_cursor) >= plan.sources.size() ||
            plan.distance_route_flags.size() != cells || plan.route_origin_cell.size() != cells ||
            plan.dest_hit_stamp.size() < plan.destinations.size() ||
            plan.distance.size() != cells || plan.distance_stamp.size() != cells ||
            plan.target_signal.size() != cells || plan.target_stamp.size() != cells) return false;
        for (const auto &entry : plan.heap) {
            if (entry.second < 0 || static_cast<size_t>(entry.second) >= cells) return false;
        }
        for (size_t cell = 0; cell < cells; ++cell) {
            if (!valid_endpoint(plan.route_origin_cell[cell])) return false;
            if (plan.target_stamp[cell] == plan.search_stamp &&
                (plan.target_signal[cell] < 0 ||
                 static_cast<size_t>(plan.target_signal[cell]) >= plan.destinations.size())) return false;
        }
    } else if (plan.phase != Plan::IDLE) {
        plan.distance.assign(cells, 0);
        plan.distance_stamp.assign(cells, 0);
        plan.target_signal.assign(cells, -1);
        plan.target_stamp.assign(cells, 0);
    }
    std::vector<uint8_t> present(market.stock.size(), 0);
    for (const auto &entry : keys) {
        const int32_t m = static_cast<int32_t>(entry.first >> 32);
        const int32_t g = static_cast<int32_t>(entry.first);
        if (!valid_pair(m, g) || present[market.index(m, g)]) return false;
        present[market.index(m, g)] = 1;
    }
    for (size_t i = 0; i < history.size(); ++i) {
        if (!valid_cell_good(history[i].key) || (i && history[i].key <= history[i - 1].key) ||
            history[i].deadline_reported > 1) return false;
    }
    runtime._epoch_colonization_demand_by_cell.swap(colonization);
    runtime._epoch_colonization_demand_by_market.swap(shared_colonization);
    runtime._epoch_era_demand_by_cell.swap(era);
    runtime._epoch_era_demand_by_market.swap(shared_era);
    runtime._epoch_military_demand_by_cell.swap(military);
    runtime._epoch_military_demand_by_market.swap(shared_military);
    runtime._epoch_research_good_id = good;
    runtime._epoch_research_demand_by_cell.swap(research);
    runtime._epoch_research_demand_by_market.swap(by_market);
    runtime._country_trade_contact_stride = countries;
    runtime._country_trade_contact = std::move(contact);
    runtime._trade_plan = std::move(plan);
    // Keep an identical graph on warm restore. Cold restore binds geography
    // afterwards, preserving the search only when the content hash matches.
    if (runtime._trade_topology.topology_hash != topology_hash) runtime._trade_topology.clear();
    runtime._trade_topology.topology_hash = topology_hash;
    runtime._trade_topology.topology_generation = topology_generation;
    runtime._trade_active_keys.clear();
    runtime._trade_active_key_present.swap(present);
    runtime._trade_active_key_idle_cycles.clear();
    for (const auto &[key, idle] : keys) {
        runtime._trade_active_keys.push_back(key);
        if (idle != 0) runtime._trade_active_key_idle_cycles.emplace(key, idle);
    }
    runtime._trade_signal_clock_keys.clear();
    runtime._trade_signal_first_seen_day.clear();
    runtime._trade_signal_first_dispatch_day.clear();
    runtime._trade_signal_last_attempt_day.clear();
    runtime._trade_signal_last_rejection_reason.clear();
    runtime._trade_signal_deadline_reported.clear();
    for (const auto &row : history) {
        runtime._trade_signal_clock_keys.push_back(row.key);
        runtime._trade_signal_first_seen_day.push_back(row.seen);
        runtime._trade_signal_first_dispatch_day.push_back(row.dispatched);
        runtime._trade_signal_last_attempt_day.push_back(row.attempted);
        runtime._trade_signal_last_rejection_reason.push_back(row.rejection);
        runtime._trade_signal_deadline_reported.push_back(row.deadline_reported);
    }
    return true;
}
} // namespace pk
