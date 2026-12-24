// Plans every cell independently: blockers and the RNG are per cell, so a
// cell's output depends only on its own row, topology context, and static tables.
// Bodies of each cell leave sorted by importance with `rank` set; grounds by order.
void plan_cells(const PlanInputs &in, PlanOutputs &po) {
    const int K = in.K;
    const int32_t *CELL = in.cells;
    const float *POS_X = in.pos_x;
    const float *POS_Y = in.pos_y;
    const int32_t *OFFSETS = in.offsets;
    const int32_t *TYPES = in.types;
    const int64_t *COUNTS = in.counts;
    const int32_t *ERAS = in.eras;
    const uint8_t *WATER = in.water;
    const uint8_t *ARCH = in.arch;
    const int type_count = in.type_count;
    const int quality = in.quality;
    const int instance_cap = in.instance_cap;
    const double hex_size = in.hex_size;
    const int cell_count = in.cell_count;
    const int layout_seed = in.layout_seed;
    const double river_threshold = in.river_threshold;
    const TerrainSampler terrain = TerrainSampler::from_inputs(in);
    auto type_family = [&](int type) -> int {
        const int tabled = in.family == nullptr ? kFamilyCount : int(in.family[type]);
        if (tabled < kFamilyCount) return tabled;
        const int archetype = int(ARCH[type]);
        return archetype >= 0 && archetype < kArchetypeCount ? kFallbackFamily[archetype] : -1;
    };

    const double unit = hex_size / kReferenceHexSize;
    const double inradius = hex_size * 0.86602540378;
    const double hex_limit = inradius * 0.94;

    std::vector<BodyInstance> &bodies = po.bodies;
    std::vector<GroundInstance> &grounds = po.grounds;
    bodies.reserve(bodies.size() + static_cast<size_t>(K) * 48U);
    grounds.reserve(grounds.size() + static_cast<size_t>(K) * 24U);
    std::vector<Obb> &blockers = po.blockers;
    std::vector<SlotRequest> &slots = po.slots;
    std::vector<int> &cursor_order = po.cursor_order;
    std::vector<StreetArm> arms;
    const CellRoads no_roads;
    std::vector<BlockSubSlot> wedge_slots;
    int &candidate_count = po.candidate_count;
    int &river_rejected = po.river_rejected;
    int &water_rejected = po.water_rejected;
    int &slope_rejected = po.slope_rejected;

    int active_cells = 0;
    for (int i = 0; i < K; ++i) {
        if (CELL[i] < 0 || CELL[i] >= cell_count || WATER[i] != 0) continue;
        const bool has_types = OFFSETS[i + 1] > OFFSETS[i];
        if (has_types || cell_tier(in, i, 0) >= 1) ++active_cells;
    }
    const size_t cell_body_budget = active_cells > 0
            ? static_cast<size_t>(std::max(8, int((2 * int64_t(instance_cap) + active_cells - 1) /
                    active_cells)))
            : 0;

    for (int i = 0; i < K; ++i) {
        if (CELL[i] < 0 || CELL[i] >= cell_count || WATER[i] != 0) continue;
        const int begin = OFFSETS[i];
        const int end = OFFSETS[i + 1];
        std::array<double, kFamilyCount> weight{};
        std::array<int64_t, kFamilyCount> family_count{};
        std::array<int, kFamilyCount> family_grade;
        family_grade.fill(-1);
        int64_t total = 0;
        double grain_weight = 0.0;
        for (int edge = begin; edge < end; ++edge) {
            const int type = TYPES[edge];
            if (type < 0 || type >= type_count || COUNTS[edge] <= 0) continue;
            const int family = type_family(type);
            if (family < 0) continue;
            const double scale = in.scale == nullptr ? 8.0 : std::max(8.0, double(in.scale[type]));
            const double capacity = double(COUNTS[edge]) * scale / 8.0;
            weight[static_cast<size_t>(family)] += capacity;
            if (family == kFamField && in.produces_grain != nullptr && in.produces_grain[type] != 0)
                grain_weight += capacity;
            family_count[static_cast<size_t>(family)] = saturating_add_i64(
                    family_count[static_cast<size_t>(family)], COUNTS[edge]);
            const int grade = in.grade == nullptr ? 3 : std::min(3, int(in.grade[type]));
            family_grade[static_cast<size_t>(family)] = std::max(
                    family_grade[static_cast<size_t>(family)], grade);
            total = saturating_add_i64(total, COUNTS[edge]);
        }
        const int tier = cell_tier(in, i, total);
        if (total <= 0 && tier < 1) continue;
        const double grain_share = in.produces_grain != nullptr && weight[kFamField] > 0.0
                ? grain_weight / weight[kFamField] : -1.0;

        const int living_raw = in.living == nullptr ? kUnknownBand : int(in.living[i]);
        const int rich_raw = in.rich == nullptr ? kUnknownBand : int(in.rich[i]);
        const int poor_raw = in.poor == nullptr ? kUnknownBand : int(in.poor[i]);
        const double wealth = (living_raw <= 6 ? double(living_raw) : 3.0) / 6.0;
        const uint8_t coast_mask = in.coast_mask == nullptr ? 0 : (in.coast_mask[i] & 0x3FU);
        const uint8_t slope_u8 = in.terrain_slope == nullptr ? 0 : in.terrain_slope[i];
        const uint8_t slope_dir_u8 = in.slope_dir == nullptr ? 0 : in.slope_dir[i];
        const int region_style = in.region_style == nullptr
                ? kRegTemperate : std::min<int>(kRegNordic, int(in.region_style[i]));
        const uint8_t neighbor_mask = in.neighbor_settlement_mask == nullptr
                ? 0 : (in.neighbor_settlement_mask[i] & 0x3FU);

        const int era = std::max(0, std::min(10, ERAS[i]));
        Rng plan(stable_hash(CELL[i], 0, 0, 101, layout_seed));
        Settlement st;
        st.era = era;
        st.band = era_band(era);
        st.tier = tier;
        st.wealth = wealth;
        st.region_style = region_style;
        st.coast_mask = coast_mask;
        st.neighbor_mask = neighbor_mask;
        st.slope = double(slope_u8) / 255.0;
        st.slope_angle = double(slope_dir_u8) / 255.0 * kTau;
        st.tall = st.band >= kAtomic ? 1.0 + 0.35 * double(std::max(0, tier - 3)) : 1.0;

        const double inequality = st.band <= kAgrarian ? 0.35 : 1.0;
        const double rich_share = (rich_raw <= 3 ? double(rich_raw) : 1.0) / 3.0 * inequality;
        const double poor_share = (poor_raw <= 3 ? double(poor_raw) : 1.0) / 3.0 * inequality;
        // Living standards improve existing homes vertically without moving
        // their historic frontage or footprint. Neutral living data (3/6)
        // leaves the authored height unchanged.
        const double dwelling_lift = 0.85 + 0.30 * wealth;
        const float style = float(era * kArchetypeCount) / 65.0f;
        const double home_x = double(POS_X[i]);
        const double home_y = double(POS_Y[i]);

        // --- Core placement (Emilien 2012 -1 hard-veto water/river/cliff interest field) ---
        double cx = home_x;
        double cy = home_y;
        const CellRoads &approaches = in.roads != nullptr ? in.roads[i] : no_roads;
        const FrontagePoint *core = (!approaches.empty() && !approaches.front().points.empty())
                ? &approaches.front().points.front() : nullptr;
        const bool use_road_core = core != nullptr &&
                !terrain.is_water_or_river(core->x, core->y, river_threshold) &&
                !terrain.is_steep_cliff(core->x, core->y, 0.68);
        if (use_road_core) {
            cx = core->x;
            cy = core->y;
        } else {
            select_settlement_core(home_x, home_y, inradius, hex_limit, river_threshold,
                    coast_mask, neighbor_mask, slope_u8,
                    stable_hash(CELL[i], 0, 0, 103, layout_seed), terrain, cx, cy);
        }
        const double cliff_thresh = (terrain.has_height && terrain.sample_slope(cx, cy) >= 0.58)
                ? 0.85 : 0.65;

        // --- Slots with stateless Pseudo-4D historical stratification ---
        slots.clear();
        double weight_total = 0.0;
        for (double w : weight) weight_total += w;
        const int lot_count = weight_total > 0.0
                ? std::max(1, std::min(kIndustryLotCap[quality], int(std::lround(
                    double(kIndustryLotMax) * std::log2(1.0 + weight_total) /
                    std::log2(1.0 + kIndustryWeightTop)))))
                : 0;
        std::array<int, kFamilyCount> quota{};
        if (lot_count > 0) {
            double share_total = 0.0;
            std::array<double, kFamilyCount> shares{};
            for (int f = 0; f < kFamilyCount; ++f) {
                shares[static_cast<size_t>(f)] = weight[static_cast<size_t>(f)] > 0.0
                        ? std::pow(weight[static_cast<size_t>(f)], 0.75) : 0.0;
                share_total += shares[static_cast<size_t>(f)];
            }
            struct Remainder { int family; double value; };
            std::array<Remainder, kFamilyCount> remainders{};
            int assigned = 0;
            for (int f = 0; f < kFamilyCount; ++f) {
                const double exact = double(lot_count) * shares[static_cast<size_t>(f)] /
                        std::max(share_total, 1.0e-12);
                const int whole = int(std::floor(exact));
                quota[static_cast<size_t>(f)] = whole;
                assigned += whole;
                remainders[static_cast<size_t>(f)] = Remainder{f, exact - double(whole)};
            }
            std::sort(remainders.begin(), remainders.end(),
                    [](const Remainder &lhs, const Remainder &rhs) {
                        if (std::fabs(lhs.value - rhs.value) > 1.0e-12) return lhs.value > rhs.value;
                        return lhs.family < rhs.family;
                    });
            for (int j = 0; j < lot_count - assigned && j < kFamilyCount; ++j) {
                if (remainders[static_cast<size_t>(j)].value <= 0.0) break;
                ++quota[static_cast<size_t>(remainders[static_cast<size_t>(j)].family)];
            }
        }
        for (int f = 0; f < kFamilyCount; ++f) {
            const int q = quota[static_cast<size_t>(f)];
            if (q <= 0) continue;
            const double w = weight[static_cast<size_t>(f)];
            const int grade = family_grade[static_cast<size_t>(f)];
            const int ring = family_ring(f);
            for (int rank = 0; rank < q; ++rank) {
                const uint32_t sh = stable_hash(CELL[i], f, rank, 409, layout_seed);
                const int cohort_tier = f <= kFamForage ? 3
                        : (f <= kFamTextile ? 4 : (f <= kFamChemical ? 6 : 7));
                const int slot_era = historical_slot_era(era, cohort_tier, ring, false,
                        ring == 0 && rank == 0, sh);
                const double stable_u = double(sh & 0xffffU) / 65536.0;
                const double hscale = clampd(0.88 + 0.18 * stable_u +
                        0.035 * std::min(rank, 4), 0.84, 1.18);
                const int band = std::min(era_band(slot_era), grade_band_cap(grade < 0 ? 3 : grade));
                SlotRequest request;
                request.kind = kSlotLot;
                request.family = f;
                request.local_rank = rank;
                request.ring = ring;
                request.phase = std::min(7, 3 + rank / 2);
                request.importance = ring == 0
                        ? (int64_t(1) << 50) - rank
                        : int64_t(w / weight_total * 1.0e6 / double(1 + rank));
                request.wealth = 0.36 + 0.50 * stable_u;
                request.hscale = hscale;
                request.band = band;
                request.era = std::min(slot_era, kBandLastEra[band]);
                slots.push_back(request);
            }
        }
        const int house_count = std::min(kHouseCount[tier], kHouseCap[quality]);
        for (int k = 0; k < house_count; ++k) {
            const uint32_t sh = stable_hash(CELL[i], 40, k, 53, layout_seed);
            Rng house_rng(sh);
            const double hw = 0.30 + 0.58 * house_rng.next();
            int first_tier = 1;
            while (k >= kHouseCount[first_tier]) ++first_tier;
            const int ring = k < kFoundingHomes ? 1 : 2;
            int slot_era = historical_slot_era(era, first_tier, ring, hw < 0.24, false,
                    sh ^ 0x13579U);
            // Some houses facing the square retain their original roof line.
            if (k < kFoundingHomes && k % 2 == 0) slot_era = std::min(slot_era, 3 + k / 2);
            SlotRequest request;
            request.kind = kSlotHouse;
            request.local_rank = k;
            request.ring = ring;
            request.phase = first_tier;
            request.importance = int64_t(0.5e6 / double(1 + k));
            request.wealth = hw;
            request.band = era_band(slot_era);
            request.era = slot_era;
            slots.push_back(request);
        }
        const int villa_count = tier >= 1 ? std::min(kVillaCap,
                int(std::lround(rich_share * (1.0 + double(tier) / 3.0)))) : 0;
        for (int k = 0; k < villa_count; ++k) {
            const uint32_t sh = stable_hash(CELL[i], 41, k, 59, layout_seed);
            const int slot_era = historical_slot_era(era, std::min(7, 3 + k), 1, false,
                    k == 0, sh);
            SlotRequest request;
            request.kind = kSlotVilla;
            request.local_rank = k;
            request.ring = 1;
            request.phase = 3 + k;
            request.importance = int64_t(0.4e6 / double(1 + k));
            request.wealth = 1.0;
            request.band = era_band(slot_era);
            request.era = slot_era;
            slots.push_back(request);
        }
        const int shanty_count = tier >= 1 ? std::min(kShantyCap,
                int(std::lround(poor_share * (1.0 + double(tier) / 2.0)))) : 0;
        for (int k = 0; k < shanty_count; ++k) {
            const uint32_t sh = stable_hash(CELL[i], 42, k, 61, layout_seed);
            const int slot_era = historical_slot_era(era, std::min(7, 3 + k), 4, true,
                    false, sh);
            SlotRequest request;
            request.kind = kSlotShanty;
            request.local_rank = k;
            request.ring = 4;
            request.phase = 3 + k;
            request.importance = int64_t(0.2e6 / double(1 + k));
            request.wealth = 0.0;
            request.band = era_band(slot_era);
            request.era = slot_era;
            slots.push_back(request);
        }
        std::stable_sort(slots.begin(), slots.end(), [](const SlotRequest &a, const SlotRequest &b) {
            if (a.phase != b.phase) return a.phase < b.phase;
            if (a.ring != b.ring) return a.ring < b.ring;
            if (a.local_rank != b.local_rank) return a.local_rank < b.local_rank;
            if (a.kind != b.kind) return a.kind < b.kind;
            return a.family < b.family;
        });

        // --- Skeleton: underlay, cross-hex roads, quays, walls & wedge blocks ---
        blockers.clear();
        const size_t cell_body_start = bodies.size();
        const size_t cell_ground_start = grounds.size();
        // The historical lanes are reserved from the first occupied tier.
        // Switching a founding village from concentric rings to frontage lots
        // later would move every non-founding building.
        const bool ring_mode = false;
        const double plaza_r = plan.range(1.08, 1.34) * unit;
        const double theta0 = plan.range(0.0, kTau);

        if (quality > 0) {
            emit_urban_underlay(CELL[i], cx, cy, home_x, home_y, inradius, unit,
                    st, terrain, river_threshold, style, layout_seed, grounds);
        }

        build_street_skeleton(st, cx, cy, home_x, home_y, inradius, theta0, terrain, plan,
                use_road_core ? approaches : no_roads, arms);
        const double road_hw = 0.34 * unit;
        // Reserve the largest possible trunk width when laying out frontage.
        // Trade intensity may then widen an existing road without moving a house.
        const double trunk_hw = 0.052 * hex_size;
        const double setback = 0.26 * unit;
        const double pad = 0.11 * unit;

        Obb plaza_box{cx, cy, std::cos(theta0), std::sin(theta0), plaza_r * 0.85, plaza_r * 0.85};
        blockers.push_back(plaza_box);
        // Reserve the actual bends through town even when the very endpoint
        // isn't a buildable plaza. No house or field may occupy the roadbed.
        for (const FrontageRoad &road : approaches) {
            for (size_t p = 1; p < road.points.size(); ++p) {
                const auto &a = road.points[p - 1];
                const auto &b = road.points[p];
                const double length = b.distance - a.distance;
                blockers.push_back(Obb{(a.x + b.x) * 0.5, (a.y + b.y) * 0.5,
                        (b.x - a.x) / length, (b.y - a.y) / length, length * 0.5,
                        std::max(road.half_width, trunk_hw)});
            }
        }
        for (const StreetArm &arm : arms) {
            if (arm.frontage != nullptr) continue;
            const double len = std::max(plaza_r, arm.target_len);
            Obb road{cx + arm.ux * len * 0.5, cy + arm.uy * len * 0.5,
                    arm.ux, arm.uy, len * 0.5, road_hw};
            blockers.push_back(road);
        }
        // Fortifications and quays grow around the first occupied plots.
        const size_t first_plot = blockers.size();
        auto add_civic_boundary = [&]() {
            if (quality > 0) {
                emit_coastal_quays(CELL[i], cx, cy, home_x, home_y, inradius, hex_limit, unit,
                        st, terrain, style, layout_seed, first_plot, blockers, grounds);
            }
            emit_city_walls_and_gates(CELL[i], cx, cy, home_x, home_y, inradius, hex_size,
                    unit, st, arms, terrain, river_threshold, style, layout_seed, first_plot, blockers, bodies);
        };

        // Water preference direction for paddies/fisheries (coast or river).
        double water_ux = 0.0, water_uy = 0.0;
        bool has_water_dir = false;
        if (coast_mask != 0) {
            for (int d = 0; d < 6; ++d) {
                if (coast_mask & (1U << d)) {
                    water_ux += kHexDirX[d];
                    water_uy += kHexDirY[d];
                }
            }
            const double wlen = std::hypot(water_ux, water_uy);
            if (wlen > 1.0e-4) {
                water_ux /= wlen;
                water_uy /= wlen;
                has_water_dir = true;
            }
        }
        if (!has_water_dir) {
            double best = 0.15;
            for (int k = 0; k < 6; ++k) {
                const double angle = theta0 + double(k) * kTau / 6.0;
                const double px = cx + std::cos(angle) * 0.7 * inradius;
                const double py = cy + std::sin(angle) * 0.7 * inradius;
                const double f = std::max(terrain.sample_flow(px, py), terrain.sample_water(px, py));
                if (f > best) {
                    best = f;
                    water_ux = std::cos(angle);
                    water_uy = std::sin(angle);
                    has_water_dir = true;
                }
            }
        }

        std::vector<FrontageCursor> cursors;
        struct RingSite { double ox, oy, rx, ry; bool used; };
        std::vector<RingSite> ring_sites;
        wedge_slots.clear();
        if (ring_mode) {
            const double phase = plan.range(0.0, kTau);
            for (int ring = 0; ring < 4; ++ring) {
                const double radius = plaza_r + (0.55 + 2.4 * double(ring)) * unit;
                const int count = std::max(5, int(std::floor(kTau * radius / (2.5 * unit))));
                for (int j = 0; j < count; ++j) {
                    const double angle = phase + double(ring) * 0.37 +
                            kTau * double(j) / double(count) + plan.range(-0.12, 0.12);
                    const double rx = std::cos(angle);
                    const double ry = std::sin(angle);
                    ring_sites.push_back(RingSite{cx + rx * radius, cy + ry * radius, rx, ry, false});
                }
            }
        }
        build_frontage_cursors(arms, plaza_r, unit, cursors);
        if (!ring_mode) {
            std::vector<GroundInstance> alley_decals;
            build_wedge_block_slots(CELL[i], cx, cy, home_x, home_y, inradius, hex_limit,
                    plaza_r, road_hw, unit, st, arms, terrain, river_threshold, layout_seed,
                    wedge_slots, alley_decals, style);
            if (quality > 0) {
                for (const GroundInstance &al : alley_decals) grounds.push_back(al);
            }
        }

        int prev_ring = -1;
        int prev_kind = -1;
        const size_t founders = static_cast<size_t>(std::min(kFoundingHomes, house_count));
        for (size_t slot_index = 0; slot_index < slots.size(); ++slot_index) {
            if (slot_index == founders) add_civic_boundary();
            if (bodies.size() - cell_body_start >= cell_body_budget) break;
            const SlotRequest &slot = slots[slot_index];
            if (slot.ring != prev_ring || slot.kind != prev_kind) {
                prev_ring = slot.ring;
                prev_kind = slot.kind;
            }
            const int salt_family = slot.kind == kSlotLot ? slot.family : 32 + slot.kind;
            Rng lot_rng(stable_hash(CELL[i], salt_family, slot.local_rank, 31, layout_seed));
            Settlement ls = st;
            ls.band = slot.band;
            ls.era = slot.era;
            ls.tier = slot.phase;
            ls.wealth = slot.wealth;
            ls.village_roof = regional_village_roof(ls.band, ls.region_style, lot_rng);
            Lot lot;
            int archetype = kService;
            switch (slot.kind) {
            case kSlotHouse:
                if (slot.founding_home()) {
                    build_founding_home(ls, lot_rng,
                            stable_hash(CELL[i], salt_family, slot.local_rank, 54, layout_seed), lot);
                } else {
                    build_house(ls, lot_rng, slot.wealth, lot);
                }
                break;
            case kSlotVilla: build_villa(ls, lot_rng, lot); break;
            case kSlotShanty: build_shanty(ls, lot_rng, lot); break;
            default:
                build_family(ls, slot.family, lot_rng, lot);
                archetype = family_archetype(slot.family);
                break;
            }
            lot.finalize(unit, slot.hscale);
            if (lot.part_count == 0 && lot.ground_count == 0) continue;

            const float seed = float(stable_hash(CELL[i], salt_family, slot.local_rank, 7,
                    layout_seed) & 0xffffU) / 65535.0f;
            const float slot_style = float(slot.era * kArchetypeCount + archetype) / 65.0f;

            auto try_frame = [&](double ox, double oy, double ux, double uy, double vx, double vy) -> bool {
                ++candidate_count;
                Lot work = lot;
                std::array<Obb, 8> part_boxes{};
                double umin = 1e9, umax = -1e9, vmin = 1e9, vmax = -1e9;
                const double living_gain = slot.kind == kSlotHouse ? dwelling_lift : 1.0;
                for (int p = 0; p < work.part_count; ++p) {
                    const Part &part = work.parts[static_cast<size_t>(p)];
                    Obb box;
                    box.cx = ox + ux * part.u + vx * part.v;
                    box.cy = oy + uy * part.u + vy * part.v;
                    box.ax = part.across ? vx : ux;
                    box.ay = part.across ? vy : uy;
                    const double reach = part.form == kWindmill ? 2.2 : 1.0;
                    box.hx = part.hl * reach;
                    box.hy = part.hw * reach;
                    if (!body_fits_in_hex(box.cx, box.cy, part.hl, part.hw, home_x, home_y, hex_size)) {
                        return false;
                    }
                    for (int corner = 0; corner < 5; ++corner) {
                        const double sx = corner == 4 ? 0.0 : (corner & 1 ? 1.0 : -1.0);
                        const double sy = corner == 4 ? 0.0 : (corner & 2 ? 1.0 : -1.0);
                        const double wx = box.cx + box.ax * box.hx * sx - box.ay * box.hy * sy;
                        const double wy = box.cy + box.ay * box.hx * sx + box.ax * box.hy * sy;
                        if (corner < 4 && !inside_hex(wx - home_x, wy - home_y, hex_limit)) return false;
                        if (terrain.is_wet_coast(wx, wy)) {
                            ++water_rejected;
                            return false;
                        }
                        if (terrain.sample_flow(wx, wy) >= river_threshold) {
                            ++river_rejected;
                            return false;
                        }
                        if (terrain.is_steep_cliff(wx, wy, cliff_thresh)) {
                            ++slope_rejected;
                            return false;
                        }
                    }
                    for (const Obb &other : blockers) {
                        if (obb_overlap(box, other, pad)) return false;
                    }
                    part_boxes[static_cast<size_t>(p)] = box;
                    const double eu = part.across ? part.hw : part.hl;
                    const double ev = part.across ? part.hl : part.hw;
                    umin = std::min(umin, part.u - eu);
                    umax = std::max(umax, part.u + eu);
                    vmin = std::min(vmin, part.v - ev);
                    vmax = std::max(vmax, part.v + ev);
                }
                std::array<Obb, 4> ground_boxes{};
                std::array<bool, 4> ground_ok{};
                for (int g = 0; g < work.ground_count; ++g) {
                    GroundPart &ground = work.grounds[static_cast<size_t>(g)];
                    ground_ok[static_cast<size_t>(g)] = false;
                    for (int shrink = 0; shrink < 2; ++shrink) {
                        const double v_front = ground.v - (ground.across ? ground.hl : ground.hw);
                        Obb box;
                        box.ax = ground.across ? vx : ux;
                        box.ay = ground.across ? vy : uy;
                        box.hx = ground.hl;
                        box.hy = ground.hw;
                        const double v_center = v_front + (ground.across ? box.hx : box.hy);
                        box.cx = ox + ux * ground.u + vx * v_center;
                        box.cy = oy + uy * ground.u + vy * v_center;
                        bool fits = true;
                        for (int corner = 0; corner < 4 && fits; ++corner) {
                            const double sx = corner & 1 ? 1.0 : -1.0;
                            const double sy = corner & 2 ? 1.0 : -1.0;
                            const double wx = box.cx + box.ax * box.hx * sx - box.ay * box.hy * sy;
                            const double wy = box.cy + box.ay * box.hx * sx + box.ax * box.hy * sy;
                            fits = inside_hex(wx - home_x, wy - home_y, hex_limit) &&
                                    (ground.kind == kQuay || !terrain.is_wet_coast(wx, wy));
                        }
                        if (fits && ground.kind != kQuay && terrain.is_wet_coast(box.cx, box.cy)) fits = false;
                        if (fits && ground.kind != kQuay && terrain.sample_flow(box.cx, box.cy) >= river_threshold) fits = false;
                        if (fits && cultivated_ground(ground.kind))
                            fits = dry_parcel(box, terrain, river_threshold);
                        for (size_t b = 0; fits && b < blockers.size(); ++b) {
                            if (obb_overlap(box, blockers[b], pad * 0.5)) fits = false;
                        }
                        for (int p = 0; fits && p < work.part_count; ++p) {
                            if (obb_overlap(box, part_boxes[static_cast<size_t>(p)], 0.0)) fits = false;
                        }
                        if (fits) {
                            ground_boxes[static_cast<size_t>(g)] = box;
                            ground_ok[static_cast<size_t>(g)] = true;
                            break;
                        }
                        if (!ground.soft) return false;
                        if (ground.across) ground.hl *= 0.6; else ground.hw *= 0.6;
                        ground.v = v_front + (ground.across ? ground.hl : ground.hw);
                    }
                    if (!ground_ok[static_cast<size_t>(g)] && !ground.soft) return false;
                }

                // Accessibility height gradient (Vanegas): buildings nearer the core
                // rise subtly taller in dense urban tiers.
                const double dist_norm = clampd(std::hypot(ox - cx, oy - cy) / std::max(inradius, 1.0), 0.0, 1.0);
                const double h_grad = (tier >= 4 && ls.band >= kClassical)
                        ? (1.14 - 0.24 * dist_norm) : 1.0;

                if (quality > 0 && work.part_count > 0 && slot.ring <= 3 && umax > umin && vmax > vmin) {
                    Obb parcel_box;
                    const double uc = 0.5 * (umin + umax);
                    const double vc = 0.5 * (vmin + vmax);
                    parcel_box.cx = ox + ux * uc + vx * vc;
                    parcel_box.cy = oy + uy * uc + vy * vc;
                    parcel_box.ax = ux;
                    parcel_box.ay = uy;
                    parcel_box.hx = 0.5 * (umax - umin);
                    parcel_box.hy = 0.5 * (vmax - vmin);
                    emit_lot_parcel(CELL[i], int(slot_index), slot.importance, parcel_box,
                            ls, slot_style, seed, grounds);
                }

                for (int p = 0; p < work.part_count; ++p) {
                    const Part &part = work.parts[static_cast<size_t>(p)];
                    const Obb &box = part_boxes[static_cast<size_t>(p)];
                    blockers.push_back(box);
                    BodyInstance body;
                    body.importance = slot.importance * 8 + (7 - p);
                    body.cell = CELL[i];
                    body.order = int(slot_index) * 8 + p;
                    body.px = float(box.cx);
                    body.py = float(box.cy);
                    body.ax = float(box.ax);
                    body.ay = float(box.ay);
                    body.hl = float(part.hl);
                    body.hw = float(part.hw);
                    body.he = float(part.he * h_grad * living_gain);
                    body.hr = float(part.hr * h_grad * living_gain);
                    body.form = part.form;
                    body.material = part.material;
                    body.style = slot_style;
                    body.seed = std::fmod(seed + 0.618034f * float(p), 1.0f);
                    bodies.push_back(body);
                }
                for (int g = 0; g < work.ground_count; ++g) {
                    if (!ground_ok[static_cast<size_t>(g)]) continue;
                    const GroundPart &ground = work.grounds[static_cast<size_t>(g)];
                    const Obb &box = ground_boxes[static_cast<size_t>(g)];
                    blockers.push_back(box);
                    GroundInstance gi;
                    gi.importance = slot.importance * 8 + (3 - g);
                    gi.cell = CELL[i];
                    gi.order = int(slot_index) * 8 + 4 + g;
                    gi.px = float(box.cx);
                    gi.py = float(box.cy);
                    gi.ax = float(box.ax);
                    gi.ay = float(box.ay);
                    gi.hl = float(box.hx);
                    gi.hw = float(box.hy);
                    gi.kind = ground.kind;
                    gi.param = ground.kind == kField ? field_variant(ground.param, grain_share) : float(ground.param);
                    gi.flag = float(ground.flag);
                    gi.aux_b = (float(st.region_style) + 0.5f) / 16.0f;
                    gi.style = slot_style;
                    gi.seed = std::fmod(seed + 0.381966f * float(g + 1), 1.0f);
                    grounds.push_back(gi);
                }
                return true;
            };

            bool placed = false;
            if (ring_mode && !slot.founding_home()) {
                for (RingSite &site : ring_sites) {
                    if (site.used) continue;
                    if (try_frame(site.ox, site.oy, -site.ry, site.rx, site.rx, site.ry)) {
                        site.used = true;
                        placed = true;
                        break;
                    }
                }
            } else {
                // In urban tiers, route roughly half of residential/infill lots into
                // depth-2 OBB wedge interior blocks FIRST so cities form rich multi-angle
                // blocks and cross-alley fabric instead of pure radial spoke stripes.
                const bool prefer_wedge = !wedge_slots.empty() &&
                        slot.kind == kSlotHouse && slot.phase >= 4 &&
                        ((size_t(slot.local_rank) + size_t(CELL[i])) % 2U == 1U);
                if (prefer_wedge) {
                    for (BlockSubSlot &ws : wedge_slots) {
                        if (ws.used) continue;
                        if (try_frame(ws.ox, ws.oy, ws.ux, ws.uy, ws.vx, ws.vy)) {
                            ws.used = true;
                            placed = true;
                            break;
                        }
                    }
                }
                const bool wet = has_water_dir && slot.kind == kSlotLot &&
                        (slot.family == kFamPaddy || slot.family == kFamFishery);
                if (!placed) {
                    order_frontage_cursors(cursors, arms, slot, wet, water_ux, water_uy,
                            inradius, unit, cursor_order);
                    int attempts = 0;
                    for (int c : cursor_order) {
                        if (placed || attempts >= 40) break;
                        if (c < 0 || static_cast<size_t>(c) >= cursors.size()) continue;
                        FrontageCursor &cursor = cursors[static_cast<size_t>(c)];
                        if (cursor.arm < 0 || static_cast<size_t>(cursor.arm) >= arms.size()) continue;
                        StreetArm &arm = arms[static_cast<size_t>(cursor.arm)];
                        const double hw = arm.frontage != nullptr
                                ? std::max(trunk_hw, arm.frontage->half_width) : road_hw;
                        const double v0 = hw + setback + double(cursor.row) * 3.1 * unit +
                                cursor.lateral * unit;
                        const double max_center_t = slot.kind == kSlotHouse
                                ? 6.2 * unit : inradius;
                        for (int probe = 0; probe < 3 && attempts < 40; ++probe, ++attempts) {
                            const double start = cursor.t + double(probe) * 0.85 * unit;
                            const double center_t = start + lot.half_width;
                            if (center_t > max_center_t) {
                                cursor.closed = true;
                                break;
                            }
                            double ux = arm.ux, uy = arm.uy;
                            double street_x = cx + ux * center_t;
                            double street_y = cy + uy * center_t;
                            if (arm.frontage != nullptr && !frontage_frame(*arm.frontage,
                                    center_t, street_x, street_y, ux, uy)) {
                                cursor.closed = true;
                                break;
                            }
                            const double vx = -uy * cursor.side;
                            const double vy = ux * cursor.side;
                            const double along_u = clampd(center_t / std::max(arm.target_len, 1.0), 0.0, 1.0);
                            const double curve_shift = arm.bend * road_hw * 1.4 * 4.0 * along_u * (1.0 - along_u);
                            const double ox = street_x + vx * (v0 + curve_shift * cursor.side);
                            const double oy = street_y + vy * (v0 + curve_shift * cursor.side);
                            if (try_frame(ox, oy, ux, uy, vx, vy)) {
                                placed = true;
                                cursor.t = center_t + lot.half_width + 0.24 * unit;
                                arm.reach = std::max(arm.reach, center_t + lot.half_width);
                                break;
                            }
                        }
                        if (!placed) cursor.t += 0.85 * unit;
                        if (cursor.t > inradius) cursor.closed = true;
                    }
                }
                // Fall back to remaining depth-2 OBB wedge interior slots.
                if (!placed && slot.kind == kSlotHouse && !slot.founding_home() &&
                        !wedge_slots.empty()) {
                    for (BlockSubSlot &ws : wedge_slots) {
                        if (ws.used) continue;
                        if (try_frame(ws.ox, ws.oy, ws.ux, ws.uy, ws.vx, ws.vy)) {
                            ws.used = true;
                            placed = true;
                            break;
                        }
                    }
                }
            }
            if (!placed) {
                continue;
            } else {
                switch (slot.kind) {
                case kSlotHouse: ++po.house_total; break;
                case kSlotVilla: ++po.villa_total; break;
                case kSlotShanty: ++po.shanty_total; break;
                default:
                    ++po.lot_total;
                    ++po.family_lots[static_cast<size_t>(slot.family)];
                    break;
                }
            }
        }

        if (founders == slots.size()) add_civic_boundary();

        // --- Plaza, terrain-adapted roads, waterfront promenade & cross-river bridges ---
        const int64_t civic_importance = std::numeric_limits<int64_t>::max() / 2;
        if (!terrain.is_water_or_river(cx, cy, river_threshold)) {
            GroundInstance plaza;
            plaza.importance = civic_importance;
            plaza.cell = CELL[i];
            plaza.order = -8;
            plaza.px = float(cx);
            plaza.py = float(cy);
            plaza.ax = float(std::cos(theta0));
            plaza.ay = float(std::sin(theta0));
            plaza.hl = plaza.hw = float(plaza_r * 1.25);
            plaza.kind = kPlaza;
            plaza.param = float(wealth);
            plaza.flag = st.band <= kAgrarian ? 1.0f : 0.0f;
            plaza.aux_b = (float(st.region_style) + 0.5f) / 16.0f;
            plaza.style = style;
            plaza.seed = float(stable_hash(CELL[i], 0, 0, 77, layout_seed) & 0xffffU) / 65535.0f;
            grounds.push_back(plaza);
        }

        emit_roads_and_bridges(CELL[i], cx, cy, home_x, home_y, inradius, hex_size, plaza_r,
                road_hw, unit, st, arms, terrain, river_threshold, style, layout_seed,
                grounds, bodies, po.bridge_total);

        // The waterfront promenade and bent side streets can leave the straight
        // alignment reserved above. Keep the final road surface free of crops.
        if (quality > 0) {
            for (size_t g = cell_ground_start; g < grounds.size(); ++g) {
                const auto &road = grounds[g];
                if (road.kind == kRoad)
                    blockers.push_back({road.px, road.py, road.ax, road.ay, road.hl, road.hw});
            }
            emit_outer_farmland(CELL[i], home_x, home_y, inradius, hex_limit, unit, pad,
                    terrain, river_threshold, era, quality, layout_seed, st, weight, weight_total,
                    family_grade, grain_share, arms, blockers, grounds, po.field_total);
        }

        std::sort(bodies.begin() + static_cast<std::ptrdiff_t>(cell_body_start), bodies.end(),
                [](const BodyInstance &lhs, const BodyInstance &rhs) {
                    if (lhs.importance != rhs.importance) return lhs.importance > rhs.importance;
                    return lhs.order < rhs.order;
                });
        const size_t cell_bodies = bodies.size() - cell_body_start;
        for (size_t n = 0; n < cell_bodies; ++n) {
            bodies[cell_body_start + n].rank = float((double(n) + 0.5) / double(cell_bodies));
        }
        std::sort(grounds.begin() + static_cast<std::ptrdiff_t>(cell_ground_start), grounds.end(),
                [](const GroundInstance &lhs, const GroundInstance &rhs) {
                    return lhs.order < rhs.order;
                });
    }
}
