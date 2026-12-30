#include "runtime_narrative.h"

#include "runtime_events_authority.h"

#include <godot_cpp/variant/utility_functions.hpp>

#include <algorithm>
#include <cstdlib>
#include <numeric>

namespace pk {
using namespace godot;

namespace {
constexpr int64_t ONE = 65536;
constexpr int64_t POPUP_GAP = 180;
constexpr int64_t SOFT_UNREST_POPUP_GAP = 540;
// An unanswered offer stays on the map for this many days and then disappears.
constexpr int64_t RESPONSE_WINDOW_DAYS = 60;
constexpr int64_t FACT_CHANCE_SCALE_Q16 = 16384; // 25% of authored fact chance
constexpr int64_t PROBE_INTERVAL = 7;
constexpr int64_t PULSE_INTERVAL = 45;
constexpr int32_t SAMPLE_CELLS = 8;
constexpr int64_t PULSE_CHANCE_Q16 = 2048;          // ~3.125% per pulse
constexpr int64_t MAX_CELL_EVENTS_PER_YEAR = 1;     // 每格每年最多 1 次
constexpr int64_t MAX_STATE_PROBE_CELLS_PER_DAY = 2; // 状态探针每日最多采样格数

std::string scoped_key(const std::string &key, int32_t cell) {
    return cell < 0 ? "country:" + key : "cell:" + std::to_string(cell) + ":" + key;
}

std::string annual_cell_key(int64_t year, int32_t cell) {
    return std::to_string(year) + ":" + std::to_string(cell);
}

// Envoys arrive when countries act. They must not push back authored stories.
bool paces(const Dictionary &offer) {
    return !bool(offer.get("notice_only", false)) &&
        String(Dictionary(offer.get("meta", Dictionary())).get("kind", "")) != "diplomacy";
}

// A strike may become an armed revolt before a regular 60-day marker expires.
// Keep FIFO order within a rank. Only rank 4 blocks the simulation.
int marker_priority(const Dictionary &offer) {
    if (RuntimeNarrative::is_mandatory_offer(offer)) return 4;
    const Dictionary meta = offer.get("meta", Dictionary());
    if (String(meta.get("kind", "")) != "rebellion_soft") return 0;
    const int stage = meta.get("stage", 0);
    return stage == 2 || stage == 3 ? stage : 0;
}

bool contains(const std::vector<int32_t> &cells, int32_t cell) {
    return std::find(cells.begin(), cells.end(), cell) != cells.end();
}
} // namespace

bool RuntimeNarrative::configure(const Dictionary &packet, const Dictionary &archive) {
    const String error = checkpoint_error(archive);
    if (!error.is_empty()) {
        UtilityFunctions::push_error("narrative_archive_invalid: ", error);
        return false;
    }
    RuntimeNarrative decoded;
    if (!decoded._catalog.configure(packet)) return false;
    decoded._country = int64_t(packet.get("country", 0));
    decoded._seed = std::max<int64_t>(1, packet.get("seed", 1));
    decoded._days_per_year = std::max<int64_t>(1, packet.get("days_per_year", 365));
    decoded._ai_enabled = packet.get("ai_enabled", false);
    decoded._pause_mask = static_cast<uint16_t>(int32_t(packet.get("event_pause_mask", 255)));
    decoded.decode_checkpoint(archive);
    if (decoded._country == 0) return false;
    *this = std::move(decoded);
    return true;
}

bool RuntimeNarrative::paced(int64_t day) const {
    return _last_popup > NEVER && day - _last_popup < POPUP_GAP;
}

bool RuntimeNarrative::soft_unrest_paced(int64_t day) const {
    return _last_soft_unrest_popup > NEVER &&
        day - _last_soft_unrest_popup < SOFT_UNREST_POPUP_GAP;
}

bool RuntimeNarrative::cell_capped(int32_t cell, int64_t day) const {
    if (cell < 0) return false;
    const auto it = _year_counts.find(annual_cell_key(day / _days_per_year, cell));
    return it != _year_counts.end() && it->second >= MAX_CELL_EVENTS_PER_YEAR;
}

int64_t RuntimeNarrative::roll(int64_t day, int32_t cell, int64_t salt) const {
    return narrative_roll(_seed, day, _country, cell, salt);
}

int64_t RuntimeNarrative::pick(const std::vector<int64_t> &weights,
        int64_t day, int32_t cell, int64_t salt) const {
    const int64_t total = std::accumulate(weights.begin(), weights.end(), int64_t(0));
    if (total <= 0) return -1;
    int64_t target = narrative_hash(_seed, day, _country, cell, salt) % total;
    for (size_t i = 0; i < weights.size(); ++i) {
        if (target < weights[i]) return static_cast<int64_t>(i);
        target -= weights[i];
    }
    return -1;
}

std::vector<int32_t> RuntimeNarrative::sampled_cells(const NarrativeDay &input) const {
    const auto &territory = input.country.territory;
    if (territory.size() <= SAMPLE_CELLS) return territory;
    std::vector<int32_t> cells{territory.front()};
    for (int32_t attempt = 1; cells.size() < SAMPLE_CELLS && attempt <= SAMPLE_CELLS * 3; ++attempt) {
        const int32_t cell = territory[narrative_hash(_seed, input.day, _country, attempt,
            0x43454C4C) % territory.size()];
        if (!contains(cells, cell)) cells.push_back(cell);
    }
    return cells;
}

const NarrativeDefinition *RuntimeNarrative::definition(const std::string &id) const {
    const auto found = _dynamic.find(id);
    return found == _dynamic.end() ? _catalog.find(id) : &found->second;
}

bool RuntimeNarrative::flag_present(const std::string &key, int32_t cell) const {
    return !key.empty() && (_flags.count(key) || _flags.count(scoped_key(key, -1)) ||
        (cell >= 0 && _flags.count(scoped_key(key, cell))));
}

int32_t RuntimeNarrative::weight(const NarrativeDefinition &def, const NarrativeDay &input,
        const NarrativeCellView &cell) const {
    if (def.id.empty() || (def.one_shot && _completed.count(def.id))) return 0;
    // Fictional envoys stay home while a real one waits.
    if (def.id.rfind("evt.envoy.", 0) == 0 && envoy_waiting()) return 0;
    const auto cd = _cooldowns.find(scoped_key(def.id, def.scope == 0 ? cell.cell : -1));
    if (cd != _cooldowns.end() && input.day < cd->second) return 0;
    if (def.scope == 0) {
        const auto country_cd = _cooldowns.find(scoped_key(def.id, -1));
        if (country_cd != _cooldowns.end() && input.day < country_cd->second) return 0;
    }
    const auto &country = input.country;
    if (country.era < def.min_era || country.era > def.max_era) return 0;
    for (const auto &key : def.required_tech)
        if (!key.empty() && !country.technologies.count(key)) return 0;
    for (const auto &key : def.blocked_tech)
        if (!key.empty() && country.technologies.count(key)) return 0;
    for (const auto &key : def.prerequisites)
        if (!key.empty() && !_completed.count(key)) return 0;
    const auto flag = [&](const std::string &key) { return flag_present(key, cell.cell); };
    for (const auto &key : def.required_flags)
        if (!key.empty() && !flag(key)) return 0;
    for (const auto &key : def.blocked_flags)
        if (flag(key)) return 0;
    if (!def.conditions.matches(country, cell, flag)) return 0;
    int64_t add = def.base_weight, factor = ONE;
    for (const auto &rule : def.weights) {
        if (rule.conditions.matches(country, cell, flag)) {
            add += rule.add;
            factor = factor * std::max(0, rule.factor) / ONE;
        }
    }
    for (const auto &bias : _biases) {
        if (bias.cell >= 0 && bias.cell != cell.cell) continue;
        if ((!bias.event.empty() && bias.event == def.id) ||
            (!bias.tag.empty() && std::find(def.tags.begin(), def.tags.end(), bias.tag) != def.tags.end())) {
            add += bias.add;
            if (bias.factor > 0) factor = factor * bias.factor / ONE;
        }
    }
    return static_cast<int32_t>(std::clamp<int64_t>(
        std::max<int64_t>(0, add) * std::max<int64_t>(0, factor) / ONE, 0, 1000000));
}

void RuntimeNarrative::local_effect(const NarrativeEffect &effect, int32_t cell, int64_t effective) {
    const int32_t scope = effect.cell_scope ? cell : -1;
    const auto &key = effect.key;
    const int64_t expires = effect.duration < 0 ? -1 : effective + effect.duration;
    switch (effect.kind) {
        case NarrativeEffect::SET_FLAG:
            if (!key.empty()) _flags[scoped_key(key, scope)] = {
                effective, expires, std::max<int64_t>(1, effect.value)};
            break;
        case NarrativeEffect::CLEAR_FLAG:
            _flags.erase(key);
            _flags.erase(scoped_key(key, -1));
            if (scope >= 0) _flags.erase(scoped_key(key, scope));
            break;
        case NarrativeEffect::WEIGHT_BIAS:
            _biases.push_back({_next_bias++, effect.value, std::max<int64_t>(0, effect.magnitude),
                effect.duration == 0 ? effective + 1 : expires, scope, key, effect.tag, {}});
            break;
        case NarrativeEffect::SCHEDULE:
            _followups.push_back({effective + std::max<int64_t>(1, effect.duration),
                0, cell, key, effect.tag, effect.ai_prompt});
            break;
    }
}

void RuntimeNarrative::promote(int64_t day) {
    if (_queue.empty() || !_pending_choice.is_empty() || is_mandatory_offer(_active)) return;
    int priority = _active.is_empty() ? 0 : marker_priority(_active);
    // Time-limited diplomatic replies must remain answerable until their deadline.
    if (String(Dictionary(_active.get("meta", Dictionary())).get("kind", "")) == "diplomacy")
        priority = 3;
    auto preferred = _queue.end();
    for (auto it = _queue.begin(); it != _queue.end(); ++it) {
        const int rank = marker_priority(*it);
        if (rank <= priority) continue;
        if (rank < 4 && it->has("response_deadline_day") && int64_t((*it)["response_deadline_day"]) <= day)
            continue;
        priority = rank;
        preferred = it;
        if (rank == 4) break;
    }
    if (preferred != _queue.end()) {
        Dictionary displaced = std::move(_active);
        _active = *preferred;
        _queue.erase(preferred);
        if (!displaced.is_empty()) _queue.push_front(std::move(displaced));
        if (!_active.has("response_deadline_day")) {
            _active["response_deadline_day"] = day + RESPONSE_WINDOW_DAYS;
            // Frequent petitions and strikes must not restart the 180-day
            // interval for ordinary stories, or those stories can disappear.
            if (priority < 4) _last_soft_unrest_popup = day;
            else if (paces(_active)) _last_popup = day;
        }
        return;
    }
    if (!_active.is_empty()) return;
    for (auto it = _queue.begin(); it != _queue.end();) {
        const bool bypass = it->get("bypass_pacing", false);
        const Dictionary offer_meta = it->get("meta", Dictionary());
        const String kind = offer_meta.get("kind", "");
        const bool soft_unrest = bool(it->get("soft_unrest_offer", false)) ||
            kind == "rebellion_soft";
        const int32_t cell = it->get("cell_idx", -1);
        const bool resumed = it->has("response_deadline_day");
        if (resumed && kind != "diplomacy" && int64_t((*it)["response_deadline_day"]) <= day) {
            it = _queue.erase(it);
            continue;
        }
        if (!resumed && soft_unrest && soft_unrest_paced(day)) {
            ++it;
            continue;
        }
        if (!resumed && !bypass && cell_capped(cell, day)) {
            it = _queue.erase(it);
            continue;
        }
        if (!resumed && !bypass && paced(day)) {
            ++it;
            continue;
        }
        _active = *it;
        _queue.erase(it);
        if (!resumed) _active["response_deadline_day"] = day + RESPONSE_WINDOW_DAYS;
        if (!resumed && paces(_active)) _last_popup = day;
        if (!resumed && soft_unrest) _last_soft_unrest_popup = day;
        if (cell >= 0 && !bypass && !resumed) {
            const int64_t year = day / _days_per_year;
            ++_year_counts[annual_cell_key(year, cell)];
            for (auto entry = _year_counts.begin(); entry != _year_counts.end();) {
                if (std::strtoll(entry->first.c_str(), nullptr, 10) < year - 1)
                    entry = _year_counts.erase(entry);
                else ++entry;
            }
        }
        return;
    }
}

void RuntimeNarrative::expire_active_offer(int64_t day) {
    // Settlement re-reads the active offer, so an offer whose choice is
    // already sealed must not expire underneath it. Only sealed state is read
    // here: the boundary inbox is transport, and consulting it would let a
    // response that was admitted after this day's input freeze change the day.
    // Mandatory Stage 4 rebellion crises never expire; the executor waits for a
    // player decision.
    if (_active.is_empty() || !_pending_choice.is_empty() || is_mandatory_offer(_active)) return;
    int64_t deadline = int64_t(_active.get("response_deadline_day", -1));
    if (deadline < 0) {
        // Saves written before the response window existed still expire on the
        // same day a freshly promoted offer would.
        const int64_t created = int64_t(_active.get("day", -1));
        if (created < 0) return;
        deadline = created + RESPONSE_WINDOW_DAYS;
    }
    if (day < deadline) return;
    NarrativeDiplomacyReply lapsed;
    if (diplomacy_reply(_active, lapsed) && lapsed.proposal) {
        lapsed.answer = 2;
        _diplomacy_replies.push_back(lapsed);
    }
    _active.clear();
}

void RuntimeNarrative::prune(int64_t day) {
    const auto erase_map = [](auto &map, const auto &test) {
        for (auto entry = map.begin(); entry != map.end();) {
            if (test(entry->second)) entry = map.erase(entry);
            else ++entry;
        }
    };
    erase_map(_flags, [&](const auto &flag) { return flag.expires >= 0 && day > flag.expires; });
    erase_map(_cooldowns, [&](int64_t expiry) { return day >= expiry; });
    erase_map(_last_seed, [&](int64_t seeded) { return day - seeded > 730; });
    _biases.erase(std::remove_if(_biases.begin(), _biases.end(), [&](const auto &bias) {
        return bias.expires >= 0 && day > bias.expires;
    }), _biases.end());
    _tracking.erase(std::remove_if(_tracking.begin(), _tracking.end(), [&](const auto &row) {
        return day - row.seen > 60;
    }), _tracking.end());
}

void RuntimeNarrative::followups(const NarrativeDay &input) {
    auto scheduled = std::move(_followups);
    _followups.clear();
    for (auto &item : scheduled) {
        const auto &territory = input.country.territory;
        const int32_t cell = !territory.empty() && !contains(territory, item.cell) ?
            territory.front() : item.cell;
        const auto *authored = definition(item.event);
        if (!authored && _ai_enabled && !item.requested && !item.hint.strip_edges().is_empty() &&
                input.day < item.due &&
                input.day >= item.due - RuntimeNarrativeCatalog::AI_REPLY_DELAY_DAYS) {
            item.requested = request_ai(input, input.sample(cell, false), item, {}, {}, {}, true);
        }
        if (input.day >= item.due) {
            if (authored) enqueue(*authored, input, cell, item.chain, true);
        } else {
            _followups.push_back(std::move(item));
        }
    }
}

void RuntimeNarrative::fact(const NarrativeDay &input, const RuntimeEventsRecord &event,
        size_t index, bool &hit) {
    const auto &territory = input.country.territory;
    if (event.cell_idx >= 0 && !territory.empty() && !contains(territory, event.cell_idx)) return;
    const int32_t cell = event.cell_idx < 0 && !territory.empty() ? territory.front() : event.cell_idx;
    const auto sampled = input.sample(cell, true);
    if (cell >= 0 && _ai_enabled && ai_allowed(input.day) && _catalog.ai_fact_hints.has(event.type)) {
        const int32_t chance = 3277 + (8192 - 3277) * ai_pressure(input.country, sampled) / 100;
        if (roll(input.day, cell, 0x464149 + event.type) < chance) {
            const String hint = String(_catalog.ai_fact_hints[event.type]) + String::utf8("（") +
                String::utf8(sampled.settlement.c_str()) + String::utf8("，第 ") +
                String::num_int64(input.day) + String::utf8(" 日）");
            request_ai(input, sampled, {input.day + 1, 0, cell, {}, {}, {}}, hint);
        }
    }
    for (const auto &def : _catalog.events) {
        if (def.channel != 1 || (def.fact != 0 && def.fact != event.type) ||
            weight(def, input, sampled) <= 0) continue;
        const int64_t scaled_chance = std::max<int64_t>(1,
            (int64_t(def.chance) * FACT_CHANCE_SCALE_Q16) / ONE);
        if (def.chance > 0 && roll(input.day, cell, int64_t(def.salt) + index) < scaled_chance) {
            enqueue(def, input, cell);
            hit = true;
            break;
        }
    }
}

void RuntimeNarrative::pulse(const NarrativeDay &input) {
    if (paced(input.day)) return;
    auto cells = sampled_cells(input);
    if (cells.empty()) cells.push_back(-1);
    const int32_t first = cells.front();
    if (_ai_enabled && first >= 0 && ai_allowed(input.day)) {
        const int32_t chance = 1311 + (6554 - 1311) *
            ai_pressure(input.country, input.sample(first, false)) / 100;
        if (roll(input.day, first, 0x4149) < chance)
            request_ai(input, input.sample(first, true), {input.day + 1, 0, first, {}, {}, {}});
    }
    if (roll(input.day, first, 0x50554C53) >= PULSE_CHANCE_Q16) return;
    std::vector<std::pair<const NarrativeDefinition *, int32_t>> candidates;
    std::vector<int64_t> weights;
    for (int32_t cell : cells) {
        const auto sample = input.sample(cell, true);
        for (const auto &def : _catalog.events) {
            if (def.channel != 0) continue;
            const int32_t score = weight(def, input, sample);
            if (score <= 0) continue;
            candidates.emplace_back(&def, cell);
            weights.push_back(score);
        }
    }
    const auto index = pick(weights, input.day, first, 0x57474854);
    if (index < 0) return;
    const auto &[def, cell] = candidates[index];
    if (roll(input.day, cell, def->salt) < def->chance) enqueue(*def, input, cell);
}

int64_t RuntimeNarrative::step(const NarrativeDay &input,
        const std::vector<RuntimeEventsRecord> &facts, int64_t acknowledged) {
    if (input.day <= _day) return -1;
    _day = input.day;
    unrest(input, facts);
    fact_notices(input, facts);
    prune(input.day);
    // Before expiry: an envoy that lapses today is reported to Military and is
    // gone from its list tomorrow, so it is never announced twice.
    diplomacy(input);
    expire_active_offer(input.day);
    apply_ai_replies(input);
    followups(input);
    std::array<const RuntimeEventsRecord *, 64> batch{};
    size_t count = 0;
    const int64_t after = _last_fact < 0 ? acknowledged : _last_fact;
    for (const auto &record : facts) {
        if (record.event_id <= after) continue;
        batch[count++] = &record;
        _last_fact = std::max(_last_fact, record.event_id);
        if (count == batch.size()) break;
    }
    if (!paced(input.day)) {
        bool hit = false;
        std::array<int32_t, 16> tried_types{};
        size_t tried_count = 0;
        for (size_t index = 0; index < count && !hit; ++index) {
            const int32_t type = batch[index]->type;
            if (std::find(tried_types.begin(), tried_types.begin() + tried_count, type) !=
                    tried_types.begin() + tried_count) {
                continue;
            }
            if (tried_count < tried_types.size()) tried_types[tried_count++] = type;
            fact(input, *batch[index], index, hit);
        }
    }
    if (input.day - _last_probe >= PROBE_INTERVAL && !_catalog.probes.empty()) {
        _last_probe = input.day;
        poll_probes(input);
    }
    flush_pool(input);
    if (input.day - _last_pulse >= PULSE_INTERVAL) {
        _last_pulse = input.day;
        pulse(input);
    }
    promote(input.day);
    return count != 0 ? batch[count - 1]->event_id : -1;
}

std::shared_ptr<const RuntimeNarrativeView> RuntimeNarrative::view(int64_t committed_day) const {
    auto out = std::make_shared<RuntimeNarrativeView>();
    out->day = committed_day;
    out->country = _country;
    out->popup_day = _last_popup;
    // Only offers that wait for the player are published. Categories the
    // player released from the pause mask are still resolved automatically.
    if (_pending_choice.is_empty() && !_active.is_empty() &&
            stops_for(_active, pause_policy_for(committed_day + 1)))
        out->active_offer = _active;
    out->pause_mask = _pause_updates.empty() ? _pause_mask : _pause_updates.back().second;
    out->unrest_fact = _last_unrest_fact;
    for (const auto &row : _queue) out->queue.push_back(row);
    // A newer choice must not overtake an earlier unsettled receipt on the
    // presentation cursor.
    auto first = _chronicle.begin();
    for (auto it = _chronicle.begin(); it != _chronicle.end(); ++it)
        if (it->has("pending_economy_effects")) first = std::next(it);
    for (; first != _chronicle.end(); ++first) out->chronicle.push_back(*first);
    for (const auto &pending : _pending_ai) {
        if (!pending.reply.is_empty()) continue;
        out->ai_requests.push_back(pending.request);
        const int64_t deadline = pending.request["effective_day"];
        if (deadline == committed_day + 1) out->waiting_for_external_input_day = deadline;
    }
    out->ai_enabled = _ai_enabled;
    out->ai_enabled_requested = _ai_updates.empty() ? _ai_enabled : _ai_updates.back().second;
    return out;
}
} // namespace pk
