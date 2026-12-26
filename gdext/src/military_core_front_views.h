#pragma once

#include <cstdint>
#include <vector>

namespace pk {

// A stretch of enemy border no front covers yet. The id names the war and the
// lowest cell of the stretch on the day it was offered.
struct MilitaryBorderSegment {
    int32_t war = -1;
    std::vector<int32_t> cells; // ascending
    bool coastal = false;
    int64_t id() const;
};

// Publication only: what each idle corps would face marching there.
struct MilitaryOpenFrontQuote {
    struct Offer {
        uint64_t corps = 0;
        const char *status = "planning"; // planning, route, ready
        int32_t days = -1, landing = -1, loss_bp = 0, supply_bp = -1;
    };
    MilitaryBorderSegment segment;
    int64_t enemy_heads_min = 0;
    uint8_t enemy_known = 0; // MilitaryFrontSight
    std::vector<Offer> corps;
};

// What the observer sees of a country it is not fighting. Publication only.
struct MilitaryNeighborOutlook {
    int32_t slot = -1;
    int64_t enemy_heads_min = 0;
    uint8_t enemy_known = 0, verdict = 0; // MilitaryFrontSight, MilitaryFrontVerdict
};

// Whole-corps strength and why it is below a full establishment.
struct MilitaryCorpsStrength {
    int64_t now = 0, full = 0, short_heads = 0, short_gear = 0, short_condition = 0;
};

enum MilitaryFrontVerdict : uint8_t { FRONT_UNKNOWN, FRONT_WEAK, FRONT_BEHIND, FRONT_EVEN, FRONT_AHEAD, FRONT_STRONG };
enum MilitaryFrontSight : uint8_t { FRONT_ENEMY_HIDDEN, FRONT_ENEMY_PARTIAL, FRONT_ENEMY_SEEN };
enum MilitaryFrontFactor : uint8_t {
    FACTOR_FORT, FACTOR_TERRAIN, FACTOR_RIVER, FACTOR_FIRST_MONTH, FACTOR_CONDITION, FACTOR_CROWDED, FACTOR_SHELTER,
};
struct MilitaryFrontAssessment {
    struct Factor { uint8_t code = 0; int32_t effect_bp = 0; uint8_t side = 0; }; // side 0 ours, 1 theirs
    int64_t own_heads = 0, own_engaged = 0, enemy_heads_min = 0, rank = 0;
    int64_t own_power = 0, enemy_power_min = 0;
    uint8_t enemy_known = FRONT_ENEMY_HIDDEN, verdict = FRONT_UNKNOWN;
    bool attacking = false; // judged as an attack, otherwise as a defence
    int32_t share_bp = 0, target_cell = -1, days_min = -1, days_max = -1;
    std::vector<Factor> factors;
};

} // namespace pk
