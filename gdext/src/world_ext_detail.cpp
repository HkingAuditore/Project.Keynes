#include "world_ext.h"
#include "detail_river_clearance.h"
#include "detail_road_clearance.h"

#include "component_bind_table.gen.h"  // A1 / dots-migration-roadmap §3 — autogen by tools/codegen/gen_cpp_bind_table.py
#include "system_schedule.h"           // Phase C.1 — 静态 DAG 调度图
#include "parallel_dispatcher.h"       // Phase C.3a — 并行分发 helper（统一 5 个手写 _thread）

// MSVC 默认不定义 M_PI；必须在引入 <cmath> 之前打开 _USE_MATH_DEFINES。
// 双保险：仍未定义时手动兜底，避免某些编译器/PCH 顺序问题。
#ifndef _USE_MATH_DEFINES
#define _USE_MATH_DEFINES
#endif

#include <godot_cpp/classes/global_constants.hpp>
#include <godot_cpp/classes/fast_noise_lite.hpp>          // native world-gen 复刻：与 GDScript _init_noise 同一引擎噪声
#include <godot_cpp/classes/random_number_generator.hpp>  // native world-gen 复刻：与 GDScript _rng 同一引擎 PCG
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/variant/char_string.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/variant/vector4.hpp>

#include <algorithm>
#include <atomic>
#include <charconv>
#include <chrono>
#include <cmath>
#include <cstdio>
#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif
#include <condition_variable>
#include <cstring>
#include <limits>
#include <memory>
#include <mutex>
#include <functional>
#include <queue>
#include <string>
#include <thread>
#include <unordered_map>
#include <utility>
#include <vector>

#if defined(PK_HAVE_AVX2) && PK_HAVE_AVX2
#  include <immintrin.h>
#endif


#include "world_ext_internal.h"

