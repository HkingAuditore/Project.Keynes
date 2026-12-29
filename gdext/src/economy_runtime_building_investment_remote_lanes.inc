// Lane-based Top-K cross-market (domestic and international) demand and
// net export price propagation. Included by
// economy_runtime_building_investment_startup_demand.cpp.

void NativeEconomyRuntime::prepare_remote_lane_demand_offers(
        const std::vector<std::tuple<int32_t, int32_t, int64_t>> &dest_deficits) {
    _startup_remote_pools.clear();
    _startup_remote_offers.clear();
    if (_trade_plan.lanes.empty() || dest_deficits.empty() ||
        _epoch_cell_country.size() != static_cast<size_t>(_cell_count.get())) {
        return;
    }
    const auto &markets = market_store();
    const int32_t market_count = markets.market_count.get();
    const int32_t cell_count = _cell_count.get();
    if (market_count <= 0 ||
        markets.cell_to_market.size() != static_cast<size_t>(cell_count)) {
        return;
    }

    struct InboundLane {
        int32_t dest_market = -1;
        int32_t source_market = -1;
        int32_t route_cost = 0;
        int32_t from_cell = -1;
        int32_t to_cell = -1;
        int32_t src_country = -1;
        int32_t dst_country = -1;
    };

    std::vector<InboundLane> inbound;
    inbound.reserve(_trade_plan.lanes.size());
    for (const auto &[key, lane] : _trade_plan.lanes) {
        if (lane.from < 0 || lane.from >= cell_count ||
            lane.to < 0 || lane.to >= cell_count) continue;
        const int32_t src_market = markets.cell_to_market[static_cast<size_t>(lane.from)];
        const int32_t dst_market = markets.cell_to_market[static_cast<size_t>(lane.to)];
        if (src_market < 0 || src_market >= market_count ||
            dst_market < 0 || dst_market >= market_count ||
            src_market == dst_market) continue;
        const int32_t route_cost = decode_route_cache_cost(lane.encoded_cost);
        if (route_cost <= 0) continue;
        const int32_t src_country = _epoch_cell_country[static_cast<size_t>(lane.from)];
        const int32_t dst_country = _epoch_cell_country[static_cast<size_t>(lane.to)];
        if (src_country < 0 || dst_country < 0) continue;
        if (water_layer_index(water_capability_for_country(src_country, true)) !=
            static_cast<int32_t>(key >> 60)) continue;
        if (!trade_vision_allows_pair(lane.from, lane.to)) continue;
        inbound.push_back({dst_market, src_market, route_cost,
                           lane.from, lane.to, src_country, dst_country});
    }
    if (inbound.empty()) return;

    // Deterministic sort independent of unordered_map bucket layout, then keep
    // only the lowest-cost lane per (dest_market, source_market) pair.
    std::sort(inbound.begin(), inbound.end(),
        [](const InboundLane &a, const InboundLane &b) {
            return std::tuple<int32_t, int32_t, int32_t, int32_t, int32_t>{
                a.dest_market, a.source_market, a.route_cost, a.from_cell, a.to_cell} <
                std::tuple<int32_t, int32_t, int32_t, int32_t, int32_t>{
                b.dest_market, b.source_market, b.route_cost, b.from_cell, b.to_cell};
        });
    size_t unique_count = 0;
    for (size_t i = 0; i < inbound.size(); ++i) {
        if (unique_count > 0 &&
            inbound[unique_count - 1].dest_market == inbound[i].dest_market &&
            inbound[unique_count - 1].source_market == inbound[i].source_market) {
            continue;
        }
        inbound[unique_count++] = inbound[i];
    }
    inbound.resize(unique_count);

    std::vector<int32_t> dest_offsets(static_cast<size_t>(market_count) + 1U, 0);
    for (const InboundLane &entry : inbound) {
        ++dest_offsets[static_cast<size_t>(entry.dest_market) + 1U];
    }
    for (int32_t m = 0; m < market_count; ++m) {
        dest_offsets[static_cast<size_t>(m) + 1U] += dest_offsets[static_cast<size_t>(m)];
    }

    constexpr size_t kTopKSourcesPerDeficit = 3;
    const int64_t min_margin_bp = mul_div_sat(
        std::max<int32_t>(0, _trade_min_margin_q16.get()), 10000, Q16_ONE,
        _saturation_count);
    std::vector<RemoteLaneDemandOffer> candidates;

    for (const auto &[dest_market, good_id, net_deficit] : dest_deficits) {
        if (dest_market < 0 || dest_market >= market_count ||
            good_id < 0 || good_id >= markets.good_count.get() ||
            net_deficit <= 0) continue;
        const int32_t lane_begin = dest_offsets[static_cast<size_t>(dest_market)];
        const int32_t lane_end = dest_offsets[static_cast<size_t>(dest_market) + 1U];
        if (lane_begin >= lane_end) continue;

        const int32_t dest_price = markets.price[markets.index(dest_market, good_id)];
        if (dest_price <= 0) continue;

        const int32_t pool_index = static_cast<int32_t>(_startup_remote_pools.size());
        candidates.clear();
        for (int32_t i = lane_begin; i < lane_end; ++i) {
            const InboundLane &lane = inbound[static_cast<size_t>(i)];
            const int32_t eta_q16 = trade_delivery_efficiency_q16(
                lane.src_country, lane.dst_country, good_id, lane.route_cost);
            if (eta_q16 <= 0) continue;
            const int32_t net_price = net_export_price_for_lane(
                lane.from_cell, lane.to_cell, lane.src_country, lane.dst_country,
                good_id, dest_price, eta_q16, min_margin_bp, _saturation_count);
            if (net_price <= 0) continue;

            candidates.push_back({
                lane.source_market,
                good_id,
                pool_index,
                net_price,
                eta_q16,
                lane.route_cost
            });
        }
        if (candidates.empty()) continue;

        std::sort(candidates.begin(), candidates.end(),
            [](const RemoteLaneDemandOffer &a, const RemoteLaneDemandOffer &b) {
                if (a.net_export_price != b.net_export_price)
                    return a.net_export_price > b.net_export_price;
                if (a.route_cost != b.route_cost)
                    return a.route_cost < b.route_cost;
                return a.source_market < b.source_market;
            });
        const size_t keep = std::min(candidates.size(), kTopKSourcesPerDeficit);
        _startup_remote_pools.push_back({dest_market, good_id, net_deficit});
        for (size_t k = 0; k < keep; ++k) {
            _startup_remote_offers.push_back(candidates[k]);
        }
    }

    std::sort(_startup_remote_offers.begin(), _startup_remote_offers.end(),
        [](const RemoteLaneDemandOffer &a, const RemoteLaneDemandOffer &b) {
            if (a.source_market != b.source_market) return a.source_market < b.source_market;
            if (a.good_id != b.good_id) return a.good_id < b.good_id;
            if (a.net_export_price != b.net_export_price)
                return a.net_export_price > b.net_export_price;
            if (a.route_cost != b.route_cost) return a.route_cost < b.route_cost;
            return a.pool_index < b.pool_index;
        });
}

