#include "native_simulation_host.h"
#include "advisory_council.h"
#include "country_api.h"
#include "country_core_apply.h"
#include "country_core.h"
#include "economy_api.h"
#include "runtime_economy_display.h"
#include "runtime_era_advancement.h"
#include "runtime_era_reward.h"
#include "runtime_ideology_read_view.h"
#include "runtime_text_hash.h"
#include "runtime_vision.h"
#include "runtime_narrative.h"
#include "native_simulation_host_military.h"
#include "world_ext_military_council.h"

#include <algorithm>
#include <set>

namespace pk {
using namespace godot;
namespace {
// Only the already disclosed next-era conditions are eligible. Meeting the
// numerical quota alone never bypasses a mandatory technology condition.
Dictionary advancement_hint(const Dictionary &model) {
    Dictionary hint;
    const String phase = model.get("status", "");
    if (phase == "locked") {
        const Array conditions = model.get("conditions", Array());
        int64_t best = -1;
        for (int i = 0; i < conditions.size(); ++i) {
            const Dictionary condition = conditions[i];
            if (bool(condition.get("met", false))) continue;
            const int64_t current = condition.get("current", 0), target = condition.get("target", 0);
            const bool mandatory = condition.get("mandatory", false);
            if (mandatory) {
                hint.clear();
                hint["key"] = "tech";
                hint["current"] = current;
                hint["target"] = target;
                hint["missing"] = std::max<int64_t>(0, target - current);
                break;
            }
            if (target <= 0) continue;
            const int64_t progress = std::min<int64_t>(INT64_MAX / 10000, current) * 10000 / target;
            if (progress <= best) continue;
            best = progress;
            hint["key"] = condition["key"];
            hint["label"] = condition["label"];
            hint["text"] = condition["text"];
        }
    } else if (phase == "ready" || phase == "purchasing" || phase == "paused") {
        const Array costs = model.get("costs", Array());
        double lowest = 1.0;
        for (int i = 0; i < costs.size(); ++i) {
            const Dictionary item = costs[i];
            const double ratio = item.get("ratio", 1.0);
            const int64_t have = item["in_treasury"], need = item["required"];
            if (have >= need || ratio >= lowest) continue;
            lowest = ratio;
            hint["key"] = "goods";
            hint["label"] = item["name"];
            hint["missing"] = need - have;
        }
        if (model.has("blocked_reason")) {
            hint.clear();
            hint["key"] = "reward";
            hint["text"] = model["blocked_reason"];
        }
    }
    return hint;
}

int64_t fiscal_sum(const Dictionary &fiscal, const char *key) {
    const PackedInt64Array amounts = fiscal.get(key, PackedInt64Array());
    int64_t sum = 0;
    for (int64_t amount : amounts) if (amount > 0) sum += std::min(amount, INT64_MAX - sum);
    return sum;
}

void technology_facts(Dictionary &facts, const RuntimeCountryPodSnapshot &s,
        const RuntimeCountryPodCatalog &catalog, uint32_t slot) {
    if (catalog.technology_count != s.technology_count || !s.technology_words) return;
    const size_t base = size_t(slot) * s.technology_words;
    auto test = [&](const std::vector<uint64_t> &bits, size_t tech) {
        return base + tech / 64 < bits.size() && ((bits[base + tech / 64] >> (tech % 64)) & 1u);
    };
    std::set<int32_t> queued;
    Dictionary studies;
    PackedInt32Array options;
    for (size_t d = 0; d < RUNTIME_COUNTRY_RESEARCH_DOMAIN_COUNT; ++d) {
        const size_t lane = size_t(slot) * RUNTIME_COUNTRY_RESEARCH_DOMAIN_COUNT + d;
        if (lane >= s.research_queue_lengths.size()) break;
        for (size_t j = 0; j < s.research_queue_lengths[lane] && lane * 8 + j < s.research_queues.size(); ++j) {
            const int32_t id = s.research_queues[lane * 8 + j];
            if (id < 0 || size_t(id) >= catalog.technology_costs.size() || !test(s.country_discovered, id)) continue;
            queued.insert(id);
            Dictionary study;
            const size_t offset = size_t(slot) * s.technology_count + id;
            study["position"] = int64_t(j + 1);
            study["domain"] = int64_t(d);
            study["points"] = offset < s.research_progress.size() ? s.research_progress[offset] : 0;
            study["cost"] = country_effective_research_cost(catalog.technology_costs[id],
                slot < s.research_cost_factor.size() ? s.research_cost_factor[slot] : 1.0);
            studies[id] = study;
        }
    }
    static const auto war = runtime_text_hash("technology.tech.military.war_bands");
    PackedInt32Array learned, activating;
    int32_t candidate = -1, war_index = -1;
    String war_status;
    for (uint32_t id = 0; id < s.technology_count; ++id) {
        const bool is_war = id < catalog.technology_effect_key_hashes.size() && catalog.technology_effect_key_hashes[id] == war;
        if (test(s.country_technologies, id)) {
            learned.push_back(id);
            if (is_war) facts["military"] = true;
            continue;
        }
        if (!test(s.country_discovered, id)) continue;
        const bool waiting = test(s.country_pending_technologies, id);
        if (waiting) activating.push_back(id);
        if (!waiting && !queued.count(id) && !country_core_research_condition_met(s, catalog, slot, id)) continue;
        if (is_war) {
            war_index = id;
            war_status = waiting ? "activating" : queued.count(id) ? "queued" : "available";
        }
        if (!waiting && !queued.count(id)) {
            if (candidate < 0 || is_war) candidate = int32_t(id);
            if (options.size() < 3 && !is_war) options.push_back(id);
        }
    }
    facts["learned"] = learned;
    facts["activating"] = activating;
    facts["research"] = candidate;
    facts["war_tech"] = war_index;
    facts["war_status"] = war_status;
    facts["studies"] = studies;
    facts["research_options"] = options;
}
} // namespace

void NativeSimulationHost::observe_council_order(const RuntimeCountryCommand &cmd, bool ok, const char *reason) {
    if (!cmd.sequence || !_world_environment) return;
    const auto op = cmd.opcode;
    Dictionary row;
    if (op == CountryApi::COMMAND_ENQUEUE_RESEARCH || op == CountryApi::COMMAND_REMOVE_RESEARCH) {
        row["kind"] = op == CountryApi::COMMAND_ENQUEUE_RESEARCH ? "research" : "remove";
        row["subject"] = cmd.aux;
    } else if (op == CountryApi::COMMAND_MOVE_RESEARCH || op == CountryApi::COMMAND_SET_RESEARCH_WEIGHTS ||
               op == CountryApi::COMMAND_SET_RESEARCH_AUTO_PURCHASE) {
        row["kind"] = "research_policy";
        if (op == CountryApi::COMMAND_MOVE_RESEARCH) {
            row["subject"] = cmd.aux;
            row["choice"] = cmd.position;
            row["domain"] = cmd.domain;
        } else if (op == CountryApi::COMMAND_SET_RESEARCH_WEIGHTS) {
            PackedInt32Array weights;
            for (const auto weight : cmd.weights_bp) weights.push_back(weight);
            row["weights"] = weights;
        } else row["choice"] = cmd.aux;
    } else if ((op >= CountryApi::COMMAND_SET_TAX_DEFAULT && op <= CountryApi::COMMAND_CLEAR_TAX_OVERRIDE) ||
            (op >= CountryApi::COMMAND_SET_CELL_TAX_DEFAULT && op <= CountryApi::COMMAND_CLEAR_CELL_TAX_POLICY) ||
            (op >= CountryApi::COMMAND_SET_DISTRICT_TAX_DEFAULT && op <= CountryApi::COMMAND_CLEAR_DISTRICT_TAX_POLICY) ||
            op == CountryApi::COMMAND_CLEAR_DISTRICT_TAX_DEFAULT) {
        row["kind"] = "tax";
        row["subject"] = cmd.tax_kind;
        if (op == CountryApi::COMMAND_SET_TAX_OVERRIDE || op == CountryApi::COMMAND_CLEAR_TAX_OVERRIDE ||
            op == CountryApi::COMMAND_SET_CELL_TAX_OVERRIDE || op == CountryApi::COMMAND_CLEAR_CELL_TAX_OVERRIDE ||
            op == CountryApi::COMMAND_SET_DISTRICT_TAX_OVERRIDE || op == CountryApi::COMMAND_CLEAR_DISTRICT_TAX_OVERRIDE)
            row["tax_item"] = cmd.tax_item;
        const bool district = op >= CountryApi::COMMAND_SET_DISTRICT_TAX_DEFAULT;
        const bool local = !district && op >= CountryApi::COMMAND_SET_CELL_TAX_DEFAULT;
        const String scope = district ? "district/" + String::num_int64(cmd.aux) :
            local ? "cell/" + String::num_int64(cmd.cell) : String("country");
        row["scope"] = scope + String("/") + String::num_int64(cmd.tax_kind) + String("/") + String::num_int64(cmd.tax_item);
        if (op == CountryApi::COMMAND_CLEAR_CELL_TAX_POLICY || op == CountryApi::COMMAND_CLEAR_DISTRICT_TAX_POLICY)
            row["clear_scope"] = scope + String("/");
        if (op == CountryApi::COMMAND_SET_TAX_DEFAULT || op == CountryApi::COMMAND_SET_TAX_OVERRIDE ||
            op == CountryApi::COMMAND_SET_CELL_TAX_DEFAULT || op == CountryApi::COMMAND_SET_CELL_TAX_OVERRIDE ||
            op == CountryApi::COMMAND_SET_DISTRICT_TAX_DEFAULT || op == CountryApi::COMMAND_SET_DISTRICT_TAX_OVERRIDE) {
            row["rate"] = cmd.tax_rate_basis_points;
            row["mode"] = cmd.tax_assessment_mode;
        }
    } else if (op == CountryApi::COMMAND_SET_POLITICAL_REGIME) {
        row["kind"] = "regime";
        const auto end = std::find(cmd.stable_id.begin(), cmd.stable_id.end(), '\0');
        row["law"] = String::utf8(cmd.stable_id.data(), end - cmd.stable_id.begin());
    } else if (op == CountryApi::COMMAND_MOVE_CAPITAL) row["kind"] = "capital";
    else if (op >= CountryApi::COMMAND_ADD_ADMIN_DISTRICT && op <= CountryApi::COMMAND_OPCODE_MAX) {
        row["kind"] = "district";
        row["subject"] = cmd.aux;
        if (op == CountryApi::COMMAND_SET_DISTRICT_POPULATION_DECREE || op == CountryApi::COMMAND_SET_DISTRICT_INDUSTRY_DECREE)
            row["choice"] = cmd.tax_rate_basis_points;
        const auto end = std::find(cmd.display_name.begin(), cmd.display_name.end(), '\0');
        row["label"] = String::utf8(cmd.display_name.data(), end - cmd.display_name.begin());
    }
    else return;
    row["sequence"] = int64_t(cmd.sequence);
    row["opcode"] = op;
    row["ok"] = ok;
    row["cell"] = cmd.cell;
    if (reason) row["reason"] = String::utf8(reason);
    std::lock_guard<std::mutex> lock(_council_mutex);
    if (!_council) _council = std::make_shared<AdvisoryCouncil>();
    _council->observe(row);
}

void NativeSimulationHost::observe_council_result(const Dictionary &result) {
    const int64_t seq = result.get("sequence", 0);
    if (!_world_environment || (seq <= 0 && !String(result.get("command", "")).begins_with("era_reward."))) return;
    const int64_t player = int64_t(confirmation_country());
    if (player <= 0 || (int64_t(result.get("country_handle", player)) != player && int64_t(result.get("country_handle", 0)) != 0)) return;
    const String action = result["command"];
    const bool ok = result.get("ok", false);
    String kind;
    if (action == "family.colonization.start") kind = "expedition";
    else if (action == "family.colonization.cancel") { if (ok) return; kind = "cancel"; }
    else if (action == "family.founding.choose") kind = "family";
    else if (action == "era_reward.choose" || action == "era_reward.settled") kind = "reward";
    else if (action == "procurement.set_policy") kind = "budget";
    else if (action.begins_with("era.advance.")) kind = "era";
    else if (action.contains("diplomacy.")) kind = action.ends_with("propose_trade") ? "trade" : "diplomacy";
    else if (action.contains("war.declare")) kind = "war";
    else if (action.contains("peace.")) kind = "peace";
    else if (action.begins_with("military.")) kind = "military";
    else if (action.begins_with("narrative.")) kind = "narrative";
    else if (action.begins_with("ideology.") && !ok) kind = "ideology";
    else return;
    Dictionary row;
    row["kind"] = kind;
    row["sequence"] = seq;
    row["action"] = action;
    row["ok"] = ok;
    row["cell"] = result.get("target_cell", -1);
    if (kind == "budget" && ok) row["budget_day"] = result.get("effective_day", result.get("settled_day", -1));
    row["reason"] = String(result.get("code", result.get("reason", "")));
    for (const char *key : {"subject", "due", "population", "source_cell", "admission", "destination", "requested", "policy_value",
            "choice", "unit_type", "label", "allocation", "offer_id"})
        if (result.has(key)) row[key] = result[key];
    row["status"] = kind == "peace" ? (action.ends_with("propose") ? "proposed" : "responded") :
        kind == "military" ? "responded" : kind == "era" ? "progress" : kind == "budget" ? "budget_wait" : "effective";
    if (bool(result.get("admission", false))) row["status"] = "submitted";
    std::lock_guard<std::mutex> lock(_council_mutex);
    if (!_council) _council = std::make_shared<AdvisoryCouncil>();
    _council->observe(row);
}

Dictionary NativeSimulationHost::publish_council(const RuntimeCommit &commit, const RuntimeDayRecord &record,
        const Array &missions, const Array &construction) {
    const auto player = confirmation_country();
    if (player == 0 || !commit.day_tail) return {};
    const auto &tail = *commit.day_tail;
    const auto &s = tail.country.snapshot;
    const uint32_t slot = uint32_t(player);
    if (!s || slot >= s->country_generation.size() || s->country_generation[slot] != uint32_t(player >> 32)) return {};
    const auto date = record.header.committed_day;
    const auto year = tail.gdp ? tail.gdp->year_length : 365;
    const auto capital = slot < s->capital_cell.size() ? s->capital_cell[slot] : -1;
    PackedInt32Array cells;
    {
        std::lock_guard<std::mutex> lock(_council_mutex);
        if (!_council) _council = std::make_shared<AdvisoryCouncil>();
        cells = _council->observed_cells();
    }
    for (int i = 0; i < construction.size(); ++i) {
        const Dictionary order = construction[i];
        if (int64_t(order.get("country_handle", 0)) == int64_t(player)) cells.push_back(int32_t(order["cell_idx"]));
    }
    if (s->territory_offsets.size() > slot + 1u) {
        const int32_t start = s->territory_offsets[slot];
        const int32_t end = s->territory_offsets[slot + 1];
        for (int32_t i = start; i >= 0 && i < end && i - start < 16 && size_t(i) < s->territory_cells.size(); ++i)
            cells.push_back(s->territory_cells[i]);
    }
    Dictionary input;
    if (_economy_production_runtime && tail.vision) {
        const auto &mask = !tail.vision->fog_enabled && _executor_vision ? _executor_vision->all_visible : tail.vision->visible;
        input = economy_api::council_facts(*_economy_production_runtime, int64_t(player), capital, cells, mask, date, year);
    }
    input["capital"] = capital;
    input["contact"] = tail.vision && tail.vision->discovered_foreign_country;
    if (slot < s->country_cash.size()) input["cash"] = s->country_cash[slot];
    technology_facts(input, *s, _country_pod_catalog, slot);
    if (tail.era_advancement) {
        const auto &model = tail.era_advancement->model;
        input["era"] = model.get("current_era_index", -1);
        input["era_status"] = model.get("status", "");
        input["era_hint"] = advancement_hint(model);
        input["met"] = model.get("conditions_met", 0);
        input["required"] = model.get("conditions_required", 0);
        input["era_progress"] = int64_t(double(model.get("progress", 0.0)) * 100.0);
        input["reward_pending"] = tail.era_reward && tail.era_reward->needs_choice;
    }
    if (record.fiscal) {
        const auto &fiscal = record.fiscal->fiscal;
        const int64_t sample = fiscal.get("sample_day", -1);
        const bool own = bool(fiscal.get("ok", false)) && int64_t(fiscal.get("country_handle", 0)) == int64_t(player) &&
            sample >= 0 && sample <= date;
        if (own) {
            const auto income = fiscal_sum(fiscal, "collected"), aid = fiscal_sum(fiscal, "subsidy_paid");
            const auto other = fiscal_sum(fiscal, "non_tax_outflow");
            if (bool(fiscal.get("has_settlement", true)) || income || aid || other) {
                Dictionary amounts;
                amounts["sample"] = sample;
                amounts["collected"] = income;
                amounts["paid"] = aid + std::min(other, INT64_MAX - aid);
                input["fiscal_report"] = amounts;
            }
        }
        if (own && bool(fiscal.get("has_settlement", true))) {
            const PackedInt64Array values = fiscal.get("collected", PackedInt64Array());
            const PackedInt64Array bases = fiscal.get("tax_base", PackedInt64Array());
            Dictionary lanes;
            for (int i = 0; i < values.size() && i < bases.size(); ++i) {
                Dictionary lane;
                lane["amount"] = values[i];
                lane["base"] = bases[i];
                lanes[i] = lane;
            }
            input["tax_day"] = fiscal.get("sample_day", -1);
            input["lanes"] = lanes;
        }
    }
    if (commit.military && commit.military->view) {
        input["forces"] = council_military_facts(*commit.military, player, date);
    }
    const auto &story = tail.narrative;
    std::lock_guard<std::mutex> lock(_council_mutex);
    if (story && story->country == player && story->day == date) {
        for (int i = 0; i < story->chronicle.size(); ++i) {
            const Dictionary record = story->chronicle[i];
            if (int64_t(record.get("resolved_day", -1)) != date || !record.has("chosen_option_index") ||
                bool(record.get("notice_only", false)) || bool(record.get("automatically_chosen", false))) continue;
            Dictionary event;
            event["kind"] = "narrative";
            event["sequence"] = 0;
            event["ok"] = true;
            event["subject"] = record.get("record_id", 0);
            NarrativeDiplomacyReply reply;
            if (RuntimeNarrative::diplomacy_reply(record, reply) && reply.proposal) {
                event["kind"] = "diplomacy";
                event["action"] = "military.diplomacy.reply";
                event["subject"] = int64_t(reply.proposal);
                event["choice"] = int64_t(record["chosen_option_index"]) == 0 ? 1 : 0;
                event["due"] = date;
                if (record.has("effect_failures")) {
                    event["ok"] = false;
                    event["reason"] = "diplomacy_reply_rejected";
                } else if (int64_t(event["choice"]) == 1) {
                    event["admission"] = true;
                    event["status"] = "submitted";
                } else event["status"] = "envoy_declined";
            }
            event["label"] = (String(record.get("title", "")) + " · " + String(record.get("chosen_option_text", "")) +
                " · " + String(record.get("outcome_title", ""))).left(500);
            _council->observe(event);
        }
    }
    if (tail.ideology && tail.ideology->business) {
        for (const auto &receipt : tail.ideology->business->receipts) {
            if (receipt.producer_id != 1 || receipt.settled_day != date || receipt.country_handle != player ||
                    receipt.status == RuntimeIdeologyPodReceiptStatus::PENDING) continue;
            Dictionary event;
            event["kind"] = "ideology";
            event["opcode"] = int32_t(receipt.opcode);
            if (!receipt.reason_text.empty()) event["reason"] = String::utf8(receipt.reason_text.c_str()).left(500);
            event["subject"] = receipt.ideology_id;
            event["ok"] = receipt.status == RuntimeIdeologyPodReceiptStatus::SETTLED;
            event["sequence"] = int64_t(receipt.sequence);
            _council->observe(event);
        }
    }
    _council->commit(int64_t(player), date, year, input, missions, construction);
    return _council->published_frame();
}

Dictionary NativeSimulationHost::council_snapshot() const {
    std::lock_guard<std::mutex> lock(_council_mutex);
    return _council ? _council->snapshot() : Dictionary();
}
Dictionary NativeSimulationHost::capture_council() const {
    std::lock_guard<std::mutex> lock(_council_mutex);
    return _council ? _council->capture() : AdvisoryCouncil().capture();
}
bool NativeSimulationHost::restore_council(const Dictionary &state) {
    if (!execution_has_stopped()) return false;
    auto council = std::make_shared<AdvisoryCouncil>();
    if (!council->restore(state, int64_t(annual_country_handle()))) return false;
    std::lock_guard<std::mutex> lock(_council_mutex);
    _council = std::move(council);
    return true;
}
bool NativeSimulationHost::keep_council_record(int64_t id) {
    std::lock_guard<std::mutex> lock(_council_mutex);
    return id > 0 && _council && _council->keep(id);
}
} // namespace pk
