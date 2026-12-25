// The weight each side brings to a front today. The daily push settlement and
// the published forecast both read it here.
namespace {
constexpr int32_t kFrontBaseSkirmishDeltaQ16 = 3276;  // ~5%/day max steady push
constexpr int32_t kFrontMinUnopposedDeltaQ16 = 3932;  // ~6%/day against empty ground
constexpr int32_t kFrontHoldDriftQ16 = 655;           // ~1%/day return toward 50/50 when both hold
constexpr int32_t kFrontBattleBaseBuildQ16 = 4369;    // ~15 days base buildup
constexpr int32_t kFrontBattleIntensityQ16 = 4369;    // up to +15d speed when matched
constexpr int32_t kFrontBattleAssaultBonusQ16 = 3276; // faster pitched battle on assault
constexpr int32_t kFrontMomentumMaxQ16 = 9830;        // up to +15% (65/35) mobile momentum
constexpr int32_t kFrontCaptureScoreQ16 = 6 * MILITARY_Q16;
inline bool skirmish_cell_is_water(const MilitaryTerrainInput &t, int32_t c) {
    return c >= 0 && (size_t)c < t.is_water.size() && t.is_water[(size_t)c] != 0;
}
} // namespace

struct MilitaryFrontClash {
    std::vector<int32_t> armies[2];
    CombatForce total[2];          // field armies and the contested garrison
    CombatForce::Arm line[2];      // the part that fits on the width
    int64_t field_heads[2] = {0, 0};
    int64_t strength[2] = {0, 0};
    int64_t local_def[2] = {0, 0};
    int32_t best_from[2] = {-1, -1}, best_target[2] = {-1, -1};
    int32_t width_cell = -1;
    bool pushing[2] = {false, false};
};

// `sight` limits the other side to what `observer_side` can see; the
// settlement passes none.
MilitaryFrontClash MilitaryCore::measure_front(const MilitaryFront &front, const MilitaryWar &war,
                                               const MilitaryWorldDigest &digest, const uint8_t *orders,
                                               const std::vector<uint8_t> *sight, int observer_side) const {
    MilitaryFrontClash clash;
    const int32_t slots[2] = {war.attacker_slot, war.defender_slot};
    const auto hidden = [&](int side, int32_t cell) {
        return sight && side != observer_side && !(*sight)[(size_t)cell];
    };
    std::vector<int32_t> banks[2];
    for (uint32_t key : front.edges) {
        banks[0].push_back(int32_t(key / 6));
        banks[1].push_back(_terrain.neighbors[key]);
    }
    for (int s : {0, 1}) {
        std::sort(banks[s].begin(), banks[s].end());
        banks[s].erase(std::unique(banks[s].begin(), banks[s].end()), banks[s].end());
    }

    // Each side's armies actually present on the front's bank cells.
    CombatForce force[2];
    bool army_pushing[2] = {false, false};
    for (int s : {0, 1}) {
        auto &seen = clash.armies[s];
        for (int32_t c : banks[s]) {
            if ((size_t)c >= _cell_head.size() || hidden(s, c)) continue;
            for (int32_t army = _cell_head[(size_t)c]; army >= 0; army = _armies.next_in_cell[(size_t)army]) {
                if (!army_live(_armies, army) || _armies.owner_slot[(size_t)army] != slots[s] ||
                    _armies.cached_headcount[(size_t)army] <= 0) continue;
                if (std::find(seen.begin(), seen.end(), army) != seen.end()) continue;
                seen.push_back(army);
                const int64_t cohesion = cohesion_q16(_armies, (size_t)army);
                add_force(force[s], army_force(*this, (size_t)army),
                    {cohesion, stat_q16(digest, slots[s], MSTAT_ATTACK)},
                    {cohesion, stat_q16(digest, slots[s], MSTAT_DEFENSE)});
                clash.field_heads[s] += _armies.cached_headcount[(size_t)army];
                if (_armies.stance[(size_t)army] == MILITARY_STANCE_ADVANCE ||
                    _armies.stance[(size_t)army] == MILITARY_STANCE_ASSAULT) army_pushing[s] = true;
            }
        }
    }

    // Contested target cell and staging bank for each side.
    for (int s : {0, 1}) {
        const int32_t want = front.objective[s];
        int64_t best_def = INT64_MAX;
        for (uint32_t key : front.edges) {
            const int32_t ours = s == 0 ? int32_t(key / 6) : _terrain.neighbors[key];
            const int32_t theirs = s == 0 ? _terrain.neighbors[key] : int32_t(key / 6);
            if (skirmish_cell_is_water(_terrain, theirs) || !passable_for(theirs, -1, digest) ||
                hidden(1 - s, theirs)) continue;
            const bool is_goal = (want >= 0 && theirs == want);
            const int64_t def = is_goal ? -1 : local_defence(*this, digest, theirs) + garrison_force(theirs, slots[1 - s]).heads();
            if (clash.best_target[s] < 0 || def < best_def || (def == best_def && theirs < clash.best_target[s])) {
                best_def = def;
                clash.best_from[s] = ours;
                clash.best_target[s] = theirs;
            }
        }
    }

    // Add garrison force on the contested target cells.
    for (int s : {0, 1}) {
        clash.total[s] = force[s];
        const int32_t post = clash.best_target[1 - s];
        if (post >= 0 && !hidden(s, post))
            add_force(clash.total[s], garrison_force(post, slots[s]),
                {stat_q16(digest, slots[s], MSTAT_ATTACK)}, {stat_q16(digest, slots[s], MSTAT_DEFENSE)});
    }
    for (int s : {0, 1})
        clash.pushing[s] = clash.field_heads[s] > 0 && (orders[s] == 1 || orders[s] == 2 || army_pushing[s]);

    const int32_t clash_cell = clash.pushing[0] && clash.best_target[0] >= 0 ? clash.best_target[0] : clash.best_target[1];
    clash.width_cell = clash_cell >= 0 ? clash_cell : banks[1].front();
    const int64_t width = front_width(*this, digest, slots[0], clash.width_cell);
    const bool first_month = digest.day - war.start_day < kDefenderBonusDays;
    for (int s : {0, 1}) {
        clash.line[s] = deploy_force(clash.total[s], width);
        const bool pushing = clash.pushing[s];
        const int64_t stance = !pushing ? 45875 : orders[s] == 2 ? 81920 : MILITARY_Q16; // 0.70x hold, 1.25x assault
        const int32_t home = clash.best_target[1 - s] >= 0 ? clash.best_target[1 - s] : clash.width_cell;
        int64_t def_local = pushing ? 0 : local_defence(*this, digest, home);
        int64_t body = mul_q(pushing ? clash.line[s].attack : clash.line[s].defence, stance);
        if (!pushing && first_month) {
            const int64_t bonus = MILITARY_Q16 + kDefenderBonusQ16;
            def_local = mul_q(def_local, bonus);
            body = mul_q(body, bonus);
        }
        clash.local_def[s] = def_local;
        clash.strength[s] = add_strength(body, def_local);
    }
    return clash;
}
