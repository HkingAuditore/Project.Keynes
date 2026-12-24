// Urban fabric helpers:
//   - Hard in-hex body footprint invariant (strictly <= hex_size * 0.995)
//   - Water-aware underlay ground mats (kUrbanMat) & per-lot parcel pads (kParcel)
//   - Watabou curved rural roads + MFCG radial/wedge/orthogonal urban streets
//   - Contour-following segmented roads, waterfront promenades & cross-river bridges
//   - Shoreline-snapped coastal quays (kQuay) & cliff/water-safe city walls/gates

bool body_fits_in_hex(double px, double py, double hl, double hw,
        double home_x, double home_y, double hex_size) {
    const double dist = std::hypot(px - home_x, py - home_y);
    const double rad = std::hypot(hl, hw);
    return dist + rad <= hex_size * 0.995;
}

struct StreetArm {
    double ux = 1.0, uy = 0.0;
    double reach = 0.0;
    double target_len = 0.0;
    double bend = 0.0;        // signed parabolic curve in [-0.75, 0.75]
    int dir_index = -1;       // 0..5 if snapped to a cross-hex edge midpoint, else -1
    bool is_exit = false;
    bool is_cross_hex = false;
    const FrontageRoad *frontage = nullptr;
};

// Sample the center and tangent at the same arc length used by the lot cursor.
bool frontage_frame(const FrontageRoad &road, double distance,
        double &x, double &y, double &ux, double &uy) {
    const auto &points = road.points;
    const auto end = std::lower_bound(points.begin() + 1, points.end(), distance,
            [](const FrontagePoint &p, double d) { return p.distance < d; });
    if (end == points.end()) return false;
    const auto &start = *(end - 1);
    const double length = end->distance - start.distance;
    ux = (end->x - start.x) / length;
    uy = (end->y - start.y) / length;
    x = start.x + ux * (distance - start.distance);
    y = start.y + uy * (distance - start.distance);
    return true;
}

struct BlockSubSlot {
    double ox = 0.0, oy = 0.0;
    double ux = 1.0, uy = 0.0;
    double vx = 0.0, vy = 1.0;
    double key = 0.0;
    bool merged = false; // Weber lot-merge skip flag for larger compounds
    bool used = false;
};

// Emit multi-lobe organic urban underlay mat (kUrbanMat) below everything else,
// automatically shrinking lobes away from coastal water / river pixels so even
// Web low-tier (without shader water-clip) stays grounded on dry land.
void emit_urban_underlay(int32_t cell, double cx, double cy, double home_x, double home_y,
        double inradius, double unit, const Settlement &st, const TerrainSampler &terrain,
        double river_threshold, float style, int layout_seed,
        std::vector<GroundInstance> &grounds) {
    if (st.tier < 1 && st.band == kStoneAge) return;
    Rng rng(stable_hash(cell, 0, 0, 301, layout_seed));
    double base_r = std::min(inradius * 0.90,
            (3.8 + 1.48 * double(st.tier) + (st.band >= kIndustrial ? 1.1 : 0.0)) * unit);
    if (terrain.has_water || terrain.has_height) {
        // Shrink underlay cleanly away from coastal water pixels and steep cliffs.
        double clear_r = base_r;
        for (int p = 0; p < 8; ++p) {
            const double a = kTau * double(p) / 8.0;
            const double dx = std::cos(a);
            const double dy = std::sin(a);
            for (int step = 1; step <= 6; ++step) {
                const double r = base_r * double(step) / 6.0;
                const double px = cx + dx * r;
                const double py = cy + dy * r;
                if (terrain.is_wet_coast(px, py) || terrain.is_steep_cliff(px, py, 0.58)) {
                    clear_r = std::min(clear_r, r * 0.90);
                    break;
                }
            }
        }
        base_r = std::max(clear_r, std::min(base_r, 2.2 * unit));
    }
    const float region_aux = (float(st.region_style) + 0.5f) / 16.0f;
    // Keep underlay lobes bounded (1..2) to avoid 4x full-hex transparent overdraw.
    const int lobes = st.tier >= 5 ? 2 : 1;
    const int64_t underlay_imp = std::numeric_limits<int64_t>::max() / 2 + 16;
    for (int k = 0; k < lobes; ++k) {
        const double ang = rng.range(0.0, kTau);
        const double off = k == 0 ? 0.0 : rng.range(0.16, 0.34) * base_r;
        double lx = cx + std::cos(ang) * off;
        double ly = cy + std::sin(ang) * off;
        const double dist = std::hypot(lx - home_x, ly - home_y);
        if (dist > inradius * 0.38) {
            const double pull = (inradius * 0.38) / dist;
            lx = home_x + (lx - home_x) * pull;
            ly = home_y + (ly - home_y) * pull;
        }
        if (k > 0 && (terrain.is_water_or_river(lx, ly, river_threshold) ||
                terrain.is_steep_cliff(lx, ly, 0.58))) continue;
        const double rx = base_r * (k == 0 ? 1.0 : rng.range(0.68, 0.86));
        const double ry = rx * rng.range(0.76, 0.94);
        GroundInstance mat;
        mat.importance = underlay_imp - k;
        mat.cell = cell;
        mat.order = -120 + k; // Drawn first, beneath plazas, parcels, and roads
        mat.px = float(lx);
        mat.py = float(ly);
        mat.ax = float(std::cos(ang));
        mat.ay = float(std::sin(ang));
        mat.hl = float(rx);
        mat.hw = float(ry);
        mat.kind = kUrbanMat;
        mat.param = float(st.wealth);
        mat.flag = float(st.tier) / 7.0f;
        mat.aux_b = region_aux;
        mat.style = style;
        mat.seed = float(stable_hash(cell, k, 0, 302, layout_seed) & 0xffffU) / 65535.0f;
        grounds.push_back(mat);
    }
}

