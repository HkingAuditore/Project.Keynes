#pragma once

#include <cstdint>
#include <map>
#include <utility>

namespace pk {

// Same-day arrivals share an order iff their physical endpoints match.
// Reserve only after feasibility and before mutating the fiscal/merchant ledgers.
struct TradeOrderSlots {
    static constexpr int32_t lines_per_order = 16;
    int32_t remaining;
    std::map<std::pair<int32_t, int32_t>, int32_t> lines;

    bool reserve_line(int32_t from, int32_t to) {
        auto &used = lines[{from, to}];
        if (used % lines_per_order == 0) {
            if (remaining <= 0) return false;
            --remaining;
        }
        ++used;
        return true;
    }
};

} // namespace pk
