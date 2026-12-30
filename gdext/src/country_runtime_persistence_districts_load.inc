    int32_t saved_next_district_id = 1;
    std::vector<AdminDistrict> saved_districts;
    std::vector<CellTaxPolicy> saved_district_policies;
    if (version >= 17) {
        uint64_t district_count = 0;
        if (!read_le(bytes, cursor, saved_next_district_id) ||
            !read_le(bytes, cursor, district_count) ||
            saved_next_district_id < 1 ||
            district_count > static_cast<uint64_t>(std::max<int32_t>(1, _cell_count))) {
            error = "country_save_districts_header_invalid";
            return false;
        }
        saved_districts.reserve(static_cast<size_t>(district_count));
        saved_district_policies.reserve(static_cast<size_t>(district_count));
        for (uint64_t di = 0; di < district_count; ++di) {
            AdminDistrict d;
            uint8_t has_policy = 0;
            if (!read_le(bytes, cursor, d.district_id) ||
                !read_le(bytes, cursor, d.country_slot) ||
                !read_le(bytes, cursor, d.center_cell) ||
                !read_string(bytes, cursor, d.name_override) ||
                !read_le(bytes, cursor, has_policy) ||
                d.district_id <= 0 ||
                d.country_slot < 0 || d.country_slot >= country_count ||
                d.center_cell < 0 || d.center_cell >= _cell_count ||
                d.name_override.size() >= RUNTIME_COUNTRY_DISPLAY_NAME_CAPACITY) {
                error = "country_save_district_entry_invalid";
                return false;
            }
            CellTaxPolicy dpolicy;
            if (has_policy != 0u) {
                for (int32_t k = 0; k < TAX_KIND_COUNT; ++k) {
                    if (!read_le(bytes, cursor, dpolicy.defaults[static_cast<size_t>(k)])) {
                        error = "country_save_district_policy_invalid";
                        return false;
                    }
                }
                for (int32_t k = 0; k < TAX_KIND_COUNT; ++k) {
                    if (!read_le(bytes, cursor, dpolicy.default_modes[static_cast<size_t>(k)])) {
                        error = "country_save_district_policy_invalid";
                        return false;
                    }
                }
                uint64_t ov_count = 0;
                if (!read_le(bytes, cursor, ov_count) || ov_count > 65536ULL) {
                    error = "country_save_district_policy_invalid";
                    return false;
                }
                dpolicy.overrides.reserve(static_cast<size_t>(ov_count));
                for (uint64_t oi = 0; oi < ov_count; ++oi) {
                    int32_t kind = -1, rate = 0, mode = TAX_MODE_PERCENT_BP;
                    std::string item_key;
                    if (!read_le(bytes, cursor, kind) ||
                        !read_string(bytes, cursor, item_key) ||
                        !read_le(bytes, cursor, rate) ||
                        !read_le(bytes, cursor, mode) ||
                        kind < 0 || kind >= TAX_KIND_COUNT) {
                        error = "country_save_district_policy_invalid";
                        return false;
                    }
                    const int32_t item = tax_item_index(kind, item_key);
                    if (item < 0) {
                        error = "country_save_district_policy_item_unknown";
                        return false;
                    }
                    dpolicy.overrides.push_back({kind, item, rate, mode});
                }
            }
            saved_districts.push_back(std::move(d));
            saved_district_policies.push_back(std::move(dpolicy));
        }
    }
    // PKCN v18: manual cell assignment and administrative spend. Every entry is
    // validated against the districts read above; nothing is installed until the
    // whole save has decoded.
    AdminDistrictOverrideMap saved_overrides;
    AdminDistrictManualReleaseMap saved_manual_releases;
    std::vector<int32_t> saved_effective_radii;
    std::vector<int32_t> saved_processed_radii;
    int64_t saved_admin_cash_spent = 0;
    if (version >= 18) {
        uint64_t override_count = 0;
        if (!read_le(bytes, cursor, override_count) ||
            !read_le(bytes, cursor, saved_admin_cash_spent) ||
            override_count > static_cast<uint64_t>(std::max<int32_t>(0, _cell_count)) ||
            saved_admin_cash_spent < 0) {
            error = "country_save_district_override_header_invalid";
            return false;
        }
        int32_t previous_cell = -1;
        for (uint64_t oi = 0; oi < override_count; ++oi) {
            int32_t cell = 0;
            int32_t district_id = 0;
            bool known_district = false;
            if (!read_le(bytes, cursor, cell) || !read_le(bytes, cursor, district_id)) {
                error = "country_save_district_override_entry_invalid";
                return false;
            }
            for (const AdminDistrict &d : saved_districts) {
                if (d.district_id == district_id) { known_district = true; break; }
            }
            // Strictly ascending cells: duplicates and disorder are corruption.
            if (cell <= previous_cell || cell >= _cell_count || !known_district) {
                error = "country_save_district_override_entry_invalid";
                return false;
            }
            previous_cell = cell;
            saved_overrides.emplace_hint(saved_overrides.end(), cell, district_id);
        }
    }
    // PKCN v20: per-district macro decrees (population guidance + industry priority).
    if (version >= 20) {
        for (AdminDistrict &d : saved_districts) {
            int8_t pop_decree = 0;
            int8_t ind_decree = -1;
            if (!read_le(bytes, cursor, pop_decree) || !read_le(bytes, cursor, ind_decree) ||
                pop_decree < 0 || pop_decree > 2 || ind_decree < -1 || ind_decree > 15) {
                error = "country_save_district_decree_invalid";
                return false;
            }
            d.population_decree = pop_decree;
            d.industry_decree_sector = ind_decree;
        }
    }
    if (version >= 22) {
        uint64_t release_count = 0;
        if (!read_le(bytes, cursor, release_count) ||
            release_count >
                static_cast<uint64_t>(std::max<int32_t>(0, _cell_count))) {
            error = "country_save_admin_release_header_invalid";
            return false;
        }
        std::vector<int32_t> seats;
        seats.reserve(saved_districts.size());
        for (const AdminDistrict &d : saved_districts)
            seats.push_back(d.center_cell);
        std::sort(seats.begin(), seats.end());
        int32_t previous_cell = -1;
        for (uint64_t i = 0; i < release_count; ++i) {
            int32_t cell = -1;
            int32_t owner = -1;
            if (!read_le(bytes, cursor, cell) || !read_le(bytes, cursor, owner)) {
                error = "country_save_admin_release_entry_invalid";
                return false;
            }
            const bool valid_owner =
                owner >= 0 && owner < country_count &&
                countries.active[static_cast<size_t>(owner)] != 0;
            const bool reserved_seat =
                std::binary_search(seats.begin(), seats.end(), cell);
            if (cell <= previous_cell || cell < 0 || cell >= _cell_count ||
                !valid_owner || owners[static_cast<size_t>(cell)] != owner ||
                cell_water_or_unknown(cell) || reserved_seat ||
                saved_overrides.find(cell) != saved_overrides.end()) {
                error = "country_save_admin_release_entry_invalid";
                return false;
            }
            previous_cell = cell;
            saved_manual_releases.emplace_hint(
                saved_manual_releases.end(), cell, owner);
        }
        if (!read_vector(bytes, cursor, saved_effective_radii,
                         static_cast<uint64_t>(country_count))) {
            error = "country_save_effective_radius_header_invalid";
            return false;
        }
        if (!saved_effective_radii.empty() &&
            saved_effective_radii.size() !=
                static_cast<size_t>(country_count)) {
            error = "country_save_effective_radius_shape_invalid";
            return false;
        }
        for (const int32_t radius : saved_effective_radii) {
            if (radius < 10 || radius > 1000) {
                error = "country_save_effective_radius_entry_invalid";
                return false;
            }
        }
        if (!read_vector(bytes, cursor, saved_processed_radii,
                         static_cast<uint64_t>(country_count))) {
            error = "country_save_processed_radius_header_invalid";
            return false;
        }
        if (!saved_processed_radii.empty() &&
            saved_processed_radii.size() !=
                static_cast<size_t>(country_count)) {
            error = "country_save_processed_radius_shape_invalid";
            return false;
        }
        for (const int32_t radius : saved_processed_radii) {
            if (radius < 10 || radius > 1000) {
                error = "country_save_processed_radius_entry_invalid";
                return false;
            }
        }
        if ((!saved_manual_releases.empty() ||
             !saved_processed_radii.empty()) &&
            saved_effective_radii.empty()) {
            error = "country_save_effective_radius_missing";
            return false;
        }
    }
    // PKCN v23: cumulative goods consumed directly from country treasury.
    std::vector<int64_t> saved_treasury_goods_consumed_total;
    if (version >= 23) {
        if (!read_vector(bytes, cursor, saved_treasury_goods_consumed_total,
                         static_cast<uint64_t>(country_count))) {
            error = "country_save_treasury_goods_consumed_header_invalid";
            return false;
        }
        if (!saved_treasury_goods_consumed_total.empty() &&
            saved_treasury_goods_consumed_total.size() !=
                static_cast<size_t>(country_count)) {
            error = "country_save_treasury_goods_consumed_shape_invalid";
            return false;
        }
        for (const int64_t total : saved_treasury_goods_consumed_total) {
            if (total < 0) {
                error = "country_save_treasury_goods_consumed_entry_invalid";
                return false;
            }
        }
    }
    for (const Command &command : commands) {
        if (command.opcode < COMMAND_ADD_ADMIN_DISTRICT ||
            command.opcode > COMMAND_ADMIN_DISTRICT_LAST) {
            continue;
        }
        if (version < 17 ||
            (command.opcode >= COMMAND_ASSIGN_CELL_TO_DISTRICT && version < 18)) {
            error = "country_save_district_command_version_invalid";
            return false;
        }
        if (command.opcode == COMMAND_ASSIGN_CELL_TO_DISTRICT &&
            (command.aux <= 0 || command.cell < 0 || command.cell >= _cell_count ||
             cell_water_or_unknown(command.cell))) {
            error = "country_save_district_command_invalid";
            return false;
        }
        if (command.opcode == COMMAND_CLEAR_CELL_DISTRICT_ASSIGNMENT &&
            (command.cell < 0 || command.cell >= _cell_count ||
             cell_water_or_unknown(command.cell))) {
            error = "country_save_district_command_invalid";
            return false;
        }
        if (command.opcode == COMMAND_ADD_ADMIN_DISTRICT &&
            (command.cell < 0 || command.cell >= _cell_count ||
             cell_water_or_unknown(command.cell) ||
             command.display_name.size() >= RUNTIME_COUNTRY_DISPLAY_NAME_CAPACITY)) {
            error = "country_save_district_command_invalid";
            return false;
        }
        if (command.opcode == COMMAND_REMOVE_ADMIN_DISTRICT &&
            command.aux <= 0 &&
            (command.cell < 0 || command.cell >= _cell_count)) {
            error = "country_save_district_command_invalid";
            return false;
        }
        if (command.opcode == COMMAND_MOVE_ADMIN_DISTRICT &&
            (command.aux <= 0 || command.cell < 0 || command.cell >= _cell_count ||
             cell_water_or_unknown(command.cell))) {
            error = "country_save_district_command_invalid";
            return false;
        }
        if (command.opcode == COMMAND_RENAME_ADMIN_DISTRICT &&
            (command.aux <= 0 ||
             command.display_name.size() >= RUNTIME_COUNTRY_DISPLAY_NAME_CAPACITY)) {
            error = "country_save_district_command_invalid";
            return false;
        }
        if (command.opcode == COMMAND_SET_DISTRICT_POPULATION_DECREE &&
            (command.aux <= 0 ||
             command.tax_rate_basis_points < 0 || command.tax_rate_basis_points > 2)) {
            error = "country_save_district_command_invalid";
            return false;
        }
        if (command.opcode == COMMAND_SET_DISTRICT_INDUSTRY_DECREE &&
            (command.aux <= 0 ||
             command.tax_rate_basis_points < -1 || command.tax_rate_basis_points > 15)) {
            error = "country_save_district_command_invalid";
            return false;
        }
        if ((command.opcode >= COMMAND_SET_DISTRICT_TAX_DEFAULT &&
             command.opcode <= COMMAND_CLEAR_DISTRICT_TAX_POLICY) ||
            command.opcode == COMMAND_CLEAR_DISTRICT_TAX_DEFAULT) {
            const bool has_kind = command.opcode != COMMAND_CLEAR_DISTRICT_TAX_POLICY;
            const bool has_item = command.opcode == COMMAND_SET_DISTRICT_TAX_OVERRIDE ||
                                  command.opcode == COMMAND_CLEAR_DISTRICT_TAX_OVERRIDE;
            const bool has_rate = command.opcode == COMMAND_SET_DISTRICT_TAX_DEFAULT ||
                                  command.opcode == COMMAND_SET_DISTRICT_TAX_OVERRIDE;
            if (command.aux <= 0 ||
                (has_kind && (command.tax_kind < 0 || command.tax_kind >= TAX_KIND_COUNT)) ||
                (has_item && (command.tax_item < 0 ||
                              command.tax_item >= tax_item_count(command.tax_kind))) ||
                (has_rate && (!tax_assessment_mode_valid(command.tax_assessment_mode) ||
                              !tax_value_valid(command.tax_assessment_mode,
                                               command.tax_rate_basis_points)))) {
                error = "country_save_district_tax_command_invalid";
                return false;
            }
        }
    }
