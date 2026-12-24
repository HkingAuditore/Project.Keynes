// How a front stands, computed with the very functions that settle a day of
// battle. Pure: no random draw, no state change, nothing saved. Enemy strength
// comes only from cells the observer can see.
namespace {
constexpr int32_t kForecastDays = 365;
constexpr int32_t kForecastSteps = 128;            // positions across a cell
constexpr int64_t kForecastMass = int64_t(1) << 40;
// 10/30/50/70/90 percent points of the normal draw in a pitched battle.
constexpr int32_t kBattleQuantileQ16[5] = {-83991, -34367, 0, 34367, 83991};
constexpr int32_t kDailyNoiseQ16[3] = {68813, 75366, 81920}; // thirds of the daily 1.0-1.3 draw

// When will the ground fall? Follow the likelihood of every position from day
// to day with the rules of the settlement: the quiet daily push, the chance of
// a battle and its swing. An attack thrown back starts again from the middle.
// The range leaves out one early and one late outcome in twenty: a lost battle
// also weakens the next attack, which this average does not follow.
struct Stamina { int64_t org_q16 = MILITARY_Q16; int64_t drain_q16 = MILITARY_Q16; }; // drain: share in the line
void expected_days(EdgeBattle edge, int64_t local, Stamina ours, Stamina theirs, int32_t progress, bool assault,
                   int32_t &fastest, int32_t &slowest) {
    fastest = slowest = -1;
    if (edge.attack <= 0) return;
    // Strength as it would be with full cohesion; both sides tire as they fight.
    const auto vigour = [](int64_t org) { return 32768 + org / 2; };
    const int64_t attack = mul_div(edge.attack, MILITARY_Q16, vigour(ours.org_q16));
    const int64_t defence = mul_div(std::max<int64_t>(0, edge.defence - local), MILITARY_Q16, vigour(theirs.org_q16));
    int64_t steady = 0, share = 0, chance = 0, swings[5];
    const auto weigh = [&] {
        edge.attack = mul_q(attack, vigour(ours.org_q16));
        edge.defence = add_strength(mul_q(defence, vigour(theirs.org_q16)), local);
        steady = mul_div(kBaseDailyDeltaQ16, edge.attack - edge.defence, edge.total());
        share = mul_div(edge.attack, MILITARY_Q16, edge.total());
        const int64_t intensity = std::min(share, MILITARY_Q16 - share);
        chance = edge.defence > 0 ? kBattleChanceBaseQ16 + mul_div(kBattleChanceIntensityQ16, intensity, MILITARY_Q16) : 0;
        for (int i = 0; i < 5; ++i) {
            const int64_t r = clamp64(share + mul_div(kBattleQuantileQ16[i], kBattleSigmaQ16, MILITARY_Q16), 0, MILITARY_Q16);
            const int64_t swing = kBattleMinDeltaQ16 + mul_div(kBattleSpanDeltaQ16, std::llabs(r - 32768), 32768);
            swings[i] = r >= 32768 ? swing : -swing;
        }
    };
    weigh();
    // Assaults force a battle every few days, so the wait is part of the state.
    const int waits = assault && chance ? int(kAssaultBattleIntervalDays) + 1 : 1;
    std::vector<int64_t> now(size_t(kForecastSteps + 1) * size_t(waits), 0), next;
    // Between two steps the likelihood is divided, so slow fronts still creep.
    const auto put = [](std::vector<int64_t> &row, int64_t q16, int64_t mass, int wait) {
        const int64_t at = clamp64(q16, 0, MILITARY_Q16 - 1) * kForecastSteps;
        const size_t step = size_t(at / MILITARY_Q16) + size_t(kForecastSteps + 1) * size_t(wait);
        const int64_t upper = mul_div(mass, at % MILITARY_Q16, MILITARY_Q16);
        row[step] += mass - upper;
        row[step + 1] += upper;
    };
    put(now, progress, kForecastMass, 0);
    int64_t taken = 0;
    for (int32_t day = 1; day <= kForecastDays; ++day) {
        next.assign(now.size(), 0);
        const auto arrive = [&](int64_t position, int64_t mass, int wait) {
            if (position >= MILITARY_Q16) taken += mass;
            else if (position <= 0 && !assault) put(next, 32768, mass, 0); // regrouped
            else put(next, position, mass, wait);
        };
        for (int wait = 0; wait < waits; ++wait) for (int step = 0; step <= kForecastSteps; ++step) {
            const int64_t mass = now[size_t(step) + size_t(kForecastSteps + 1) * size_t(wait)];
            if (mass <= 0) continue;
            const int64_t here = int64_t(step) * MILITARY_Q16 / kForecastSteps;
            const int64_t battle = waits > 1 && wait == waits - 1 ? mass : mul_div(mass, chance, MILITARY_Q16);
            for (const int32_t noise : kDailyNoiseQ16) {
                const int64_t there = here + mul_div(steady, noise, MILITARY_Q16);
                arrive(there, (mass - battle) / 3, std::min(wait + 1, waits - 1));
                for (const int64_t swing : swings) arrive(there + swing, battle / 15, 0);
            }
        }
        now.swap(next);
        if (fastest < 0 && taken * 20 >= kForecastMass) fastest = day;
        if (taken * 20 >= kForecastMass * 19) { slowest = day; return; }
        // Expected wear of the day: the quiet strain plus battles won and lost.
        const int64_t often = waits > 1 ? chance + (MILITARY_Q16 - chance) / waits : chance;
        const auto tire = [&](Stamina &side, int64_t pressure) {
            const int64_t battle = mul_div(kOrgLossBattleWinnerQ16, MILITARY_Q16 - pressure, MILITARY_Q16) +
                mul_div(kOrgLossBattleLoserQ16, pressure, MILITARY_Q16);
            const int64_t loss = mul_div(kOrgLossBaseQ16, pressure, MILITARY_Q16) + mul_div(battle, often, MILITARY_Q16);
            side.org_q16 = std::max<int64_t>(0, side.org_q16 - mul_div(loss, side.drain_q16, MILITARY_Q16));
        };
        tire(ours, MILITARY_Q16 - share);
        tire(theirs, share);
        weigh();
    }
}

uint8_t verdict_of(int64_t ours, int64_t theirs) {
    const int64_t share = mul_div(ours, 10000, std::max<int64_t>(1, add_strength(ours, theirs)));
    return share >= 6700 ? FRONT_STRONG : share >= 5500 ? FRONT_AHEAD : share > 4500 ? FRONT_EVEN
        : share > 3300 ? FRONT_BEHIND : FRONT_WEAK;
}
} // namespace

