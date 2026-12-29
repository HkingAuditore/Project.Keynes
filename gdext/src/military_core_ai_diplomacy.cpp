// military_core_ai_diplomacy.cpp - what an AI country does between its wars.
//
// Runs inside the staggered 30-day decision and takes at most one step: keep
// what it has, then improve a relation, then press a hostile one. Choices use
// only public treaties, wars and policies, its own books, and the strength it
// can see across its border. Ties resolve by slot, then by treaty kind.

#include "military_core.h"
#include "military_core_internal.h"

#include <algorithm>

namespace pk {

using namespace mil;

namespace {
constexpr int64_t kPolicyGapDays = 365; // between voluntary changes of one policy
constexpr int32_t kMaxAllies = 2;
constexpr int32_t kMaxPartners = 3; // countries it holds any treaty with
constexpr int32_t kWarThreshold = 25;
constexpr int32_t kEnvoyRange = 24; // cells between capitals an envoy will travel
} // namespace

// Countries deal with neighbours and with capitals within reach: young states
// are separated by unclaimed land for years. A player is only visited by
// countries it has already found, so every envoy has a dossier to open.
bool MilitaryCore::diplomatic_contact(int32_t slot, int32_t other, const DiplomacyAiView &view,
                                      const MilitaryWorldDigest &digest) const {
    const auto capital = [&](int32_t s) {
        return (size_t)s < digest.country_capital_cell.size() ? digest.country_capital_cell[(size_t)s] : -1;
    };
    const bool near = ((size_t)other < view.adjacent.size() && view.adjacent[(size_t)other]) ||
        (capital(slot) >= 0 && capital(other) >= 0 && cell_distance(capital(slot), capital(other)) <= kEnvoyRange);
    if (!near || other != _exploration_observer_slot || _exploration_explored_view.empty()) return near;
    const size_t cells = std::min(_exploration_explored_view.size(), digest.cell_owner_slot.size());
    for (size_t cell = 0; cell < cells; ++cell)
        if (digest.cell_owner_slot[cell] == slot && _exploration_explored_view[cell]) return true;
    return false;
}

bool MilitaryCore::submit_ai(uint64_t handle, MilitaryCommand cmd) {
    cmd.country = handle;
    cmd.effective_day = _last_day + 1;
    const uint32_t local = (uint32_t)(_next_sequence++ & 0xFFFFFFFFull);
    cmd.sequence = ((uint64_t)MILITARY_PRODUCER_ID << 32) | (uint64_t)local;
    std::string error;
    return submit(std::move(cmd), error);
}

// Points for starting a war on `target`; below the threshold it returns 0.
int32_t MilitaryCore::war_desire(int32_t slot, int32_t target, const DiplomacyAiView &view,
                                 const MilitaryWorldDigest &digest) const {
    const int64_t theirs = (size_t)target < view.sighted.size() ? view.sighted[(size_t)target] : 0;
    if (view.strength <= 0 || view.strength < theirs) return 0;
    // An unseen garrison is not an absent one.
    int32_t score = theirs <= 0 ? 25 : (int32_t)std::min<int64_t>(45, (view.strength - theirs) * 45 / theirs);
    // Single combined size deterrence (use the larger excess ratio of territory
    // or population instead of double-counting both on top of `theirs`).
    const int64_t target_cells = (size_t)target < view.total_cells.size() ? view.total_cells[(size_t)target] : 0;
    const int64_t target_pop = (size_t)target < view.total_pop.size() ? view.total_pop[(size_t)target] : 0;
    int32_t size_penalty = 0;
    if (view.own_cells > 0 && target_cells * 10 > view.own_cells * 12)
        size_penalty = std::max(size_penalty,
            (int32_t)std::min<int64_t>(20, (target_cells - view.own_cells) * 15 / view.own_cells));
    if (view.own_pop > 0 && target_pop * 10 > view.own_pop * 12)
        size_penalty = std::max(size_penalty,
            (int32_t)std::min<int64_t>(20, (target_pop - view.own_pop) * 15 / view.own_pop));
    score -= size_penalty;
    score -= compute_opinion(slot, target, digest, &view.adjacent).total / 2;
    score += (size_t)target < view.prize.size() ? view.prize[(size_t)target] : 0;
    int32_t friends = 0;
    for (int32_t ally = 0; ally < (int32_t)_policy_handle.size(); ++ally)
        if (ally != slot && are_allies(ally, target) && !are_allies(ally, slot)) ++friends;
    score -= std::min(30, friends * 15);
    const int64_t revenue = annual_revenue_q16(slot);
    if (view.strained) score -= 25;
    else if (last_country_cash(slot) < revenue / 4) score -= 10;
    return score >= kWarThreshold ? score : 0;
}

void MilitaryCore::run_diplomacy_ai(int32_t slot, uint64_t handle, const DiplomacyAiView &view,
                                    const MilitaryWorldDigest &digest) {
    const int64_t day = _last_day;
    struct Relation { int32_t slot, ours; uint64_t handle; const DiplomacyDirectedRow *policy; };
    std::vector<Relation> relations;
    for (int32_t other = 0; other < (int32_t)digest.country_handle.size(); ++other) {
        const uint64_t h = digest.country_handle[(size_t)other];
        if (other == slot || !h || country_slot_for_handle(h) != other || at_war(slot, other)) continue;
        const auto *treaty = find_diplo_treaty(handle, h);
        const auto *policy = find_diplo_directed(handle, h);
        const bool bound = (treaty && (treaty->open_borders || treaty->non_aggression || treaty->alliance)) ||
            (policy && (policy->embargo || policy->tariff_default_bp != DIPLOMACY_TARIFF_SCALE));
        bool fellow = false; // fighting the same enemy
        for (int32_t c = 0; view.at_war && c < (int32_t)_policy_handle.size(); ++c)
            fellow |= c != slot && c != other && at_war(slot, c) && at_war(other, c);
        if (!bound && !fellow && !diplomatic_contact(slot, other, view, digest)) continue;
        relations.push_back({other, compute_opinion(slot, other, digest, &view.adjacent).total, h, policy});
    }
    const auto order = [&](uint16_t op, uint64_t target, int64_t count) {
        MilitaryCommand cmd;
        cmd.op = op;
        cmd.other = target;
        cmd.count = count;
        return submit_ai(handle, std::move(cmd));
    };
    const auto settled = [&](const Relation &row) {
        return !row.policy || row.policy->trade_policy_day < 0 || day - row.policy->trade_policy_day >= kPolicyGapDays;
    };
    const auto free_to_ask = [&](const Relation &row, uint8_t kind) {
        const size_t idx = kind == DIPLO_TREATY_DEFENSIVE_PACT ? 4
            : kind == DIPLO_TREATY_TRADE_AGREEMENT ? 5 : size_t(kind - 1);
        return !row.policy || idx >= 6 || day >= row.policy->refused_until[idx];
    };
    const auto is_ordinary_proposal = [](uint8_t k) {
        return k <= DIPLO_PROPOSE_GIFT || k == DIPLO_PROPOSE_DEFENSIVE_PACT ||
               k == DIPLO_PROPOSE_TRADE_AGREEMENT || k == DIPLO_PROPOSE_TRADE;
    };
    // A player hears from one ordinary envoy per season, whoever sends it.
    const auto may_visit = [&](const Relation &row) {
        if (!human_country(row.slot)) return true;
        int32_t waiting = 0;
        for (const auto &proposal : _diplo_proposals)
            waiting += proposal.to_handle == row.handle && is_ordinary_proposal(proposal.kind);
        for (const auto &dir : _diplo_directed)
            if (dir.to_handle == row.handle && dir.last_envoy_day >= 0 &&
                day - dir.last_envoy_day < DIPLOMACY_ENVOY_GAP_DAYS) return false;
        // Two countries deciding on the same day must not both set out.
        for (const auto &cmd : _pending)
            if (cmd.other == row.handle && (cmd.op == MCMD_DIPLOMACY_GIFT ||
                cmd.op == MCMD_DIPLOMACY_TRADE_PROPOSE ||
                (cmd.count == 1 && ((cmd.op >= MCMD_DIPLOMACY_OPEN_BORDERS && cmd.op <= MCMD_DIPLOMACY_ALLIANCE) ||
                                    cmd.op == MCMD_DIPLOMACY_DEFENSIVE_PACT ||
                                    cmd.op == MCMD_DIPLOMACY_TRADE_AGREEMENT))))
                return false;
        return waiting < DIPLOMACY_ENVOY_QUEUE;
    };

    // 1. Keep or close what already exists.
    for (const Relation &row : relations) {
        const auto *treaty = find_diplo_treaty(handle, row.handle);
        if (nap_treaty_active(slot, row.slot, day) && treaty->non_aggression_until >= 0) {
            const int64_t nap_age = day - (treaty->non_aggression_until - DIPLOMACY_NON_AGGRESSION_DAYS);
            const bool adjacent = (size_t)row.slot < view.adjacent.size() && view.adjacent[(size_t)row.slot];
            const bool hostile = row.ours <= -30;
            const bool greedy = adjacent && !view.strained && !view.at_war && row.ours <= -15 &&
                                war_desire(slot, row.slot, view, digest) >= kWarThreshold + 10;
            if (nap_age >= kPolicyGapDays && (hostile || greedy)) {
                order(MCMD_DIPLOMACY_NON_AGGRESSION, row.handle, 0);
                return;
            }
            if (row.ours >= 10 && (!adjacent || war_desire(slot, row.slot, view, digest) == 0) &&
                treaty->non_aggression_until - day <= DIPLOMACY_RENEWAL_DAYS &&
                free_to_ask(row, DIPLO_TREATY_NON_AGGRESSION) && may_visit(row)) {
                order(MCMD_DIPLOMACY_NON_AGGRESSION, row.handle, 1);
                return;
            }
        }
        if (has_trade_agreement(slot, row.slot, day) && row.ours > -10 &&
            treaty->trade_agreement_until - day <= DIPLOMACY_RENEWAL_DAYS &&
            free_to_ask(row, DIPLO_TREATY_TRADE_AGREEMENT) && may_visit(row)) {
            order(MCMD_DIPLOMACY_TRADE_AGREEMENT, row.handle, 1);
            return;
        }
        if (treaty && treaty->alliance && row.ours <= -30 && day - treaty->alliance_since >= kPolicyGapDays) {
            order(MCMD_DIPLOMACY_ALLIANCE, row.handle, 0);
            return;
        }
        if (treaty && treaty->defensive_pact && row.ours <= -30 &&
            day - treaty->defensive_pact_since >= kPolicyGapDays) {
            order(MCMD_DIPLOMACY_DEFENSIVE_PACT, row.handle, 0);
            return;
        }
        if (treaty && treaty->open_borders && !treaty->alliance && row.ours <= -40 &&
            day - treaty->open_borders_since >= kPolicyGapDays) {
            order(MCMD_DIPLOMACY_OPEN_BORDERS, row.handle, 0);
            return;
        }
        // Trade pressure ends once the quarrel has cooled below its cause.
        if (row.policy && settled(row) && row.ours > -25 &&
            (row.policy->embargo || row.policy->tariff_default_bp > DIPLOMACY_TARIFF_SCALE)) {
            order(MCMD_DIPLOMACY_TRADE_STANCE, row.handle, DIPLO_TRADE_NORMAL);
            return;
        }
    }

    // 2. Improve one relation. `score` ranks different steps on one scale.
    struct Step { int32_t score = 0; uint16_t op = 0; uint64_t target = 0; int64_t count = 0; } best;
    const auto consider = [&](int32_t score, uint16_t op, uint64_t target, int64_t count) {
        if (score > best.score) best = {score, op, target, count};
    };
    const auto def_allies = [&](uint64_t country) {
        int32_t count = 0;
        for (const auto &row : _diplo_treaties)
            count += (row.handle_a == country || row.handle_b == country) &&
                     (row.alliance || row.defensive_pact);
        return count;
    };
    const bool room = def_allies(handle) < kMaxAllies;
    const auto partners = [&](uint64_t country) {
        int32_t count = 0;
        for (const auto &row : _diplo_treaties)
            count += (row.handle_a == country || row.handle_b == country) &&
                     (row.open_borders || row.non_aggression || row.alliance ||
                      row.defensive_pact || row.trade_agreement);
        return count;
    };
    const bool full = partners(handle) >= kMaxPartners;
    // Allies are sought against somebody. Without a danger in sight, mutual
    // goodwill would bind the whole world into one alliance and end all war.
    const auto endangered = [&](int32_t friend_slot) {
        for (const Relation &row : relations) {
            if (row.slot == friend_slot || are_allies(slot, row.slot)) continue;
            const int64_t theirs = (size_t)row.slot < view.sighted.size() ? view.sighted[(size_t)row.slot] : 0;
            if (row.ours <= -20 || theirs > view.strength) return true;
        }
        return view.at_war;
    };
    for (const Relation &row : relations) {
        if (!may_visit(row)) continue;
        const int64_t theirs = (size_t)row.slot < view.sighted.size() ? view.sighted[(size_t)row.slot] : 0;
        const bool wary = theirs * 10 > view.strength * 9;
        const bool allied = are_allies(slot, row.slot);
        const auto *held = find_diplo_treaty(handle, row.handle);
        const bool partner = held && (held->open_borders || held->non_aggression || held->alliance ||
                                      held->defensive_pact || held->trade_agreement);
        // A country that treats with everyone has promised nothing to anyone.
        if (!partner && (full || (!human_country(row.slot) && partners(row.handle) >= kMaxPartners))) continue;
        const auto welcome = [&](uint8_t kind) {
            if (treaty_in_force(slot, row.slot, kind, day) || !free_to_ask(row, kind) ||
                treaty_block_reason(slot, row.slot, kind, day)) return false;
            // A player decides for itself; an AI answer is already known.
            return human_country(row.slot) ||
                   evaluate_treaty_acceptance(slot, row.slot, kind, digest, &view.adjacent).accepted;
        };
        if (room && row.ours >= 40 && endangered(row.slot) && welcome(DIPLO_TREATY_ALLIANCE))
            consider(row.ours + 40, MCMD_DIPLOMACY_ALLIANCE, row.handle, 1);
        if (room && !allied && row.ours >= 25 && endangered(row.slot) && welcome(DIPLO_TREATY_DEFENSIVE_PACT))
            consider(row.ours + 28, MCMD_DIPLOMACY_DEFENSIVE_PACT, row.handle, 1);
        if (row.ours >= 20 && welcome(DIPLO_TREATY_TRADE_AGREEMENT))
            consider(row.ours + 12, MCMD_DIPLOMACY_TRADE_AGREEMENT, row.handle, 1);
        if (!allied && row.ours + (wary ? 15 : 0) >= 15 && welcome(DIPLO_TREATY_NON_AGGRESSION))
            consider(row.ours + (wary ? 20 : 10), MCMD_DIPLOMACY_NON_AGGRESSION, row.handle, 1);
        if (!allied && row.ours >= 15 && welcome(DIPLO_TREATY_OPEN_BORDERS))
            consider(row.ours + 10, MCMD_DIPLOMACY_OPEN_BORDERS, row.handle, 1);
        // A gift is for a stronger neighbour that does not like us enough yet.
        const int64_t purse = gift_cost(slot, row.slot, 0);
        if (wary && !allied && !view.strained && !view.at_war && free_to_ask(row, DIPLO_PROPOSE_GIFT) &&
            (!row.policy || row.policy->last_gift_day < 0 || day - row.policy->last_gift_day >= kPolicyGapDays) &&
            !nap_treaty_active(slot, row.slot, day) && !gift_block_reason(slot, row.slot, purse) &&
            last_country_cash(slot) >= annual_revenue_q16(slot) / 2)
            consider(20, MCMD_DIPLOMACY_GIFT, row.handle, 0);
    }
    if (best.op) {
        order(best.op, best.target, best.count);
        return;
    }

    // 2.5. Consider a bilateral trade-table offer (buy a border cell when flush,
    //      or sell an isolated exclave when short on cash).
    const int64_t my_cash = last_country_cash(slot);
    const int64_t my_rev = std::max<int64_t>(MILITARY_MONEY_SCALE, annual_revenue_q16(slot));
    const auto &owners = digest.cell_owner_slot;
    if (!view.at_war && !owners.empty() && _terrain.cell_count > 0 &&
        _terrain.neighbors.size() >= (size_t)_terrain.cell_count * 6) {
        const auto submit_trade = [&](uint64_t target_h, const std::vector<DiplomacyTradeItem> &items) {
            MilitaryCommand cmd;
            cmd.op = MCMD_DIPLOMACY_TRADE_PROPOSE;
            cmd.other = target_h;
            if (!encode_trade_items(items, cmd.ints, cmd.longs)) return false;
            return submit_ai(handle, std::move(cmd));
        };
        if (!view.strained && my_cash >= my_rev * 2) {
            for (const Relation &row : relations) {
                if (row.ours < 15 || !may_visit(row)) continue;
                if (war_desire(slot, row.slot, view, digest) > 0) continue;
                if (row.policy && day < row.policy->trade_refused_until) continue;
                if ((size_t)row.slot >= view.adjacent.size() || !view.adjacent[(size_t)row.slot]) continue;
                int32_t best_cell = -1, best_val = 0;
                for (int32_t c = 0; c < _terrain.cell_count && (size_t)c < owners.size(); ++c) {
                    if (owners[(size_t)c] != row.slot || !cell_tradeable(row.slot, c, digest)) continue;
                    bool borders_us = false;
                    for (int k = 0; k < 6; ++k) {
                        const int32_t nb = _terrain.neighbors[(size_t)c * 6 + (size_t)k];
                        if (nb >= 0 && (size_t)nb < owners.size() && owners[(size_t)nb] == slot) {
                            borders_us = true;
                            break;
                        }
                    }
                    if (!borders_us) continue;
                    const int32_t val = trade_cell_value_for(c, row.slot, slot, false, digest);
                    if (val > best_val) { best_val = val; best_cell = c; }
                }
                if (best_cell < 0) continue;
                std::vector<DiplomacyTradeItem> probe = {{DIPLO_ITEM_CELL, 1, best_cell, 0}};
                const DiplomacyTradeEvaluation ev = evaluate_trade_offer(slot, row.slot, probe, digest, &view.adjacent);
                if (!ev.valid || ev.cash_to_balance <= 0 || ev.cash_to_balance > my_cash / 3) continue;
                std::vector<DiplomacyTradeItem> offer = {
                    {DIPLO_ITEM_CASH, 0, 0, ev.cash_to_balance},
                    {DIPLO_ITEM_CELL, 1, best_cell, 0},
                };
                if (human_country(row.slot) || evaluate_trade_offer(slot, row.slot, offer, digest, &view.adjacent).accepted) {
                    if (submit_trade(row.handle, offer)) return;
                }
            }
        }
    }

    // 3. Press the worst relation, one step at a time and one embargo at most.
    const Relation *worst = nullptr;
    bool embargoing = false;
    for (const Relation &row : relations) {
        embargoing |= row.policy && row.policy->embargo;
        const auto *treaty = find_diplo_treaty(handle, row.handle);
        if (row.ours > -40 || !settled(row) || (row.policy && row.policy->embargo) ||
            (treaty && (treaty->alliance || treaty->non_aggression))) continue;
        if (!worst || row.ours < worst->ours) worst = &row;
    }
    if (!worst) return;
    const bool restricted = worst->policy && worst->policy->tariff_default_bp > DIPLOMACY_TARIFF_SCALE;
    if (!restricted) order(MCMD_DIPLOMACY_TRADE_STANCE, worst->handle, DIPLO_TRADE_RESTRICT);
    else if (worst->ours <= -65 && !embargoing) order(MCMD_DIPLOMACY_TRADE_STANCE, worst->handle, DIPLO_TRADE_EMBARGO);
}

} // namespace pk
