NativeEconomyRuntime::PriceBasis NativeEconomyRuntime::trade_price_basis(
        int32_t market, int32_t good, bool positive, int64_t &sat) const {
    const auto &markets = market_store();
    const int64_t index = markets.index(market, good);
    const int32_t anchor = market_anchor_cell(market);
    int32_t signal = anchor >= 0 ? market_signal_index(anchor, good) : -1;
    if (signal < 0 && market >= 0 &&
        static_cast<size_t>(market + 1) < _market_cell_offsets.size()) {
        for (int32_t k = _market_cell_offsets[market]; k < _market_cell_offsets[market + 1]; ++k) {
            signal = market_signal_index(_market_cells[k], good);
            if (signal >= 0) break;
        }
    }
    // price_basis only distinguishes empty from positive stock. The exact
    // stock enters inventory_pressure for each individual quantity below.
    return price_basis(market, good, markets.demand_ema[index], positive ? 1 : 0,
        markets.last_shortage_q16[index], signal, sat);
}

int32_t NativeEconomyRuntime::estimate_trade_price(
        TradePriceCurve &curve, int32_t market, int32_t good, int64_t stock_after, int64_t &sat) const {
    const int64_t index = market_store().index(market, good);
    const bool positive = stock_after > 0;
    PriceBasis zero;
    if (!positive) {
        zero = trade_price_basis(market, good, false, sat);
    } else if (!curve.ready) {
        curve.basis = trade_price_basis(market, good, true, curve.basis_sat);
        curve.ready = true;
    }
    if (positive) sat += curve.basis_sat;
    const auto &basis = positive ? curve.basis : zero;
    const int64_t inventory = !basis.fixed && _good_storage_modes[good] == 0
        ? inventory_pressure(basis.pressure.inventory_target, stock_after, sat) : 0;
    if (positive && inventory == curve.last_inventory) {
        sat += curve.last_sat;
        return curve.last_price;
    }
    const int64_t before = sat;
    const auto pressure = finish_pressure(basis, good, inventory, sat);
    bool rate_clamped = false;
    bool rise_damped = false;
    const int64_t current_price = market_store().price[index];
    const int64_t next = next_price_v6(good, current_price, pressure,
        std::max(1, _epoch_days.get()), sat, rate_clamped, rise_damped);
    // Share the settlement shaping so a planned destination price can never
    // exceed a price the settlement path is actually able to reach.
    const auto price = static_cast<int32_t>(shape_price(
        market_price_ceiling(market, good, pressure.adjustment_anchor_price),
        current_price, next, sat, nullptr, nullptr));
    if (positive) {
        curve.last_sat = sat - before;
        curve.last_inventory = inventory;
        curve.last_price = price;
    }
    return price;
}

