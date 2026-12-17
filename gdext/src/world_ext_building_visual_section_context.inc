// Context helpers for settlement art & spatial grammar:
//   - Regional architectural styles (Temperate / Mediterranean / Arid / EastAsian / Nordic)
//   - Pseudo-4D stateless deterministic historical stratification (slot_era <= cell_era)
//   - Emilien et al. (2012) -1 hard-veto interest-field core placement

enum RegionStyle : int {
    kRegTemperate = 0,
    kRegMediterranean = 1,
    kRegArid = 2,
    kRegEastAsian = 3,
    kRegNordic = 4,
};

// Unit direction vectors matching HexUtils.CUBE_DIRECTIONS (0=E, 1=NE, 2=NW, 3=W, 4=SW, 5=SE)
// in pointy-top screen coordinates (+x right, +y down).
constexpr double kHexDirX[6] = {
    1.0, 0.5, -0.5, -1.0, -0.5, 0.5
};
constexpr double kHexDirY[6] = {
    0.0, -0.8660254037844386, -0.8660254037844386, 0.0, 0.8660254037844386, 0.8660254037844386
};

int regional_village_roof(int band, int region_style, Rng &r) {
    if (band == kStoneAge) return kThatch;
    if (band == kAgrarian) {
        if (region_style == kRegArid) return r.chance(0.75) ? kEarth : kThatch;
        if (region_style == kRegNordic) return r.chance(0.55) ? kShingle : kThatch;
        if (region_style == kRegMediterranean) return r.chance(0.45) ? kTile : kThatch;
        return kThatch;
    }
    if (band <= kEarlyModern) {
        switch (region_style) {
        case kRegMediterranean:
            return r.chance(0.84) ? kTile : kStone;
        case kRegArid:
            return r.chance(0.68) ? kEarth : (r.chance(0.65) ? kStone : kTile);
        case kRegEastAsian:
            return r.chance(0.72) ? kSlate : kTile;
        case kRegNordic:
            return r.chance(0.62) ? kShingle : kSlate;
        default:
            return band == kClassical
                    ? (r.chance(0.68) ? kTile : kShingle)
                    : (r.chance(0.52) ? kTile : kSlate);
        }
    }
    if (band == kIndustrial) {
        if (region_style == kRegMediterranean) return r.chance(0.68) ? kTile : kSlate;
        if (region_style == kRegArid) return r.chance(0.52) ? kEarth : kBitumen;
        if (region_style == kRegEastAsian) return r.chance(0.68) ? kSlate : kTile;
        return r.chance(0.58) ? kSlate : kBrick;
    }
    if (band == kAtomic) {
        if (region_style == kRegMediterranean) return r.chance(0.55) ? kTile : kConcrete;
        if (region_style == kRegArid) return r.chance(0.65) ? kConcrete : kBitumen;
        return r.chance(0.48) ? kTile : kBitumen;
    }
    return kConcrete;
}

int regional_roof_material(int base_mat, const Settlement &st, double wealth, Rng &r) {
    if (st.band == kStoneAge) return kThatch;
    if (st.band >= kInformation) return base_mat;
    // Keep functional roofs (glass, copper, solar, green, hay, charcoal) intact.
    if (base_mat == kGlass || base_mat == kCopper || base_mat == kSolarRoof ||
            base_mat == kGreenRoof || base_mat == kHay || base_mat == kCharcoal) {
        return base_mat;
    }
    if (st.band <= kEarlyModern) {
        switch (st.region_style) {
        case kRegMediterranean:
            if (wealth < 0.25 && st.band == kAgrarian) return kThatch;
            return r.chance(0.82) ? kTile : kStone;
        case kRegArid:
            if (base_mat == kThatch && st.band >= kClassical) return kEarth;
            return r.chance(0.64) ? kEarth : (r.chance(0.65) ? kStone : kTile);
        case kRegEastAsian:
            if (wealth < 0.22 && st.band <= kAgrarian) return kThatch;
            return r.chance(0.70) ? kSlate : kTile;
        case kRegNordic:
            if (wealth < 0.25 && st.band <= kAgrarian) return kThatch;
            return r.chance(0.58) ? kShingle : kSlate;
        default:
            break;
        }
    } else if (st.band == kIndustrial) {
        if (st.region_style == kRegMediterranean && r.chance(0.55)) return kTile;
        if (st.region_style == kRegArid && r.chance(0.45)) return kEarth;
        if (st.region_style == kRegEastAsian && r.chance(0.50)) return kSlate;
    }
    return base_mat;
}

