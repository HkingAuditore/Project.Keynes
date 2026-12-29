    // Regression 3: merchant service post opportunity quote must deduct
    // owner_living_cost on the same disposable-income basis as producers.
    {
        auto merch_rt = std::make_unique<NativeEconomyRuntime>();
        auto &mr = *merch_rt;
        mr._cell_count = 1;
        mr._epoch_days = 1;
        mr._epoch_active = true;
        mr._epoch_country_count = 1;
        mr._epoch_cell_country = {0};
        mr._epoch_country_building_available = {1};
        mr._epoch_country_variant_available = {1};
        mr._merchant_profession_id = 0;
        mr._merchant_service_post_share_q16 = NativeEconomyRuntime::Q16_ONE / 20;
        mr._merchant_household_retail_by_market = {2000000};
        mr._market_merchant_population = {10};
        mr.market_store().market_count = 1;
        mr.market_store().good_count = 1;
        mr.market_store().cell_to_market = {0};
        mr.market_store().price = {4000};
        mr.market_store().stock = {10000};
        mr.market_store().demand_ema = {10000};
        mr.market_store().last_shortage_q16 = {0};
        mr._good_ids = {"grain"};
        mr._good_storage_modes = {0};
        mr._good_monetary_issue_values = {0};
        mr._need_ids = {"staple_food"};
        mr._ethnicity_need_factor_q16 = {NativeEconomyRuntime::Q16_ONE};
        mr._plans = {{0, 1}};
        NativeEconomyRuntime::Need staple;
        staple.stable_id = 0;
        staple.base_qty_per_person = 1000;
        staple.living_cost_weight_q16 = NativeEconomyRuntime::Q16_ONE;
        staple.variant_begin = 0;
        staple.variant_count = 1;
        mr._needs = {staple};
        NativeEconomyRuntime::VariantChoice choice;
        choice.preference_q16 = NativeEconomyRuntime::Q16_ONE;
        choice.component_begin = 0;
        choice.component_count = 1;
        mr._variants = {choice};
        mr._components = {{0, 1000}};
        mr._signatures = {{0, 0, 0}};
        NativeEconomyRuntime::BuildingType post;
        post.kind = 2;
        post.owner_slots_per_building = 1;
        post.owner_profession_id = 0;
        post.output_count = 0;
        mr._building_types = {post};
        mr._building_type_ids = {"early_merchant_post"};
        NativeEconomyRuntime::BuildingGroup group;
        group.cell = 0;
        group.type_id = 0;
        group.owner_signature_id = 0;
        group.count = 1;
        group.filled_owner = 1;
        mr.append_building_group(group);
        int64_t sat = 0;
        const int64_t gross = mr.merchant_retail_owner_income_per_day(0, 1, 0, sat);
        const int64_t living = mr.living_cost_for_signature(0, 0, -1, sat);
        const auto quote = mr.owner_opportunity_quote(
            mr.building_view(0), NativeEconomyRuntime::Q16_ONE,
            NativeEconomyRuntime::Q16_ONE, sat);
        if (gross <= 0 || living <= 0 ||
            quote.cash_revenue_per_day != gross ||
            quote.owner_living_cost != living ||
            quote.owner_income_per_day != gross - living ||
            quote.disposable_survival_power_per_day != gross - living) {
            error = "merchant_post_opportunity_quote_did_not_deduct_living_cost";
            return false;
        }

        // Before household settlement, another merchant joining the market
        // dilutes a post's receipts even when the post owner is unchanged.
        mr._merchant_household_retail_by_market.clear();
        auto &people = mr.population_store();
        people.clear(1);
        mr._signatures.push_back({0, 1, 0});
        const int32_t other = people.allocate_slot(0, 1);
        if (other < 0) {
            error = "merchant_quote_peer_allocation";
            return false;
        }
        mr._market_merchant_offsets = {0, 1};
        mr._market_merchant_slots = {other};
        NativeEconomyRuntime::LivingCostMemoScope scope(mr, true);
        auto income = [&](int64_t heads) {
            people.population.write_scalar(other, heads, mr.market_mutation_sink());
            return mr.owner_opportunity_quote(mr.building_view(0),
                NativeEconomyRuntime::Q16_ONE, NativeEconomyRuntime::Q16_ONE, sat).cash_receipt;
        };
        const int64_t one = income(1);
        const int64_t two = income(2);
        if (two <= 0 || two != one / 2 || income(1) != one) {
            error = "merchant_post_cached_stale_market_population";
            return false;
        }

        // A cell roster is authoritative when the market has no roster yet.
        // No owner fields change while this other merchant joins or leaves.
        mr._market_merchant_offsets = {0, 0};
        mr._merchant_offsets = {0, 1};
        mr._merchant_slots = {other};
        if (income(1) != one || income(2) != two || income(1) != one) {
            error = "merchant_post_cached_stale_cell_population";
            return false;
        }
        // Once settled, the retail pool and its own denominator take priority.
        mr._merchant_household_retail_by_market = {2000000};
        mr._market_merchant_population = {10};
        if (income(2) != gross || income(3) != gross) {
            error = "merchant_post_settled_population_not_authoritative";
            return false;
        }
        mr._market_merchant_population = {20};
        if (income(3) != gross / 2) {
            error = "merchant_post_cached_stale_settled_population";
            return false;
        }
        mr._merchant_household_retail_by_market = {4000000};
        if (income(3) != gross) {
            error = "merchant_post_cached_stale_retail_pool";
            return false;
        }

        // Regression 4: projected_owner_income_per_day must not return 0 for
        // a merchant post with planned_utilization_q16 == 0 or vacant owner,
        // and must remain invariant across multi-day cadence (days > 1).
        mr._epoch_days = 5;
        mr._merchant_household_retail_by_market = {2000000};
        mr._market_merchant_population = {10};
        const int64_t proj_staffed_5d = mr.projected_owner_income_per_day(mr.building_view(0), sat);
        if (proj_staffed_5d != gross) {
            error = "merchant_post_projected_income_zero_or_scaled_by_days";
            return false;
        }
        const int64_t disp_rev_5d = mr.building_display_revenue(mr.building_view(0), sat);
        if (disp_rev_5d != gross * 5) {
            error = "merchant_post_display_revenue_missing";
            return false;
        }
        mr.buildings_store().filled_owner.write_scalar(0, 0, mr.market_mutation_sink());
        const int64_t proj_vacant = mr.projected_owner_income_per_day(mr.building_view(0), sat);
        if (proj_vacant <= 0) {
            error = "merchant_post_vacant_projected_income_zero";
            return false;
        }
        // Regression 5: steady-state cross-market trade and B2B procurement
        // turnover provide positive merchant post income even with zero
        // household retail.
        mr._merchant_household_retail_by_market = {0};
        mr.market_store().demand_ema = {0};
        mr._trade_flows.clear();
        const int32_t tf0 = mr.trade_flow_index(0, 0, true);
        if (tf0 < 0) {
            error = "merchant_post_trade_flow_alloc_failed";
            return false;
        }
        mr._trade_flows.export_ema = {5000};
        const int64_t trade_only_inc = mr.merchant_retail_owner_income_per_day(0, 1, 0, sat);
        if (trade_only_inc <= 0) {
            error = "merchant_post_steady_trade_turnover_ignored";
            return false;
        }
        mr._trade_flows.clear();
        mr._market_signals.clear(1);
        mr._market_signals.cell_offsets = {0, 1};
        mr._market_signals.good_ids = {0};
        mr._market_signals.business_demand_ema = {5000};
        mr._market_signals.offered_supply_ema = {0};
        mr._market_signals.realized_withdrawal_ema = {0};
        mr._market_signals.cost_anchor_price = {0};
        const int64_t b2b_only_inc = mr.merchant_retail_owner_income_per_day(0, 1, 0, sat);
        if (b2b_only_inc <= 0) {
            error = "merchant_post_b2b_turnover_ignored";
            return false;
        }
    }
