#include "economy_runtime.h"
#include "economy_runtime_building_investment_internal.h"
#include "economy_runtime_test_access.h"
#include "runtime_switch_registry.h"

#include <array>
#include <cstdlib>
#include <cstring>
#include <memory>

namespace pk {

bool EconomyTargetSelectorTests::run_building_chain_metrics(std::string &error) {
#include "economy_runtime_building_metrics_tests_cell_inputs.inc"

    // Regression: projected_owner_income_per_day with observed_capacity == true
    // must add last_business_subsidy_received and subtract last_business_tax_paid.
    auto fiscal_rt = std::make_unique<NativeEconomyRuntime>();
    auto &fr = *fiscal_rt;
    fr._cell_count = 1;
    fr._epoch_days = 1;
    // Bit 2 corresponds to TAX_BUSINESS in _epoch_active_tax_mask.
    fr._epoch_active_tax_mask = static_cast<uint8_t>(1U << 2);
    NativeEconomyRuntime::BuildingType workshop;
    workshop.owner_slots_per_building = 1;
    workshop.employee_count = 0;
    workshop.output_count = 0;
    fr._building_types = {workshop};

    NativeEconomyRuntime::BuildingGroup subsidized;
    subsidized.cell = 0;
    subsidized.type_id = 0;
    subsidized.count = 1;
    subsidized.filled_owner = 1;
    subsidized.last_observed_capacity_days_q16 = NativeEconomyRuntime::Q16_ONE;
    subsidized.last_input_cost = 500;
    subsidized.last_maintenance_cost = 3400;
    subsidized.last_business_subsidy_received = 1002600;
    subsidized.last_business_tax_paid = 0;
    fr.append_building_group(subsidized);

    NativeEconomyRuntime::BuildingGroup taxed;
    taxed.cell = 0;
    taxed.type_id = 0;
    taxed.count = 1;
    taxed.filled_owner = 1;
    taxed.last_observed_capacity_days_q16 = NativeEconomyRuntime::Q16_ONE;
    taxed.last_market_receipt = 50000;
    taxed.last_input_cost = 10000;
    taxed.last_business_tax_paid = 15000;
    taxed.last_business_subsidy_received = 0;
    fr.append_building_group(taxed);

    int64_t sat = 0;
    const int64_t subsidized_income =
        fr.projected_owner_income_per_day(fr.building_view(0), sat);
    const int64_t taxed_income =
        fr.projected_owner_income_per_day(fr.building_view(1), sat);
    if (subsidized_income != 998700) {
        error = "owner_income_observed_business_subsidy_sign_wrong";
        return false;
    }
    if (taxed_income != 25000) {
        error = "owner_income_observed_business_tax_sign_wrong";
        return false;
    }

    // Regression: input-constrained hard-input buildings must normalize
    // realized revenue by pre-climate executed activity so scarce inputs do
    // not cause false loss collapses to the 2049 probe floor, while truly
    // unprofitable, oversupplied, and climate-penalized lots still throttle.
    {
        constexpr int64_t PROBE_FLOOR_Q16 = NativeEconomyRuntime::Q16_ONE / 32 + 1;
        auto make_plan_rt = [&]() {
            auto rt = std::make_unique<NativeEconomyRuntime>();
            rt->_cell_count = 1;
            rt->_epoch_days = 1;
            rt->_epoch_active = true;
            rt->_epoch_id = 10;
            rt->_building_severe_loss_cycles = 6;
            rt->_epoch_country_count = 1;
            rt->_epoch_cell_country = {0};
            rt->_epoch_country_building_available = {1};
            rt->_epoch_country_good_available = {1, 1};
            rt->_epoch_country_variant_available = {1};
            rt->market_store().market_count = 1;
            rt->market_store().good_count = 2; // 0: raw_hide, 1: clothing
            rt->market_store().cell_to_market = {0};
            rt->market_store().price = {40000, 35000};
            rt->market_store().stock = {10000, 1000};
            rt->market_store().demand_ema = {0, 10000};
            rt->market_store().last_shortage_q16 = {0, 0};
            rt->_good_ids = {"raw_hide", "clothing"};
            rt->_good_storage_modes = {0, 0};
            rt->_good_monetary_issue_values = {0, 0};
            rt->_good_default_price = {40000, 35000};
            rt->_good_target_inventory_days_q16 = {
                NativeEconomyRuntime::Q16_ONE * 10,
                NativeEconomyRuntime::Q16_ONE * 10};
            rt->_good_merchant_buy_factor_q16 = {
                NativeEconomyRuntime::Q16_ONE,
                NativeEconomyRuntime::Q16_ONE};
            rt->_survival_food_good_mask = {0, 0};
            rt->_survival_clothing_good_mask = {0, 0};
            rt->_market_signals.clear(1);
            rt->_trade_flows.clear();
            rt->population_store().clear(1);
            rt->_signatures = {{0, 0, -1}};
            rt->_plans = {{0, 0}};
            rt->_merchant_offsets = {0, 0};
            rt->_building_cell_offsets = {0, 1};
            NativeEconomyRuntime::BuildingType shelter;
            shelter.kind = 0;
            shelter.owner_slots_per_building = 2;
            shelter.owner_profession_id = 0;
            shelter.employee_count = 0;
            shelter.input_begin = 0;
            shelter.input_count = 1;
            shelter.output_begin = 0;
            shelter.output_count = 1;
            shelter.production_climate_profile_id = -1;
            rt->_building_types = {shelter};
            rt->_building_type_ids = {"hide_scraping_shelter"};
            // Hard input: 1722 raw_hide/day @ 40,000 => 68,880 input cost/day.
            rt->_building_inputs = {{0, 1722, 0, 1, NativeEconomyRuntime::Q16_ONE}};
            rt->_building_input_candidates = {{0, NativeEconomyRuntime::Q16_ONE}};
            rt->_building_outputs = {{1, 2960}};
            rt->_building_planned_capacity_before_climate_q16 = {
                NativeEconomyRuntime::Q16_ONE};
            rt->_building_survival_utilization_floor_q16 = {0};
            rt->_building_merchant_credit_limit = {0};
            rt->_building_recovery_liquidation_eligible = {0};
            return rt;
        };

        const std::vector<int32_t> cells = {0};
        NativeEconomyRuntime::BuildingPlanResult plan_result;

        // 1. Input-constrained profitable building (25% execution, 25% revenue =
        //    25,900 -> 103,600 full > 68,880 input cost) must stay at Q16_ONE.
        {
            auto rt = make_plan_rt();
            NativeEconomyRuntime::BuildingGroup g;
            g.cell = 0;
            g.type_id = 0;
            g.owner_signature_id = 0;
            g.count = 1;
            g.filled_owner = 2;
            g.last_observed_capacity_days_q16 = NativeEconomyRuntime::Q16_ONE;
            g.last_capacity_q16 = NativeEconomyRuntime::Q16_ONE / 4;
            g.last_climate_capacity_q16 = NativeEconomyRuntime::Q16_ONE;
            g.last_market_receipt = 25900;
            g.last_output = g.last_sold = 740;
            g.last_revenue = 25900;
            g.last_input_cost = 17220;
            rt->append_building_group(g);
            if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error))
                return false;
            if (rt->building_view(0).planned_utilization_q16 != NativeEconomyRuntime::Q16_ONE) {
                error = "input_constrained_profitable_building_collapsed_to_probe";
                return false;
            }
        }

