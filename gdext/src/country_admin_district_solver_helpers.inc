// Anonymous-namespace helpers for country_admin_district_solver.cpp.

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

inline int32_t admin_district_step_cost(
        const AdminDistrictTopology &topology,
        const std::vector<int32_t> &cell_country_slot,
        int32_t country_slot,
        uint8_t water_capability,
        int32_t u,
        int32_t dir,
        int32_t v) noexcept {
    constexpr int32_t kInf = std::numeric_limits<int32_t>::max();
    const size_t u_idx = static_cast<size_t>(u);
    const size_t v_idx = static_cast<size_t>(v);
    if (topology.is_land[v_idx] != 0u) {
        // Land traversal is strictly restricted to own national territory.
        if (cell_country_slot[v_idx] != country_slot) return kInf;
        int32_t enter_cost = topology.static_land_enter_cost[v_idx];
        if (enter_cost < kTerrainCostScale) enter_cost = kTerrainCostScale;
        if (topology.is_land[u_idx] != 0u) {
            const bool canal = reciprocal_canal(topology, u, dir, v);
            const bool river_corridor =
                ((water_capability & ADMIN_WATER_RIVER_INLAND) != 0u) &&
                topology.has_river[u_idx] && topology.has_river[v_idx];
            if (canal || river_corridor) {
                enter_cost =
                    std::max(kTerrainMinCorridorStepCost, enter_cost / 2);
            }
        }
        return enter_cost;
    }
    const uint8_t water_class = topology.water_class[v_idx];
    if (!water_unlocked(water_class, water_capability)) return kInf;
    return water_step_cost(water_class);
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

        const size_t n_base = u_idx * 6u;

        for (int32_t dir = 0; dir < 6; ++dir) {
            const int32_t v = topology.neighbors[n_base + static_cast<size_t>(dir)];
            if (v < 0 || v >= cell_count) continue;
            const size_t v_idx = static_cast<size_t>(v);
            const int32_t step = admin_district_step_cost(
                topology, cell_country_slot, country_slot, water_capability,
                top.cell, dir, v);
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

int32_t nearest_admin_district_for_cell(
        const AdminDistrictTopology &topology,
        const std::vector<int32_t> &cell_country_slot,
        int32_t country_slot,
        uint8_t water_capability,
        int32_t radius_cost,
        const std::vector<AdminDistrictSpec> &country_districts,
        int32_t target_cell) {
    const int32_t cell_count = static_cast<int32_t>(cell_country_slot.size());
    if (cell_count <= 0 || country_slot < 0 || target_cell < 0 ||
        target_cell >= cell_count) {
        return -1;
    }
    const size_t target_idx = static_cast<size_t>(target_cell);
    if (cell_country_slot[target_idx] != country_slot) return -1;
    if (!topology.valid() || topology.cell_count != cell_count ||
        topology.is_land[target_idx] == 0u) {
        return -1;
    }

    const int32_t bounded_radius = std::max<int32_t>(0, radius_cost);
    constexpr int32_t kInf = std::numeric_limits<int32_t>::max();
    std::vector<int32_t> best_cost(static_cast<size_t>(cell_count), kInf);
    std::vector<int32_t> best_district(static_cast<size_t>(cell_count), -1);
    std::priority_queue<QueueNode, std::vector<QueueNode>,
                        std::greater<QueueNode>>
        queue;

    for (const AdminDistrictSpec &spec : country_districts) {
        const int32_t center = spec.center_cell;
        if (spec.district_id <= 0 || center < 0 || center >= cell_count) continue;
        const size_t center_idx = static_cast<size_t>(center);
        if (cell_country_slot[center_idx] != country_slot) continue;
        if (topology.is_land[center_idx] == 0u) continue;
        if (best_cost[center_idx] > 0 ||
            (best_cost[center_idx] == 0 &&
             (best_district[center_idx] <= 0 ||
              spec.district_id < best_district[center_idx]))) {
            best_cost[center_idx] = 0;
            best_district[center_idx] = spec.district_id;
            queue.push(QueueNode{0, spec.district_id, center});
        }
    }

    while (!queue.empty()) {
        const QueueNode top = queue.top();
        queue.pop();
        const size_t u_idx = static_cast<size_t>(top.cell);
        if (top.cost != best_cost[u_idx] ||
            top.district_id != best_district[u_idx]) {
            continue;
        }
        if (top.cost > bounded_radius) continue;
        if (best_district[target_idx] > 0 &&
            top.cost > best_cost[target_idx]) {
            break;
        }

        const size_t n_base = u_idx * 6u;
        for (int32_t dir = 0; dir < 6; ++dir) {
            const int32_t v =
                topology.neighbors[n_base + static_cast<size_t>(dir)];
            if (v < 0 || v >= cell_count) continue;
            const size_t v_idx = static_cast<size_t>(v);
            const int32_t step = admin_district_step_cost(
                topology, cell_country_slot, country_slot, water_capability,
                top.cell, dir, v);
            if (step == kInf) continue;
            if (top.cost > bounded_radius - step) continue;
            const int32_t next_cost = top.cost + step;
            if (next_cost < best_cost[v_idx] ||
                (next_cost == best_cost[v_idx] &&
                 (best_district[v_idx] <= 0 ||
                  top.district_id < best_district[v_idx]))) {
                best_cost[v_idx] = next_cost;
                best_district[v_idx] = top.district_id;
                queue.push(QueueNode{next_cost, top.district_id, v});
            }
        }
    }

    return best_district[target_idx];
}