int32_t NativeEconomyRuntime::remote_export_net_price_for(
        int32_t cell, int32_t good_id) const {
    if (_startup_demand_runtime_mode.get() == 0 || _startup_remote_offers.empty() ||
        cell < 0 || cell >= _cell_count.get() || good_id < 0 ||
        good_id >= market_store().good_count.get() ||
        static_cast<size_t>(cell) >= market_store().cell_to_market.size()) {
        return 0;
    }
    const int32_t market = market_store().cell_to_market[static_cast<size_t>(cell)];
    if (market < 0) return 0;
    const auto it = std::lower_bound(
        _startup_remote_offers.begin(), _startup_remote_offers.end(),
        std::pair<int32_t, int32_t>{market, good_id},
        [](const RemoteLaneDemandOffer &lhs, const std::pair<int32_t, int32_t> &rhs) {
            return std::pair<int32_t, int32_t>{lhs.source_market, lhs.good_id} < rhs;
        });
    for (auto cur = it;
         cur != _startup_remote_offers.end() &&
         cur->source_market == market && cur->good_id == good_id; ++cur) {
        if (cur->pool_index >= 0 &&
            static_cast<size_t>(cur->pool_index) < _startup_remote_pools.size() &&
            _startup_remote_pools[static_cast<size_t>(cur->pool_index)].remaining_daily > 0) {
            return cur->net_export_price;
        }
    }
    return 0;
}

int64_t NativeEconomyRuntime::blended_export_retail_price(
        int32_t cell, int32_t good_id, int64_t retail_price,
        int64_t absorbed_quantity, int64_t remote_startup_demand,
        int64_t &sat) const {
    if (remote_startup_demand <= 0 || absorbed_quantity <= 0) return retail_price;
    const int64_t remote_net_price = static_cast<int64_t>(
        remote_export_net_price_for(cell, good_id));
    if (remote_net_price <= retail_price) return retail_price;
    const int64_t export_backed_qty = std::min(absorbed_quantity, remote_startup_demand);
    const int64_t local_backed_qty = std::max<int64_t>(0, absorbed_quantity - export_backed_qty);
    const int64_t blended_value = saturating_add(
        saturating_mul(local_backed_qty, retail_price, sat),
        saturating_mul(export_backed_qty, remote_net_price, sat), sat);
    return std::max<int64_t>(retail_price, blended_value / absorbed_quantity);
}
