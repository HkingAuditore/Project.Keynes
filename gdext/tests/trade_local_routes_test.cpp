#include "../src/economy_trade_local_routes.h"
#include <cassert>
#include <map>
#include <random>

namespace {
constexpr int n = 16, inf = 100000;
struct Graph {
    bool ready = true;
    int cost_scale = 1;
    std::vector<int> neighbors = std::vector<int>(6*n, -1), edge_cost = std::vector<int>(6*n);
    std::vector<uint8_t> passable = std::vector<uint8_t>(n, 1), water_class = std::vector<uint8_t>(n),
                         has_river = std::vector<uint8_t>(n);
};
struct Markets {
    struct Count { int get() const { return n; } } market_count;
    std::vector<int> cell_to_market = std::vector<int>(n);
};
struct Plan {
    struct Lane { int from, to, encoded_cost; };
    std::map<int, Lane> lanes;
    bool reset = false;
    void clear_transient() { reset = true; lanes.clear(); }
};
void refresh(Plan &plan, const Graph &a, const Graph &b, const Markets &markets) {
    pk::reset_trade_search(plan, a, markets, b.neighbors, b.edge_cost, b.passable,
        b.water_class, b.has_river, b.cost_scale, [](int cost) { return cost; }, inf);
    assert(plan.reset);
}
// Independent all-pairs oracle. Every retained lane must be optimal in the
// replacement graph, including when a one-way edit opens a remote shortcut.
std::vector<int> shortest(const Graph &g) {
    std::vector<int> cost(n*n, inf);
    for (int a=0; a<n; ++a) {
        cost[a*n+a] = 0;
        for (int e=6*a; e<6*a+6; ++e) if (g.neighbors[e]>=0) {
            int &slot = cost[a*n+g.neighbors[e]];
            slot = std::min(slot, g.edge_cost[e]);
        }
    }
    for (int k=0; k<n; ++k) for (int i=0; i<n; ++i) for (int j=0; j<n; ++j)
        cost[i*n+j] = std::min(cost[i*n+j], cost[i*n+k]+cost[k*n+j]);
    return cost;
}
}

int main() {
    Markets markets;
    Graph line;
    for (int i=0; i<n; ++i) {
        markets.cell_to_market[i] = i;
        if (i+1<n) { line.neighbors[6*i] = i+1; line.edge_cost[6*i] = 1; }
    }
    Graph shortcut = line;
    shortcut.neighbors[1] = n-1;
    shortcut.edge_cost[1] = 1;
    Plan p;
    p.lanes[0] = {0,n-1,n-1};
    p.lanes[1] = {7,8,1};
    refresh(p,line,shortcut,markets);
    assert(!p.lanes.count(0) && p.lanes.count(1));
    Markets shared = markets;
    shared.cell_to_market[0] = 7;
    shared.cell_to_market[n-1] = 8;
    refresh(p,line,shortcut,shared);
    assert(p.lanes.empty()); // a different member could now serve either end
    std::mt19937 rng(7907);
    size_t kept = 0;
    for (int run=0; run<500; ++run) {
        Graph g = line;
        for (int i=0; i<n; ++i) {
            g.edge_cost[6*i] = 1 + rng()%4;
            if (rng()%3==0) { g.neighbors[6*i+1] = rng()%n; g.edge_cost[6*i+1] = 1; }
        }
        Graph changed = g;
        const int e = 6*(rng()%n)+rng()%2;
        changed.neighbors[e] = run%3 ? int(rng()%n) : -1;
        changed.edge_cost[e] = 1 + rng()%5;
        const auto before = shortest(g), after = shortest(changed);
        Plan plan;
        for (int k=0; k<n*n; ++k) if (before[k]>0 && before[k]<inf)
            plan.lanes[k] = {k/n,k%n,before[k]};
        refresh(plan,g,changed,markets);
        for (const auto &[key,lane] : plan.lanes) assert(lane.encoded_cost == after[key]);
        kept += plan.lanes.size();
    }
    assert(kept > 0);
}
