#include "road_network_cache.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <limits>
#include <queue>
#include <unordered_map>
#include <utility>
#include <vector>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/vector2.hpp>

namespace pk {
using namespace godot;

namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kTau = 6.28318530717958647692;
constexpr double kSqrt3 = 1.73205080756887729352;
// Pointy-top hex edge directions matching HexUtils.CUBE_DIRECTIONS (E, NE, NW, W, SW, SE).
constexpr double kHexDirX[6] = {1.0, 0.5, -0.5, -1.0, -0.5, 0.5};
constexpr double kHexDirY[6] = {0.0, -0.8660254037844386, -0.8660254037844386, 0.0, 0.8660254037844386, 0.8660254037844386};

inline double clampd(double v, double lo, double hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

inline uint64_t make_edge_key(int32_t a, int32_t b) {
    const uint32_t lo = static_cast<uint32_t>(std::min(a, b));
    const uint32_t hi = static_cast<uint32_t>(std::max(a, b));
    return (static_cast<uint64_t>(lo) << 32U) | static_cast<uint64_t>(hi);
}

inline bool biome_id_is_water(uint8_t b) {
    // Matches terrain_static_biome_is_water() in terrain_surface_detail.gdshaderinc:
    // B_OCEAN=0, B_COAST=1, B_LAKE=18, B_REEF=19, B_SEA_ICE=20, B_KELP=21.
    return b == 0 || b == 1 || b == 18 || b == 19 || b == 20 || b == 21;
}

struct Vec2d {
    double x = 0.0;
    double y = 0.0;
};

struct TerrainField {
    std::vector<float> flow;
    std::vector<float> water_depth;
    std::vector<float> height;
    int flow_w = 0, flow_h = 0;
    int height_w = 0, height_h = 0;
    double ox = 0.0, oy = 0.0, sx = 1.0, sy = 1.0, wrap_x = 0.0;
    double river_threshold = 0.42;
    double sea_level = 0.42;
    bool has_explicit_sea_level = false;

    bool has_flow() const { return !flow.empty() && flow_w > 1 && flow_h > 1 && sx > 1.0e-6 && sy > 1.0e-6; }
    bool has_water() const { return !water_depth.empty() && flow_w > 1 && flow_h > 1 && sx > 1.0e-6 && sy > 1.0e-6; }
    bool has_height() const { return !height.empty() && height_w > 1 && height_h > 1 && sx > 1.0e-6 && sy > 1.0e-6; }

    double wrap_world_x(double wx) const {
        if (wrap_x > 1.0e-6) {
            double x = std::fmod(wx, wrap_x);
            if (x < 0.0) x += wrap_x;
            return x;
        }
        return wx;
    }

    double sample_bilinear(const std::vector<float> &buf, int w, int h, double wx, double wy) const {
        if (buf.empty() || w <= 1 || h <= 1 || sx <= 1.0e-6 || sy <= 1.0e-6) return 0.0;
        const double u = clampd((wrap_world_x(wx) - ox) / sx, 0.0, 1.0);
        const double v = clampd((wy - oy) / sy, 0.0, 1.0);
        const double fx = u * double(w - 1);
        const double fy = v * double(h - 1);
        const int x0 = std::max(0, std::min(w - 1, int(std::floor(fx))));
        const int y0 = std::max(0, std::min(h - 1, int(std::floor(fy))));
        const int x1 = std::min(w - 1, x0 + 1);
        const int y1 = std::min(h - 1, y0 + 1);
        const double tx = fx - double(x0);
        const double ty = fy - double(y0);
        const double v00 = double(buf[size_t(y0 * w + x0)]);
        const double v10 = double(buf[size_t(y0 * w + x1)]);
        const double v01 = double(buf[size_t(y1 * w + x0)]);
        const double v11 = double(buf[size_t(y1 * w + x1)]);
        const double a = v00 + (v10 - v00) * tx;
        const double b = v01 + (v11 - v01) * tx;
        return a + (b - a) * ty;
    }

    double sample_flow(double wx, double wy) const {
        return has_flow() ? sample_bilinear(flow, flow_w, flow_h, wx, wy) : 0.0;
    }

    double sample_water(double wx, double wy) const {
        return has_water() ? sample_bilinear(water_depth, flow_w, flow_h, wx, wy) : 0.0;
    }

    double sample_height(double wx, double wy) const {
        return has_height() ? sample_bilinear(height, height_w, height_h, wx, wy) : sea_level + 0.15;
    }

    // Normalized land height in [0, 1] anchored at sea_level so plains (~0.0..0.25),
    // hills (~0.25..0.55), and mountains (~0.55..1.0) stay consistent across maps.
    double sample_land_height(double wx, double wy) const {
        if (!has_height()) return 0.15;
        const double h = sample_bilinear(height, height_w, height_h, wx, wy);
        if (!has_explicit_sea_level) {
            return clampd(h, 0.0, 1.0);
        }
        const double denom = std::max(1.0 - sea_level, 0.05);
        return clampd((h - sea_level) / denom, 0.0, 1.0);
    }

    double sample_slope(double wx, double wy, double step) const {
        if (!has_height() || step <= 1.0e-5) return 0.0;
        const double gx = (sample_land_height(wx + step, wy) - sample_land_height(wx - step, wy)) / (2.0 * step);
        const double gy = (sample_land_height(wx, wy + step) - sample_land_height(wx, wy - step)) / (2.0 * step);
        return std::hypot(gx, gy) * step * 6.0;
    }

    bool is_lake_or_sea(double wx, double wy) const {
        if (has_water()) {
            return sample_water(wx, wy) >= 0.08;
        }
        if (has_explicit_sea_level && has_height()) {
            return sample_height(wx, wy) <= sea_level + 1.0e-4;
        }
        return false;
    }

    bool is_river(double wx, double wy) const {
        return has_flow() && sample_flow(wx, wy) >= river_threshold;
    }

    bool is_wet(double wx, double wy) const {
        return is_lake_or_sea(wx, wy) || is_river(wx, wy);
    }
};

struct PrecomputedEdge {
    int32_t u = -1;
    int32_t v = -1;
    uint8_t dir_from_u = 0;
    bool evaluated = false;
    double v_x_offset = 0.0; // Unwrapped X offset applied to v so u->v is locally continuous
    double ford_x = 0.0;
    double ford_y = 0.0;
    double bank_ax = 0.0, bank_ay = 0.0;
    double bank_bx = 0.0, bank_by = 0.0;
    double wet_len = 0.0;
    double slope = 0.0;
    double max_land_height = 0.15;
    double base_cost = 1.0;
    bool has_river = false;
    bool has_banks = false;
    bool blocked = false;
};

struct CrossingEval {
    double wet_len = 0.0;
    double slope_avg = 0.0;
    double max_land_height = 0.15;
    double bank_ax = 0.0, bank_ay = 0.0;
    double bank_bx = 0.0, bank_by = 0.0;
    bool hits_lake = false;
    bool has_banks = false;
};

#include "road_network_cache_terrain.inc"

struct Dsu {
    std::vector<int32_t> parent;
    explicit Dsu(int32_t n) : parent(static_cast<size_t>(n)) {
        for (int32_t i = 0; i < n; ++i) parent[static_cast<size_t>(i)] = i;
    }
    int32_t find(int32_t x) {
        while (parent[static_cast<size_t>(x)] != x) {
            parent[static_cast<size_t>(x)] = parent[static_cast<size_t>(parent[static_cast<size_t>(x)])];
            x = parent[static_cast<size_t>(x)];
        }
        return x;
    }
    bool unite(int32_t a, int32_t b) {
        const int32_t ra = find(a);
        const int32_t rb = find(b);
        if (ra == rb) return false;
        parent[static_cast<size_t>(ra)] = rb;
        return true;
    }
};

struct MeshChunkBuilder {
    PackedVector2Array vertices;
    PackedVector2Array uvs;
    PackedVector2Array uv2s;
    PackedColorArray colors;
    PackedInt32Array indices, chains;
};

struct EmittedEdgeSig {
    int32_t edge_idx = -1;
    uint8_t tier = 0;
    uint8_t era = 0;
    bool operator==(const EmittedEdgeSig &o) const {
        return edge_idx == o.edge_idx && tier == o.tier && era == o.era;
    }
};

} // namespace

struct RoadNetworkCacheState {
    bool configured = false;
    bool topology_dirty = false;
    bool mesh_dirty = false;
    bool chunked_output = false;
    bool has_emitted_once = false;

