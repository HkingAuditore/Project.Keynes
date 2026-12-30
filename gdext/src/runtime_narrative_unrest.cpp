#include "runtime_narrative.h"

#include "runtime_events_authority.h"

#include <algorithm>
#include <utility>

namespace pk {
using namespace godot;

namespace {
constexpr int32_t MOBILIZATION_FACT = 18;
constexpr int32_t CAPITAL = 2;
constexpr int32_t INDEPENDENCE = 8;
constexpr int32_t IGNORE = 3;
constexpr int32_t ABANDON = 5;

String text(const std::string &value) { return String::utf8(value.c_str()); }

String profession_label(const RuntimeNarrativeCatalog &catalog, const std::string &key) {
    const String name = catalog.unrest_profession_names.get(text(key),
        catalog.profession_names.get(text(key), String()));
    return name.is_empty() ? String::utf8("本地阶层") : name;
}
} // namespace

void RuntimeNarrative::queue_independence(int32_t cell, uint64_t owner) {
    for (const auto &item : _independence)
        if (item.cell == cell) return;
    _independence.push_back({cell, owner, _last_unrest_day,
        "rebel." + std::to_string(cell) + "." + std::to_string(_last_unrest_day)});
}

std::vector<NarrativeIndependenceAction> RuntimeNarrative::take_independence_actions() {
    return std::exchange(_independence_actions, {});
}

void RuntimeNarrative::finish_unrest_batch_choice(const Array &results, int64_t day) {
    for (int64_t index = 0; index < results.size(); ++index) {
        const Dictionary result = results[index];
        if (!bool(result.get("independence_pending", false))) continue;
        const int32_t cell = result.get("cell", -1);
        const uint64_t owner = uint64_t(int64_t(result.get("owner_handle", 0)));
        if (cell >= 0 && owner != 0) {
            _last_unrest_day = day;
            queue_independence(cell, owner);
        }
    }
}

std::vector<int32_t> RuntimeNarrative::take_independence_clears() {
    return std::exchange(_independence_clears, {});
}

void RuntimeNarrative::advance_independence(const NarrativeDay &input) {
    std::vector<Independence> remaining;
    for (auto &item : _independence) {
        const uint64_t owner = input.owner(item.cell);
        if (owner != item.owner) {
            if (owner != 0) {
                _independence_actions.push_back({item.cell, item.owner, owner,
                    ++_unrest_sequence, {}, {}});
                if (item.owner == _country)
                    enqueue_notice(input, item.cell, 0, "stratum_unrest.independence", "独立建国");
            }
        } else if (owner == _country && item.cell == input.country.capital) {
            // A restored pending request must not secede the current capital.
            _independence_clears.push_back(item.cell);
        } else if (input.day <= item.queued) {
            remaining.push_back(std::move(item));
        } else if (!item.submitted && input.territory_count(owner) > 1) {
            auto sample = input.sample(item.cell, false);
            if (sample.settlement.empty()) sample.settlement = "边地";
            _independence_actions.push_back({item.cell, item.owner, 0, ++_unrest_sequence,
                item.stable_id, sample.settlement + "自治"});
            item.submitted = true;
            remaining.push_back(std::move(item));
        } else if (!item.submitted) {
            // The last territory cannot leave the country. Cancel the request,
            // tell the player, and ask the host to clear the independence bit at
            // the next day's prepare boundary. The item is dropped: the city
            // stays with its current owner.
            if (item.owner == _country)
                enqueue_notice(input, item.cell, 0, "stratum_unrest.last_city_held",
                               "最后一城不能独立");
            if (std::find(_independence_clears.begin(), _independence_clears.end(),
                    item.cell) == _independence_clears.end())
                _independence_clears.push_back(item.cell);
        }
    }
    _independence = std::move(remaining);
}

void RuntimeNarrative::unrest(const NarrativeDay &input,
        const std::vector<RuntimeEventsRecord> &facts) {
    _last_unrest_day = input.day;
    std::vector<UnrestPending> stages;
    const auto stage = [&](int32_t cell, int32_t profession, int32_t value) {
        if (value < 1 || value > 4 || (value == 4 && cell == input.country.capital) ||
                profession < 0 || size_t(profession) >= input.professions.size()) return;
        for (auto &item : stages) {
            if (item.cell == cell && item.profession == profession) {
                item.stage = value;
                return;
            }
        }
        stages.push_back({cell, profession, value, _country});
    };
    std::vector<NarrativeUnrestRow> rows;
    // A petition can still be on the map when a strike succeeds it. Retire
    // obsolete choices before promotion, including any displaced by a crisis.
    const auto obsolete = [&](const Dictionary &offer) {
        const Dictionary meta = offer.get("meta", Dictionary());
        if (String(meta.get("kind", "")) != "rebellion_soft") return false;
        const int32_t cell = meta.get("cell", -1);
        if (cell < 0 || input.owner(cell) != _country ||
                uint64_t(int64_t(meta.get("owner_handle", 0))) != _country) return true;
        if (offer.has("response_deadline_day") && int64_t(offer["response_deadline_day"]) <= input.day)
            return true;
        if (!input.unrest_rows(cell, rows)) return false;
        const int32_t profession = meta.get("profession", -1);
        const int32_t expected = meta.get("stage", 0);
        return std::none_of(rows.begin(), rows.end(), [&](const auto &row) {
            return row.profession == profession && row.stage == expected && !(row.flags & INDEPENDENCE);
        });
    };
    if (_pending_choice.is_empty() && !_active.is_empty() && obsolete(_active)) _active = Dictionary();
    _queue.erase(std::remove_if(_queue.begin(), _queue.end(), obsolete), _queue.end());
    for (const auto &fact : facts) {
        if (fact.type != MOBILIZATION_FACT || fact.event_id <= _last_unrest_fact) continue;
        _last_unrest_fact = fact.event_id;
        const int32_t cell = fact.cell_idx;
        const int32_t profession = fact.payload_i2;
        if (cell < 0 || profession < 0 || size_t(profession) >= input.professions.size()) continue;
        const auto owner = input.owner(cell);
        if (owner == 0 || int32_t(owner) != fact.payload_i3) continue;
        const bool capital = (fact.flags & CAPITAL) || (owner == _country && cell == input.country.capital);
        if ((fact.flags & INDEPENDENCE) != 0) {
            if (capital) continue;
            const auto pending_independence = [&] {
                if (!input.unrest_rows(cell, rows)) return false;
                return std::any_of(rows.begin(), rows.end(), [&](const auto &row) {
                    return row.profession == profession && (row.flags & INDEPENDENCE) != 0;
                });
            };
            if (!_recover_unrest || pending_independence()) queue_independence(cell, owner);
            continue;
        }
        const int32_t current = fact.payload_i0, previous = fact.payload_i1;
        if (owner != _country || current < 1 || current > 4 || previous < 0 || previous > 4 ||
                current == previous || (capital && current == 4)) continue;
        // The fact cursor owns history. Recovery scans and failed-choice checks
        // can restore a decision, but must never fabricate another transition.
        if (current < 4 && (!_recover_unrest || fact.tick == input.day)) {
            static constexpr const char *labels[] = {"平息", "不满", "抗议", "示威"};
            const auto sample = input.sample(cell, false);
            const String label = profession_label(_catalog, input.professions[profession]);
            Dictionary record;
            record["record_id"] = _next_record++;
            record["event_id"] = String("unrest.stage.") + String::num_int64(current);
            record["day"] = fact.tick;
            record["resolved_day"] = fact.tick;
            record["date_text"] = date_text(fact.tick);
            record["year"] = fact.tick / _days_per_year;
            record["cell_idx"] = cell;
            record["settlement_name"] = sample.settlement.empty() ? text("本地") : text(sample.settlement);
            record["title"] = label + String::utf8(current > previous ? " · " : " · 局势缓和至") +
                String::utf8(labels[current]);
            record["notice_only"] = true;
            record["event_category"] = 0;
            record["profession"] = profession;
            record["stage"] = current;
            record["previous_stage"] = previous;
            _chronicle.push_front(record);
            if (_chronicle.size() > 256) _chronicle.pop_back();
        }
        if (!_recover_unrest && current > previous) stage(cell, profession, current);
    }
    if (_recover_unrest && input.country.slot >= 0) {
        _recover_unrest = false;
        for (const int32_t cell : input.country.territory) {
            if (!input.unrest_rows(cell, rows)) {
                _recover_unrest = true;
                continue;
            }
            for (const auto &row : rows) {
                if (row.flags & INDEPENDENCE) {
                    if (cell != input.country.capital && !(row.flags & CAPITAL)) queue_independence(cell, _country);
                } else if (row.stage > 0 && row.profession >= 0 && row.cooldown <= input.day)
                    stage(cell, row.profession, row.stage);
            }
        }
    }

    auto checks = std::move(_unrest_checks);
    _unrest_checks.clear();
    for (const auto &check : checks) {
        if (check.owner != _country || check.owner != input.owner(check.cell)) continue;
        if (!input.unrest_rows(check.cell, rows)) {
            _unrest_checks.push_back(check);
            continue;
        }
        for (const auto &row : rows) {
            if (row.profession != check.profession) continue;
            if (row.flags & INDEPENDENCE) {
                if (check.cell != input.country.capital && !(row.flags & CAPITAL))
                    queue_independence(check.cell, check.owner);
            } else if (row.stage > check.stage) stage(check.cell, check.profession, row.stage);
            else if (row.stage == check.stage) _unrest_checks.push_back(check);
            break;
        }
    }

    advance_independence(input);
    std::vector<UnrestPending> crises;
    std::vector<UnrestPending> soft_interventions;
    constexpr int64_t DISCONTENT_CHANCE = 983; // ~1.5%, stage 1 only
    const auto is_soft_offer = [](const Dictionary &offer) {
        const Dictionary meta = offer.get("meta", Dictionary());
        return bool(offer.get("soft_unrest_offer", false)) ||
            String(meta.get("kind", "")) == "rebellion_soft";
    };
    const bool soft_blocked = soft_unrest_paced(input.day) || paced(input.day) ||
        is_soft_offer(_active) ||
        std::any_of(_queue.begin(), _queue.end(), is_soft_offer);
    for (const auto &item : stages) {
        const std::string chain = "rebellion:" + std::to_string(item.cell) + ":" +
            std::to_string(item.profession);
        const auto same = [&](const Dictionary &offer) {
            const Dictionary meta = offer.get("meta", Dictionary());
            return narrative_key(offer.get("chain_id", "")) == chain &&
                int32_t(meta.get("stage", 0)) == item.stage;
        };
        if (same(_active) || std::any_of(_queue.begin(), _queue.end(), same)) continue;
        if (item.stage >= 4) {
            crises.push_back(item);
            continue;
        }
        if (item.stage == 1 && (soft_blocked || !soft_interventions.empty() ||
                roll(input.day, item.cell, item.profession * 31 + 131 + 0x534f4654) >= DISCONTENT_CHANCE)) continue;
        // Each petition and strike has an actionable, non-blocking marker.
        soft_interventions.push_back(item);
    }

    if (!crises.empty()) {
        Array crisis_items;
        String body = String::utf8("今日收到 ") + String::num_int64(crises.size()) +
            String::utf8(" 起武装叛乱报告。请选择一项国家政策，逐项处理以下叛乱。\n\n");
        int32_t first_cell = crises.front().cell;
        for (const auto &item : crises) {
            const auto sampled = input.sample(item.cell, false);
            const auto &profession = input.professions[item.profession];
            body += String::utf8("· ") + text(sampled.settlement.empty() ? "边地" : sampled.settlement) +
                String::utf8(" · ") + profession_label(_catalog, profession) +
                String::utf8(" · 阶段 4\n");
            Dictionary item_meta;
            item_meta["cell"] = item.cell;
            item_meta["profession"] = item.profession;
            item_meta["stage"] = item.stage;
            item_meta["owner_handle"] = static_cast<int64_t>(item.owner);
            item_meta["settlement_name"] = sampled.settlement.empty()
                ? String::utf8("边地") : text(sampled.settlement);
            crisis_items.push_back(item_meta);
        }
        Dictionary meta;
        meta["kind"] = "rebellion_crisis";
        meta["crisis_day"] = input.day;
        meta["owner_handle"] = static_cast<int64_t>(_country);
        meta["crisis_items"] = crisis_items;
        Array policy_actions;
        policy_actions.push_back(4); // amnesty
        policy_actions.push_back(2); // repress
        policy_actions.push_back(5); // abandon
        meta["policy_actions"] = policy_actions;

        bool has_capital = false;
        for (const auto &item : crises) {
            std::vector<NarrativeUnrestRow> current_rows;
            if (input.unrest_rows(item.cell, current_rows)) {
                for (const auto &row : current_rows) {
                    if (row.profession == item.profession && (row.flags & CAPITAL) != 0)
                        has_capital = true;
                }
            }
        }
        const auto policy = [&](int32_t index, int32_t action, const char *id,
                                const char *label, bool eligible, const String &reason,
                                const String &hint) {
            Dictionary option;
            option["index"] = index;
            option["option_id"] = id;
            option["text"] = String::utf8(label);
            option["eligible"] = eligible;
            option["ineligible_reason"] = reason;
            option["tooltip_hint"] = hint;
            Array outcomes;
            Dictionary outcome;
            outcome["probability_q16"] = 65536;
            outcome["probability_percent"] = 100;
            outcome["outcome_title"] = String::utf8("危机已处理");
            outcome["outcome_narrative"] = String::utf8(
                "国家政策已对本批叛乱城市逐项结算，各城市结果记录在危机史册中。");
            outcome["effects"] = Array();
            outcomes.push_back(outcome);
            option["outcomes"] = outcomes;
            option["action"] = action;
            return option;
        };
        Array options;
        options.push_back(policy(0, 4, "rebellion_crisis_amnesty", "全面招安", true,
            String(), String::utf8("逐城判定；整批政策不额外扣除现金。")));
        options.push_back(policy(1, 2, "rebellion_crisis_repress", "全面平叛", true,
            String(), String::utf8("逐城判定；整批政策不额外扣除现金。")));
        const bool abandon_ok = !has_capital && input.territory_count(_country) > 1;
        options.push_back(policy(2, 5, "rebellion_crisis_abandon", "有序弃城", abandon_ok,
            abandon_ok ? String() : String::utf8("首都或最后一城不能放弃。"),
            String::utf8("不掷骰；所有符合条件的城市同时失守")));

        Dictionary offer;
        offer["offer_id"] = _next_offer++;
        offer["offer_generation"] = _next_generation++;
        offer["event_id"] = String::utf8("evt.rebellion.crisis");
        offer["day"] = input.day;
        offer["date_text"] = date_text(input.day);
        offer["cell_idx"] = first_cell;
        const bool one_city = std::all_of(crises.begin(), crises.end(),
            [first_cell](const auto &item) { return item.cell == first_cell; });
        const String place = one_city ? String(Dictionary(crisis_items[0])["settlement_name"]) : String::utf8("多地");
        offer["settlement_name"] = place;
        offer["title"] = place + String::utf8("·叛乱危机");
        offer["body_text"] = body;
        Array tags;
        tags.push_back(StringName("unrest"));
        tags.push_back(StringName("rebellion"));
        tags.push_back(StringName("crisis"));
        offer["tags"] = tags;
        offer["chain_id"] = String::utf8("rebellion:crisis:") + String::num_int64(input.day);
        offer["chain_salt"] = narrative_hash(_seed, input.day, _country, first_cell, 0x43524953);
        offer["meta"] = meta;
        offer["event_category"] = 0;
        offer["event_notification"] = false;
        offer["bypass_pacing"] = true;
        offer["rebellion_offer"] = true;
        offer["one_shot"] = false;
        offer["options"] = options;
        _queue.push_back(offer);
        promote(input.day);
    }

    for (const auto &item : soft_interventions) {
        const std::string chain = "rebellion:" + std::to_string(item.cell) + ":" +
            std::to_string(item.profession);
        const int32_t stage_index = std::clamp(item.stage, 1, 4) - 1;
        const auto &actions = _catalog.unrest_actions[stage_index];
        Array probabilities, costs, action_list;
        for (int32_t action : actions) {
            const auto odds = input.unrest_odds(item.cell, item.profession, action,
                input.country.treasury_cash);
            const int32_t probability = action == IGNORE ? 0 : action == ABANDON ? 65536 : odds.probability;
            PackedInt32Array pair;
            pair.push_back(probability);
            pair.push_back(65536 - probability);
            probabilities.push_back(pair);
            costs.push_back((action == 0 || action == 1) ? odds.cost_bp : 0);
            action_list.push_back(action);
        }
        const auto &profession = input.professions[item.profession];
        const int32_t variant = profession == "soldier" ? 1 : profession == "merchant" ? 2 : 0;
        Dictionary meta;
        meta["kind"] = "rebellion_soft";
        meta["cell"] = item.cell;
        meta["profession"] = item.profession;
        meta["stage"] = item.stage;
        meta["owner_handle"] = static_cast<int64_t>(_country);
        meta["actions"] = action_list;
        meta["cost_bps"] = costs;
        meta["profession_name"] = profession_label(_catalog, profession);
        meta["soft_intervention"] = true;
        const uint64_t salt = narrative_hash(_seed, input.day, _country, item.cell,
            item.profession * 31 + item.stage) & 0x7fffffff;
        enqueue(_catalog.unrest[variant][stage_index], input, item.cell, chain, true,
            meta, salt, probabilities);
    }
}

void RuntimeNarrative::finish_unrest_choice(bool applied, bool independence_pending, int64_t day) {
    const Dictionary meta = _choice_record.get("meta", Dictionary());
    const String kind = meta.get("kind", "");
    if (!applied || (kind != "rebellion" && kind != "rebellion_soft")) return;
    const int32_t cell = meta.get("cell", -1);
    const int32_t profession = meta.get("profession", -1);
    const int32_t stage = meta.get("stage", 1);
    const uint64_t owner = int64_t(meta.get("owner_handle", 0));
    const int32_t option = _choice_record.get("chosen_option_index", -1);
    const Array actions = meta.get("actions", Array());
    if (option < 0 || option >= actions.size()) return;
    const bool success = int64_t(_choice_record.get("rolled_outcome_index", 1)) == 0;
    // Economy owns the independence transition. Narrative only consumes the
    // committed flag returned after the action has been applied.
    if (independence_pending) {
        _last_unrest_day = day;
        queue_independence(cell, owner);
    }
    else if (!success) _unrest_checks.push_back({cell, profession, stage, owner});
}
} // namespace pk
