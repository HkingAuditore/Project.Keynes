    // PKCN v17: Administrative districts (center cells + district tax policies).
    append_le<int32_t>(out, _next_admin_district_id);
    append_le<uint64_t>(out, static_cast<uint64_t>(_admin_districts.size()));
    for (const AdminDistrict &d : _admin_districts) {
        append_le<int32_t>(out, d.district_id);
        append_le<int32_t>(out, d.country_slot);
        append_le<int32_t>(out, d.center_cell);
        append_string(out, d.name_override);
        const CellTaxPolicy &policy = cell_tax_policy(d.tax_policy_id);
        const uint8_t has_policy = policy.empty() ? 0u : 1u;
        append_le<uint8_t>(out, has_policy);
        if (has_policy != 0u) {
            for (int32_t rate : policy.defaults) append_le<int32_t>(out, rate);
            for (int32_t mode : policy.default_modes) append_le<int32_t>(out, mode);
            append_le<uint64_t>(out, static_cast<uint64_t>(policy.overrides.size()));
            for (const CellTaxOverride &entry : policy.overrides) {
                append_le<int32_t>(out, entry.kind);
                append_string(out, tax_item_ids(entry.kind)[
                    static_cast<size_t>(entry.item)]);
                append_le<int32_t>(out, entry.rate);
                append_le<int32_t>(out, entry.mode);
            }
        }
    }

    // PKCN v18: manual cell assignment (sorted by cell) and administrative spend.
    append_le<uint64_t>(out, static_cast<uint64_t>(_cell_district_override.size()));
    append_le<int64_t>(out, _admin_cash_spent_total);
    for (const auto &entry : _cell_district_override) {
        append_le<int32_t>(out, entry.first);
        append_le<int32_t>(out, entry.second);
    }

    // PKCN v20: per-district macro decrees (aligned with _admin_districts order).
    for (const AdminDistrict &d : _admin_districts) {
        append_le<int8_t>(out, d.population_decree);
        append_le<int8_t>(out, d.industry_decree_sector);
    }

    // PKCN v22: cells explicitly released as independent, sorted by cell, the
    // materialized effective radius that day, and the last radius processed
    // per country. An empty processed vector means a legacy baseline still has
    // to be established without claiming.
    append_le<uint64_t>(
        out, static_cast<uint64_t>(_cell_admin_manual_release.size()));
    for (const auto &entry : _cell_admin_manual_release) {
        append_le<int32_t>(out, entry.first);
        append_le<int32_t>(out, entry.second);
    }
    append_vector(out, _country_district_radii);
    append_vector(out, _country_processed_district_radii);

    // PKCN v23: cumulative goods consumed directly from country treasury.
    append_vector(out, _country_treasury_goods_consumed_total);
