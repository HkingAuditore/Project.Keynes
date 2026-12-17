#pragma once

// Private helpers shared by the military_core*.cpp translation units.
// Not part of the frozen contract (military_core.h / military_bridge.h).
// owner: A1 (military_core*.cpp, military_core_path.cpp, military_core_save.cpp)

#include <algorithm>

#include "military_core.h"

#include <cstdint>

namespace pk {
namespace mil {

// ------------------------------------------------------------ integers

inline int32_t clamp32(int32_t v, int32_t lo, int32_t hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

inline int64_t clamp64(int64_t v, int64_t lo, int64_t hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

// Truncating integer division of a * b / c with an exact 128-bit intermediate;
// all callers pass c > 0.
inline int64_t mul_div(int64_t a, int64_t b, int64_t c) {
    if (c == 0) return 0;
#if defined(_MSC_VER) && !defined(__clang__)
    // Exact signed 128-bit product, truncating division, saturating when the
    // quotient does not fit in int64 (_udiv128 would fault).
    __int64 hi = 0;
    const __int64 lo = _mul128(a, b, &hi);
    const bool neg = (hi < 0) != (c < 0);
    unsigned __int64 mhi = (unsigned __int64)hi, mlo = (unsigned __int64)lo;
    if (hi < 0) { mlo = ~mlo + 1; mhi = ~mhi + (mlo == 0 ? 1 : 0); }
    const unsigned __int64 uc = c < 0 ? (unsigned __int64)(-(c + 1)) + 1 : (unsigned __int64)c;
    if (mhi >= uc) return neg ? INT64_MIN : INT64_MAX;
    unsigned __int64 rem = 0;
    const unsigned __int64 q = _udiv128(mhi, mlo, uc, &rem);
    if (q > (unsigned __int64)INT64_MAX) return neg ? INT64_MIN : INT64_MAX;
    return neg ? -(int64_t)q : (int64_t)q;
#else
    return (int64_t)(((__int128)a * (__int128)b) / (__int128)c);
#endif
}

inline int64_t ceil_div_pos(int64_t a, int64_t b) {
    if (b <= 0) return 0;
    return a <= 0 ? 0 : (a + b - 1) / b;
}

// ------------------------------------------------------------ RNG

inline uint64_t splitmix_final(uint64_t z) {
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ull;
    z = (z ^ (z >> 27)) * 0x94d049bb133111ebull;
    return z ^ (z >> 31);
}

// Deterministic SplitMix64 hash keyed by (seed, key, day). Independent of the
// thread or iteration order, which the design requires for battle parallel
// replay parity.
inline uint64_t rng(uint64_t seed, uint64_t key, int64_t day) {
    uint64_t z = seed + 0x9e3779b97f4a7c15ull;
    z ^= key + 0xbf58476d1ce4e5b9ull;
    z ^= (uint64_t)day + 0x94d049bb133111ebull;
    return splitmix_final(z);
}

// Uniform value in [0, 1) as q16.
inline int32_t rng_q16(uint64_t seed, uint64_t key, int64_t day) {
    return (int32_t)((rng(seed, key, day) >> 48) & 0xFFFF);
}

inline uint64_t mix_key(uint64_t a, uint64_t b) {
    return splitmix_final(a ^ (b + 0x9e3779b97f4a7c15ull + (a << 6) + (a >> 2)));
}

// ------------------------------------------------------------ stats

inline bool has_stat(const MilitaryWorldDigest &d, int32_t slot, MilitaryStatId id) {
    return slot >= 0 && slot < d.country_capacity && d.stat_count > (int32_t)id;
}

inline int32_t stat_q16(const MilitaryWorldDigest &d, int32_t slot, MilitaryStatId id) {
    if (!has_stat(d, slot, id)) return MILITARY_Q16;
    const size_t idx = (size_t)slot * (size_t)d.stat_count + (size_t)id;
    if (idx >= d.country_stat_q16.size()) return MILITARY_Q16;
    const int32_t v = d.country_stat_q16[idx];
    return v > 0 ? v : MILITARY_Q16;
}

inline int32_t stat_bp(const MilitaryWorldDigest &d, int32_t slot, MilitaryStatId id) {
    return (int32_t)(((int64_t)stat_q16(d, slot, id) * 10000) / MILITARY_Q16);
}

inline int32_t stat_add(const MilitaryWorldDigest &d, int32_t slot, MilitaryStatId id) {
    if (!has_stat(d, slot, id)) return 0;
    const size_t idx = (size_t)slot * (size_t)d.stat_count + (size_t)id;
    if (idx >= d.country_stat_q16.size()) return 0;
    return d.country_stat_q16[idx];
}

inline int32_t unlock_bit_count(const MilitaryWorldDigest &d) {
    return d.unlock_words > 0 ? d.unlock_words * 64 : 0;
}

inline bool unlocked(const MilitaryWorldDigest &d, int32_t slot, int32_t bit) {
    if (bit < 0) return true;
    if (slot < 0 || slot >= d.country_capacity) return false;
    const int32_t words = unlock_bit_count(d);
    if (bit >= words) return false;
    const size_t idx = (size_t)slot * (size_t)d.unlock_words + (size_t)(bit >> 6);
    if (idx >= d.country_unlock_bits.size()) return false;
    return ((d.country_unlock_bits[idx] >> (uint32_t)(bit & 63)) & 1ull) != 0;
}

// design 4.3: militia attack/defense scale with 1.35^era_index (eras 0..10).
inline int64_t era_factor_militia_q16(int32_t era) {
    static const int64_t kTable[11] = {
        65536, 88474, 119439, 161243, 217678, 293865, 396718, 535569, 723018, 976074, 1317700};
    if (era < 0) era = 0;
    if (era > 10) era = 10;
    return kTable[era];
}

inline int64_t quality_mult_q16(int32_t quality_1_5) {
    const int32_t q = clamp32(quality_1_5, 1, 5);
    return MILITARY_QUALITY_MULT_Q16[(size_t)(q - 1)];
}

// The quality tier (1..5) of a concrete economy good inside the equipment
// catalog. 0 means the good is not an equipment good.
inline int32_t equip_good_quality(const MilitaryCatalog &catalog, int32_t good) {
    for (size_t c = 0; c < catalog.categories.size(); ++c) {
        const MilitaryEquipCategory &cat = catalog.categories[c];
        for (size_t g = 0; g < cat.good_ids.size(); ++g) {
            if (cat.good_ids[g] != good) continue;
            if (g >= cat.good_quality.size()) return 1;
            return clamp32(cat.good_quality[g], 1, 5);
        }
    }
    return 0;
}

// One bit per equipment category a unit needs. A training order is ready only
// when every one of these bits has been delivered.
// Both catalog and economy already use milli-goods. Round a fractional
// milli-good up once, never divide the authored requirement by GOODS_SCALE again.
inline int64_t training_requirement(int64_t heads, int64_t per_100) {
    if (heads <= 0 || per_100 <= 0) return 0;
    const int64_t whole = mul_div(heads, per_100, 100);
    return whole + (whole < INT64_MAX && (heads % 100) * (per_100 % 100) % 100 != 0);
}

inline uint64_t equipment_slot_mask(const MilitaryUnitType &u) {
    uint64_t mask = 0;
    for (int32_t s = 0; s < u.slot_count && s < MILITARY_MAX_EQUIP_SLOTS; ++s) {
        const int32_t cat = u.slot_category[(size_t)s];
        if (cat >= 0 && cat < 64) mask |= (uint64_t{1} << cat);
    }
    return mask;
}

inline bool equipment_quality_allowed(bool core, int32_t minimum, int32_t quality) {
    return quality > 0 && (!core || quality >= minimum);
}

inline bool equipment_slot_available(const MilitaryCatalog &catalog, const MilitaryWorldDigest &digest,
                                     int32_t country, const MilitaryUnitType &unit, int32_t slot) {
    // Digests without capability rows cannot distinguish scarcity from a technology lock.
    if (digest.country_equipment_available.empty() || country < 0) return true;
    const MilitaryEquipCategory &category = catalog.categories[unit.slot_category[slot]];
    const size_t offset = static_cast<size_t>(country) * catalog.economy_good_count;
    for (size_t i = 0; i < category.good_ids.size(); ++i) {
        const size_t index = offset + category.good_ids[i];
        if (index < digest.country_equipment_available.size() &&
            digest.country_equipment_available[index] &&
            equipment_quality_allowed(unit.slot_core[slot], unit.slot_min_quality[slot],
                                      category.good_quality[i])) return true;
    }
    return false;
}

// Each grade is 0..5, with 0 meaning empty. The tag distinguishes an all-empty
// kit from the zero sentinel used by lots already carrying a complete kit.
constexpr uint16_t MILITARY_PARTIAL_KIT_TAG = 0x8000;

inline int32_t partial_equipment_grade(uint16_t kit, int32_t slot) {
    return (kit >> (3 * slot)) & 7;
}

inline uint16_t training_partial_equipment(const MilitaryUnitType &unit,
                                            const MilitaryTrainingOrder &order) {
    uint16_t kit = MILITARY_PARTIAL_KIT_TAG;
    bool missing = false;
    for (int32_t slot = 0; slot < unit.slot_count; ++slot) {
        const int32_t quality = order.slot_delivered_quality[slot];
        missing |= quality == 0;
        kit |= static_cast<uint16_t>(quality << (3 * slot));
    }
    return missing ? kit : 0;
}

// Weighted multiplier from the lot's *actually delivered* quality (q8).
// Shared by the army cache (UI / AI / threat) and the live engagement formula
// so the number a player sees is the number that fights.
inline int64_t equip_factor_q16(const MilitaryUnitType &u, int32_t quality_q8) {
    const int32_t q = clamp32((quality_q8 + 128) / 256, 1, 5);
    int64_t wsum = 0, acc = 0;
    for (int32_t s = 0; s < u.slot_count && s < MILITARY_MAX_EQUIP_SLOTS; ++s) {
        const int64_t w = u.slot_power_weight_q16[(size_t)s];
        if (w <= 0) continue;
        const int32_t minq = clamp32((int32_t)u.slot_min_quality[(size_t)s], 1, 5);
        const int32_t actual = std::max(minq, q);
        wsum += w;
        acc += (w * quality_mult_q16(actual)) / quality_mult_q16(minq);
    }
    if (wsum <= 0) return MILITARY_Q16;  // units without equipment slots: 1.0
    return acc / wsum;
}

// The lot's delivered kit is separate from its weakest quality because a
// secondary slot may have been filled with a lower-quality substitute. Keep
// the nominal quality factor for the visible tier, then apply the weighted
// per-slot delivery factor to the same number used by combat and the cache.
inline int64_t lot_equip_factor_q16(const MilitaryUnitType &u, int32_t quality_q8,
                                    int32_t kit_q16, uint16_t partial_equipment) {
    if (partial_equipment != 0) {
        int64_t weighted = 0;
        int64_t weights = 0;
        for (int32_t slot = 0; slot < u.slot_count; ++slot) {
            const int64_t weight = u.slot_power_weight_q16[slot];
            const int32_t grade = partial_equipment_grade(partial_equipment, slot);
            weights += weight;
            if (grade == 0) continue;
            const int64_t normal = quality_mult_q16(u.slot_min_quality[slot]);
            weighted += weight * (quality_mult_q16(grade) * MILITARY_Q16 / normal);
        }
        return weights > 0 ? weighted / weights : MILITARY_Q16;
    }
    const int64_t kit = clamp64(kit_q16, 0, MILITARY_Q16);
    return mul_div(equip_factor_q16(u, quality_q8), kit, MILITARY_Q16);
}

// Computes the legacy training factor for a complete kit.
inline int32_t training_kit_factor_q16(const MilitaryUnitType &u,
                                       const MilitaryTrainingOrder &order) {
    if (u.slot_count <= 0) return MILITARY_Q16;
    int64_t weighted = 0;
    int64_t weight_sum = 0;
    for (int32_t s = 0; s < u.slot_count && s < MILITARY_MAX_EQUIP_SLOTS; ++s) {
        const int64_t weight = u.slot_power_weight_q16[(size_t)s];
        if (weight <= 0) continue;
        const int32_t minq = clamp32((int32_t)u.slot_min_quality[(size_t)s], 1, 5);
        const int32_t delivered = clamp32((int32_t)order.slot_delivered_quality[(size_t)s], 1, 5);
        const int64_t contribution = std::min<int64_t>(MILITARY_Q16,
            mul_div(quality_mult_q16(delivered), MILITARY_Q16,
                    quality_mult_q16(minq)));
        weighted += weight * contribution;
        weight_sum += weight;
    }
    if (weight_sum <= 0) return MILITARY_Q16;
    return (int32_t)std::max<int64_t>(0, std::min<int64_t>(MILITARY_Q16,
        weighted / weight_sum));
}

// ------------------------------------------------------------ armies / lots

inline bool army_alive(const MilitaryArmyStore &s, int32_t slot) {
    return slot >= 0 && (size_t)slot < s.active.size() && s.active[(size_t)slot] != 0;
}

// Packs/unpacks the low 32 bits of a handle. Telemetry only.
inline uint32_t handle_slot_bits(uint64_t handle) {
    return (uint32_t)(handle & 0xFFFFFFFFull);
}

} // namespace mil

// -------------------------------------------------------------- cross-TU

// Owner slot a garrison cell's lots belong to (-1 when the cell has no lots).
// Every time a garrison lot is created its owner is the only owner in that
// cell, so the lowest owner slot is the roster owner.
int32_t military_cell_garrison_slot(const MilitaryCore &core, int32_t cell);

// ------------------------------------------------------------ lot index
// Derived per-location lot lists (O(1) link/unlink). Inactive lots may stay
// linked until their slot is reused, so every reader filters on
// active/location_kind/location. `military_for_each_lot` yields every row of the
// (kind, location) list in the given direction; {ASCENDING} keeps the
// pre-index full-table order, so callers that mutate the lot (lot_find_or_create,
// removal) see exactly the rows the former scan saw.
enum MilitaryLotOrder : uint8_t { MILITARY_LOT_ASC = 0, MILITARY_LOT_DESC = 1 };
bool military_valid_index_continuation(MilitaryCore &core);
bool military_validate_restored_exploration_paths(MilitaryCore &core, std::string &error);
void military_lot_index_rebuild(const MilitaryCore &core);
void military_lot_index_link(MilitaryCore &core, int32_t lot);
void military_lot_index_unlink(MilitaryCore &core, int32_t lot);
// Collect linked cell heads, including inactive/misplaced continuation rows.
// False requests the original dense pass (in particular, before lazy rebuild).
bool military_garrison_candidate_cells(MilitaryCore &core, std::vector<int32_t> &cells);

inline int32_t military_lot_head(const MilitaryCore &core, uint8_t kind, int32_t loc) {
    if (!core._lot_index_ok || core._lot_next.size() != core._lots.active.size()) military_lot_index_rebuild(core);
    if (loc < 0) return -1;
    if (kind == (uint8_t)MILITARY_LOT_ARMY) {
        return (size_t)loc < core._lot_army_head.size() ? core._lot_army_head[(size_t)loc] : -1;
    }
    return (size_t)loc < core._lot_cell_head.size() ? core._lot_cell_head[(size_t)loc] : -1;
}

inline bool military_lot_matches(const MilitaryCore &core, int32_t lot, uint8_t kind, int32_t loc) {
    const size_t s = (size_t)lot;
    return core._lots.active[s] && core._lots.location_kind[s] == kind && core._lots.location[s] == loc;
}

template <MilitaryLotOrder O, typename F>
inline void military_for_each_lot_ordered(const MilitaryCore &core, uint8_t kind, int32_t loc, F &&fn) {
    static thread_local std::vector<int32_t> chain;
    chain.clear();
    for (int32_t i = military_lot_head(core, kind, loc); i >= 0;
         i = (size_t)i < core._lot_next.size() ? core._lot_next[(size_t)i] : -1) {
        // Freed rows can still be linked until reuse. Visiting them books
        // personnel into an inactive lot when a formation slot is recycled.
        if (military_lot_matches(core, i, kind, loc)) chain.push_back(i);
    }
    if (O == MILITARY_LOT_ASC) {
        for (size_t k = chain.size(); k-- > 0;) fn(chain[k]);
    } else {
        for (size_t k = 0; k < chain.size(); ++k) fn(chain[k]);
    }
}

template <typename F>
inline void military_for_each_lot(const MilitaryCore &core, uint8_t kind, int32_t loc, F &&fn) {
    military_for_each_lot_ordered<MILITARY_LOT_ASC>(core, kind, loc, std::forward<F>(fn));
}

// Unambiguous names for the market demand kinds (the m_intent constants are
// capture-only in the bridge header).
constexpr int32_t MIL_KIND_GOOD = 0;
constexpr int32_t MIL_KIND_EQUIP_CATEGORY = 1;
// MILITARY_LOT_TRAINING (2), MILITARY_LOT_MAINTENANCE (3), and
// MILITARY_SUPPLY_RADIUS (3) live in military_core_catalog.h so the bridge
// and core share the same constants.
constexpr int32_t MILITARY_SUPPLY_RING_CELLS = 19;    // general procurement's existing row limit
// Stack lifetime is one step_day over its private, immutable normalized view.
// Only structural market columns are reused. Between passes the public scratch
// is still empty, and every pass receives the original independent sale quota.
struct MilitaryMarketDayReuse {
    MilitaryCore &core;
    const MilitaryWorldDigest &digest;
    const int32_t cells;
    bool parked = false;
    bool active_rows = false;
    bool allowed = true;
    std::vector<int32_t> cell_off, cell_rows, row_cell, row_good;
    std::vector<size_t> row_source;
    std::vector<int64_t> row_sellable, row_price, initial_sellable;
    std::vector<uint8_t> cell_has_merchant;
    MilitaryMarketDayReuse(MilitaryCore &core, const MilitaryWorldDigest &digest);
    ~MilitaryMarketDayReuse();
    MilitaryMarketDayReuse(const MilitaryMarketDayReuse &) = delete;
    MilitaryMarketDayReuse &operator=(const MilitaryMarketDayReuse &) = delete;
    void exchange_columns();
    void invalidate();
};
void military_market_reuse_cancel(MilitaryCore &core);
bool military_supply_rings_ready(const MilitaryCore &core);
void military_prepare_supply_rings(MilitaryCore &core);
void military_clear_supply_rings(MilitaryCore &core);
// Does not prepare a cold index: a cold supply probe retains its old result.
bool military_supply_ring(MilitaryCore &core, int32_t cell, int32_t &begin, int32_t &end);
// True when a stocked ration market of `slot` lies within the supply radius of
// `cell` (design 9.3 connectivity; no global field, O(19 x rows in ring)).
bool military_supply_connected(const MilitaryCore &core, const MilitaryWorldDigest &digest, int32_t slot,
                               int32_t cell);
// True when `slot` owns and still controls `cell`.
bool military_owns_cell(const MilitaryCore &core, const MilitaryWorldDigest &digest, int32_t cell,
                        int32_t slot);
// Drops the per-day market state (indexes, connectivity, replay rows).
void military_market_reset(MilitaryCore &core);
// ------------------------------------------------------------ helpers
inline uint64_t military_edge_key(int32_t a, int32_t b) {
    const int64_t lo = a < b ? a : b;
    const int64_t hi = a < b ? b : a;
    return (uint64_t)lo * 2147483647ll + hi;
}

// ------------------------------------------------------------ stock rows
// _stocks is an unordered sparse row table (stock_add removes a row by swapping
// the last row into its place), so the open-addressing index is rebuilt on any
// structural change and is only a lookup accelerator.
void military_stock_index_rebuild(const MilitaryCore &core);
// Row index of (holder_kind, holder, country_slot, good), or -1.
int32_t military_stock_row(const MilitaryCore &core, uint8_t holder_kind, int32_t holder,
                           int32_t country_slot, int32_t good);

// ------------------------------------------------------------ connectivity
// Connectivity labels: one BFS per country over the cells it owns AND
// controls, built lazily on the first disconnection probe of a day (or after
// control moved). A cell is connected when its group holds at least one cell
// with a stocked market row (sellable or already sold out today).
bool military_connectivity_connected(const MilitaryCore &core, const MilitaryWorldDigest &digest,
                                     int32_t slot, int32_t cell);

// ------------------------------------------------------------ events
// Design 19.1 payload schema (20..25) of a Military gameplay event type.
uint16_t military_event_payload_schema(uint16_t type);

// ------------------------------------------------------------ receipts
// DISCHARGE intents pre-apply to Military lots; the receipt reconciles a
// shortfall. source_id = cell | (slot+1) << 32 | requested << 48.
constexpr int64_t MILITARY_DISCHARGE_CHUNK = 0xFFFF;
inline uint64_t military_discharge_source(int32_t cell, int32_t slot, int64_t requested) {
    return (uint64_t)(uint32_t)cell | ((uint64_t)(uint16_t)(slot + 1) << 32) |
           ((uint64_t)(requested & 0xFFFF) << 48);
}

// Per-stage wall time of the last step_day (diagnostics only; not state).
constexpr int32_t MILITARY_STAGE_COUNT = 20;
const double *military_stage_ms();
const char *military_stage_name(int32_t stage);

} // namespace pk
