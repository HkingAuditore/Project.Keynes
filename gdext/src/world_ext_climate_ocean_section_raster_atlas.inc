// ─── F.5 main pass ──────────────────────────────────────────────────────────
//
// Single-shot full sweep over [0, n_cells). 1:1 mirror of
// map_generator.gd::_apply_transpiration_pass (line 4938).
//
// Algorithm structure (2-phase to be order-insensitive):
//   Phase 1 — compute deltas (don't write to moisture yet):
//     for each land cell with veg.transpiration >= 0.01:
//       output      = transpiration[veg] * moisture
//       self_share  = output * self_rate
//       nb_share    = output * outflow_rate / 6
//       deltas[i]  += self_share
//       for each non-water neighbour: deltas[nb_idx] += nb_share
//   Phase 2 — apply deltas:
//     for each cell with delta != 0:
//       moisture = clamp(moisture + delta, 0, 1)
//
// LandformType.LF enum order (landform_type.gd:9-23): DEEP_OCEAN=0, OCEAN=1,
// COAST=2, LAKE=3 are water; PLAIN=4+ are land. So is_water iff lf <= 3.


// DOTS-Total-CPP（plan/dots-total-cpp 任务 4）：
// run_ocean_field_rasterize — hex→pixel rasterize 一次性 C++ 直出。
// 替代 GDScript _rasterize_ocean_current_slice_from_hex + _rasterize_upwelling_slice_from_hex
// 的 17 个 pixel slice，消除 ocean_currents 25ms slow slice 源头。
// [water-flow-smooth 2026-12-16] 可选 mode="smooth_flow_tex"：在不触碰权威模拟列与
// ocean_current_buffer 契约的前提下，从 hex 洋流直接构建低分辨率、六方向对称平滑、
// 海岸外推、对偶三角重心插值并柱面高斯滤波的 RG8 Flowmap（128 精准编码 0.0）。
static godot::Dictionary pk_run_ocean_flow_tex_smooth(
    const uint8_t *TERR,
    const float *OCX,
    const float *OCY,
    const int32_t *NB,
    const int32_t *O2I,
    int n_cells,
    int map_w,
    int map_h,
    float hex_size,
    float world_origin_x,
    float world_origin_y,
    float world_size_x,
    float world_size_y,
    float wrap_origin_x,
    float wrap_period_x,
    int flow_w,
    int flow_h,
    int smooth_passes,
    int coast_extrapolate_rings,
    int blur_passes) {
    using godot::Dictionary;
    using godot::PackedByteArray;
    using godot::String;

    auto t0 = std::chrono::high_resolution_clock::now();

    auto is_ocean_flow = [](uint8_t t) -> bool {
        // OCEAN(0), COAST(1), REEF(19), SEA_ICE(20), KELP(21)；排除 LAKE(18) 与陆地。
        return t == 0 || t == 1 || t == 19 || t == 20 || t == 21;
    };
    auto posmod_i = [](int a, int m) -> int {
        int r = a % m;
        return (r < 0) ? (r + m) : r;
    };
    auto wrap_x_f = [&](float x) -> float {
        if (wrap_period_x <= 1e-4f) return x;
        const float rel = x - wrap_origin_x;
        return wrap_origin_x + (rel - wrap_period_x * std::floor(rel / wrap_period_x));
    };

    std::vector<float> vx(static_cast<size_t>(n_cells), 0.0f);
    std::vector<float> vy(static_cast<size_t>(n_cells), 0.0f);
    std::vector<uint8_t> valid(static_cast<size_t>(n_cells), 0);
    for (int i = 0; i < n_cells; ++i) {
        if (is_ocean_flow(TERR[i])) {
            float cx = std::isfinite(OCX[i]) ? OCX[i] : 0.0f;
            float cy = std::isfinite(OCY[i]) ? OCY[i] : 0.0f;
            vx[i] = std::max(-1.0f, std::min(1.0f, cx));
            vy[i] = std::max(-1.0f, std::min(1.0f, cy));
            valid[i] = 1;
        }
    }

    // 1) 六邻域各向同性水格平滑（仅视觉拷贝，不改模拟槽）。
    std::vector<float> nx(static_cast<size_t>(n_cells), 0.0f);
    std::vector<float> ny(static_cast<size_t>(n_cells), 0.0f);
    for (int pass = 0; pass < smooth_passes; ++pass) {
        for (int i = 0; i < n_cells; ++i) {
            if (!valid[i]) {
                nx[i] = 0.0f;
                ny[i] = 0.0f;
                continue;
            }
            float sx = 0.0f;
            float sy = 0.0f;
            int cnt = 0;
            const int b = i * 6;
            for (int d = 0; d < 6; ++d) {
                const int32_t ni = NB[b + d];
                if (uint32_t(ni) < uint32_t(n_cells) && valid[ni]) {
                    sx += vx[ni];
                    sy += vy[ni];
                    ++cnt;
                }
            }
            if (cnt > 0) {
                const float inv_c = 1.0f / float(cnt);
                nx[i] = 0.5f * vx[i] + 0.5f * (sx * inv_c);
                ny[i] = 0.5f * vy[i] + 0.5f * (sy * inv_c);
            } else {
                nx[i] = vx[i];
                ny[i] = vy[i];
            }
        }
        vx.swap(nx);
        vy.swap(ny);
    }

    // 2) 贴海陆地外推（跳过湖泊），防止近岸插值与高斯滤波把洋流硬拽向零。
    std::vector<uint8_t> nvalid(static_cast<size_t>(n_cells), 0);
    for (int ring = 0; ring < coast_extrapolate_rings; ++ring) {
        nx = vx;
        ny = vy;
        nvalid = valid;
        for (int i = 0; i < n_cells; ++i) {
            if (valid[i] || pk_is_water_terrain(TERR[i])) {
                continue;
            }
            float sx = 0.0f;
            float sy = 0.0f;
            int cnt = 0;
            const int b = i * 6;
            for (int d = 0; d < 6; ++d) {
                const int32_t ni = NB[b + d];
                if (uint32_t(ni) < uint32_t(n_cells) && valid[ni]) {
                    sx += vx[ni];
                    sy += vy[ni];
                    ++cnt;
                }
            }
            if (cnt > 0) {
                const float inv_c = 1.0f / float(cnt);
                nx[i] = sx * inv_c;
                ny[i] = sy * inv_c;
                nvalid[i] = 1;
            }
        }
        vx.swap(nx);
        vy.swap(ny);
        valid.swap(nvalid);
    }

    // 3) 对偶三角重心插值（与 hex_cell_core.gdshaderinc::pk_hex_tri 同口径，无海岸 warp）。
    const int n_flow = flow_w * flow_h;
    std::vector<float> fx_a(static_cast<size_t>(n_flow), 0.0f);
    std::vector<float> fy_a(static_cast<size_t>(n_flow), 0.0f);
    const float dx = world_size_x / float(flow_w);
    const float dy = world_size_y / float(flow_h);
    const float inv_s = 1.0f / hex_size;
    constexpr float kSqrt3Over3 = 0.5773502691896258f;

    auto fetch_vertex = [&](int q, int r, float &ox, float &oy) {
        const int raw_col = q + ((r - (r & 1)) / 2);
        const int row = std::max(0, std::min(map_h - 1, r));
        int col = raw_col;
        if (wrap_period_x > 1e-4f) {
            col = posmod_i(col, map_w);
        } else if (col < 0 || col >= map_w) {
            ox = 0.0f;
            oy = 0.0f;
            return;
        }
        const int32_t ci = O2I[row * map_w + col];
        if (uint32_t(ci) < uint32_t(n_cells) && valid[ci]) {
            ox = vx[ci];
            oy = vy[ci];
        } else {
            ox = 0.0f;
            oy = 0.0f;
        }
    };

    auto bary_rows = [&](int y_begin, int y_end) {
        for (int y = y_begin; y < y_end; ++y) {
            const float wy = world_origin_y + (float(y) + 0.5f) * dy;
            const int row_base = y * flow_w;
            for (int x = 0; x < flow_w; ++x) {
                const float wx = wrap_x_f(world_origin_x + (float(x) + 0.5f) * dx);
                const float aq = (kSqrt3Over3 * wx - wy * (1.0f / 3.0f)) * inv_s;
                const float ar = ((2.0f / 3.0f) * wy) * inv_s;
                const int oq = int(std::floor(aq));
                const int or_ = int(std::floor(ar));
                const float tx = aq - float(oq);
                const float ty = ar - float(or_);
                const int u = (tx + ty >= 1.0f) ? 1 : 0;
                const float w0 = u ? (tx + ty - 1.0f) : (1.0f - tx - ty);
                const float w1 = u ? (1.0f - tx) : tx;
                const float w2 = u ? (1.0f - ty) : ty;
                float x0, y0, x1, y1, x2, y2;
                fetch_vertex(oq + u, or_ + u, x0, y0);
                fetch_vertex(oq + (1 - u), or_ + u, x1, y1);
                fetch_vertex(oq + u, or_ + (1 - u), x2, y2);
                fx_a[row_base + x] = w0 * x0 + w1 * x1 + w2 * x2;
                fy_a[row_base + x] = w0 * y0 + w1 * y1 + w2 * y2;
            }
        }
    };
    pk::parallel_for_range("pk_ocean_flow_bary", flow_h, /*n_tasks_hint=*/0,
        /*seq_threshold=*/64, bary_rows);

    // 4) 可分离 5-tap 高斯平滑（水平精确柱面回绕，垂直钳位）。
    if (blur_passes > 0) {
        std::vector<float> fx_b(static_cast<size_t>(n_flow), 0.0f);
        std::vector<float> fy_b(static_cast<size_t>(n_flow), 0.0f);
        static constexpr float kGauss[5] = { 0.0625f, 0.25f, 0.375f, 0.25f, 0.0625f };
        const float inv_dx = 1.0f / dx;
        const float max_x_f = float(flow_w - 1);
        for (int pass = 0; pass < blur_passes; ++pass) {
            // Horizontal pass: fx_a/fy_a -> fx_b/fy_b
            for (int y = 0; y < flow_h; ++y) {
                const int row_base = y * flow_w;
                const float *src_x = fx_a.data() + row_base;
                const float *src_y = fy_a.data() + row_base;
                float *dst_x = fx_b.data() + row_base;
                float *dst_y = fy_b.data() + row_base;
                if (wrap_period_x > 1e-4f) {
                    for (int x = 0; x < flow_w; ++x) {
                        const float wx = world_origin_x + (float(x) + 0.5f) * dx;
                        float sx = 0.0f;
                        float sy = 0.0f;
                        for (int k = -2; k <= 2; ++k) {
                            const float tap_wx = wrap_x_f(wx + float(k) * dx);
                            float pos = (tap_wx - world_origin_x) * inv_dx - 0.5f;
                            if (pos < 0.0f) pos = 0.0f;
                            else if (pos > max_x_f) pos = max_x_f;
                            const int i0 = int(std::floor(pos));
                            const int i1 = std::min(i0 + 1, flow_w - 1);
                            const float frac = pos - float(i0);
                            const float w = kGauss[k + 2];
                            sx += (src_x[i0] + (src_x[i1] - src_x[i0]) * frac) * w;
                            sy += (src_y[i0] + (src_y[i1] - src_y[i0]) * frac) * w;
                        }
                        dst_x[x] = sx;
                        dst_y[x] = sy;
                    }
                } else {
                    for (int x = 0; x < flow_w; ++x) {
                        float sx = 0.0f;
                        float sy = 0.0f;
                        for (int k = -2; k <= 2; ++k) {
                            const int xi = std::max(0, std::min(flow_w - 1, x + k));
                            const float w = kGauss[k + 2];
                            sx += src_x[xi] * w;
                            sy += src_y[xi] * w;
                        }
                        dst_x[x] = sx;
                        dst_y[x] = sy;
                    }
                }
            }
            // Vertical pass: fx_b/fy_b -> fx_a/fy_a
            for (int y = 0; y < flow_h; ++y) {
                const int r0 = std::max(0, std::min(flow_h - 1, y - 2)) * flow_w;
                const int r1 = std::max(0, std::min(flow_h - 1, y - 1)) * flow_w;
                const int r2 = y * flow_w;
                const int r3 = std::max(0, std::min(flow_h - 1, y + 1)) * flow_w;
                const int r4 = std::max(0, std::min(flow_h - 1, y + 2)) * flow_w;
                const int dst_row = y * flow_w;
                for (int x = 0; x < flow_w; ++x) {
                    fx_a[dst_row + x] =
                        fx_b[r0 + x] * 0.0625f + fx_b[r1 + x] * 0.25f +
                        fx_b[r2 + x] * 0.375f  + fx_b[r3 + x] * 0.25f +
                        fx_b[r4 + x] * 0.0625f;
                    fy_a[dst_row + x] =
                        fy_b[r0 + x] * 0.0625f + fy_b[r1 + x] * 0.25f +
                        fy_b[r2 + x] * 0.375f  + fy_b[r3 + x] * 0.25f +
                        fy_b[r4 + x] * 0.0625f;
                }
            }
        }
    }

    // 5) 零点居中的 RG8 编码（128 == 0.0，1 == -1.0，255 == +1.0）。
    auto encode_flow_byte = [](float v) -> uint8_t {
        if (!std::isfinite(v)) return 128;
        if (v < -1.0f) v = -1.0f;
        else if (v > 1.0f) v = 1.0f;
        int q = int(std::floor(v * 127.0f + 128.5f));
        if (q < 1) return 1;
        if (q > 255) return 255;
        return uint8_t(q);
    };
    PackedByteArray flow_bytes;
    flow_bytes.resize(n_flow * 2);
    uint8_t * const __restrict OUT = flow_bytes.ptrw();
    for (int i = 0; i < n_flow; ++i) {
        OUT[i * 2]     = encode_flow_byte(fx_a[i]);
        OUT[i * 2 + 1] = encode_flow_byte(fy_a[i]);
    }

    auto t1 = std::chrono::high_resolution_clock::now();
    Dictionary out;
    out["fallback"] = false;
    out["reason"] = String();
    out["flow_bytes"] = flow_bytes;
    out["flow_w"] = flow_w;
    out["flow_h"] = flow_h;
    out["elapsed_ms"] = std::chrono::duration<double, std::milli>(t1 - t0).count();
    return out;
}