// Emit a subtle paved/compacted parcel pad (kParcel) under a placed urban lot.
void emit_lot_parcel(int32_t cell, int slot_order, int64_t slot_importance,
        const Obb &bounds, const Settlement &st, float slot_style, float seed,
        std::vector<GroundInstance> &grounds) {
    if (st.band == kStoneAge || st.tier < 2) return;
    GroundInstance pad;
    pad.importance = slot_importance;
    pad.cell = cell;
    pad.order = -60 + (slot_order % 40);
    pad.px = float(bounds.cx);
    pad.py = float(bounds.cy);
    pad.ax = float(bounds.ax);
    pad.ay = float(bounds.ay);
    pad.hl = float(bounds.hx * 1.14);
    pad.hw = float(bounds.hy * 1.14);
    pad.kind = kParcel;
    pad.param = float(st.wealth);
    pad.flag = st.band >= kIndustrial ? 1.0f : 0.0f;
    pad.aux_b = (float(st.region_style) + 0.5f) / 16.0f;
    pad.style = slot_style;
    pad.seed = std::fmod(seed + 0.271828f, 1.0f);
    grounds.push_back(pad);
}

// Emitted road geometry takes precedence over approximate neighbor bearings.
// Supplement the actual approaches with local contour-aligned side streets.
void build_street_skeleton(const Settlement &st, double cx, double cy,
        double home_x, double home_y, double inradius, double theta0,
        const TerrainSampler &terrain, Rng &plan, const CellRoads &roads, std::vector<StreetArm> &arms) {
    arms.clear();
    for (const FrontageRoad &road : roads) {
        StreetArm a;
        a.frontage = &road;
        a.target_len = road.points.back().distance;
        double x, y;
        frontage_frame(road, std::min(inradius * 0.3, a.target_len), x, y, a.ux, a.uy);
        arms.push_back(a);
    }
    // Reserve the same route candidates at every tier. Only branches with
    // actual occupied frontage are drawn, in order of development.
    double gx = 0.0, gy = 0.0;
    const bool has_local_grad = terrain.sample_grad(cx, cy, inradius * 0.18, gx, gy);
    const double local_slope = terrain.has_height ? terrain.sample_slope(cx, cy) : st.slope;
    const bool steep = local_slope > 0.28 || st.slope > 0.35;
    const double contour_ang = has_local_grad
            ? std::atan2(gx, -gy)
            : (st.slope_angle + kPi * 0.5);
    constexpr int max_local_arms = 5;
    for (int d = 0; roads.empty() && d < 6 && int(arms.size()) < max_local_arms; ++d) {
        if ((st.neighbor_mask & (1U << d)) == 0) continue;
        if (st.coast_mask & (1U << d)) continue;
        const double ex = home_x + kHexDirX[d] * inradius;
        const double ey = home_y + kHexDirY[d] * inradius;
        if (terrain.is_wet_coast(ex, ey)) continue;
        const double dx = ex - cx;
        const double dy = ey - cy;
        const double len = std::hypot(dx, dy);
        if (len < 1.0e-4) continue;
        const double ux = dx / len;
        const double uy = dy / len;
        bool too_close = false;
        for (const StreetArm &prev : arms) {
            if (ux * prev.ux + uy * prev.uy > 0.72) {
                too_close = true;
                break;
            }
        }
        if (too_close) continue;
        StreetArm a;
        a.ux = ux;
        a.uy = uy;
        // Without explicit road_geometry this arm is the fallback road to the
        // populated neighbor. Keep its full edge-to-edge span; when the road
        // network is published, build_street_skeleton uses FrontageRoads
        // instead and the Ribbon layer owns the inter-hex connector.
        a.target_len = len;
        a.reach = a.target_len;
        a.dir_index = d;
        a.is_exit = true;
        a.is_cross_hex = true;
        a.bend = plan.range(-0.28, 0.28);
        arms.push_back(a);
    }

    // Continue the first approach through the square, then open side streets.
    const double base_ang = steep ? contour_ang : theta0;
    for (int slot = 0; int(arms.size()) < max_local_arms && slot < 12; ++slot) {
        const double cand_ang = arms.size() == 1 && slot < 2
                ? std::atan2(-arms[0].uy, -arms[0].ux) + plan.range(-0.19, 0.19)
                : base_ang + double(slot) * 2.399963229728653 + plan.range(-0.16, 0.16);
        const double ux = std::cos(cand_ang);
        const double uy = std::sin(cand_ang);
        bool conflict = false;
        for (int d = 0; d < 6; ++d) {
            if ((st.coast_mask & (1U << d)) &&
                    (ux * kHexDirX[d] + uy * kHexDirY[d]) > 0.82) {
                conflict = true;
                break;
            }
        }
        if (!conflict && terrain.has_water) {
            const double probe_r = inradius * 0.45;
            if (terrain.is_wet_coast(cx + ux * probe_r, cy + uy * probe_r)) {
                conflict = true;
            }
        }
        for (const StreetArm &ex : arms) {
            if (ux * ex.ux + uy * ex.uy > 0.80) {
                conflict = true;
                break;
            }
        }
        if (conflict) continue;
        StreetArm a;
        a.ux = ux;
        a.uy = uy;
        a.target_len = std::min(ray_hex_exit(cx - home_x, cy - home_y, ux, uy, inradius) * 0.68,
                inradius * 0.66);
        a.is_exit = false;
        a.bend = plan.range(-0.32, 0.32);
        arms.push_back(a);
    }

    // Single-hex islands (coast_mask == 0x3F, where every angle is within 30 deg
    // of a hex direction, cos(30 deg) = 0.866 > 0.82) or narrow coastal spits
    // can reject all 12 candidates above. Keep a short fallback pair along
    // base_ang so frontage placement never sees an empty skeleton and buildings
    // can still occupy the dry interior (each building is still wet-checked).
    if (arms.empty()) {
        for (int k = 0; k < 2; ++k) {
            const double cand_ang = base_ang + double(k) * kPi;
            const double ux = std::cos(cand_ang);
            const double uy = std::sin(cand_ang);
            StreetArm a;
            a.ux = ux;
            a.uy = uy;
            a.target_len = std::min(
                    ray_hex_exit(cx - home_x, cy - home_y, ux, uy, inradius) * 0.55,
                    inradius * 0.55);
            a.is_exit = false;
            a.bend = 0.0;
            arms.push_back(a);
        }
    }
}

