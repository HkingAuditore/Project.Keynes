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
        return has_height() ? sample_bilinear(height, height_w, height_h, wx, wy) : 0.35;
    }

    double sample_slope(double wx, double wy, double step) const {
        if (!has_height() || step <= 1.0e-5) return 0.0;
        const double gx = (sample_height(wx + step, wy) - sample_height(wx - step, wy)) / (2.0 * step);
        const double gy = (sample_height(wx, wy + step) - sample_height(wx, wy - step)) / (2.0 * step);
        return std::hypot(gx, gy) * step * 6.0;
    }

    bool is_lake_or_sea(double wx, double wy) const {
        return has_water() && sample_water(wx, wy) >= 0.025;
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
    double v_x_offset = 0.0; // Unwrapped X offset applied to v so u->v is locally continuous
    double ford_x = 0.0;
    double ford_y = 0.0;
    double bank_ax = 0.0, bank_ay = 0.0;
    double bank_bx = 0.0, bank_by = 0.0;
    double wet_len = 0.0;
    double slope = 0.0;
    double max_height = 0.35;
    double base_cost = 1.0;
    bool has_river = false;
    bool has_banks = false;
    bool blocked = false;
};

struct CrossingEval {
    double wet_len = 0.0;
    double slope_avg = 0.0;
    double max_height = 0.35;
    double bank_ax = 0.0, bank_ay = 0.0;
    double bank_bx = 0.0, bank_by = 0.0;
    bool hits_lake = false;
    bool has_banks = false;
};

CrossingEval evaluate_crossing(const TerrainField &tf, double ax, double ay,
        double mx, double my, double bx, double by, double slope_step) {
    CrossingEval out;
    constexpr int kSamples = 20;
    Vec2d pts[kSamples + 1];
    int wet_count = 0;
    int first_wet = -1;
    int last_wet = -1;
    double slope_sum = 0.0;
    double max_h = 0.0;

    for (int i = 0; i <= kSamples; ++i) {
        const double t = double(i) / double(kSamples);
        const double omt = 1.0 - t;
        const double x = omt * omt * ax + 2.0 * omt * t * mx + t * t * bx;
        const double y = omt * omt * ay + 2.0 * omt * t * my + t * t * by;
        pts[i] = {x, y};
        if (tf.is_lake_or_sea(x, y)) out.hits_lake = true;
        if (tf.is_river(x, y)) {
            ++wet_count;
            if (first_wet < 0) first_wet = i;
            last_wet = i;
        }
        slope_sum += tf.sample_slope(x, y, slope_step);
        const double h = tf.sample_height(x, y);
        if (h > max_h) max_h = h;
    }

    const double approx_len = std::hypot(mx - ax, my - ay) + std::hypot(bx - mx, by - my);
    out.wet_len = (double(wet_count) / double(kSamples)) * approx_len;
    out.slope_avg = slope_sum / double(kSamples + 1);
    out.max_height = max_h;
    if (first_wet >= 0) {
        const Vec2d &ba = pts[std::max(0, first_wet - 1)];
        const Vec2d &bb = pts[std::min(kSamples, last_wet + 1)];
        out.bank_ax = ba.x;
        out.bank_ay = ba.y;
        out.bank_bx = bb.x;
        out.bank_by = bb.y;
        out.has_banks = true;
    }
    return out;
}

std::vector<Vec2d> chaikin_smooth(const TerrainField &tf, const std::vector<Vec2d> &pts, int iters) {
    std::vector<Vec2d> cur = pts;
    for (int it = 0; it < iters; ++it) {
        if (cur.size() <= 2) break;
        std::vector<Vec2d> next;
        next.reserve(cur.size() * 2);
        next.push_back(cur.front());
        for (size_t i = 0; i + 1 < cur.size(); ++i) {
            const Vec2d &p0 = cur[i];
            const Vec2d &p1 = cur[i + 1];
            const Vec2d q{p0.x * 0.75 + p1.x * 0.25, p0.y * 0.75 + p1.y * 0.25};
            const Vec2d r{p0.x * 0.25 + p1.x * 0.75, p0.y * 0.25 + p1.y * 0.75};
            next.push_back(tf.is_wet(q.x, q.y) ? p0 : q);
            next.push_back(tf.is_wet(r.x, r.y) ? p1 : r);
        }
        next.push_back(cur.back());
        cur.swap(next);
    }
    return cur;
}