int64_t NativeEconomyRuntime::trade_relief_pressure_q16(
        int32_t market, int32_t good, int64_t &sat) const {
    if (market < 0 || market >= market_store().market_count.get() || good < 0 ||
        good >= market_store().good_count.get()) return 0;
    const int64_t index = market_store().index(market, good);
    int64_t pressure = 0;
    const bool survival_good =
        (good < static_cast<int32_t>(_survival_food_good_mask.size()) &&
         _survival_food_good_mask[good] != 0) ||
        (good < static_cast<int32_t>(_survival_clothing_good_mask.size()) &&
         _survival_clothing_good_mask[good] != 0);
    if (survival_good) {
        pressure = std::max<int64_t>(pressure,
            std::clamp<int64_t>(market_store().last_shortage_q16[index], 0, Q16_ONE));
    }
    int64_t desired_total = 0;
    int64_t funded_total = 0;
    int64_t input_reserve_sum = 0;
    int64_t constr_reserve_max = 0;
    auto accumulate_cell_signal = [&](int32_t cell) {
        const int32_t signal = market_signal_index(cell, good);
        if (signal < 0) return;
        if (signal < static_cast<int32_t>(_epoch_desired_business_demand.size())) {
            desired_total = saturating_add(desired_total,
                std::max<int64_t>(0, _epoch_desired_business_demand[signal]), sat);
        }
        if (signal < static_cast<int32_t>(_epoch_funded_business_demand.size())) {
            funded_total = saturating_add(funded_total,
                std::max<int64_t>(0, _epoch_funded_business_demand[signal]), sat);
        }
        if (signal < static_cast<int32_t>(_production_input_reserve.size())) {
            input_reserve_sum = saturating_add(input_reserve_sum,
                std::max<int64_t>(0, _production_input_reserve[signal]), sat);
        }
        if (signal < static_cast<int32_t>(_construction_material_reserve.size())) {
            constr_reserve_max = std::max(constr_reserve_max,
                std::max<int64_t>(0, _construction_material_reserve[signal]));
        }
    };
    if (static_cast<size_t>(market + 1) < _market_cell_offsets.size()) {
        for (int32_t k = _market_cell_offsets[static_cast<size_t>(market)];
             k < _market_cell_offsets[static_cast<size_t>(market + 1)]; ++k) {
            accumulate_cell_signal(_market_cells[static_cast<size_t>(k)]);
        }
    } else {
        const int32_t anchor = market_anchor_cell(market);
        if (anchor >= 0) accumulate_cell_signal(anchor);
    }
    const int64_t reserve_total = std::max(input_reserve_sum, constr_reserve_max);
    if (desired_total > funded_total) {
        pressure = std::max<int64_t>(pressure, std::clamp<int64_t>(
            mul_div_sat(desired_total - funded_total, Q16_ONE,
                        std::max<int64_t>(1, desired_total), sat), 0, Q16_ONE));
    }
    const int64_t procurement = std::max<int64_t>(0,
        epoch_procurement_demand_daily_for_market(market, good));
    if (procurement > 0) {
        pressure = std::max(pressure, std::clamp<int64_t>(mul_div_sat(
            std::max<int64_t>(0, procurement - market_store().stock[index]), Q16_ONE,
            procurement, sat), 0, Q16_ONE));
    }
    // Shadow derived demand is intentionally absent from the relief lane.
    // Otherwise a price-only upstream signal would create an actual import
    // target and spend merchant cash before a real downstream withdrawal.
    if (reserve_total > 0) {
        const int64_t stock = std::max<int64_t>(0, market_store().stock[index]);
        if (reserve_total > stock) {
            pressure = std::max<int64_t>(pressure, std::clamp<int64_t>(
                mul_div_sat(reserve_total - stock, Q16_ONE, std::max<int64_t>(1, reserve_total), sat),
                0, Q16_ONE));
        }
    }
    return pressure;
}

