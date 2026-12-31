        OutputInvestmentSignal driver = driver_index >= 0
            ? output_signals[driver_index] : OutputInvestmentSignal{};
        int64_t shortage_q16 = driver.pressure_q16;
        int64_t utilization_q16 = driver.utilization_q16;
        int64_t driver_deficit = driver.deficit;
        // A merchant post sells no good: it has no marketable output, so the
        // market-signal gate and every output-derived gate below are blind to
        // it and rejected it unconditionally before this lane existed. Price
        // its owner seat from the market retail pool instead.
        const bool service_post = is_merchant_service_post(type);
        int64_t service_owner_income_per_day = 0;
        if (service_post) {
            service_owner_income_per_day = merchant_retail_owner_income_per_day(
                cell, std::max<int64_t>(1, type.owner_slots_per_building),
                std::max<int64_t>(1, type.owner_slots_per_building),
                _saturation_count, type_id);
        }
        // Shadow-derived demand is only a pricing/investment pressure
        // signal.  It must not by itself justify a normal greenfield or
        // expansion candidate, even when an incumbent has already left
        // output stock in the market.  Use only committed buyer evidence
        // for this gate; catch-up startup remains an explicit exception.
        bool driver_real_evidence = false;
        if (driver.good_id >= 0) {
            const int64_t output_index = market_store().index(
                market, driver.good_id);
            const int32_t signal = market_signal_index(cell, driver.good_id);
            const int64_t household_demand = output_index >= 0 &&
                    output_index < static_cast<int64_t>(
                        market_store().demand_ema.size())
                ? std::max<int64_t>(0, market_store().demand_ema[output_index]) : 0;
            const int64_t business_demand = signal >= 0 && signal <
                    static_cast<int32_t>(_market_signals.business_demand_ema.size())
                ? std::max<int64_t>(0, _market_signals.business_demand_ema[signal]) : 0;
            const int64_t withdrawal = signal >= 0 && signal <
                    static_cast<int32_t>(_market_signals.realized_withdrawal_ema.size())
                ? std::max<int64_t>(0, _market_signals.realized_withdrawal_ema[signal]) : 0;
            const int64_t epoch_real = signal >= 0 && signal <
                    static_cast<int32_t>(_epoch_desired_business_demand.size())
                ? std::max<int64_t>(0, _epoch_desired_business_demand[signal]) : 0;
            const int64_t epoch_substitute = signal >= 0 && signal <
                    static_cast<int32_t>(_epoch_substitute_business_demand.size())
                ? std::max<int64_t>(0, _epoch_substitute_business_demand[signal]) : 0;
            const int64_t epoch_funded = signal >= 0 && signal <
                    static_cast<int32_t>(_epoch_funded_business_demand.size())
                ? std::max<int64_t>(0, _epoch_funded_business_demand[signal]) : 0;
            const auto *shared_flow = shared_investment_flow(market, driver.good_id);
            const int64_t research = shared_flow
                ? epoch_procurement_demand_daily_for_market(market, driver.good_id)
                : epoch_procurement_demand_daily(cell, driver.good_id);
            const int64_t startup = std::max<int64_t>(
                startup_demand_for(cell, driver.good_id),
                remote_startup_demand_for(cell, driver.good_id));
            const int32_t flow = trade_flow_index(cell, driver.good_id, false);
            const int64_t exports = flow >= 0 && flow < static_cast<int32_t>(
                    _trade_flows.export_ema.size())
                ? std::max<int64_t>(0, _trade_flows.export_ema[flow]) : 0;
            // A priced Leontief shadow demand is a claim from a real
            // downstream shortage, not a speculative ranking signal.
            // Accept it as buyer evidence only for the first producer of
            // that input, and only once conduction has actually priced it.
            const int32_t boot_signal = market_signal_index(
                cell, driver.good_id);
            const bool derived_boot_evidence =
                greenfield && derived_startup_absorption_enabled() &&
                derived_price_conduction_enabled() && boot_signal >= 0 &&
                boot_signal < static_cast<int32_t>(
                    _epoch_derived_business_demand.size()) &&
                boot_signal < static_cast<int32_t>(
                    _epoch_derived_anchor_price.size()) &&
                _epoch_derived_business_demand[boot_signal] > 0 &&
                _epoch_derived_anchor_price[boot_signal] > 0;
            const bool shared_buyer = shared_flow &&
                (shared_flow->business > 0 || shared_flow->withdrawals > 0 ||
                 shared_flow->substitutes > 0 || shared_flow->exports > 0);
            driver_real_evidence = shared_buyer || household_demand > 0 || business_demand > 0 ||
                withdrawal > 0 || epoch_real > 0 || epoch_substitute > 0 ||
                epoch_funded > 0 ||
                research > 0 || startup > 0 || exports > 0 ||
                derived_boot_evidence;
        }
        const int32_t driver_signal = driver.good_id >= 0
            ? market_signal_index(cell, driver.good_id) : -1;
        const bool driver_shadow_only =
            driver_signal >= 0 && driver_signal < static_cast<int32_t>(
                _epoch_derived_business_demand.size()) &&
              _epoch_derived_business_demand[driver_signal] > 0 &&
              !driver_real_evidence;
        int64_t stealable = 0;
        int64_t challenger_unit_cost = 0;
        int64_t incumbent_unit_cost = 0;
        bool displaces_incumbents = false;
        if (diagnostic != nullptr) {
            diagnostic->shortage_q16 = shortage_q16;
            diagnostic->utilization_q16 = utilization_q16;
            diagnostic->driver_good_id = driver.good_id;
            diagnostic->driver_pressure_q16 = driver.pressure_q16;
            diagnostic->driver_utilization_q16 = driver.utilization_q16;
            diagnostic->driver_sellable = driver.sellable;
            diagnostic->driver_merchant_sold = driver.merchant_sold;
            diagnostic->driver_sell_through_q16 = driver.sell_through_q16;
            diagnostic->driver_discard_q16 = driver.discard_q16;
        }
        if (driver.good_id < 0 && !service_post) {
            ++_investment_market_signal_rejections;
            reject(INVESTMENT_REJECTION_MARKET_SIGNAL);
            continue;
        }
        if (driver_shadow_only) {
            ++_investment_market_signal_rejections;
            reject(INVESTMENT_REJECTION_MARKET_SIGNAL);
            continue;
        }
        if (service_post) {
            // A post is either staffed or it is not, so executable utilization
            // is full whenever the pool can pay a seat. The pool itself is the
            // demand evidence the goods lane would have taken from a shortage
            // signal, so the shortage branch below is satisfied by construction
            // and the climate/hard-input clamp is skipped for this lane.
            utilization_q16 = service_owner_income_per_day > 0 ? Q16_ONE : 0;
            shortage_q16 = utilization_q16;
            driver_deficit = service_owner_income_per_day;
            driver.deficit = driver_deficit;
            driver.pressure_q16 = shortage_q16;
            driver.utilization_q16 = utilization_q16;
        }
        if (!evaluate_building_conditions(type_id, cell)) {
            ++_building_investment_blocked_resources;
            reject(INVESTMENT_REJECTION_RESOURCE);
            continue;
        }
        bool resource_budget_ready = true;
        for (int32_t edge = 0; edge < type.resource_count; ++edge) {
            const ResourceAmount &item = _building_resources[
                type.resource_begin + edge];
            if (item.quantity <= 0) continue;
            const size_t resource_idx = static_cast<size_t>(
                item.resource_id) * _cell_count.get() + cell;
            const int64_t committed =
                investment_resource_committed(resource_idx);
            const int64_t effective_quantity =
                effective_resource_use_quantity(
                    cell, item.resource_id, item.quantity,
                    _saturation_count);
            if (effective_quantity <= 0) continue;
            if (item.mode == 1) {
                // Capacity edges claim standing habitat against reserve.
                // Include construction already committed to the same resource.
                const int64_t available =
                    available_resource_amount(item, cell);
                if (committed > available ||
                    effective_quantity > available - committed) {
                    resource_budget_ready = false;
                    break;
                }
                continue;
            }
            if (item.mode != 0) continue;
            if (_resource_safe_harvest_q16.get() <= 0) {
                const int64_t available =
                    available_resource_amount(item, cell);
                if (available <= 0 || committed > available ||
                    effective_quantity > available - committed) {
                    resource_budget_ready = false;
                    break;
                }
                continue;
            }
            int64_t daily_budget = 0;
            if (resource_is_renewable(item.resource_id)) {
                daily_budget = renewable_safe_harvest(
                    item.resource_id, cell);
            } else if (resource_idx <
                       resource_remaining_lanes().size()) {
                daily_budget = std::max<int64_t>(0,
                    resource_remaining_lanes()[resource_idx]) /
                    std::max<int64_t>(1, _resource_min_horizon_days.get());
            }
            if (committed > daily_budget ||
                effective_quantity > daily_budget - committed) {
                resource_budget_ready = false;
                break;
            }
        }
        if (!resource_budget_ready) {
            ++_building_investment_blocked_resources;
            reject(INVESTMENT_REJECTION_RESOURCE);
            continue;
        }
        const int32_t country_cost_factor = country >= 0 &&
                country < static_cast<int32_t>(
                    _epoch_country_construction_cost_factor_q16.size())
            ? _epoch_country_construction_cost_factor_q16[country] : Q16_ONE;
        ConstructionMaterialPlan material_plan;
        const bool materials_ready = plan_construction_materials(
            cell, type_id, 1, country_cost_factor, material_plan);
        const int32_t failed_material_group = material_plan.failed_group;
        if (!materials_ready) {
            // 缺货仍按完整材料账单评估利润/出资人；虚拟库存仅用于报价。
            std::vector<int64_t> quote_stock(_good_ids.size(),
                std::numeric_limits<int64_t>::max() / 4);
            if (!plan_construction_materials(cell, type_id, 1,
                    country_cost_factor, material_plan, nullptr, &quote_stock)) {
                reject(INVESTMENT_REJECTION_MATERIALS);
                continue;
            }
        }
        if (diagnostic != nullptr) {
            diagnostic->failed_material_group = materials_ready ? -1 : failed_material_group;
            diagnostic->selected_material_good_ids = material_plan.good_ids;
            diagnostic->selected_material_quantities = material_plan.quantities;
        }
        const int64_t construction_cost = material_plan.total_cost;
        // Capital-feasibility gate (see precomputation above): without an
        // affordable construction bundle this type can never find a
        // sponsor. required_capital >= construction_cost and transferable
        // funds <= raw funds make this an exact no-false-negative skip.
        if (construction_cost > 0 &&
            construction_cost > cell_max_sponsor_funds &&
            construction_cost > cell_credit_construction_cover) {
            ++_investment_gate_capital_type_skips;
            eligible_but_unfunded = true;
            reject(INVESTMENT_REJECTION_SPONSOR_CAPITAL);
            continue;
        }
        const int32_t target_output_factor_q16 =
            resolve_target_building_output_factor_q16(cell, type_id, -1);
        int64_t daily_input_cost = 0;
        int64_t daily_input_base_cost = 0;
        // Hard inputs may ceiling entry utilization. Soft tools add a capped
        // productivity bonus on top of 100% bare output when profitable.
        int64_t hard_input_coverage_bound_q16 = Q16_ONE;
        int64_t soft_bonus_sum_q16 = 0;
        // Value of one full daily recipe's outputs at the frozen local
        // prices (including target modifiers). Used for the optional-input
        // marginal value test.
        int64_t daily_output_value = 0;
        for (int32_t output_edge = 0;
             output_edge < type.output_count; ++output_edge) {
            const GoodAmount &output = _building_outputs[
                type.output_begin + output_edge];
            if (output.good_id < 0 || output.good_id >= market_store().good_count.get())
                continue;
            const int64_t price = std::max<int64_t>(0,
                market_store().price[market_store().index(
                    market, output.good_id)]);
            const int64_t target_qty = effective_building_output_quantity_at(
                cell, target_output_factor_q16, output.good_id, output.quantity,
                Q16_ONE, 1, _saturation_count);
            daily_output_value = saturating_add(daily_output_value,
                goods_cost(std::max<int64_t>(0, target_qty), price,
                    _saturation_count), _saturation_count);
        }
        for (int32_t i = 0; i < type.input_count; ++i) {
            const ProductionInput &input = _building_inputs[type.input_begin + i];
            int64_t best_price = std::numeric_limits<int64_t>::max();
            int64_t best_base_price = 0;
            int64_t best_coverage_q16 = -1;
            int64_t best_cold_cover = -1;
            int64_t best_physical_daily = 0;
            int32_t best_good_id = -1;
            bool best_is_monetary = false;
            for (int32_t c = input.candidate_begin;
                 c < input.candidate_begin + input.candidate_count; ++c) {
                const InputCandidate &candidate = _building_input_candidates[c];
                if (!good_input_candidate_available(cell, candidate.good_id, true)) continue;
                int64_t physical_daily = mul_div_sat(
                    input.quantity, Q16_ONE, candidate.efficiency_q16,
                    _saturation_count);
                if (mul_div_sat(physical_daily, candidate.efficiency_q16,
                                Q16_ONE, _saturation_count) < input.quantity) {
                    physical_daily = saturating_add(
                        physical_daily, 1, _saturation_count);
                }
                physical_daily = effective_production_input_quantity(
                    cell, candidate.good_id, physical_daily,
                    _saturation_count, target_output_factor_q16, type_id);
                const int64_t input_index = market_store().index(
                    market, candidate.good_id);
                const int32_t input_signal = market_signal_index(
                    cell, candidate.good_id);
                const int64_t reserved = input_signal >= 0 && input_signal <
                        static_cast<int32_t>(_production_input_reserve.size())
                    ? _production_input_reserve[input_signal] : 0;
                const int64_t free_stock = std::max<int64_t>(
                    0, market_store().stock[input_index] - reserved);
                // A new workshop can redirect future mine output only when
                // merchants can fund it. Already coined output is never stock.
                const int64_t face = monetary_face_value(candidate.good_id);
                const bool is_monetary_good = face > 0;
                const SharedInvestmentFlow *input_shared =
                    shared_investment_flow(market, candidate.good_id);
                int64_t offered = input_shared != nullptr
                    ? input_shared->supply
                    : (input_signal >= 0
                        ? _market_signals.offered_supply_ema[input_signal] : 0);
                int64_t base_unit_price = market_store().price[input_index];
                if (is_monetary_good) {
                    const int64_t factor = _good_merchant_buy_factor_q16[candidate.good_id];
                    if (factor > 0) {
                        base_unit_price = std::max(base_unit_price,
                            (face * Q16_ONE + factor - 1) / factor);
                        const int64_t affordable = mul_div_sat(investment_merchant_cash(cell),
                            GOODS_SCALE, base_unit_price, _saturation_count);
                        offered = std::min(offered, affordable / cell_elapsed_days(cell));
                    } else {
                        offered = 0;
                    }
                }
                const int64_t input_reserved_daily = shared_input_reserved(
                    market, candidate.good_id);
                const int64_t marginal_offered = std::max<int64_t>(
                    0, offered - input_reserved_daily);
                const int64_t effective_period_supply = saturating_add(
                    free_stock, saturating_mul(marginal_offered,
                        cell_elapsed_days(cell), _saturation_count),
                    _saturation_count);
                const int64_t required_period = saturating_mul(
                    physical_daily, cell_elapsed_days(cell), _saturation_count);
                const int64_t coverage_q16 = required_period > 0
                    ? std::min<int64_t>(Q16_ONE, mul_div_sat(
                        effective_period_supply, Q16_ONE, required_period,
                        _saturation_count)) : Q16_ONE;
                const int64_t cold_cover = is_monetary_good
                    ? (effective_period_supply > 0 ? Q16_ONE : 0)
                    : ((free_stock <= 0 && offered <= 0)
                        ? startup_producer_hard_input_cover_q16(
                            cell, candidate.good_id, _saturation_count)
                        : Q16_ONE);
                const TransactionQuote input_quote = quote_transaction(
                    cell, candidate.good_id, base_unit_price,
                    false, true, _saturation_count, GOODS_SCALE);
                const int64_t effective_price = input_quote.buyer_outlay;
                if (coverage_q16 > best_coverage_q16 ||
                    (coverage_q16 == best_coverage_q16 &&
                     cold_cover > best_cold_cover) ||
                    (coverage_q16 == best_coverage_q16 &&
                     cold_cover == best_cold_cover &&
                     effective_price < best_price)) {
                    best_coverage_q16 = coverage_q16;
                    best_cold_cover = cold_cover;
                    best_price = effective_price;
                    best_base_price = base_unit_price;
                    best_physical_daily = physical_daily;
                    best_good_id = candidate.good_id;
                    best_is_monetary = is_monetary_good;
                }
            }
            const int64_t required_q16 = std::clamp<int64_t>(
                input.required_q16, 0, Q16_ONE);
            // Soft inputs match production: missing every candidate is
            // zero bonus / zero bill, not a hard INPUT_CHAIN reject.
            // Hard-required edges with no priced SKU still fail the chain.
            if (best_price == std::numeric_limits<int64_t>::max()) {
                if (required_q16 >= Q16_ONE) {
                    daily_input_cost = std::numeric_limits<int64_t>::max();
                    break;
                }
                continue;
            }
            if (required_q16 >= Q16_ONE) {
                int64_t effective_coverage_q16 = std::clamp<int64_t>(
                    std::max<int64_t>(0, best_coverage_q16), 0, Q16_ONE);
                // Avoid deadlocking greenfield downstream plants (e.g. bricks_plant)
                // at 1-3% projected utilization solely because a locally expandable
                // upstream producer (e.g. clay_pit) has not yet scaled ahead of demand.
                // Only apply when the input already has non-zero local supply and a
                // viable local startup producer exists, capped at 50% entry utilization.
                if (greenfield && !best_is_monetary && best_good_id >= 0 &&
                    effective_coverage_q16 > 0 &&
                    effective_coverage_q16 < Q16_ONE / 2 &&
                    select_startup_producer(cell, best_good_id) >= 0) {
                    effective_coverage_q16 = Q16_ONE / 2;
                }
                hard_input_coverage_bound_q16 = std::min<int64_t>(
                    hard_input_coverage_bound_q16, effective_coverage_q16);
            } else if (required_q16 > 0) {
                // Soft inputs add a capped productivity bonus when purchased.
                const int64_t tooled_cost = goods_cost(
                    std::max<int64_t>(1, best_physical_daily), best_price,
                    _saturation_count);
                const int64_t marginal_bonus_q16 =
                    soft_input_marginal_bonus_q16(type, input);
                const int64_t marginal_output_value = mul_div_sat(
                    daily_output_value, marginal_bonus_q16, Q16_ONE,
                    _saturation_count);
                const bool buy_soft = tooled_cost > 0 &&
                    best_coverage_q16 > 0 &&
                    marginal_output_value > tooled_cost;
                if (buy_soft) {
                    daily_input_cost = saturating_add(daily_input_cost,
                        tooled_cost, _saturation_count);
                    daily_input_base_cost = saturating_add(
                        daily_input_base_cost,
                        goods_cost(std::max<int64_t>(1, best_physical_daily),
                            best_base_price, _saturation_count),
                        _saturation_count);
                    soft_bonus_sum_q16 = saturating_add(
                        soft_bonus_sum_q16,
                        mul_div_sat(marginal_bonus_q16,
                            std::clamp<int64_t>(best_coverage_q16, 0, Q16_ONE),
                            Q16_ONE, _saturation_count),
                        _saturation_count);
                }
                continue;
            }
            // Hard inputs bill their full coupled physical recipe quantity;
            // utilization scales the period bill later.
            const int64_t bill_quantity = best_physical_daily;
            daily_input_cost = saturating_add(daily_input_cost,
                goods_cost(bill_quantity, best_price, _saturation_count),
                _saturation_count);
            daily_input_base_cost = saturating_add(
                daily_input_base_cost, goods_cost(bill_quantity, best_base_price, _saturation_count), _saturation_count);
        }
        const int64_t soft_efficiency_q16 =
            clamp_soft_productivity_bonus_q16(type, soft_bonus_sum_q16);
        if (daily_input_cost == std::numeric_limits<int64_t>::max()) {
            // A hard production input shortage must still expose the
            // construction BOM.  Otherwise a producer such as the
            // knapping workshop is rejected before the material pass and
            // its flint/log demand never reaches the upstream producer.
            // The reserve update is monotonic, so repeated review passes
            // do not multiply the same demand.
            record_investment_material_demand(cell, type_id, 1,
                country_cost_factor);
            reject(INVESTMENT_REJECTION_INPUT_CHAIN);
            continue;
        }