// Micro-level local terrain A* (Galin 2010): hugs contours, detours hills & water.
std::vector<Vec2d> trace_dry_segment(const TerrainField &tf, double x0, double y0,
        double x1, double y1, double hex_size) {
    const double dist = std::hypot(x1 - x0, y1 - y0);
    if (dist < hex_size * 0.18 || (!tf.has_height() && !tf.has_flow() && !tf.has_water())) {
        return {{x0, y0}, {x1, y1}};
    }
    const double step = std::max(2.0, hex_size * 0.22);
    const double pad = hex_size * 0.85;
    const double min_x = std::min(x0, x1) - pad;
    const double max_x = std::max(x0, x1) + pad;
    const double min_y = std::min(y0, y1) - pad;
    const double max_y = std::max(y0, y1) + pad;
    const int gw = std::max(3, std::min(40, int(std::ceil((max_x - min_x) / step)) + 1));
    const int gh = std::max(3, std::min(40, int(std::ceil((max_y - min_y) / step)) + 1));
    const double dx_grid = (max_x - min_x) / double(gw - 1);
    const double dy_grid = (max_y - min_y) / double(gh - 1);
    const int total = gw * gh;

    auto to_g = [&](double wx, double wy, int &gx, int &gy) {
        gx = std::max(0, std::min(gw - 1, int(std::round((wx - min_x) / dx_grid))));
        gy = std::max(0, std::min(gh - 1, int(std::round((wy - min_y) / dy_grid))));
    };
    int sx = 0, sy = 0, ex = 0, ey = 0;
    to_g(x0, y0, sx, sy);
    to_g(x1, y1, ex, ey);
    const int s_idx = sy * gw + sx;
    const int e_idx = ey * gw + ex;
    if (s_idx == e_idx) return {{x0, y0}, {x1, y1}};

    std::vector<double> g_cost(static_cast<size_t>(total), 1.0e18);
    std::vector<int> prev(static_cast<size_t>(total), -1);
    std::vector<uint8_t> closed(static_cast<size_t>(total), 0);

    using PQItem = std::pair<double, int>;
    std::priority_queue<PQItem, std::vector<PQItem>, std::greater<PQItem>> pq;
    g_cost[static_cast<size_t>(s_idx)] = 0.0;
    pq.push({std::hypot(double(ex - sx), double(ey - sy)), s_idx});

    static const int kDx[8] = {1, -1, 0, 0, 1, 1, -1, -1};
    static const int kDy[8] = {0, 0, 1, -1, 1, -1, 1, -1};
    static const double kDd[8] = {1.0, 1.0, 1.0, 1.0, 1.41421356, 1.41421356, 1.41421356, 1.41421356};

    bool found = false;
    while (!pq.empty()) {
        const int cur = pq.top().second;
        pq.pop();
        if (closed[static_cast<size_t>(cur)]) continue;
        closed[static_cast<size_t>(cur)] = 1;
        if (cur == e_idx) {
            found = true;
            break;
        }
        const int cx = cur % gw;
        const int cy = cur / gw;
        const double wx0 = min_x + double(cx) * dx_grid;
        const double wy0 = min_y + double(cy) * dy_grid;
        const double h0 = tf.sample_height(wx0, wy0);

        for (int k = 0; k < 8; ++k) {
            const int nx = cx + kDx[k];
            const int ny = cy + kDy[k];
            if (nx < 0 || nx >= gw || ny < 0 || ny >= gh) continue;
            const int n_idx = ny * gw + nx;
            if (closed[static_cast<size_t>(n_idx)]) continue;

            const double wx1 = min_x + double(nx) * dx_grid;
            const double wy1 = min_y + double(ny) * dy_grid;
            const double h1 = tf.sample_height(wx1, wy1);
            const double dh = std::fabs(h1 - h0);
            const double sl = tf.sample_slope(wx1, wy1, step);

            double water_pen = 0.0;
            if (n_idx != e_idx) {
                const double wd = tf.sample_water(wx1, wy1);
                const double rf = tf.sample_flow(wx1, wy1);
                if (wd >= 0.025) water_pen = 90.0;
                else if (rf >= tf.river_threshold) water_pen = 70.0;
                else if (rf >= tf.river_threshold * 0.72 || wd >= 0.008) water_pen = 1.6;
            }
            const double climb_pen = dh * 26.0 + dh * dh * 180.0;
            const double elev_pen = std::max(0.0, h1 - 0.55) * 14.0 + std::max(0.0, h1 - 0.72) * 32.0;
            const double slope_pen = sl * sl * 1.4;
            const double ng = g_cost[static_cast<size_t>(cur)] +
                    kDd[k] * (1.0 + climb_pen + elev_pen + slope_pen + water_pen);
            if (ng < g_cost[static_cast<size_t>(n_idx)]) {
                g_cost[static_cast<size_t>(n_idx)] = ng;
                prev[static_cast<size_t>(n_idx)] = cur;
                const double h_rem = std::hypot(double(ex - nx), double(ey - ny));
                pq.push({ng + h_rem * 0.98, n_idx});
            }
        }
    }

    if (!found) return {{x0, y0}, {x1, y1}};
    std::vector<Vec2d> raw;
    for (int cur = e_idx; cur != -1; cur = prev[static_cast<size_t>(cur)]) {
        const int gx = cur % gw;
        const int gy = cur / gw;
        raw.push_back({min_x + double(gx) * dx_grid, min_y + double(gy) * dy_grid});
    }
    std::reverse(raw.begin(), raw.end());
    raw.front() = {x0, y0};
    raw.back() = {x1, y1};
    return chaikin_smooth(tf, raw, 2);
}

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

} // namespace

struct RoadNetworkCacheState {
    bool configured = false;
    bool topology_dirty = false;
    bool mesh_dirty = false;

    int32_t cell_count = 0;
    double hex_size = 22.0;
    double inradius = 22.0 * 0.8660254037844386;
    int ford_exclusion_radius = 2;
    double river_penalty = 9.0;
    double road_discount = 0.42;

    TerrainField terrain;
    std::vector<float> pos_x;
    std::vector<float> pos_y;
    std::vector<double> core_x;
    std::vector<double> core_y;
    std::vector<uint8_t> water;
    std::vector<uint8_t> settlement_tier;
    std::vector<uint8_t> settlement_era;

    std::vector<PrecomputedEdge> edges;
    std::unordered_map<uint64_t, int32_t> edge_lookup;
    std::vector<std::vector<int32_t>> cell_adj; // cell -> edge indices
    std::vector<double> smoothed_trade_flow;
    std::vector<uint8_t> prev_tier;

    // Permanent per-edge terrain curve cache (invalidated only on configure())
    std::unordered_map<int32_t, std::vector<Vec2d>> curve_cache;

