    TradeOrderSlots slots{_trade_max_orders.get() - trade_orders_store().size(), {}};
    uint64_t reused_profit_quotes = 0;
    uint64_t export_floor_hits = 0, final_prices = 0;
    // Workers read a stable batch snapshot. Only the ordered loop below may
    // consume resources, publish diagnostics or advance a reservation.
    struct PreparedLane {
        int64_t source_stock, destination_stock;
        int64_t floor, target, relief;
        int64_t floor_sat, target_sat, relief_sat, basis_sat;
        PriceBasis sell_basis;
        bool valid;
    };
    const int prep_cap = _worker_enabled && parallel_has_real_worker_threads()
        ? std::min<int>(_worker_task_cap, _worker_tasks_hint > 0 ? _worker_tasks_hint : 8) : 1;
    constexpr size_t prep_batch = 2048;
    std::vector<PreparedLane> prepared;
    uint64_t prepared_count = 0, stock_misses = 0;
    const auto &candidates = plan.ready_candidates;
    const auto &markets = market_store();
    const auto import_target = [&](int32_t market, int32_t good, int64_t &sat) {
        return std::max(trade_local_stock_target(market, good, sat),
                        trade_arbitrage_stock_cap(market, good, sat));
    };
    for (size_t row = 0; row < candidates.size(); ++row) {
        const size_t slot = row % prep_batch;
        if (slot == 0 && prep_cap > 1) {
            const int count = static_cast<int>(std::min(prep_batch, candidates.size() - row));
            prepared.clear();
            if (count >= 256) {
                prepared.resize(count);
                parallel_for_range("pk_trade_arbitration", count, prep_cap, 128, [&](int begin, int end) {
                    for (int i = begin; i < end; ++i) {
                        const auto &c = candidates[row + i];
                        const int32_t src = c.source_market, dst = c.destination_market;
                        if (src < 0 || dst < 0 || src == dst || src >= markets.market_count.get() ||
                            dst >= markets.market_count.get() || c.good < 0 || c.good >= markets.good_count.get() ||
                            c.quantity <= 0 || (c.expected_profit <= 0 && !(c.flags & TRADE_LINE_RELIEF))) continue;
                        auto &out = prepared[i];
                        out.source_stock = markets.stock[markets.index(src, c.good)];
                        out.destination_stock = markets.stock[markets.index(dst, c.good)];
                        out.floor = trade_export_floor(src, c.good, out.floor_sat);
                        out.target = import_target(dst, c.good, out.target_sat);
                        out.relief = trade_relief_pressure_q16(dst, c.good, out.relief_sat);
                        out.sell_basis = trade_price_basis(src, c.good, true, out.basis_sat);
                        out.valid = true;
                    }
                });
            }
        }
        const TradeCandidate &candidate = candidates[row];
        const int32_t source_country = candidate.source_country >= 0
            ? candidate.source_country : candidate.country;
        const int32_t destination_country = candidate.destination_country >= 0
            ? candidate.destination_country : candidate.country;
        if (candidate.source < 0 || candidate.destination < 0 ||
            candidate.good < 0 || candidate.good >= market_store().good_count.get() ||
            source_country < 0 || source_country >= _epoch_country_count ||
            destination_country < 0 || destination_country >= _epoch_country_count ||
            candidate.topology_generation != _trade_topology.topology_generation ||
            candidate.source >= static_cast<int32_t>(_epoch_cell_country.size()) ||
            candidate.destination >= static_cast<int32_t>(_epoch_cell_country.size()) ||
            _epoch_cell_country[candidate.source] != source_country ||
            _epoch_cell_country[candidate.destination] != destination_country ||
            (candidate.source_country_handle != 0 &&
             _epoch_country_handles[static_cast<size_t>(source_country)] !=
                candidate.source_country_handle) ||
            (candidate.destination_country_handle != 0 &&
             _epoch_country_handles[static_cast<size_t>(destination_country)] !=
                candidate.destination_country_handle)) {
            ++_trade_rejected_route;
            if (candidate.destination >= 0 && candidate.good >= 0)
                record_trade_signal_attempt(candidate.destination, candidate.good,
                    TRADE_SIGNAL_DIAG_ROUTE);
            continue;
        }
        if (!trade_vision_allows_pair(candidate.source, candidate.destination)) {
            ++_trade_rejected_vision;
            record_trade_signal_attempt(candidate.destination, candidate.good,
                TRADE_SIGNAL_DIAG_ROUTE);
            continue;
        }
        if (candidate.source_price_stock_generation !=
                _cell_price_stock_gen[candidate.source] ||
            candidate.destination_price_stock_generation !=
                _cell_price_stock_gen[candidate.destination]) {
            ++_trade_candidates_stale_generation;
        }
        if ((candidate.expected_profit <= 0 &&
             (candidate.flags & TRADE_LINE_RELIEF) == 0) ||
            candidate.quantity <= 0) {
            ++_trade_rejected_profit;
            record_trade_signal_attempt(candidate.destination, candidate.good,
                TRADE_SIGNAL_DIAG_MARGIN);
            continue;
        }
        TradeCandidate clipped = candidate;
        const int32_t source_market =
            static_cast<size_t>(candidate.source) < market_store().cell_to_market.size()
                ? market_store().cell_to_market[static_cast<size_t>(candidate.source)]
                : candidate.source;
        const int32_t destination_market =
            static_cast<size_t>(candidate.destination) < market_store().cell_to_market.size()
                ? market_store().cell_to_market[static_cast<size_t>(candidate.destination)]
                : candidate.destination;
        if (source_market < 0 || source_market >= market_store().market_count.get() ||
            destination_market < 0 || destination_market >= market_store().market_count.get() ||
            source_market == destination_market) {
            ++_trade_candidates_stale_generation;
            continue;
        }
        const PreparedLane *pre = !prepared.empty() && prepared[slot].valid &&
            source_market == candidate.source_market && destination_market == candidate.destination_market
            ? &prepared[slot] : nullptr;
        const int64_t market_index = markets.index(source_market, candidate.good);
        const int64_t destination_index = markets.index(destination_market, candidate.good);
        const bool same_destination = pre && pre->destination_stock == markets.stock[destination_index];
        if (pre) {
            ++prepared_count;
            if (!same_destination || pre->source_stock != markets.stock[market_index]) ++stock_misses;
        }
        const uint64_t source_key = (static_cast<uint64_t>(
            static_cast<uint32_t>(source_market)) << 32) |
            static_cast<uint32_t>(candidate.good);
        auto [source_it, first_offer] = source_remaining.try_emplace(source_key);
        auto &supply = source_it->second;
        const int64_t source_stock = market_store().stock[market_index];
        // Reserves and flow EMAs are frozen during dispatch. Each sale changes
        // stock and may change the floor, but cannot reopen the original budget.
        if (first_offer || supply.stock != source_stock) {
            supply.stock = source_stock;
            const bool same_source = pre && pre->source_stock == source_stock;
            supply.floor_saturations = same_source ? pre->floor_sat : 0;
            supply.floor = same_source ? pre->floor :
                trade_export_floor(source_market, candidate.good, supply.floor_saturations);
            if (first_offer) supply.remaining = std::max<int64_t>(0, source_stock - supply.floor);
        } else {
            ++export_floor_hits;
        }
        const int64_t local_stock_target = supply.floor;
        _saturation_count = saturating_add(
            _saturation_count, supply.floor_saturations, _saturation_count);
        int64_t reserved_stock = 0;
        clipped.quantity = std::min(clipped.quantity,
            supply.remaining);
        const uint64_t destination_key = (static_cast<uint64_t>(
            static_cast<uint32_t>(destination_market)) << 32) |
            static_cast<uint32_t>(candidate.good);
        auto destination_it = destination_remaining.find(destination_key);
        if (destination_it == destination_remaining.end()) {
            int64_t destination_sat = same_destination ? pre->target_sat : 0;
            int64_t target = std::max(same_destination ? pre->target :
                import_target(destination_market, candidate.good, destination_sat),
                trade_relative_spread_stock_cap(destination_market, candidate.good,
                    candidate.source_price, candidate.destination_price, destination_sat));
            const int64_t inbound = incoming.quantity(destination_market, candidate.good, &destination_sat);
            const int64_t destination_stock = market_store().stock[market_store().index(
                destination_market, candidate.good)];
            destination_it = destination_remaining.emplace(destination_key,
                std::max<int64_t>(0, target - destination_stock - inbound)).first;
            _saturation_count = saturating_add(
                _saturation_count, destination_sat, _saturation_count);
        }
        clipped.quantity = std::min(clipped.quantity,
                                    std::max<int64_t>(0, destination_it->second));
        int64_t sat = 0;
        const int64_t unit_work = saturating_mul(
            _good_transport_load_per_unit_q16[candidate.good],
            trade_capacity_route_cost(candidate.route_cost), sat);
        if (clipped.quantity <= 0) {
            if (supply.remaining <= 0 || destination_it->second <= 0) {
                ++_trade_candidates_arbitrated_out;
                record_trade_signal_attempt(candidate.destination, candidate.good,
                    TRADE_SIGNAL_DIAG_ARBITRATED_OUT);
            } else {
                ++_trade_rejected_capacity;
                record_trade_signal_attempt(candidate.destination, candidate.good,
                    TRADE_SIGNAL_DIAG_CAPACITY);
            }
            continue;
        }
        auto destination_cash_it = destination_trade_cash_remaining.find(
            destination_market);
        if (destination_cash_it == destination_trade_cash_remaining.end()) {
            int64_t merchant_cash = 0;
            const bool use_market_pool =
                static_cast<size_t>(destination_market + 1) < _market_merchant_offsets.size() &&
                _market_merchant_offsets[static_cast<size_t>(destination_market + 1)] >
                    _market_merchant_offsets[static_cast<size_t>(destination_market)];
            const std::vector<int32_t> &mslots =
                use_market_pool ? _market_merchant_slots : _merchant_slots;
            const int32_t mbegin = use_market_pool
                ? _market_merchant_offsets[static_cast<size_t>(destination_market)]
                : _merchant_offsets[candidate.destination];
            const int32_t mend = use_market_pool
                ? _market_merchant_offsets[static_cast<size_t>(destination_market + 1)]
                : _merchant_offsets[candidate.destination + 1];
            for (int32_t k = mbegin; k < mend; ++k) {
                merchant_cash = saturating_add(merchant_cash,
                    std::max<int64_t>(0,
                        population_store().funds[mslots[k]]), sat);
            }
            // In-flight order escrow was already debited from merchant funds on
            // dispatch (and same-batch orders decrement destination_cash_it->second
            // immediately), so merchant_cash already excludes escrowed funds.
            const int64_t operating_floor = mul_div_sat(
                merchant_cash, _merchant_procurement_cash_reserve_q16.get(),
                Q16_ONE, sat);
            destination_cash_it = destination_trade_cash_remaining.emplace(
                destination_market, std::max<int64_t>(0,
                    merchant_cash -
                    std::min(merchant_cash, operating_floor))).first;
        }
        const int64_t available_cash = std::max<int64_t>(
            0, destination_cash_it->second);
        if (same_destination) sat += pre->relief_sat;
        const int64_t relief_q16 = same_destination ? pre->relief : trade_relief_pressure_q16(
            destination_market, candidate.good, sat);
        const bool relief_route = relief_q16 >= Q16_ONE / 8;
        const int32_t delivery_efficiency_q16 = trade_delivery_efficiency_q16(
            source_country, destination_country, candidate.good, candidate.route_cost);
        const auto quote_is_viable = [&](const TradeQuote &quote) {
            const bool merchant_cash_safe = quote.delivered_quantity > 0 &&
                quote.importer_outlay >= 0 &&
                quote.importer_profit >= 0 && quote.exporter_receipt > 0;
            const bool route_profit_safe = relief_route
                ? quote.combined_profit >= 0
                : quote.combined_profit > 0 &&
                    quote.margin_q16 >= _trade_min_margin_q16.get();
            return merchant_cash_safe && route_profit_safe;
        };
        const int64_t before_profit_clip = clipped.quantity;
        // Only the current dispatch's freshly matched rows reach this loop.
        // Prices, flow EMAs and tax inputs stay frozen, but earlier sales can
        // change either stock and reservations can reduce the search bound.
        const bool same_quote = candidate.quoted_source_stock >= 0 &&
            clipped.quantity == candidate.quantity &&
            source_market == candidate.source_market &&
            destination_market == candidate.destination_market &&
            relief_route == ((candidate.flags & TRADE_LINE_RELIEF) != 0) &&
            delivery_efficiency_q16 == candidate.delivery_efficiency_q16 &&
            candidate.quoted_source_stock == market_store().stock[market_index] &&
            candidate.quoted_destination_stock == market_store().stock[destination_index];
        // The budget probes see the same stocks as this candidate's profit search.
        TradePriceCurve sell_curve, buy_curve;
        // The positive-stock basis excludes inventory pressure. Each probe
        // still uses live stock and computes the empty-stock case separately.
        if (pre) {
            sell_curve.basis = pre->sell_basis;
            sell_curve.basis_sat = pre->basis_sat;
            sell_curve.ready = true;
        }
        if (same_quote) {
            ++reused_profit_quotes;
        } else {
            int64_t margin_q16 = 0;
            clipped.quantity = profitable_trade_quantity(
                candidate.source, candidate.destination, candidate.good,
                clipped.quantity, relief_route, clipped.source_price,
                clipped.destination_price, clipped.expected_profit,
                margin_q16, sat, delivery_efficiency_q16, sell_curve, buy_curve);
        }
        if (clipped.quantity <= 0) {
            ++_trade_rejected_profit;
            ++_trade_rejected_margin;
            record_trade_signal_attempt(candidate.destination, candidate.good,
                TRADE_SIGNAL_DIAG_MARGIN);
            continue;
        }
        if (clipped.quantity < before_profit_clip) ++_trade_quantity_profit_clips;
        const bool domestic = source_country == destination_country;
        const bool base_only = domestic && frozen_tax_rate(
            candidate.destination, CountryApi::TAX_TRANSACTION, candidate.good) <= 0;
        // Budget tests need only the invoice. Retail value and profit depend
        // on the buy curve and are computed once for the chosen quantity.
        struct Invoice {
            int32_t source_price;
            int64_t importer_outlay, import_transfer, export_transfer;
        };
        const auto invoice_for_quantity = [&](int64_t quantity) -> Invoice {
            if (trade_profile.enabled) ++trade_profile.budget_probes;
            const int32_t price = quantity == clipped.quantity ? clipped.source_price :
                estimate_trade_price(sell_curve, source_market, candidate.good, source_stock - quantity, sat);
            if (base_only) return {price, goods_cost(quantity, price, sat), 0, 0};
            const auto quote = make_trade_quote(candidate.source, candidate.destination,
                candidate.good, quantity, price, 0, relief_route, sat, delivery_efficiency_q16);
            return {price, quote.importer_outlay, quote.import_transfer, quote.export_transfer};
        };
        const auto final_quote = [&](int64_t quantity, int32_t price) {
            ++final_prices;
            const int32_t quoted_destination = quantity == clipped.quantity ? clipped.destination_price :
                estimate_trade_price(buy_curve, destination_market, candidate.good,
                    market_store().stock[destination_index] + trade_delivered_quantity(
                        quantity, delivery_efficiency_q16), sat);
            return make_trade_quote(candidate.source, candidate.destination,
                candidate.good, quantity, price, quoted_destination,
                relief_route, sat, delivery_efficiency_q16);
        };
        // Elastic endpoint sharing: 50/50 when both cover half, else partner covers remainder.
        auto split_market_work = [](int64_t total_work, int64_t src_cap, int64_t dst_cap,
                                    int64_t &source_work, int64_t &destination_work) {
            if (total_work <= 0) { source_work = 0; destination_work = 0; return; }
            const int64_t half_src = total_work / 2;
            const int64_t half_dst = total_work - half_src;
            if (src_cap < half_src) {
                source_work = std::max<int64_t>(0, src_cap);
                destination_work = total_work - source_work;
            } else if (dst_cap < half_dst) {
                destination_work = std::max<int64_t>(0, dst_cap);
                source_work = total_work - destination_work;
            } else {
                source_work = half_src;
                destination_work = half_dst;
            }
        };
        const int64_t desired_total_work = mul_div_sat(clipped.quantity, unit_work, GOODS_SCALE, sat);
        const int64_t desired_source_work = desired_total_work / 2;
        const int64_t desired_destination_work = desired_total_work - desired_source_work;
        if (desired_source_work > 0 && static_cast<size_t>(source_market) < _trade_market_capacity_demand.size()) {
            _trade_market_capacity_demand[static_cast<size_t>(source_market)] = saturating_add(
                _trade_market_capacity_demand[static_cast<size_t>(source_market)], desired_source_work, _saturation_count);
        }
        if (desired_destination_work > 0 && static_cast<size_t>(destination_market) < _trade_market_capacity_demand.size()) {
            _trade_market_capacity_demand[static_cast<size_t>(destination_market)] = saturating_add(
                _trade_market_capacity_demand[static_cast<size_t>(destination_market)], desired_destination_work, _saturation_count);
        }
        const int64_t min_viable = delivery_efficiency_q16 >= Q16_ONE
            ? 1
            : std::max<int64_t>(1, (Q16_ONE + delivery_efficiency_q16 - 1) /
                                       delivery_efficiency_q16);
        int64_t low = min_viable;
        int64_t high = clipped.quantity;
        const int64_t src_cap = market_capacity[static_cast<size_t>(source_market)];
        const int64_t dst_cap = market_capacity[static_cast<size_t>(destination_market)];
        const int64_t combined_cap = saturating_add(src_cap, dst_cap, sat);
        // Domestic purchases must fund a positive seller receipt. Foreign
        // subsidies can cover it. Keep demand, shortfall and signal accounting.
        if (combined_cap <= 0 || (domestic && available_cash == 0))
            high = 0;
        int64_t best_quantity = 0;
        int32_t best_price = 0;
        int64_t best_total_work = 0;
        int64_t best_source_work = 0;
        int64_t best_destination_work = 0;
        while (low <= high) {
            const int64_t mid = low + (high - low) / 2;
            const int64_t total_work = mul_div_sat(mid, unit_work, GOODS_SCALE, sat);
            if (total_work <= 0 || total_work > combined_cap) {
                high = mid - 1;
                continue;
            }
            const auto quote = invoice_for_quantity(mid);
            const bool cash_ok = quote.importer_outlay >= 0 &&
                quote.importer_outlay <= available_cash;
            const bool subsidy_ok =
                -std::min<int64_t>(0, quote.export_transfer) <=
                    tariff_remaining(source_country, 1) &&
                -std::min<int64_t>(0, quote.import_transfer) <=
                    tariff_remaining(destination_country, 0);
            if (cash_ok && subsidy_ok) {
                best_quantity = mid;
                best_price = quote.source_price;
                best_total_work = total_work;
                split_market_work(total_work, src_cap, dst_cap,
                                  best_source_work, best_destination_work);
                low = mid + 1;
            } else {
                high = mid - 1;
            }
        }
        const TradeQuote best_quote = best_quantity > 0
            ? final_quote(best_quantity, best_price) : TradeQuote{};
        if (best_quantity > 0 && !quote_is_viable(best_quote)) {
            best_quantity = 0;
            best_total_work = 0;
            best_source_work = 0;
            best_destination_work = 0;
        }
        if (desired_total_work > combined_cap && desired_total_work > best_total_work) {
            const int64_t total_shortfall = desired_total_work - best_total_work;
            const int64_t src_need = std::max<int64_t>(0, desired_source_work - best_source_work);
            const int64_t dst_need = std::max<int64_t>(0, desired_destination_work - best_destination_work);
            int64_t src_short = 0, dst_short = 0;
            if (src_need > 0 && dst_need > 0) {
                src_short = std::min(total_shortfall, src_need);
                dst_short = std::max<int64_t>(0, total_shortfall - src_short);
            } else if (src_need > 0) {
                src_short = total_shortfall;
            } else if (dst_need > 0) {
                dst_short = total_shortfall;
            }
            if (src_short > 0 && static_cast<size_t>(source_market) < _trade_market_capacity_shortfall.size()) {
                _trade_market_capacity_shortfall[static_cast<size_t>(source_market)] = saturating_add(
                    _trade_market_capacity_shortfall[static_cast<size_t>(source_market)], src_short, _saturation_count);
            }
            if (dst_short > 0 && static_cast<size_t>(destination_market) < _trade_market_capacity_shortfall.size()) {
                _trade_market_capacity_shortfall[static_cast<size_t>(destination_market)] = saturating_add(
                    _trade_market_capacity_shortfall[static_cast<size_t>(destination_market)], dst_short, _saturation_count);
            }
        }
        if (best_quantity <= 0) {
            const auto unit_quote = invoice_for_quantity(1);
            // Only foreign transfers can trigger a tariff subsidy request.
            const auto nominal_quote = domestic || clipped.quantity == 1
                ? unit_quote : invoice_for_quantity(clipped.quantity);
            const bool subsidy_blocked =
                -std::min<int64_t>(0, nominal_quote.export_transfer) >
                    tariff_remaining(source_country, 1) ||
                -std::min<int64_t>(0, nominal_quote.import_transfer) >
                    tariff_remaining(destination_country, 0);
            if (subsidy_blocked && _trade_runtime_mode.get() == 2) {
#include "economy_runtime_trade_subsidy_intent.inc"
                if (import_request > 0) {
                    const int32_t lane = tariff_epoch_lane_index(
                        candidate.destination, 0, true);
                    if (lane < 0) {
                        error = "tariff_intent_lane_allocate_failed";
                        return false;
                    }
                    _tariff_epoch_requests[lane] = saturating_add(
                        _tariff_epoch_requests[lane], import_request, sat);
                    const int32_t row = ensure_tariff_history(
                        destination_country, CountryApi::TAX_IMPORT);
                    _tariff_history.requests.write_scalar(row, saturating_add(
                        _tariff_history.requests[row], import_request, sat), market_mutation_sink());
                }
                if (export_request > 0) {
                    const int32_t lane = tariff_epoch_lane_index(
                        candidate.source, 1, true);
                    if (lane < 0) {
                        error = "tariff_intent_lane_allocate_failed";
                        return false;
                    }
                    _tariff_epoch_requests[lane] = saturating_add(
                        _tariff_epoch_requests[lane], export_request, sat);
                    const int32_t row = ensure_tariff_history(
                        source_country, CountryApi::TAX_EXPORT);
                    _tariff_history.requests.write_scalar(row, saturating_add(
                        _tariff_history.requests[row], export_request, sat), market_mutation_sink());
                }
                if (intent_quantity > 0 && (import_request > 0 || export_request > 0)) {
                    intent_source_it->second = std::max<int64_t>(0,
                        intent_source_it->second - intent_quantity);
                    intent_destination_it->second = std::max<int64_t>(0,
                        intent_destination_it->second - intent_quantity);
                    intent_market_capacity[static_cast<size_t>(source_market)] =
                        std::max<int64_t>(0,
                            intent_market_capacity[static_cast<size_t>(source_market)] -
                            intent_source_work);
                    intent_market_capacity[static_cast<size_t>(destination_market)] =
                        std::max<int64_t>(0,
                            intent_market_capacity[static_cast<size_t>(destination_market)] -
                            intent_destination_work);
                    intent_cash_it->second = std::max<int64_t>(0,
                        intent_cash_it->second - intent_quote.importer_outlay);
                    CommittedGameplayFact fact;
                    fact.kind = GAMEPLAY_FACT_TARIFF_SUBSIDY_INTENT;
                    fact.cell = candidate.destination;
                    fact.entity_id = -1;
                    fact.value = saturating_add(import_request, export_request, sat);
                    fact.payload = {candidate.source, source_country,
                                    destination_country, candidate.good};
                    fact.flags = TRADE_LINE_FOREIGN |
                        (intent_quote.import_transfer < 0
                            ? TRADE_LINE_IMPORT_SUBSIDY : 0) |
                        (intent_quote.export_transfer < 0
                            ? TRADE_LINE_EXPORT_SUBSIDY : 0);
                    _staging_gameplay_facts.push_back(fact);
                    // The durable lane will request a fresh quote next day.
                    // Only the fiscal intent crosses this settlement boundary.
                    std::vector<EventLeg> intent_legs;
                    if (trace_detail_for_cell(candidate.source) ||
                        trace_detail_for_cell(candidate.destination)) {
                        intent_legs.push_back({FIELD_TRADE_BASE_VALUE,
                            SUBJECT_MARKET, candidate.destination, candidate.good,
                            0, intent_quote.base});
                        intent_legs.push_back({FIELD_TRADE_IMPORT_TRANSFER,
                            SUBJECT_MARKET, candidate.destination, candidate.good,
                            0, intent_quote.import_transfer});
                        intent_legs.push_back({FIELD_TRADE_EXPORT_TRANSFER,
                            SUBJECT_MARKET, candidate.source, candidate.good,
                            0, intent_quote.export_transfer});
                    }
                    trace_append(EVENT_TARIFF_SUBSIDY_INTENT,
                        static_cast<int32_t>(Stage::TRADE_DISPATCH),
                        candidate.destination, SUBJECT_MARKET,
                        candidate.destination, candidate.source,
                        candidate.destination, intent_quantity, intent_quote.base,
                        fact.value, 0,
                        intent_legs.empty() ? nullptr : &intent_legs,
                        static_cast<int32_t>(fact.flags) << 8);
                }
            }
            if (available_cash < unit_quote.importer_outlay) {
                ++_trade_rejected_cash;
                record_trade_signal_attempt(candidate.destination, candidate.good,
                    TRADE_SIGNAL_DIAG_CASH);
            } else {
                ++_trade_rejected_capacity;
                record_trade_signal_attempt(candidate.destination, candidate.good,
                    TRADE_SIGNAL_DIAG_CAPACITY);
            }
            continue;
        }
        clipped.quantity = best_quantity;
        clipped.delivered_quantity = best_quote.delivered_quantity;
        clipped.delivery_efficiency_q16 = delivery_efficiency_q16;
        clipped.source_price = best_quote.source_price;
        clipped.destination_price = best_quote.destination_price;
        clipped.expected_profit = best_quote.combined_profit;
        clipped.base_value = best_quote.base;
        clipped.retail_value = best_quote.retail;
        clipped.import_transfer = best_quote.import_transfer;
        clipped.export_transfer = best_quote.export_transfer;
        clipped.transaction_transfer = best_quote.transaction_transfer;
        clipped.capacity_work = best_total_work;
        clipped.flags = candidate.flags & (TRADE_LINE_WATER_ROUTE | TRADE_LINE_MARITIME_ROUTE);
        if (best_quote.foreign) clipped.flags |= TRADE_LINE_FOREIGN;
        if (relief_route) clipped.flags |= TRADE_LINE_RELIEF;
        if (best_quote.import_transfer < 0)
            clipped.flags |= TRADE_LINE_IMPORT_SUBSIDY;
        else if (best_quote.import_transfer > 0)
            clipped.flags |= TRADE_LINE_IMPORT_TAX;
        if (best_quote.export_transfer < 0)
            clipped.flags |= TRADE_LINE_EXPORT_SUBSIDY;
        else if (best_quote.export_transfer > 0)
            clipped.flags |= TRADE_LINE_EXPORT_TAX;
        int64_t density_profit = best_quote.combined_profit;
        if (relief_route && density_profit <= 0) {
            density_profit = std::max<int64_t>(1, mul_div_sat(
                best_quote.base, std::max<int64_t>(1, relief_q16),
                Q16_ONE, sat));
        }
        clipped.density_q16 = mul_div_sat(
            density_profit, Q16_ONE, clipped.capacity_work, sat);
        const int64_t purchase_cash = best_quote.importer_outlay;
        if (market_store().stock[market_index] - local_stock_target - reserved_stock <
                clipped.quantity) {
            ++_trade_rejected_stock;
            ++_trade_true_source_stock_failures;
            record_trade_signal_attempt(candidate.destination, candidate.good,
                TRADE_SIGNAL_DIAG_STOCK);
            continue;
        }
        if (_trade_runtime_mode.get() == 2 && !slots.reserve_line(clipped.source, clipped.destination)) {
            ++_trade_rejected_order_cap;
            record_trade_signal_attempt(candidate.destination, candidate.good, TRADE_SIGNAL_DIAG_ORDER_CAP);
            continue; // Another route may still have an open order.
        }
        const int64_t import_subsidy = -std::min<int64_t>(
            0, clipped.import_transfer);
        const int64_t export_subsidy = -std::min<int64_t>(
            0, clipped.export_transfer);
        if (_trade_runtime_mode.get() == 2 && (import_subsidy > 0 || export_subsidy > 0)) {
            // prepare_fiscal_budgets already reserved the combined country
            // escrow. Dispatch only consumes its frozen epoch remainder.
            const size_t import_budget = static_cast<size_t>(destination_country) * 2U;
            const size_t export_budget = static_cast<size_t>(source_country) * 2U + 1U;
            if (import_subsidy > 0 && import_budget < _tariff_country_remaining.size()) {
                _tariff_country_remaining[import_budget] = std::max<int64_t>(0,
                    _tariff_country_remaining[import_budget] - import_subsidy);
            }
            if (export_subsidy > 0 && export_budget < _tariff_country_remaining.size()) {
                _tariff_country_remaining[export_budget] = std::max<int64_t>(0,
                    _tariff_country_remaining[export_budget] - export_subsidy);
            }
        }
        market_capacity[static_cast<size_t>(source_market)] = std::max<int64_t>(
            0, market_capacity[static_cast<size_t>(source_market)] - best_source_work);
        market_capacity[static_cast<size_t>(destination_market)] = std::max<int64_t>(
            0, market_capacity[static_cast<size_t>(destination_market)] - best_destination_work);
        intent_market_capacity[static_cast<size_t>(source_market)] =
            std::max<int64_t>(0,
                intent_market_capacity[static_cast<size_t>(source_market)] -
                best_source_work);
        intent_market_capacity[static_cast<size_t>(destination_market)] =
            std::max<int64_t>(0,
                intent_market_capacity[static_cast<size_t>(destination_market)] -
                best_destination_work);
        supply.remaining = std::max<int64_t>(0, supply.remaining - clipped.quantity);
        destination_it->second = std::max<int64_t>(0,
            destination_it->second - clipped.delivered_quantity);
        if (auto intent_it = intent_source_remaining.find(source_key);
            intent_it != intent_source_remaining.end()) {
            intent_it->second = std::max<int64_t>(0,
                intent_it->second - clipped.quantity);
        }
        if (auto intent_it = intent_destination_remaining.find(destination_key);
            intent_it != intent_destination_remaining.end()) {
            intent_it->second = std::max<int64_t>(0,
                intent_it->second - clipped.delivered_quantity);
        }
        _trade_capacity_used = saturating_add(_trade_capacity_used,
            clipped.capacity_work, _saturation_count);
        ++_trade_candidates_accepted;
        destination_cash_it->second = std::max<int64_t>(
            0, destination_cash_it->second - purchase_cash);
        if (auto intent_it = intent_destination_cash_remaining.find(
                candidate.destination);
            intent_it != intent_destination_cash_remaining.end()) {
            intent_it->second = std::max<int64_t>(0,
                intent_it->second - purchase_cash);
        }
        if (_trade_runtime_mode.get() == 1) {
            accepted.push_back(clipped);
            continue;
        }
        const int64_t import_tax = std::max<int64_t>(
            0, clipped.import_transfer);
        const int32_t tx_rate = frozen_tax_rate(candidate.destination,
            CountryApi::TAX_TRANSACTION, candidate.good);
        const int32_t tx_mode = frozen_tax_mode(candidate.destination,
            CountryApi::TAX_TRANSACTION, candidate.good);
        const int64_t tx_base =
            tx_mode == CountryApi::TAX_MODE_ABSOLUTE
                ? std::max<int64_t>(0, clipped.quantity)
                : clipped.base_value;
        const int64_t transaction_tax = apply_fiscal_tax(
            candidate.destination, CountryApi::TAX_TRANSACTION,
            tx_base, std::max<int32_t>(0, tx_rate), tx_mode,
            _saturation_count);
        // The merchant pays the base purchase. A positive import transfer is
        // an additional tax expense; a negative transfer is credited from the
        // escrow before the base debit so a subsidy can unlock a cash-poor
        // importer without creating money outside the country treasury.
        if (import_subsidy > 0) {
            credit_local_merchants(candidate.destination, import_subsidy,
                CASHFLOW_IMPORT_SUBSIDY);
        }
        const int64_t debited_base = debit_local_merchants(
            candidate.destination, clipped.base_value,
            CASHFLOW_MERCHANT_PROCUREMENT);
        const int64_t debited_tax = import_tax > 0
            ? debit_local_merchants(candidate.destination, import_tax,
                CASHFLOW_IMPORT_TAX) : 0;
        const int64_t debited_transaction = transaction_tax > 0
            ? debit_local_merchants(candidate.destination, transaction_tax,
                CASHFLOW_CONSUMPTION_TAX) : 0;
        const int64_t debited = saturating_add(
            saturating_add(debited_base, debited_tax, _saturation_count),
            debited_transaction, _saturation_count);
        const int64_t expected_debit = saturating_add(
            saturating_add(clipped.base_value, import_tax,
                           _saturation_count),
            std::max<int64_t>(0, clipped.transaction_transfer),
            _saturation_count);
        if (debited != expected_debit) {
            if (import_subsidy > 0) {
                const size_t budget = static_cast<size_t>(destination_country) * 2U;
                if (budget < _tariff_country_remaining.size())
                    _tariff_country_remaining[budget] = saturating_add(
                        _tariff_country_remaining[budget], import_subsidy,
                        _saturation_count);
            }
            if (export_subsidy > 0) {
                const size_t budget = static_cast<size_t>(source_country) * 2U + 1U;
                if (budget < _tariff_country_remaining.size())
                    _tariff_country_remaining[budget] = saturating_add(
                        _tariff_country_remaining[budget], export_subsidy,
                        _saturation_count);
            }
            error = "trade_cash_reservation_failed";
            return false;
        }
        _merchant_trade_purchase_cash = saturating_add(
            _merchant_trade_purchase_cash, purchase_cash,
            _saturation_count);
        if (candidate.destination >= 0 &&
            candidate.destination < static_cast<int32_t>(
                _merchant_trade_purchase_by_cell.size())) {
            _merchant_trade_purchase_by_cell[candidate.destination] =
                saturating_add(
                    _merchant_trade_purchase_by_cell[candidate.destination],
                    purchase_cash, _saturation_count);
        }
        audit_touch_market_lane(static_cast<size_t>(market_index));
        market_store().stock.write_scalar(market_index, market_store().stock[market_index] - (clipped.quantity), market_mutation_sink());
        const int64_t transit_loss = std::max<int64_t>(
            0, clipped.quantity - clipped.delivered_quantity);
        if (transit_loss > 0) {
            _consumed_goods = saturating_add(
                _consumed_goods, transit_loss, _saturation_count);
        }
        // Household settlement already contributed its closing totals. Move the
        // dispatched value from those local totals into trade escrow/transit so
        // the later conservation audit counts it exactly once.
        _publish_accum.goods_stock = saturating_sub(
            _publish_accum.goods_stock, clipped.quantity, _saturation_count);
        _publish_accum.cohort_funds = saturating_sub(
            _publish_accum.cohort_funds, purchase_cash, _saturation_count);
        if ((clipped.flags & TRADE_LINE_FOREIGN) != 0) {
            const int32_t import_lane = tariff_epoch_lane_index(
                candidate.destination, 0, true);
            const int32_t export_lane = tariff_epoch_lane_index(
                candidate.source, 1, true);
            if (import_lane < 0 || export_lane < 0) {
                error = "tariff_epoch_lane_allocate_failed";
                return false;
            }
            for (const int32_t lane : {import_lane, export_lane}) {
                _tariff_epoch_bases[lane] = saturating_add(
                    _tariff_epoch_bases[lane], clipped.base_value,
                    _saturation_count);
                _tariff_epoch_events[lane] = saturating_add(
                    _tariff_epoch_events[lane], 1, _saturation_count);
            }
            const auto record_transfer = [&](int32_t lane, int64_t transfer) {
                if (transfer > 0) {
                    _tariff_epoch_assessed[lane] = saturating_add(
                        _tariff_epoch_assessed[lane], transfer,
                        _saturation_count);
                    _tariff_epoch_collected[lane] = saturating_add(
                        _tariff_epoch_collected[lane], transfer,
                        _saturation_count);
                } else if (transfer < 0) {
                    const int64_t subsidy = -transfer;
                    _tariff_epoch_requests[lane] = saturating_add(
                        _tariff_epoch_requests[lane], subsidy,
                        _saturation_count);
                    _tariff_epoch_reserved[lane] = saturating_add(
                        _tariff_epoch_reserved[lane], subsidy,
                        _saturation_count);
                    _tariff_epoch_paid[lane] = saturating_add(
                        _tariff_epoch_paid[lane], subsidy,
                        _saturation_count);
                }
            };
            record_transfer(import_lane, clipped.import_transfer);
            record_transfer(export_lane, clipped.export_transfer);
            const int32_t import_good = ensure_country_good(
                destination_country, candidate.good);
            const int32_t export_good = ensure_country_good(
                source_country, candidate.good);
            begin_country_good_batch(import_good);
            begin_country_good_batch(export_good);
            _country_good_trade.import_quantity.write_scalar(import_good, saturating_add(
                _country_good_trade.import_quantity[import_good], clipped.delivered_quantity,
                _saturation_count), market_mutation_sink());
            _country_good_trade.batch_import_quantity.write_scalar(import_good, saturating_add(
                _country_good_trade.batch_import_quantity[import_good],
                clipped.delivered_quantity, _saturation_count), market_mutation_sink());
            _country_good_trade.import_base.write_scalar(import_good, saturating_add(
                _country_good_trade.import_base[import_good], clipped.base_value,
                _saturation_count), market_mutation_sink());
            _country_good_trade.batch_import_base.write_scalar(import_good, saturating_add(
                _country_good_trade.batch_import_base[import_good],
                clipped.base_value, _saturation_count), market_mutation_sink());
            _country_good_trade.import_tariff.write_scalar(import_good, saturating_add(
                _country_good_trade.import_tariff[import_good],
                clipped.import_transfer, _saturation_count), market_mutation_sink());
            _country_good_trade.batch_import_tariff.write_scalar(import_good, saturating_add(
                _country_good_trade.batch_import_tariff[import_good],
                clipped.import_transfer, _saturation_count), market_mutation_sink());
            _country_good_trade.export_quantity.write_scalar(export_good, saturating_add(
                _country_good_trade.export_quantity[export_good], clipped.quantity,
                _saturation_count), market_mutation_sink());
            _country_good_trade.batch_export_quantity.write_scalar(export_good, saturating_add(
                _country_good_trade.batch_export_quantity[export_good],
                clipped.quantity, _saturation_count), market_mutation_sink());
            _country_good_trade.export_base.write_scalar(export_good, saturating_add(
                _country_good_trade.export_base[export_good], clipped.base_value,
                _saturation_count), market_mutation_sink());
            _country_good_trade.batch_export_base.write_scalar(export_good, saturating_add(
                _country_good_trade.batch_export_base[export_good],
                clipped.base_value, _saturation_count), market_mutation_sink());
            _country_good_trade.export_tariff.write_scalar(export_good, saturating_add(
                _country_good_trade.export_tariff[export_good],
                clipped.export_transfer, _saturation_count), market_mutation_sink());
            _country_good_trade.batch_export_tariff.write_scalar(export_good, saturating_add(
                _country_good_trade.batch_export_tariff[export_good],
                clipped.export_transfer, _saturation_count), market_mutation_sink());
            const int32_t importer_partner = ensure_country_partner(
                destination_country, source_country);
            const int32_t exporter_partner = ensure_country_partner(
                source_country, destination_country);
            begin_country_partner_batch(importer_partner);
            begin_country_partner_batch(exporter_partner);
            _country_partner_trade.import_quantity.write_scalar(importer_partner, saturating_add(
                _country_partner_trade.import_quantity[importer_partner],
                clipped.quantity, _saturation_count), market_mutation_sink());
            _country_partner_trade.batch_import_quantity.write_scalar(importer_partner, saturating_add(_country_partner_trade.batch_import_quantity[
                    importer_partner], clipped.quantity, _saturation_count), market_mutation_sink());
            _country_partner_trade.import_base.write_scalar(importer_partner, saturating_add(
                _country_partner_trade.import_base[importer_partner],
                clipped.base_value, _saturation_count), market_mutation_sink());
            _country_partner_trade.batch_import_base.write_scalar(importer_partner, saturating_add(_country_partner_trade.batch_import_base[
                    importer_partner], clipped.base_value, _saturation_count), market_mutation_sink());
            _country_partner_trade.order_count.write_scalar(importer_partner, saturating_add(
                _country_partner_trade.order_count[importer_partner], 1,
                _saturation_count), market_mutation_sink());
            _country_partner_trade.batch_order_count.write_scalar(importer_partner, saturating_add(_country_partner_trade.batch_order_count[
                    importer_partner], 1, _saturation_count), market_mutation_sink());
            _country_partner_trade.export_quantity.write_scalar(exporter_partner, saturating_add(
                _country_partner_trade.export_quantity[exporter_partner],
                clipped.quantity, _saturation_count), market_mutation_sink());
            _country_partner_trade.batch_export_quantity.write_scalar(exporter_partner, saturating_add(_country_partner_trade.batch_export_quantity[
                    exporter_partner], clipped.quantity, _saturation_count), market_mutation_sink());
            _country_partner_trade.export_base.write_scalar(exporter_partner, saturating_add(
                _country_partner_trade.export_base[exporter_partner],
                clipped.base_value, _saturation_count), market_mutation_sink());
            _country_partner_trade.batch_export_base.write_scalar(exporter_partner, saturating_add(_country_partner_trade.batch_export_base[
                    exporter_partner], clipped.base_value, _saturation_count), market_mutation_sink());
            _country_partner_trade.order_count.write_scalar(exporter_partner, saturating_add(
                _country_partner_trade.order_count[exporter_partner], 1,
                _saturation_count), market_mutation_sink());
            _country_partner_trade.batch_order_count.write_scalar(exporter_partner, saturating_add(_country_partner_trade.batch_order_count[
                    exporter_partner], 1, _saturation_count), market_mutation_sink());
            if (clipped.good >= 0 && source_country >= 0 && destination_country >= 0) {
                int64_t display_saturations = 0;
                auto &exp_row = _partner_good_display_ledger[{source_country, destination_country, clipped.good}];
                exp_row.export_quantity = saturating_add(exp_row.export_quantity, clipped.quantity, display_saturations);
                exp_row.export_base = saturating_add(exp_row.export_base, clipped.base_value, display_saturations);
                exp_row.export_tariff = saturating_add(exp_row.export_tariff, clipped.export_transfer, display_saturations);
                ++exp_row.export_orders;
                auto &imp_row = _partner_good_display_ledger[{destination_country, source_country, clipped.good}];
                imp_row.import_quantity = saturating_add(imp_row.import_quantity, clipped.quantity, display_saturations);
                imp_row.import_base = saturating_add(imp_row.import_base, clipped.base_value, display_saturations);
                imp_row.import_tariff = saturating_add(imp_row.import_tariff, clipped.import_transfer, display_saturations);
                ++imp_row.import_orders;
                auto &recent = _partner_recent_trades[std::minmax(source_country, destination_country)];
                if (recent.size() == MAX_RECENT_PARTNER_TRADES) {
                    recent.erase(recent.begin());
                }
                recent.push_back({
                    _sample_day, source_country, destination_country, clipped.good,
                    clipped.quantity, clipped.base_value, clipped.import_transfer, clipped.export_transfer});
            }
            const auto update_tariff_history = [&](int32_t country, int32_t kind,
                                                    int64_t transfer) {
                const int32_t row = ensure_tariff_history(country, kind);
                _tariff_history.bases.write_scalar(row, saturating_add(
                    _tariff_history.bases[row], clipped.base_value,
                    _saturation_count), market_mutation_sink());
                if (transfer > 0) {
                    _tariff_history.assessed.write_scalar(row, saturating_add(
                        _tariff_history.assessed[row], transfer, _saturation_count), market_mutation_sink());
                    _tariff_history.collected.write_scalar(row, saturating_add(
                        _tariff_history.collected[row], transfer, _saturation_count), market_mutation_sink());
                } else if (transfer < 0) {
                    const int64_t subsidy = -transfer;
                    _tariff_history.requests.write_scalar(row, saturating_add(
                        _tariff_history.requests[row], subsidy, _saturation_count), market_mutation_sink());
                    _tariff_history.reserved.write_scalar(row, saturating_add(
                        _tariff_history.reserved[row], subsidy, _saturation_count), market_mutation_sink());
                    _tariff_history.paid.write_scalar(row, saturating_add(
                        _tariff_history.paid[row], subsidy, _saturation_count), market_mutation_sink());
                }
            };
            update_tariff_history(destination_country,
                CountryApi::TAX_IMPORT, clipped.import_transfer);
            update_tariff_history(source_country,
                CountryApi::TAX_EXPORT, clipped.export_transfer);
        }
        merchant_funds_touched.push_back(candidate.destination);
        accepted.push_back(clipped);
        record_trade_signal_attempt(candidate.destination, candidate.good,
            TRADE_SIGNAL_DIAG_DISPATCHED);
        const int32_t destination_signal = trade_signal_clock_index(
            candidate.destination, candidate.good);
        if (_trade_runtime_mode.get() == 2 && destination_signal >= 0 &&
            destination_signal < static_cast<int32_t>(_trade_signal_first_seen_day.size()) &&
            destination_signal < static_cast<int32_t>(_trade_signal_first_dispatch_day.size()) &&
            _trade_signal_first_seen_day[destination_signal] >= 0 &&
            _trade_signal_first_dispatch_day[destination_signal] < 0) {
            _trade_signal_first_dispatch_day[destination_signal] = _sample_day;
            _trade_first_dispatch_delay_max_days = std::max<int64_t>(
                _trade_first_dispatch_delay_max_days,
                std::max<int64_t>(0, _sample_day -
                    _trade_signal_first_seen_day[destination_signal]));
            ++_trade_deficit_episodes_resolved;
            _trade_signal_first_seen_day[destination_signal] = -1;
            _trade_signal_first_dispatch_day[destination_signal] = -1;
            _trade_signal_deadline_reported[destination_signal] = 0;
        }
        const int32_t flow = trade_flow_index(candidate.source, candidate.good, true);
        if (flow >= 0) _trade_flows.period_export.write_scalar(flow, saturating_add(
            _trade_flows.period_export[flow], clipped.quantity, _saturation_count), market_mutation_sink());
    }
