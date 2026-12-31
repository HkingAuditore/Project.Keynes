    {
        // Sold, discarded and joint outputs must never be monetized again
        // at the most valuable survival good's price.
        auto rt = std::make_unique<NativeEconomyRuntime>();
        rt->_cell_count = 1;
        rt->_epoch_days = 1;
        rt->market_store().good_count = 2;
        rt->market_store().cell_to_market = {0};
        rt->market_store().price = {90000, 1000};
        rt->_survival_food_good_mask = {1, 0};
        NativeEconomyRuntime::BuildingType camp;
        camp.owner_slots_per_building = 1;
        camp.output_begin = 0;
        camp.output_count = 2;
        rt->_building_types = {camp};
        rt->_building_outputs = {{0, 1000}, {1, 9000}};
        NativeEconomyRuntime::BuildingGroup group;
        group.cell = group.type_id = 0;
        group.count = group.filled_owner = 1;
        group.last_observed_capacity_days_q16 = NativeEconomyRuntime::Q16_ONE;
        group.last_output = 10000;
        group.last_discarded = 9000;
        group.last_sold = 1000;
        group.last_market_receipt = 12345;
        group.last_input_cost = 300;
        rt->append_building_group(group);
        int64_t saturation = 0;
        if (rt->projected_owner_income_per_day(rt->building_view(0), saturation) != 12045) {
            error = "owner_income_counts_discarded_joint_output";
            return false;
        }
        // A household consumes 500 in kind and funds 300 of inputs. Flooring
        // a negative cash balance first would value the same work at 500.
        auto retained = rt->building_at(0);
        retained.last_market_receipt = 0;
        retained.last_sold = 0;
        retained.last_in_kind_livelihood_value = 500;
        for (const uint8_t mask : {0, 4}) {
            rt->_epoch_active_tax_mask = mask;
            retained.last_business_tax_paid = mask ? 50 : 0;
            const int64_t expected = mask ? 150 : 200;
            if (rt->projected_owner_income_per_day(rt->building_view(0), saturation) != expected) {
                error = "owner_income_ignores_operating_loss_on_retained_output";
                return false;
            }
        }
        // A missing or inaccessible alternative cannot raise the cost floor.
        const std::vector<int64_t> pay{0, 75};
        NativeEconomyRuntime::OwnerOpportunity opportunity{pay};
        if (opportunity.cost(-1, 10) != 10 || opportunity.cost(2, 10) != 10 ||
                opportunity.cost(0, 10) != 10 || opportunity.cost(1, 10) != 75 ||
                opportunity.cost(1, 80) != 80) {
            error = "owner_opportunity_invalid_floor";
            return false;
        }
        NativeEconomyRuntime::OwnerLowReturn history;
        if (history.observe(10, 5, 39, 100) || history.observe(10, 5, 39, 100) ||
                history.days != 5 || history.observe(15, 5, 80, 100) ||
                history.days != 0 || history.observe(20, 5, 0, 0)) {
            error = "owner_low_return_duplicate_or_absent_wage";
            return false;
        }
        for (const int32_t ratio : {39, 40, 59, 60, 79}) {
            history = {};
            const int32_t threshold = ratio < 40 ? 30 : (ratio < 60 ? 60 : 90);
            for (int32_t day = 5; day <= threshold; day += 5) {
                if (history.observe(day, 5, ratio, 100) != (day == threshold)) {
                    error = "owner_low_return_age_threshold";
                    return false;
                }
            }
            if (history.observe(threshold + 10, 5, ratio, 100) || history.days != 5) {
                error = "owner_low_return_gap_not_reset";
                return false;
            }
        }
        rt->_signatures = {{0, 0, -1}};
        rt->_owner_low_returns[{0, 0, 0}] = {45, 30};
        const auto valid = EconomyAuthorityTransfer::capture_owner_mobility_continuation(*rt);
        RuntimeEconomyEcp2State saved;
        saved.envelope.cell_count = 1;
        saved.envelope.current_day = 45;
        auto install = [&](const std::vector<uint8_t> &payload) {
            auto &wire = saved.domain_blobs[ECP2_DOMAIN_OWNED_STATE];
            wire.assign(40u, 0);
            persistence_codec::append_publication_block(wire, payload, 10u);
            std::string why;
            return EconomyAuthorityTransfer::restore_owner_mobility_continuation(
                *rt, saved, why);
        };
        if (!install({0, 0, 0, 0}) || !rt->_owner_low_returns.empty() ||
                !install(valid) || rt->_owner_low_returns.size() != 1 ||
                rt->_owner_low_returns.begin()->second.days != 30) {
            error = "owner_low_return_checkpoint_legacy_or_roundtrip";
            return false;
        }
        for (const size_t offset : {0u, 8u, 12u, 16u, 20u, 24u, 32u}) {
            auto corrupt = valid;
            corrupt[offset] = 255;
            if (install(corrupt) ||
                    EconomyAuthorityTransfer::capture_owner_mobility_continuation(*rt) != valid) {
                error = "owner_low_return_checkpoint_not_atomic";
                return false;
            }
        }
        auto truncated = valid;
        truncated.pop_back();
        auto duplicate = valid;
        duplicate[8] = 2;
        duplicate.insert(duplicate.end(), valid.begin() + 12, valid.end());
        if (install(truncated) || install(duplicate)) {
            error = "owner_low_return_checkpoint_duplicate_or_truncated";
            return false;
        }
    }