int64_t NativeEconomyRuntime::trade_local_stock_target(
        int32_t market, int32_t good, int64_t &sat) const {
    if (market < 0 || market >= market_store().market_count.get() || good < 0 ||
        good >= market_store().good_count.get()) return 0;
    const int64_t index = market_store().index(market, good);
    int64_t demand = market_store().demand_ema[index];
    int64_t input_reserve_sum = 0;
    int64_t constr_reserve_max = 0;
    auto accumulate_cell_signal = [&](int32_t cell) {
        const int32_t signal = market_signal_index(cell, good);
        if (signal < 0) return;
        demand = saturating_add(
            demand, _market_signals.business_demand_ema[signal], sat);
        if (signal < static_cast<int32_t>(_production_input_reserve.size())) {
            input_reserve_sum = saturating_add(input_reserve_sum,
                std::max<int64_t>(0, _production_input_reserve[signal]), sat);
        }
        if (signal < static_cast<int32_t>(_construction_material_reserve.size())) {
            constr_reserve_max = std::max(constr_reserve_max,
                std::max<int64_t>(0, _construction_material_reserve[signal]));
        }
    };
    if (static_cast<size_t>(market + 1) < _market_cell_offsets.size()) {
        for (int32_t k = _market_cell_offsets[static_cast<size_t>(market)];
             k < _market_cell_offsets[static_cast<size_t>(market + 1)]; ++k) {
            accumulate_cell_signal(_market_cells[static_cast<size_t>(k)]);
        }
    } else {
        const int32_t anchor = market_anchor_cell(market);
        if (anchor >= 0) accumulate_cell_signal(anchor);
    }
    const int64_t reserve_total = std::max(input_reserve_sum, constr_reserve_max);
    demand = saturating_add(demand, std::max<int64_t>(0,
        epoch_procurement_demand_daily_for_market(market, good)), sat);
    // Derived demand is not a stock target.  It may influence price pressure
    // and investment ordering, but never creates a trade procurement lane.
    const int64_t relief_q16 = trade_relief_pressure_q16(market, good, sat);
    const int64_t shortage_q16 = std::clamp<int64_t>(
        market_store().last_shortage_q16[index], 0, Q16_ONE);
    if (relief_q16 > 0) {
        const int64_t pop_floor = trade_market_population_daily_floor(market, sat);
        const int64_t relief_base = std::max<int64_t>(demand, pop_floor);
        demand = saturating_add(demand,
            mul_div_sat(relief_base, relief_q16, Q16_ONE, sat), sat);
    } else if (shortage_q16 > 0) {
        // Non-survival goods with active shortage (e.g. salt at extreme prices)
        // can have affordable demand_ema crushed near zero; add a shortage-scaled
        // population floor so profitable imports can break the high-price deadlock.
        const int64_t pop_floor = trade_market_population_daily_floor(market, sat);
        const int64_t shortage_base = std::max<int64_t>(demand, pop_floor);
        demand = saturating_add(demand,
            mul_div_sat(shortage_base, shortage_q16, Q16_ONE, sat), sat);
    }
    // Cap the normal import-fill horizon at 15 days so a 60-116 day merchant
    // target does not keep well-stocked markets permanently registered as
    // deficit destinations, while leaving the healthy export buffer looser
    // (7 days) so surplus producers can supply high-price deficit neighbors.
    const int64_t normal_import_days_q16 = saturating_mul(
        std::max<int32_t>(_trade_export_floor_days.get() * 3, 15), Q16_ONE, sat);
    const bool use_full_horizon = relief_q16 > 0 || shortage_q16 >= Q16_ONE / 4;
    const int64_t import_days_q16 = use_full_horizon
        ? _good_target_inventory_days_q16[good]
        : std::min<int64_t>(_good_target_inventory_days_q16[good],
                            normal_import_days_q16);
    int64_t target = mul_div_sat(demand, import_days_q16, Q16_ONE, sat);
    if (!use_full_horizon) {
        target = mul_div_sat(target, _trade_import_fill_fraction_q16.get(), Q16_ONE, sat);
    }
    if (reserve_total > 0) {
        target = std::max(target, reserve_total);
    }
    return std::max<int64_t>(0, target);
}