    int32_t cell_count = 0;
    double hex_size = 22.0;
    double inradius = 22.0 * 0.8660254037844386;
    double chunk_world_size = 22.0 * 18.0;
    int ford_exclusion_radius = 2;
    double river_penalty = 9.0;
    double road_discount = 0.42;

    TerrainField terrain;
    std::vector<float> pos_x;
    std::vector<float> pos_y;
    std::vector<double> core_x;
    std::vector<double> core_y;
    std::vector<uint8_t> core_evaluated;
    std::vector<uint8_t> water;
    std::vector<uint8_t> settlement_tier;
    std::vector<uint8_t> settlement_era;
    std::vector<int32_t> market_anchor;

    std::vector<PrecomputedEdge> edges;
    std::unordered_map<uint64_t, int32_t> edge_lookup;
    std::vector<std::vector<int32_t>> cell_adj; // cell -> edge indices
    std::vector<double> smoothed_trade_flow;
    std::vector<int32_t> active_trade_edges;
    std::vector<uint8_t> active_trade_mark;
    std::vector<uint8_t> prev_tier;

    // Reusable flat Dijkstra buffers (zero per-query hash map allocations)
    std::vector<double> dijk_dist;
    std::vector<uint32_t> dijk_stamp;
    std::vector<int32_t> dijk_prev_edge;
    std::vector<int32_t> dijk_prev_node;
    uint32_t dijk_epoch = 0;

