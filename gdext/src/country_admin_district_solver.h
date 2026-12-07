#pragma once

#include <cstdint>
#include <vector>

namespace pk {

// Read-only static baseline topology mirrored from the map for deterministic
// administrative district solving. Explicitly excludes seasonal snow/flooding
// so district boundaries never oscillate with seasons.
struct AdminDistrictTopology {
    int32_t cell_count = 0;
    // Fixed stride 6 neighbors per cell (-1 = no neighbor).
    std::vector<int32_t> neighbors;
    // 1 = passable land cell, 0 = impassable/water/peak/volcano.
    std::vector<uint8_t> is_land;
    // Precomputed static terrain_land_enter_cost(base_landform, base_vegetation, 0).
    std::vector<int32_t> static_land_enter_cost;
    // 1 = land cell with river corridor.
    std::vector<uint8_t> has_river;
    // 0 = non-water, 1 = WATER_TIER_LAKE, 2 = WATER_TIER_SHALLOW,
    // 3 = WATER_TIER_FAR, 4 = WATER_TIER_DEEP (see water_tier.h).
    std::vector<uint8_t> water_class;
    // 6-bit mask per cell; edge (u -> dir -> v) is a canal corridor when both
    // endpoints have the reciprocal bit set.
    std::vector<uint8_t> canal_edge_mask;
    uint64_t revision = 0;

    bool valid() const noexcept {
        return cell_count > 0 &&
               neighbors.size() == static_cast<size_t>(cell_count) * 6u &&
               is_land.size() == static_cast<size_t>(cell_count) &&
               static_land_enter_cost.size() == static_cast<size_t>(cell_count) &&
               has_river.size() == static_cast<size_t>(cell_count) &&
               water_class.size() == static_cast<size_t>(cell_count) &&
               canal_edge_mask.size() == static_cast<size_t>(cell_count);
    }

    void clear() {
        cell_count = 0;
        neighbors.clear();
        is_land.clear();
        static_land_enter_cost.clear();
        has_river.clear();
        water_class.clear();
        canal_edge_mask.clear();
        revision = 0;
    }
};

enum AdminDistrictWaterMask : uint8_t {
    ADMIN_WATER_NONE = 0u,
    ADMIN_WATER_RIVER_INLAND = 1u << 0u,
    ADMIN_WATER_COASTAL = 1u << 1u,
    ADMIN_WATER_FAR_SEA = 1u << 2u,
    ADMIN_WATER_DEEP_SEA = 1u << 3u,
};

struct AdminDistrictSpec {
    int32_t district_id = 0;
    int32_t center_cell = -1;
};

// Era-scaled baseline district limits and movement-cost radius (in kTerrainCostScale = 10).
void admin_district_era_baseline(int32_t era_index,
                                 int32_t &out_limit,
                                 int32_t &out_radius_cost) noexcept;

// Multi-source bounded Dijkstra for a single country.
// - Traverses only own land cells and water cells unlocked by `water_capability`.
// - Never transits foreign or neutral land.
// - Ties in movement cost break deterministically by ascending `district_id`.
// - Writes ONLY cells where `cell_country_slot[cell] == country_slot`.
//   Uncovered cells owned by `country_slot` are written as -1.
void solve_country_admin_districts(
    const AdminDistrictTopology &topology,
    const std::vector<int32_t> &cell_country_slot,
    int32_t country_slot,
    uint8_t water_capability,
    int32_t radius_cost,
    const std::vector<AdminDistrictSpec> &country_districts,
    std::vector<int32_t> &io_cell_district_id,
    std::vector<int32_t> *out_cell_cost = nullptr);

// Deterministic 64-bit hash over district definitions and cell assignments,
// consumed by Economy to detect market topology changes.
uint64_t compute_district_topology_hash(
    const std::vector<int32_t> &cell_district_id,
    const std::vector<int32_t> &district_ids,
    const std::vector<int32_t> &district_center_cells,
    const std::vector<int32_t> &district_country_slots) noexcept;

}  // namespace pk