        // 2. Refusal/Control: truly unprofitable at full capacity (25% revenue =
        //    10,000 -> 40,000 full < 68,880 input cost) must still throttle to probe.
        {
            auto rt = make_plan_rt();
            NativeEconomyRuntime::BuildingGroup g;
            g.cell = 0;
            g.type_id = 0;
            g.owner_signature_id = 0;
            g.count = 1;
            g.filled_owner = 2;
            g.last_observed_capacity_days_q16 = NativeEconomyRuntime::Q16_ONE;
            g.last_capacity_q16 = NativeEconomyRuntime::Q16_ONE / 4;
            g.last_climate_capacity_q16 = NativeEconomyRuntime::Q16_ONE;
            g.last_market_receipt = 10000;
            g.last_output = g.last_sold = 740;
            g.last_revenue = 10000;
            g.last_input_cost = 17220;
            rt->append_building_group(g);
            if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error))
                return false;
            if (rt->building_view(0).planned_utilization_q16 != PROBE_FLOOR_Q16) {
                error = "unprofitable_hard_input_building_did_not_throttle";
                return false;
            }
        }

        // 3. Refusal/Control: oversupplied building (ran at 100%, sold 25%) must
        //    still throttle to probe floor.
        {
            auto rt = make_plan_rt();
            NativeEconomyRuntime::BuildingGroup g;
            g.cell = 0;
            g.type_id = 0;
            g.owner_signature_id = 0;
            g.count = 1;
            g.filled_owner = 2;
            g.last_observed_capacity_days_q16 = NativeEconomyRuntime::Q16_ONE;
            g.last_capacity_q16 = NativeEconomyRuntime::Q16_ONE;
            g.last_climate_capacity_q16 = NativeEconomyRuntime::Q16_ONE;
            g.last_market_receipt = 25900;
            g.last_output = 2960;
            g.last_sold = 740;
            g.last_discarded = 2220;
            g.last_revenue = 25900;
            g.last_input_cost = 68880;
            rt->append_building_group(g);
            if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error))
                return false;
            if (rt->building_view(0).planned_utilization_q16 != PROBE_FLOOR_Q16) {
                error = "oversupplied_building_did_not_throttle";
                return false;
            }
        }

        // 4. Refusal/Control: climate-limited building (climate 25%, executed 25%,
        //    revenue 25,900) must NOT divide out climate penalty.
        {
            auto rt = make_plan_rt();
            NativeEconomyRuntime::BuildingGroup g;
            g.cell = 0;
            g.type_id = 0;
            g.owner_signature_id = 0;
            g.count = 1;
            g.filled_owner = 2;
            g.last_observed_capacity_days_q16 = NativeEconomyRuntime::Q16_ONE;
            g.last_capacity_q16 = NativeEconomyRuntime::Q16_ONE / 4;
            g.last_climate_capacity_q16 = NativeEconomyRuntime::Q16_ONE / 4;
            g.last_market_receipt = 25900;
            g.last_output = g.last_sold = 740;
            g.last_revenue = 25900;
            g.last_input_cost = 17220;
            rt->append_building_group(g);
            if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error))
                return false;
            if (rt->building_view(0).planned_utilization_q16 != PROBE_FLOOR_Q16) {
                error = "climate_limited_building_inflated_revenue";
                return false;
            }
        }

        // 5-6 & 9-11 live in economy_runtime_building_metrics_tests_utilization_smoothing.inc.
        auto make_profitable_group = []() {
            NativeEconomyRuntime::BuildingGroup g;
            g.cell = 0; g.type_id = 0; g.owner_signature_id = 0; g.count = 1; g.filled_owner = 2;
            g.last_observed_capacity_days_q16 = NativeEconomyRuntime::Q16_ONE;
            g.last_capacity_q16 = NativeEconomyRuntime::Q16_ONE; g.last_climate_capacity_q16 = NativeEconomyRuntime::Q16_ONE;
            g.last_market_receipt = 103600; g.last_output = 2960; g.last_sold = 2960; g.last_revenue = 103600; g.last_input_cost = 68880;
            return g;
        };
        // 7. Inventory excess smoothly damps utilization below Q16_ONE.
        {
            auto rt = make_plan_rt();
            rt->market_store().stock = {10000, 200000};
            rt->append_building_group(make_profitable_group());
            if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error)) return false;
            const int32_t util = rt->building_view(0).planned_utilization_q16;
            if (util >= NativeEconomyRuntime::Q16_ONE || util < NativeEconomyRuntime::Q16_ONE / 32) {
                error = "inventory_excess_did_not_smoothly_damp_utilization"; return false;
            }
        }
        // 7b. Active market shortage must never trigger inventory damping.
        {
            auto rt = make_plan_rt();
            rt->market_store().stock = {10000, 200000};
            rt->market_store().last_shortage_q16 = {0, NativeEconomyRuntime::Q16_ONE / 2};
            rt->append_building_group(make_profitable_group());
            if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error)) return false;
            if (rt->building_view(0).planned_utilization_q16 != NativeEconomyRuntime::Q16_ONE) {
                error = "shortage_output_falsely_damped_by_inventory"; return false;
            }
        }
        // 7c. Stock locked behind reserves must not trigger damping; only free
        //     stock above 1.25x target damps utilization.
        {
            auto rt = make_plan_rt();
            rt->_market_signals.cell_offsets = {0, 1}; rt->_market_signals.good_ids = {1};
            rt->_market_signals.cost_anchor_price = {0}; rt->_market_signals.offered_supply_ema = {2960};
            rt->_market_signals.business_demand_ema = {0}; rt->_market_signals.realized_withdrawal_ema = {500};
            rt->_production_input_reserve = {0}; rt->_construction_material_reserve = {100000};
            rt->market_store().stock = {10000, 200000}; // free_stock = 100k <= 125k
            rt->append_building_group(make_profitable_group());
            if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error)) return false;
            if (rt->building_view(0).planned_utilization_q16 != NativeEconomyRuntime::Q16_ONE) {
                error = "reserved_stock_falsely_damped_utilization"; return false;
            }
            rt->market_store().stock = {10000, 300000}; // free_stock = 200k > 125k
            if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error)) return false;
            if (rt->building_view(0).planned_utilization_q16 >= NativeEconomyRuntime::Q16_ONE) {
                error = "free_stock_excess_failed_to_damp_utilization"; return false;
            }
        }
        // 7d. Damping horizon must be cadence-independent (no _epoch_days clamp).
        {
            for (const int32_t cadence : {1, 5}) {
                auto rt = make_plan_rt();
                rt->_epoch_days = cadence;
                rt->market_store().stock = {10000, 110000}; // healthy [1.0, 1.25]x target
                rt->append_building_group(make_profitable_group());
                if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error)) return false;
                if (rt->building_view(0).planned_utilization_q16 != NativeEconomyRuntime::Q16_ONE) {
                    error = "healthy_buffer_damped_by_epoch_days_clamp"; return false;
                }
            }
        }
        // 8. Vacant surplus workshop (kind=1) must not quote phantom buyback when stock >= target.
        {
            auto rt = make_plan_rt();
            rt->_building_types[0].kind = 1;
            rt->_market_merchant_offsets = {0, 0};
            rt->market_store().stock = {100000, 200000};
            NativeEconomyRuntime::BuildingGroup g;
            g.cell = 0; g.type_id = 0; g.owner_signature_id = 0; g.count = 1; g.filled_owner = 0;
            g.last_climate_capacity_q16 = NativeEconomyRuntime::Q16_ONE;
            rt->append_building_group(g);
            int64_t sat = 0;
            if (rt->owner_opportunity_quote(rt->building_view(0), NativeEconomyRuntime::Q16_ONE,
                    NativeEconomyRuntime::Q16_ONE, sat).merchant_revenue_per_day != 0) {
                error = "vacant_surplus_workshop_quoted_phantom_merchant_revenue"; return false;
            }
            rt->market_store().stock = {100000, 0};
            if (rt->owner_opportunity_quote(rt->building_view(0), NativeEconomyRuntime::Q16_ONE,
                    NativeEconomyRuntime::Q16_ONE, sat).merchant_revenue_per_day <= 0) {
                error = "vacant_empty_shelf_workshop_lost_merchant_revenue"; return false;
            }
        }
