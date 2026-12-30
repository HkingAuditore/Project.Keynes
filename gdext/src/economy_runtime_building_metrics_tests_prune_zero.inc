        // Fresh games under POD_ACTIVE bind OwnedState without setting
        // owned.building.captured = true. When COMMAND_DEMOLISH decrements
        // owned.buildings.group_units in place (same_instance), sync must still
        // detect and prune the zero-count row.
        RuntimeEconomyOwnedState bound;
        bound.population = std::move(rt._population_local);
        bound.market = std::move(rt._market_local);
        bound.buildings = std::move(rt._buildings_soa_local);
        bound.building.captured = false;
        rt._formula_owned = &bound;
        auto restore_bound = [&]() {
            rt._population_local = std::move(bound.population);
            rt._market_local = std::move(bound.market);
            rt._buildings_soa_local = std::move(bound.buildings);
            rt._formula_owned = nullptr;
        };
        {
            NativeEconomyRuntime::BuildingGroup dead_bound;
            dead_bound.cell = 0;
            dead_bound.type_id = 0;
            dead_bound.owner_signature_id = 0;
            dead_bound.count = 0;
            rt.append_building_group(dead_bound);
            rt._building_cell_offsets = {0, 1};
            rt._building_active_cells = {0};
            rt._epoch_active = true;
            rt._pending_building_topology_rebuild = false;
            if (!rt.sync_owned_columns_to_production(bound, error)) {
                restore_bound();
                return false;
            }
            if (!rt._pending_building_topology_rebuild) {
                restore_bound();
                error = "sync_owned_bound_did_not_defer_zero_group_in_epoch";
                return false;
            }
            rt._epoch_active = false;
            rt._pending_building_topology_rebuild = false;
            if (!rt.sync_owned_columns_to_production(bound, error)) {
                restore_bound();
                return false;
            }
            if (rt.building_count() != 0 || rt._pending_building_topology_rebuild) {
                restore_bound();
                error = "sync_owned_bound_left_zero_group_outside_epoch";
                return false;
            }
        }
        restore_bound();
        // Verify apply_demolish_command() outside an active epoch prunes the
        // emptied group immediately instead of leaving a tombstone.
        {
            rt.population_store().clear(1);
            if (rt.population_store().allocate_slot(0, 0) < 0) {
                error = "demolish_fixture_owner_allocation_failed";
                return false;
            }
            NativeEconomyRuntime::BuildingGroup victim;
            victim.cell = 0;
            victim.type_id = 0;
            victim.owner_signature_id = 0;
            victim.count = 1;
            rt.append_building_group(victim);
            rt.rebuild_building_role_storage();
            rt._epoch_active = false;
            rt._pending_building_topology_rebuild = false;
            NativeEconomyRuntime::Command demolish;
            demolish.opcode = NativeEconomyRuntime::COMMAND_DEMOLISH;
            demolish.i32_0 = 0;
            demolish.i32_1 = 0;
            demolish.i64_0 = 1;
            demolish.sequence = 1;
            if (!rt.apply_demolish_command(demolish, 0, error)) {
                return false;
            }
            if (rt.building_count() != 0 || rt._pending_building_topology_rebuild) {
                error = "apply_demolish_left_zero_group_outside_epoch";
                return false;
            }
        }
