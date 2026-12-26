// Administrative district helpers for country_core_apply_commands.cpp.

int32_t pod_country_district_limit(const pk::RuntimeCountryPodSnapshot &state,
                                   const pk::RuntimeCountryPodCatalog &catalog,
                                   int32_t slot) {
    int32_t era_limit = 1, era_radius = pk::kAdminDistrictDefaultRadiusCost;
    pk::admin_district_era_baseline(pod_country_era_index(state, catalog, slot),
                                    era_limit, era_radius);
    if (slot >= 0 && slot < static_cast<int32_t>(state.country_district_limits.size()) &&
        state.country_district_limits[static_cast<size_t>(slot)] > 0) {
        return std::clamp<int32_t>(
            std::max(era_limit, state.country_district_limits[static_cast<size_t>(slot)]),
            1, 32);
    }
    return std::clamp<int32_t>(era_limit, 1, 32);
}

int32_t pod_country_district_radius(const pk::RuntimeCountryPodSnapshot &state,
                                    const pk::RuntimeCountryPodCatalog &catalog,
                                    int32_t slot) {
    int32_t era_limit = 1, era_radius = pk::kAdminDistrictDefaultRadiusCost;
    pk::admin_district_era_baseline(pod_country_era_index(state, catalog, slot),
                                    era_limit, era_radius);
    if (slot >= 0 && slot < static_cast<int32_t>(state.country_district_radii.size()) &&
        state.country_district_radii[static_cast<size_t>(slot)] > 0) {
        return std::clamp<int32_t>(
            std::max(era_radius, state.country_district_radii[static_cast<size_t>(slot)]),
            10, 1000);
    }
    return std::clamp<int32_t>(era_radius, 10, 1000);
}

pk::AdminDistrictTopology pod_district_topology(const pk::RuntimeCountryPodCatalog &catalog,
                                                int32_t cell_count) {
    pk::AdminDistrictTopology topo;
    if (catalog.district_topology_cell_count == cell_count &&
        catalog.district_topology_neighbors.size() == static_cast<size_t>(cell_count) * 6u) {
        topo.cell_count = cell_count;
        topo.neighbors = catalog.district_topology_neighbors;
        topo.is_land = catalog.district_topology_is_land;
        topo.static_land_enter_cost = catalog.district_topology_land_cost;
        topo.has_river = catalog.district_topology_has_river;
        topo.water_class = catalog.district_topology_water_class;
        topo.canal_edge_mask = catalog.district_topology_canal_mask;
    }
    return topo;
}

void pod_claim_newly_owned_cell_for_country(
        pk::RuntimeCountryPodSnapshot &state,
        const pk::RuntimeCountryPodCatalog &catalog,
        int32_t slot,
        int32_t cell) {
    if (slot < 0 || slot >= static_cast<int32_t>(state.country_count) ||
        cell < 0 || cell >= static_cast<int32_t>(state.cell_count)) {
        return;
    }
    std::vector<pk::AdminDistrictSpec> specs;
    for (const auto &district : state.admin_districts) {
        if (district.country_slot == slot) {
            specs.push_back(
                pk::AdminDistrictSpec{district.district_id, district.center_cell});
        }
    }
    if (specs.empty()) return;
    std::sort(specs.begin(), specs.end(),
              [](const pk::AdminDistrictSpec &a, const pk::AdminDistrictSpec &b) {
                  return a.district_id < b.district_id;
              });

    pk::AdminDistrictOverrideMap overrides(state.cell_district_override.begin(),
                                           state.cell_district_override.end());
    pk::claim_newly_owned_cell_for_country(
        pod_district_topology(catalog, static_cast<int32_t>(state.cell_count)),
        state.cell_country_slot,
        slot,
        pod_country_water_capability(state, catalog, slot),
        pod_country_district_radius(state, catalog, slot),
        specs,
        cell,
        overrides);
    state.cell_district_override.assign(overrides.begin(), overrides.end());
}

// Everything the manual-assignment commands need to judge one country's
// boundary: the topology, the district seats and the target seat's reach mask.
struct PodAssignmentContext {
    pk::AdminDistrictTopology topo;
    std::vector<pk::AdminDistrictSpec> specs;
    std::vector<uint8_t> in_range;
};

PodAssignmentContext pod_assignment_context(const pk::RuntimeCountryPodSnapshot &state,
                                            const pk::RuntimeCountryPodCatalog &catalog,
                                            int32_t slot,
                                            int32_t target_district_id = 0) {
    PodAssignmentContext ctx;
    const int32_t cell_count = static_cast<int32_t>(state.cell_count);
    ctx.topo = pod_district_topology(catalog, cell_count);
    int32_t target_center = -1;
    for (const auto &d : state.admin_districts) {
        if (d.country_slot == slot) {
            ctx.specs.push_back(pk::AdminDistrictSpec{d.district_id, d.center_cell});
            if (target_district_id > 0 && d.district_id == target_district_id) {
                target_center = d.center_cell;
            }
        }
    }
    std::sort(ctx.specs.begin(), ctx.specs.end(),
              [](const pk::AdminDistrictSpec &a, const pk::AdminDistrictSpec &b) {
                  return a.district_id < b.district_id;
              });
    if (target_center >= 0) {
        pk::compute_district_reach_mask(
            ctx.topo, state.cell_country_slot, slot,
            pod_country_water_capability(state, catalog, slot),
            pod_country_district_radius(state, catalog, slot),
            target_center, ctx.in_range, nullptr);
    } else {
        ctx.in_range.assign(static_cast<size_t>(std::max(cell_count, 0)), 0u);
    }
    return ctx;
}

