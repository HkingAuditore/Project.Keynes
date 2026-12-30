#include "native_simulation_host.h"
#include "advisory_council.h"
#include "country_core_apply.h"
#include "economy_api.h"
#include "runtime_economy_display.h"
#include "runtime_era_advancement.h"
#include "runtime_era_reward.h"
#include "runtime_text_hash.h"
#include "runtime_vision.h"

#include <set>

namespace pk {
using namespace godot;

namespace {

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
            study["position"] = int64_t(j + 1);
            studies[id] = study;
        }
    }
    static const auto war = runtime_text_hash("technology.tech.military.war_bands");
    int32_t candidate = -1, war_index = -1;
    String war_status;
    for (uint32_t id = 0; id < s.technology_count; ++id) {
        const bool is_war = id < catalog.technology_effect_key_hashes.size() &&
            catalog.technology_effect_key_hashes[id] == war;
        if (test(s.country_technologies, id)) {
            if (is_war) facts["military"] = true;
            continue;
        }
        if (!test(s.country_discovered, id)) continue;
        const bool waiting = test(s.country_pending_technologies, id);
        if (!waiting && !queued.count(id) && !country_core_research_condition_met(s, catalog, slot, id)) continue;
        if (is_war) {
            war_index = int32_t(id);
            war_status = waiting ? "activating" : queued.count(id) ? "queued" : "available";
        }
        if (!waiting && !queued.count(id)) {
            if (candidate < 0 || is_war) candidate = int32_t(id);
            if (options.size() < 3 && !is_war) options.push_back(int32_t(id));
        }
    }
    facts["research"] = candidate;
    facts["war_tech"] = war_index;
    facts["war_status"] = war_status;
    facts["studies"] = studies;
    facts["research_options"] = options;
}

} // namespace

Dictionary NativeSimulationHost::publish_council(const RuntimeCommit &commit,
        const RuntimeDayRecord &record) {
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
    int32_t territory_count = 0;
    if (s->territory_offsets.size() > slot + 1u) {
        const int32_t start = s->territory_offsets[slot];
        const int32_t end = s->territory_offsets[slot + 1];
        territory_count = std::max<int32_t>(0, end - start);
        for (int32_t i = start; i >= 0 && i < end && i - start < 256 && size_t(i) < s->territory_cells.size(); ++i)
            cells.push_back(s->territory_cells[i]);
    }

    Dictionary input;
    if (_economy_production_runtime && tail.vision) {
        const auto &mask = !tail.vision->fog_enabled && _executor_vision
            ? _executor_vision->all_visible : tail.vision->visible;
        input = economy_api::council_facts(*_economy_production_runtime, int64_t(player), capital, cells, mask, date, year);
    }
    input["capital"] = capital;
    input["politics"] = territory_count > 1;
    input["diplomacy"] = tail.vision && tail.vision->discovered_foreign_country;
    technology_facts(input, *s, _country_pod_catalog, slot);
    if (tail.era_advancement) {
        const auto &model = tail.era_advancement->model;
        input["era_status"] = model.get("status", "");
        input["reward_pending"] = tail.era_reward && tail.era_reward->needs_choice;
    }

    std::lock_guard<std::mutex> lock(_council_mutex);
    if (!_council) _council = std::make_shared<AdvisoryCouncil>();
    _council->commit(int64_t(player), date, year, input);
    return _council->published_frame();
}

Dictionary NativeSimulationHost::council_snapshot() const {
    std::lock_guard<std::mutex> lock(_council_mutex);
    return _council ? _council->snapshot() : Dictionary();
}

} // namespace pk
