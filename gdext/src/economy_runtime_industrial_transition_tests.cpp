#include "economy_runtime.h"
#include "economy_runtime_building_investment_internal.h"
#include "economy_runtime_test_access.h"

#include <memory>
#include <string>
#include <vector>

namespace pk {

bool EconomyTargetSelectorTests::run_industrial_transition_mechanisms(std::string &error) {
    using Rt = NativeEconomyRuntime;

    // 1. Maintenance utilization elasticity: 35% fixed floor + 65% active wear,
    //    with safe clamping on out-of-range inputs.
    {
        if (Rt::maintenance_utilization_scale_q16(0) != Rt::MAINTENANCE_FIXED_SHARE_Q16) {
            error = "maint_scale_zero_mismatch";
            return false;
        }
        if (Rt::maintenance_utilization_scale_q16(Rt::Q16_ONE) != Rt::Q16_ONE) {
            error = "maint_scale_full_mismatch";
            return false;
        }
        const int64_t scale_22 = Rt::maintenance_utilization_scale_q16(14418);
        if (scale_22 < 32200 || scale_22 > 32400) {
            error = "maint_scale_22pct_mismatch";
            return false;
        }
        if (Rt::maintenance_utilization_scale_q16(-50000) != Rt::MAINTENANCE_FIXED_SHARE_Q16 ||
            Rt::maintenance_utilization_scale_q16(Rt::Q16_ONE * 4) != Rt::Q16_ONE) {
            error = "maint_scale_clamp_failed";
            return false;
        }
    }

    // 2. Shelf-stock clearing in pricing: 45 days of storable shelf stock under
    //    a 60-day target must depress price; genuine shortage must still raise
    //    price; non-storable goods must ignore shelf stock suppression.
    {
        auto rt = std::make_unique<Rt>();
        rt->_cell_count = 1;
        rt->_good_ids = {"plastic", "electricity"};
        rt->_good_storage_modes = {0, 1};
        rt->_good_default_price = {1000, 1000};
        rt->_good_reference_max_price = {10000, 10000};
        rt->_good_target_inventory_days_q16 = {Rt::Q16_ONE * 60, Rt::Q16_ONE};
        rt->_good_excess_demand_weight_q16 = {Rt::Q16_ONE, Rt::Q16_ONE};
        rt->_good_inventory_weight_q16 = {Rt::Q16_ONE / 2, Rt::Q16_ONE / 2};
        rt->_good_shortage_weight_q16 = {Rt::Q16_ONE, Rt::Q16_ONE};
        rt->_good_cost_anchor_weight_q16 = {0, 0};
        rt->_good_demand_price_elasticity_q16 = {Rt::Q16_ONE, Rt::Q16_ONE};
        rt->_good_price_adjust_q16 = {Rt::Q16_ONE / 4, Rt::Q16_ONE / 4};
        rt->_good_inactive_reversion_weight_q16 = {0, 0};
        rt->_good_monetary_issue_values = {0, 0};
        rt->_survival_food_good_mask = {0, 0};
        rt->_survival_clothing_good_mask = {0, 0};
        auto &ms = rt->market_store();
        ms.market_count = 1;
        ms.good_count = 2;
        ms.cell_to_market = {0};
        ms.price = {1000, 1000};
        ms.stock = {45000, 45000};
        ms.demand_ema = {1000, 1000};
        ms.last_shortage_q16 = {0, 0};
        rt->_market_signals.clear(1);
        rt->_market_signals.cell_offsets = {0, 2};
        rt->_market_signals.good_ids = {0, 1};
        rt->_market_signals.cost_anchor_price = {0, 0};
        rt->_market_signals.offered_supply_ema = {0, 0};
        rt->_market_signals.business_demand_ema = {0, 0};
        rt->_market_signals.realized_withdrawal_ema = {0, 0};

        int64_t sat = 0;
        const auto basis_excess = rt->price_basis(0, 0, 1000, 45000, 0, 0, sat);
        if (!basis_excess.suppress_low_stock_premium || basis_excess.pressure.excess_q16 >= 0) {
            error = "shelf_stock_did_not_depress_excess_q16";
            return false;
        }
        const int64_t inv_excess = rt->inventory_pressure(
            basis_excess.pressure.inventory_target, 45000, sat);
        const auto finished_excess = rt->finish_pressure(basis_excess, 0, inv_excess, sat);
        if (finished_excess.change_q16 >= 0) {
            error = "shelf_stock_45d_still_inflated_price";
            return false;
        }

        const auto basis_short = rt->price_basis(0, 0, 1000, 0, Rt::Q16_ONE, 0, sat);
        if (basis_short.suppress_low_stock_premium) {
            error = "true_shortage_wrongly_suppressed_premium";
            return false;
        }
        const int64_t inv_short = rt->inventory_pressure(
            basis_short.pressure.inventory_target, 0, sat);
        const auto finished_short = rt->finish_pressure(basis_short, 0, inv_short, sat);
        if (finished_short.change_q16 <= 0) {
            error = "true_shortage_failed_to_raise_price";
            return false;
        }

        const auto basis_nonstorable = rt->price_basis(0, 1, 1000, 45000, 0, 1, sat);
        if (basis_nonstorable.suppress_low_stock_premium) {
            error = "nonstorable_good_wrongly_used_shelf_suppression";
            return false;
        }
    }

    // 3. O(1) shared-market hard-input reservation and refusal of bad inputs.
    {
        auto rt = std::make_unique<Rt>();
        rt->_cell_count = 2;
        rt->_good_ids = {"chemicals", "plastic"};
        rt->_good_storage_modes = {0, 0};
        rt->_good_monetary_issue_values = {0, 0};
        auto &ms = rt->market_store();
        ms.market_count = 1;
        ms.good_count = 2;
        ms.cell_to_market = {0, 0};
        ms.price = {1000, 2000};
        ms.stock = {1000, 0};
        rt->_market_cell_offsets = {0, 2};
        rt->_market_cells = {0, 1};
        rt->_shared_investment_flows.clear();

        Rt::BuildingType chem_consumer;
        chem_consumer.kind = 1;
        chem_consumer.input_begin = 0;
        chem_consumer.input_count = 1;
        rt->_building_types = {chem_consumer};
        rt->_building_inputs = {{0, 100, 0, 1, Rt::Q16_ONE}};
        rt->_building_input_candidates = {{0, Rt::Q16_ONE}};

        rt->reserve_shared_input(0, 0, Rt::Q16_ONE * 2);
        rt->reserve_shared_input(1, 0, Rt::Q16_ONE);
        if (rt->shared_input_reserved(0, 0) != 300 ||
            rt->shared_input_reserved(0, 1) != 0) {
            error = "shared_input_reservation_sum_mismatch";
            return false;
        }
        // Refused invalid / boundary inputs must not mutate state.
        rt->reserve_shared_input(-1, 0, Rt::Q16_ONE);
        rt->reserve_shared_input(2, 0, Rt::Q16_ONE);
        rt->reserve_shared_input(0, -1, Rt::Q16_ONE);
        rt->reserve_shared_input(0, 1, Rt::Q16_ONE);
        rt->reserve_shared_input(0, 0, 0);
        rt->reserve_shared_input(0, 0, -Rt::Q16_ONE);
        if (rt->shared_input_reserved(0, 0) != 300 ||
            rt->shared_input_reserved(-1, 0) != 0 ||
            rt->shared_input_reserved(0, 2) != 0) {
            error = "shared_input_reservation_accepted_invalid_input";
            return false;
        }
    }

    // 4. Merchant service post profit pool attribution weighted by service maturity.
    {
        auto rt = std::make_unique<Rt>();
        rt->_cell_count = 1;
        rt->_epoch_days = 1;
        rt->_merchant_profession_id = 0;
        rt->_merchant_service_post_share_q16 = Rt::Q16_ONE;
        auto &ms = rt->market_store();
        ms.market_count = 1;
        ms.good_count = 1;
        ms.cell_to_market = {0};
        rt->_market_cell_offsets = {0, 1};
        rt->_market_cells = {0};
        rt->_merchant_household_retail_by_market = {18000};
        rt->_market_merchant_population = {2};
        rt->_merchant_offsets = {0, 0};

        Rt::BuildingType primitive_post;
        primitive_post.kind = 2;
        primitive_post.owner_slots_per_building = 1;
        primitive_post.owner_profession_id = 0;
        primitive_post.output_count = 0;
        Rt::BuildingType modern_exchange;
        modern_exchange.kind = 2;
        modern_exchange.owner_slots_per_building = 1;
        modern_exchange.owner_profession_id = 0;
        modern_exchange.output_count = 0;
        rt->_building_types = {primitive_post, modern_exchange};
        rt->_investment_maturity_ranks = {1, 4};

        Rt::BuildingGroup g0;
        g0.cell = 0;
        g0.type_id = 0;
        g0.owner_signature_id = 0;
        g0.count = 1;
        g0.filled_owner = 1;
        rt->append_building_group(g0);
        rt->_building_cell_offsets = {0, 1};
        rt->_building_active_cells = {0};

        int64_t sat = 0;
        const int64_t single_tier = rt->merchant_retail_owner_income_per_day(0, 1, 0, sat, 0);
        if (single_tier != 9000) {
            error = "merchant_single_tier_income_mismatch";
            return false;
        }

        Rt::BuildingGroup g1;
        g1.cell = 0;
        g1.type_id = 1;
        g1.owner_signature_id = 0;
        g1.count = 1;
        g1.filled_owner = 1;
        rt->append_building_group(g1);
        rt->_building_cell_offsets = {0, 2};

        const int64_t prim_income = rt->merchant_retail_owner_income_per_day(0, 1, 0, sat, 0);
        const int64_t mod_income = rt->merchant_retail_owner_income_per_day(0, 1, 0, sat, 1);
        if (mod_income <= prim_income * 7 || prim_income + mod_income != 18000) {
            error = "merchant_multi_tier_attribution_mismatch";
            return false;
        }
    }

    // 5. Era consumption elasticity: keeps survival food & early eras at 1.0x
    //    while lifting comfort and luxury demand at higher eras; refuses bad cell.
    {
        auto rt = std::make_unique<Rt>();
        rt->_cell_count = 2;
        rt->_epoch_cell_country = {0, 1};
        rt->_technology_ids.resize(11);
        rt->_technology_era_milestone_indices = {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10};
        rt->_epoch_country_technology_words = 1;
        rt->_epoch_country_technologies = {
            (uint64_t{1} << 0) | (uint64_t{1} << 1),
            (uint64_t{1} << 0) | (uint64_t{1} << 8)
        };
        rt->_survival_food_need_mask = {1, 0, 0, 0};

        Rt::Need survival_food;
        survival_food.stable_id = 0;
        survival_food.satisfaction_tier = Rt::SAT_DIM_BASIC;
        Rt::Need basic_nonfood;
        basic_nonfood.stable_id = 1;
        basic_nonfood.satisfaction_tier = Rt::SAT_DIM_BASIC;
        Rt::Need comfort;
        comfort.stable_id = 2;
        comfort.satisfaction_tier = Rt::SAT_DIM_COMFORT;
        Rt::Need luxury;
        luxury.stable_id = 3;
        luxury.satisfaction_tier = Rt::SAT_DIM_LUXURY;

        int64_t sat = 0;
        if (rt->tech_consumption_factor_q16(0, survival_food, sat) != Rt::Q16_ONE ||
            rt->tech_consumption_factor_q16(0, comfort, sat) != Rt::Q16_ONE ||
            rt->tech_consumption_factor_q16(0, luxury, sat) != Rt::Q16_ONE) {
            error = "era1_consumption_factor_not_unity";
            return false;
        }
        const int64_t f_food = rt->tech_consumption_factor_q16(1, survival_food, sat);
        const int64_t f_basic = rt->tech_consumption_factor_q16(1, basic_nonfood, sat);
        const int64_t f_comfort = rt->tech_consumption_factor_q16(1, comfort, sat);
        const int64_t f_luxury = rt->tech_consumption_factor_q16(1, luxury, sat);
        if (f_food != Rt::Q16_ONE || f_basic != Rt::Q16_ONE ||
            !(f_comfort > Rt::Q16_ONE && f_luxury > f_comfort)) {
            error = "era8_consumption_ladder_invalid";
            return false;
        }
        if (rt->tech_consumption_factor_q16(-1, luxury, sat) != Rt::Q16_ONE ||
            rt->tech_consumption_factor_q16(99, luxury, sat) != Rt::Q16_ONE) {
            error = "invalid_cell_consumption_factor_not_unity";
            return false;
        }
    }

    // 6. Cash-bleeding zero-output zombie factory accumulates severe_loss_cycles,
    //    whereas a zero-cost silent idle group is never penalized.
    {
        auto rt = std::make_unique<Rt>();
        rt->_cell_count = 1;
        rt->_epoch_active = true;
        rt->_epoch_days = 1;
        rt->_epoch_cell_country = {0};
        rt->_epoch_country_count = 1;
        rt->_epoch_country_building_available = {1};
        rt->_good_ids = {"plastic"};
        rt->_good_storage_modes = {0};
        rt->_good_default_price = {1000};
        rt->_good_reference_max_price = {10000};
        rt->_good_target_inventory_days_q16 = {Rt::Q16_ONE * 10};
        rt->_good_merchant_buy_factor_q16 = {Rt::Q16_ONE};
        rt->_good_monetary_issue_values = {0};
        rt->_survival_food_good_mask = {0};
        rt->_survival_clothing_good_mask = {0};
        auto &ms = rt->market_store();
        ms.market_count = 1;
        ms.good_count = 1;
        ms.cell_to_market = {0};
        ms.price = {1000};
        ms.stock = {1000};
        ms.demand_ema = {1000};
        ms.last_shortage_q16 = {0};
        rt->_market_signals.clear(1);
        rt->_trade_flows.clear();
        rt->_labor_signals.clear(1);
        rt->population_store().clear(1);
        rt->_merchant_offsets = {0, 0};
        rt->_signatures = {{0, 0, -1}};
        rt->_plans = {{0, 0}};

        Rt::BuildingType factory;
        factory.kind = 1;
        factory.owner_slots_per_building = 1;
        factory.owner_profession_id = 0;
        factory.output_begin = 0;
        factory.output_count = 1;
        factory.production_climate_profile_id = -1;
        rt->_building_types = {factory};
        rt->_building_type_ids = {"test_factory"};
        rt->_building_outputs = {{0, 1000}};

        Rt::BuildingGroup bleeding;
        bleeding.cell = 0;
        bleeding.type_id = 0;
        bleeding.owner_signature_id = 0;
        bleeding.count = 1;
        bleeding.filled_owner = 1;
        bleeding.last_observed_capacity_days_q16 = Rt::Q16_ONE;
        bleeding.last_output = 0;
        bleeding.last_revenue = 0;
        bleeding.last_maintenance_cost = 5000;
        rt->append_building_group(bleeding);

        Rt::BuildingGroup silent;
        silent.cell = 0;
        silent.type_id = 0;
        silent.owner_signature_id = 0;
        silent.count = 1;
        silent.filled_owner = 1;
        silent.last_observed_capacity_days_q16 = Rt::Q16_ONE;
        silent.last_output = 0;
        silent.last_revenue = 0;
        silent.last_maintenance_cost = 0;
        rt->append_building_group(silent);

        rt->_building_cell_offsets = {0, 2};
        rt->_building_active_cells = {0};
        rt->_building_planned_capacity_before_climate_q16 = {Rt::Q16_ONE, Rt::Q16_ONE};
        rt->_building_survival_utilization_floor_q16 = {0, 0};
        rt->_building_merchant_credit_limit = {0, 0};
        rt->_building_recovery_liquidation_eligible = {0, 0};

        Rt::BuildingPlanResult plan_result;
        std::vector<int32_t> plan_cells = {0};
        if (!rt->prepare_building_economic_plan_body(0, 1, &plan_cells, plan_result, error)) {
            return false;
        }
        if (rt->building_view(0).severe_loss_cycles <= 0) {
            error = "bleeding_zero_output_factory_did_not_accumulate_loss_cycles";
            return false;
        }
        if (rt->building_view(1).severe_loss_cycles != 0) {
            error = "zero_cost_silent_group_wrongly_penalized";
            return false;
        }
    }

    return true;
}

} // namespace pk