int64_t NativeEconomyRuntime::trade_export_floor(
        int32_t market, int32_t good, int64_t &sat) const {
    if (market < 0 || market >= market_store().market_count.get() || good < 0 ||
        good >= market_store().good_count.get()) return 0;
    const int32_t anchor = market_anchor_cell(market);
    int32_t signal = anchor >= 0 ? market_signal_index(anchor, good) : -1;
    int64_t input_reserve_sum = 0;
    int64_t constr_reserve_max = 0;
    int32_t cost_anchor = signal >= 0 ? _market_signals.cost_anchor_price[signal] : 0;
    if (static_cast<size_t>(market + 1) < _market_cell_offsets.size()) {
        for (int32_t k = _market_cell_offsets[static_cast<size_t>(market)];
             k < _market_cell_offsets[static_cast<size_t>(market + 1)]; ++k) {
            const int32_t member_sig = market_signal_index(
                _market_cells[static_cast<size_t>(k)], good);
            if (member_sig < 0) continue;
            if (signal < 0) signal = member_sig;
            if (cost_anchor <= 0 && _market_signals.cost_anchor_price[member_sig] > 0) {
                cost_anchor = _market_signals.cost_anchor_price[member_sig];
            }
            if (member_sig < static_cast<int32_t>(_production_input_reserve.size())) {
                input_reserve_sum = saturating_add(input_reserve_sum,
                    std::max<int64_t>(0, _production_input_reserve[member_sig]), sat);
            }
            if (member_sig < static_cast<int32_t>(_construction_material_reserve.size())) {
                constr_reserve_max = std::max(constr_reserve_max,
                    std::max<int64_t>(0, _construction_material_reserve[member_sig]));
            }
        }
    } else if (signal >= 0) {
        if (signal < static_cast<int32_t>(_production_input_reserve.size())) {
            input_reserve_sum = std::max<int64_t>(0, _production_input_reserve[signal]);
        }
        if (signal < static_cast<int32_t>(_construction_material_reserve.size())) {
            constr_reserve_max = std::max<int64_t>(0, _construction_material_reserve[signal]);
        }
    }
    const int64_t reserve_total = std::max(input_reserve_sum, constr_reserve_max);
    const int32_t flow = anchor >= 0
        ? const_cast<NativeEconomyRuntime *>(this)->trade_flow_index(anchor, good, false)
        : -1;
    const int64_t realized = signal >= 0
        ? _market_signals.realized_withdrawal_ema[signal] : 0;
    const int64_t exports = flow >= 0 ? _trade_flows.export_ema[flow] : 0;
    const int64_t index = market_store().index(market, good);
    const int64_t stock = market_store().stock[index];
    const int64_t merchant_target = merchant_inventory_target(
        market, good, signal, realized, exports, 0, sat);
    const int64_t hard_floor = std::max(
        saturating_mul(realized, _trade_export_floor_days.get(), sat),
        reserve_total);
    int64_t target_floor = mul_div_sat(
        merchant_target, _trade_export_inventory_fraction_q16.get(), Q16_ONE, sat);
    // When a market is healthy (no shortage, no relief pressure) with active
    // local consumption, cap the normal export buffer at 7 days of local daily
    // draw (max of realized withdrawal and demand EMA) so abundant profitable
    // goods do not sit locked behind a 15-day or 45-day hoard while deficit
    // markets starve; and if price has fallen below cost anchor (deflationary
    // glut), smoothly relax further down toward hard_floor.
    const bool healthy_market =
        market_store().last_shortage_q16[index] == 0 &&
        trade_relief_pressure_q16(market, good, sat) == 0;
    const int64_t daily_draw = std::max<int64_t>(
        realized, market_store().demand_ema[index]);
    if (healthy_market && daily_draw > 0) {
        const int32_t normal_export_days = std::max<int32_t>(
            _trade_export_floor_days.get(), 7);
        const int64_t healthy_cap = std::max(
            hard_floor, saturating_mul(daily_draw, normal_export_days, sat));
        target_floor = std::min(target_floor, healthy_cap);
    }
    const int32_t current_price = market_store().price[index];
    if (target_floor > hard_floor && healthy_market) {
        int64_t weight_q16 = Q16_ONE;
        if (cost_anchor > 0 && current_price < cost_anchor) {
            const int64_t half_anchor = cost_anchor / 2;
            const int64_t span = std::max<int64_t>(1, cost_anchor - half_anchor);
            const int64_t deflation_weight_q16 = current_price <= half_anchor
                ? 0
                : std::clamp<int64_t>(
                    mul_div_sat(current_price - half_anchor, Q16_ONE, span, sat),
                    0, Q16_ONE);
            weight_q16 = std::min(weight_q16, deflation_weight_q16);
        }
        // Also relax when physical stock is heavily overstocked (> 2x normal
        // export floor) even if historical high prices have not yet fallen
        // below cost_anchor, down toward midpoint between target_floor and
        // hard_floor (preserving a higher buffer than deflationary liquidation).
        const int64_t double_floor = saturating_mul(target_floor, 2, sat);
        if (target_floor > 0 && stock > double_floor) {
            const int64_t overstock_q16 = std::clamp<int64_t>(
                mul_div_sat(stock - double_floor, Q16_ONE,
                            std::max<int64_t>(1, double_floor), sat),
                0, Q16_ONE);
            const int64_t overstock_weight_q16 =
                Q16_ONE - (overstock_q16 / 2);
            weight_q16 = std::min(weight_q16, overstock_weight_q16);
        }
        if (weight_q16 < Q16_ONE) {
            target_floor = saturating_add(
                hard_floor,
                mul_div_sat(target_floor - hard_floor, weight_q16, Q16_ONE, sat),
                sat);
        }
    }
    const int64_t floor = std::max(target_floor, hard_floor);
    return std::clamp<int64_t>(floor, 0, std::max<int64_t>(0, stock));
}

