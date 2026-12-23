#include "runtime_ideology_read_view.h"

#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/variant.hpp>

#include <algorithm>
#include <limits>

namespace pk {
using namespace godot;

namespace {

constexpr int64_t kQ16One = 65536;
constexpr uint8_t kLocInactive = 0;
constexpr uint8_t kLocIdeology = 1;
constexpr uint8_t kLocNationalSpirit = 2;
constexpr int32_t kSupportAdopt = 0;
constexpr int32_t kSupportRepeal = 1;
constexpr int32_t kSupportPromote = 2;

int64_t add_sat(int64_t a, int64_t b) {
    if (b > 0 && a > std::numeric_limits<int64_t>::max() - b)
        return std::numeric_limits<int64_t>::max();
    if (b < 0 && a < std::numeric_limits<int64_t>::min() - b)
        return std::numeric_limits<int64_t>::min();
    return a + b;
}

int64_t mul_sat(int64_t a, int64_t b) {
    if (a == 0 || b == 0) return 0;
    if (a == -1 && b == std::numeric_limits<int64_t>::min())
        return std::numeric_limits<int64_t>::max();
    if (b == -1 && a == std::numeric_limits<int64_t>::min())
        return std::numeric_limits<int64_t>::max();
    if (a > 0) {
        if (b > 0 && a > std::numeric_limits<int64_t>::max() / b)
            return std::numeric_limits<int64_t>::max();
        if (b < 0 && b < std::numeric_limits<int64_t>::min() / a)
            return std::numeric_limits<int64_t>::min();
    } else {
        if (b > 0 && a < std::numeric_limits<int64_t>::min() / b)
            return std::numeric_limits<int64_t>::min();
        if (b < 0 && a < std::numeric_limits<int64_t>::max() / b)
            return std::numeric_limits<int64_t>::max();
    }
    return a * b;
}

template <typename Column>
void gather(const Dictionary &source, Dictionary &out,
            std::initializer_list<const char *> names, const std::vector<int64_t> &indexes) {
    for (const char *name : names) {
        const Column input = source[name];
        Column output;
        output.resize(indexes.size());
        for (size_t i = 0; i < indexes.size(); ++i) output.set(i, input[indexes[i]]);
        out[name] = output;
    }
}

Dictionary unavailable(const char *reason) {
    Dictionary out;
    out["ok"] = false;
    out["reason"] = String(reason);
    return out;
}

bool idea_known(const IdeologyExplainCountry &country, int32_t id) {
    if (id < 0) return false;
    const size_t word = static_cast<size_t>(id / 64);
    if (word >= country.known_bits.size()) return false;
    return (country.known_bits[word] & (1ULL << (id % 64))) != 0;
}

const IdeologyExplainCountry::Idea *find_idea(const IdeologyExplainCountry &country, int32_t id) {
    for (const auto &idea : country.ideas) {
        if (idea.ideology_id == id) return &idea;
    }
    return nullptr;
}

bool synergy_is_active(const IdeologyExplainCatalog &catalog,
                       const IdeologyExplainCountry &country,
                       int32_t synergy_id) {
    return synergy_id >= 0 &&
        synergy_id < static_cast<int32_t>(catalog.synergies.size()) &&
        static_cast<size_t>(synergy_id / 64) < country.active_synergy_bits.size() &&
        (country.active_synergy_bits[static_cast<size_t>(synergy_id / 64)] &
         (1ULL << (synergy_id % 64))) != 0;
}

bool synergy_reqs_met(const IdeologyExplainCatalog &catalog,
                      const IdeologyExplainCountry &country,
                      int32_t synergy_id) {
    if (synergy_id < 0 || synergy_id >= static_cast<int32_t>(catalog.synergies.size()))
        return false;
    const auto &synergy = catalog.synergies[static_cast<size_t>(synergy_id)];
    const int32_t needed = synergy.min_count > 0 ? synergy.min_count : synergy.requirement_count;
    int32_t held = 0;
    for (int32_t row = synergy.requirement_begin;
            row < synergy.requirement_begin + synergy.requirement_count; ++row) {
        const auto &req = catalog.synergy_requirements[static_cast<size_t>(row)];
        const auto *state = find_idea(country, req.ideology_id);
        if (state != nullptr && state->level >= req.minimum_level &&
                (req.location_mask & (1U << state->location)) != 0) {
            if (++held >= needed) return true;
        }
    }
    return held >= needed;
}

bool synergy_reqs_met_with_override(const IdeologyExplainCatalog &catalog,
                                    const IdeologyExplainCountry &country,
                                    int32_t synergy_id,
                                    int32_t override_ideology_id,
                                    uint8_t override_location,
                                    int32_t override_level) {
    if (synergy_id < 0 || synergy_id >= static_cast<int32_t>(catalog.synergies.size()))
        return false;
    const auto &synergy = catalog.synergies[static_cast<size_t>(synergy_id)];
    for (int32_t row = synergy.requirement_begin;
            row < synergy.requirement_begin + synergy.requirement_count; ++row) {
        const auto &req = catalog.synergy_requirements[static_cast<size_t>(row)];
        const auto *required_state = find_idea(country, req.ideology_id);
        const uint8_t location = req.ideology_id == override_ideology_id
            ? override_location
            : (required_state == nullptr ? kLocInactive : required_state->location);
        const int32_t level = req.ideology_id == override_ideology_id
            ? override_level
            : (required_state == nullptr ? -1 : required_state->level);
        if (level < req.minimum_level || (req.location_mask & (1U << location)) == 0)
            return false;
    }
    return true;
}

int32_t unlocked_level_for(const IdeologyExplainCatalog &catalog,
                           const IdeologyExplainCountry::Idea &state) {
    if (state.ideology_id < 0 ||
            state.ideology_id >= static_cast<int32_t>(catalog.definitions.size()))
        return -1;
    const auto &def = catalog.definitions[static_cast<size_t>(state.ideology_id)];
    int32_t unlocked = -1;
    for (int32_t level = 0; level < def.level_count; ++level) {
        if (state.understanding_q16 <
                catalog.levels[static_cast<size_t>(def.level_begin + level)].threshold_q16)
            break;
        unlocked = level;
    }
    return unlocked;
}

bool exclusion_is_allowed(const IdeologyExplainCatalog &catalog,
                          const IdeologyExplainCountry &country,
                          int32_t ideology_id) {
    const int32_t group =
        catalog.definitions[static_cast<size_t>(ideology_id)].exclusion_group_id;
    if (group < 0) return true;
    for (const int32_t idea_slot : country.active_state_indices) {
        if (idea_slot < 0 || idea_slot >= static_cast<int32_t>(country.ideas.size()))
            continue;
        const auto &other = country.ideas[static_cast<size_t>(idea_slot)];
        if (other.ideology_id != ideology_id && other.location != kLocInactive &&
                catalog.definitions[static_cast<size_t>(other.ideology_id)]
                    .exclusion_group_id == group) {
            return false;
        }
    }
    return true;
}

struct SupportEval {
    int32_t support_q16 = 0;
    int32_t threshold_q16 = 0;
    int32_t blocking_class = -1;
    uint64_t revision = 0;
    bool available = false;
    bool allowed = false;
};

SupportEval evaluate_support_from_snapshot(const IdeologyExplainCatalog &catalog,
                                           const IdeologyExplainCountry &country,
                                           int32_t ideology_id,
                                           int32_t direction) {
    SupportEval result;
    if (ideology_id < 0 ||
            ideology_id >= static_cast<int32_t>(catalog.definitions.size()) ||
            direction < kSupportAdopt || direction > kSupportPromote)
        return result;
    const auto &def = catalog.definitions[static_cast<size_t>(ideology_id)];
    result.threshold_q16 = def.support_threshold_q16[static_cast<size_t>(direction)];
    if (def.stance_count == 0) {
        result.available = true;
        result.allowed = true;
        return result;
    }
    if (!country.support_snapshot_valid) return result;
    result.revision = country.support_revision;
    int64_t total_influence = 0;
    for (const int64_t influence : country.class_influence)
        total_influence = add_sat(total_influence, std::max<int64_t>(0, influence));
    if (total_influence <= 0) return result;
    int64_t weighted_support = 0;
    for (int32_t row = def.stance_begin; row < def.stance_begin + def.stance_count; ++row) {
        const auto &stance = catalog.class_stances[static_cast<size_t>(row)];
        const int64_t influence =
            static_cast<size_t>(stance.class_index) < country.class_influence.size()
                ? country.class_influence[static_cast<size_t>(stance.class_index)] : 0;
        const int32_t stance_value = stance.stance_q16[static_cast<size_t>(direction)];
        weighted_support = add_sat(weighted_support, mul_sat(influence, stance_value));
        const int32_t critical_min = stance.critical_min_q16[static_cast<size_t>(direction)];
        if (critical_min >= -65536 &&
                (influence <= 0 || stance_value < critical_min) &&
                result.blocking_class < 0)
            result.blocking_class = stance.class_index;
    }
    result.support_q16 = static_cast<int32_t>(std::clamp<int64_t>(
        weighted_support / total_influence, -kQ16One, kQ16One));
    result.available = true;
    result.allowed = result.support_q16 >= result.threshold_q16 &&
        result.blocking_class < 0;
    return result;
}

} // namespace

Dictionary RuntimeIdeologyReadView::filter_receipts(int64_t after, int32_t limit) const {
    const PackedInt64Array ids = receipts.get("receipt_ids", PackedInt64Array());
    std::vector<int64_t> rows;
    limit = std::clamp(limit, 1, 4096);
    for (int64_t i = 0; i < ids.size() && rows.size() < static_cast<size_t>(limit); ++i)
        if (ids[i] > after) rows.push_back(i);
    Dictionary out;
    gather<PackedInt32Array>(receipts, out,
        {"producer_ids", "statuses", "opcodes", "ideology_ids"}, rows);
    gather<PackedInt64Array>(receipts, out,
        {"receipt_ids", "sequences", "country_handles", "settled_days"}, rows);
    gather<PackedStringArray>(receipts, out, {"reasons"}, rows);
    out["ok"] = true;
    out["count"] = static_cast<int64_t>(rows.size());
    out["latest_receipt_id"] = receipts.get("latest_receipt_id", 0);
    return out;
}

Dictionary RuntimeIdeologyReadView::explain(uint64_t handle, int32_t ideology_id) const {
    if (!explain_snapshot || !explain_snapshot->catalog)
        return unavailable("ideology_runtime_unavailable");
    const auto &catalog = *explain_snapshot->catalog;
    if (countries.find(handle) == countries.end() ||
            ideology_id < 0 ||
            ideology_id >= static_cast<int32_t>(catalog.definitions.size()))
        return unavailable("ideology_id_invalid");
    const auto country_it = explain_snapshot->countries.find(handle);
    const IdeologyExplainCountry *country =
        country_it == explain_snapshot->countries.end() ? nullptr : &country_it->second;
    const IdeologyExplainCountry::Idea *state =
        country == nullptr ? nullptr : find_idea(*country, ideology_id);
    const auto &def = catalog.definitions[static_cast<size_t>(ideology_id)];

    Dictionary out;
    out["ok"] = true;
    out["ideology_id"] = ideology_id;
    out["known"] = country != nullptr && idea_known(*country, ideology_id);
    out["level"] = state == nullptr ? -1 : state->level;
    out["understanding_q16"] = state == nullptr ? int64_t{0} : state->understanding_q16;
    out["location"] = state == nullptr ? int32_t{kLocInactive} : int32_t{state->location};

    PackedInt64Array thresholds;
    PackedInt64Array daily;
    for (int32_t level = 0; level < def.level_count; ++level) {
        const auto &lv = catalog.levels[static_cast<size_t>(def.level_begin + level)];
        thresholds.append(lv.threshold_q16);
        daily.append(lv.daily_understanding_q16);
    }
    out["thresholds_q16"] = thresholds;
    out["daily_understanding_q16"] = daily;
    out["min_spirit_level"] = def.min_spirit_level;

    PackedInt32Array support_q16;
    PackedInt32Array support_thresholds;
    PackedInt32Array blocking_classes;
    PackedByteArray support_available;
    PackedByteArray support_allowed;
    uint64_t revision = 0;
    for (int32_t direction = kSupportAdopt; direction <= kSupportPromote; ++direction) {
        const SupportEval support = country == nullptr
            ? SupportEval{}
            : evaluate_support_from_snapshot(catalog, *country, ideology_id, direction);
        support_q16.append(support.support_q16);
        support_thresholds.append(support.threshold_q16);
        blocking_classes.append(support.blocking_class);
        support_available.append(support.available ? 1 : 0);
        support_allowed.append(support.allowed ? 1 : 0);
        revision = std::max(revision, support.revision);
    }
    out["support_q16"] = support_q16;
    out["support_thresholds_q16"] = support_thresholds;
    out["support_blocking_classes"] = blocking_classes;
    out["support_available"] = support_available;
    out["support_allowed"] = support_allowed;
    out["support_revision"] = static_cast<int64_t>(revision);

    PackedInt32Array stance_classes;
    PackedInt64Array class_influence;
    PackedInt32Array adopt_stances;
    PackedInt32Array repeal_stances;
    PackedInt32Array promote_stances;
    PackedInt64Array adopt_contributions;
    PackedInt64Array repeal_contributions;
    PackedInt64Array promote_contributions;
    for (int32_t row = def.stance_begin; row < def.stance_begin + def.stance_count; ++row) {
        const auto &stance = catalog.class_stances[static_cast<size_t>(row)];
        const int64_t influence =
            country != nullptr &&
                    static_cast<size_t>(stance.class_index) < country->class_influence.size()
                ? country->class_influence[static_cast<size_t>(stance.class_index)] : 0;
        stance_classes.append(stance.class_index);
        class_influence.append(influence);
        adopt_stances.append(stance.stance_q16[kSupportAdopt]);
        repeal_stances.append(stance.stance_q16[kSupportRepeal]);
        promote_stances.append(stance.stance_q16[kSupportPromote]);
        adopt_contributions.append(mul_sat(influence, stance.stance_q16[kSupportAdopt]));
        repeal_contributions.append(mul_sat(influence, stance.stance_q16[kSupportRepeal]));
        promote_contributions.append(mul_sat(influence, stance.stance_q16[kSupportPromote]));
    }
    out["stance_class_indices"] = stance_classes;
    out["class_influence"] = class_influence;
    out["adopt_stances_q16"] = adopt_stances;
    out["repeal_stances_q16"] = repeal_stances;
    out["promote_stances_q16"] = promote_stances;
    out["adopt_contributions"] = adopt_contributions;
    out["repeal_contributions"] = repeal_contributions;
    out["promote_contributions"] = promote_contributions;

    PackedInt32Array affected_synergy_ids;
    PackedByteArray current_synergy_active;
    PackedByteArray expected_synergy_active;
    if (country != nullptr &&
            ideology_id + 1 < static_cast<int32_t>(catalog.ideology_synergy_offsets.size())) {
        for (int32_t cursor = catalog.ideology_synergy_offsets[static_cast<size_t>(ideology_id)];
                cursor < catalog.ideology_synergy_offsets[static_cast<size_t>(ideology_id + 1)];
                ++cursor) {
            const int32_t synergy_id = catalog.ideology_synergy_ids[static_cast<size_t>(cursor)];
            affected_synergy_ids.append(synergy_id);
            current_synergy_active.append(synergy_is_active(catalog, *country, synergy_id) ? 1 : 0);
            expected_synergy_active.append(synergy_reqs_met(catalog, *country, synergy_id) ? 1 : 0);
        }
    }
    out["affected_synergy_ids"] = affected_synergy_ids;
    out["current_synergy_active"] = current_synergy_active;
    out["expected_synergy_active"] = expected_synergy_active;
    return out;
}

Dictionary RuntimeIdeologyReadView::explain_batch(
        uint64_t handle, const PackedInt32Array &requested) const {
    if (!explain_snapshot || !explain_snapshot->catalog)
        return unavailable("ideology_country_unknown");
    const auto &catalog = *explain_snapshot->catalog;
    const auto country_it = explain_snapshot->countries.find(handle);
    if (country_it == explain_snapshot->countries.end())
        return unavailable("ideology_country_unknown");
    const auto &country = country_it->second;

    PackedInt32Array ids;
    if (requested.is_empty()) {
        for (int32_t id = 0; id < static_cast<int32_t>(catalog.definitions.size()); ++id)
            if (idea_known(country, id)) ids.append(id);
    } else {
        std::vector<uint8_t> seen(catalog.definitions.size(), 0);
        for (const int32_t id : requested) {
            if (id < 0 || id >= static_cast<int32_t>(catalog.definitions.size()))
                return unavailable("ideology_id_invalid");
            if (seen[static_cast<size_t>(id)] != 0) continue;
            seen[static_cast<size_t>(id)] = 1;
            ids.append(id);
        }
    }

    PackedInt32Array support_q16;
    PackedInt32Array support_thresholds;
    PackedInt32Array blocking_classes;
    PackedByteArray support_available;
    PackedByteArray support_allowed;
    PackedByteArray equip_allowed;
    PackedByteArray unequip_allowed;
    PackedByteArray promote_allowed;
    PackedByteArray exclusion_allowed;
    PackedInt32Array stance_offsets;
    PackedInt32Array stance_class_indices;
    PackedInt64Array class_influence;
    PackedInt32Array adopt_stances;
    PackedInt32Array repeal_stances;
    PackedInt32Array promote_stances;
    PackedInt64Array adopt_contributions;
    PackedInt64Array repeal_contributions;
    PackedInt64Array promote_contributions;
    PackedInt32Array synergy_offsets;
    PackedInt32Array affected_synergy_ids;
    PackedByteArray current_synergy_active;
    PackedByteArray equip_synergy_active;
    PackedByteArray unequip_synergy_active;
    PackedByteArray promote_synergy_active;
    stance_offsets.append(0);
    synergy_offsets.append(0);
    uint64_t revision = 0;

    const int32_t ideology_capacity =
        country.ideology_capacity >= 0 ? country.ideology_capacity : catalog.ideology_capacity;
    const int32_t spirit_capacity =
        country.spirit_capacity >= 0 ? country.spirit_capacity : catalog.spirit_capacity;

    for (const int32_t id : ids) {
        const auto &def = catalog.definitions[static_cast<size_t>(id)];
        const auto *state = find_idea(country, id);
        std::array<SupportEval, 3> supports;
        for (int32_t direction = kSupportAdopt; direction <= kSupportPromote; ++direction) {
            supports[static_cast<size_t>(direction)] =
                evaluate_support_from_snapshot(catalog, country, id, direction);
            const auto &support = supports[static_cast<size_t>(direction)];
            support_q16.append(support.support_q16);
            support_thresholds.append(support.threshold_q16);
            blocking_classes.append(support.blocking_class);
            support_available.append(support.available ? 1 : 0);
            support_allowed.append(support.allowed ? 1 : 0);
            revision = std::max(revision, support.revision);
        }

        const bool exclusion_ok = exclusion_is_allowed(catalog, country, id);
        exclusion_allowed.append(exclusion_ok ? 1 : 0);
        const bool state_pending = state != nullptr && state->transition_active != 0;
        const bool country_pending =
            country.pending_transition_count > 0 && !catalog.synergies.empty();
        const uint8_t location = state == nullptr ? kLocInactive : state->location;
        const int32_t reconciled_level =
            state == nullptr ? -1 : std::max(state->level, unlocked_level_for(catalog, *state));
        equip_allowed.append(
            idea_known(country, id) && state != nullptr &&
            location == kLocInactive && !state_pending && !country_pending &&
            exclusion_ok && supports[kSupportAdopt].allowed &&
            country.ideology_slots_used + def.ideology_cost <= ideology_capacity ? 1 : 0);
        unequip_allowed.append(
            state != nullptr && location == kLocIdeology &&
            !state_pending && !country_pending &&
            supports[kSupportRepeal].allowed ? 1 : 0);
        promote_allowed.append(
            state != nullptr && location == kLocIdeology &&
            !state_pending && !country_pending &&
            reconciled_level >= def.min_spirit_level &&
            country.spirit_slots_used + def.spirit_cost <= spirit_capacity &&
            supports[kSupportPromote].allowed ? 1 : 0);

        for (int32_t row = def.stance_begin; row < def.stance_begin + def.stance_count; ++row) {
            const auto &stance = catalog.class_stances[static_cast<size_t>(row)];
            const int64_t influence =
                static_cast<size_t>(stance.class_index) < country.class_influence.size()
                    ? country.class_influence[static_cast<size_t>(stance.class_index)] : 0;
            stance_class_indices.append(stance.class_index);
            class_influence.append(influence);
            adopt_stances.append(stance.stance_q16[kSupportAdopt]);
            repeal_stances.append(stance.stance_q16[kSupportRepeal]);
            promote_stances.append(stance.stance_q16[kSupportPromote]);
            adopt_contributions.append(mul_sat(influence, stance.stance_q16[kSupportAdopt]));
            repeal_contributions.append(mul_sat(influence, stance.stance_q16[kSupportRepeal]));
            promote_contributions.append(mul_sat(influence, stance.stance_q16[kSupportPromote]));
        }
        stance_offsets.append(stance_class_indices.size());

        if (id + 1 < static_cast<int32_t>(catalog.ideology_synergy_offsets.size())) {
            for (int32_t cursor = catalog.ideology_synergy_offsets[static_cast<size_t>(id)];
                    cursor < catalog.ideology_synergy_offsets[static_cast<size_t>(id + 1)];
                    ++cursor) {
                const int32_t synergy_id =
                    catalog.ideology_synergy_ids[static_cast<size_t>(cursor)];
                affected_synergy_ids.append(synergy_id);
                current_synergy_active.append(
                    synergy_is_active(catalog, country, synergy_id) ? 1 : 0);
                equip_synergy_active.append(
                    synergy_reqs_met_with_override(catalog, country, synergy_id, id,
                        kLocIdeology, reconciled_level) ? 1 : 0);
                unequip_synergy_active.append(
                    synergy_reqs_met_with_override(catalog, country, synergy_id, id,
                        kLocInactive, reconciled_level) ? 1 : 0);
                promote_synergy_active.append(
                    synergy_reqs_met_with_override(catalog, country, synergy_id, id,
                        kLocNationalSpirit, reconciled_level) ? 1 : 0);
            }
        }
        synergy_offsets.append(affected_synergy_ids.size());
    }

    int64_t total_influence = 0;
    for (const int64_t value : country.class_influence)
        total_influence = add_sat(total_influence, std::max<int64_t>(0, value));

    Dictionary out;
    out["ok"] = true;
    out["ideology_ids"] = ids;
    out["support_revision"] = static_cast<int64_t>(revision);
    out["total_influence"] = total_influence;
    out["support_q16"] = support_q16;
    out["support_thresholds_q16"] = support_thresholds;
    out["support_blocking_classes"] = blocking_classes;
    out["support_available"] = support_available;
    out["support_allowed"] = support_allowed;
    out["equip_allowed"] = equip_allowed;
    out["unequip_allowed"] = unequip_allowed;
    out["promote_allowed"] = promote_allowed;
    out["exclusion_allowed"] = exclusion_allowed;
    out["stance_offsets"] = stance_offsets;
    out["stance_class_indices"] = stance_class_indices;
    out["class_influence"] = class_influence;
    out["adopt_stances_q16"] = adopt_stances;
    out["repeal_stances_q16"] = repeal_stances;
    out["promote_stances_q16"] = promote_stances;
    out["adopt_contributions"] = adopt_contributions;
    out["repeal_contributions"] = repeal_contributions;
    out["promote_contributions"] = promote_contributions;
    out["affected_synergy_offsets"] = synergy_offsets;
    out["affected_synergy_ids"] = affected_synergy_ids;
    out["current_synergy_active"] = current_synergy_active;
    out["equip_synergy_active"] = equip_synergy_active;
    out["unequip_synergy_active"] = unequip_synergy_active;
    out["promote_synergy_active"] = promote_synergy_active;
    return out;
}

} // namespace pk
