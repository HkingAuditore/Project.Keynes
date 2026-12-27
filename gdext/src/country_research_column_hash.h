#pragma once

#include "fnv1a_bytes.h"
#include "country_column_memo.h"
#include <algorithm>
#include <cstdint>
#include <vector>

namespace pk::country_research {
// Research evidence stores five little-endian 64-bit values, even for int32
// fields. Most ids, counts and days fit in two bytes. Keep the full encoding
// for negative sentinels, larger maps and long-running campaigns.
constexpr uint64_t country_prime = 1099511628211ULL;
constexpr uint64_t country_prime2 = country_prime * country_prime;
constexpr uint64_t country_prime4 = country_prime2 * country_prime2;

inline uint64_t mix_small_field(uint64_t hash, uint16_t value, uint64_t last_factor) {
    hash = (hash ^ static_cast<uint8_t>(value)) * country_prime;
    // The second byte is followed by zero bytes, each multiplying by prime.
    return (hash ^ (value >> 8)) * last_factor;
}

inline uint64_t mix_evidence_field(uint64_t hash, uint64_t value) {
    if (value <= UINT16_MAX)
        return mix_small_field(hash, static_cast<uint16_t>(value),
                               country_prime4 * country_prime2 * country_prime);
    return hashing::fnv1a::mix_u64_le(hash, value);
}

// The stored fields have mixed widths and the record can have padding.
// Compare only the five sign-extended words. The memo uses their exact
// equality and encoded size; hashing always uses little-endian field order.
class EvidenceMemo {
    static constexpr size_t rows_per_block = 256;
    static constexpr size_t fields = 5;
    std::array<CountryColumnMemo, 16> blocks;
    std::vector<uint64_t> words;

public:
    template<class EvidenceRecord>
    uint64_t mix(uint64_t hash, const std::vector<EvidenceRecord> &rows) {
        // Keep a bounded prefix per thread. Never insert block lengths into
        // the stream. A changed block can feed a new seed to the next one.
        // Match the 1 KiB minimum in CountryColumnMemo.
        constexpr size_t stride = fields * sizeof(uint64_t);
        constexpr size_t min_rows = (1024 + stride - 1) / stride;
        size_t first = 0;
        for (size_t block = 0; block < blocks.size() && rows.size() - first >= min_rows; ++block) {
            const size_t count = std::min(rows_per_block, rows.size() - first);
            words.resize(count * fields);
            auto *out = words.data();
            for (size_t i = first; i < first + count; ++i) {
                const auto &row = rows[i];
                *out++ = static_cast<uint64_t>(row.signal);
                *out++ = static_cast<uint64_t>(row.count);
                *out++ = static_cast<uint64_t>(row.first_day);
                *out++ = static_cast<uint64_t>(row.last_day);
                *out++ = static_cast<uint64_t>(row.first_cell);
            }
            hash = blocks[block].mix(hash, words, [&] {
                uint64_t result = hash;
                for (uint64_t value : words) result = mix_evidence_field(result, value);
                return result;
            });
            first += count;
        }
        return direct(hash, rows, first);
    }

    template<class EvidenceRecord>
    static uint64_t direct(uint64_t hash, const std::vector<EvidenceRecord> &rows, size_t first = 0) {
        for (; first < rows.size(); ++first) {
            const auto &row = rows[first];
            hash = mix_evidence_field(hash, static_cast<uint64_t>(row.signal));
            hash = mix_evidence_field(hash, static_cast<uint64_t>(row.count));
            hash = mix_evidence_field(hash, static_cast<uint64_t>(row.first_day));
            hash = mix_evidence_field(hash, static_cast<uint64_t>(row.last_day));
            hash = mix_evidence_field(hash, static_cast<uint64_t>(row.first_cell));
        }
        return hash;
    }
};

inline uint64_t mix_signal_cells(uint64_t hash, const std::vector<uint64_t> &cells) {
#if defined(_WIN32) || (defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__)
    // Each key packs the cell in the low 32 bits and the signal in the high 32.
    for (uint64_t key : cells) {
        if ((key & 0xffff0000ffff0000ULL) == 0) {
            constexpr uint64_t factor = country_prime2 * country_prime;
            hash = mix_small_field(hash, static_cast<uint16_t>(key), factor);
            hash = mix_small_field(hash, static_cast<uint16_t>(key >> 32), factor);
        } else {
            hash = hashing::fnv1a::mix_u64_le(hash, key);
        }
    }
    return hash;
#else
    // Vector columns use native bytes, unlike individual evidence fields.
    return hashing::fnv1a::bytes(hash, reinterpret_cast<const uint8_t *>(cells.data()),
                                cells.size() * sizeof(uint64_t));
#endif
}
} // namespace pk::country_research
