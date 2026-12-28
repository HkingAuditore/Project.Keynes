#pragma once

#include <algorithm>
#include <cstdint>
#include <limits>
#include <utility>
#include <vector>

namespace pk {
// On a graph replacement the dated search workspace and point cache always
// expire. Keep a market lane only if neither its old path nor an equal/shorter
// alternative can touch an edit. The unchanged prefix and suffix of either
// path exist in the old undirected graph, even for a newly opened shortcut.
template<class Graph, class Plan, class Markets, class Decode>
void reset_trade_search(Plan &plan, const Graph &old, const Markets &markets,
        const std::vector<int32_t> &neighbors, const std::vector<int32_t> &costs,
        const std::vector<uint8_t> &passable, const std::vector<uint8_t> &water,
        const std::vector<uint8_t> &river, int32_t scale, Decode decode, int32_t cost_mask) {
    const size_t n = passable.size();
    if (!old.ready || plan.lanes.empty() || scale != old.cost_scale ||
        old.passable.size() != n || old.water_class.size() != n || old.has_river.size() != n ||
        old.neighbors.size() != 6 * n || old.edge_cost.size() != 6 * n ||
        markets.cell_to_market.size() != n) {
        plan.clear_transient();
        return;
    }
    constexpr int32_t far = std::numeric_limits<int32_t>::max();
    std::vector<int32_t> distance(n, far), queue;
    // Keep reverse adjacency as well: topology inputs need not be symmetric.
    std::vector<int32_t> head(n, -1), next(n * 6, -1);
    const auto seed = [&](int32_t cell) {
        if (cell >= 0 && distance[cell] != 0) {
            distance[cell] = 0;
            queue.push_back(cell);
        }
    };
    for (size_t c = 0; c < n; ++c) {
        bool changed = old.passable[c] != passable[c] || old.water_class[c] != water[c] ||
            old.has_river[c] != river[c];
        for (size_t e = c * 6; e < c * 6 + 6; ++e) {
            const int32_t to = old.neighbors[e];
            if (to != neighbors[e] || old.edge_cost[e] != costs[e]) {
                changed = true;
                seed(to);
                seed(neighbors[e]);
            }
            if (to < 0) continue;
            next[e] = head[to];
            head[to] = static_cast<int32_t>(e);
        }
        if (changed) seed(static_cast<int32_t>(c));
    }
    // One physical hop costs at least one, including the shore transfers of
    // compressed water routes. Counting even blocked cells is conservative.
    for (size_t i = 0; i < queue.size(); ++i) {
        const int32_t c = queue[i];
        const auto visit = [&](int32_t to) {
            if (to < 0 || distance[to] != far) return;
            distance[to] = distance[c] + 1;
            queue.push_back(to);
        };
        for (int d = 0; d < 6; ++d) visit(old.neighbors[6 * c + d]);
        for (int e = head[c]; e >= 0; e = next[e]) visit(e / 6);
    }
    std::vector<int32_t> nearest(markets.market_count.get(), far);
    for (size_t c = 0; c < n; ++c) {
        const int32_t m = markets.cell_to_market[c];
        if (m < 0 || static_cast<size_t>(m) >= nearest.size()) continue;
        // A changed water or passability flag may move a neighboring portal.
        nearest[m] = std::min(nearest[m], std::max(0, distance[c] - 1));
    }
    auto lanes = std::move(plan.lanes);
    plan.clear_transient();
    for (auto it = lanes.begin(); it != lanes.end();) {
        const auto &lane = it->second;
        const int32_t a = markets.cell_to_market[lane.from], b = markets.cell_to_market[lane.to];
        const int32_t cost = decode(lane.encoded_cost);
        if (a < 0 || b < 0 || static_cast<size_t>(a) >= nearest.size() ||
            static_cast<size_t>(b) >= nearest.size() || cost <= 0 || cost >= cost_mask ||
            int64_t(nearest[a]) + nearest[b] <= cost) it = lanes.erase(it);
        else ++it;
    }
    plan.lanes.swap(lanes);
}
} // namespace pk
