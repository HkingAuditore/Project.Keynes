bool country_core_update_country_district_radii(
        RuntimeCountryPodSnapshot &state,
        const RuntimeCountryPodCatalog &catalog,
        const std::vector<double> &radius_bonuses,
        std::string &error) {
    error.clear();
    if (!radius_bonuses.empty() &&
        radius_bonuses.size() != state.country_count) {
        error = "country_district_radius_bonus_shape_mismatch";
        return false;
    }

    auto &effective_radii = state.country_district_radii;
    effective_radii.resize(state.country_count, 0);
    for (uint32_t slot = 0; slot < state.country_count; ++slot) {
        int32_t radius = kAdminDistrictDefaultRadiusCost;
        if (state.country_active[slot] != 0u) {
            const int32_t era =
                pod_country_era_index(state, catalog,
                                      static_cast<int32_t>(slot));
            if (!radius_bonuses.empty()) {
                radius = effective_district_radius(era, radius_bonuses[slot]);
            } else {
                int32_t era_limit = 1;
                admin_district_era_baseline(era, era_limit, radius);
                radius = std::clamp<int32_t>(radius, 10, 1000);
            }
        }
        effective_radii[slot] = radius;
    }
    return true;
}

CountryDistrictRadiusReconcile
country_core_reconcile_country_district_radii(
        RuntimeCountryPodSnapshot &state,
        const RuntimeCountryPodCatalog &catalog) {
    CountryDistrictRadiusReconcile result;
    auto &effective_radii = state.country_district_radii;
    auto &processed_radii = state.country_district_processed_radii;
    effective_radii.resize(state.country_count, 0);
    processed_radii.resize(state.country_count, 0);

    for (uint32_t slot = 0; slot < state.country_count; ++slot) {
        const int32_t radius = pod_country_district_radius(
            state, catalog, static_cast<int32_t>(slot));
        const int32_t previous = processed_radii[slot];
        if (previous <= 0) {
            processed_radii[slot] = radius;
            result.processed_changed = true;
            result.baseline_changed = true;
            continue;
        }
        if (radius == previous) continue;

        processed_radii[slot] = radius;
        result.processed_changed = true;
        if (state.country_active[slot] == 0u) continue;
        result.active_processed_changed = true;
        if (radius > previous) {
            result.grown_slots.push_back(static_cast<int32_t>(slot));
        } else {
            pod_recompute_country_districts(
                state, catalog, static_cast<int32_t>(slot));
        }
        ++state.country_state_version[slot];
    }
    return result;
}

void country_core_claim_country_district_radius_growth(
        RuntimeCountryPodSnapshot &state,
        const RuntimeCountryPodCatalog &catalog,
        const std::vector<int32_t> &grown_slots) {
    std::vector<int32_t> unique_slots = grown_slots;
    std::sort(unique_slots.begin(), unique_slots.end());
    unique_slots.erase(
        std::unique(unique_slots.begin(), unique_slots.end()),
        unique_slots.end());
    for (const int32_t slot : unique_slots) {
        if (slot < 0 || slot >= static_cast<int32_t>(state.country_count) ||
            state.country_active[static_cast<size_t>(slot)] == 0) {
            continue;
        }
        pod_claim_uncovered_cells_for_country(state, catalog, slot);
        pod_recompute_country_districts(state, catalog, slot);
    }
}
