#pragma once
#include <cstdint>
#include <limits>
#include <unordered_map>

namespace pk {
// Per-dispatch scratch. Keys use the current market mapping, including after
// district changes. Order lines contain net cargo after transport losses.
class TradeInbound {
    struct Total { int64_t quantity = 0, saturations = 0; };
    std::unordered_map<uint64_t, Total> totals;
    static uint64_t key(int32_t market, int32_t good) {
        return (uint64_t(uint32_t(market)) << 32) | uint32_t(good);
    }
public:
    template<class Orders, class Markets>
    void build(const Orders &orders, const Markets &markets) {
        totals.clear();
        for (int32_t i = 0; i < orders.size(); ++i) {
            if (orders.cargo_delivered[i]) continue;
            const int32_t cell = orders.destinations[i];
            const int32_t market = cell >= 0 && static_cast<std::size_t>(cell) < markets.size()
                ? markets[cell] : cell;
            for (int32_t j = orders.line_offsets[i]; j < orders.line_offsets[i + 1]; ++j) {
                auto &total = totals[key(market, orders.line_goods[j])];
                const int64_t qty = orders.line_quantities[j];
                if (qty > std::numeric_limits<int64_t>::max() - total.quantity) {
                    total.quantity = std::numeric_limits<int64_t>::max();
                    ++total.saturations;
                } else {
                    total.quantity += qty;
                }
            }
        }
    }
    int64_t quantity(int32_t market, int32_t good, int64_t *sat = nullptr) const {
        const auto it = totals.find(key(market, good));
        if (it == totals.end()) return 0;
        if (sat) *sat += it->second.saturations;
        return it->second.quantity;
    }
};
}
