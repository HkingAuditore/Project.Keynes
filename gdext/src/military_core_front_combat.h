#pragma once
#include "military_core_stores.h"
namespace pk {
// Ephemeral plan. Never serialized or used as input to a later day.
struct MilitaryFrontClash {
    struct Bank {
        CombatForce force;
        int64_t capacity = 0, local = 0, field = 0, exposed = 0;
        int32_t prefix = 0, weights = 0, directions = 0;
        size_t first = 0, end = 0;
        bool advancing = false;
    };
    struct LossSource { int32_t army, cell; int64_t heads, exposed; };
    struct Totals {
        CombatForce total[2];
        CombatForce::Arm line[2];
        int64_t field_heads[2] = {}, engaged[2] = {}, strength[2] = {}, local_def[2] = {};
        int64_t weakest[2] = {MILITARY_Q16, MILITARY_Q16};
        int64_t best_margin[2] = {INT64_MIN, INT64_MIN};
        int32_t best_from[2] = {-1,-1}, best_target[2] = {-1,-1};
        int64_t contested[2] = {}, battle_power[2] = {};
        int32_t battle_cell = -1;
        int32_t width_cell = -1, contacts = 0;
        int64_t width = 0;
        bool pushing[2] = {}, preferred[2] = {};
        int64_t terrain[2] = {MILITARY_Q16,MILITARY_Q16}, fort[2] = {MILITARY_Q16,MILITARY_Q16};
        bool river[2] = {}, early[2] = {};
    } sum;
    std::vector<Bank> banks[2];
    std::vector<LossSource> sources[2];
    std::vector<int64_t> widths;
};
} // namespace pk
