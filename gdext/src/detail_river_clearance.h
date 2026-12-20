#pragma once

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/vector2.hpp>

#include <algorithm>
#include <cmath>

namespace pk {

// Immutable world-space visual-river clearance view for vegetation scatter.
// Matches DetailRoadClearance: built once per scatter request and queried by
// destination offset grid cell in O(segments_in_cell), avoiding the fixed-pixel
// quantization of the coarse erosion flow_buffer on large prefabricated maps.
class DetailRiverClearance {
    godot::PackedInt32Array cell_offsets, cell_segs;
    godot::PackedVector2Array seg_a, seg_b;
    godot::PackedFloat32Array seg_r;
    const int32_t *rows = nullptr;
    const int32_t *segs = nullptr;
    const godot::Vector2 *a_ptr = nullptr;
    const godot::Vector2 *b_ptr = nullptr;
    const float *r_ptr = nullptr;
    int64_t cell_count = 0;
    int64_t seg_count = 0;
    int64_t entry_count = 0;
    double band_world = 0.0;
    bool valid = false;

public:
    explicit DetailRiverClearance(const godot::Dictionary &knobs) {
        const godot::Dictionary data = knobs.get("river_clearance", godot::Dictionary());
        if (data.is_empty()) return;
        cell_offsets = data.get("cell_offsets", godot::PackedInt32Array());
        cell_segs = data.get("cell_segs", godot::PackedInt32Array());
        seg_a = data.get("seg_a", godot::PackedVector2Array());
        seg_b = data.get("seg_b", godot::PackedVector2Array());
        seg_r = data.get("seg_r", godot::PackedFloat32Array());
        band_world = double(data.get("band_world", 0.0));
        seg_count = seg_r.size();
        entry_count = cell_segs.size();
        if (seg_count <= 0 || cell_offsets.size() < 2 || band_world <= 1e-6 ||
                seg_a.size() != seg_count || seg_b.size() != seg_count) {
            return;
        }
        rows = cell_offsets.ptr();
        segs = cell_segs.ptr();
        if (rows[0] != 0 || rows[cell_offsets.size() - 1] != entry_count) {
            return;
        }
        a_ptr = seg_a.ptr();
        b_ptr = seg_b.ptr();
        r_ptr = seg_r.ptr();
        cell_count = cell_offsets.size() - 1;
        valid = true;
    }

    bool is_valid() const { return valid; }

    // Returns [0, 1]: 1 = inside/on the visual river edge, 0 = >= band_world away.
    double sample_flow(int64_t grid_index, double x, double y, double period) const {
        if (!valid || grid_index < 0 || grid_index >= cell_count) return 0.0;
        const int32_t first = rows[grid_index];
        const int32_t end = rows[grid_index + 1];
        if (first < 0 || end > entry_count || first >= end) return 0.0;
        double min_edge_dist = band_world;
        for (int32_t i = first; i < end; ++i) {
            const int32_t s = segs[i];
            if (s < 0 || s >= seg_count) continue;
            const auto &a = a_ptr[s];
            const auto &b = b_ptr[s];
            const double radius = double(r_ptr[s]);
            if (!std::isfinite(radius) || radius < 0.0) continue;
            const double px = period > 0.0001
                ? x + std::round((double(a.x) - x) / period) * period
                : x;
            const double dx = double(b.x) - double(a.x);
            const double dy = double(b.y) - double(a.y);
            const double len2 = dx * dx + dy * dy;
            double rx = px - double(a.x);
            double ry = y - double(a.y);
            if (len2 > 1e-12) {
                const double t = std::clamp((rx * dx + ry * dy) / len2, 0.0, 1.0);
                rx -= t * dx;
                ry -= t * dy;
            }
            const double edge_dist = std::sqrt(rx * rx + ry * ry) - radius;
            if (edge_dist <= 0.0) return 1.0;
            if (edge_dist < min_edge_dist) min_edge_dist = edge_dist;
        }
        return std::clamp(1.0 - min_edge_dist / band_world, 0.0, 1.0);
    }
};

} // namespace pk
