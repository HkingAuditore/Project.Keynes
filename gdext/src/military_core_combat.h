#pragma once

#include "military_core.h"
#include "military_core_internal.h"

#include <algorithm>
#include <cstdint>

namespace pk {

namespace mil {

// Guns fill at most three tenths of a front; everyone else fills the rest.
constexpr int64_t kGunFrontTenths = 3;

inline int64_t strength_part(int64_t value, int64_t part, int64_t whole) {
    return part < whole ? mul_div(value, part, whole) : value;
}

inline int64_t strength_sum(int64_t a, int64_t b) { return a + std::min(b, INT64_MAX - a); }

inline CombatForce::Arm strength_take(const CombatForce::Arm &arm, int64_t heads) {
    return {heads, strength_part(arm.attack, heads, arm.heads), strength_part(arm.defence, heads, arm.heads),
            strength_part(arm.siege, heads, arm.heads)};
}

// The people who can actually reach the enemy across `width`. Troops beyond it
// add nothing today: they are the reserve that shares the loss of cohesion.
inline CombatForce::Arm deploy_force(const CombatForce &force, int64_t width) {
    const int64_t battery = std::min(force.guns.heads, width * kGunFrontTenths / 10);
    const auto guns = strength_take(force.guns, battery);
    const auto troops = strength_take(force.troops, std::min(force.troops.heads, width - battery));
    return {guns.heads + troops.heads, strength_sum(guns.attack, troops.attack),
            strength_sum(guns.defence, troops.defence), strength_sum(guns.siege, troops.siege)};
}

// Contributions in eighths of a soldier. Actual exposure stays integral.
inline int64_t front_eighths(int64_t n, int64_t width) {
    const auto tier = [&](int64_t start, int64_t span) {
        return std::clamp<int64_t>(n - start * width, 0, span * width);
    };
    return 8 * tier(0,1) + 4 * tier(1,1) + 2 * tier(2,2) + tier(4,4);
}
inline CombatForce::Arm deploy_front(const CombatForce &force, int64_t width) {
    const auto arm = [](const CombatForce::Arm &a, int64_t w) {
        if (a.heads <= w) return a;
        const int64_t e = front_eighths(a.heads, w);
        // Siege is a ratio of deployed gunners, not an extra source of firepower.
        return CombatForce::Arm{w, mul_div(a.attack, e, 8 * a.heads), mul_div(a.defence, e, 8 * a.heads),
                                mul_div(a.siege, w, a.heads)};
    };
    const auto g = arm(force.guns, width * kGunFrontTenths / 10);
    const auto t = arm(force.troops, width - g.heads);
    return {g.heads + t.heads, strength_sum(g.attack,t.attack), strength_sum(g.defence,t.defence),
            strength_sum(g.siege,t.siege)};
}

// The fraction part/whole of a force, drawn evenly from both arms. Heads are
// rounded once for the whole force; strength keeps its own fraction, so even
// a single soldier can answer two attacks.
inline CombatForce split_force(const CombatForce &force, int64_t part, int64_t whole) {
    if (part >= whole) return force;
    const auto cut = [&](const CombatForce::Arm &arm) -> CombatForce::Arm {
        return {mul_div(arm.heads, part, whole), mul_div(arm.attack, part, whole),
                mul_div(arm.defence, part, whole), mul_div(arm.siege, part, whole)};
    };
    CombatForce out{cut(force.troops), cut(force.guns)};
    out.troops.heads = mul_div(force.heads(), part, whole) - out.guns.heads;
    return out;
}

// How far the deployed column cancels fortifications. A battery that fills its
// share of the front works at its rated value, a lone gun barely at all.
inline int32_t siege_ignore_q16(const CombatForce::Arm &deployed) {
    if (deployed.heads <= 0) return 0;
    return int32_t(std::min<int64_t>(
        mul_div(deployed.siege, 10, deployed.heads * kGunFrontTenths), MILITARY_Q16));
}

} // namespace mil
} // namespace pk