bool overlaps_plots(const Obb &box, const std::vector<Obb> &blockers, size_t first_plot) {
    for (size_t i = first_plot; i < blockers.size(); ++i) {
        if (obb_overlap(box, blockers[i], 0.0)) return true;
    }
    return false;
}

// Emit coastal waterfront quays & promenades. When pixel-exact water_depth / biome
// data is available, ray-march to snap directly onto the real curved shoreline and
// align tangentially to the local water edge.
void emit_coastal_quays(int32_t cell, double cx, double cy, double home_x, double home_y,
        double inradius, double hex_limit, double unit, const Settlement &st,
        const TerrainSampler &terrain, float style, int layout_seed,
        size_t first_plot, std::vector<Obb> &blockers, std::vector<GroundInstance> &grounds) {
    if (st.tier < 2 || st.band == kStoneAge) return;
    if (st.coast_mask == 0 && !terrain.has_water) return;
    int emitted = 0;
    const int max_quays = 2;
    const int64_t quay_imp = std::numeric_limits<int64_t>::max() / 2 - 20;
    const double qhl = std::min(inradius * 0.40, 4.0 * unit);
    const double qhw = 0.88 * unit;

    for (int d = 0; d < 6 && emitted < max_quays; ++d) {
        const bool mask_hit = (st.coast_mask & (1U << d)) != 0;
        const double nx = kHexDirX[d];
        const double ny = kHexDirY[d];
        double tx = -ny;
        double ty = nx;
        double qx = home_x + nx * (inradius * 0.78);
        double qy = home_y + ny * (inradius * 0.78);

        if (terrain.has_water) {
            // Ray-march from core toward hex edge d to find exact dry->wet transition.
            const double max_r = ray_hex_exit(cx - home_x, cy - home_y, nx, ny, hex_limit * 0.96);
            double hit_r = -1.0;
            for (int step = 2; step <= 14; ++step) {
                const double r = max_r * double(step) / 14.0;
                if (terrain.is_wet_coast(cx + nx * r, cy + ny * r)) {
                    hit_r = r;
                    break;
                }
            }
            if (hit_r < 0.0) {
                if (!mask_hit) continue;
                // Water lies just beyond the hex edge: fall back to edge-aligned quay.
            } else {
                qx = cx + nx * std::max(0.5 * unit, hit_r - qhw * 0.35);
                qy = cy + ny * std::max(0.5 * unit, hit_r - qhw * 0.35);
                // Estimate local shoreline tangent using 2 flanking ray probes.
                const double flank = 2.0 * unit;
                auto probe_shore = [&](double sx, double sy) -> double {
                    for (int s = 1; s <= 14; ++s) {
                        const double r = max_r * double(s) / 14.0;
                        if (terrain.is_wet_coast(sx + nx * r, sy + ny * r)) return r;
                    }
                    return hit_r;
                };
                const double r_pos = probe_shore(cx + tx * flank, cy + ty * flank);
                const double r_neg = probe_shore(cx - tx * flank, cy - ty * flank);
                const double tdx = 2.0 * flank * tx + (r_pos - r_neg) * nx;
                const double tdy = 2.0 * flank * ty + (r_pos - r_neg) * ny;
                const double tlen = std::hypot(tdx, tdy);
                if (tlen > 1.0e-4) {
                    tx = tdx / tlen;
                    ty = tdy / tlen;
                }
            }
        } else if (!mask_hit) {
            continue;
        }

        if (!inside_hex(qx - home_x, qy - home_y, hex_limit * 0.96)) continue;
        Obb qbox{qx, qy, tx, ty, qhl, qhw};
        if (overlaps_plots(qbox, blockers, first_plot)) continue;
        blockers.push_back(qbox);
        GroundInstance gi;
        gi.importance = quay_imp - emitted;
        gi.cell = cell;
        gi.order = -14 + emitted;
        gi.px = float(qx);
        gi.py = float(qy);
        gi.ax = float(tx);
        gi.ay = float(ty);
        gi.hl = float(qhl);
        gi.hw = float(qhw);
        gi.kind = kQuay;
        gi.param = float(st.wealth);
        gi.flag = st.band >= kIndustrial ? 1.0f : 0.0f;
        gi.aux_b = (float(st.region_style) + 0.5f) / 16.0f;
        gi.style = style;
        gi.seed = float(stable_hash(cell, d, 0, 319, layout_seed) & 0xffffU) / 65535.0f;
        grounds.push_back(gi);
        ++emitted;
    }
}

