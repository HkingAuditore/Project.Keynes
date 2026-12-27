#pragma once

#include "fnv1a_bytes.h"
#include <array>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <limits>

namespace pk {
// Preserve the raw country snapshot byte stream, including partial blocks.
// Most tax rate and mode columns consist of long runs of inherited entries.
inline uint64_t country_tax_column_hash(uint64_t hash, const int32_t *data, size_t count) {
    constexpr size_t width = 16;
    using Block = std::array<int32_t, width>;
    static constexpr size_t bytes = width * sizeof(int32_t);
    static const Block inherited = [] {
        Block block{};
        block.fill(std::numeric_limits<int32_t>::min());
        return block;
    }();
    // Same fixed-block shortcut as fnv1a::bytes for the -1 map sentinel.
    // Generate the table from the native int32 representation used by saves.
    static const auto suffix = [] {
        std::array<uint64_t, 256> table{};
        for (size_t i = 0; i < table.size(); ++i)
            table[i] = hashing::fnv1a::scalar(i,
                reinterpret_cast<const uint8_t *>(inherited.data()), bytes);
        return table;
    }();
    constexpr uint64_t scale = [] {
        uint64_t value = 1;
        for (size_t i = 0; i < bytes; ++i) value *= 1099511628211ULL;
        return value;
    }();
    while (count >= width) {
        if (std::memcmp(data, inherited.data(), bytes) == 0) {
            hash = (hash & ~uint64_t{255}) * scale + suffix[static_cast<uint8_t>(hash)];
        } else {
#if defined(_WIN32) || (defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__)
            // Sparse overrides break the uniform block. Inherited entries still
            // encode three zero bytes followed by 0x80, even in mixed blocks.
            constexpr uint64_t prime = 1099511628211ULL;
            constexpr uint64_t cube = prime * prime * prime;
            static constexpr Block zero{};
            if (std::memcmp(data, zero.data(), bytes) == 0) {
                hash *= scale;
            } else if (data[0] == -1) {
                // Keep the generic all-ones fast path for negative rates.
                hash = hashing::fnv1a::bytes(hash, reinterpret_cast<const uint8_t *>(data), bytes);
            } else {
                for (size_t i = 0; i < width; ++i) {
                    const auto value = static_cast<uint32_t>(data[i]);
                    if ((value & 0x00ffffffu) == 0) {
                        hash = ((hash * cube) ^ (value >> 24)) * prime;
                    } else {
                        hash = (hash ^ static_cast<uint8_t>(value)) * prime;
                        hash = (hash ^ static_cast<uint8_t>(value >> 8)) * prime;
                        if (value <= UINT16_MAX) {
                            hash *= prime * prime;
                            continue;
                        }
                        hash = (hash ^ static_cast<uint8_t>(value >> 16)) * prime;
                        hash = (hash ^ (value >> 24)) * prime;
                    }
                }
            }
#else
            hash = hashing::fnv1a::bytes(hash, reinterpret_cast<const uint8_t *>(data), bytes);
#endif
        }
        data += width;
        count -= width;
    }
    return hashing::fnv1a::bytes(hash, reinterpret_cast<const uint8_t *>(data),
                                 count * sizeof(int32_t));
}
} // namespace pk