// What `observer` can see today. The player's view comes from the committed
// vision frame; everyone else sees what borders their land and their columns.
std::vector<uint8_t> MilitaryCore::military_sight(int32_t observer) const {
    const size_t cells = size_t(std::max(0, _terrain.cell_count));
    if (observer >= 0 && observer == _exploration_observer_slot && _visible_view.size() == cells) return _visible_view;
    std::vector<uint8_t> sight(cells, 0);
    const auto look = [&](int32_t cell) {
        sight[size_t(cell)] = 1;
        for (int dir = 0; dir < 6; ++dir) {
            const int32_t next = _terrain.neighbors[size_t(cell) * 6 + size_t(dir)];
            if (next >= 0) sight[size_t(next)] = 1;
        }
    };
    for (int32_t cell = 0; cell < _terrain.cell_count; ++cell)
        if (effective_controller(*this, _last_digest, cell) == observer) look(cell);
    for (size_t army = 0; army < _armies.active.size(); ++army)
        if (_armies.active[army] && _armies.owner_slot[army] == observer) look(_armies.cell[army]);
    return sight;
}

CombatForce MilitaryCore::position_force(int32_t cell, int32_t country, const MilitaryWorldDigest &digest) const {
    CombatForce force;
    for (int32_t army = _cell_head[size_t(cell)]; army >= 0; army = _armies.next_in_cell[size_t(army)]) {
        if (!_armies.active[size_t(army)] || _armies.owner_slot[size_t(army)] != country ||
            _armies.cached_headcount[size_t(army)] <= 0) continue;
        const int64_t cohesion = cohesion_q16(_armies, size_t(army));
        add_force(force, split_force(army_force(*this, size_t(army)), defending_heads(army, cell), _armies.cached_headcount[size_t(army)]),
            {cohesion, stat_q16(digest, country, MSTAT_ATTACK)}, {cohesion, stat_q16(digest, country, MSTAT_DEFENSE)});
    }
    add_force(force, garrison_force(cell, country), {stat_q16(digest, country, MSTAT_ATTACK)}, {stat_q16(digest, country, MSTAT_DEFENSE)});
    return force;
}

