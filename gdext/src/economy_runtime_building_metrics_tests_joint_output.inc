    // Regression 4: multi-output building (e.g. hunting camp producing meat +
    // fur) must let a deficit-backed byproduct drive investment when the
    // higher-value primary output has no deficit, while still refusing when
    // neither output has a deficit.
    {
        auto joint_rt = std::make_unique<NativeEconomyRuntime>();
        auto &jr = *joint_rt;
        jr._cell_count = 1;
        jr._epoch_days = 1;
        jr._epoch_active = true;
        jr._epoch_country_count = 1;
        jr._epoch_country_building_available = {1};
        jr._startup_demand_runtime_mode = 0;
        jr.market_store().market_count = 1;
        jr.market_store().good_count = 2;
        jr.market_store().cell_to_market = {0};
        jr.market_store().price = {16000, 24000};
        jr.market_store().stock = {20000, 0};
        jr.market_store().demand_ema = {5000, 2000};
        jr.market_store().last_shortage_q16 = {0, static_cast<uint16_t>(NativeEconomyRuntime::Q16_ONE - 1)};
        // Without CSR keys market_signal_index returns -1 for both goods,
        // making the primary appear to have no supply despite its EMA.
        jr._market_signals.clear(1);
        jr._market_signals.cell_offsets = {0, 2};
        jr._market_signals.good_ids = {0, 1};
        jr._market_signals.cost_anchor_price = {0, 0};
        jr._market_signals.offered_supply_ema = {5000, 0};
        jr._market_signals.business_demand_ema = {0, 0};
        jr._market_signals.realized_withdrawal_ema = {5000, 0};
        jr._good_ids = {"meat", "fur"};
        jr._good_storage_modes = {0, 0};
        jr._good_monetary_issue_values = {0, 0};
        jr._good_merchant_buy_factor_q16 = {NativeEconomyRuntime::Q16_ONE, NativeEconomyRuntime::Q16_ONE};
        jr._good_target_inventory_days_q16 = {NativeEconomyRuntime::Q16_ONE, NativeEconomyRuntime::Q16_ONE};
        jr._survival_food_good_mask = {1, 0};
        jr._survival_clothing_good_mask = {0, 1};
        jr._building_cell_offsets = {0, 0};
        // Even an empty recipe needs its terminal CSR offset, otherwise
        // material validation rejects both cases before the cost gate.
        jr._building_construction_candidate_offsets = {0};
        jr._good_default_price = {16000, 24000};
        jr.population_store().clear(1);
        jr._merchant_offsets = {0, 0};
        jr._profession_ids = {"forager"};
        jr._ethnicity_ids = {"default"};
        jr._signatures = {{0, 0, -1}};
        jr._epoch_cell_country = {0};
        jr._epoch_country_building_type_offsets = {0, 1};
        jr._epoch_country_building_type_indices = {0};
        NativeEconomyRuntime::BuildingType camp;
        camp.kind = 0;
        camp.owner_slots_per_building = 1;
        camp.owner_profession_id = 0;
        camp.output_begin = 0;
        camp.output_count = 2;
        jr._building_types = {camp};
        jr._building_type_ids = {"stone_age_hunting_camp"};
        jr._building_outputs = {{0, 2000}, {1, 320}};

        NativeEconomyRuntime::BuildingInvestmentCellContext ctx(0);
        ctx.capture_investment_diagnostics = true;
        ctx.cell_population = 10;
        ctx.cell_profession_population = {10};
        jr._investment_diagnostics.clear();
        jr.investment_evaluate_cell_types(ctx);
        if (jr._investment_diagnostics.size() != 1 ||
            jr._investment_diagnostics[0].driver_good_id != 1 ||
            jr._investment_diagnostics[0].driver_utilization_q16 != NativeEconomyRuntime::Q16_ONE ||
            jr._investment_diagnostics[0].shortage_q16 <= 0 ||
            jr._investment_diagnostics[0].rejection_reason ==
                NativeEconomyRuntime::INVESTMENT_REJECTION_MATERIALS ||
            jr._investment_diagnostics[0].rejection_reason ==
                NativeEconomyRuntime::INVESTMENT_REJECTION_NO_COST_ADVANTAGE) {
            error = "joint_output_byproduct_shortage_did_not_drive_investment";
            return false;
        }

        // Refusal check: when both outputs have zero deficit, the primary
        // output remains the driver and investment rejects with no advantage.
        jr.market_store().stock = {20000, 20000};
        jr.market_store().demand_ema = {5000, 1000};
        jr.market_store().last_shortage_q16 = {0, 0};
        jr._market_signals.offered_supply_ema = {5000, 2000};
        jr._market_signals.realized_withdrawal_ema = {5000, 1000};
        jr._investment_diagnostics.clear();
        jr.investment_evaluate_cell_types(ctx);
        if (jr._investment_diagnostics.size() != 1 ||
            jr._investment_diagnostics[0].driver_good_id != 0 ||
            jr._investment_diagnostics[0].shortage_q16 != 0 ||
            jr._investment_diagnostics[0].rejection_reason !=
                NativeEconomyRuntime::INVESTMENT_REJECTION_NO_COST_ADVANTAGE) {
            error = "joint_output_without_deficit_did_not_refuse_investment";
            return false;
        }

        // Both inputs have full coverage. The second costs less per effective
        // unit (500 * 24 vs 1000 * 16). Reprice at half scale, then switch
        // between local and overflow output storage without changing totals.
        constexpr int32_t one = NativeEconomyRuntime::Q16_ONE;
        // One producer can occupy demand for two goods in a singleton market.
        // Confirm both claims are market-wide, and a new epoch clears both.
        jr._market_cell_offsets = {0, 1};
        jr.reserve_shared_output(0, 0, one / 2, -1, 0);
        if (jr._shared_investment_flows[0].capacity != 1000 ||
            jr._shared_investment_flows[1].capacity != 160 ||
            jr.shared_investment_flow(0, 0) != nullptr) {
            error = "investment_single_market_byproduct_reservation";
            return false;
        }
        jr.prepare_shared_investment_flows();
        if (!jr._shared_investment_flows.empty()) {
            error = "investment_previous_epoch_capacity_reused";
            return false;
        }
        // The same type is offered from two settlements. Replacing one
        // historical quote must preserve the other settlement's contribution.
        jr._market_cell_offsets = {0, 2};
        NativeEconomyRuntime::InvestmentIncumbentRecord first_offer;
        first_offer.cell = 0;
        first_offer.output_good = 1;
        first_offer.type_id = 0;
        first_offer.daily_offered_capacity = 100;
        first_offer.settled_unit_cost = 30;
        auto second_offer = first_offer;
        second_offer.cell = 1;
        second_offer.daily_offered_capacity = 50;
        second_offer.settled_unit_cost = 90;
        jr.adjust_market_competitor(0, first_offer, false);
        jr.adjust_market_competitor(0, second_offer, false);
        jr.adjust_market_competitor(0, first_offer, true);
        first_offer.daily_offered_capacity = 10;
        jr.adjust_market_competitor(0, first_offer, false);
        const auto *shared_quote = jr.shared_investment_flow(0, 1);
        if (!shared_quote || shared_quote->competitors.size() != 1 ||
            shared_quote->competitors[0].quantity != 60 ||
            shared_quote->competitors[0].weighted_cost != 4800) {
            error = "investment_shared_market_quote_double_counted";
            return false;
        }
        jr._market_cell_offsets.clear();
        jr._shared_investment_flows.clear();
        jr._building_types[0].input_begin = 0;
        jr._building_types[0].input_count = 1;
        jr._building_inputs = {{0, 1000, 0, 2, one}};
        jr._building_input_candidates = {{0, one}, {1, 2 * one}};
        NativeEconomyRuntime::BuildingGroup lot;
        lot.cell = 0;
        lot.type_id = 0;
        lot.owner_signature_id = 0;
        lot.count = 1;
        lot.last_observed_capacity_days_q16 = one;
        lot.last_climate_capacity_q16 = one;
        jr.append_building_group(lot);
        int64_t quote_sat = 0;
        const auto sample = [&]() {
            return jr.owner_opportunity_quote_uncached(jr.building_view(0), one / 2, one, quote_sat);
        };
        const auto small = sample();
        jr._building_types[0].output_count = 6;
        jr._building_outputs = {{0, 800}, {1, 120}, {0, 600}, {1, 100}, {0, 600}, {1, 100}};
        const auto large = sample();
        jr._building_types[0].output_count = 2;
        jr._building_outputs = {{0, 2000}, {1, 320}};
        if (small.input_cost != 6000 || small.actual_output != 1160 ||
            !(large == small) || !(sample() == small) || quote_sat != 0) {
            error = "owner_quote_changed_input_winner_or_output_partition";
            return false;
        }

        // Construction ranks stock coverage before efficiency-adjusted price.
        // A market with no offer, production capability or startup source
        // cannot supply the cheapest option just because it has a price.
        jr._building_construction_goods = {{0, 1001}};
        jr._building_construction_candidate_offsets = {0, 2};
        jr._building_construction_candidates = {{0, one}, {1, 2 * one}};
        jr._investment_good_type_offsets = {0, 0, 0};
        jr._epoch_country_good_available = {0, 0};
        jr._good_technology_offsets.clear();
        jr._market_signals.offered_supply_ema = {0, 0};
        int64_t physical = 0;
        auto material = [&]() {
            return jr.select_startup_construction_candidate(0, 0, physical);
        };
        if (material() != 1 || physical != 501) {
            error = "startup_material_efficiency_or_rounding";
            return false;
        }
        jr.market_store().stock = {1001, 500};
        if (material() != 0 || physical != 1001) {
            error = "startup_material_partial_coverage_won";
            return false;
        }
        jr.market_store().stock = {0, 0};
        if (material() != -1 || physical != 0) {
            error = "startup_material_empty_without_source";
            return false;
        }
        jr._epoch_country_good_available[1] = 1;
        if (material() != 1 || physical != 501) {
            error = "startup_material_empty_with_frozen_capability";
            return false;
        }

        // Two owners produce the same recipe at different costs. Equipment
        // doubled one lot's actual output. A repeated review (including one
        // with a rebuilt index) may never add the previous offer to it.
        jr._epoch_country_building_type_offsets = {0, 0};
        jr._building_types[0].input_count = 0;
        jr.building_at(0).last_output = 4640;
        jr.building_at(0).last_capacity_q16 = one;
        jr.building_at(0).last_input_cost = 23200;
        lot.last_output = 2320;
        lot.last_capacity_q16 = one;
        lot.last_input_cost = 46400;
        jr.append_building_group(lot);
        jr._building_cell_offsets = {0, 2};
        for (int pass = 0; pass < 3; ++pass) {
            if (pass == 2) jr._investment_history_index.clear();
            jr.investment_evaluate_cell_types(ctx);
            if (jr._investment_incumbent_records.size() != 2 ||
                jr._investment_incumbent_lanes_scratch.size() != 4 ||
                jr._investment_incumbent_records[0].daily_offered_capacity != 6000 ||
                jr._investment_incumbent_records[1].daily_offered_capacity != 960) {
                error = "investment_cost_history_duplicated_or_lost_equipment_output";
                return false;
            }
        }
        jr.building_at(0).operating_state = 1;
        jr.building_at(1).count = 0;
        jr.investment_evaluate_cell_types(ctx);
        if (!jr._investment_incumbent_lanes_scratch.empty()) {
            error = "investment_dismantled_or_suspended_history_still_competing";
            return false;
        }
    }
