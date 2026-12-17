// Terrain crossing, local routing and smoothing inside the road cache anonymous namespace.

CrossingEval evaluate_crossing(const TerrainField &tf, double ax, double ay,
        double mx, double my, double bx, double by, double slope_step) {
    CrossingEval out;
    constexpr int kSamples = 18;
    Vec2d pts[kSamples + 1];
    int wet_count = 0;
    int first_wet = -1;
    int last_wet = -1;
    double slope_sum = 0.0;
    double max_lh = 0.0;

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
        const double lh = tf.sample_land_height(x, y);
        if (lh > max_lh) max_lh = lh;
    }

    const double approx_len = std::hypot(mx - ax, my - ay) + std::hypot(bx - mx, by - my);
    out.wet_len = (double(wet_count) / double(kSamples)) * approx_len;
    out.slope_avg = slope_sum / double(kSamples + 1);
    out.max_land_height = max_lh;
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
    const double step = std::max(2.0, hex_size * 0.24);
    const double pad = hex_size * 0.95;
    const double min_x = std::min(x0, x1) - pad;
    const double max_x = std::max(x0, x1) + pad;
    const double min_y = std::min(y0, y1) - pad;
    const double max_y = std::max(y0, y1) + pad;
    const int gw = std::max(3, std::min(36, int(std::ceil((max_x - min_x) / step)) + 1));
    const int gh = std::max(3, std::min(36, int(std::ceil((max_y - min_y) / step)) + 1));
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

    // Pre-sample terrain grid once per A* call instead of sampling up to 8x per cell.
    std::vector<float> grid_lh(static_cast<size_t>(total), 0.15f);
    std::vector<float> grid_pen(static_cast<size_t>(total), 0.0f);
    for (int gy = 0; gy < gh; ++gy) {
        const double wy = min_y + double(gy) * dy_grid;
        for (int gx = 0; gx < gw; ++gx) {
            const double wx = min_x + double(gx) * dx_grid;
            const int idx = gy * gw + gx;
            const double lh = tf.sample_land_height(wx, wy);
            grid_lh[static_cast<size_t>(idx)] = float(lh);

            double water_pen = 0.0;
            if (idx != e_idx && idx != s_idx) {
                if (tf.is_lake_or_sea(wx, wy)) {
                    water_pen = 110.0;
                } else if (tf.is_river(wx, wy)) {
                    water_pen = 80.0;
                } else if (tf.has_flow() && tf.sample_flow(wx, wy) >= tf.river_threshold * 0.72) {
                    water_pen = 1.6;
                } else if (tf.has_water() && tf.sample_water(wx, wy) >= 0.025) {
                    water_pen = 2.4;
                }
            }
            const double sl = tf.sample_slope(wx, wy, step);
            const double elev_pen = std::max(0.0, lh - 0.30) * 14.0 + std::max(0.0, lh - 0.55) * 38.0;
            const double slope_pen = sl * sl * 1.6;
            grid_pen[static_cast<size_t>(idx)] = float(elev_pen + slope_pen + water_pen);
        }
    }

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
        const double lh0 = double(grid_lh[static_cast<size_t>(cur)]);

        for (int k = 0; k < 8; ++k) {
            const int nx = cx + kDx[k];
            const int ny = cy + kDy[k];
            if (nx < 0 || nx >= gw || ny < 0 || ny >= gh) continue;
            const int n_idx = ny * gw + nx;
            if (closed[static_cast<size_t>(n_idx)]) continue;

            const double dh = std::fabs(double(grid_lh[static_cast<size_t>(n_idx)]) - lh0);
            const double climb_pen = dh * 24.0 + dh * dh * 160.0;
            const double ng = g_cost[static_cast<size_t>(cur)] +
                    kDd[k] * (1.0 + climb_pen + double(grid_pen[static_cast<size_t>(n_idx)]));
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

void smooth_chain_junctions(const TerrainField &tf, std::vector<Vec2d> &pts,
        const std::vector<uint8_t> &pinned, int passes) {
    if (pts.size() < 4) return;
    std::vector<Vec2d> tmp = pts;
    for (int p = 0; p < passes; ++p) {
        for (size_t i = 1; i + 1 < pts.size(); ++i) {
            if (pinned[i]) {
                tmp[i] = pts[i];
                continue;
            }
            const Vec2d cand{
                pts[i - 1].x * 0.25 + pts[i].x * 0.50 + pts[i + 1].x * 0.25,
                pts[i - 1].y * 0.25 + pts[i].y * 0.50 + pts[i + 1].y * 0.25
            };
            tmp[i] = tf.is_wet(cand.x, cand.y) ? pts[i] : cand;
        }
        pts.swap(tmp);
    }
}
