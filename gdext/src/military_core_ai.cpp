// military_core_ai.cpp - country military AI agenda (design sec 20, owner: A3).
//
// The AI is a player-equivalent command producer: apart from construction
// intents handed directly to Economy for D+1, every decision becomes a
// MilitaryCommand pushed through MilitaryCore::submit() with effective day
// D+1, tagged with MILITARY_PRODUCER_ID in the high 32 bits of `sequence`
// (MilitaryCommand has no producer field; the tag also orders AI commands after
// same-day player commands, deterministically). The AI never mutates Military
// state directly except its own schedule (_ai_next_decision_day).
//
// Schedule: each AI slot has a MAIN decision on days where (day + slot) % 30 == 0
// (staggered by slot). A main decision runs the whole agenda:
//   1. BUDGET force target = 8% (peace) / 20% (alert: an adjacent country is
//      >= 2x stronger) / 40% (war) of annual revenue, per day.
//   2. Unit configuration: best 3 unlocked non-artillery units by
//      (attack + defense) / equipment value, weighted 50/30/20, plus 10%
//      artillery when one is unlocked.
//   3. state.build barracks in the most populous owned+controlled cells while
//      posts (+ posts under construction / pending) < min(target, population cap).
//   4. War: size corps from the national trained roster, dispatch unassigned
//      corps to uncovered fronts and issue standing orders through D+1.
//   5. Peace: annex (sole occupier of everything) / cede (occupied enemy cells)
//      / white peace when losing or the war is long, priced with evaluate_peace
//      and only proposed when price <= willing (the core applies the same rule
//      to incoming offers, so "accept when willing >= price" is automatic).
//   6. Declare war (180 days since our last declaration) on the neighbour with
//      the highest war_desire: strength, enmity and prize against its allies
//      and our own strain. Otherwise take one diplomatic step
//      (military_core_ai_diplomacy.cpp).
//   7. Peace-time cleanup: idle armies on own cells are stationed back.
// A follow-up after a declaration or corps creation waits for committed ids.
//
// All arithmetic is integer; iteration orders are slot / cell / war-id order.

#include "military_core.h"
#include "military_core_internal.h"

#include <algorithm>
#include <cstdint>
#include <string>
#include <utility>
#include <vector>