MilitaryFrontAssessment MilitaryCore::assess_front(const MilitaryFront &line, int side,
                                                   const std::vector<uint8_t> &sight, int order) const {
    MilitaryFrontAssessment out;
    if (order < 0) order = line.orders[side];
    const auto *war = find_war_const(line.war);
    if (!war || !war->active || line.edges.empty() || _cell_head.empty()) return out;
    const auto &d = _last_digest;
    const int32_t us = side ? war->defender_slot : war->attacker_slot, enemy = side ? war->attacker_slot : war->defender_slot;
    const uint64_t country = side ? war->defender_handle : war->attacker_handle;
    out.attacking = order == 1 || order == 2;
    // One entry per enemy cell, with every bank of ours it can be struck from.
    std::map<int32_t, std::vector<int32_t>> targets;
    std::vector<int32_t> own_banks;
    own_banks.reserve(line.edges.size());
    for (auto key : line.edges) {
        const int32_t x = int32_t(key / 6), y = _terrain.neighbors[key];
        const int32_t bank = side ? y : x;
        targets[side ? x : y].push_back(bank);
        own_banks.push_back(bank);
    }
    std::sort(own_banks.begin(), own_banks.end());
    own_banks.erase(std::unique(own_banks.begin(), own_banks.end()), own_banks.end());
    // Only formations that have actually reached our bank of this front count
    // toward its active combat strength and assessment; armies still in transit
    // do not fight or project power on the line until arrival.
    CombatForce column;
    int64_t weakest = MILITARY_Q16, organization = 0;
    for (const auto &group : _corps) {
        if (group.country != country || group.front != line.id || group.closing || group.is_template) continue;
        for (auto handle : group.armies) {
            int32_t army = -1;
            if (!resolve_army(handle, army) || _armies.cached_headcount[army] <= 0) continue;
            if (!std::binary_search(own_banks.begin(), own_banks.end(), _armies.cell[army])) continue;
            const int64_t cohesion = cohesion_q16(_armies, size_t(army));
            weakest = std::min(weakest, cohesion);
            add_force(column, army_force(*this, size_t(army)), {cohesion, stat_q16(d, us, MSTAT_ATTACK)},
                {cohesion, stat_q16(d, us, MSTAT_DEFENSE)});
            out.own_heads += _armies.cached_headcount[army];
            organization += _armies.cached_headcount[army] * _armies.organization_q16[army];
            if (_armies.engagement[army] >= 0) out.own_engaged += _armies.cached_headcount[army];
        }
    }
    size_t seen = 0;
    int64_t threat = 0;
    for (const auto &[cell, banks] : targets) {
        if (!sight[size_t(cell)]) continue;
        ++seen;
        const CombatForce force = position_force(cell, enemy, d);
        out.enemy_heads_min += force.heads();
        threat = add_strength(threat, deploy_force(force, front_width(*this, d, enemy, banks.front())).attack);
        // The best place to strike, or the ordered landmark, or the fight in progress.
        int32_t progress = 32768;
        bool engaged = false, preferred = line.objective[side] == cell;
        int32_t from = banks.front();
        for (const auto &e : _engagements) {
            if (!e.active || e.attacker_side_cell == cell || (e.cell_a != cell && e.cell_b != cell)) continue;
            const int32_t origin = e.attacker_side_cell;
            if (std::find(banks.begin(), banks.end(), origin) == banks.end() || !army_live(_armies, e.attacker_slot) ||
                _armies.owner_slot[size_t(e.attacker_slot)] != us) continue;
            engaged = true;
            if (e.progress_q16 >= progress) { progress = e.progress_q16; from = origin; }
        }
        const int64_t width = front_width(*this, d, us, cell);
        const int64_t local = local_defence(*this, d, cell);
        const auto edge = measure_edge(*this, d, from, cell, war->start_day, deploy_force(column, width),
            deploy_force(force, width), local, 1);
        const int64_t share = mul_div(edge.attack, 10000, edge.total());
        const int64_t rank = share + (engaged ? 20000 : 0) + (preferred ? 40000 : 0);
        if (out.target_cell >= 0 && rank <= out.rank) continue;
        out.rank = rank;
        out.target_cell = cell;
        out.share_bp = int32_t(share);
        out.verdict = column.heads() ? verdict_of(edge.attack, edge.defence) : FRONT_UNKNOWN;
        if (column.heads()) {
            Stamina ours{organization / column.heads(), mul_div(MILITARY_Q16, std::min(column.heads(), width), column.heads())}, theirs;
            int64_t cohesion = 0, field = 0;
            for (int32_t army = _cell_head[size_t(cell)]; army >= 0; army = _armies.next_in_cell[size_t(army)]) {
                if (!_armies.active[size_t(army)] || _armies.owner_slot[size_t(army)] != enemy) continue;
                field += _armies.cached_headcount[size_t(army)];
                cohesion += _armies.cached_headcount[size_t(army)] * _armies.organization_q16[size_t(army)];
            }
            // A garrison does not tire; its share of the line keeps its strength.
            if (field) theirs.org_q16 = cohesion / field;
            if (force.heads()) theirs.drain_q16 = mul_div(mul_div(MILITARY_Q16, std::min(field, force.heads()), force.heads()),
                std::min(force.heads(), width), force.heads());
            expected_days(edge, local, ours, theirs, progress, order == 2, out.days_min, out.days_max);
            // The fight starts when the first formation on this bank gets across.
            int32_t lead = 0;
            if (!engaged) for (int32_t army = _cell_head[size_t(from)]; army >= 0; army = _armies.next_in_cell[size_t(army)]) {
                if (!_armies.active[size_t(army)] || _armies.owner_slot[size_t(army)] != us) continue;
                const int32_t days = route_days(army, {cell});
                if (days > 0 && (!lead || days < lead)) lead = days;
            }
            if (lead > 1 && out.days_min > 0) {
                out.days_min += lead - 1;
                if (out.days_max > 0) out.days_max += lead - 1;
            }
        }
        out.factors.clear();
        const auto factor = [&](uint8_t code, int64_t effect_bp, bool ours) {
            if (effect_bp) out.factors.push_back({code, int32_t(clamp64(effect_bp, -10000, 30000)), uint8_t(ours ? 0 : 1)});
        };
        factor(FACTOR_TERRAIN, (edge.terrain_q16 - MILITARY_Q16) * 10000 / MILITARY_Q16, false);
        factor(FACTOR_FORT, (edge.fort_q16 - MILITARY_Q16) * 10000 / MILITARY_Q16, false);
        factor(FACTOR_RIVER, edge.river ? 1500 : 0, false);
        factor(FACTOR_FIRST_MONTH, edge.first_month ? 1000 : 0, false);
        if (column.heads()) {
            factor(FACTOR_CONDITION, (weakest - MILITARY_Q16) * 10000 / MILITARY_Q16, true);
            factor(FACTOR_CROWDED, (std::min(column.heads(), width) - column.heads()) * 10000 / column.heads(), true);
        }
    }
    out.enemy_known = !seen ? FRONT_ENEMY_HIDDEN : seen < targets.size() ? FRONT_ENEMY_PARTIAL : FRONT_ENEMY_SEEN;
    if (!seen) { out.verdict = FRONT_UNKNOWN; out.target_cell = out.days_min = out.days_max = -1; }
    else if (!out.attacking && column.heads()) {
        // Holding: can what they have here push us out?
        const int32_t bank = targets.begin()->second.front();
        const int64_t width = front_width(*this, d, enemy, bank);
        const auto own = deploy_force(column, width);
        const int64_t defence = add_strength(mul_q(own.defence, mul_q(terrain_def_q16(*this, bank), fort_q16(*this, bank))),
            local_defence(*this, d, bank));
        out.share_bp = int32_t(mul_div(defence, 10000, std::max<int64_t>(1, add_strength(defence, threat))));
        out.verdict = verdict_of(defence, threat);
        out.days_min = out.days_max = -1;
        const auto last = std::remove_if(out.factors.begin(), out.factors.end(), [](const auto &f) { return f.side == 1; });
        out.factors.erase(last, out.factors.end());
        const int64_t shelter = mul_q(terrain_def_q16(*this, bank), fort_q16(*this, bank)) - MILITARY_Q16;
        if (shelter) out.factors.push_back({FACTOR_SHELTER, int32_t(clamp64(shelter * 10000 / MILITARY_Q16, -10000, 30000)), 0});
    }
    std::sort(out.factors.begin(), out.factors.end(), [](const auto &a, const auto &b) {
        const int32_t x = std::abs(a.effect_bp), y = std::abs(b.effect_bp);
        return x != y ? x > y : a.code < b.code;
    });
    if (out.factors.size() > 3) out.factors.resize(3);
    return out;
}

