#pragma once

#include "military_core_catalog.h"
#include "military_core_front_topology.h"
#include "military_core_front_views.h"
#include "military_core_order_receipts.h"
#include <algorithm>
#include <map>

namespace pk {

// Templates and field corps share a monotonically allocated namespace. A
// field corps copies its quotas: editing a template never changes live units.
struct MilitaryCorpsReturn {
    uint64_t army = 0;
    int32_t cell = -1;
    int64_t count = 0;
};

enum CorpsActivity : uint8_t {
    CORPS_IDLE, CORPS_DEPLOYING, CORPS_HOLDING, CORPS_ADVANCING, CORPS_RECOVERING,
    CORPS_CONTACT_LOST, CORPS_NO_ROUTE, CORPS_RETURNING, CORPS_PLANNING, CORPS_ENGAGED,
    CORPS_AWAITING_PERSONNEL, CORPS_HOME_UNAVAILABLE,
};

// A transfer owns an Economy custody key, never a combat, AI or map slot.
struct MilitaryTransfer {
    enum Phase : uint8_t { BOARDING, TRAVELLING, RETURNING };
    uint64_t course = 0; // nonzero until a civilian induction receipt arrives
    uint64_t lane = 0;
    int64_t heads = 0;
    int32_t origin = -1, cell = -1, unit = -1, kit = 0, condition = 0;
    int16_t quality = 0;
    uint16_t equipment = 0;
    uint8_t phase = BOARDING;
    int32_t credit = 0;
    std::vector<int32_t> path;
};

struct MilitaryCorps {
    // Sparse calendar history. Shared procurement/upkeep belongs to the nation,
    // not to the formation whose payroll happened to settle on the same day.
    struct Day { int64_t day = -1, joined = 0, lost = 0, payroll = 0; };
    std::vector<Day> history;
    Day &sample(int64_t day) {
        if (history.empty() || history.back().day != day) history.push_back({day});
        return history.back();
    }
    // Projection only. No ETA for unsettled, incomplete or unplanned batches.
    const char *fill_status = "unknown";
    int64_t fill_days = -1;
    int32_t organization = -1, supply = -1, morale = -1, ration = -1, pay_ratio = -1;
    Day recent;

    // Publication only; -1 means that a full-strength quote is unavailable.
    int64_t quota_daily_cost = -1;
    struct Deployment {
        uint64_t front = 0;
        int32_t days = -1; // Last currently staffed formation, not future reinforcements.
        int64_t daily_cost = -1, daily_rations = -1, ration_delta = 0;
        const char *status = "unknown";
    };
    std::vector<Deployment> deployments; // Published view only; never part of PKMI.
    bool template_locked = false;
    int64_t joined_today = 0; // scratch: reset by reinforcement before the report samples it
    int32_t rally_cell = -1; // -1 follows the national capital
    bool recalling = false;
    int64_t opening = 0; // border stretch this idle corps marches to, 0 when none
    CorpsActivity activity = CORPS_IDLE;
    // Snapshot at decision time, before subsequent consumption or recovery.
    // -1 means this factor did not block a member of the corps.
    int32_t resume_q16 = 0;
    std::array<int32_t, 4> blocked_q16 = {-1, -1, -1, -1};
    bool closing = false;
    std::vector<MilitaryCorpsReturn> returns;
    uint64_t id = 0;
    uint64_t country = 0;
    int32_t assigned_war = 0;
    bool manual_front = false;
    uint64_t front = 0;
    uint8_t is_template = 0;
    uint8_t priority = 1;
    std::vector<int32_t> name;   // Unicode scalar values, not locale bytes
    std::vector<int32_t> quotas; // ascending (unit, heads) pairs
    std::vector<int32_t> mix;    // ascending (gear, share in basis points) pairs
    std::vector<MilitaryTransfer> transfers;
    std::vector<uint64_t> armies; // zero or one body; older CRP2 rosters converge at settlement
    std::vector<uint64_t> incoming; // initial body awaiting custody, plus legacy CRP2 returns
    uint32_t regrouping = 0; // trailing incoming handles already credited as arrivals in CRP2

