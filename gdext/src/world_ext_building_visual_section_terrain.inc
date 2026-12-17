// Pixel-exact terrain pack (height, local slope, ocean/lake water, river flow),
// Emilien -1 hard-veto settlement core selection, contour-following road routing,
// waterfront promenades, and era-styled cross-river bridges.

inline bool biome_id_is_water(uint8_t b) {
    // Matches terrain_static_biome_is_water() in terrain_surface_detail.gdshaderinc:
    // B_OCEAN=0, B_COAST=1, B_LAKE=18, B_REEF=19, B_SEA_ICE=20, B_KELP=21.
    return b == 0 || b == 1 || b == 18 || b == 19 || b == 20 || b == 21;
}

struct TerrainPack {
    // Compact RGBA8 per derived pixel:
    //   [0] height (0..255), [1] local slope |grad h| (0..255),
    //   [2] ocean/coast/lake water mask (0 = land, >= 38 = water),
    //   [3] river flow (0..255)
    std::vector<uint8_t> rgba;
    int w = 0, h = 0;
    bool has_height = false;
    bool has_water = false;
    double origin_x = 0.0, origin_y = 0.0;
    double size_x = 0.0, size_y = 0.0;
    double wrap_x = 0.0;

    void clear() {
        rgba.clear();
        w = h = 0;
        has_height = has_water = false;
        origin_x = origin_y = size_x = size_y = wrap_x = 0.0;
    }
};