#include "economy_runtime_building_metrics_tests_utilization_smoothing.inc"
    }
    return true;
}

bool EconomyTargetSelectorTests::run_building_investment_review(std::string &error) {
    // Investment batches must not erase the last review of other buildings.
    auto investment = std::make_unique<NativeEconomyRuntime>();
    auto &inv = *investment;
    inv._cell_count = 2;
    inv._building_types.resize(1);
    inv._startup_demand_runtime_mode = 0;
    for (int32_t cell : {0, 1, 1}) {
        NativeEconomyRuntime::BuildingGroup group;
        group.cell = cell;
        group.type_id = 0;
        group.count = 1;
        inv.append_building_group(group);
    }
    inv._building_cell_offsets = {0, 1, 3};
    inv._building_investment_rejection = {
        NativeEconomyRuntime::INVESTMENT_REJECTION_TARGET_MARGIN,
        NativeEconomyRuntime::INVESTMENT_REJECTION_ACTIVE_OWNER_VACANCY,
        NativeEconomyRuntime::INVESTMENT_REJECTION_TARGET_MARGIN};
    inv._building_investment_score_q16 = {123, 456, 789};
    inv._building_investment_payback_days = {12, 34, 56};
    inv._investment_review_cell_indices = {1};
    bool changed = false;
    if (!inv.run_endogenous_building_investment(0, 0, true, changed, error))
        return false;
    if (inv._building_investment_rejection[0] !=
            NativeEconomyRuntime::INVESTMENT_REJECTION_TARGET_MARGIN ||
        inv._building_investment_rejection[1] !=
            NativeEconomyRuntime::INVESTMENT_REJECTION_ACTIVE_OWNER_VACANCY ||
        inv._building_investment_score_q16 != std::vector<int64_t>{123, 456, 789} ||
        inv._building_investment_payback_days != std::vector<int64_t>{12, 34, 56}) {
        error = "investment_batch_erased_last_building_review";
        return false;
    }
    // Re-entry in another epoch (including a carried batch) has the same rule.
    inv._epoch_id = inv._epoch_id.get() + 1;
    if (!inv.run_endogenous_building_investment(0, 0, false, changed, error))
        return false;
    if (inv._building_investment_rejection[0] !=
            NativeEconomyRuntime::INVESTMENT_REJECTION_TARGET_MARGIN) {
        error = "investment_continuation_erased_unreviewed_building";
        return false;
    }
    // An actual review replaces only this cell/type, including zeroing old
    // score/payback when the newly evaluated candidate is rejected.
    NativeEconomyRuntime::InvestmentExistingType existing;
    existing.first_group = existing.representative_group = 1;
    existing.last_group = 2;
    existing.owner_required = 1;
    existing.filled_owner = 0;
    inv._investment_existing_by_cell_type[
        NativeEconomyRuntime::BuildingInvestmentCellContext::cell_key(1, 0)] = existing;
    inv._epoch_cell_country = {0, 0};
    inv._epoch_country_building_type_offsets = {0, 1};
    inv._epoch_country_building_type_indices = {0};
    inv.market_store().cell_to_market = {0, 1};
    NativeEconomyRuntime::BuildingInvestmentCellContext ctx(1);
    inv._investment_max_growth_share_q16 = 0;
    inv.investment_evaluate_cell_types(ctx);
    if (inv._building_investment_rejection[1] !=
            NativeEconomyRuntime::INVESTMENT_REJECTION_ACTIVE_OWNER_VACANCY ||
        inv._building_investment_score_q16[1] != 456 ||
        inv._building_investment_payback_days[1] != 34) {
        error = "investment_skipped_type_lost_last_review";
        return false;
    }
    ctx.cell_request.reason = NativeEconomyRuntime::INVESTMENT_REQUEST_EMPLOYMENT_CATCHUP;
    inv._building_investment_rejection[1] = NativeEconomyRuntime::INVESTMENT_REJECTION_TARGET_MARGIN;
    inv.investment_evaluate_cell_types(ctx);
    if (inv._building_investment_rejection[1] !=
            NativeEconomyRuntime::INVESTMENT_REJECTION_ACTIVE_OWNER_VACANCY ||
        inv._building_investment_score_q16[1] != 0 ||
        inv._building_investment_payback_days[1] != 0 ||
        inv._building_investment_rejection[2] !=
            NativeEconomyRuntime::INVESTMENT_REJECTION_ACTIVE_OWNER_VACANCY ||
        inv._building_investment_score_q16[2] != 0 ||
        inv._building_investment_payback_days[2] != 0 ||
        inv._building_investment_rejection[0] !=
            NativeEconomyRuntime::INVESTMENT_REJECTION_TARGET_MARGIN) {
        error = "investment_review_did_not_replace_only_reviewed_building";
        return false;
    }
    inv.investment_mark_rejection(&existing, NativeEconomyRuntime::INVESTMENT_REJECTION_NONE);
    if (inv._building_investment_rejection[1] != 0 ||
        inv._building_investment_rejection[2] != 0 ||
        inv._building_investment_rejection[0] !=
            NativeEconomyRuntime::INVESTMENT_REJECTION_TARGET_MARGIN) {
        error = "investment_success_did_not_clear_only_reviewed_building";
        return false;
    }
    NativeEconomyRuntime::BuildingGroup replacement;
    replacement.cell = 0;
    replacement.type_id = 0;
    replacement.count = 1;
    inv.append_building_group(replacement);
    if (inv._building_investment_rejection[3] != 0 ||
        inv._building_investment_score_q16[3] != 0 ||
        inv._building_investment_payback_days[3] != 0 ||
        inv._building_investment_rejection[0] !=
            NativeEconomyRuntime::INVESTMENT_REJECTION_TARGET_MARGIN) {
        error = "investment_new_building_changed_existing_review";
        return false;
    }
    inv.clear_building_groups();
    inv.append_building_group(replacement);
    if (inv._building_investment_rejection[0] != 0 ||
        inv._building_investment_score_q16[0] != 0 ||
        inv._building_investment_payback_days[0] != 0) {
        error = "investment_replacement_inherited_another_buildings_review";
        return false;
    }

    const char *track_b = runtime_switch_value(RuntimeSwitch::PK_ECONOMY_TRACK_B);
    const char *spread = runtime_switch_value(RuntimeSwitch::PK_ECONOMY_TRACK_B_COMMIT_SPREAD);
    if ((!track_b || std::strcmp(track_b, "0") != 0) &&
        (!spread || std::atoi(spread) != 1)) {
        auto review_runtime = std::make_unique<NativeEconomyRuntime>();
        auto &review = *review_runtime;
        review._cell_count = 702;
        review._startup_demand_runtime_mode = 0;
        review._inspector_trace_cell = 682;
        review._building_types.resize(1);
        NativeEconomyRuntime::BuildingGroup incumbent;
        incumbent.cell = 682;
        incumbent.type_id = 0;
        incumbent.count = 1;
        review.append_building_group(incumbent);
        review._building_cell_offsets.assign(683, 0);
        review._building_cell_offsets.resize(703, 1);
        review._epoch_building_cells = {682};
        review._stage = NativeEconomyRuntime::Stage::BUILDING_COMMIT;
        review._building_commit_phase = 4;
        review._current_day = 1462;
        // A carried review must follow the current owner even when its old
        // country was permitted to invest. Keep other cells in FIFO order.
        review._epoch_cell_country.assign(702, 0);
        review._epoch_cell_country[317] = 1;
        review._epoch_country_blocks_private_investment = {0, 1};
        review._track_b_investment_cells_pending = {12, 317, 701};
        review.prepare_investment_review_cells();
        if (review._track_b_investment_cells_pending != std::vector<int32_t>{12, 701}) {
            error = "investment_carry_ignored_current_regime";
            return false;
        }
        review._investment_review_cell_indices = {682, 701};
        int64_t work_done = 0;
        int32_t cursor_start = 0;
        int32_t cursor_end = 0;
        bool building_range_used = false;
        const auto advance = [&] {
            return review.advance_building_commit_chunk(work_done, cursor_start,
                cursor_end, building_range_used, error, false, nullptr,
                0, nullptr, nullptr, nullptr, 0.0);
        };
        if (advance() != NativeEconomyRuntime::BuildingCommitChunkResult::ContinueFusing ||
            review._building_commit_phase != 5 ||
            review._investment_review_cell_indices != std::vector<int32_t>{12, 701, 682}) {
            error = "investment_carry_erased_newly_due_cell";
            return false;
        }
        for (int32_t day = 1462; day <= 1464; ++day) {
            if (advance() != NativeEconomyRuntime::BuildingCommitChunkResult::ContinueFusing)
                return false;
            if (review._track_b_investment_cells_pending.empty()) break;
            review._current_day = day + 1;
            review._epoch_id = review._epoch_id.get() + 1;
            review._building_commit_phase = 4;
            review._investment_review_cell_indices.clear();
            if (advance() != NativeEconomyRuntime::BuildingCommitChunkResult::ContinueFusing)
                return false;
        }
        if (review._investment_review_cells != 3 ||
            review._investment_diagnostic_cell != 682 ||
            review._investment_existing_by_cell_type.count(
                NativeEconomyRuntime::BuildingInvestmentCellContext::cell_key(682, 0)) != 1 ||
            !review._track_b_investment_cells_pending.empty()) {
            error = "investment_carry_did_not_review_all_cells_with_incumbents";
            return false;
        }
    }

    // Regression 1: vacant building opportunity quote must apply deterministic
    // climate capacity instead of falling back to Q16_ONE (prevents 2-day
    // owner ping-pong when last_observed_capacity_days_q16 resets on idle days).
    {
        auto climate_rt = std::make_unique<NativeEconomyRuntime>();
        auto &cr = *climate_rt;
        cr._cell_count = 1;
        cr._epoch_days = 1;
        cr._epoch_active = true;
        cr._epoch_country_count = 1;
        cr._epoch_cell_country = {0};
        cr._epoch_country_building_available = {1};
        cr.market_store().market_count = 1;
        cr.market_store().good_count = 1;
        cr.market_store().cell_to_market = {0};
        cr.market_store().price = {10000};
        cr.market_store().stock = {0};
        cr.market_store().demand_ema = {10000};
        cr.market_store().last_shortage_q16 = {0};
        cr._good_ids = {"flax_fiber"};
        cr._good_storage_modes = {0};
        cr._good_monetary_issue_values = {0};
        cr._good_merchant_buy_factor_q16 = {NativeEconomyRuntime::Q16_ONE};
        cr._good_target_inventory_days_q16 = {NativeEconomyRuntime::Q16_ONE};
        cr._survival_food_good_mask = {0};
        cr._survival_clothing_good_mask = {0};
        cr._production_climate_profile_ids = {"temperate_flax"};
        NativeEconomyRuntime::ProductionClimateProfile profile;
        profile.temperature_opt_q16 = NativeEconomyRuntime::Q16_ONE / 2;
        profile.temperature_tolerance_q16 = NativeEconomyRuntime::Q16_ONE;
        profile.water_opt_q16 = NativeEconomyRuntime::Q16_ONE;
        profile.water_tolerance_q16 = NativeEconomyRuntime::Q16_ONE;
        profile.exposure_q16 = NativeEconomyRuntime::Q16_ONE;
        profile.floor_q16 = 0;
        cr._production_climate_profiles = {profile};
        NativeEconomyRuntime::BuildingType flax_plot;
        flax_plot.kind = 0;
        flax_plot.owner_slots_per_building = 1;
        flax_plot.owner_profession_id = 0;
        flax_plot.output_begin = 0;
        flax_plot.output_count = 1;
        flax_plot.production_climate_profile_id = 0;
        cr._building_types = {flax_plot};
        cr._building_type_ids = {"household_flax_plot"};
        cr._building_outputs = {{0, 1000}};
        cr._signatures = {{0, 0, -1}};
        NativeEconomyRuntime::BuildingGroup vacant;
        vacant.cell = 0;
        vacant.type_id = 0;
        vacant.owner_signature_id = 0;
        vacant.count = 1;
        vacant.filled_owner = 0;
        vacant.last_observed_capacity_days_q16 = 0;
        vacant.last_climate_capacity_q16 = NativeEconomyRuntime::Q16_ONE;
        cr.append_building_group(vacant);
        NativeEconomyRuntime::BuildingGroup observed = vacant;
        observed.filled_owner = 1;
        observed.last_observed_capacity_days_q16 = NativeEconomyRuntime::Q16_ONE;
        observed.last_climate_capacity_q16 = NativeEconomyRuntime::Q16_ONE / 2;
        cr.append_building_group(observed);
        int64_t sat = 0;
        const auto vacant_quote = cr.owner_opportunity_quote(
            cr.building_view(0), NativeEconomyRuntime::Q16_ONE,
            NativeEconomyRuntime::Q16_ONE, sat);
        const auto observed_quote = cr.owner_opportunity_quote(
            cr.building_view(1), NativeEconomyRuntime::Q16_ONE,
            NativeEconomyRuntime::Q16_ONE, sat);
        if (vacant_quote.climate_factor_q16 != NativeEconomyRuntime::Q16_ONE / 2 ||
            vacant_quote.executable_capacity_q16 != NativeEconomyRuntime::Q16_ONE / 2 ||
            vacant_quote.owner_income_per_day != observed_quote.owner_income_per_day) {
            error = "vacant_opportunity_quote_ignored_climate_capacity";
            return false;
        }
    }

    // Regression 2: monetary-issue employer building (e.g. placer_gold_working)
    // must not be blocked from investment merely because the cell has 0 cohorts
    // of the employee profession, while still refusing when local ore is absent.
    {
        auto gold_rt = std::make_unique<NativeEconomyRuntime>();
        auto &gr = *gold_rt;
        gr._cell_count = 1;
        gr._epoch_days = 1;
        gr._epoch_active = true;
        gr._epoch_country_count = 1;
        gr._epoch_country_building_available = {1};
        gr._startup_demand_runtime_mode = 0;
        gr.market_store().market_count = 1;
        gr.market_store().good_count = 1;
        gr.market_store().cell_to_market = {0};
        gr.market_store().price = {10000};
        gr.market_store().stock = {0};
        gr.market_store().demand_ema = {0};
        gr.market_store().last_shortage_q16 = {0};
        gr._good_ids = {"gold"};
        gr._good_storage_modes = {0};
        gr._good_monetary_issue_values = {10000};
        gr._building_cell_offsets = {0, 0};
        gr._good_merchant_buy_factor_q16 = {NativeEconomyRuntime::Q16_ONE};
        gr._good_target_inventory_days_q16 = {NativeEconomyRuntime::Q16_ONE};
        gr._survival_food_good_mask = {0};
        gr._survival_clothing_good_mask = {0};
        gr._profession_ids = {"merchant", "miner"};
        gr._ethnicity_ids = {"default"};
        gr._signatures = {{0, 0, -1}, {1, 0, -1}};
        gr._resource_ids = {"gold_ore"};
        gr.resource_stock_lanes().assign(1, 1000000);
        gr.resource_remaining_lanes() = {1000000};
        gr.resource_lane_generation_lanes() = {0};
        gr._resource_current_generation = 0;
        gr._resource_safe_harvest_q16 = 0;
        gr._epoch_cell_country = {0};
        gr._epoch_country_building_type_offsets = {0, 1};
        gr._epoch_country_building_type_indices = {0};
        NativeEconomyRuntime::BuildingType placer;
        placer.kind = 0;
        placer.owner_slots_per_building = 1;
        placer.owner_profession_id = 0;
        placer.employee_begin = 0;
        placer.employee_count = 1;
        placer.output_begin = 0;
        placer.output_count = 1;
        placer.resource_begin = 0;
        placer.resource_count = 1;
        gr._building_types = {placer};
        gr._building_type_ids = {"placer_gold_working"};
        gr._building_employee_roles = {{1, 1, 0}};
        gr._building_outputs = {{0, 500}};
        gr._building_resources = {{0, 120, 0, 0}};

        NativeEconomyRuntime::BuildingInvestmentCellContext ctx(0);
        ctx.capture_investment_diagnostics = true;
        ctx.cell_population = 10;
        ctx.cell_profession_population = {10, 0}; // 0 miners in cell
        gr._investment_diagnostics.clear();
        gr.investment_evaluate_cell_types(ctx);
        if (gr._investment_diagnostics.size() != 1 ||
            gr._investment_diagnostics[0].shortage_q16 != NativeEconomyRuntime::Q16_ONE ||
            gr._investment_diagnostics[0].driver_utilization_q16 != NativeEconomyRuntime::Q16_ONE ||
            gr._investment_diagnostics[0].rejection_reason ==
                NativeEconomyRuntime::INVESTMENT_REJECTION_NO_COST_ADVANTAGE) {
            error = "monetary_employer_investment_blocked_without_preexisting_miners";
            return false;
        }

        // Refusal check: with zero local ore reserve, the same candidate must
        // be rejected rather than generating a fake executable output signal.
        gr.resource_stock_lanes().assign(1, 0);
        gr.resource_remaining_lanes() = {0};
        gr._investment_diagnostics.clear();
        gr.investment_evaluate_cell_types(ctx);
        if (gr._investment_diagnostics.size() != 1 ||
            gr._investment_diagnostics[0].shortage_q16 != 0 ||
            gr._investment_diagnostics[0].rejection_reason !=
                NativeEconomyRuntime::INVESTMENT_REJECTION_RESOURCE) {
            error = "monetary_employer_investment_did_not_refuse_missing_ore";
            return false;
        }
    }

#include "economy_runtime_building_metrics_tests_merchant.inc"

    // Regression: retained non-food output consumed in-kind must be credited
    // at its full market-price value in last_in_kind_livelihood_value and
    // projected_owner_income_per_day rather than capped at this building's
    // owner living cost.
    {
        auto in_kind_rt = std::make_unique<NativeEconomyRuntime>();
        auto &ir = *in_kind_rt;
        ir._cell_count = 1;
        ir._epoch_days = 1;
        ir._epoch_active_tax_mask = 0;
        ir.market_store().market_count = 1;
        ir.market_store().good_count = 1;
        ir.market_store().cell_to_market = {0};
        ir.market_store().price = {65000};
        ir.market_store().stock = {0};
        ir._good_ids = {"logs"};
        ir._good_storage_modes = {0};
        ir._good_monetary_issue_values = {0};
        ir._need_ids = {"fuel"};
        ir._ethnicity_need_factor_q16 = {NativeEconomyRuntime::Q16_ONE};
        ir._survival_food_good_mask = {0};
        ir._building_cell_offsets = {0, 1};
        ir._signatures = {{0, 0, 0}};
        ir._plans = {{0, 1}};
        NativeEconomyRuntime::Need need;
        need.stable_id = 0;
        need.base_qty_per_person = 1000;
        need.living_cost_weight_q16 = NativeEconomyRuntime::Q16_ONE;
        need.variant_begin = 0;
        need.variant_count = 1;
        ir._needs = {need};
        NativeEconomyRuntime::VariantChoice choice;
        choice.preference_q16 = NativeEconomyRuntime::Q16_ONE;
        choice.component_begin = 0;
        choice.component_count = 1;
        ir._variants = {choice};
        ir._components = {{0, 400}}; // living cost = 26000
        NativeEconomyRuntime::BuildingType camp;
        camp.owner_slots_per_building = 2;
        camp.owner_profession_id = 0;
        camp.output_count = 1;
        camp.output_begin = 0;
        ir._building_types = {camp};
        ir._building_outputs = {{0, 1600}};
        NativeEconomyRuntime::BuildingGroup group;
        group.cell = 0;
        group.type_id = 0;
        group.owner_signature_id = 0;
        group.count = 1;
        group.filled_owner = 1;
        group.last_output = 1600;
        group.last_sold = 0;
        group.last_discarded = 0;
        group.last_observed_capacity_days_q16 = NativeEconomyRuntime::Q16_ONE / 2;
        ir.append_building_group(group);
        ir._building_owner_livelihood_credit = {104000}; // 1600 * 65000 / 1000
        int64_t sat = 0;
        int64_t restarted = 0;
        int64_t failed = 0;
        ir.finalize_household_building_cell(0, sat, restarted, failed);
        if (ir.building_view(0).last_in_kind_livelihood_value != 104000) {
            error = "in_kind_livelihood_value_capped_below_market_value";
            return false;
        }
        const int64_t income = ir.projected_owner_income_per_day(
            ir.building_view(0), sat);
        if (income != 104000) {
            error = "projected_owner_income_did_not_use_full_in_kind_market_value";
            return false;
        }
    }

#include "economy_runtime_building_metrics_tests_joint_output.inc"
#include "economy_runtime_building_metrics_tests_military.inc"
    return true;
}

