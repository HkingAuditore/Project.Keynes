#pragma once

#include <cstdint>
#include <map>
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

// Default baseline movement-cost radius for Era 0 (in kTerrainCostScale = 10).
constexpr int32_t kAdminDistrictDefaultRadiusCost = 25;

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
    std::vector<int32_t> *out_cell_cost = nullptr,
    std::vector<uint8_t> *out_in_range = nullptr);

// ---------------------------------------------------------------------------
// Manual cell assignment ("cell override" / locked cells).
//
// A locked cell is pinned to one district regardless of the Dijkstra result.
// The override table is a sorted cell -> district_id map owned by Country. All
// legality rules live here as pure functions so the reference command path and
// the worker (pod) command path run the very same code.
// ---------------------------------------------------------------------------

using AdminDistrictOverrideMap = std::map<int32_t, int32_t>;

enum class AdminAssignmentVerdict : int32_t {
    OK = 0,
    CELL_INVALID,        // out of bounds, water/impassable, or not owned by the country
    DISTRICT_NOT_FOUND,  // target district missing or owned by another country
    CENTER_PROTECTED,    // the cell is some district's seat
    OUT_OF_RANGE,        // outside the governance range (baseline Dijkstra coverage)
    NOT_ADJACENT,        // no effective member of the target district next to the cell
    NOOP,                // already effectively in the target district / nothing to release
};

// Stable error code string for a verdict ("" for OK).
const char *admin_assignment_error_code(AdminAssignmentVerdict verdict) noexcept;

// Result of solving a country's districts with the override table applied.
struct AdminDistrictSolveResult {
    // Baseline (override-free) assignment for the country's cells, -1 elsewhere.
    std::vector<int32_t> baseline_district;
    // 1 = the cell lies inside the governance range (covered by baseline Dijkstra
    // or is a district seat). Independent of overrides.
    std::vector<uint8_t> in_range;
    // Number of override entries removed because they were no longer valid.
    int32_t pruned_overrides = 0;
};

// Solves one country's districts and applies `overrides`.
// `io_overrides` is pruned in place; an entry is removed when:
//  - its district belongs to `country_slot` but the cell is no longer owned by it,
//  - the cell is owned by `country_slot` but the district is not one of its districts,
//  - the cell is a district seat or is not passable land,
//  - the cell is outside the governance range,
//  - the cell is no longer connected to its district seat through cells whose
//    effective assignment is that district (iterated to a fixed point).
// Entries that belong to other countries are left untouched.
// Writes `io_cell_district_id` exactly like solve_country_admin_districts.
void solve_country_admin_districts_with_overrides(
    const AdminDistrictTopology &topology,
    const std::vector<int32_t> &cell_country_slot,
    int32_t country_slot,
    uint8_t water_capability,
    int32_t radius_cost,
    const std::vector<AdminDistrictSpec> &country_districts,
    AdminDistrictOverrideMap &io_overrides,
    std::vector<int32_t> &io_cell_district_id,
    AdminDistrictSolveResult *out_result = nullptr);

// Validates assigning `cell` to `district_id`. `effective_district` is the
// per-cell assignment as of now (baseline plus overrides). `in_range` and
// `baseline_district` come from AdminDistrictSolveResult.
AdminAssignmentVerdict admin_district_check_assignment(
    const AdminDistrictTopology &topology,
    const std::vector<int32_t> &cell_country_slot,
    int32_t country_slot,
    const std::vector<AdminDistrictSpec> &country_districts,
    const std::vector<uint8_t> &in_range,
    const std::vector<int32_t> &effective_district,
    int32_t cell,
    int32_t district_id) noexcept;

// Validates releasing the lock on `cell`: NOOP when the cell is not locked.
AdminAssignmentVerdict admin_district_check_release(
    const AdminDistrictOverrideMap &overrides,
    const std::vector<int32_t> &cell_country_slot,
    int32_t country_slot,
    const std::vector<AdminDistrictSpec> &country_districts,
    int32_t cell) noexcept;

// Deterministic 64-bit hash over district definitions and cell assignments,
// consumed by Economy to detect market topology changes.
uint64_t compute_district_topology_hash(
    const std::vector<int32_t> &cell_district_id,
    const std::vector<int32_t> &district_ids,
    const std::vector<int32_t> &district_center_cells,
    const std::vector<int32_t> &district_country_slots) noexcept;

}  // namespace pk