// Intersect the actual centerline with one polygon side. Use a half-open
// interval so a road hitting a corner never spawns a gate on both sides.
bool frontage_gate(const FrontageRoad &road, double x0, double y0, double ux, double uy,
        double wall_length, double &x, double &y, double &gate_ux, double &gate_uy) {
    for (size_t i = 1; i < road.points.size(); ++i) {
        const auto &a = road.points[i - 1];
        const auto &b = road.points[i];
        const double dx = b.x - a.x, dy = b.y - a.y;
        const double cross = dx * uy - dy * ux;
        if (std::fabs(cross) < 1.0e-8) continue;
        const double t = ((x0 - a.x) * uy - (y0 - a.y) * ux) / cross;
        if (t < 0.0 || t > 1.0) continue;
        const double hit_x = a.x + dx * t;
        const double hit_y = a.y + dy * t;
        const double along = (hit_x - x0) * ux + (hit_y - y0) * uy;
        if (along < 0.0 || along >= wall_length) continue;
        x = hit_x;
        y = hit_y;
        gate_ux = -dy / (b.distance - a.distance);
        gate_uy = dx / (b.distance - a.distance);
        return true;
    }
    return false;
}

// Emit historical polygonal fortification walls & twin-tower gatehouses around
// Fortifications enter at classical tier 4 and remain as the historic shell
// while the city grows. Geometry is reserved at the maximum extent from the
// first appearance so later lots cannot move when walls are added or retained.
void emit_city_walls_and_gates(int32_t cell, double cx, double cy,
        double home_x, double home_y, double inradius, double hex_size, double unit,
        const Settlement &st, const std::vector<StreetArm> &arms,
        const TerrainSampler &terrain, double river_threshold,
        float style, int layout_seed, size_t first_plot,
        std::vector<Obb> &blockers, std::vector<BodyInstance> &bodies) {
    if (st.era < 2 || st.tier < 4) return;
    const double wall_r = std::min(inradius * 0.64, 8.4 * unit);
    if (wall_r < 3.6 * unit) return;
    const int sides = 8;
    Rng rng(stable_hash(cell, 0, 0, 341, layout_seed));
    const double rot = rng.range(0.0, kTau / double(sides));
    const double wall_hw = 0.34 * unit;
    const double wall_h = (st.era >= 4 ? 1.25 : 1.00) * unit;
    const int wall_mat = st.region_style == kRegArid ? kEarth : (st.era >= 5 ? kBrick : kStone);
    const int64_t wall_imp = (int64_t(1) << 46);

    for (int s = 0; s < sides; ++s) {
        const double a0 = rot + kTau * double(s) / double(sides);
        const double a1 = rot + kTau * double(s + 1) / double(sides);
        const double x0 = cx + std::cos(a0) * wall_r;
        const double y0 = cy + std::sin(a0) * wall_r;
        const double x1 = cx + std::cos(a1) * wall_r;
        const double y1 = cy + std::sin(a1) * wall_r;
        const double mx = 0.5 * (x0 + x1);
        const double my = 0.5 * (y0 + y1);
        const double seg_len = std::hypot(x1 - x0, y1 - y0);
        if (seg_len < 0.8 * unit) continue;
        const double ux = (x1 - x0) / seg_len;
        const double uy = (y1 - y0) / seg_len;
        const double out_x = std::cos(0.5 * (a0 + a1));
        const double out_y = std::sin(0.5 * (a0 + a1));

        bool on_coast = false;
        for (int d = 0; d < 6; ++d) {
            if ((st.coast_mask & (1U << d)) && (out_x * kHexDirX[d] + out_y * kHexDirY[d]) > 0.72) {
                on_coast = true;
                break;
            }
        }
        if (on_coast) continue;

        if (terrain.is_water_or_river(mx, my, river_threshold) ||
                terrain.is_water_or_river(x0, y0, river_threshold) ||
                terrain.is_water_or_river(x1, y1, river_threshold) ||
                terrain.is_steep_cliff(mx, my, 0.68)) {
            continue;
        }

        bool has_gate = false;
        double gate_x = mx, gate_y = my, gate_ux = ux, gate_uy = uy, gate_width = 0.0;
        const bool connected = !arms.empty() && arms.front().frontage != nullptr;
        for (const StreetArm &arm : arms) {
            if (arm.frontage != nullptr && frontage_gate(*arm.frontage, x0, y0, ux, uy,
                    seg_len, gate_x, gate_y, gate_ux, gate_uy)) {
                has_gate = true;
                gate_width = arm.frontage->half_width;
                break;
            }
            if (!connected && arm.ux * out_x + arm.uy * out_y > 0.90) {
                has_gate = true;
                break;
            }
        }

        if (has_gate) {
            const double reserved_gate_width = std::max(gate_width, 0.052 * hex_size);
            const double gate_hl = std::max(std::min(seg_len * 0.28, 0.82 * unit),
                    reserved_gate_width * 1.55);
            const double gate_hw = wall_hw * 1.55;
            const Obb gate_box{gate_x, gate_y, gate_ux, gate_uy, gate_hl, gate_hw};
            if (overlaps_plots(gate_box, blockers, first_plot)) continue;
            if (!terrain.is_water_or_river(gate_x, gate_y, river_threshold) &&
                    !terrain.is_steep_cliff(gate_x, gate_y, 0.68) &&
                    body_fits_in_hex(gate_x, gate_y, gate_hl, gate_hw, home_x, home_y, hex_size)) {
                BodyInstance gate;
                gate.importance = wall_imp + 100 - s;
                gate.cell = cell;
                gate.order = 500 + s;
                gate.px = float(gate_x);
                gate.py = float(gate_y);
                gate.ax = float(gate_ux);
                gate.ay = float(gate_uy);
                gate.hl = float(gate_hl);
                gate.hw = float(gate_hw);
                gate.he = float(wall_h * 1.45);
                gate.hr = float(wall_h * 1.95);
                gate.form = kGatehouse;
                gate.material = wall_mat;
                gate.style = style;
                gate.seed = float(stable_hash(cell, s, 1, 342, layout_seed) & 0xffffU) / 65535.0f;
                bodies.push_back(gate);
                blockers.push_back(gate_box);
            }
            continue;
        }

        const double hl = seg_len * 0.47;
        if (!body_fits_in_hex(mx, my, hl, wall_hw, home_x, home_y, hex_size)) continue;
        const Obb wall_box{mx, my, ux, uy, hl, wall_hw};
        if (overlaps_plots(wall_box, blockers, 0)) continue;
        blockers.push_back(wall_box);
        BodyInstance wall;
        wall.importance = wall_imp - s;
        wall.cell = cell;
        wall.order = 520 + s;
        wall.px = float(mx);
        wall.py = float(my);
        wall.ax = float(ux);
        wall.ay = float(uy);
        wall.hl = float(hl);
        wall.hw = float(wall_hw);
        wall.he = float(wall_h);
        wall.hr = float(wall_h);
        wall.form = kWallSeg;
        wall.material = wall_mat;
        wall.style = style;
        wall.seed = float(stable_hash(cell, s, 0, 343, layout_seed) & 0xffffU) / 65535.0f;
        bodies.push_back(wall);
    }
}

