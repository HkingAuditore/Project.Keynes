#pragma once

#include <algorithm>
#include <cstdint>
#include <vector>

namespace pk {

struct MerchantRetailBasis {
    int64_t settled_pool = 0;
    int64_t population = 0;
};

// Retail income and its memo key must use the same denominator. A positive
// settled pool owns its headcount. Before settlement, prefer the market
// roster and fall back to the cell roster, preserving its summation order.
template<class Population, class Add>
MerchantRetailBasis merchant_retail_basis(
        int32_t market, int32_t cell,
        const std::vector<int64_t> &pools, const std::vector<int64_t> &heads,
        const std::vector<int32_t> &market_offsets, const std::vector<int32_t> &market_slots,
        const std::vector<int32_t> &cell_offsets, const std::vector<int32_t> &cell_slots,
        const Population &population, Add add) {
    if (market < 0 || cell < 0) return {};
    const size_t m = static_cast<size_t>(market);
    if (m < pools.size() && m < heads.size() && pools[m] > 0)
        return {pools[m], std::max<int64_t>(0, heads[m])};

    const bool use_market = m + 1 < market_offsets.size() &&
        market_offsets[m + 1] > market_offsets[m];
    const auto &offsets = use_market ? market_offsets : cell_offsets;
    const auto &slots = use_market ? market_slots : cell_slots;
    const size_t i = use_market ? m : static_cast<size_t>(cell);
    if (i + 1 >= offsets.size()) return {};
    int64_t total = 0;
    for (int32_t k = offsets[i]; k < offsets[i + 1]; ++k) {
        const int32_t slot = slots[k];
        if (slot >= 0 && static_cast<size_t>(slot) < population.size())
            total = add(total, std::max<int64_t>(0, population[slot]));
    }
    return {0, total};
}

} // namespace pk
