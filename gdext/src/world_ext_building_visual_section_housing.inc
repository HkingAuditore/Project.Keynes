// --- Material & dwelling palettes (moved from world_ext_building_visual.cpp) -

int village_roof_for(int band, Rng &r) {
    switch (band) {
    case kStoneAge:
    case kAgrarian: return kThatch;
    case kClassical: return r.chance(0.7) ? kTile : kThatch;
    case kEarlyModern: return r.chance(0.55) ? kTile : kSlate;
    case kIndustrial: return r.chance(0.6) ? kSlate : kTile;
    case kAtomic: return r.chance(0.5) ? kTile : kBitumen;
    default: return kConcrete;
    }
}

int house_roof(const Settlement &st, Rng &r, double w) {
    const bool poor = w < 0.30;
    const bool rich = w >= 0.75;
    if (!poor && !rich && r.chance(0.72)) return st.village_roof;
    switch (st.band) {
    case kStoneAge: return kThatch;
    case kAgrarian:
        return poor ? kThatch : (rich ? (r.chance(0.6) ? kShingle : kTile)
                : (r.chance(0.75) ? kThatch : kShingle));
    case kClassical:
        return poor ? kThatch : (rich ? kTile : (r.chance(0.6) ? kTile : kThatch));
    case kEarlyModern:
        return poor ? (r.chance(0.6) ? kThatch : kShingle)
                : (rich ? kSlate : (r.chance(0.5) ? kTile : kSlate));
    case kIndustrial:
        return poor ? (r.chance(0.6) ? kMetal : kBitumen)
                : (rich ? (r.chance(0.75) ? kSlate : kCopper) : (r.chance(0.6) ? kSlate : kTile));
    case kAtomic:
        return poor ? (r.chance(0.5) ? kMetal : kBitumen)
                : (rich ? kTile : (r.chance(0.5) ? kTile : kBitumen));
    default:
        return poor ? (r.chance(0.5) ? kMetal : kConcrete)
                : (rich ? (r.chance(0.5) ? kGreenRoof : kSolarRoof)
                        : (r.chance(0.5) ? kConcrete : kSolarRoof));
    }
}

int flat_roof(const Settlement &st, Rng &r, double w) {
    if (st.band <= kAtomic) {
        return w < 0.30 ? kBitumen : (r.chance(0.5) ? kBitumen : kConcrete);
    }
    if (w < 0.30) return kConcrete;
    if (w >= 0.70) return r.chance(0.5) ? kGreenRoof : kSolarRoof;
    return r.chance(0.5) ? kConcrete : kSolarRoof;
}

Part dwelling(const Settlement &st, Rng &r, double w) {
    const int roof = house_roof(st, r, w);
    const double m = 0.85 + 0.35 * w;
    Part p;
    switch (st.band) {
    case kStoneAge: {
        const double radius = r.range(0.62, 0.86) * m;
        return make_part(kCone, kThatch, radius, radius, 0.30, r.range(1.05, 1.30));
    }
    case kAgrarian:
        p = make_part(r.chance(0.5) ? kHipped : kGable, roof,
            r.range(1.20, 1.55), r.range(0.74, 0.90), 0.48, r.range(1.35, 1.55));
        break;
    case kClassical:
    case kEarlyModern:
        p = make_part(r.chance(0.65) ? kGable : kHipped, roof,
            r.range(1.05, 1.45), r.range(0.76, 0.92), r.range(0.80, 1.00), r.range(1.55, 1.80));
        break;
    case kIndustrial:
        p = make_part(kGable, roof, r.range(1.15, 1.55), r.range(0.82, 0.95),
            1.20, r.range(1.90, 2.10));
        break;
    case kAtomic:
        if (r.chance(0.55)) {
            p = make_part(kHipped, roof, r.range(1.10, 1.40), r.range(0.85, 1.00), 0.90, 1.45);
        } else {
            const double he = r.range(1.5, 2.1);
            p = make_part(kFlat, flat_roof(st, r, w), r.range(1.40, 1.80), r.range(0.90, 1.10), he, he);
        }
        break;
    default: {
        const double he = r.range(1.2, 1.8);
        p = make_part(kFlat, flat_roof(st, r, w), r.range(1.20, 1.70), r.range(0.95, 1.25), he, he);
        break;
    }
    }
    p.hl *= m;
    p.hw *= m;
    return p;
}

void add_plots(const Settlement &st, Rng &r, Lot &lot, int kind, int count,
        double v_front, double flag) {
    const double scale = st.band >= kIndustrial ? 1.35 : 1.0;
    const double plot_hw = r.range(0.72, 0.98) * scale;
    for (int k = 0; k < count; ++k) {
        const double plot_hl = r.range(1.9, 3.0) * scale;
        const double u = (double(k) - 0.5 * double(count - 1)) * (2.0 * plot_hw + 0.16);
        lot.put_ground(make_ground(kind, plot_hl, plot_hw, r.next(), flag, true, true),
            u, v_front);
    }
}

