#include "economy_production_tasks.h"
#include <cassert>
#include <iostream>
#include <map>
#include <thread>

int main() {
    using namespace pk;
    // Interleaved cells, nonidentity markets, unequal costs, and two shared stocks.
    const std::vector<int32_t> markets{8, 2, 8, 5, 2, 1, 8};
    const std::vector<int64_t> weights{9, 3, 2, 1, 5, 7, 3};
    for (int cap : {1, 2, 3, 4, 16}) {
        auto tasks = production_market_tasks(markets, weights, cap);
        assert(tasks.size() == static_cast<size_t>(std::min(cap, 4)));
        assert(tasks == production_market_tasks(markets, weights, cap));
        std::map<int, int> assigned;
        std::vector<int> seen(markets.size());
        std::map<int, int> stock;
        std::vector<int> paid(markets.size());
        for (int t = static_cast<int>(tasks.size()) - 1; t >= 0; --t) {
            assert(!tasks[t].empty());
            for (auto i : tasks[t]) {
                assert(++seen.at(i) == 1);
                assert(assigned.emplace(markets[i], t).first->second == t);
                int &remaining = stock.emplace(markets[i], 10).first->second;
                paid[i] = std::min<int>(weights[i], remaining);
                remaining -= paid[i];
            }
        }
        assert((paid == std::vector<int>{9, 3, 1, 1, 5, 7, 0}));
    }
    assert(production_market_tasks({0,0,0}, {1,2,3}, 8).size() == 1);
    assert(production_market_tasks({}, {}, 8).empty());
    assert(production_market_tasks({1,-1}, {1,1}, 2).empty());
    assert(production_market_tasks({1}, {}, 2).empty());
    assert(production_market_tasks({1}, {1}, 0).empty());
    assert(production_market_tasks({1,2}, {1,0}, 2).empty());
    ProductionCellCounters outer, inner, worker;
    assert(ProductionCellCounters::current == nullptr);
    {
        ProductionCellCounters::ProductionCounterScope scope(outer);
        std::thread other([&] {
            assert(ProductionCellCounters::current == nullptr);
            ProductionCellCounters::ProductionCounterScope local(worker);
            ++ProductionCellCounters::current->scan_calls;
        });
        {
            ProductionCellCounters::ProductionCounterScope nested(inner);
            ++ProductionCellCounters::current->labor_updates;
        }
        other.join();
        assert(ProductionCellCounters::current == &outer);
        assert(outer.scan_calls == 0 && inner.labor_updates == 1 && worker.scan_calls == 1);
    }
    assert(ProductionCellCounters::current == nullptr);
    std::cout << "production market scheduling PASS" << std::endl;
}
