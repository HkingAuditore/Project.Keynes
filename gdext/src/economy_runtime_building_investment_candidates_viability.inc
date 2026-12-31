        int64_t daily_wages = 0;
        for (int32_t r = 0; r < type.employee_count; ++r) {
            const JobRole &role = _building_employee_roles[type.employee_begin + r];
            const int32_t signal = labor_signal_index(cell, role.profession_id);
            const int64_t living_floor = signal >= 0
                ? std::max(_labor_signals.base_living_cost[signal],
                    _labor_signals.role_living_cost[signal]) : 0;
            const int64_t market_quote = signal >= 0 && signal <
                    static_cast<int32_t>(_labor_signals.contract_wage_ema.size())
                ? std::max(_labor_signals.contract_wage_ema[signal],
                    _labor_signals.paid_wage_ema[signal]) : 0;
            const int64_t dynamic_wage = std::max(living_floor, market_quote);
            daily_wages = saturating_add(daily_wages, saturating_mul(
                role.slots_per_building, dynamic_wage,
                _saturation_count), _saturation_count);
        }
        const int64_t daily_maintenance = daily_maintenance_cost_for_type(
            cell, type, _saturation_count);
        if (daily_maintenance == std::numeric_limits<int64_t>::max()) {
            reject(INVESTMENT_REJECTION_INPUT_CHAIN);
            continue;
        }
        const int64_t nameplate_output = std::max<int64_t>(
            0, driver.nameplate_output);
        // Include representative owner livelihood in challenger unit cost so
        // self-employed (0-employee) buildings and employer buildings compete
        // on the same full economic cost basis as settled incumbents.
        int64_t challenger_owner_livelihood = 0;
        const int32_t owner_signal = labor_signal_index(
            cell, type.owner_profession_id);
        if (owner_signal >= 0) {
            const int64_t owner_living_floor = std::max(
                _labor_signals.base_living_cost[owner_signal],
                _labor_signals.role_living_cost[owner_signal]);
            challenger_owner_livelihood = saturating_mul(
                owner_opportunity.cost(type.owner_profession_id, owner_living_floor),
                std::max<int64_t>(1, type.owner_slots_per_building),
                _saturation_count);
        } else if (existing != nullptr && existing->representative_group >= 0 &&
                   existing->representative_group <
                       static_cast<int32_t>(building_count())) {
            const auto rep = building_view(static_cast<size_t>(
                existing->representative_group));
            challenger_owner_livelihood = saturating_mul(
                owner_opportunity.cost(type.owner_profession_id,
                    investment_living_cost(rep.owner_signature_id, _saturation_count)),
                std::max<int64_t>(1, type.owner_slots_per_building),
                _saturation_count);
        }
        const int64_t climate_capacity_q16 = production_climate_capacity_q16(
            type, cell, nullptr, nullptr, _saturation_count);
        // Quote at physically executable scale. The owner still needs a full
        // livelihood when climate or hard inputs cap the operating share.
        const int64_t physical = std::min(climate_capacity_q16, hard_input_coverage_bound_q16);
        const int64_t executable_output = mul_div_sat(
            mul_div_sat(nameplate_output, physical, Q16_ONE, _saturation_count),
            soft_efficiency_q16, Q16_ONE, _saturation_count);
        const int64_t variable = saturating_add(
            saturating_add(daily_input_cost, daily_wages, _saturation_count),
            daily_maintenance, _saturation_count);
        const int64_t full_operating_cost = saturating_add(
            mul_div_sat(variable, physical, Q16_ONE, _saturation_count),
            challenger_owner_livelihood, _saturation_count);
        const int64_t allocated_driver_cost = driver_index >= 0
            ? allocated_output_operating_cost(
                type, driver_index, full_operating_cost, _saturation_count)
            : 0;
        challenger_unit_cost = executable_output > 0
            ? mul_div_sat(allocated_driver_cost, GOODS_SCALE,
                executable_output, _saturation_count)
            : 0;
        const auto compete = [&](int32_t incumbent_type, int64_t unit_cost, int64_t offered) {
            if (incumbent_type == type_id || unit_cost <= challenger_unit_cost ||
                offered <= 0 || challenger_unit_cost <= 0) return;
            const int64_t advantage = mul_div_sat(unit_cost - challenger_unit_cost,
                Q16_ONE, unit_cost, _saturation_count);
            const int32_t share = investment_competition::share_q16(advantage,
                _investment_displacement_min_advantage_q16,
                _investment_displacement_thresholds_q16, _investment_displacement_shares_q16);
            if (share <= 0) return;
            const int64_t amount = mul_div_sat(offered, share, Q16_ONE, _saturation_count);
            if (amount <= 0) return;
            stealable = saturating_add(stealable, amount, _saturation_count);
            // Rank against the costliest producer whose sales can be won first.
            incumbent_unit_cost = std::max(incumbent_unit_cost, unit_cost);
        };
        if (driver.good_id >= 0 && shared_market) {
            const auto *flow = shared_investment_flow(market, driver.good_id);
            if (flow) for (const auto &lane : flow->competitors) {
                if (lane.quantity > 0)
                    compete(lane.type_id, lane.weighted_cost / lane.quantity, lane.quantity);
            }
        } else if (driver.good_id >= 0) {
            const auto first = std::lower_bound(incumbent_lanes.begin(), incumbent_lanes.end(),
                driver.good_id, [](const auto &lane, int32_t good) { return lane.good_id < good; });
            for (auto it = first; it != incumbent_lanes.end() && it->good_id == driver.good_id; ++it)
                compete(it->type_id, it->unit_cost, it->daily_offered);
        }
        stealable = investment_competition::unreserved(stealable, driver.excess_reserved);
        if (stealable > 0) ++_investment_displacement_type_evaluations;
        // Same-type seat expansion: when local incumbents are already
        // staffed and strongly profitable, allow a catch-up-sized quote so
        // sponsors can buy an owner seat (profession change) even if the
        // market gap is closed. Losing industries stay out via margin.
        bool profitable_incumbent_seat_expansion = false;
        if (existing != nullptr && existing->active_count > 0 &&
            existing->filled_owner >= existing->owner_required &&
            existing->representative_group >= 0 &&
            existing->representative_group < static_cast<int32_t>(
                building_count())) {
            const auto incumbent = building_view(static_cast<size_t>(
                existing->representative_group));
            profitable_incumbent_seat_expansion =
                incumbent.last_output > 0 &&
                incumbent.realized_profit_margin_q16 >= Q16_ONE / 4;
        }
        if (stealable > 0 && nameplate_output > 0) {
            driver_deficit = saturating_add(driver_deficit, stealable, _saturation_count);
            utilization_q16 = std::clamp<int64_t>(mul_div_sat(
                driver_deficit, Q16_ONE, nameplate_output, _saturation_count), 0, Q16_ONE);
            shortage_q16 = std::max(shortage_q16, std::min<int64_t>(Q16_ONE,
                mul_div_sat(driver_deficit, Q16_ONE, std::max<int64_t>(1, driver.demand),
                    _saturation_count)));
            driver.deficit = driver_deficit;
            driver.pressure_q16 = shortage_q16;
            driver.utilization_q16 = utilization_q16;
            // Challenger absorption is capped by its verified demand, never
            // by the incumbent's historic sell-through.
            driver.sellable = 0;
            displaces_incumbents = true;
            output_signals[driver_index] = driver;
        }
        if (driver_deficit > 0 && utilization_q16 > 0) {
            // Both organic and replacement sales still pass physical and capital checks.
        } else if (nameplate_output > 0 && profitable_incumbent_seat_expansion) {
            // Only genuinely profitable, producing incumbents may add a small
            // owner-seat expansion when organic market gap is zero; unemployment
            // alone must not fabricate synthetic product demand on saturated goods.
            utilization_q16 = std::max<int64_t>(
                utilization_q16, Q16_ONE / 6);
            shortage_q16 = std::max<int64_t>(
                shortage_q16, Q16_ONE / 8);
            if (driver_deficit <= 0) {
                driver_deficit = mul_div_sat(
                    nameplate_output, utilization_q16, Q16_ONE,
                    _saturation_count);
                driver.deficit = driver_deficit;
                if (driver_index >= 0 &&
                    driver_index < static_cast<int32_t>(
                        output_signals.size())) {
                    output_signals[driver_index].deficit = driver_deficit;
                }
            }
            driver.utilization_q16 = utilization_q16;
            driver.pressure_q16 = shortage_q16;
        } else {
            reject(INVESTMENT_REJECTION_NO_COST_ADVANTAGE);
            if (diagnostic != nullptr) {
                diagnostic->stealable = stealable;
                diagnostic->challenger_unit_cost = challenger_unit_cost;
                diagnostic->incumbent_unit_cost = incumbent_unit_cost;
            }
            continue;
        }
        int64_t revealed_util_q16 = 0;
        if (existing != nullptr && existing->active_count > 0 &&
            existing->sum_last_output > 0) {
            int64_t recipe_qty = 0;
            for (int32_t i = 0; i < type.output_count; ++i) {
                recipe_qty = saturating_add(recipe_qty,
                    std::max<int64_t>(0,
                        _building_outputs[type.output_begin + i].quantity),
                    _saturation_count);
            }
            const int64_t nameplate = saturating_mul(
                saturating_mul(existing->active_count, recipe_qty,
                    _saturation_count),
                std::max<int64_t>(1, _epoch_days.get()), _saturation_count);
            if (recipe_qty > 0 && nameplate > 0) {
                revealed_util_q16 = std::clamp<int64_t>(mul_div_sat(
                    existing->sum_last_output, Q16_ONE, nameplate,
                    _saturation_count), 0, Q16_ONE);
            }
        }
        // Market/climate and hard-input stock may still bind expansion.
        // Soft-tool coverage lowers throughput via soft_efficiency below,
        // and must not undercut the executable intensity incumbents already
        // revealed in this cell.
        if (!service_post) {
            utilization_q16 = std::min(utilization_q16, climate_capacity_q16);
            if (revealed_util_q16 > 0) {
                utilization_q16 = std::min(utilization_q16,
                    std::max(hard_input_coverage_bound_q16, revealed_util_q16));
            } else {
                utilization_q16 = std::min(utilization_q16,
                    hard_input_coverage_bound_q16);
            }
        }
        if (utilization_q16 <= 0) {
            // Preserve upstream construction pressure even when the
            // first executable utilization is currently zero.  This is
            // needed for hard-input bootstrap chains whose producer must
            // be built before utilization can become positive.
            record_investment_material_demand(cell, type_id, 1,
                country_cost_factor);
            reject(INVESTMENT_REJECTION_INPUT_CHAIN);
            continue;
        }
        const int64_t throughput_q16 = mul_div_sat(
            utilization_q16, soft_efficiency_q16, Q16_ONE, _saturation_count);
        if (diagnostic != nullptr) {
            diagnostic->shortage_q16 = shortage_q16;
            diagnostic->utilization_q16 = throughput_q16;
            diagnostic->driver_pressure_q16 = driver.pressure_q16;
            diagnostic->driver_utilization_q16 = driver.utilization_q16;
            diagnostic->stealable = stealable;
            diagnostic->challenger_unit_cost = challenger_unit_cost;
            diagnostic->incumbent_unit_cost = incumbent_unit_cost;
        }
        const int64_t quoted_maint_scale_q16 = service_post
            ? Q16_ONE
            : maintenance_utilization_scale_q16(utilization_q16);
        int64_t quoted_daily_variable_cost = saturating_add(
            mul_div_sat(saturating_add(daily_input_cost, daily_wages, _saturation_count),
                utilization_q16, Q16_ONE, _saturation_count),
            mul_div_sat(daily_maintenance, quoted_maint_scale_q16, Q16_ONE,
                _saturation_count),
            _saturation_count);
        const int64_t owner_startup_days =
            type.owner_profession_id >= 0 && type.owner_profession_id <
                    static_cast<int32_t>(_profession_startup_capital_days.size())
                ? std::max<int64_t>(0, _profession_startup_capital_days[
                    static_cast<size_t>(type.owner_profession_id)])
                : 30;
