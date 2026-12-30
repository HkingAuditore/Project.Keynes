#include "economy_runtime_building_construction_includes.inc"

namespace pk {

using namespace godot;

bool NativeEconomyRuntime::plan_construction_materials(
        int32_t cell, int32_t type_id, int64_t count, int32_t cost_factor_q16,
        ConstructionMaterialPlan &plan,
        const std::vector<int64_t> *additional_stock,
        std::vector<int64_t> *stock_inout,
        bool split_candidates, bool forecast_missing) const {
    plan = ConstructionMaterialPlan{};
    if (cell < 0 || cell >= _cell_count.get() || type_id < 0 ||
        type_id >= static_cast<int32_t>(_building_types.size()) || count <= 0 ||
        _building_construction_candidate_offsets.size() !=
            _building_construction_goods.size() + 1) {
        return false;
    }
    const int32_t market = market_store().cell_to_market[cell];
    if (market < 0 || market >= market_store().market_count.get()) return false;
    int64_t sat = 0;
    const BuildingType &type = _building_types[type_id];
    if (type.construction_begin < 0 || type.construction_count < 0 ||
        type.construction_begin + type.construction_count >
            static_cast<int32_t>(_building_construction_goods.size())) return false;

    std::vector<int64_t> local_stock;
    std::vector<int64_t> *virtual_stock = stock_inout;
    if (virtual_stock == nullptr) {
        local_stock.assign(_good_ids.size(), 0);
        for (int32_t good = 0; good < market_store().good_count.get(); ++good) {
            local_stock[static_cast<size_t>(good)] = std::max<int64_t>(0,
                market_store().stock[market_store().index(market, good)]);
        }
        if (additional_stock != nullptr) {
            for (size_t good = 0; good < local_stock.size() &&
                 good < additional_stock->size(); ++good) {
                local_stock[good] = std::max<int64_t>(0, saturating_add(
                    local_stock[good], (*additional_stock)[good], sat));
            }
        }
        virtual_stock = &local_stock;
    } else if (virtual_stock->size() < _good_ids.size()) {
        virtual_stock->resize(_good_ids.size(), 0);
    }
    // A construction plan is allowed to consume goods that are already on
    // the source market (or are carried in additional/reserved stock).  The
    // previous gate only consulted good_market_available(), which describes
    // current production/technology reachability.  That made an occupied
    // market lane with a positive shelf stock look unavailable whenever the
    // good had no producer signal in the current epoch.
    auto construction_candidate_available = [&](int32_t good_id) {
        if (good_id < 0 || good_id >= static_cast<int32_t>(virtual_stock->size()))
            return false;
        if ((*virtual_stock)[static_cast<size_t>(good_id)] > 0)
            return true;
        return good_input_candidate_available(cell, good_id, _epoch_active);
    };
    auto add_selection = [&](int32_t good, int64_t quantity) {
        for (size_t index = 0; index < plan.good_ids.size(); ++index) {
            if (plan.good_ids[index] == good) {
                plan.quantities[index] = saturating_add(
                    plan.quantities[index], quantity, sat);
                return;
            }
        }
        plan.good_ids.push_back(good);
        plan.quantities.push_back(quantity);
    };
    GoodsBill construction_bill;
    const int32_t cost_factor = std::max<int32_t>(1, cost_factor_q16);
    for (int64_t unit = 0; unit < count; ++unit) {
        for (int32_t group_index = 0; group_index < type.construction_count;
             ++group_index) {
            const int32_t group = type.construction_begin + group_index;
            const GoodAmount &preferred = _building_construction_goods[group];
            const int32_t candidate_begin =
                _building_construction_candidate_offsets[group];
            const int32_t candidate_end =
                _building_construction_candidate_offsets[group + 1];
            const int64_t required = std::max<int64_t>(1, mul_div_sat(
                preferred.quantity, cost_factor, Q16_ONE, sat));
            if (split_candidates) {
                int64_t remaining = required;
                for (int32_t pass = 0; pass < 2 && remaining > 0; ++pass) {
                    for (int32_t candidate_index = candidate_begin;
                         candidate_index < candidate_end && remaining > 0;
                         ++candidate_index) {
                        const ConstructionCandidate &candidate =
                            _building_construction_candidates[candidate_index];
                        const bool preferred_candidate = candidate.good_id ==
                            preferred.good_id;
                        if ((pass == 0) != preferred_candidate ||
                            candidate.good_id < 0 || candidate.good_id >=
                                static_cast<int32_t>(virtual_stock->size()) ||
                            !construction_candidate_available(candidate.good_id)) {
                            continue;
                        }
                        const int32_t efficiency = std::max<int32_t>(
                            1, candidate.efficiency_q16);
                        int64_t physical_needed = mul_div_sat(
                            remaining, Q16_ONE, efficiency, sat);
                        if (mul_div_sat(physical_needed, efficiency,
                                Q16_ONE, sat) < remaining) {
                            physical_needed = saturating_add(
                                physical_needed, 1, sat);
                        }
                        const int64_t available = std::max<int64_t>(0,
                            (*virtual_stock)[static_cast<size_t>(candidate.good_id)]);
                        const int64_t physical = std::min(
                            available, physical_needed);
                        if (physical <= 0) continue;
                        (*virtual_stock)[static_cast<size_t>(candidate.good_id)] -=
                            physical;
                        add_selection(candidate.good_id, physical);
                        const int64_t price = market_store().price[market_store().index(
                            market, candidate.good_id)];
                        plan.total_cost = saturating_add(plan.total_cost,
                            construction_bill.add(physical, price, sat), sat);
                        const int64_t credited = mul_div_sat(
                            physical, efficiency, Q16_ONE, sat);
                        remaining = std::max<int64_t>(0,
                            remaining - std::min(remaining, credited));
                    }
                }
                if (remaining > 0) {
                    if (forecast_missing) {
                        // Choose one reachable substitute for the residual,
                        // after spending the real stock of every candidate.
                        // This is a read-only target bill, never a BUILD.
                        for (int32_t pass = 0; pass < 2 && remaining > 0; ++pass) {
                            for (int32_t c = candidate_begin; c < candidate_end; ++c) {
                                const ConstructionCandidate &candidate =
                                    _building_construction_candidates[c];
                                if ((pass == 0) != (candidate.good_id == preferred.good_id) ||
                                    !construction_candidate_available(candidate.good_id)) continue;
                                const int32_t efficiency = std::max(1, candidate.efficiency_q16);
                                int64_t physical = mul_div_sat(remaining, Q16_ONE, efficiency, sat);
                                if (mul_div_sat(physical, efficiency, Q16_ONE, sat) < remaining)
                                    physical = saturating_add(physical, 1, sat);
                                add_selection(candidate.good_id, physical);
                                remaining = 0;
                                break;
                            }
                        }
                    }
                }
                if (remaining > 0) {
                    plan.failed_group = group_index;
                    return false;
                }
                continue;
            }
            int32_t selected_good = -1;
            int64_t selected_quantity = 0;
            int64_t selected_cost = std::numeric_limits<int64_t>::max();
            bool selected_real_stocked = false;
            // Treasury projections supply exact remaining stock, including national stores.
            const bool virtual_quote_mode = stock_inout != nullptr && additional_stock == nullptr;
            for (int32_t candidate_index = candidate_begin;
                 candidate_index < candidate_end; ++candidate_index) {
                const ConstructionCandidate &candidate =
                    _building_construction_candidates[candidate_index];
                if (!construction_candidate_available(candidate.good_id)) continue;
                int64_t physical = mul_div_sat(required, Q16_ONE,
                    std::max<int32_t>(1, candidate.efficiency_q16),
                    sat);
                if (mul_div_sat(physical,
                        std::max<int32_t>(1, candidate.efficiency_q16),
                        Q16_ONE, sat) < required) {
                    physical = saturating_add(physical, 1,
                        sat);
                }
                if (candidate.good_id < 0 || candidate.good_id >=
                        static_cast<int32_t>(virtual_stock->size()) ||
                    (*virtual_stock)[static_cast<size_t>(candidate.good_id)] <
                        physical) {
                    continue;
                }
                // In virtual quote mode (e.g. infinite quote_stock when
                // materials are missing), prefer substitutes that actually have
                // sufficient real market stock so a floor-priced scarce good
                // does not crowd into substitutable groups and inflate its
                // shortage.
                const bool real_stocked = !virtual_quote_mode ||
                    market_store().stock[market_store().index(
                        market, candidate.good_id)] >= physical;
                const int64_t price = market_store().price[market_store().index(
                    market, candidate.good_id)];
                const int64_t effective_cost = goods_cost(physical, price, sat);
                const bool preferred_candidate = candidate.good_id ==
                    preferred.good_id;
                const bool selected_preferred = selected_good == preferred.good_id;
                const bool better_stock = real_stocked != selected_real_stocked
                    ? real_stocked : false;
                const bool same_stock = real_stocked == selected_real_stocked;
                if (selected_good < 0 || better_stock ||
                    (same_stock && (effective_cost < selected_cost ||
                    (effective_cost == selected_cost &&
                     (preferred_candidate != selected_preferred
                          ? preferred_candidate
                          : candidate.good_id < selected_good))))) {
                    selected_good = candidate.good_id;
                    selected_quantity = physical;
                    selected_cost = effective_cost;
                    selected_real_stocked = real_stocked;
                }
            }
            if (selected_good < 0) {
                plan.failed_group = group_index;
                return false;
            }
            (*virtual_stock)[static_cast<size_t>(selected_good)] -=
                selected_quantity;
            add_selection(selected_good, selected_quantity);
            plan.total_cost = saturating_add(plan.total_cost,
                construction_bill.add(selected_quantity,
                    market_store().price[market_store().index(market, selected_good)], sat), sat);
        }
    }
    plan.feasible = true;
    return true;
}

void NativeEconomyRuntime::stage_construction_receipt(
        const Command &cmd, bool ok, const char *code, int64_t cash_paid,
        int64_t treasury_goods_used, int64_t market_goods_used, const char *step) {
    _worker_command_inbox->construction_revision.fetch_add(1, std::memory_order_release);
    const int64_t requested = cmd.civil_demolition() ? cmd.civil_demolition_count() : cmd.i64_0;
    _staging_construction_receipts.push_back({0, cmd.sequence,
        cmd.effective_day, _current_day.get(), cmd.target_handle, cmd.i32_0,
        cmd.i32_1, ok, code == nullptr ? "command_rejected" : code,
        cash_paid, treasury_goods_used, market_goods_used, cmd.military_construction(),
        cmd.opcode == COMMAND_TREASURY_SPONSORED_DEMOLISH, step, requested, ok ? requested : 0});
}

bool NativeEconomyRuntime::apply_build_command(const Command &cmd, int32_t owner_slot,
                                                std::string &error,
                                                bool allow_obsolete_tier) {
    const int32_t cell = cmd.i32_0;
    const int32_t type_id = cmd.i32_1;
    const int64_t count = cmd.i64_0;
    if (cell < 0 || cell >= _cell_count.get() || type_id < 0 ||
        type_id >= static_cast<int32_t>(_building_types.size()) || count <= 0 ||
        population_store().page_cell[owner_slot / COHORT_PAGE_SIZE] != cell) {
        _last_building_rejection_reason = "building_target_invalid";
        ++_rejected_commands;
        return true;
    }
    const int32_t owner_signature = static_cast<int32_t>(population_store().signature_id[owner_slot]);
    const BuildingType &type = _building_types[type_id];
    if (!building_available(cell, type_id, true)) {
        _last_building_rejection_reason = "building_technology_locked";
        ++_rejected_commands;
        return true;
    }
    if (!allow_obsolete_tier && !building_constructible(cell, type_id, true)) {
        _last_building_rejection_reason = "building_tier_obsolete_for_construction";
        ++_rejected_commands;
        return true;
    }
    if (_signatures[owner_signature].profession_id != type.owner_profession_id) {
        _last_building_rejection_reason = "building_owner_profession_mismatch";
        ++_rejected_commands;
        return true;
    }
    if (!evaluate_building_conditions(type_id, cell)) {
        _last_building_rejection_reason = "building_conditions_failed";
        ++_rejected_commands;
        return true;
    }
    const int32_t market = market_store().cell_to_market[cell];
    const int32_t country_slot = cell < static_cast<int32_t>(
            _epoch_cell_country.size()) ? _epoch_cell_country[cell] : -1;
    const int32_t construction_cost_factor = country_slot >= 0 &&
            country_slot < static_cast<int32_t>(
                _epoch_country_construction_cost_factor_q16.size())
        ? _epoch_country_construction_cost_factor_q16[country_slot] : Q16_ONE;
    const int32_t construction_time_factor = country_slot >= 0 &&
            country_slot < static_cast<int32_t>(
                _epoch_country_construction_time_factor_q16.size())
        ? _epoch_country_construction_time_factor_q16[country_slot] : Q16_ONE;
    const int32_t effective_construction_days = type.construction_days <= 0 ? 0 :
        std::max<int32_t>(1, static_cast<int32_t>(mul_div_sat(
            type.construction_days, construction_time_factor,
            Q16_ONE, _saturation_count)));
    ConstructionMaterialPlan material_plan;
    if (!plan_construction_materials(cell, type_id, count,
                                     construction_cost_factor, material_plan)) {
        if (material_plan.failed_group >= 0 &&
            material_plan.failed_group < type.construction_count) {
            const int32_t bom = type.construction_begin + material_plan.failed_group;
            const GoodAmount &preferred = _building_construction_goods[bom];
            const int64_t required = std::max<int64_t>(1, mul_div_sat(
                preferred.quantity, std::max<int32_t>(1, construction_cost_factor),
                Q16_ONE, _saturation_count));
            int32_t resolved_good = -1;
            int64_t resolved_qty = 0;
            if (resolve_construction_group_material(
                    cell, bom, required, true, resolved_good, resolved_qty)) {
                const int64_t total_qty = saturating_mul(
                    resolved_qty, count, _saturation_count);
                const int32_t signal = ensure_market_signal_index(
                    cell, resolved_good);
                if (signal >= 0 && signal < static_cast<int32_t>(
                        _epoch_desired_business_demand.size())) {
                    _epoch_desired_business_demand[signal] = saturating_add(
                        _epoch_desired_business_demand[signal],
                        total_qty, _saturation_count);
                }
                if (signal >= 0 && signal < static_cast<int32_t>(
                        _epoch_business_shortfall.size())) {
                    const int64_t stock = std::max<int64_t>(
                        0, market_store().stock[market_store().index(market, resolved_good)]);
                    const int64_t missing_qty = std::max<int64_t>(0, total_qty - stock);
                    const int64_t unit_price = std::max<int64_t>(
                        1, market_store().price[market_store().index(market, resolved_good)]);
                    const int64_t owner_funds = owner_slot >= 0
                        ? std::max<int64_t>(0, population_store().funds[owner_slot]) : 0;
                    const int64_t affordable_qty = mul_div_sat(
                        owner_funds, GOODS_SCALE, unit_price, _saturation_count);
                    const int64_t funded_shortfall = std::min<int64_t>(missing_qty, affordable_qty);
                    if (funded_shortfall > 0) {
                        _epoch_business_shortfall[signal] = saturating_add(
                            _epoch_business_shortfall[signal],
                            funded_shortfall, _saturation_count);
                    }
                }
                if (signal >= 0 && signal < static_cast<int32_t>(
                        _construction_material_reserve.size())) {
                    _construction_material_reserve[signal] = std::max(
                        _construction_material_reserve[signal],
                        total_qty);
                }
            }
        }
        _last_building_rejection_reason = "building_construction_stock_insufficient";
        ++_rejected_commands;
        return true;
    }
    const int64_t total_cost = material_plan.total_cost;
    int64_t construction_debt_principal = 0;
    int64_t construction_debt_premium = 0;
    const int64_t owner_funds_before = population_store().funds[owner_slot];
    if (owner_funds_before < 0) {
        _last_building_rejection_reason = "building_owner_funds_insufficient";
        ++_rejected_commands;
        return true;
    }
    const int64_t funding_gap = std::max<int64_t>(0, total_cost - owner_funds_before);
    if (funding_gap > 0) {
        const bool cached_investment_credit =
            _investment_merchant_cash_by_cell.size() ==
                static_cast<size_t>(_cell_count.get()) &&
            _investment_outstanding_credit_by_cell.size() ==
                static_cast<size_t>(_cell_count.get()) &&
            static_cast<size_t>(cell) <
                _investment_cell_finance_stamp.size() &&
            _investment_cell_finance_stamp[cell] ==
                _investment_scratch_generation;
        const bool use_market_pool =
            market >= 0 &&
            static_cast<size_t>(market + 1) < _market_merchant_offsets.size() &&
            _market_merchant_offsets[static_cast<size_t>(market + 1)] >
                _market_merchant_offsets[static_cast<size_t>(market)];
        const std::vector<int32_t> &credit_slots =
            use_market_pool ? _market_merchant_slots : _merchant_slots;
        const int32_t credit_begin = use_market_pool
            ? _market_merchant_offsets[static_cast<size_t>(market)]
            : _merchant_offsets[cell];
        const int32_t credit_end = use_market_pool
            ? _market_merchant_offsets[static_cast<size_t>(market + 1)]
            : _merchant_offsets[cell + 1];
        // Match debit_local_merchants(..., owner_slot): never borrow from the
        // owner cohort itself, otherwise debiting owner_slot before adding
        // funding_gap leaves owner funds short of total_cost.
        int64_t merchant_cash = 0;
        for (int32_t k = credit_begin; k < credit_end; ++k) {
            const int32_t slot = credit_slots[static_cast<size_t>(k)];
            if (slot == owner_slot) continue;
            merchant_cash = saturating_add(merchant_cash,
                std::max<int64_t>(0, population_store().funds[slot]),
                _saturation_count);
        }
        int64_t outstanding = cached_investment_credit
            ? investment_outstanding_credit(cell) : 0;
        if (!cached_investment_credit) {
            for (size_t pk_row = 0; pk_row < building_count(); ++pk_row) {
                const auto group = building_view(pk_row);
                if (group.cell == cell) outstanding = saturating_add(
                    outstanding,
                    std::max<int64_t>(0, group.merchant_debt_principal),
                    _saturation_count);
            }
            for (const auto pending : pending_construction()) {
                if (pending.cell == cell) outstanding = saturating_add(
                    outstanding,
                    std::max<int64_t>(
                        0, pending.merchant_debt_principal),
                    _saturation_count);
            }
        }
        const int64_t exposure = mul_div_sat(
            merchant_cash, _merchant_credit_exposure_q16.get(),
            Q16_ONE, _saturation_count);
        const int64_t reserve = mul_div_sat(
            merchant_cash, _merchant_procurement_cash_reserve_q16.get(),
            Q16_ONE, _saturation_count);
        const int64_t available = std::max<int64_t>(0, std::min(
            exposure - std::min(exposure, outstanding),
            merchant_cash - std::min(merchant_cash, reserve)));
        if (_merchant_credit_runtime_mode.get() != 2 || funding_gap > available ||
            debit_local_merchants(cell, funding_gap, CASHFLOW_MERCHANT_BUSINESS,
                                  &_saturation_count, owner_slot) != funding_gap) {
            _last_building_rejection_reason = "building_owner_funds_insufficient";
            ++_rejected_commands;
            return true;
        }
        touch_accounting_slot(owner_slot);
        population_store().funds.write_scalar(owner_slot, saturating_add(
            population_store().funds[owner_slot], funding_gap, _saturation_count), market_mutation_sink());
        trace_record_cashflow(cell, population_store().handle_for_slot(owner_slot),
                              CASHFLOW_OTHER, funding_gap, 0);
        construction_debt_principal = funding_gap;
        construction_debt_premium = saturating_add(saturating_mul(
            funding_gap, _merchant_credit_premium_q16.get(), _saturation_count),
            Q16_ONE - 1, _saturation_count) / Q16_ONE;
        if (cached_investment_credit) {
            _investment_outstanding_credit_by_cell[cell] =
                saturating_add(
                    _investment_outstanding_credit_by_cell[cell],
                    funding_gap, _saturation_count);
        }
        _merchant_credit_drawn = saturating_add(
            _merchant_credit_drawn, funding_gap, _saturation_count);
        if (cell >= 0 && cell < static_cast<int32_t>(
                _merchant_credit_drawn_by_cell.size())) {
            _merchant_credit_drawn_by_cell[cell] = saturating_add(
                _merchant_credit_drawn_by_cell[cell], funding_gap,
                _saturation_count);
        }
    }
    return commit_preflighted_build_command(
        cmd, owner_slot, material_plan, effective_construction_days,
        construction_debt_principal, construction_debt_premium, funding_gap,
        error);
}

void NativeEconomyRuntime::record_construction_fatal_row(int32_t cell,
        int32_t type_id, int64_t allocated_count, int64_t total_cost,
        int32_t owner_slot, int64_t owner_funds, int64_t funding_gap,
        int64_t debt_principal, bool material_feasible, int32_t good_count,
        int32_t first_good_id, int64_t first_required, int64_t first_stock,
        const char *reason) {
    ConstructionFatalRow &row = _construction_fatal_row;
    row = ConstructionFatalRow{};
    row.valid = true;
    row.cell = cell;
    row.type_id = type_id;
    row.allocated_count = allocated_count;
    row.total_cost = total_cost;
    row.owner_slot = owner_slot;
    row.owner_funds = owner_funds;
    row.funding_gap = funding_gap;
    row.debt_principal = debt_principal;
    row.material_feasible = material_feasible;
    row.good_count = good_count;
    row.first_good_id = first_good_id;
    row.first_required = first_required;
    row.first_stock = first_stock;
    row.reason = reason == nullptr ? std::string() : std::string(reason);
    row.portfolio_index = _construction_fatal_portfolio_index;
    row.portfolio_size = _construction_fatal_portfolio_size;
}

bool NativeEconomyRuntime::commit_preflighted_build_command(
        const Command &cmd, int32_t owner_slot,
        const ConstructionMaterialPlan &material_plan,
        int32_t effective_construction_days,
        int64_t construction_debt_principal,
        int64_t construction_debt_premium,
        int64_t funding_gap,
        std::string &error) {
    const int32_t cell = cmd.i32_0;
    const int32_t type_id = cmd.i32_1;
    const int64_t count = cmd.i64_0;
    const int32_t market = market_store().cell_to_market[cell];
    const int32_t owner_signature = static_cast<int32_t>(
        population_store().signature_id[owner_slot]);
    const std::vector<int32_t> &planned_good_ids = material_plan.good_ids;
    const std::vector<int64_t> &planned_quantities = material_plan.quantities;
    const int64_t total_cost = material_plan.total_cost;
    if (!material_plan.feasible || planned_good_ids.size() !=
            planned_quantities.size() ||
        population_store().funds[owner_slot] < total_cost) {
        record_construction_fatal_row(cell, type_id, count, total_cost,
            owner_slot, population_store().funds[owner_slot], funding_gap,
            construction_debt_principal, material_plan.feasible,
            static_cast<int32_t>(planned_good_ids.size()), -1, 0, 0,
            "building_construction_preflight_funds_drift");
        error = "building_construction_preflight_funds_drift";
        return false;
    }
    for (size_t i = 0; i < planned_good_ids.size(); ++i) {
        const int32_t good_id = planned_good_ids[i];
        if (good_id < 0 || good_id >= market_store().good_count.get() ||
            planned_quantities[i] < 0 ||
            market_store().stock[market_store().index(market, good_id)] <
                planned_quantities[i]) {
            const int64_t stock = good_id >= 0 &&
                    good_id < market_store().good_count.get()
                ? market_store().stock[market_store().index(market, good_id)] : -1;
            record_construction_fatal_row(cell, type_id, count, total_cost,
                owner_slot, population_store().funds[owner_slot], funding_gap,
                construction_debt_principal, material_plan.feasible,
                static_cast<int32_t>(planned_good_ids.size()), good_id,
                planned_quantities[i], stock,
                "building_construction_preflight_stock_drift");
            error = "building_construction_preflight_stock_drift";
            return false;
        }
    }
    std::vector<EventLeg> event_legs;
    const bool trace_detail = trace_detail_for_cell(cell);
    const int64_t owner_handle = static_cast<int64_t>(population_store().handle_for_slot(owner_slot));
    const int64_t owner_funds_before = population_store().funds[owner_slot];
    const int64_t owner_expense_before = population_store().epoch_expense[owner_slot];
    std::vector<int32_t> merchant_trace_slots;
    std::vector<int64_t> merchant_trace_funds;
    std::vector<int64_t> merchant_trace_income;
    if (trace_detail) {
        for (int32_t k = _merchant_offsets[cell]; k < _merchant_offsets[cell + 1]; ++k) {
            const int32_t merchant_slot = _merchant_slots[k];
            merchant_trace_slots.push_back(merchant_slot);
            merchant_trace_funds.push_back(population_store().funds[merchant_slot]);
            merchant_trace_income.push_back(population_store().epoch_income[merchant_slot]);
        }
        for (size_t i = 0; i < planned_good_ids.size(); ++i) {
            const int32_t good_id = planned_good_ids[i];
            const int64_t idx = market_store().index(market, good_id);
            const int64_t qty = planned_quantities[i];
            event_legs.push_back({FIELD_MARKET_STOCK, SUBJECT_MARKET, market, good_id,
                                  market_store().stock[idx], market_store().stock[idx] - qty});
        }
    }
    touch_accounting_slot(owner_slot);
    for (size_t i = 0; i < planned_good_ids.size(); ++i) {
        const int32_t good_id = planned_good_ids[i];
        const int64_t qty = planned_quantities[i];
        const int64_t stock_index = market_store().index(market, good_id);
        audit_touch_market_lane(static_cast<size_t>(stock_index));
        market_store().stock.write_scalar(stock_index, market_store().stock[stock_index] - (qty), market_mutation_sink());
        _construction_goods_consumed = saturating_add(_construction_goods_consumed, qty,
                                                       _saturation_count);
        const int32_t signal = ensure_market_signal_index(cell, good_id);
        if (signal >= 0 && signal < static_cast<int32_t>(
                _epoch_nonhousehold_withdrawals.size())) {
            _epoch_nonhousehold_withdrawals[signal] = saturating_add(
                _epoch_nonhousehold_withdrawals[signal], qty, _saturation_count);
        }
    }
    population_store().funds.write_scalar(owner_slot, population_store().funds[owner_slot] - (total_cost), market_mutation_sink());
    population_store().epoch_expense.write_scalar(owner_slot, saturating_add(
        population_store().epoch_expense[owner_slot], total_cost, _saturation_count), market_mutation_sink());
    trace_record_cashflow(cell, population_store().handle_for_slot(owner_slot),
                          CASHFLOW_CONSTRUCTION, 0, total_cost);
    if (credit_local_merchants(cell, total_cost, CASHFLOW_MERCHANT_BUSINESS) != total_cost) {
        error = "building_construction_has_no_merchant_owner";
        return false;
    }
    if (_investment_merchant_cash_by_cell.size() ==
            static_cast<size_t>(_cell_count.get()) &&
        static_cast<size_t>(cell) < _investment_cell_finance_stamp.size() &&
        _investment_cell_finance_stamp[cell] ==
            _investment_scratch_generation) {
        _investment_merchant_cash_by_cell[cell] = saturating_add(
            _investment_merchant_cash_by_cell[cell],
            total_cost - funding_gap, _saturation_count);
    }
    const uint64_t sponsor_family = _construction_sponsor_override_set
        ? _construction_sponsor_override
        : sponsor_family_for_cohort(population_store().handle_for_slot(owner_slot), cell);
    attribute_family_funds_delta(owner_slot, sponsor_family,
        saturating_sub(funding_gap, total_cost, _saturation_count));
    append_pending_construction({cell, type_id, owner_signature, count,
        _sample_day + effective_construction_days, cmd.sequence,
        construction_debt_principal, construction_debt_premium,
        static_cast<uint16_t>(construction_debt_principal > 0
            ? _merchant_credit_term_cycles.get() : 0),
        sponsor_family});
    if (trace_detail && owner_funds_before != population_store().funds[owner_slot]) {
        event_legs.push_back({FIELD_COHORT_FUNDS, SUBJECT_COHORT, owner_handle, -1,
                              owner_funds_before, population_store().funds[owner_slot]});
    }
    if (trace_detail && owner_expense_before != population_store().epoch_expense[owner_slot]) {
        event_legs.push_back({FIELD_COHORT_EPOCH_EXPENSE, SUBJECT_COHORT, owner_handle, -1,
                              owner_expense_before, population_store().epoch_expense[owner_slot]});
    }
    if (trace_detail) {
        for (size_t i = 0; i < merchant_trace_slots.size(); ++i) {
            const int32_t merchant_slot = merchant_trace_slots[i];
            const int64_t handle = static_cast<int64_t>(
                population_store().handle_for_slot(merchant_slot));
            if (merchant_trace_funds[i] != population_store().funds[merchant_slot]) {
                event_legs.push_back({FIELD_COHORT_FUNDS, SUBJECT_COHORT, handle, -1,
                                      merchant_trace_funds[i],
                                      population_store().funds[merchant_slot]});
            }
            if (merchant_trace_income[i] != population_store().epoch_income[merchant_slot]) {
                event_legs.push_back({FIELD_COHORT_EPOCH_INCOME, SUBJECT_COHORT, handle, -1,
                                      merchant_trace_income[i],
                                      population_store().epoch_income[merchant_slot]});
            }
        }
    }
    trace_append(EVENT_CONSTRUCTION_STARTED, static_cast<int32_t>(_stage),
                 cell, SUBJECT_BUILDING_GROUP, owner_signature, type_id, -1,
                 count, total_cost, _sample_day + effective_construction_days, cmd.sequence,
                 event_legs.empty() ? nullptr : &event_legs);
    return true;
}

bool NativeEconomyRuntime::apply_demolish_command(const Command &cmd, int32_t owner_slot,
                                                   std::string &) {
    const int32_t cell = cmd.i32_0;
    const int32_t type_id = cmd.i32_1;
    const int64_t count = cmd.i64_0;
    if (cell < 0 || cell >= _cell_count.get() || type_id < 0 ||
        type_id >= static_cast<int32_t>(_building_types.size()) || count <= 0 ||
        population_store().page_cell[owner_slot / COHORT_PAGE_SIZE] != cell) {
        _last_building_rejection_reason = "demolish_target_invalid";
        ++_rejected_commands;
        return true;
    }
    const int32_t signature = static_cast<int32_t>(population_store().signature_id[owner_slot]);
    const int32_t group_id = find_building_group(cell, type_id, signature);
    if (group_id < 0 || buildings_store().group_units[group_id] < count) {
        _last_building_rejection_reason = "demolish_owned_count_insufficient";
        ++_rejected_commands;
        return true;
    }
    const int64_t before = buildings_store().group_units[group_id];
    record_annual_event(cell, AnnualMetric::REMOVED, count);
    buildings_store().group_units.write_scalar(group_id, buildings_store().group_units[group_id] - (count));
    _building_handle_index_clean = false;
    std::vector<EventLeg> event_legs;
    if (trace_detail_for_cell(cell)) {
        event_legs.push_back({FIELD_BUILDING_COUNT, SUBJECT_BUILDING_GROUP, signature,
                              type_id, before, buildings_store().group_units[group_id]});
    }
    trace_append(EVENT_BUILDING_DEMOLISHED, static_cast<int32_t>(Stage::LEDGER_APPLY),
                 cell, SUBJECT_BUILDING_GROUP, signature, type_id, -1,
                 count, before, buildings_store().group_units[group_id], cmd.sequence,
                 event_legs.empty() ? nullptr : &event_legs);
    _structural_touched_cells.push_back(cell);
    if (buildings_store().group_units[group_id] <= 0)
        note_building_group_emptied();
    return true;
}

} // namespace pk