int32_t NativeEconomyRuntime::trade_delivery_efficiency_q16(
        int32_t source_country, int32_t destination_country,
        int32_t good, int32_t route_cost) const {
    if (route_cost <= 0) return Q16_ONE;
    int64_t sat = 0;
    int64_t speed_factor = Q16_ONE;
    if (source_country >= 0 && destination_country >= 0 &&
        source_country < static_cast<int32_t>(
            _epoch_country_trade_speed_factor_q16.size()) &&
        destination_country < static_cast<int32_t>(
            _epoch_country_trade_speed_factor_q16.size())) {
        speed_factor = (static_cast<int64_t>(
            _epoch_country_trade_speed_factor_q16[source_country]) +
            _epoch_country_trade_speed_factor_q16[destination_country]) / 2;
    }
    if (good >= 0 && source_country >= 0 && destination_country >= 0) {
        const size_t good_count = _good_ids.size();
        const size_t source_good_index =
            static_cast<size_t>(source_country) * good_count +
            static_cast<size_t>(good);
        const size_t destination_good_index =
            static_cast<size_t>(destination_country) * good_count +
            static_cast<size_t>(good);
        if (good_count > 0 &&
            static_cast<size_t>(good) < good_count &&
            source_good_index <
                _epoch_country_good_trade_speed_factor_q16.size() &&
            destination_good_index <
                _epoch_country_good_trade_speed_factor_q16.size()) {
            const int64_t good_speed_factor = (static_cast<int64_t>(
                _epoch_country_good_trade_speed_factor_q16[source_good_index]) +
                _epoch_country_good_trade_speed_factor_q16[destination_good_index]) / 2;
            if (good_speed_factor != Q16_ONE) {
                speed_factor = mul_div_sat(speed_factor, good_speed_factor,
                    Q16_ONE, sat);
            }
        }
    }
    const int64_t scaled_speed = saturating_mul(
        static_cast<int64_t>(_trade_speed_cost_per_day.get()),
        static_cast<int64_t>(trade_cost_scale()), sat);
    const int64_t effective_speed = std::max<int64_t>(
        1, mul_div_sat(scaled_speed, speed_factor, Q16_ONE, sat));
    // Half-life equals 25 days of baseline route cost (~3.8% loss at 1 day,
    // ~28.6% at 10 days, 50% at 25 days). Higher trade speed raises half-life
    // and directly reduces transit loss on longer corridors.
    constexpr int64_t kTradeLossHalfLifeDays = 25;
    const int64_t half_life = std::max<int64_t>(
        1, saturating_mul(effective_speed, kTradeLossHalfLifeDays, sat));
    int64_t loss_mult_q16 = Q16_ONE;
    if (good >= 0 &&
        static_cast<size_t>(good) < _good_transit_loss_factor_q16.size()) {
        loss_mult_q16 = std::max<int64_t>(
            0, _good_transit_loss_factor_q16[static_cast<size_t>(good)]);
    }
    if (good >= 0 && source_country >= 0 && destination_country >= 0) {
        const size_t good_count = _good_ids.size();
        const size_t source_good_index =
            static_cast<size_t>(source_country) * good_count +
            static_cast<size_t>(good);
        const size_t destination_good_index =
            static_cast<size_t>(destination_country) * good_count +
            static_cast<size_t>(good);
        if (good_count > 0 &&
            static_cast<size_t>(good) < good_count &&
            source_good_index <
                _epoch_country_good_effective_loss_factor_q16.size() &&
            destination_good_index <
                _epoch_country_good_effective_loss_factor_q16.size()) {
            const int64_t country_loss_q16 = (static_cast<int64_t>(
                _epoch_country_good_effective_loss_factor_q16[source_good_index]) +
                _epoch_country_good_effective_loss_factor_q16[destination_good_index]) / 2;
            loss_mult_q16 = mul_div_sat(
                loss_mult_q16, country_loss_q16, Q16_ONE, sat);
        }
    }
    if (loss_mult_q16 <= 0) return Q16_ONE;
    const int64_t effective_route_cost = loss_mult_q16 == Q16_ONE
        ? static_cast<int64_t>(route_cost)
        : mul_div_sat(static_cast<int64_t>(route_cost),
            loss_mult_q16, Q16_ONE, sat);
    const int64_t denom = saturating_add(half_life, effective_route_cost, sat);
    const int64_t eta = mul_div_sat(half_life, Q16_ONE, std::max<int64_t>(1, denom), sat);
    return static_cast<int32_t>(std::clamp<int64_t>(eta, 1, Q16_ONE));
}

int64_t NativeEconomyRuntime::trade_delivered_quantity(
        int64_t quantity, int32_t efficiency_q16) {
    if (quantity <= 0 || efficiency_q16 <= 0) return 0;
    if (efficiency_q16 >= Q16_ONE) return quantity;
    int64_t sat = 0;
    return std::clamp<int64_t>(
        mul_div_sat(quantity, static_cast<int64_t>(efficiency_q16), Q16_ONE, sat),
        0, quantity);
}

