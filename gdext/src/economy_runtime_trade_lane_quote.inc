struct NativeEconomyRuntime::TradeLaneResult {
    TradeCandidate candidate;
    int32_t reason = TRADE_SIGNAL_DIAG_NONE;
    bool clipped = false, relief = false, rejected_profit = false, accepted = false;
};

bool NativeEconomyRuntime::quote_trade_lane(const TradeSignal &source,
        const TradeSignal &destination, int32_t route_cost, uint8_t route_flags,
        int32_t src_portal, int32_t dst_portal, TradeLaneResult &result,
        const TradePriceCurve *sell, const TradePriceCurve *buy) const {
    const int32_t source_market = source.market;
    const int32_t eff_src = (src_portal >= 0 && src_portal < _cell_count.get())
        ? src_portal : source.cell;
    const int32_t eff_dst = (dst_portal >= 0 && dst_portal < _cell_count.get())
        ? dst_portal : destination.cell;
    const int32_t dest_market = destination.market >= 0
        ? destination.market
        : (eff_dst >= 0 && static_cast<size_t>(eff_dst) < market_store().cell_to_market.size()
            ? market_store().cell_to_market[static_cast<size_t>(eff_dst)]
            : eff_dst);
    if (dest_market == source_market) return false;
    if (!trade_vision_allows_pair(eff_src, eff_dst) &&
        (national_market() || !trade_vision_allows_pair(source.cell, destination.cell))) {
        result.reason = TRADE_SIGNAL_DIAG_ROUTE;
        return false;
    }
    int64_t sat = 0;
    // P2-A: the trade factor is a VOLUME factor, applied to what this source
    // offers. It used to be folded into the merchant capacity pool only, so
    // a country with idle capacity -- the normal state, since capacity is
    // sized from merchant population -- saw no effect at all from a card
    // that promises "this country trades 50% more".
    int32_t trade_factor_q16 = Q16_ONE;
    if (source.country >= 0 && source.country < static_cast<int32_t>(
            _epoch_country_trade_capacity_factor_q16.size())) {
        trade_factor_q16 = _epoch_country_trade_capacity_factor_q16[
            static_cast<size_t>(source.country)];
    }
    // A4: the per-good capacity factor multiplies the country one, so a card
    // that names a single good moves only that good's offered volume. Both
    // arrays default to Q16_ONE, so an absent stat stays exactly neutral and
    // this block cannot perturb a run without per-good modifiers.
    if (source.good >= 0 && source.country >= 0) {
        const size_t good_count = _good_ids.size();
        const size_t good_index = static_cast<size_t>(source.country) * good_count +
            static_cast<size_t>(source.good);
        if (good_count > 0 && static_cast<size_t>(source.good) < good_count &&
            good_index < _epoch_country_good_trade_capacity_factor_q16.size()) {
            const int32_t good_factor_q16 =
                _epoch_country_good_trade_capacity_factor_q16[good_index];
            if (good_factor_q16 != Q16_ONE) {
                const int64_t combined = mul_div_sat(
                    static_cast<int64_t>(trade_factor_q16),
                    static_cast<int64_t>(good_factor_q16), Q16_ONE, sat);
                trade_factor_q16 = static_cast<int32_t>(
                    std::clamp<int64_t>(combined, 0, 0x7FFFFFFF));
            }
        }
    }
    // Apply once at the actual departure portal, not the shared market's
    // anchor. Destination need, export floor, capital and freight still bind.
    const int64_t local_offer = mul_div_sat(_local_factors.get(eff_src, _local_factors.trade),
        _local_factors.selected(eff_src, _local_factors.trade_goods, source.good), Q16_ONE, sat);
    if (local_offer != Q16_ONE)
        trade_factor_q16 = static_cast<int32_t>(std::clamp<int64_t>(
            mul_div_sat(trade_factor_q16, local_offer, Q16_ONE, sat), 0, 0x7fffffff));
    const int64_t offered_quantity = trade_factor_q16 == Q16_ONE
        ? source.quantity
        : mul_div_sat(source.quantity, trade_factor_q16, Q16_ONE, sat);
    const int64_t requested_quantity = std::min(
        offered_quantity, destination.quantity);
    if (requested_quantity <= 0 || route_cost <= 0) return false;
    const int64_t relief_q16 = trade_relief_pressure_q16(
        dest_market, source.good, sat);
    const bool relief_route = relief_q16 >= Q16_ONE / 8;
    const int32_t delivery_efficiency_q16 = trade_delivery_efficiency_q16(
        source.country, destination.country, source.good, route_cost);
    int32_t source_price = 0;
    int32_t destination_price = 0;
    int64_t profit = 0;
    int64_t margin_q16 = 0;
    int32_t failure_reason = TRADE_SIGNAL_DIAG_NONE;
    TradePriceCurve sell_curve = sell ? *sell : TradePriceCurve{};
    TradePriceCurve buy_curve = buy ? *buy : TradePriceCurve{};
    const int64_t quantity = profitable_trade_quantity(
        eff_src, eff_dst, source.good, requested_quantity,
        relief_route, source_price, destination_price, profit,
        margin_q16, sat, delivery_efficiency_q16, sell_curve, buy_curve, &failure_reason);
    if (quantity <= 0) {
        result.reason = failure_reason;
        result.rejected_profit = true;
        return false;
    }
    result.clipped = quantity < requested_quantity;
    const int64_t load = mul_div_sat(quantity,
        _good_transport_load_per_unit_q16[source.good], GOODS_SCALE, sat);
    const int64_t capacity = saturating_mul(
        load, trade_capacity_route_cost(route_cost), sat);
    if (capacity <= 0) {
        result.rejected_profit = true;
        return false;
    }
    result.relief = relief_route;
    const TradeQuote line_quote = make_trade_quote(
        eff_src, eff_dst, source.good, quantity,
        source_price, destination_price, relief_route, sat,
        delivery_efficiency_q16);
    if (line_quote.delivered_quantity <= 0) {
        result.rejected_profit = true;
        return false;
    }
    int64_t density_profit = line_quote.combined_profit;
    if (relief_route && density_profit <= 0) {
        density_profit = std::max<int64_t>(1, mul_div_sat(
            goods_cost(quantity, std::max<int64_t>(1, source_price), sat),
            std::max<int64_t>(1, relief_q16), Q16_ONE, sat));
    }
    auto &candidate = result.candidate;
    candidate.source = eff_src;
    candidate.destination = eff_dst;
    candidate.source_market = source_market;
    candidate.destination_market = dest_market;
    candidate.good = source.good;
    candidate.country = source.country;
    candidate.source_country = source.country;
    candidate.destination_country = destination.country;
    candidate.source_country_handle = source.country >= 0 &&
            source.country < static_cast<int32_t>(_epoch_country_handles.size())
        ? _epoch_country_handles[static_cast<size_t>(source.country)] : 0;
    candidate.destination_country_handle = destination.country >= 0 &&
            destination.country < static_cast<int32_t>(_epoch_country_handles.size())
        ? _epoch_country_handles[static_cast<size_t>(destination.country)] : 0;
    candidate.route_cost = route_cost;
    candidate.source_price = source_price;
    candidate.destination_price = destination_price;
    candidate.quantity = quantity;
    // A clipped maximum would give the second binary search a different path.
    if (!result.clipped) {
        const auto &markets = market_store();
        candidate.quoted_source_stock = markets.stock[markets.index(source_market, source.good)];
        candidate.quoted_destination_stock = markets.stock[markets.index(dest_market, source.good)];
    }
    candidate.delivered_quantity = line_quote.delivered_quantity;
    candidate.delivery_efficiency_q16 = delivery_efficiency_q16;
    candidate.expected_profit = line_quote.combined_profit;
    candidate.base_value = line_quote.base;
    candidate.retail_value = line_quote.retail;
    candidate.import_transfer = line_quote.import_transfer;
    candidate.export_transfer = line_quote.export_transfer;
    candidate.capacity_work = capacity;
    candidate.density_q16 = mul_div_sat(
        density_profit, Q16_ONE, capacity, sat);
    candidate.signal_age_days = destination.age_days;
    candidate.response_priority = destination.response_priority;
    candidate.source_price_stock_generation =
        _cell_price_stock_gen[candidate.source];
    candidate.destination_price_stock_generation =
        _cell_price_stock_gen[candidate.destination];
    candidate.planned_day = _sample_day;
    candidate.topology_generation = _trade_topology.topology_generation;
    candidate.country_topology_hash = _epoch_country_topology_hash;
    if (line_quote.foreign) candidate.flags |= TRADE_LINE_FOREIGN;
    if (relief_route) candidate.flags |= TRADE_LINE_RELIEF;
    if (line_quote.import_transfer < 0)
        candidate.flags |= TRADE_LINE_IMPORT_SUBSIDY;
    else if (line_quote.import_transfer > 0)
        candidate.flags |= TRADE_LINE_IMPORT_TAX;
    if (line_quote.export_transfer < 0)
        candidate.flags |= TRADE_LINE_EXPORT_SUBSIDY;
    else if (line_quote.export_transfer > 0)
        candidate.flags |= TRADE_LINE_EXPORT_TAX;
    candidate.flags |= static_cast<uint8_t>(
        route_flags & (TRADE_LINE_WATER_ROUTE | TRADE_LINE_MARITIME_ROUTE));
    return true;
}
