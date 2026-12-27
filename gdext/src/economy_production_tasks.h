#pragma once

#include <algorithm>
#include <cstdint>
#include <map>
#include <vector>

namespace pk {
// Indices refer to the frozen production workset, never to the physical cell id.
// A market owns both inventory and merchant accounts. Keep all its cells on
// one task in original cursor order, even if they are interleaved in the input.
inline std::vector<std::vector<int32_t>> production_market_tasks(
        const std::vector<int32_t> &markets, const std::vector<int64_t> &weights,
        int32_t cap) {
    if (cap < 1 || markets.size() != weights.size()) return {};
    struct Batch { int64_t work = 0; std::vector<int32_t> cells; };
    std::map<int32_t, Batch> batches;
    for (size_t i = 0; i < markets.size(); ++i) {
        if (markets[i] < 0 || weights[i] <= 0) return {};
        auto &batch = batches[markets[i]];
        batch.work += weights[i];
        batch.cells.push_back(static_cast<int32_t>(i));
    }
    std::vector<const Batch *> order;
    for (const auto &item : batches) order.push_back(&item.second);
    std::stable_sort(order.begin(), order.end(), [](const Batch *a, const Batch *b) {
        return a->work > b->work;
    });
    const size_t count = std::min(order.size(), static_cast<size_t>(cap));
    std::vector<std::vector<int32_t>> tasks(count);
    std::vector<int64_t> loads(count);
    for (const auto *batch : order) {
        const size_t t = std::min_element(loads.begin(), loads.end()) - loads.begin();
        tasks[t].insert(tasks[t].end(), batch->cells.begin(), batch->cells.end());
        loads[t] += batch->work;
    }
    return tasks;
}

// Diagnostics follow the same cell ownership and ordered merge as ProductionResult.
struct ProductionCellCounters {
    int64_t scan_steps = 0, scan_calls = 0, labor_updates = 0;
    double labor_ms = 0;
    static inline thread_local ProductionCellCounters *current = nullptr;
    struct ProductionCounterScope {
        ProductionCellCounters *previous = current;
        explicit ProductionCounterScope(ProductionCellCounters &target) { current = &target; }
        ~ProductionCounterScope() { current = previous; }
        ProductionCounterScope(const ProductionCounterScope &) = delete;
        ProductionCounterScope &operator=(const ProductionCounterScope &) = delete;
    };
};
} // namespace pk
