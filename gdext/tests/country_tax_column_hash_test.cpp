#include "country_tax_column_hash.h"
#include <algorithm>
#include <cassert>
#include <cstdint>
#include <limits>
#include <vector>

int main() {
    constexpr int32_t inherit = std::numeric_limits<int32_t>::min();
    std::vector<int32_t> values(101, inherit);
    const auto check = [&](size_t start, size_t count, uint64_t seed) {
        const auto *p = values.data() + start;
        const auto *bytes = reinterpret_cast<const uint8_t *>(p);
        assert(pk::country_tax_column_hash(seed, p, count) ==
               pk::hashing::fnv1a::scalar(seed, bytes, count * sizeof(int32_t)));
    };
    for (uint64_t i = 0; i < 256; ++i) {
        const uint64_t seed = (i << 56) | 0x0000123456789000ULL | i;
        check(0, 96, seed);
        check(1, i % 100, seed);
    }
    // One explicit rate or mode must keep its exact position in the byte stream.
    for (size_t i = 0; i < 96; ++i) {
        for (int32_t rate : {0, 1, -1, -3000, 10000, 65535, 65536, 0x01000000, INT32_MAX, inherit + 1}) {
            values[i] = rate;
            check(0, values.size(), 1469598103934665603ULL);
        }
        values[i] = inherit;
    }
    // Match a long goods column, including its final incomplete block.
    values.assign(2549, inherit);
    for (size_t i = 0; i < 256; ++i) {
        const auto seed = 0x3141592653589700ULL | i;
        check(1, 2548, seed);
        values[i] = static_cast<int32_t>(i);
        check(0, 2549, seed);
        values[i] = inherit;
    }
    for (size_t i = 0; i < values.size(); i += 17) values[i] = -1;
    check(1, 2547, UINT64_MAX);
    std::fill(values.begin(), values.end(), -1);
    check(1, 2548, 0);
    std::fill(values.begin(), values.end(), 0);
    check(1, 100, 0);
}