// Boundary changes are free when ADMIN_DISTRICT_BOUNDARY_CHANGE_COST == 0.
bool pod_charge_boundary_change(pk::RuntimeCountryPodSnapshot &state, int32_t slot,
                                std::string &error) {
    const int64_t cost = pk::CountryApi::ADMIN_DISTRICT_BOUNDARY_CHANGE_COST;
    if (cost <= 0) return true;
    if (slot < 0 || static_cast<size_t>(slot) >= state.country_cash.size() ||
        state.country_cash[static_cast<size_t>(slot)] < cost ||
        state.admin_cash_spent_total >
            std::numeric_limits<int64_t>::max() - cost) {
        error = "country_admin_district_assignment_cash_insufficient";
        return false;
    }
    state.country_cash[static_cast<size_t>(slot)] -= cost;
    state.admin_cash_spent_total += cost;
    return true;
}

void pod_recompute_country_districts(pk::RuntimeCountryPodSnapshot &state,
                                     const pk::RuntimeCountryPodCatalog &catalog,
                                     int32_t slot) {
    const int32_t cell_count = static_cast<int32_t>(state.cell_count);
    if (cell_count <= 0) return;
    if (static_cast<int32_t>(state.cell_district_id.size()) != cell_count) {
        state.cell_district_id.assign(static_cast<size_t>(cell_count), -1);
    }
    if (slot < 0 || slot >= static_cast<int32_t>(state.country_count)) return;

    const bool alive = state.country_active[static_cast<size_t>(slot)] != 0;
    state.admin_districts.erase(
        std::remove_if(state.admin_districts.begin(), state.admin_districts.end(),
                       [&](const pk::RuntimeCountryPodSnapshot::AdminDistrict &d) {
                           if (d.country_slot != slot) return false;
                           if (!alive) return true;
                           if (d.center_cell < 0 || d.center_cell >= cell_count) return true;
                           return state.cell_country_slot[static_cast<size_t>(d.center_cell)] != slot;
                       }),
        state.admin_districts.end());

    int32_t created_capital_did = 0;
    if (alive && slot < static_cast<int32_t>(state.capital_cell.size())) {
        const int32_t cap = state.capital_cell[static_cast<size_t>(slot)];
        if (cap >= 0 && cap < cell_count &&
            state.cell_country_slot[static_cast<size_t>(cap)] == slot) {
            bool found = false;
            for (const auto &d : state.admin_districts) {
                if (d.country_slot == slot && d.center_cell == cap) {
                    found = true;
                    break;
                }
            }
            if (!found) {
                pk::RuntimeCountryPodSnapshot::AdminDistrict created;
                created.district_id = state.next_admin_district_id++;
                created.country_slot = slot;
                created.center_cell = cap;
                created.tax_policy_id = 0u;
                created_capital_did = created.district_id;
                state.admin_districts.push_back(std::move(created));
            }
        }
    }

    std::sort(state.admin_districts.begin(), state.admin_districts.end(),
              [](const auto &a, const auto &b) { return a.district_id < b.district_id; });

    pk::AdminDistrictTopology topo = pod_district_topology(catalog, cell_count);

    std::vector<pk::AdminDistrictSpec> specs;
    std::unordered_map<int32_t, uint32_t> dist_policy;
    bool any_custom = false;
    for (const auto &d : state.admin_districts) {
        if (d.country_slot != slot) continue;
        specs.push_back(pk::AdminDistrictSpec{d.district_id, d.center_cell});
        dist_policy[d.district_id] = d.tax_policy_id;
        if (d.tax_policy_id != 0u) any_custom = true;
    }

    const uint8_t water_cap = pod_country_water_capability(state, catalog, slot);
    const int32_t radius = pod_country_district_radius(state, catalog, slot);
    pk::AdminDistrictOverrideMap overrides(state.cell_district_override.begin(),
                                           state.cell_district_override.end());
    if (created_capital_did > 0 && topo.valid()) {
        pk::claim_uncovered_cells_for_district(
            topo, state.cell_country_slot, slot, water_cap, radius, specs,
            created_capital_did, overrides);
    }
    pk::solve_country_admin_districts_with_overrides(
        topo,
        state.cell_country_slot,
        slot,
        water_cap,
        radius,
        specs,
        overrides,
        state.cell_district_id,
        nullptr);
    state.cell_district_override.assign(overrides.begin(), overrides.end());

    if (any_custom && state.cell_tax_policy_ids.size() == static_cast<size_t>(cell_count)) {
        for (int32_t c = 0; c < cell_count; ++c) {
            if (state.cell_country_slot[static_cast<size_t>(c)] != slot) continue;
            const int32_t did = state.cell_district_id[static_cast<size_t>(c)];
            uint32_t pid = 0u;
            if (did > 0) {
                auto it = dist_policy.find(did);
                if (it != dist_policy.end()) pid = it->second;
            }
            state.cell_tax_policy_ids[static_cast<size_t>(c)] = pid;
        }
    }

    std::vector<int32_t> ids, centers, slots;
    ids.reserve(state.admin_districts.size());
    centers.reserve(state.admin_districts.size());
    slots.reserve(state.admin_districts.size());
    for (const auto &d : state.admin_districts) {
        ids.push_back(d.district_id);
        centers.push_back(d.center_cell);
        slots.push_back(d.country_slot);
    }
    state.district_topology_hash = pk::compute_district_topology_hash(
        state.cell_district_id, ids, centers, slots);
}
