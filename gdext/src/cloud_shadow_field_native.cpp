#include "cloud_shadow_field_native.h"

#include <algorithm>
#include <cmath>
#include <cstring>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>

using namespace godot;

namespace pk {

namespace {

constexpr float kSqrt3 = 1.7320508075688772f;

inline float clamp01(float v) {
    return v < 0.0f ? 0.0f : (v > 1.0f ? 1.0f : v);
}

inline float clampf_range(float v, float lo, float hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

inline float smoothstep_f(float edge0, float edge1, float x) {
    const float denom = edge1 - edge0;
    if (denom <= 1e-6f) {
        return x >= edge1 ? 1.0f : 0.0f;
    }
    const float t = clamp01((x - edge0) / denom);
    return t * t * (3.0f - 2.0f * t);
}

inline int posmod_int(int a, int m) {
    if (m <= 0) {
        return a;
    }
    int r = a % m;
    return r < 0 ? r + m : r;
}

inline float posmod_float(float a, float m) {
    if (m <= 1e-6f) {
        return a;
    }
    float r = std::fmod(a, m);
    return r < 0.0f ? r + m : r;
}

inline float hash2d_periodic(int ix, int iy, int px, int py, uint32_t seed) {
    const int wx = posmod_int(ix, px);
    const int wy = posmod_int(iy, py);
    uint32_t h = static_cast<uint32_t>(wx) * 374761393u
            + static_cast<uint32_t>(wy) * 668265263u
            + seed * 2246822519u;
    h = (h ^ (h >> 13)) * 1274126177u;
    h ^= (h >> 16);
    return static_cast<float>(h & 0x00FFFFFFu) * (1.0f / 16777215.0f);
}

inline void cube_round(float qf, float rf, int &out_q, int &out_r) {
    const float sf = -qf - rf;
    float rq = std::floor(qf + 0.5f);
    float rr = std::floor(rf + 0.5f);
    float rs = std::floor(sf + 0.5f);
    const float dq = std::fabs(rq - qf);
    const float dr = std::fabs(rr - rf);
    const float ds = std::fabs(rs - sf);
    if (dq > dr && dq > ds) {
        rq = -rr - rs;
    } else if (dr > ds) {
        rr = -rq - rs;
    }
    out_q = static_cast<int>(rq);
    out_r = static_cast<int>(rr);
}

inline float catmull_rom_1d(float p0, float p1, float p2, float p3, float t) {
    const float t2 = t * t;
    const float t3 = t2 * t;
    return 0.5f * ((2.0f * p1)
            + (-p0 + p2) * t
            + (2.0f * p0 - 5.0f * p1 + 4.0f * p2 - p3) * t2
            + (-p0 + 3.0f * p1 - 3.0f * p2 + p3) * t3);
}

} // namespace

void NativeCloudShadowField::_bind_methods() {
    ClassDB::bind_method(D_METHOD("configure", "width", "height", "bounds",
            "wrap_origin_x", "wrap_period_x", "hex_world_diameter",
            "map_width", "map_height", "offset_to_cell_id"),
            &NativeCloudShadowField::configure);
    ClassDB::bind_method(D_METHOD("update_weather_and_wind",
            "weather_bytes", "wind_bytes", "snap_immediately"),
            &NativeCloudShadowField::update_weather_and_wind);
    ClassDB::bind_method(D_METHOD("set_params", "params"),
            &NativeCloudShadowField::set_params);
    ClassDB::bind_method(D_METHOD("reset_history", "world_time"),
            &NativeCloudShadowField::reset_history);
    ClassDB::bind_method(D_METHOD("step", "real_dt", "advect_dt", "world_time"),
            &NativeCloudShadowField::step);
    ClassDB::bind_method(D_METHOD("update_surface_wind", "inputs"),
            &NativeCloudShadowField::update_surface_wind);
    ClassDB::bind_method(D_METHOD("step_surface_wind", "dt", "time"),
            &NativeCloudShadowField::step_surface_wind);
    ClassDB::bind_method(D_METHOD("get_width"), &NativeCloudShadowField::get_width);
    ClassDB::bind_method(D_METHOD("get_height"), &NativeCloudShadowField::get_height);
}

void NativeCloudShadowField::configure(int width, int height, const Rect2 &bounds,
        float wrap_origin_x, float wrap_period_x, float hex_world_diameter,
        int map_width, int map_height, const PackedInt32Array &offset_to_cell_id) {
    _width = std::clamp(width, 16, 512);
    _height = std::clamp(height, 16, 256);
    _bounds = bounds;
    _wrap_origin_x = wrap_origin_x;
    _wrap_period_x = std::max(wrap_period_x, 0.0f);
    _hex_world_diameter = std::max(hex_world_diameter, 1.0f);
    _initialized = false;
    _surface_frames.clear();
    _seed_surface = true;
    _has_weather = false;
    _has_wind = false;

    const size_t count = static_cast<size_t>(_width) * static_cast<size_t>(_height);
    _cell_ids.assign(count, -1);
    _base_u.assign(count, 0.0f);
    _base_v.assign(count, 0.0f);
    _target_wind_x.assign(count, 0.0f);
    _target_wind_y.assign(count, 0.0f);
    _smooth_wind_x.assign(count, 0.0f);
    _smooth_wind_y.assign(count, 0.0f);
    _target_coverage.assign(count, 0.0f);
    _smooth_coverage.assign(count, 0.0f);
    _scratch_a.assign(count, 0.0f);
    _scratch_b.assign(count, 0.0f);
    _cloud_mass.assign(count, 0.5f);
    _cloud_mass_next.assign(count, 0.5f);
    _surface_gust.assign(count, 0.5f);
    _surface_gust_next.assign(count, 0.5f);
    _surface_target_wind_x.assign(count, 0.0f);
    _surface_target_wind_y.assign(count, 0.0f);
    _surface_smooth_wind_x.assign(count, 0.0f);
    _surface_smooth_wind_y.assign(count, 0.0f);
    _surface_target_coverage.assign(count, 0.0f);
    _surface_smooth_coverage.assign(count, 0.0f);
    _surface_height.assign(count, 0.0f);
    _output_bytes.resize(static_cast<int64_t>(count));
    if (count > 0) {
        std::fill_n(_output_bytes.ptrw(), count, static_cast<uint8_t>(0));
    }

    const float radius = std::max(_hex_world_diameter * 0.5f, 1.0f);
    const float world_wrap = _wrap_period_x > 1e-4f
            ? _wrap_period_x
            : std::max(static_cast<float>(_bounds.size.x), 1.0f);
    const float inv_w = 1.0f / static_cast<float>(_width);
    const float inv_h = 1.0f / static_cast<float>(_height);
    const int32_t *cell_map_ptr = offset_to_cell_id.ptr();
    const int64_t cell_map_size = offset_to_cell_id.size();
    const bool valid_map = map_width > 0 && map_height > 0
            && cell_map_size >= static_cast<int64_t>(map_width) * static_cast<int64_t>(map_height);

    for (int y = 0; y < _height; ++y) {
        const float uv_y = (static_cast<float>(y) + 0.5f) * inv_h;
        const float world_y = static_cast<float>(_bounds.position.y) + uv_y * static_cast<float>(_bounds.size.y);
        for (int x = 0; x < _width; ++x) {
            const float uv_x = (static_cast<float>(x) + 0.5f) * inv_w;
            float world_x = static_cast<float>(_bounds.position.x) + uv_x * static_cast<float>(_bounds.size.x);
            if (_wrap_period_x > 1e-4f) {
                world_x = _wrap_origin_x + posmod_float(world_x - _wrap_origin_x, _wrap_period_x);
            }
            const size_t idx = static_cast<size_t>(y) * static_cast<size_t>(_width) + static_cast<size_t>(x);
            _base_u[idx] = (world_x - _wrap_origin_x) / world_wrap;
            _base_v[idx] = (world_y - static_cast<float>(_bounds.position.y)) / world_wrap;

            if (valid_map) {
                const float qf = (kSqrt3 / 3.0f * world_x - world_y / 3.0f) / radius;
                const float rf = (2.0f / 3.0f * world_y) / radius;
                int q = 0;
                int r = 0;
                cube_round(qf, rf, q, r);
                const int col = posmod_int(q + (r - (r & 1)) / 2, map_width);
                const int row = std::clamp(r, 0, map_height - 1);
                _cell_ids[idx] = cell_map_ptr[row * map_width + col];
            }
        }
    }

    if (_noise_lut.empty()) {
        build_noise_lut();
    }
    seed_cloud_mass(0.0f);
}

void NativeCloudShadowField::set_params(const Dictionary &params) {
    auto read_f = [&](const char *key, float &dst, float lo, float hi) {
        if (params.has(key)) {
            const float v = static_cast<float>(double(params[key]));
            if (std::isfinite(v)) {
                dst = clampf_range(v, lo, hi);
            }
        }
    };
    read_f("cloud_shadow_coverage_gain", _coverage_gain, 0.25f, 3.0f);
    read_f("cloud_shadow_motion_speed", _motion_speed, 0.0f, 2.0f);
    read_f("cloud_shadow_uv_scroll_gain", _uv_scroll_gain, 0.0f, 128.0f);
    read_f("cloud_shadow_morph_speed", _morph_speed, 0.0f, 8.0f);
    read_f("cloud_shadow_shape_contrast", _shape_contrast, 0.0f, 1.0f);
    read_f("cloud_shadow_noise_warp", _noise_warp, 0.0f, 1.0f);
    read_f("cloud_shadow_dynamic_warp_gain", _dynamic_warp_gain, 0.0f, 6.0f);
    read_f("cloud_shadow_edge_softness", _edge_softness, 0.0f, 2.0f);
    read_f("cloud_shadow_mask_bias", _mask_bias, 0.0f, 0.8f);
    read_f("cloud_shadow_tile_repeat", _tile_repeat, 1.0f, 8.0f);
    _tile_repeat = std::max(1.0f, std::floor(_tile_repeat + 0.5f));
    read_f("cloud_shadow_interior_detail", _interior_detail, 0.0f, 1.0f);
    read_f("cloud_shadow_world_scale", _world_scale, 0.001f, 0.1f);
    read_f("cloud_shadow_erosion", _erosion, 0.0f, 1.0f);
}

void NativeCloudShadowField::update_weather_and_wind(const PackedByteArray &weather_bytes,
        const PackedByteArray &wind_bytes, bool snap_immediately) {
    const size_t count = static_cast<size_t>(_width) * static_cast<size_t>(_height);
    if (count == 0) {
        return;
    }

    const uint8_t *weather_ptr = weather_bytes.ptr();
    const int64_t weather_cells = weather_bytes.size() / 4;
    const uint8_t *wind_ptr = wind_bytes.ptr();
    const int64_t wind_cells = wind_bytes.size() / 4;
    _has_weather = weather_cells > 0;
    _has_wind = wind_cells > 0;

    for (size_t i = 0; i < count; ++i) {
        const int32_t cid = _cell_ids[i];
        float cov = 0.0f;
        if (_has_weather && cid >= 0 && cid < weather_cells) {
            const int64_t o = static_cast<int64_t>(cid) * 4;
            const float cloud = static_cast<float>(weather_ptr[o + 2]) * (1.0f / 255.0f);
            const float vapor = static_cast<float>(weather_ptr[o + 3]) * (1.0f / 255.0f);
            cov = clamp01(cloud + 0.45f * vapor);
        }
        _scratch_a[i] = cov;

        float wx = 0.0f;
        float wy = 0.0f;
        if (_has_wind && cid >= 0 && cid < wind_cells) {
            const int64_t o = static_cast<int64_t>(cid) * 4;
            const float dx = static_cast<float>(wind_ptr[o + 0]) * (2.0f / 255.0f) - 1.0f;
            const float dy = static_cast<float>(wind_ptr[o + 1]) * (2.0f / 255.0f) - 1.0f;
            const float len = std::sqrt(dx * dx + dy * dy);
            if (len > 0.01f) {
                const float spd = 0.25f + static_cast<float>(wind_ptr[o + 2]) * (1.0f / 255.0f);
                const float inv = spd / len;
                wx = dx * inv;
                wy = dy * inv;
            }
        }
        _target_wind_x[i] = wx;
        _target_wind_y[i] = wy;
    }

    // One gentle 3x3 spatial blur on target coverage & wind removes hex-cell
    // stair-stepping so the cloud mask and wind field are smooth across the map.
    const bool wrap_x = _wrap_period_x > 1e-4f;
    for (int y = 0; y < _height; ++y) {
        const int ym = std::max(y - 1, 0);
        const int yp = std::min(y + 1, _height - 1);
        for (int x = 0; x < _width; ++x) {
            const int xm = wrap_x ? posmod_int(x - 1, _width) : std::max(x - 1, 0);
            const int xp = wrap_x ? posmod_int(x + 1, _width) : std::min(x + 1, _width - 1);
            const size_t i00 = static_cast<size_t>(ym) * _width + xm;
            const size_t i10 = static_cast<size_t>(ym) * _width + x;
            const size_t i20 = static_cast<size_t>(ym) * _width + xp;
            const size_t i01 = static_cast<size_t>(y) * _width + xm;
            const size_t i11 = static_cast<size_t>(y) * _width + x;
            const size_t i21 = static_cast<size_t>(y) * _width + xp;
            const size_t i02 = static_cast<size_t>(yp) * _width + xm;
            const size_t i12 = static_cast<size_t>(yp) * _width + x;
            const size_t i22 = static_cast<size_t>(yp) * _width + xp;

            _target_coverage[i11] = (
                    _scratch_a[i00] + 2.0f * _scratch_a[i10] + _scratch_a[i20]
                    + 2.0f * _scratch_a[i01] + 4.0f * _scratch_a[i11] + 2.0f * _scratch_a[i21]
                    + _scratch_a[i02] + 2.0f * _scratch_a[i12] + _scratch_a[i22]) * (1.0f / 16.0f);

            _scratch_b[i11] = (
                    _target_wind_x[i00] + 2.0f * _target_wind_x[i10] + _target_wind_x[i20]
                    + 2.0f * _target_wind_x[i01] + 4.0f * _target_wind_x[i11] + 2.0f * _target_wind_x[i21]
                    + _target_wind_x[i02] + 2.0f * _target_wind_x[i12] + _target_wind_x[i22]) * (1.0f / 16.0f);
        }
    }
    _target_wind_x.swap(_scratch_b);

    for (int y = 0; y < _height; ++y) {
        const int ym = std::max(y - 1, 0);
        const int yp = std::min(y + 1, _height - 1);
        for (int x = 0; x < _width; ++x) {
            const int xm = wrap_x ? posmod_int(x - 1, _width) : std::max(x - 1, 0);
            const int xp = wrap_x ? posmod_int(x + 1, _width) : std::min(x + 1, _width - 1);
            const size_t i00 = static_cast<size_t>(ym) * _width + xm;
            const size_t i10 = static_cast<size_t>(ym) * _width + x;
            const size_t i20 = static_cast<size_t>(ym) * _width + xp;
            const size_t i01 = static_cast<size_t>(y) * _width + xm;
            const size_t i11 = static_cast<size_t>(y) * _width + x;
            const size_t i21 = static_cast<size_t>(y) * _width + xp;
            const size_t i02 = static_cast<size_t>(yp) * _width + xm;
            const size_t i12 = static_cast<size_t>(yp) * _width + x;
            const size_t i22 = static_cast<size_t>(yp) * _width + xp;

            _scratch_b[i11] = (
                    _target_wind_y[i00] + 2.0f * _target_wind_y[i10] + _target_wind_y[i20]
                    + 2.0f * _target_wind_y[i01] + 4.0f * _target_wind_y[i11] + 2.0f * _target_wind_y[i21]
                    + _target_wind_y[i02] + 2.0f * _target_wind_y[i12] + _target_wind_y[i22]) * (1.0f / 16.0f);
        }
    }
    _target_wind_y.swap(_scratch_b);

    if (snap_immediately || !_initialized) {
        _smooth_coverage = _target_coverage;
        _smooth_wind_x = _target_wind_x;
        _smooth_wind_y = _target_wind_y;
        _initialized = true;
    }
}

void NativeCloudShadowField::build_noise_lut() {
    constexpr int kLutSize = 64;
    _noise_lut.resize(static_cast<size_t>(kLutSize) * static_cast<size_t>(kLutSize));
    auto eval_periodic = [](float u, float v, int period, uint32_t seed) -> float {
        const float fx_pos = u * static_cast<float>(period);
        const float fy_pos = v * static_cast<float>(period);
        const int ix = static_cast<int>(std::floor(fx_pos));
        const int iy = static_cast<int>(std::floor(fy_pos));
        const float fx = fx_pos - static_cast<float>(ix);
        const float fy = fy_pos - static_cast<float>(iy);
        const float sx = fx * fx * (3.0f - 2.0f * fx);
        const float sy = fy * fy * (3.0f - 2.0f * fy);
        const float n00 = hash2d_periodic(ix, iy, period, period, seed);
        const float n10 = hash2d_periodic(ix + 1, iy, period, period, seed);
        const float n01 = hash2d_periodic(ix, iy + 1, period, period, seed);
        const float n11 = hash2d_periodic(ix + 1, iy + 1, period, period, seed);
        const float nx0 = n00 + (n10 - n00) * sx;
        const float nx1 = n01 + (n11 - n01) * sx;
        return nx0 + (nx1 - nx0) * sy;
    };
    const float inv = 1.0f / static_cast<float>(kLutSize);
    for (int y = 0; y < kLutSize; ++y) {
        const float v = static_cast<float>(y) * inv;
        for (int x = 0; x < kLutSize; ++x) {
            const float u = static_cast<float>(x) * inv;
            const float lo = eval_periodic(u, v, 8, 101u);
            const float hi = eval_periodic(u, v, 16, 211u);
            _noise_lut[static_cast<size_t>(y) * kLutSize + static_cast<size_t>(x)] = lo * 0.72f + hi * 0.28f;
        }
    }
}

inline float NativeCloudShadowField::sample_lut_noise(float u, float v) const {
    constexpr int kMask = 63;
    const float fx_pos = u * 64.0f;
    const float fy_pos = v * 64.0f;
    const int ix = static_cast<int>(std::floor(fx_pos));
    const int iy = static_cast<int>(std::floor(fy_pos));
    const float fx = fx_pos - static_cast<float>(ix);
    const float fy = fy_pos - static_cast<float>(iy);
    const int x0 = ix & kMask;
    const int y0 = iy & kMask;
    const int x1 = (ix + 1) & kMask;
    const int y1 = (iy + 1) & kMask;
    const float *lut = _noise_lut.data();
    const float n00 = lut[(y0 << 6) | x0];
    const float n10 = lut[(y0 << 6) | x1];
    const float n01 = lut[(y1 << 6) | x0];
    const float n11 = lut[(y1 << 6) | x1];
    const float nx0 = n00 + (n10 - n00) * fx;
    const float nx1 = n01 + (n11 - n01) * fx;
    return nx0 + (nx1 - nx0) * fy;
}

inline float NativeCloudShadowField::eval_source_mass(int x, int y, float morph_t) const {
    const size_t idx = static_cast<size_t>(y) * static_cast<size_t>(_width) + static_cast<size_t>(x);
    const float repeat = _tile_repeat;
    const float u = _base_u[idx] * repeat;
    const float v = _base_v[idx] * repeat;
    // Two L1-cached seamless lookups give fluffy macro clouds + slow morphing.
    const float macro = sample_lut_noise(u + morph_t * 0.35f, v - morph_t * 0.22f);
    const float mid = sample_lut_noise(u * 2.0f - morph_t * 0.45f + 0.23f, v * 2.0f + morph_t * 0.38f + 0.41f);
    float shape = macro * 0.76f + mid * 0.24f - (mid - 0.5f) * (_erosion * 0.28f);
    return clamp01(0.5f + (shape - 0.5f) * 1.48f);
}

void NativeCloudShadowField::seed_cloud_mass(float world_time) {
    if (_width <= 0 || _height <= 0) {
        return;
    }
    if (_noise_lut.empty()) {
        build_noise_lut();
    }
    const float morph_t = world_time * (0.008f * std::max(_morph_speed, 0.0f));
    for (int y = 0; y < _height; ++y) {
        for (int x = 0; x < _width; ++x) {
            const size_t idx = static_cast<size_t>(y) * static_cast<size_t>(_width) + static_cast<size_t>(x);
            _cloud_mass[idx] = eval_source_mass(x, y, morph_t);
        }
    }
}

void NativeCloudShadowField::reset_history(float world_time) {
    seed_cloud_mass(world_time);
}

inline float NativeCloudShadowField::sample_mass_catmull_rom(float sx, float sy) const {
    return sample_field_catmull_rom(_cloud_mass, sx, sy);
}

inline float NativeCloudShadowField::sample_field_bilinear(const std::vector<float> &field,
        float sx, float sy) const {
    const bool wrap_x = _wrap_period_x > 1e-4f;
    const float w_f = static_cast<float>(_width);
    const float h_f = static_cast<float>(_height);
    if (wrap_x) {
        sx -= std::floor(sx / w_f) * w_f;
    } else {
        sx = clampf_range(sx, 0.0f, w_f - 1.001f);
    }
    sy = clampf_range(sy, 0.0f, h_f - 1.001f);
    const int x0 = static_cast<int>(sx);
    const int y0 = static_cast<int>(sy);
    const float fx = sx - static_cast<float>(x0);
    const float fy = sy - static_cast<float>(y0);
    const int x1 = wrap_x ? (x0 + 1 >= _width ? 0 : x0 + 1) : std::min(x0 + 1, _width - 1);
    const int y1 = std::min(y0 + 1, _height - 1);
    const float *src = field.data();
    const float *r0 = src + static_cast<size_t>(y0) * _width;
    const float *r1 = src + static_cast<size_t>(y1) * _width;
    const float top = r0[x0] + (r0[x1] - r0[x0]) * fx;
    const float bottom = r1[x0] + (r1[x1] - r1[x0]) * fx;
    return top + (bottom - top) * fy;
}

inline float NativeCloudShadowField::sample_field_catmull_rom(const std::vector<float> &field,
        float sx, float sy) const {
    const bool wrap_x = _wrap_period_x > 1e-4f;
    const float w_f = static_cast<float>(_width);
    const float h_f = static_cast<float>(_height);
    if (wrap_x) {
        while (sx < 0.0f) sx += w_f;
        while (sx >= w_f) sx -= w_f;
    } else {
        sx = clampf_range(sx, 0.0f, w_f - 1.001f);
    }
    sy = clampf_range(sy, 0.0f, h_f - 1.001f);

    const int ix = static_cast<int>(sx);
    const int iy = static_cast<int>(sy);
    const float fx = sx - static_cast<float>(ix);
    const float fy = sy - static_cast<float>(iy);

    const int w = _width;
    const int h = _height;
    int x0 = ix - 1;
    int x1 = ix;
    int x2 = ix + 1;
    int x3 = ix + 2;
    if (wrap_x) {
        if (x0 < 0) x0 += w;
        if (x2 >= w) x2 -= w;
        if (x3 >= w) x3 -= w;
    } else {
        if (x0 < 0) x0 = 0;
        if (x2 >= w) x2 = w - 1;
        if (x3 >= w) x3 = w - 1;
    }
    const int y0 = iy > 0 ? iy - 1 : 0;
    const int y1 = iy;
    const int y2 = iy + 1 < h ? iy + 1 : h - 1;
    const int y3 = iy + 2 < h ? iy + 2 : h - 1;

    const float *mass = field.data();
    const float *r0 = mass + static_cast<size_t>(y0) * w;
    const float *r1 = mass + static_cast<size_t>(y1) * w;
    const float *r2 = mass + static_cast<size_t>(y2) * w;
    const float *r3 = mass + static_cast<size_t>(y3) * w;

    const float v0 = catmull_rom_1d(r0[x0], r0[x1], r0[x2], r0[x3], fx);
    const float v1 = catmull_rom_1d(r1[x0], r1[x1], r1[x2], r1[x3], fx);
    const float v2 = catmull_rom_1d(r2[x0], r2[x1], r2[x2], r2[x3], fx);
    const float v3 = catmull_rom_1d(r3[x0], r3[x1], r3[x2], r3[x3], fx);
    const float val = catmull_rom_1d(v0, v1, v2, v3, fy);

    const float c00 = r1[x1];
    const float c10 = r1[x2];
    const float c01 = r2[x1];
    const float c11 = r2[x2];
    const float lo = std::min(std::min(c00, c10), std::min(c01, c11));
    const float hi = std::max(std::max(c00, c10), std::max(c01, c11));
    return clampf_range(val, lo, hi);
}

#include "cloud_shadow_surface_wind.inc"

PackedByteArray NativeCloudShadowField::step(float real_dt, float advect_dt, float world_time) {
    const size_t count = static_cast<size_t>(_width) * static_cast<size_t>(_height);
    if (count == 0) {
        return _output_bytes;
    }

    const float safe_real_dt = clampf_range(real_dt, 0.0f, 0.1f);
    const float safe_advect_dt = clampf_range(advect_dt, 0.0f, 0.25f);
    const float wind_alpha = _initialized ? (1.0f - std::exp(-safe_real_dt / 0.45f)) : 1.0f;
    const float cov_alpha = _initialized ? (1.0f - std::exp(-safe_real_dt / 0.22f)) : 1.0f;

    const float world_wrap = _wrap_period_x > 1e-4f
            ? _wrap_period_x
            : std::max(static_cast<float>(_bounds.size.x), 1.0f);
    const float tile_period = world_wrap / std::max(1.0f, _tile_repeat);
    const float drift_rate_tile = _motion_speed * _uv_scroll_gain * 0.50f
            / std::max(world_wrap * _world_scale, 1.0f);
    const float step_world = drift_rate_tile * tile_period * safe_advect_dt;
    const float px_per_world_x = static_cast<float>(_width) / std::max(static_cast<float>(_bounds.size.x), 1.0f);
    const float px_per_world_y = static_cast<float>(_height) / std::max(static_cast<float>(_bounds.size.y), 1.0f);

    const float morph_rate = 0.03f + 0.14f * std::max(_morph_speed, 0.0f);
    const float morph_relax = 1.0f - std::exp(-safe_advect_dt * morph_rate);
    const float morph_t = world_time * (0.008f * std::max(_morph_speed, 0.0f));

    const float edge_softness = clampf_range(_edge_softness, 0.0f, 2.0f);
    const float mask_softness = clamp01(edge_softness);
    const float mask_lo = std::max(_mask_bias - 0.06f * mask_softness, 0.0f);
    const float mask_hi = std::min(_mask_bias + 0.80f + 0.16f * mask_softness, 1.0f);
    const float cloud_floor = 0.24f + (0.02f - 0.24f) * clamp01(_shape_contrast);
    const float edge_lo = std::max(0.05f, 0.28f - 0.13f * edge_softness);
    const float edge_hi = std::min(1.04f, 0.82f + 0.13f * edge_softness);

    uint8_t *out_ptr = _output_bytes.ptrw();

    for (int y = 0; y < _height; ++y) {
        const size_t row_off = static_cast<size_t>(y) * static_cast<size_t>(_width);
        for (int x = 0; x < _width; ++x) {
            const size_t idx = row_off + static_cast<size_t>(x);
            const float wx = _smooth_wind_x[idx] + (_target_wind_x[idx] - _smooth_wind_x[idx]) * wind_alpha;
            const float wy = _smooth_wind_y[idx] + (_target_wind_y[idx] - _smooth_wind_y[idx]) * wind_alpha;
            const float cov = _smooth_coverage[idx] + (_target_coverage[idx] - _smooth_coverage[idx]) * cov_alpha;
            _smooth_wind_x[idx] = wx;
            _smooth_wind_y[idx] = wy;
            _smooth_coverage[idx] = cov;

            float mass = _cloud_mass[idx];
            if (safe_advect_dt > 1e-6f) {
                const float sx = static_cast<float>(x) - wx * step_world * px_per_world_x;
                const float sy = static_cast<float>(y) - wy * step_world * px_per_world_y;
                const float advected = sample_mass_catmull_rom(sx, sy);
                if (morph_relax > 1e-6f) {
                    const float src = eval_source_mass(x, y, morph_t);
                    mass = advected + (src - advected) * morph_relax;
                } else {
                    mass = advected;
                }
                // Mild contrast self-stabilization around 0.5 prevents long-term washout.
                mass = clamp01(0.5f + (mass - 0.5f) * 1.008f);
            }
            _cloud_mass_next[idx] = mass;

            float shadow = 0.0f;
            if (_has_weather && cov > 0.001f) {
                const float masked_cov = clamp01(cov * _coverage_gain);
                const float mask = smoothstep_f(mask_lo, mask_hi, masked_cov);
                const float density = smoothstep_f(edge_lo, edge_hi, mass);
                shadow = mask * (cloud_floor + (1.0f - cloud_floor) * density);
            }
            out_ptr[idx] = static_cast<uint8_t>(clamp01(shadow) * 255.0f + 0.5f);
        }
    }

    _cloud_mass.swap(_cloud_mass_next);
    return _output_bytes;
}

} // namespace pk