// Regression: commit_ready_construction(..., true) must prune zero-count
// building rows even when ModifierRuntime has no live identity for them;
// otherwise the tombstone remains in _building_cell_offsets and aborts the
// next BUILDING_PLAN with building_economic_plan_group_invalid.
bool EconomyTargetSelectorTests::run_prune_zero_group(
        NativeEconomyRuntime &rt, std::string &error) {
    rt._cell_count = 1;
    rt._epoch_days = 1;
    rt._epoch_active = true;
    rt._epoch_id = 10;
    rt._epoch_country_count = 1;
    rt._epoch_cell_country = {0};
    rt._epoch_country_building_available = {1};
    rt._epoch_country_good_available = {1};
    rt.market_store().market_count = 1;
    rt.market_store().good_count = 1;
    rt.market_store().cell_to_market = {0};
    rt.market_store().price = {1000};
    rt.market_store().stock = {1000};
    rt._good_ids = {"wood"};
    rt._good_storage_modes = {0};
    rt._good_monetary_issue_values = {0};
    rt._survival_food_good_mask = {0};
    rt._survival_clothing_good_mask = {0};
    rt._market_signals.clear(1);
    rt._labor_signals.clear(1);
    rt.population_store().clear(1);
    rt._merchant_offsets = {0, 0};
    rt._building_types.resize(1);
    rt._building_type_ids = {"test_zero_group"};
    rt._building_types[0].owner_slots_per_building = 1;
    rt._building_types[0].owner_profession_id = 0;
    rt._signatures = {{0, 0, 0}};
    rt._plans = {{0, 1}};
    NativeEconomyRuntime::BuildingGroup dead;
    dead.cell = 0;
    dead.type_id = 0;
    dead.owner_signature_id = 0;
    dead.count = 0;
    rt.append_building_group(dead);
    rt._building_cell_offsets = {0, 1};
    rt._building_active_cells = {0};
    // Verify BUILDING_PLAN rejects the stale zero-count row with full scene fields.
    {
        NativeEconomyRuntime::BuildingPlanResult bad_result;
        std::string bad_error;
        std::vector<int32_t> plan_cells = {0};
        if (rt.prepare_building_economic_plan_body(0, 1, &plan_cells, bad_result, bad_error)) {
            error = "building_plan_accepted_zero_group";
            return false;
        }
        if (bad_error != "building_economic_plan_group_invalid" ||
            bad_result.failed_active_cell != 0 ||
            bad_result.failed_cell != 0 ||
            bad_result.failed_group_index != 0 ||
            bad_result.failed_type_id != 0 ||
            bad_result.failed_count != 0) {
            error = "building_plan_zero_group_diagnostics_mismatch";
            return false;
        }
    }
    std::vector<int32_t> changed_cells;
    if (!rt.commit_ready_construction(changed_cells, true)) {
        error = "commit_ready_construction_zero_group_did_not_report_change";
        return false;
    }
    if (rt.building_count() != 0) {
        error = "commit_ready_construction_left_unregistered_zero_group";
        return false;
    }
    // Verify sync_owned_columns_to_production() prunes zero-count groups when
    // called outside an active epoch instead of leaving tombstones for the next
    // BUILDING_PLAN.
    {
        NativeEconomyRuntime::BuildingGroup live;
        live.cell = 0;
        live.type_id = 0;
        live.owner_signature_id = 0;
        live.count = 1;
        rt.append_building_group(live);
        rt._building_cell_offsets = {0, 1};
        rt._building_active_cells = {0};
        rt._epoch_active = false;
        rt._pending_building_topology_rebuild = false;
        RuntimeEconomyOwnedState owned;
        owned.population.funds = rt.population_store().funds;
        owned.population.epoch_income = rt.population_store().epoch_income;
        owned.population.epoch_expense = rt.population_store().epoch_expense;
        owned.population.population = rt.population_store().population;
        owned.population.owner_employed = rt.population_store().owner_employed;
        owned.population.employee_employed = rt.population_store().employee_employed;
        owned.market.stock = rt.market_store().stock;
        owned.building.captured = true;
        owned.buildings.group_units.assign(1, 0);
        if (!rt.sync_owned_columns_to_production(owned, error)) {
            return false;
        }
        if (rt.building_count() != 0 || rt._pending_building_topology_rebuild) {
            error = "sync_owned_columns_left_zero_group_outside_epoch";
            return false;
        }
#include "economy_runtime_building_metrics_tests_prune_zero.inc"
        rt._epoch_active = true;
    }
    NativeEconomyRuntime::BuildingPlanResult plan_result;
    std::vector<int32_t> plan_cells = {0};
    if (!rt.prepare_building_economic_plan_body(0, 1, &plan_cells, plan_result, error)) {
        return false;
    }
    return true;
}

// Regression: military requisition translates a cell id through
// cell_to_market before emitting COMMAND_REMOVE_STOCK (which expects a market
// index). Verify merged-market mapping and rejection of invalid/unmapped cells.
bool EconomyTargetSelectorTests::run_military_market_for_cell(std::string &error) {
    NativeEconomyRuntime rt;
    rt.market_store().market_count = 2;
    rt.market_store().good_count = 1;
    rt.market_store().cell_to_market = {1, 1, 0, -1, 2};
    rt.market_store().stock = {500, 900};
    if (rt.military_market_for_cell(0) != 1 ||
        rt.military_market_for_cell(1) != 1 ||
        rt.military_market_for_cell(2) != 0) {
        error = "military_market_for_cell_merged_mapping_mismatch";
        return false;
    }
    if (rt.military_market_for_cell(-1) != -1 ||
        rt.military_market_for_cell(3) != -1 ||
        rt.military_market_for_cell(4) != -1 ||
        rt.military_market_for_cell(5) != -1) {
        error = "military_market_for_cell_accepted_invalid_cell";
        return false;
    }
    return true;
}

} // namespace pk
