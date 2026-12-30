#pragma once
#include "runtime_day_tail.h"
#include "runtime_modifier_pod.h"
#include "country_core_apply.h"
#include <algorithm>

namespace pk {
// No speculative application to the live stores. Only the executor calls this,
// after country and modifier have both been sealed for the same display frame.
inline std::shared_ptr<const ResearchPreview> project_research(
        uint64_t player, const RuntimeCountryPodSnapshot &country,
        const RuntimeCountryPodCatalog &tree, const RuntimeModifierPodSnapshot &snapshot,
        const RuntimeModifierPodCatalog &catalog,
        const std::unordered_map<uint64_t, int32_t> &definitions) {
    const auto slot = static_cast<uint32_t>(player);
    if (!player || slot >= country.country_generation.size() ||
        country.country_generation[slot] != (player >> 32) ||
        tree.technology_modifier_key_hashes.size() != country.technology_count ||
        country.technology_words != tree.technology_words) return {};
    const size_t offset = size_t(slot) * country.technology_words;
    const size_t end = offset + (country.technology_count + 63u) / 64u;
    if (end > country.country_discovered.size() || end > country.country_technologies.size() ||
        end > country.country_pending_technologies.size()) return {};
    auto out = std::make_shared<ResearchPreview>();
    out->country = player;
    struct Total { double add = 0, factor = 1, tech = 0, multiplier = 1; };
    std::unordered_map<uint32_t, Total> totals;
    for (const auto &bucket : snapshot.buckets) {
        if (bucket.domain != 1 || !(bucket.scope == 0 ||
                (bucket.scope == 2 && bucket.scope_id == player))) continue;
        auto &total = totals[bucket.stat_id];
        total.add += bucket.sum_add;
        total.factor *= bucket.product_factor;
    }
    // Include pending activations exactly once, even on the day before Country
    // promotes the completion bit.
    std::vector<bool> applied(catalog.definitions.size());
    for (const auto &entry : snapshot.entries) {
        if (entry.domain != 1 || entry.entity_handle != player ||
            entry.source_type != 0x54454348ULL || !entry.modifier_handle ||
            static_cast<size_t>(entry.definition_id) >= applied.size()) continue;
        applied[entry.definition_id] = true;
        const auto &def = catalog.definitions[entry.definition_id];
        for (uint32_t j = 0; j < def.term_count; ++j) {
            const auto &term = catalog.terms[def.term_begin + j];
            auto &total = totals[term.stat_id];
            total.tech += term.add;
            total.multiplier *= term.factor;
        }
    }
    for (uint32_t i = 0; i < country.technology_count; ++i) {
        const size_t word = offset + i / 64;
        const uint64_t mask = uint64_t{1} << (i % 64);
        if (!((country.country_technologies[word] | country.country_pending_technologies[word]) & mask) &&
            (!(country.country_discovered[word] & mask) ||
             !country_core_technology_prerequisites_met(country, tree, slot, i))) continue;
        const auto found = definitions.find(tree.technology_modifier_key_hashes[i]);
        if (found == definitions.end() || static_cast<size_t>(found->second) >= applied.size()) continue;
        const auto &def = catalog.definitions[found->second];
        for (uint32_t j = 0; j < def.term_count; ++j) {
            const auto &term = catalog.terms[def.term_begin + j];
            const auto sid = static_cast<uint32_t>(term.stat_id);
            const auto &stat = catalog.stats[sid];
            const auto &total = totals[sid];
            const double add = applied[found->second] ? 0 : term.add;
            const double mul = applied[found->second] ? 1 : term.factor;
            const double cumulative = stat.diminishing_technology
                ? -technology_discount(-total.tech, stat.min_value) : total.tech;
            const double projected = stat.diminishing_technology
                ? -technology_discount(-total.tech - add, stat.min_value) : total.tech + add;
            const double before = (1 + total.add) * total.factor;
            const double after = (1 + total.add + (projected - cumulative)) * (total.factor * mul);
            const double now = std::clamp(before, stat.min_value, stat.max_value);
            const double next = std::clamp(after, stat.min_value, stat.max_value);
            const int limit = next == after ? 0 : (now == next ? 2 : 1);
            out->rows.push_back({i, sid, now, next, (1 + cumulative) * total.multiplier,
                (1 + projected) * (total.multiplier * mul), limit});
        }
    }
    return out;
}
} // namespace pk