// Validates and packs optional WorldData terrain buffers into a compact RGBA8 grid.
// Returns false with an error reason if any provided optional buffer has a malformed shape.
bool build_terrain_pack_from_dict(const Dictionary &dict, double hex_size,
        TerrainPack &pack, std::string &err) {
    pack.clear();
    PackedFloat32Array flow = dict.get("flow_buffer", PackedFloat32Array());
    PackedByteArray water_depth = dict.get("water_depth_buffer", PackedByteArray());
    PackedByteArray biome = dict.get("biome_buffer", PackedByteArray());
    PackedFloat32Array height = dict.get("height_buffer", PackedFloat32Array());
    const int fw = int(dict.get("flow_w", 0));
    const int fh = int(dict.get("flow_h", 0));
    const int hw = int(dict.get("height_w", 0));
    const int hh = int(dict.get("height_h", 0));
    const double ox = double(dict.get("flow_origin_x", 0.0));
    const double oy = double(dict.get("flow_origin_y", 0.0));
    const double sx = double(dict.get("flow_size_x", 0.0));
    const double sy = double(dict.get("flow_size_y", 0.0));
    const double wx = double(dict.get("flow_wrap_period_x", 0.0));
    const double sea_level = double(dict.get("sea_level", 0.42));

    const bool has_wd = !water_depth.is_empty();
    const bool has_bi = !biome.is_empty();
    const bool has_ht = !height.is_empty();
    if (!has_wd && !has_bi && !has_ht) {
        return true; // Flow-only / legacy fixture: zero extra memory.
    }
    const int tw = fw > 0 ? fw : hw;
    const int th = fh > 0 ? fh : hh;
    const int64_t derived_n = int64_t(tw) * int64_t(th);
    if (tw <= 0 || th <= 0 || sx <= 1.0e-6 || sy <= 1.0e-6) {
        err = "building_visual_terrain_domain_invalid";
        return false;
    }
    if (has_wd && water_depth.size() != derived_n) {
        err = "building_visual_terrain_water_depth_shape_invalid";
        return false;
    }
    if (has_bi && biome.size() != derived_n) {
        err = "building_visual_terrain_biome_shape_invalid";
        return false;
    }
    if (has_ht && (hw <= 0 || hh <= 0 || height.size() != int64_t(hw) * int64_t(hh))) {
        err = "building_visual_terrain_height_shape_invalid";
        return false;
    }

    pack.w = tw;
    pack.h = th;
    pack.origin_x = ox;
    pack.origin_y = oy;
    pack.size_x = sx;
    pack.size_y = sy;
    pack.wrap_x = wx;
    pack.rgba.assign(static_cast<size_t>(derived_n) * 4U, 0);

    std::vector<float> h_grid;
    if (has_ht) {
        pack.has_height = true;
        h_grid.resize(static_cast<size_t>(derived_n), 0.5f);
        const float *hp = height.ptr();
        if (hw == tw && hh == th) {
            std::copy(hp, hp + derived_n, h_grid.begin());
        } else {
            const double scale_x = double(std::max(1, hw - 1)) / double(std::max(1, tw - 1));
            const double scale_y = double(std::max(1, hh - 1)) / double(std::max(1, th - 1));
            for (int y = 0; y < th; ++y) {
                const double fy = double(y) * scale_y;
                const int y0 = std::max(0, std::min(hh - 1, int(std::floor(fy))));
                const int y1 = std::min(hh - 1, y0 + 1);
                const double ty = fy - double(y0);
                for (int x = 0; x < tw; ++x) {
                    const double fx = double(x) * scale_x;
                    const int x0 = std::max(0, std::min(hw - 1, int(std::floor(fx))));
                    const int x1 = std::min(hw - 1, x0 + 1);
                    const double tx = fx - double(x0);
                    const double a = hp[y0 * hw + x0] + (hp[y0 * hw + x1] - hp[y0 * hw + x0]) * tx;
                    const double b = hp[y1 * hw + x0] + (hp[y1 * hw + x1] - hp[y1 * hw + x0]) * tx;
                    h_grid[static_cast<size_t>(y * tw + x)] = float(a + (b - a) * ty);
                }
            }
        }
        const double dx = sx / double(std::max(1, tw - 1));
        const double dy = sy / double(std::max(1, th - 1));
        const bool wrap_cols = wx > 1.0e-6 && std::fabs(sx - wx) < dx * 4.0;
        const double slope_scale = std::max(hex_size, 1.0) * 3.5;
        for (int y = 0; y < th; ++y) {
            const int ym = std::max(0, y - 1);
            const int yp = std::min(th - 1, y + 1);
            const double span_y = double(std::max(1, yp - ym)) * dy;
            for (int x = 0; x < tw; ++x) {
                const int xm = wrap_cols ? ((x + tw - 1) % tw) : std::max(0, x - 1);
                const int xp = wrap_cols ? ((x + 1) % tw) : std::min(tw - 1, x + 1);
                const double span_x = (wrap_cols ? 2.0 : double(std::max(1, xp - xm))) * dx;
                const size_t idx = static_cast<size_t>(y * tw + x);
                const double dhx = (double(h_grid[static_cast<size_t>(y * tw + xp)]) -
                        double(h_grid[static_cast<size_t>(y * tw + xm)])) / std::max(span_x, 1.0e-6);
                const double dhy = (double(h_grid[static_cast<size_t>(yp * tw + x)]) -
                        double(h_grid[static_cast<size_t>(ym * tw + x)])) / std::max(span_y, 1.0e-6);
                const double s_norm = clampd(std::hypot(dhx, dhy) * slope_scale, 0.0, 1.0);
                pack.rgba[idx * 4U + 0] = uint8_t(std::lround(clampd(double(h_grid[idx]), 0.0, 1.0) * 255.0));
                pack.rgba[idx * 4U + 1] = uint8_t(std::lround(s_norm * 255.0));
            }
        }
    }

    const uint8_t *wdp = has_wd ? water_depth.ptr() : nullptr;
    const uint8_t *bip = has_bi ? biome.ptr() : nullptr;
    const float *flp = (!flow.is_empty() && flow.size() >= derived_n) ? flow.ptr() : nullptr;
    const bool height_water_fallback = !has_wd && !has_bi && has_ht && dict.has("sea_level");
    pack.has_water = has_wd || has_bi || height_water_fallback;
    for (int64_t idx = 0; idx < derived_n; ++idx) {
        uint8_t wv = wdp != nullptr ? wdp[idx] : 0;
        if (bip != nullptr && biome_id_is_water(bip[idx])) {
            wv = std::max<uint8_t>(wv, 160);
        } else if (height_water_fallback && double(h_grid[static_cast<size_t>(idx)]) <= sea_level) {
            wv = 180;
        }
        pack.rgba[static_cast<size_t>(idx) * 4U + 2] = wv;
        if (flp != nullptr) {
            pack.rgba[static_cast<size_t>(idx) * 4U + 3] =
                    uint8_t(std::lround(clampd(double(flp[idx]), 0.0, 1.0) * 255.0));
        }
    }
    return true;
}

struct TerrainSampler {
    const float *flow = nullptr;
    int flow_w = 0, flow_h = 0;
    const uint8_t *rgba = nullptr;
    int pack_w = 0, pack_h = 0;
    bool has_flow = false;
    bool has_height = false;
    bool has_water = false;
    double ox = 0.0, oy = 0.0, sx = 0.0, sy = 0.0, wrap_x = 0.0;

