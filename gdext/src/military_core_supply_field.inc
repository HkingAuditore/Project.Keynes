// Pure weighted-route supply model:
//   1. Multi-source Dijkstra from a country's owned & controlled passable land
//      territory gives each army/holder its shortest weighted route cost `d`
//      and nearest homeland entry cell `anchor_cell` (including sea crossings
//      for unlocked water tiers; hostile-controlled land blocks the route).
//   2. Transit efficiency `eta = denom / (denom + effective_d)` turns net need
//      `x` into gross market purchase `y = ceil(x / eta)`.
//   3. Budget / treasury / connected homeland markets cap actual purchase `y'`.
//   4. Actual delivered supply is `x' = floor(y' * eta)`, with `y' - x'` booked
//      as transit loss in `_ledger_consumed` so goods conservation stays exact.
namespace {

constexpr int64_t kSupplyHalfLifeCostQ16 = 60LL * MILITARY_Q16; // ~20 plain hexes => 50% efficiency
constexpr int32_t kSupplySeaBaseCostQ16 = (MILITARY_Q16 * 3) / 2; // 0.5x plain land step before naval stat
constexpr int32_t kSupplyMaxBfsMarkets = 16;
constexpr int32_t kSupplyMaxBfsNodes = 256;

inline int64_t mul_div_ceil_safe(int64_t a, int64_t b, int64_t denom) {
    if (a <= 0 || b <= 0 || denom <= 0) return 0;
    constexpr int64_t kCap = INT64_MAX / 4;
    const int64_t q = a / denom;
    const int64_t r = a % denom;
    if (q > kCap / b) return kCap;
    const int64_t high = q * b;
    const int64_t low = (r <= (INT64_MAX - denom) / b)
        ? (r * b + denom - 1) / denom
        : mul_div(r, b, denom) + 1;
    if (high > kCap - low) return kCap;
    return high + low;
}

inline int32_t supply_efficiency_q16(int32_t route_cost_q16, int32_t transport_stat_q16) {
    if (route_cost_q16 < 0) return 0;
    if (route_cost_q16 == 0) return MILITARY_Q16;
    const int32_t transport = std::clamp<int32_t>(
        transport_stat_q16, MILITARY_Q16 / 8, MILITARY_Q16 * 8);
    const int64_t eff_d = mul_div(route_cost_q16, MILITARY_Q16, transport);
    const int64_t denom = kSupplyHalfLifeCostQ16;
    const int64_t eta = (denom * static_cast<int64_t>(MILITARY_Q16)) / (denom + eff_d);
    return static_cast<int32_t>(std::clamp<int64_t>(eta, 1, MILITARY_Q16));
}

inline bool is_homeland_supply_cell(const MilitaryCore &core, const MilitaryWorldDigest &digest,
                                    int32_t cell, int32_t country) {
    if (cell < 0 || cell >= core.terrain().cell_count) return false;
    if (core.terrain().is_water[static_cast<size_t>(cell)]) return false;
    if (!military_owns_cell(core, digest, cell, country)) return false;
    return core.passable_for(cell, country, digest);
}

// Weighted supply step cost from `from` -> `to`.
// Land requires friendly control or unowned neutral land (hostile control cuts
// the supply line). Water uses the country's unlocked water tiers and naval
// transport stat so amphibious fronts receive overseas supply seamlessly.
inline int32_t supply_step_cost_q16(const MilitaryCore &core, const MilitaryWorldDigest &digest,
                                    int32_t from, int32_t to, int32_t country) {
    const auto &terrain = core.terrain();
    if (from < 0 || to < 0 || from >= terrain.cell_count || to >= terrain.cell_count) return -1;
    if (!core.passable_for(to, country, digest)) return -1;
    if (terrain.is_water[static_cast<size_t>(to)]) {
        const int32_t naval = std::clamp<int32_t>(
            stat_or(digest, country, MSTAT_NAVAL_TRANSPORT), MILITARY_Q16 / 8, MILITARY_Q16 * 8);
        const int64_t sea = mul_div(kSupplySeaBaseCostQ16, MILITARY_Q16, naval);
        return static_cast<int32_t>(std::clamp<int64_t>(sea, MILITARY_Q16 / 2, MILITARY_Q16 * 6));
    }
    const int32_t ctrl = controller_of_cell(core, digest, to);
    if (ctrl >= 0 && ctrl != country && !core.has_open_borders(country, ctrl)) return -1;
    return core.step_cost_q16(from, to, country, digest);
}

struct SupplyRouteResult {
    int32_t anchor_cell = -1;
    int32_t route_cost_q16 = -1;
    int32_t efficiency_q16 = 0;
    bool reachable() const { return anchor_cell >= 0 && route_cost_q16 >= 0 && efficiency_q16 > 0; }
};

struct SupplyRouteSolver {
    struct HeapItem {
        int32_t dist;
        int32_t node;
    };
    static bool heap_less(const HeapItem &a, const HeapItem &b) {
        return a.dist != b.dist ? a.dist < b.dist : a.node < b.node;
    }
    static void heap_push(std::vector<HeapItem> &h, HeapItem item) {
        h.push_back(item);
        size_t i = h.size() - 1;
        while (i > 0) {
            const size_t p = (i - 1) / 4;
            if (!heap_less(h[i], h[p])) break;
            std::swap(h[i], h[p]);
            i = p;
        }
    }
    static HeapItem heap_pop(std::vector<HeapItem> &h) {
        HeapItem top = h.front();
        h.front() = h.back();
        h.pop_back();
        size_t i = 0;
        const size_t n = h.size();
        for (;;) {
            const size_t first = i * 4 + 1;
            if (first >= n) break;
            size_t best = first;
            for (size_t k = first + 1; k < first + 4 && k < n; ++k) {
                if (heap_less(h[k], h[best])) best = k;
            }
            if (!heap_less(h[best], h[i])) break;
            std::swap(h[i], h[best]);
            i = best;
        }
        return top;
    }

