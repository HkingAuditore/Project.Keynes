#pragma once

#include "runtime_ideology_pod.h"

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>

#include <array>
#include <cstdint>
#include <memory>
#include <unordered_map>
#include <vector>

namespace pk {

struct DerivedCellFront;

// Static read-only catalog subset required to materialize explain() and
// explain_batch() on demand from an immutable published snapshot.
struct IdeologyExplainCatalog {
    struct Level {
        int64_t threshold_q16 = 0;
        int64_t daily_understanding_q16 = 0;
    };
    struct Definition {
        int32_t ideology_cost = 1;
        int32_t spirit_cost = 1;
        int32_t min_spirit_level = 0;
        int32_t level_begin = 0;
        int32_t level_count = 0;
        int32_t stance_begin = 0;
        int32_t stance_count = 0;
        std::array<int32_t, 3> support_threshold_q16{};
        int32_t exclusion_group_id = -1;
    };
    struct ClassStance {
        int32_t class_index = -1;
        std::array<int32_t, 3> stance_q16{};
        std::array<int32_t, 3> critical_min_q16{-65537, -65537, -65537};
    };
    struct SynergyRequirement {
        int32_t ideology_id = -1;
        int32_t minimum_level = 0;
        uint8_t location_mask = 0;
    };
    struct Synergy {
        int32_t requirement_begin = 0;
        int32_t requirement_count = 0;
        int32_t min_count = 0;
    };

    uint64_t catalog_hash = 0;
    int32_t ideology_capacity = 0;
    int32_t spirit_capacity = 0;
    std::vector<Definition> definitions;
    std::vector<Level> levels;
    std::vector<ClassStance> class_stances;
    std::vector<Synergy> synergies;
    std::vector<SynergyRequirement> synergy_requirements;
    std::vector<int32_t> ideology_synergy_offsets;
    std::vector<int32_t> ideology_synergy_ids;
};

struct IdeologyExplainCountry {
    struct Idea {
        int32_t ideology_id = -1;
        int32_t level = -1;
        int64_t understanding_q16 = 0;
        uint8_t location = 0;
        uint8_t transition_active = 0;
    };

    uint64_t handle = 0;
    uint64_t support_revision = 0;
    bool support_snapshot_valid = false;
    int32_t ideology_slots_used = 0;
    int32_t spirit_slots_used = 0;
    int32_t ideology_capacity = -1;
    int32_t spirit_capacity = -1;
    int32_t pending_transition_count = 0;
    std::vector<uint64_t> known_bits;
    std::vector<uint64_t> active_synergy_bits;
    std::vector<int64_t> class_influence;
    std::vector<Idea> ideas;
    std::vector<int32_t> active_state_indices;
};

struct IdeologyExplainSnapshot {
    std::shared_ptr<const IdeologyExplainCatalog> catalog;
    std::unordered_map<uint64_t, IdeologyExplainCountry> countries;
};

// Latest immutable projections used by the facade and the save providers.
struct RuntimeIdeologyReadView {
    struct CardView {
        godot::Dictionary state;
        godot::Dictionary instances;
        godot::Dictionary targets;
        godot::Dictionary eligibility;
    };

    godot::Dictionary report;
    godot::Dictionary receipts;
    godot::PackedByteArray save;
    std::shared_ptr<const RuntimeIdeologyPodSnapshot> business;
    std::shared_ptr<const DerivedCellFront> derived;
    std::unordered_map<uint64_t, CardView> countries;
    std::shared_ptr<const IdeologyExplainSnapshot> explain_snapshot;

    godot::Dictionary filter_receipts(int64_t after, int32_t limit) const;
    godot::Dictionary explain(uint64_t handle, int32_t ideology_id) const;
    godot::Dictionary explain_batch(uint64_t handle, const godot::PackedInt32Array &ids) const;
};

} // namespace pk