namespace pk {

using namespace godot;

// ─── Detail scatter（vegetation-visual-pcg 阶段 A）──────────────────────────
// 植被/点缀散布的 per-instance 热循环 + MultiMesh buffer 组装。纯 buffer-encoder：
// 只读 knobs 内 flat PackedArray，不触 _slots / _bound。逐位复刻
// shrub_layer.gd 的 _try_append_instance / _candidate_position /
// _world_noise_suitability / _world_micro_gap / _hash01 / _value_noise2 /
// _is_water_position（world_to_cube→offset 栅格）/ _river_sample（flow 双线性）。
godot::Dictionary DCWorldExt::encode_detail_scatter(godot::Dictionary knobs) {
    using godot::Dictionary;
    using godot::PackedFloat32Array;
    using godot::PackedInt32Array;
    using godot::PackedByteArray;
    using godot::String;

    Dictionary out;
    out["fallback"] = true;
    out["path"] = String("gdscript");
    out["instance_count"] = 0;
    out["elapsed_ms"] = -1.0;
    auto fail = [&](const char *why) -> Dictionary {
        out["reason"] = String(why);
        return out;
    };

    const double hex_size = double(knobs.get("hex_size", 22.0));
    if (hex_size <= 0.0) return fail("bad hex_size");
    const float origin_x = float(knobs.get("origin_x", 0.0));
    const float origin_y = float(knobs.get("origin_y", 0.0));
    const float bsize_x = float(knobs.get("size_x", 1.0));
    const float bsize_y = float(knobs.get("size_y", 1.0));
    const float wrap_period_x = float(knobs.get("wrap_period_x", 0.0));
    const float wrap_edge_margin = float(knobs.get("wrap_edge_margin", 0.0));
    const int grid_w = int(knobs.get("grid_w", 0));
    const int grid_h = int(knobs.get("grid_h", 0));
    const float river_clear = float(knobs.get("river_clear_threshold", 0.5));
    const float spawn_radius_factor = float(knobs.get("spawn_radius_factor", 0.78));
    const float warp_strength = float(knobs.get("world_noise_warp_strength", 0.2));
    const float patch_freq = float(knobs.get("patch_frequency", 0.095));
    const float patch_cutoff = float(knobs.get("patch_cutoff", 0.31));
    const float patch_contrast = float(knobs.get("patch_contrast", 2.15));
    const float mid_mix = float(knobs.get("world_noise_mid_mix", 0.38));
    const float fine_mix = float(knobs.get("world_noise_fine_mix", 0.10));
    const float micro_gap = float(knobs.get("micro_gap_threshold", 0.12));
    const float wn_acceptance = float(knobs.get("world_noise_acceptance", 1.10));
    const float min_size = float(knobs.get("min_size_factor", 0.095));
    const float max_size = float(knobs.get("max_size_factor", 0.19));
    const float size_scale = float(knobs.get("size_scale", 1.0));
    const float dead_thr = float(knobs.get("vitality_dead_threshold", 0.12));
    const float dieback = float(knobs.get("vitality_dieback_noise_strength", 0.45));
    // Mirrors ShrubLayer's settlement envelope. The core encloses the widest
    // building ring and half of an authored compound; the detail footprint is
    // added per candidate so its canopy cannot reach back across the boundary.
    const double settlement_spread_min = 0.16;
    const double settlement_spread_max = 1.15;
    const double settlement_scale_min = 0.60;
    const double settlement_scale_max = 1.125;
    const double settlement_visual_scale = 0.144;
    const double settlement_outer_ring = 0.54;
    const double settlement_art_half_width = 0.85;
    const double settlement_detail_footprint = 0.85;
    const int instance_cap = int(knobs.get("instance_cap", 0));
    const int flow_w = int(knobs.get("flow_w", 0));
    const int flow_h = int(knobs.get("flow_h", 0));
    const int spawn_domain = int(knobs.get("spawn_domain", 0)); // 0 land, 1 water, 2 any
    const int rotation_mode = int(knobs.get("rotation_mode", 0)); // 0 random, 1 upright, 2 upright jitter
    const double rotation_strength = std::max(0.0, std::min(1.0, double(knobs.get("random_rotation_strength", 1.0))));
    const double upright_jitter_rad = std::max(0.0, std::min(0.610865238, double(knobs.get("upright_jitter_radians", 0.104719755))));
    // Top-down impostor forms (SAME_SOURCE: shrub_layer.gd _candidate_form /
    // _overlaps_cell_instance / pack_form). Canopy profiles turn dense interior
    // candidates into clusters and groves sized so each crown keeps
    // crown_diameter_hex; the instance carries sub_form and element count in
    // custom.a.
    const bool sub_form_enabled = bool(knobs.get("sub_form_enabled", false));
    const double crown_diameter_hex = double(knobs.get("crown_diameter_hex", 0.30));
    const double cluster_threshold = double(knobs.get("cluster_density_threshold", 0.30));
    const double grove_threshold = double(knobs.get("grove_density_threshold", 0.55));
    const int grove_min_raw = int(knobs.get("grove_crown_min", 5));
    const int grove_max_raw = int(knobs.get("grove_crown_max", 15));
    const double edge_single_bias = double(knobs.get("edge_single_bias", 0.35));
    const int element_min_raw = int(knobs.get("element_count_min", 1));
    const int element_max_raw = int(knobs.get("element_count_max", 1));
    const double quad_half = double(knobs.get("impostor_quad_half", 0.62));
    constexpr int kFormCountMax = 32;
    constexpr double kPatchRadius = 0.88;
    constexpr double kPatchOverlap = 0.72;

    PackedInt32Array keys = knobs.get("keys", PackedInt32Array());
    PackedInt32Array cell_indices_in = knobs.get("cell_indices", PackedInt32Array());
    PackedFloat32Array cx = knobs.get("center_x", PackedFloat32Array());
    PackedFloat32Array cy = knobs.get("center_y", PackedFloat32Array());
    PackedFloat32Array suit = knobs.get("suitability", PackedFloat32Array());
    PackedInt32Array att = knobs.get("attempts", PackedInt32Array());
    // 配额化散布的每次投放接受概率基数（= max_per_cell * suitability / attempts）。
    // 缺省时退回 suitability，保持与旧 GDScript 调用方的行为一致。
    PackedFloat32Array accp = knobs.get("accept_p", PackedFloat32Array());
    PackedFloat32Array vit = knobs.get("vitality", PackedFloat32Array());
    PackedFloat32Array sized = knobs.get("size_density", PackedFloat32Array());
    PackedFloat32Array cr = knobs.get("color_r", PackedFloat32Array());
    PackedFloat32Array cg = knobs.get("color_g", PackedFloat32Array());
    PackedFloat32Array cb = knobs.get("color_b", PackedFloat32Array());
    PackedFloat32Array ca = knobs.get("color_a", PackedFloat32Array());
    PackedByteArray offw = knobs.get("offset_is_water", PackedByteArray());
    PackedInt32Array offi = knobs.get(
        "offset_cell_indices", PackedInt32Array());
    PackedByteArray settlement_core = knobs.get(
        "settlement_core_buckets", PackedByteArray());
    PackedFloat32Array flow = knobs.get("flow_buffer", PackedFloat32Array());

    const int K = keys.size();
    if (K <= 0) return fail("no active cells");
    if (cell_indices_in.size() < K || cx.size() < K || cy.size() < K || suit.size() < K || att.size() < K ||
        vit.size() < K || sized.size() < K || cr.size() < K || cg.size() < K ||
        cb.size() < K || ca.size() < K) {
        return fail("per-cell array size mismatch");
    }
    if (instance_cap <= 0) return fail("zero instance cap");

    const int32_t *KEY = keys.ptr();
    const int32_t *CELL_IN = cell_indices_in.ptr();
    const float *CX = cx.ptr();
    const float *CY = cy.ptr();
    const float *SU = suit.ptr();
    const int32_t *AT = att.ptr();
    const float *ACC = accp.ptr();
    const int accp_n = accp.size();
    const float *VI = vit.ptr();
    const float *SD = sized.ptr();
    const float *CR = cr.ptr();
    const float *CG = cg.ptr();
    const float *CB = cb.ptr();
    const float *CA = ca.ptr();
    const uint8_t *SETTLEMENT_CORE = settlement_core.ptr();
    const int settlement_core_n = settlement_core.size();
    const uint8_t *OFFW = offw.ptr();
    const int offw_n = offw.size();
    const int32_t *OFFI = offi.ptr();
    const int offi_n = offi.size();
    const bool has_flow = flow_w > 0 && flow_h > 0 && flow.size() == int64_t(flow_w) * flow_h;
    const float *FLOW = flow.ptr();
    const PackedFloat32Array height = knobs.get("height_buffer", PackedFloat32Array());
    const int hm_w = int(knobs.get("hm_w", 0));
    const int hm_h = int(knobs.get("hm_h", 0));
    const float *HEIGHT = height.ptr();
    const Vector4 response = knobs.get("surface_response", Vector4());
    const bool use_surface = response.x > 0 && hm_w > 1 && hm_h > 1 &&
        height.size() == int64_t(hm_w) * hm_h && bsize_x > 0.001 && bsize_y > 0.001;
    const int angle_salt = use_surface ? int(knobs.get("surface_angle_salt", 0)) : 0;
    const bool mineral = bool(knobs.get("mineral_scatter", false));
    const DetailRoadClearance roads(knobs);
    const DetailRiverClearance river_clearance(knobs);

    const double TAU = 6.283185307179586;

    auto hash01 = [](int64_t idx, int64_t salt) -> double {
        double x = std::sin(double(idx * 127 + salt * 311) * 12.9898) * 43758.5453123;
        return x - std::floor(x);
    };
    auto hash2i = [](int64_t x, int64_t y, int64_t salt) -> double {
        int64_t n = x * 374761393 + y * 668265263 + salt * 1442695041;
        n = (n ^ (n >> 13)) * 1274126177;
        n = n ^ (n >> 16);
        return double(n & 0x00ffffff) / double(0x01000000);
    };
    auto value_noise2 = [&](double x, double y, int64_t salt) -> double {
        int64_t ix = (int64_t)std::floor(x);
        int64_t iy = (int64_t)std::floor(y);
        double fx = x - double(ix);
        double fy = y - double(iy);
        double sx = fx * fx * (3.0 - 2.0 * fx);
        double sy = fy * fy * (3.0 - 2.0 * fy);
        double a = hash2i(ix, iy, salt);
        double b = hash2i(ix + 1, iy, salt);
        double c = hash2i(ix, iy + 1, salt);
        double d = hash2i(ix + 1, iy + 1, salt);
        double ab = a + (b - a) * sx;
        double cd = c + (d - c) * sx;
        return ab + (cd - ab) * sy;
    };
    auto clampd = [](double v, double lo, double hi) -> double { return v < lo ? lo : (v > hi ? hi : v); };
    auto lerpd = [](double a, double b, double t) -> double { return a + (b - a) * t; };
    auto posmodd = [](double v, double m) -> double {
        if (m <= 0.0) {
            return v;
        }
        double r = std::fmod(v, m);
        return r < 0.0 ? r + m : r;
    };
    auto smoothstep = [&](double e0, double e1, double v) -> double {
        double t = clampd((v - e0) / (e1 - e0), 0.0, 1.0);
        return t * t * (3.0 - 2.0 * t);
    };

    // world_to_cube → cube_round → cube_to_offset(odd-r) → wrapped grid.
    // Keep the unwrapped cube coordinate: its world centre is the nearest
    // display copy at the cylindrical seam.
    const double SQRT3 = std::sqrt(3.0);
    struct GridLocation {
        int64_t q = 0;
        int64_t r = 0;
        int64_t grid_index = -1;
        bool valid = false;
    };
    auto world_grid_location = [&](double px, double py) -> GridLocation {
        GridLocation loc;
        double q_f = (SQRT3 / 3.0 * px - 1.0 / 3.0 * py) / hex_size;
        double r_f = (2.0 / 3.0 * py) / hex_size;
        double s_f = -q_f - r_f;
        int64_t rq = (int64_t)std::llround(q_f);
        int64_t rr = (int64_t)std::llround(r_f);
        int64_t rs = (int64_t)std::llround(s_f);
        double dq = std::fabs(double(rq) - q_f);
        double dr = std::fabs(double(rr) - r_f);
        double ds = std::fabs(double(rs) - s_f);
        if (dq > dr && dq > ds) {
            rq = -rr - rs;
        } else if (dr > ds) {
            rr = -rq - rs;
        }
        int64_t col = rq + (rr - (rr & 1)) / 2;
        int64_t row = rr;
        if (row < 0 || row >= grid_h) {
            return loc;
        }
        col = (col % grid_w + grid_w) % grid_w;
        int64_t gi = row * (int64_t)grid_w + col;
        if (gi < 0 || gi >= int64_t(grid_w) * grid_h) {
            return loc;
        }
        loc.q = rq;
        loc.r = rr;
        loc.grid_index = gi;
        loc.valid = true;
        return loc;
    };
    auto world_is_water = [&](const GridLocation &loc) -> bool {
        if (!loc.valid || loc.grid_index < 0 || loc.grid_index >= offw_n) {
            return true;
        }
        return OFFW[loc.grid_index] != 0;
    };
    auto settlement_core_radius = [&](int bucket) -> double {
        const double density = clampd(double(std::min(15, bucket)) / 15.0, 0.0, 1.0);
        const double spread = lerpd(
            settlement_spread_min, settlement_spread_max, density);
        const double building_scale = lerpd(
            settlement_scale_min, settlement_scale_max, density);
        return hex_size * (settlement_outer_ring * spread +
            settlement_art_half_width * building_scale *
                settlement_visual_scale);
    };
    auto candidate_overlaps_settlement = [&](const GridLocation &origin,
            double px, double py, double candidate_size,
            int32_t fallback_cell, double fallback_x, double fallback_y) -> bool {
        const double footprint = std::max(0.0, candidate_size) *
            settlement_detail_footprint;
        if (origin.valid && offi_n >= grid_w * grid_h) {
            static constexpr int DQ[7] = {0, 1, 1, 0, -1, -1, 0};
            static constexpr int DR[7] = {0, 0, -1, -1, 0, 1, 1};
            for (int d = 0; d < 7; ++d) {
                const int64_t q = origin.q + DQ[d];
                const int64_t r = origin.r + DR[d];
                if (r < 0 || r >= grid_h) {
                    continue;
                }
                int64_t col = q + (r - (r & 1)) / 2;
                col = (col % grid_w + grid_w) % grid_w;
                const int64_t gi = r * int64_t(grid_w) + col;
                if (gi < 0 || gi >= offi_n) {
                    continue;
                }
                const int32_t target_cell = OFFI[gi];
                if (target_cell < 0 || target_cell >= settlement_core_n) {
                    continue;
                }
                const int bucket = std::min<int>(
                    15, SETTLEMENT_CORE[target_cell]);
                if (bucket <= 0) {
                    continue;
                }
                const double center_x = hex_size * SQRT3 *
                    (double(q) + double(r) * 0.5);
                const double center_y = hex_size * 1.5 * double(r);
                const double radius = settlement_core_radius(bucket) + footprint;
                const double dx = px - center_x;
                const double dy = py - center_y;
                if (dx * dx + dy * dy < radius * radius) {
                    return true;
                }
            }
            return false;
        }
        // Backward-compatible fallback for synthetic callers that predate the
        // offset index grid.
        if (fallback_cell >= 0 && fallback_cell < settlement_core_n) {
            const int bucket = std::min<int>(
                15, SETTLEMENT_CORE[fallback_cell]);
            if (bucket > 0) {
                const double radius = settlement_core_radius(bucket) + footprint;
                const double dx = px - fallback_x;
                const double dy = py - fallback_y;
                return dx * dx + dy * dy < radius * radius;
            }
        }
        return false;
    };

    // WorldData.sample_height / sample_flow：每个探针独立跨越圆柱接缝。
    auto sample = [&](const float *field, int w, int h, double x, double y) -> double {
        if (wrap_period_x > 0.0001f && (x < 0 || x >= wrap_period_x)) {
            x = posmodd(x, wrap_period_x);
        }
        const double u = bsize_x < 0.001 ? 0.5 : (x - origin_x) / bsize_x;
        const double v = bsize_y < 0.001 ? 0.5 : (y - origin_y) / bsize_y;
        const double fx = clampd(u, 0.0, 1.0) * (w - 1);
        const double fy = clampd(v, 0.0, 1.0) * (h - 1);
        const int x0 = int(fx), x1 = std::min(x0 + 1, w - 1);
        const int64_t row0 = int64_t(fy) * w, row1 = int64_t(std::min(int(fy) + 1, h - 1)) * w;
        return lerpd(lerpd(field[row0 + x0], field[row0 + x1], fx - x0),
                     lerpd(field[row1 + x0], field[row1 + x1], fx - x0), fy - int(fy));
    };
    // SAME_SOURCE: shrub/cell_suitability.gd::surface_weight。正曲率为凸脊，负值为沟谷。
    auto surface_weight = [&](double x, double y, double river) -> double {
        const double step = hex_size * 0.22;
        const double center = sample(HEIGHT, hm_w, hm_h, x, y);
        const double left = sample(HEIGHT, hm_w, hm_h, x - step, y);
        const double right = sample(HEIGHT, hm_w, hm_h, x + step, y);
        const double up = sample(HEIGHT, hm_w, hm_h, x, y - step);
        const double down = sample(HEIGHT, hm_w, hm_h, x, y + step);
        const double dx = right - left, dy = down - up;
        const double steep = smoothstep(0.045, 0.18, std::sqrt(dx * dx + dy * dy) / 0.44);
        const double relief = center - (left + right + up + down) * 0.25;
        const double ridge = std::copysign(smoothstep(0.0008, 0.008, std::abs(relief)), relief);
        const double bank = smoothstep(0.05, 0.80, river / std::max(0.001, double(river_clear)));
        return clampd(response.x + response.y * steep + response.z * ridge + response.w * bank, 0.08, 2.4);
    };

    auto world_noise_suit = [&](double px, double py) -> double {
        double hs = (hex_size > 1.0) ? hex_size : 1.0;
        double pxn = px / hs;
        double pyn = py / hs;
        double wx = (value_noise2(pxn * patch_freq * 0.55, pyn * patch_freq * 0.55, 313) - 0.5) * 7.0;
        double wy = (value_noise2(pxn * patch_freq * 0.55, pyn * patch_freq * 0.55, 719) - 0.5) * 7.0;
        double coarse = value_noise2((pxn + wx) * patch_freq, (pyn + wy) * patch_freq, 17);
        double mid = value_noise2(pxn * patch_freq * 3.1 + 19.0, pyn * patch_freq * 3.1 - 11.0, 41);
        double fine = value_noise2(pxn * patch_freq * 8.5 - 37.0, pyn * patch_freq * 8.5 + 23.0, 83);
        double patch = smoothstep(patch_cutoff, 1.0, coarse);
        patch = std::pow(patch, (double)patch_contrast);
        patch *= lerpd(1.0, lerpd(0.55, 1.35, mid), mid_mix);
        patch *= lerpd(1.0, lerpd(0.82, 1.18, fine), fine_mix);
        return clampd(patch, 0.0, 1.0);
    };
    auto world_micro_gap = [&](double px, double py, int64_t key, int64_t attempt) -> double {
        double hs = (hex_size > 1.0) ? hex_size : 1.0;
        double pxn = px / hs;
        double pyn = py / hs;
        double cont = value_noise2(pxn * 0.82 + 23.0, pyn * 0.82 - 17.0, 131);
        double dith = hash01(key, 9900 + attempt * 19);
        return clampd(cont * 0.72 + dith * 0.28, 0.0, 1.0);
    };

    auto crown_local_radius = [](int count) -> double {
        return count <= 1 ? 0.80 : std::min(0.58, 0.88 / std::sqrt(double(count)));
    };
    auto pack_form = [&](int sub_form, int count) -> double {
        const int n = std::max(1, std::min(kFormCountMax, count));
        return double(std::max(0, std::min(3, sub_form))) + (double(n) - 0.5) / double(kFormCountMax);
    };
    struct FormChoice {
        int sub_form = 0;
        int count = 1;
        double size = 0.0;
    };
    auto candidate_form = [&](int64_t key, int attempt, double wn, double cell_suit,
            double size_density, double surface) -> FormChoice {
        FormChoice f;
        // 斑块边缘的草簇更低、更疏，始终限制在原 profile 的尺寸及元素范围内。
        const double bias = use_surface ? clampd((surface - 1.0) * 0.35 + (wn - 0.5) * 0.38, -0.4, 0.4) : 0.0;
        const double size_hash = clampd(hash01(key, 400 + attempt) + bias, 0.0, 1.0);
        const double count_hash = clampd(hash01(key, 8100 + attempt) + bias, 0.0, 1.0);
        if (sub_form_enabled) {
            const double density = clampd(std::sqrt(clampd(wn, 0.0, 1.0)) * 0.6
                + std::min(cell_suit, 1.0) * 0.4, 0.0, 1.0);
            const double single_p = edge_single_bias * (1.0 - smoothstep(0.15, 0.55, wn));
            const double edge_roll = hash01(key, 8200 + attempt);
            if (density >= grove_threshold && edge_roll >= single_p) {
                f.sub_form = 2;
                const double t = (density - grove_threshold) / std::max(1.0 - grove_threshold, 0.001);
                const int lo = std::min(grove_min_raw, grove_max_raw);
                const int hi = std::max(grove_min_raw, grove_max_raw);
                f.count = (int)std::round(lerpd(double(lo), double(hi),
                    clampd(t * 0.8 + count_hash * 0.35, 0.0, 1.0)));
                f.count = std::max(5, std::min(kFormCountMax, f.count));
            } else if (density >= cluster_threshold && edge_roll >= single_p) {
                f.sub_form = 1;
                f.count = 2 + (int)std::floor(count_hash * 2.999);
            }
            const double crown_world = crown_diameter_hex * hex_size;
            f.size = crown_world / (2.0 * quad_half * crown_local_radius(f.count));
            f.size *= lerpd(0.88, 1.12, size_hash) * lerpd(0.92, 1.06, size_density);
            f.size *= (double)size_scale;
            return f;
        }
        f.size = hex_size * lerpd((double)min_size, (double)max_size, size_hash);
        f.size *= lerpd(0.85, 1.12, size_density);
        f.size *= (double)size_scale;
        const int lo_n = std::max(1, std::min(kFormCountMax, std::min(element_min_raw, element_max_raw)));
        const int hi_n = std::max(1, std::min(kFormCountMax, std::max(element_min_raw, element_max_raw)));
        f.count = lo_n + (int)std::floor(count_hash * double(hi_n - lo_n + 1) * 0.9999);
        return f;
    };

    // 候选累积（按 score 排序后取 instance_cap）。
    struct Inst {
        int32_t cell_idx;
        float px, py, rot, size, seed, variant, score;
        float r, g, b, a;
        float form;
    };
    std::vector<Inst> insts;
    insts.reserve((size_t)instance_cap * 2);

    auto t0 = std::chrono::high_resolution_clock::now();

    for (int c = 0; c < K; ++c) {
        const int64_t key = (int64_t)KEY[c];
        const int32_t cell_idx = CELL_IN[c];
        const double center_x = (double)CX[c];
        const double center_y = (double)CY[c];
        const double cell_suit = (double)SU[c];
        const double accept_p = (c < accp_n) ? (double)ACC[c] : cell_suit;
        const int attempts = AT[c];
        const double vitality = (double)VI[c];
        const double size_density = clampd((double)SD[c], 0.0, 1.0);
        const double base_r = (double)CR[c];
        const double base_g = (double)CG[c];
        const double base_b = (double)CB[c];
        const double base_a = (double)CA[c];
        for (int attempt = 0; attempt < attempts; ++attempt) {
            if (!mineral && vitality <= dead_thr) {
                double dn = hash01(key, 931 + attempt);
                if (dn < 1.0 - (double)dieback) {
                    continue;
                }
            }
            // _candidate_position
            // R2 low-discrepancy sequence over the hex disc.
            double angle = posmodd(hash01(key, 101 + angle_salt) + double(attempt) * 0.7548776662, 1.0) * TAU;
            double radius = std::sqrt(posmodd(hash01(key, 200) + double(attempt) * 0.5698402910, 1.0))
                * hex_size * (double)spawn_radius_factor;
            double bpx = center_x + std::cos(angle) * radius;
            double bpy = center_y + std::sin(angle) * radius;
            double wnx = (value_noise2(bpx * 0.033, bpy * 0.033, 911) - 0.5);
            double wny = (value_noise2(bpx * 0.033, bpy * 0.033, 977) - 0.5);
            double px = bpx + wnx * (hex_size * (double)warp_strength);
            double py = bpy + wny * (hex_size * (double)warp_strength);
            double wn = world_noise_suit(px, py);
            if (wn <= 0.001) {
                continue;
            }
            const GridLocation location = world_grid_location(px, py);
            const bool pos_is_water = world_is_water(location);
            if (spawn_domain == 0 && pos_is_water) {
                continue;
            }
            if (spawn_domain == 1 && !pos_is_water) {
                continue;
            }
            const bool check_river = spawn_domain != 1 && (river_clearance.is_valid() || has_flow);
            const double river = check_river
                ? (river_clearance.is_valid()
                    ? river_clearance.sample_flow(location.grid_index, px, py, wrap_period_x)
                    : sample(FLOW, flow_w, flow_h, px, py))
                : 0.0;
            if (check_river && river >= river_clear) {
                continue;
            }
            double micro = world_micro_gap(px, py, key, attempt);
            if (micro < (double)micro_gap) {
                continue;
            }
            // wn_acceptance 只塑造斑块门，不放大密度量级（镜像 shrub_layer.gd）。
            double noise_gate = std::pow(clampd(wn, 0.0, 1.0), 1.35);
            double patch_gate = clampd(noise_gate * (double)wn_acceptance, 0.0, 1.0);
            const double surface = use_surface ? surface_weight(px, py, river) : 1.0;
            double local_acc = clampd(accept_p * patch_gate * surface, 0.0, 1.0);
            if (hash01(key, 9300 + attempt) > local_acc) {
                continue;
            }
            const FormChoice form = candidate_form(key, attempt, wn, cell_suit, size_density, surface);
            const double size = form.size;
            if (spawn_domain != 1 && settlement_core_n > 0 && candidate_overlaps_settlement(
                    location, px, py, size, cell_idx, center_x, center_y)) {
                continue;
            }
            if (spawn_domain != 1 && location.valid && location.grid_index < offi_n &&
                    roads.overlaps(OFFI[location.grid_index], px, py, size, wrap_period_x)) {
                continue;
            }
            if (sub_form_enabled) {
                const double radius_a = size * quad_half * kPatchRadius;
                bool crowded = false;
                for (int j = (int)insts.size() - 1; j >= 0 && insts[j].cell_idx == cell_idx; --j) {
                    const Inst &o = insts[j];
                    const double limit = (radius_a + double(o.size) * quad_half * kPatchRadius) * kPatchOverlap;
                    const double dx = px - double(o.px);
                    const double dy = py - double(o.py);
                    if (dx * dx + dy * dy < limit * limit) {
                        crowded = true;
                        break;
                    }
                }
                if (crowded) {
                    continue;
                }
            }
            double variant = hash01(key, 300 + attempt);
            double rot = hash01(key, 500 + attempt) * TAU;
            if (rotation_mode == 1) {
                rot = 0.0;
            } else if (rotation_mode == 2) {
                rot = (hash01(key, 501 + attempt) * 2.0 - 1.0) * upright_jitter_rad;
            } else if (rotation_strength < 0.999) {
                rot = (hash01(key, 501 + attempt) * 2.0 - 1.0) * 3.14159265358979323846 * rotation_strength;
            }
            double seed = hash01(key, 600 + attempt);
            double score = wn * 0.66 + cell_suit * 0.27 + hash01(key, 7600 + attempt) * 0.07;
            score += (surface - 1.0) * 0.28;

            // _base_color_for_state：variant 明暗微调。
            double shade = (variant - 0.5) * 0.16;
            double rr2 = base_r, gg2 = base_g, bb2 = base_b;
            if (shade >= 0.0) {
                rr2 = base_r + (1.0 - base_r) * shade;
                gg2 = base_g + (1.0 - base_g) * shade;
                bb2 = base_b + (1.0 - base_b) * shade;
            } else {
                double f = 1.0 + shade;  // = 1 - (-shade)
                rr2 = base_r * f;
                gg2 = base_g * f;
                bb2 = base_b * f;
            }

            Inst it;
            it.cell_idx = cell_idx;
            it.px = (float)px;
            it.py = (float)py;
            it.rot = (float)rot;
            it.size = (float)size;
            it.seed = (float)seed;
            it.variant = (float)variant;
            it.score = (float)score;
            it.r = (float)rr2;
            it.g = (float)gg2;
            it.b = (float)bb2;
            it.a = (float)base_a;
            it.form = (float)pack_form(form.sub_form, form.count);
            insts.push_back(it);
        }
    }

    int n_total = (int)insts.size();
    int n_keep = n_total < instance_cap ? n_total : instance_cap;
    if (n_keep <= 0) {
        out["fallback"] = false;
        out["path"] = String("gdext");
        out["instance_count"] = 0;
        out["buffer"] = PackedFloat32Array();
        out["lod_ordered"] = bool(knobs.get("lod_order_enabled", false));
        out["far_count"] = 0;
        auto t1e = std::chrono::high_resolution_clock::now();
        out["elapsed_ms"] = std::chrono::duration<double, std::milli>(t1e - t0).count();
        return out;
    }
    if (n_total > instance_cap) {
        std::nth_element(insts.begin(), insts.begin() + (instance_cap - 1), insts.end(),
                         [](const Inst &a, const Inst &b) { return a.score > b.score; });
    }

    std::vector<Inst> draw_insts;
    draw_insts.reserve((size_t)n_keep + 32);
    const bool wrap_edges = wrap_period_x > 0.0001f && wrap_edge_margin > 0.0f;
    for (int i = 0; i < n_keep; ++i) {
        const Inst &it = insts[i];
        draw_insts.push_back(it);
        if (!wrap_edges) {
            continue;
        }
        if (it.px <= wrap_edge_margin) {
            Inst copy = it;
            copy.px += wrap_period_x;
            draw_insts.push_back(copy);
        }
        if (it.px >= wrap_period_x - wrap_edge_margin) {
            Inst copy = it;
            copy.px -= wrap_period_x;
            draw_insts.push_back(copy);
        }
    }

    const int n_draw = (int)draw_insts.size();

    // LOD 排序下沉（SAME_SOURCE: shrub_layer.gd::_lod_order_sources）：
    // MultiMesh.visible_instance_count 只暴露前缀 → 把远场代表实例排成按 cell 分层
    // 轮转的前缀，近场细节排后缀；同 seed 的东西向 wrap 副本保持原子 cluster，LOD
    // 前缀永远不会只显示源实例而丢掉接缝副本。knob 门控：全量重建路径不传
    // lod_order_enabled，保持 GDScript 端排序兜底（旧 DLL 行为一致）。
    const bool lod_order_enabled = bool(knobs.get("lod_order_enabled", false));
    int lod_far_count = n_draw;
    if (lod_order_enabled && n_draw > 1) {
        const double lod_multiplier = std::max(1.0, double(knobs.get("lod_near_density_multiplier", 1.0)));
        // 1) 按 (cell_idx, seed) 排序：同 cell 连续、cell 内 seed 升序，wrap 副本
        //    （与源实例共享精确 seed）天然相邻。
        std::vector<int32_t> order((size_t)n_draw);
        for (int32_t i = 0; i < n_draw; ++i) order[(size_t)i] = i;
        std::sort(order.begin(), order.end(), [&](int32_t a, int32_t b) {
            const Inst &ia = draw_insts[(size_t)a];
            const Inst &ib = draw_insts[(size_t)b];
            if (ia.cell_idx != ib.cell_idx) return ia.cell_idx < ib.cell_idx;
            if (ia.seed != ib.seed) return ia.seed < ib.seed;
            return a < b;
        });
        // 2) cell 连续段 + 链式同 seed cluster（相邻 |Δseed| ≤ 1e-6 合并）。
        struct CellRun { int32_t cluster_base; int32_t n_clusters; int32_t far_clusters; };
        std::vector<CellRun> runs;
        std::vector<std::pair<int32_t, int32_t> > clusters;  // order 内的 [start, end) 片段
        runs.reserve(64);
        clusters.reserve((size_t)n_draw);
        int32_t i = 0;
        while (i < n_draw) {
            const int32_t cell = draw_insts[(size_t)order[(size_t)i]].cell_idx;
            const int32_t run_cluster_base = (int32_t)clusters.size();
            int32_t cl_start = i;
            float last_seed = draw_insts[(size_t)order[(size_t)i]].seed;
            int32_t j = i + 1;
            while (j < n_draw && draw_insts[(size_t)order[(size_t)j]].cell_idx == cell) {
                const float s = draw_insts[(size_t)order[(size_t)j]].seed;
                if (std::fabs(s - last_seed) > 1.0e-6f) {
                    clusters.push_back(std::make_pair(cl_start, j));
                    cl_start = j;
                }
                last_seed = s;
                ++j;
            }
            clusters.push_back(std::make_pair(cl_start, j));
            const int32_t n_clusters = (int32_t)clusters.size() - run_cluster_base;
            const int32_t far_clusters = std::min(n_clusters,
                std::max(1, (int32_t)std::ceil((double)n_clusters / lod_multiplier)));
            runs.push_back(CellRun{run_cluster_base, n_clusters, far_clusters});
            i = j;
        }
        // 3) 远场前缀按 rank 跨 cell 轮转（紧急全局预算下每个被占据 cell 至少保住
        //    一个代表实例），近场 rank 续排后缀。
        int32_t max_far = 0;
        int32_t max_total = 0;
        for (size_t r = 0; r < runs.size(); ++r) {
            max_far = std::max(max_far, runs[r].far_clusters);
            max_total = std::max(max_total, runs[r].n_clusters);
        }
        std::vector<Inst> ordered;
        ordered.reserve((size_t)n_draw);
        for (int32_t rank = 0; rank < max_far; ++rank) {
            for (size_t r = 0; r < runs.size(); ++r) {
                const CellRun &run = runs[r];
                if (rank < run.far_clusters) {
                    const std::pair<int32_t, int32_t> &span = clusters[(size_t)(run.cluster_base + rank)];
                    for (int32_t k = span.first; k < span.second; ++k)
                        ordered.push_back(draw_insts[(size_t)order[(size_t)k]]);
                }
            }
        }
        lod_far_count = (int32_t)ordered.size();
        for (int32_t rank = 0; rank < max_total; ++rank) {
            for (size_t r = 0; r < runs.size(); ++r) {
                const CellRun &run = runs[r];
                const int32_t local = run.far_clusters + rank;
                if (local < run.n_clusters) {
                    const std::pair<int32_t, int32_t> &span = clusters[(size_t)(run.cluster_base + local)];
                    for (int32_t k = span.first; k < span.second; ++k)
                        ordered.push_back(draw_insts[(size_t)order[(size_t)k]]);
                }
            }
        }
        draw_insts.swap(ordered);
    }

    // MultiMesh 2D buffer：每实例 16 float（transform 8 + color 4 + custom 4）。
    PackedFloat32Array buffer;
    PackedInt32Array cell_indices;
    buffer.resize((int64_t)n_draw * 16);
    cell_indices.resize(n_draw);
    float *BUF = buffer.ptrw();
    int32_t *CELL_IDX = cell_indices.ptrw();
    const double inv_sx = (bsize_x > 0.001) ? (1.0 / (double)bsize_x) : 0.0;
    const double inv_sy = (bsize_y > 0.001) ? (1.0 / (double)bsize_y) : 0.0;
    for (int i = 0; i < n_draw; ++i) {
        const Inst &it = draw_insts[i];
        CELL_IDX[i] = it.cell_idx;
        double cs = std::cos((double)it.rot) * (double)it.size;
        double sn = std::sin((double)it.rot) * (double)it.size;
        // x_axis = (cs, sn); y_axis = (-sn, cs); origin = (px, py)
        int64_t b = (int64_t)i * 16;
        BUF[b + 0] = (float)cs;          // columns[0][0] = x_axis.x
        BUF[b + 1] = (float)(-sn);       // columns[1][0] = y_axis.x
        BUF[b + 2] = 0.0f;
        BUF[b + 3] = it.px;              // columns[2][0] = origin.x
        BUF[b + 4] = (float)sn;          // columns[0][1] = x_axis.y
        BUF[b + 5] = (float)cs;          // columns[1][1] = y_axis.y
        BUF[b + 6] = 0.0f;
        BUF[b + 7] = it.py;              // columns[2][1] = origin.y
        BUF[b + 8] = it.r;
        BUF[b + 9] = it.g;
        BUF[b + 10] = it.b;
        BUF[b + 11] = it.a;
        double sample_x = (wrap_period_x > 0.0001f) ? posmodd((double)it.px, (double)wrap_period_x) : (double)it.px;
        double uvx = clampd((sample_x - origin_x) * inv_sx, 0.0, 1.0);
        double uvy = clampd(((double)it.py - origin_y) * inv_sy, 0.0, 1.0);
        BUF[b + 12] = (float)uvx;
        BUF[b + 13] = (float)uvy;
        BUF[b + 14] = it.seed;
        BUF[b + 15] = it.form;
    }

    auto t1 = std::chrono::high_resolution_clock::now();
    out["fallback"] = false;
    out["path"] = String("gdext");
    out["instance_count"] = n_draw;
    out["candidate_count"] = n_total;
    out["wrap_edge_copy_count"] = n_draw - n_keep;
    out["buffer"] = buffer;
    out["cell_indices"] = cell_indices;
    // lod_ordered=true 时 buffer/cell_indices 已按 LOD 前缀序排好，GDScript 端直接
    // 上传；false（knob 未启用）时 GDScript 端复刻排序兜底，两条路径语义同一契约。
    out["lod_ordered"] = lod_order_enabled;
    out["far_count"] = lod_far_count;
    out["elapsed_ms"] = std::chrono::duration<double, std::milli>(t1 - t0).count();
    return out;
}


} // namespace pk
