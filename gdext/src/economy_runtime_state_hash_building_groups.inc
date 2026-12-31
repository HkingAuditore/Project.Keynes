    for (size_t pk_row = 0; pk_row < building_count(); ++pk_row) {
        const auto group = building_view(pk_row);
        mix_u64(static_cast<uint32_t>(group.cell));
        mix_u64(static_cast<uint32_t>(group.type_id));
        mix_u64(static_cast<uint32_t>(group.owner_signature_id));
        mix_u64(static_cast<uint64_t>(group.count));
        mix_u64(static_cast<uint64_t>(group.filled_owner));
        mix_u64(static_cast<uint64_t>(group.last_capacity_q16));
        mix_u64(static_cast<uint64_t>(group.last_temperature_fit_q16));
        mix_u64(static_cast<uint64_t>(group.last_water_fit_q16));
        mix_u64(static_cast<uint64_t>(group.last_climate_capacity_q16));
        mix_u64(static_cast<uint64_t>(group.last_climate_lost_output));
        mix_u64(static_cast<uint64_t>(group.last_input));
        mix_u64(static_cast<uint64_t>(group.last_output));
        mix_u64(static_cast<uint64_t>(group.last_sold));
        mix_u64(static_cast<uint64_t>(group.last_discarded));
        mix_u64(static_cast<uint64_t>(group.last_resource));
        mix_u64(static_cast<uint64_t>(group.last_resource_generated));
        mix_u64(static_cast<uint64_t>(group.last_revenue));
        mix_u64(static_cast<uint64_t>(group.last_input_cost));
        mix_u64(static_cast<uint64_t>(group.last_wages_paid));
        mix_u64(static_cast<uint64_t>(group.last_wages_due));
        mix_u64(static_cast<uint64_t>(group.last_expected_revenue));
        mix_u64(static_cast<uint64_t>(group.last_operating_cost));
        mix_u64(static_cast<uint32_t>(group.last_margin_gap_q16));
        mix_u64(static_cast<uint32_t>(group.planned_utilization_q16));
        mix_u64(static_cast<uint64_t>(group.last_base_wages_paid));
        mix_u64(static_cast<uint64_t>(group.last_base_wages_due));
        mix_u64(static_cast<uint64_t>(group.last_bonus_paid));
        mix_u64(static_cast<uint64_t>(group.last_bonus_due));
        mix_u64(group.wage_suspended);
        mix_u64(static_cast<uint64_t>(group.purchase_intent_capacity_q16));
        mix_u64(static_cast<uint32_t>(group.realized_profit_margin_q16));
        mix_u64(group.severe_loss_cycles);
        mix_u64(group.owner_vacancy_cycles);
        mix_u64(static_cast<uint64_t>(group.sample_unit_input_cost));
        mix_u64(static_cast<uint64_t>(group.sample_unit_maintenance_cost));
        mix_u64(group.recovery_cycles);
        mix_u64(group.recovery_failed_reviews);
        mix_u64(group.merchant_debt_term_cycles_left);
        mix_u64(group.merchant_debt_delinquent_cycles);
        mix_u64(std::min<uint8_t>(group.operating_state, 1));
        mix_u64(group.pending_operating_state <= 1
            ? group.pending_operating_state : uint8_t{255});
        mix_u64(0);
        mix_u64(static_cast<uint64_t>(group.merchant_debt_principal));
        mix_u64(static_cast<uint64_t>(group.merchant_debt_premium));
        mix_u64(static_cast<uint64_t>(group.last_in_kind_livelihood_value));
        mix_u64(static_cast<uint64_t>(group.last_market_receipt));
        mix_u64(static_cast<uint64_t>(group.last_bullion_mint_receipt));
        mix_u64(static_cast<uint64_t>(group.last_producer_support_receipt));
        mix_u64(static_cast<uint64_t>(group.last_business_tax_paid));
        mix_u64(static_cast<uint64_t>(group.last_business_subsidy_received));
        mix_u64(static_cast<uint64_t>(group.last_maintenance_due));
        mix_u64(static_cast<uint64_t>(group.last_observed_capacity_days_q16));
        mix_u64(static_cast<uint64_t>(group.last_quoted_market_receipt));
        mix_u64(static_cast<uint64_t>(group.last_quoted_operating_cost));
    }
    if (!_owner_low_returns.empty()) {
        mix_u64(0x32424F4Du);
        mix_u64(_owner_low_returns.size());
        for (const auto &entry : _owner_low_returns) {
            for (const auto id : entry.first) mix_u64(static_cast<uint32_t>(id));
            mix_u64(static_cast<uint64_t>(entry.second.last_day));
            mix_u64(entry.second.days);
        }
    }
