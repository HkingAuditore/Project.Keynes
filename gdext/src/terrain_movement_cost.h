#pragma once

#include <cstdint>

namespace pk {

// Unified multi-layer terrain movement cost table shared by Economy (trade
// caravans, colonization expeditions) and Military (armies, supply convoys).
//
// Resolution: 1 plain hex = kTerrainCostScale (10) cost points.
// Keeping integer resolution at 10x lets both Economy (integer Dijkstra) and
// Military (Q16 move points) express fine-grained differences across landform,
// vegetation, surface cover, and river crossings with one source of truth.
constexpr int32_t kTerrainCostScale = 10;
constexpr int32_t kTerrainRiverCrossingCost = 10;
constexpr int32_t kTerrainMinCorridorStepCost = 5;  // river/canal half-cost floor

struct TerrainLandformCost {
    int16_t flat;
    int16_t rough;
};

// Indexed by LandformType.LF (scripts/geography/landform_type.gd).
inline TerrainLandformCost terrain_landform_cost(uint8_t landform) {
    switch (landform) {
        case 4:  return {10, 0};   // PLAIN (1.0x)
        case 5:  return {10, 0};   // LOWLAND (1.0x)
        case 6:  return {10, 12};  // HILL (2.2x)
        case 7:  return {75, 75};  // MOUNTAIN (15.0x)
        case 9:  return {12, 12};  // DELTA (2.4x)
        case 10: return {18, 14};  // BADLANDS (3.2x)
        case 11: return {14, 8};   // SALT_FLAT (2.2x)
        case 13: return {14, 6};   // PLATEAU (2.0x)
        case 14: return {12, 14};  // RIFT_VALLEY (2.6x)
        case 15: return {18, 18};  // CANYON (3.6x)
        default: return {0, 0};    // Water / PEAK / VOLCANO
    }
}

// Indexed by VegetationType.VEG (scripts/geography/vegetation_type.gd).
inline int16_t terrain_vegetation_cost(uint8_t vegetation) {
    switch (vegetation) {
        case 2: case 3: case 6: case 11: case 16:
            return 6;   // tundra / alpine tundra / shrubs / desert scrub (+0.6x)
        case 5: case 7: case 8: case 12: case 15: case 24: case 25:
            return 12;  // forests: taiga / deciduous / conifer / subtropical / dry / cloud / monsoon (+1.2x)
        case 1: case 17:
            return 14;  // polar desert / xeric desert (+1.4x)
        case 14: case 19: case 20: case 21: case 27:
            return 24;  // rainforest / mangrove / swamp / marsh / peat bog (+2.4x)
        default:
            return 0;   // grass / steppe / savanna / oasis / meadow / none
    }
}

// Indexed by CoverType.CV (scripts/geography/cover_type.gd).
// Sea ice / pelagic bloom are water overlays and intentionally add 0 so
// seasonal sea-ice flips never perturb land route costs.
inline int16_t terrain_cover_cost(uint8_t cover) {
    switch (cover) {
        case 1: return 12;  // SNOW (+1.2x)
        case 2: return 35;  // GLACIER (+3.5x)
        case 5: return 24;  // FLOODING (+2.4x)
        default: return 0;  // NONE / SEA_ICE / PERMAFROST / PELAGIC_BLOOM
    }
}

inline int32_t terrain_land_enter_cost(uint8_t landform, uint8_t vegetation,
                                       uint8_t cover) {
    const TerrainLandformCost lf = terrain_landform_cost(landform);
    int32_t cost = static_cast<int32_t>(lf.flat) + static_cast<int32_t>(lf.rough) +
        static_cast<int32_t>(terrain_vegetation_cost(vegetation)) +
        static_cast<int32_t>(terrain_cover_cost(cover));
    return cost < kTerrainCostScale ? kTerrainCostScale : cost;
}

}  // namespace pk