// Stateless Pseudo-4D historical stratification:
// Derives an effective runtime era (0..10) for a single slot deterministically from
// its cell era, tier, urban ring, wealth/poverty, and stable hash.
// Guarantees: 0 <= slot_era <= cell_era (monotonic ceiling, 0 bytes persisted).
int effective_slot_era(int cell_era, int tier, int ring, bool is_poor,
        bool is_landmark, uint32_t slot_hash) {
    const int clamped_era = std::max(0, std::min(10, cell_era));
    if (clamped_era <= 1) return clamped_era;
    const double u = double(slot_hash & 0xffffU) / 65536.0;
    int target = clamped_era;
    if (is_poor) {
        // Informal / poor fringe stock lags 1-2 eras behind the city's frontier.
        const int lag = u < 0.55 ? 1 : (clamped_era >= 4 ? 2 : 1);
        target = std::max(0, clamped_era - lag);
    } else if (ring >= 5 && clamped_era >= 3) {
        // Outer rural / extractive ring adopts modern architecture slightly slower.
        if (u < 0.42) {
            target = std::max(1, clamped_era - (u < 0.18 && clamped_era >= 5 ? 2 : 1));
        }
    } else if (clamped_era >= 6 && tier >= 4) {
        // Mature cities retain a visible historic old-town core (ring 0-1) plus
        // transitional stock (ring 2), while modern growth dominates outer rings.
        if (ring == 0) {
            if (is_landmark && u < 0.55) {
                target = std::min(clamped_era, 3 + int((slot_hash >> 16U) % 3U)); // Era 3..5 heritage landmark
            } else if (u < 0.34) {
                target = std::min(clamped_era, 2 + int((slot_hash >> 16U) % 4U)); // Era 2..5 historic core
            } else if (u < 0.52) {
                target = std::max(2, clamped_era - 2);
            }
        } else if (ring == 1) {
            if (u < 0.28) {
                target = std::min(clamped_era, 3 + int((slot_hash >> 16U) % 3U)); // Era 3..5 old quarter
            } else if (u < 0.46) {
                target = std::max(2, clamped_era - 1);
            }
        } else if (ring == 2) {
            if (u < 0.16) {
                target = std::max(2, clamped_era - 2);
            } else if (u < 0.30) {
                target = std::max(2, clamped_era - 1);
            }
        }
    } else if (clamped_era >= 3 && tier >= 3 && ring <= 1 && u < 0.22) {
        target = std::max(1, clamped_era - 1);
    }
    return std::max(0, std::min(clamped_era, target));
}

// Construction age follows a fixed tier ladder rather than the current cell
// aggregate. A house that existed at tier 4 keeps its original build era when
// the city later reaches tier 7, while newly added lots inherit the new tier's
// era. The current cell era still acts as an upper bound.
int historical_slot_era(int cell_era, int cohort_tier, int ring, bool is_poor,
        bool is_landmark, uint32_t slot_hash) {
    constexpr int kCohortEra[8] = {0, 0, 1, 2, 4, 6, 8, 9};
    const int clamped_tier = std::max(0, std::min(7, cohort_tier));
    const int ceiling = kCohortEra[clamped_tier];
    const int clamped_era = std::max(0, std::min(10, cell_era));
    const uint32_t u = slot_hash & 0xffffU;
    int target = ceiling;
    if (is_poor && ceiling >= 2 && u < 0x9c00U) target = ceiling - 1;
    else if (ring >= 5 && ceiling >= 4 && u < 0x7400U) target = ceiling - 1;
    else if (ring == 0 && ceiling >= 7 && is_landmark && u < 0x8000U) {
        target = 3 + int((slot_hash >> 16U) % 3U);
    } else if (ring <= 1 && ceiling >= 5 && u < 0x3800U) {
        target = std::max(2, ceiling - 2);
    }
    return std::min(clamped_era, std::max(0, target));
}