int64_t NativeEconomyRuntime::profitable_trade_quantity(
        int32_t source, int32_t destination, int32_t good,
        int64_t max_quantity, bool relief_route, int32_t &source_price,
        int32_t &destination_price, int64_t &profit, int64_t &margin_q16,
        int64_t &sat, int32_t delivery_efficiency_q16,
        TradePriceCurve &sell_curve, TradePriceCurve &buy_curve, int32_t *failure_reason) const {
    source_price = destination_price = 0;
    profit = margin_q16 = 0;
    if (failure_reason) *failure_reason = TRADE_SIGNAL_DIAG_NO_SPREAD;
    if (max_quantity <= 0 || delivery_efficiency_q16 <= 0) return 0;
    const auto to_mkt = [&](int32_t c) { return c >= 0 && static_cast<size_t>(c) < market_store().cell_to_market.size() ? market_store().cell_to_market[static_cast<size_t>(c)] : c; };
    const int32_t source_market = to_mkt(source), destination_market = to_mkt(destination);
    if (source_market < 0 || source_market >= market_store().market_count.get() || destination_market < 0 || destination_market >= market_store().market_count.get()) return 0;
    const int64_t source_stock = market_store().stock[market_store().index(source_market, good)];
    const int64_t destination_stock = market_store().stock[market_store().index(destination_market, good)];
    if (trade_profile.enabled) ++trade_profile.searches;
    const bool domestic = source >= 0 && destination >= 0 &&
        static_cast<size_t>(std::max(source, destination)) < _epoch_cell_country.size() &&
        _epoch_cell_country[source] == _epoch_cell_country[destination];
    const int64_t min_viable = delivery_efficiency_q16 >= Q16_ONE
        ? 1
        : std::max<int64_t>(1, (Q16_ONE + delivery_efficiency_q16 - 1) /
                                   delivery_efficiency_q16);
    auto quote = [&](int64_t quantity, int32_t &quoted_source,
                     int32_t &quoted_destination, int64_t &quoted_profit,
                     int64_t &quoted_margin) {
        if (trade_profile.enabled) ++trade_profile.probes;
        const int64_t delivered = trade_delivered_quantity(
            quantity, delivery_efficiency_q16);
        if (delivered <= 0) {
            quoted_source = estimate_trade_price(sell_curve, source_market, good, source_stock - quantity, sat);
            quoted_destination = estimate_trade_price(buy_curve, destination_market, good, destination_stock, sat);
            quoted_profit = -1;
            quoted_margin = -Q16_ONE;
            return false;
        }
        quoted_source = estimate_trade_price(sell_curve, source_market, good, source_stock - quantity, sat);
        quoted_destination = estimate_trade_price(buy_curve, destination_market, good, destination_stock + delivered, sat);
        // Delivered quantity cannot exceed shipment and domestic transfers
        // cannot subsidize it. Equal unit prices can still qualify for relief.
        if (domestic && !relief_route && quoted_destination <= quoted_source) return false;
        const TradeQuote trade_quote = make_trade_quote(
            source, destination, good, quantity, quoted_source,
            quoted_destination, relief_route, sat, delivery_efficiency_q16);
        quoted_margin = trade_quote.margin_q16;
        quoted_profit = trade_quote.combined_profit;
        const bool cash_safe = trade_quote.delivered_quantity > 0 &&
            trade_quote.importer_outlay >= 0 &&
            trade_quote.importer_profit >= 0 &&
            trade_quote.exporter_receipt > 0;
        // A failed search visits the minimum deliverable quantity last. The
        // diagnostic relief quote uses the same prices and waives the margin.
        if (failure_reason && quantity == min_viable && cash_safe &&
            trade_quote.combined_profit >= 0 && quoted_destination > quoted_source)
            *failure_reason = TRADE_SIGNAL_DIAG_MARGIN;
        return cash_safe && (relief_route
            ? trade_quote.combined_profit >= 0
            : (trade_quote.combined_profit > 0 &&
               trade_quote.margin_q16 >= _trade_min_margin_q16.get()));
    };
    if (max_quantity < min_viable && failure_reason) {
        // Too little stock to enter the search. Probe only for the signal.
        int32_t sell = 0, buy = 0;
        int64_t value = 0, margin = 0;
        quote(min_viable, sell, buy, value, margin);
        return 0;
    }
    int64_t low = min_viable;
    int64_t high = max_quantity;
    int64_t best = 0, best_sat = 0;
    while (low <= high) {
        const int64_t mid = low + (high - low) / 2;
        int32_t quoted_source = 0;
        int32_t quoted_destination = 0;
        int64_t quoted_profit = 0;
        int64_t quoted_margin = 0;
        const int64_t before = sat;
        if (quote(mid, quoted_source, quoted_destination,
                  quoted_profit, quoted_margin)) {
            best = mid;
            best_sat = sat - before;
            source_price = quoted_source;
            destination_price = quoted_destination;
            profit = quoted_profit;
            margin_q16 = quoted_margin;
            low = mid + 1;
        } else {
            high = mid - 1;
        }
    }
    if (best > 0 && best != max_quantity) {
        // The successful iteration already retained all four outputs.
        sat += best_sat;
    }
    return best;
}

