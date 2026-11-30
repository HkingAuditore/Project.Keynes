#include "world_ext.h"

#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/string.hpp>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <vector>

namespace pk {

godot::Dictionary DCWorldExt::run_bake_ptt_gi_pass(godot::Dictionary knobs) {
    using godot::Array;
    using godot::Dictionary;
    using godot::PackedByteArray;
    using godot::PackedFloat32Array;
    using godot::String;

    Dictionary out;
    out["fallback"] = true;
    out["reason"] = String();
    out["path"] = String("gdscript");
    out["elapsed_ms"] = -1.0;

    auto fail = [&](const char *why) -> Dictionary {
        out["reason"] = String(why);
        return out;
    };

    const int hm_w = int(knobs.get("hm_width", 0));
    const int hm_h = int(knobs.get("hm_height", 0));
    if (hm_w <= 0 || hm_h <= 0) return fail("invalid_height_size");
    const int64_t hm_count = int64_t(hm_w) * int64_t(hm_h);
    if (hm_count <= 0 || hm_count > INT32_MAX) return fail("height_size_overflow");

    PackedFloat32Array height_buf = knobs.get("height_buffer", PackedFloat32Array());
    if (height_buf.size() < hm_count) return fail("height_buffer_too_small");

    const int gw = std::clamp(int(knobs.get("gi_width", 128)), 16, 255);
    const int gh = std::clamp(int(knobs.get("gi_height", 64)), 16, 255);
    const int n_texels = gw * gh;
    const int n_rays = std::clamp(int(knobs.get("ray_count", 24)), 8, 64);
    const int max_steps = std::clamp(std::min(std::max(gw, gh), 28), 8, 64);

    const double world_size_x = double(knobs.get("world_size_x", double(hm_w)));
    const double world_size_y = double(knobs.get("world_size_y", double(hm_h)));
    const double ws_x = world_size_x > 0.001 ? world_size_x : double(hm_w);
    const double ws_y = world_size_y > 0.001 ? world_size_y : double(hm_h);
    const double height_scale = std::max(double(knobs.get("height_world_scale", 1.0)), 1e-4);
    const double sea_level = double(knobs.get("sea_level", 0.0));
    const bool wrap_x = bool(knobs.get("wrap_x", false));

    const float *const height = height_buf.ptr();
    std::vector<float> z_grid = std::vector<float>(static_cast<size_t>(n_texels));
    double max_z_global = -1e20;
    double min_z_global = 1e20;
    const double fx_step = double(hm_w) / double(gw);
    const double fy_step = double(hm_h) / double(gh);

    for (int gy = 0; gy < gh; ++gy) {
        const int sy0 = std::clamp(int(std::floor(double(gy) * fy_step)), 0, hm_h - 1);
        const int sy1 = std::clamp(int(std::ceil(double(gy + 1) * fy_step)), sy0 + 1, hm_h);
        const int row_off = gy * gw;
        for (int gx = 0; gx < gw; ++gx) {
            const int sx0 = std::clamp(int(std::floor(double(gx) * fx_step)), 0, hm_w - 1);
            const int sx1 = std::clamp(int(std::ceil(double(gx + 1) * fx_step)), sx0 + 1, hm_w);
            double h_sum = 0.0;
            int count = 0;
            for (int sy = sy0; sy < sy1; ++sy) {
                const int src_row = sy * hm_w;
                for (int sx = sx0; sx < sx1; ++sx) {
                    h_sum += double(height[src_row + sx]);
                    ++count;
                }
            }
            const double h_avg = count > 0 ? h_sum / double(count) : sea_level;
            const float z_val = float(std::max(h_avg, sea_level) * height_scale);
            z_grid[size_t(row_off + gx)] = z_val;
            max_z_global = std::max(max_z_global, double(z_val));
            min_z_global = std::min(min_z_global, double(z_val));
        }
    }

    const double dx = ws_x / double(gw);
    const double dy = ws_y / double(gh);
    const double inv_dx = 1.0 / std::max(dx, 1e-5);
    const double inv_dy = 1.0 / std::max(dy, 1e-5);
    const double z_range = max_z_global - min_z_global;
    const double z_bias = std::max(z_range * 1e-4, 1e-4);
    const bool completely_flat = z_range <= 1e-6;

    std::vector<float> nx_arr = std::vector<float>(static_cast<size_t>(n_texels));
    std::vector<float> ny_arr = std::vector<float>(static_cast<size_t>(n_texels));
    std::vector<float> nz_arr = std::vector<float>(static_cast<size_t>(n_texels));
    for (int gy = 0; gy < gh; ++gy) {
        const int yu = std::max(gy - 1, 0);
        const int yd = std::min(gy + 1, gh - 1);
        const double span_y = double(std::max(yd - yu, 1)) * dy;
        const double inv_span_y = 1.0 / std::max(span_y, 1e-5);
        const int row_off = gy * gw;
        const int row_u = yu * gw;
        const int row_d = yd * gw;
        for (int gx = 0; gx < gw; ++gx) {
            int xl = 0;
            int xr = 0;
            double span_x_cells = 0.0;
            if (wrap_x) {
                xl = gx > 0 ? gx - 1 : gw - 1;
                xr = gx < gw - 1 ? gx + 1 : 0;
                span_x_cells = 2.0;
            } else {
                xl = std::max(gx - 1, 0);
                xr = std::min(gx + 1, gw - 1);
                span_x_cells = double(std::max(xr - xl, 1));
            }
            const double dz_dx = (double(z_grid[size_t(row_off + xr)]) -
                                  double(z_grid[size_t(row_off + xl)])) /
                                 std::max(span_x_cells * dx, 1e-5);
            const double dz_dy = (double(z_grid[size_t(row_d + gx)]) -
                                  double(z_grid[size_t(row_u + gx)])) * inv_span_y;
            const double len_inv = 1.0 / std::sqrt(dz_dx * dz_dx + dz_dy * dz_dy + 1.0);
            const int idx = row_off + gx;
            nx_arr[size_t(idx)] = float(-dz_dx * len_inv);
            ny_arr[size_t(idx)] = float(-dz_dy * len_inv);
            nz_arr[size_t(idx)] = float(len_inv);
        }
    }

    constexpr double TAU = 6.283185307179586476925286766559;
    constexpr double GOLDEN_RATIO_CONJUGATE = 0.6180339887498949;
    std::vector<float> ray_lx = std::vector<float>(static_cast<size_t>(n_rays));
    std::vector<float> ray_ly = std::vector<float>(static_cast<size_t>(n_rays));
    std::vector<float> ray_lz = std::vector<float>(static_cast<size_t>(n_rays));
    const double inv_n_rays = 1.0 / double(n_rays);
    for (int r = 0; r < n_rays; ++r) {
        const double u1 = (double(r) + 0.5) * inv_n_rays;
        const double u2_raw = std::fmod(double(r) * GOLDEN_RATIO_CONJUGATE, 1.0);
        const double u2 = u2_raw < 0.0 ? u2_raw + 1.0 : u2_raw;
        const double phi = TAU * u2;
        const double sin_t = std::sqrt(u1);
        const double cos_t = std::sqrt(std::max(0.0, 1.0 - u1));
        ray_lx[size_t(r)] = float(std::cos(phi) * sin_t);
        ray_ly[size_t(r)] = float(std::sin(phi) * sin_t);
        ray_lz[size_t(r)] = float(cos_t);
    }

    PackedByteArray coupling_bytes;
    coupling_bytes.resize(n_texels * 4);
    std::vector<PackedByteArray> layers;
    layers.resize(4);
    for (PackedByteArray &layer : layers) layer.resize(n_texels * 4);

    std::vector<int32_t> hit_ids = std::vector<int32_t>(static_cast<size_t>(n_rays));
    std::vector<int32_t> uniq_ids = std::vector<int32_t>(static_cast<size_t>(n_rays));
    std::vector<int32_t> uniq_weights = std::vector<int32_t>(static_cast<size_t>(n_rays));
    std::vector<int32_t> slot_x = std::vector<int32_t>(8);
    std::vector<int32_t> slot_y = std::vector<int32_t>(8);
    const double f_gw = double(gw);
    const double f_gh = double(gh);
    const auto clamp_byte = [](double value) -> uint8_t {
        const long rounded = std::lround(value);
        return uint8_t(std::clamp<long>(rounded, 0, 255));
    };
    const auto wrap_coord = [](double value, double period) -> double {
        double wrapped = std::fmod(value, period);
        if (wrapped < 0.0) wrapped += period;
        return wrapped;
    };

    const auto t0 = std::chrono::steady_clock::now();
    for (int gy = 0; gy < gh; ++gy) {
        const int row_off = gy * gw;
        for (int gx = 0; gx < gw; ++gx) {
            const int idx = row_off + gx;
            const int p4 = idx * 4;
            const double nx = double(nx_arr[size_t(idx)]);
            const double ny = double(ny_arr[size_t(idx)]);
            const double nz = double(nz_arr[size_t(idx)]);
            const double z0 = double(z_grid[size_t(idx)]);

            coupling_bytes[p4 + 1] = clamp_byte((nx * 0.5 + 0.5) * 255.0);
            coupling_bytes[p4 + 2] = clamp_byte((ny * 0.5 + 0.5) * 255.0);
            coupling_bytes[p4 + 3] = clamp_byte(std::clamp(nz, 0.0, 1.0) * 255.0);

            int hit_count = 0;
            if (!completely_flat) {
                const double t_len_inv = 1.0 / std::sqrt(nz * nz + nx * nx);
                const double tx = nz * t_len_inv;
                const double tz = -nx * t_len_inv;
                const double bx = -ny * nx * t_len_inv;
                const double by = (nx * nx + nz * nz) * t_len_inv;
                const double bz = -ny * nz * t_len_inv;
                const double origin_gx = double(gx) + 0.5;
                const double origin_gy = double(gy) + 0.5;

                for (int r = 0; r < n_rays; ++r) {
                    const double lx = double(ray_lx[size_t(r)]);
                    const double ly = double(ray_ly[size_t(r)]);
                    const double lz = double(ray_lz[size_t(r)]);
                    const double rx = tx * lx + bx * ly + nx * lz;
                    const double ry = by * ly + ny * lz;
                    const double rz = tz * lx + bz * ly + nz * lz;

                    if (rz > 0.0 && z0 >= max_z_global - z_bias) continue;

                    const double dgx = rx * inv_dx;
                    const double dgy = ry * inv_dy;
                    const double g_horiz = std::sqrt(dgx * dgx + dgy * dgy);
                    if (g_horiz < 1e-5) continue;
                    const double inv_gh = 1.0 / g_horiz;
                    const double step_gx = dgx * inv_gh;
                    const double step_gy = dgy * inv_gh;
                    const double step_z = rz * inv_gh;

                    double cur_gx = origin_gx;
                    double cur_gy = origin_gy;
                    double cur_z = z0;
                    double dt = 1.0;
                    for (int s = 0; s < max_steps; ++s) {
                        cur_gx += step_gx * dt;
                        cur_gy += step_gy * dt;
                        cur_z += step_z * dt;

                        if (cur_gy < 0.0 || cur_gy >= f_gh) break;
                        if (wrap_x) {
                            if (cur_gx < 0.0 || cur_gx >= f_gw) cur_gx = wrap_coord(cur_gx, f_gw);
                        } else if (cur_gx < 0.0 || cur_gx >= f_gw) {
                            break;
                        }

                        if (step_z >= 0.0 && cur_z > max_z_global + z_bias) break;

                        const int ix = std::clamp(int(cur_gx), 0, gw - 1);
                        const int iy = std::clamp(int(cur_gy), 0, gh - 1);
                        if (ix != gx || iy != gy) {
                            if (double(z_grid[size_t(iy * gw + ix)]) > cur_z + z_bias) {
                                hit_ids[size_t(hit_count)] = iy * gw + ix;
                                ++hit_count;
                                break;
                            }
                        }
                        dt *= 1.07;
                    }
                }
            }

            coupling_bytes[p4] = clamp_byte(double(hit_count) * inv_n_rays * 255.0);
            if (hit_count == 0) {
                for (int k = 0; k < 8; ++k) {
                    slot_x[size_t(k)] = gx;
                    slot_y[size_t(k)] = gy;
                }
            } else {
                int uniq_count = 0;
                for (int h = 0; h < hit_count; ++h) {
                    const int32_t hit_id = hit_ids[size_t(h)];
                    int found = -1;
                    for (int u = 0; u < uniq_count; ++u) {
                        if (uniq_ids[size_t(u)] == hit_id) {
                            found = u;
                            break;
                        }
                    }
                    if (found >= 0) {
                        ++uniq_weights[size_t(found)];
                    } else {
                        uniq_ids[size_t(uniq_count)] = hit_id;
                        uniq_weights[size_t(uniq_count)] = 1;
                        ++uniq_count;
                    }
                }

                const double step_w = double(hit_count) / 8.0;
                int cursor = 0;
                double cdf = double(uniq_weights[0]);
                for (int k = 0; k < 8; ++k) {
                    const double target_w = (double(k) + 0.5) * step_w;
                    while (cursor + 1 < uniq_count && cdf < target_w) {
                        ++cursor;
                        cdf += double(uniq_weights[size_t(cursor)]);
                    }
                    const int chosen_id = uniq_ids[size_t(cursor)];
                    slot_y[size_t(k)] = chosen_id / gw;
                    slot_x[size_t(k)] = chosen_id - slot_y[size_t(k)] * gw;
                }
            }

            for (int layer = 0; layer < 4; ++layer) {
                PackedByteArray &bytes = layers[size_t(layer)];
                const int k0 = layer * 2;
                bytes[p4] = uint8_t(slot_x[size_t(k0)]);
                bytes[p4 + 1] = uint8_t(slot_y[size_t(k0)]);
                bytes[p4 + 2] = uint8_t(slot_x[size_t(k0 + 1)]);
                bytes[p4 + 3] = uint8_t(slot_y[size_t(k0 + 1)]);
            }
        }
    }

    const auto t1 = std::chrono::steady_clock::now();
    Array layer_result;
    for (const PackedByteArray &layer : layers) layer_result.append(layer);
    out["fallback"] = false;
    out["reason"] = String();
    out["path"] = String("gdext");
    out["elapsed_ms"] = std::chrono::duration<double, std::milli>(t1 - t0).count();
    out["transfer_layers_bytes"] = layer_result;
    out["coupling_bytes"] = coupling_bytes;
    out["gi_width"] = gw;
    out["gi_height"] = gh;
    out["width"] = gw;
    out["height"] = gh;
    out["format"] = String("RGBA8");
    return out;
}

} // namespace pk
