// Discovery snapshots group supply by market. Daily quotes never depend on the
// discovery cursor or on the eight-probe path cache retaining a slot.
void NativeEconomyRuntime::prepare_trade_discovery() {
    auto &p = _trade_plan;
    p.market_search = true;
    std::stable_sort(p.sources.begin(), p.sources.end(), [](const auto &a, const auto &b) {
        return a.market < b.market;
    });
    // Only discovery uses this ordering. Preserve a deterministic turn for
    // ordinary candidates in addition to the oldest unsatisfied requests.
    if ((p.completed_scans & 1) && !p.destinations.empty()) {
        std::rotate(p.destinations.begin(), p.destinations.begin() +
            (p.completed_scans / 2) % p.destinations.size(), p.destinations.end());
        if (p.completed_scans % 4 == 1) {
            std::stable_sort(p.destinations.begin(), p.destinations.end(), [](const auto &a, const auto &b) {
                if (a.response_priority != b.response_priority) return a.response_priority < b.response_priority;
                return a.age_days > b.age_days;
            });
        }
    }
    // Alternate the first market, preserving whole groups across checkpoints.
    const int32_t n = market_store().market_count.get();
    if (n > 0 && !p.sources.empty()) {
        auto pivot = std::lower_bound(p.sources.begin(), p.sources.end(), p.completed_scans % n,
            [](const auto &a, int64_t market) { return a.market < market; });
        std::rotate(p.sources.begin(), pivot, p.sources.end());
    }
}

