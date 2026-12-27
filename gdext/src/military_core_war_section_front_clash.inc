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

namespace {
inline int64_t front_share(int64_t value, int64_t first, int64_t count, int64_t total) {
    if (!value || !count || !total) return 0;
    if (count == total) return value;
    return mul_div(value, first + count, total) - mul_div(value, first, total);
}
inline CombatForce front_slice(const CombatForce &force, int first, int weight, int total) {
    if (weight == total) return force;
    const auto split = [&](const CombatForce::Arm &a) {
        const auto begin = mul_div(a.heads, first, total);
        const auto n = front_share(a.heads, first, weight, total);
        return CombatForce::Arm{n, front_share(a.attack,begin,n,a.heads),
            front_share(a.defence,begin,n,a.heads),front_share(a.siege,begin,n,a.heads)};
    };
    return {split(force.troops), split(force.guns)};
}
} // namespace

void MilitaryCore::measure_front(MilitaryFrontClash &plan, const MilitaryFront &front, const MilitaryWar &war,
                                 const MilitaryWorldDigest &digest, const uint8_t *orders,
                                 const std::vector<uint8_t> *sight, int observer_side) const {
    auto &clash = plan.sum;
    clash = {};
    const auto &top = front.topology;
    if (top.contacts.size() != front.edges.size()) {
        for (int s : {0,1}) { plan.sources[s].clear(); plan.banks[s].clear(); }
        plan.widths.clear();
        return;
    }
    const int32_t slots[2] = {war.attacker_slot, war.defender_slot};
    const auto hidden = [&](int side, int32_t c) {
        return sight && side != observer_side && (size_t(c) >= sight->size() || !(*sight)[c]);
    };
    for (int s : {0,1}) {
        auto &sources = plan.sources[s];
        sources.clear();
        plan.banks[s].resize(top.banks[s].size());
        int32_t local_rate = 0;
        const auto atk = stat_q16(digest, slots[s], MSTAT_ATTACK);
        const auto def = stat_q16(digest, slots[s], MSTAT_DEFENSE);
        for (size_t i = 0; i < top.banks[s].size(); ++i) {
            const auto &b = top.banks[s][i];
            const auto c = b.cell;
            auto &bank = plan.banks[s][i];
            bank = {};
            if (size_t(c) >= _cell_head.size() || hidden(s,c) || skirmish_cell_is_water(_terrain,c) ||
                !passable_for(c,-1,digest)) continue;
            const auto portion = [&](int64_t v) { return front_share(v,b.first,b.count,b.degree); };
            bank.capacity = portion(front_width(*this,digest,slots[s],c));
            if (!bank.capacity) continue;
            bank.first = sources.size();
            for (int a = _cell_head[c]; a >= 0; a = _armies.next_in_cell[a]) {
                if (!army_live(_armies,a) || _armies.owner_slot[a] != slots[s] || !_armies.cached_headcount[a]) continue;
                const auto body = front_slice(army_force(*this,a),b.first,b.count,b.degree);
                const auto n = body.heads();
                if (!n) continue;
                const int64_t cohesion = cohesion_q16(_armies,a);
                clash.weakest[s] = std::min(clash.weakest[s],cohesion);
                if (_armies.engagement[a] >= 0) clash.engaged[s] += n;
                add_force(bank.force,body,{cohesion,atk},{cohesion,def});
                bank.field += n;
                sources.push_back({a,c,n,0});
            }
            bank.end = sources.size();
            if (size_t(c) < digest.cell_population.size() && digest.cell_population[c] > 0 &&
                effective_controller(*this,digest,c) == slots[s]) {
                if (!local_rate) local_rate = local_defence_rate(*this,digest,slots[s]);
                bank.local = portion(local_defence(*this,digest,c,local_rate));
            }
            clash.field_heads[s] += bank.field;
            add_force(clash.total[s],bank.force,{},{});
            bank.advancing = bank.field && (orders[s] == 1 || orders[s] == 2);
        }
    }
    const auto cell = [&](size_t i, int s) { return top.banks[s][top.contacts[i].bank[s]].cell; };
    const auto bank = [&](size_t i, int s) -> MilitaryFrontClash::Bank & { return plan.banks[s][top.contacts[i].bank[s]]; };
    const auto weight = [&](size_t i, int s) {
        return front.objective[s] != cell(i,1-s) ? 2 : orders[s] == 2 ? 5 : orders[s] == 1 ? 3 : 2;
    };
    plan.widths.resize(top.contacts.size());
    for (size_t i = 0; i < top.contacts.size(); ++i) {
        int64_t w = INT64_MAX;
        for (int s : {0,1}) {
            auto &b = bank(i,s);
            const auto count = top.banks[s][top.contacts[i].bank[s]].count;
            w = std::min(w,front_share(b.capacity,b.directions++,1,count));
        }
        const auto &river = _terrain.has_river;
        if (w && size_t(cell(i,0)) < river.size() && size_t(cell(i,1)) < river.size() && river[cell(i,0)] != river[cell(i,1)])
            w = std::max<int64_t>(1,w * 4 / 5);
        plan.widths[i] = w;
        if (!w) continue;
        ++clash.contacts;
        clash.width += w;
        for (int s : {0,1}) bank(i,s).weights += weight(i,s);
    }
    for (size_t i = 0; i < top.contacts.size(); ++i) {
        const int64_t width = plan.widths[i];
        if (!width) continue;
        CombatForce::Arm deployed[2];
        int64_t local[2] = {}, power[2] = {};
        bool push[2] = {};
        for (int s : {0,1}) {
            auto &b = bank(i,s);
            const auto part = weight(i,s);
            const auto slice = front_slice(b.force,b.prefix,part,b.weights);
            deployed[s] = deploy_front(slice,width);
            const auto n = deployed[s].heads;
            clash.line[s].heads += n;
            push[s] = b.advancing && n && front_share(b.field,b.prefix,part,b.weights) > 0;
            clash.pushing[s] |= push[s];
            if (!push[s]) local[s] = std::min(front_share(b.local,b.prefix,part,b.weights),width * MILITARY_Q16);
            if (local[s] && digest.day - war.start_day < kDefenderBonusDays)
                local[s] = std::min(width * MILITARY_Q16,mul_q(local[s],MILITARY_Q16+kDefenderBonusQ16));
            b.prefix += part;
        }
        if (!deployed[0].heads && !deployed[1].heads) continue;
        const bool contested = deployed[0].heads && deployed[1].heads && (push[0] || push[1]);
        if (contested && clash.battle_cell < 0) clash.battle_cell = cell(i,push[0] ? 1 : 0);
        EdgeBattle fight[2];
        for (int s : {0,1}) {
            if (push[s]) power[s] = orders[s] == 2 ? mul_q(deployed[s].attack,81920) : deployed[s].attack;
            else {
                auto guard = deployed[s];
                guard.defence = mul_q(guard.defence,45875);
                fight[1-s] = measure_edge(*this,digest,cell(i,1-s),cell(i,s),war.start_day,deployed[1-s],guard,local[s],1);
                power[s] = fight[1-s].defence;
                clash.local_def[s] = add_strength(clash.local_def[s],local[s]);
            }
            if (contested) {
                bank(i,s).exposed += deployed[s].heads;
                clash.contested[s] += deployed[s].heads;
                clash.battle_power[s] = add_strength(clash.battle_power[s],power[s]);
            }
            clash.strength[s] = add_strength(clash.strength[s],power[s]);
        }
        for (int s : {0,1}) {
            if (!push[s]) continue;
            const auto target = cell(i,1-s);
            const bool goal = front.objective[s] == target;
            const auto margin = power[s] - power[1-s];
            if (clash.best_target[s] >= 0 && (goal != clash.preferred[s] ? !goal :
                (margin != clash.best_margin[s] ? margin < clash.best_margin[s] : target >= clash.best_target[s]))) continue;
            clash.best_margin[s] = margin;
            clash.preferred[s] = goal;
            clash.best_from[s] = cell(i,s);
            clash.best_target[s] = target;
            clash.terrain[s] = fight[s].terrain_q16;
            clash.fort[s] = fight[s].fort_q16;
            clash.early[s] = fight[s].first_month;
            clash.river[s] = fight[s].river;
        }
    }
    for (int s : {0,1}) for (const auto &b : plan.banks[s]) {
        int64_t first = 0;
        for (size_t i = b.first; i < b.end; ++i) {
            auto &src = plan.sources[s][i];
            src.exposed = front_share(b.exposed,first,src.heads,b.force.heads());
            first += src.heads;
        }
    }
    clash.width_cell = clash.best_target[clash.pushing[0] ? 0 : 1];
    // The clash can occur elsewhere while the chosen approach is empty.
    // A successful battle must never silently substitute a different objective.
    for (int s : {0,1}) if (front.objective[s] >= 0 && !clash.preferred[s]) {
        clash.best_from[s] = clash.best_target[s] = -1;
        clash.best_margin[s] = INT64_MIN;
        clash.terrain[s] = clash.fort[s] = MILITARY_Q16;
        clash.river[s] = clash.early[s] = false;
    }
}
