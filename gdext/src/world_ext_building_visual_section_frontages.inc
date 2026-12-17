// Shared road centerlines enter the settlement layout cache through this adapter.

// Convert one end of a directed edge to a local, outward-running frontage.
// At the cylinder seam the whole polyline must move by the same wrap period.
static bool append_frontage(const BuildingVisualCacheState &s, CellRoads &roads,
        int32_t cell, int32_t neighbor, double half_width,
        const Vector2 *points, int first, int last, int step) {
    const double hx = s.pos_x[static_cast<size_t>(cell)];
    const double hy = s.pos_y[static_cast<size_t>(cell)];
    const double shift = s.flow_wrap_x > 1.0e-6
            ? std::round((hx - points[first].x) / s.flow_wrap_x) * s.flow_wrap_x : 0.0;
    const double radius = s.hex_size * 0.86602540378;
    const double cx = points[first].x + shift;
    const double cy = points[first].y;
    if (!inside_hex(cx - hx, cy - hy, radius) || roads.size() >= 6) return false;
    for (const FrontageRoad &road : roads) {
        const auto &core = road.points.front();
        if (road.neighbor == neighbor || std::hypot(cx - core.x, cy - core.y) > s.hex_size * 0.001) {
            return false;
        }
    }
    FrontageRoad road{neighbor, half_width, {}};
    road.points.push_back({cx, cy, 0.0});
    for (int i = first + step; i != last + step; i += step) {
        const auto &a = road.points.back();
        const double dx = points[i].x + shift - a.x;
        const double dy = points[i].y - a.y;
        const double length = std::hypot(dx, dy);
        if (length < 1.0e-6) continue;
        const double limit = ray_hex_exit(a.x - hx, a.y - hy, dx / length, dy / length, radius);
        const double reach = std::min(length, limit);
        if (reach < 1.0e-6) break;
        road.points.push_back({a.x + dx * reach / length, a.y + dy * reach / length, a.distance + reach});
        if (reach < length) break;
    }
    if (road.points.size() < 2) return false;
    roads.push_back(std::move(road));
    return true;
}

Dictionary NativeBuildingVisualCache::update_road_geometry(const Dictionary &geometry) {
    BuildingVisualCacheState &s = *_state;
    Dictionary out;
    out["ok"] = false;
    const PackedInt32Array cells = geometry.get("edge_cells", PackedInt32Array());
    const PackedInt32Array offsets = geometry.get("edge_offsets", PackedInt32Array());
    const PackedVector2Array points = geometry.get("edge_points", PackedVector2Array());
    const PackedFloat32Array widths = geometry.get("edge_half_widths", PackedFloat32Array());
    const int64_t count = widths.size();
    if (s.cell_count <= 0 || (!geometry.is_empty() && (cells.size() != count * 2 ||
            offsets.size() != count + 1 || offsets[0] != 0 || offsets[count] != points.size()))) {
        out["reason"] = "invalid_road_geometry";
        return out;
    }
    std::unordered_map<int32_t, CellRoads> next;
    for (int64_t i = 0; i < count; ++i) {
        const int32_t u = cells[2 * i], v = cells[2 * i + 1];
        const int32_t begin = offsets[i], end = offsets[i + 1];
        const double width = widths[i];
        if (u < 0 || u >= s.cell_count || v < 0 || v >= s.cell_count || u == v ||
                begin < 0 || end > points.size() || int64_t(end) - begin < 2 ||
                !std::isfinite(width) || width <= 0.0 || width >= s.hex_size) {
            out["reason"] = "invalid_road_edge";
            return out;
        }
        for (int j = begin; j < end; ++j) {
            if (!points[j].is_finite()) {
                out["reason"] = "invalid_road_point";
                return out;
            }
        }
        if (!append_frontage(s, next[u], u, v, width, points.ptr(), begin, end - 1, 1) ||
                !append_frontage(s, next[v], v, u, width, points.ptr(), end - 1, begin, -1)) {
            out["reason"] = "invalid_road_frontage";
            return out;
        }
    }
    for (auto &entry : next) {
        std::sort(entry.second.begin(), entry.second.end(), [](const FrontageRoad &a, const FrontageRoad &b) {
            return a.neighbor < b.neighbor;
        });
    }
    int affected = 0;
    {
        std::lock_guard<std::mutex> lock(s.mutex);
        // Only already observed settlements can be queued. Transit cells
        // retain their geometry for a later observation, never a building row.
        auto replan = [&](int32_t cell) {
            auto it = s.cells.find(cell);
            if (it == s.cells.end()) return;
            s.bump(cell, it->second);
            ++affected;
        };
        for (const auto &entry : next) {
            auto previous = s.roads.find(entry.first);
            if (previous == s.roads.end() || previous->second != entry.second) replan(entry.first);
        }
        for (const auto &entry : s.roads) {
            if (next.find(entry.first) == next.end()) replan(entry.first);
        }
        s.roads.swap(next);
    }
    if (affected > 0) s.work_cv.notify_one();
    out["ok"] = true;
    out["affected"] = affected;
    return out;
}