// Build depth-2 OBB subdivided wedge interior slots + water/river-safe cross-alleys,
// aligning hillside lots along the local terrain contour tangent.
void build_wedge_block_slots(int32_t cell, double cx, double cy,
        double home_x, double home_y, double inradius, double hex_limit,
        double plaza_r, double road_hw, double unit, const Settlement &st,
        const std::vector<StreetArm> &arms, const TerrainSampler &terrain,
        double river_threshold, int layout_seed,
        std::vector<BlockSubSlot> &out_slots, std::vector<GroundInstance> &alley_decals,
        float style) {
    out_slots.clear();
    if (st.band == kStoneAge || arms.size() < 2) return;

    struct AngArm { double ang; size_t idx; };
    std::vector<AngArm> sorted;
    sorted.reserve(arms.size());
    for (size_t i = 0; i < arms.size(); ++i) {
        sorted.push_back(AngArm{std::atan2(arms[i].uy, arms[i].ux), i});
    }
    std::sort(sorted.begin(), sorted.end(), [](const AngArm &a, const AngArm &b) {
        return a.ang < b.ang;
    });

    Rng rng(stable_hash(cell, 0, 0, 367, layout_seed));
    // Reserve both interior belts from the smallest town onward. Random draws
    // are always consumed, so a later tier or era cannot shift earlier seats.
    const bool modern_grid = st.era >= 7 && st.tier >= 4;
    const int ring_bands = 2;
    const int64_t alley_imp = std::numeric_limits<int64_t>::max() / 2 - 40;
    int alley_seq = 0;

    for (size_t w = 0; w < sorted.size(); ++w) {
        const double a0 = sorted[w].ang;
        const double a1 = (w + 1 < sorted.size()) ? sorted[w + 1].ang : (sorted[0].ang + kTau);
        const double span = a1 - a0;
        if (span < 0.42 || span > 3.6) continue;
        const double mid = a0 + 0.5 * span;
        const double rx = std::cos(mid);
        const double ry = std::sin(mid);
        const double tx = -ry;
        const double ty = rx;

        for (int band = 0; band < ring_bands; ++band) {
            const double r_mid = plaza_r + (2.9 + 3.1 * double(band)) * unit;
            if (r_mid > hex_limit * 0.86) continue;
            const double arc_half = r_mid * std::sin(std::min(span * 0.42, 0.95));
            if (arc_half < 1.3 * unit) continue;

            const double alley_bend = rng.range(-0.18, 0.18);
            const double jitter_r = rng.range(-0.35, 0.35) * unit;
            if (st.tier >= 4 && band == 0 && arc_half >= 1.8 * unit) {
                const double ax = cx + rx * r_mid;
                const double ay = cy + ry * r_mid;
                const double a_hl = std::min(arc_half * 0.92, inradius * 0.55);
                if (inside_hex(ax - home_x, ay - home_y, hex_limit * 0.88) &&
                        !terrain.is_water_or_river(ax, ay, river_threshold) &&
                        !terrain.is_wet_coast(ax + tx * a_hl * 0.7, ay + ty * a_hl * 0.7) &&
                        !terrain.is_wet_coast(ax - tx * a_hl * 0.7, ay - ty * a_hl * 0.7)) {
                    GroundInstance alley;
                    alley.importance = alley_imp - alley_seq;
                    alley.cell = cell;
                    alley.order = -30 + alley_seq;
                    alley.px = float(ax);
                    alley.py = float(ay);
                    alley.ax = float(tx);
                    alley.ay = float(ty);
                    alley.hl = float(a_hl);
                    alley.hw = float(road_hw * 0.68);
                    alley.kind = kRoad;
                    alley.param = float(st.wealth);
                    alley.flag = 0.0f;
                    alley.aux_b = float(0.5 + (modern_grid ? 0.0 : alley_bend) * 0.5);
                    alley.style = style;
                    alley.seed = float(stable_hash(cell, alley_seq, 0, 368, layout_seed) & 0xffffU) / 65535.0f;
                    alley_decals.push_back(alley);
                    ++alley_seq;
                }
            }

            const bool merge_skip = rng.chance(0.18);
            const int divs = merge_skip ? 2 : (arc_half > 3.6 * unit ? 4 : 3);
            for (int d = 0; d < divs; ++d) {
                const double frac = (double(d) + 0.5) / double(divs) - 0.5;
                const double tang_off = frac * arc_half * 1.55;
                const double ox = cx + rx * (r_mid + jitter_r) + tx * tang_off;
                const double oy = cy + ry * (r_mid + jitter_r) + ty * tang_off;
                if (!inside_hex(ox - home_x, oy - home_y, hex_limit * 0.90)) continue;
                if (terrain.is_water_or_river(ox, oy, river_threshold)) continue;
                const double face_jitter = rng.range(-0.10, 0.10);
                double face_ang = mid + kPi * 0.5 + face_jitter;
                if (terrain.has_height && terrain.sample_slope(ox, oy) >= 0.24) {
                    double gx = 0.0, gy = 0.0;
                    if (terrain.sample_grad(ox, oy, unit * 1.4, gx, gy)) {
                        face_ang = std::atan2(gx, -gy) + face_jitter * 0.8;
                    }
                }
                const double fux = std::cos(face_ang);
                const double fuy = std::sin(face_ang);
                BlockSubSlot slot;
                slot.ox = ox;
                slot.oy = oy;
                slot.ux = fux;
                slot.uy = fuy;
                slot.vx = -fuy;
                slot.vy = fux;
                slot.key = r_mid + std::fabs(tang_off) * 0.35;
                slot.merged = merge_skip;
                out_slots.push_back(slot);
            }
        }
    }

    std::sort(out_slots.begin(), out_slots.end(),
            [](const BlockSubSlot &a, const BlockSubSlot &b) { return a.key < b.key; });
}

