#pragma once

#include "country_admin_district_solver.h"
#include "runtime_pod_protocol.h"
#include <algorithm>
#include <cmath>

namespace pk {
// AI proposals and command validation must use the same zero-based era,
// committed radius bonuses and water access for a given country snapshot.
inline uint8_t pod_country_water_capability(const RuntimeCountryPodSnapshot &state,
                                     const RuntimeCountryPodCatalog &catalog,
                                     int32_t slot) {
    if (slot < 0 || slot >= static_cast<int32_t>(state.country_count) ||
        state.technology_words == 0) {
        return ADMIN_WATER_NONE;
    }
    const size_t base = static_cast<size_t>(slot) * state.technology_words;
    const auto has_tech = [&](int32_t tid) -> bool {
        if (tid < 0 || tid >= static_cast<int32_t>(state.technology_count)) return false;
        const size_t word = base + static_cast<size_t>(tid / 64);
        if (word >= state.country_technologies.size()) return false;
        return (state.country_technologies[word] & (uint64_t{1} << (tid % 64))) != 0ULL;
    };
    uint8_t cap = ADMIN_WATER_NONE;
    if (has_tech(catalog.water_tech_river)) cap |= ADMIN_WATER_RIVER_INLAND;
    if (has_tech(catalog.water_tech_shallow)) cap |= ADMIN_WATER_COASTAL;
    if (has_tech(catalog.water_tech_far)) cap |= ADMIN_WATER_FAR_SEA;
    if (has_tech(catalog.water_tech_deep)) cap |= ADMIN_WATER_DEEP_SEA;
    return cap;
}

inline int32_t pod_country_era_index(const RuntimeCountryPodSnapshot &state,
                              const RuntimeCountryPodCatalog &catalog,
                              int32_t slot) {
    if (slot < 0 || slot >= static_cast<int32_t>(state.country_count) ||
        state.technology_words == 0) {
        return 0;
    }
    int32_t era = 0;
    const size_t base = static_cast<size_t>(slot) * state.technology_words;
    for (int32_t i = 0; i < static_cast<int32_t>(catalog.technology_era_milestone_indices.size()); ++i) {
        const int32_t tid = catalog.technology_era_milestone_indices[static_cast<size_t>(i)];
        if (tid < 0 || tid >= static_cast<int32_t>(state.technology_count)) continue;
        const size_t word = base + static_cast<size_t>(tid / 64);
        if (word < state.country_technologies.size() &&
            (state.country_technologies[word] & (uint64_t{1} << (tid % 64))) != 0ULL) {
            era = i;
        }
    }
    return era;
}

inline int32_t effective_district_limit(int32_t era, double bonus) {
    int32_t base = 1, radius = kAdminDistrictDefaultRadiusCost;
    admin_district_era_baseline(era, base, radius);
    if (!std::isfinite(bonus)) bonus = 0.0;
    return static_cast<int32_t>(std::clamp(base + std::floor(bonus + 1e-6), 1.0, 32.0));
}

// The caller supplies one frozen value per country, including zero on expiry.
inline bool refresh_district_limits(RuntimeCountryPodSnapshot &state,
                                    const RuntimeCountryPodCatalog &catalog,
                                    const std::vector<double> &bonuses) {
    auto &limits = state.country_district_limits;
    bool changed = limits.size() != state.country_count;
    limits.resize(state.country_count, 1);
    for (uint32_t slot = 0; slot < state.country_count; ++slot) {
        if (!state.country_active[slot]) continue;
        const auto limit = effective_district_limit(
            pod_country_era_index(state, catalog, slot), bonuses[slot]);
        if (limits[slot] == limit) continue;
        limits[slot] = limit;
        ++state.country_state_version[slot];
        changed = true;
    }
    return changed;
}

inline int32_t pod_country_district_radius(const RuntimeCountryPodSnapshot &state,
                                    const RuntimeCountryPodCatalog &catalog,
                                    int32_t slot) {
    int32_t era_limit = 1, era_radius = kAdminDistrictDefaultRadiusCost;
    admin_district_era_baseline(pod_country_era_index(state, catalog, slot),
                                    era_limit, era_radius);
    if (slot >= 0 && slot < static_cast<int32_t>(state.country_district_radii.size()) &&
        state.country_district_radii[static_cast<size_t>(slot)] > 0) {
        return std::clamp<int32_t>(
            std::max(era_radius, state.country_district_radii[static_cast<size_t>(slot)]),
            10, 1000);
    }
    return std::clamp<int32_t>(era_radius, 10, 1000);
}

inline AdminDistrictTopology pod_district_topology(const RuntimeCountryPodCatalog &catalog,
                                                int32_t cell_count) {
    AdminDistrictTopology topo;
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

} // namespace pk
