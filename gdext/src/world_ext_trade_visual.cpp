#include "world_ext.h"
#include <algorithm>
#include <cmath>
#include <cstring>
#include <vector>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/variant.hpp>

namespace pk {
using namespace godot;
namespace {
constexpr int PATH_WIDTH = 1024;

struct RoadSpan {
    const Vector2 *first = nullptr;
    int step = 1;
    int segments = 0;

    Vector2 point(int i) const { return first[i * step]; }
};

// Share the six-neighbour index with vegetation. No network scan per snapshot.
struct RoadPaths {
    PackedInt32Array cells, offsets, rows, edges;
    PackedVector2Array points;

    explicit RoadPaths(const Dictionary &geometry)
            : cells(geometry.get("edge_cells", PackedInt32Array())),
              offsets(geometry.get("edge_offsets", PackedInt32Array())),
              rows(geometry.get("road_cell_offsets", PackedInt32Array())),
              edges(geometry.get("road_cell_edges", PackedInt32Array())),
              points(geometry.get("edge_points", PackedVector2Array())) {}

    RoadSpan find(int from, int to) const {
        if (from + 1 >= rows.size() || cells.size() != edges.size() ||
                cells.size() != (offsets.size() - 1) * 2) return {};
        const int first = rows[from], limit = rows[from + 1];
        if (first < 0 || limit > edges.size() || limit <= first || limit - first > 6) return {};
        for (int i = first; i < limit; ++i) {
            const int64_t index = edges[i];
            if (index < 0 || index + 1 >= offsets.size()) return {};
            const int a = cells[index * 2], b = cells[index * 2 + 1];
            if (!((from == a && to == b) || (from == b && to == a))) continue;
            const int start = offsets[index], end = offsets[index + 1];
            if (start < 0 || end > points.size() || end <= start || end - start < 2) return {};
            return {points.ptr() + (a == from ? start : end - 1), a == from ? 1 : -1, end - start - 1};
        }
        return {};
    }
};
} // namespace

// Pure numeric upload baker. No runtime, Object, map or worker access.
Dictionary DCWorldExt::bake_trade_visual_paths(const Dictionary &snapshot,
        int map_width, double hex_size) const {
    Dictionary out;
    out["ok"] = false;
    if (map_width <= 0 || !std::isfinite(hex_size) || hex_size <= 0) return out;
    const PackedInt32Array offsets = snapshot.get("route_offsets", PackedInt32Array());
    const PackedInt32Array cells = snapshot.get("route_cells", PackedInt32Array());
    const PackedByteArray modes = snapshot.get("edge_modes", PackedByteArray());
    if (offsets.is_empty() || offsets.size() > 33 || modes.size() != cells.size() ||
        offsets[0] != 0 || offsets[offsets.size() - 1] != cells.size()) return out;
    const RoadPaths roads(snapshot.get("road_geometry", Dictionary()));
    std::vector<float> pixels(PATH_WIDTH * 32 * 4, 0.0f);
    PackedInt32Array counts;
    PackedFloat32Array lengths;
    const float stride = static_cast<float>(std::sqrt(3.0) * hex_size);
    const float wrap = stride * map_width;
    if (!std::isfinite(wrap) || wrap <= 0.0f) return out;
    std::vector<RoadSpan> spans;
    for (int64_t r = 0; r + 1 < offsets.size(); ++r) {
        const int32_t begin = offsets[r], end = offsets[r + 1];
        if (begin < 0 || end < begin || end > cells.size() || end - begin > PATH_WIDTH) return out;
        spans.clear();
        int64_t requested_pairs = 0;
        for (int32_t i = begin; i < end; ++i) {
            if (cells[i] < 0 || cells[i] >= 4'000'000 || modes[i] > 1) return out;
            if (i + 1 == end) break;
            const RoadSpan span = modes[i] == 0 ? roads.find(cells[i], cells[i + 1]) : RoadSpan{};
            spans.push_back(span);
            requested_pairs += span.segments / 2;
        }

        // Reserve a point for each original cell and every transport change.
        // Insert pairs so each consecutive sample still checks BOTH cells' fog.
        const int64_t pair_cap = std::min<int64_t>((PATH_WIDTH - (end - begin)) / 2, requested_pairs);
        int64_t demand = 0, assigned = 0;
        int count = 0;
        float distance = 0.0f;
        Vector2 previous;
        auto emit = [&](Vector2 point, int cell, int mode) {
            if (count > 0) {
                point.x += std::round((previous.x - point.x) / wrap) * wrap;
                distance += std::hypot(point.x - previous.x, point.y - previous.y);
            }
            float *pixel = pixels.data() + (r * PATH_WIDTH + count++) * 4;
            pixel[0] = point.x;
            pixel[1] = point.y;
            pixel[2] = distance;
            pixel[3] = static_cast<float>(cell * 4 + mode);
            previous = point;
        };
        for (int32_t i = begin; i < end; ++i) {
            const int cell = cells[i];
            const int32_t row = cell / map_width, col = cell % map_width;
            Vector2 node(stride * (col + 0.5f * (row & 1)), float(hex_size * 1.5 * row));
            const RoadSpan outgoing = i + 1 < end ? spans[i - begin] : RoadSpan{};
            const RoadSpan incoming = i > begin ? spans[i - begin - 1] : RoadSpan{};
            if (outgoing.first) node = outgoing.point(0);
            else if (incoming.first) node = incoming.point(incoming.segments);
            emit(node, cell, modes[i]);
            if (!outgoing.first || !requested_pairs) continue;
            demand += outgoing.segments / 2;
            const int64_t cumulative = demand * pair_cap / requested_pairs;
            const int steps = 2 * int(cumulative - assigned) + 1;
            assigned = cumulative;
            for (int j = 1; j < steps; ++j) {
                // Bisect the first segment on even-length chains. Oversized
                // paths instead subsample their interior, retaining both ends.
                Vector2 p;
                if (steps > outgoing.segments) {
                    p = j == 1 ? outgoing.point(0).lerp(outgoing.point(1), 0.5f) : outgoing.point(j - 1);
                } else {
                    p = outgoing.point(int((int64_t(j) * outgoing.segments + steps / 2) / steps));
                }
                emit(p, cells[i + (j & 1)], 0);
            }
        }
        if (!std::isfinite(distance)) return out;
        counts.push_back(count);
        lengths.push_back(distance);
    }
    PackedByteArray bytes;
    bytes.resize(static_cast<int64_t>(pixels.size() * sizeof(float)));
    std::memcpy(bytes.ptrw(), pixels.data(), static_cast<size_t>(bytes.size()));
    out["ok"] = true; out["path_bytes"] = bytes;
    out["point_counts"] = counts; out["path_lengths"] = lengths;
    return out;
}
} // namespace pk
