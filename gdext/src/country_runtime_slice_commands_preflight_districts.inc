        } else if (command.opcode == COMMAND_ADD_ADMIN_DISTRICT) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) {
                error = "country_handle_invalid";
                break;
            }
            if (command.cell < 0 || command.cell >= _cell_count ||
                cell_water_or_unknown(command.cell) ||
                owner_of(command.cell) != slot) {
                error = "country_admin_district_center_invalid";
                break;
            }
            int32_t existing_count = 0;
            bool duplicate_center = false;
            for (const AdminDistrict &d : batch.admin_districts) {
                if (d.country_slot != slot) continue;
                ++existing_count;
                if (d.center_cell == command.cell) duplicate_center = true;
            }
            if (duplicate_center) {
                error = "country_admin_district_center_exists";
                break;
            }
            const int32_t limit = staged_country_district_limit(slot);
            if (existing_count >= limit) {
                error = "country_admin_district_limit_reached";
                break;
            }
            AdminDistrict created;
            created.district_id = batch.next_admin_district_id++;
            created.country_slot = slot;
            created.center_cell = command.cell;
            created.tax_policy_id = 0u;
            created.name_override = command.display_name;
            const int32_t created_id = created.district_id;
            batch.admin_districts.push_back(std::move(created));
            batch.cell_admin_manual_release.erase(command.cell);
            {
                std::vector<int32_t> owners = _cell_country_slot;
                for (const int32_t delta_cell : batch.cell_delta_order)
                    owners[static_cast<size_t>(delta_cell)] = owner_of(delta_cell);
                std::vector<AdminDistrictSpec> specs;
                for (const AdminDistrict &d : batch.admin_districts) {
                    if (d.country_slot == slot) {
                        specs.push_back(AdminDistrictSpec{d.district_id, d.center_cell});
                    }
                }
                std::sort(specs.begin(), specs.end(),
                          [](const AdminDistrictSpec &a, const AdminDistrictSpec &b) {
                              return a.district_id < b.district_id;
                          });
                claim_uncovered_cells_for_district(
                    _district_topology, owners, slot,
                    staged_country_water_capability(slot),
                    staged_country_district_radius(slot), specs, created_id,
                    batch.cell_district_override,
                    batch.cell_admin_manual_release);
            }
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
        } else if (command.opcode == COMMAND_REMOVE_ADMIN_DISTRICT) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) {
                error = "country_handle_invalid";
                break;
            }
            auto it = batch.admin_districts.end();
            for (auto cur = batch.admin_districts.begin();
                 cur != batch.admin_districts.end(); ++cur) {
                if (cur->country_slot != slot) continue;
                if ((command.aux > 0 && cur->district_id == command.aux) ||
                    (command.aux <= 0 && cur->center_cell == command.cell)) {
                    it = cur;
                    break;
                }
            }
            if (it == batch.admin_districts.end()) {
                error = "country_admin_district_not_found";
                break;
            }
            const int32_t capital = slot < static_cast<int32_t>(batch.countries.capital_cell.size())
                ? batch.countries.capital_cell[static_cast<size_t>(slot)] : -1;
            if (capital >= 0 && it->center_cell == capital) {
                error = "country_admin_district_capital_protected";
                break;
            }
            const int32_t removed_id = it->district_id;
            batch.district_tax_updates.erase(removed_id);
            batch.admin_districts.erase(it);
            for (auto lock = batch.cell_district_override.begin();
                 lock != batch.cell_district_override.end();) {
                if (lock->second == removed_id)
                    lock = batch.cell_district_override.erase(lock);
                else
                    ++lock;
            }
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
        } else if (command.opcode == COMMAND_MOVE_ADMIN_DISTRICT) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) {
                error = "country_handle_invalid";
                break;
            }
            if (command.cell < 0 || command.cell >= _cell_count ||
                cell_water_or_unknown(command.cell) ||
                owner_of(command.cell) != slot) {
                error = "country_admin_district_center_invalid";
                break;
            }
            AdminDistrict *target_dist = nullptr;
            bool duplicate_center = false;
            for (AdminDistrict &d : batch.admin_districts) {
                if (d.country_slot != slot) continue;
                if (d.district_id == command.aux) target_dist = &d;
                if (d.center_cell == command.cell) duplicate_center = true;
            }
            if (target_dist == nullptr) {
                error = "country_admin_district_not_found";
                break;
            }
            const int32_t capital = slot < static_cast<int32_t>(batch.countries.capital_cell.size())
                ? batch.countries.capital_cell[static_cast<size_t>(slot)] : -1;
            if (capital >= 0 && target_dist->center_cell == capital) {
                error = "country_admin_district_capital_protected";
                break;
            }
            if (duplicate_center) {
                error = "country_admin_district_center_exists";
                break;
            }
            const int32_t old_center = target_dist->center_cell;
            target_dist->center_cell = command.cell;
            // Preserve existing district members on seat relocation; prune only
            // cells outside the new seat's reach or disconnected.
            batch.cell_district_override.erase(command.cell);
            batch.cell_admin_manual_release.erase(command.cell);
            if (old_center >= 0 && old_center != command.cell) {
                batch.cell_district_override[old_center] = target_dist->district_id;
            }
            {
                std::vector<int32_t> owners = _cell_country_slot;
                for (const int32_t delta_cell : batch.cell_delta_order)
                    owners[static_cast<size_t>(delta_cell)] = owner_of(delta_cell);
                std::vector<AdminDistrictSpec> specs;
                std::vector<int32_t> effective = _cell_district_id;
                AdminDistrictSolveResult solved;
                solve_staged_country_districts(slot, owners,
                                               staged_country_water_capability(slot),
                                               staged_country_member_retention_radius(slot),
                                               batch.admin_districts,
                                               batch.cell_district_override, specs,
                                               effective, solved);
            }
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
        } else if (command.opcode == COMMAND_MOVE_CAPITAL) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) {
                error = "country_handle_invalid";
                break;
            }
            if (command.cell < 0 || command.cell >= _cell_count ||
                cell_water_or_unknown(command.cell) ||
                owner_of(command.cell) != slot ||
                slot >= static_cast<int32_t>(batch.countries.capital_cell.size())) {
                error = "country_capital_target_invalid";
                break;
            }
            const int32_t old_capital =
                batch.countries.capital_cell[static_cast<size_t>(slot)];
            if (old_capital == command.cell) {
                error = "country_capital_unchanged";
                break;
            }
            AdminDistrict *capital_district = nullptr;
            bool seat_taken = false;
            for (AdminDistrict &district : batch.admin_districts) {
                if (district.country_slot != slot) continue;
                if (district.center_cell == command.cell) seat_taken = true;
                if (old_capital >= 0 && district.center_cell == old_capital)
                    capital_district = &district;
            }
            if (seat_taken) {
                error = "country_admin_district_center_exists";
                break;
            }
            // The capital district is the protected seat. It follows the
            // capital so its name, tax policy, id and reachable members stay put.
            if (capital_district != nullptr) {
                const int32_t moved_id = capital_district->district_id;
                capital_district->center_cell = command.cell;
                batch.cell_district_override.erase(command.cell);
                if (old_capital >= 0 && old_capital != command.cell) {
                    batch.cell_district_override[old_capital] = moved_id;
                }
            }
            batch.cell_admin_manual_release.erase(command.cell);
            batch.countries.capital_cell[static_cast<size_t>(slot)] = command.cell;
            {
                std::vector<int32_t> owners = _cell_country_slot;
                for (const int32_t delta_cell : batch.cell_delta_order)
                    owners[static_cast<size_t>(delta_cell)] = owner_of(delta_cell);
                std::vector<AdminDistrictSpec> specs;
                std::vector<int32_t> effective = _cell_district_id;
                AdminDistrictSolveResult solved;
                solve_staged_country_districts(slot, owners,
                                               staged_country_water_capability(slot),
                                               staged_country_member_retention_radius(slot),
                                               batch.admin_districts,
                                               batch.cell_district_override, specs,
                                               effective, solved);
            }
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
        } else if (command.opcode == COMMAND_ASSIGN_CELL_TO_DISTRICT ||
                   command.opcode == COMMAND_CLEAR_CELL_DISTRICT_ASSIGNMENT) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) {
                error = "country_handle_invalid";
                break;
            }
            // Judge against the staged view: owners, districts and members as
            // the earlier commands of this batch left them. The worker path
            // rebuilds the same view after every command, so both agree.
            std::vector<int32_t> owners = _cell_country_slot;
            for (const int32_t delta_cell : batch.cell_delta_order)
                owners[static_cast<size_t>(delta_cell)] = owner_of(delta_cell);
            std::vector<AdminDistrictSpec> specs;
            std::vector<int32_t> effective = _cell_district_id;
            AdminDistrictSolveResult solved;
            solve_staged_country_districts(slot, owners,
                                           staged_country_water_capability(slot),
                                           staged_country_member_retention_radius(slot),
                                           batch.admin_districts,
                                           batch.cell_district_override, specs,
                                           effective, solved);
            AdminAssignmentVerdict verdict = AdminAssignmentVerdict::OK;
            if (command.opcode == COMMAND_ASSIGN_CELL_TO_DISTRICT) {
                int32_t target_center = -1;
                for (const AdminDistrictSpec &sp : specs) {
                    if (sp.district_id == command.aux) {
                        target_center = sp.center_cell;
                        break;
                    }
                }
                std::vector<uint8_t> target_in_range;
                if (target_center >= 0) {
                    compute_district_reach_mask(
                        _district_topology, owners, slot,
                        staged_country_water_capability(slot),
                        staged_country_district_radius(slot), target_center,
                        target_in_range, nullptr);
                }
                verdict = admin_district_check_assignment(
                    _district_topology, owners, slot, specs, target_in_range,
                    effective, command.cell, command.aux);
            } else {
                const AdminDistrictManualReleaseMap manual_releases(
                    batch.cell_admin_manual_release.begin(),
                    batch.cell_admin_manual_release.end());
                verdict = admin_district_check_release(
                    _district_topology, batch.cell_district_override,
                    manual_releases, owners, slot, specs, command.cell);
            }
            if (verdict == AdminAssignmentVerdict::NOOP &&
                command.opcode == COMMAND_CLEAR_CELL_DISTRICT_ASSIGNMENT) {
                batch.rejected_admin_commands.push_back(
                    RejectedAdminCommand{
                        batch.cursor, command,
                        admin_assignment_error_code(verdict)});
                continue;
            }
            if (verdict != AdminAssignmentVerdict::OK) {
                error = admin_assignment_error_code(verdict);
                break;
            }
            const int64_t cost = ADMIN_DISTRICT_BOUNDARY_CHANGE_COST;
            if (cost > 0) {
                int64_t &treasury = batch.countries.cash[static_cast<size_t>(slot)];
                if (treasury < cost ||
                    batch.admin_cash_spent_total >
                        std::numeric_limits<int64_t>::max() - cost) {
                    error = "country_admin_district_assignment_cash_insufficient";
                    break;
                }
                treasury -= cost;
                batch.admin_cash_spent_total += cost;
            }
            if (command.opcode == COMMAND_ASSIGN_CELL_TO_DISTRICT) {
                batch.cell_district_override[command.cell] = command.aux;
                batch.cell_admin_manual_release.erase(command.cell);
            } else {
                batch.cell_district_override.erase(command.cell);
                batch.cell_admin_manual_release[command.cell] = slot;
            }
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
        } else if (command.opcode == COMMAND_RENAME_ADMIN_DISTRICT) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) {
                error = "country_handle_invalid";
                break;
            }
            AdminDistrict *target_dist = nullptr;
            for (AdminDistrict &d : batch.admin_districts) {
                if (d.country_slot == slot && d.district_id == command.aux) {
                    target_dist = &d;
                    break;
                }
            }
            if (target_dist == nullptr) {
                error = "country_admin_district_not_found";
                break;
            }
            target_dist->name_override = command.display_name;
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
        } else if (command.opcode == COMMAND_SET_DISTRICT_POPULATION_DECREE ||
                   command.opcode == COMMAND_SET_DISTRICT_INDUSTRY_DECREE) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) {
                error = "country_handle_invalid";
                break;
            }
            const uint32_t caps = static_cast<size_t>(slot) < batch.countries.political_regime_capability_bits.size()
                ? batch.countries.political_regime_capability_bits[static_cast<size_t>(slot)] : 0u;
            if ((caps & CAP_DISTRICT_DECREES) == 0u) {
                error = "political_regime_lacks_district_decrees";
                break;
            }
            AdminDistrict *target_dist = nullptr;
            for (AdminDistrict &d : batch.admin_districts) {
                if (d.country_slot == slot && d.district_id == command.aux) {
                    target_dist = &d;
                    break;
                }
            }
            if (target_dist == nullptr) {
                error = "country_admin_district_not_found";
                break;
            }
            if (command.opcode == COMMAND_SET_DISTRICT_POPULATION_DECREE) {
                target_dist->population_decree = static_cast<int8_t>(command.tax_rate_basis_points);
            } else {
                target_dist->industry_decree_sector = static_cast<int8_t>(command.tax_rate_basis_points);
            }
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
        } else if ((command.opcode >= COMMAND_SET_DISTRICT_TAX_DEFAULT &&
                    command.opcode <= COMMAND_CLEAR_DISTRICT_TAX_POLICY) ||
                   command.opcode == COMMAND_CLEAR_DISTRICT_TAX_DEFAULT) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) {
                error = "country_handle_invalid";
                break;
            }
            const AdminDistrict *found_dist = nullptr;
            for (const AdminDistrict &d : batch.admin_districts) {
                if (d.country_slot == slot && d.district_id == command.aux) {
                    found_dist = &d;
                    break;
                }
            }
            if (found_dist == nullptr) {
                error = "country_admin_district_not_found";
                break;
            }
            auto [it, inserted] = batch.district_tax_updates.try_emplace(found_dist->district_id);
            if (inserted) {
                it->second = cell_tax_policy(found_dist->tax_policy_id);
            }
            CellTaxPolicy &policy = it->second;
            if (command.opcode == COMMAND_CLEAR_DISTRICT_TAX_POLICY) {
                policy = CellTaxPolicy{};
            } else if (command.tax_kind < 0 || command.tax_kind >= TAX_KIND_COUNT) {
                error = "country_district_tax_kind_invalid";
                break;
            } else if (command.opcode == COMMAND_CLEAR_DISTRICT_TAX_DEFAULT) {
                policy.defaults[static_cast<size_t>(command.tax_kind)] = TAX_RATE_INHERIT;
                policy.default_modes[static_cast<size_t>(command.tax_kind)] = TAX_MODE_INHERIT;
            } else if (command.opcode == COMMAND_SET_DISTRICT_TAX_DEFAULT) {
                if (!tax_assessment_mode_valid(command.tax_assessment_mode) ||
                    !tax_value_valid(command.tax_assessment_mode,
                                     command.tax_rate_basis_points)) {
                    error = "country_district_tax_rate_invalid";
                    break;
                }
                policy.defaults[static_cast<size_t>(command.tax_kind)] =
                    command.tax_rate_basis_points;
                policy.default_modes[static_cast<size_t>(command.tax_kind)] =
                    command.tax_assessment_mode;
            } else {
                if (command.tax_item < 0 ||
                    command.tax_item >= tax_item_count(command.tax_kind)) {
                    error = "country_district_tax_item_invalid";
                    break;
                }
                const auto key_less = [](const CellTaxOverride &entry,
                                         const std::pair<int32_t, int32_t> &key) {
                    return entry.kind < key.first ||
                        (entry.kind == key.first && entry.item < key.second);
                };
                const std::pair<int32_t, int32_t> key{
                    command.tax_kind, command.tax_item};
                auto entry = std::lower_bound(policy.overrides.begin(),
                                              policy.overrides.end(), key,
                                              key_less);
                const bool exists = entry != policy.overrides.end() &&
                    entry->kind == command.tax_kind &&
                    entry->item == command.tax_item;
                if (command.opcode == COMMAND_CLEAR_DISTRICT_TAX_OVERRIDE) {
                    if (exists) policy.overrides.erase(entry);
                } else {
                    if (!tax_assessment_mode_valid(command.tax_assessment_mode) ||
                        !tax_value_valid(command.tax_assessment_mode,
                                         command.tax_rate_basis_points)) {
                        error = "country_district_tax_rate_invalid";
                        break;
                    }
                    const CellTaxOverride replacement{
                        command.tax_kind, command.tax_item,
                        command.tax_rate_basis_points,
                        command.tax_assessment_mode};
                    if (exists) *entry = replacement;
                    else policy.overrides.insert(entry, replacement);
                }
            }
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
