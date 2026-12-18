// Surface wind runs independently of cloud coverage. All inputs are immutable
// visual publications. Wind direction is decoded before spatial interpolation.
bool NativeCloudShadowField::update_surface_wind(const Dictionary &inputs) {
    const PackedByteArray wind = inputs.get("wind", PackedByteArray());
    const PackedInt32Array offsets = inputs.get("offsets", PackedInt32Array());
    const PackedFloat32Array height = inputs.get("elevation", PackedFloat32Array());
    const PackedByteArray vegetation = inputs.get("vegetation", PackedByteArray());
    const PackedFloat32Array drag = inputs.get("drag", PackedFloat32Array());
    const PackedByteArray town = inputs.get("town", PackedByteArray());
    const int cols = inputs.get("columns", 0);
    const int rows = inputs.get("rows", 0);
    const int64_t cells = int64_t(cols) * rows;
    if (_width <= 0 || _height <= 0 || cols <= 0 || rows <= 0 || cells != offsets.size() ||
            cells > wind.size() / 4 || wind.size() % 4 != 0 || !_bounds.has_area() ||
            !_bounds.position.is_finite() || !_bounds.size.is_finite()) return false;

    const int32_t *index = offsets.ptr();
    const uint8_t *bytes = wind.ptr();
    const bool relief = height.size() >= cells;
    const bool cover = vegetation.size() >= cells;
    const bool cities = town.size() >= cells;
    const float *elevation = height.ptr();
    const uint8_t *plants = vegetation.ptr();
    const float *resistance = drag.ptr();
    const uint8_t *cores = town.ptr();
    const int64_t drag_count = drag.size();
    // No minimum breeze: direction channels in a stationary RGBA8 sample may
    // have a half-byte bias. Project each vector at its own speed, then blend.
    _surface_cell_wind_x.resize(cells);
    _surface_cell_wind_y.resize(cells);
    _surface_cell_height.resize(cells);
    _surface_cell_shelter.resize(cells);
    for (int64_t id = 0; id < cells; ++id) {
        const uint8_t *pixel = bytes + size_t(id) * 4;
        const float dx = float(pixel[0]) * 2.0f - 255.0f;
        const float dy = float(pixel[1]) * 2.0f - 255.0f;
        const float mag = dx * dx + dy * dy;
        const float speed = float(pixel[2]) * (20.0f / 255.0f);
        const float weight = mag > 6.0f ? std::min(1.0f, 1.4f * speed / (4.0f + speed)) / std::sqrt(mag) : 0.0f;
        const float forest = cover && plants[id] < drag_count ? resistance[plants[id]] : 0.0f;
        const float urban = cities ? std::min(0.65f, float(cores[id]) * 0.055f) : 0.0f;
        _surface_cell_wind_x[id] = dx * weight;
        _surface_cell_wind_y[id] = dy * weight;
        _surface_cell_height[id] = relief && std::isfinite(elevation[id]) ? elevation[id] : 0.0f;
        _surface_cell_shelter[id] = std::isfinite(forest) ? std::max(urban, clamp01(forest)) : urban;
    }
    struct Local { float x, y, height, shelter; };
    auto cell_at = [&](int q, int r) -> Local {
        const int col = posmod_int(q + (r - (r & 1)) / 2, cols);
        const int id = index[int64_t(std::clamp(r, 0, rows - 1)) * cols + col];
        if (id < 0 || id >= cells) return {};
        return {_surface_cell_wind_x[id], _surface_cell_wind_y[id],
                _surface_cell_height[id], _surface_cell_shelter[id]};
    };
    const float radius = _hex_world_diameter * 0.5f;
    const float dx = _bounds.size.x / _width;
    const float dy = _bounds.size.y / _height;
    for (int y = 0; y < _height; ++y) {
        const float rf = (_bounds.position.y + (y + 0.5f) * dy) / (1.5f * radius);
        const int row = int(std::floor(rf));
        const float fy = rf - row;
        for (int x = 0; x < _width; ++x) {
            const float qf = (_bounds.position.x + (x + 0.5f) * dx) / (kSqrt3 * radius) - rf * 0.5f;
            const int q = int(std::floor(qf));
            const float fx = qf - q;
            const int up = fx + fy >= 1.0f;
            const Local a = cell_at(q + up, row + up);
            const Local b = cell_at(q + 1 - up, row + up);
            const Local c = cell_at(q + up, row + 1 - up);
            const float wb = up ? 1.0f - fx : fx;
            const float wc = up ? 1.0f - fy : fy;
            const float wa = 1.0f - wb - wc;
            const int i = y * _width + x;
            _surface_target_wind_x[i] = wa * a.x + wb * b.x + wc * c.x;
            _surface_target_wind_y[i] = wa * a.y + wb * b.y + wc * c.y;
            _surface_target_coverage[i] = wa * a.shelter + wb * b.shelter + wc * c.shelter;
            _surface_height[i] = wa * a.height + wb * b.height + wc * c.height;
        }
    }

    const bool reset = _surface_frames.is_empty() || bool(inputs.get("reset", false));
    const int count = _width * _height;
    if (reset) {
        if (_surface_frames.resize(int64_t(count) * 12) != OK) return false;
        _seed_surface = true;
        _rotor_x.assign(count, 1.0f);
        _rotor_y.assign(count, 0.0f);
        _surface_gust.assign(count, 0.5f);
        _surface_gust_next.assign(count, 0.5f);
    }
    const float repeats = std::max(1.0f, std::round(float(cols) / 14.0f));
    for (int y = 0; y < _height; ++y) {
        for (int x = 0; x < _width; ++x) {
            const int i = y * _width + x;
            float &vx = _surface_target_wind_x[i];
            float &vy = _surface_target_wind_y[i];
            const float gx = (_surface_height[y * _width + (x + 1) % _width] -
                    _surface_height[y * _width + (x + _width - 1) % _width]) * radius / dx;
            const float gy = (_surface_height[std::min(y + 1, _height - 1) * _width + x] -
                    _surface_height[std::max(y - 1, 0) * _width + x]) * radius / dy;
            // Reduce the component across a slope. Open valleys keep the
            // along-valley component; trees and known buildings shelter the lee.
            const float cross = 0.48f * (vx * gx + vy * gy) / (0.012f + gx * gx + gy * gy);
            vx -= gx * cross;
            vy -= gy * cross;
            const int up_x = posmod_int(x - int(std::round(vx * 1.9f * radius / dx)), _width);
            const int up_y = std::clamp(y - int(std::round(vy * 1.9f * radius / dy)), 0, _height - 1);
            const float shelter = 1.0f - 0.54f * _surface_target_coverage[i] -
                    0.36f * _surface_target_coverage[up_y * _width + up_x];
            vx *= shelter;
            vy *= shelter;
            if (reset) {
                _surface_smooth_wind_x[i] = vx;
                _surface_smooth_wind_y[i] = vy;
                const float seed = sample_lut_noise(_base_u[i] * repeats, _base_v[i] * repeats);
                _surface_gust[i] = clamp01((seed - 0.5f) * 1.8f + 0.5f);
                _surface_smooth_coverage[i] = _surface_gust[i] * std::sqrt(vx * vx + vy * vy);
            }
        }
    }
    return true;
}

