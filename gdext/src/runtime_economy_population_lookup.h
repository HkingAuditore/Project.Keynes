#pragma once

#include "runtime_economy_population_store.h"
#include <cstring>

namespace pk {

// Parallel production counts into its task-local counter. Keep the same first
// active match and page order as for_each_in_cell without touching shared stats.
inline int32_t find_population_signature(const RuntimeEconomyPopulationStore &store,
        int32_t cell, uint32_t signature, int64_t &steps) {
    if (cell < 0 || cell >= static_cast<int32_t>(store.cell_first_page.size())) return -1;
    constexpr int32_t page_size = RuntimeEconomyPopulationStore::COHORT_PAGE_SIZE;
    constexpr int32_t block = sizeof(uint64_t);
    static_assert(page_size % block == 0);
    for (int32_t p = store.cell_first_page[cell]; p >= 0; p = store.page_next[p]) {
        const int32_t base = p * page_size;
        for (int32_t lane = 0; lane < page_size; lane += block) {
            uint64_t occupied;
            std::memcpy(&occupied, store.active.data() + base + lane, sizeof(occupied));
            if (occupied == 0) continue;
            for (int32_t i = 0; i < block; ++i) {
                const int32_t slot = base + lane + i;
                if (store.active[slot] == 0) continue;
                ++steps;
                if (store.signature_id[slot] == signature) return slot;
            }
        }
    }
    return -1;
}

} // namespace pk
