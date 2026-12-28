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

// Single-source bounded Dijkstra from one district seat.
// - Traverses only own passable land and unlocked water corridors.
// - Writes `out_reachable[c] = 1` for own passable land cells within
//   `radius_cost` (and always marks `center_cell` when valid and owned).
void compute_district_reach_mask(
    const AdminDistrictTopology &topology,
    const std::vector<int32_t> &cell_country_slot,
    int32_t country_slot,
    uint8_t water_capability,
    int32_t radius_cost,
    int32_t center_cell,
    std::vector<uint8_t> &out_reachable,
    std::vector<int32_t> *out_cost = nullptr);

// ---------------------------------------------------------------------------
// Persistent cell membership ("sticky ownership").
//
// Every non-seat cell assigned to a district is stored explicitly in the
// ordered cell -> district_id map owned by Country (`_cell_district_override`).
// Unlisted non-seat cells remain independent (-1) and are never silently
// absorbed on routine recomputes.
// ---------------------------------------------------------------------------

using AdminDistrictOverrideMap = std::map<int32_t, int32_t>;

// Explicit player request for a district-independent cell. The value is the
// country slot that owns the cell, so a later transfer or return to the same
// country cannot revive stale release intent.
using AdminDistrictManualReleaseMap = std::map<int32_t, int32_t>;

// Claims uncovered own land cells within `district_id`'s seat reach into
// `io_overrides`. Never steals cells already assigned to another valid district
// or explicitly released by the player, and removes the district's own seat
// from `io_overrides`.
void claim_uncovered_cells_for_district(
    const AdminDistrictTopology &topology,
    const std::vector<int32_t> &cell_country_slot,
    int32_t country_slot,
    uint8_t water_capability,
    int32_t radius_cost,
    const std::vector<AdminDistrictSpec> &country_districts,
    int32_t district_id,
    AdminDistrictOverrideMap &io_overrides,
    const AdminDistrictManualReleaseMap &manual_releases);

// Claims uncovered own land cells for all districts of `country_slot` using
// shortest-cost reach. Never steals cells already assigned to another valid
// district or explicitly released by the player.
void claim_uncovered_cells_for_country(
    const AdminDistrictTopology &topology,
    const std::vector<int32_t> &cell_country_slot,
    int32_t country_slot,
    uint8_t water_capability,
    int32_t radius_cost,
    const std::vector<AdminDistrictSpec> &country_districts,
    AdminDistrictOverrideMap &io_overrides,
    const AdminDistrictManualReleaseMap &manual_releases);

// Assigns one newly owned land cell to the nearest district whose seat can
// reach it, using the same shortest-path and district-id tie rules as the
// multi-source solver. All other uncovered cells, including cells explicitly
// released by the player, are left untouched.
void claim_newly_owned_cell_for_country(
    const AdminDistrictTopology &topology,
    const std::vector<int32_t> &cell_country_slot,
    int32_t country_slot,
    uint8_t water_capability,
    int32_t radius_cost,
    const std::vector<AdminDistrictSpec> &country_districts,
    int32_t cell,
    AdminDistrictOverrideMap &io_overrides);

enum class AdminAssignmentVerdict : int32_t {
    OK = 0,
    CELL_INVALID,        // out of bounds, water/impassable, or not owned by the country
    DISTRICT_NOT_FOUND,  // target district missing or owned by another country
    CENTER_PROTECTED,    // the cell is some district's seat
    OUT_OF_RANGE,        // outside the target district seat's governance reach
    NOT_ADJACENT,        // retained for ABI compatibility; no longer emitted
    NOOP,                // already in the target district / already independent
};

// Stable error code string for a verdict ("" for OK).
const char *admin_assignment_error_code(AdminAssignmentVerdict verdict) noexcept;

// Result of reconciling a country's persistent district membership table.
struct AdminDistrictSolveResult {
    // Effective assignment for the country's cells after reconciliation, -1 elsewhere.
    std::vector<int32_t> baseline_district;
    // 1 = the cell lies inside at least one district seat's governance reach.
    std::vector<uint8_t> in_range;
    // Number of membership entries removed because they were no longer valid.
    int32_t pruned_overrides = 0;
};

// Reconciles one country's persistent district membership (`io_overrides`)
// without overwriting or auto-filling unassigned cells.
// `io_overrides` is pruned in place; an entry is removed ONLY when:
//  - its district belongs to `country_slot` but the cell is no longer owned by it,
//  - the cell is owned by `country_slot` but the district is not one of its districts,
//  - the cell is a district seat or is not passable land,
//  - the cell is no longer reachable within `radius_cost` from its own district's
//    seat across own land and unlocked water corridors.
// Entries that belong to other countries are left untouched.
// Writes `io_cell_district_id` for `country_slot`'s cells (seats + valid members,
// -1 for independent cells).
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

// Validates assigning `cell` to `district_id`.
// `target_in_range` is the single-source reach mask computed from `district_id`'s
// own seat (`compute_district_reach_mask`).
AdminAssignmentVerdict admin_district_check_assignment(
    const AdminDistrictTopology &topology,
    const std::vector<int32_t> &cell_country_slot,
    int32_t country_slot,
    const std::vector<AdminDistrictSpec> &country_districts,
    const std::vector<uint8_t> &target_in_range,
    const std::vector<int32_t> &effective_district,
    int32_t cell,
    int32_t district_id) noexcept;

// Validates making `cell` independent (-1). A non-seat own land cell that is
// currently independent is accepted once so the explicit intent can be stored;
// repeat requests return NOOP.
AdminAssignmentVerdict admin_district_check_release(
    const AdminDistrictTopology &topology,
    const AdminDistrictOverrideMap &overrides,
    const AdminDistrictManualReleaseMap &manual_releases,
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