godot::Dictionary DCWorldExt::run_ocean_field_rasterize(godot::Dictionary knobs) {
    using godot::Dictionary;
    using godot::PackedByteArray;
    using godot::PackedInt32Array;
    using godot::String;
    using godot::StringName;

    Dictionary out;
    out["elapsed_ms"] = -1.0;
    out["fallback"] = true;
    out["reason"] = String();
    out["pixels"] = 0;
    out["atlas_updated"] = false;

    auto fail = [&](const char *why) -> Dictionary {
        out["reason"] = String(why);
        UtilityFunctions::push_warning("[DCWorldExt] run_ocean_field_rasterize: ", why,
                                       " - fallback to GDScript");
        return out;
    };

    if (!_bound) return fail("not bound");

    if (knobs.has("mode") && String(knobs["mode"]) == String("smooth_flow_tex")) {
        static const char *req[] = {
            "n_cells", "map_w", "map_h", "hex_size",
            "world_origin_x", "world_origin_y", "world_size_x", "world_size_y",
            "flow_w", "flow_h", "neighbor_indices", "offset_to_index", nullptr
        };
        for (int k = 0; req[k] != nullptr; ++k) {
            if (!knobs.has(req[k])) return fail("smooth_flow_tex missing knob");
        }
        const int n_cells = int(knobs["n_cells"]);
        const int map_w   = int(knobs["map_w"]);
        const int map_h   = int(knobs["map_h"]);
        const int flow_w  = int(knobs["flow_w"]);
        const int flow_h  = int(knobs["flow_h"]);
        const float hex_size       = float(double(knobs["hex_size"]));
        const float world_origin_x = float(double(knobs["world_origin_x"]));
        const float world_origin_y = float(double(knobs["world_origin_y"]));
        const float world_size_x   = float(double(knobs["world_size_x"]));
        const float world_size_y   = float(double(knobs["world_size_y"]));
        const float wrap_origin_x  = knobs.has("wrap_origin_x") ? float(double(knobs["wrap_origin_x"])) : 0.0f;
        const float wrap_period_x  = knobs.has("wrap_period_x") ? float(double(knobs["wrap_period_x"])) : 0.0f;
        if (n_cells <= 0 || map_w <= 0 || map_h <= 0 ||
            flow_w <= 0 || flow_h <= 0 || flow_w > 4096 || flow_h > 4096 ||
            !std::isfinite(hex_size) || hex_size <= 1e-4f ||
            !std::isfinite(world_origin_x) || !std::isfinite(world_origin_y) ||
            !std::isfinite(world_size_x) || world_size_x <= 1e-4f ||
            !std::isfinite(world_size_y) || world_size_y <= 1e-4f ||
            !std::isfinite(wrap_origin_x) || !std::isfinite(wrap_period_x) || wrap_period_x < 0.0f) {
            return fail("smooth_flow_tex invalid geometry");
        }
        PackedInt32Array nb_arr = knobs["neighbor_indices"];
        PackedInt32Array o2i_arr = knobs["offset_to_index"];
        if (nb_arr.size() < n_cells * 6 || o2i_arr.size() != map_w * map_h) {
            return fail("smooth_flow_tex topology size mismatch");
        }
        const int sid_terrain = component_id(StringName("cell_terrain"));
        const int sid_ocx     = component_id(StringName("cell_ocean_current_x"));
        const int sid_ocy     = component_id(StringName("cell_ocean_current_y"));
        if (sid_terrain < 0 || sid_ocx < 0 || sid_ocy < 0) return fail("missing slot id");
        Slot &s_terr = _slots.write[sid_terrain];
        Slot &s_ocx  = _slots.write[sid_ocx];
        Slot &s_ocy  = _slots.write[sid_ocy];
        if (s_terr.arr_u8.size() != n_cells || s_ocx.arr_f32.size() != n_cells || s_ocy.arr_f32.size() != n_cells) {
            return fail("slot array size mismatch");
        }
        PackedFloat32Array visual_x = s_ocx.arr_f32;
        PackedFloat32Array visual_y = s_ocy.arr_f32;
        if (knobs.has("physics_read_view")) {
            if (knobs["physics_read_view"].get_type() != Variant::DICTIONARY) return fail("physics_view_type");
            const Dictionary view = knobs["physics_read_view"];
            for (const char *key : {"ocean_current_x", "ocean_current_y"}) {
                if (!view.has(key) || view[key].get_type() != Variant::PACKED_FLOAT32_ARRAY ||
                    PackedFloat32Array(view[key]).size() != n_cells) return fail("physics_view_shape");
                const PackedFloat32Array lane = view[key];
                for (int i = 0; i < n_cells; ++i) {
                    if (!std::isfinite(lane[i])) return fail("physics_view_nonfinite");
                }
            }
            visual_x = view["ocean_current_x"];
            visual_y = view["ocean_current_y"];
        }
        const int smooth_passes = std::max(0, std::min(6, knobs.has("smooth_passes") ? int(knobs["smooth_passes"]) : 2));
        const int coast_rings   = std::max(0, std::min(4, knobs.has("coast_extrapolate_rings") ? int(knobs["coast_extrapolate_rings"]) : 2));
        const int blur_passes   = std::max(0, std::min(4, knobs.has("blur_passes") ? int(knobs["blur_passes"]) : 2));
        return pk_run_ocean_flow_tex_smooth(
            s_terr.arr_u8.ptr(), visual_x.ptr(), visual_y.ptr(),
            nb_arr.ptr(), o2i_arr.ptr(),
            n_cells, map_w, map_h, hex_size,
            world_origin_x, world_origin_y, world_size_x, world_size_y,
            wrap_origin_x, wrap_period_x, flow_w, flow_h,
            smooth_passes, coast_rings, blur_passes);
    }

    if (!knobs.has("n_cells") || !knobs.has("w") || !knobs.has("h") ||
        !knobs.has("pixel_to_cell_idx") ||
        !knobs.has("dst_currents") || !knobs.has("dst_upwelling")) {
        return fail("missing required knob");
    }

    const int n_cells = int(knobs["n_cells"]);
    const int W = int(knobs["w"]);
    const int H = int(knobs["h"]);
    if (n_cells <= 0 || W <= 0 || H <= 0) return fail("invalid dims");
    const int n_px = W * H;

    PackedInt32Array px2cell = knobs["pixel_to_cell_idx"];
    PackedByteArray  dst_cur = knobs["dst_currents"];
    PackedByteArray  dst_up  = knobs["dst_upwelling"];
    if (px2cell.size() != n_px) return fail("pixel_to_cell_idx size mismatch");
    if (dst_cur.size() != n_px * 2) return fail("dst_currents size mismatch");
    if (dst_up.size() != n_px) return fail("dst_upwelling size mismatch");

    // ─── Sub-slice 像素区间（plan/ocean-raster-subslice 2026-05-22）──────────
    // 可选 knobs：start_idx / end_idx（缺省 = 全图 [0, n_px)），用于把 4.7ms
    // 整图 raster 拆成 N 个 sub-tick 各 ~1.2ms，复用 commit-defer 框架。
    // hot loop per-pixel 完全独立（只读 P2C[i] / SoA[ci] + 写 DCUR/DUP/ATLAS[i]），
    // 任意 [start, end) 切片 bit-equal。pending buffer / atlas_data 长度仍按 n_px
    // 校验 — caller 必须保证整轮 round 复用同一组缓冲。
    int start_idx = 0;
    int end_idx = n_px;
    if (knobs.has("start_idx")) start_idx = int(knobs["start_idx"]);
    if (knobs.has("end_idx"))   end_idx   = int(knobs["end_idx"]);
    if (start_idx < 0) start_idx = 0;
    if (end_idx > n_px) end_idx = n_px;
    if (start_idx > end_idx) start_idx = end_idx;

    const int sid_terrain = component_id(StringName("cell_terrain"));
    const int sid_ocx     = component_id(StringName("cell_ocean_current_x"));
    const int sid_ocy     = component_id(StringName("cell_ocean_current_y"));
    const int sid_up      = component_id(StringName("cell_upwelling_strength"));
    if (sid_terrain < 0 || sid_ocx < 0 || sid_ocy < 0 || sid_up < 0) {
        return fail("missing slot id");
    }
    Slot &s_terr = _slots.write[sid_terrain];
    Slot &s_ocx  = _slots.write[sid_ocx];
    Slot &s_ocy  = _slots.write[sid_ocy];
    Slot &s_up   = _slots.write[sid_up];
    if (s_terr.arr_u8.size()  != n_cells ||
        s_ocx.arr_f32.size()  != n_cells ||
        s_ocy.arr_f32.size()  != n_cells ||
        s_up.arr_f32.size()   != n_cells) {
        return fail("slot array size mismatch");
    }

    PackedFloat32Array visual_x = s_ocx.arr_f32, visual_y = s_ocy.arr_f32, visual_up = s_up.arr_f32;
    if (knobs.has("physics_read_view")) {
        if (knobs["physics_read_view"].get_type() != Variant::DICTIONARY) return fail("physics_view_type");
        const Dictionary view = knobs["physics_read_view"];
        for (const char *key : {"ocean_current_x", "ocean_current_y", "upwelling"}) {
            if (!view.has(key) || view[key].get_type() != Variant::PACKED_FLOAT32_ARRAY ||
                PackedFloat32Array(view[key]).size() != n_cells) return fail("physics_view_shape");
            const PackedFloat32Array lane = view[key];
            for (int i = 0; i < n_cells; ++i) if (!std::isfinite(lane[i])) return fail("physics_view_nonfinite");
        }
        visual_x = view["ocean_current_x"]; visual_y = view["ocean_current_y"]; visual_up = view["upwelling"];
    }
    const uint8_t * const __restrict TERR = s_terr.arr_u8.ptr();
    const float   * const __restrict OCX  = visual_x.ptr();
    const float   * const __restrict OCY  = visual_y.ptr();
    const float   * const __restrict UP   = visual_up.ptr();
    const int32_t * const __restrict P2C  = px2cell.ptr();
    uint8_t       * const __restrict DCUR = dst_cur.ptrw();
    uint8_t       * const __restrict DUP  = dst_up.ptrw();

    // 可选 atlas_data 同步（与 GDScript _vector_atlas_data 共享）
    bool atlas_ok = false;
    uint8_t *ATLAS = nullptr;
    PackedByteArray atlas_data;
    const bool update_atlas = bool(knobs.get("update_atlas_data", false));
    if (update_atlas && knobs.has("atlas_data")) {
        atlas_data = knobs["atlas_data"];
        if (atlas_data.size() == n_px * 4) {
            atlas_ok = true;
            ATLAS = atlas_data.ptrw();
        }
    }

    auto t0 = std::chrono::high_resolution_clock::now();
    int written = 0;

    // ─── Hot loop 优化（25ns/pixel → 目标 ~3-5ns/pixel） ──────────────────
    // 1. 干掉 std::round（MSVC 不内联，每次函数调用 + double 转换）。
    //    替换为 `(int)(v * 127.5f + 128.5f)` —— round-half-up 的纯 float
    //    形式，编译器会发成单条 cvttss2si。误差仅在 v 正负边界的 0.5ULP，
    //    与原 GDScript round 行为一致（_quantize_to_byte_signed 也是 round_half）。
    // 2. 全 float 流水线，零 f32→f64→f32 来回转。
    // 3. clamp 改用三元 / std::min-max，向量化友好。
    // 4. atlas_ok 分支按整循环静态分流，避免每像素 if。
    auto quantize_signed = [](float v) -> uint8_t {
        // v ∈ [-1,1] → byte ∈ [0,255]，128 ≈ 0
        // 原 round((v*0.5+0.5)*255) = round(v*127.5+127.5)。round-half-up
        // 用 truncation 等价：trunc(x+0.5)。即 trunc(v*127.5 + 128.0)。
        // 与原 GDScript / C++ std::round 行为完全一致（误差 0 ULP）。
        float q = v * 127.5f + 128.0f;
        if (q <= 0.0f) return 0;
        if (q >= 255.0f) return 255;
        return uint8_t(int(q));  // trunc
    };
    // upwelling 用专门量化（原版 round(128 + 127*up)，比 currents 窄 1）
    auto quantize_upwelling = [](float v) -> uint8_t {
        if (v < -1.0f) v = -1.0f;
        else if (v > 1.0f) v = 1.0f;
        // round(128 + 127*v) → trunc(128 + 127*v + 0.5) = trunc(128.5 + 127*v)
        float q = 128.5f + 127.0f * v;
        if (q <= 0.0f) return 0;
        if (q >= 255.0f) return 255;
        return uint8_t(int(q));
    };

    // perf (2B): per-pixel 完全独立（只读 P2C[i]/SoA[ci]，写 DCUR/DUP/ATLAS[i] 互不相交，
    // 无标量累加器）→ 按像素区间并行、逐字节 bit-equal、无需 reduce。像素工作极轻
    // (~3-5ns)，seq_threshold 设高，仅大 raster 切片才并行（小切片走串行免线程开销）。
    auto raster_atlas = [&](int b, int e) {
        for (int i = b; i < e; ++i) {
            const int32_t ci = P2C[i];
            float cur_x = 0.0f;
            float cur_y = 0.0f;
            float up_v  = 0.0f;
            bool is_water = false;
            if (uint32_t(ci) < uint32_t(n_cells)) {  // unsigned cmp 同时排除 ci<0
                is_water = pk_is_water_terrain(TERR[ci]);
                if (is_water) {
                    cur_x = OCX[ci];
                    cur_y = OCY[ci];
                    up_v  = UP[ci];
                }
            }
            const uint8_t bx = quantize_signed(cur_x);
            const uint8_t by = quantize_signed(cur_y);
            DCUR[i * 2]     = bx;
            DCUR[i * 2 + 1] = by;
            DUP[i] = is_water ? quantize_upwelling(up_v) : uint8_t(128);
            ATLAS[i * 4]     = bx;
            ATLAS[i * 4 + 1] = by;
            // ATLAS[i*4+2..+3] 由 wind 通道写，rasterize 不动
        }
    };
    auto raster_plain = [&](int b, int e) {
        for (int i = b; i < e; ++i) {
            const int32_t ci = P2C[i];
            float cur_x = 0.0f;
            float cur_y = 0.0f;
            float up_v  = 0.0f;
            bool is_water = false;
            if (uint32_t(ci) < uint32_t(n_cells)) {
                is_water = pk_is_water_terrain(TERR[ci]);
                if (is_water) {
                    cur_x = OCX[ci];
                    cur_y = OCY[ci];
                    up_v  = UP[ci];
                }
            }
            DCUR[i * 2]     = quantize_signed(cur_x);
            DCUR[i * 2 + 1] = quantize_signed(cur_y);
            DUP[i] = is_water ? quantize_upwelling(up_v) : uint8_t(128);
        }
    };
    const int range_n = end_idx - start_idx;
    if (atlas_ok) {
        pk::parallel_for_range("pk_ocean_raster_a", range_n, /*n_tasks_hint=*/0,
            /*seq_threshold=*/16384,
            [&](int b, int e) { raster_atlas(start_idx + b, start_idx + e); });
    } else {
        pk::parallel_for_range("pk_ocean_raster", range_n, /*n_tasks_hint=*/0,
            /*seq_threshold=*/16384,
            [&](int b, int e) { raster_plain(start_idx + b, start_idx + e); });
    }
    written = end_idx - start_idx;

    knobs["dst_currents"]   = dst_cur;
    knobs["dst_upwelling"]  = dst_up;
    if (atlas_ok) {
        knobs["atlas_data"] = atlas_data;
    }

    auto t1 = std::chrono::high_resolution_clock::now();
    out["elapsed_ms"] = std::chrono::duration<double, std::milli>(t1 - t0).count();
    out["fallback"] = false;
    out["reason"] = String();
    out["pixels"] = written;
    out["atlas_updated"] = atlas_ok;
    out["start_idx"] = start_idx;
    out["end_idx"] = end_idx;
    return out;
}