    // Diagnostics
    int32_t last_edge_count = 0;
    int32_t last_bridge_count = 0;
    int32_t last_vertex_count = 0;
    int64_t last_rebuild_usec = 0;
    int64_t cache_hits = 0;
    int64_t cache_misses = 0;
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
    st.ford_exclusion_radius = std::max(0, int(config.get("ford_exclusion_radius", 2)));
    st.river_penalty = std::max(0.5, double(config.get("river_penalty", 9.0)));
    st.road_discount = clampd(double(config.get("road_discount", 0.42)), 0.15, 1.0);

    st.terrain.river_threshold = double(config.get("river_threshold", 0.42));
    st.terrain.ox = double(config.get("flow_origin_x", 0.0));
    st.terrain.oy = double(config.get("flow_origin_y", 0.0));
    st.terrain.sx = double(config.get("flow_size_x", 0.0));
    st.terrain.sy = double(config.get("flow_size_y", 0.0));
    st.terrain.wrap_x = double(config.get("flow_wrap_period_x", 0.0));

    const int fw = int(config.get("flow_w", 0));
    const int fh = int(config.get("flow_h", 0));
    const PackedFloat32Array flow_buf = config.get("flow_buffer", PackedFloat32Array());
    if (fw > 1 && fh > 1 && flow_buf.size() == fw * fh) {
        st.terrain.flow_w = fw;
        st.terrain.flow_h = fh;
        st.terrain.flow.assign(flow_buf.ptr(), flow_buf.ptr() + flow_buf.size());
    }
    const PackedFloat32Array wd_buf = config.get("water_depth_buffer", PackedFloat32Array());
    if (fw > 1 && fh > 1 && wd_buf.size() == fw * fh) {
        st.terrain.flow_w = fw;
        st.terrain.flow_h = fh;
        st.terrain.water_depth.assign(wd_buf.ptr(), wd_buf.ptr() + wd_buf.size());
    }
    const int hw = int(config.get("height_w", 0));
    const int hh = int(config.get("height_h", 0));
    const PackedFloat32Array h_buf = config.get("height_buffer", PackedFloat32Array());
    if (hw > 1 && hh > 1 && h_buf.size() == hw * hh) {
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
    st.core_x.resize(static_cast<size_t>(cell_count));
    st.core_y.resize(static_cast<size_t>(cell_count));

    const double slope_step = std::max(1.5, hex_size * 0.20);
    // 1. Precompute dry, valley-preferring core (core_x, core_y) per land cell
    for (int32_t i = 0; i < cell_count; ++i) {
        const double hx = double(st.pos_x[static_cast<size_t>(i)]);
        const double hy = double(st.pos_y[static_cast<size_t>(i)]);
        st.core_x[static_cast<size_t>(i)] = hx;
        st.core_y[static_cast<size_t>(i)] = hy;
        if (st.water[static_cast<size_t>(i)] != 0) continue;
        if (!st.terrain.has_height() && !st.terrain.has_flow() && !st.terrain.has_water()) continue;

        double best_score = 1.0e18;
        double best_x = hx;
        double best_y = hy;
        auto try_pt = [&](double tx, double ty) {
            if (st.terrain.is_wet(tx, ty)) return;
            const double lh = st.terrain.sample_height(tx, ty);
            const double ls = st.terrain.sample_slope(tx, ty, slope_step);
            const double lf = st.terrain.sample_flow(tx, ty);
            const double sc = lh * 1.4 + ls * 2.0 + (lf > st.terrain.river_threshold * 0.72 ? 0.8 : 0.0) +
                    std::hypot(tx - hx, ty - hy) / std::max(1.0, st.inradius) * 0.16;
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
            try_pt(hx + ca * st.inradius * 0.28, hy + sa * st.inradius * 0.28);
            try_pt(hx + ca * st.inradius * 0.48, hy + sa * st.inradius * 0.48);
        }
        st.core_x[static_cast<size_t>(i)] = best_x;
        st.core_y[static_cast<size_t>(i)] = best_y;
    }

    // 2. Precompute unique undirected land-land edges with shortest ford profile
    st.edges.reserve(static_cast<size_t>(cell_count) * 3U);
    st.edge_lookup.reserve(static_cast<size_t>(cell_count) * 3U);
    st.cell_adj.assign(static_cast<size_t>(cell_count), {});
    const int32_t *nb_ptr = neighbors.ptr();
    const double half_edge = st.hex_size * 0.44;
    const double wrap_x = st.terrain.wrap_x;

    for (int32_t u = 0; u < cell_count; ++u) {
        if (st.water[static_cast<size_t>(u)] != 0) continue;
        const double ux = double(st.pos_x[static_cast<size_t>(u)]);
        const double uy = double(st.pos_y[static_cast<size_t>(u)]);
        const double cux = st.core_x[static_cast<size_t>(u)];
        const double cuy = st.core_y[static_cast<size_t>(u)];

        for (int d = 0; d < 6; ++d) {
            const int32_t v = nb_ptr[u * 6 + d];
            if (v <= u || v < 0 || v >= cell_count) continue;
            if (st.water[static_cast<size_t>(v)] != 0) continue;

            const uint64_t key = make_edge_key(u, v);
            if (st.edge_lookup.find(key) != st.edge_lookup.end()) continue;

            // Unwrap v across cylindrical map seam if needed
            double v_off = 0.0;
            if (wrap_x > 1.0e-6) {
                const double dx_raw = double(st.pos_x[static_cast<size_t>(v)]) - ux;
                if (dx_raw > wrap_x * 0.5) v_off = -wrap_x;
                else if (dx_raw < -wrap_x * 0.5) v_off = wrap_x;
            }
            const double cvx = st.core_x[static_cast<size_t>(v)] + v_off;
            const double cvy = st.core_y[static_cast<size_t>(v)];
            const double mid_x = ux + kHexDirX[d] * st.inradius;
            const double mid_y = uy + kHexDirY[d] * st.inradius;
            const double tx = -kHexDirY[d];
            const double ty = kHexDirX[d];

            CrossingEval best_ev;
            double best_score = 1.0e18;
            double best_px = mid_x;
            double best_py = mid_y;
            for (int s = -3; s <= 3; ++s) {
                const double frac = double(s) / 3.0;
                const double px_cand = mid_x + tx * (frac * half_edge);
                const double py_cand = mid_y + ty * (frac * half_edge);
                const CrossingEval ev = evaluate_crossing(st.terrain, cux, cuy, px_cand, py_cand,
                        cvx, cvy, slope_step);
                const double sc = (ev.hits_lake ? 1.0e6 : 0.0) + ev.wet_len * 3.0 +
                        std::fabs(frac) * (st.hex_size * 0.12) + ev.slope_avg * 1.5;
                if (sc < best_score) {
                    best_score = sc;
                    best_ev = ev;
                    best_px = px_cand;
                    best_py = py_cand;
                }
            }

            PrecomputedEdge pe;
            pe.u = u;
            pe.v = v;
            pe.v_x_offset = v_off;
            pe.ford_x = best_px;
            pe.ford_y = best_py;
            pe.bank_ax = best_ev.bank_ax;
            pe.bank_ay = best_ev.bank_ay;
            pe.bank_bx = best_ev.bank_bx;
            pe.bank_by = best_ev.bank_by;
            pe.wet_len = best_ev.wet_len;
            pe.slope = best_ev.slope_avg;
            pe.max_height = best_ev.max_height;
            pe.has_banks = best_ev.has_banks;
            pe.has_river = best_ev.wet_len > st.hex_size * 0.09;
            pe.blocked = best_ev.hits_lake || best_ev.wet_len > st.inradius * 1.22;

            const double river_ratio = pe.wet_len / std::max(1.0, st.inradius);
            const double river_cost = pe.has_river
                    ? (2.2 + st.river_penalty * river_ratio * river_ratio * 6.5) : 0.0;
            const double mountain_pen = std::max(0.0, pe.max_height - 0.56) * 22.0;
            const double slope_pen = pe.slope * pe.slope * 3.8 + pe.slope * 2.2;
            pe.base_cost = 1.0 + slope_pen + mountain_pen + river_cost;

            const int32_t eidx = static_cast<int32_t>(st.edges.size());
            st.edges.push_back(pe);
            st.edge_lookup.emplace(key, eidx);
            if (!pe.blocked) {
                st.cell_adj[static_cast<size_t>(u)].push_back(eidx);
                st.cell_adj[static_cast<size_t>(v)].push_back(eidx);
            }
        }
    }

    st.smoothed_trade_flow.assign(st.edges.size(), 0.0);
    st.prev_tier.assign(st.edges.size(), 0);
    st.configured = true;
    st.topology_dirty = false;
    st.mesh_dirty = false;

    out["ok"] = true;
    out["precomputed_edges"] = int64_t(st.edges.size());
    return out;
}

Dictionary NativeRoadNetworkCache::update_settlements(const PackedInt32Array &cells,
        const PackedByteArray &tiers, const PackedByteArray &eras) {
    Dictionary out;
    RoadNetworkCacheState &st = *_state;
    if (!st.configured) {
        out["ok"] = false;
        return out;
    }
    const int64_t n = std::min<int64_t>(cells.size(), std::min<int64_t>(tiers.size(), eras.size()));
    int64_t changed = 0;
    const int32_t *c_ptr = cells.ptr();
    const uint8_t *t_ptr = tiers.ptr();
    const uint8_t *e_ptr = eras.ptr();
    for (int64_t i = 0; i < n; ++i) {
        const int32_t c = c_ptr[i];
        if (c < 0 || c >= st.cell_count) continue;
        const uint8_t nt = st.water[static_cast<size_t>(c)] != 0 ? 0 : t_ptr[i];
        const uint8_t ne = e_ptr[i];
        if (st.settlement_tier[static_cast<size_t>(c)] != nt) {
            st.settlement_tier[static_cast<size_t>(c)] = nt;
            st.topology_dirty = true;
            ++changed;
        }
        if (st.settlement_era[static_cast<size_t>(c)] != ne) {
            st.settlement_era[static_cast<size_t>(c)] = ne;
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
    // Exponential smoothing prevents flickering from transient order fluctuations
    for (double &f : st.smoothed_trade_flow) f *= 0.72;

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
                if (it != st.edge_lookup.end() && !st.edges[static_cast<size_t>(it->second)].blocked) {
                    st.smoothed_trade_flow[static_cast<size_t>(it->second)] += 1.0;
                    ++touched;
                }
            }
        }
    }
    if (touched > 0) {
        st.topology_dirty = true;
    }
    out["ok"] = true;
    out["touched_edges"] = touched;
    return out;
}

