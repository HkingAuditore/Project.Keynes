// Administrative district command cases (opcodes 29..37) for country_core_apply_commands.cpp.

    case 29: { // add admin district
        if (!country_core_validate_target(state, command, slot, error)) return false;
        if (command.cell < 0 || command.cell >= static_cast<int32_t>(state.cell_count) ||
            (!state.is_water.empty() && state.is_water[static_cast<size_t>(command.cell)] != 0) ||
            state.cell_country_slot[static_cast<size_t>(command.cell)] != slot) {
            error = "country_admin_district_center_invalid";
            return false;
        }
        int32_t existing = 0;
        for (const auto &d : state.admin_districts) {
            if (d.country_slot != slot) continue;
            ++existing;
            if (d.center_cell == command.cell) {
                error = "country_admin_district_center_exists";
                return false;
            }
        }
        if (existing >= pod_country_district_limit(state, catalog, slot)) {
            error = "country_admin_district_limit_reached";
            return false;
        }
        RuntimeCountryPodSnapshot::AdminDistrict created;
        created.district_id = state.next_admin_district_id++;
        created.country_slot = slot;
        created.center_cell = command.cell;
        created.tax_policy_id = 0u;
        created.name_override = copy_display(command.display_name);
        const int32_t created_id = created.district_id;
        state.admin_districts.push_back(std::move(created));
        {
            const PodAssignmentContext ctx = pod_assignment_context(state, catalog, slot, created_id);
            pk::AdminDistrictOverrideMap overrides(state.cell_district_override.begin(),
                                                   state.cell_district_override.end());
            const pk::AdminDistrictManualReleaseMap manual_releases(
                state.cell_admin_manual_release.begin(),
                state.cell_admin_manual_release.end());
            pk::claim_uncovered_cells_for_district(
                ctx.topo, state.cell_country_slot, slot,
                pod_country_water_capability(state, catalog, slot),
                pod_country_district_radius(state, catalog, slot),
                ctx.specs, created_id, overrides, manual_releases);
            state.cell_district_override.assign(overrides.begin(), overrides.end());
        }
        pod_recompute_country_districts(state, catalog, slot);
        ++state.country_state_version[static_cast<size_t>(slot)];
        plan.header.dirty_families |= RUNTIME_DIRTY_COUNTRY_STATE;
        return true;
    }
    case 30: { // remove admin district
        if (!country_core_validate_target(state, command, slot, error)) return false;
        auto it = state.admin_districts.end();
        for (auto cur = state.admin_districts.begin(); cur != state.admin_districts.end(); ++cur) {
            if (cur->country_slot != slot) continue;
            if ((command.aux > 0 && cur->district_id == command.aux) ||
                (command.aux <= 0 && cur->center_cell == command.cell)) {
                it = cur;
                break;
            }
        }
        if (it == state.admin_districts.end()) {
            error = "country_admin_district_not_found";
            return false;
        }
        const int32_t cap = slot < static_cast<int32_t>(state.capital_cell.size())
            ? state.capital_cell[static_cast<size_t>(slot)] : -1;
        if (cap >= 0 && it->center_cell == cap) {
            error = "country_admin_district_capital_protected";
            return false;
        }
        state.admin_districts.erase(it);
        pod_recompute_country_districts(state, catalog, slot);
        ++state.country_state_version[static_cast<size_t>(slot)];
        plan.header.dirty_families |= RUNTIME_DIRTY_COUNTRY_STATE;
        return true;
    }
    case 35: { // move admin district center cell (preserves district_id, tax_policy_id, name_override)
        if (!country_core_validate_target(state, command, slot, error)) return false;
        if (command.cell < 0 || command.cell >= static_cast<int32_t>(state.cell_count) ||
            (!state.is_water.empty() && state.is_water[static_cast<size_t>(command.cell)] != 0) ||
            state.cell_country_slot[static_cast<size_t>(command.cell)] != slot) {
            error = "country_admin_district_center_invalid";
            return false;
        }
        RuntimeCountryPodSnapshot::AdminDistrict *target_dist = nullptr;
        bool duplicate_center = false;
        for (auto &d : state.admin_districts) {
            if (d.country_slot != slot) continue;
            if (d.district_id == command.aux) target_dist = &d;
            if (d.center_cell == command.cell) duplicate_center = true;
        }
        if (target_dist == nullptr) {
            error = "country_admin_district_not_found";
            return false;
        }
        const int32_t cap = slot < static_cast<int32_t>(state.capital_cell.size())
            ? state.capital_cell[static_cast<size_t>(slot)] : -1;
        if (cap >= 0 && target_dist->center_cell == cap) {
            error = "country_admin_district_capital_protected";
            return false;
        }
        if (duplicate_center) {
            error = "country_admin_district_center_exists";
            return false;
        }
        const int32_t old_center = target_dist->center_cell;
        target_dist->center_cell = command.cell;
        // Preserve existing district members on seat relocation; the old seat
        // becomes a regular member if still within the new seat's reach, while
        // out-of-range or disconnected cells are pruned by recompute below.
        {
            pk::AdminDistrictOverrideMap locks(state.cell_district_override.begin(),
                                               state.cell_district_override.end());
            locks.erase(command.cell);
            if (old_center >= 0 && old_center != command.cell) {
                locks[old_center] = target_dist->district_id;
            }
            state.cell_district_override.assign(locks.begin(), locks.end());
        }
        pod_recompute_country_districts(state, catalog, slot);
        ++state.country_state_version[static_cast<size_t>(slot)];
        plan.header.dirty_families |= RUNTIME_DIRTY_COUNTRY_STATE;
        return true;
    }
    case 36: { // rename admin district
        if (!country_core_validate_target(state, command, slot, error)) return false;
        RuntimeCountryPodSnapshot::AdminDistrict *target_dist = nullptr;
        for (auto &d : state.admin_districts) {
            if (d.country_slot == slot && d.district_id == command.aux) {
                target_dist = &d;
                break;
            }
        }
        if (target_dist == nullptr) {
            error = "country_admin_district_not_found";
            return false;
        }
        target_dist->name_override = copy_display(command.display_name);
        pod_recompute_country_districts(state, catalog, slot);
        ++state.country_state_version[static_cast<size_t>(slot)];
        plan.header.dirty_families |= RUNTIME_DIRTY_COUNTRY_STATE;
        return true;
    }
    case 31:
    case 32:
    case 33:
    case 34:
    case 37: { // district tax default / override / clear / clear_default
        if (!country_core_validate_target(state, command, slot, error)) return false;
        RuntimeCountryPodSnapshot::AdminDistrict *target_dist = nullptr;
        for (auto &d : state.admin_districts) {
            if (d.country_slot == slot && d.district_id == command.aux) {
                target_dist = &d;
                break;
            }
        }
        if (target_dist == nullptr) {
            error = "country_admin_district_not_found";
            return false;
        }
        if (state.cell_tax_policies.empty()) {
            RuntimeCountryPodSnapshot::CellTaxPolicy empty_p;
            empty_p.defaults.fill(TAX_INHERIT);
            empty_p.modes.fill(TAX_MODE_INHERIT);
            state.cell_tax_policies.push_back(std::move(empty_p));
        }
        RuntimeCountryPodSnapshot::CellTaxPolicy policy =
            target_dist->tax_policy_id < state.cell_tax_policies.size()
                ? state.cell_tax_policies[target_dist->tax_policy_id]
                : state.cell_tax_policies[0];
        if (command.opcode == 34) {
            policy.defaults.fill(TAX_INHERIT);
            policy.modes.fill(TAX_MODE_INHERIT);
            policy.overrides.clear();
            target_dist->tax_policy_id = 0u;
        } else {
            if (command.tax_kind < 0 ||
                command.tax_kind >= static_cast<int32_t>(RuntimeCountryPodSnapshot::TAX_KIND_COUNT)) {
                error = "country_district_tax_kind_invalid";
                return false;
            }
            if (command.opcode == 37) {
                policy.defaults[static_cast<size_t>(command.tax_kind)] = TAX_INHERIT;
                policy.modes[static_cast<size_t>(command.tax_kind)] = TAX_MODE_INHERIT;
            } else if (command.opcode == 31) {
                if (!tax_value_valid(command.tax_assessment_mode, command.tax_rate_basis_points)) {
                    error = "country_district_tax_rate_invalid";
                    return false;
                }
                policy.defaults[static_cast<size_t>(command.tax_kind)] = command.tax_rate_basis_points;
                policy.modes[static_cast<size_t>(command.tax_kind)] = command.tax_assessment_mode;
            } else {
                const int32_t ic = tax_item_count(command.tax_kind);
                if (command.tax_item < 0 || command.tax_item >= ic) {
                    error = "country_district_tax_item_invalid";
                    return false;
                }
                auto entry = std::find_if(policy.overrides.begin(), policy.overrides.end(),
                    [&](const auto &ov) {
                        return ov.kind == command.tax_kind && ov.item == command.tax_item;
                    });
                if (command.opcode == 33) {
                    if (entry != policy.overrides.end()) policy.overrides.erase(entry);
                } else {
                    if (!tax_value_valid(command.tax_assessment_mode, command.tax_rate_basis_points)) {
                        error = "country_district_tax_rate_invalid";
                        return false;
                    }
                    RuntimeCountryPodSnapshot::CellTaxOverride rep{
                        command.tax_kind, command.tax_item,
                        command.tax_rate_basis_points, command.tax_assessment_mode};
                    if (entry != policy.overrides.end()) *entry = rep;
                    else {
                        policy.overrides.push_back(rep);
                        std::sort(policy.overrides.begin(), policy.overrides.end(),
                                  [](const auto &a, const auto &b) {
                                      return a.kind < b.kind || (a.kind == b.kind && a.item < b.item);
                                  });
                    }
                }
            }
            const bool is_empty =
                std::all_of(policy.defaults.begin(), policy.defaults.end(),
                            [=](int32_t v) { return v == TAX_INHERIT; }) &&
                std::all_of(policy.modes.begin(), policy.modes.end(),
                            [=](int32_t v) { return v == TAX_MODE_INHERIT; }) &&
                policy.overrides.empty();
            if (is_empty) {
                target_dist->tax_policy_id = 0u;
            } else {
                state.cell_tax_policies.push_back(std::move(policy));
                target_dist->tax_policy_id =
                    static_cast<uint32_t>(state.cell_tax_policies.size() - 1u);
            }
        }
        pod_recompute_country_districts(state, catalog, slot);
        ++state.country_state_version[static_cast<size_t>(slot)];
        plan.header.dirty_families |= RUNTIME_DIRTY_COUNTRY_STATE;
        return true;
    }

    case 38: { // assign one cell to a district (manual boundary change)
        if (!country_core_validate_target(state, command, slot, error)) return false;
        const PodAssignmentContext ctx = pod_assignment_context(state, catalog, slot, command.aux);
        const pk::AdminAssignmentVerdict verdict = pk::admin_district_check_assignment(
            ctx.topo, state.cell_country_slot, slot, ctx.specs, ctx.in_range,
            state.cell_district_id, command.cell, command.aux);
        if (verdict != pk::AdminAssignmentVerdict::OK) {
            error = pk::admin_assignment_error_code(verdict);
            return false;
        }
        if (!pod_charge_boundary_change(state, slot, error)) return false;
        pk::AdminDistrictOverrideMap locks(state.cell_district_override.begin(),
                                           state.cell_district_override.end());
        locks[command.cell] = command.aux;
        state.cell_district_override.assign(locks.begin(), locks.end());
        state.cell_admin_manual_release.erase(
            std::remove_if(state.cell_admin_manual_release.begin(),
                           state.cell_admin_manual_release.end(),
                           [&](const std::pair<int32_t, int32_t> &entry) {
                               return entry.first == command.cell;
                           }),
            state.cell_admin_manual_release.end());
        pod_recompute_country_districts(state, catalog, slot);
        ++state.country_state_version[static_cast<size_t>(slot)];
        plan.header.dirty_families |= RUNTIME_DIRTY_COUNTRY_STATE;
        return true;
    }
    case 39: { // remove one cell from its district to become independent
        if (!country_core_validate_target(state, command, slot, error)) return false;
        const PodAssignmentContext ctx = pod_assignment_context(state, catalog, slot, 0);
        pk::AdminDistrictOverrideMap locks(state.cell_district_override.begin(),
                                           state.cell_district_override.end());
        const pk::AdminDistrictManualReleaseMap manual_releases(
            state.cell_admin_manual_release.begin(),
            state.cell_admin_manual_release.end());
        const pk::AdminAssignmentVerdict verdict = pk::admin_district_check_release(
            ctx.topo, locks, manual_releases, state.cell_country_slot, slot,
            ctx.specs, command.cell);
        if (verdict != pk::AdminAssignmentVerdict::OK) {
            error = pk::admin_assignment_error_code(verdict);
            return false;
        }
        if (!pod_charge_boundary_change(state, slot, error)) return false;
        locks.erase(command.cell);
        state.cell_district_override.assign(locks.begin(), locks.end());
        const auto released = std::lower_bound(
            state.cell_admin_manual_release.begin(),
            state.cell_admin_manual_release.end(),
            std::pair<int32_t, int32_t>{command.cell, slot});
        if (released == state.cell_admin_manual_release.end() ||
            released->first != command.cell) {
            state.cell_admin_manual_release.emplace(
                released, command.cell, slot);
        } else {
            released->second = slot;
        }
        pod_recompute_country_districts(state, catalog, slot);
        ++state.country_state_version[static_cast<size_t>(slot)];
        plan.header.dirty_families |= RUNTIME_DIRTY_COUNTRY_STATE;
        return true;
    }
    case 41:
    case 42: { // set administrative district population / industry macro decree
        if (!country_core_validate_target(state, command, slot, error)) return false;
        const uint32_t caps = static_cast<size_t>(slot) < state.country_political_regime_capabilities.size()
            ? state.country_political_regime_capabilities[static_cast<size_t>(slot)] : 0u;
        if ((caps & CountryApi::CAP_DISTRICT_DECREES) == 0u) {
            error = "political_regime_lacks_district_decrees";
            return false;
        }
        auto it = std::find_if(state.admin_districts.begin(), state.admin_districts.end(),
            [&](const auto &d) { return d.country_slot == slot && d.district_id == command.aux; });
        if (it == state.admin_districts.end()) {
            error = "country_admin_district_not_found";
            return false;
        }
        if (command.opcode == 41) {
            if (command.tax_rate_basis_points < 0 || command.tax_rate_basis_points > 2) {
                error = "country_admin_district_decree_invalid";
                return false;
            }
            it->population_decree = static_cast<int8_t>(command.tax_rate_basis_points);
        } else {
            if (command.tax_rate_basis_points < -1 || command.tax_rate_basis_points > 15) {
                error = "country_admin_district_decree_invalid";
                return false;
            }
            it->industry_decree_sector = static_cast<int8_t>(command.tax_rate_basis_points);
        }
        ++state.country_state_version[static_cast<size_t>(slot)];
        plan.header.dirty_families |= RUNTIME_DIRTY_COUNTRY_STATE;
        return true;
    }
