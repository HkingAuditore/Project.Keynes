#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <vector>

namespace pk {

// Same two quantization steps as surface_horizon_layers.gd. Keep three decoded
// rows, not three additional full images. Input is eight 4-bit angles per texel.
inline void bake_surface_horizon(const uint8_t *src, int width, int height, double max_angle,
                                 uint8_t *sky, uint8_t *dir0, uint8_t *dir1) {
    constexpr double diagonal = 0.7071067811865475;
    constexpr double dx[] = {1, diagonal, 0, -diagonal, -1, -diagonal, 0, diagonal};
    constexpr double dy[] = {0, diagonal, 1, diagonal, 0, -diagonal, -1, -diagonal};
    double exposure[16], horizontal[16], vertical[16];
    for (int q = 0; q < 16; ++q) {
        const double angle = (q / 15.0) * max_angle;
        const double c = std::cos(angle), mid = (angle + 1.5707963267948966) * 0.5;
        exposure[q] = c * c;
        horizontal[q] = exposure[q] * std::cos(mid);
        vertical[q] = exposure[q] * std::sin(mid);
    }
    auto encode = [](uint8_t *p, double x, double y, double z, double epsilon) {
        const double length = std::sqrt(x*x + y*y + z*z);
        if (length > epsilon) { x /= length; y /= length; z /= length; }
        else { x = y = 0; z = 1; }
        p[1] = uint8_t(std::round((x * 0.5 + 0.5) * 255.0));
        p[2] = uint8_t(std::round((y * 0.5 + 0.5) * 255.0));
        p[3] = uint8_t(std::round(std::clamp(z, 0.0, 1.0) * 255.0));
    };
    struct Pixel { uint8_t gi[4], directions[8]; };
    std::vector<Pixel> rows(size_t(width) * 3);
    auto row = [&](int y) { return rows.data() + size_t(y % 3) * width; };
    auto decode = [&](int y) {
        Pixel *pixels = row(y);
        for (int x = 0; x < width; ++x) {
            const auto *packed = src + (size_t(y) * width + x) * 4;
            double sum = 0, bx = 0, by = 0, bz = 0;
            for (int d = 0; d < 8; ++d) {
                const int q = (packed[d / 2] >> ((d & 1) ? 0 : 4)) & 15;
                pixels[x].directions[d] = uint8_t(q * 17);
                sum += exposure[q];
                bx += horizontal[q] * dx[d];
                by += horizontal[q] * dy[d];
                bz += vertical[q];
            }
            pixels[x].gi[0] = uint8_t(std::round(sum * 0.125 * 255.0));
            encode(pixels[x].gi, bx, by, bz, 1e-3);
        }
    };
    decode(0);
    constexpr double inv = 1.0 / 255.0;
    for (int y = 0; y < height; ++y) {
        if (y + 1 < height) decode(y + 1);
        const Pixel *lines[] = {row(std::max(y - 1, 0)), row(y), row(std::min(y + 1, height - 1))};
        for (int x = 0; x < width; ++x) {
            const int columns[] = {x ? x - 1 : width - 1, x, x + 1 == width ? 0 : x + 1};
            int sum = 0, dirs[8] = {};
            double bx = 0, by = 0, bz = 0;
            for (int j = 0; j < 3; ++j) {
                for (int i = 0; i < 3; ++i) {
                    const Pixel &p = lines[j][columns[i]];
                    const int weight = (1 + (j == 1)) * (1 + (i == 1));
                    sum += p.gi[0] * weight;
                    bx += (p.gi[1] * inv * 2.0 - 1.0) * weight;
                    by += (p.gi[2] * inv * 2.0 - 1.0) * weight;
                    bz += p.gi[3] * inv * weight;
                    for (int d = 0; d < 8; ++d) dirs[d] += p.directions[d] * weight;
                }
            }
            const size_t offset = (size_t(y) * width + x) * 4;
            sky[offset] = uint8_t((sum + 8) >> 4);
            encode(sky + offset, bx, by, bz, 1e-4);
            for (int d = 0; d < 4; ++d) {
                dir0[offset + d] = uint8_t((dirs[d] + 8) >> 4);
                dir1[offset + d] = uint8_t((dirs[d + 4] + 8) >> 4);
            }
        }
    }
}

} // namespace pk