NativeEconomyRuntime::TradeQuote NativeEconomyRuntime::make_trade_quote(
        int32_t source, int32_t destination, int32_t good, int64_t quantity,
        int32_t source_price, int32_t destination_price,
        bool relief_route, int64_t &saturation_count,
        int32_t delivery_efficiency_q16) const {
    TradeQuote quote;
    quote.source_price = std::max(0, source_price);
    quote.destination_price = std::max(0, destination_price);
    const int64_t qty = std::max<int64_t>(0, quantity);
    const int32_t eta_q16 = std::clamp<int32_t>(delivery_efficiency_q16, 0, Q16_ONE);
    const int64_t delivered = trade_delivered_quantity(qty, eta_q16);
    quote.delivery_efficiency_q16 = eta_q16;
    quote.delivered_quantity = delivered;
    quote.transit_loss = std::max<int64_t>(0, qty - delivered);
    quote.base = goods_cost(qty, quote.source_price, saturation_count);
    quote.retail = goods_cost(delivered, quote.destination_price, saturation_count);
    const int32_t source_country = source >= 0 &&
            source < static_cast<int32_t>(_epoch_cell_country.size())
        ? _epoch_cell_country[static_cast<size_t>(source)] : -1;
    const int32_t destination_country = destination >= 0 &&
            destination < static_cast<int32_t>(_epoch_cell_country.size())
        ? _epoch_cell_country[static_cast<size_t>(destination)] : -1;
    quote.foreign = source_country >= 0 && destination_country >= 0 &&
        source_country != destination_country;
    if (quote.foreign) {
        const int32_t raw_import_rate = frozen_tax_rate(
            destination, CountryApi::TAX_IMPORT, good);
        const int32_t raw_export_rate = frozen_tax_rate(
            source, CountryApi::TAX_EXPORT, good);
        const int32_t import_mult = _epoch_diplomacy_trade_policy.import_tariff_mult_bp(
            destination_country, source_country, good);
        const int32_t export_mult = _epoch_diplomacy_trade_policy.export_tariff_mult_bp(
            source_country, destination_country, good);
        const int32_t import_mode = frozen_tax_mode(
            destination, CountryApi::TAX_IMPORT, good);
        const int32_t export_mode = frozen_tax_mode(
            source, CountryApi::TAX_EXPORT, good);
        const auto apply_bilateral_mult = [&](int32_t raw_rate, int32_t mult_bp, int32_t mode) -> int64_t {
            if (mult_bp == DIPLOMACY_TARIFF_SCALE) return static_cast<int64_t>(raw_rate);
            if (raw_rate == 0 && mult_bp < 0 && mode == CountryApi::TAX_MODE_PERCENT_BP) {
                // Bilateral trade subsidy when global tax is 0%: 10% reference base (-100% mult => -10% subsidy).
                return mul_div_sat(1000, static_cast<int64_t>(mult_bp), DIPLOMACY_TARIFF_SCALE, saturation_count);
            }
            return mul_div_sat(static_cast<int64_t>(raw_rate), static_cast<int64_t>(mult_bp),
                               DIPLOMACY_TARIFF_SCALE, saturation_count);
        };
        const int64_t import_rate = apply_bilateral_mult(raw_import_rate, import_mult, import_mode);
        const int64_t export_rate = apply_bilateral_mult(raw_export_rate, export_mult, export_mode);
        const int64_t qty = std::max<int64_t>(0, quantity);
        const int64_t import_amount =
            import_mode == CountryApi::TAX_MODE_ABSOLUTE
                ? saturating_mul(qty,
                    std::abs(import_rate),
                    saturation_count)
                : mul_div_sat(quote.base,
                    std::abs(import_rate), 10000,
                    saturation_count);
        const int64_t export_amount =
            export_mode == CountryApi::TAX_MODE_ABSOLUTE
                ? saturating_mul(qty,
                    std::abs(export_rate),
                    saturation_count)
                : mul_div_sat(quote.base,
                    std::abs(export_rate), 10000,
                    saturation_count);
        quote.import_transfer = import_rate < 0 ? -import_amount : import_amount;
        quote.export_transfer = export_rate < 0 ? -export_amount : export_amount;
    }
    // Inter-cell dispatch is an inventory transfer. Positive transaction tax
    // applies at the buyer endpoint; negative rates wait for final household
    // or enterprise-input absorption to prevent closed inventory subsidy loops.
    const int32_t transaction_rate = frozen_tax_rate(
        destination, CountryApi::TAX_TRANSACTION, good);
    const int32_t transaction_mode = frozen_tax_mode(
        destination, CountryApi::TAX_TRANSACTION, good);
    if (transaction_rate > 0) {
        quote.transaction_transfer =
            transaction_mode == CountryApi::TAX_MODE_ABSOLUTE
                ? saturating_mul(std::max<int64_t>(0, quantity),
                    static_cast<int64_t>(transaction_rate), saturation_count)
                : mul_div_sat(quote.base, transaction_rate, 10000,
                    saturation_count);
    }
    quote.importer_outlay = saturating_add(
        saturating_add(quote.base, quote.import_transfer, saturation_count),
        quote.transaction_transfer, saturation_count);
    quote.exporter_receipt = saturating_sub(
        quote.base, quote.export_transfer, saturation_count);
    quote.importer_profit = saturating_sub(
        quote.retail, quote.importer_outlay, saturation_count);
    quote.combined_profit = saturating_sub(
        saturating_sub(saturating_sub(saturating_sub(
            quote.retail, quote.base, saturation_count),
            quote.import_transfer, saturation_count),
            quote.transaction_transfer, saturation_count),
        quote.export_transfer, saturation_count);
    quote.margin_q16 = mul_div_sat(
        quote.combined_profit, Q16_ONE,
        std::max<int64_t>(1, quote.base), saturation_count);
    quote.relief = relief_route;
    return quote;
}

