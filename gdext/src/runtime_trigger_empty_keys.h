#pragma once

#include <array>
#include <cstdint>
#include <cstring>
#include <limits>
#include <vector>

namespace pk::trigger_keys {

inline constexpr uint64_t prime = 1099511628211ULL;

// FNV-1a simulation checksum for 64 empty distinct slots. For inputs with the
// same low byte, each byte XOR changes both by the same signed amount. Their
// difference is therefore multiplied by prime once per byte, modulo 2^64.
// Tabulate the low-byte contribution and multiply the remaining bits once.
struct EmptyRow {
    std::array<int64_t, 64> keys{};
    std::array<uint64_t, 256> little{}, big{};
    uint64_t multiplier = 1;

    static constexpr size_t bytes = 64 * sizeof(int64_t);

    EmptyRow() {
        keys.fill(std::numeric_limits<int64_t>::min());
        for (size_t i = 0; i < bytes; ++i) multiplier *= prime;
        uint64_t zeros = 1;
        for (int i = 0; i < 7; ++i) zeros *= prime;
        for (size_t i = 0; i < little.size(); ++i) {
            uint64_t le = i, be = i;
            for (size_t n = 0; n < keys.size(); ++n) {
                le = ((le * zeros) ^ 0x80u) * prime;
                be = (be ^ 0x80u) * prime * zeros;
            }
            little[i] = le;
            big[i] = be;
        }
    }
};

inline bool mix_empty_row(const std::vector<int64_t> &keys, uint64_t &a, uint64_t &b,
                          bool little_endian) {
    if (keys.size() != 64) return false;
    static const EmptyRow row;
    if (std::memcmp(keys.data(), row.keys.data(), EmptyRow::bytes) != 0) return false;
    const auto &table = little_endian ? row.little : row.big;
    a = (a & ~uint64_t{255}) * row.multiplier + table[a & 255];
    b = (b & ~uint64_t{255}) * row.multiplier + table[b & 255];
    return true;
}

} // namespace pk::trigger_keys