// Before declaring: our share against the easiest visible border cell, ground,
// walls and townspeople included. Both sides put their whole seen army on the
// one shared front once at war, so both are counted whole; looking at the
// single garrison of a quiet border cell once declared wars the defender then
// walked through. Zero without a common border.
int32_t MilitaryCore::invasion_odds_bp(int32_t us, int32_t enemy) const {
    if (us < 0 || enemy < 0 || _cell_head.empty()) return 0;
    const auto &d = _last_digest;
    CombatForce column;
    std::vector<int32_t> banks;
    for (int32_t cell = 0; cell < _terrain.cell_count; ++cell) {
        if (effective_controller(*this, d, cell) != us) continue;
        add_force(column, position_force(cell, us, d), {}, {});
        banks.push_back(cell);
    }
    if (!column.heads()) return 0;
    CombatForce line;
    std::vector<uint8_t> sight;
    if (_terrain.cell_count > 0 && !_cell_head.empty()) sight = military_sight(us);
    for (int32_t cell = 0; cell < _terrain.cell_count; ++cell) {
        if (effective_controller(*this, d, cell) != enemy) continue;
        // Only what our scouts can see counts; an army inland is not known
        // before the war and must not change the decision.
        if (size_t(cell) >= sight.size() || !sight[size_t(cell)]) continue;
        add_force(line, position_force(cell, enemy, d), {}, {});
    }
    int64_t best = 0;
    for (int32_t from : banks) for (int dir = 0; dir < 6; ++dir) {
        const int32_t cell = _terrain.neighbors[size_t(from) * 6 + size_t(dir)];
        if (cell < 0 || effective_controller(*this, d, cell) != enemy || step_cost_q16(from, cell, -1, d) < 0) continue;
        const int64_t width = front_width(*this, d, us, cell);
        const auto edge = measure_edge(*this, d, from, cell, d.day, deploy_force(column, width),
            deploy_force(line, width), local_defence(*this, d, cell), 1);
        best = std::max(best, mul_div(edge.attack, 10000, edge.total()));
    }
    return int32_t(best);
}

