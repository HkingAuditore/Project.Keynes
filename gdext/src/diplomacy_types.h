#pragma once

// Bilateral Diplomacy & Opinion data contracts (pure C++, integer/deterministic).
//
// Ownership: currently hosted inside pk::MilitaryCore so war/truce/pathing and
// PKMI save/restore remain atomic and single-authority, while keeping all types
// self-contained so a future DiplomacyCore extraction or Route-B coalition war
// upgrade only touches the facade boundary.

#include <cstdint>
#include <vector>

namespace pk {

// ---------------------------------------------------------------- constants

constexpr int32_t DIPLOMACY_TARIFF_SCALE = 10000;      // 10000 == 1.00x
constexpr int32_t DIPLOMACY_TARIFF_MIN_BP = 0;         // 0.00x (duty-free)
constexpr int32_t DIPLOMACY_TARIFF_MAX_BP = 50000;     // 5.00x (punitive)
constexpr int32_t DIPLOMACY_OPINION_MIN = -100;
constexpr int32_t DIPLOMACY_OPINION_MAX = 100;
constexpr int32_t DIPLOMACY_DYNAMIC_SCALE = 100;       // 100 == 1 opinion point
constexpr int64_t DIPLOMACY_NON_AGGRESSION_DAYS = 3650; // 10 years
constexpr int64_t DIPLOMACY_BREACH_COOLDOWN_DAYS = 365; // 1 year after breaking NAP

// Treaty kinds for acceptance evaluation and diplomacy commands.
enum DiplomacyTreatyKind : uint8_t {
    DIPLO_TREATY_OPEN_BORDERS = 1,
    DIPLO_TREATY_NON_AGGRESSION = 2,
    DIPLO_TREATY_ALLIANCE = 3,
};

// Route-B forward-compatible war join reasons.
// Route A creates independent 1v1 MilitaryWar rows sharing `coalition_id` and
// `lead_war_id`; Route B will aggregate rows by `coalition_id` into multi-party
// coalition wars without changing diplomacy commands or treaty semantics.
enum WarJoinReason : uint8_t {
    WAR_JOIN_DIRECT = 0,
    WAR_JOIN_ALLY_OFFENSIVE = 1,
    WAR_JOIN_ALLY_DEFENSIVE = 2,
    WAR_JOIN_FORCED_REBELLION = 3,
};

// ---------------------------------------------------------------- storage

struct DiplomacyGoodTariff {
    int32_t good_id = -1;
    int32_t mult_bp = DIPLOMACY_TARIFF_SCALE; // 0..50000
};

// Directed state: country `from_handle` -> `to_handle`.
struct DiplomacyDirectedRow {
    uint64_t from_handle = 0;
    uint64_t to_handle = 0;
    uint8_t embargo = 0;                                   // 1 = from embargoes to
    int32_t tariff_default_bp = DIPLOMACY_TARIFF_SCALE;    // default bilateral tariff multiplier
    std::vector<DiplomacyGoodTariff> good_tariffs;         // sorted by good_id ascending
    int32_t opinion_dynamic_x100 = 0;                      // decays toward 0 daily
};

// Symmetric bilateral treaty state: `handle_a < handle_b`.
struct DiplomacyTreatyRow {
    uint64_t handle_a = 0;
    uint64_t handle_b = 0;
    uint8_t open_borders = 0;
    int64_t open_borders_since = -1;
    int64_t open_borders_withdrawal_until = -1; // 90-day grace withdrawal window after revocation
    uint8_t non_aggression = 0;
    int64_t non_aggression_until = -1;
    int64_t nap_cooldown_until = -1; // cannot declare war during cooldown after breaking NAP
    uint8_t alliance = 0;
    int64_t alliance_since = -1;
};

// ---------------------------------------------------------------- opinion & AI

struct DiplomacyFactor {
    const char *code = "";
    int32_t delta = 0;
};

struct DiplomacyOpinionBreakdown {
    int32_t total = 0;               // clamped to [-100, +100]
    int32_t base_affinity = 0;       // deterministic per-pair personality affinity
    int32_t border_friction = 0;     // adjacent countries
    int32_t power_balance = 0;       // relative territory/military strength
    int32_t common_enemies = 0;      // shared active war opponents
    int32_t common_allies = 0;       // shared allies
    int32_t treaty_bonus = 0;        // open borders / NAP / alliance
    int32_t trade_and_tariff = 0;    // embargo / tariff stance
    int32_t war_and_truce = 0;       // active war / recent truce
    int32_t dynamic_events = 0;      // opinion_dynamic_x100 / 100
};

struct DiplomacyAcceptanceResult {
    bool accepted = false;
    int32_t score = 0;
    int32_t threshold = 0;
    const char *primary_reason = "";
    std::vector<DiplomacyFactor> factors;
};

// ---------------------------------------------------------------- economy bridge

// Frozen bilateral trade policy snapshot pushed from MilitaryCore -> NativeEconomyRuntime.
// Indexed by dense country_slot [0..country_count).
struct DiplomacyTradePolicySnapshot {
    uint64_t revision = 0;
    int32_t country_count = 0;
    // country_count * country_count: 1 if either side embargoes the other.
    std::vector<uint8_t> embargo_matrix;
    // country_count * country_count: tariff multiplier (bp, 10000 = 1.0x)
    // applied by row country `c` on trade with column partner `p`.
    std::vector<int32_t> tariff_default_bp;
    // Flat sparse list sorted by key = ((uint64_t)country << 32) | ((uint64_t)partner << 16) | (uint32_t)good.
    // Empty in the common case so trade pricing incurs zero lookup cost.
    struct GoodOverride {
        uint64_t key = 0;
        int32_t mult_bp = DIPLOMACY_TARIFF_SCALE;
    };
    std::vector<GoodOverride> good_overrides;

    static inline uint64_t make_good_key(int32_t country, int32_t partner, int32_t good) {
        return (static_cast<uint64_t>(static_cast<uint32_t>(country)) << 32) |
               (static_cast<uint64_t>(static_cast<uint16_t>(partner)) << 16) |
               static_cast<uint64_t>(static_cast<uint16_t>(good));
    }

    bool is_embargoed(int32_t a, int32_t b) const {
        if (country_count <= 0 || a < 0 || b < 0 || a >= country_count || b >= country_count || a == b)
            return false;
        const size_t idx = static_cast<size_t>(a) * static_cast<size_t>(country_count) + static_cast<size_t>(b);
        return idx < embargo_matrix.size() && embargo_matrix[idx] != 0;
    }

    int32_t tariff_mult_bp(int32_t country, int32_t partner, int32_t good) const {
        if (country_count <= 0 || country < 0 || partner < 0 ||
            country >= country_count || partner >= country_count || country == partner)
            return DIPLOMACY_TARIFF_SCALE;
        if (!good_overrides.empty() && good >= 0 && good <= 0xFFFF) {
            const uint64_t target = make_good_key(country, partner, good);
            size_t lo = 0;
            size_t hi = good_overrides.size();
            while (lo < hi) {
                const size_t mid = lo + (hi - lo) / 2;
                if (good_overrides[mid].key < target) lo = mid + 1;
                else hi = mid;
            }
            if (lo < good_overrides.size() && good_overrides[lo].key == target)
                return good_overrides[lo].mult_bp;
        }
        const size_t idx = static_cast<size_t>(country) * static_cast<size_t>(country_count) + static_cast<size_t>(partner);
        return idx < tariff_default_bp.size() ? tariff_default_bp[idx] : DIPLOMACY_TARIFF_SCALE;
    }
};

} // namespace pk