void NativeEconomyRuntime::match_trade_lanes() {
    auto &p = _trade_plan;
    p.checked_today = p.quoted_today = p.merged_today = 0;
    const auto &markets = market_store();
    const int32_t goods = markets.good_count.get();
    const int32_t count = markets.market_count.get();
    if (!_trade_topology.ready || goods <= 0 || count <= 0 ||
        _epoch_cell_country.size() != static_cast<size_t>(_cell_count.get())) return;
    const auto valid = [&](uint64_t key, int32_t from, int32_t to) {
        return from >= 0 && to >= 0 && from < _cell_count.get() && to < _cell_count.get() &&
            markets.cell_to_market[from] != markets.cell_to_market[to] &&
            trade_route_cache_key(markets.cell_to_market[from], markets.cell_to_market[to],
                                  static_cast<int32_t>(key >> 60)) == key;
    };
    // Import only market-to-market entries with verified physical portals.
    // Point path queries also share the old hash table and may lack endpoints.
    if (!p.lanes_initialized) {
        if (p.route_cache_country_topology_hash == _trade_topology.topology_hash &&
            p.route_cache_topology_generation == _trade_topology.topology_generation) {
            for (size_t i = 0; i < p.route_cache_keys.size(); ++i) {
                const auto key = p.route_cache_keys[i];
                const int32_t cost = p.route_cache_costs[i];
                const int32_t from = p.route_cache_src_cells[i], to = p.route_cache_dst_cells[i];
                if (decode_route_cache_cost(cost) > 0 && valid(key, from, to))
                    p.lanes.emplace(key, TradeLane{from, to, cost});
            }
        }
        p.lanes_initialized = true;
    }
    if (p.lanes.empty()) return;
    struct Item { TradeSignal offer, request; };
    struct Summary {
        std::vector<uint64_t> sell, buy, spread_buy;
        std::vector<int32_t> index;
    };
    std::vector<Summary> summary(count);
    std::vector<Item> items;
    items.reserve(_trade_active_keys.size());
    const size_t words = (static_cast<size_t>(goods) + 63) / 64;
    for (const uint64_t key : _trade_active_keys) {
        const int32_t m = static_cast<int32_t>(key >> 32), g = static_cast<int32_t>(key);
        int32_t anchor = -1;
        if (m < 0 || m >= count || g < 0 || g >= goods ||
            !trade_market_good_eligible(m, g, anchor)) continue;
        const auto index = markets.index(m, g);
        const int64_t stock = markets.stock[index];
        int64_t sat = 0;
        const int64_t sell = std::min(stock - trade_export_floor(m, g, sat),
            mul_div_sat(stock, _trade_max_stock_share_q16.get(), Q16_ONE, sat));
        // Settlement clips against any outstanding inbound cargo again.
        const int64_t buy = std::max(trade_local_stock_target(m, g, sat),
            trade_arbitrage_stock_cap(m, g, sat)) - stock;
        // Relative-spread arbitrage: a destination priced below 1.25x catalog
        // default can still profitably import from a much cheaper source if it
        // has active local demand and stays under a bounded 30-day stock cap.
        int64_t spread_buy = 0;
        if (buy <= 0) {
            const int64_t spread_cap = trade_relative_spread_stock_cap(m, g, 1, 2, sat);
            spread_buy = std::max<int64_t>(0, spread_cap - stock);
        }
        if (sell <= 0 && buy <= 0 && spread_buy <= 0) continue;
        auto &s = summary[m];
        if (s.index.empty()) {
            s.sell.resize(words); s.buy.resize(words); s.spread_buy.resize(words); s.index.assign(goods, -1);
        }
        const uint64_t bit = uint64_t{1} << (g % 64);
        s.index[g] = static_cast<int32_t>(items.size());
        items.emplace_back();
        auto &item = items.back();
        const int32_t country = _epoch_cell_country[anchor];
        if (sell > 0) {
            s.sell[g / 64] |= bit;
            item.offer = {anchor, g, country, markets.price[index], sell, 0, 0, m};
        }
        if (buy > 0 || spread_buy > 0) {
            if (buy > 0) s.buy[g / 64] |= bit;
            else s.spread_buy[g / 64] |= bit;
            const int32_t clock = trade_signal_clock_index(anchor, g);
            const int64_t first = clock < 0 ? -1 : _trade_signal_first_seen_day[clock];
            const int32_t age = first < 0 ? 0 : static_cast<int32_t>(std::clamp<int64_t>(
                _sample_day - first, 0, std::numeric_limits<int32_t>::max()));
            const int32_t priority = clock < 0 ? 0 : _trade_signal_first_dispatch_day[clock] >= 0
                ? 2 : _trade_signal_last_attempt_day[clock] >= 0 ? 1 : 0;
            item.request = {anchor, g, country, markets.price[index],
                buy > 0 ? buy : spread_buy, age, priority, m};
        }
    }
    trade_profile.lap(trade_profile.summary);
    // Items and lanes are immutable until all batches have joined. Preserve
    // lane/bit order for diagnostics, stable sort ties and shared budgets.
    struct Job { int32_t sell, buy; const TradeLane *lane; };
    constexpr int batch_limit = 2048;
    const int task_cap = _worker_enabled && parallel_has_real_worker_threads()
        ? std::min<int>(_worker_task_cap, _worker_tasks_hint > 0 ? _worker_tasks_hint : 8) : 1;
    std::vector<Job> jobs;
    std::vector<TradeLaneResult> results;
    std::vector<TradePriceCurve> curves;
    uint64_t parallel_quotes = 0;
    const auto evaluate = [&](const Job &job, TradeLaneResult &out) {
        const auto &lane = *job.lane;
        out.accepted = quote_trade_lane(items[job.sell].offer, items[job.buy].request,
            decode_route_cache_cost(lane.encoded_cost), decode_route_cache_flags(lane.encoded_cost),
            lane.from, lane.to, out, curves.empty() ? nullptr : &curves[job.sell],
            curves.empty() ? nullptr : &curves[job.buy]);
    };
    const auto commit = [&](const Job &job, const TradeLaneResult &out) {
        if (out.reason != TRADE_SIGNAL_DIAG_NONE) {
            if (out.reason == TRADE_SIGNAL_DIAG_ROUTE) ++_trade_rejected_vision;
            if (out.reason == TRADE_SIGNAL_DIAG_NO_SPREAD) ++_trade_rejected_no_spread;
            if (out.reason == TRADE_SIGNAL_DIAG_MARGIN) ++_trade_rejected_margin;
            const auto &request = items[job.buy].request;
            record_trade_signal_attempt(request.cell, request.good, out.reason);
        }
        if (out.rejected_profit) ++_trade_rejected_profit;
        if (out.clipped) ++_trade_quantity_profit_clips;
        if (out.relief) ++_trade_relief_candidates;
        if (out.accepted) {
            p.ready_candidates.push_back(out.candidate);
            ++_trade_candidates_generated;
        }
    };
    const auto flush = [&] {
        const int n = static_cast<int>(jobs.size());
        if (n == 0) return;
        // Each item is one market/good. Avoid a full prepass for sparse lanes.
        // All workers join before any search copies its two prepared curves.
        if (curves.empty() && n >= 128 && items.size() < 2 * jobs.size()) {
            curves.resize(items.size());
            parallel_for_range("pk_trade_price_basis", static_cast<int>(items.size()),
                task_cap, 256, [&](int begin, int end) {
                    for (int i = begin; i < end; ++i) {
                        const auto &item = items[i];
                        const auto &signal = item.offer.quantity > 0 ? item.offer : item.request;
                        auto &curve = curves[i];
                        curve.basis = trade_price_basis(signal.market, signal.good, true, curve.basis_sat);
                        curve.ready = true;
                    }
                });
        }
        const int tasks = std::min(task_cap, n / 128);
        if (tasks < 2) {
            for (const auto &job : jobs) {
                TradeLaneResult out;
                evaluate(job, out);
                commit(job, out);
            }
        } else {
            results.clear();
            results.resize(n);
            struct Counts { uint64_t probes = 0, searches = 0; };
            Counts counts[16]{}; // profile caps the executor at 16 tasks
            parallel_for_range("pk_economy_trade_quotes", tasks, tasks, 1, [&](int begin, int end) {
                for (int task = begin; task < end; ++task) {
                    // The executor can also run a chunk inline on the owner.
                    const auto probes = trade_profile.probes, searches = trade_profile.searches;
                    for (int i = task*n/tasks; i < (task+1)*n/tasks; ++i) evaluate(jobs[i], results[i]);
                    counts[task] = {trade_profile.probes - probes, trade_profile.searches - searches};
                    trade_profile.probes = probes;
                    trade_profile.searches = searches;
                }
            });
            for (int task = 0; task < tasks; ++task) {
                trade_profile.probes += counts[task].probes;
                trade_profile.searches += counts[task].searches;
            }
            parallel_quotes += n;
            for (int i = 0; i < n; ++i) commit(jobs[i], results[i]);
        }
        jobs.clear();
    };
    for (const auto &[key, lane] : p.lanes) {
        if (!valid(key, lane.from, lane.to)) continue;
        const int32_t country = _epoch_cell_country[lane.from];
        if (country < 0 || water_layer_index(water_capability_for_country(country, true)) !=
                static_cast<int32_t>(key >> 60)) continue;
        ++p.checked_today;
        const auto &a = summary[markets.cell_to_market[lane.from]];
        const auto &b = summary[markets.cell_to_market[lane.to]];
        if (a.index.empty() || b.index.empty()) continue;
        for (size_t w = 0; w < words; ++w) {
            uint64_t bits = a.sell[w] & (b.buy[w] | b.spread_buy[w]);
            for (size_t bit = 0; bits; ++bit, bits >>= 1) {
                if (!(bits & 1)) continue;
                const size_t g = 64 * w + bit;
                const bool is_spread_only = (b.buy[w] & (uint64_t{1} << bit)) == 0;
                if (is_spread_only) {
                    const int64_t src_p = items[a.index[g]].offer.price;
                    const int64_t dst_p = items[b.index[g]].request.price;
                    if (src_p <= 0 || dst_p < src_p * 2) continue;
                }

                ++p.quoted_today;
                jobs.push_back({a.index[g], b.index[g], &lane});
                if (jobs.size() == batch_limit) flush();
            }
        }
    }
    flush();
    if (trade_profile.enabled) {
        EconomyCostProbe::record("trade.prepared_bases", _sample_day, 0, curves.size());
        EconomyCostProbe::record("trade.parallel_quotes", _sample_day, 0, parallel_quotes);
    }
}
