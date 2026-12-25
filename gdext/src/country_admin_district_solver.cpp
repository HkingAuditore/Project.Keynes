#include "country_admin_district_solver.h"

#include "fnv1a_bytes.h"
#include "terrain_movement_cost.h"

#include <algorithm>
#include <limits>
#include <queue>

namespace pk {

namespace {

constexpr int32_t kWaterStepLake = 5;
constexpr int32_t kWaterStepShallow = 6;
constexpr int32_t kWaterStepFar = 8;
constexpr int32_t kWaterStepDeep = 10;

inline bool water_unlocked(uint8_t water_class, uint8_t capability) noexcept {
    if (water_class == 1u) {
        return (capability & (ADMIN_WATER_RIVER_INLAND | ADMIN_WATER_COASTAL |
                              ADMIN_WATER_FAR_SEA | ADMIN_WATER_DEEP_SEA)) != 0u;
    }
    if (water_class == 2u) {
        return (capability & (ADMIN_WATER_COASTAL | ADMIN_WATER_FAR_SEA |
                              ADMIN_WATER_DEEP_SEA)) != 0u;
    }
    if (water_class == 3u) {
        return (capability & (ADMIN_WATER_FAR_SEA | ADMIN_WATER_DEEP_SEA)) != 0u;
    }
    if (water_class == 4u) {
        return (capability & ADMIN_WATER_DEEP_SEA) != 0u;
    }
    return false;
}

inline int32_t water_step_cost(uint8_t water_class) noexcept {
    if (water_class == 1u) return kWaterStepLake;
    if (water_class == 2u) return kWaterStepShallow;
    if (water_class == 3u) return kWaterStepFar;
    if (water_class == 4u) return kWaterStepDeep;
    return std::numeric_limits<int32_t>::max();
}

inline bool reciprocal_canal(const AdminDistrictTopology &topology,
                             int32_t u, int32_t dir, int32_t v) noexcept {
    if (u < 0 || v < 0 || dir < 0 || dir >= 6) return false;
    const uint8_t u_mask = topology.canal_edge_mask[static_cast<size_t>(u)];
    if ((u_mask & static_cast<uint8_t>(1u << dir)) == 0u) return false;
    const uint8_t v_mask = topology.canal_edge_mask[static_cast<size_t>(v)];
    if (v_mask == 0u) return false;
    const size_t v_base = static_cast<size_t>(v) * 6u;
    for (int32_t rev = 0; rev < 6; ++rev) {
        if (topology.neighbors[v_base + static_cast<size_t>(rev)] == u) {
            return (v_mask & static_cast<uint8_t>(1u << rev)) != 0u;
        }
    }
    return false;
}

struct QueueNode {
    int32_t cost = 0;
    int32_t district_id = 0;
    int32_t cell = -1;

    bool operator>(const QueueNode &other) const noexcept {
        if (cost != other.cost) return cost > other.cost;
        if (district_id != other.district_id) return district_id > other.district_id;
        return cell > other.cell;
    }
};

struct ReachNode {
    int32_t cost = 0;
    int32_t cell = -1;