    static TerrainSampler from_inputs(const PlanInputs &in) {
        TerrainSampler ts;
        ts.ox = in.flow_origin_x;
        ts.oy = in.flow_origin_y;
        ts.sx = in.flow_size_x;
        ts.sy = in.flow_size_y;
        ts.wrap_x = in.flow_wrap_x;
        if (flow_input_valid(in)) {
            ts.flow = in.flow;
            ts.flow_w = in.flow_w;
            ts.flow_h = in.flow_h;
            ts.has_flow = true;
        }
        if (in.terrain_rgba != nullptr && in.terrain_w > 0 && in.terrain_h > 0 &&
                ts.sx > 1.0e-6 && ts.sy > 1.0e-6) {
            ts.rgba = in.terrain_rgba;
            ts.pack_w = in.terrain_w;
            ts.pack_h = in.terrain_h;
            ts.has_height = in.terrain_has_height;
            ts.has_water = in.terrain_has_water;
        }
        return ts;
    }

    double wrap_world_x(double world_x) const {
        if (wrap_x > 1.0e-6) {
            double x = std::fmod(world_x, wrap_x);
            if (x < 0.0) x += wrap_x;
            return x;
        }
        return world_x;
    }

    double sample_flow(double wx, double wy) const {
        if (has_flow) {
            const double u = clampd((wrap_world_x(wx) - ox) / sx, 0.0, 1.0);
            const double v = clampd((wy - oy) / sy, 0.0, 1.0);
            const double fx = u * double(flow_w - 1);
            const double fy = v * double(flow_h - 1);
            const int x0 = std::max(0, std::min(flow_w - 1, int(std::floor(fx))));
            const int y0 = std::max(0, std::min(flow_h - 1, int(std::floor(fy))));
            const int x1 = std::min(flow_w - 1, x0 + 1);
            const int y1 = std::min(flow_h - 1, y0 + 1);
            const double tx = fx - double(x0);
            const double ty = fy - double(y0);
            const double a = flow[y0 * flow_w + x0] + (flow[y0 * flow_w + x1] - flow[y0 * flow_w + x0]) * tx;
            const double b = flow[y1 * flow_w + x0] + (flow[y1 * flow_w + x1] - flow[y1 * flow_w + x0]) * tx;
            return a + (b - a) * ty;
        }
        return 0.0;
    }

    double sample_channel(double wx, double wy, int ch) const {
        if (rgba == nullptr) return 0.0;
        const double u = clampd((wrap_world_x(wx) - ox) / sx, 0.0, 1.0);
        const double v = clampd((wy - oy) / sy, 0.0, 1.0);
        const double fx = u * double(pack_w - 1);
        const double fy = v * double(pack_h - 1);
        const int x0 = std::max(0, std::min(pack_w - 1, int(std::floor(fx))));
        const int y0 = std::max(0, std::min(pack_h - 1, int(std::floor(fy))));
        const int x1 = std::min(pack_w - 1, x0 + 1);
        const int y1 = std::min(pack_h - 1, y0 + 1);
        const double tx = fx - double(x0);
        const double ty = fy - double(y0);
        const double v00 = double(rgba[(size_t(y0 * pack_w + x0) * 4U) + ch]) / 255.0;
        const double v10 = double(rgba[(size_t(y0 * pack_w + x1) * 4U) + ch]) / 255.0;
        const double v01 = double(rgba[(size_t(y1 * pack_w + x0) * 4U) + ch]) / 255.0;
        const double v11 = double(rgba[(size_t(y1 * pack_w + x1) * 4U) + ch]) / 255.0;
        const double a = v00 + (v10 - v00) * tx;
        const double b = v01 + (v11 - v01) * tx;
        return a + (b - a) * ty;
    }

    double sample_height(double wx, double wy) const {
        return has_height ? sample_channel(wx, wy, 0) : 0.5;
    }

    double sample_slope(double wx, double wy) const {
        return has_height ? sample_channel(wx, wy, 1) : 0.0;
    }

    double sample_water(double wx, double wy) const {
        return has_water ? sample_channel(wx, wy, 2) : 0.0;
    }

    bool is_wet_coast(double wx, double wy) const {
        return has_water && sample_water(wx, wy) >= 0.15;
    }

