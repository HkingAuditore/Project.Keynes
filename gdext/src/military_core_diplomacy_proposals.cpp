// military_core_diplomacy_proposals.cpp - signing, envoys, payments and the
// answers of allies. Nothing here is decided by the interface: a player's reply
// arrives as MCMD_DIPLOMACY_RESPOND and is checked again before it takes effect.

#include "military_core.h"
#include "military_core_internal.h"

#include <algorithm>

namespace pk {

using namespace mil;

// ------------------------------------------------------------------ treaties

bool MilitaryCore::human_country(int32_t slot) const {
    return country_handle_for_slot(slot) != 0 &&
           ((size_t)slot >= _ai_country.size() || _ai_country[(size_t)slot] == 0);
}

bool MilitaryCore::treaty_in_force(int32_t a, int32_t b, uint8_t kind, int64_t day) const {
    switch (kind) {
        case DIPLO_TREATY_OPEN_BORDERS: return has_open_borders(a, b);
        case DIPLO_TREATY_NON_AGGRESSION: return nap_treaty_active(a, b, day);
        case DIPLO_TREATY_ALLIANCE: return are_allies(a, b);
        case DIPLO_TREATY_DEFENSIVE_PACT: return has_defensive_pact(a, b);
        case DIPLO_TREATY_TRADE_AGREEMENT: return has_trade_agreement(a, b, day);
    }
    return false;
}

const char *MilitaryCore::treaty_block_reason(int32_t a, int32_t b, uint8_t kind, int64_t day) const {
    if (at_war(a, b)) return "at_war";
    if (kind == DIPLO_TREATY_NON_AGGRESSION && day < nap_cooldown_until(a, b)) return "recent_breach";
    if (kind == DIPLO_TREATY_DEFENSIVE_PACT && day < defensive_pact_cooldown_until(a, b)) return "recent_breach";
    if (kind == DIPLO_TREATY_TRADE_AGREEMENT && day < trade_agreement_cooldown_until(a, b)) return "recent_breach";
    if (deal_pending(country_handle_for_slot(a), country_handle_for_slot(b))) return "deal_pending";
    if (kind != DIPLO_TREATY_NON_AGGRESSION && any_embargo_between(a, b)) return "embargo_active";
    return nullptr;
}

void MilitaryCore::sign_treaty(uint8_t kind, uint64_t from, uint64_t to, int64_t day) {
    DiplomacyTreatyRow &tr = ensure_diplo_treaty(from, to);
    const auto open_borders = [&] {
        if (!tr.open_borders) tr.open_borders_since = day;
        tr.open_borders = 1;
        tr.open_borders_withdrawal_until = -1;
    };
    int32_t goodwill = 0;
    switch (kind) {
        case DIPLO_TREATY_OPEN_BORDERS:
            open_borders();
            goodwill = 5;
            break;
        case DIPLO_TREATY_NON_AGGRESSION:
            tr.non_aggression = 1;
            tr.non_aggression_until = day + DIPLOMACY_NON_AGGRESSION_DAYS;
            tr.nap_cooldown_until = -1;
            goodwill = 10;
            break;
        case DIPLO_TREATY_DEFENSIVE_PACT:
            tr.defensive_pact = 1;
            tr.defensive_pact_since = day;
            tr.defensive_pact_cooldown_until = -1;
            goodwill = 12;
            break;
        case DIPLO_TREATY_TRADE_AGREEMENT: {
            tr.trade_agreement = 1;
            tr.trade_agreement_until = day + DIPLOMACY_TRADE_AGREEMENT_DAYS;
            tr.trade_agreement_cooldown_until = -1;
            for (const auto &[p, q] : std::initializer_list<std::pair<uint64_t, uint64_t>>{{from, to}, {to, from}}) {
                DiplomacyDirectedRow &dir = ensure_diplo_directed(p, q);
                dir.embargo = 0;
                dir.tariff_default_bp = std::min(dir.tariff_default_bp, DIPLOMACY_TRADE_AGREEMENT_TARIFF_BP);
                dir.export_tariff_default_bp = std::min(dir.export_tariff_default_bp, DIPLOMACY_TRADE_AGREEMENT_TARIFF_BP);
                dir.trade_policy_day = day;
            }
            goodwill = 10;
            break;
        }
        case DIPLO_TREATY_ALLIANCE:
            tr.alliance = 1;
            tr.alliance_since = day;
            tr.alliance_cooldown_until = -1;
            tr.defensive_pact = 0;
            tr.defensive_pact_since = -1;
            tr.defensive_pact_cooldown_until = -1;
            open_borders(); // allies must be able to reinforce each other
            goodwill = 15;
            break;
        default: return;
    }
    adjust_dynamic_opinion(from, to, goodwill);
    adjust_dynamic_opinion(to, from, goodwill);
    ++_diplomacy_revision;
    note_diplomacy(DIPLO_NOTE_SIGNED, from, to, kind, 0, day);
}

void MilitaryCore::note_diplomacy(uint8_t kind, uint64_t from, uint64_t to, uint8_t detail, int64_t value,
                                  int64_t day) {
    if (!human_country(country_slot_for_handle(from)) && !human_country(country_slot_for_handle(to))) return;
    if (_diplo_notes.size() >= DIPLOMACY_NOTE_CAPACITY) _diplo_notes.erase(_diplo_notes.begin());
    _diplo_notes.push_back({_next_note_id++, day, kind, detail, from, to, value});
}

// ----------------------------------------------------------------- proposals

const DiplomacyProposal *MilitaryCore::find_proposal(uint64_t id) const {
    for (const DiplomacyProposal &row : _diplo_proposals)
        if (row.id == id) return &row;
    return nullptr;
}

const DiplomacyProposal *MilitaryCore::peace_offer(int32_t war_id, uint64_t to) const {
    for (const DiplomacyProposal &row : _diplo_proposals)
        if (row.kind == DIPLO_PROPOSE_PEACE && row.war_id == war_id && row.to_handle == to) return &row;
    return nullptr;
}

bool MilitaryCore::send_proposal(DiplomacyProposal proposal, int64_t day) {
    const auto is_ordinary = [](uint8_t k) {
        return k <= DIPLO_PROPOSE_GIFT || k == DIPLO_PROPOSE_DEFENSIVE_PACT ||
               k == DIPLO_PROPOSE_TRADE_AGREEMENT || k == DIPLO_PROPOSE_TRADE;
    };
    const bool ordinary = is_ordinary(proposal.kind);
    int32_t waiting = 0;
    for (const DiplomacyProposal &row : _diplo_proposals) {
        if (row.to_handle != proposal.to_handle) continue;
        if (row.from_handle == proposal.from_handle && row.kind == proposal.kind && row.war_id == proposal.war_id)
            return false;
        waiting += is_ordinary(row.kind);
    }
    if (ordinary && waiting >= DIPLOMACY_ENVOY_QUEUE) return false;
    if (ordinary) ensure_diplo_directed(proposal.from_handle, proposal.to_handle).last_envoy_day = day;
    proposal.id = _next_proposal_id++;
    proposal.created_day = day;
    _diplo_proposals.push_back(std::move(proposal));
    ++_diplomacy_revision;
    return true;
}

void MilitaryCore::respond_proposal(const MilitaryCommand &cmd, int64_t day) {
    const auto it = std::find_if(_diplo_proposals.begin(), _diplo_proposals.end(), [&](const auto &row) {
        return row.id == cmd.other && row.to_handle == cmd.country;
    });
    const bool accept = cmd.count == 1;
    // A withdrawn proposal must not be mistaken for a signature. Player
    // declines need no follow-up, and lapsed offers are not player actions.
    if (accept) _report.orders.envoy_answers.push_back({cmd.country, cmd.other});
    auto confirmed = [&](uint64_t payment = 0) {
        auto &answer = _report.orders.envoy_answers.back();
        answer.accepted = true;
        answer.payment = payment;
    };
    if (it == _diplo_proposals.end()) {
        // The envoy left while the answer was on its way. Say so; never sign.
        if (accept && country_slot_for_handle(cmd.army) >= 0)
            note_diplomacy(DIPLO_NOTE_VOID, cmd.army, cmd.country, uint8_t(cmd.value), 0, day);
        return;
    }
    const DiplomacyProposal row = std::move(*it);
    _diplo_proposals.erase(it);
    ++_diplomacy_revision;
    const int32_t from = country_slot_for_handle(row.from_handle);
    const int32_t to = country_slot_for_handle(row.to_handle);
    if (from < 0 || to < 0) return;
    const auto withdrawn = [&] { note_diplomacy(DIPLO_NOTE_VOID, row.from_handle, row.to_handle, row.kind, 0, day); };
    switch (row.kind) {
        case DIPLO_PROPOSE_OPEN_BORDERS:
        case DIPLO_PROPOSE_NON_AGGRESSION:
        case DIPLO_PROPOSE_ALLIANCE:
        case DIPLO_PROPOSE_DEFENSIVE_PACT:
        case DIPLO_PROPOSE_TRADE_AGREEMENT: {
            const uint8_t treaty_kind = row.kind == DIPLO_PROPOSE_DEFENSIVE_PACT ? DIPLO_TREATY_DEFENSIVE_PACT
                : row.kind == DIPLO_PROPOSE_TRADE_AGREEMENT ? DIPLO_TREATY_TRADE_AGREEMENT : row.kind;
            if (accept) {
                if (treaty_block_reason(from, to, treaty_kind, day)) return withdrawn();
                sign_treaty(treaty_kind, row.from_handle, row.to_handle, day);
                confirmed();
                return;
            }
            break;
        }
        case DIPLO_PROPOSE_GIFT:
            if (accept) {
                if (gift_block_reason(from, to, row.amount)) return withdrawn();
                start_payment(0, row.from_handle, row.to_handle, row.amount,
                              gift_gain(from, to, row.amount, day), -1);
                confirmed(_diplo_payments.back().id);
                return;
            }
            break;
        case DIPLO_PROPOSE_TRADE: {
            if (!accept) {
                ensure_diplo_directed(row.from_handle, row.to_handle).trade_refused_until =
                    day + DIPLOMACY_REFUSAL_DAYS;
                if (cmd.count == 0)
                    note_diplomacy(DIPLO_NOTE_TRADE_REFUSED, row.to_handle, row.from_handle, 0, 0, day);
                return;
            }
            std::vector<DiplomacyTradeItem> items;
            if (!decode_trade_items(row.ints, row.longs, items)) return withdrawn();
            const DiplomacyTradeEvaluation ev = evaluate_trade_offer(from, to, items, _last_digest);
            if (!ev.valid) return withdrawn();
            // Check cash payment item (at most one direction after validation).
            uint64_t payer = 0, receiver = 0;
            int64_t cash_amount = 0;
            for (const DiplomacyTradeItem &it : items) {
                if (it.kind != DIPLO_ITEM_CASH) continue;
                payer = it.side == 0 ? row.from_handle : row.to_handle;
                receiver = it.side == 0 ? row.to_handle : row.from_handle;
                cash_amount = it.amount;
            }
            if (cash_amount > 0) {
                DiplomacyPayment pay;
                pay.id = _next_payment_id++;
                pay.treaty = DIPLO_PAYMENT_TRADE_BUNDLE;
                pay.from_handle = payer;
                pay.to_handle = receiver;
                pay.amount = cash_amount;
                pay.gain = 0;
                pay.caller = -1;
                pay.proposer_handle = row.from_handle;
                pay.target_handle = row.to_handle;
                pay.trade_items = std::move(items);
                _diplo_payments.push_back(pay);
                confirmed(pay.id);
                MilitaryIntent cash;
                cash.kind = MILITARY_INTENT_TRANSFER_CASH;
                cash.count = 1;
                cash.country_a = payer;
                cash.country_b = receiver;
                cash.amount = cash_amount;
                cash.source_id = pay.source();
                _war_intents.push_back(cash);
                ++_diplomacy_revision;
                return;
            }
            commit_trade_bundle(row.from_handle, row.to_handle, items, day);
            confirmed();
            return;
        }
        case DIPLO_PROPOSE_PEACE: {
            MilitaryWar *war = find_war(row.war_id);
            if (!war || !war->active) return withdrawn();
            if (!accept) {
                (from == war->attacker_slot ? war->last_rejected_offer_day_a : war->last_rejected_offer_day_b) = day;
                note_diplomacy(DIPLO_NOTE_PEACE_REFUSED, row.to_handle, row.from_handle, 0, row.war_id, day);
                return;
            }
            MilitaryCommand terms;
            terms.op = MCMD_PEACE_PROPOSE;
            terms.country = row.from_handle;
            terms.other = uint64_t(uint32_t(row.war_id));
            terms.ints = row.ints;
            terms.longs = row.longs;
            if (peace_command_error(terms)) return withdrawn();
            execute_treaty(*war, row.ints, row.longs, from, day, _war_intents);
            confirmed();
            return;
        }
        case DIPLO_PROPOSE_CALL_TO_ARMS: {
            const MilitaryWar *war = find_war(row.war_id);
            const int32_t enemy = !war ? -1 : war->attacker_slot == from ? war->defender_slot : war->attacker_slot;
            const bool bound = are_allies(from, to) ||
                (row.join_reason == WAR_JOIN_ALLY_DEFENSIVE && has_defensive_pact(from, to));
            if (!war || !war->active || !bound) return withdrawn();
            if (!accept) return refuse_call(to, from, row.join_reason, day);
            if (war_eligibility(to, enemy, day).barrier != DIPLO_WAR_ALLOWED) return withdrawn();
            const uint64_t coalition = war->coalition_id;
            const int32_t lead = war->id;
            join_war(to, enemy, lead, coalition, row.join_reason, day);
            adjust_reputation(row.to_handle, row.join_reason == WAR_JOIN_ALLY_DEFENSIVE ? 8 : 4);
            note_diplomacy(DIPLO_NOTE_JOINED, row.to_handle, row.from_handle, row.join_reason, lead, day);
            confirmed();
            return;
        }
        default: return;
    }
    const size_t ref_idx = row.kind == DIPLO_PROPOSE_DEFENSIVE_PACT ? 4
        : row.kind == DIPLO_PROPOSE_TRADE_AGREEMENT ? 5 : size_t(row.kind - 1);
    if (ref_idx < 6)
        ensure_diplo_directed(row.from_handle, row.to_handle).refused_until[ref_idx] = day + DIPLOMACY_REFUSAL_DAYS;
    if (cmd.count == 0) note_diplomacy(DIPLO_NOTE_REFUSED, row.to_handle, row.from_handle, row.kind, 0, day);
}

void MilitaryCore::withdraw_void_proposals(int64_t day) {
    if (_diplo_proposals.empty()) return;
    const auto stale = [&](const DiplomacyProposal &row) {
        const int32_t from = country_slot_for_handle(row.from_handle), to = country_slot_for_handle(row.to_handle);
        const auto gone = [&](int32_t slot, uint64_t handle) {
            return slot < 0 || (size_t)slot >= _last_digest.country_handle.size() ||
                   _last_digest.country_handle[(size_t)slot] != handle;
        };
        if (gone(from, row.from_handle) || gone(to, row.to_handle)) return true;
        if (row.kind <= DIPLO_PROPOSE_ALLIANCE || row.kind == DIPLO_PROPOSE_DEFENSIVE_PACT ||
            row.kind == DIPLO_PROPOSE_TRADE_AGREEMENT) {
            const uint8_t tk = row.kind == DIPLO_PROPOSE_DEFENSIVE_PACT ? DIPLO_TREATY_DEFENSIVE_PACT
                : row.kind == DIPLO_PROPOSE_TRADE_AGREEMENT ? DIPLO_TREATY_TRADE_AGREEMENT : row.kind;
            return treaty_block_reason(from, to, tk, day) != nullptr ||
                   (treaty_in_force(from, to, tk, day) &&
                    !treaty_renewable(from, to, tk, day));
        }
        if (row.kind == DIPLO_PROPOSE_GIFT) return at_war(from, to) || any_embargo_between(from, to);
        if (row.kind == DIPLO_PROPOSE_TRADE) {
            std::vector<DiplomacyTradeItem> items;
            if (!decode_trade_items(row.ints, row.longs, items)) return true;
            return !evaluate_trade_offer(from, to, items, _last_digest).valid;
        }
        const MilitaryWar *war = find_war_const(row.war_id);
        if (!war || !war->active) return true;
        if (row.kind == DIPLO_PROPOSE_PEACE) return false;
        const int32_t enemy = war->attacker_slot == from ? war->defender_slot : war->attacker_slot;
        const bool bound = are_allies(from, to) ||
            (row.join_reason == WAR_JOIN_ALLY_DEFENSIVE && has_defensive_pact(from, to));
        return !bound || war_eligibility(to, enemy, day).barrier != DIPLO_WAR_ALLOWED;
    };
    const auto keep = std::remove_if(_diplo_proposals.begin(), _diplo_proposals.end(), stale);
    if (keep == _diplo_proposals.end()) return;
    _diplo_proposals.erase(keep, _diplo_proposals.end());
    ++_diplomacy_revision;
}

// --------------------------------------------------------- gifts and payments

int64_t MilitaryCore::gift_cost(int32_t from, int32_t tier) const {
    if (tier < 0 || tier > 2) return 0;
    const int64_t units = mul_div(annual_revenue_q16(from), DIPLOMACY_GIFT_BP[tier], 10000) / MILITARY_MONEY_SCALE;
    return units * MILITARY_MONEY_SCALE; // whole currency units, 0 without income
}

// Cap a gift at the receiver's annual revenue so rich givers never pay past
// the maximum goodwill gain. Unknown receiver income keeps the giver's tier.
int64_t MilitaryCore::gift_cost(int32_t from, int32_t to, int32_t tier) const {
    const int64_t raw = gift_cost(from, tier);
    if (raw <= 0) return 0;
    const int64_t receiver_income = annual_revenue_q16(to);
    if (receiver_income <= 0) return raw;
    const int64_t cap_units = std::max<int64_t>(1, receiver_income / MILITARY_MONEY_SCALE);
    return std::min(raw, cap_units * MILITARY_MONEY_SCALE);
}

// Measured against the receiver's income: the same purse impresses a small
// country more. When the receiver has no annual tax window yet, fall back to
// the giver's income so a 1-coin floor does not instantly max out goodwill.
// Each further gift inside a year is worth half the last one.
int32_t MilitaryCore::gift_gain(int32_t from, int32_t to, int64_t amount, int64_t day) const {
    if (amount <= 0) return 0;
    const int64_t receiver_income = annual_revenue_q16(to);
    const int64_t income = std::max<int64_t>(MILITARY_MONEY_SCALE,
                                             receiver_income > 0 ? receiver_income : annual_revenue_q16(from));
    const int64_t share_bp = amount >= income ? 10000 : mul_div(amount, 10000, income);
    int64_t raw = 0;
    if (share_bp <= 500) {
        raw = 2 + share_bp / 50;                     // 0..5%   -> 2..12
    } else if (share_bp <= 1500) {
        raw = 12 + (share_bp - 500) / 100;           // 5..15%  -> 12..22
    } else if (share_bp <= 5000) {
        raw = 22 + (share_bp - 1500) / 700;          // 15..50% -> 22..27
    } else {
        raw = 27 + (share_bp - 5000) / 1600;         // 50..100% -> 27..30
    }
    const int32_t full = (int32_t)std::clamp<int64_t>(raw, 3, DIPLOMACY_GIFT_MAX_GAIN);
    const auto *row = find_diplo_directed(country_handle_for_slot(from), country_handle_for_slot(to));
    if (!row || row->last_gift_day < 0 || day - row->last_gift_day >= DIPLOMACY_GIFT_MEMORY_DAYS) return full;
    return std::max(1, full >> std::min<int32_t>(row->gift_streak, 5));
}

const char *MilitaryCore::gift_block_reason(int32_t from, int32_t to, int64_t amount) const {
    if (at_war(from, to)) return "at_war";
    if (any_embargo_between(from, to)) return "embargo_active";
    if (amount <= 0) return "gift_no_income";
    if (last_country_cash(from) < amount) return "gift_treasury_short";
    const uint64_t giver = country_handle_for_slot(from), receiver = country_handle_for_slot(to);
    for (const DiplomacyPayment &row : _diplo_payments)
        if (!row.treaty && row.from_handle == giver && row.to_handle == receiver) return "gift_on_the_way";
    return nullptr;
}

bool MilitaryCore::treaty_renewable(int32_t a, int32_t b, uint8_t kind, int64_t day) const {
    const int64_t until = kind == DIPLO_TREATY_NON_AGGRESSION ? non_aggression_until(a, b)
                        : kind == DIPLO_TREATY_TRADE_AGREEMENT ? trade_agreement_until(a, b) : -1;
    return until > day && until - day <= DIPLOMACY_RENEWAL_DAYS;
}

bool MilitaryCore::deal_pending(uint64_t a, uint64_t b) const {
    for (const DiplomacyPayment &row : _diplo_payments)
        if (row.treaty && ((row.from_handle == a && row.to_handle == b) || (row.from_handle == b && row.to_handle == a)))
            return true;
    return false;
}

void MilitaryCore::start_payment(uint8_t treaty, uint64_t from, uint64_t to, int64_t amount, int32_t gain,
                                 int64_t caller) {
    const DiplomacyPayment row{_next_payment_id++, treaty, from, to, amount, gain, caller};
    _diplo_payments.push_back(row);
    MilitaryIntent cash;
    cash.kind = MILITARY_INTENT_TRANSFER_CASH;
    cash.count = 1; // the whole sum or none of it
    cash.country_a = from;
    cash.country_b = to;
    cash.amount = amount;
    cash.source_id = row.source();
    _war_intents.push_back(cash);
    ++_diplomacy_revision;
}

void MilitaryCore::settle_diplomacy_payment(const MilitaryIntentReceipt &receipt) {
    const auto it = std::find_if(_diplo_payments.begin(), _diplo_payments.end(), [&](const auto &row) {
        return row.source() == receipt.source_id && row.from_handle == receipt.country_handle;
    });
    if (it == _diplo_payments.end()) return;
    const DiplomacyPayment row = *it;
    _diplo_payments.erase(it);
    ++_diplomacy_revision;
    const bool paid = receipt.ok && receipt.committed_amount == row.amount;
    if (row.caller < 0) _report.orders.envoy_payments.push_back({row.from_handle, row.to_handle, row.id, paid});
    if (!paid) {
        note_diplomacy(DIPLO_NOTE_PAYMENT_FAILED, row.from_handle, row.to_handle, row.treaty, row.amount, _last_day);
    } else if (row.treaty == DIPLO_PAYMENT_TRADE_BUNDLE) {
        commit_trade_bundle(row.proposer_handle, row.target_handle, row.trade_items, _last_day);
    } else if (row.treaty) {
        // War, embargo and rival deals are barred while the money travels, so
        // nothing can have made this treaty impossible in the meantime.
        sign_treaty(row.treaty, row.from_handle, row.to_handle, _last_day);
    } else {
        DiplomacyDirectedRow &dir = ensure_diplo_directed(row.from_handle, row.to_handle);
        const bool recent = dir.last_gift_day >= 0 && _last_day - dir.last_gift_day < DIPLOMACY_GIFT_MEMORY_DAYS;
        dir.gift_streak = recent ? uint8_t(std::min(5, dir.gift_streak + 1)) : 1;
        dir.last_gift_day = _last_day;
        adjust_dynamic_opinion(row.to_handle, row.from_handle, row.gain);
        note_diplomacy(DIPLO_NOTE_GIFT, row.from_handle, row.to_handle, uint8_t(row.gain), row.amount, _last_day);
    }
    if (row.caller >= 0) {
        const char *cmd_name = row.treaty ? "diplomacy.propose_trade" : "diplomacy.send_gift";
        _player_command_rejections.push_back({cmd_name, row.caller, paid ? "ok" : "diplomacy_payment_failed", paid});
    }
}

// ------------------------------------------------------------- alliance wars

bool MilitaryCore::ally_will_join(int32_t ally, int32_t caller, int32_t enemy, bool defensive) const {
    int32_t score = (defensive ? 40 : 0) + compute_opinion(ally, caller, _last_digest).total / 2;
    for (const MilitaryWar &war : _wars)
        if (war.active && (war.attacker_slot == ally || war.defender_slot == ally)) score -= 30;
    if (country_power(enemy) > 2 * std::max<int64_t>(1, country_power(ally))) score -= 20;
    return score >= 20;
}

void MilitaryCore::join_war(int32_t ally, int32_t enemy, int32_t lead_war_id, uint64_t coalition_id, uint8_t reason,
                            int64_t day) {
    const uint64_t h_ally = country_handle_for_slot(ally), h_enemy = country_handle_for_slot(enemy);
    if (find_diplo_treaty(h_ally, h_enemy)) {
        DiplomacyTreatyRow &tr = ensure_diplo_treaty(h_ally, h_enemy);
        tr.open_borders = 0;
        tr.open_borders_since = -1;
    }
    adjust_dynamic_opinion(h_enemy, h_ally, -25);
    ++_diplomacy_revision;
    MilitaryWar war;
    war.id = next_war_id();
    war.attacker_slot = ally;
    war.defender_slot = enemy;
    war.attacker_handle = h_ally;
    war.defender_handle = h_enemy;
    war.start_day = day;
    war.active = 1;
    war.coalition_id = coalition_id;
    war.lead_war_id = lead_war_id;
    war.join_reason = reason;
    _wars.push_back(war);
    if (_terrain.cell_count > 0 && !_last_digest.cell_owner_slot.empty()) {
        std::vector<int32_t> border_cells;
        for (int32_t cell = 0; cell < _terrain.cell_count; ++cell) {
            const int32_t controller = controller_of(cell);
            const int32_t holder = controller >= 0 ? controller :
                (size_t)cell < _last_digest.cell_owner_slot.size() ? _last_digest.cell_owner_slot[(size_t)cell] : -1;
            if (holder == ally || holder == enemy) border_cells.push_back(cell);
        }
        if (!border_cells.empty()) update_front_cells(border_cells);
    }
    MilitaryEvent event;
    event.day = day;
    event.type = MILITARY_EVENT_WAR_DECLARED;
    event.war_id = war.id;
    event.payload_schema = 20;
    event.cell = -1;
    event.i0 = uint32_t(ally);
    event.i1 = uint32_t(enemy);
    event.i2 = uint32_t(war.id);
    event.i3 = military_war_reason(reason, lead_war_id);
    push_event(event);
}

void MilitaryCore::refuse_call(int32_t ally, int32_t caller, uint8_t reason, int64_t day) {
    const uint64_t h_ally = country_handle_for_slot(ally), h_caller = country_handle_for_slot(caller);
    if (reason == WAR_JOIN_ALLY_DEFENSIVE) {
        DiplomacyTreatyRow &tr = ensure_diplo_treaty(h_ally, h_caller);
        if (tr.alliance) dissolve_alliance(tr, h_ally, h_caller, day, 40);
        if (tr.defensive_pact) dissolve_defensive_pact(tr, h_ally, h_caller, day, 35);
    } else {
        adjust_dynamic_opinion(h_caller, h_ally, -15);
        adjust_reputation(h_ally, -5);
    }
    ++_diplomacy_revision;
    note_diplomacy(DIPLO_NOTE_STAYED_OUT, h_ally, h_caller, reason, 0, day);
}

// The principals have made peace. Each ally then decides for itself, on even
// terms: nobody may sign away another country's land or money.
void MilitaryCore::offer_coalition_peace(int32_t lead_war_id, int64_t day) {
    const std::vector<int32_t> white = {MPEACE_WHITE, 0, 0};
    const std::vector<int64_t> nothing = {0};
    for (size_t i = 0; i < _wars.size(); ++i) {
        const MilitaryWar war = _wars[i];
        if (!war.active || war.id == lead_war_id || war.lead_war_id != lead_war_id) continue;
        const auto willing = [&](int32_t slot) {
            return human_country(slot) || war_score(war.id, slot) <= 25 * int64_t(MILITARY_Q16);
        };
        if (!willing(war.attacker_slot) || !willing(war.defender_slot)) continue;
        const bool ask_attacker = human_country(war.attacker_slot), ask_defender = human_country(war.defender_slot);
        if (!ask_attacker && !ask_defender) {
            execute_treaty(_wars[i], white, nothing, war.attacker_slot, day, _war_intents);
            continue;
        }
        DiplomacyProposal offer;
        offer.kind = DIPLO_PROPOSE_PEACE;
        offer.war_id = war.id;
        offer.from_handle = ask_attacker ? war.defender_handle : war.attacker_handle;
        offer.to_handle = ask_attacker ? war.attacker_handle : war.defender_handle;
        offer.ints = white;
        offer.longs = nothing;
        send_proposal(std::move(offer), day);
    }
}

} // namespace pk
