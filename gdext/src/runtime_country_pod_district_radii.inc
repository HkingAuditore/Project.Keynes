namespace {

bool finalize_country_pod_district_radii(
        RuntimeCountryPodSnapshot &state,
        const RuntimeCountryPodCatalog &catalog,
        const RuntimeCountryPodPlan &plan,
        bool &active_changed,
        std::string &error) {
    active_changed = false;
    std::vector<double> radius_bonuses = plan.frozen_district_radius_bonuses;
    if (!radius_bonuses.empty() &&
        radius_bonuses.size() < state.country_count) {
        radius_bonuses.resize(state.country_count, 0.0);
    }
    if (!country_core_update_country_district_radii(
            state, catalog, radius_bonuses, error)) {
        return false;
    }
    const CountryDistrictRadiusReconcile reconciled =
        country_core_reconcile_country_district_radii(state, catalog);
    // Establishing a legacy baseline changes the persisted/hash-visible
    // processed radius even though it intentionally claims no new cells.
    active_changed = reconciled.processed_changed;
    if (!reconciled.grown_slots.empty()) {
        country_core_claim_country_district_radius_growth(
            state, catalog, reconciled.grown_slots);
    }
    return true;
}

} // namespace
