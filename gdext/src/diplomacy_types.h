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
constexpr int64_t DIPLOMACY_ALLIANCE_COOLDOWN_DAYS = 180; // no war after leaving an alliance
constexpr int32_t DIPLOMACY_DYNAMIC_DECAY = 4;            // x100 units per calendar day
constexpr int64_t DIPLOMACY_RENEWAL_DAYS = 90;            // a pact may be renewed this close to its end
constexpr int64_t DIPLOMACY_REFUSAL_DAYS = 180;           // no repeat of a refused proposal
constexpr int64_t DIPLOMACY_GIFT_MEMORY_DAYS = 365;       // repeated gifts inside this window halve
constexpr int32_t DIPLOMACY_ENVOY_QUEUE = 3;              // ordinary envoys one country may keep waiting
constexpr int64_t DIPLOMACY_ENVOY_GAP_DAYS = 90;          // between ordinary envoys to the same player
constexpr size_t DIPLOMACY_NOTE_CAPACITY = 256;
constexpr uint8_t DIPLOMACY_SCHEMA = 3;                   // PKMI section 29
// Payments share the Country cash lane with treaties; the top bit keeps the
// two receipt spaces apart (treaty sources start with a positive int32 war id).
constexpr uint64_t DIPLOMACY_PAYMENT_SOURCE = uint64_t(1) << 63;
constexpr int32_t DIPLOMACY_GIFT_BP[3] = {100, 300, 800}; // share of the giver's annual revenue
constexpr int32_t DIPLOMACY_STANCE_BP[3] = {5000, 10000, 20000}; // favour, normal, restrict

enum DiplomacyTradeStance : uint8_t {
    DIPLO_TRADE_FAVOUR = 0, DIPLO_TRADE_NORMAL, DIPLO_TRADE_RESTRICT, DIPLO_TRADE_EMBARGO,
};

// Treaty kinds for acceptance evaluation and diplomacy commands.
enum DiplomacyTreatyKind : uint8_t {
    DIPLO_TREATY_OPEN_BORDERS = 1,
    DIPLO_TREATY_NON_AGGRESSION = 2,
    DIPLO_TREATY_ALLIANCE = 3,
};

// Why one country may not start a war on another. A pact in force and the
// cooldown after breaking it are different facts: only the former is goodwill.
enum DiplomacyWarBarrier : uint8_t {
    DIPLO_WAR_ALLOWED = 0,
    DIPLO_WAR_BAD_TARGET,
    DIPLO_WAR_ACTIVE,
    DIPLO_WAR_TRUCE,
    DIPLO_WAR_ALLIED,
    DIPLO_WAR_NAP,
    DIPLO_WAR_NAP_COOLDOWN,
    DIPLO_WAR_ALLIANCE_COOLDOWN,
    DIPLO_WAR_DEAL_PENDING, // a paid treaty is waiting for its money
};

struct DiplomacyWarEligibility {
    DiplomacyWarBarrier barrier = DIPLO_WAR_ALLOWED;
    int64_t until_day = -1; // first day war is allowed again, -1 when open-ended
    const char *reason() const {
        switch (barrier) {
            case DIPLO_WAR_ALLOWED: return "";
            case DIPLO_WAR_BAD_TARGET: return "war_bad_opponent";
            case DIPLO_WAR_ACTIVE: return "war_already_active";
            case DIPLO_WAR_TRUCE: return "war_truce_active";
            case DIPLO_WAR_ALLIED: return "war_allies";
            case DIPLO_WAR_NAP: return "war_non_aggression_active";
            case DIPLO_WAR_NAP_COOLDOWN: return "war_breach_cooldown";
            case DIPLO_WAR_ALLIANCE_COOLDOWN: return "war_alliance_cooldown";
            case DIPLO_WAR_DEAL_PENDING: return "deal_pending";
        }
        return "war_declaration_rejected";
    }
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

// Fourth payload of WAR_DECLARED: who started it and which war it belongs to.
inline uint64_t military_war_reason(uint8_t reason, int32_t lead_war_id) {
    return uint64_t(uint32_t(lead_war_id)) * 8 + reason;
}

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
    int32_t opinion_dynamic_x100 = 0;                      // fades toward 0 by calendar day
    int64_t last_gift_day = -1;                            // day a gift last arrived
    uint8_t gift_streak = 0;                               // gifts in a row, each less welcome
    int64_t last_envoy_day = -1;                           // day `from` last sent `to` an ordinary envoy
    int64_t trade_policy_day = -1;                         // day `from` last changed its trade policy
    int64_t refused_until[4] = {-1, -1, -1, -1};           // open borders, pact, alliance, gift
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
    int64_t alliance_cooldown_until = -1; // cannot declare war after leaving the alliance
};

