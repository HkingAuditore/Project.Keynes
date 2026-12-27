#include "economy_market_singleton.h"
#include <cassert>
#include <vector>

int main() {
    constexpr int64_t scale = 1000;
    const int64_t max_population = INT64_MAX / UINT16_MAX;
    const int64_t max_stock = (INT64_MAX / (int64_t{1} << 31)) * scale - 1;
    std::vector<int64_t> stock{INT64_MAX, 0, -1, max_stock, INT64_MAX};
    auto direct = [&](int old_count, int new_count, int64_t population) {
        return pk::can_copy_market_row(old_count, new_count, population, stock, 1, 3, scale);
    };
    assert(direct(1, 1, 0));
    assert(direct(1, 1, max_population));
    assert(!direct(2, 1, 0));
    assert(!direct(1, 2, 0));
    assert(!direct(1, 1, max_population + 1));
    stock[3] += 1;
    assert(!direct(1, 1, 0));
}