// Publication copy only, for the observing country.
void MilitaryCore::prepare_front_assessments(int32_t observer) {
    for (auto &line : _fronts) line.assessment = {};
    if (observer < 0 || _fronts.empty()) return;
    std::vector<uint8_t> sight;
    for (auto &line : _fronts) {
        const auto *war = find_war_const(line.war);
        if (!war || !war->active || line.last_contact != _last_day ||
            (war->attacker_slot != observer && war->defender_slot != observer)) continue;
        if (sight.empty()) sight = military_sight(observer);
        line.assessment = assess_front(line, war->attacker_slot == observer ? 0 : 1, sight);
    }
}

int64_t MilitaryCore::visible_heads(int32_t cell, int32_t country) const {
    return position_force(cell, country, _last_digest).heads();
}

// Before a war: everything we have under arms against whatever they show, or
// the peacetime share of the towns in sight when that is more. Unseen troops
// are not hinted at; a country without one visible cell gets no verdict.
void MilitaryCore::prepare_neighbor_outlooks(int32_t observer) {
    _neighbor_outlooks.clear();
    if (observer < 0 || _cell_head.empty() || _catalog.militia_unit < 0) return;
    constexpr int64_t kUnderArmsBp = 500;
    const auto &d = _last_digest;
    const auto sight = military_sight(observer);
    struct Seen { int64_t cells = 0, all = 0, heads = 0, power = 0, people = 0; };
    std::map<int32_t, Seen> countries;
    int64_t ours = 0;
    for (int32_t cell = 0; cell < _terrain.cell_count; ++cell) {
        const int32_t slot = effective_controller(*this, d, cell);
        if (slot < 0 || slot == observer) continue;
        auto &row = countries[slot];
        ++row.all;
        if (!sight[size_t(cell)]) continue;
        ++row.cells;
        const auto force = position_force(cell, slot, d);
        row.heads += force.heads();
        row.power = add_strength(row.power, add_strength(force.troops.attack, force.guns.attack));
        if (size_t(cell) < d.cell_population.size()) row.people += d.cell_population[size_t(cell)];
    }
    for (int32_t cell = 0; cell < _terrain.cell_count; ++cell)
    {
        const auto force = position_force(cell, observer, d);
        ours = add_strength(ours, add_strength(force.troops.attack, force.guns.attack));
    }
    const auto &militia = _catalog.units[size_t(_catalog.militia_unit)];
    for (const auto &[slot, row] : countries) {
        if (!row.cells) continue;
        const int64_t raised = mul_div(mul_div(row.people, kUnderArmsBp, 10000),
            mul_div(militia.attack_q16, era_factor_militia_q16(militia_era(slot)), MILITARY_Q16), 1);
        _neighbor_outlooks.push_back({slot, row.heads, uint8_t(row.cells < row.all ? FRONT_ENEMY_PARTIAL : FRONT_ENEMY_SEEN),
            uint8_t(ours > 0 ? verdict_of(ours, std::max(row.power, raised)) : FRONT_WEAK)});
    }
}
