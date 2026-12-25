#include "economy_runtime.h"
#include "economy_host_port.h"
#include "effect_api.h"
#include <godot_cpp/variant/packed_string_array.hpp>
#include <algorithm>
#include <unordered_map>
#include <string_view>
#include <tuple>

namespace pk {
namespace {
using Key = std::string_view;
constexpr Key trade = "family.effect.trade_sparks_industry";
constexpr Key road = "family.effect.crossroads_emporium";
constexpr Key valley = "family.effect.valley_farm";
constexpr Key water = "family.effect.shared_water";
constexpr Key tribute = "family.effect.colonial_tribute";
constexpr Key expansion = "family.effect.expansionism";
constexpr int floodplain = 29;
int theme(Key k) {
    if (k == trade || k == road || k == "family.effect.trade_zealot" ||
        k == "family.effect.market_boom" || k == "family.effect.overseas_scholars") return 1;
    if (k == valley || k == water || k == "family.effect.rain_farming" ||
        k == "family.effect.corn_expert" || k == "family.effect.drought_stores") return 2;
    if (k == tribute || k == expansion || k == "family.effect.city_founder" ||
        k == "family.effect.branch_network" || k == "family.effect.remote_kin") return 3;
    if (k == "family.effect.industry_cluster" || k == "family.effect.complete_chain" ||
        k == "family.effect.city_chain" || k == "family.effect.specialized_industry") return 4;
    return 0;
}
}

int32_t NativeEconomyRuntime::family_flywheel_max_stacks(int32_t flywheel_slot) noexcept {
    switch (flywheel_slot) {
        case FAMILY_FLYWHEEL_TRADE_SPARKS_INDUSTRY: return 5;
        case FAMILY_FLYWHEEL_OVERSEAS_SCHOLARS: return 4;
        case FAMILY_FLYWHEEL_BABY_BOOM_EXPANSION: return 3;
        case FAMILY_FLYWHEEL_COLONIAL_TRIBUTE: return 3;
        case FAMILY_FLYWHEEL_SPECULATIVE_BUBBLE: return 4;
        case FAMILY_FLYWHEEL_GOLD_RUSH_FRENZY: return 3;
        case FAMILY_FLYWHEEL_TAX_FARMER_MAGNATE: return 4;
        default: return 0;
    }
}

int32_t NativeEconomyRuntime::family_flywheel_active_stacks(
        int64_t branch_stable_id, int32_t flywheel_slot) const {
    if (branch_stable_id <= 0 || flywheel_slot < 0 ||
        flywheel_slot >= FAMILY_SYNERGY_FLYWHEEL_SLOT_COUNT)
        return 0;
    const auto it = std::lower_bound(_family_flywheel_states.begin(),
        _family_flywheel_states.end(),
        std::make_pair(branch_stable_id, flywheel_slot),
        [](const LineageFlywheelState &row, const std::pair<int64_t, int32_t> &key) {
            return std::tie(row.branch_stable_id, row.flywheel_slot) <
                std::tie(key.first, key.second);
        });
    if (it == _family_flywheel_states.end() ||
        it->branch_stable_id != branch_stable_id ||
        it->flywheel_slot != flywheel_slot)
        return 0;
    if (it->active_stacks <= 0) return 0;
    if (it->expiry_day >= 0 && _current_day.get() >= it->expiry_day) return 0;
    return std::min(it->active_stacks, family_flywheel_max_stacks(flywheel_slot));
}

bool NativeEconomyRuntime::branch_owns_family_effect_key(
        int32_t family_index, int32_t branch, const char *program_key) const {
    if (program_key == nullptr || program_key[0] == '\0') return false;
    if (branch >= 0 && branch < static_cast<int32_t>(family_influences().active.size()) &&
        family_influences().active[branch] != 0) {
        const uint64_t branch_handle = family_influences().handle_for_index(branch);
        const auto found = _family_effect_instances_by_branch.find(branch_handle);
        if (found != _family_effect_instances_by_branch.end()) {
            for (int64_t instance_id : found->second) {
                const auto idx = _family_effect_binding_by_instance.find(instance_id);
                if (idx != _family_effect_binding_by_instance.end() &&
                    _family_effect_bindings[idx->second].definition_key == program_key)
                    return true;
            }
        }
    }
    if (family_index >= 0 &&
        family_index < static_cast<int32_t>(families_store().active.size()) &&
        families_store().active[family_index] != 0) {
        std::vector<int32_t> owned_ids;
        if (family_founding_effects_for(families_store().stable_id[family_index],
                owned_ids)) {
            for (int32_t eid : owned_ids) {
                if (eid >= 0 && eid < static_cast<int32_t>(_family_effect_keys.size()) &&
                    _family_effect_keys[static_cast<size_t>(eid)] == program_key)
                    return true;
            }
        }
    }
    return false;
}

bool NativeEconomyRuntime::build_trait(uint64_t family, const char *key) const {
    const auto &rolls = family_trait_rolls();
    auto it = std::lower_bound(rolls.begin(), rolls.end(), family,
        [](const auto &row, uint64_t h) { return row.family_handle < h; });
    for (; it != rolls.end() && it->family_handle == family; ++it)
        if (size_t(it->trait_id) < _family_trait_ids.size() && _family_trait_ids[it->trait_id] == key) return true;
    return false;
}

int32_t NativeEconomyRuntime::build_manufacturing(int32_t cell) const {
    if (cell < 0 || size_t(cell) + 1 >= _building_cell_offsets.size()) return 0;
    int32_t count = 0;
    for (int32_t i = _building_cell_offsets[cell]; i < _building_cell_offsets[cell + 1]; ++i) {
        const auto group = building_view(size_t(i));
        if (group.count > 0 && size_t(group.type_id) < _building_economic_sectors.size() &&
                _building_economic_sectors[group.type_id] == 2) ++count;
    }
    return count;
}

// Use the binding index, not a national scan. Lowest handle wins for attribution only.
uint64_t NativeEconomyRuntime::build_partner(int32_t cell, uint64_t excluded, const char *key) const {
    const auto found = _family_effect_instances_by_cell.find(cell);
    if (found == _family_effect_instances_by_cell.end()) return 0;
    if (Key(key) == road && (size_t(cell) >= _epoch_cell_neighbor_distinct_goods.size() ||
            _epoch_cell_neighbor_distinct_goods[cell] < 2)) return 0;
    uint64_t result = 0;
    for (auto instance : found->second) {
        const auto idx = _family_effect_binding_by_instance.find(instance);
        if (idx == _family_effect_binding_by_instance.end()) continue;
        const auto &binding = _family_effect_bindings[idx->second];
        int32_t b = -1, f = -1;
        if (binding.definition_key != key || !family_influences().valid_handle(binding.branch_handle, b) ||
                family_influences().cell[b] != cell || family_influences().prestige_level[b] < 1) continue;
        const uint64_t provider = family_influences().family_handle[b];
        if (provider != excluded && families_store().valid_handle(provider, f) && (!result || provider < result))
            result = provider;
    }
    return result;
}

uint64_t NativeEconomyRuntime::build_water_partner(int32_t cell, uint64_t excluded, int32_t *source,
        std::vector<int32_t> *coverage) const {
    if (coverage) coverage->clear();
    uint64_t first = 0;
    if (source) *source = -1;
    if (size_t(cell) >= _building_terrain.size() || _building_terrain[cell] != floodplain ||
            size_t(cell) >= _epoch_cell_country.size() || _epoch_cell_country[cell] < 0) return 0;
    const int32_t district = district_index(cell);
    const int32_t district_id = district_id_at(cell);
    if (district < 0 || district_id <= 0 ||
            static_cast<size_t>(district + 1) >= _district_offsets.size()) return 0;
    const int32_t begin = _district_offsets[static_cast<size_t>(district)];
    const int32_t end = _district_offsets[static_cast<size_t>(district) + 1U];
    for (int32_t k = begin; k < end; ++k) {
        if (k < 0 || static_cast<size_t>(k) >= _district_cells.size()) continue;
        const int32_t n = _district_cells[static_cast<size_t>(k)];
        if (n < 0 || n == cell || size_t(n) >= _epoch_cell_country.size() ||
                _epoch_cell_country[n] != _epoch_cell_country[cell] ||
                size_t(n) >= _cell_rain_event_q16.size() || _cell_rain_event_q16[n] <= 0) continue;
        if ((size_t(n) < _building_terrain.size() && _building_terrain[n] == floodplain) ||
                (size_t(n) < _building_has_river.size() && _building_has_river[n])) {
            const auto provider = build_partner(n, excluded, water.data());
            if (provider) {
                if (!first) {
                    first = provider;
                    if (source) *source = n;
                }
                if (!coverage) return first;
                if (std::find(coverage->begin(), coverage->end(), n) == coverage->end()) coverage->push_back(n);
            }
        }
    }
    return first;
}

int32_t NativeEconomyRuntime::tribute_days(int32_t family, int32_t source, uint64_t &provider) const {
    provider = 0;
    if (source < 0) return 240;
    const auto h = families_store().handle_for_index(family);
    if (source == families_store().origin_cell[family] || source == families_store().home_cell[family])
        provider = build_partner(source, h, expansion.data());
    return 240 + (provider ? _build_policy.partner_days : 0) +
        (build_trait(h, "i025_pioneer") ? _build_policy.pioneer_days : 0);
}

godot::Dictionary NativeEconomyRuntime::tribute_projection(int32_t family, int32_t source, bool claim) const {
    if (!claim || source < 0 || !branch_owns_family_effect_key(family, -1, tribute.data())) return {};
    const godot::Array rows = family_build_view(family, source, -1)["rows"];
    for (int i = 0; i < rows.size(); ++i) {
        const godot::Dictionary row = rows[i];
        if (godot::String(row["rule_id"]) == "diaspora") return row;
    }
    return {};
}

int32_t NativeEconomyRuntime::build_affinity(int32_t cell, const std::string &key,
        const std::vector<int32_t> &traits, const std::vector<int32_t> &prior,
        const std::vector<int32_t> &owned) const {
    const int group = theme(key);
    if (!group) return 100;
    const bool lowland = size_t(cell) < _building_terrain.size() && _building_terrain[cell] == floodplain;
    const bool river = size_t(cell) < _building_has_river.size() && _building_has_river[cell];
    const bool routes = size_t(cell) < _epoch_cell_neighbor_distinct_goods.size() && _epoch_cell_neighbor_distinct_goods[cell] >= 2;
    const bool site = (key == trade && build_manufacturing(cell)) || (key == road && routes) ||
        (key == valley && lowland) || (key == water && (lowland || river)) ||
        (key == "family.effect.industry_cluster" && build_manufacturing(cell) >= 12);
    const bool linked = (key == trade && build_partner(cell, 0, road.data())) ||
        (key == road && build_partner(cell, 0, trade.data())) ||
        (key == valley && build_water_partner(cell, 0)) ||
        (key == tribute && build_partner(cell, 0, expansion.data())) ||
        (key == expansion && build_partner(cell, 0, tribute.data()));
    // A second effect is still the same house. Only an existing partner can
    // earn the cross-house weight. Throughput and arrival triggers instead
    // share the smaller, once-only internal fit bonus with matching traits.
    const auto arrival = [](Key k) {
        return k == trade || k == "family.effect.trade_zealot" || k == "family.effect.overseas_scholars";
    };
    const bool feeds = std::any_of(owned.begin(), owned.end(), [&](int id) {
        const auto &other = _family_effect_keys[id];
        return (key == "family.effect.market_boom" && arrival(other)) ||
            (other == "family.effect.market_boom" && arrival(key));
    });
    const bool match = std::any_of(traits.begin(), traits.end(), [&](int id) {
        const auto &t = _family_trait_ids[id];
        return (group == 1 && t == "i019_trade") || ((group == 4 || key == trade) && t == "i003_manufacturing") ||
            (group == 2 && t == "i030_floodplain") || (group == 3 && t == "i025_pioneer");
    });
    const bool repeat = std::any_of(prior.begin(), prior.end(), [&](int id) {
        return theme(_family_effect_keys[id]) == group;
    });
    return std::clamp(100 + site * _build_policy.site_weight + linked * _build_policy.partner_weight +
        (match || feeds) * _build_policy.trait_weight - repeat * _build_policy.repeat_penalty, 50, 250);
}

godot::Dictionary NativeEconomyRuntime::family_build_view(int32_t family, int32_t cell, int32_t branch) const {
    godot::Dictionary result;
    const uint64_t h = families_store().handle_for_index(family);
    result["stable_id"] = families_store().stable_id[family];
    result["cell"] = cell;
    result["day"] = _current_day.get();
    godot::Array rows;
    int32_t water_source = -1;
    std::vector<int32_t> coverage;
    // These two authored programs multiply the branch's bound Q16 strength
    // by active stacks. Do not interpret unrelated calibrated tiers as yields.
    auto bound_strength = [&](Key key) -> int32_t {
        const auto found = _family_effect_instances_by_branch.find(family_influences().handle_for_index(branch));
        if (found == _family_effect_instances_by_branch.end()) return 0;
        for (auto id : found->second) {
            const auto index = _family_effect_binding_by_instance.find(id);
            if (index == _family_effect_binding_by_instance.end()) continue;
            const auto &binding = _family_effect_bindings[index->second];
            if (binding.definition_key == key) return binding.strength_q16;
        }
        return 0;
    };
    auto add = [&](Key key, const char *name, uint64_t provider, int slot, int threshold, int days, int bp) {
        if (!branch_owns_family_effect_key(family, branch, key.data())) return;
        godot::Dictionary r;
        r["rule_id"] = key == trade ? "loom" : key == valley ? "canals" : "diaspora";
        r["scope"] = key == trade ? "cell" : key == valley ? "neighbor" : "mother_city";
        r["event"] = key == trade ? "trade.arrival" : key == valley ? "rain" : "settlement.claim";
        r["effect"] = key.data(); r["combo"] = godot::String::utf8(name);
        r["provider"] = int64_t(provider); r["beneficiary"] = int64_t(h);
        r["provider_cell"] = !provider ? -1 : key == valley ? water_source : cell;
        int32_t partner_index = -1;
        if (provider && families_store().valid_handle(provider, partner_index)) {
            const int32_t surname = families_store().surname_id[partner_index];
            if (size_t(surname) < _family_surname_text.size())
                r["provider_surname"] = godot::String::utf8(_family_surname_text[surname].c_str());
            r["provider_stable_id"] = families_store().stable_id[partner_index];
        }
        r["projected"] = branch < 0;
        if (key == valley) {
            if (branch < 0) {
                godot::PackedInt32Array cells;
                for (int32_t n : coverage) cells.push_back(n);
                r["provider_cells"] = cells;
            }
            r["water_bp"] = provider ? _build_policy.water_bp : 0;
            r["skill_bp"] = bp - (provider ? _build_policy.water_bp : 0);
            r["floodplain"] = size_t(cell) < _building_terrain.size() && _building_terrain[cell] == floodplain;
        }
        r["threshold"] = threshold; r["duration_days"] = days; r["bonus_bp"] = bp;
        if (key == trade) {
            r["delta"] = 1 + (provider ? _build_policy.trade_progress : 0);
            r["workshop_days"] = days - 90;
        }
        if (slot >= 0 && branch >= 0) {
            const int64_t stable = family_influences().stable_id[branch];
            const int32_t stacks = family_flywheel_active_stacks(stable, slot);
            r["stacks"] = stacks;
            if (stacks && (key == trade || key == tribute)) {
                const int64_t strength = bound_strength(key);
                if (strength > 0) r["stack_contribution_bp"] = (strength * stacks * 10000 + 32768) / 65536;
            }
            r["cap"] = family_flywheel_max_stacks(slot);
            const auto it = std::lower_bound(_family_flywheel_states.begin(), _family_flywheel_states.end(),
                std::make_pair(stable, slot), [](const LineageFlywheelState &row, const auto &k) {
                    return std::make_pair(row.branch_stable_id, row.flywheel_slot) < k;
                });
            if (it != _family_flywheel_states.end() && it->branch_stable_id == stable && it->flywheel_slot == slot) {
                r["progress"] = it->accumulator; r["expiry_day"] = it->expiry_day;
            }
        }
        rows.push_back(r);
    };
    const bool factory = build_manufacturing(cell) > 0;
    uint64_t partner = 0;
    const auto days = tribute_days(family, cell, partner);
    const int32_t workshop_days = factory && build_trait(h, "i003_manufacturing") ? _build_policy.manufacturing_days : 0;
    add(trade, "商路织造", build_partner(cell, h, road.data()), FAMILY_FLYWHEEL_TRADE_SPARKS_INDUSTRY, 15,
        90 + workshop_days, 0);
    add(tribute, "同乡远拓", partner, FAMILY_FLYWHEEL_COLONIAL_TRIBUTE, 1,
        days, 0);
    const bool eligible = branch < 0 || family_influences().prestige_level[branch] >= 1;
    const auto irrigation = eligible ? build_water_partner(cell, h, &water_source, branch < 0 ? &coverage : nullptr) : 0;
    const bool plain = size_t(cell) < _building_terrain.size() && _building_terrain[cell] == floodplain;
    add(valley, "联渠共耕", irrigation, -1, 0, 1, (irrigation ? _build_policy.water_bp : 0) +
        (eligible && plain && build_trait(h, "i030_floodplain") ? _build_policy.valley_bp : 0));
    // A projected placement has no committed effects. For a real branch,
    // collapse fan-out by program without disclosing target identities.
    godot::PackedStringArray applied;
    if (branch >= 0) {
        const auto ids = _family_effect_instances_by_branch.find(family_influences().handle_for_index(branch));
        if (ids != _family_effect_instances_by_branch.end()) {
            for (const int64_t id : ids->second) {
                const auto idx = _family_effect_binding_by_instance.find(id);
                if (idx == _family_effect_binding_by_instance.end()) continue;
                const auto &binding = _family_effect_bindings[idx->second];
                // Stack contributions already have dedicated rows above.
                if (binding.definition_key == trade || binding.definition_key == tribute ||
                    !effect_api::applied(_effect_runtime, _effect_forwarder, id, binding.generation)) continue;
                const auto key = godot::String::utf8(binding.definition_key.c_str());
                if (!applied.has(key)) applied.push_back(key);
            }
        }
        applied.sort();
        result["applied_keys"] = applied;
    }
    result["rows"] = rows;
    return result;
}

// A single committed subscription, not one subscription for each dossier. Never
// expose branches across a border or count their membership in domestic totals.
godot::Dictionary NativeEconomyRuntime::country_family_registry(int64_t country) const {
    using namespace godot;
    Dictionary result;
    result["ok"] = false;
    if (!_bootstrapped || !_country_runtime || country == 0) {
        result["reason"] = "family_registry_country_unavailable";
        return result;
    }
    const auto &branches = family_influences();
    const auto &houses = families_store();
    std::vector<int32_t> domestic;
    std::unordered_map<uint64_t, int32_t> counts;
    for (int32_t b = 0; b < static_cast<int32_t>(branches.active.size()); ++b) {
        if (!branches.active[b] || branches.cell[b] < 0 || branches.cell[b] >= _cell_count.get() ||
                country_reads().country_handle_for_cell(branches.cell[b]) != country) continue;
        domestic.push_back(b);
        ++counts[branches.family_handle[b]];
    }
    Dictionary districts;
    std::unordered_set<uint64_t> resident_families;
    for (size_t d = 0; d < _district_centers.size(); ++d) {
        const int32_t center = _district_centers[d];
        if (country_reads().country_handle_for_cell(center) != country) continue;
        Dictionary summary;
        describe_district(summary, center);
        districts[district_id_at(center)] = summary;
    }
    std::map<std::pair<int32_t, uint64_t>, int32_t> representative;
    for (int32_t b : domestic) {
        const auto handle = branches.family_handle[b];
        const int32_t cell = branches.cell[b];
        if (family_population_in_cell(handle, cell) <= 0) continue;
        resident_families.insert(handle);
        const int32_t d = district_index(cell);
        if (d < 0) continue;
        auto pair = representative.emplace(std::make_pair(d, handle), b);
        int32_t &best = pair.first->second;
        if (branches.prestige_level[b] > branches.prestige_level[best] ||
            (branches.prestige_level[b] == branches.prestige_level[best] && cell < branches.cell[best])) best = b;
    }
    result["family_count"] = static_cast<int64_t>(resident_families.size());
    result["districts"] = districts;
    result["market_scope"] = _market_scope.get();
    result["world_difficulty"] = _world_difficulty.get();
    Array rows;
    const auto &traits = family_trait_rolls();
    for (int32_t b : domestic) {
        int32_t f = -1;
        const uint64_t handle = branches.family_handle[b];
        if (!houses.valid_handle(handle, f)) continue;
        const int32_t cell = branches.cell[b];
        Dictionary row;
        row["family_handle"] = int64_t(handle);
        row["stable_id"] = houses.stable_id[f];
        row["branch_id"] = branches.stable_id[b];
        row["branch_count"] = counts.at(handle);
        const int32_t d = district_index(cell);
        row["district_id"] = district_id_at(cell);
        const auto selected = representative.find({d, handle});
        if (selected != representative.end() && selected->second == b) {
            const auto found = _district_families[d].find(handle);
            row["district_branches"] = found == _district_families[d].end() ? 0 : found->second;
            const auto *stats = family_industry_stats_for(f, cell);
            row["dominant_sector"] = stats ? stats->dominant_sector_id : -1;
        }
        row["cell"] = cell;
        row["origin"] = houses.origin_cell[f];
        row["home"] = houses.home_cell[f];
        row["culture"] = houses.culture_group_id[f];
        const auto surname = size_t(houses.surname_id[f]);
        row["surname"] = surname < _family_surname_text.size() ? String::utf8(_family_surname_text[surname].c_str()) : String();
        row["suffix"] = int32_t(houses.surname_disambiguator[f]);
        row["prestige"] = int32_t(branches.prestige_level[b]);
        row["dispatchable"] = family_dispatchable_population_in_cell(handle, cell);
        PackedStringArray trait_keys, effects;
        auto t = std::lower_bound(traits.begin(), traits.end(), handle,
            [](const auto &item, uint64_t h) { return item.family_handle < h; });
        for (; t != traits.end() && t->family_handle == handle; ++t)
            if (size_t(t->trait_id) < _family_trait_ids.size())
                trait_keys.push_back(String::utf8(_family_trait_ids[t->trait_id].c_str()));
        std::vector<int32_t> owned;
        family_founding_effects_for(houses.stable_id[f], owned);
        for (int id : owned)
            if (size_t(id) < _family_effect_keys.size())
                effects.push_back(String::utf8(_family_effect_keys[id].c_str()));
        const auto found = _family_effect_instances_by_branch.find(branches.handle_for_index(b));
        if (found != _family_effect_instances_by_branch.end()) {
            for (const auto instance : found->second) {
                const auto binding = _family_effect_binding_by_instance.find(instance);
                if (binding == _family_effect_binding_by_instance.end()) continue;
                const auto key = String::utf8(_family_effect_bindings[binding->second].definition_key.c_str());
                if (!effects.has(key)) effects.push_back(key);
            }
        }
        row["effect_keys"] = effects;
        row["traits"] = trait_keys;
        row["build"] = family_build_view(f, cell, b);
        rows.push_back(row);
    }
    result["country_handle"] = country;
    result["day"] = _current_day.get();
    result["branches"] = rows;
    result["ok"] = true;
    return result;
}
} // namespace pk