Dictionary NativeRoadNetworkCache::rebuild_if_dirty() {
    Dictionary out;
    RoadNetworkCacheState &st = *_state;
    if (!st.configured) {
        out["ok"] = false;
        out["changed"] = false;
        return out;
    }
    if (!st.topology_dirty && !st.mesh_dirty) {
        out["ok"] = true;
        out["changed"] = false;
        return out;
    }

    const auto t0 = std::chrono::steady_clock::now();
    const size_t E = st.edges.size();

    // Collect currently known settled cells
    std::vector<int32_t> settled_cells;
    for (int32_t c = 0; c < st.cell_count; ++c) {
        if (st.settlement_tier[static_cast<size_t>(c)] > 0) {
            settled_cells.push_back(c);
        }
    }

    std::vector<double> eff_cost(E, 1.0e9);
    std::vector<uint8_t> chosen_ford(E, 0);
    std::vector<uint8_t> selected(E, 0);
    std::vector<uint8_t> tier(E, 0);
    std::vector<double> flow_score(E, 0.0);

    // 1. Initialize effective costs & run Ford NMS (Non-Maximum Suppression)
    std::vector<int32_t> river_candidates;
    for (size_t i = 0; i < E; ++i) {
        const PrecomputedEdge &pe = st.edges[i];
        if (pe.blocked) continue;
        const bool both_settled = st.settlement_tier[static_cast<size_t>(pe.u)] > 0 &&
                st.settlement_tier[static_cast<size_t>(pe.v)] > 0;
        eff_cost[i] = pe.base_cost * (both_settled ? 1.0 : 1.45);
        if (pe.has_river && both_settled) {
            river_candidates.push_back(static_cast<int32_t>(i));
        }
    }

    std::sort(river_candidates.begin(), river_candidates.end(), [&](int32_t a, int32_t b) {
        const PrecomputedEdge &ea = st.edges[static_cast<size_t>(a)];
        const PrecomputedEdge &eb = st.edges[static_cast<size_t>(b)];
        const double sa = ea.wet_len - double(st.settlement_tier[static_cast<size_t>(ea.u)] +
                st.settlement_tier[static_cast<size_t>(ea.v)]) * (st.hex_size * 0.035);
        const double sb = eb.wet_len - double(st.settlement_tier[static_cast<size_t>(eb.u)] +
                st.settlement_tier[static_cast<size_t>(eb.v)]) * (st.hex_size * 0.035);
        if (sa != sb) return sa < sb;
        return a < b;
    });

    const double excl_dist = (double(st.ford_exclusion_radius) + 0.25) * (st.inradius * 2.0);
    std::vector<int32_t> kept_fords;
    for (int32_t idx : river_candidates) {
        const PrecomputedEdge &re = st.edges[static_cast<size_t>(idx)];
        bool suppressed = false;
        if (st.ford_exclusion_radius > 0) {
            for (int32_t cf_idx : kept_fords) {
                const PrecomputedEdge &cf = st.edges[static_cast<size_t>(cf_idx)];
                double dx = re.ford_x - cf.ford_x;
                if (st.terrain.wrap_x > 1.0e-6) {
                    if (dx > st.terrain.wrap_x * 0.5) dx -= st.terrain.wrap_x;
                    else if (dx < -st.terrain.wrap_x * 0.5) dx += st.terrain.wrap_x;
                }
                if (std::hypot(dx, re.ford_y - cf.ford_y) <= excl_dist) {
                    suppressed = true;
                    break;
                }
            }
        }
        if (!suppressed) {
            kept_fords.push_back(idx);
            chosen_ford[static_cast<size_t>(idx)] = 1;
        } else {
            eff_cost[static_cast<size_t>(idx)] *= 4.2;
        }
    }

    // 2. Sparse Static Skeleton (Kruskal MST over settled cells + sparse non-triangle loops)
    if (settled_cells.size() > 1) {
        // Static skeleton connects ONLY adjacent known post-Stone-Age settlements
        // (never crosses unsettled wilderness to connect isolated undiscovered states).
        std::vector<int32_t> direct_edges;
        for (size_t i = 0; i < E; ++i) {
            const PrecomputedEdge &pe = st.edges[i];
            if (pe.blocked) continue;
            const bool both_settled = st.settlement_tier[static_cast<size_t>(pe.u)] > 0 &&
                    st.settlement_tier[static_cast<size_t>(pe.v)] > 0;
            const bool post_stone = st.settlement_era[static_cast<size_t>(pe.u)] >= 1 ||
                    st.settlement_era[static_cast<size_t>(pe.v)] >= 1;
            if (both_settled && post_stone) {
                direct_edges.push_back(static_cast<int32_t>(i));
            }
        }
        std::sort(direct_edges.begin(), direct_edges.end(), [&](int32_t a, int32_t b) {
            if (eff_cost[static_cast<size_t>(a)] != eff_cost[static_cast<size_t>(b)]) {
                return eff_cost[static_cast<size_t>(a)] < eff_cost[static_cast<size_t>(b)];
            }
            return a < b;
        });

        Dsu dsu(st.cell_count);
        std::vector<uint8_t> deg(static_cast<size_t>(st.cell_count), 0);
        std::vector<std::vector<int32_t>> sel_adj(static_cast<size_t>(st.cell_count));

        for (int32_t idx : direct_edges) {
            const PrecomputedEdge &pe = st.edges[static_cast<size_t>(idx)];
            if (dsu.unite(pe.u, pe.v)) {
                selected[static_cast<size_t>(idx)] = 1;
                tier[static_cast<size_t>(idx)] = 1;
                ++deg[static_cast<size_t>(pe.u)];
                ++deg[static_cast<size_t>(pe.v)];
                sel_adj[static_cast<size_t>(pe.u)].push_back(idx);
                sel_adj[static_cast<size_t>(pe.v)].push_back(idx);
            }
        }

        // Add sparse secondary loops where detour is large, without tight 3-cycles or suppressed bridges
        auto selected_dist_bounded = [&](int32_t start, int32_t goal, double max_cost) -> double {
            using PQ = std::pair<double, int32_t>;
            std::priority_queue<PQ, std::vector<PQ>, std::greater<PQ>> pq;
            std::unordered_map<int32_t, double> dist;
            dist[start] = 0.0;
            pq.push({0.0, start});
            while (!pq.empty()) {
                const auto [d, u] = pq.top();
                pq.pop();
                if (d > max_cost) return max_cost + 1.0;
                if (u == goal) return d;
                if (d > dist[u]) continue;
                for (int32_t eidx : sel_adj[static_cast<size_t>(u)]) {
                    const PrecomputedEdge &pe = st.edges[static_cast<size_t>(eidx)];
                    const int32_t v = (pe.u == u) ? pe.v : pe.u;
                    const double nd = d + eff_cost[static_cast<size_t>(eidx)];
                    if (nd <= max_cost) {
                        auto it = dist.find(v);
                        if (it == dist.end() || nd < it->second) {
                            dist[v] = nd;
                            pq.push({nd, v});
                        }
                    }
                }
            }
            return max_cost + 1.0;
        };

        for (int32_t idx : direct_edges) {
            if (selected[static_cast<size_t>(idx)]) continue;
            const PrecomputedEdge &pe = st.edges[static_cast<size_t>(idx)];
            if (pe.has_river && !chosen_ford[static_cast<size_t>(idx)]) continue;
            if (deg[static_cast<size_t>(pe.u)] >= 4 || deg[static_cast<size_t>(pe.v)] >= 4) continue;

            // Reject 3-cycles (triangles)
            bool shares_tri = false;
            for (int32_t eu : sel_adj[static_cast<size_t>(pe.u)]) {
                const int32_t w = (st.edges[static_cast<size_t>(eu)].u == pe.u)
                        ? st.edges[static_cast<size_t>(eu)].v : st.edges[static_cast<size_t>(eu)].u;
                for (int32_t ev : sel_adj[static_cast<size_t>(pe.v)]) {
                    const int32_t w2 = (st.edges[static_cast<size_t>(ev)].u == pe.v)
                            ? st.edges[static_cast<size_t>(ev)].v : st.edges[static_cast<size_t>(ev)].u;
                    if (w == w2) {
                        shares_tri = true;
                        break;
                    }
                }
                if (shares_tri) break;
            }
            if (shares_tri) continue;

            const double thresh = eff_cost[static_cast<size_t>(idx)] * 2.15;
            if (selected_dist_bounded(pe.u, pe.v, thresh) > thresh) {
                selected[static_cast<size_t>(idx)] = 1;
                tier[static_cast<size_t>(idx)] = 1;
                ++deg[static_cast<size_t>(pe.u)];
                ++deg[static_cast<size_t>(pe.v)];
                sel_adj[static_cast<size_t>(pe.u)].push_back(idx);
                sel_adj[static_cast<size_t>(pe.v)].push_back(idx);
            }
        }

        // 3. Trade-flow artery promotion:
        //    - Real visible land trade routes (from authoritative EconomyRuntime) are
        //      the ONLY source allowed to carve long-distance roads across unsettled wilderness.
        //    - Within already-connected contiguous settlement regions, promote internal
        //      arteries along the existing skeleton edges (sel_adj) only.
        for (size_t i = 0; i < E; ++i) {
            if (st.smoothed_trade_flow[i] > 0.05 && !st.edges[i].blocked) {
                selected[i] = 1;
                tier[i] = std::max<uint8_t>(tier[i], 1);
                flow_score[i] += st.smoothed_trade_flow[i] * 4.0;
            }
        }

        // Compute internal arterial centrality strictly inside sel_adj (never leaves
        // contiguous settled clusters and never bridges isolated countries across wilderness).
        std::vector<int32_t> hubs;
        for (int32_t c : settled_cells) {
            if (st.settlement_tier[static_cast<size_t>(c)] >= 2 &&
                    !sel_adj[static_cast<size_t>(c)].empty()) {
                hubs.push_back(c);
            }
        }
        std::sort(hubs.begin(), hubs.end(), [&](int32_t a, int32_t b) {
            if (st.settlement_tier[static_cast<size_t>(a)] != st.settlement_tier[static_cast<size_t>(b)]) {
                return st.settlement_tier[static_cast<size_t>(a)] > st.settlement_tier[static_cast<size_t>(b)];
            }
            return a < b;
        });
        const size_t hub_cap = std::min<size_t>(hubs.size(), 28U);
        for (size_t hi = 0; hi < hub_cap; ++hi) {
            const int32_t src = hubs[hi];
            using PQ = std::pair<double, int32_t>;
            std::priority_queue<PQ, std::vector<PQ>, std::greater<PQ>> pq;
            std::unordered_map<int32_t, double> dist;
            std::unordered_map<int32_t, int32_t> prev_edge;
            std::unordered_map<int32_t, int32_t> prev_node;
            dist[src] = 0.0;
            pq.push({0.0, src});
            const double max_d = 26.0;
            while (!pq.empty()) {
                const auto [d, u] = pq.top();
                pq.pop();
                if (d > max_d) break;
                if (d > dist[u]) continue;
                for (int32_t eidx : sel_adj[static_cast<size_t>(u)]) {
                    const PrecomputedEdge &pe = st.edges[static_cast<size_t>(eidx)];
                    const int32_t v = (pe.u == u) ? pe.v : pe.u;
                    const double nd = d + eff_cost[static_cast<size_t>(eidx)] * st.road_discount;
                    if (nd <= max_d) {
                        auto it = dist.find(v);
                        if (it == dist.end() || nd < it->second) {
                            dist[v] = nd;
                            prev_edge[v] = eidx;
                            prev_node[v] = u;
                            pq.push({nd, v});
                        }
                    }
                }
            }
            for (size_t hj = hi + 1; hj < hub_cap; ++hj) {
                const int32_t dst = hubs[hj];
                if (prev_edge.find(dst) == prev_edge.end()) continue;
                const double w = double(st.settlement_tier[static_cast<size_t>(src)] +
                        st.settlement_tier[static_cast<size_t>(dst)]) * 0.25;
                int32_t cur = dst;
                while (cur != src) {
                    const int32_t eidx = prev_edge[cur];
                    flow_score[static_cast<size_t>(eidx)] += w;
                    cur = prev_node[cur];
                }
            }
        }

        // Promote to Tier 2 & Tier 3 by flow ranking with hysteresis against prev_tier
        std::vector<int32_t> flowed;
        for (size_t i = 0; i < E; ++i) {
            if (selected[i] && flow_score[i] > 0.01) flowed.push_back(static_cast<int32_t>(i));
        }
        std::sort(flowed.begin(), flowed.end(), [&](int32_t a, int32_t b) {
            if (flow_score[static_cast<size_t>(a)] != flow_score[static_cast<size_t>(b)]) {
                return flow_score[static_cast<size_t>(a)] > flow_score[static_cast<size_t>(b)];
            }
            return a < b;
        });
        const size_t n_trunk = std::max<size_t>(1U, static_cast<size_t>(std::round(double(flowed.size()) * 0.22)));
        const size_t n_trunk_hold = static_cast<size_t>(std::round(double(flowed.size()) * 0.30));
        const size_t n_reg = std::max<size_t>(n_trunk + 1U, static_cast<size_t>(std::round(double(flowed.size()) * 0.52)));
        const size_t n_reg_hold = static_cast<size_t>(std::round(double(flowed.size()) * 0.62));
        for (size_t rank = 0; rank < flowed.size(); ++rank) {
            const size_t idx = static_cast<size_t>(flowed[rank]);
            const uint8_t pt = st.prev_tier[idx];
            if (rank < n_trunk || (pt == 3 && rank < n_trunk_hold)) {
                tier[idx] = 3;
            } else if (rank < n_reg || (pt >= 2 && rank < n_reg_hold)) {
                tier[idx] = 2;
            }
        }
    }
    st.prev_tier = tier;

    // 4. Trace/reuse terrain-hugging curves & assemble Ribbon Mesh + Bridge instances
    PackedVector2Array vertices;
    PackedVector2Array uvs;
    PackedVector2Array uv2s; // Unit lateral normal (nx, ny) for far-zoom screen-width compensation
    PackedColorArray colors;
    PackedInt32Array indices;
    PackedFloat32Array bridges;

    int32_t edge_count = 0;
    int32_t bridge_count = 0;
    const float cell_denom = float(std::max(1, st.cell_count - 1));

    // Draw Tier 1 -> Tier 2 -> Tier 3 so major trade arteries sit cleanly on top
    for (uint8_t draw_tier = 1; draw_tier <= 3; ++draw_tier) {
        for (size_t i = 0; i < E; ++i) {
            if (!selected[i] || tier[i] != draw_tier) continue;
            const PrecomputedEdge &pe = st.edges[i];
            ++edge_count;

            // Lookup or compute terrain-hugging polyline
            auto cit = st.curve_cache.find(static_cast<int32_t>(i));
            if (cit == st.curve_cache.end()) {
                ++st.cache_misses;
                const double ax = st.core_x[static_cast<size_t>(pe.u)];
                const double ay = st.core_y[static_cast<size_t>(pe.u)];
                const double bx = st.core_x[static_cast<size_t>(pe.v)] + pe.v_x_offset;
                const double by = st.core_y[static_cast<size_t>(pe.v)];
                std::vector<Vec2d> curve;
                if (pe.has_river && pe.has_banks) {
                    auto seg_a = trace_dry_segment(st.terrain, ax, ay, pe.bank_ax, pe.bank_ay, st.hex_size);
                    auto seg_b = trace_dry_segment(st.terrain, pe.bank_bx, pe.bank_by, bx, by, st.hex_size);
                    curve.reserve(seg_a.size() + seg_b.size());
                    curve.insert(curve.end(), seg_a.begin(), seg_a.end());
                    curve.insert(curve.end(), seg_b.begin(), seg_b.end());
                } else {
                    curve = trace_dry_segment(st.terrain, ax, ay, bx, by, st.hex_size);
                }
                cit = st.curve_cache.emplace(static_cast<int32_t>(i), std::move(curve)).first;
            } else {
                ++st.cache_hits;
            }

            const std::vector<Vec2d> &pts = cit->second;
            if (pts.size() < 2) continue;

            const double half_w = st.hex_size * (draw_tier == 3 ? 0.052 : (draw_tier == 2 ? 0.036 : 0.024));
            const float tier_norm = float(draw_tier) / 3.0f;
            const uint8_t era_val = std::max(st.settlement_era[static_cast<size_t>(pe.u)],
                    st.settlement_era[static_cast<size_t>(pe.v)]);
            const float era_norm = float(std::min<int>(10, int(era_val))) / 10.0f;
            const float cell_u_norm = float(pe.u) / cell_denom;
            const float cell_v_norm = float(pe.v) / cell_denom;

            // Compute cumulative arc length for UV.x
            std::vector<double> cum_len(pts.size(), 0.0);
            for (size_t k = 1; k < pts.size(); ++k) {
                cum_len[k] = cum_len[k - 1] + std::hypot(pts[k].x - pts[k - 1].x, pts[k].y - pts[k - 1].y);
            }
            const double total_len = std::max(1.0e-4, cum_len.back());

            const int32_t base_vert = static_cast<int32_t>(vertices.size());
            for (size_t k = 0; k < pts.size(); ++k) {
                Vec2d dir{1.0, 0.0};
                if (k == 0) {
                    dir = {pts[1].x - pts[0].x, pts[1].y - pts[0].y};
                } else if (k + 1 == pts.size()) {
                    dir = {pts[k].x - pts[k - 1].x, pts[k].y - pts[k - 1].y};
                } else {
                    dir = {pts[k + 1].x - pts[k - 1].x, pts[k + 1].y - pts[k - 1].y};
                }
                const double dlen = std::hypot(dir.x, dir.y);
                const double nx = dlen > 1.0e-5 ? (-dir.y / dlen) : 0.0;
                const double ny = dlen > 1.0e-5 ? (dir.x / dlen) : 1.0;

                const float along = float(cum_len[k] / total_len);
                const float cell_norm = (along < 0.5f) ? cell_u_norm : cell_v_norm;
                const Color col(tier_norm, era_norm, cell_norm, 1.0f);

                vertices.push_back(Vector2(float(pts[k].x - nx * half_w), float(pts[k].y - ny * half_w)));
                uvs.push_back(Vector2(float(cum_len[k] / std::max(1.0, st.hex_size)), -1.0f));
                uv2s.push_back(Vector2(float(-nx), float(-ny)));
                colors.push_back(col);

                vertices.push_back(Vector2(float(pts[k].x + nx * half_w), float(pts[k].y + ny * half_w)));
                uvs.push_back(Vector2(float(cum_len[k] / std::max(1.0, st.hex_size)), 1.0f));
                uv2s.push_back(Vector2(float(nx), float(ny)));
                colors.push_back(col);

                if (k + 1 < pts.size()) {
                    const int32_t v0 = base_vert + int32_t(k * 2);
                    indices.push_back(v0);
                    indices.push_back(v0 + 1);
                    indices.push_back(v0 + 2);
                    indices.push_back(v0 + 1);
                    indices.push_back(v0 + 3);
                    indices.push_back(v0 + 2);
                }
            }

            // Emit compact bridge descriptor strictly spanning dry banks (bank_a -> bank_b)
            if (pe.has_river && pe.has_banks) {
                const double bdx = pe.bank_bx - pe.bank_ax;
                const double bdy = pe.bank_by - pe.bank_ay;
                const double blen = std::hypot(bdx, bdy);
                if (blen > st.hex_size * 0.06) {
                    const float bx = float(0.5 * (pe.bank_ax + pe.bank_bx));
                    const float by = float(0.5 * (pe.bank_ay + pe.bank_by));
                    const float ux = float(bdx / blen);
                    const float uy = float(bdy / blen);
                    const float bhl = float(blen * 0.5 + st.hex_size * 0.03);
                    const float bhw = float(std::max(half_w * 1.45, st.hex_size * 0.045));
                    bridges.push_back(bx);
                    bridges.push_back(by);
                    bridges.push_back(ux);
                    bridges.push_back(uy);
                    bridges.push_back(bhl);
                    bridges.push_back(bhw);
                    bridges.push_back(era_norm);
                    bridges.push_back(cell_u_norm);
                    ++bridge_count;
                }
            }
        }
    }

    const auto t1 = std::chrono::steady_clock::now();
    st.last_rebuild_usec = std::chrono::duration_cast<std::chrono::microseconds>(t1 - t0).count();
    st.last_edge_count = edge_count;
    st.last_bridge_count = bridge_count;
    st.last_vertex_count = int32_t(vertices.size());
    st.topology_dirty = false;
    st.mesh_dirty = false;

    out["ok"] = true;
    out["changed"] = true;
    out["vertices"] = vertices;
    out["uvs"] = uvs;
    out["uv2s"] = uv2s;
    out["colors"] = colors;
    out["indices"] = indices;
    out["bridges"] = bridges;
    out["edge_count"] = edge_count;
    out["bridge_count"] = bridge_count;
    out["vertex_count"] = st.last_vertex_count;
    out["rebuild_usec"] = st.last_rebuild_usec;
    return out;
}