    bool operator>(const ReachNode &other) const noexcept {
        if (cost != other.cost) return cost > other.cost;
        return cell > other.cell;
    }
};

void run_single_source_reach(
        const AdminDistrictTopology &topology,
        const std::vector<int32_t> &cell_country_slot,
        int32_t country_slot,
        uint8_t water_capability,
        int32_t bounded_radius,
        int32_t center_cell,
        std::vector<int32_t> &best_cost,
        std::vector<int32_t> &visited) {
    const int32_t cell_count = static_cast<int32_t>(cell_country_slot.size());
    if (center_cell < 0 || center_cell >= cell_count) return;
    if (cell_country_slot[static_cast<size_t>(center_cell)] != country_slot) return;
    if (topology.is_land[static_cast<size_t>(center_cell)] == 0u) return;

    constexpr int32_t kInf = std::numeric_limits<int32_t>::max();
    std::priority_queue<ReachNode, std::vector<ReachNode>, std::greater<ReachNode>> pq;
    best_cost[static_cast<size_t>(center_cell)] = 0;
    visited.push_back(center_cell);
    pq.push(ReachNode{0, center_cell});

    while (!pq.empty()) {
        const ReachNode top = pq.top();
        pq.pop();
        const size_t u_idx = static_cast<size_t>(top.cell);
        if (top.cost != best_cost[u_idx]) continue;
        if (top.cost >= bounded_radius) continue;

        const bool u_is_land = topology.is_land[u_idx] != 0u;
        const bool u_has_river = topology.has_river[u_idx] != 0u;
        const size_t n_base = u_idx * 6u;

        for (int32_t dir = 0; dir < 6; ++dir) {
            const int32_t v = topology.neighbors[n_base + static_cast<size_t>(dir)];
            if (v < 0 || v >= cell_count) continue;
            const size_t v_idx = static_cast<size_t>(v);

            int32_t step = kInf;
            if (topology.is_land[v_idx] != 0u) {
                if (cell_country_slot[v_idx] != country_slot) continue;
                int32_t enter_cost = topology.static_land_enter_cost[v_idx];
                if (enter_cost < kTerrainCostScale) enter_cost = kTerrainCostScale;
                if (u_is_land) {
                    const bool canal = reciprocal_canal(topology, top.cell, dir, v);
                    const bool river_corridor =
                        ((water_capability & ADMIN_WATER_RIVER_INLAND) != 0u) &&
                        u_has_river && (topology.has_river[v_idx] != 0u);
                    if (canal || river_corridor) {
                        enter_cost = std::max(kTerrainMinCorridorStepCost, enter_cost / 2);
                    }
                }
                step = enter_cost;
            } else {
                const uint8_t wc = topology.water_class[v_idx];
                if (!water_unlocked(wc, water_capability)) continue;
                step = water_step_cost(wc);
            }

            if (step == kInf) continue;
            if (top.cost > bounded_radius - step) continue;
            const int32_t next_cost = top.cost + step;
            if (next_cost < best_cost[v_idx]) {
                if (best_cost[v_idx] == kInf) visited.push_back(v);
                best_cost[v_idx] = next_cost;
                pq.push(ReachNode{next_cost, v});
            }
        }
    }
}

}  // namespace

void admin_district_era_baseline(int32_t era_index,
                                 int32_t &out_limit,
                                 int32_t &out_radius_cost) noexcept {
    // 0: stone, 1: agrarian, 2: kingdom, 3: empire, 4: exploration,
    // 5: enlightenment, 6: steam, 7+: electrical..intelligent
    if (era_index <= 0) {
        out_limit = 1;
        out_radius_cost = kAdminDistrictDefaultRadiusCost;
    } else if (era_index == 1) {
        out_limit = 2;
        out_radius_cost = 35;
    } else if (era_index == 2) {
        out_limit = 3;
        out_radius_cost = 50;
    } else if (era_index == 3) {
        out_limit = 5;
        out_radius_cost = 65;
    } else if (era_index == 4) {
        out_limit = 6;
        out_radius_cost = 85;
    } else if (era_index == 5) {
        out_limit = 8;
        out_radius_cost = 105;
    } else if (era_index == 6) {
        out_limit = 10;
        out_radius_cost = 130;
    } else {
        out_limit = 12;
        out_radius_cost = 160;
    }
}

void solve_country_admin_districts(
        const AdminDistrictTopology &topology,
        const std::vector<int32_t> &cell_country_slot,
        int32_t country_slot,
        uint8_t water_capability,
        int32_t radius_cost,
        const std::vector<AdminDistrictSpec> &country_districts,
        std::vector<int32_t> &io_cell_district_id,
        std::vector<int32_t> *out_cell_cost,
        std::vector<uint8_t> *out_in_range) {
    const int32_t cell_count = static_cast<int32_t>(cell_country_slot.size());
    if (out_in_range != nullptr) {
        out_in_range->assign(static_cast<size_t>(std::max<int32_t>(0, cell_count)), 0u);
    }
    if (cell_count <= 0 || country_slot < 0) return;
    if (static_cast<int32_t>(io_cell_district_id.size()) != cell_count) {
        io_cell_district_id.assign(static_cast<size_t>(cell_count), -1);
    }

    // Clear previous assignments for this country's cells.
    for (int32_t cell = 0; cell < cell_count; ++cell) {
        if (cell_country_slot[static_cast<size_t>(cell)] == country_slot) {
            io_cell_district_id[static_cast<size_t>(cell)] = -1;
        }
    }
    if (out_cell_cost != nullptr) {
        out_cell_cost->assign(static_cast<size_t>(cell_count), -1);
    }

    if (country_districts.empty()) return;

    // Fallback when static map topology was not captured (e.g. minimal unit tests):
    // each valid center cell covers itself deterministically.
    if (!topology.valid() || topology.cell_count != cell_count) {
        for (const AdminDistrictSpec &spec : country_districts) {
            if (spec.district_id <= 0 || spec.center_cell < 0 ||
                spec.center_cell >= cell_count) {
                continue;
            }
            if (cell_country_slot[static_cast<size_t>(spec.center_cell)] != country_slot) {
                continue;
            }
            const int32_t prev = io_cell_district_id[static_cast<size_t>(spec.center_cell)];
            if (prev <= 0 || spec.district_id < prev) {
                io_cell_district_id[static_cast<size_t>(spec.center_cell)] = spec.district_id;
                if (out_cell_cost != nullptr) {
                    (*out_cell_cost)[static_cast<size_t>(spec.center_cell)] = 0;
                }
            }
            if (out_in_range != nullptr) {
                (*out_in_range)[static_cast<size_t>(spec.center_cell)] = 1u;
            }
        }
        return;
    }

    const int32_t bounded_radius = std::max<int32_t>(0, radius_cost);
    constexpr int32_t kInf = std::numeric_limits<int32_t>::max();
    std::vector<int32_t> best_cost(static_cast<size_t>(cell_count), kInf);
    std::vector<int32_t> best_district(static_cast<size_t>(cell_count), -1);
    std::priority_queue<QueueNode, std::vector<QueueNode>, std::greater<QueueNode>> pq;

    for (const AdminDistrictSpec &spec : country_districts) {
        const int32_t center = spec.center_cell;
        if (spec.district_id <= 0 || center < 0 || center >= cell_count) continue;
        if (cell_country_slot[static_cast<size_t>(center)] != country_slot) continue;
        if (topology.is_land[static_cast<size_t>(center)] == 0u) continue;
        if (best_cost[static_cast<size_t>(center)] > 0 ||
            (best_cost[static_cast<size_t>(center)] == 0 &&
             (best_district[static_cast<size_t>(center)] <= 0 ||
              spec.district_id < best_district[static_cast<size_t>(center)]))) {
            best_cost[static_cast<size_t>(center)] = 0;
            best_district[static_cast<size_t>(center)] = spec.district_id;
            pq.push(QueueNode{0, spec.district_id, center});
        }
    }

    while (!pq.empty()) {
        const QueueNode top = pq.top();
        pq.pop();
        const size_t u_idx = static_cast<size_t>(top.cell);
        if (top.cost != best_cost[u_idx] || top.district_id != best_district[u_idx]) {
            continue;
        }
        if (top.cost >= bounded_radius) continue;

        const bool u_is_land = topology.is_land[u_idx] != 0u;
        const bool u_has_river = topology.has_river[u_idx] != 0u;
        const size_t n_base = u_idx * 6u;

        for (int32_t dir = 0; dir < 6; ++dir) {
            const int32_t v = topology.neighbors[n_base + static_cast<size_t>(dir)];
            if (v < 0 || v >= cell_count) continue;
            const size_t v_idx = static_cast<size_t>(v);

            int32_t step = kInf;
            if (topology.is_land[v_idx] != 0u) {
                // Land traversal is strictly restricted to own national territory.
                if (cell_country_slot[v_idx] != country_slot) continue;
                int32_t enter_cost = topology.static_land_enter_cost[v_idx];
                if (enter_cost < kTerrainCostScale) enter_cost = kTerrainCostScale;
                if (u_is_land) {
                    const bool canal = reciprocal_canal(topology, top.cell, dir, v);
                    const bool river_corridor =
                        ((water_capability & ADMIN_WATER_RIVER_INLAND) != 0u) &&
                        u_has_river && (topology.has_river[v_idx] != 0u);
                    if (canal || river_corridor) {
                        enter_cost = std::max(kTerrainMinCorridorStepCost, enter_cost / 2);
                    }
                }
                step = enter_cost;
            } else {
                const uint8_t wc = topology.water_class[v_idx];
                if (!water_unlocked(wc, water_capability)) continue;
                step = water_step_cost(wc);
            }

            if (step == kInf) continue;
            if (top.cost > bounded_radius - step) continue;
            const int32_t next_cost = top.cost + step;

            if (next_cost < best_cost[v_idx] ||
                (next_cost == best_cost[v_idx] &&
                 (best_district[v_idx] <= 0 || top.district_id < best_district[v_idx]))) {
                best_cost[v_idx] = next_cost;
                best_district[v_idx] = top.district_id;
                pq.push(QueueNode{next_cost, top.district_id, v});
            }
        }
    }

    for (int32_t cell = 0; cell < cell_count; ++cell) {
        const size_t idx = static_cast<size_t>(cell);
        if (cell_country_slot[idx] != country_slot) continue;
        if (topology.is_land[idx] == 0u) continue;
        if (best_cost[idx] <= bounded_radius && best_district[idx] > 0) {
            io_cell_district_id[idx] = best_district[idx];
            if (out_cell_cost != nullptr) {
                (*out_cell_cost)[idx] = best_cost[idx];
            }
            if (out_in_range != nullptr) (*out_in_range)[idx] = 1u;
        }
    }
    // The seat always belongs to its own district. Flood fill skips a center
    // whose topology bit says it is not land, which left capital cities
    // looking unassigned in the inspector.
    for (const AdminDistrictSpec &spec : country_districts) {
        const int32_t center = spec.center_cell;
        if (spec.district_id <= 0 || center < 0 || center >= cell_count) continue;
        if (cell_country_slot[static_cast<size_t>(center)] != country_slot) continue;
        io_cell_district_id[static_cast<size_t>(center)] = spec.district_id;
        if (out_cell_cost != nullptr) {
            (*out_cell_cost)[static_cast<size_t>(center)] = 0;
        }
        if (out_in_range != nullptr) (*out_in_range)[static_cast<size_t>(center)] = 1u;
    }
}

void compute_district_reach_mask(
        const AdminDistrictTopology &topology,
        const std::vector<int32_t> &cell_country_slot,
        int32_t country_slot,
        uint8_t water_capability,
        int32_t radius_cost,
        int32_t center_cell,
        std::vector<uint8_t> &out_reachable,
        std::vector<int32_t> *out_cost) {
    const int32_t cell_count = static_cast<int32_t>(cell_country_slot.size());
    out_reachable.assign(static_cast<size_t>(std::max<int32_t>(0, cell_count)), 0u);
    if (out_cost != nullptr) {
        out_cost->assign(static_cast<size_t>(std::max<int32_t>(0, cell_count)), -1);
    }
    if (cell_count <= 0 || country_slot < 0 || center_cell < 0 ||
        center_cell >= cell_count) {
        return;
    }
    if (cell_country_slot[static_cast<size_t>(center_cell)] != country_slot) return;

    if (!topology.valid() || topology.cell_count != cell_count) {
        out_reachable[static_cast<size_t>(center_cell)] = 1u;
        if (out_cost != nullptr) (*out_cost)[static_cast<size_t>(center_cell)] = 0;
        return;
    }

    const int32_t bounded_radius = std::max<int32_t>(0, radius_cost);
    constexpr int32_t kInf = std::numeric_limits<int32_t>::max();
    std::vector<int32_t> best_cost(static_cast<size_t>(cell_count), kInf);
    std::vector<int32_t> visited;
    run_single_source_reach(topology, cell_country_slot, country_slot,
                            water_capability, bounded_radius, center_cell,
                            best_cost, visited);
    for (int32_t c : visited) {
        const size_t idx = static_cast<size_t>(c);
        if (cell_country_slot[idx] != country_slot) continue;
        if (topology.is_land[idx] == 0u) continue;
        if (best_cost[idx] <= bounded_radius) {
            out_reachable[idx] = 1u;
            if (out_cost != nullptr) (*out_cost)[idx] = best_cost[idx];
        }
    }
    out_reachable[static_cast<size_t>(center_cell)] = 1u;
    if (out_cost != nullptr) (*out_cost)[static_cast<size_t>(center_cell)] = 0;
}

const char *admin_assignment_error_code(AdminAssignmentVerdict verdict) noexcept {
    switch (verdict) {
        case AdminAssignmentVerdict::OK: return "";
        case AdminAssignmentVerdict::CELL_INVALID:
            return "country_admin_district_assignment_cell_invalid";
        case AdminAssignmentVerdict::DISTRICT_NOT_FOUND:
            return "country_admin_district_not_found";
        case AdminAssignmentVerdict::CENTER_PROTECTED:
            return "country_admin_district_assignment_center_protected";
        case AdminAssignmentVerdict::OUT_OF_RANGE:
            return "country_admin_district_assignment_out_of_range";
        case AdminAssignmentVerdict::NOT_ADJACENT:
            return "country_admin_district_assignment_not_adjacent";
        case AdminAssignmentVerdict::NOOP:
            return "country_admin_district_assignment_noop";
    }
    return "country_admin_district_assignment_cell_invalid";
}

namespace {

inline bool district_listed(const std::vector<AdminDistrictSpec> &districts,
                            int32_t district_id) noexcept {
    if (district_id <= 0) return false;
    for (const AdminDistrictSpec &spec : districts) {
        if (spec.district_id == district_id) return true;
    }
    return false;
}

inline int32_t district_index_in(const std::vector<AdminDistrictSpec> &districts,
                                 int32_t district_id) noexcept {
    if (district_id <= 0) return -1;
    for (size_t i = 0; i < districts.size(); ++i) {
        if (districts[i].district_id == district_id) return static_cast<int32_t>(i);
    }
    return -1;
}

inline bool cell_is_seat(const std::vector<AdminDistrictSpec> &districts,
                         int32_t cell) noexcept {
    for (const AdminDistrictSpec &spec : districts) {
        if (spec.district_id > 0 && spec.center_cell == cell) return true;
    }
    return false;
}

}  // namespace

void claim_uncovered_cells_for_district(
        const AdminDistrictTopology &topology,
        const std::vector<int32_t> &cell_country_slot,
        int32_t country_slot,
        uint8_t water_capability,
        int32_t radius_cost,
        const std::vector<AdminDistrictSpec> &country_districts,
        int32_t district_id,
        AdminDistrictOverrideMap &io_overrides) {
    const int32_t cell_count = static_cast<int32_t>(cell_country_slot.size());
    if (cell_count <= 0 || country_slot < 0 || district_id <= 0) return;
    const int32_t spec_idx = district_index_in(country_districts, district_id);
    if (spec_idx < 0) return;
    const int32_t center_cell = country_districts[static_cast<size_t>(spec_idx)].center_cell;
    if (center_cell < 0 || center_cell >= cell_count) return;
    if (cell_country_slot[static_cast<size_t>(center_cell)] != country_slot) return;

    // A seat belongs to its own district directly and is never stored as a member.
    io_overrides.erase(center_cell);

    if (!topology.valid() || topology.cell_count != cell_count) return;

    std::vector<uint8_t> reachable;
    compute_district_reach_mask(topology, cell_country_slot, country_slot,
                                water_capability, radius_cost, center_cell,
                                reachable, nullptr);
    for (int32_t c = 0; c < cell_count; ++c) {
        const size_t idx = static_cast<size_t>(c);
        if (reachable[idx] == 0u) continue;
        if (cell_country_slot[idx] != country_slot) continue;
        if (cell_is_seat(country_districts, c)) continue;
        const auto existing = io_overrides.find(c);
        // Never steal a cell that already belongs to any valid district of this country.
        if (existing != io_overrides.end() &&
            district_listed(country_districts, existing->second)) {
            continue;
        }
        io_overrides[c] = district_id;
    }
}

void claim_uncovered_cells_for_country(
        const AdminDistrictTopology &topology,
        const std::vector<int32_t> &cell_country_slot,
        int32_t country_slot,
        uint8_t water_capability,
        int32_t radius_cost,
        const std::vector<AdminDistrictSpec> &country_districts,
        AdminDistrictOverrideMap &io_overrides) {
    const int32_t cell_count = static_cast<int32_t>(cell_country_slot.size());
    if (cell_count <= 0 || country_slot < 0 || country_districts.empty()) return;
    if (!topology.valid() || topology.cell_count != cell_count) return;

    std::vector<int32_t> nearest(static_cast<size_t>(cell_count), -1);
    solve_country_admin_districts(topology, cell_country_slot, country_slot,
                                  water_capability, radius_cost, country_districts,
                                  nearest, nullptr, nullptr);
    for (int32_t c = 0; c < cell_count; ++c) {
        const size_t idx = static_cast<size_t>(c);
        if (cell_country_slot[idx] != country_slot) continue;
        const int32_t did = nearest[idx];
        if (did <= 0 || cell_is_seat(country_districts, c)) continue;
        const auto existing = io_overrides.find(c);
        if (existing != io_overrides.end() &&
            district_listed(country_districts, existing->second)) {
            continue;
        }
        io_overrides[c] = did;
    }
}

void solve_country_admin_districts_with_overrides(
        const AdminDistrictTopology &topology,
        const std::vector<int32_t> &cell_country_slot,
        int32_t country_slot,
        uint8_t water_capability,
        int32_t radius_cost,
        const std::vector<AdminDistrictSpec> &country_districts,
        AdminDistrictOverrideMap &io_overrides,
        std::vector<int32_t> &io_cell_district_id,
        AdminDistrictSolveResult *out_result) {
    const int32_t cell_count = static_cast<int32_t>(cell_country_slot.size());
    std::vector<uint8_t> in_range(
        static_cast<size_t>(std::max<int32_t>(0, cell_count)), 0u);
    if (cell_count <= 0 || country_slot < 0) {
        if (out_result != nullptr) {
            out_result->baseline_district = io_cell_district_id;
            out_result->in_range = std::move(in_range);
            out_result->pruned_overrides = 0;
        }
        return;
    }
    if (static_cast<int32_t>(io_cell_district_id.size()) != cell_count) {
        io_cell_district_id.assign(static_cast<size_t>(cell_count), -1);
    }
    for (int32_t c = 0; c < cell_count; ++c) {
        if (cell_country_slot[static_cast<size_t>(c)] == country_slot) {
            io_cell_district_id[static_cast<size_t>(c)] = -1;
        }
    }

    const bool topo_valid = topology.valid() && topology.cell_count == cell_count;
    int32_t pruned = 0;
    std::vector<std::vector<int32_t>> members_by_spec(country_districts.size());

    // Step 1: Structural pruning (bounds, ownership, surviving district, seat, land).
    for (auto it = io_overrides.begin(); it != io_overrides.end();) {
        const int32_t cell = it->first;
        const int32_t did = it->second;
        const int32_t spec_idx = district_index_in(country_districts, did);
        const bool did_ours = spec_idx >= 0;
        const bool in_bounds = cell >= 0 && cell < cell_count;
        const bool owned = in_bounds &&
            cell_country_slot[static_cast<size_t>(cell)] == country_slot;
        bool erase = false;
        if (!in_bounds) {
            erase = did_ours;
        } else if (did_ours && !owned) {
            erase = true;  // the cell changed hands
        } else if (owned && !did_ours) {
            erase = true;  // the district vanished or belongs to another country
        } else if (owned && did_ours) {
            if (cell_is_seat(country_districts, cell) ||
                (topo_valid && topology.is_land[static_cast<size_t>(cell)] == 0u)) {
                erase = true;
            }
        }
        if (erase) {
            it = io_overrides.erase(it);
            ++pruned;
        } else {
            if (owned && did_ours) {
                members_by_spec[static_cast<size_t>(spec_idx)].push_back(cell);
            }
            ++it;
        }
    }

    // Step 2: Per-district seat reach & connectivity pruning (supports unlocked
    // water corridors and canals; prunes cells outside their own seat's radius
    // or cut off by foreign/neutral territory).
    const int32_t bounded_radius = std::max<int32_t>(0, radius_cost);
    if (topo_valid) {
        constexpr int32_t kInf = std::numeric_limits<int32_t>::max();
        std::vector<int32_t> best_cost;
        std::vector<int32_t> visited;
        for (size_t si = 0; si < country_districts.size(); ++si) {
            const AdminDistrictSpec &spec = country_districts[si];
            const int32_t center = spec.center_cell;
            const bool seat_valid = spec.district_id > 0 && center >= 0 &&
                center < cell_count &&
                cell_country_slot[static_cast<size_t>(center)] == country_slot;
            if (!seat_valid) {
                for (int32_t c : members_by_spec[si]) {
                    if (io_overrides.erase(c) > 0) ++pruned;
                }
                continue;
            }
            if (out_result == nullptr && members_by_spec[si].empty()) {
                continue;
            }
            if (best_cost.empty()) {
                best_cost.assign(static_cast<size_t>(cell_count), kInf);
            }
            run_single_source_reach(topology, cell_country_slot, country_slot,
                                    water_capability, bounded_radius, center,
                                    best_cost, visited);
            for (int32_t c : members_by_spec[si]) {
                if (best_cost[static_cast<size_t>(c)] > bounded_radius) {
                    if (io_overrides.erase(c) > 0) ++pruned;
                }
            }
            if (out_result != nullptr) {
                for (int32_t c : visited) {
                    const size_t idx = static_cast<size_t>(c);
                    if (cell_country_slot[idx] == country_slot &&
                        topology.is_land[idx] != 0u &&
                        best_cost[idx] <= bounded_radius) {
                        in_range[idx] = 1u;
                    }
                }
                in_range[static_cast<size_t>(center)] = 1u;
            }
            for (int32_t c : visited) {
                best_cost[static_cast<size_t>(c)] = kInf;
            }
            visited.clear();
        }
    } else {
        // Without a captured map topology, only valid seats are in range and
        // non-seat members cannot be verified as reachable.
        for (size_t si = 0; si < country_districts.size(); ++si) {
            for (int32_t c : members_by_spec[si]) {
                if (io_overrides.erase(c) > 0) ++pruned;
            }
            const AdminDistrictSpec &spec = country_districts[si];
            const int32_t center = spec.center_cell;
            if (spec.district_id > 0 && center >= 0 && center < cell_count &&
                cell_country_slot[static_cast<size_t>(center)] == country_slot) {
                in_range[static_cast<size_t>(center)] = 1u;
            }
        }
    }

    // Step 3: Materialize persistent effective assignments (members + seats).
    for (const auto &entry : io_overrides) {
        if (entry.first >= 0 && entry.first < cell_count &&
            cell_country_slot[static_cast<size_t>(entry.first)] == country_slot &&
            district_listed(country_districts, entry.second)) {
            io_cell_district_id[static_cast<size_t>(entry.first)] = entry.second;
        }
    }
    for (const AdminDistrictSpec &spec : country_districts) {
        const int32_t center = spec.center_cell;
        if (spec.district_id <= 0 || center < 0 || center >= cell_count) continue;
        if (cell_country_slot[static_cast<size_t>(center)] != country_slot) continue;
        io_cell_district_id[static_cast<size_t>(center)] = spec.district_id;
    }

    if (out_result != nullptr) {
        out_result->baseline_district = io_cell_district_id;
        out_result->in_range = std::move(in_range);
        out_result->pruned_overrides = pruned;
    }
}

AdminAssignmentVerdict admin_district_check_assignment(
        const AdminDistrictTopology &topology,
        const std::vector<int32_t> &cell_country_slot,
        int32_t country_slot,
        const std::vector<AdminDistrictSpec> &country_districts,
        const std::vector<uint8_t> &target_in_range,
        const std::vector<int32_t> &effective_district,
        int32_t cell,
        int32_t district_id) noexcept {
    const int32_t cell_count = static_cast<int32_t>(cell_country_slot.size());
    if (cell < 0 || cell >= cell_count || country_slot < 0 ||
        cell_country_slot[static_cast<size_t>(cell)] != country_slot) {
        return AdminAssignmentVerdict::CELL_INVALID;
    }
    if (topology.valid() && topology.cell_count == cell_count &&
        topology.is_land[static_cast<size_t>(cell)] == 0u) {
        return AdminAssignmentVerdict::CELL_INVALID;
    }
    if (!district_listed(country_districts, district_id)) {
        return AdminAssignmentVerdict::DISTRICT_NOT_FOUND;
    }
    if (cell_is_seat(country_districts, cell)) {
        return AdminAssignmentVerdict::CENTER_PROTECTED;
    }
    if (static_cast<size_t>(cell) >= target_in_range.size() ||
        target_in_range[static_cast<size_t>(cell)] == 0u) {
        return AdminAssignmentVerdict::OUT_OF_RANGE;
    }
    if (static_cast<size_t>(cell) < effective_district.size() &&
        effective_district[static_cast<size_t>(cell)] == district_id) {
        return AdminAssignmentVerdict::NOOP;
    }
    return AdminAssignmentVerdict::OK;
}

AdminAssignmentVerdict admin_district_check_release(
        const AdminDistrictOverrideMap &overrides,
        const std::vector<int32_t> &cell_country_slot,
        int32_t country_slot,
        const std::vector<AdminDistrictSpec> &country_districts,
        int32_t cell) noexcept {
    const int32_t cell_count = static_cast<int32_t>(cell_country_slot.size());
    if (cell < 0 || cell >= cell_count || country_slot < 0 ||
        cell_country_slot[static_cast<size_t>(cell)] != country_slot) {
        return AdminAssignmentVerdict::CELL_INVALID;
    }
    if (cell_is_seat(country_districts, cell)) {
        return AdminAssignmentVerdict::CENTER_PROTECTED;
    }
    const auto found = overrides.find(cell);
    if (found == overrides.end() ||
        !district_listed(country_districts, found->second)) {
        return AdminAssignmentVerdict::NOOP;
    }
    return AdminAssignmentVerdict::OK;
}

uint64_t compute_district_topology_hash(
        const std::vector<int32_t> &cell_district_id,
        const std::vector<int32_t> &district_ids,
        const std::vector<int32_t> &district_center_cells,
        const std::vector<int32_t> &district_country_slots) noexcept {
    constexpr uint64_t FNV_OFFSET = 14695981039346656037ULL;
    constexpr uint64_t FNV_PRIME = 1099511628211ULL;
    uint64_t hash = FNV_OFFSET;
    const auto mix_vec = [&](const std::vector<int32_t> &v) {
        const uint32_t n = static_cast<uint32_t>(v.size());
        hash = hashing::fnv1a::bytes(hash, reinterpret_cast<const uint8_t *>(&n), sizeof(n));
        if (!v.empty()) {
            hash = hashing::fnv1a::bytes(
                hash, reinterpret_cast<const uint8_t *>(v.data()),
                v.size() * sizeof(int32_t));
        }
        hash ^= 0x5Au;
        hash *= FNV_PRIME;
    };
    mix_vec(district_ids);
    mix_vec(district_center_cells);
    mix_vec(district_country_slots);
    mix_vec(cell_district_id);
    return hash;
}

}  // namespace pk
