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
                d.center_cell < 0 || d.center_cell >= _cell_count) {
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