Dictionary NativeRoadNetworkCache::diagnostics() const {
    const RoadNetworkCacheState &st = *_state;
    Dictionary d;
    d["configured"] = st.configured;
    d["precomputed_edges"] = int64_t(st.edges.size());
    d["edge_count"] = st.last_edge_count;
    d["bridge_count"] = st.last_bridge_count;
    d["vertex_count"] = st.last_vertex_count;
    d["rebuild_usec"] = st.last_rebuild_usec;
    d["curve_cache_size"] = int64_t(st.curve_cache.size());
    d["cache_hits"] = st.cache_hits;
    d["cache_misses"] = st.cache_misses;
    return d;
}

void NativeRoadNetworkCache::_bind_methods() {
    ClassDB::bind_method(D_METHOD("configure", "config"), &NativeRoadNetworkCache::configure);
    ClassDB::bind_method(D_METHOD("update_settlements", "cells", "tiers", "eras"),
            &NativeRoadNetworkCache::update_settlements);
    ClassDB::bind_method(D_METHOD("update_trade_flows", "route_offsets", "route_cells", "edge_modes"),
            &NativeRoadNetworkCache::update_trade_flows);
    ClassDB::bind_method(D_METHOD("rebuild_if_dirty"), &NativeRoadNetworkCache::rebuild_if_dirty);
    ClassDB::bind_method(D_METHOD("diagnostics"), &NativeRoadNetworkCache::diagnostics);
    ClassDB::bind_method(D_METHOD("clear"), &NativeRoadNetworkCache::clear);
}

} // namespace pk