int32_t NativeEconomyRuntime::net_export_price_for_lane(
        int32_t from_cell, int32_t to_cell, int32_t /*src_country*/,
        int32_t /*dst_country*/, int32_t good_id, int32_t dest_price,
        int32_t eta_q16, int64_t min_margin_bp, int64_t &sat) const {
    if (dest_price <= 0 || eta_q16 <= 0) return 0;
    const int64_t ref_base = mul_div_sat(dest_price, eta_q16, Q16_ONE, sat);
    if (ref_base <= 0) return 0;
    // Reuse make_trade_quote as the single source of truth for bilateral
    // tariffs, subsidies, transaction taxes, and iceberg delivery efficiency.
    const TradeQuote unit_quote = make_trade_quote(
        from_cell, to_cell, good_id, GOODS_SCALE,
        static_cast<int32_t>(std::min<int64_t>(ref_base, PRICE_NUMERIC_GUARD_MAX)),
        dest_price, false, sat, eta_q16);
    if (unit_quote.delivered_quantity <= 0 || unit_quote.retail <= 0) return 0;
    const int64_t total_transfers = saturating_add(
        saturating_add(unit_quote.import_transfer, unit_quote.export_transfer, sat),
        unit_quote.transaction_transfer, sat);
    const int64_t net_after_tax = saturating_sub(unit_quote.retail, total_transfers, sat);
    if (net_after_tax <= 0) return 0;
    const int64_t denom_bp = std::max<int64_t>(
        5000, saturating_add(10000, std::max<int64_t>(0, min_margin_bp), sat));
    const int64_t net_price = std::clamp<int64_t>(
        mul_div_sat(net_after_tax, 10000, denom_bp, sat),
        0, static_cast<int64_t>(PRICE_NUMERIC_GUARD_MAX));
    return static_cast<int32_t>(net_price);
}