// --- Housing (extracted from building_families.inc to break the courtyard
//     monopoly and apply regional architectural vocabulary) -----------------

// Regional dwelling footprint: arid regions favor flat mudbrick roofs;
// northern & temperate regions favor pitched gables/hipped roofs.
Part regional_dwelling(const Settlement &st, Rng &r, double w) {
    Part p = dwelling(st, r, w);
    p.material = regional_roof_material(p.material, st, w, r);
    if (st.region_style == kRegArid && st.band >= kAgrarian && st.band <= kIndustrial) {
        if (r.chance(0.74)) {
            p.form = kFlat;
            p.he = std::max(0.55, p.he * 1.05);
            p.hr = p.he;
            p.material = r.chance(0.72) ? kEarth : kStone;
        }
    } else if (st.region_style == kRegEastAsian && st.band >= kClassical && st.band <= kEarlyModern) {
        if (r.chance(0.65)) {
            p.form = kHipped;
            p.material = r.chance(0.75) ? kSlate : kTile;
        }
    }
    return p;
}

// Preserve the earliest property boundaries. A new roof and taller walls can
// replace a hut on a known plot without moving its frontage or its neighbors.
void build_founding_home(const Settlement &st, Rng &r, uint32_t plot_seed, Lot &lot) {
    Rng boundary(plot_seed);
    Part home = regional_dwelling(st, r, st.wealth);
    home.hl = boundary.range(0.80, 1.02);
    home.hw = boundary.range(0.66, 0.84);
    lot.put(home, 0.0, 0.14);
    if (boundary.chance(0.55)) {
        lot.put_ground(make_ground(kGarden, home.hl * 0.94, 0.48, st.wealth, 0.0, false, true),
                0.0, lot.depth() + 0.14);
    }
}