// DOTS-Total-CPP（A 方案 / wind raster 孪生）：
// run_wind_field_rasterize — wind_x/wind_y SoA → hex→pixel byte 一次性直出。
// 替代 GDScript map_baker.gd::_rasterize_wind_slice_from_hex 的 21 片 × ~87ms 循环。
godot::Dictionary DCWorldExt::run_wind_field_rasterize(godot::Dictionary knobs) {
    using godot::Dictionary;
    using godot::PackedByteArray;
    using godot::PackedInt32Array;
    using godot::String;
    using godot::StringName;

    Dictionary out;
    out["elapsed_ms"] = -1.0;
    out["fallback"] = true;
    out["reason"] = String();
    out["pixels"] = 0;
    out["atlas_updated"] = false;

    auto fail = [&](const char *why) -> Dictionary {
        out["reason"] = String(why);
        UtilityFunctions::push_warning("[DCWorldExt] run_wind_field_rasterize: ", why,
                                       " - fallback to GDScript");
        return out;
    };

    if (!_bound) return fail("not bound");
    if (!knobs.has("n_cells") || !knobs.has("w") || !knobs.has("h") ||
        !knobs.has("pixel_to_cell_idx") || !knobs.has("dst_wind")) {
        return fail("missing required knob");
    }

    const int n_cells = int(knobs["n_cells"]);
    const int W = int(knobs["w"]);
    const int H = int(knobs["h"]);
    if (n_cells <= 0 || W <= 0 || H <= 0) return fail("invalid dims");
    const int n_px = W * H;

    PackedInt32Array px2cell = knobs["pixel_to_cell_idx"];
    PackedByteArray  dst_wind = knobs["dst_wind"];
    if (px2cell.size() != n_px) return fail("pixel_to_cell_idx size mismatch");
    if (dst_wind.size() != n_px * 2) return fail("dst_wind size mismatch");

    const int sid_wind_x = component_id(StringName("cell_wind_x"));
    const int sid_wind_y = component_id(StringName("cell_wind_y"));
    const int sid_wind_spd = component_id(StringName("cell_wind_speed"));
    if (sid_wind_x < 0 || sid_wind_y < 0 || sid_wind_spd < 0) return fail("missing slot id");
    Slot &s_wx = _slots.write[sid_wind_x];
    Slot &s_wy = _slots.write[sid_wind_y];
    Slot &s_wsp = _slots.write[sid_wind_spd];
    if (s_wx.arr_f32.size() != n_cells || s_wy.arr_f32.size() != n_cells ||
        s_wsp.arr_f32.size() != n_cells) {
        return fail("slot array size mismatch");
    }

    PackedFloat32Array visual_x = s_wx.arr_f32, visual_y = s_wy.arr_f32, visual_speed = s_wsp.arr_f32;
    if (knobs.has("physics_read_view")) {
        if (knobs["physics_read_view"].get_type() != Variant::DICTIONARY) return fail("physics_view_type");
        const Dictionary view = knobs["physics_read_view"];
        for (const char *key : {"wind_x", "wind_y", "wind_speed"}) {
            if (!view.has(key) || view[key].get_type() != Variant::PACKED_FLOAT32_ARRAY ||
                PackedFloat32Array(view[key]).size() != n_cells) return fail("physics_view_shape");
            const PackedFloat32Array lane = view[key];
            for (int i = 0; i < n_cells; ++i) if (!std::isfinite(lane[i])) return fail("physics_view_nonfinite");
        }
        visual_x = view["wind_x"]; visual_y = view["wind_y"]; visual_speed = view["wind_speed"];
    }
    const float   * const __restrict WX  = visual_x.ptr();
    const float   * const __restrict WY  = visual_y.ptr();
    const float   * const __restrict WSP = visual_speed.ptr();
    const int32_t * const __restrict P2C = px2cell.ptr();
    uint8_t       * const __restrict DW  = dst_wind.ptrw();

    // 可选 atlas_data 同步（与 GDScript _vector_atlas_data 共享，wind 写 [+2]/[+3]）
    bool atlas_ok = false;
    uint8_t *ATLAS = nullptr;
    PackedByteArray atlas_data;
    const bool update_atlas = bool(knobs.get("update_atlas_data", false));
    if (update_atlas && knobs.has("atlas_data")) {
        atlas_data = knobs["atlas_data"];
        if (atlas_data.size() == n_px * 4) {
            atlas_ok = true;
            ATLAS = atlas_data.ptrw();
        }
    }

    auto t0 = std::chrono::high_resolution_clock::now();
    int written = 0;

    // ─── Hot loop 优化（同 ocean rasterize：干掉 std::round + double 转换）。
    auto quantize_signed = [](float v) -> uint8_t {
        float q = v * 127.5f + 128.0f;
        if (q <= 0.0f) return 0;
        if (q >= 255.0f) return 255;
        return uint8_t(int(q));
    };

    if (atlas_ok) {
        for (int i = 0; i < n_px; ++i) {
            const int32_t ci = P2C[i];
            // 与 GDScript _rasterize_wind_slice_from_hex 一致：cell 缺失时默认 (1,0)
            float wx = 1.0f;
            float wy = 0.0f;
            if (uint32_t(ci) < uint32_t(n_cells)) {
                const float speed_norm = std::min(std::max(WSP[ci] / 1.7f, 0.0f), 1.0f);
                wx = WX[ci] * speed_norm;
                wy = WY[ci] * speed_norm;
            }
            const uint8_t bx = quantize_signed(wx);
            const uint8_t by = quantize_signed(wy);
            DW[i * 2]     = bx;
            DW[i * 2 + 1] = by;
            // ATLAS[i*4+0..+1] 由 ocean rasterize 写，wind 不动
            ATLAS[i * 4 + 2] = bx;
            ATLAS[i * 4 + 3] = by;
        }
    } else {
        for (int i = 0; i < n_px; ++i) {
            const int32_t ci = P2C[i];
            float wx = 1.0f;
            float wy = 0.0f;
            if (uint32_t(ci) < uint32_t(n_cells)) {
                const float speed_norm = std::min(std::max(WSP[ci] / 1.7f, 0.0f), 1.0f);
                wx = WX[ci] * speed_norm;
                wy = WY[ci] * speed_norm;
            }
            DW[i * 2]     = quantize_signed(wx);
            DW[i * 2 + 1] = quantize_signed(wy);
        }
    }
    written = n_px;

    knobs["dst_wind"] = dst_wind;
    if (atlas_ok) {
        knobs["atlas_data"] = atlas_data;
    }

    auto t1 = std::chrono::high_resolution_clock::now();
    out["elapsed_ms"] = std::chrono::duration<double, std::milli>(t1 - t0).count();
    out["fallback"] = false;
    out["reason"] = String();
    out["pixels"] = written;
    out["atlas_updated"] = atlas_ok;
    return out;
}
