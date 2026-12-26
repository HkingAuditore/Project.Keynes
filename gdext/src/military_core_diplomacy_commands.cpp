// military_core_diplomacy_commands.cpp - executes treaty, embargo and tariff
// orders on their effective day and answers the player who sent them.

#include "military_core.h"
#include "military_core_internal.h"

#include <algorithm>
#include <cstring>

namespace pk {

namespace {

inline int32_t clamp_i32(int32_t v, int32_t lo, int32_t hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

} // namespace

// A gift or a paid treaty is answered when its money arrives, not before.
static constexpr char kAnswerLater[] = "answer_later";

// Every player order ends in exactly one receipt. `longs` carries the player's
// sequence; AI and internal orders leave it empty and stay silent.
void MilitaryCore::apply_diplomacy_command(const MilitaryCommand &cmd, int64_t day) {
    if (cmd.op == MCMD_DIPLOMACY_RESPOND) return respond_proposal(cmd, day);
    static constexpr const char *names[] = {
        "diplomacy.open_borders", "diplomacy.non_aggression", "diplomacy.alliance",
        "diplomacy.embargo", "diplomacy.tariff_default", "diplomacy.tariff_good",
        "diplomacy.set_trade_stance", "", "diplomacy.send_gift", "diplomacy.propose_deal",
        "diplomacy.defensive_pact", "diplomacy.trade_agreement", "diplomacy.propose_trade"};
    const char *refused = execute_diplomacy_command(cmd, day);
    const int64_t caller = cmd.op == MCMD_DIPLOMACY_TRADE_PROPOSE
        ? (cmd.value > 0 ? cmd.value : -1)
        : (cmd.longs.empty() ? -1 : cmd.longs.front());
    if (caller < 0 || (refused && std::strcmp(refused, kAnswerLater) == 0)) return;
    _player_command_rejections.push_back({names[cmd.op - MCMD_DIPLOMACY_OPEN_BORDERS], caller,
        refused ? refused : "ok", refused == nullptr});
}

void MilitaryCore::dissolve_alliance(DiplomacyTreatyRow &treaty, uint64_t leaver, uint64_t other,
                                     int64_t day, int32_t penalty) {
    treaty.alliance = 0;
    treaty.alliance_since = -1;
    treaty.alliance_cooldown_until = day + DIPLOMACY_ALLIANCE_COOLDOWN_DAYS;
    adjust_dynamic_opinion(other, leaver, -penalty);
    adjust_reputation(leaver, penalty >= 40 ? -20 : -12);
}

void MilitaryCore::dissolve_defensive_pact(DiplomacyTreatyRow &treaty, uint64_t leaver, uint64_t other,
                                           int64_t day, int32_t penalty) {
    treaty.defensive_pact = 0;
    treaty.defensive_pact_since = -1;
    treaty.defensive_pact_cooldown_until = day + DIPLOMACY_DEFENSIVE_COOLDOWN_DAYS;
    adjust_dynamic_opinion(other, leaver, -penalty);
    adjust_reputation(leaver, penalty >= 35 ? -15 : -8);
}

void MilitaryCore::set_embargo(uint64_t from, uint64_t to, bool enable, int64_t day) {
    DiplomacyDirectedRow &dir = ensure_diplo_directed(from, to);
    if (dir.embargo == (enable ? 1 : 0)) return;
    dir.embargo = enable ? 1 : 0;
    dir.trade_policy_day = day;
    adjust_dynamic_opinion(to, from, enable ? -20 : 10);
    if (enable) {
        if (dir.embargo_lift_lock_until > day) {
            dir.embargo_lift_lock_until = -1;
            adjust_dynamic_opinion(to, from, -15);
            adjust_reputation(from, -10);
        }
        const int32_t s_from = country_slot_for_handle(from), s_to = country_slot_for_handle(to);
        if (are_allies(s_from, s_to))
            dissolve_alliance(ensure_diplo_treaty(from, to), from, to, day);
        if (has_defensive_pact(s_from, s_to))
            dissolve_defensive_pact(ensure_diplo_treaty(from, to), from, to, day);
        if (has_trade_agreement(s_from, s_to, day)) {
            DiplomacyTreatyRow &tr = ensure_diplo_treaty(from, to);
            tr.trade_agreement = 0;
            tr.trade_agreement_until = -1;
            tr.trade_agreement_cooldown_until = day + DIPLOMACY_TRADE_AGREEMENT_COOLDOWN_DAYS;
            adjust_dynamic_opinion(to, from, -20);
            adjust_reputation(from, -10);
            note_diplomacy(DIPLO_NOTE_BROKEN, from, to, DIPLO_TREATY_TRADE_AGREEMENT, 0, day);
        }
    }
    ++_diplomacy_revision;
}

void MilitaryCore::set_tariff(uint64_t from, uint64_t to, int32_t bp, int64_t day, int32_t direction) {
    DiplomacyDirectedRow &dir = ensure_diplo_directed(from, to);
    bool changed = false;
    if (direction == DIPLO_TARIFF_BOTH || direction == DIPLO_TARIFF_IMPORT) {
        if (dir.tariff_default_bp != bp) {
            dir.tariff_default_bp = bp;
            changed = true;
        }
    }
    if (direction == DIPLO_TARIFF_BOTH || direction == DIPLO_TARIFF_EXPORT) {
        if (dir.export_tariff_default_bp != bp) {
            dir.export_tariff_default_bp = bp;
            changed = true;
        }
    }
    if (!changed) return;
    dir.trade_policy_day = day;
    const int32_t effective_max = std::max(dir.tariff_default_bp, dir.export_tariff_default_bp);
    if (dir.tariff_lock_until > day && effective_max > dir.tariff_lock_max_bp) {
        dir.tariff_lock_until = -1;
        dir.tariff_lock_max_bp = DIPLOMACY_TARIFF_MAX_BP;
        adjust_dynamic_opinion(to, from, -15);
        adjust_reputation(from, -10);
    }
    if (effective_max > DIPLOMACY_TRADE_AGREEMENT_TARIFF_BP &&
        has_trade_agreement(country_slot_for_handle(from), country_slot_for_handle(to), day)) {
        DiplomacyTreatyRow &tr = ensure_diplo_treaty(from, to);
        tr.trade_agreement = 0;
        tr.trade_agreement_until = -1;
        tr.trade_agreement_cooldown_until = day + DIPLOMACY_TRADE_AGREEMENT_COOLDOWN_DAYS;
        adjust_dynamic_opinion(to, from, -20);
        adjust_reputation(from, -10);
        note_diplomacy(DIPLO_NOTE_BROKEN, from, to, DIPLO_TREATY_TRADE_AGREEMENT, 0, day);
    }
    ++_diplomacy_revision;
}

// Open borders, pact and alliance share one path: end it, or ask for it. A
// human target is asked through an envoy; an AI answers at once.
const char *MilitaryCore::execute_treaty_command(const MilitaryCommand &cmd, int32_t actor, int32_t target,
                                                 int64_t day) {
    uint8_t kind = 0;
    if (cmd.op == MCMD_DIPLOMACY_DEAL) kind = uint8_t(cmd.count);
    else if (cmd.op == MCMD_DIPLOMACY_DEFENSIVE_PACT) kind = DIPLO_TREATY_DEFENSIVE_PACT;
    else if (cmd.op == MCMD_DIPLOMACY_TRADE_AGREEMENT) kind = DIPLO_TREATY_TRADE_AGREEMENT;
    else kind = uint8_t(cmd.op - MCMD_DIPLOMACY_OPEN_BORDERS + 1);
    const bool deal = cmd.op == MCMD_DIPLOMACY_DEAL;
    const uint64_t ha = cmd.country, hb = cmd.other;
    const bool standing = treaty_in_force(actor, target, kind, day);
    if (!deal && cmd.count == 0) {
        if (!standing) return nullptr;
        DiplomacyTreatyRow &tr = ensure_diplo_treaty(ha, hb);
        if (kind == DIPLO_TREATY_OPEN_BORDERS) {
            tr.open_borders = 0;
            tr.open_borders_since = -1;
            tr.open_borders_withdrawal_until = day + 90;
            adjust_dynamic_opinion(hb, ha, -10);
        } else if (kind == DIPLO_TREATY_NON_AGGRESSION) {
            // Breaking a pact bars war for a year and is long remembered.
            tr.non_aggression = 0;
            tr.non_aggression_until = -1;
            tr.nap_cooldown_until = day + DIPLOMACY_BREACH_COOLDOWN_DAYS;
            adjust_dynamic_opinion(hb, ha, -35);
            adjust_reputation(ha, -15);
        } else if (kind == DIPLO_TREATY_DEFENSIVE_PACT) {
            dissolve_defensive_pact(tr, ha, hb, day);
        } else if (kind == DIPLO_TREATY_TRADE_AGREEMENT) {
            tr.trade_agreement = 0;
            tr.trade_agreement_until = -1;
            tr.trade_agreement_cooldown_until = day + DIPLOMACY_TRADE_AGREEMENT_COOLDOWN_DAYS;
            adjust_dynamic_opinion(hb, ha, -20);
            adjust_reputation(ha, -10);
        } else {
            dissolve_alliance(tr, ha, hb, day);
        }
        ++_diplomacy_revision;
        note_diplomacy(DIPLO_NOTE_BROKEN, ha, hb, kind, 0, day);
        return nullptr;
    }
    const bool renewing =
        (kind == DIPLO_TREATY_NON_AGGRESSION && standing &&
         non_aggression_until(actor, target) - day <= DIPLOMACY_RENEWAL_DAYS) ||
        (kind == DIPLO_TREATY_TRADE_AGREEMENT && standing &&
         trade_agreement_until(actor, target) - day <= DIPLOMACY_RENEWAL_DAYS);
    if (standing && !renewing) return nullptr;
    if (const char *blocked = treaty_block_reason(actor, target, kind, day)) return blocked;
    if (human_country(target)) {
        if (deal) return "deal_not_available";
        DiplomacyProposal envoy;
        envoy.kind = kind == DIPLO_TREATY_DEFENSIVE_PACT ? DIPLO_PROPOSE_DEFENSIVE_PACT
                   : kind == DIPLO_TREATY_TRADE_AGREEMENT ? DIPLO_PROPOSE_TRADE_AGREEMENT : kind;
        envoy.from_handle = ha;
        envoy.to_handle = hb;
        send_proposal(std::move(envoy), day);
        return nullptr;
    }
    const DiplomacyAcceptanceResult answer = evaluate_treaty_acceptance(actor, target, kind, _last_digest);
    const int32_t bonus = deal ? deal_bonus(cmd.value, annual_revenue_q16(target)) : 0;
    if (!answer.accepted && answer.score + bonus < answer.threshold) {
        note_diplomacy(DIPLO_NOTE_REFUSED, hb, ha, kind, 0, day);
        return answer.primary_reason;
    }
    if (!deal) {
        sign_treaty(kind, ha, hb, day);
        return nullptr;
    }
    // Unpaid reparations may reopen the war while the money is on its way.
    for (const MilitaryReparation &row : _reparations)
        if ((row.payer == ha && row.receiver == hb) || (row.payer == hb && row.receiver == ha))
            return "deal_reparations_due";
    if (last_country_cash(actor) < cmd.value) return "gift_treasury_short";
    start_payment(kind, ha, hb, cmd.value, 0, cmd.longs.empty() ? -1 : cmd.longs.front());
    return kAnswerLater;
}

// Returns null once the requested state holds, or the reason it was refused.
const char *MilitaryCore::execute_diplomacy_command(const MilitaryCommand &cmd, int64_t day) {
    const int32_t actor = country_slot_for_handle(cmd.country);
    const int32_t target = country_slot_for_handle(cmd.other);
    if (actor < 0 || target < 0 || actor == target) return "command_country_unknown";
    // Slots outlive their country; the committed view knows who still exists.
    if ((size_t)target >= _last_digest.country_handle.size() ||
        _last_digest.country_handle[(size_t)target] != cmd.other) return "command_country_unknown";
    const uint64_t ha = cmd.country;
    const uint64_t hb = cmd.other;

    switch (cmd.op) {
        case MCMD_DIPLOMACY_OPEN_BORDERS:
        case MCMD_DIPLOMACY_NON_AGGRESSION:
        case MCMD_DIPLOMACY_ALLIANCE:
        case MCMD_DIPLOMACY_DEFENSIVE_PACT:
        case MCMD_DIPLOMACY_TRADE_AGREEMENT:
        case MCMD_DIPLOMACY_DEAL:
            return execute_treaty_command(cmd, actor, target, day);
        case MCMD_DIPLOMACY_TRADE_PROPOSE:
            return execute_trade_command(cmd, actor, target, day);
        case MCMD_DIPLOMACY_EMBARGO:
        case MCMD_DIPLOMACY_TRADE_STANCE: {
            // One order for the whole stance: never an embargo lifted with the
            // tariff still pending, or the reverse.
            const bool whole = cmd.op == MCMD_DIPLOMACY_TRADE_STANCE;
            if (whole && (cmd.count < 0 || cmd.count > DIPLO_TRADE_EMBARGO)) return "command_bad_stance";
            const bool embargo = whole ? cmd.count == DIPLO_TRADE_EMBARGO : cmd.count != 0;
            if (embargo && deal_pending(ha, hb)) return "deal_pending";
            const uint64_t before = _diplomacy_revision;
            set_embargo(ha, hb, embargo, day);
            if (whole && !embargo) set_tariff(ha, hb, DIPLOMACY_STANCE_BP[cmd.count], day);
            if (_diplomacy_revision != before)
                note_diplomacy(DIPLO_NOTE_TRADE, ha, hb,
                               embargo ? DIPLO_TRADE_EMBARGO : whole ? uint8_t(cmd.count) : DIPLO_TRADE_NORMAL, 0, day);
            return nullptr;
        }
        case MCMD_DIPLOMACY_GIFT: {
            const int64_t amount = gift_cost(actor, int32_t(cmd.count));
            if (const char *blocked = gift_block_reason(actor, target, amount)) return blocked;
            if (human_country(target)) {
                DiplomacyProposal envoy;
                envoy.kind = DIPLO_PROPOSE_GIFT;
                envoy.from_handle = ha;
                envoy.to_handle = hb;
                envoy.amount = amount;
                send_proposal(std::move(envoy), day);
                return nullptr;
            }
            start_payment(0, ha, hb, amount, gift_gain(actor, target, amount, day),
                          cmd.longs.empty() ? -1 : cmd.longs.front());
            return kAnswerLater;
        }
        case MCMD_DIPLOMACY_TARIFF_DEFAULT: {
            const int32_t direction = (cmd.count == DIPLO_TARIFF_IMPORT || cmd.count == DIPLO_TARIFF_EXPORT)
                ? cmd.count : DIPLO_TARIFF_BOTH;
            set_tariff(ha, hb, clamp_i32(static_cast<int32_t>(cmd.value), DIPLOMACY_TARIFF_MIN_BP,
                                         DIPLOMACY_TARIFF_MAX_BP), day, direction);
            return nullptr;
        }
        case MCMD_DIPLOMACY_TARIFF_GOOD: {
            const int32_t good_id = cmd.count;
            if (good_id < 0) return "command_bad_good";
            const int32_t raw_dir = cmd.ints.empty() ? DIPLO_TARIFF_BOTH : cmd.ints[0];
            const int32_t direction = (raw_dir == DIPLO_TARIFF_IMPORT || raw_dir == DIPLO_TARIFF_EXPORT)
                ? raw_dir : DIPLO_TARIFF_BOTH;
            const bool is_clear = cmd.value == -1 || cmd.value == DIPLOMACY_TARIFF_UNSET ||
                                  cmd.value < DIPLOMACY_TARIFF_MIN_BP;
            const int32_t bp = is_clear
                ? DIPLOMACY_TARIFF_UNSET
                : clamp_i32(static_cast<int32_t>(cmd.value), DIPLOMACY_TARIFF_MIN_BP, DIPLOMACY_TARIFF_MAX_BP);
            DiplomacyDirectedRow &dir = ensure_diplo_directed(ha, hb);
            auto &list = dir.good_tariffs;
            for (auto it = list.begin(); it != list.end(); ++it) {
                if (it->good_id != good_id) continue;
                bool changed = false;
                if (direction == DIPLO_TARIFF_BOTH || direction == DIPLO_TARIFF_IMPORT) {
                    if (it->import_mult_bp != bp) {
                        it->import_mult_bp = bp;
                        changed = true;
                    }
                }
                if (direction == DIPLO_TARIFF_BOTH || direction == DIPLO_TARIFF_EXPORT) {
                    if (it->export_mult_bp != bp) {
                        it->export_mult_bp = bp;
                        changed = true;
                    }
                }
                if (it->import_mult_bp == DIPLOMACY_TARIFF_UNSET && it->export_mult_bp == DIPLOMACY_TARIFF_UNSET) {
                    list.erase(it);
                    changed = true;
                }
                if (changed) ++_diplomacy_revision;
                return nullptr;
            }
            if (is_clear) return nullptr;
            DiplomacyGoodTariff entry;
            entry.good_id = good_id;
            if (direction == DIPLO_TARIFF_BOTH || direction == DIPLO_TARIFF_IMPORT) entry.import_mult_bp = bp;
            if (direction == DIPLO_TARIFF_BOTH || direction == DIPLO_TARIFF_EXPORT) entry.export_mult_bp = bp;
            list.push_back(entry);
            std::sort(list.begin(), list.end(),
                      [](const DiplomacyGoodTariff &a, const DiplomacyGoodTariff &b) {
                          return a.good_id < b.good_id;
                      });
            ++_diplomacy_revision;
            return nullptr;
        }
        default:
            return "command_unknown_op";
    }
}

} // namespace pk
