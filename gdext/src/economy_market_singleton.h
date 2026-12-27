#pragma once

#include <cstddef>
#include <cstdint>

namespace pk {

// A one-cell source and one-cell destination have identical weighted means
// unless a product saturates. Keep the full calculation (including its
// saturation counter) whenever the largest possible multiplier is unsafe.
template<class Stock>
bool can_copy_market_row(int32_t source_cells, int32_t destination_cells,
        int64_t population, const Stock &stock, std::size_t first,
        int32_t goods, int64_t goods_scale) {
    if (source_cells != 1 || destination_cells != 1 || population > INT64_MAX / UINT16_MAX)
        return false;
    constexpr int64_t safe_weight = INT64_MAX / (int64_t{1} << 31);
    for (int32_t g = 0; g < goods; ++g) {
        if (stock[first + g] / goods_scale >= safe_weight) return false;
    }
    return true;
}

} // namespace pk