bool cultivated_ground(int kind) {
    return kind == kField || kind == kPaddy || kind == kOrchard || kind == kPasture;
}

// building_ground_decal.field_color uses [0, .45) for cereals and [.45, .8)
// for row crops. Preserve legacy variety only when a caller omits the table.
float field_variant(double seed, double grain_share) {
    if (grain_share < 0.0) return float(seed);
    if (grain_share >= 1.0 || seed < grain_share) return float(seed * 0.44);
    return float(0.46 + seed * 0.33);
}

// A paddy can be flooded by its own shader, but its bund must stand on dry
// land. Probe both edges and the middle to catch channels crossing a strip.
bool dry_parcel(const Obb &box, const TerrainSampler &terrain, double river_threshold) {
    if (!terrain.has_height && !terrain.has_water && !terrain.has_flow) return true;
    for (int x = -1; x <= 1; ++x) {
        for (int y = -1; y <= 1; ++y) {
            const double wx = box.cx + box.ax * box.hx * x - box.ay * box.hy * y;
            const double wy = box.cy + box.ay * box.hx * x + box.ax * box.hy * y;
            if (terrain.is_water_or_river(wx, wy, river_threshold) ||
                    terrain.is_steep_cliff(wx, wy, 0.68)) return false;
        }
    }
    return true;
}

