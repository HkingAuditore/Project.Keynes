// NativeMilitaryRuntime - war, engagements, capture, peace, annex, front (sec 11-12).
//
// War state machine (sec 11.1):
//   PEACE --declare--> WAR(D+1); WAR --treaty--> PEACE + TRUCE(365d)
//   WAR --treaty cedes the victim's last cell--> that side is annexed (sec 12.5)
//
// All battle arithmetic is integer q16 and every random draw is
// SplitMix64(seed, key, day) keyed by the normalised edge, so the plan-then-
// replay order is the only thing that decides determinism (sec 21.5).

#include "military_core.h"
#include "simulation_math.h"
#include "military_core_internal.h"
#include "military_core_combat.h"

#include <algorithm>
#include <set>
#include <cmath>
#include <utility>

namespace pk {

namespace {

using namespace mil;

constexpr int64_t kTruceDays = 365;
constexpr int64_t kDefenderBonusDays = 30;
constexpr int32_t kDefenderBonusQ16 = 6554;         // +10% defence
constexpr int32_t kLineDefenceQ16 = 75366;          // line infantry hold +15%
constexpr int32_t kBaseDailyDeltaQ16 = 3932;        // 6%
constexpr int32_t kBattleChanceBaseQ16 = 983;       // 1.5%
constexpr int32_t kBattleChanceIntensityQ16 = 2621; // 4% * intensity
constexpr int32_t kBattleSigmaQ16 = 11796;          // sigma 0.18
constexpr int32_t kBattleMinDeltaQ16 = 7864;        // 12%
constexpr int32_t kBattleSpanDeltaQ16 = 26214;      // +40% * |r-0.5|
constexpr int64_t kAssaultBattleIntervalDays = 5;
constexpr int32_t kFlankBonusQ16 = 6554;            // +10% per extra direction
constexpr int32_t kFlankBonusCapQ16 = 19661;        // +30%
constexpr int64_t kFlankMinimumBp = 1500;           // a feint below 15% does not count
constexpr int64_t kGarrisonEfficiencyBp = 7500;
constexpr int32_t kOrgLossBaseQ16 = 2621;           // 4% * enemy share
constexpr int32_t kOrgLossBattleLoserQ16 = 19661;   // 30%
constexpr int32_t kOrgLossBattleWinnerQ16 = 6554;   // 10%
constexpr int32_t kOrgLossAssaultQ16 = 6554;        // 10%
constexpr int32_t kOrgLossCaptureQ16 = 16384;       // 25%
constexpr int32_t kEngagementIdleCloseDays = 3;
constexpr int32_t kEventCapControl = 128;
constexpr int32_t kEventCapBattle = 64;
constexpr int32_t kLocalDefenceBp = 80;             // 0.8% of population
constexpr int32_t kReparationPeriodDays = 30;
constexpr int64_t kReparationArrearsMultiple = 3;
constexpr int64_t kBfsExpansionCap = 512;
constexpr int64_t kWholeCountryQ16 = 100 * int64_t(MILITARY_Q16);

// Combat modifiers can exceed unity. Match the saturating MSVC wide divide
// before narrowing the quotient on compilers with native 128-bit integers.
int64_t combat_mul_div(int64_t a, int64_t b, int64_t divisor) {
#if defined(_MSC_VER) && !defined(__clang__)
    return mul_div(a, b, divisor);
#else
    const auto q = (__int128)a * b / divisor;
    return q > INT64_MAX ? INT64_MAX : q < INT64_MIN ? INT64_MIN : int64_t(q);
#endif
}

int64_t mul_q(int64_t a, int64_t b) { return combat_mul_div(a, b, MILITARY_Q16); }

// Both terms are nonnegative. Never wrap a stronger force into a penalty.
int64_t add_strength(int64_t a, int64_t b) {
    return a + std::min(b, INT64_MAX - a);
}

int32_t clamp_q16_i32(int64_t v, int32_t lo, int32_t hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return static_cast<int32_t>(v);
}

bool army_live(const MilitaryArmyStore &s, int32_t slot) { return army_alive(s, slot); }

// Fortification coefficient of a cell (sec 11.7).
int64_t fort_q16(const MilitaryCore &core, int32_t cell) {
    const MilitaryTerrainInput &t = core.terrain();
    int32_t tier_bonus = 0;
    if ((size_t)cell < t.settlement_tier.size()) {
        switch (t.settlement_tier[(size_t)cell]) {
            case 1: tier_bonus = 0; break;
            case 2: tier_bonus = 19661; break;     // +0.3
            case 3: tier_bonus = 45875; break;     // +0.7
            case 4: tier_bonus = 78643; break;     // +1.2
            default: tier_bonus = 0; break;
        }
    }
    int64_t fort = MILITARY_Q16 + tier_bonus;
    for (const MilitaryCellState &row : core.cell_states()) {
        if (row.cell != cell) continue;
        if (row.fort_tier < 0) break;
        int32_t best = 0;
        const int32_t tier = row.fort_tier;
        for (const MilitaryStateBuilding &b : core.catalog().state_buildings) {
            if (b.role != (uint8_t)MILITARY_STATE_FORTIFICATION) continue;
            if (b.tier > tier) continue;
            if (b.fort_bonus_q16 > best) best = b.fort_bonus_q16;
        }
        if (row.disrepair != 0) best /= 2;
        fort += best;
        break;
    }
    return fort;
}

int64_t terrain_def_q16(const MilitaryCore &core, int32_t cell) {
    const MilitaryTerrainInput &t = core.terrain();
    const MilitaryCatalog &c = core.catalog();
    int64_t def = MILITARY_Q16;
    if ((size_t)cell < t.landform.size()) {
        const size_t lf = t.landform[(size_t)cell];
        if (lf < c.landform_def_q8.size() && c.landform_def_q8[lf] > 0) {
            def = (int32_t)c.landform_def_q8[lf] * 256;
        }
    }
    if ((size_t)cell < t.vegetation.size()) {
        const size_t v = t.vegetation[(size_t)cell];
        if (v < c.vegetation_def_q8.size() && c.vegetation_def_q8[v] > 0) {
            def = mul_div(def, (int64_t)c.vegetation_def_q8[v] * 256, MILITARY_Q16);
        }
    }
    return def;
}

int32_t terrain_width_q16(const MilitaryCore &core, int32_t cell) {
    const MilitaryTerrainInput &t = core.terrain();
    const MilitaryCatalog &c = core.catalog();
    int32_t width = MILITARY_Q16;
    if ((size_t)cell < t.landform.size()) {
        const size_t lf = t.landform[(size_t)cell];
        if (lf < c.landform_width_q8.size() && c.landform_width_q8[lf] > 0) {
            width = (int32_t)c.landform_width_q8[lf] * 256;
        }
    }
    return width;
}

int32_t effective_controller(const MilitaryCore &core, const MilitaryWorldDigest &digest,
                             int32_t cell) {
    const int32_t controller = core.controller_of(cell);
    if (controller >= 0) return controller;
    if ((size_t)cell < digest.cell_owner_slot.size()) return digest.cell_owner_slot[(size_t)cell];
    return -1;
}

int32_t owner_of_cell(const MilitaryWorldDigest &digest, int32_t cell) {
    if ((size_t)cell < digest.cell_owner_slot.size()) return digest.cell_owner_slot[(size_t)cell];
    return -1;
}

// F_supply x F_pay x F_morale x F_org, clamped to [0.05, 4] (sec 13).
int32_t cohesion_q16(const MilitaryArmyStore &armies, size_t slot) {
    const int64_t supply = 19661 + mul_q(45875, armies.supply_ratio_q16[slot]);
    const int64_t pay = 26214 + mul_q(39322, armies.pay_ratio_q16[slot]);
    const int64_t morale = 39322 + mul_q(52429, armies.morale_q16[slot]);
    const int64_t org = 32768 + mul_q(32768, armies.organization_q16[slot]);
    int64_t total = mul_q(mul_q(supply, pay), mul_q(morale, org));
    total = clamp64(total, 3283, 4 * (int64_t)MILITARY_Q16);
    return (int32_t)total;
}

// Adds one lot at its fighting strength: type, wear, delivered equipment, era
// for militia and the line infantry's defensive role.
void add_heads(CombatForce &force, const MilitaryCore &core, int32_t unit, int64_t heads,
               int32_t condition, int64_t kit, int32_t owner, const MilitaryGearEffect *gear) {
    const MilitaryCatalog &catalog = core.catalog();
    if (heads <= 0 || unit < 0 || (size_t)unit >= catalog.units.size()) return;
    const MilitaryUnitType &type = catalog.units[(size_t)unit];
    int64_t wear = 32768 + mul_q(32768, std::max(condition, 32768));
    if (unit == catalog.militia_unit) wear = mul_q(wear, core.militia_scale_q16(owner));
    // Keep force in Q16 through the odds calculation. In whole units
    // every single-member lot at 0.5 strength used to contribute zero.
    const auto strength = [&](int64_t per) { return combat_mul_div(heads, mul_q(mul_q(per, wear), kit), 1); };
    int64_t defence = strength(type.defense_q16);
    if (gear) {
        // The mounted part of a body does not hold a line the way foot does.
        if (type.unit_class == MILITARY_CLASS_LINE) defence = mul_q(defence,
            MILITARY_Q16 + mul_q(kLineDefenceQ16 - MILITARY_Q16, MILITARY_Q16 - gear->mobile_share_q16));
        const int64_t battery = combat_mul_div(heads, gear->gun_share_q16, MILITARY_Q16);
        const int64_t attack = strength(type.attack_q16);
        force.guns.heads += battery;
        force.guns.attack = add_strength(force.guns.attack, mul_q(attack, gear->gun_attack_q16));
        force.guns.defence = add_strength(force.guns.defence, mul_q(defence, gear->gun_defense_q16));
        force.troops.heads += heads - battery;
        force.troops.attack = add_strength(force.troops.attack, mul_q(attack, gear->foot_attack_q16));
        force.troops.defence = add_strength(force.troops.defence, mul_q(defence, gear->foot_defense_q16));
        force.guns.siege = add_strength(force.guns.siege, combat_mul_div(heads, gear->siege_q16, 1));
        return;
    }
    auto &arm = type.unit_class == MILITARY_CLASS_ARTILLERY ? force.guns : force.troops;
    arm.heads += heads;
    arm.attack = add_strength(arm.attack, strength(type.attack_q16));
    if (type.unit_class == MILITARY_CLASS_LINE) defence = mul_q(defence, kLineDefenceQ16);
    arm.defence = add_strength(arm.defence, defence);
    arm.siege = add_strength(arm.siege, combat_mul_div(heads, type.fortification_ignore_q16, 1));
}

void add_lot(CombatForce &force, const MilitaryCore &core, size_t s, int32_t owner,
             const MilitaryGearEffect *gear = nullptr, bool pristine = false) {
    const auto &lots = core._lots;
    const int32_t unit = lots.unit_type[s];
    if (unit < 0 || (size_t)unit >= core.catalog().units.size()) return;
    add_heads(force, core, unit, lots.count[s], pristine ? MILITARY_Q16 : lots.condition_q16[s],
        lot_equip_factor_q16(core.catalog().units[(size_t)unit], lots.equip_quality_q8[s], lots.kit_q16[s],
            lots.partial_equipment[s]), owner, gear);
}

// One number for a body: the mean of what it can deal and what it can hold.
int64_t force_power(const CombatForce &force) {
    const int64_t total = add_strength(add_strength(force.troops.attack, force.troops.defence),
        add_strength(force.guns.attack, force.guns.defence));
    return (total / 2 + MILITARY_Q16 / 2) / MILITARY_Q16;
}

CombatForce army_force(const MilitaryCore &core, size_t army) {
    // Lot index walk: only the formation's own rows, never the whole table.
    CombatForce force;
    const MilitaryCorps *group = core.corps_of_army((int32_t)army);
    MilitaryGearEffect gear;
    const bool equipped = group && !group->mix.empty();
    if (equipped) gear = core.gear_effect((int32_t)army);
    military_for_each_lot(core, (uint8_t)MILITARY_LOT_ARMY, (int32_t)army, [&](int32_t i) {
        add_lot(force, core, (size_t)i, core._armies.owner_slot[army], equipped ? &gear : nullptr);
    });
    return force;
}

// Modifiers belong to one formation and its country; apply before summing.
void add_force(CombatForce &sum, const CombatForce &part, std::initializer_list<int64_t> attack,
               std::initializer_list<int64_t> defence) {
    for (auto arm : {&CombatForce::troops, &CombatForce::guns}) {
        auto row = part.*arm;
        for (auto factor : attack) row.attack = mul_q(row.attack, factor);
        for (auto factor : defence) row.defence = mul_q(row.defence, factor);
        auto &into = sum.*arm;
        into.heads += row.heads;
        into.attack = add_strength(into.attack, row.attack);
        into.defence = add_strength(into.defence, row.defence);
        into.siege = add_strength(into.siege, row.siege);
    }
}

int64_t local_defence(const MilitaryCore &core, const MilitaryWorldDigest &digest, int32_t cell) {
    int64_t population = 0;
    if ((size_t)cell < digest.cell_population.size()) population = digest.cell_population[(size_t)cell];
    if (population <= 0) return 0;
    const int32_t controller = effective_controller(core, digest, cell);
    int32_t era = 0;
    if (controller >= 0 && (size_t)controller < digest.country_era.size()) {
        era = digest.country_era[(size_t)controller];
    }
    int32_t best_defence_q16 = MILITARY_Q16;
    for (const MilitaryUnitType &type : core.catalog().units) {
        if (type.unit_class != (uint8_t)MILITARY_CLASS_LINE) continue;
        if (type.era_index > era) continue;
        if (type.defense_q16 > best_defence_q16) best_defence_q16 = type.defense_q16;
    }
    for (const MilitaryGear &gear : core.catalog().gear) {
        if (gear.slot != MILITARY_GEAR_WEAPON || gear.gun || gear.era > era) continue;
        if (gear.defense_q16 > best_defence_q16) best_defence_q16 = gear.defense_q16;
    }
    // Local resistance and deployed strength must use the same Q16 scale.
    const int64_t base = combat_mul_div(population, int64_t(kLocalDefenceBp) * MILITARY_Q16, 10000);
    // v5: 民兵训练与筑城科技此前对城防毫无影响（两个 stat 从未被读取）。
    // 现在按控制国的 MSTAT_MILITIA / MSTAT_FORTIFICATION 各乘一次；
    // 没有相关科技时 stat_q16 返回 1.0，行为与改造前一致。
    const int32_t militia_q16 =
        (controller >= 0) ? stat_q16(digest, controller, MSTAT_MILITIA) : MILITARY_Q16;
    const int32_t fort_stat_q16 =
        (controller >= 0) ? stat_q16(digest, controller, MSTAT_FORTIFICATION) : MILITARY_Q16;
    return mul_q(mul_q(mul_q(mul_q(base, best_defence_q16), fort_q16(core, cell)),
                       militia_q16),
                 fort_stat_q16);
}

// Deterministic gaussian sample (Box-Muller on two keyed uniforms).
int32_t gauss_q16(uint64_t seed, uint64_t key, int64_t day, int32_t sigma_q16) {
    const uint64_t r1 = rng(seed, key, day) >> 11;
    const uint64_t r2 = rng(seed, mix_key(key, 0x9e37u), day) >> 11;
    double u1 = (double)r1 / (double)(1ull << 53);
    const double u2 = (double)r2 / (double)(1ull << 53);
    if (u1 < 1e-12) u1 = 1e-12;
    const double radius = std::sqrt(-2.0 * simulation_math::log(u1));
    const double value = radius * simulation_math::cos(6.283185307179586 * u2);
    const double scaled = value * (double)sigma_q16;
    const double limit = 8.0 * (double)sigma_q16;
    if (scaled > limit) return (int32_t)limit;
    if (scaled < -limit) return (int32_t)-limit;
    return (int32_t)(scaled >= 0.0 ? scaled + 0.5 : scaled - 0.5);
}

// Channel-B unit rules (sec 17.1). Each rule is a closed integer kernel driven by
// country.military.rule.* parameters; there is no script evaluation.
struct RuleFactor {
    int64_t attack_q16 = MILITARY_Q16;
    int64_t defense_q16 = MILITARY_Q16;
    uint8_t no_auto_disengage = 0;
};

// Supply connectivity (sec 17.1 last_stand): cell reaches a stocked market of the
// same country within the supply radius (design 9.3; the nationwide
// nearest-market field is retired).
bool supply_connected(const MilitaryCore &core, const MilitaryWorldDigest &digest, int32_t slot,
                      int32_t cell) {
    return military_supply_connected(core, digest, slot, cell);
}
int32_t rule_param_q16(const MilitaryWorldDigest &digest, int32_t slot, MilitaryStatId id) {
    // Rule stats are additive with a 0 base (sec 16.1); a zero means "not taken".
    if (!has_stat(digest, slot, id)) return 0;
    const size_t idx = (size_t)slot * (size_t)digest.stat_count + (size_t)id;
    if (idx >= digest.country_stat_q16.size()) return 0;
    return digest.country_stat_q16[idx];
}

bool has_hostile_army_near(const MilitaryCore &core, const MilitaryWorldDigest &digest,
                           int32_t cell, int32_t slot) {
    const MilitaryTerrainInput &terrain = core.terrain();
    if ((size_t)cell * 6 + 5 >= terrain.neighbors.size()) return false;
    for (int32_t dir = 0; dir < 6; ++dir) {
        const int32_t next = terrain.neighbors[(size_t)(cell * 6 + dir)];
        if (next < 0) continue;
        for (int32_t other = core._cell_head[(size_t)next]; other >= 0;
             other = core._armies.next_in_cell[(size_t)other]) {
            if (!core._armies.active[(size_t)other]) continue;
            const int32_t owner = core._armies.owner_slot[(size_t)other];
            if (owner < 0 || owner == slot) continue;
            if (core.at_war(slot, owner)) return true;
        }
    }
    return false;
}

// Encirclement: how many of the 6 neighbours are ours (control or army).
int32_t friendly_neighbours(const MilitaryCore &core, const MilitaryWorldDigest &digest,
                            int32_t cell, int32_t slot) {
    const MilitaryTerrainInput &terrain = core.terrain();
    if ((size_t)cell * 6 + 5 >= terrain.neighbors.size()) return 0;
    int32_t count = 0;
    for (int32_t dir = 0; dir < 6; ++dir) {
        const int32_t next = terrain.neighbors[(size_t)(cell * 6 + dir)];
        if (next < 0) continue;
        if (effective_controller(core, digest, next) == slot) {
            ++count;
            continue;
        }
        for (int32_t other = core._cell_head[(size_t)next]; other >= 0;
             other = core._armies.next_in_cell[(size_t)other]) {
            if (!core._armies.active[(size_t)other]) continue;
            if (core._armies.owner_slot[(size_t)other] != slot) continue;
            ++count;
            break;
        }
    }
    return count;
}

// Mutual support: other friendly armies within distance 2 (capped at 3).
int32_t support_armies_near(const MilitaryCore &core, int32_t cell, int32_t slot,
                            int32_t self_army) {
    int32_t count = 0;
    for (int32_t other = 0; other < (int32_t)core._armies.active.size() && count < 3; ++other) {
        if (other == self_army) continue;
        if (!core._armies.active[(size_t)other]) continue;
        if (core._armies.owner_slot[(size_t)other] != slot) continue;
        if (core.cell_distance(core._armies.cell[(size_t)other], cell) > 2) continue;
        ++count;
    }
    return count;
}

// Evaluates the closed rule set for one army.
RuleFactor evaluate_rules(const MilitaryCore &core, const MilitaryWorldDigest &digest, int32_t army,
                          int32_t cell, int32_t target_cell, int32_t slot, bool defending,
                          bool cell_attacked, bool connected, int64_t engagement_start_day,
                          int64_t day) {
    RuleFactor factor;
    if (slot < 0) return factor;
    // mutual_support: 3% per supporting army (max 3), defence.
    const int32_t support = rule_param_q16(digest, slot, MSTAT_RULE_MUTUAL_SUPPORT);
    if (support > 0) {
        const int32_t count = support_armies_near(core, cell, slot, army);
        factor.defense_q16 += int64_t(support) * count;
    }
    // last_stand: cut off from supply, attack and defence, no auto-disengage.
    const int32_t last_stand = rule_param_q16(digest, slot, MSTAT_RULE_LAST_STAND);
    if (last_stand > 0 && !connected) {
        factor.attack_q16 += last_stand;
        factor.defense_q16 += last_stand;
        factor.no_auto_disengage = 1;
    }
    // blitz: fast unit inside the first 5 days of an engagement, attack.
    const int32_t blitz = rule_param_q16(digest, slot, MSTAT_RULE_BLITZ);
    if (blitz > 0 && defending == false && engagement_start_day >= 0 &&
        day - engagement_start_day < 5 && core._armies.cached_speed_q16[(size_t)army] >= 2 * MILITARY_Q16) {
        factor.attack_q16 += blitz;
    }
    // hold_the_line: HOLD stance while being attacked, defence.
    const int32_t hold = rule_param_q16(digest, slot, MSTAT_RULE_HOLD_THE_LINE);
    if (hold > 0 && defending && cell_attacked &&
        core._armies.stance[(size_t)army] == (uint8_t)MILITARY_STANCE_HOLD) {
        factor.defense_q16 += hold;
    }
    // encirclement: the attacked enemy cell has >= 4 friendly neighbours, attack.
    const int32_t encircle = rule_param_q16(digest, slot, MSTAT_RULE_ENCIRCLEMENT);
    if (encircle > 0 && !defending && target_cell >= 0) {
        if (friendly_neighbours(core, digest, target_cell, slot) >= 4) {
            factor.attack_q16 += encircle;
        }
    }
    // home_ground: fighting on own territory, attack and defence.
    const int32_t home = rule_param_q16(digest, slot, MSTAT_RULE_HOME_GROUND);
    if (home > 0 && (size_t)cell < digest.cell_owner_slot.size() &&
        digest.cell_owner_slot[(size_t)cell] == slot) {
        factor.attack_q16 += home;
        factor.defense_q16 += home;
    }
    return factor;
}

uint64_t edge_key(int32_t a, int32_t b) {
    const int32_t lo = std::min(a, b);
    const int32_t hi = std::max(a, b);
    return (uint64_t)(uint32_t)lo << 32 | (uint32_t)hi;
}

} // namespace

// ================================================================ war rows

bool MilitaryCore::truce_active(int32_t slot_a, int32_t slot_b, int64_t day) const {
    if (slot_a < 0 || slot_b < 0) return false;
    for (const MilitaryTruce &t : _truces) {
        if (t.until_day <= day) continue;
        if ((t.slot_a == slot_a && t.slot_b == slot_b) ||
            (t.slot_a == slot_b && t.slot_b == slot_a)) {
            return true;
        }
    }
    return false;
}

MilitaryWar *MilitaryCore::find_war(int32_t war_id) {
    for (MilitaryWar &w : _wars) {
        if (w.id == war_id) return &w;
    }
    return nullptr;
}

const MilitaryWar *MilitaryCore::find_war_const(int32_t war_id) const {
    for (const MilitaryWar &w : _wars) {
        if (w.id == war_id) return &w;
    }
    return nullptr;
}

int32_t MilitaryCore::next_war_id() {
    int32_t next = 1;
    for (const MilitaryWar &w : _wars) next = std::max(next, w.id + 1);
    return next;
}

// ============================================================ war commands

void MilitaryCore::apply_war_command(const MilitaryCommand &cmd, int64_t day) {
    switch (cmd.op) {
        case MCMD_WAR_SET_OBJECTIVE: {
            if (war_aim_error(cmd)) return;
            auto *war = find_war(int32_t(cmd.other));
            war->aims[cmd.country == war->attacker_handle ? 0 : 1] = {uint8_t(cmd.count), cmd.value};
            return;
        }
        case MCMD_WAR_DECLARE_FORCED:
        case MCMD_WAR_DECLARE: {
            const int32_t attacker = country_slot_for_handle(cmd.country);
            const int32_t defender = country_slot_for_handle(cmd.other);
            if (attacker < 0 || defender < 0 || attacker == defender) return;
            const auto refuse = [&](const char *reason) {
                if (!cmd.longs.empty()) _player_command_rejections.push_back(
                    {"military.war.declare", cmd.longs.front(), reason});
            };
            const auto eligible = war_eligibility(attacker, defender, day);
            // A forced declaration (rebellion) ignores treaties, not a running war or truce.
            if (eligible.barrier != DIPLO_WAR_ALLOWED &&
                (cmd.op == MCMD_WAR_DECLARE || eligible.barrier <= DIPLO_WAR_TRUCE))
                return refuse(eligible.reason());
            if (cmd.op == MCMD_WAR_DECLARE && !can_declare_with_force(attacker))
                return refuse("war_no_soldiers");
            if (const char *aim_error = war_aim_error(cmd)) return refuse(aim_error);
            MilitaryWar war;
            war.aims[0] = {uint8_t(cmd.count), cmd.value};
            war.id = next_war_id();
            war.attacker_slot = attacker;
            war.defender_slot = defender;
            war.attacker_handle = cmd.country;
            war.defender_handle = cmd.other;
            war.start_day = day;
            war.active = 1;
            war.coalition_id = next_coalition_id();
            war.lead_war_id = war.id;
            war.join_reason = (cmd.op == MCMD_WAR_DECLARE_FORCED)
                                  ? WAR_JOIN_FORCED_REBELLION
                                  : WAR_JOIN_DIRECT;
            const int32_t lead_id = war.id;
            const uint64_t coalition_id = war.coalition_id;
            _wars.push_back(war);
            // Populate all border & army contact front edges immediately so front lines appear on day 0.
            if (_terrain.cell_count > 0 && !_last_digest.cell_owner_slot.empty()) {
                std::vector<int32_t> border_cells;
                for (int32_t cell = 0; cell < _terrain.cell_count; ++cell) {
                    const int32_t eff = effective_controller(*this, _last_digest, cell);
                    if (eff == attacker || eff == defender) border_cells.push_back(cell);
                }
                for (size_t s = 0; s < _armies.active.size(); ++s) {
                    if (!_armies.active[s] || _armies.cached_headcount[s] <= 0) continue;
                    const int32_t o = _armies.owner_slot[s];
                    if ((o == attacker || o == defender) && _armies.cell[s] >= 0) {
                        const int32_t c = _armies.cell[s];
                        border_cells.push_back(c);
                        for (size_t e = size_t(c) * 6; e < size_t(c + 1) * 6 && e < _terrain.neighbors.size(); ++e)
                            if (_terrain.neighbors[e] >= 0) border_cells.push_back(_terrain.neighbors[e]);
                    }
                }
                if (!border_cells.empty()) update_front_cells(border_cells);
            }
            MilitaryEvent event;
            event.day = day;
            event.type = MILITARY_EVENT_WAR_DECLARED;
            event.war_id = lead_id;
            event.payload_schema = 20;
            event.cell = -1;
            event.i0 = (uint64_t)(uint32_t)attacker;
            event.i1 = (uint64_t)(uint32_t)defender;
            event.i2 = (uint64_t)(uint32_t)lead_id;
            event.i3 = military_war_reason(war.join_reason, lead_id);
            push_event(event);
            // Route-A alliance call-to-arms (skips mutual allies; writes shared coalition_id for Route B).
            on_war_declared_diplomacy(attacker, defender, lead_id, coalition_id, day);
            return;
        }
        case MCMD_PEACE_PROPOSE:
        case MCMD_PEACE_RESPOND: {
            if (peace_command_error(cmd)) return;
            MilitaryWar *war = find_war((int32_t)cmd.other);
            if (war == nullptr || !war->active) return;
            const int32_t proposer = country_slot_for_handle(cmd.country);
            if (proposer < 0) return;
            if (proposer != war->attacker_slot && proposer != war->defender_slot) return;
            const int64_t last_rejected = proposer == war->attacker_slot
                                              ? war->last_rejected_offer_day_a
                                              : war->last_rejected_offer_day_b;
            if (day - last_rejected < 30) return;
            MilitaryPeaceEvaluation evaluation;
            if (cmd.op == MCMD_PEACE_PROPOSE) {
                const std::vector<int32_t> ints = cmd.ints;
                const std::vector<int64_t> longs = cmd.longs;
                const int32_t receiver =
                    proposer == war->attacker_slot ? war->defender_slot : war->attacker_slot;
                // Never let an AI unilaterally force-sign/annex a human player
                // country without explicit consent: the terms travel with an
                // envoy and are signed only by the player's answer.
                const bool proposer_is_ai =
                    (size_t)proposer < _ai_country.size() && _ai_country[(size_t)proposer] != 0;
                const bool receiver_is_human =
                    receiver >= 0 &&
                    ((size_t)receiver >= _ai_country.size() || _ai_country[(size_t)receiver] == 0);
                if (proposer_is_ai && receiver_is_human) {
                    DiplomacyProposal offer;
                    offer.kind = DIPLO_PROPOSE_PEACE;
                    offer.from_handle = cmd.country;
                    offer.to_handle = country_handle_for_slot(receiver);
                    offer.war_id = war->id;
                    offer.ints = ints;
                    offer.longs = longs;
                    send_proposal(std::move(offer), day);
                    return;
                }
                // A counterproposal supersedes any standing enemy peace offer for this war.
                const auto standing = std::find_if(_diplo_proposals.begin(), _diplo_proposals.end(),
                    [&](const DiplomacyProposal &row) {
                        return row.kind == DIPLO_PROPOSE_PEACE && row.war_id == war->id &&
                               row.to_handle == cmd.country;
                    });
                if (standing != _diplo_proposals.end()) {
                    const int32_t enemy_slot = country_slot_for_handle(standing->from_handle);
                    if (enemy_slot == war->attacker_slot) war->last_rejected_offer_day_a = day;
                    else if (enemy_slot == war->defender_slot) war->last_rejected_offer_day_b = day;
                    _diplo_proposals.erase(standing);
                    ++_diplomacy_revision;
                }
                evaluation = evaluate_peace(war->id, cmd.country, ints, longs);
                if (!evaluation.valid) return;
                if (evaluation.price_q16 > evaluation.willing_q16) {
                    if (proposer == war->attacker_slot) {
                        war->last_rejected_offer_day_a = day;
                    } else {
                        war->last_rejected_offer_day_b = day;
                    }
                    note_diplomacy(DIPLO_NOTE_PEACE_REFUSED, country_handle_for_slot(receiver), cmd.country, 0, war->id, day);
                    return;
                }
                execute_treaty(*war, ints, longs, proposer, day, _war_intents);
                return;
            }
            // Respond: the peer's standing offer is accepted/rejected.
            const std::vector<int32_t> ints = cmd.ints;
            const std::vector<int64_t> longs = cmd.longs;
            if (cmd.count <= 0) {
                if (proposer == war->attacker_slot) {
                    war->last_rejected_offer_day_a = day;
                } else {
                    war->last_rejected_offer_day_b = day;
                }
                return;
            }
            execute_treaty(*war, ints, longs, proposer, day, _war_intents);
            return;
        }
        default:
            return;
    }
}

// ============================================================ engagements

namespace {
// Frontage W = frontage(era) * terrain width * frontage stat (sec 11.4).
int64_t front_width(const MilitaryCore &core, const MilitaryWorldDigest &digest, int32_t attacker, int32_t cell) {
    const int32_t era = attacker >= 0 && size_t(attacker) < digest.country_era.size() ? digest.country_era[size_t(attacker)] : 0;
    const int64_t open_ground = int64_t(core.catalog().frontage[size_t(clamp64(era, 0, 10))]) * MILITARY_Q16;
    return std::max<int64_t>(1, mul_q(mul_q(open_ground, terrain_width_q16(core, cell)),
        stat_q16(digest, attacker, MSTAT_FRONTAGE)) / MILITARY_Q16);
}

struct EdgeBattle {
    int64_t attack = 0, defence = 0; // what decides the ground
    int64_t strike = 0, counter = 0; // what kills
    int64_t terrain_q16 = MILITARY_Q16, fort_q16 = MILITARY_Q16;
    bool river = false, first_month = false;
    int64_t total() const { return std::max<int64_t>(1, attack + defence); }
};

// One edge for one day. The settlement and every forecast call this.
EdgeBattle measure_edge(const MilitaryCore &core, const MilitaryWorldDigest &digest, int32_t from, int32_t cell,
                        int64_t war_start, const CombatForce::Arm &column, const CombatForce::Arm &line,
                        int64_t local, int32_t directions) {
    EdgeBattle edge;
    edge.attack = column.attack;
    if (directions > 1) {
        const int32_t flank = std::min(kFlankBonusQ16 * (directions - 1), kFlankBonusCapQ16);
        edge.attack = add_strength(edge.attack, mul_q(edge.attack, flank));
    }
    // T_b = terrain_def * fort^(1-ignore) * river defence bonus.
    edge.terrain_q16 = terrain_def_q16(core, cell);
    edge.fort_q16 = fort_q16(core, cell);
    if (const int32_t ignore = siege_ignore_q16(column))
        edge.fort_q16 = MILITARY_Q16 + mul_q(edge.fort_q16 - MILITARY_Q16, MILITARY_Q16 - ignore);
    int64_t shelter = mul_q(edge.terrain_q16, edge.fort_q16);
    const auto &river = core.terrain().has_river;
    edge.river = size_t(cell) < river.size() && size_t(from) < river.size() && river[size_t(cell)] && !river[size_t(from)];
    if (edge.river) shelter = mul_q(shelter, 115 * MILITARY_Q16 / 100); // attacking across a river
    edge.first_month = digest.day - war_start < kDefenderBonusDays;
    if (edge.first_month) shelter = add_strength(shelter, kDefenderBonusQ16);
    edge.strike = edge.attack / 2;
    edge.counter = line.attack / 2;
    edge.defence = add_strength(mul_q(line.defence, shelter), local);
    // Normalize both sides together only when their sum would overflow.
    // Clamping the denominator alone would inflate both exposure ratios.
    if (edge.attack > INT64_MAX - edge.defence) {
        edge.attack /= 2;
        edge.defence /= 2;
    }
    return edge;
}
} // namespace

#include "military_core_war_section_engagements.inc"
#include "military_core_war_section_front_clash.inc"
#include "military_core_war_section_assessment.inc"

// ================================================================ capture

#include "military_core_war_section_occupation.inc"
#include "military_core_war_section_strength.inc"

// ============================================================== war score

void MilitaryCore::with_war_score(int32_t war_id, int32_t delta_q16) {
    MilitaryWar *war = find_war(war_id);
    if (war == nullptr) return;
    war->archived_battle_q16 = (int32_t)clamp64((int64_t)war->archived_battle_q16 + delta_q16, -40 * MILITARY_Q16, 40 * MILITARY_Q16);
    int64_t total = (int64_t)war->score_battle_q16 + delta_q16;
    war->score_battle_q16 = (int32_t)clamp64(total, -40 * MILITARY_Q16, 40 * MILITARY_Q16);
}

void MilitaryCore::record_battle(int64_t day, int32_t cell, int32_t war_id, int32_t winner,
                                 int32_t loser, int64_t winner_losses, int64_t loser_losses,
                                 int32_t score_gain_q16) {
    MilitaryBattleLogRow row;
    row.day = day;
    row.cell = cell;
    row.war_id = war_id;
    row.winner_slot = winner;
    row.loser_slot = loser;
    row.winner_losses = winner_losses;
    row.loser_losses = loser_losses;
    row.score_gain_q16 = score_gain_q16;
    _battle_log.push_back(row);
    if ((int32_t)_battle_log.size() > MILITARY_BATTLE_LOG_CAPACITY) {
        _battle_log.erase(_battle_log.begin());
    }
    if (MilitaryWar *war = find_war(war_id)) {
        if (winner == war->attacker_slot) {
            war->attacker_losses += winner_losses;
            war->defender_losses += loser_losses;
        } else {
            war->defender_losses += winner_losses;
            war->attacker_losses += loser_losses;
        }
    }
}

int64_t MilitaryCore::war_score(int32_t war_id, int32_t slot) const {
    const MilitaryWar *war = find_war_const(war_id);
    if (war == nullptr || slot < 0) return 0;
    return slot == war->attacker_slot ? war->score_q16() : -war->score_q16();
}

int64_t MilitaryCore::cell_value_q16(int32_t cell) const {
    if (cell < 0 || cell >= _terrain.cell_count) return 0;
    int64_t value = 0;
    if ((size_t)cell < _terrain.settlement_tier.size()) {
        switch (_terrain.settlement_tier[(size_t)cell]) {
            case 1: value += 20; break;
            case 2: value += 80; break;
            case 3: value += 200; break;
            case 4: value += 400; break;
            default: break;
        }
    }
    if (value <= 0) value = 10;
    return value * MILITARY_Q16;
}

int64_t MilitaryCore::annual_revenue_q16(int32_t slot) const {
    if (slot < 0 || (size_t)slot >= _country_annual_revenue.size()) return 0;
    return _country_annual_revenue[(size_t)slot];
}

int64_t MilitaryCore::country_power(int32_t slot) const {
    int64_t power = 0;
    for (size_t i = 0; i < _lots.active.size(); ++i) {
        if (!_lots.active[i]) continue;
        if (slot >= 0 && _lots.country_slot[i] != slot) continue;
        power += _lots.count[i];
    }
    return power;
}

int64_t MilitaryCore::land_value_q16(int32_t slot) const {
    int64_t total = 0;
    for (int32_t cell = 0; cell < _terrain.cell_count; ++cell)
        if (owner_of_cell(_last_digest, cell) == slot) total += cell_value_q16(cell);
    return total;
}

// A whole country is worth 100 points, a cell its share of that. The seat of
// government counts double, but no list of cells costs more than the country.
int64_t MilitaryCore::cession_price_q16(int32_t cell, int32_t owner, int64_t land) const {
    const bool capital = size_t(owner) < _last_digest.country_capital_cell.size() &&
        _last_digest.country_capital_cell[size_t(owner)] == cell;
    const int64_t share = mul_div(cell_value_q16(cell), (capital ? 200 : 100) * int64_t(MILITARY_Q16), std::max<int64_t>(land, 1));
    return std::max<int64_t>(2 * MILITARY_Q16, share);
}

#include "military_core_war_section_fronts.inc"
#include "military_core_war_section_front_skirmish.inc"

// ============================================================ area tasks

#include "military_core_war_section_area_missions.inc"

// ============================================================ reparations

#include "military_core_war_section_peace_and_reparations.inc"

} // namespace pk
