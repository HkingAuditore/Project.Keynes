    // Same-day instant settlement: distance and route speed now govern physical
    // transit loss (`delivered_quantity = floor(quantity * eta_q16 / Q16)`),
    // not multi-day travel delay.
    auto arrival_for = [&](const TradeCandidate &) -> int64_t {
        return _sample_day;
    };
    std::stable_sort(accepted.begin(), accepted.end(), [&](const TradeCandidate &a,
                                                           const TradeCandidate &b) {
        if (a.source != b.source) return a.source < b.source;
        if (a.destination != b.destination) return a.destination < b.destination;
        const int64_t arrival_a = arrival_for(a);
        const int64_t arrival_b = arrival_for(b);
        if (arrival_a != arrival_b) return arrival_a < arrival_b;
        return a.good < b.good;
    });
    size_t cursor = 0;
    while (cursor < accepted.size()) {
        const TradeCandidate &first = accepted[cursor];
        const int64_t arrival = arrival_for(first);
        const size_t begin = cursor;
        while (cursor < accepted.size() && cursor - begin < TradeOrderSlots::lines_per_order &&
               accepted[cursor].source == first.source &&
               accepted[cursor].destination == first.destination &&
               arrival_for(accepted[cursor]) == arrival) ++cursor;
        trade_orders_store().ids.push_back(trade_orders_store().next_id++);
        trade_orders_store().sources.push_back(first.source);
        trade_orders_store().destinations.push_back(first.destination);
        trade_orders_store().countries.push_back(first.country);
        trade_orders_store().source_country_handles.push_back(
            first.source_country_handle);
        trade_orders_store().destination_country_handles.push_back(
            first.destination_country_handle);
        trade_orders_store().source_country_slots.push_back(first.source_country);
        trade_orders_store().destination_country_slots.push_back(
            first.destination_country);
        trade_orders_store().departure_days.push_back(_sample_day);
        trade_orders_store().arrival_days.push_back(arrival);
        trade_orders_store().states.push_back(TradeOrderStore::IN_TRANSIT);
        trade_orders_store().cargo_delivered.push_back(0);
        int64_t cash = 0;
        int64_t capacity = 0;
        int32_t trade_event_flags = 0;
        std::vector<EventLeg> trade_legs;
        trade_legs.reserve((cursor - begin) * 6U);
        for (size_t i = begin; i < cursor; ++i) {
            const TradeCandidate &candidate = accepted[i];
            int64_t sat = 0;
            const int64_t line_cash = saturating_sub(
                candidate.base_value, candidate.export_transfer, sat);
            cash = saturating_add(cash, line_cash, _saturation_count);
            capacity = saturating_add(capacity, candidate.capacity_work, _saturation_count);
            trade_orders_store().line_goods.push_back(candidate.good);
            const int64_t delivered_qty = candidate.delivered_quantity > 0
                ? candidate.delivered_quantity
                : trade_delivered_quantity(candidate.quantity,
                                           candidate.delivery_efficiency_q16);
            trade_orders_store().line_quantities.push_back(delivered_qty);
            trade_orders_store().line_unit_prices.push_back(candidate.source_price);
            trade_orders_store().line_destination_prices.push_back(
                candidate.destination_price);
            trade_orders_store().line_base_values.push_back(candidate.base_value);
            trade_orders_store().line_retail_values.push_back(candidate.retail_value);
            trade_orders_store().line_import_transfers.push_back(
                candidate.import_transfer);
            trade_orders_store().line_export_transfers.push_back(
                candidate.export_transfer);
            trade_orders_store().line_transaction_transfers.push_back(
                candidate.transaction_transfer);
            trade_orders_store().line_flags.push_back(candidate.flags);
            trade_event_flags |= static_cast<int32_t>(candidate.flags) << 8;
            const int64_t order_id = trade_orders_store().ids.back();
            trade_legs.push_back({FIELD_TRADE_QUANTITY,
                SUBJECT_TRADE_ORDER, order_id, candidate.good, 0,
                candidate.quantity});
            trade_legs.push_back({FIELD_TRADE_BASE_VALUE,
                SUBJECT_TRADE_ORDER, order_id, candidate.good, 0,
                candidate.base_value});
            trade_legs.push_back({FIELD_TRADE_RETAIL_VALUE,
                SUBJECT_TRADE_ORDER, order_id, candidate.good, 0,
                candidate.retail_value});
            trade_legs.push_back({FIELD_TRADE_IMPORT_TRANSFER,
                SUBJECT_TRADE_ORDER, order_id, candidate.good, 0,
                candidate.import_transfer});
            trade_legs.push_back({FIELD_TRADE_EXPORT_TRANSFER,
                SUBJECT_TRADE_ORDER, order_id, candidate.good, 0,
                candidate.export_transfer});
            trade_legs.push_back({FIELD_TRADE_TRANSACTION_TRANSFER,
                SUBJECT_TRADE_ORDER, order_id, candidate.good, 0,
                candidate.transaction_transfer});
        }
        trade_orders_store().cash_escrow.push_back(cash);
        trade_orders_store().capacity_work.push_back(capacity);
        trade_orders_store().line_offsets.push_back(
            static_cast<int32_t>(trade_orders_store().line_goods.size()));
        const int32_t first_src_market =
            first.source >= 0 && static_cast<size_t>(first.source) < market_store().cell_to_market.size()
                ? market_store().cell_to_market[static_cast<size_t>(first.source)]
                : first.source;
        const bool use_market_sellers =
            first_src_market >= 0 &&
            static_cast<size_t>(first_src_market + 1) < _market_merchant_offsets.size() &&
            _market_merchant_offsets[static_cast<size_t>(first_src_market + 1)] >
                _market_merchant_offsets[static_cast<size_t>(first_src_market)];
        const std::vector<int32_t> &seller_pool =
            use_market_sellers ? _market_merchant_slots : _merchant_slots;
        const int32_t s_begin = use_market_sellers
            ? _market_merchant_offsets[static_cast<size_t>(first_src_market)]
            : _merchant_offsets[first.source];
        const int32_t s_end = use_market_sellers
            ? _market_merchant_offsets[static_cast<size_t>(first_src_market + 1)]
            : _merchant_offsets[first.source + 1];
        for (int32_t k = s_begin; k < s_end; ++k) {
            const int32_t slot = seller_pool[k];
            trade_orders_store().seller_handles.push_back(population_store().handle_for_slot(slot));
            trade_orders_store().seller_weights.push_back(
                std::max<int64_t>(1, population_store().population[slot]));
        }
        trade_orders_store().seller_offsets.push_back(
            static_cast<int32_t>(trade_orders_store().seller_handles.size()));
        const bool trace_trade_detail = trace_detail_for_cell(first.source) ||
            trace_detail_for_cell(first.destination);
        trace_append(EVENT_TRADE_DISPATCHED,
            static_cast<int32_t>(Stage::TRADE_DISPATCH), first.destination,
            SUBJECT_TRADE_ORDER, trade_orders_store().ids.back(), first.source,
            first.destination, static_cast<int64_t>(cursor - begin), cash,
            capacity, arrival, trace_trade_detail ? &trade_legs : nullptr,
            trade_event_flags);
        if (cursor - begin > 1) ++_trade_plan.merged_today;
        ++_trade_orders_dispatched;
        // Transient per-country counter for era advancement (country as
        // source or destination; one count per dispatched order).
        note_trade_order_countries(first.source, first.destination);
        trade_orders_store().arrival_buckets_dirty = true;
    }
