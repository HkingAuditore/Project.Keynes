void MilitaryCore::open_engagement(int32_t from_cell, int32_t to_cell, int32_t attacker_slot,
                                   int32_t defender_slot) {
    if (from_cell < 0 || to_cell < 0) return;
    if (!army_live(_armies, attacker_slot)) return;
    if ((size_t)to_cell >= (size_t)_cell_head.size()) return;
    const int32_t a = std::min(from_cell, to_cell);
    const int32_t b = std::max(from_cell, to_cell);
    for (size_t i = 0; i < _engagements.size(); ++i) {
        MilitaryEngagement &e = _engagements[i];
        if (!e.active) continue;
        if (e.cell_a != a || e.cell_b != b) continue;
        if (_armies.engagement[(size_t)attacker_slot] < 0) {
            set_army_engagement(attacker_slot, (int32_t)i);
        }
        return;
    }
    MilitaryEngagement e;
    e.cell_a = a;
    e.cell_b = b;
    e.attacker_side_cell = from_cell;
    e.attacker_slot = attacker_slot;
    e.defender_slot = defender_slot;
    e.war_id = war_between(_armies.owner_slot[(size_t)attacker_slot], defender_slot);
    e.progress_q16 = 32768;
    e.start_day = _last_day;
    e.active = 1;
    _engagements.push_back(e);
    const int32_t index = (int32_t)_engagements.size() - 1;
    set_army_engagement(attacker_slot, index);
    _corps_contact_armies_today.push_back(army_handle(attacker_slot));
    for (int32_t other = _cell_head[(size_t)to_cell]; other >= 0;
         other = _armies.next_in_cell[(size_t)other]) {
        if (!_armies.active[(size_t)other]) continue;
        if (_armies.owner_slot[(size_t)other] != defender_slot) continue;
        if (_armies.engagement[(size_t)other] >= 0) continue;
        set_army_engagement(other, index);
    }
    update_front_cells({from_cell, to_cell});
}

void MilitaryCore::close_engagement(int32_t index) {
    if (index < 0 || (size_t)index >= _engagements.size()) return;
    if (!_engagements[(size_t)index].active) return;
    _engagements[(size_t)index].active = 0;
    ensure_engagement_members();
    while (_engagement_army_head[(size_t)index] >= 0) {
        const int32_t army = _engagement_army_head[(size_t)index];
        set_army_engagement(army, -1);
        ++_report.engagement_members_cleared;
    }
    update_front_cells({_engagements[(size_t)index].cell_a, _engagements[(size_t)index].cell_b});
}

// ------------------------------------------------------------ daily replay