    bool remove_incoming(uint64_t handle) {
        for (auto it = incoming.begin(); it != incoming.end(); ++it) {
            if (*it != handle) continue;
            const bool credited = size_t(incoming.end() - it) <= regrouping;
            if (credited) --regrouping;
            incoming.erase(it);
            return credited;
        }
        return false;
    }
};

// One list for commands and publication: troop pairs, then gear shares keyed
// after the troop types.
std::vector<int32_t> military_establishment_wire(const MilitaryCorps &row, int32_t units);

// Soldier registration lots: (location, unit type, quality) -> heads.
struct MilitaryLotStore {
    std::vector<uint8_t> active;
    std::vector<uint8_t> location_kind;     // GARRISON / ARMY
    std::vector<int32_t> location;          // cell or army slot
    std::vector<int32_t> country_slot;
    std::vector<int16_t> unit_type;
    std::vector<int16_t> equip_quality_q8;  // average actual quality * 256
    std::vector<int32_t> kit_q16;           // weighted per-slot delivery factor
    std::vector<uint16_t> partial_equipment; // packed grades of incompletely equipped lots
    std::vector<int32_t> condition_q16;     // equipment condition 0.5..1.0
    std::vector<int64_t> count;
    std::vector<int32_t> free_list;
};

struct MilitaryTrainingOrder {
    uint64_t id = 0;
    int32_t country_slot = -1;
    int32_t cell = -1;
    int16_t from_unit = -1;
    int16_t to_unit = -1;
    int64_t count = 0;
    int32_t days_total = 0;
    int32_t days_done = 0;
    uint8_t equipment_ready = 0;
    uint8_t manual = 0;
    int16_t quality_q8 = 256;          // requested/policy quality (q8)
    int16_t delivered_quality_q8 = 0;  // weakest actually delivered slot (q8), 0 = none yet
    uint64_t equipped_slot_mask = 0;   // one bit per delivered equipment category
    std::array<int8_t, MILITARY_MAX_EQUIP_SLOTS> slot_delivered_quality{};
    std::array<int64_t, MILITARY_MAX_EQUIP_SLOTS> issued_goods{}; // paid milli-goods already fitted
    uint64_t corps = 0; // civilian training plan, no personnel reserved
    uint16_t source_partial_equipment = 0; // same-unit re-equipment only
};

enum ScoutState : uint8_t { SCOUT_NONE, SCOUT_READY, SCOUT_RETURN_PENDING };

struct MilitaryArmyStore {
    std::vector<uint8_t> scout;
    std::vector<uint32_t> generation;
    std::vector<uint8_t> active;
    std::vector<int32_t> owner_slot;
    std::vector<int32_t> cell;
    std::vector<int32_t> next_cell;
    std::vector<int32_t> move_points_q16;
    std::vector<uint8_t> stance;
    std::vector<uint8_t> mission;
    std::vector<int32_t> target_cell;
    std::vector<int32_t> area_id;
    std::vector<int32_t> organization_q16;
    std::vector<int32_t> morale_q16;
    std::vector<int32_t> supply_ratio_q16;   // 3-day mean
    std::vector<int32_t> ration_ratio_q16;   // 3-day mean
    std::vector<int32_t> pay_ratio_q16;      // 30-day mean
    std::vector<int32_t> path_offset;        // into path_cells
    std::vector<int32_t> path_len;
    std::vector<int32_t> path_cursor;
    std::vector<uint8_t> reinforce_enabled;
    std::vector<int32_t> template_offset;    // into template_rows (unit,count)
    std::vector<int32_t> template_len;
    std::vector<uint64_t> commander_slot;    // v1 always 0
    std::vector<int64_t> cached_headcount;
    std::vector<int64_t> cached_attack_q16;  // sum(count*atk*factors) >> 16
    std::vector<int64_t> cached_defense_q16;
    std::vector<int32_t> cached_speed_q16;
    std::vector<int32_t> engagement;         // engagement slot or -1
    std::vector<int64_t> moved_day;          // last cell change day (render)
    std::vector<int32_t> prev_cell;          // for render interpolation
    std::vector<uint32_t> name_seed;
    std::vector<int64_t> funds;              // army personnel lane cash
    std::vector<int32_t> free_list;
    // Intrusive cell index (derived, not saved).
    std::vector<int32_t> next_in_cell;
    std::vector<int32_t> prev_in_cell;
};

// One player auto-exploration task. Rows are addressed by `row_index`; the
// derived `_exploration_by_army` index enforces one task per formation. The
// three masks are indexed by the task's selected-cell ordinal (not cell id),
// so target resolution survives a save without a 256-entry map.
struct MilitaryExplorationTask {
    bool active = false;
    int32_t row_index = -1;
    uint64_t army_handle = 0;
    int32_t owner_slot = -1;
    uint64_t owner_handle = 0;
    int32_t origin_cell = -1;
    int32_t return_cell = -1;
    int32_t anchor_cell = -1;
    int32_t radius = 0;
    int32_t selected_count = 0;
    std::array<int32_t, MILITARY_MAX_EXPLORATION_CELLS> selected_cells{};
    std::array<uint64_t, 4> seen_mask{};
    std::array<uint64_t, 4> visited_mask{};
    std::array<uint64_t, 4> blocked_mask{};
    uint8_t phase = MILITARY_EXPLORATION_ACTIVE;
    uint8_t pause_reason = MILITARY_EXPLORATION_PAUSE_NONE;
    uint8_t result = MILITARY_EXPLORATION_RESULT_NONE;
    uint8_t resume_phase = MILITARY_EXPLORATION_ACTIVE;
    int32_t focus_index = -1;
    int32_t current_observation_cell = -1;
    int32_t observer_tries = 0;
    std::array<int32_t, MILITARY_EXPLORATION_OBSERVERS> reached_observer_cells{{-1, -1, -1}};
    uint32_t tried_observer_mask = 0;
    int64_t started_day = -1;
    int64_t last_progress_day = -1;
    int64_t last_plan_day = -1;
    int64_t complete_day = -1;
    uint8_t return_fallback = 0;
};

// Military-held supply inventory, per holder (army slot or garrison cell)
// and supply good. Sparse rows; holder_kind 0 = garrison cell, 1 = army.
// One physical-maintenance object (design §2 D2/D3): a state building group
// addressed by (country, cell, catalog type) or an equipment group addressed by
// (country, holder, unit type). Rows are REBUILT every day from the committed
// economy ledger and the live lots; only the parts that must survive the rebuild
// live here (fixed-point remainder, the 5-day window, the verdict).
//
// `acc_q32` is the carry the plan requires: a demand of "0.075 goods/day" for a
// single building must not truncate to zero, and it must not be rounded up to
// one item either. `demand = acc >> 32` milli-goods, `acc &= 0xFFFFFFFF`.
struct MilitaryMaintenanceRow {
    int32_t country_slot = -1;
    int32_t cell = -1;
    uint8_t kind = 0;            // 0 state building group, 1 equipment group
    int32_t object_id = -1;      // catalog state building index / unit type index
    uint8_t holder_kind = 0;     // stock holder kind of this row's inventory
    int32_t holder = -1;
    int32_t units = 0;           // building count / soldier heads
    int64_t acc_q32[MILITARY_MAX_REPAIR_MATERIALS] = {};
    int64_t window_need = 0;     // 5-day window (buildings)
    int64_t window_met = 0;
    int32_t window_days = 0;
    int32_t ratio_bp = 10000;    // last settled satisfaction (10000 = 100%)
    uint8_t disrepair = 0;
};

struct MilitaryStockRow {
    uint8_t holder_kind = 0;
    int32_t holder = -1;
    int32_t country_slot = -1;
    int32_t good = -1;
    int64_t qty = 0;   // GOODS_SCALE
};

// Read-only projection, in physical milli-goods. A negative key is an
// equipment category, not a dense economy good. Orders never enter custody.
struct MilitaryInventory {
    int64_t local = 0, warehouse = 0, carriers = 0, transit = 0, ordered = 0;
    int64_t blocked = 0, delayed = 0, earliest = -1;
};

struct MilitaryShipment {
    uint64_t id = 0;
    int32_t country_slot = -1;
    uint8_t dest_kind = 0;      // 0 garrison cell, 1 army, 2 training order
    int32_t dest = -1;
    uint64_t dest_handle = 0;   // army handle / training order id
    int32_t origin_cell = -1;
    int32_t current_cell = -1;
    int32_t good = -1;                 // -1-category pseudo id for equipment rows
    int32_t real_good = -1;            // economy good id actually bought (equipment)
    int8_t quality = 0;                // delivered quality tier (1..5) for equipment
    int64_t qty = 0;
    int64_t value = 0;          // MONEY_SCALE paid
    int64_t freight = 0; // warehouse handling points occupied until delivery/return
    int64_t departure_day = 0;
    int64_t eta_day = 0;
    int32_t route_cost_q16 = 0;
    int32_t progress_q16 = 0;
    int32_t blocked_days = 0;
};

struct MilitaryEngagement {
    int32_t cell_a = -1;          // min(cell) of edge
    int32_t cell_b = -1;          // max(cell)
    int32_t attacker_side_cell = -1;
    int32_t attacker_slot = -1;
    int32_t defender_slot = -1;
    int32_t war_id = -1;
    int32_t progress_q16 = 32768; // 0.5
    int64_t start_day = 0;
    int32_t idle_days = 0;
    int32_t days_since_battle = 0;
    int64_t casualties_attacker = 0;
    int64_t casualties_defender = 0;
    uint8_t active = 0;
};

// One side of a battle, measured before the width of the front is applied.
// Strengths are Q16 sums over every head; `siege` is heads * fort-ignore.
struct CombatForce {
    struct Arm {
        int64_t heads = 0, attack = 0, defence = 0, siege = 0;
    };
    Arm troops; // everyone who holds or storms the line
    Arm guns;   // artillery, limited to a share of the front
    int64_t heads() const { return troops.heads + guns.heads; }
};

// Mobile troops keep the enemy off balance after taking a cell: the next attack
// its captors launch from there starts ahead. Spent by the first use.
struct MilitaryBreakthrough {
    static constexpr int64_t DAYS = 5;
    static constexpr int32_t MAX_Q16 = 9830; // 15% of the way across
    int32_t cell = -1;
    uint64_t country = 0;
    int32_t bonus_q16 = 0;
    int64_t until_day = 0;
};

// Each physical contact is stored once, directed from the declaring side.
// Both countries own independent strategic orders, never per-edge orders.
struct MilitaryFront {
    uint64_t id = 0;
    int32_t war = -1;
    int64_t last_contact = -1;
    bool manual_order[2] = {};
    uint8_t orders[2] = {1, 1}; // Steady advance for both sides on a new front.
    // One geographical focus per participant, never a formation waypoint.
    int32_t objective[2] = {-1, -1};
    enum Notice : uint8_t { NONE, SECURED, INVALIDATED };
    enum Posture : uint8_t {
        POSTURE_STALEMATE = 0,
        POSTURE_PUSHING_ATTACKER = 1,
        POSTURE_PUSHING_DEFENDER = 2,
        POSTURE_BATTLE = 3,
        POSTURE_UNCOVERED = 4,
    };
    uint8_t objective_notice[2] = {NONE, NONE};
    int32_t push_q16 = 32768;             // 0..65536 (32768 = 50/50, attacker perspective)
    int32_t daily_push_delta_q16 = 0;
    int32_t battle_meter_q16 = 0;         // 0..65536 visible pitched-battle buildup
    int32_t days_since_battle = 9999;     // <= 2 => 3-day battle replay window
    int32_t last_battle_cell = -1, last_battle_winner = -1, last_battle_delta_q16 = 0;
    int64_t last_battle_losses[2] = {0, 0};
    int32_t focus_target_cell[2] = {-1, -1};
    uint8_t posture = POSTURE_STALEMATE;
    int32_t score_battle_q16 = 0, score_occupation_q16 = 0;
    int64_t losses[2] = {0, 0};
    int32_t cells_captured[2] = {0, 0};
    int32_t control_today = 0;            // day-local transient, folded into journal.finish
    bool faces(int side, int64_t cell, const std::vector<int32_t> &neighbors) const {
        for (auto key : edges)
            if ((side ? int32_t(key / 6) : neighbors[key]) == cell) return true;
        return false;
    }
    // Daily gross flows, in need units. Never read to make the next decision.
    struct SupplyFlow {
        int64_t daily_need = 0, fulfilled = 0;
        int64_t requested = 0, local_orders = 0, remaining = 0;
        enum Reason { DISCONNECTED, FUNDS, MARKET, TRANSPORT, REASONS };
        std::array<int64_t, REASONS> blocked{}; // disjoint need units, sum == remaining
    };
    std::array<SupplyFlow, MILITARY_MAX_SUPPLY_CLASSES> supply[2]{};
    // Ordered calendar samples, not a reconstruction from a capped event ring.
    struct Day {
        int64_t day = 0;
        int32_t control = 0; // net changes from the declaring side's perspective
        struct Side {
            int64_t heads = 0, arrivals = 0, losses = 0;
            int32_t organization = -1, ration = -1; // q16, -1 when not observed
        } side[2];
    };
    static constexpr int WINDOW = 14;
    std::vector<Day> journal;
    using Period = MilitaryFrontPeriod;
    using Briefing = MilitaryFrontBriefing;
    Briefing brief[2];
    MilitaryFrontAssessment assessment; // publication only, for the observing country
    // Last conflicting order absorbed on this side. A fresh order acknowledges it.
    uint64_t merged_from[2] = {0, 0};
    std::vector<uint32_t> edges;
    FrontTopology topology; // derived after sync and load
};

// War aims are unilateral and non-binding. Reuse the treaty kind numbers;
// only the aim and its argument are continuation state.
struct MilitaryWarAim {
    uint8_t kind = 0;
    int64_t value = 0;
    static bool valid(int64_t kind, int64_t arg, int32_t cells) {
        switch (kind) {
            case 0: case 2: return arg == 0;
            case 1: return arg >= 0 && arg < cells;
            case 3: return arg >= 100 && arg <= 100000000 && arg % 100 == 0;
            default: return false;
        }
    }
    // Publication-only fields. Progress is territorial control or negotiating
    // leverage, never a transfer of sovereignty or evidence of cash received.
    int32_t progress_bp = 0;
    uint64_t suggested_front = 0;
    bool draft_ready = false, obsolete = false;
};

// Actuals for one participant. Treaty transfers are recorded on the payer only.
struct MilitaryCampaignAccount {
    int64_t losses = 0, joined = 0, paid = 0, consumed = 0;
    int64_t ceded = 0, compensation = 0, goods = 0, promised = 0;
    int64_t pending = 0, failed = 0, annexed = 0, claim_received = 0, home_secured = 0, buildings_destroyed = 0, civilians_killed = 0, loot_cash = 0, loot_goods = 0; // PKMI v18
    static void credit(int64_t &total, int64_t amount) {
        if (amount > 0) total += std::min(INT64_MAX - total, amount);
    }
    template<class Self, class Fn> static void fields(Self &a, Fn visit) {
        visit(a.losses); visit(a.joined); visit(a.paid); visit(a.consumed);
        visit(a.ceded); visit(a.compensation); visit(a.goods); visit(a.promised);
        visit(a.pending); visit(a.failed); visit(a.annexed); visit(a.claim_received); visit(a.home_secured);
        visit(a.buildings_destroyed); visit(a.civilians_killed); visit(a.loot_cash); visit(a.loot_goods);
    }
};

struct MilitaryWar {
    // Low word = war. High word 0 is a one-off term, 1..12 are cash
    // installments. Never recycle a goods serial if default reopens the war.
    static constexpr uint32_t FIRST_GOODS = 13;
    struct GoodsDue { int32_t good; int64_t quantity; uint8_t payer_side; };
    uint32_t next_goods = FIRST_GOODS;
    std::map<uint32_t, GoodsDue> goods_due;
    uint64_t goods_source(uint32_t serial) const { return (uint64_t(serial) << 32) | uint32_t(id); }
    int64_t goods_pending(int side) const {
        return std::count_if(goods_due.begin(), goods_due.end(), [side](const auto &entry) {
            return entry.second.payer_side == side;
        });
    }
    MilitaryWarAim aims[2];
    MilitaryCampaignAccount account[2];
    int64_t ended = -1, campaign_days = 0;
    int32_t territory_pending = 0;
    uint8_t strategy[2] = {1, 1}; // defend, steady, aggressive, all out
    bool repatriate = false;
    void finish(int64_t day) {
        if (!active) return;
        ended = day; active = 0;
        MilitaryCampaignAccount::credit(campaign_days, std::max<int64_t>(1, day - start_day));
    }
    int32_t id = -1;
    int32_t attacker_slot = -1;
    int32_t defender_slot = -1;
    uint64_t attacker_handle = 0;
    uint64_t defender_handle = 0;
    int64_t start_day = 0;
    int32_t score_battle_q16 = 0;      // attacker perspective, points*65536
    int32_t score_occupation_q16 = 0;
    int32_t archived_battle_q16 = 0;   // concluded/merged fronts rolled up here
    int32_t archived_occupation_q16 = 0;
    int32_t global_occupation_q16 = 0; // whole-war territorial control / capital share
    int64_t casualty_baseline = 200;   // dynamic denominator floor: max(200, 20% total force)
    int64_t attacker_losses = 0;
    int64_t defender_losses = 0;
    int32_t score_casualties_q16() const {
        const int64_t all = attacker_losses + defender_losses;
        const int64_t denom = all + std::max<int64_t>(200, casualty_baseline);
        return all > 0 ? int32_t((defender_losses - attacker_losses) * 10 * MILITARY_Q16 / denom) : 0;
    }
    int64_t score_q16() const {
        const int64_t cap = 100 * int64_t(MILITARY_Q16);
        return std::clamp<int64_t>(int64_t(score_battle_q16) + score_occupation_q16 + score_casualties_q16(), -cap, cap);
    }
    int64_t last_rejected_offer_day_a = -100000;
    int64_t last_rejected_offer_day_b = -100000;
    int64_t fully_occupied_since_a = -1;
    int64_t fully_occupied_since_b = -1;
    uint8_t active = 0;
    // Route-B forward-compatible coalition metadata (saved in kSection_Diplomacy).
    uint64_t coalition_id = 0;
    int32_t lead_war_id = -1;
    uint8_t join_reason = 0;           // pk::WarJoinReason
};

struct MilitaryTruce {
    int32_t slot_a = -1, slot_b = -1;
    int64_t until_day = 0;
};

struct MilitaryReparation {
    uint64_t payer = 0, receiver = 0;
    int64_t installment = 0;    // MONEY_SCALE
    int32_t remaining = 0;
    int64_t next_day = 0;
    int64_t arrears = 0;
    int32_t war_id = -1;
    int64_t pending_amount = 0;
    // One schedule per war. The unpaid installment remains in remaining until
    // Country settles it. Ordinary lump sums carry only the low word.
    uint64_t source() const { return (uint64_t(uint32_t(remaining)) << 32) | uint32_t(war_id); }
};

struct MilitaryBattleLogRow {
    int64_t day = 0;
    int32_t cell = -1;
    int32_t war_id = -1;
    int32_t winner_slot = -1;
    int32_t loser_slot = -1;
    int64_t winner_losses = 0;
    int64_t loser_losses = 0;
    int32_t score_gain_q16 = 0;
};

struct MilitaryArea {
    int32_t id = -1;
    int32_t owner_slot = -1;
    std::vector<int32_t> cells;   // sorted
    int64_t last_eval_day = -100000;
    uint8_t active = 0;
};

// Per-country policy and force planning.
struct MilitaryCountryPolicy {
    // One baseline plus 365 end-of-day cumulative counters. Serialize oldest
    // first so ring layout has no effect on the save bytes or state hash.
    std::vector<int64_t> tax_history;
    uint16_t tax_start = 0;
    int64_t tax_sample(size_t i) const { return tax_history[(tax_start + i) % 366]; }
    int64_t observe_tax(int64_t cumulative, int64_t day) {
        if (cumulative < 0 || (!tax_history.empty() && cumulative < tax_sample(tax_history.size() - 1))) {
            tax_history.clear();
            tax_start = 0;
        }
        if (cumulative < 0) return 0;
        if (tax_history.empty()) {
            // Late accessions must not inherit another generation's receipts.
            tax_history.push_back(day == 1 ? 0 : cumulative);
            if (day != 1) return 0;
        }
        if (tax_history.size() == 366) {
            tax_history[tax_start] = cumulative;
            tax_start = (tax_start + 1) % 366;
        } else tax_history.push_back(cumulative);
        return annual_tax();
    }
    // Yearly income at the pace of the recorded window; 0 before two samples.
    int64_t annual_tax() const {
        if (tax_history.size() < 2) return 0;
        const auto received = tax_sample(tax_history.size() - 1) - tax_sample(0);
        const auto days = int64_t(tax_history.size() - 1);
        const int64_t whole = received / days, fraction = (received % days) * 365 / days;
        return whole > (INT64_MAX - fraction) / 365 ? INT64_MAX : whole * 365 + fraction;
    }
    uint8_t target_mode = 0;            // 0 headcount, 1 budget
    int64_t target_value = 0;           // heads or MONEY_SCALE/day
    struct MobilizationPreview {
        int64_t target = 0, recruits = 0, employed = 0, release = 0, field_limit = 0;
        int64_t daily_cost_delta = 0, ration_delta = 0, training_days = 0;
        bool cash_short = false, ration_short = false, posts_short = false;
    };
    std::array<MobilizationPreview, 4> preview{}; // publication only
    int64_t local_muster_limit = 0; // publication only, includes the resident guard
    bool preview_ready = false;
    int64_t enlisting_heads = 0, outgoing_heads = 0; // unsettled occupation changes, publication only
    int64_t standing_target = 0; // budget hysteresis before mobilization
    uint8_t mobilization = 0, prewar_mobilization = 0, wartime = 0, demobilizing = 0;
    int64_t effective_target = 0;       // heads
    uint8_t levy_enabled = 1;
    uint8_t auto_retrain = 1;
    uint8_t auto_discharge = 0;
    uint8_t quality_policy = 0;         // 0 BEST, 1 CHEAPEST
    uint8_t wage_mode = 0;              // 0 AUTO, 1 ABSOLUTE
    int64_t wage_absolute = 0;          // MONEY_SCALE per head/day
    uint8_t reserve_policy = 1;

