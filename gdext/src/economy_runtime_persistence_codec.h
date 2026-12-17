#pragma once

#include "economy_runtime.h"
#include "economy_runtime_binary_codec.h"

#include <algorithm>
#include <cstring>
#include <limits>
#include <vector>

namespace pk::persistence_codec {

inline constexpr int32_t PRICE_NUMERIC_GUARD_MIN = 1;
inline constexpr int32_t PRICE_NUMERIC_GUARD_MAX =
    std::numeric_limits<int32_t>::max();
inline constexpr uint32_t SAVE_MAGIC = 0x43454b50U; // "PKEC" little endian
inline constexpr uint16_t SAVE_SECTION_HEADER = 0;
inline constexpr uint16_t SAVE_SECTION_PAGES = 1;
inline constexpr uint16_t SAVE_SECTION_MARKETS = 2;
inline constexpr uint16_t SAVE_SECTION_CELLS = 3;
inline constexpr uint16_t SAVE_SECTION_COMMANDS = 4;
inline constexpr uint16_t SAVE_SECTION_BUILDINGS = 5;
inline constexpr uint16_t SAVE_SECTION_CONSTRUCTION = 6;
inline constexpr uint16_t SAVE_SECTION_AUDIT = 7;
inline constexpr uint16_t SAVE_SECTION_SIGNALS = 8;
inline constexpr uint16_t SAVE_SECTION_LABOR_SIGNALS = 9;
inline constexpr uint16_t SAVE_SECTION_TRADE_ORDERS = 10;
inline constexpr uint16_t SAVE_SECTION_TRADE_FLOWS = 11;
inline constexpr uint16_t SAVE_SECTION_MODIFIERS = 12;
inline constexpr uint16_t SAVE_SECTION_FISCAL = 13;
inline constexpr uint16_t SAVE_SECTION_SETTLEMENT_NAMES = 14;
inline constexpr uint16_t SAVE_SECTION_FAMILY_RECORDS = 15;
inline constexpr uint16_t SAVE_SECTION_FAMILY_MEMBERSHIP = 16;
inline constexpr uint16_t SAVE_SECTION_FAMILY_OWNERSHIP = 17;
inline constexpr uint16_t SAVE_SECTION_PERSON_RECORDS = 18;
inline constexpr uint16_t SAVE_SECTION_PERSON_NEEDS = 19;
inline constexpr uint16_t SAVE_SECTION_FAMILY_TRAITS = 20;
inline constexpr uint16_t SAVE_SECTION_FAMILY_INFLUENCES = 21;
inline constexpr uint16_t SAVE_SECTION_FAMILY_TRAIT_COMMANDS = 22;
inline constexpr uint16_t SAVE_SECTION_FAMILY_EXPEDITIONS = 23;
inline constexpr uint16_t SAVE_SECTION_TARIFF_HISTORY = 24;
inline constexpr uint16_t SAVE_SECTION_COUNTRY_GOOD = 25;
inline constexpr uint16_t SAVE_SECTION_COUNTRY_PARTNER = 26;
inline constexpr uint16_t SAVE_SECTION_CANAL_QUOTES = 27;
inline constexpr uint16_t SAVE_SECTION_CANAL_PROJECTS = 28;
inline constexpr uint16_t SAVE_SECTION_PRICE_CEILINGS = 29;
inline constexpr uint16_t SAVE_SECTION_FISCAL_PEER = 30;
inline constexpr uint16_t SAVE_SECTION_END = 31;
// Optional v52 extension. Older saves omit it and continue to use the
// captured map resource context; new saves preserve the mutable stock lanes
// needed for deterministic post-restore building production.
inline constexpr uint16_t SAVE_SECTION_RESOURCE_STOCK = 32;
// Optional v52 extension carrying the scheduling history that decides the
// next activity-tier workset. Older v52 streams remain readable; new streams
// preserve deterministic continuation across a committed-boundary restore.
inline constexpr uint16_t SAVE_SECTION_CADENCE_STATE = 33;
// Schema 53 optional extension: D7 journal contract fields keyed by request_id.
// Base SAVE_SECTION_FISCAL_PEER keeps the schema-52 wire shape.
inline constexpr uint16_t SAVE_SECTION_D7_PEER_EXT = 34;
// Schema 55: milestone family founding state (required).
inline constexpr uint16_t SAVE_SECTION_FAMILY_FOUNDING = 35;
// Schema 59: army personnel lanes (contract §1.5). Optional: a pre-59 stream
// has no embarked people, and an absent section simply restores zero lanes.
inline constexpr uint16_t SAVE_SECTION_ARMY_PERSONNEL = 36;
// Schema 62: sparse (cell, profession) stratum mobilization rows.
inline constexpr uint16_t SAVE_SECTION_STRATUM_MOBILIZATION = 37;
// Last committed local production and consumption, separate from market stock.
inline constexpr uint16_t SAVE_SECTION_LOCAL_FLOWS = 38;
inline constexpr uint16_t SAVE_SECTION_TRADE_PLAN = 39;
inline constexpr uint16_t SAVE_SECTION_LAST_EXTENSION = SAVE_SECTION_TRADE_PLAN;
inline constexpr uint16_t SAVE_SECTION_END_V33 = 27;
inline constexpr uint16_t SAVE_SECTION_END_V26 = 18;
inline constexpr uint16_t SAVE_SECTION_END_V24_TO_V25 = 15;
inline constexpr uint16_t SAVE_SECTION_END_V23 = 14;
inline constexpr uint16_t SAVE_SECTION_END_V20_TO_V22 = 13;
inline constexpr uint16_t SAVE_SECTION_END_V11_TO_V19 = 12;
inline constexpr uint16_t SAVE_SECTION_END_V10 = 10;

inline int64_t maintenance_from_operating_cost(int64_t operating_cost,
        int64_t input_cost, int64_t wages_due) {
    const int64_t after_inputs = std::max<int64_t>(0, operating_cost) -
        std::clamp<int64_t>(input_cost, 0, std::max<int64_t>(0, operating_cost));
    return after_inputs - std::clamp<int64_t>(wages_due, 0, after_inputs);
}

inline godot::PackedByteArray make_save_chunk(
        uint16_t section, uint32_t records,
        const std::vector<uint8_t> &payload) {
    using binary_codec::append_le;
    std::vector<uint8_t> bytes;
    bytes.reserve(16 + payload.size());
    append_le<uint32_t>(bytes, SAVE_MAGIC);
    append_le<uint16_t>(bytes,
        static_cast<uint16_t>(NativeEconomyRuntime::SCHEMA_VERSION));
    append_le<uint16_t>(bytes, section);
    append_le<uint32_t>(bytes, records);
    append_le<uint32_t>(bytes, static_cast<uint32_t>(payload.size()));
    bytes.insert(bytes.end(), payload.begin(), payload.end());
    godot::PackedByteArray out;
    out.resize(static_cast<int64_t>(bytes.size()));
    if (!bytes.empty())
        std::memcpy(out.ptrw(), bytes.data(), bytes.size());
    return out;
}

// CADENCE_STATE footer: committed generation, then optionally the Track-B
// commit-spread review cells still waiting for a later commit (u32 count +
// i32 cells, written only when the list is non-empty).
inline bool read_cadence_footer(const std::vector<uint8_t> &bytes,
        size_t &cursor, int32_t cell_count, uint64_t &generation,
        std::vector<int32_t> &pending, int64_t &derived_cache_day,
        std::vector<TrackBDerivedCellWork> &derived_cache,
        std::vector<int32_t> &ration_cells, std::vector<int32_t> &ration_q16) {
    using binary_codec::read_le;
    const uint32_t max_cells = static_cast<uint32_t>(std::max(0, cell_count));
    uint32_t count = 0;
    pending.clear();
    derived_cache.clear();
    if (!read_le(bytes, cursor, generation) || generation == 0) return false;
    if (!read_le(bytes, cursor, count) || count > max_cells) return false;
    pending.reserve(count);
    for (uint32_t i = 0; i < count; ++i) {
        int32_t cell = -1;
        if (!read_le(bytes, cursor, cell) || cell < 0 || cell >= cell_count)
            return false;
        pending.push_back(cell);
    }
    if (!read_le(bytes, cursor, derived_cache_day) ||
        !read_le(bytes, cursor, count) || count > max_cells)
        return false;
    derived_cache.resize(count);
    for (TrackBDerivedCellWork &work : derived_cache) {
        uint8_t seeded = 0;
        uint32_t goods = 0;
        if (!read_le(bytes, cursor, seeded) || seeded > 1 ||
            !read_le(bytes, cursor, work.edges) ||
            !read_le(bytes, cursor, work.startup_calls) ||
            !read_le(bytes, cursor, work.enqueued_goods) ||
            !read_le(bytes, cursor, goods) ||
            (bytes.size() - cursor) / 20 < goods)
            return false;
        work.seeded = seeded != 0;
        work.goods.resize(goods);
        work.quantities.resize(goods);
        work.anchors.resize(goods);
        for (uint32_t i = 0; i < goods; ++i) {
            if (!read_le(bytes, cursor, work.goods[i]) ||
                !read_le(bytes, cursor, work.quantities[i]) ||
                !read_le(bytes, cursor, work.anchors[i]))
                return false;
        }
    }
    // Military garrison ration satisfaction (cell, q16). Older footers end here.
    ration_cells.clear();
    ration_q16.clear();
    if (cursor == bytes.size()) return true;
    if (!read_le(bytes, cursor, count) || count > max_cells) return false;
    for (uint32_t i = 0; i < count; ++i) {
        int32_t cell = -1, q16 = 0;
        if (!read_le(bytes, cursor, cell) || cell < 0 || cell >= cell_count ||
            !read_le(bytes, cursor, q16))
            return false;
        ration_cells.push_back(cell);
        ration_q16.push_back(q16);
    }
    return cursor == bytes.size();
}

} // namespace pk::persistence_codec
