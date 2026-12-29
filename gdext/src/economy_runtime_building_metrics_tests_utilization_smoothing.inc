        // 5. Probe recovery: a lot previously throttled to 2049 with profitable
        //    probe sales (3,300 * 32 = 105,600 > 68,880) ramps up smoothly when
        //    no market shortage exists, and snaps immediately to Q16_ONE when a
        //    shortage is active.
        {
            auto rt = make_plan_rt();
            rt->_building_planned_capacity_before_climate_q16 = {PROBE_FLOOR_Q16};
            NativeEconomyRuntime::BuildingGroup g;
            g.cell = 0; g.type_id = 0; g.owner_signature_id = 0;
            g.count = 1; g.filled_owner = 2;
            g.planned_utilization_q16 = static_cast<int32_t>(PROBE_FLOOR_Q16);
            g.last_observed_capacity_days_q16 = NativeEconomyRuntime::Q16_ONE;
            g.last_capacity_q16 = PROBE_FLOOR_Q16;
            g.last_climate_capacity_q16 = NativeEconomyRuntime::Q16_ONE;
            g.last_market_receipt = 3300;
            g.last_output = g.last_sold = 92;
            g.last_revenue = 3300;
            g.last_input_cost = 2152;
            rt->append_building_group(g);
            if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error))
                return false;
            const int32_t day1_util = rt->building_view(0).planned_utilization_q16;
            if (day1_util <= PROBE_FLOOR_Q16 || day1_util >= NativeEconomyRuntime::Q16_ONE) {
                error = "throttled_probe_building_failed_smooth_recovery";
                return false;
            }
            // Shortage bypass: active shortage must immediately snap to Q16_ONE.
            rt->market_store().last_shortage_q16 = {0, NativeEconomyRuntime::Q16_ONE / 4};
            rt->_building_planned_capacity_before_climate_q16 = {PROBE_FLOOR_Q16};
            rt->building_at(0).planned_utilization_q16 = static_cast<int32_t>(PROBE_FLOOR_Q16);
            if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error))
                return false;
            if (rt->building_view(0).planned_utilization_q16 != NativeEconomyRuntime::Q16_ONE) {
                error = "shortage_probe_recovery_did_not_snap_to_full";
                return false;
            }
        }
        // 6. Probe fully-retained zero-sale recovers smoothly without false suspension.
        {
            auto rt = make_plan_rt();
            rt->_building_planned_capacity_before_climate_q16 = {PROBE_FLOOR_Q16};
            NativeEconomyRuntime::BuildingGroup g;
            g.cell = 0; g.type_id = 0; g.owner_signature_id = 0; g.count = 1; g.filled_owner = 2;
            g.planned_utilization_q16 = static_cast<int32_t>(PROBE_FLOOR_Q16);
            g.last_observed_capacity_days_q16 = NativeEconomyRuntime::Q16_ONE;
            g.last_capacity_q16 = PROBE_FLOOR_Q16; g.last_climate_capacity_q16 = NativeEconomyRuntime::Q16_ONE;
            g.last_output = 92; g.last_sold = 0; g.last_discarded = 0; g.last_input_cost = 2152; g.severe_loss_cycles = 5;
            rt->append_building_group(g);
            if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error)) return false;
            const int32_t recovered = rt->building_view(0).planned_utilization_q16;
            if (rt->building_view(0).operating_state != 0 || rt->building_view(0).severe_loss_cycles != 0 ||
                recovered <= PROBE_FLOOR_Q16 || recovered >= NativeEconomyRuntime::Q16_ONE) {
                error = "fully_retained_probe_building_falsely_suspended"; return false;
            }
        }
        // 9. Workforce capacity scales by natural headcount share of owners +
        //    owner-backed employees, preventing 0-employee 100% dumps while
        //    preserving ownerless=0 and self-employed compatibility.
        {
            auto rt = make_plan_rt();
            rt->_building_types[0].owner_slots_per_building = 1;
            rt->_building_types[0].employee_begin = 0;
            rt->_building_types[0].employee_count = 1;
            rt->_building_employee_roles = {{1, 3, 0}};
            rt->_building_employee_filled = {0};
            NativeEconomyRuntime::BuildingGroup g;
            g.cell = 0; g.type_id = 0; g.owner_signature_id = 0;
            g.count = 9; g.filled_owner = 9; g.employee_fill_begin = 0;
            rt->append_building_group(g);
            int64_t cap_sat = 0;
            // 9/9 owners + 0/27 employees => 9/36 = 25% (16384).
            if (rt->building_workforce_capacity_q16(rt->building_view(0), cap_sat) !=
                NativeEconomyRuntime::Q16_ONE / 4) {
                error = "zero_employee_workforce_capacity_wrong"; return false;
            }
            // 9/9 owners + 27/27 employees => 100%.
            rt->_building_employee_filled.write_scalar(
                0, 27, rt->market_mutation_sink());
            if (rt->building_workforce_capacity_q16(rt->building_view(0), cap_sat) !=
                NativeEconomyRuntime::Q16_ONE) {
                error = "full_staff_workforce_capacity_wrong"; return false;
            }
            // 3/9 owners + 27/27 employees => capped to 3/9 = 33.3% (21845).
            rt->building_at(0).filled_owner = 3;
            const int64_t partial_owner_cap =
                rt->building_workforce_capacity_q16(rt->building_view(0), cap_sat);
            if (partial_owner_cap < 21844 || partial_owner_cap > 21846) {
                error = "partial_owner_workforce_cap_wrong"; return false;
            }
            // Refusal: 0/9 owners + 27/27 employees => 0%.
            rt->building_at(0).filled_owner = 0;
            if (rt->building_workforce_capacity_q16(rt->building_view(0), cap_sat) != 0) {
                error = "ownerless_building_nonzero_workforce_capacity"; return false;
            }
        }
        // 10. Inventory damping smooths downward instead of slamming 100% -> 3%
        //     in one day, and smoothing is cadence-independent across 1d vs 5d.
        {
            auto rt = make_plan_rt();
            rt->market_store().stock = {10000, 500000}; // severe glut > 2.5x target
            rt->append_building_group(make_profitable_group());
            if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error))
                return false;
            const int32_t day1 = rt->building_view(0).planned_utilization_q16;
            if (day1 >= NativeEconomyRuntime::Q16_ONE || day1 <= NativeEconomyRuntime::Q16_ONE / 2) {
                error = "inventory_glut_slammed_without_smoothing"; return false;
            }
            if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error))
                return false;
            const int32_t day2 = rt->building_view(0).planned_utilization_q16;
            if (day2 >= day1) {
                error = "inventory_glut_smoothing_not_monotonic"; return false;
            }
            int64_t s1 = 0, s5 = 0;
            int32_t stepped = NativeEconomyRuntime::Q16_ONE;
            for (int d = 0; d < 5; ++d) {
                stepped = NativeEconomyRuntime::smooth_planned_utilization_q16(
                    stepped, static_cast<int32_t>(PROBE_FLOOR_Q16), 1, s1);
            }
            const int32_t bulk5 = NativeEconomyRuntime::smooth_planned_utilization_q16(
                NativeEconomyRuntime::Q16_ONE, static_cast<int32_t>(PROBE_FLOOR_Q16), 5, s5);
            if (std::abs(stepped - bulk5) > 8) {
                error = "utilization_smoothing_cadence_drift"; return false;
            }
        }
        // 11. Full-roster wage alignment: an employer lot at 3% probe with 0
        //     filled employees must quote full-roster wages so it does not
        //     mistake 32x extrapolated revenue < (inputs + full wages) as profit.
        {
            auto rt = make_plan_rt();
            rt->_building_types[0].owner_slots_per_building = 1;
            rt->_building_types[0].employee_begin = 0;
            rt->_building_types[0].employee_count = 1;
            rt->_building_employee_roles = {{1, 3, 0}};
            rt->_building_employee_filled = {0};
            // 3 slots * 20,000 wage = 60,000 full-roster wages/day.
            // Combined with 68,880 input cost => 128,880/day.
            rt->_building_role_contract_wage = {20000};
            rt->_building_planned_capacity_before_climate_q16 = {PROBE_FLOOR_Q16};
            NativeEconomyRuntime::BuildingGroup g;
            g.cell = 0; g.type_id = 0; g.owner_signature_id = 0;
            g.count = 1; g.filled_owner = 1; g.employee_fill_begin = 0;
            g.planned_utilization_q16 = static_cast<int32_t>(PROBE_FLOOR_Q16);
            g.last_observed_capacity_days_q16 = NativeEconomyRuntime::Q16_ONE / 4;
            g.last_capacity_q16 = PROBE_FLOOR_Q16;
            g.last_climate_capacity_q16 = NativeEconomyRuntime::Q16_ONE;
            g.last_market_receipt = 2500;
            g.last_output = g.last_sold = 92;
            g.last_revenue = 2500;
            g.last_input_cost = 2152;
            rt->append_building_group(g);
            if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error))
                return false;
            if (rt->building_view(0).planned_utilization_q16 != PROBE_FLOOR_Q16) {
                error = "zero_employee_probe_ignored_full_roster_wages"; return false;
            }
            // Control: when extrapolated revenue (5,000 * 32 = 160,000) beats
            // full-roster cost (128,880), it smoothly ramps up above probe floor.
            rt->building_at(0).last_market_receipt = 5000;
            rt->building_at(0).last_revenue = 5000;
            rt->_building_planned_capacity_before_climate_q16 = {PROBE_FLOOR_Q16};
            if (!rt->prepare_building_economic_plan_body(0, 1, &cells, plan_result, error))
                return false;
            if (rt->building_view(0).planned_utilization_q16 <= PROBE_FLOOR_Q16) {
                error = "profitable_full_roster_employer_failed_to_ramp_up"; return false;
            }
        }
