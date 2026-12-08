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
        out_radius_cost = 45;
    } else if (era_index == 1) {
        out_limit = 2;
        out_radius_cost = 65;
    } else if (era_index == 2) {
        out_limit = 3;
        out_radius_cost = 95;
    } else if (era_index == 3) {
        out_limit = 5;
        out_radius_cost = 135;
    } else if (era_index == 4) {
        out_limit = 6;
        out_radius_cost = 180;
    } else if (era_index == 5) {
        out_limit = 8;
        out_radius_cost = 225;
    } else if (era_index == 6) {
        out_limit = 10;
        out_radius_cost = 280;
    } else {
        out_limit = 12;
        out_radius_cost = 350;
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
        std::vector<int32_t> *out_cell_cost) {
    const int32_t cell_count = static_cast<int32_t>(cell_country_slot.size());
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
    }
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