void MilitaryCore::run_engagements(const MilitaryWorldDigest &digest,
                                   std::vector<MilitaryIntent> &out) {
    if (_engagements.empty()) return;
    const size_t army_count = _armies.active.size();
    if (_armies.engagement.size() != army_count) _armies.engagement.resize(army_count, -1);

    struct Plan {
        int32_t index = -1;
        int32_t delta_q16 = 0;
        int64_t losses_attacker = 0;
        int64_t losses_defender = 0;
        int32_t org_attacker = 0;
        int32_t org_defender = 0;
        uint8_t battle = 0;
        int32_t battle_delta_q16 = 0;
        int32_t battle_score_q16 = 0;
        int32_t winner_slot = -1;
        int32_t loser_slot = -1;
        int64_t winner_losses = 0;
        int64_t loser_losses = 0;
        int32_t defender_slot = -1;
        int32_t far_cell = -1;
        uint8_t attacker_no_disengage = 0;
    };

    std::vector<int32_t> order;
    order.reserve(_engagements.size());
    for (size_t i = 0; i < _engagements.size(); ++i) {
        if (_engagements[i].active) order.push_back((int32_t)i);
    }
    if (order.empty()) return;
    std::sort(order.begin(), order.end(), [this](int32_t lhs, int32_t rhs) {
        const MilitaryEngagement &a = _engagements[(size_t)lhs];
        const MilitaryEngagement &b = _engagements[(size_t)rhs];
        if (a.cell_a != b.cell_a) return a.cell_a < b.cell_a;
        return a.cell_b < b.cell_b;
    });

    // Arrivals after an edge opened can join it too. Claim idle defenders
    // once, in canonical edge order, before freezing the plan inputs.
    for (const int32_t index : order) {
        auto &edge = _engagements[index];
        if (!army_live(_armies, edge.attacker_slot)) continue;
        const int origin = edge.attacker_side_cell;
        if (origin < 0 || size_t(origin) >= _cell_head.size()) continue;
        // Reassignment changes the army's single membership, not the old
        // edge's leader field. Keep the old attack only with a real successor.
        if (_armies.engagement[edge.attacker_slot] != index || _armies.cell[edge.attacker_slot] != origin ||
            !_armies.cached_headcount[edge.attacker_slot]) {
            const int owner = _armies.owner_slot[edge.attacker_slot];
            int successor = -1;
            for (int slot = _cell_head[origin]; slot >= 0; slot = _armies.next_in_cell[slot]) {
                if (!_armies.active[slot] || _armies.engagement[slot] != index ||
                    _armies.owner_slot[slot] != owner || _armies.cached_headcount[slot] <= 0) continue;
                if (successor < 0 || army_handle(slot) < army_handle(successor)) successor = slot;
            }
            if (successor < 0) continue;
            edge.attacker_slot = successor;
        }
        const int target = edge.attacker_side_cell == edge.cell_a ? edge.cell_b : edge.cell_a;
        if (target < 0 || size_t(target) >= _cell_head.size()) continue;
        for (int slot = _cell_head[target]; slot >= 0; slot = _armies.next_in_cell[slot]) {
            if (_armies.active[slot] && _armies.owner_slot[slot] == edge.defender_slot && _armies.engagement[slot] < 0)
                set_army_engagement(slot, index);
        }
    }

    // ---- Plan: pure reads, thread-safe, no shared mutation.
    // These three lot-derived values are frozen throughout Plan. Each first
    // query keeps the original walk and arithmetic; Replay never reads this cache.
    struct ArmyPlanValues {
        int64_t attack = 0;
        int64_t defense = 0;
        int32_t fort_ignore = 0;
        uint8_t valid = 0;
    };
    std::vector<ArmyPlanValues> army_values(army_count);
    int64_t value_queries = 0, value_builds = 0;
    int64_t fort_queries = 0, fort_builds = 0;
    auto lot_value = [&](size_t army, bool attack) -> int64_t {
        ++value_queries;
        ArmyPlanValues &values = army_values[army];
        const uint8_t bit = attack ? 1 : 2;
        int64_t &value = attack ? values.attack : values.defense;
        if ((values.valid & bit) == 0) {
            value = sum_lot_value(*this, army, attack);
            values.valid |= bit;
            ++value_builds;
        }
        return value;
    };
    auto fort_ignore_value = [&](size_t army) -> int32_t {
        ++fort_queries;
        ArmyPlanValues &values = army_values[army];
        if ((values.valid & 4) == 0) {
            values.fort_ignore = army_fort_ignore_q16(*this, army);
            values.valid |= 4;
            ++fort_builds;
        }
        return values.fort_ignore;
    };
    // A position is defended as a whole. Measure every incoming attack first,
    // then split the cell's one defence between them by strength of attack.
    struct Assault { int64_t heads = 0, power = 0, width = 1; int32_t fort_ignore = 0; bool stands = false; };
    struct Position { int64_t incoming = 0, heads = 0, attack = 0, defence = 0, local = 0; int32_t directions = 0; };
    std::vector<Assault> assaults(order.size());
    std::map<std::pair<int32_t, int32_t>, Position> positions;
    std::vector<Plan> plans(order.size());
    for (size_t oi = 0; oi < order.size(); ++oi) {
        const int32_t index = order[oi];
        const MilitaryEngagement &e = _engagements[(size_t)index];
        Plan &plan = plans[oi];
        plan.index = index;
        if (!army_live(_armies, e.attacker_slot)) continue;
        const int32_t attacker = _armies.owner_slot[(size_t)e.attacker_slot];
        const int32_t from_cell = e.attacker_side_cell;
        const int32_t far_cell = (from_cell == e.cell_a) ? e.cell_b : e.cell_a;
        if (size_t(from_cell) >= _cell_head.size() || size_t(far_cell) >= _cell_head.size()) continue;
        plan.defender_slot = e.defender_slot;
        // Every allied formation engaged on this edge attacks together.
        Assault &assault = assaults[oi];
        int64_t siege = 0;
        const bool connected = supply_connected(*this, digest, attacker, from_cell);
        for (int32_t a_slot = _cell_head[(size_t)from_cell]; a_slot >= 0;
             a_slot = _armies.next_in_cell[(size_t)a_slot]) {
            if (!_armies.active[(size_t)a_slot] || _armies.engagement[(size_t)a_slot] != index ||
                _armies.owner_slot[(size_t)a_slot] != attacker) continue;
            const int64_t heads = _armies.cached_headcount[(size_t)a_slot];
            const RuleFactor a_rules =
                evaluate_rules(*this, digest, a_slot, from_cell, far_cell, attacker, false, false,
                               connected, e.start_day, digest.day);
            assault.heads += heads;
            int64_t contrib = mul_q(lot_value(a_slot, true), cohesion_q16(_armies, (size_t)a_slot));
            contrib = mul_q(contrib, stat_q16(digest, attacker, MSTAT_ATTACK));
            assault.power = add_strength(assault.power, mul_q(contrib, a_rules.attack_q16));
            // Siege guns count by their share of the column, not by one battery.
            siege = add_strength(siege, mul_div(heads, fort_ignore_value(a_slot), 1));
            if (a_rules.no_auto_disengage != 0) plan.attacker_no_disengage = 1;
        }
        // No attacker: close in replay, before any effects.
        if (assault.heads <= 0 || _armies.engagement[e.attacker_slot] != index) continue;
        plan.far_cell = far_cell;
        assault.stands = true;
        assault.fort_ignore = (int32_t)std::min<int64_t>(siege / assault.heads, MILITARY_Q16);
        // Frontage W = frontage(era) * terrain width * frontage stat (sec 11.4).
        int32_t era = 0;
        if (attacker >= 0 && (size_t)attacker < digest.country_era.size()) {
            era = digest.country_era[(size_t)attacker];
        }
        const int64_t frontage =
            mul_q(kFrontageBaseQ16 + (int64_t)kFrontagePerEraQ16 * era,
                  terrain_width_q16(*this, far_cell));
        assault.width = std::max<int64_t>(1, mul_q(frontage, stat_q16(digest, attacker, MSTAT_FRONTAGE)));
        if (assault.width < assault.heads) assault.power = mul_div(assault.power, assault.width, assault.heads);
        Position &position = positions[{far_cell, e.defender_slot}];
        position.incoming = add_strength(position.incoming, assault.power);
    }
    for (auto &[key, position] : positions) {
        const auto [cell, country] = key;
        const bool connected = country >= 0 && supply_connected(*this, digest, country, cell);
        for (int32_t other = _cell_head[(size_t)cell]; other >= 0;
             other = _armies.next_in_cell[(size_t)other]) {
            if (!_armies.active[(size_t)other] || _armies.owner_slot[(size_t)other] != country) continue;
            const int32_t cohesion = cohesion_q16(_armies, (size_t)other);
            const RuleFactor rules = evaluate_rules(*this, digest, other, cell, -1, country, true, true,
                                                    connected, -1, digest.day);
            const int64_t presence = defending_heads(other, cell);
            const int64_t heads = _armies.cached_headcount[(size_t)other];
            const auto part = [&](int64_t value) { return heads > presence ? mul_div(value, presence, heads) : value; };
            position.heads += presence;
            // Each formation takes its own country's modifier exactly once.
            position.attack = add_strength(position.attack, part(mul_q(
                mul_q(mul_q(lot_value(other, true), cohesion), rules.attack_q16),
                stat_q16(digest, country, MSTAT_ATTACK))));
            position.defence = add_strength(position.defence, part(mul_q(
                mul_q(mul_q(lot_value(other, false), cohesion), rules.defense_q16),
                stat_q16(digest, country, MSTAT_DEFENSE))));
        }
        const GarrisonForce post = garrison_force(cell, country);
        position.heads += post.heads;
        position.attack = add_strength(position.attack, mul_q(post.attack, stat_q16(digest, country, MSTAT_ATTACK)));
        position.defence = add_strength(position.defence, mul_q(post.defence, stat_q16(digest, country, MSTAT_DEFENSE)));
        position.local = local_defence(*this, digest, cell);
    }
    for (size_t oi = 0; oi < order.size(); ++oi) {
        if (!assaults[oi].stands) continue;
        Position &position = positions[{plans[oi].far_cell, plans[oi].defender_slot}];
        if (assaults[oi].power > 0 && assaults[oi].power >= mul_div(position.incoming, kFlankMinimumBp, 10000))
            ++position.directions;
    }
    for (size_t oi = 0; oi < order.size(); ++oi) {
        if (!assaults[oi].stands) continue;
        Plan &plan = plans[oi];
        const MilitaryEngagement &e = _engagements[(size_t)plan.index];
        const Assault &assault = assaults[oi];
        const Position &position = positions[{plan.far_cell, plan.defender_slot}];
        const int32_t attacker = _armies.owner_slot[(size_t)e.attacker_slot];
        const int32_t defender_country = plan.defender_slot;
        const int32_t far_cell = plan.far_cell;
        const auto share = [&](int64_t whole) {
            return position.incoming > 0 ? combat_mul_div(whole, assault.power, position.incoming) : whole;
        };
        const int64_t defender_heads = share(position.heads);
        int64_t defender_attack = share(position.attack);
        int64_t defender_defence = share(position.defence);
        int64_t attacker_attack = assault.power;
        if (position.directions > 1) {
            const int32_t flank = std::min(kFlankBonusQ16 * (position.directions - 1), kFlankBonusCapQ16);
            attacker_attack = add_strength(attacker_attack, mul_q(attacker_attack, flank));
        }
        const int64_t n_attacker = std::min(assault.heads, assault.width);
        const int64_t n_defender = std::min(defender_heads, assault.width);
        if (n_defender < defender_heads) {
            defender_defence = mul_div(defender_defence, n_defender, defender_heads);
            defender_attack = mul_div(defender_attack, n_defender, defender_heads);
        }

        // T_b = terrain_def * fort^(1-ignore) * river defence bonus.
        const int32_t fort_ignore = assault.fort_ignore;
        const int64_t fort = fort_q16(*this, far_cell);
        int64_t fort_term = fort;
        if (fort_ignore > 0) {
            fort_term = MILITARY_Q16 + mul_q(fort - MILITARY_Q16, MILITARY_Q16 - fort_ignore);
        }
        int64_t t_defence = mul_q(terrain_def_q16(*this, far_cell), fort_term);
        const MilitaryTerrainInput &terrain = _terrain;
        if ((size_t)far_cell < terrain.has_river.size() &&
            (size_t)e.attacker_side_cell < terrain.has_river.size() &&
            terrain.has_river[(size_t)far_cell] &&
            !terrain.has_river[(size_t)e.attacker_side_cell]) {
            // Attacking across a river strengthens the defender (+15% defence).
            t_defence = mul_q(t_defence, 115 * MILITARY_Q16 / 100);
        }
        if (e.war_id >= 0) {
            if (const MilitaryWar *war = find_war_const(e.war_id)) {
                if (digest.day - war->start_day < kDefenderBonusDays) t_defence = add_strength(t_defence, kDefenderBonusQ16);
            }
        }
        const int64_t local = share(position.local);
        int64_t s_attacker = attacker_attack;
        int64_t s_defender = add_strength(mul_q(defender_defence, t_defence), local);
        // Normalize both sides together only when their sum would overflow.
        // Clamping the denominator alone would inflate both exposure ratios.
        if (s_attacker > INT64_MAX - s_defender) {
            s_attacker /= 2;
            s_defender /= 2;
        }
        const int64_t p_attacker = attacker_attack / 2;
        const int64_t c_defender = defender_attack / 2;
        if (s_attacker <= 0 && s_defender <= 0) continue;
        const int64_t denominator = std::max<int64_t>(s_attacker + s_defender, 1);
        const uint64_t key = edge_key(e.cell_a, e.cell_b);
        const int64_t noise_q16 = 65536 + (int64_t)rng_q16(_seed, key, digest.day) * 19661 / 65536;
        const int64_t delta = mul_q(mul_div(kBaseDailyDeltaQ16, s_attacker - s_defender, denominator),
                                    noise_q16);
        plan.delta_q16 = (int32_t)clamp64(delta, -kBaseDailyDeltaQ16 * 2, kBaseDailyDeltaQ16 * 2);
        // Do not truncate to whole heads before applying exposure and the
        // national modifier. Use disjoint, stateless draws for each side and
        // phase: reordering plans or cold-loading cannot consume another roll.
        const auto round_heads = [&](int64_t q16, int64_t cap, uint64_t phase) -> int64_t {
            if (q16 <= 0 || cap <= 0) return 0;
            const auto roll = rng_q16(_seed, mix_key(key, phase), digest.day);
            return std::min<int64_t>(cap, q16 / MILITARY_Q16 + (roll < q16 % MILITARY_Q16));
        };
        const auto daily = [&](int64_t heads, int64_t pressure, int64_t total, int32_t country, uint64_t phase) {
            const int64_t base = mul_div(heads, 8 * MILITARY_Q16, 1000);
            const int64_t exposed = mul_div(base, pressure, std::max<int64_t>(total, 1));
            return round_heads(mul_q(exposed, stat_q16(digest, country, MSTAT_CASUALTY)), heads, phase);
        };
        plan.losses_attacker = daily(n_attacker, c_defender, c_defender + p_attacker, attacker, 0x44415941ull);
        plan.losses_defender = daily(n_defender, s_attacker, denominator, defender_country, 0x44415944ull);
        plan.org_attacker = -(int32_t)mul_div(kOrgLossBaseQ16, s_defender, denominator);
        plan.org_defender = -(int32_t)mul_div(kOrgLossBaseQ16, s_attacker, denominator);

        // Battle (sec 11.5): 1.5% + 4% * intensity, or ASSAULT every 5 days.
        const int64_t minority = std::min(s_attacker, s_defender);
        const int32_t intensity_q16 = (int32_t)mul_div(minority, MILITARY_Q16, denominator);
        const int32_t chance_q16 =
            kBattleChanceBaseQ16 + (int32_t)mul_div(kBattleChanceIntensityQ16, intensity_q16,
                                                    MILITARY_Q16);
        const uint64_t battle_key = key ^ 0xba771u;
        const bool rolled = (int64_t)rng_q16(_seed, battle_key, digest.day) < chance_q16;
        const bool assault_due =
            _armies.stance[(size_t)e.attacker_slot] == (uint8_t)MILITARY_STANCE_ASSAULT &&
            e.days_since_battle >= kAssaultBattleIntervalDays;
        if ((rolled || assault_due) && s_attacker > 0 && s_defender > 0) {
            plan.battle = 1;
            const int32_t base_r = (int32_t)mul_div(s_attacker, MILITARY_Q16, denominator);
            const int32_t r_q16 = clamp_q16_i32((int64_t)base_r +
                                                    gauss_q16(_seed, battle_key, digest.day, kBattleSigmaQ16),
                                                0, MILITARY_Q16);
            const int64_t span = kBattleMinDeltaQ16 +
                                 mul_div(kBattleSpanDeltaQ16, std::llabs((int64_t)r_q16 - 32768), 32768);
            const bool attacker_wins = r_q16 >= 32768;
            plan.battle_delta_q16 = (int32_t)(attacker_wins ? span : -span);
            plan.battle_score_q16 = (int32_t)(2 * MILITARY_Q16 +
                                              mul_div(6 * MILITARY_Q16, intensity_q16, MILITARY_Q16));
            const int32_t winner_bp = 150 + (int32_t)(rng_q16(_seed, battle_key ^ 0x11u, digest.day) % 151);
            const int32_t loser_bp = 400 + (int32_t)(rng_q16(_seed, battle_key ^ 0x22u, digest.day) % 401);
            const auto battle_loss = [&](int64_t heads, int64_t daily_loss, int32_t bp, uint64_t phase) {
                return round_heads(mul_div(heads, int64_t(bp) * MILITARY_Q16, 10000), heads - daily_loss, phase);
            };
            const auto extra_a = battle_loss(n_attacker, plan.losses_attacker,
                attacker_wins ? winner_bp : loser_bp, 0x42415441ull);
            const auto extra_b = battle_loss(n_defender, plan.losses_defender,
                attacker_wins ? loser_bp : winner_bp, 0x42415444ull);
            plan.losses_attacker += extra_a;
            plan.losses_defender += extra_b;
            plan.winner_slot = attacker_wins ? attacker : defender_country;
            plan.loser_slot = attacker_wins ? defender_country : attacker;
            plan.winner_losses = attacker_wins ? extra_a : extra_b;
            plan.loser_losses = attacker_wins ? extra_b : extra_a;
            plan.org_attacker -= attacker_wins ? kOrgLossBattleWinnerQ16 : kOrgLossBattleLoserQ16;
            plan.org_defender -= attacker_wins ? kOrgLossBattleLoserQ16 : kOrgLossBattleWinnerQ16;
            if (assault_due && !rolled) plan.org_attacker -= kOrgLossAssaultQ16;
        }
        // Several fronts of one battle wear the same defenders once a day.
        plan.org_defender = (int32_t)share(plan.org_defender);
    }

    _report.battle_plan_value_queries += value_queries;
    _report.battle_plan_value_builds += value_builds;
    _report.battle_plan_fort_queries += fort_queries;
    _report.battle_plan_fort_builds += fort_builds;

    // ---- Replay in ascending edge key. All shared mutation happens here.
    // Apportion the integer loss once across the participating formations.
    // A head-inserted cell list must not make the newest corps absorb it all.
    // slot -1 is the garrison: quartered soldiers, billed to their own cell.
    struct Share { int slot; int64_t heads, loss; uint64_t remainder, handle; };
    std::vector<Share> shares;
    const auto settle_side = [&](int index, int cell, int country, int64_t loss, bool defending) -> int64_t {
        if (loss <= 0) return 0;
        shares.clear();
        int64_t total = 0;
        for (int slot = _cell_head[cell]; slot >= 0; slot = _armies.next_in_cell[slot]) {
            if (!_armies.active[slot] || (!defending && _armies.engagement[slot] != index) ||
                _armies.owner_slot[slot] != country || _armies.cached_headcount[slot] <= 0) continue;
            const auto heads = defending ? defending_heads(slot, cell) : _armies.cached_headcount[slot];
            shares.push_back({slot, heads, 0, 0, army_handle(slot)});
            total += heads;
        }
        if (const auto post = defending ? garrison_force(cell, country).heads : 0) {
            shares.push_back({-1, post, 0, 0, 0});
            total += post;
        }
        if (!total) return 0;
        const auto want = std::min(loss, total);
        int64_t left = want;
        for (auto &row : shares) {
            row.loss = mul_div(row.heads, want, total);
            row.remainder = uint64_t(row.heads) * uint64_t(want) - uint64_t(row.loss) * uint64_t(total);
            left -= row.loss;
        }
        std::sort(shares.begin(), shares.end(), [](const Share &a, const Share &b) {
            return a.remainder != b.remainder ? a.remainder > b.remainder : a.handle < b.handle;
        });
        int64_t actual = 0;
        for (const auto &row : shares) {
            const auto take = row.loss + (left > 0);
            if (left > 0) --left;
            if (!take) continue;
            if (row.slot < 0) { actual += apply_garrison_casualties(take, cell, country, out); continue; }
            const auto before = _armies.cached_headcount[row.slot];
            apply_casualties(take, row.slot, cell, out);
            actual += before - _armies.cached_headcount[row.slot];
        }
        return actual;
    };
    int32_t battle_events = 0;
    std::vector<int32_t> captured;
    for (size_t pi = 0; pi < plans.size(); ++pi) {
        const Plan &plan = plans[pi];
        MilitaryEngagement &e = _engagements[(size_t)plan.index];
        if (!e.active) continue;
        if (plan.far_cell < 0 || !army_live(_armies, e.attacker_slot)) {
            close_engagement(plan.index);
            continue;
        }
        int64_t delta = plan.delta_q16;
        if (plan.battle != 0) {
            delta += plan.battle_delta_q16;
            e.days_since_battle = 0;
        } else {
            e.days_since_battle += 1;
        }
        // Progress stays in q16 (65536 = 1.0).
        e.progress_q16 = clamp_q16_i32((int64_t)e.progress_q16 + delta, 0, MILITARY_Q16);
        const int32_t att_country = _armies.owner_slot[(size_t)e.attacker_slot];
        const int32_t att_cell = _armies.cell[(size_t)e.attacker_slot];
        const size_t first_loss = out.size();
        const auto lost_a = settle_side(plan.index, att_cell, att_country, plan.losses_attacker, false);
        const auto lost_b = settle_side(plan.index, plan.far_cell, e.defender_slot, plan.losses_defender, true);
        e.casualties_attacker += lost_a;
        e.casualties_defender += lost_b;
        record_campaign_losses(e.war_id, out, first_loss);
        for (int32_t a_slot = _cell_head[(size_t)att_cell]; a_slot >= 0;
             a_slot = _armies.next_in_cell[(size_t)a_slot]) {
            if (_armies.engagement[(size_t)a_slot] != plan.index) continue;
            if (_armies.owner_slot[(size_t)a_slot] != att_country) continue;
            _armies.organization_q16[(size_t)a_slot] = clamp_q16_i32(
                (int64_t)_armies.organization_q16[(size_t)a_slot] + plan.org_attacker, 0,
                MILITARY_Q16);
        }
        for (int32_t other = _cell_head[(size_t)plan.far_cell]; other >= 0;
             other = _armies.next_in_cell[(size_t)other]) {
            if (_armies.owner_slot[other] != e.defender_slot) continue;
            _armies.organization_q16[(size_t)other] = clamp_q16_i32(
                (int64_t)_armies.organization_q16[(size_t)other] + plan.org_defender, 0, MILITARY_Q16);
        }
        if (plan.battle != 0) {
            const int32_t battle_cell = plan.far_cell >= 0 ? plan.far_cell : e.cell_b;
            record_battle(digest.day, battle_cell, e.war_id, plan.winner_slot,
                          plan.loser_slot, std::min(plan.winner_losses, plan.winner_slot == att_country ? lost_a : lost_b),
                          std::min(plan.loser_losses, plan.loser_slot == att_country ? lost_a : lost_b),
                          plan.battle_score_q16);
            int32_t signed_score = plan.battle_score_q16;
            if (const MilitaryWar *w = find_war_const(e.war_id)) {
                signed_score = plan.winner_slot == w->attacker_slot ? plan.battle_score_q16
                                                                    : -plan.battle_score_q16;
            }
            with_war_score(e.war_id, signed_score);
            if (battle_events < kEventCapBattle) {
                MilitaryEvent event;
                event.day = digest.day;
                event.type = MILITARY_EVENT_BATTLE_RESOLVED;
                event.war_id = e.war_id;
                event.payload_schema = 21;
                event.cell = battle_cell;
                event.i0 = (uint64_t)(uint32_t)plan.winner_slot;
                event.i1 = (uint64_t)(uint32_t)plan.loser_slot;
                event.i2 = (uint64_t)(uint32_t)e.progress_q16;
                event.i3 = 0;
                event.value = plan.loser_losses;
                push_event(event);
                ++battle_events;
            } else {
                ++_report.event_coalesced;
            }
        }
        if (e.progress_q16 >= MILITARY_Q16) {
            captured.push_back(plan.index);
            continue;
        }
        if (e.progress_q16 <= 0) {
            const bool assaulting =
                _armies.stance[(size_t)e.attacker_slot] == (uint8_t)MILITARY_STANCE_ASSAULT;
            // last_stand keeps a cut-off formation in the fight (sec 17.1).
            if (!assaulting && plan.attacker_no_disengage == 0) close_engagement(plan.index);
        }
    }
    // Capture after the whole replay so retreat routes see final control.
    for (int32_t index : captured) {
        if ((size_t)index >= _engagements.size()) continue;
        if (!_engagements[(size_t)index].active) continue;
        const auto war = _engagements[index].war_id;
        const auto first = out.size();
        capture_cell(index, digest, out);
        record_campaign_losses(war, out, first);
    }
}