    std::vector<int32_t> dist;
    std::vector<int32_t> anchor;
    std::vector<uint32_t> stamp;
    std::vector<uint8_t> closed;
    std::vector<uint32_t> target_stamp;
    std::vector<HeapItem> heap;
    uint32_t gen = 1;
    uint32_t tgen = 1;

    // Solves shortest weighted supply distance from country's homeland to every
    // cell in `targets`, storing results into `out` (parallel to `targets`).
    void solve_country(const MilitaryCore &core, const MilitaryWorldDigest &digest,
                       int32_t country, const std::vector<int32_t> &targets,
                       std::vector<SupplyRouteResult> &out) {
        out.assign(targets.size(), SupplyRouteResult{});
        const int32_t cells = core.terrain().cell_count;
        if (cells <= 0 || targets.empty() || country < 0 || country >= digest.country_capacity) return;
        const int32_t transport_stat = stat_or(digest, country, MSTAT_SUPPLY_TRANSPORT);

        if (static_cast<int32_t>(target_stamp.size()) < cells) {
            target_stamp.assign(static_cast<size_t>(cells), 0u);
        }
        if (++tgen == 0) {
            std::fill(target_stamp.begin(), target_stamp.end(), 0u);
            tgen = 1;
        }
        int32_t remaining = 0;
        for (size_t i = 0; i < targets.size(); ++i) {
            const int32_t cell = targets[i];
            if (cell < 0 || cell >= cells) continue;
            if (is_homeland_supply_cell(core, digest, cell, country)) {
                out[i] = {cell, 0, MILITARY_Q16};
                continue;
            }
            if (target_stamp[static_cast<size_t>(cell)] != tgen) {
                target_stamp[static_cast<size_t>(cell)] = tgen;
                ++remaining;
            }
        }
        if (remaining == 0) return;

        if (static_cast<int32_t>(dist.size()) < cells) {
            dist.assign(static_cast<size_t>(cells), 0);
            anchor.assign(static_cast<size_t>(cells), -1);
            stamp.assign(static_cast<size_t>(cells), 0u);
            closed.assign(static_cast<size_t>(cells), 0u);
        }
        if (++gen == 0) {
            std::fill(stamp.begin(), stamp.end(), 0u);
            gen = 1;
        }
        heap.clear();

        const auto &terrain = core.terrain();
        const int32_t neighbor_total = static_cast<int32_t>(terrain.neighbors.size());
        const int32_t *neighbors = terrain.neighbors.data();

        // Mark all homeland cells as distance 0, and push only frontier cells
        // (those adjacent to at least one non-homeland cell) into the heap.
        for (int32_t c = 0; c < cells; ++c) {
            if (!is_homeland_supply_cell(core, digest, c, country)) continue;
            stamp[static_cast<size_t>(c)] = gen;
            dist[static_cast<size_t>(c)] = 0;
            anchor[static_cast<size_t>(c)] = c;
            closed[static_cast<size_t>(c)] = 0;
            if (c * 6 + 5 >= neighbor_total) continue;
            bool frontier = false;
            for (int32_t d = 0; d < 6; ++d) {
                const int32_t nb = neighbors[c * 6 + d];
                if (nb >= 0 && nb < cells && !is_homeland_supply_cell(core, digest, nb, country)) {
                    frontier = true;
                    break;
                }
            }
            if (frontier) {
                heap_push(heap, HeapItem{0, c});
            } else {
                closed[static_cast<size_t>(c)] = 1;
            }
        }

        while (!heap.empty() && remaining > 0) {
            const HeapItem cur = heap_pop(heap);
            const size_t cu = static_cast<size_t>(cur.node);
            if (closed[cu]) continue;
            closed[cu] = 1;
            if (target_stamp[cu] == tgen) {
                --remaining;
                if (remaining == 0) break;
            }
            if (cur.node * 6 + 5 >= neighbor_total) continue;
            for (int32_t d = 0; d < 6; ++d) {
                const int32_t nb = neighbors[cur.node * 6 + d];
                if (nb < 0 || nb >= cells) continue;
                const size_t nu = static_cast<size_t>(nb);
                if (stamp[nu] == gen && closed[nu]) continue;
                const int32_t step = supply_step_cost_q16(core, digest, cur.node, nb, country);
                if (step < 0) continue;
                const int64_t nd64 = static_cast<int64_t>(cur.dist) + static_cast<int64_t>(step);
                if (nd64 > 0x07FFFFFF) continue;
                const int32_t nd = static_cast<int32_t>(nd64);
                const int32_t anc = anchor[cu];
                if (stamp[nu] != gen || nd < dist[nu] || (nd == dist[nu] && anc < anchor[nu])) {
                    stamp[nu] = gen;
                    dist[nu] = nd;
                    anchor[nu] = anc;
                    closed[nu] = 0;
                    heap_push(heap, HeapItem{nd, nb});
                }
            }
        }

        for (size_t i = 0; i < targets.size(); ++i) {
            if (out[i].reachable()) continue;
            const int32_t cell = targets[i];
            if (cell < 0 || cell >= cells) continue;
            const size_t u = static_cast<size_t>(cell);
            if (stamp[u] == gen && anchor[u] >= 0) {
                out[i].anchor_cell = anchor[u];
                out[i].route_cost_q16 = dist[u];
                out[i].efficiency_q16 = supply_efficiency_q16(dist[u], transport_stat);
            }
        }
    }
};

SupplyRouteSolver &supply_route_solver() {
    static thread_local SupplyRouteSolver solver;
    return solver;
}

// Per-day cache of connected homeland market cells reachable from a given
// (country, anchor_cell), ordered by BFS distance ascending.
struct HomelandMarketCache {
    struct MarketCell {
        int32_t cell = -1;
        int32_t bfs_dist = 0;
    };
    std::vector<uint32_t> visit_stamp;
    std::vector<int32_t> queue;
    std::vector<int32_t> qdist;
    uint32_t gen = 1;
    std::map<std::pair<int32_t, int32_t>, std::vector<MarketCell>> by_anchor;