namespace pk {

namespace {

using namespace mil;

constexpr int64_t kAiPeriodDays = 30;
constexpr int64_t kWarCooldownDays = 180;
constexpr int32_t kBudgetPeaceBp = 800;
constexpr int32_t kBudgetBorderBp = 1600;
constexpr int32_t kBudgetAlertBp = 2500;
constexpr int32_t kBudgetWarBp = 4000;
constexpr int32_t kPopCapPeaceBp = 500;      // soldiers <= 5% of population in peace
constexpr int32_t kPopCapWarBp = 1000;       // <= 10% at war
constexpr int32_t kMaxBuildsPerDecision = 2;
constexpr size_t kMaxCorpsPerCountry = 8;
constexpr int64_t kPeaceCedeMinDays = 120;
constexpr int64_t kPeaceWhiteLongDays = 2 * 365;
constexpr int64_t kPeaceWhiteLosingDays = 90;
constexpr int32_t kMaxCedeTerms = 16;
constexpr int32_t kArtilleryShareBp = 1000;
constexpr int64_t kEquipmentUnavailable = 0x3fffffffffffffffll;

struct AiScratch {
    int32_t cap = 0;
    std::vector<int32_t> eff;          // effective controller per cell
    std::vector<int32_t> ctrl_off;     // CSR by effective controller (cap + 1)
    std::vector<int32_t> ctrl_cells;
    std::vector<int32_t> fill;
    std::vector<int64_t> owned_pop;
    std::vector<int64_t> owned_cells;
    std::vector<int64_t> strength;
    std::map<std::pair<int32_t, int32_t>, int64_t> seen;
    int64_t estimate(int32_t us, int32_t them) const {
        const auto entry = seen.find({us, them});
        return entry == seen.end() ? 0 : entry->second;
    }
    std::vector<uint8_t> adjacent;     // owner-based, cap * cap
    std::vector<std::array<int64_t, 6>> category_price;
    std::vector<std::pair<int64_t, int32_t>> ranked;
};

AiScratch &ai_scratch() {
    static thread_local AiScratch s;
    return s;
}

int64_t next_main_day(int64_t after_day, int32_t slot) {
    int64_t d = after_day + 1;
    if (d < 0) d = 0;
    const int64_t r = (d + slot) % kAiPeriodDays;
    if (r != 0) d += kAiPeriodDays - r;
    return d;
}

bool ai_submit(MilitaryCore &core, uint64_t handle, MilitaryCommand cmd) {
    return core.submit_ai(handle, std::move(cmd));
}

int32_t owner_at(const MilitaryWorldDigest &d, int32_t cell) {
    return (cell >= 0 && (size_t)cell < d.cell_owner_slot.size()) ? d.cell_owner_slot[(size_t)cell] : -1;
}

// One O(cells + lots) pass shared by every AI slot due today.
void build_scratch(const MilitaryCore &core, const MilitaryWorldDigest &digest, AiScratch &s) {
    const int32_t cells = core._terrain.cell_count;
    int32_t cap = std::max<int32_t>(digest.country_capacity, (int32_t)core._policies.size());
    if (cap < 0) cap = 0;
    s.cap = cap;
    s.eff.assign((size_t)std::max(0, cells), -1);
    s.ctrl_off.assign((size_t)cap + 1, 0);
    s.owned_pop.assign((size_t)cap, 0);
    s.owned_cells.assign((size_t)cap, 0);
    s.strength.assign((size_t)cap, 0);
    s.seen.clear();
    s.adjacent.assign((size_t)cap * (size_t)cap, 0);
    for (int32_t c = 0; c < cells; ++c) {
        const int32_t owner = owner_at(digest, c);
        const int32_t ctrl = core.controller_of(c);
        const int32_t e = ctrl >= 0 ? ctrl : owner;
        s.eff[(size_t)c] = e;
        if (e >= 0 && e < cap) ++s.ctrl_off[(size_t)e + 1];
        if (owner >= 0 && owner < cap) {
            ++s.owned_cells[(size_t)owner];
            if ((size_t)c < digest.cell_population.size()) s.owned_pop[(size_t)owner] += digest.cell_population[(size_t)c];
            const int32_t base = c * 6;
            for (int32_t dir = 0; dir < 6; ++dir) {
                const int32_t nb = core._terrain.neighbors[(size_t)(base + dir)];
                if (nb < 0) continue;
                const int32_t other = owner_at(digest, nb);
                if (other < 0 || other == owner || other >= cap) continue;
                s.adjacent[(size_t)owner * (size_t)cap + (size_t)other] = 1;
            }
        }
    }
    for (int32_t i = 0; i < cap; ++i) s.ctrl_off[(size_t)i + 1] += s.ctrl_off[(size_t)i];
    s.ctrl_cells.assign((size_t)s.ctrl_off[(size_t)cap], -1);
    s.fill.assign(s.ctrl_off.begin(), s.ctrl_off.end() - 1);
    for (int32_t c = 0; c < cells; ++c) {
        const int32_t e = s.eff[(size_t)c];
        if (e < 0 || e >= cap) continue;
        s.ctrl_cells[(size_t)s.fill[(size_t)e]++] = c;   // ascending cell order
    }
    // Strength = sum heads * (attack + defense) / 2 (militia scaled by era).
    const MilitaryLotStore &lots = core._lots;
    for (size_t i = 0; i < lots.active.size(); ++i) {
        if (!lots.active[i] || lots.count[i] <= 0) continue;
        const int32_t slot = lots.country_slot[i];
        const int32_t unit = lots.unit_type[i];
        if (slot < 0 || slot >= cap) continue;
        if (unit < 0 || (size_t)unit >= core._catalog.units.size()) continue;
        const MilitaryUnitType &u = core._catalog.units[(size_t)unit];
        int64_t ad = (int64_t)u.attack_q16 + (int64_t)u.defense_q16;
        if (unit == core._catalog.militia_unit) ad = mul_div(ad, era_factor_militia_q16(core.militia_era(slot)), MILITARY_Q16);
        const int64_t power = mul_div(lots.count[i], ad, 2 * (int64_t)MILITARY_Q16);
        s.strength[slot] += power;
        // No national intelligence feed exists. Count only direct sightings
        // next to controlled land, once per observer even at a corner.
        int32_t cell = lots.location[i];
        if (lots.location_kind[i] == MILITARY_LOT_ARMY) {
            if (size_t(cell) >= core._armies.cell.size() || !core._armies.active[cell]) continue;
            cell = core._armies.cell[cell];
        } else if (lots.location_kind[i] != MILITARY_LOT_GARRISON) continue;
        if (size_t(cell) >= s.eff.size()) continue;
        std::array<int32_t, 6> observers{};
        size_t n = 0;
        for (size_t dir = 0; dir < 6; ++dir) {
            const int32_t neighbor = core._terrain.neighbors[size_t(cell) * 6 + dir];
            if (size_t(neighbor) >= s.eff.size()) continue;
            const int32_t us = s.eff[neighbor];
            if (us < 0 || us == slot || std::find(observers.begin(), observers.begin() + n, us) != observers.begin() + n) continue;
            observers[n++] = us;
            s.seen[{us, slot}] += power;
        }
    }
    // Cheapest market price for every (category, minimum quality) threshold.
    const size_t ncat = core._catalog.categories.size();
    s.category_price.resize(ncat * size_t(cap));
    for (auto &prices : s.category_price) prices.fill(-1);
    for (size_t row = 0; row < digest.market_cell.size(); ++row) {
        const auto owner = owner_at(digest, digest.market_cell[row]);
        if (owner < 0 || owner >= cap || s.eff[digest.market_cell[row]] != owner) continue;
        const int32_t good = row < digest.market_good.size() ? digest.market_good[row] : -1;
        const int64_t price = row < digest.market_price.size() ? digest.market_price[row] : 0;
        if (good < 0 || price <= 0) continue;
        for (size_t k = 0; k < ncat; ++k) {
            const MilitaryEquipCategory &category = core._catalog.categories[k];
            for (size_t g = 0; g < category.good_ids.size(); ++g) {
                if (category.good_ids[g] != good) continue;
                const int32_t quality = g < category.good_quality.size()
                    ? clamp32(category.good_quality[g], 1, 5) : 1;
                for (int32_t minimum = 1; minimum <= quality; ++minimum) {
                    int64_t &best = s.category_price[size_t(owner) * ncat + k][(size_t)minimum];
                    if (best < 0 || price < best) best = price;
                }
                break;
            }
        }
    }
}

// Equipment value of 100 heads in MONEY_SCALE (floor 1 money so equipment-free
// units still rank by raw power).
int64_t equipment_value(const MilitaryCore &core, const AiScratch &s, const MilitaryUnitType &u, int slot) {
    int64_t value = MILITARY_MONEY_SCALE;
    for (int32_t k = 0; k < u.slot_count && k < MILITARY_MAX_EQUIP_SLOTS; ++k) {
        const int32_t cat = u.slot_category[(size_t)k];
        if (size_t(cat) >= core._catalog.categories.size()) continue;
        const auto &prices = s.category_price[size_t(slot) * core._catalog.categories.size() + cat];
        const int64_t qty = u.slot_qty_per_100[(size_t)k];
        if (qty <= 0) continue;
        const int32_t minimum = clamp32((int32_t)u.slot_min_quality[(size_t)k], 1, 5);
        int64_t unit_price = prices[(size_t)minimum];
        if (unit_price <= 0 && u.slot_core[(size_t)k] == 0)
            unit_price = prices[1];
        if (unit_price <= 0) {
            if (u.slot_core[(size_t)k] != 0) return kEquipmentUnavailable;
            unit_price = MILITARY_MONEY_SCALE;
        }
        const int64_t v = mul_div(qty, unit_price, MILITARY_GOODS_SCALE);
        value += v;
    }
    return value;
}

// Strategic choices read the same dated facts a player can inspect. Never use
// the publication-only supply breakdown: a cold restore does not contain it.
bool ration_pressure(const MilitaryFront &line, int side, int64_t day) {
    int observed = 0, short_days = 0;
    for (auto it = line.journal.rbegin(); it != line.journal.rend() && it->day > day - 7; ++it) {
        const auto &sample = it->side[side];
        if (sample.heads <= 0 || sample.ration < 0) continue;
        ++observed;
        if (sample.ration < MILITARY_Q16 * 3 / 4) ++short_days;
    }
    return short_days >= 3 && short_days * 2 >= observed;
}

struct WarEconomy {
    int tier = 0, reserve = 1, transport = 2;
    bool austerity = false, shortage = false;
};

WarEconomy decide_logistics(MilitaryCore &core, const MilitaryWorldDigest &d, int slot,
                            uint64_t handle, bool fighting) {
    const auto &policy = core._policies[slot];
    const int64_t revenue = size_t(slot) < d.country_annual_revenue.size() ? d.country_annual_revenue[slot] : 0;
    const int64_t cash = size_t(slot) < d.country_cash.size() ? d.country_cash[slot] : 0;
    WarEconomy plan;
    plan.austerity = revenue <= 0 || cash <= 0 || policy.pay_ratio_30_q16 < MILITARY_Q16 * 3 / 4;
    int active = 0;
    for (const auto &line : core._fronts) {
        if (line.last_contact != core.last_day()) continue;
        const auto *war = core.find_war_const(line.war);
        if (!war || !war->active || (war->attacker_handle != handle && war->defender_handle != handle)) continue;
        ++active;
        plan.shortage |= ration_pressure(line, war->attacker_handle == handle ? 0 : 1, core.last_day());
    }
    if (plan.austerity) {
        plan.reserve = 0;
        plan.transport = 1;
    } else if (fighting && active) {
        plan.transport = plan.shortage || active > 1 ? 3 : 2;
        if (!plan.shortage) {
            plan.tier = active > 1 && cash >= revenue / 4 ? 2 : 1;
            plan.reserve = 2;
        }
    }
    auto set = [&](uint16_t op, int current, int next) {
        if (current == next) return;
        MilitaryCommand cmd;
        cmd.op = op; cmd.count = next;
        ai_submit(core, handle, std::move(cmd));
    };
    set(MCMD_SET_MOBILIZATION, policy.mobilization, plan.tier);
    set(MCMD_POLICY_SET_RESERVE, policy.reserve_policy, plan.reserve);
    set(MCMD_POLICY_SET_TRANSPORT, policy.transport_policy, plan.transport);
    return plan;
}

#include "military_core_ai_local_muster.inc"

int64_t decide_budget(MilitaryCore &core, const MilitaryWorldDigest &digest, const AiScratch &s,
                   int32_t slot, uint64_t handle, bool at_war_any, WarEconomy plan) {
    const int64_t own = s.strength[(size_t)slot];
    bool has_border = false;
    bool alert = false;
    for (int32_t b = 0; b < s.cap; ++b) {
        if (!s.adjacent[(size_t)slot * (size_t)s.cap + (size_t)b]) continue;
        has_border = true;
        if (s.estimate(slot, b) / 2 >= std::max<int64_t>(own, 1)) alert = true;
    }
    int32_t bp = at_war_any ? kBudgetWarBp : (alert ? kBudgetAlertBp : (has_border ? kBudgetBorderBp : kBudgetPeaceBp));
    if (plan.austerity) bp = std::min(bp, kBudgetAlertBp);
    // The target is the standing budget. Do not multiply the wartime ceiling
    // by the mobilization factor a second time.
    const auto &bands = core._catalog.mobilization_bp;
    size_t band = 0;
    while (band + 5 < bands.size() && bands[band + 5] <= core.militia_era(slot)) band += 5;
    bp = int32_t(mul_div(bp, 10000, bands[band + 1 + plan.tier]));
    const int64_t revenue = (size_t)slot < digest.country_annual_revenue.size()
                                ? digest.country_annual_revenue[(size_t)slot]
                                : 0;
    if (revenue <= 0) return 0;
    const int64_t daily = mul_div(revenue, bp, 10000 * 365);
    if (daily <= 0) return 0;
    const MilitaryCountryPolicy &p = core._policies[(size_t)slot];
    if (!p.auto_discharge) {   // AI sheds surplus soldiers when the budget falls after a war
        MilitaryCommand ad;
        ad.op = MCMD_FORCE_SET_AUTO_DISCHARGE;
        ad.count = 1;
        ai_submit(core, handle, std::move(ad));
    }
    const int64_t diff = p.target_value > daily ? p.target_value - daily : daily - p.target_value;
    if (p.target_mode == 1 && diff <= daily / 50) return p.target_value;   // within 2%
    MilitaryCommand cmd;
    cmd.op = MCMD_FORCE_SET_TARGET;
    cmd.count = 1;
    cmd.value = daily;
    return ai_submit(core, handle, std::move(cmd)) ? daily : 0;
}

void decide_config(MilitaryCore &core, const MilitaryWorldDigest &digest, AiScratch &s, int32_t slot,
                   uint64_t handle) {
    const MilitaryCatalog &c = core._catalog;
    const int32_t units = (int32_t)c.units.size();
    s.ranked.clear();
    int32_t best_art = -1;
    int64_t best_art_score = -1;
    for (int32_t u = 0; u < units; ++u) {
        if (u == c.militia_unit) continue;
        const MilitaryUnitType &t = c.units[(size_t)u];
        if (!unlocked(digest, slot, t.unlock_bit)) continue;
        const int64_t power = (int64_t)t.attack_q16 + (int64_t)t.defense_q16;
        const int64_t equipment = equipment_value(core, s, t, slot);
        if (equipment >= kEquipmentUnavailable) continue;
        const int64_t score = mul_div(power, (int64_t)1 << 24, std::max<int64_t>(1, equipment));
        if (t.unit_class == (uint8_t)MILITARY_CLASS_ARTILLERY) {
            if (score > best_art_score) {
                best_art_score = score;
                best_art = u;
            }
            continue;
        }
        s.ranked.push_back({score, u});
    }
    std::sort(s.ranked.begin(), s.ranked.end(), [](const std::pair<int64_t, int32_t> &a,
                                                   const std::pair<int64_t, int32_t> &b) {
        if (a.first != b.first) return a.first > b.first;
        return a.second < b.second;
    });
    if (s.ranked.size() > 3) s.ranked.resize(3);
    if (s.ranked.empty() && best_art < 0) return;
    std::vector<int32_t> want((size_t)units, 0);
    const int32_t art = best_art >= 0 ? kArtilleryShareBp : 0;
    const int32_t rest = s.ranked.empty() ? 0 : 10000 - art;
    static const int32_t kW[3][3] = {{100, 0, 0}, {60, 40, 0}, {50, 30, 20}};
    if (!s.ranked.empty()) {
        const size_t k = s.ranked.size() - 1;
        int32_t assigned = 0;
        for (size_t i = 0; i < s.ranked.size(); ++i) {
            const int32_t bp = rest * kW[k][i] / 100;
            want[(size_t)s.ranked[i].second] = bp;
            assigned += bp;
        }
        want[(size_t)s.ranked[0].second] += rest - assigned;
    }
    if (best_art >= 0) want[(size_t)best_art] += s.ranked.empty() ? kArtilleryShareBp : art;
    const MilitaryCountryPolicy &p = core._policies[(size_t)slot];
    bool same = true;
    for (int32_t u = 0; u < units; ++u) {
        const int32_t cur = (size_t)u < p.config_share_bp.size() ? p.config_share_bp[(size_t)u] : 0;
        if (cur != want[(size_t)u]) {
            same = false;
            break;
        }
    }
    if (same) return;
    MilitaryCommand cmd;
    cmd.op = MCMD_CONFIG_SET;
    for (int32_t u = 0; u < units; ++u) {
        if (want[(size_t)u] <= 0) continue;
        cmd.ints.push_back(u);
        cmd.ints.push_back(want[(size_t)u]);
    }
    ai_submit(core, handle, std::move(cmd));
}

void decide_barracks(MilitaryCore &core, const MilitaryWorldDigest &digest, const AiScratch &s, int32_t slot,
                     uint64_t handle, bool at_war_any, std::vector<MilitaryIntent> &intents) {
    const MilitaryCatalog &c = core._catalog;
    int32_t building = -1;
    for (size_t b = 0; b < c.state_buildings.size(); ++b) {
        const MilitaryStateBuilding &sb = c.state_buildings[b];
        if (sb.role != (uint8_t)MILITARY_STATE_BARRACKS || sb.capacity <= 0) continue;
        if (!unlocked(digest, slot, sb.unlock_bit)) continue;
        if (building < 0 || sb.capacity > c.state_buildings[(size_t)building].capacity) building = (int32_t)b;
    }
    if (building < 0) return;
    const int64_t capacity = c.state_buildings[(size_t)building].capacity;
    const int64_t day = core._last_day;
    int64_t posts = 0;
    for (const MilitaryCellState &st : core._cell_states) {
        if (owner_at(digest, st.cell) != slot) continue;
        posts += core.posts_for_cell(st.cell, slot);
        for (int32_t k = 0; k < 3; ++k) {
            const int32_t bi = st.construction_building[k];
            if (bi < 0 || (size_t)bi >= c.state_buildings.size()) continue;
            if (st.construction_done_day[k] < day) continue;
            const MilitaryStateBuilding &sb = c.state_buildings[(size_t)bi];
            if (sb.role == (uint8_t)MILITARY_STATE_BARRACKS) posts += sb.capacity;
        }
    }
    for (const MilitaryCommand &pc : core._pending) {
        if (pc.op != MCMD_STATE_BUILD || pc.country != handle) continue;
        if (pc.unit_to >= 0 && (size_t)pc.unit_to < c.state_buildings.size() &&
            c.state_buildings[(size_t)pc.unit_to].role == (uint8_t)MILITARY_STATE_BARRACKS) {
            posts += c.state_buildings[(size_t)pc.unit_to].capacity;
        }
    }
    const int64_t target = core._policies[(size_t)slot].effective_target;
    const int64_t raw_pop_cap = mul_div(s.owned_pop[(size_t)slot], at_war_any ? kPopCapWarBp : kPopCapPeaceBp, 10000);
    const int64_t pop_cap = s.owned_pop[(size_t)slot] >= 40 ? std::max<int64_t>(raw_pop_cap, 3) : raw_pop_cap;
    const int64_t want = std::min(target, pop_cap);
    if (posts >= want) return;
    int64_t builds = ceil_div_pos(want - posts, capacity);
    if (builds > kMaxBuildsPerDecision) builds = kMaxBuildsPerDecision;
    // Top-`builds` most populous owned + controlled cells without a running or
    // pending construction (ties -> lower cell id).
    std::pair<int64_t, int32_t> top[kMaxBuildsPerDecision];
    int32_t ntop = 0;
    const int32_t lo = s.ctrl_off[(size_t)slot], hi = s.ctrl_off[(size_t)slot + 1];
    for (int32_t i = lo; i < hi; ++i) {
        const int32_t cell = s.ctrl_cells[(size_t)i];
        if (owner_at(digest, cell) != slot) continue;
        if (core._terrain.is_water[(size_t)cell]) continue;
        const int64_t pop = (size_t)cell < digest.cell_population.size() ? digest.cell_population[(size_t)cell] : 0;
        if (pop <= 0) continue;
        if (ntop == (int32_t)builds && pop <= top[ntop - 1].first) continue;
        bool busy = false;
        if (const MilitaryCellState *st = const_cast<MilitaryCore &>(core).cell_state(cell, false)) {
            for (int32_t k = 0; k < 3; ++k) {
                if (st->construction_building[k] >= 0 && st->construction_done_day[k] >= day) busy = true;
            }
        }
        for (const MilitaryCommand &pc : core._pending) {
            if (pc.op == MCMD_STATE_BUILD && pc.cell == cell) busy = true;
        }
        if (busy) continue;
        int32_t pos = ntop < (int32_t)builds ? ntop++ : ntop - 1;
        top[pos] = {pop, cell};
        while (pos > 0 && top[pos].first > top[pos - 1].first) {
            std::swap(top[pos], top[pos - 1]);
            --pos;
        }
    }
    for (int32_t i = 0; i < ntop; ++i) {
        // Leave with today's other intents. Holding this in an unsaved queue
        // until the next step would lose orders at a decision-day checkpoint.
        MilitaryIntent request;
        request.kind = MILITARY_INTENT_STATE_BUILD;
        request.country_a = handle;
        request.cell = top[i].second;
        request.count = building;
        request.source_id = 0x5354415445ull; // STATE
        intents.push_back(request);
    }
}

// Make a single national allocation, rather than independently committing
// the same reserve to each simultaneous war. Reuse existing organizations.
bool decide_war_corps(MilitaryCore &core, const MilitaryWorldDigest &digest, int32_t slot, uint64_t handle, bool austerity) {
    std::vector<const MilitaryFront *> lines;
    for (const auto &line : core._fronts) {
        const auto *war = core.find_war_const(line.war);
        if (line.last_contact != core.last_day() || !war || !war->active ||
            (war->attacker_handle != handle && war->defender_handle != handle)) continue;
        lines.push_back(&line);
    }
    if (lines.empty()) return false;
    std::sort(lines.begin(), lines.end(), [](const auto *a, const auto *b) {
        return a->edges.size() != b->edges.size() ? a->edges.size() > b->edges.size() : a->id < b->id;
    });
    const auto count = std::min(lines.size(), kMaxCorpsPerCountry);
    std::vector<const MilitaryCorps *> available;
    std::vector<uint64_t> covered;
    size_t groups = 0;
    for (const auto &group : core._corps) {
        if (group.country != handle || group.closing || group.is_template) continue;
        ++groups;
        if (group.front) covered.push_back(group.front);
        else available.push_back(&group);
    }
    std::vector<int64_t> trained(core._catalog.units.size(), 0);
    const auto &lots = core._lots;
    for (size_t i = 0; i < lots.active.size(); ++i) {
        if (!lots.active[i] || lots.country_slot[i] != slot || lots.count[i] <= 0) continue;
        const auto unit = lots.unit_type[i];
        if (size_t(unit) < trained.size() && unlocked(digest, slot, core._catalog.units[unit].unlock_bit))
            trained[unit] += lots.count[i];
    }
    MilitaryCommand quota;
    quota.count = 1;
    for (size_t unit = 0; unit < trained.size(); ++unit) {
        const auto heads = (trained[unit] - trained[unit] / 4) / int64_t(count);
        if (heads <= 0) continue;
        quota.ints.push_back(int32_t(unit));
        quota.ints.push_back(int32_t(std::min<int64_t>(heads, INT32_MAX)));
    }
    if (quota.ints.empty()) return false;
    bool created = false;
    size_t reserve = 0;
    for (size_t index = 0; index < count; ++index) {
        const auto &line = *lines[index];
        const auto &war = *core.find_war_const(line.war);
        const auto side = war.attacker_handle == handle ? 0 : 1;
        const bool short_food = ration_pressure(line, side, core.last_day());
        const int order = austerity || short_food ? 0 : (side == 0 ? 2 : 1);
        const int priority = short_food ? 3 : (index == 0 ? 2 : 1);
        if (line.supply_priority[side] != priority) {
            MilitaryCommand cmd;
            cmd.op = MCMD_FRONT_SET_SUPPLY_PRIORITY; cmd.other = line.id; cmd.count = priority;
            ai_submit(core, handle, std::move(cmd));
        }
        if (line.orders[side] != order) {
            MilitaryCommand cmd;
            cmd.op = MCMD_FRONT_SET_ORDER; cmd.other = line.id; cmd.count = order;
            ai_submit(core, handle, std::move(cmd));
        }
        if (std::find(covered.begin(), covered.end(), line.id) != covered.end()) continue;
        if (reserve < available.size()) {
            MilitaryCommand cmd;
            cmd.op = MCMD_CORPS_ASSIGN_FRONT; cmd.other = line.id; cmd.count = available[reserve++]->id;
            ai_submit(core, handle, std::move(cmd));
        } else if (groups < kMaxCorpsPerCountry) {
            quota.op = MCMD_CORPS_CREATE;
            if (ai_submit(core, handle, quota)) { ++groups; created = true; }
        }
    }
    for (const auto &group : core._corps) {
        if (group.country != handle || group.closing || group.is_template || group.quotas == quota.ints) continue;
        quota.op = MCMD_CORPS_EDIT; quota.other = group.id;
        quota.longs.assign(group.name.begin(), group.name.end());
        ai_submit(core, handle, quota);
    }
    return created;
}

void decide_peace(MilitaryCore &core, const MilitaryWorldDigest &digest, const AiScratch &s, int32_t slot,
                  uint64_t handle, const MilitaryWar &war, bool strained) {
    const int32_t enemy = war.attacker_slot == slot ? war.defender_slot : war.attacker_slot;
    const int64_t day = core._last_day;
    const int64_t age = day - war.start_day;
    const int64_t last_rejected = war.attacker_slot == slot ? war.last_rejected_offer_day_a
                                                            : war.last_rejected_offer_day_b;
    // A player who refused is not asked again every month.
    if (day - last_rejected < (core.human_country(enemy) ? DIPLOMACY_REFUSAL_DAYS : kAiPeriodDays)) return;
    // Enemy-owned cells we control (ascending cell order from the CSR).
    std::vector<int32_t> occupied;
    const int32_t lo = s.ctrl_off[(size_t)slot], hi = s.ctrl_off[(size_t)slot + 1];
    for (int32_t i = lo; i < hi; ++i) {
        const int32_t cell = s.ctrl_cells[(size_t)i];
        if (owner_at(digest, cell) == enemy) occupied.push_back(cell);
    }
    const int64_t enemy_cells = enemy >= 0 && enemy < s.cap ? s.owned_cells[(size_t)enemy] : 0;
    MilitaryCommand cmd;
    cmd.op = MCMD_PEACE_PROPOSE;
    cmd.other = (uint64_t)(uint32_t)war.id;
    auto fits = [&](const std::vector<int32_t> &ints, const std::vector<int64_t> &longs) {
        const MilitaryPeaceEvaluation ev = core.evaluate_peace(war.id, handle, ints, longs);
        return ev.valid && ev.price_q16 <= ev.willing_q16;
    };
    const auto &aim = war.aims[war.attacker_slot == slot ? 0 : 1];
    if (age >= kPeaceCedeMinDays && (aim.kind == MPEACE_LUMP_SUM ||
        (aim.kind == MPEACE_CEDE_CELL && std::find(occupied.begin(), occupied.end(), aim.value) != occupied.end()))) {
        cmd.ints = {aim.kind, aim.kind == MPEACE_CEDE_CELL ? int32_t(aim.value) : 0, 0};
        cmd.longs = {aim.kind == MPEACE_LUMP_SUM ? aim.value * MILITARY_MONEY_SCALE : 0};
        if (fits(cmd.ints, cmd.longs)) { ai_submit(core, handle, std::move(cmd)); return; }
    }
    if (enemy_cells > 0 && (int64_t)occupied.size() == enemy_cells) {
        std::vector<int32_t> ints = {MPEACE_ANNEX, 0, 0};
        std::vector<int64_t> longs = {0};
        if (fits(ints, longs)) {
            cmd.ints = std::move(ints);
            cmd.longs = std::move(longs);
            ai_submit(core, handle, std::move(cmd));
            return;
        }
    }
    if (!occupied.empty() && age >= kPeaceCedeMinDays) {
        std::stable_sort(occupied.begin(), occupied.end(), [&core](int32_t a, int32_t b) {
            return core.cell_value_q16(a) > core.cell_value_q16(b);
        });
        std::vector<int32_t> ints;
        std::vector<int64_t> longs;
        int32_t terms = 0;
        for (int32_t cell : occupied) {
            if (terms >= kMaxCedeTerms) break;
            ints.push_back(MPEACE_CEDE_CELL);
            ints.push_back(cell);
            ints.push_back(0);
            longs.push_back(0);
            if (!fits(ints, longs)) {
                ints.resize(ints.size() - 3);
                longs.pop_back();
                break;
            }
            ++terms;
        }
        if (terms > 0) {
            cmd.ints = std::move(ints);
            cmd.longs = std::move(longs);
            ai_submit(core, handle, std::move(cmd));
            return;
        }
    }
    const int64_t score = core.war_score(war.id, slot);
    const bool losing = score <= -25 * (int64_t)MILITARY_Q16 && age >= kPeaceWhiteLosingDays;
    const bool long_war = age >= kPeaceWhiteLongDays && score <= 0;
    const bool stale = age >= 3 * 365;
    if (losing || long_war || stale || (strained && age >= kPeaceWhiteLosingDays)) {
        std::vector<int32_t> ints = {MPEACE_WHITE, 0, 0};
        std::vector<int64_t> longs = {0};
        if (fits(ints, longs)) {
            cmd.ints = std::move(ints);
            cmd.longs = std::move(longs);
            ai_submit(core, handle, std::move(cmd));
        }
    }
}

DiplomacyAiView diplomacy_view(const MilitaryCore &core, const MilitaryWorldDigest &digest, const AiScratch &s,
                               int32_t slot, bool strained, bool at_war) {
    DiplomacyAiView view;
    const auto row = s.adjacent.begin() + (ptrdiff_t)((size_t)slot * (size_t)s.cap);
    view.adjacent.assign(row, row + s.cap);
    view.sighted.assign((size_t)s.cap, 0);
    view.prize.assign((size_t)s.cap, 0);
    for (int32_t b = 0; b < s.cap; ++b)
        if (view.adjacent[(size_t)b]) view.sighted[(size_t)b] = s.estimate(slot, b);
    for (int32_t i = s.ctrl_off[(size_t)slot]; i < s.ctrl_off[(size_t)slot + 1]; ++i)
        for (int dir = 0; dir < 6; ++dir) {
            const int32_t cell = core._terrain.neighbors[(size_t)s.ctrl_cells[(size_t)i] * 6 + (size_t)dir];
            const int32_t owner = owner_at(digest, cell);
            if (owner < 0 || owner >= s.cap || owner == slot) continue;
            int32_t &prize = view.prize[(size_t)owner];
            prize = std::max(prize, (int32_t)std::min<int64_t>(20, core.cell_value_q16(cell) / (20 * (int64_t)MILITARY_Q16)));
        }
    view.strength = s.strength[(size_t)slot];
    view.strained = strained;
    view.at_war = at_war;
    return view;
}

bool decide_declare(MilitaryCore &core, const MilitaryWorldDigest &digest, const AiScratch &s, int32_t slot,
                    uint64_t handle, const DiplomacyAiView &view) {
    const int64_t day = core._last_day;
    int64_t last_declared = -kWarCooldownDays - 1;
    for (const MilitaryWar &w : core._wars) {
        if (w.attacker_slot == slot && w.start_day > last_declared) last_declared = w.start_day;
    }
    if (day - last_declared < kWarCooldownDays) return false;
    if (core.country_soldiers(slot) <= 0) return false;
    int32_t target = -1, desire = 0;
    for (int32_t b = 0; b < s.cap; ++b) {
        if (b == slot || !s.adjacent[(size_t)slot * (size_t)s.cap + (size_t)b]) continue;
        const uint64_t hb = (size_t)b < digest.country_handle.size() ? digest.country_handle[(size_t)b] : 0;
        if (hb == 0 || core.country_slot_for_handle(hb) != b) continue;
        if (core.war_eligibility(slot, b, day).barrier != DIPLO_WAR_ALLOWED) continue;
        const int32_t score = core.war_desire(slot, b, view, digest);
        if (score > desire) { desire = score; target = b; }
    }
    if (target < 0) return false;
    MilitaryCommand cmd;
    cmd.op = MCMD_WAR_DECLARE;
    cmd.other = digest.country_handle[(size_t)target];
    // Only demand a cell on a directly observed border. A stable tie-break
    // avoids consulting hidden inland resources or other countries' targets.
    int32_t claim = -1;
    for (int32_t i = s.ctrl_off[slot]; i < s.ctrl_off[slot + 1]; ++i) {
        const auto here = s.ctrl_cells[i];
        if (owner_at(digest, here) != slot) continue;
        for (int dir = 0; dir < 6; ++dir) {
            const auto cell = core._terrain.neighbors[size_t(here) * 6 + dir];
            if (owner_at(digest, cell) == target && s.eff[cell] == target && (claim < 0 || cell < claim)) claim = cell;
        }
    }
    if (claim < 0) return false;
    cmd.count = MPEACE_CEDE_CELL;
    cmd.value = claim;
    return ai_submit(core, handle, std::move(cmd));
}

void decide_peacetime_armies(MilitaryCore &core, const AiScratch &s, int32_t slot, uint64_t handle,
                             const MilitaryWorldDigest &digest) {
    for (int32_t a = 0; a < (int32_t)core._armies.active.size(); ++a) {
        const size_t i = (size_t)a;
        if (!core._armies.active[i] || core._armies.owner_slot[i] != slot) continue;
        if (core.corps_member(core.army_handle(a))) continue;
        if (core._armies.engagement[i] >= 0 || core._armies.path_cursor[i] < core._armies.path_len[i]) continue;
        const int32_t cell = core._armies.cell[i];
        MilitaryCommand cmd;
        cmd.army = core.army_handle(a);
        if (cell >= 0 && owner_at(digest, cell) == slot && s.eff[(size_t)cell] == slot) {
            cmd.op = MCMD_ARMY_STATION;
        } else {
            int32_t home = (size_t)slot < digest.country_capital_cell.size() ? digest.country_capital_cell[(size_t)slot] : -1;
            if (home < 0 || owner_at(digest, home) != slot) {
                const int32_t lo = s.ctrl_off[(size_t)slot], hi = s.ctrl_off[(size_t)slot + 1];
                int32_t best = -1;
                for (int32_t k = lo; k < hi; ++k) {
                    const int32_t c = s.ctrl_cells[(size_t)k];
                    if (owner_at(digest, c) != slot) continue;
                    if (best < 0 || core.cell_distance(cell, c) < core.cell_distance(cell, best)) best = c;
                }
                home = best;
            }
            if (home < 0) continue;
            cmd.op = MCMD_ARMY_MOVE;
            cmd.cell = home;
        }
        ai_submit(core, handle, std::move(cmd));
    }
}

} // namespace

void MilitaryCore::set_ai_country(int32_t slot, bool ai) {
    if (slot < 0 || slot >= 4096) return;
    const size_t want = (size_t)slot + 1;
    if (_ai_country.size() < want) _ai_country.resize(want, 0);
    if (_ai_next_decision_day.size() < want) _ai_next_decision_day.resize(want, 0);
    const bool was = _ai_country[(size_t)slot] != 0;
    _ai_country[(size_t)slot] = ai ? 1 : 0;
    if (!ai) {
        _ai_next_decision_day[(size_t)slot] = 0;
    } else if (!was || _ai_next_decision_day[(size_t)slot] <= _last_day) {
        _ai_next_decision_day[(size_t)slot] = next_main_day(_last_day, slot);
    }
}

void MilitaryCore::run_country_ai(const MilitaryWorldDigest &digest, std::vector<MilitaryIntent> &intents) {
    const int64_t day = _last_day;
    bool any_due = false;
    for (size_t i = 0; i < _ai_country.size(); ++i) {
        if (_ai_country[i] && i < _ai_next_decision_day.size() && day >= _ai_next_decision_day[i]) any_due = true;
    }
    if (!any_due || _terrain.cell_count <= 0) return;
    AiScratch &s = ai_scratch();
    build_scratch(*this, digest, s);
    for (int32_t slot = 0; slot < (int32_t)_ai_country.size(); ++slot) {
        if (!_ai_country[(size_t)slot]) continue;
        if ((size_t)slot >= _ai_next_decision_day.size() || day < _ai_next_decision_day[(size_t)slot]) continue;
        const int64_t next_main = next_main_day(day, slot);
        _ai_next_decision_day[(size_t)slot] = next_main;
        if ((size_t)slot >= _policies.size() || slot >= s.cap) continue;
        const uint64_t handle = _policy_handle[(size_t)slot];
        if (handle == 0) continue;
        const bool main = ((day + slot) % kAiPeriodDays) == 0;
        bool at_war_any = false;
        for (const MilitaryWar &w : _wars) {
            if (w.active && (w.attacker_slot == slot || w.defender_slot == slot)) at_war_any = true;
        }
        const auto plan = decide_logistics(*this, digest, slot, handle, at_war_any);
        if (main) {
            const auto budget = decide_budget(*this, digest, s, slot, handle, at_war_any, plan);
            decide_config(*this, digest, s, slot, handle);
            if (!plan.austerity && !plan.shortage) {
                decide_barracks(*this, digest, s, slot, handle, at_war_any, intents);
                if (decide_local_muster(*this, digest, s, slot, handle, at_war_any, budget) && at_war_any) {
                    const auto receipt = day + MILITARY_RECRUIT_PERIOD - day % MILITARY_RECRUIT_PERIOD + 1;
                    _ai_next_decision_day[slot] = std::min<int64_t>(next_main, receipt);
                }
            }
        }
        bool follow_up = at_war_any && decide_war_corps(*this, digest, slot, handle, plan.austerity);
        // Index loop: proposals may not mutate _wars (commands apply tomorrow).
        for (size_t wi = 0; wi < _wars.size(); ++wi) {
            const MilitaryWar war = _wars[wi];
            if (!war.active || (war.attacker_slot != slot && war.defender_slot != slot)) continue;
            if (main) decide_peace(*this, digest, s, slot, handle, war, plan.austerity || plan.shortage);
        }
        const auto relations = [&] {
            return diplomacy_view(*this, digest, s, slot, plan.austerity || plan.shortage, at_war_any);
        };
        if (main && at_war_any) run_diplomacy_ai(slot, handle, relations(), digest);
        if (main && !at_war_any) {
            if (!plan.austerity && decide_declare(*this, digest, s, slot, handle, relations())) follow_up = true;   // mobilise tomorrow
            else run_diplomacy_ai(slot, handle, relations(), digest);
            decide_peacetime_armies(*this, s, slot, handle, digest);
        }
        if (follow_up) _ai_next_decision_day[(size_t)slot] = std::min<int64_t>(next_main, day + 1);
    }
}

} // namespace pk
