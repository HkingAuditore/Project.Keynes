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

inline bool cell_is_seat(const std::vector<AdminDistrictSpec> &districts,
                         int32_t cell) noexcept {
    for (const AdminDistrictSpec &spec : districts) {
        if (spec.district_id > 0 && spec.center_cell == cell) return true;
    }
    return false;
}

}  // namespace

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
    std::vector<uint8_t> in_range;
    solve_country_admin_districts(topology, cell_country_slot, country_slot,
                                  water_capability, radius_cost, country_districts,
                                  io_cell_district_id, nullptr, &in_range);
    if (cell_count <= 0 || country_slot < 0) {
        if (out_result != nullptr) {
            out_result->baseline_district = io_cell_district_id;
            out_result->in_range = std::move(in_range);
            out_result->pruned_overrides = 0;
        }
        return;
    }
    std::vector<int32_t> baseline = io_cell_district_id;
    int32_t pruned = 0;

    // Structural pruning: ownership, seat and governance range.
    for (auto it = io_overrides.begin(); it != io_overrides.end();) {
        const int32_t cell = it->first;
        const int32_t did = it->second;
        const bool did_ours = district_listed(country_districts, did);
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
            erase = cell_is_seat(country_districts, cell) ||
                    in_range[static_cast<size_t>(cell)] == 0u;
        }
        if (erase) {
            it = io_overrides.erase(it);
            ++pruned;
        } else {
            ++it;
        }
    }

    const auto is_ours = [&](const std::pair<const int32_t, int32_t> &entry) {
        return entry.first >= 0 && entry.first < cell_count &&
               cell_country_slot[static_cast<size_t>(entry.first)] == country_slot &&
               district_listed(country_districts, entry.second);
    };
    const auto build_effective = [&](std::vector<int32_t> &effective) {
        effective = baseline;
        for (const auto &entry : io_overrides) {
            if (is_ours(entry)) effective[static_cast<size_t>(entry.first)] = entry.second;
        }
        for (const AdminDistrictSpec &spec : country_districts) {
            const int32_t center = spec.center_cell;
            if (spec.district_id <= 0 || center < 0 || center >= cell_count) continue;
            if (cell_country_slot[static_cast<size_t>(center)] != country_slot) continue;
            effective[static_cast<size_t>(center)] = spec.district_id;
        }
    };

    std::vector<int32_t> effective;
    bool any_ours = false;
    for (const auto &entry : io_overrides) {
        if (is_ours(entry)) { any_ours = true; break; }
    }
    if (any_ours && topology.valid() && topology.cell_count == cell_count) {
        // Anchoring: every locked cell must stay connected to its district seat
        // through cells whose effective assignment is that district. Releasing
        // a middle cell therefore releases the locks that only hung on it.
        bool changed = true;
        std::vector<uint8_t> reached;
        std::vector<int32_t> frontier;
        while (changed) {
            changed = false;
            build_effective(effective);
            reached.assign(static_cast<size_t>(cell_count), 0u);
            frontier.clear();
            for (const AdminDistrictSpec &spec : country_districts) {
                const int32_t center = spec.center_cell;
                if (spec.district_id <= 0 || center < 0 || center >= cell_count) continue;
                if (cell_country_slot[static_cast<size_t>(center)] != country_slot) continue;
                if (reached[static_cast<size_t>(center)] == 0u) {
                    reached[static_cast<size_t>(center)] = 1u;
                    frontier.push_back(center);
                }
            }
            for (size_t head = 0; head < frontier.size(); ++head) {
                const int32_t u = frontier[head];
                const int32_t did = effective[static_cast<size_t>(u)];
                const size_t base = static_cast<size_t>(u) * 6u;
                for (int32_t dir = 0; dir < 6; ++dir) {
                    const int32_t v = topology.neighbors[base + static_cast<size_t>(dir)];
                    if (v < 0 || v >= cell_count) continue;
                    if (reached[static_cast<size_t>(v)] != 0u) continue;
                    if (effective[static_cast<size_t>(v)] != did) continue;
                    reached[static_cast<size_t>(v)] = 1u;
                    frontier.push_back(v);
                }
            }
            for (auto it = io_overrides.begin(); it != io_overrides.end();) {
                if (is_ours(*it) && reached[static_cast<size_t>(it->first)] == 0u) {
                    it = io_overrides.erase(it);
                    ++pruned;
                    changed = true;
                } else {
                    ++it;
                }
            }
        }
    }

    build_effective(effective);
    for (int32_t cell = 0; cell < cell_count; ++cell) {
        if (cell_country_slot[static_cast<size_t>(cell)] == country_slot) {
            io_cell_district_id[static_cast<size_t>(cell)] =
                effective[static_cast<size_t>(cell)];
        }
    }
    if (out_result != nullptr) {
        out_result->baseline_district = std::move(baseline);
        out_result->in_range = std::move(in_range);
        out_result->pruned_overrides = pruned;
    }
}

AdminAssignmentVerdict admin_district_check_assignment(
        const AdminDistrictTopology &topology,
        const std::vector<int32_t> &cell_country_slot,
        int32_t country_slot,
        const std::vector<AdminDistrictSpec> &country_districts,
        const std::vector<uint8_t> &in_range,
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
    if (static_cast<size_t>(cell) >= in_range.size() ||
        in_range[static_cast<size_t>(cell)] == 0u) {
        return AdminAssignmentVerdict::OUT_OF_RANGE;
    }
    if (static_cast<size_t>(cell) < effective_district.size() &&
        effective_district[static_cast<size_t>(cell)] == district_id) {
        return AdminAssignmentVerdict::NOOP;
    }
    if (!topology.valid() || topology.cell_count != cell_count ||
        effective_district.size() != static_cast<size_t>(cell_count)) {
        return AdminAssignmentVerdict::NOT_ADJACENT;
    }
    const size_t base = static_cast<size_t>(cell) * 6u;
    for (int32_t dir = 0; dir < 6; ++dir) {
        const int32_t v = topology.neighbors[base + static_cast<size_t>(dir)];
        if (v < 0 || v >= cell_count) continue;
        if (effective_district[static_cast<size_t>(v)] == district_id) {
            return AdminAssignmentVerdict::OK;
        }
    }
    return AdminAssignmentVerdict::NOT_ADJACENT;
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
