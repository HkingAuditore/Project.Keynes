#pragma once

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/vector2.hpp>

#include <algorithm>
#include <cmath>

namespace pk {

// One immutable view per scatter request. Retain the packed buffers while the
// native loop reads the destination cell's incident edges without Variant calls.
class DetailRoadClearance {
    godot::PackedInt32Array cell_offsets, cell_edges, edge_offsets;
    godot::PackedVector2Array points;
    godot::PackedFloat32Array widths;
    const int32_t *rows = nullptr, *edges = nullptr, *starts = nullptr;
    const godot::Vector2 *line = nullptr;
    const float *half_widths = nullptr;
    int64_t cell_count = 0, edge_count = 0, point_count = 0, entry_count = 0;
    double footprint = 0.0;

public:
    explicit DetailRoadClearance(const godot::Dictionary &knobs) {
        const godot::Dictionary roads = knobs.get("road_geometry", godot::Dictionary());
        if (roads.is_empty()) return;
        cell_offsets = roads.get("road_cell_offsets", godot::PackedInt32Array());
        cell_edges = roads.get("road_cell_edges", godot::PackedInt32Array());
        edge_offsets = roads.get("edge_offsets", godot::PackedInt32Array());
        points = roads.get("edge_points", godot::PackedVector2Array());
        widths = roads.get("edge_half_widths", godot::PackedFloat32Array());
        edge_count = widths.size();
        point_count = points.size();
        entry_count = cell_edges.size();
        if (edge_count <= 0 || cell_offsets.size() < 2 || entry_count != edge_count * 2 ||
                edge_offsets.size() != edge_count + 1) return;
        rows = cell_offsets.ptr();
        edges = cell_edges.ptr();
        starts = edge_offsets.ptr();
        if (starts[0] != 0 || starts[edge_count] != point_count ||
                rows[0] != 0 || rows[cell_offsets.size() - 1] != entry_count) return;
        line = points.ptr();
        half_widths = widths.ptr();
        footprint = std::clamp(double(knobs.get("road_footprint", 0.0)), 0.0, 1.0);
        cell_count = cell_offsets.size() - 1;
    }

    bool overlaps(int32_t cell, double x, double y, double size, double period) const {
        if (cell < 0 || cell >= cell_count) return false;
        const int32_t first = rows[cell], end = rows[cell + 1];
        if (first < 0 || end > entry_count || first >= end || end - first > 6) return false;
        for (int32_t i = first; i < end; ++i) {
            const int32_t edge = edges[i];
            if (edge < 0 || edge >= edge_count) continue;
            const int32_t begin = starts[edge], stop = starts[edge + 1];
            if (begin < 0 || stop > point_count || int64_t(stop) - begin < 2 ||
                    !std::isfinite(half_widths[edge]) || half_widths[edge] <= 0.0f) continue;
            const double radius = half_widths[edge] + size * footprint;
            // 过接缝时整条折线已连续，候选点只需挪到离折线最近的水平副本。
            const double px = period > 0.0001 ? x + std::round((line[begin].x - x) / period) * period : x;
            for (int32_t j = begin; j + 1 < stop; ++j) {
                const auto &a = line[j];
                const auto &b = line[j + 1];
                const double dx = double(b.x) - a.x, dy = double(b.y) - a.y;
                const double len2 = dx * dx + dy * dy;
                if (len2 <= 1e-12) continue;
                const double t = std::clamp(((px - a.x) * dx + (y - a.y) * dy) / len2, 0.0, 1.0);
                const double rx = px - a.x - t * dx;
                const double ry = y - a.y - t * dy;
                if (rx * rx + ry * ry < radius * radius) return true;
            }
        }
        return false;
    }
};

} // namespace pk
