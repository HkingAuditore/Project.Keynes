int32_t MilitaryCore::path_cell_at(int32_t army_slot, int32_t cursor) const {
    if (army_slot < 0 || (size_t)army_slot >= _armies.active.size()) return -1;
    const size_t s = (size_t)army_slot;
    if (cursor < 0 || cursor >= _armies.path_len[s]) return -1;
    const int64_t at = (int64_t)_armies.path_offset[s] + cursor;
    if (at < 0 || (size_t)at >= _path_cells.size()) return -1;
    return _path_cells[(size_t)at];
}

int32_t MilitaryCore::transfer_days(const MilitaryTransfer &move, int32_t owner) const {
    return preview_route_days(*this, move.cell, move.path, owner,
        _catalog.units[move.unit].speed_q16, move.credit, _last_digest);
}

int32_t MilitaryCore::route_days(int32_t army, const std::vector<int32_t> &path) const {
    return preview_route_days(*this, _armies.cell[army], path, _armies.owner_slot[army],
        daily_move_budget(_armies, army, _last_digest), _armies.move_points_q16[army], _last_digest);
}

bool MilitaryCore::preview_path(uint64_t army, int32_t target_cell, std::vector<int32_t> &out_cells,
                                int32_t &out_days) const {
    out_cells.clear();
    out_days = 0;
    int32_t slot = -1;
    if (!resolve_army(army, slot)) return false;
    const MilitaryArmyStore &a = _armies;
    const int32_t src = a.cell[(size_t)slot];
    const int32_t owner = a.owner_slot[(size_t)slot];
    if (target_cell < 0 || target_cell >= _terrain.cell_count) return false;
    if (src == target_cell) return true;
    // A pre-planned route to this target is authoritative (design 7.1: a
    // planned route is not recomputed when the season changes), so a preview
    // always matches what the army will actually walk.
    // Naval transport capacity (海运运力) scales the sea leg of the day count the
    // same way it scales the A* step cost.
    const int32_t off = a.path_offset[(size_t)slot];
    const int32_t len = a.path_len[(size_t)slot];
    const int32_t cursor = a.path_cursor[(size_t)slot];
    if (cursor < len && off >= 0 && (size_t)(off + len - 1) < _path_cells.size() &&
        _path_cells[(size_t)(off + len - 1)] == target_cell) {
        for (int32_t k = cursor; k < len; ++k) out_cells.push_back(_path_cells[(size_t)(off + k)]);
        out_days = route_days(slot, out_cells);
        return out_days >= 0;
    }
    // Terrain-weighted A* over the walkable graph using the full last committed
    // world view (including borders, controllers, unlocks, and stats).
    const MilitaryWorldDigest &view = _last_digest;
    const int32_t n = _terrain.cell_count;
    PathScratch &s = scratch();
    s.ensure((size_t)n);
    if (!passable_for(src, owner, view)) return false;
    if (!passable_for(target_cell, owner, view)) return false;
    auto heuristic = [this, target_cell](int32_t cell) -> int32_t {
        const int32_t dist = cell_distance(cell, target_cell);
        return dist > kMaxPathNodes ? 0x07FFFFF0 : dist * kOne;
    };
    s.dist[(size_t)src] = 0;
    s.parent[(size_t)src] = -1;
    s.stamp[(size_t)src] = s.gen;
    s.closed[(size_t)src] = 0;
    heap_push(s.heap, HeapEntry{heuristic(src), src});
    bool found = false;
    int32_t expansions = 0;
    while (!s.heap.empty() && expansions < kMaxPathNodes) {
        const HeapEntry e = heap_pop(s.heap);
        if (s.closed[(size_t)e.node]) continue;
        s.closed[(size_t)e.node] = 1;
        ++expansions;
        if (e.node == target_cell) {
            found = true;
            break;
        }
        const int32_t base = e.node * 6;
        for (int32_t d = 0; d < 6; ++d) {
            const int32_t nb = _terrain.neighbors[(size_t)(base + d)];
            if (nb < 0) continue;
            const int32_t cost = step_cost_q16(e.node, nb, owner, view);
            if (cost < 0) continue;
            if (s.stamp[(size_t)nb] == s.gen && s.closed[(size_t)nb]) continue;
            const int32_t cand = s.dist[(size_t)e.node] + cost;
            if (s.stamp[(size_t)nb] == s.gen && s.dist[(size_t)nb] <= cand) continue;
            if (s.stamp[(size_t)nb] != s.gen) s.closed[(size_t)nb] = 0;
            s.stamp[(size_t)nb] = s.gen;
            s.dist[(size_t)nb] = cand;
            s.parent[(size_t)nb] = e.node;
            heap_push(s.heap, HeapEntry{cand + heuristic(nb), nb});
        }
    }
    if (!found) return false;
    int32_t cursor2 = target_cell;
    while (cursor2 >= 0 && cursor2 != src) {
        out_cells.push_back(cursor2);
        cursor2 = s.parent[(size_t)cursor2];
    }
    std::reverse(out_cells.begin(), out_cells.end());
    out_days = route_days(slot, out_cells);
    return out_days >= 0;
}
