#include "country_column_memo.h"
#include "country_tax_column_hash.h"
#include "country_research_column_hash.h"
#include <cassert>
#include <cstdio>
#include <vector>

int main() {
    pk::CountryColumnMemo memo;
    std::vector<int32_t> column(2400, INT32_MIN);
    unsigned misses = 0;
    auto check = [&](const std::vector<int32_t> &values, uint64_t seed, bool expect_hit) {
        const unsigned before = misses;
        const uint64_t actual = memo.mix(seed, values, [&]() {
            ++misses;
            return pk::country_tax_column_hash(seed, values.data(), values.size());
        });
        assert(actual == pk::hashing::fnv1a::scalar(seed,
            reinterpret_cast<const uint8_t *>(values.data()), values.size() * sizeof(int32_t)));
        assert((before == misses) == expect_hit);
    };
    for (uint64_t i = 0; i < 256; ++i) check(column, i, false);
    const auto copy = column;
    for (uint64_t i = 0; i < 256; ++i) check(copy, ~i, true);
    for (size_t i : {0, 1, 1023, 2399}) {
        column[i] = static_cast<int32_t>(i);
        check(column, 0xff, false);
        check(column, UINT64_MAX, true);
        check(column, 0, false); // All low bytes must be invalidated together.
    }
    check(copy, 0, false);
    check(column, 0, false);
    column.resize(2399);
    check(column, 0, false);
    check(column, 256, true);
    for (size_t n : {0, 1, 255, 16385}) {
        column.resize(n);
        check(column, 0, false);
        check(column, 0, false);
    }
    // Packed research keys must invalidate on either half changing in place.
    pk::CountryColumnMemo signals;
    std::vector<uint64_t> cells(5960);
    for (size_t i = 0; i < cells.size(); ++i)
        cells[i] = (static_cast<uint64_t>(i / 120) << 32) | (i % 120);
    auto check_cells = [&](uint64_t seed, bool expect_hit) {
        bool computed = false;
        const uint64_t result = signals.mix(seed, cells, [&] {
            computed = true;
            return pk::country_research::mix_signal_cells(seed, cells);
        });
        assert(computed != expect_hit);
        assert(result == pk::hashing::fnv1a::scalar(seed,
            reinterpret_cast<const uint8_t *>(cells.data()), cells.size() * sizeof(uint64_t)));
    };
    for (uint64_t i = 0; i < 256; ++i) check_cells(i, false);
    for (uint64_t i = 0; i < 256; ++i) check_cells(~i, true);
    cells.back() ^= uint64_t{1} << 48;
    check_cells(0, false);
    check_cells(256, true);
    cells.front() ^= 65536;
    check_cells(0, false);
    cells.push_back(UINT64_MAX);
    check_cells(256, false);
    check_cells(512, true);
    std::puts("country column memo PASS");
}
