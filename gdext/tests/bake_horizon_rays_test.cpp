// Standalone C++17 test. Compare every sampled pixel and distance with the
// original scalar projection, including fractional periods and half-texel ties.
#include "bake_horizon_rays.h"
#include <cstdio>


int main() {
    int checked = 0;
    for (int w : {1, 17, 64, 2051}) for (bool wrap : {false, true})
    for (double growth : {0., .35, 2.}) for (double limit : {0., .01, 27.5}) {
        const int h = 19, steps = w > 1000 ? 256 : 48;
        const double period = w == 1 ? 1. : w - 0.625;
        const double tx = 1.25, ty = .83, step = 1.5;
        pk::HorizonRays rays(w, steps, step, growth, limit, tx, ty, wrap, period);
        pk::HorizonRays::Row row;
        const double k = 0.70710678118654752440;
        const double dx[] = {1,k,0,-k,-1,-k,0,k}, dy[] = {0,k,1,k,0,-k,-1,-k};
        for (int y : {0, 1, 9, 18}) {
            rays.prepare_row(row, y, h);
            for (int x = 0; x < w; x += w > 1000 ? 13 : 1) for (int d = 0; d < 8; ++d) {
                double max_px = limit > 0 ? limit / std::sqrt((dx[d]*tx)*(dx[d]*tx) + (dy[d]*ty)*(dy[d]*ty)) : 1e30;
                if (limit > 0 && wrap && dy[d] == 0) max_px = std::min(max_px, period);
                int i = row.begin[d];
                bool outside = false;
                for (int s = 1; s <= steps; ++s) {
                    double distance = step * (s + .5 * growth * s * (s - 1.));
                    if (distance > max_px) break;
                    int sy = int(std::floor(y + dy[d] * distance + .5));
                    if (sy < 0 || sy >= h) break;
                    double fx = x + dx[d] * distance;
                    if (wrap) fx -= period * std::floor(fx / period);
                    int sx = int(std::floor(fx + .5));
                    if (wrap && sx >= w) sx -= w;
                    double ox = wrap ? std::abs(dx[d] * distance * tx) : std::abs(double(sx - x)) * tx;
                    double oy = std::abs(double(sy - y)) * ty;
                    if (i >= row.end[d] || rays.column(x, i) != sx || row.samples[i].offset != sy * w ||
                        rays.distance_sq(row.samples[i], sx - x) != ox * ox + oy * oy) return 1;
                    ++checked;
                    if (!wrap && (sx < 0 || sx >= w)) { outside = true; break; }
                    ++i;
                }
                if (!outside && i != row.end[d]) return 3;
            }
        }
    }
    std::printf("matched %d horizon samples\n", checked);
    return checked > 100000 ? 0 : 2;
}