    std::vector<uint32_t> edge_mark;
    uint32_t edge_mark_epoch = 0;

    std::vector<EmittedEdgeSig> last_emitted_sig;

    // Permanent per-edge terrain curve cache (invalidated only on configure())
    std::unordered_map<int32_t, std::vector<Vec2d>> curve_cache;

    // Diagnostics
    int32_t last_edge_count = 0;
    int32_t last_bridge_count = 0;
    int32_t last_vertex_count = 0;
    int32_t last_chunk_count = 0;
    int64_t last_rebuild_usec = 0;
    int64_t evaluated_edge_count = 0;
    int64_t cache_hits = 0;
    int64_t cache_misses = 0;

    void ensure_cell_core(int32_t i) {
        if (i < 0 || i >= cell_count) return;
        const size_t idx = static_cast<size_t>(i);
        if (core_evaluated[idx]) return;
        core_evaluated[idx] = 1;

        const double hx = double(pos_x[idx]);
        const double hy = double(pos_y[idx]);
        core_x[idx] = hx;
        core_y[idx] = hy;
        if (water[idx] != 0) return;
        if (!terrain.has_height() && !terrain.has_flow() && !terrain.has_water()) return;

        const double slope_step = std::max(1.5, hex_size * 0.20);
        double best_score = 1.0e18;
        double best_x = hx;
        double best_y = hy;
        auto try_pt = [&](double tx, double ty) {
            if (terrain.is_wet(tx, ty)) return;
            const double lh = terrain.sample_land_height(tx, ty);
            const double ls = terrain.sample_slope(tx, ty, slope_step);
            const double lf = terrain.sample_flow(tx, ty);
            const double sc = lh * 1.6 + ls * 2.2 + (lf > terrain.river_threshold * 0.72 ? 0.8 : 0.0) +
                    std::hypot(tx - hx, ty - hy) / std::max(1.0, inradius) * 0.16;
            if (sc < best_score) {
                best_score = sc;
                best_x = tx;
                best_y = ty;
            }
        };
        try_pt(hx, hy);
        for (int a = 0; a < 8; ++a) {
            const double ang = kTau * double(a) / 8.0 + double(i % 7) * 0.13;
            const double ca = std::cos(ang);
            const double sa = std::sin(ang);
            try_pt(hx + ca * inradius * 0.28, hy + sa * inradius * 0.28);
            try_pt(hx + ca * inradius * 0.48, hy + sa * inradius * 0.48);
        }
        core_x[idx] = best_x;
        core_y[idx] = best_y;
    }

