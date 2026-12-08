#include "economy_runtime.h"
#include "economy_hash.h"
#include "runtime_switch_registry.h"

#include <algorithm>
#include <array>
#include <cstring>
#include <limits>
#include <tuple>
#include <unordered_map>
#include <vector>

namespace pk {

namespace {

constexpr const char *kKeyTradeSparksIndustry = "family.effect.trade_sparks_industry";
constexpr const char *kKeyOverseasScholars = "family.effect.overseas_scholars";
constexpr const char *kKeyBabyBoomExpansion = "family.effect.baby_boom_expansion";
constexpr const char *kKeyColonialTribute = "family.effect.colonial_tribute";
constexpr const char *kKeySpeculativeBubble = "family.effect.speculative_bubble";
constexpr const char *kKeyGoldRushFrenzy = "family.effect.gold_rush_frenzy";
constexpr const char *kKeyTaxFarmerMagnate = "family.effect.tax_farmer_magnate";

constexpr int32_t kGoldRushAbsorbByPrestige[6] = {8, 8, 12, 18, 25, 35};
constexpr int32_t kColonialTributePopByPrestige[6] = {25, 25, 40, 60, 85, 120};
constexpr int32_t kNeighborShortageFloorQ16 = 65536 * 15 / 100; // 15%
constexpr uint64_t kOfficialZeroEffectPercent = 15;
constexpr uint64_t kOfficialDualEffectStartPercent = 80;
constexpr uint64_t kOfficialStarterDualStartPercent = 75;

int64_t synergy_count_q16(int64_t value) noexcept {
    if (value <= 0) return 0;
    if (value > std::numeric_limits<int64_t>::max() / NativeEconomyRuntime::Q16_ONE)
        return std::numeric_limits<int64_t>::max();
    return value * NativeEconomyRuntime::Q16_ONE;
}

template <typename StateT>
int64_t advance_flywheel_row(
        EconomyKeyedVariableRecords<StateT> &table,
        int64_t branch_stable_id, int32_t flywheel_slot, int64_t delta,
        int64_t threshold, int32_t duration_days, int64_t current_day,
        int32_t max_stacks, bool *out_stacks_changed = nullptr) {
    if (out_stacks_changed != nullptr) *out_stacks_changed = false;
    if (branch_stable_id <= 0 || delta <= 0 || threshold <= 0 || max_stacks <= 0)
        return 0;
    auto it = std::lower_bound(table.begin(), table.end(),
        std::make_pair(branch_stable_id, flywheel_slot),
        [](const StateT &row, const std::pair<int64_t, int32_t> &key) {
            return std::tie(row.branch_stable_id, row.flywheel_slot) <
                std::tie(key.first, key.second);
        });
    size_t row_index = 0;
    if (it == table.end() || it->branch_stable_id != branch_stable_id ||
        it->flywheel_slot != flywheel_slot) {
        StateT created;
        created.branch_stable_id = branch_stable_id;
        created.flywheel_slot = flywheel_slot;
        created.active_stacks = 0;
        created.accumulator = 0;
        created.expiry_day = -1;
        const size_t pos = static_cast<size_t>(it - table.begin());
        table.insert(it, created);
        row_index = pos;
    } else {
        row_index = static_cast<size_t>(it - table.begin());
    }
    auto edit = table.edit_row(row_index);
    StateT &state = edit[0];
    const int32_t prev_stacks = state.active_stacks;
    if (state.active_stacks > 0 && state.expiry_day >= 0 &&
        current_day >= state.expiry_day) {
        state.active_stacks = 0;
        state.expiry_day = -1;
    }
    const int64_t max_acc = std::numeric_limits<int64_t>::max() - delta;
    state.accumulator = state.accumulator > max_acc
        ? std::numeric_limits<int64_t>::max()
        : state.accumulator + delta;
    const int64_t fires = state.accumulator / threshold;
    state.accumulator %= threshold;
    if (fires > 0) {
        const int64_t next_stacks = std::min<int64_t>(
            max_stacks, static_cast<int64_t>(state.active_stacks) + fires);
        state.active_stacks = static_cast<int32_t>(next_stacks);
        state.expiry_day = std::max<int64_t>(0, current_day) +
            std::max<int32_t>(1, duration_days);
    }
    if (out_stacks_changed != nullptr)
        *out_stacks_changed = (state.active_stacks != prev_stacks);
    return fires;
}

} // namespace

bool NativeEconomyRuntime::family_effects_compatible(int32_t a, int32_t b) const {
    const int32_t count = static_cast<int32_t>(_family_effect_keys.size());
    if (a < 0 || b < 0 || a >= count || b >= count || a == b) return false;
    auto excludes = [&](int32_t src, int32_t dst) {
        if (src + 1 >= static_cast<int32_t>(_family_effect_exclusion_offsets.size()))
            return false;
        for (int32_t p = _family_effect_exclusion_offsets[static_cast<size_t>(src)];
             p < _family_effect_exclusion_offsets[static_cast<size_t>(src) + 1]; ++p) {
            if (_family_effect_exclusions[static_cast<size_t>(p)] == dst)
                return true;
        }
        return false;
    };
    return !excludes(a, b) && !excludes(b, a);
}

bool NativeEconomyRuntime::family_founding_effects_for(
        int64_t stable_id, std::vector<int32_t> &out) const {
    out.clear();
    auto it = std::lower_bound(_family_founding_effects.begin(),
        _family_founding_effects.end(), std::make_pair(stable_id,
            std::numeric_limits<int32_t>::min()));
    if (it == _family_founding_effects.end() || it->first != stable_id)
        return false;
    for (; it != _family_founding_effects.end() && it->first == stable_id; ++it) {
        if (it->second >= 0) out.push_back(it->second);
    }
    return true;
}

void NativeEconomyRuntime::set_family_founding_effects(
        int64_t stable_id, const std::vector<int32_t> &effect_ids) {
    if (stable_id <= 0) return;
    _family_founding_effects.erase_if(
        [stable_id](const std::pair<int64_t, int32_t> &row) {
            return row.first == stable_id;
        });
    std::vector<int32_t> cleaned;
    const int32_t catalog_count = static_cast<int32_t>(_family_effect_keys.size());
    for (int32_t eid : effect_ids) {
        if (eid < 0 || (catalog_count > 0 && eid >= catalog_count)) continue;
        if (std::find(cleaned.begin(), cleaned.end(), eid) != cleaned.end()) continue;
        bool compatible = true;
        for (int32_t existing : cleaned)
            compatible = compatible && family_effects_compatible(existing, eid);
        if (!compatible) continue;
        cleaned.push_back(eid);
        if (static_cast<int32_t>(cleaned.size()) >= FAMILY_MAX_EFFECTS_PER_FAMILY)
            break;
    }
    std::sort(cleaned.begin(), cleaned.end());
    if (cleaned.empty()) {
        auto pos = std::lower_bound(_family_founding_effects.begin(),
            _family_founding_effects.end(), std::make_pair(stable_id, -1));
        _family_founding_effects.insert(pos, {stable_id, -1});
        return;
    }
    for (int32_t eid : cleaned) {
        auto pos = std::lower_bound(_family_founding_effects.begin(),
            _family_founding_effects.end(), std::make_pair(stable_id, eid));
        _family_founding_effects.insert(pos, {stable_id, eid});
    }
}

int32_t NativeEconomyRuntime::roll_single_random_pool_family_effect(
        uint64_t rng, int32_t tech_cell,
        const std::vector<int32_t> &owned,
        const std::vector<int32_t> &avoid) const {
    if (_family_effect_keys.empty()) return -1;
    std::vector<int32_t> candidates;
    int64_t total_weight = 0;
    for (int32_t effect_id = 0; effect_id < static_cast<int32_t>(
            _family_effect_keys.size()); ++effect_id) {
        if (effect_id >= static_cast<int32_t>(_family_effect_random_pool_eligible.size()) ||
            _family_effect_random_pool_eligible[static_cast<size_t>(effect_id)] == 0)
            continue;
        if (!family_effect_technology_unlocked(effect_id, tech_cell))
            continue;
        if (std::find(avoid.begin(), avoid.end(), effect_id) != avoid.end())
            continue;
        bool allowed = true;
        for (int32_t chosen : owned) {
            if (!family_effects_compatible(chosen, effect_id)) {
                allowed = false;
                break;
            }
        }
        if (!allowed) continue;
        const int32_t weight = effect_id < static_cast<int32_t>(
                _family_effect_weights.size())
            ? std::max(1, _family_effect_weights[static_cast<size_t>(effect_id)]) : 1;
        candidates.push_back(effect_id);
        total_weight += weight;
    }
    if (candidates.empty() || total_weight <= 0) return -1;
    int64_t roll = static_cast<int64_t>(trace_hash_mix(rng, 0x5049434bULL) %
        static_cast<uint64_t>(total_weight));
    int32_t chosen = candidates.back();
    for (int32_t candidate : candidates) {
        const int32_t weight = candidate < static_cast<int32_t>(
                _family_effect_weights.size())
            ? std::max(1, _family_effect_weights[static_cast<size_t>(candidate)]) : 1;
        if (roll < weight) {
            chosen = candidate;
            break;
        }
        roll -= weight;
    }
    return chosen;
}

void NativeEconomyRuntime::roll_random_pool_family_effects(
        uint64_t stable_id, int32_t tech_cell, bool starter_floor,
        const std::vector<int32_t> &owned_sorted,
        const std::vector<int32_t> &avoid,
        std::vector<int32_t> &out,
        int32_t count_override) const {
    out.clear();
    if (_family_effect_keys.empty()) return;
    uint64_t rng = 1469598103934665603ULL;
    rng = trace_hash_mix(rng, static_cast<uint64_t>(_seed.get()));
    rng = trace_hash_mix(rng, stable_id);
    rng = trace_hash_mix(rng, static_cast<uint32_t>(_family_effect_catalog_version));
    int32_t target_count = 1;
    if (count_override >= 0) {
        target_count = std::clamp(count_override, 0, FAMILY_MAX_EFFECTS_PER_FAMILY);
    } else if (_family_effect_keys.size() >= 20) {
        const uint64_t pct = trace_hash_mix(rng, 0x524152455F454646ULL) % 100ULL;
        if (starter_floor) {
            target_count = pct >= kOfficialStarterDualStartPercent ? 2 : 1;
        } else if (pct < kOfficialZeroEffectPercent) {
            target_count = 0;
        } else if (pct >= kOfficialDualEffectStartPercent) {
            target_count = 2;
        } else {
            target_count = 1;
        }
    }
    if (target_count <= 0) return;
    std::vector<int32_t> blocked = owned_sorted;
    for (int32_t slot = 0; slot < target_count; ++slot) {
        const uint64_t slot_rng = slot == 0 ? rng
            : trace_hash_mix(rng, 0x4d554c5449454646ULL + static_cast<uint64_t>(slot));
        int32_t picked = roll_single_random_pool_family_effect(
            slot_rng, tech_cell, blocked, avoid);
        if (picked < 0 && !avoid.empty())
            picked = roll_single_random_pool_family_effect(
                slot_rng, tech_cell, blocked, {});
        if (picked < 0) break;
        out.push_back(picked);
        blocked.push_back(picked);
        std::sort(blocked.begin(), blocked.end());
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

void NativeEconomyRuntime::expire_family_synergy_flywheels(int64_t day) {
    if (_family_flywheel_states.empty()) return;
    bool expired_any = false;
    for (size_t i = 0; i < _family_flywheel_states.size(); ++i) {
        const LineageFlywheelState &row = _family_flywheel_states[i];
        if (row.active_stacks > 0 && row.expiry_day >= 0 && day >= row.expiry_day) {
            auto edit = _family_flywheel_states.edit_row(i);
            edit[0].active_stacks = 0;
            edit[0].expiry_day = -1;
            expired_any = true;
        }
    }
    if (expired_any) {
        _lineage_flywheel_dirty = true;
        mark_family_behavior_cache_dirty(FAMILY_BEHAVIOR_DIRTY_INFLUENCES);
    }
}

void NativeEconomyRuntime::record_family_synergy_trade_arrived(
        int32_t destination_cell) {
    if (destination_cell < 0 || destination_cell >= _cell_count.get() ||
        family_influences().active.empty())
        return;
    const int64_t day = _current_day.get();
    bool any_changed = false;
    for (int32_t branch = 0; branch < static_cast<int32_t>(
            family_influences().active.size()); ++branch) {
        if (family_influences().active[branch] == 0 ||
            family_influences().cell[branch] != destination_cell)
            continue;
        int32_t family = -1;
        if (!families_store().valid_handle(
                family_influences().family_handle[branch], family))
            continue;
        const int64_t b_stable = family_influences().stable_id[branch];
        if (branch_owns_family_effect_key(family, branch, kKeyTradeSparksIndustry)) {
            bool changed = false;
            advance_flywheel_row(_family_flywheel_states, b_stable,
                FAMILY_FLYWHEEL_TRADE_SPARKS_INDUSTRY, 1, 15, 90, day,
                family_flywheel_max_stacks(FAMILY_FLYWHEEL_TRADE_SPARKS_INDUSTRY),
                &changed);
            any_changed = any_changed || changed;
        }
        if (branch_owns_family_effect_key(family, branch, kKeyOverseasScholars)) {
            bool changed = false;
            advance_flywheel_row(_family_flywheel_states, b_stable,
                FAMILY_FLYWHEEL_OVERSEAS_SCHOLARS, 1, 15, 90, day,
                family_flywheel_max_stacks(FAMILY_FLYWHEEL_OVERSEAS_SCHOLARS),
                &changed);
            any_changed = any_changed || changed;
        }
        if (branch_owns_family_effect_key(family, branch, kKeyGoldRushFrenzy)) {
            bool changed = false;
            const int64_t fires = advance_flywheel_row(
                _family_flywheel_states, b_stable,
                FAMILY_FLYWHEEL_GOLD_RUSH_FRENZY, 1, 25, 60, day,
                family_flywheel_max_stacks(FAMILY_FLYWHEEL_GOLD_RUSH_FRENZY),
                &changed);
            any_changed = any_changed || changed;
            if (fires > 0) {
                const int32_t prestige = std::clamp<int32_t>(
                    family_influences().prestige_level[branch], 0, 5);
                Command absorb_cmd;
                absorb_cmd.opcode = COMMAND_FAMILY_ABSORB_ANONYMOUS;
                absorb_cmd.effective_day = day;
                absorb_cmd.sequence = 0;
                absorb_cmd.target_handle =
                    family_influences().handle_for_index(branch);
                absorb_cmd.i32_0 = 0;
                absorb_cmd.i64_0 = fires * kGoldRushAbsorbByPrestige[prestige];
                std::string ignored;
                apply_family_absorb_anonymous(absorb_cmd, ignored);
            }
        }
        if (branch_owns_family_effect_key(family, branch, kKeyTaxFarmerMagnate)) {
            bool changed = false;
            advance_flywheel_row(_family_flywheel_states, b_stable,
                FAMILY_FLYWHEEL_TAX_FARMER_MAGNATE, 1, 20, 90, day,
                family_flywheel_max_stacks(FAMILY_FLYWHEEL_TAX_FARMER_MAGNATE),
                &changed);
            any_changed = any_changed || changed;
        }
    }
    if (any_changed) {
        _lineage_flywheel_dirty = true;
        mark_family_behavior_cache_dirty(FAMILY_BEHAVIOR_DIRTY_INFLUENCES);
    }
}

void NativeEconomyRuntime::record_family_synergy_construction_completed(
        int32_t cell, int64_t completed_count) {
    if (cell < 0 || cell >= _cell_count.get() || completed_count <= 0 ||
        family_influences().active.empty())
        return;
    const int64_t day = _current_day.get();
    bool any_changed = false;
    for (int32_t branch = 0; branch < static_cast<int32_t>(
            family_influences().active.size()); ++branch) {
        if (family_influences().active[branch] == 0 ||
            family_influences().cell[branch] != cell)
            continue;
        int32_t family = -1;
        if (!families_store().valid_handle(
                family_influences().family_handle[branch], family))
            continue;
        const int64_t b_stable = family_influences().stable_id[branch];
        if (branch_owns_family_effect_key(family, branch, kKeySpeculativeBubble)) {
            bool changed = false;
            advance_flywheel_row(_family_flywheel_states, b_stable,
                FAMILY_FLYWHEEL_SPECULATIVE_BUBBLE, completed_count, 1, 75, day,
                family_flywheel_max_stacks(FAMILY_FLYWHEEL_SPECULATIVE_BUBBLE),
                &changed);
            any_changed = any_changed || changed;
        }
        if (branch_owns_family_effect_key(family, branch, kKeyTaxFarmerMagnate)) {
            bool changed = false;
            advance_flywheel_row(_family_flywheel_states, b_stable,
                FAMILY_FLYWHEEL_TAX_FARMER_MAGNATE, completed_count, 1, 90, day,
                family_flywheel_max_stacks(FAMILY_FLYWHEEL_TAX_FARMER_MAGNATE),
                &changed);
            any_changed = any_changed || changed;
        }
    }
    if (any_changed) {
        _lineage_flywheel_dirty = true;
        mark_family_behavior_cache_dirty(FAMILY_BEHAVIOR_DIRTY_INFLUENCES);
    }
}

void NativeEconomyRuntime::record_family_synergy_population_growth(
        int32_t cell, int64_t added_people) {
    if (cell < 0 || cell >= _cell_count.get() || added_people <= 0)
        return;
    CommittedGameplayFact fact;
    fact.kind = GAMEPLAY_FACT_POPULATION_GROWTH;
    fact.cell = cell;
    fact.value = added_people;
    _staging_gameplay_facts.push_back(fact);
    if (family_influences().active.empty()) return;
    const int64_t day = _current_day.get();
    bool any_changed = false;
    for (int32_t branch = 0; branch < static_cast<int32_t>(
            family_influences().active.size()); ++branch) {
        if (family_influences().active[branch] == 0 ||
            family_influences().cell[branch] != cell)
            continue;
        int32_t family = -1;
        if (!families_store().valid_handle(
                family_influences().family_handle[branch], family))
            continue;
        if (branch_owns_family_effect_key(family, branch, kKeyBabyBoomExpansion)) {
            bool changed = false;
            advance_flywheel_row(_family_flywheel_states,
                family_influences().stable_id[branch],
                FAMILY_FLYWHEEL_BABY_BOOM_EXPANSION, added_people, 30, 90, day,
                family_flywheel_max_stacks(FAMILY_FLYWHEEL_BABY_BOOM_EXPANSION),
                &changed);
            any_changed = any_changed || changed;
        }
    }
    if (any_changed) {
        _lineage_flywheel_dirty = true;
        mark_family_behavior_cache_dirty(FAMILY_BEHAVIOR_DIRTY_INFLUENCES);
    }
}

void NativeEconomyRuntime::record_family_synergy_colonial_tribute(
        uint64_t family_handle, int32_t trigger_prestige) {
    int32_t family = -1;
    if (!families_store().valid_handle(family_handle, family)) return;
    if (!branch_owns_family_effect_key(family, -1, kKeyColonialTribute)) return;
    const int32_t origin = families_store().origin_cell[family];
    const int32_t home = families_store().home_cell[family];
    const int64_t day = _current_day.get();
    bool any_changed = false;
    for (int32_t branch = 0; branch < static_cast<int32_t>(
            family_influences().active.size()); ++branch) {
        if (family_influences().active[branch] == 0 ||
            family_influences().family_handle[branch] != family_handle)
            continue;
        const int32_t b_cell = family_influences().cell[branch];
        if (b_cell < 0 || b_cell >= _cell_count.get()) continue;
        if (b_cell != origin && b_cell != home) continue;
        bool changed = false;
        advance_flywheel_row(_family_flywheel_states,
            family_influences().stable_id[branch],
            FAMILY_FLYWHEEL_COLONIAL_TRIBUTE, 1, 1, 240, day,
            family_flywheel_max_stacks(FAMILY_FLYWHEEL_COLONIAL_TRIBUTE),
            &changed);
        any_changed = any_changed || changed;
        const int32_t prestige = std::clamp<int32_t>(
            std::max<int32_t>(family_influences().prestige_level[branch],
                              trigger_prestige),
            0, 5);
        Command pop_cmd;
        pop_cmd.opcode = COMMAND_FAMILY_POPULATION_REWARD;
        pop_cmd.effective_day = day;
        pop_cmd.sequence = 0;
        pop_cmd.target_handle = family_influences().handle_for_index(branch);
        pop_cmd.i32_0 = 1; // Public population reward on mother city.
        pop_cmd.i64_0 = kColonialTributePopByPrestige[prestige];
        std::string ignored;
        apply_family_population_reward(pop_cmd, ignored);
    }
    if (any_changed) {
        _lineage_flywheel_dirty = true;
        mark_family_behavior_cache_dirty(FAMILY_BEHAVIOR_DIRTY_INFLUENCES);
    }
}

void NativeEconomyRuntime::fill_family_synergy_metrics(
        int32_t family_index, int32_t branch, int32_t cell, int64_t *metrics,
        int32_t metric_count, const MetricMask &metric_mask) const {
    if (metrics == nullptr || metric_count <= 108 ||
        cell < 0 || cell >= _cell_count.get())
        return;
    static const bool full_metrics = [] {
        const char *value = pk::runtime_switch_value(
            pk::RuntimeSwitch::PK_ECONOMY_FAMILY_METRIC_MASK_DISABLE);
        return value && std::strcmp(value, "1") == 0;
    }();
    auto requested = [&](int32_t metric) {
        if (metric < 0 || metric >= metric_count) return false;
        return full_metrics || metric_mask.test(metric);
    };
    const int32_t cells = _cell_count.get();

    // 108 & 109: R1 neighbor population ratio and neighbor shortage count.
    if (requested(FAMILY_METRIC_CELL_POP_VS_NEIGHBOR_AVG_Q16) ||
        requested(FAMILY_METRIC_CELL_NEIGHBOR_SHORTAGE_CELL_COUNT)) {
        int64_t neighbor_pop_sum = 0;
        int32_t valid_land_neighbors = 0;
        int32_t shortage_neighbors = 0;
        if (_building_neighbors.size() == static_cast<size_t>(cells) * 6U) {
            const bool has_water =
                _building_is_water.size() == static_cast<size_t>(cells);
            for (int32_t dir = 0; dir < 6; ++dir) {
                const int32_t nb = _building_neighbors[
                    static_cast<size_t>(cell) * 6U + static_cast<size_t>(dir)];
                if (nb < 0 || nb >= cells) continue;
                if (has_water && _building_is_water[static_cast<size_t>(nb)] != 0)
                    continue;
                ++valid_land_neighbors;
                if (static_cast<size_t>(nb) < _committed_cells.size()) {
                    neighbor_pop_sum += std::max<int64_t>(
                        0, _committed_cells[static_cast<size_t>(nb)].population);
                }
                if (static_cast<size_t>(nb) < _cell_essentials_shortage_q16.size() &&
                    _cell_essentials_shortage_q16[static_cast<size_t>(nb)] >=
                        kNeighborShortageFloorQ16) {
                    ++shortage_neighbors;
                }
            }
        }
        if (requested(FAMILY_METRIC_CELL_POP_VS_NEIGHBOR_AVG_Q16)) {
            const int64_t local_pop =
                static_cast<size_t>(cell) < _committed_cells.size()
                    ? std::max<int64_t>(
                          0, _committed_cells[static_cast<size_t>(cell)].population)
                    : 0;
            int64_t ratio_q16 = 0;
            if (valid_land_neighbors > 0 && local_pop > 0) {
                if (neighbor_pop_sum <= 0) {
                    ratio_q16 = 4 * Q16_ONE;
                } else {
                    ratio_q16 = std::clamp<int64_t>(
                        local_pop * valid_land_neighbors * Q16_ONE /
                            neighbor_pop_sum,
                        0, 16 * Q16_ONE);
                }
            }
            metrics[FAMILY_METRIC_CELL_POP_VS_NEIGHBOR_AVG_Q16] = ratio_q16;
        }
        if (requested(FAMILY_METRIC_CELL_NEIGHBOR_SHORTAGE_CELL_COUNT)) {
            metrics[FAMILY_METRIC_CELL_NEIGHBOR_SHORTAGE_CELL_COUNT] =
                synergy_count_q16(shortage_neighbors);
        }
    }

    // 110..116: Administrative district / shared market topology metrics.
    if (requested(FAMILY_METRIC_BRANCH_IS_DISTRICT_ANCHOR) ||
        requested(FAMILY_METRIC_DISTRICT_CELL_COUNT) ||
        requested(FAMILY_METRIC_DISTRICT_SUBORDINATE_POPULATED_CELL_COUNT) ||
        requested(FAMILY_METRIC_DISTRICT_COMPLETE_CHAIN_COUNT) ||
        requested(FAMILY_METRIC_DISTRICT_FAMILY_BRANCH_COUNT) ||
        requested(FAMILY_METRIC_DISTRICT_DISTINCT_FAMILY_SECTORS) ||
        requested(FAMILY_METRIC_FAMILY_SAME_DISTRICT_BRANCH_COUNT)) {
        const int32_t market =
            static_cast<size_t>(cell) < market_store().cell_to_market.size()
                ? market_store().cell_to_market[static_cast<size_t>(cell)]
                : -1;
        const int32_t district_id = market_district_id(market);
        const bool in_district = market >= 0 && district_id > 0 &&
            static_cast<size_t>(market + 1) < _market_cell_offsets.size();
        const int32_t anchor = in_district ? market_anchor_cell(market) : -1;
        const int32_t c_begin = in_district
            ? _market_cell_offsets[static_cast<size_t>(market)] : 0;
        const int32_t c_end = in_district
            ? _market_cell_offsets[static_cast<size_t>(market) + 1U] : 0;

        if (requested(FAMILY_METRIC_BRANCH_IS_DISTRICT_ANCHOR)) {
            metrics[FAMILY_METRIC_BRANCH_IS_DISTRICT_ANCHOR] =
                (in_district && anchor == cell) ? Q16_ONE : 0;
        }
        if (requested(FAMILY_METRIC_DISTRICT_CELL_COUNT)) {
            int32_t d_cells = 1;
            if (in_district) {
                d_cells = 0;
                for (int32_t k = c_begin; k < c_end; ++k) {
                    if (k >= 0 && static_cast<size_t>(k) < _market_cells.size() &&
                        _market_cells[static_cast<size_t>(k)] >= 0 &&
                        _market_cells[static_cast<size_t>(k)] < cells)
                        ++d_cells;
                }
            }
            metrics[FAMILY_METRIC_DISTRICT_CELL_COUNT] = synergy_count_q16(d_cells);
        }
        if (requested(FAMILY_METRIC_DISTRICT_SUBORDINATE_POPULATED_CELL_COUNT)) {
            int32_t sub_pop_cells = 0;
            if (in_district) {
                for (int32_t k = c_begin; k < c_end; ++k) {
                    if (k < 0 || static_cast<size_t>(k) >= _market_cells.size())
                        continue;
                    const int32_t mc = _market_cells[static_cast<size_t>(k)];
                    if (mc < 0 || mc >= cells || mc == anchor) continue;
                    if (static_cast<size_t>(mc) < _committed_cells.size() &&
                        _committed_cells[static_cast<size_t>(mc)].population > 0)
                        ++sub_pop_cells;
                }
            }
            metrics[FAMILY_METRIC_DISTRICT_SUBORDINATE_POPULATED_CELL_COUNT] =
                synergy_count_q16(sub_pop_cells);
        }
        if (requested(FAMILY_METRIC_DISTRICT_COMPLETE_CHAIN_COUNT)) {
            int32_t complete_chains = 0;
            if (in_district &&
                _building_cell_offsets.size() == static_cast<size_t>(cells) + 1U &&
                !_building_upgrade_family_ids.empty()) {
                const size_t uf_count = _building_upgrade_family_ids.size();
                std::vector<uint32_t> catalog_tiers(uf_count, 0);
                std::vector<int32_t> catalog_tier_count(uf_count, 0);
                for (size_t t = 0; t < _building_upgrade_family_indices.size(); ++t) {
                    const int32_t uf = _building_upgrade_family_indices[t];
                    const int32_t tier = t < _building_upgrade_tiers.size()
                        ? _building_upgrade_tiers[t] : -1;
                    if (uf < 0 || static_cast<size_t>(uf) >= uf_count ||
                        tier < 0 || tier >= 32)
                        continue;
                    const uint32_t bit = 1u << static_cast<uint32_t>(tier);
                    if ((catalog_tiers[static_cast<size_t>(uf)] & bit) == 0)
                        ++catalog_tier_count[static_cast<size_t>(uf)];
                    catalog_tiers[static_cast<size_t>(uf)] |= bit;
                }
                std::vector<uint32_t> district_tiers(uf_count, 0);
                for (int32_t k = c_begin; k < c_end; ++k) {
                    if (k < 0 || static_cast<size_t>(k) >= _market_cells.size())
                        continue;
                    const int32_t mc = _market_cells[static_cast<size_t>(k)];
                    if (mc < 0 || mc >= cells) continue;
                    for (int32_t gi = _building_cell_offsets[static_cast<size_t>(mc)];
                         gi < _building_cell_offsets[static_cast<size_t>(mc) + 1U];
                         ++gi) {
                        const auto group = building_view(static_cast<size_t>(gi));
                        if (group.count <= 0 || group.operating_state != 0) continue;
                        const int32_t tid = group.type_id;
                        if (tid < 0 ||
                            static_cast<size_t>(tid) >=
                                _building_upgrade_family_indices.size() ||
                            static_cast<size_t>(tid) >= _building_upgrade_tiers.size())
                            continue;
                        const int32_t uf =
                            _building_upgrade_family_indices[static_cast<size_t>(tid)];
                        const int32_t tier =
                            _building_upgrade_tiers[static_cast<size_t>(tid)];
                        if (uf >= 0 && static_cast<size_t>(uf) < uf_count &&
                            tier >= 0 && tier < 32)
                            district_tiers[static_cast<size_t>(uf)] |=
                                1u << static_cast<uint32_t>(tier);
                    }
                }
                for (size_t uf = 0; uf < uf_count; ++uf) {
                    if (catalog_tier_count[uf] >= 2 && catalog_tiers[uf] != 0 &&
                        (district_tiers[uf] & catalog_tiers[uf]) == catalog_tiers[uf]) {
                        ++complete_chains;
                    }
                }
            }
            metrics[FAMILY_METRIC_DISTRICT_COMPLETE_CHAIN_COUNT] =
                synergy_count_q16(complete_chains);
        }
        if (requested(FAMILY_METRIC_DISTRICT_FAMILY_BRANCH_COUNT) ||
            requested(FAMILY_METRIC_DISTRICT_DISTINCT_FAMILY_SECTORS) ||
            requested(FAMILY_METRIC_FAMILY_SAME_DISTRICT_BRANCH_COUNT)) {
            const uint64_t self_family_handle =
                (family_index >= 0 &&
                 family_index < static_cast<int32_t>(families_store().active.size()) &&
                 families_store().active[family_index] != 0)
                    ? families_store().handle_for_index(family_index)
                    : 0;
            int32_t total_branches = 0;
            int32_t self_branches = 0;
            uint32_t sector_mask = 0;
            for (int32_t b = 0;
                 b < static_cast<int32_t>(family_influences().active.size()); ++b) {
                if (family_influences().active[b] == 0) continue;
                const int32_t bc = family_influences().cell[b];
                if (bc < 0 || bc >= cells) continue;
                const bool same_scope = in_district
                    ? (static_cast<size_t>(bc) < market_store().cell_to_market.size() &&
                       market_store().cell_to_market[static_cast<size_t>(bc)] == market)
                    : (bc == cell);
                if (!same_scope) continue;
                ++total_branches;
                if (in_district && self_family_handle != 0 &&
                    family_influences().family_handle[b] == self_family_handle) {
                    ++self_branches;
                }
                if (in_district &&
                    requested(FAMILY_METRIC_DISTRICT_DISTINCT_FAMILY_SECTORS)) {
                    int32_t bf = -1;
                    if (families_store().valid_handle(
                            family_influences().family_handle[b], bf)) {
                        const auto *stats = family_industry_stats_for(bf, bc);
                        if (stats != nullptr && stats->dominant_sector_id >= 0 &&
                            stats->dominant_sector_id < 5) {
                            sector_mask |=
                                1u << static_cast<uint32_t>(stats->dominant_sector_id);
                        }
                    }
                }
            }
            if (requested(FAMILY_METRIC_DISTRICT_FAMILY_BRANCH_COUNT)) {
                metrics[FAMILY_METRIC_DISTRICT_FAMILY_BRANCH_COUNT] =
                    synergy_count_q16(total_branches);
            }
            if (requested(FAMILY_METRIC_DISTRICT_DISTINCT_FAMILY_SECTORS)) {
                int32_t sector_count = 0;
                for (int32_t s = 0; s < 5; ++s)
                    if ((sector_mask & (1u << static_cast<uint32_t>(s))) != 0)
                        ++sector_count;
                metrics[FAMILY_METRIC_DISTRICT_DISTINCT_FAMILY_SECTORS] =
                    synergy_count_q16(sector_count);
            }
            if (requested(FAMILY_METRIC_FAMILY_SAME_DISTRICT_BRANCH_COUNT)) {
                metrics[FAMILY_METRIC_FAMILY_SAME_DISTRICT_BRANCH_COUNT] =
                    synergy_count_q16(self_branches);
            }
        }
    }

    // 117: Mother-city flag for colonial_tribute.
    if (requested(FAMILY_METRIC_BRANCH_IS_FAMILY_MOTHER_CITY)) {
        bool is_mother = false;
        if (family_index >= 0 &&
            family_index < static_cast<int32_t>(families_store().active.size()) &&
            families_store().active[family_index] != 0) {
            is_mother = cell == families_store().origin_cell[family_index] ||
                cell == families_store().home_cell[family_index];
        }
        metrics[FAMILY_METRIC_BRANCH_IS_FAMILY_MOTHER_CITY] =
            is_mother ? Q16_ONE : 0;
    }

    // 118: Extractive or manufacturing active building present in cell.
    if (requested(FAMILY_METRIC_CELL_HAS_EXTRACTIVE_OR_MANUFACTURING_BUILDING)) {
        bool has_ext_or_mfg = false;
        if (_building_cell_offsets.size() == static_cast<size_t>(cells) + 1U) {
            for (int32_t gi = _building_cell_offsets[static_cast<size_t>(cell)];
                 gi < _building_cell_offsets[static_cast<size_t>(cell) + 1U];
                 ++gi) {
                const auto group = building_view(static_cast<size_t>(gi));
                if (group.count <= 0 || group.operating_state != 0) continue;
                const int32_t sector = group.type_id >= 0 &&
                        static_cast<size_t>(group.type_id) <
                            _building_economic_sectors.size()
                    ? _building_economic_sectors[static_cast<size_t>(group.type_id)]
                    : -1;
                if (sector == 1 || sector == 2) {
                    has_ext_or_mfg = true;
                    break;
                }
            }
        }
        metrics[FAMILY_METRIC_CELL_HAS_EXTRACTIVE_OR_MANUFACTURING_BUILDING] =
            has_ext_or_mfg ? Q16_ONE : 0;
    }

    // 119..125: Branch behavioral flywheel active stacks.
    if (branch >= 0 &&
        branch < static_cast<int32_t>(family_influences().active.size()) &&
        family_influences().active[branch] != 0) {
        const int64_t b_stable = family_influences().stable_id[branch];
        for (int32_t slot = 0; slot < FAMILY_SYNERGY_FLYWHEEL_SLOT_COUNT; ++slot) {
            const int32_t metric_id =
                FAMILY_METRIC_BRANCH_FLYWHEEL_TRADE_SPARKS_INDUSTRY + slot;
            if (requested(metric_id)) {
                metrics[metric_id] = synergy_count_q16(
                    family_flywheel_active_stacks(b_stable, slot));
            }
        }
    }
}

} // namespace pk
