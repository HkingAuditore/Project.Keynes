#pragma once

// Military <-> Country/Economy bridge contract (v1).
//
// This header is the ONLY shared surface between the pure military core
// (military_core*.cpp, no Godot types) and the Godot-facing bridge
// (world_ext_military.cpp) that talks to NativeCountryRuntime /
// NativeEconomyRuntime. Keep it POD, integer-only and allocation-free in the
// hot path: vectors are sized once per day by the bridge and reused.
//
// Units: people are plain int64 heads; money uses MONEY_SCALE (10000);
// goods use GOODS_SCALE (1000); fractions use q16 (65536 == 1.0) unless a
// field says _bp (10000 == 100%).

#include <cstdint>
#include <vector>

namespace pk {

class MilitaryCore;
struct NarrativeCountryView;
void sample_narrative_military_country(const MilitaryCore &, NarrativeCountryView &);
void sample_narrative_diplomacy(const MilitaryCore &, NarrativeCountryView &);

constexpr int64_t MILITARY_MONEY_SCALE = 10000;
constexpr int64_t MILITARY_GOODS_SCALE = 1000;
constexpr int32_t MILITARY_Q16 = 65536;

// --- Frozen inputs (bridge -> core), captured once per military day -------

// Static/slow topology. Rebuilt only when the map changes or the season
// refreshes cover (snow/flood/glacier).
struct MilitaryTerrainInput {
    int32_t cell_count = 0;
    int32_t width = 0;            // columns, east-west wraps
    int32_t height = 0;
    std::vector<int32_t> neighbors;   // cell_count * 6, -1 = none
    std::vector<uint8_t> landform;    // LandformType.LF
    std::vector<uint8_t> vegetation;  // VegetationType.VEG
    std::vector<uint8_t> cover;       // CoverType.CV
    std::vector<uint8_t> is_water;
    std::vector<uint8_t> has_river;
    std::vector<uint8_t> settlement_tier; // 0 none,1 village,2 town,3 city,4 capital
};

// Per-day committed Country/Economy view. Dense per cell where noted;
// sparse per-country arrays are indexed by country slot.
struct MilitaryWorldDigest {
    int64_t day = -1;
    int32_t country_capacity = 0;
    std::vector<int32_t> cell_owner_slot;      // -1 neutral
    std::vector<uint64_t> country_handle;      // by slot, 0 = inactive
    std::vector<int64_t> country_cash;         // MONEY_SCALE
    std::vector<int32_t> country_era;          // era index 0..10
    std::vector<int64_t> country_tax_received; // cumulative; -1 for missing generation
    std::vector<int64_t> country_annual_revenue; // MONEY_SCALE, rolling
    std::vector<int32_t> country_capital_cell;
    // 1 when the country taxes neither imports nor exports; empty = unknown.
    std::vector<uint8_t> country_untaxed_trade;
    // Per cell (dense, cell_count). 0 when unknown.
    std::vector<int64_t> cell_population;
    std::vector<int64_t> cell_unemployed;      // levy / volunteer pool
    std::vector<int64_t> cell_soldiers;        // committed soldier cohort heads
    // Per-cell reference to the one market inventory row, -1 when no local merchant.
    std::vector<int32_t> pickup_market_anchor;
    std::vector<uint8_t> cell_has_merchant;
    // Supply market view, sparse: rows of (cell, good, sellable, price).
    // `sellable` already excludes the 12.5% merchant floor.
    std::vector<int32_t> market_cell;
    std::vector<int32_t> market_good;
    std::vector<int64_t> market_sellable;      // GOODS_SCALE
    std::vector<int64_t> market_price;         // MONEY_SCALE per 1.0 good
    // Country technology and existing stock, independent of sellable quantity.
    std::vector<uint8_t> country_equipment_available; // country_capacity * economy_good_count
    // Average non-food soldier living cost per head/day, by country slot.
    std::vector<int64_t> country_soldier_living_cost; // MONEY_SCALE
    // Technology gate: bitset rows per country over military unlock ids
    // compiled in MilitaryCatalog (unit + state building unlocks).
    int32_t unlock_words = 0;
    std::vector<uint64_t> country_unlock_bits; // country_capacity * unlock_words
    // Military Modifier stats, by country slot, q16 (see MilitaryStatId).
    int32_t stat_count = 0;
    std::vector<int32_t> country_stat_q16;     // country_capacity * stat_count
    // State (kind 3) building groups, sparse, sorted by (cell, type). This is a
    // read of the economy ledger, not a second tally: the core rebuilds
    // `MilitaryCellState::barracks_count` / `fort_tier` / `college_tier` from
    // these rows every day and never increments them locally (requirement
    // 6.1-6.3). `units` counts building instances, the same unit the demolish
    // lane decrements; a row whose count already reached zero is dropped by the
    // producer so a demolished-but-unpruned group never reads as standing.
    //
    // `state_lanes_present` separates "the ledger answered and it is empty"
    // from "the producer has no such lane" (a bridge compiled before this
    // contract). Only the former may zero the military cache; the latter must
    // leave the restored cache alone.
    int32_t state_lane_rows = 0;
    bool state_lanes_present = false;
    std::vector<int32_t> state_cell;
    std::vector<int32_t> state_type_id;
    std::vector<int32_t> state_state_role;   // economy STATE_ROLE_* (1..6)
    std::vector<int64_t> state_units;
};

// --- Outputs (core -> bridge), emitted for effective day D+1 --------------

// Garrison exits pack their requested heads into 16 bits of source_id, so one
// row never carries more. Larger moves are split across rows.
constexpr int64_t MILITARY_DISCHARGE_CHUNK = 0xFFFF;

enum MilitaryIntentKind : uint16_t {
    MILITARY_INTENT_NONE = 0,
    // Economy
    MILITARY_INTENT_ENLIST = 1,          // cell, count: unemployed -> soldier
    MILITARY_INTENT_LEVY = 2,            // cell, count: forced (any worker)
    MILITARY_INTENT_DISCHARGE = 3,       // cell, count: soldier -> unemployed
    MILITARY_INTENT_CASUALTY = 4,        // source_id, count: deaths in formation lane
    MILITARY_INTENT_PAY_WAGES = 5,       // country, cell, amount: treasury -> soldier cohort cash
    MILITARY_INTENT_PROCURE_GOOD = 6,    // country, cell(market), good, qty: market -> military custody (paid)
    MILITARY_INTENT_STOCK_CONSUMED = 7, // ration observation only; no Country debit
    MILITARY_INTENT_REQUISITION = 8,     // cell, good, qty: market stock seized (no pay)
    MILITARY_INTENT_SPEND_CASH = 9,      // country, amount: upkeep/build cash spend
    // Army personnel lane (army-personnel contract §2.1; Economy opcodes
    // 30/31/32/33 in the same POD lane as 24). The army handle rides in
    // `source_id` so the receipt can name the formation, and it is the lane key
    // on the Economy side (contract §1.2: target_cohort = army handle). The
    // soldier signature is resolved by the ECONOMY runtime for the named cell;
    // Military never passes a cohort slot id.
    MILITARY_INTENT_ARMY_EMBARK = 10,      // army, cell, count: cell soldier cohort -> lane
    MILITARY_INTENT_ARMY_DISEMBARK = 11,   // army, cell, count: lane -> cell soldier cohort
    MILITARY_INTENT_ARMY_MERGE_LANES = 12, // country_a = src army, country_b = dst army
    // Split / partial transfer (contract §1.2, Economy opcode 33): `count` heads
    // leave the source formation's lane and join the destination formation's
    // lane. `count` is the head count of the lots that actually moved (never the
    // template), so the two lanes keep summing to the formations' lots.
    // country_a = src army handle (target_cohort), country_b = dst army handle.
    MILITARY_INTENT_ARMY_SPLIT_LANES = 13,
    // Army pay (army-pay contract §2.1, Economy opcode 34): the wages of the
    // people who actually march with the formation are paid into its lane
    // instead of the garrison cell they left behind. `source_id` = army handle
    // (the lane key on the Economy side), `count` = heads on the formation's
    // lots, `amount` = heads x the daily per-head wage (the SAME value the
    // garrison path uses), `country_a` = the paying country. Appended after 13
    // so no existing kind is renumbered.
    MILITARY_INTENT_ARMY_PAY = 14,
    // One D+1 military construction or removal through Economy. count is
    // the zero-based catalog index, country_a the owner. Only settlement
    // can update the military schedule; admission is not a paid order.
    MILITARY_INTENT_STATE_BUILD = 15,
    MILITARY_INTENT_STATE_DEMOLISH = 16,
    // Replacement snapshot of funded, unfilled procurement. cell=-1 clears
    // the previous snapshot; other rows name a real good (never a category).
    // count=goods, amount=normalization days. No custody or cash movement.
    MILITARY_INTENT_PROCUREMENT_DEMAND = 17,
    MILITARY_INTENT_CONTROL_OBSERVED = 18, // Military journal only; never a Country transfer
    // Deaths among soldiers still quartered in `cell`: soldier cohort -> dead.
    // CASUALTY (4) debits a formation lane instead. source_id packs the request.
    MILITARY_INTENT_GARRISON_CASUALTY = 19,
    // Country
    MILITARY_INTENT_TRANSFER_TERRITORY = 20, // cell, to_country (treaty cession)
    MILITARY_INTENT_TRANSFER_CASH = 21,      // from, to, amount (reparations)
    MILITARY_INTENT_TRANSFER_GOODS = 22,     // from, to, good, qty
    MILITARY_INTENT_ANNEX_COUNTRY = 23,      // victim, annexer
    // War destruction, civilian deaths & loot (target cell, defender territory).
    // country_a = attacker handle (loot receiver, 0 = none), country_b = defender handle.
    // reserved = tier (1=skirmish, 2=battle, 3=capture), source_id = war_id.
    // count = packed (civil_bp | state_bp<<16 | pop_bp<<32), amount = deterministic seed.
    MILITARY_INTENT_WAR_DEVASTATION = 24,
};

constexpr int64_t pack_war_devastation_bp(int32_t civil_bp, int32_t state_bp, int32_t pop_bp) {
    return (int64_t(civil_bp & 0xFFFF)) |
           (int64_t(state_bp & 0xFFFF) << 16) |
           (int64_t(pop_bp & 0xFFFF) << 32);
}

constexpr bool unpack_war_devastation_bp(int64_t packed, int32_t &civil_bp, int32_t &state_bp, int32_t &pop_bp) {
    if (packed < 0 || (packed >> 48) != 0) return false;
    civil_bp = int32_t(packed & 0xFFFF);
    state_bp = int32_t((packed >> 16) & 0xFFFF);
    pop_bp = int32_t((packed >> 32) & 0xFFFF);
    return civil_bp <= 10000 && state_bp <= 10000 && pop_bp <= 10000;
}

struct MilitaryIntent {
    uint16_t kind = MILITARY_INTENT_NONE;
    uint16_t reserved = 0;
    int32_t cell = -1;
    int32_t good = -1;
    int32_t pad = 0;
    uint64_t country_a = 0;   // payer / owner / victim / from
    uint64_t country_b = 0;   // receiver / annexer / to
    int64_t count = 0;        // heads or GOODS_SCALE quantity
    int64_t amount = 0;       // MONEY_SCALE
    uint64_t source_id = 0;   // army/war/shipment id for receipts
};

// Gameplay facts published to GameplayEventBus (types 40..47).
enum MilitaryEventType : uint16_t {
    MILITARY_EVENT_WAR_DECLARED = 40,
    MILITARY_EVENT_WAR_ENDED = 41,
    MILITARY_EVENT_BATTLE_RESOLVED = 42,
    MILITARY_EVENT_CELL_CONTROL_CHANGED = 43,
    MILITARY_EVENT_ARMY_DESTROYED = 44,
    MILITARY_EVENT_COUNTRY_ANNEXED = 45,
    MILITARY_EVENT_CONVOY_INTERCEPTED = 46,
    MILITARY_EVENT_LEVY_APPLIED = 47,
    MILITARY_EVENT_WAR_DEVASTATION = 48,
};

struct MilitaryEvent {
    int32_t war_id = -1; // identity at emission, never reconstructed from current diplomacy
    uint64_t id = 0;
    int64_t day = 0;
    uint16_t type = 0;
    uint16_t payload_schema = 0;  // 20..25
    int32_t cell = -1;
    uint64_t i0 = 0, i1 = 0, i2 = 0, i3 = 0;
    int64_t value = 0;
};

// Receipt for an intent after the bridge applied it (fed back next day so
// the core can reconcile lots against committed cohorts).
struct MilitaryIntentReceipt {
    uint16_t kind = 0;
    uint8_t ok = 0;
    uint8_t pad = 0;
    int32_t cell = -1;
    uint64_t source_id = 0;
    int64_t committed_count = 0;
    int64_t committed_amount = 0;
    int64_t request_sequence = 0;
    uint64_t country_handle = 0;
    int64_t buildings_destroyed = 0;
    int64_t civilians_killed = 0;
    int64_t loot_cash = 0;
    int64_t loot_goods = 0;
};

struct MilitaryPlayerCommandRejection {
    const char *command;
    int64_t caller_sequence;
    const char *reason;
    bool ok = false; // diplomacy also answers orders that took effect
};

// Dated order admitted through the host and applied by the military owner.
struct MilitaryCommand {
    uint16_t op = 0;          // MilitaryCommandOp
    int64_t effective_day = 0;
    uint64_t sequence = 0;
    uint64_t country = 0;     // issuing country handle
    uint64_t army = 0;
    uint64_t other = 0;       // second army / target country / war id
    int32_t cell = -1;
    int32_t radius = 0;
    int32_t unit_from = -1;
    int32_t unit_to = -1;
    // For budget edits, this unused argument carries the player's receipt ID.
    int64_t count = 0;
    // Training, formation and map orders carry the player's receipt sequence
    // here. Zero identifies an internal or standalone order for those opcodes.
    int64_t value = 0;
    std::vector<int32_t> cells;     // area cells / ceded cells
    std::vector<int32_t> ints;      // config shares (unit, bp pairs), template rows, treaty terms
    std::vector<int64_t> longs;
};

} // namespace pk