    void ensure_edge_evaluated(int32_t eidx) {
        if (eidx < 0 || static_cast<size_t>(eidx) >= edges.size()) return;
        PrecomputedEdge &pe = edges[static_cast<size_t>(eidx)];
        if (pe.evaluated) return;
        pe.evaluated = true;
        ++evaluated_edge_count;

        ensure_cell_core(pe.u);
        ensure_cell_core(pe.v);

        const double ux = double(pos_x[static_cast<size_t>(pe.u)]);
        const double uy = double(pos_y[static_cast<size_t>(pe.u)]);
        const double cux = core_x[static_cast<size_t>(pe.u)];
        const double cuy = core_y[static_cast<size_t>(pe.u)];
        const double cvx = core_x[static_cast<size_t>(pe.v)] + pe.v_x_offset;
        const double cvy = core_y[static_cast<size_t>(pe.v)];
        const int d = int(pe.dir_from_u) % 6;
        const double mid_x = ux + kHexDirX[d] * inradius;
        const double mid_y = uy + kHexDirY[d] * inradius;
        const double tx = -kHexDirY[d];
        const double ty = kHexDirX[d];
        const double half_edge = hex_size * 0.44;
        const double slope_step = std::max(1.5, hex_size * 0.20);

        CrossingEval best_ev;
        double best_score = 1.0e18;
        double best_px = mid_x;
        double best_py = mid_y;
        for (int s = -3; s <= 3; ++s) {
            const double frac = double(s) / 3.0;
            const double px_cand = mid_x + tx * (frac * half_edge);
            const double py_cand = mid_y + ty * (frac * half_edge);
            const CrossingEval ev = evaluate_crossing(terrain, cux, cuy, px_cand, py_cand,
                    cvx, cvy, slope_step);
            const double sc = (ev.hits_lake ? 1.0e6 : 0.0) + ev.wet_len * 3.0 +
                    std::fabs(frac) * (hex_size * 0.12) + ev.slope_avg * 1.5 +
                    std::max(0.0, ev.max_land_height - 0.35) * 3.0;
            if (sc < best_score) {
                best_score = sc;
                best_ev = ev;
                best_px = px_cand;
                best_py = py_cand;
            }
        }

        pe.ford_x = best_px;
        pe.ford_y = best_py;
        pe.bank_ax = best_ev.bank_ax;
        pe.bank_ay = best_ev.bank_ay;
        pe.bank_bx = best_ev.bank_bx;
        pe.bank_by = best_ev.bank_by;
        pe.wet_len = best_ev.wet_len;
        pe.slope = best_ev.slope_avg;
        pe.max_land_height = best_ev.max_land_height;
        pe.has_banks = best_ev.has_banks;
        pe.has_river = best_ev.wet_len > hex_size * 0.09;
        pe.blocked = best_ev.hits_lake || best_ev.wet_len > inradius * 1.22;

        const double river_ratio = pe.wet_len / std::max(1.0, inradius);
        const double river_cost = pe.has_river
                ? (2.2 + river_penalty * river_ratio * river_ratio * 6.5) : 0.0;
        const double mountain_pen = std::max(0.0, pe.max_land_height - 0.30) * 16.0 +
                std::max(0.0, pe.max_land_height - 0.55) * 32.0;
        const double slope_pen = pe.slope * pe.slope * 3.8 + pe.slope * 2.2;
        pe.base_cost = 1.0 + slope_pen + mountain_pen + river_cost;
    }

    uint32_t next_dijk_epoch() {
        ++dijk_epoch;
        if (dijk_epoch == 0) {
            std::fill(dijk_stamp.begin(), dijk_stamp.end(), 0U);
            dijk_epoch = 1;
        }
        return dijk_epoch;
    }