    // Publication only: post-consumption coverage before local requisition.
    // Not used as input to the next day's orders or accounting.
    struct Coverage {
        int64_t daily_need = 0, fulfilled = 0, remaining = 0;
        int64_t least_days = -1;
        int32_t weakest_cell = -1;
    };
    std::array<Coverage, MILITARY_MAX_SUPPLY_CLASSES> coverage{};
    int32_t procurement_share_bp = 2000;
    // ---- budget envelope (任务 6). `budget_share_bp <= 0` means "no envelope":
    // wages / upkeep / procurement settle against cash and demand exactly as
    // before. The three channel
    // shares are percentages of the envelope and must sum to <= 10000; the
    // procurement channel reuses `procurement_share_bp` above rather than
    // duplicating it, so there is one number for that channel everywhere.
    int32_t budget_share_bp = 0;
    int32_t budget_wage_bp = 6000;
    int32_t budget_upkeep_bp = 2000;
    // ---- budget settlement outcome (任务 7 / 需求 5.2, 5.3, 7.1) ----------
    // Rewritten from scratch by every wage/upkeep settlement, so these describe
    // the LAST settled day rather than a running total.
    //
    // The three numbers per channel answer three different questions, and
    // conflating them is the easiest way to make the panel lie:
    //   - `*_demand`    what the lots / buildings asked for.
    //   - `*_overspend` how far the payment went PAST this channel's ceiling.
    //                   军饷 and 建筑维护 are high-priority (需求 7.1), so going
    //                   past the share is allowed - cash is still the hard limit -
    //                   and this is what paints the panel rust red.
    //   - `*_arrears`   what nobody could fund (需求 5.2's 缺额).
    // With no envelope all six stay 0 and the legacy path is untouched.
    int64_t wage_demand = 0;
    int64_t wage_arrears = 0;
    int64_t wage_overspend = 0;
    int64_t upkeep_demand = 0;
    int64_t upkeep_arrears = 0;
    int64_t upkeep_overspend = 0;
    // ---- procurement quota outcome (任务 8 / 需求 5.4, 6.2, 7.1) ---------
    // Same per-step, non-cumulative contract as the six numbers above: they
    // describe the LAST procurement pass. `used` is how much of the channel
    // ceiling that pass actually spent, `deferred_units` is the need units it
    // had to leave unpurchased because the quota ran out. Procurement is LOW
    // priority (需求 7.2), so it never overspends and there is deliberately no
    // overspend field to paint rust red - the panel shows 待购 instead.
    //
    // The deferred shortfall is not stored as a queue: a demander's demand is
    // `want - held`, so an unfunded gap simply reappears tomorrow and is bought
    // in the same cheapest-first order. Keeping a second copy of the queue
    // would be a second truth that can drift. With no envelope both stay 0.
    int64_t procurement_budget_used = 0;
    int64_t procurement_deferred_units = 0;
    // Rolling digests (saved).
    int32_t pay_ratio_30_q16 = MILITARY_Q16;
    int64_t spend_payroll_30 = 0, spend_procurement_30 = 0, spend_upkeep_30 = 0;
    int64_t per_soldier_cost = 0;       // MONEY_SCALE/day
    // Cash already promised to today's payroll (design S4-1: 军饷 is reserved
    // FIRST, then maintenance, then general procurement, all out of one pool).
    // Transient by construction: rewritten every step, never saved, never hashed,
    // and the channels below subtract it from the frozen treasury snapshot so no
    // two of them can promise the same money.
    int64_t wage_planned_today = 0;
    // Receipt-day expense ledger, independent of smoothed demand forecasts.
    struct Expenses {
        int64_t payroll = 0, procurement = 0, upkeep = 0;
        void add(const Expenses &other) {
            payroll += std::min(INT64_MAX - payroll, other.payroll);
            procurement += std::min(INT64_MAX - procurement, other.procurement);
            upkeep += std::min(INT64_MAX - upkeep, other.upkeep);
        }
    };
    std::array<Expenses, 30> paid{}; // newest first, includes days with no purchases
    int64_t consumed_today = 0; // day-local scratch, cleared before receipt processing
    Expenses paid_window() const {
        Expenses total;
        for (const auto &day : paid) total.add(day);
        return total;
    }
    // Same idea for the maintenance channel: what the maintenance pass already
    // promised today, so general procurement cannot promise it again.
    int64_t maintenance_planned_today = 0;
};

// Per-cell military state, sparse keyed by cell (only cells with state
// buildings, garrison or pending quotas). Dense mirror arrays are derived.
struct MilitaryCellState {
    int32_t cell = -1;
    // ---- derived cache, rebuilt every day from the economy ledger
    // (requirement 6.1-6.3). The economy's kind-3 building groups are the count
    // of record; `MilitaryCore::refresh_state_building_cache` overwrites these
    // three fields from the digest's `state_*` lanes at the top of every step,
    // so nothing may increment or decrement them. They stay in the save and the
    // state hash because a restored save has to reproduce the same day-0 view,
    // and because a divergence is exactly what the repair counter reports.
    int32_t barracks_count[MILITARY_STATE_BARRACKS_TIERS] = {};     // per tier
    int32_t fort_tier = -1;
    int32_t college_tier = -1;
    uint8_t paused = 0;
    uint8_t disrepair = 0;
    int64_t pending_enlist = 0;
    int64_t quota = 0;
    int64_t requisition_until_day = -1;
    int64_t construction_done_day[MILITARY_STATE_BUILD_SLOTS] = {-1, -1, -1};
    int32_t construction_building[MILITARY_STATE_BUILD_SLOTS] = {-1, -1, -1};