// Proposals wait only for a human answer; AI countries answer on the spot.
enum DiplomacyProposalKind : uint8_t {
    DIPLO_PROPOSE_OPEN_BORDERS = DIPLO_TREATY_OPEN_BORDERS,
    DIPLO_PROPOSE_NON_AGGRESSION = DIPLO_TREATY_NON_AGGRESSION,
    DIPLO_PROPOSE_ALLIANCE = DIPLO_TREATY_ALLIANCE,
    DIPLO_PROPOSE_GIFT = 4,
    DIPLO_PROPOSE_PEACE = 5,
    DIPLO_PROPOSE_CALL_TO_ARMS = 6,
};

struct DiplomacyProposal {
    uint64_t id = 0; // monotonic, saved, never reused
    uint8_t kind = 0;
    uint8_t join_reason = 0;  // WarJoinReason, call to arms only
    uint64_t from_handle = 0;
    uint64_t to_handle = 0;
    int64_t created_day = 0;
    int32_t war_id = -1;      // peace: the war to end; call to arms: the caller's war
    int64_t amount = 0;       // gift, MONEY_SCALE
    std::vector<int32_t> ints;  // peace terms, as MilitaryCommand encodes them
    std::vector<int64_t> longs;
};

// Money on its way. Goodwill or the treaty it buys follows the receipt, never
// the promise, so both sides of an exchange succeed or fail together.
struct DiplomacyPayment {
    uint64_t id = 0;
    uint8_t treaty = 0;       // DiplomacyTreatyKind bought, 0 for a gift
    uint64_t from_handle = 0;
    uint64_t to_handle = 0;
    int64_t amount = 0;
    int32_t gain = 0;         // opinion points once a gift arrives
    int64_t caller = -1;      // player sequence to answer, -1 for none
    uint64_t source() const { return DIPLOMACY_PAYMENT_SOURCE | id; }
};

enum DiplomacyNoteKind : uint8_t {
    DIPLO_NOTE_SIGNED = 1,      // detail = treaty
    DIPLO_NOTE_REFUSED,         // `from` turned down a treaty or gift of `to`
    DIPLO_NOTE_BROKEN,          // `from` ended a treaty with `to`
    DIPLO_NOTE_EXPIRED,         // the pact ran out
    DIPLO_NOTE_EXPIRING,        // the pact ends soon, value = last day
    DIPLO_NOTE_TRADE,           // detail = DiplomacyTradeStance of `from`
    DIPLO_NOTE_GIFT,            // value = amount that arrived
    DIPLO_NOTE_PAYMENT_FAILED,  // detail = treaty or 0, value = amount
    DIPLO_NOTE_JOINED,          // `from` entered the war of `to`, value = war
    DIPLO_NOTE_STAYED_OUT,      // `from` refused `to`; detail = WarJoinReason
    DIPLO_NOTE_PEACE,           // record only, the war itself is announced; value = war
    DIPLO_NOTE_PEACE_REFUSED,   // value = war
    DIPLO_NOTE_VOID,            // an accepted proposal no longer applied; detail = kind
};

// Dated facts of the player's relations: the envoy record and the source of
// diplomatic notices. Relations among AI countries are not recorded.
struct DiplomacyNote {
    uint64_t id = 0;
    int64_t day = 0;
    uint8_t kind = 0;
    uint8_t detail = 0;
    uint64_t from_handle = 0;
    uint64_t to_handle = 0;
    int64_t value = 0;
};

// What one AI country may know about its neighbourhood on a decision day.
struct DiplomacyAiView {
    std::vector<uint8_t> adjacent;   // by slot
    std::vector<int64_t> sighted;    // strength seen from controlled land, by slot
    std::vector<int32_t> prize;      // 0..20, best border cell of each neighbour
    int64_t strength = 0;
    bool strained = false;
    bool at_war = false;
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
