#include "../src/economy_runtime_investment_competition.h"
#include <cassert>
#include <limits>

int main() {
    using namespace pk::investment_competition;
    constexpr std::array<int32_t, 3> bands{9830, 19661, 32768};
    constexpr std::array<int32_t, 4> shares{6554, 16384, 32768, 49152};
    auto share = [&](int64_t advantage) { return share_q16(advantage, 4096, bands, shares); };
    assert(share(-1) == 0 && share(0) == 0 && share(4095) == 0);
    assert(share(4096) == 6554 && share(9829) == 6554);
    assert(share(9830) == 16384 && share(19661) == 32768 && share(32768) == 49152);
    assert(share_q16(65535, 65536, bands, shares) == 0);
    // 20 units of new demand and 400 units contestable, across consecutive commitments.
    auto remaining = [](int64_t reservation) {
        return std::max<int64_t>(0, 20 - reservation)
            + unreserved(400, excess_reservation(reservation, 20));
    };
    assert(remaining(0) == 420 && remaining(15) == 405 && remaining(20) == 400);
    assert(remaining(350) == 70 && remaining(420) == 0);
    assert(remaining(std::numeric_limits<int64_t>::max()) == 0);
    assert(!use_history(true, true, 1, 30)); // live data supersedes history
    assert(!use_history(false, false, 1, 30)); // demolished or suspended
    assert(!use_history(true, false, -1, 30)); // future
    assert(!use_history(true, false, 31, 30)); // stale
    assert(use_history(true, false, 30, 30));

    // Restore keeps the authoritative insertion order. The lookup index must
    // isolate both adjacent cells and each byproduct of the same activity.
    struct Record { int32_t cell, type_id, output_good; };
    std::vector<Record> rows{{1, 8, 4}, {0, 8, 3}, {1, 7, 5}, {1, 8, 2}};
    std::vector<std::vector<uint32_t>> index;
    build_history_index(index, rows, 3);
    assert(index[0].size() == 1 && index[2].empty());
    assert((index[1] == std::vector<uint32_t>{2, 3, 0}));
    const auto middle = find_offer(index[1], rows, 8, 3);
    assert(middle != index[1].end() && *middle == 0);
    index[1].insert(middle, static_cast<uint32_t>(rows.size()));
    rows.push_back({1, 8, 3});
    assert(*find_offer(index[1], rows, 8, 3) == 4);
    assert(find_offer(index[1], rows, 9, 0) == index[1].end());
    const auto incremental = index;
    index.clear();
    build_history_index(index, rows, 3);
    assert(incremental == index);
}