    uint32_t next_edge_mark_epoch() {
        ++edge_mark_epoch;
        if (edge_mark_epoch == 0) {
            std::fill(edge_mark.begin(), edge_mark.end(), 0U);
            edge_mark_epoch = 1;
        }
        return edge_mark_epoch;
    }
};

NativeRoadNetworkCache::NativeRoadNetworkCache() : _state(std::make_unique<RoadNetworkCacheState>()) {}
NativeRoadNetworkCache::~NativeRoadNetworkCache() = default;

void NativeRoadNetworkCache::clear() {
    _state = std::make_unique<RoadNetworkCacheState>();
}

Dictionary NativeRoadNetworkCache::configure(const Dictionary &config) {
    clear();
    RoadNetworkCacheState &st = *_state;
    Dictionary out;
    out["ok"] = false;

    const int32_t cell_count = int32_t(config.get("cell_count", 0));
    const double hex_size = double(config.get("hex_size", 22.0));
    const PackedFloat32Array px = config.get("pos_x", PackedFloat32Array());
    const PackedFloat32Array py = config.get("pos_y", PackedFloat32Array());
    const PackedByteArray water = config.get("water", PackedByteArray());
    const PackedInt32Array neighbors = config.get("neighbors", PackedInt32Array());
    if (cell_count <= 0 || hex_size <= 0.0 || px.size() < cell_count || py.size() < cell_count ||
            neighbors.size() < cell_count * 6) {
        out["reason"] = "invalid_map_geometry";
        return out;
    }

    st.cell_count = cell_count;
    st.hex_size = hex_size;
    st.inradius = hex_size * 0.8660254037844386;
    st.chunk_world_size = std::max(hex_size * 10.0, double(config.get("chunk_world_size", hex_size * 18.0)));
    st.chunked_output = bool(config.get("chunked_output", false));
    st.ford_exclusion_radius = std::max(0, int(config.get("ford_exclusion_radius", 2)));
    st.river_penalty = std::max(0.5, double(config.get("river_penalty", 9.0)));
    st.road_discount = clampd(double(config.get("road_discount", 0.42)), 0.15, 1.0);

    st.terrain.river_threshold = double(config.get("river_threshold", 0.42));
    st.terrain.has_explicit_sea_level = config.has("sea_level");
    st.terrain.sea_level = double(config.get("sea_level", 0.42));
    st.terrain.ox = double(config.get("flow_origin_x", 0.0));
    st.terrain.oy = double(config.get("flow_origin_y", 0.0));
    st.terrain.sx = double(config.get("flow_size_x", 0.0));
    st.terrain.sy = double(config.get("flow_size_y", 0.0));
    st.terrain.wrap_x = double(config.get("flow_wrap_period_x", 0.0));

    const int fw = int(config.get("flow_w", 0));
    const int fh = int(config.get("flow_h", 0));
    const int64_t derived_n = int64_t(fw) * int64_t(fh);
    const PackedFloat32Array flow_buf = config.get("flow_buffer", PackedFloat32Array());
    if (fw > 1 && fh > 1 && flow_buf.size() == derived_n) {
        st.terrain.flow_w = fw;
        st.terrain.flow_h = fh;
        st.terrain.flow.assign(flow_buf.ptr(), flow_buf.ptr() + flow_buf.size());
    }

    // Production WorldData passes PackedByteArray (0..255); tests may pass PackedFloat32Array (0..1).
    if (fw > 1 && fh > 1 && config.has("water_depth_buffer")) {
        const Variant wd_var = config.get("water_depth_buffer", Variant());
        if (wd_var.get_type() == Variant::PACKED_BYTE_ARRAY) {
            const PackedByteArray wd_u8 = wd_var;
            if (wd_u8.size() == derived_n) {
                st.terrain.flow_w = fw;
                st.terrain.flow_h = fh;
                st.terrain.water_depth.resize(static_cast<size_t>(derived_n));
                const uint8_t *p = wd_u8.ptr();
                for (int64_t i = 0; i < derived_n; ++i) {
                    st.terrain.water_depth[static_cast<size_t>(i)] = float(p[i]) * (1.0f / 255.0f);
                }
            }
        } else if (wd_var.get_type() == Variant::PACKED_FLOAT32_ARRAY) {
            const PackedFloat32Array wd_f32 = wd_var;
            if (wd_f32.size() == derived_n) {
                st.terrain.flow_w = fw;
                st.terrain.flow_h = fh;
                st.terrain.water_depth.assign(wd_f32.ptr(), wd_f32.ptr() + wd_f32.size());
            }
        }
    }

    if (fw > 1 && fh > 1 && config.has("biome_buffer")) {
        const PackedByteArray biome_buf = config.get("biome_buffer", PackedByteArray());
        if (biome_buf.size() == derived_n) {
            st.terrain.flow_w = fw;
            st.terrain.flow_h = fh;
            if (st.terrain.water_depth.size() != static_cast<size_t>(derived_n)) {
                st.terrain.water_depth.assign(static_cast<size_t>(derived_n), 0.0f);
            }
            const uint8_t *bp = biome_buf.ptr();
            for (int64_t i = 0; i < derived_n; ++i) {
                if (biome_id_is_water(bp[i])) {
                    st.terrain.water_depth[static_cast<size_t>(i)] =
                            std::max(st.terrain.water_depth[static_cast<size_t>(i)], 0.65f);
                }
            }
        }
    }

    const int hw = int(config.get("height_w", 0));
    const int hh = int(config.get("height_h", 0));
    const PackedFloat32Array h_buf = config.get("height_buffer", PackedFloat32Array());
    if (hw > 1 && hh > 1 && h_buf.size() == int64_t(hw) * int64_t(hh)) {
        st.terrain.height_w = hw;
        st.terrain.height_h = hh;
        st.terrain.height.assign(h_buf.ptr(), h_buf.ptr() + h_buf.size());
    }

    st.pos_x.assign(px.ptr(), px.ptr() + cell_count);
    st.pos_y.assign(py.ptr(), py.ptr() + cell_count);
    st.water.assign(static_cast<size_t>(cell_count), 0);
    if (water.size() >= cell_count) {
        for (int32_t i = 0; i < cell_count; ++i) st.water[static_cast<size_t>(i)] = water[i];
    }
    st.settlement_tier.assign(static_cast<size_t>(cell_count), 0);
    st.settlement_era.assign(static_cast<size_t>(cell_count), 0);
    st.market_anchor.assign(static_cast<size_t>(cell_count), -1);
    st.core_x.assign(static_cast<size_t>(cell_count), 0.0);
    st.core_y.assign(static_cast<size_t>(cell_count), 0.0);
    st.core_evaluated.assign(static_cast<size_t>(cell_count), 0);

    // Lightweight O(N) undirected land-land edge topology ONLY; terrain profiles are lazy.
    st.edges.reserve(static_cast<size_t>(cell_count) * 3U);
    st.edge_lookup.reserve(static_cast<size_t>(cell_count) * 3U);
    st.cell_adj.assign(static_cast<size_t>(cell_count), {});
    const int32_t *nb_ptr = neighbors.ptr();
    const double wrap_x = st.terrain.wrap_x;

    for (int32_t u = 0; u < cell_count; ++u) {
        if (st.water[static_cast<size_t>(u)] != 0) continue;
        const double ux = double(st.pos_x[static_cast<size_t>(u)]);
        for (int d = 0; d < 6; ++d) {
            const int32_t v = nb_ptr[u * 6 + d];
            if (v <= u || v < 0 || v >= cell_count) continue;
            if (st.water[static_cast<size_t>(v)] != 0) continue;

            const uint64_t key = make_edge_key(u, v);
            if (st.edge_lookup.find(key) != st.edge_lookup.end()) continue;

            double v_off = 0.0;
            if (wrap_x > 1.0e-6) {
                const double dx_raw = double(st.pos_x[static_cast<size_t>(v)]) - ux;
                if (dx_raw > wrap_x * 0.5) v_off = -wrap_x;
                else if (dx_raw < -wrap_x * 0.5) v_off = wrap_x;
            }

            PrecomputedEdge pe;
            pe.u = u;
            pe.v = v;
            pe.dir_from_u = static_cast<uint8_t>(d);
            pe.v_x_offset = v_off;
            pe.evaluated = false;

            const int32_t eidx = static_cast<int32_t>(st.edges.size());
            st.edges.push_back(pe);
            st.edge_lookup.emplace(key, eidx);
            st.cell_adj[static_cast<size_t>(u)].push_back(eidx);
            st.cell_adj[static_cast<size_t>(v)].push_back(eidx);
        }
    }

    st.smoothed_trade_flow.assign(st.edges.size(), 0.0);
    st.active_trade_mark.assign(st.edges.size(), 0);
    st.prev_tier.assign(st.edges.size(), 0);
    st.dijk_dist.assign(static_cast<size_t>(cell_count), 0.0);
    st.dijk_stamp.assign(static_cast<size_t>(cell_count), 0U);
    st.dijk_prev_edge.assign(static_cast<size_t>(cell_count), -1);
    st.dijk_prev_node.assign(static_cast<size_t>(cell_count), -1);
    st.edge_mark.assign(st.edges.size(), 0U);
    st.configured = true;
    st.topology_dirty = false;
    st.mesh_dirty = false;

    out["ok"] = true;
    out["precomputed_edges"] = int64_t(st.edges.size());
    return out;
}

Dictionary NativeRoadNetworkCache::update_settlements(const PackedInt32Array &cells,
        const PackedByteArray &tiers, const PackedByteArray &eras, const PackedInt32Array &anchors) {
    Dictionary out;
    RoadNetworkCacheState &st = *_state;
    if (!st.configured) {
        out["ok"] = false;
        return out;
    }
    const int64_t n = cells.size();
    if (tiers.size() != n || eras.size() != n || (!anchors.is_empty() && anchors.size() != n)) {
        out["ok"] = false;
        return out;
    }
    for (int64_t i = 0; i < n; ++i) {
        if (cells[i] < 0 || cells[i] >= st.cell_count || (!anchors.is_empty() &&
                (anchors[i] < -1 || anchors[i] >= st.cell_count))) {
            out["ok"] = false;
            return out;
        }
    }
    int64_t changed = 0;
    const int32_t *c_ptr = cells.ptr();
    const uint8_t *t_ptr = tiers.ptr();
    const uint8_t *e_ptr = eras.ptr();
    for (int64_t i = 0; i < n; ++i) {
        const int32_t c = c_ptr[i];
        if (!anchors.is_empty() && anchors[i] != st.market_anchor[static_cast<size_t>(c)]) {
            st.market_anchor[static_cast<size_t>(c)] = anchors[i];
            st.topology_dirty = true;
            ++changed;
        }
        const uint8_t nt = st.water[static_cast<size_t>(c)] != 0 ? 0 : t_ptr[i];
        const uint8_t ne = e_ptr[i];
        if (st.settlement_tier[static_cast<size_t>(c)] != nt) {
            st.settlement_tier[static_cast<size_t>(c)] = nt;
            st.topology_dirty = true;
            ++changed;
        }
        if (st.settlement_era[static_cast<size_t>(c)] != ne) {
            const uint8_t old_era = st.settlement_era[static_cast<size_t>(c)];
            st.settlement_era[static_cast<size_t>(c)] = ne;
            if ((old_era == 0) != (ne == 0)) {
                st.topology_dirty = true;
            }
            st.mesh_dirty = true;
            ++changed;
        }
    }
    out["ok"] = true;
    out["changed"] = changed;
    return out;
}

Dictionary NativeRoadNetworkCache::update_trade_flows(const PackedInt32Array &route_offsets,
        const PackedInt32Array &route_cells, const PackedByteArray &edge_modes) {
    Dictionary out;
    RoadNetworkCacheState &st = *_state;
    if (!st.configured || st.edges.empty()) {
        out["ok"] = false;
        return out;
    }

    // Decay only active trade edges instead of scanning all E edges on the map.
    std::vector<int32_t> next_active;
    next_active.reserve(st.active_trade_edges.size());
    bool decayed_any = false;
    for (int32_t eidx : st.active_trade_edges) {
        double &f = st.smoothed_trade_flow[static_cast<size_t>(eidx)];
        f *= 0.72;
        if (f >= 0.02) {
            next_active.push_back(eidx);
        } else {
            f = 0.0;
            st.active_trade_mark[static_cast<size_t>(eidx)] = 0;
            decayed_any = true;
        }
    }
    st.active_trade_edges.swap(next_active);

    const int64_t r_count = route_offsets.size() - 1;
    const int32_t *off_ptr = route_offsets.ptr();
    const int32_t *cell_ptr = route_cells.ptr();
    const uint8_t *mode_ptr = edge_modes.ptr();
    int64_t touched = 0;

    if (r_count > 0 && edge_modes.size() == route_cells.size()) {
        for (int64_t r = 0; r < r_count; ++r) {
            const int32_t begin = off_ptr[r];
            const int32_t end = off_ptr[r + 1];
            if (begin < 0 || end > route_cells.size() || end - begin < 2) continue;
            for (int32_t i = begin; i + 1 < end; ++i) {
                if (mode_ptr[i] != 0) continue; // Only land edges (mode == 0)
                const auto it = st.edge_lookup.find(make_edge_key(cell_ptr[i], cell_ptr[i + 1]));
                if (it == st.edge_lookup.end()) continue;
                const int32_t eidx = it->second;
                st.ensure_edge_evaluated(eidx);
                if (!st.edges[static_cast<size_t>(eidx)].blocked) {
                    st.smoothed_trade_flow[static_cast<size_t>(eidx)] += 1.0;
                    if (!st.active_trade_mark[static_cast<size_t>(eidx)]) {
                        st.active_trade_mark[static_cast<size_t>(eidx)] = 1;
                        st.active_trade_edges.push_back(eidx);
                    }
                    ++touched;
                }
            }
        }
    }
    if (touched > 0 || decayed_any) {
        st.topology_dirty = true;
    }
    out["ok"] = true;
    out["touched_edges"] = touched;
    return out;
}

// Shared cell -> incident edge index. Each segment belongs to its two
// endpoints. Fill backwards using the prefix ends as insertion cursors.
static void index_road_geometry(Dictionary &geometry, const PackedInt32Array &cells, int32_t count) {
    if (cells.is_empty()) return;
    PackedInt32Array offsets, edges;
    offsets.resize(count + 1);
    offsets.fill(0);
    edges.resize(cells.size());
    int32_t *rows = offsets.ptrw();
    int32_t *indices = edges.ptrw();
    const int32_t *ends = cells.ptr();
    for (int64_t i = 0; i < cells.size(); ++i) ++rows[ends[i]];
    for (int32_t c = 1; c <= count; ++c) rows[c] += rows[c - 1];
    for (int64_t i = cells.size(); i-- > 0;) indices[--rows[ends[i]]] = int32_t(i / 2);
    geometry["road_cell_offsets"] = offsets;
    geometry["road_cell_edges"] = edges;
}

static PackedInt32Array changed_road_cells(const RoadNetworkCacheState &st,
        const std::vector<EmittedEdgeSig> &next, const std::vector<uint8_t> &tier) {
    PackedInt32Array changed;
    auto mark = [&](int32_t index) {
        const auto &edge = st.edges[size_t(index)];
        changed.push_back(edge.u);
        changed.push_back(edge.v);
    };
    for (const auto &sig : next) {
        if (sig.tier != st.prev_tier[size_t(sig.edge_idx)]) mark(sig.edge_idx);
    }
    for (const auto &sig : st.last_emitted_sig) {
        if (tier[size_t(sig.edge_idx)] == 0) mark(sig.edge_idx);
    }
    return changed;
}

#include "road_network_cache_rebuild.inc"

Dictionary NativeRoadNetworkCache::diagnostics() const {
    const RoadNetworkCacheState &st = *_state;
    Dictionary d;
    d["configured"] = st.configured;
    d["precomputed_edges"] = int64_t(st.edges.size());
    d["evaluated_edges"] = st.evaluated_edge_count;
    d["edge_count"] = st.last_edge_count;
    d["bridge_count"] = st.last_bridge_count;
    d["vertex_count"] = st.last_vertex_count;
    d["chunk_count"] = st.last_chunk_count;
    d["rebuild_usec"] = st.last_rebuild_usec;
    d["curve_cache_size"] = int64_t(st.curve_cache.size());
    d["cache_hits"] = st.cache_hits;
    d["cache_misses"] = st.cache_misses;
    return d;
}

void NativeRoadNetworkCache::_bind_methods() {
    ClassDB::bind_method(D_METHOD("configure", "config"), &NativeRoadNetworkCache::configure);
    ClassDB::bind_method(D_METHOD("update_settlements", "cells", "tiers", "eras", "anchors"),
            &NativeRoadNetworkCache::update_settlements, DEFVAL(PackedInt32Array()));
    ClassDB::bind_method(D_METHOD("update_trade_flows", "route_offsets", "route_cells", "edge_modes"),
            &NativeRoadNetworkCache::update_trade_flows);
    ClassDB::bind_method(D_METHOD("rebuild_if_dirty"), &NativeRoadNetworkCache::rebuild_if_dirty);
    ClassDB::bind_method(D_METHOD("diagnostics"), &NativeRoadNetworkCache::diagnostics);
    ClassDB::bind_method(D_METHOD("clear"), &NativeRoadNetworkCache::clear);
}

} // namespace pk