    void clear() {
        by_anchor.clear();
        country_markets_built.clear();
        country_markets.clear();
    }

    std::vector<uint8_t> country_markets_built;
    std::vector<std::vector<int32_t>> country_markets;

    const std::vector<MarketCell> &markets_from(const MilitaryCore &core,
                                                const MilitaryWorldDigest &digest,
                                                const std::vector<int32_t> &md_cell_off,
                                                int32_t country, int32_t anchor_cell) {
        const auto key = std::make_pair(country, anchor_cell);
        auto it = by_anchor.find(key);
        if (it != by_anchor.end()) return it->second;

        std::vector<MarketCell> &list = by_anchor[key];
        const int32_t cells = core.terrain().cell_count;
        if (anchor_cell < 0 || anchor_cell >= cells) return list;
        if (static_cast<int32_t>(visit_stamp.size()) < cells) {
            visit_stamp.assign(static_cast<size_t>(cells), 0u);
        }
        if (++gen == 0) {
            std::fill(visit_stamp.begin(), visit_stamp.end(), 0u);
            gen = 1;
        }
        queue.clear();
        qdist.clear();
        visit_stamp[static_cast<size_t>(anchor_cell)] = gen;
        queue.push_back(anchor_cell);
        qdist.push_back(0);

        const auto &terrain = core.terrain();
        const int32_t neighbor_total = static_cast<int32_t>(terrain.neighbors.size());
        const int32_t *neighbors = terrain.neighbors.data();

        // Fast bounded homeland BFS: stop as soon as we have collected enough
        // nearby markets or reached the local expansion cap.
        for (size_t head = 0; head < queue.size(); ++head) {
            const int32_t cur = queue[head];
            const int32_t cd = qdist[head];
            if (static_cast<size_t>(cur + 1) < md_cell_off.size() &&
                md_cell_off[static_cast<size_t>(cur)] < md_cell_off[static_cast<size_t>(cur) + 1]) {
                list.push_back({cur, cd});
                if (static_cast<int32_t>(list.size()) >= kSupplyMaxBfsMarkets) return list;
            }
            if (static_cast<int32_t>(queue.size()) >= kSupplyMaxBfsNodes) continue;
            if (cur * 6 + 5 >= neighbor_total) continue;
            for (int32_t d = 0; d < 6; ++d) {
                const int32_t nb = neighbors[cur * 6 + d];
                if (nb < 0 || nb >= cells) continue;
                const size_t nu = static_cast<size_t>(nb);
                if (visit_stamp[nu] == gen) continue;
                if (!is_homeland_supply_cell(core, digest, nb, country)) continue;
                visit_stamp[nu] = gen;
                queue.push_back(nb);
                qdist.push_back(cd + 1);
                if (static_cast<int32_t>(queue.size()) >= kSupplyMaxBfsNodes) break;
            }
        }
        if (!list.empty()) return list;

        // Sparse homeland fallback: scan country's homeland market cells once
        // per day and pick the nearest markets to `anchor_cell`.
        if (country >= 0 && country < digest.country_capacity) {
            if (static_cast<int32_t>(country_markets_built.size()) < digest.country_capacity) {
                country_markets_built.assign(static_cast<size_t>(digest.country_capacity), 0u);
                country_markets.resize(static_cast<size_t>(digest.country_capacity));
            }
            if (!country_markets_built[static_cast<size_t>(country)]) {
                country_markets_built[static_cast<size_t>(country)] = 1u;
                auto &cm = country_markets[static_cast<size_t>(country)];
                cm.clear();
                for (int32_t c = 0; c < cells && static_cast<size_t>(c + 1) < md_cell_off.size(); ++c) {
                    if (md_cell_off[static_cast<size_t>(c)] >= md_cell_off[static_cast<size_t>(c) + 1]) continue;
                    if (!is_homeland_supply_cell(core, digest, c, country)) continue;
                    cm.push_back(c);
                }
            }
            const auto &cm = country_markets[static_cast<size_t>(country)];
            list.reserve(cm.size());
            for (int32_t c : cm) {
                list.push_back({c, core.cell_distance(anchor_cell, c)});
            }
            std::sort(list.begin(), list.end(), [](const MarketCell &a, const MarketCell &b) {
                return a.bfs_dist != b.bfs_dist ? a.bfs_dist < b.bfs_dist : a.cell < b.cell;
            });
            if (static_cast<int32_t>(list.size()) > kSupplyMaxBfsMarkets) {
                list.resize(static_cast<size_t>(kSupplyMaxBfsMarkets));
            }
        }
        return list;
    }
};

HomelandMarketCache &homeland_market_cache() {
    static thread_local HomelandMarketCache cache;
    return cache;
}

} // namespace