void MilitaryCore::apply_casualties(int64_t losses, int32_t army_hint, int32_t fallback_cell,
                                    std::vector<MilitaryIntent> &out) {
    if (losses <= 0) return;
    if (army_hint >= 0 && army_live(_armies, army_hint)) {
        const int32_t taken = (int32_t)lot_remove_casualties((uint8_t)MILITARY_LOT_ARMY, army_hint,
                                                            losses);
        if (taken > 0) {
            // The encounter cell is context, not the personnel source.
            emit_army_personnel_loss(army_hint, _armies.cell[(size_t)army_hint], taken, taken,
                                     out);
        }
        refresh_army_cache(army_hint);
        return;
    }
    (void)fallback_cell;
}

// Soldiers quartered in a cell fight for it. Trainees do not, and a garrison
// holds its walls less well than a formation in the field.
MilitaryCore::GarrisonForce MilitaryCore::garrison_force(int32_t cell, int32_t country) const {
    GarrisonForce force;
    if (country < 0) return force;
    int64_t training = 0;
    for (const auto &order : _training)
        if (order.cell == cell && order.country_slot == country) training += order.count;
    bool shared = false;
    military_for_each_lot(*this, (uint8_t)MILITARY_LOT_GARRISON, cell, [&](int32_t i) {
        const size_t s = (size_t)i;
        if (_lots.count[s] <= 0) return;
        if (_lots.country_slot[s] != country) { shared = true; return; }
        if (_lots.unit_type[s] < 0 || (size_t)_lots.unit_type[s] >= _catalog.units.size()) return;
        const auto &type = _catalog.units[(size_t)_lots.unit_type[s]];
        const int64_t factor = 32768 + mul_q(32768, std::max(_lots.condition_q16[s], 32768));
        const int64_t kit = mul_q(factor, lot_equip_factor_q16(type, _lots.equip_quality_q8[s],
            _lots.kit_q16[s], _lots.partial_equipment[s]));
        force.heads += _lots.count[s];
        force.attack = add_strength(force.attack, combat_mul_div(_lots.count[s], mul_q(type.attack_q16, kit), 1));
        force.defence = add_strength(force.defence, combat_mul_div(_lots.count[s], mul_q(type.defense_q16, kit), 1));
    });
    // Casualties are drawn from the whole cell, so never bill a mixed roster.
    const int64_t present = force.heads, ready = std::max<int64_t>(0, present - training);
    if (shared || !ready) return {};
    force.heads = ready;
    force.attack = mul_div(mul_div(force.attack, ready, present), kGarrisonEfficiencyBp, 10000);
    force.defence = mul_div(mul_div(force.defence, ready, present), kGarrisonEfficiencyBp, 10000);
    return force;
}

