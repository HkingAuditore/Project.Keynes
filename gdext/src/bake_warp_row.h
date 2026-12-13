#pragma once

#include <algorithm>
#include <cmath>

namespace pk {

// The two cylindrical seam samples depend only on the channel and row.
// Keep them on the row worker's stack, including the channel's phase offset.
template <class Noise>
class WarpNoiseRow {
    Noise *noise_;
    double y_, origin_, period_, band_, seam_ = 0.0;

public:
    WarpNoiseRow(Noise *noise, double y, double origin, double period, double hex_size)
        : noise_(noise), y_(y), origin_(origin), period_(period),
          band_(std::min(std::max(hex_size * 8.0, 1.0), period * 0.12)) {
        if (period_ > 0.0001 && band_ > 0.0001) {
            const double left = noise_->get_noise_2d(origin_, y_);
            const double right = noise_->get_noise_2d(origin_ + period_, y_);
            seam_ = (left + right) * 0.5;
        }
    }

    double sample(double world_x) const {
        const double x = world_x + origin_;
        if (period_ <= 0.0001) return noise_->get_noise_2d(x, y_);
        // Preserve rounding of the offset before folding across the seam.
        double phase = std::fmod(x - origin_, period_);
        if (phase < 0.0) phase += period_;
        const double base = noise_->get_noise_2d(origin_ + phase, y_);
        if (band_ <= 0.0001 || (phase >= band_ && phase <= period_ - band_)) return base;
        const double distance = phase < band_ ? phase : period_ - phase;
        const double t = std::clamp(distance / band_, 0.0, 1.0);
        const double weight = t * t * (3.0 - 2.0 * t);
        return seam_ + (base - seam_) * weight;
    }
};

} // namespace pk
