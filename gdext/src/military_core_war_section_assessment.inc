// How a front stands, computed with the very functions that settle a day of
// battle. Pure: no random draw, no state change, nothing saved. Enemy strength
// comes only from cells the observer can see.
namespace {
constexpr int32_t kForecastDays = 365;
constexpr int32_t kForecastSteps = 128;            // positions across a cell
constexpr int64_t kForecastMass = int64_t(1) << 40;
// 10/30/50/70/90 percent points of the normal draw in a pitched battle.
constexpr int32_t kBattleQuantileQ16[5] = {-83991, -34367, 0, 34367, 83991};
constexpr int32_t kDailyNoiseQ16[3] = {61166, 65536, 69905}; // thirds of the front's daily 0.9-1.1 draw

// When will the ground fall? Follow the likelihood of every position of the
// push from day to day with the rules of the settlement: the quiet daily push
// and the pitched battle the buildup brings. An attack thrown back starts
// again from the middle. The range leaves out one early and one late outcome
// in twenty.
void expected_days(const MilitaryFrontClash &clash, int side, bool assault, int32_t progress, int32_t meter,
                   int32_t &fastest, int32_t &slowest) {
    fastest = slowest = -1;
    const int64_t ours = clash.strength[side], theirs = clash.strength[1 - side];
    if (ours <= 0) return;
    const int64_t total = std::max<int64_t>(1, add_strength(ours, theirs));
    const bool pressed = clash.pushing[1 - side];
    const int64_t steady = mul_div(kFrontBaseSkirmishDeltaQ16, ours - theirs, total);
    const int64_t share = mul_div(ours, MILITARY_Q16, total);
    int64_t build = 0, swings[5];
    if (clash.total[0].heads() > 0 && clash.total[1].heads() > 0)
        build = kFrontBattleBaseBuildQ16 + mul_div(kFrontBattleIntensityQ16, std::min(share, MILITARY_Q16 - share), MILITARY_Q16) +
            (assault ? kFrontBattleAssaultBonusQ16 : 0);
    for (int i = 0; i < 5; ++i) {
        const int64_t r = clamp64(share + mul_div(kBattleQuantileQ16[i], kBattleSigmaQ16, MILITARY_Q16), 0, MILITARY_Q16);
        const int64_t swing = kBattleMinDeltaQ16 + mul_div(kBattleSpanDeltaQ16, std::llabs(r - 32768), 32768);
        swings[i] = r >= 32768 ? swing : -swing;
    }
    std::vector<int64_t> now(size_t(kForecastSteps + 1), 0), next;
    // Between two steps the likelihood is divided, so slow fronts still creep.
    const auto put = [](std::vector<int64_t> &row, int64_t q16, int64_t mass) {
        const int64_t at = clamp64(q16, 0, MILITARY_Q16 - 1) * kForecastSteps;
        const size_t step = size_t(at / MILITARY_Q16);
        const int64_t upper = mul_div(mass, at % MILITARY_Q16, MILITARY_Q16);
        row[step] += mass - upper;
        row[step + 1] += upper;
    };
    put(now, progress, kForecastMass);
    int64_t taken = 0, gathering = meter;
    for (int32_t day = 1; day <= kForecastDays; ++day) {
        next.assign(now.size(), 0);
        gathering += build;
        const bool battle = gathering >= MILITARY_Q16;
        if (battle) gathering = 0;
        const auto arrive = [&](int64_t position, int64_t mass) {
            if (position >= MILITARY_Q16) taken += mass;
            else put(next, position <= 0 ? 32768 : position, mass); // regrouped
        };
        for (int step = 0; step <= kForecastSteps; ++step) {
            const int64_t mass = now[size_t(step)];
            if (mass <= 0) continue;
            const int64_t here = int64_t(step) * MILITARY_Q16 / kForecastSteps;
            for (const int32_t noise : kDailyNoiseQ16) {
                int64_t delta = mul_div(steady, noise, MILITARY_Q16);
                if (!pressed && ours > theirs && clash.total[1 - side].heads() == 0 &&
                    clash.local_def[1 - side] == 0)
                    delta = std::max<int64_t>(delta, kFrontMinUnopposedDeltaQ16);
                int64_t there = clamp64(here + delta, 0, MILITARY_Q16);
                // A side that only holds cannot push us back past the middle.
                if (!pressed && here >= 32768 && there < 32768) there = 32768;
                if (!battle) arrive(there, mass / 3);
                else for (const int64_t swing : swings) arrive(clamp64(there + swing, 0, MILITARY_Q16), mass / 15);
            }
        }
        now.swap(next);
        if (fastest < 0 && taken * 20 >= kForecastMass) fastest = day;
        if (taken * 20 >= kForecastMass * 19) { slowest = day; return; }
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
    int64_t weakest = MILITARY_Q16;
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
            if (_armies.engagement[army] >= 0) out.own_engaged += _armies.cached_headcount[army];
        }
    }
    out.own_power = force_power(column);
    size_t seen = 0;
    int64_t threat = 0;
    uint8_t orders[2] = {line.orders[0], line.orders[1]};
    orders[side] = uint8_t(order);
    const MilitaryFrontClash clash = measure_front(line, *war, d, orders, &sight, side);
    for (const auto &[cell, banks] : targets) {
        if (!sight[size_t(cell)]) continue;
        ++seen;
        const CombatForce force = position_force(cell, enemy, d);
        out.enemy_heads_min += force.heads();
        out.enemy_power_min += force_power(force);
        threat = add_strength(threat, deploy_force(force, front_width(*this, d, enemy, banks.front())).attack);
        // Where the push lands, else the ordered landmark or the fight in progress.
        bool engaged = false, preferred = line.objective[side] == cell;
        int32_t from = banks.front();
        int64_t furthest = 32768;
        for (const auto &e : _engagements) {
            if (!e.active || e.attacker_side_cell == cell || (e.cell_a != cell && e.cell_b != cell)) continue;
            const int32_t origin = e.attacker_side_cell;
            if (std::find(banks.begin(), banks.end(), origin) == banks.end() || !army_live(_armies, e.attacker_slot) ||
                _armies.owner_slot[size_t(e.attacker_slot)] != us) continue;
            engaged = true;
            if (e.progress_q16 >= furthest) { furthest = e.progress_q16; from = origin; }
        }
        const int64_t width = front_width(*this, d, us, cell);
        const int64_t local = local_defence(*this, d, cell);
        const auto edge = measure_edge(*this, d, from, cell, war->start_day, deploy_force(column, width),
            deploy_force(force, width), local, 1);
        const int64_t share = mul_div(edge.attack, 10000, edge.total());
        const int64_t rank = share + (engaged ? 20000 : 0) + (preferred ? 40000 : 0) +
            (cell == clash.best_target[side] ? 80000 : 0);
        if (out.target_cell >= 0 && rank <= out.rank) continue;
        out.rank = rank;
        out.target_cell = cell;
        out.share_bp = int32_t(share);
        out.verdict = column.heads() ? verdict_of(edge.attack, edge.defence) : FRONT_UNKNOWN;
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
    if (column.heads() && clash.best_target[side] >= 0)
        expected_days(clash, side, orders[0] == 2 || orders[1] == 2,
            side ? MILITARY_Q16 - line.push_q16 : line.push_q16, line.battle_meter_q16, out.days_min, out.days_max);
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
            mul_div(militia.attack_q16, militia_scale_q16(slot), MILITARY_Q16), 1);
        _neighbor_outlooks.push_back({slot, row.heads, uint8_t(row.cells < row.all ? FRONT_ENEMY_PARTIAL : FRONT_ENEMY_SEEN),
            uint8_t(ours > 0 ? verdict_of(ours, std::max(row.power, raised)) : FRONT_WEAK)});
    }
}