    bool is_water_or_river(double wx, double wy, double river_threshold) const {
        return is_wet_coast(wx, wy) || (has_flow && sample_flow(wx, wy) >= river_threshold);
    }

    bool is_steep_cliff(double wx, double wy, double cliff_threshold) const {
        return has_height && sample_slope(wx, wy) >= cliff_threshold;
    }

    bool sample_grad(double wx, double wy, double step, double &gx, double &gy) const {
        if (!has_height || step <= 1.0e-5) {
            gx = gy = 0.0;
            return false;
        }
        gx = (sample_height(wx + step, wy) - sample_height(wx - step, wy)) / (2.0 * step);
        gy = (sample_height(wx, wy + step) - sample_height(wx, wy - step)) / (2.0 * step);
        return std::hypot(gx, gy) > 1.0e-5;
    }
};

// Emilien 2012 -1 hard-veto 61-probe settlement core selector driven by
// pixel-exact ocean/lake water, river flow, local terrain slope, and highland elevation.
void select_settlement_core(double home_x, double home_y, double inradius,
        double hex_limit, double river_threshold, uint8_t coast_mask,
        uint8_t neighbor_mask, uint8_t slope_u8,
        uint32_t search_seed, const TerrainSampler &terrain,
        double &core_x, double &core_y) {
    const double centre_clearance = river_threshold * 0.78;
    const bool river_near = terrain.has_flow &&
            terrain.sample_flow(home_x, home_y) >= centre_clearance;
    const bool coast_pixel_near = terrain.has_water && (coast_mask != 0 ||
            terrain.is_wet_coast(home_x, home_y));
    const bool steep_near = terrain.has_height &&
            (slope_u8 >= 80 || terrain.sample_slope(home_x, home_y) >= 0.30);

    // Fast path for flat inland dry cells without rivers/coast/cliffs.
    if (!river_near && !coast_pixel_near && !steep_near) {
        double bx = 0.0, by = 0.0;
        int coast_n = 0;
        for (int d = 0; d < 6; ++d) {
            if (coast_mask & (1U << d)) {
                bx += kHexDirX[d];
                by += kHexDirY[d];
                ++coast_n;
            }
        }
        const double j_ang = double(search_seed & 0xffffU) / 65536.0 * kTau;
        const double j_rad = double((search_seed >> 16) & 0xffU) / 255.0 * (0.08 * inradius);
        double tx = home_x + std::cos(j_ang) * j_rad;
        double ty = home_y + std::sin(j_ang) * j_rad;
        if (coast_n > 0 && !terrain.has_water) {
            const double blen = std::hypot(bx, by);
            if (blen > 1.0e-4) {
                tx = home_x + (bx / blen) * (0.14 * inradius) + std::cos(j_ang) * (0.04 * inradius);
                ty = home_y + (by / blen) * (0.14 * inradius) + std::sin(j_ang) * (0.04 * inradius);
            }
        }
        if (inside_hex(tx - home_x, ty - home_y, hex_limit * 0.65) &&
                !terrain.is_water_or_river(tx, ty, centre_clearance)) {
            core_x = tx;
            core_y = ty;
            return;
        }
        core_x = home_x;
        core_y = home_y;
        return;
    }

    // Dry-bank fallback first so river-crossed cells always have a dry anchor.
    core_x = home_x;
    core_y = home_y;
    if (terrain.has_flow) {
        auto flow_fn = [&](double wx, double wy) { return terrain.sample_flow(wx, wy); };
        building_visual::move_core_to_dry_bank(home_x, home_y, inradius, hex_limit,
                river_threshold, search_seed, flow_fn, inside_hex, core_x, core_y);
    }

    double coast_vx = 0.0, coast_vy = 0.0;
    for (int d = 0; d < 6; ++d) {
        if (coast_mask & (1U << d)) {
            coast_vx += kHexDirX[d];
            coast_vy += kHexDirY[d];
        }
    }
    const double coast_len = std::hypot(coast_vx, coast_vy);
    if (coast_len > 1.0e-4) { coast_vx /= coast_len; coast_vy /= coast_len; }
    double nb_vx = 0.0, nb_vy = 0.0;
    for (int d = 0; d < 6; ++d) {
        if (neighbor_mask & (1U << d)) {
            nb_vx += kHexDirX[d];
            nb_vy += kHexDirY[d];
        }
    }
    const double nb_len = std::hypot(nb_vx, nb_vy);
    if (nb_len > 1.0e-4) { nb_vx /= nb_len; nb_vy /= nb_len; }

    const double home_h = terrain.sample_height(home_x, home_y);
    // The site predates the walls. Keep the same high-ground preference when
    // population or architectural era changes.
    const bool highland_citadel = terrain.has_height && steep_near;
    const double phase = double(search_seed & 0xffffU) / 65536.0 * kTau;
    const double cell_slope_pen = double(slope_u8) / 255.0;

    double best_score = -1.0;
    double fallback_score = -1.0e9;
    double fallback_x = core_x, fallback_y = core_y;

    for (int ring = 0; ring <= 5; ++ring) {
        const double radius = double(ring) * 0.14 * inradius;
        const int spokes = ring == 0 ? 1 : 12;
        for (int spoke = 0; spoke < spokes; ++spoke) {
            const double angle = phase + (ring == 0 ? 0.0 : kTau * double(spoke) / double(spokes));
            const double tx = home_x + std::cos(angle) * radius;
            const double ty = home_y + std::sin(angle) * radius;
            if (!inside_hex(tx - home_x, ty - home_y, hex_limit * 0.72)) continue;

            const double center_w = terrain.sample_water(tx, ty);
            const double center_f = terrain.sample_flow(tx, ty);
            const double local_s = terrain.has_height ? terrain.sample_slope(tx, ty) : cell_slope_pen;
            const double norm_r = radius / std::max(inradius, 1.0);

            // Track best dry fallback even if cliffs/tight riverbanks reject strict probes.
            if (center_w < 0.15 && center_f < river_threshold) {
                const double fb = 1.0 - norm_r * 0.5 - local_s * 0.8 - center_f * 0.5;
                if (fb > fallback_score) {
                    fallback_score = fb;
                    fallback_x = tx;
                    fallback_y = ty;
                }
            }

            if (center_w >= 0.15 || center_f >= centre_clearance) continue; // Hard veto: wet center
            if (terrain.is_steep_cliff(tx, ty, 0.65)) continue;             // Hard veto: cliff face

            double near_flow = center_f;
            double near_water = center_w;
            double near_slope = local_s;
            const double near_r = 0.15 * inradius;
            for (int p = 0; p < 6; ++p) {
                const double pa = kTau * double(p) / 6.0;
                const double px = tx + std::cos(pa) * near_r;
                const double py = ty + std::sin(pa) * near_r;
                near_flow = std::max(near_flow, terrain.sample_flow(px, py));
                near_water = std::max(near_water, terrain.sample_water(px, py));
                if (terrain.has_height) near_slope = std::max(near_slope, terrain.sample_slope(px, py));
            }
            if (near_flow >= river_threshold || near_water >= 0.15) continue; // Hard veto: cramped bank
            if (terrain.has_height && near_slope >= 0.65) continue;           // Hard veto: cliff edge

            double bank_sight = 0.0;
            double coast_sight = 0.0;
            const double far_r = 0.32 * inradius;
            for (int p = 0; p < 6; ++p) {
                const double pa = kTau * double(p) / 6.0;
                const double px = tx + std::cos(pa) * far_r;
                const double py = ty + std::sin(pa) * far_r;
                bank_sight = std::max(bank_sight, terrain.sample_flow(px, py));
                coast_sight = std::max(coast_sight, terrain.sample_water(px, py));
            }

            const double dx = (tx - home_x) / std::max(inradius, 1.0);
            const double dy = (ty - home_y) / std::max(inradius, 1.0);
            double score = 1.0 - norm_r * 0.62 - near_flow * 0.85 - local_s * 0.55;
            if (bank_sight >= river_threshold * 0.75) score += 0.26;
            if (coast_sight >= 0.15) score += 0.24;
            else if (coast_len > 1.0e-4 && !terrain.has_water) score += 0.14 * (dx * coast_vx + dy * coast_vy);
            if (nb_len > 1.0e-4) score += 0.10 * (dx * nb_vx + dy * nb_vy);
            if (highland_citadel && local_s < 0.42) {
                const double elev_gain = terrain.sample_height(tx, ty) - home_h;
                if (elev_gain > 0.012) score += std::min(0.24, elev_gain * 3.5);
            }
            if (score > best_score) {
                best_score = score;
                core_x = tx;
                core_y = ty;
            }
        }
    }
    if (best_score < 0.0 && fallback_score > -1.0e8) {
        core_x = fallback_x;
        core_y = fallback_y;
    }
}