PackedByteArray NativeCloudShadowField::step_surface_wind(float dt, float time) {
    if (_surface_frames.is_empty() || !std::isfinite(dt) || !std::isfinite(time)) return {};
    if (!_seed_surface && dt <= 0.0f) return _surface_frames;
    dt = _seed_surface ? 0.0f : std::clamp(dt, 0.0f, 0.25f);
    // Prioritize zero-twitch visual continuity over instant tracking of abrupt daily wind flips:
    // smooth speed magnitude and turn direction along the shortest arc with a strict angular-rate cap,
    // so wind vectors never cross (0, 0) to flip 180 degrees in a single frame.
    const float speed_blend = 1.0f - std::exp(-dt * 0.65f);
    const float dir_blend = 1.0f - std::exp(-dt * 0.55f);
    const float max_turn = dt * 0.45f;
    const float lag = 1.0f - std::exp(-dt * 1.2f);
    const float step = dt * _hex_world_diameter * 0.98f;
    const float step_x = step * _width / _bounds.size.x;
    const float step_y = step * _height / _bounds.size.y;
    const float repeat = std::max(1.0f, std::round(_bounds.size.x / (_hex_world_diameter * 12.0f)));
    const float drift = std::fmod(time * 0.032f, 1.0f);
    const int stride = _width * _height * 4;
    uint8_t *previous = _surface_frames.ptrw();
    uint8_t *current = previous + stride;
    uint8_t *rotor = current + stride;
    if (!_seed_surface) std::memcpy(previous, current, stride);
    auto snorm = [](float v) { return uint8_t(128 + int(std::round(std::clamp(v, -1.0f, 1.0f) * 127.0f))); };
    constexpr float kDirEps = 1e-4f;
    constexpr float kPi = 3.14159265358979323846f;
    for (int y = 0; y < _height; ++y) {
        for (int x = 0; x < _width; ++x) {
            const int i = y * _width + x;
            float &vx = _surface_smooth_wind_x[i];
            float &vy = _surface_smooth_wind_y[i];
            if (dt > 0.0f) {
                const float tx = _surface_target_wind_x[i];
                const float ty = _surface_target_wind_y[i];
                const float cur_spd = std::sqrt(vx * vx + vy * vy);
                const float tgt_spd = std::sqrt(tx * tx + ty * ty);
                const float next_spd = cur_spd + (tgt_spd - cur_spd) * speed_blend;
                if (next_spd <= kDirEps) {
                    vx = 0.0f;
                    vy = 0.0f;
                } else if (cur_spd <= kDirEps) {
                    const float inv_t = 1.0f / std::max(tgt_spd, kDirEps);
                    vx = tx * inv_t * next_spd;
                    vy = ty * inv_t * next_spd;
                } else if (tgt_spd <= kDirEps) {
                    // Hold current heading while relaxing down to calm.
                    const float inv_c = 1.0f / cur_spd;
                    vx = vx * inv_c * next_spd;
                    vy = vy * inv_c * next_spd;
                } else {
                    const float cx = vx / cur_spd;
                    const float cy = vy / cur_spd;
                    const float ux = tx / tgt_spd;
                    const float uy = ty / tgt_spd;
                    const float dot = std::clamp(cx * ux + cy * uy, -1.0f, 1.0f);
                    const float cross = cx * uy - cy * ux;
                    float delta_ang = std::atan2(cross, dot);
                    if (dot < -0.9999f && std::abs(cross) < 1e-5f) {
                        delta_ang = kPi;
                    }
                    const float step_ang = std::clamp(delta_ang * dir_blend, -max_turn, max_turn);
                    const float ca = std::cos(step_ang);
                    const float sa = std::sin(step_ang);
                    const float rx = cx * ca - cy * sa;
                    const float ry = cx * sa + cy * ca;
                    vx = rx * next_spd;
                    vy = ry * next_spd;
                }
            }
            const float speed = clamp01(std::sqrt(vx * vx + vy * vy));
            const float carried = sample_field_bilinear(
                    _surface_gust, x - vx * step_x, y - vy * step_y);
            const float source = sample_lut_noise(_base_u[i] * repeat + drift, _base_v[i] * repeat - drift);
            const float gust = clamp01(carried + dt * (0.54f * (source - carried) +
                    1.7f * (carried - 0.5f) * carried * (1.0f - carried)));
            _surface_gust_next[i] = gust;
            float &pressure = _surface_smooth_coverage[i];
            pressure += (speed * (0.32f + 0.68f * gust) - pressure) * lag;
            const int o = i * 4;
            current[o] = snorm(vx);
            current[o + 1] = snorm(vy);
            current[o + 2] = uint8_t(gust * 255.0f + 0.5f);
            current[o + 3] = uint8_t(pressure * 255.0f + 0.5f);
            // Integrate a unit phasor. Sampling a direction, not an angle,
            // avoids jumps across 2π and when a change of wind slows a mill.
            const float a = pressure * dt * 1.25f;
            const float rx = _rotor_x[i], ry = _rotor_y[i];
            const float norm = 1.0f / std::sqrt((rx * rx + ry * ry) * (1.0f + a * a));
            _rotor_x[i] = (rx - ry * a) * norm;
            _rotor_y[i] = (ry + rx * a) * norm;
            rotor[o] = snorm(rx);
            rotor[o + 1] = snorm(ry);
            rotor[o + 2] = snorm(_rotor_x[i]);
            rotor[o + 3] = snorm(_rotor_y[i]);
        }
    }
    _surface_gust.swap(_surface_gust_next);
    if (_seed_surface) std::memcpy(previous, current, stride);
    _seed_surface = false;
    return _surface_frames;
}
