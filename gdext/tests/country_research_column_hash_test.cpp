#include "country_research_column_hash.h"
#include <cassert>
#include <cstdint>
#include <vector>

int main() {
    using namespace pk;
    const uint64_t values[] = {0, 1, 255, 256, 65535, 65536, 0x7fffffff,
        0x80000000, UINT32_MAX, 1ULL << 32, 1ULL << 63, UINT64_MAX};
    std::vector<uint64_t> cells;
    for (uint64_t value : values) {
        for (uint64_t seed = 0; seed < 256; ++seed) {
            const uint64_t start = 0x76543210fedcba00ULL | seed;
            uint8_t bytes[8];
            for (unsigned i = 0; i < 8; ++i)
                bytes[i] = static_cast<uint8_t>(value >> (8 * i));
            assert(country_research::mix_evidence_field(start, value) ==
                   hashing::fnv1a::scalar(start, bytes, sizeof(bytes)));
        }
        for (uint64_t id : values) {
            // Include keys where only one half fits the compact path.
            cells.push_back((id << 32) | static_cast<uint32_t>(value));
            constexpr uint64_t seed = 1469598103934665603ULL;
            assert(country_research::mix_signal_cells(seed, cells) ==
                   hashing::fnv1a::scalar(seed, reinterpret_cast<const uint8_t *>(cells.data()),
                                          cells.size() * sizeof(uint64_t)));
        }
    }
    // Evidence is five little-endian 64-bit fields per row. Neither native
    // padding nor a row count belongs to the byte stream.
    struct Evidence {
        int32_t signal, count;
        int64_t first_day, last_day;
        int32_t first_cell;
    };
    country_research::EvidenceMemo memo;
    std::vector<Evidence> rows;
    auto check = [&](uint64_t seed) {
        uint64_t expected = seed;
        for (const auto &row : rows) {
            for (int64_t value : {int64_t(row.signal), int64_t(row.count),
                    row.first_day, row.last_day, int64_t(row.first_cell)}) {
                uint8_t bytes[8];
                for (unsigned i = 0; i < 8; ++i)
                    bytes[i] = static_cast<uint8_t>(static_cast<uint64_t>(value) >> (8 * i));
                expected = hashing::fnv1a::scalar(expected, bytes, sizeof(bytes));
            }
        }
        assert(memo.mix(seed, rows) == expected);
    };
    for (size_t n : {0, 1, 25, 26, 255, 256, 257, 2543, 4096, 4097}) {
        rows.resize(n, {123, 65536, -1, INT64_MAX, INT32_MIN});
        check(1);
        check(257);
    }
    rows.resize(2543);
    for (uint64_t i = 0; i < 256; ++i) check(i);
    for (uint64_t i = 0; i < 256; ++i) check(~i);
    rows[255].signal = -1;
    check(0);
    rows[256].count++;
    check(256);
    rows[512].first_day = INT64_MIN;
    check(0);
    rows[0].last_day = 0;
    check(0);
    rows.back().first_cell = 47;
    check(0);
    rows.insert(rows.begin() + 1, {0, 0, 1, 2, 3});
    check(0);
    rows.erase(rows.begin() + 1);
    check(0);
}