// Typology follows tier, era band, regional style and wealth:
// replaces the old 100% kCourtyard monopoly at tier >= 5 with a rich mix of
// street-hugging rowhouses, L-wing / U-wing compounds, compact townhouses,
// regional courtyards, and modern setback mid/high-rise slabs.
void build_house(const Settlement &st, Rng &r, double w, Lot &lot) {
    const double m = 0.84 + 0.34 * w;
    const int t = st.tier;
    if (st.band == kStoneAge) {
        Part hut = regional_dwelling(st, r, w);
        lot.put(hut, 0.0, 0.14);
        if (t >= 3 && r.chance(0.55)) {
            Part second = regional_dwelling(st, r, w);
            lot.put(second, hut.hl + 0.18 + second.hl, r.range(0.10, 0.36));
        }
        return;
    }

    const int roof = regional_roof_material(house_roof(st, r, w), st, w, r);

    // Rural hamlets & small agrarian villages: detached farmstead + outbuilding/garden.
    if (t <= 2 || (st.band == kAgrarian && t <= 3)) {
        Part house = regional_dwelling(st, r, w);
        lot.put(house, 0.0, 0.14);
        if (r.chance(0.42 + 0.25 * w)) {
            const int shed_form = (st.region_style == kRegArid && r.chance(0.7)) ? kFlat : kGable;
            const double she = shed_form == kFlat ? 0.55 : 0.34;
            const double shr = shed_form == kFlat ? 0.55 : 0.86;
            Part shed = make_part(shed_form,
                    regional_roof_material(house_roof(st, r, w * 0.6), st, w * 0.6, r),
                    0.54 * m, 0.40 * m, she, shr, true);
            lot.put(shed, house.hl + 0.22 + shed.hw, 0.18);
        }
        if (r.chance(0.35 + w * 0.55)) {
            lot.put_ground(make_ground(kGarden, house.hl * 0.92, 0.52 * m, w, 0.0, false, true),
                    0.0, lot.depth() + 0.10);
        }
        return;
    }

    // Small towns (tier 3-4) and historic/early-modern cities (tier 5-7):
    // varied urban block grammar instead of identical giant donuts.
    if (st.band <= kEarlyModern) {
        const double roll = r.next();
        const double he = (st.band == kEarlyModern ? 1.05 : 0.85) + (t >= 5 ? 0.22 : 0.0);
        const double hr = he + (st.region_style == kRegArid ? 0.0 : 0.68);
        const bool arid_flat = st.region_style == kRegArid && r.chance(0.72);
        const double court_prob = (st.region_style == kRegMediterranean ||
                st.region_style == kRegEastAsian || st.region_style == kRegArid)
                ? (t >= 5 ? 0.22 : 0.12)
                : (t >= 5 ? 0.10 : 0.05);

        if (roll < 0.44) {
            // Street-hugging rowhouse strip (3-5 tight terraced bays).
            const double strip_hl = r.range(1.25, 1.75) * m;
            const double strip_hw = r.range(0.58, 0.74) * m;
            lot.put(make_part(arid_flat ? kFlat : kRowhouse, roof,
                    strip_hl, strip_hw, he, arid_flat ? he : hr), 0.0, 0.10);
            if (r.chance(0.32 + w * 0.30)) {
                lot.put_ground(make_ground(kGarden, strip_hl * 0.85, 0.36 * m, w, 0.0, false, true),
                        0.0, lot.depth() + 0.08);
            }
            return;
        }
        if (roll < 0.72) {
            // L-wing or U-wing townhouse enclosing a compact back yard.
            const int form = r.chance(0.58) ? kLWing : kUWing;
            const double hl = r.range(1.10, 1.48) * m;
            const double hw = r.range(0.84, 1.12) * m;
            lot.put(make_part(form, roof, hl, hw, he, arid_flat ? he : hr), 0.0, 0.12);
            return;
        }
        if (roll < 1.0 - court_prob) {
            // Pair of compact pitched/hipped burgher townhouses with slight height step.
            const int units = t >= 5 ? (2 + r.pick(2)) : 2;
            const double unit_hl = r.range(0.54, 0.68) * m;
            const int form = arid_flat ? kFlat : (r.chance(0.55) ? kGable : kHipped);
            for (int k = 0; k < units; ++k) {
                const double dh = r.range(-0.12, 0.18);
                const int m_k = r.chance(0.75) ? roof
                        : regional_roof_material(house_roof(st, r, w), st, w, r);
                lot.put(make_part(form, m_k, unit_hl, r.range(0.68, 0.82) * m,
                        he + dh, arid_flat ? he + dh : he + dh + 0.62),
                        double(k) * 1.96 * unit_hl, 0.12 + r.range(0.0, 0.08));
            }
            return;
        }
        // Restrained, proportionally sized courtyard block (~10-22% share).
        const double s = (t >= 6 ? 1.04 : 0.90) * m;
        lot.put(make_part(kCourtyard, roof, 1.24 * s, 1.08 * s,
                he, arid_flat ? he : he + 0.60), 0.0, 0.12);
        return;
    }

    // Industrial era: dense brick/slate terraced strips, U-wing tenements, perimeter blocks.
    if (st.band == kIndustrial) {
        const double he = 1.35 + 0.30 * double(std::max(0, t - 4));
        const double roll = r.next();
        if (roll < 0.52) {
            const double strip_hl = r.range(1.45, 2.00) * m;
            const double strip_hw = r.range(0.64, 0.80) * m;
            lot.put(make_part(kRowhouse, roof, strip_hl, strip_hw, he, he + 0.68), 0.0, 0.10);
        } else if (roll < 0.82) {
            const int form = r.chance(0.50) ? kUWing : kLWing;
            lot.put(make_part(form, roof, r.range(1.25, 1.65) * m, r.range(0.92, 1.18) * m,
                    he, he + 0.65), 0.0, 0.12);
        } else {
            const int units = 2 + r.pick(2);
            const double unit_hl = r.range(0.62, 0.74) * m;
            for (int k = 0; k < units; ++k) {
                lot.put(make_part(kGable, roof, unit_hl, 0.80 * m, he, he + 0.68),
                        double(k) * 1.98 * unit_hl, 0.12);
            }
        }
        return;
    }

    // Atomic & Information eras: accessibility-scaled setback towers, slabs & L-blocks.
    const int top = flat_roof(st, r, w);
    if (t >= 6 && st.band >= kInformation) {
        const double he = r.range(2.3, 3.6) * st.tall;
        if (r.chance(0.55)) {
            // Podium + slender glass/concrete setback tower.
            const double ph = r.range(0.85, 1.20);
            lot.put(make_part(kFlat, kConcrete, 1.18 * m, 0.96 * m, ph, ph), 0.0, 0.14);
            lot.put(make_part(kFlat, w > 0.52 ? kGlass : top, 0.74 * m, 0.68 * m, he, he),
                    r.range(-0.12, 0.12) * m, 0.24);
        } else {
            lot.put(make_part(r.chance(0.5) ? kLWing : kFlat, top, 1.48 * m, 0.86 * m,
                    he * 0.78, he * 0.78), 0.0, 0.14);
        }
        if (w > 0.45) {
            lot.put_ground(make_ground(kGarden, 1.15 * m, 0.38 * m, w, 0.0, false, true),
                    0.0, lot.depth() + 0.08);
        }
        return;
    }
    const double he = r.range(1.35, 2.15) * st.tall;
    if (r.chance(0.45)) {
        lot.put(make_part(kLWing, top, 1.45 * m, 0.92 * m, he, he), 0.0, 0.14);
    } else if (t >= 5) {
        lot.put(make_part(kFlat, top, 1.65 * m, 0.74 * m, he, he), 0.0, 0.14);
    } else {
        lot.put(make_part(r.chance(0.5) ? kHipped : kFlat,
                r.chance(0.5) ? roof : top, 1.25 * m, 0.85 * m, he * 0.8, he * 1.15), 0.0, 0.14);
    }
    if (w > 0.48) {
        lot.put_ground(make_ground(kGarden, 1.25 * m, 0.40 * m, w, 0.0, false, true),
                0.0, lot.depth() + 0.08);
    }
}

