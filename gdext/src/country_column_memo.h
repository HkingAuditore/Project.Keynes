#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <vector>

namespace pk {

// For identical native bytes, FNV-1a inputs with the same low byte have
// identical XOR adjustments. Their difference scales by prime^byte_count.
// The caller mixes the column length separately, exactly as before.
class CountryColumnMemo {
    std::vector<uint8_t> previous;
    std::array<uint64_t, 256> terms{};
    std::array<bool, 256> valid{};
    uint64_t factor = 1;

    static uint64_t scale(size_t bytes) {
        uint64_t result = 1, power = 1099511628211ULL;
        while (bytes != 0) {
            if (bytes & 1u) result *= power;
            power *= power;
            bytes >>= 1;
        }
        return result;
    }

public:
    template<class T, class Compute>
    uint64_t mix(uint64_t seed, const std::vector<T> &column, Compute compute) {
        // Bound each thread's retained data. Tiny columns use their direct path.
        if (column.size() < 1024 / sizeof(T) || column.size() > 65536 / sizeof(T))
            return compute();
        const size_t bytes = column.size() * sizeof(T);
        const auto *data = reinterpret_cast<const uint8_t *>(column.data());
        // Never trust pointer identity or a world-local generation. Commits can
        // mutate a column in place, and another world may reuse its address.
        if (previous.size() != bytes || std::memcmp(previous.data(), data, bytes) != 0) {
            if (previous.size() != bytes) {
                factor = scale(bytes);
                if (previous.capacity() < bytes) std::vector<uint8_t>(bytes).swap(previous);
                else previous.resize(bytes);
            }
            std::memcpy(previous.data(), data, bytes);
            valid.fill(false);
        }
        const uint8_t low = static_cast<uint8_t>(seed);
        const uint64_t high = (seed - low) * factor;
        if (valid[low]) return high + terms[low];
        const uint64_t result = compute();
        terms[low] = result - high;
        valid[low] = true;
        return result;
    }
};

} // namespace pk
