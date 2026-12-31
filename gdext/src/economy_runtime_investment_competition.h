#pragma once

#include <algorithm>
#include <array>
#include <cstdint>
#include <tuple>
#include <vector>

namespace pk::investment_competition {

// History is encoded and hashed in insertion order. Sort only the per-cell
// offsets, so a restore and an incremental insert produce identical lookups.
template<class Rows>
void build_history_index(std::vector<std::vector<uint32_t>> &index,
                         const Rows &rows, size_t cells) {
    index.resize(cells);
    for (uint32_t i = 0; i < rows.size(); ++i)
        index[rows[i].cell].push_back(i);
    for (auto &offsets : index) {
        std::sort(offsets.begin(), offsets.end(), [&](uint32_t a, uint32_t b) {
            return std::tie(rows[a].type_id, rows[a].output_good) <
                   std::tie(rows[b].type_id, rows[b].output_good);
        });
    }
}

template<class Rows>
auto find_offer(std::vector<uint32_t> &offsets, const Rows &rows,
                int32_t type, int32_t good) {
    return std::lower_bound(offsets.begin(), offsets.end(), std::tie(type, good),
        [&](uint32_t i, const auto &key) {
            return std::tie(rows[i].type_id, rows[i].output_good) < key;
        });
}

inline int32_t share_q16(int64_t advantage, int32_t minimum,
        const std::array<int32_t, 3> &bands, const std::array<int32_t, 4> &shares) {
    if (advantage <= 0 || advantage < minimum) return 0;
    return shares[static_cast<size_t>(std::upper_bound(bands.begin(), bands.end(),
        advantage) - bands.begin())];
}

// Pending, idle and newly approved output fill the shortage first. Only its
// unconsumed balance may reduce replacement demand for this same market/good.
inline int64_t excess_reservation(int64_t capacity, int64_t shortage) {
    return std::max<int64_t>(0, capacity - shortage);
}
inline int64_t unreserved(int64_t replaceable, int64_t excess) {
    return std::max<int64_t>(0, replaceable - excess);
}

inline bool use_history(bool live_without_settlement, bool has_current,
                        int64_t age, int32_t review_days) {
    return live_without_settlement && !has_current && age >= 0 &&
        age <= std::max<int32_t>(1, review_days);
}

} // namespace pk::investment_competition