void build_villa(const Settlement &st, Rng &r, Lot &lot) {
    const double w = 1.0;
    const int roof = regional_roof_material(house_roof(st, r, w), st, w, r);
    switch (st.band) {
    case kStoneAge:
        lot.put(make_part(kCone, kThatch, 1.15, 1.15, 0.40, 1.75), 0.0, 0.18);
        lot.put(make_part(kCone, kThatch, 0.58, 0.58, 0.28, 1.05), 1.15 + 0.28 + 0.58, 0.38);
        return;
    case kAgrarian: {
        Part hall = make_part(st.region_style == kRegArid ? kFlat : kHipped,
                roof, 1.85, 0.90, 0.62, st.region_style == kRegArid ? 0.62 : 1.72);
        lot.put(hall, 0.0, 0.20);
        lot.put_ground(make_ground(kGarden, 1.65, 0.65, w, 0.0, false, true), 0.0, lot.depth() + 0.12);
        return;
    }
    case kClassical:
    case kEarlyModern: {
        const bool arid_flat = st.region_style == kRegArid;
        const int form = r.chance(0.55) ? kCourtyard : kUWing;
        Part court = make_part(form, roof, 1.55, 1.35, 1.05, arid_flat ? 1.05 : 1.72);
        lot.put(court, 0.0, 0.20);
        lot.put_ground(make_ground(kGarden, 1.60, 0.65, w, 0.0, false, true), 0.0, lot.depth() + 0.12);
        return;
    }
    case kIndustrial: {
        Part mansion = make_part(kHipped, r.chance(0.65) ? kSlate : kCopper, 1.58, 1.05, 1.60, 2.45);
        lot.put(mansion, 0.0, 0.30);
        lot.put(make_part(kGable, roof, 0.65, 0.48, 0.95, 1.52, true),
                mansion.hl + 0.32 + 0.48, 0.36);
        lot.put_ground(make_ground(kGarden, 1.80, 0.72, w, 0.0, false, true), 0.0, lot.depth() + 0.12);
        return;
    }
    default: {
        const int top = flat_roof(st, r, w);
        Part house = make_part(kLWing, top, 1.52, 1.05, 1.20, 1.20);
        lot.put(house, 0.0, 0.24);
        lot.put(make_part(kFlat, top, 0.72, 0.56, 2.00, 2.00), house.hl + 0.22 + 0.72, 0.28);
        lot.put_ground(make_ground(kGarden, 1.80, 0.76, w, 1.0, false, true), 0.0, lot.depth() + 0.12);
        return;
    }
    }
}

// Informal settlement: tight irregular cluster of low huts around trodden mud.
void build_shanty(const Settlement &st, Rng &r, Lot &lot) {
    const int huts = 3 + r.pick(3);
    const bool early = st.band <= kAgrarian;
    for (int k = 0; k < huts; ++k) {
        Part hut;
        if (early) {
            const double radius = r.range(0.36, 0.48);
            hut = make_part(kCone, kThatch, radius, radius, 0.22, 0.62);
        } else {
            const int roof = st.band <= kEarlyModern
                    ? (st.region_style == kRegArid ? kEarth : (r.chance(0.6) ? kThatch : kShingle))
                    : (r.chance(0.6) ? kMetal : kBitumen);
            hut = make_part(st.region_style == kRegArid ? kFlat : kGable,
                    roof, r.range(0.36, 0.48), r.range(0.28, 0.36), 0.26, 0.50);
        }
        lot.put(hut, double(k % 3) * 0.92 - 0.92 + r.range(-0.10, 0.10),
                0.10 + double(k / 3) * 0.84 + r.range(0.0, 0.14));
    }
    lot.put_ground(make_ground(kYard, 1.38, 0.38, 0.0, 1.0, false, true), 0.0, lot.depth() + 0.05);
}
