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
