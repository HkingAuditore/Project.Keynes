// Standalone C++17 regression for the four terrain warp channels.
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include "bake_warp_row.h"
struct FastNoiseLite {
    int calls = 0;
    float get_noise_2d(float x, float y) {
        ++calls;
        return std::sin(x * 0.37f + y * 0.05f);
    }
};
int main() {
    int checks = 0, excess = 0;
    for (double wrap_period_x : {0., .0001, .0002, .667, 77.942286, 820.5})
    for (double origin : {0., 31.7, 91.1, -41.5})
    for (double y : {-30.7, 0., 93.6}) {
        const double hex_size = 15.0;
        auto fposmodd = [](double a, double b) -> double {
            double m = std::fmod(a, b);
            if (m < 0.0) m += b;
            return m;
        };
        auto smooth01 = [](double e0, double e1, double x) -> double {
            if (e1 <= e0) return x < e0 ? 0.0 : 1.0;
            double t = (x - e0) / (e1 - e0);
            t = t < 0.0 ? 0.0 : (t > 1.0 ? 1.0 : t);
            return t * t * (3.0 - 2.0 * t);
        };
        auto cyl = [&](FastNoiseLite *nz, double x, double y,
                       double period_scale = 1.0, double phase_origin_x = 0.0) -> double {
            const double period = wrap_period_x * std::max(period_scale, 0.0001);
            if (period <= 0.0001) return double(nz->get_noise_2d(x, y));
            const double phase = fposmodd(x - phase_origin_x, period);
            double xw = phase_origin_x + phase;
            double base = double(nz->get_noise_2d(xw, y));
            double band = std::min(std::max(hex_size * 8.0 * std::max(period_scale, 0.0001), 1.0), period * 0.12);
            if (band <= 0.0001) return base;
            double left = double(nz->get_noise_2d(phase_origin_x, y));
            double right = double(nz->get_noise_2d(phase_origin_x + period, y));
            double seam_avg = (left + right) * 0.5;
            if (phase < band) {
                double tl = smooth01(0.0, band, phase);
                return seam_avg + (base - seam_avg) * tl;
            }
            if (phase > period - band) {
                double tr = smooth01(0.0, band, period - phase);
                return seam_avg + (base - seam_avg) * tr;
            }
            return base;
        };
        FastNoiseLite original, actual;
        const pk::WarpNoiseRow<FastNoiseLite> row(&actual, y, origin, wrap_period_x, hex_size);
        constexpr int width = 2048;
        for (int i = 0; i < width; ++i) {
            const double x = (i - 1024) * .4375;
            const double expected = cyl(&original, x + origin, y, 1.0, origin);
            const double result = row.sample(x);
            if (std::memcmp(&expected, &result, sizeof(double))) return 1;
            ++checks;
        }
        if (actual.calls > width + 2 || (wrap_period_x <= .0001 && actual.calls != width)) ++excess;
    }
    std::printf("%d samples, %d rows over budget\n", checks, excess);
    return excess ? 2 : 0;
}
