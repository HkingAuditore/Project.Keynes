// runtime_narrative_diplomacy.cpp - turns Military's proposals and dated
// relations into events. An event holds a proposal number, never a second copy
// of the bargain: Military checks and signs, this file only asks and reports.

#include "runtime_narrative.h"

#include "diplomacy_types.h"
#include "runtime_events_authority.h"

#include <algorithm>
#include <utility>

namespace pk {
using namespace godot;

namespace {

String text(const std::string &value) { return String::utf8(value.c_str()); }

String money(int64_t amount) { return String::num_int64(amount / 10000); }

String fill(String raw, const Dictionary &ctx) {
    const Array keys = ctx.keys();
    for (int64_t i = 0; i < keys.size(); ++i)
        raw = raw.replace(String("{") + String(keys[i]) + String("}"), String(ctx[keys[i]]));
    return raw;
}

const char *treaty_key(int32_t treaty) {
    switch (treaty) {
        case DIPLO_TREATY_OPEN_BORDERS: return "open_borders";
        case DIPLO_TREATY_NON_AGGRESSION: return "non_aggression";
        case DIPLO_TREATY_ALLIANCE: return "alliance";
        case DIPLO_TREATY_DEFENSIVE_PACT: return "defensive_pact";
        case DIPLO_TREATY_TRADE_AGREEMENT: return "trade_agreement";
    }
    return "gift";
}

const char *envoy_key(const NarrativeEnvoy &envoy) {
    if (envoy.kind == DIPLO_PROPOSE_PEACE) return "peace";
    if (envoy.kind == DIPLO_PROPOSE_CALL_TO_ARMS) return envoy.defensive ? "call_to_arms" : "call_to_attack";
    if (envoy.kind == DIPLO_PROPOSE_DEFENSIVE_PACT) return "defensive_pact";
    if (envoy.kind == DIPLO_PROPOSE_TRADE_AGREEMENT) return "trade_agreement";
    if (envoy.kind == DIPLO_PROPOSE_TRADE) return "trade";
    return treaty_key(envoy.kind);
}

bool is_diplomacy(const Dictionary &offer) {
    return String(Dictionary(offer.get("meta", Dictionary())).get("kind", "")) == "diplomacy";
}

} // namespace

bool RuntimeNarrative::diplomacy_reply(const Dictionary &record, NarrativeDiplomacyReply &reply) {
    if (!is_diplomacy(record)) return false;
    const Dictionary meta = record["meta"];
    reply.proposal = uint64_t(int64_t(meta.get("proposal_id", 0)));
    reply.kind = meta.get("proposal_kind", 0);
    reply.from = uint64_t(int64_t(meta.get("from_handle", 0)));
    return true;
}

std::vector<NarrativeDiplomacyReply> RuntimeNarrative::take_diplomacy_replies() {
    return std::exchange(_diplomacy_replies, {});
}

bool RuntimeNarrative::envoy_waiting() const {
    return is_diplomacy(_active) || std::any_of(_queue.begin(), _queue.end(), is_diplomacy);
}

void RuntimeNarrative::enqueue_diplomacy_offer(const NarrativeDay &input, const String &id, const Dictionary &meta,
        const Dictionary &ctx, int32_t opinion, const Array &terms) {
    const Dictionary wording = Dictionary(_catalog.diplomacy.get("events", Dictionary())).get(id, Dictionary());
    const Array bodies = wording.get("bodies", Array());
    // Warm, plain or cold, by what we feel for the sender.
    const int64_t tone = opinion >= 20 ? 0 : opinion > -20 ? 1 : 2;
    const auto option = [&](const char *key, const Array &extra) {
        const Dictionary source = wording.get(key, Dictionary());
        PackedStringArray lines;
        for (int64_t i = 0; i < extra.size(); ++i) lines.push_back(extra[i]);
        const Array authored = source.get("effects", Array());
        for (int64_t i = 0; i < authored.size(); ++i) lines.push_back(fill(authored[i], ctx));
        Dictionary outcome;
        outcome["probability_q16"] = 65536;
        outcome["probability_percent"] = 100;
        outcome["outcome_title"] = fill(source.get("done", ""), ctx);
        outcome["outcome_narrative"] = fill(source.get("after", ""), ctx);
        outcome["effect_summaries"] = lines;
        if (bool(source.get("costly", false))) outcome["costly"] = true;
        outcome["effects"] = Array();
        Array outcomes;
        outcomes.push_back(outcome);
        Dictionary row;
        row["text"] = fill(source.get("text", key), ctx);
        row["eligible"] = true;
        row["ineligible_reason"] = "";
        row["tooltip_hint"] = "";
        row["outcomes"] = outcomes;
        return row;
    };
    Array options;
    options.push_back(option("accept", terms));
    options.push_back(option("refuse", Array()));
    const int32_t cell = input.country.capital;
    const auto seat = input.sample(cell, false);
    Dictionary offer;
    offer["offer_id"] = _next_offer++;
    offer["offer_generation"] = _next_generation++;
    offer["event_id"] = String("evt.diplomacy.") + id;
    offer["status"] = "OPEN";
    offer["cell_idx"] = cell;
    offer["settlement_name"] = text(seat.settlement);
    offer["day"] = input.day;
    offer["date_text"] = date_text(input.day);
    offer["era_index"] = input.country.era;
    offer["title"] = fill(wording.get("title", id), ctx);
    offer["body_text"] = tone < bodies.size() ? fill(bodies[tone], ctx) : String();
    Array tags;
    tags.push_back(StringName("diplomacy"));
    offer["tags"] = tags;
    offer["chain_id"] = "";
    offer["chain_salt"] = 0;
    offer["meta"] = meta;
    offer["event_category"] = 1;
    offer["event_notification"] = false;
    offer["bypass_pacing"] = true;
    offer["one_shot"] = false;
    // Closing the prompt must never bind the country.
    offer["default_option_index"] = 1;
    offer["options"] = options;
    _queue.push_back(offer);
}

void RuntimeNarrative::enqueue_envoy(const NarrativeDay &input, const NarrativeEnvoy &envoy) {
    const auto &view = input.country.diplomacy;
    Dictionary meta;
    meta["kind"] = "diplomacy";
    meta["proposal_id"] = static_cast<int64_t>(envoy.proposal);
    meta["proposal_kind"] = envoy.kind;
    meta["from_handle"] = static_cast<int64_t>(envoy.from);
    meta["from_slot"] = static_cast<int32_t>(uint32_t(envoy.from));
    meta["from_name"] = text(view.name_of(envoy.from));
    meta["opinion"] = envoy.opinion;
    meta["war_id"] = envoy.war;
    meta["mandatory"] = envoy.kind == DIPLO_PROPOSE_PEACE || envoy.kind == DIPLO_PROPOSE_CALL_TO_ARMS;
    Dictionary ctx;
    ctx["from"] = meta["from_name"];
    ctx["enemy"] = text(view.name_of(envoy.enemy));
    ctx["goodwill"] = envoy.goodwill > 0 ? String("+") + String::num_int64(envoy.goodwill) : String::num_int64(envoy.goodwill);
    ctx["penalty"] = envoy.penalty;
    ctx["days"] = envoy.days;
    ctx["years"] = envoy.days / _days_per_year;
    ctx["amount"] = money(envoy.amount);
    ctx["our_name"] = text(input.country.name);
    const Dictionary wording = _catalog.diplomacy.get("terms", Dictionary());
    const Dictionary treaties = _catalog.diplomacy.get("treaties", Dictionary());
    const Dictionary trade_terms = _catalog.diplomacy.get("trade_terms", Dictionary());
    Array lines;
    if (envoy.kind == DIPLO_PROPOSE_TRADE) {
        for (size_t i = 0; i + 2 < envoy.terms.size(); i += 3) {
            const int32_t kind = envoy.terms[i], side = envoy.terms[i + 1], subject = envoy.terms[i + 2];
            const int64_t amount = i / 3 < envoy.term_amounts.size() ? envoy.term_amounts[i / 3] : 0;
            Dictionary term = ctx.duplicate();
            // side 0 = sender gives to player; side 1 = player gives to sender.
            const String dir_key = side == 0 ? String("get_") : String("give_");
            String tmpl_key;
            if (kind == DIPLO_ITEM_CASH) {
                term["amount"] = money(amount);
                tmpl_key = dir_key + String("cash");
            } else if (kind == DIPLO_ITEM_CELL) {
                const auto place = input.sample(subject, false);
                term["place"] = place.settlement.empty() ? String::utf8("边地") : text(place.settlement);
                tmpl_key = dir_key + String("cell");
            } else if (kind == DIPLO_ITEM_TREATY) {
                term["treaty"] = treaties.get(treaty_key(subject), "");
                tmpl_key = String("treaty");
            } else if (kind == DIPLO_ITEM_LIFT_EMBARGO) {
                tmpl_key = dir_key + String("lift_embargo");
            } else if (kind == DIPLO_ITEM_TARIFF_CAP) {
                term["rate"] = String::num_int64(subject / 100);
                tmpl_key = dir_key + String("tariff_cap");
            }
            const String tmpl = trade_terms.get(tmpl_key, "");
            if (!tmpl.is_empty()) lines.push_back(fill(tmpl, term));
        }
    } else {
        for (size_t i = 0; i + 2 < envoy.terms.size(); i += 3) {
            const int32_t kind = envoy.terms[i], subject = envoy.terms[i + 1];
            const int64_t amount = i / 3 < envoy.term_amounts.size() ? envoy.term_amounts[i / 3] : 0;
            Dictionary term = ctx.duplicate();
            // Peace terms: 1 and 6 name a cell, 5 a good, 4 a number of payments.
            if (kind == 1 || kind == 6) {
                const auto place = input.sample(subject, false);
                term["place"] = place.settlement.empty() ? String::utf8("边地") : text(place.settlement);
            }
            if (kind == 5 && subject >= 0 && size_t(subject) < _catalog.good_ids.size())
                term["good"] = _catalog.good_names.get(text(_catalog.good_ids[subject]), text(_catalog.good_ids[subject]));
            term["count"] = subject;
            term["amount"] = kind == 5 ? String::num_int64(amount / 1000) : money(amount);
            lines.push_back(fill(wording.get(String::num_int64(kind), ""), term));
        }
    }
    if (envoy.kind == DIPLO_PROPOSE_ALLIANCE && !envoy.enemies.empty()) {
        PackedStringArray enemies;
        for (const uint64_t enemy : envoy.enemies) enemies.push_back(text(view.name_of(enemy)));
        ctx["enemies"] = String::utf8("、").join(enemies);
        lines.push_back(fill(wording.get("at_war", ""), ctx));
    }
    enqueue_diplomacy_offer(input, envoy_key(envoy), meta, ctx, envoy.opinion, lines);
}

void RuntimeNarrative::enqueue_renewal(const NarrativeDay &input, const NarrativeDiplomacyNote &note) {
    const auto &view = input.country.diplomacy;
    const uint64_t partner = note.from == input.country.handle ? note.to : note.from;
    Dictionary meta;
    meta["kind"] = "diplomacy";
    meta["proposal_id"] = 0;
    meta["proposal_kind"] = int32_t(DIPLO_PROPOSE_NON_AGGRESSION);
    meta["from_handle"] = static_cast<int64_t>(partner);
    meta["from_slot"] = static_cast<int32_t>(uint32_t(partner));
    meta["from_name"] = text(view.name_of(partner));
    meta["war_id"] = -1;
    meta["mandatory"] = false;
    Dictionary ctx;
    ctx["from"] = meta["from_name"];
    ctx["date"] = date_text(note.value);
    enqueue_diplomacy_offer(input, "expiring", meta, ctx, 0, Array());
}

void RuntimeNarrative::diplomacy_notice(const NarrativeDay &input, const char *id, const String &title,
        const String &body, const Dictionary &meta) {
    const int32_t cell = input.country.capital;
    const auto seat = input.sample(cell, false);
    const auto line = body.utf8();
    if ((_pause_mask & (1u << (8 + 1))) == 0) {
        _notices.push_back({id, std::string(line.get_data(), size_t(line.length())), seat.settlement, cell, 1});
        return;
    }
    Dictionary option;
    option["text"] = String::utf8("知晓");
    option["eligible"] = true;
    Array options;
    options.push_back(option);
    const int64_t offer_id = (int64_t{1} << 51) | ++_notification_sequence;
    Dictionary offer;
    offer["offer_id"] = offer_id;
    offer["offer_generation"] = offer_id;
    offer["event_id"] = id;
    offer["status"] = "OPEN";
    offer["cell_idx"] = cell;
    offer["settlement_name"] = text(seat.settlement);
    offer["day"] = input.day;
    offer["date_text"] = date_text(input.day);
    offer["title"] = title;
    offer["body_text"] = body;
    offer["meta"] = meta;
    offer["bypass_pacing"] = true;
    offer["event_category"] = 1;
    offer["event_notification"] = true;
    offer["notice_only"] = true;
    offer["options"] = options;
    _queue.push_back(offer);
}

void RuntimeNarrative::diplomacy(const NarrativeDay &input) {
    const auto &view = input.country.diplomacy;
    const auto standing = [&](const Dictionary &offer) {
        NarrativeDiplomacyReply row;
        if (!diplomacy_reply(offer, row)) return true;
        if (!row.proposal) return std::any_of(view.renewable.begin(), view.renewable.end(),
            [&](const auto &pact) { return pact.first == row.from; });
        return std::any_of(view.envoys.begin(), view.envoys.end(),
            [&](const auto &envoy) { return envoy.proposal == row.proposal; });
    };
    // A sealed answer settles tomorrow and must still find its offer.
    if (!_active.is_empty() && _pending_choice.is_empty() && !standing(_active)) _active.clear();
    _queue.erase(std::remove_if(_queue.begin(), _queue.end(),
        [&](const Dictionary &offer) { return !standing(offer); }), _queue.end());
    const auto told = [&](uint64_t proposal) {
        const auto same = [&](const Dictionary &offer) {
            NarrativeDiplomacyReply row;
            return diplomacy_reply(offer, row) && row.proposal == proposal;
        };
        return same(_active) || std::any_of(_queue.begin(), _queue.end(), same);
    };
    for (const auto &envoy : view.envoys)
        if (!told(envoy.proposal)) enqueue_envoy(input, envoy);

    const Dictionary wording = _catalog.diplomacy.get("notices", Dictionary());
    const Dictionary treaties = _catalog.diplomacy.get("treaties", Dictionary());
    const Dictionary stances = _catalog.diplomacy.get("stances", Dictionary());
    const uint64_t us = input.country.handle;
    for (const auto &note : view.notes) {
        if (int64_t(note.id) <= _last_diplomacy_note) continue;
        _last_diplomacy_note = int64_t(note.id);
        const bool ours = note.from == us; // we did it, so we already know
        const uint64_t other = ours ? note.to : note.from;
        const char *key = nullptr, *id = "evt.diplomacy.reply";
        switch (note.kind) {
            case DIPLO_NOTE_SIGNED: if (ours) key = "signed"; break;
            case DIPLO_NOTE_REFUSED: if (!ours) key = "refused"; break;
            case DIPLO_NOTE_BROKEN: if (!ours) { key = "broken"; id = "evt.diplomacy.broken"; } break;
            case DIPLO_NOTE_EXPIRED: key = "expired"; id = "evt.diplomacy.broken"; break;
            case DIPLO_NOTE_TRADE: if (!ours) { key = "trade"; id = "evt.diplomacy.broken"; } break;
            case DIPLO_NOTE_GIFT: key = ours ? "gift_sent" : "gift_received"; break;
            case DIPLO_NOTE_PAYMENT_FAILED: key = ours ? "payment_failed" : "payment_missing"; break;
            case DIPLO_NOTE_JOINED: if (!ours) key = "joined"; break;
            case DIPLO_NOTE_STAYED_OUT: if (!ours) key = "stayed_out"; break;
            case DIPLO_NOTE_PEACE_REFUSED: if (!ours) key = "peace_refused"; break;
            case DIPLO_NOTE_VOID: key = "void"; break;
            case DIPLO_NOTE_TRADE_DEAL: key = "trade_deal"; break;
            case DIPLO_NOTE_TRADE_REFUSED: if (!ours) key = "trade_refused"; break;
            case DIPLO_NOTE_EXPIRING:
                // Their own renewal envoy already asks the same question.
                if (std::none_of(view.envoys.begin(), view.envoys.end(), [&](const auto &envoy) {
                        return envoy.from == other && envoy.kind == DIPLO_PROPOSE_NON_AGGRESSION; }))
                    enqueue_renewal(input, note);
                break;
        }
        if (!key) continue;
        const Array lines = wording.get(key, Array());
        if (lines.size() < 2) continue;
        Dictionary ctx;
        ctx["from"] = text(view.name_of(other));
        ctx["treaty"] = treaties.get(treaty_key(note.detail), "");
        ctx["stance"] = stances.get(note.detail, "");
        ctx["amount"] = money(note.value);
        ctx["goodwill"] = note.detail;
        Dictionary meta;
        meta["kind"] = "diplomacy_note";
        meta["from_handle"] = static_cast<int64_t>(other);
        meta["from_name"] = ctx["from"];
        diplomacy_notice(input, id, fill(lines[0], ctx), fill(lines[1], ctx), meta);
    }
}

// Wars: who started this one, and who merely answered an ally.
void RuntimeNarrative::war_notice(const NarrativeDay &input, const RuntimeEventsRecord &row) {
    const auto &view = input.country.diplomacy;
    const Dictionary wording = _catalog.diplomacy.get("wars", Dictionary());
    const int32_t reason = row.payload_i3 & 7, lead = row.payload_i3 >> 3;
    const bool joined = reason == WAR_JOIN_ALLY_OFFENSIVE || reason == WAR_JOIN_ALLY_DEFENSIVE;
    const bool attacked = row.payload_i1 == input.country.slot;
    Dictionary ctx;
    ctx["from"] = text(view.name(row.payload_i0));
    ctx["enemy"] = text(view.name(row.payload_i1));
    ctx["ally"] = String::utf8("盟友");
    for (const auto &war : view.wars)
        if (joined && war.id == lead)
            ctx["ally"] = text(view.name(reason == WAR_JOIN_ALLY_DEFENSIVE ? war.defender : war.attacker));
    if (!attacked || joined) {
        // One camp entering on one day is one piece of news.
        if (attacked) {
            const auto merge = [&](Dictionary &offer) {
                Dictionary meta = offer.get("meta", Dictionary());
                if (String(meta.get("kind", "")) != "war_declared" || int32_t(meta.get("war_id", -1)) != lead ||
                    int64_t(offer.get("day", -1)) != input.day) return false;
                PackedStringArray allies = meta.get("ally_names", PackedStringArray());
                allies.push_back(ctx["from"]);
                meta["ally_names"] = allies;
                offer["meta"] = meta;
                Dictionary line;
                line["allies"] = String::utf8("、").join(allies);
                offer["body_text"] = String(meta.get("headline", "")) + fill(wording.get("with_allies", ""), line);
                return true;
            };
            if (merge(_active)) return;
            for (auto &offer : _queue) if (merge(offer)) return;
        }
        const Array lines = wording.get(attacked ? "enemy_ally" : joined ? "our_join" : "ours", Array());
        if (lines.size() < 2) return;
        Dictionary meta;
        meta["kind"] = "diplomacy_note";
        meta["war_id"] = row.payload_i2;
        diplomacy_notice(input, attacked ? "military.war_declared.enemy_ally" : joined
            ? "military.war_declared.player_ally" : "military.war_declared.player_attacker",
            fill(lines[0], ctx), fill(lines[1], ctx), meta);
        return;
    }
    const Array lines = wording.get("attacked", Array());
    if (lines.size() < 2) return;
    const String headline = fill(lines[1], ctx);
    const bool pause_war = (_pause_mask & (1u << 1)) != 0 || (_pause_mask & (1u << (8 + 1))) != 0;
    const auto seat = input.sample(row.cell_idx >= 0 ? row.cell_idx : input.country.capital, false);
    if (!pause_war) {
        const auto line = headline.utf8();
        _notices.push_back({"military.war_declared.player_defender",
            std::string(line.get_data(), size_t(line.length())), seat.settlement, row.cell_idx, 1});
        return;
    }
    Dictionary option;
    option["text"] = String::utf8("知晓");
    option["eligible"] = true;
    Array options;
    options.push_back(option);
    const int64_t offer_id = (int64_t{1} << 51) | ++_notification_sequence;
    Dictionary meta;
    meta["kind"] = "war_declared";
    meta["war_id"] = row.payload_i2;
    meta["attacker_slot"] = row.payload_i0;
    meta["defender_slot"] = row.payload_i1;
    meta["headline"] = headline;
    Dictionary offer;
    offer["offer_id"] = offer_id;
    offer["offer_generation"] = offer_id;
    offer["event_id"] = "military.war_declared.player_defender";
    offer["status"] = "OPEN";
    offer["cell_idx"] = row.cell_idx;
    offer["settlement_name"] = text(seat.settlement);
    offer["day"] = input.day;
    offer["date_text"] = date_text(input.day);
    offer["title"] = fill(lines[0], ctx);
    offer["body_text"] = headline;
    offer["bypass_pacing"] = true;
    offer["event_category"] = 1;
    offer["event_notification"] = true;
    offer["notice_only"] = true;
    offer["war_declaration_offer"] = true;
    offer["meta"] = meta;
    offer["options"] = options;
    _queue.push_back(offer);
}

} // namespace pk
