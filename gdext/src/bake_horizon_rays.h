#pragma once

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <vector>

namespace pk {

// A ray's column only depends on x, its row only on y. Preserve the original
// projection order, including rounding AFTER wrapping by the fractional period.
class HorizonRays {
    struct Step { double dx, dy, dx_sq; };
    std::vector<Step> steps_;
    std::vector<int> columns_;
    int start_[9]{};
    int width_;
    double tx_, ty_, period_;
    bool wrap_;

    int project(int x, int i) const {
        const double fx = double(x) + steps_[i].dx;
        if (!wrap_) return int(std::floor(fx + 0.5));
        const double folded = fx - period_ * std::floor(fx / period_);
        int sx = int(std::floor(folded + 0.5));
        if (sx >= width_) sx -= width_;
        return std::max(sx, 0);
    }

public:
    struct Sample { int offset; double distance; double scale_over_dist; };
    struct Row {
        int begin[8], end[8];
        std::vector<Sample> samples;
    };

    HorizonRays(int w, int count, double step, double growth, double limit,
                double tx, double ty, bool wrap, double period)
        : width_(w), tx_(tx), ty_(ty), period_(period), wrap_(wrap) {
        constexpr double k = 0.70710678118654752440;
        constexpr double dx[] = {1,k,0,-k,-1,-k,0,k}, dy[] = {0,k,1,k,0,-k,-1,-k};
        for (int d = 0; d < 8; ++d) {
            const double ax = dx[d] * tx, ay = dy[d] * ty;
            double max_px = limit / std::max(std::sqrt(ax * ax + ay * ay), 1e-6);
            if (wrap && dy[d] == 0) max_px = std::min(max_px, period);
            for (int s = 1; s <= count; ++s) {
                const double dist = step * (s + 0.5 * growth * s * (s - 1.0));
                if (limit > 0 && dist > max_px) break;
                const double ox = std::abs(dx[d] * dist * tx);
                steps_.push_back({dx[d] * dist, dy[d] * dist, ox * ox});
            }
            start_[d + 1] = int(steps_.size());
        }
        // Bound scratch storage even for unusually wide maps or uncapped rays.
        constexpr std::size_t max_elements = 4 * 1024 * 1024 / sizeof(int);
        if (steps_.size() <= max_elements / std::size_t(w)) {
            columns_.resize(w * steps_.size());
            for (int x = 0; x < w; ++x)
                for (int i = 0; i < start_[8]; ++i)
                    columns_[x * steps_.size() + i] = project(x, i);
        }
    }

    void prepare_row(Row &row, int y, int h, double height_world_scale = 1.0) const {
        row.samples.resize(steps_.size());
        for (int d = 0; d < 8; ++d) {
            int i = start_[d];
            row.begin[d] = i;
            for (; i < start_[d + 1]; ++i) {
                const int sy = int(std::floor(double(y) + steps_[i].dy + 0.5));
                if (sy < 0 || sy >= h) break;
                const double oy = std::abs(double(sy - y)) * ty_;
                // Wrapped rays travel the full distance even across the seam.
                const double dist_sq = (wrap_ ? steps_[i].dx_sq : 0.0) + oy * oy;
                const double sod = (wrap_ && dist_sq > 1e-12) ? (height_world_scale / std::sqrt(dist_sq)) : 0.0;
                row.samples[i] = {sy * width_, dist_sq, sod};
            }
            row.end[d] = i;
        }
    }

    int column(int x, int i) const {
        return columns_.empty() ? project(x, i) : columns_[x * steps_.size() + i];
    }
    double distance_sq(const Sample &sample, int dx) const {
        if (wrap_) return sample.distance;
        const double ox = std::abs(double(dx)) * tx_;
        return ox * ox + sample.distance;
    }
};
} // namespace pk