// A formation attacking out of the cell can spare only half its strength.
int64_t MilitaryCore::defending_heads(int32_t army, int32_t cell) const {
    const int64_t heads = _armies.cached_headcount[(size_t)army];
    const int32_t index = _armies.engagement[(size_t)army];
    const bool outward = index >= 0 && (size_t)index < _engagements.size() &&
        _engagements[(size_t)index].active && _engagements[(size_t)index].attacker_side_cell == cell;
    return outward ? (heads + 1) / 2 : heads;
}

// Economy still holds these people in the cell's soldier cohort.
int64_t MilitaryCore::apply_garrison_casualties(int64_t losses, int32_t cell, int32_t country,
                                                std::vector<MilitaryIntent> &out) {
    int64_t dead = 0;
    while (losses > dead) {
        // The receipt key carries the request in 16 bits, as for a discharge.
        const int64_t taken = lot_remove_casualties((uint8_t)MILITARY_LOT_GARRISON, cell,
            std::min(losses - dead, MILITARY_DISCHARGE_CHUNK));
        if (taken <= 0) break;
        MilitaryIntent row;
        row.kind = MILITARY_INTENT_GARRISON_CASUALTY;
        row.cell = cell;
        row.country_a = country_handle_for_slot(country);
        row.count = taken;
        row.source_id = military_discharge_source(cell, country, taken);
        out.push_back(row);
        ++_report.intents_emitted;
        dead += taken;
    }
    return dead;
}
