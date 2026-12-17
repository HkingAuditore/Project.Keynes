// Terrain-adapted contour-following roads, era-styled cross-river bridges
// (Form::kBridge = 20 in bodies so bridges cast shadows over water), and dry
// tangential waterfront promenades for coastal/river towns.

void emit_roads_and_bridges(int32_t cell, double cx, double cy, double home_x, double home_y,
        double inradius, double hex_size, double plaza_r, double road_hw, double unit,
        const Settlement &st, const std::vector<StreetArm> &arms,
        const TerrainSampler &terrain, double river_threshold, float style,
        int layout_seed, std::vector<GroundInstance> &grounds,
        std::vector<BodyInstance> &bodies, int &bridge_total) {
    const int64_t civic_imp = std::numeric_limits<int64_t>::max() / 2;
    const int64_t bridge_imp = (int64_t(1) << 47);
    const int bridge_mat = st.era <= 2 ? kShingle : (st.era <= 6 ? kStone : kConcrete);
    int road_seq = 0;
    int bridge_seq = 0;

    auto push_road_piece = [&](double x0, double y0, double x1, double y1,
            double hw, double bend, bool is_exit_piece) {
        const double dx = x1 - x0;
        const double dy = y1 - y0;
        const double len = std::hypot(dx, dy);
        if (len < 0.45 * unit) return;
        GroundInstance r;
        r.importance = civic_imp - 1 - road_seq;
        r.cell = cell;
        r.order = -20 + (road_seq % 18);
        r.px = float(0.5 * (x0 + x1));
        r.py = float(0.5 * (y0 + y1));
        r.ax = float(dx / len);
        r.ay = float(dy / len);
        r.hl = float(len * 0.5 + (is_exit_piece ? hw * 0.65 : hw * 0.45));
        r.hw = float(hw);
        r.kind = kRoad;
        r.param = float(st.wealth);
        r.flag = is_exit_piece ? 1.0f : 0.0f;
        r.aux_b = float(0.5 + clampd(bend, -1.0, 1.0) * 0.5);
        r.style = style;
        r.seed = float(stable_hash(cell, road_seq, 0, 78, layout_seed) & 0xffffU) / 65535.0f;
        grounds.push_back(r);
        ++road_seq;
    };

    auto emit_segment = [&](double x0, double y0, double x1, double y1,
            double hw, double bend, bool is_exit_seg, bool is_cross_hex_seg) {
        const double dx = x1 - x0;
        const double dy = y1 - y0;
        const double len = std::hypot(dx, dy);
        if (len < 0.5 * unit) return;
        const double ux = dx / len;
        const double uy = dy / len;
        constexpr int kSteps = 16;
        int end_step = kSteps;
        if (terrain.has_water) {
            for (int s = 1; s < kSteps; ++s) {
                const double t = (double(s) + 0.5) / double(kSteps);
                if (terrain.is_wet_coast(x0 + dx * t, y0 + dy * t)) {
                    end_step = s;
                    break;
                }
            }
            if (end_step <= 1) return;
        }
        if (!terrain.has_flow) {
            const double t_end = double(end_step) / double(kSteps);
            push_road_piece(x0, y0, x0 + dx * t_end, y0 + dy * t_end, hw, bend,
                    is_exit_seg && end_step == kSteps);
            return;
        }
        const double bridge_thresh = river_threshold * 0.85;
        int cursor = 0;
        bool had_bridge = false;
        for (int s = 0; s < end_step; ) {
            const double ts = (double(s) + 0.5) / double(kSteps);
            const double sx = x0 + dx * ts;
            const double sy = y0 + dy * ts;
            if (terrain.sample_flow(sx, sy) < bridge_thresh) {
                ++s;
                continue;
            }
            const int r0 = s;
            while (s < end_step) {
                const double te = (double(s) + 0.5) / double(kSteps);
                if (terrain.sample_flow(x0 + dx * te, y0 + dy * te) < bridge_thresh) break;
                ++s;
            }
            const int r1 = s;
            const double t0 = double(r0) / double(kSteps);
            const double t1 = double(r1) / double(kSteps);
            const double wet_len = (t1 - t0) * len;
            if (r0 > cursor) {
                const double tc = double(cursor) / double(kSteps);
                push_road_piece(x0 + dx * tc, y0 + dy * tc, x0 + dx * t0, y0 + dy * t0,
                        hw, 0.0, false);
            }
            // Do not build an awkward longitudinal causeway or wide-river bridge inside
            // local settlement streets; stop cleanly at the bank (major river crossings
            // are planned globally by NativeRoadNetworkCache).
            if (wet_len > inradius * 0.40) {
                cursor = end_step;
                break;
            }
            const double tmid = 0.5 * (t0 + t1);
            const double bx = x0 + dx * tmid;
            const double by = y0 + dy * tmid;
            double bhl = std::min(len * 0.52, 0.5 * wet_len + 0.72 * unit);
            const double bhw = hw * 1.48;
            while (bhl > 0.75 * unit && !body_fits_in_hex(bx, by, bhl, bhw, home_x, home_y, hex_size)) {
                bhl *= 0.85;
            }
            if (body_fits_in_hex(bx, by, bhl, bhw, home_x, home_y, hex_size)) {
                BodyInstance br;
                br.importance = bridge_imp - bridge_seq;
                br.cell = cell;
                br.order = 460 + bridge_seq;
                br.px = float(bx);
                br.py = float(by);
                br.ax = float(ux);
                br.ay = float(uy);
                br.hl = float(bhl);
                br.hw = float(bhw);
                br.he = float(0.24 * unit);
                br.hr = float(0.36 * unit);
                br.form = kBridge;
                br.material = bridge_mat;
                br.style = style;
                br.seed = float(stable_hash(cell, bridge_seq, 0, 389, layout_seed) & 0xffffU) / 65535.0f;
                bodies.push_back(br);
                ++bridge_seq;
                ++bridge_total;
                had_bridge = true;
            }
            cursor = r1;
        }
        if (cursor < end_step) {
            const double tc = double(cursor) / double(kSteps);
            const double te = double(end_step) / double(kSteps);
            push_road_piece(x0 + dx * tc, y0 + dy * tc, x0 + dx * te, y0 + dy * te,
                    hw, had_bridge ? 0.0 : bend, is_exit_seg && end_step == kSteps);
        }
    };

    const bool can_contour = terrain.has_height || terrain.has_water;
    const bool modern_flat = st.era >= 7 && st.tier >= 4 &&
            (!terrain.has_height || terrain.sample_slope(cx, cy) < 0.22);

    for (size_t k = 0; k < arms.size(); ++k) {
        const StreetArm &arm = arms[k];
        // Network streets and their bridges are already drawn by the ribbon layer.
        if (st.band == kStoneAge || arm.frontage != nullptr || arm.reach <= 0.0) continue;
        // Keep local settlement streets bounded to the actual built frontage footprint
        // plus a short town-edge stub. Neighbor-mask fallback arms instead reach the
        // hex edge so their decals meet the published network when it appears.
        const double length = std::min(arm.target_len, arm.reach + 0.45 * unit);
        if (length <= plaza_r) continue;
        const bool exit = arm.is_exit;
        const double ex = cx + arm.ux * length;
        const double ey = cy + arm.uy * length;
        const double hw = road_hw;

        if (can_contour && !modern_flat && length > 3.6 * unit) {
            const double mid_x = 0.5 * (cx + ex);
            const double mid_y = 0.5 * (cy + ey);
            const double h_avg = 0.5 * (terrain.sample_height(cx, cy) + terrain.sample_height(ex, ey));
            static const double kOffs[5] = {-0.22, -0.11, 0.0, 0.11, 0.22};
            double best_cost = 1.0e9;
            double best_off = 0.0;
            for (double of : kOffs) {
                const double mx = mid_x - arm.uy * (of * length);
                const double my = mid_y + arm.ux * (of * length);
                if (!inside_hex(mx - home_x, my - home_y, inradius * 0.90)) continue;
                double cost = std::fabs(of) * 0.65;
                if (terrain.is_wet_coast(mx, my)) cost += 10.0;
                if (terrain.has_height) {
                    cost += terrain.sample_slope(mx, my) * 3.0 +
                            std::fabs(terrain.sample_height(mx, my) - h_avg) * 4.5;
                }
                if (cost < best_cost) {
                    best_cost = cost;
                    best_off = of;
                }
            }
            if (std::fabs(best_off) > 0.05) {
                const double mx = mid_x - arm.uy * (best_off * length);
                const double my = mid_y + arm.ux * (best_off * length);
                emit_segment(cx, cy, mx, my, hw, arm.bend * 0.35, false, arm.is_cross_hex);
                emit_segment(mx, my, ex, ey, hw, arm.bend * 0.25, exit, arm.is_cross_hex);
                continue;
            }
        }
        emit_segment(cx, cy, ex, ey, hw, arm.bend, exit, arm.is_cross_hex);
    }

    // Dry tangential waterfront promenade hugging the local shoreline or riverbank.
    if (st.tier >= 2 && st.band > kStoneAge && (terrain.has_water || terrain.has_flow)) {
        double best_r = inradius;
        double w_nx = 0.0, w_ny = 0.0;
        bool found_water = false;
        for (int p = 0; p < 12; ++p) {
            const double ang = kTau * double(p) / 12.0;
            const double dx = std::cos(ang);
            const double dy = std::sin(ang);
            for (int s = 2; s <= 10; ++s) {
                const double r = inradius * 0.82 * double(s) / 10.0;
                const double px = cx + dx * r;
                const double py = cy + dy * r;
                if (!inside_hex(px - home_x, py - home_y, inradius * 0.90)) break;
                if (terrain.is_water_or_river(px, py, river_threshold)) {
                    if (r < best_r && r > plaza_r + 1.1 * unit) {
                        best_r = r;
                        w_nx = dx;
                        w_ny = dy;
                        found_water = true;
                    }
                    break;
                }
            }
        }
        if (found_water) {
            const double prom_r = std::max(plaza_r + 0.5 * unit, best_r - 1.15 * unit);
            const double px = cx + w_nx * prom_r;
            const double py = cy + w_ny * prom_r;
            const double tx = -w_ny;
            const double ty = w_nx;
            const double span = std::min(inradius * 0.44, (2.2 + 0.28 * double(st.tier)) * unit);
            const double x0 = px - tx * span;
            const double y0 = py - ty * span;
            const double x1 = px + tx * span;
            const double y1 = py + ty * span;
            if (inside_hex(x0 - home_x, y0 - home_y, inradius * 0.90) &&
                    inside_hex(x1 - home_x, y1 - home_y, inradius * 0.90) &&
                    !terrain.is_water_or_river(px, py, river_threshold)) {
                emit_segment(x0, y0, x1, y1, road_hw * 0.82, 0.0, false, false);
            }
        }
    }
}