// Split holdings into neighboring strips aligned with the road or the local
// contour. The same observed agricultural mix produces the same belt on load.
void emit_outer_farmland(int32_t cell, double home_x, double home_y, double inradius,
        double hex_limit, double unit, double pad, const TerrainSampler &terrain,
        double river_threshold, int era, int quality, int layout_seed,
        const Settlement &st, const std::array<double, kFamilyCount> &weight,
        double weight_total, const std::array<int, kFamilyCount> &family_grade,
        double grain_share, const std::vector<StreetArm> &arms, std::vector<Obb> &blockers,
        std::vector<GroundInstance> &grounds, int &field_total) {
    const double agri_weight = weight[kFamField] + weight[kFamPaddy] +
            weight[kFamPlantation] + weight[kFamPasture] + weight[kFamForage];
    if (agri_weight <= 0.0 || kFieldFillCap[quality] <= 0) return;
    const double share = agri_weight / weight_total;
    const int wanted = int(std::lround(double(kFieldFillCap[quality]) * std::sqrt(share) *
            std::min(1.0, std::log2(1.0 + agri_weight) / 8.0)));
    std::array<int, kFamForage + 1> placed{};
    int count = 0;
    Rng fill(stable_hash(cell, 0, 0, 211, layout_seed));
    const double phase = fill.range(0.0, kTau);
    for (int block = 0; block < wanted * 2 + 4 && count < wanted; ++block) {
        // Select by the next strip's share of the observed capacity. A failed
        // wet/blocked site consumes no quota. Never paint an absent industry.
        int family = -1;
        double next_share = std::numeric_limits<double>::infinity();
        for (int f = kFamField; f <= kFamForage; ++f) {
            if (weight[f] <= 0.0) continue;
            const double share_after = (placed[f] + 0.5) / weight[f];
            if (share_after < next_share) {
                family = f;
                next_share = share_after;
            }
        }
        if (family < 0) break;
        const int band = std::min(st.band, grade_band_cap(family_grade[family]));
        const int kind = family == kFamPaddy ? kPaddy
                : family == kFamPlantation || family == kFamForage ? kOrchard
                : family == kFamPasture ? kPasture : kField;
        const double grow = band >= kIndustrial ? 1.16 : 1.0;
        const double radius = fill.range(0.54, 0.83) * inradius;
        const double angle = phase + double(block) * 2.399963229728653;
        double ux = std::cos(angle), uy = std::sin(angle);
        double fx = home_x + ux * radius, fy = home_y + uy * radius;
        // Lay out the roadside holdings first. On a curved trade route take
        // the frame at the field, not the heading of the central square.
        if (block < int(arms.size()) * 2) {
            const StreetArm &arm = arms[static_cast<size_t>(block / 2)];
            ux = arm.ux;
            uy = arm.uy;
            fx = home_x + ux * radius;
            fy = home_y + uy * radius;
            if (arm.frontage != nullptr && !frontage_frame(*arm.frontage, radius, fx, fy, ux, uy)) continue;
            const double lateral = (block % 2 == 0 ? 1.0 : -1.0) * fill.range(3.8, 5.8) * unit;
            fx -= uy * lateral;
            fy += ux * lateral;
        }
        double gx, gy;
        if (terrain.sample_slope(fx, fy) >= 0.22 &&
                terrain.sample_grad(fx, fy, 1.5 * unit, gx, gy)) {
            const double norm = std::hypot(gx, gy);
            ux = -gy / norm;
            uy = gx / norm;
        } else if (st.slope > 0.35) {
            ux = -std::sin(st.slope_angle);
            uy = std::cos(st.slope_angle);
        }
        const double half_length = fill.range(1.85, 3.05) * unit * grow;
        const double half_width = (kind == kPasture ? fill.range(1.08, 1.45) : fill.range(0.72, 1.0)) * unit * grow;
        const double spacing = 2.0 * half_width + 0.14 * unit;
        for (int strip : {0, 1, -1}) {
            if (count >= wanted) break;
            const Obb box{fx - uy * spacing * strip, fy + ux * spacing * strip,
                    ux, uy, half_length, half_width};
            bool fits = true;
            for (int corner = 0; corner < 4 && fits; ++corner) {
                const double u = (corner & 1) ? box.hx : -box.hx;
                const double v = (corner & 2) ? box.hy : -box.hy;
                fits = inside_hex(box.cx + ux * u - uy * v - home_x,
                        box.cy + uy * u + ux * v - home_y, hex_limit);
            }
            if (!fits || !dry_parcel(box, terrain, river_threshold)) continue;
            for (const Obb &other : blockers) {
                if (obb_overlap(box, other, pad * 0.16)) {
                    fits = false;
                    break;
                }
            }
            if (!fits) continue;
            blockers.push_back(box);
            GroundInstance gi;
            gi.importance = int64_t(share * 1.0e5) - count;
            gi.cell = cell;
            gi.order = 100000 + count;
            gi.px = float(box.cx);
            gi.py = float(box.cy);
            gi.ax = float(ux);
            gi.ay = float(uy);
            gi.hl = float(box.hx);
            gi.hw = float(box.hy);
            gi.kind = kind;
            gi.seed = float(stable_hash(cell, block, strip, 212, layout_seed) & 0xffffU) / 65535.0f;
            gi.param = kind == kField ? field_variant(gi.seed, grain_share) : gi.seed;
            gi.flag = family == kFamForage ||
                    ((kind == kField || kind == kPasture) && band >= kClassical) ? 1.0f : 0.0f;
            gi.aux_b = (float(st.region_style) + 0.5f) / 16.0f;
            gi.style = float(std::min(era, kBandLastEra[band]) * kArchetypeCount + kAgriculture) / 65.0f;
            grounds.push_back(gi);
            ++placed[family];
            ++count;
        }
    }
    field_total += count;
}