    bool construction_slot_available(int32_t slot, int64_t day) const {
        return construction_building[slot] < 0 || construction_done_day[slot] <= day;
    }
};

struct MilitaryReport {
    double day_ms = 0.0;
    int64_t day = -1;
    int32_t armies_active = 0, armies_moving = 0, engagements_active = 0;
    int64_t astar_expansions = 0;
    int32_t area_evals = 0;
    int32_t threat_field_cells = 0;
    int32_t convoys_due = 0;
    int64_t convoy_hops = 0;
    int32_t front_edges_touched = 0;
    int32_t vision_patch_cells = 0;
    int32_t event_coalesced = 0;
    int64_t reconcile_delta = 0;
    int32_t intents_emitted = 0;
    int32_t wars_active = 0;
    int64_t soldiers_total = 0;
    uint8_t idle = 1;
    // War diagnostics (military_core_war.cpp).
    int32_t cells_captured = 0;
    int32_t armies_retreated = 0;
    int64_t casualties_annihilation = 0;
    int32_t battles_fought = 0;
    // Index in this step's intent vector -> pre-movement corps identity. Not
    // continuation state: the bridge consumes it before returning the day.
    std::vector<std::pair<size_t, uint64_t>> combat_debits;
    // Terminal occupation changes by generation-qualified country. Reset
    // with the day report; never part of personnel custody or continuation.
    struct Personnel { int64_t recruited = 0, discharged = 0; };
    std::map<uint64_t, Personnel> personnel;
    MilitaryOrderReceipts orders;
    struct Delivery {
        uint64_t batch, army;
        int32_t country, good, supply_class;
        int64_t departed, quantity;
    };
    std::vector<Delivery> deliveries; // Current day only; never promises or stranded freight.
    // Procurement demand (design 9.3): need units no market within the supply
    // radius could meet today, how many holders went unmet, and how many
    // market deliveries procurement emitted.
    int32_t unmet_procurement_holders = 0;
    int64_t unmet_procurement_units = 0;
    int32_t procure_markets_used = 0;
    // Supply connectivity: disconnection probes answered (0 = no probe).
    int32_t supply_probes = 0;
    // Actual work performed this day, never saved or hashed.
    int64_t supply_ring_requests = 0, supply_ring_cache_hits = 0, supply_ring_centers_built = 0;
    int64_t supply_ring_cells_visited = 0;
    int64_t payroll_lots_visited = 0;
    int64_t payroll_holders_visited = 0;
    int64_t war_cells_visited = 0;
    int64_t engagement_index_slots_visited = 0;
    int64_t engagement_members_cleared = 0;
    int64_t front_position_lookups = 0;
    int64_t front_position_rows = 0;
    int64_t front_removal_fallback_rows = 0;
    mutable int64_t garrison_queries = 0;
    mutable int64_t garrison_lots_visited = 0;
    mutable int64_t garrison_scan_fallbacks = 0;
    int64_t event_evictions = 0;
    int64_t event_index_rows_visited = 0;
    int64_t procurement_inflight_rows = 0;
    int64_t procurement_inflight_keys = 0;
    int64_t procurement_inflight_sort_fallbacks = 0;
    int64_t battle_plan_value_queries = 0;
    int64_t battle_plan_value_builds = 0;
    int64_t market_index_builds = 0;
    int64_t market_index_reuses = 0;
    int64_t market_index_cells = 0;
    int64_t procurement_garrison_links_visited = 0;
    int64_t procurement_garrison_heads_visited = 0;
    // The day's payroll as actually planned, split by holder (army-pay contract
    // §2.3). `payroll_garrison` is what the cell rows sent to the garrison
    // cohorts and `payroll_army` what the MILITARY_INTENT_ARMY_PAY rows sent to
    // the formations' lanes; together they are the day's `planned` and the
    // denominator both feeds the same pay_ratio_30 statistic. Transient (reset
    // every step, never saved or hashed) — the reporting surface a test or a
    // panel needs to tell "who got paid today" apart from the 30-day EWMA.
    int64_t payroll_garrison = 0;
    int64_t payroll_army = 0;
    // State building cache diagnostics (requirement 6.4). Transient: reset with
    // the rest of the report every step, never saved and never hashed.
    // - `state_cache_repairs`: cells whose rebuilt barracks/fort/college tuple
    //   differed from the value the previous day left behind, i.e. the cache was
    //   stale and the economy ledger corrected it.
    // - `state_ledger_unmapped`: ledger rows whose economy building type has no
    //   military catalog entry, so no posts / fort bonus / training speed could
    //   be attributed to them.
    // - `state_role_mismatch`: rows where the economy's `state_role` disagreed
    //   with the military catalog's role for the same type. The military catalog
    //   wins (it is the one that knows what a tier means), but a non-zero count
    //   means the two catalogs drifted and needs fixing at the source.
    int32_t state_cache_repairs = 0;
    int32_t state_ledger_unmapped = 0;
    int32_t state_role_mismatch = 0;
    // ---- physical maintenance (design §5, transient: reset every step) ----
    // `maintenance_spend` is SETTLED money (only real fills count), while
    // `maintenance_need_goods` / `maintenance_met_goods` are the day's recipe
    // demand and the part actually consumed out of military inventory.
    // `maintenance_backlog` is the paid-but-undelivered purchase quantity, and
    // `maintenance_rows` the live maintenance objects the pass walked (a
    // cheap way to prove the pass is sparse).
    int64_t maintenance_spend = 0;
    int64_t maintenance_need_goods = 0;
    int64_t maintenance_met_goods = 0;
    int64_t maintenance_backlog = 0;
    int32_t maintenance_rows = 0;
    int32_t maintenance_disrepair_rows = 0;
    double maintenance_ms = 0.0;
};

// One market row the army cache read (derived, not saved or hashed). Shared by
// the logistics TU (staging) and the core TU (restore replay).
struct MilitaryCacheRow {
    int32_t cell = -1;
    int32_t good = -1;
    int64_t price = 0;
    int64_t qty = 0;
};

} // namespace pk
