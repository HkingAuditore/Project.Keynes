// ============================================================ front skirmish & push axis
// Persistent 50/50 push axis per front: daily skirmish friction + visible
// pitched-battle buildup -> 100/0 hex push with mobile breakthrough momentum
// while keeping the continuous front alive.

bool MilitaryCore::capture_front_target(MilitaryFront &front, int32_t victor_slot, int32_t from_cell, int32_t target,
                                        const MilitaryWorldDigest &digest, std::vector<MilitaryIntent> &out,
                                        int32_t &momentum_out_q16) {
    momentum_out_q16 = 0;
    if (target < 0 || target >= _terrain.cell_count || victor_slot < 0) return false;
    const int32_t previous = effective_controller(*this, digest, target);
    if (previous == victor_slot) return false;

    // Pick highest-org living victor army on from_cell (if any) to step into target,
    // and compute mobile breakthrough momentum across victor's armies on from_cell.
    int32_t best = -1;
    int64_t riders = 0, column = 0, siege_weighted = 0;
    if (from_cell >= 0 && (size_t)from_cell < _cell_head.size()) {
        for (int32_t slot = _cell_head[(size_t)from_cell]; slot >= 0; slot = _armies.next_in_cell[(size_t)slot]) {
            if (!_armies.active[(size_t)slot] || _armies.owner_slot[(size_t)slot] != victor_slot ||
                _armies.cached_headcount[(size_t)slot] <= 0) continue;
            if (best < 0 || _armies.organization_q16[(size_t)slot] > _armies.organization_q16[(size_t)best] ||
                (_armies.organization_q16[(size_t)slot] == _armies.organization_q16[(size_t)best] &&
                 army_handle(slot) < army_handle(best))) best = slot;
            const int64_t mounted_q16 = gear_effect(slot).mobile_share_q16;
            const int64_t gun_siege_q16 = gear_effect(slot).siege_q16;
            military_for_each_lot(*this, (uint8_t)MILITARY_LOT_ARMY, slot, [&](int32_t i) {
                const int32_t unit = _lots.unit_type[(size_t)i];
                if (unit < 0 || (size_t)unit >= _catalog.units.size()) return;
                const int64_t n = _lots.count[(size_t)i];
                column += n;
                if (_catalog.units[(size_t)unit].unit_class == MILITARY_CLASS_MOBILE) riders += n;
                else riders += mil::mul_div(n, mounted_q16, MILITARY_Q16);
                siege_weighted += mil::mul_div(n, std::max<int64_t>(
                    _catalog.units[(size_t)unit].fortification_ignore_q16, gun_siege_q16), 1);
            });
        }
    }
    if (best < 0) return false;
    momentum_out_q16 = column > 0 ? (int32_t)clamp64(mul_div(kFrontMomentumMaxQ16, riders, column), 0, kFrontMomentumMaxQ16) : 0;
    const int32_t capture_siege_q16 = column > 0
        ? int32_t(clamp64(siege_weighted / column, 0, MILITARY_Q16)) : 0;

    // Emit control transfer & update controller.
    MilitaryIntent control;
    control.kind = MILITARY_INTENT_CONTROL_OBSERVED;
    control.cell = target;
    control.country_a = country_handle_for_slot(previous >= 0 ? previous : victor_slot);
    control.country_b = country_handle_for_slot(victor_slot);
    control.source_id = front.war;
    out.push_back(control);
    ++_report.intents_emitted;
    set_controller(target, victor_slot);
    ++_report.cells_captured;
    if (previous >= 0) _ai_lost_ground.push_back(previous);

    if (_event_counter_control < kEventCapControl) {
        MilitaryEvent event;
        event.day = digest.day;
        event.type = MILITARY_EVENT_CELL_CONTROL_CHANGED;
        event.war_id = front.war;
        event.payload_schema = 22;
        event.cell = target;
        event.i0 = (uint64_t)(uint32_t)victor_slot;
        event.i1 = (uint64_t)(uint32_t)(previous >= 0 ? previous : 0);
        event.i2 = (uint64_t)(uint32_t)std::max(0, owner_of_cell(digest, target));
        event.i3 = (uint64_t)((size_t)target < _terrain.settlement_tier.size() ? _terrain.settlement_tier[(size_t)target] : 0);
        push_event(event);
        ++_event_counter_control;
    } else {
        ++_report.event_coalesced;
    }

    // Occupation suspends the local training queue until control returns.
    // Retreat or annihilate defending armies in target.
    std::vector<int32_t> defenders;
    for (int32_t other = _cell_head[(size_t)target]; other >= 0; other = _armies.next_in_cell[(size_t)other]) {
        if (!_armies.active[(size_t)other] || _armies.owner_slot[(size_t)other] == victor_slot) continue;
        defenders.push_back(other);
    }
    for (int32_t other : defenders) retreat_or_annihilate(other, target, victor_slot, digest, out);

    // Advance lead victor army into the captured cell.
    if (best >= 0 && from_cell >= 0 && !skirmish_cell_is_water(_terrain, target)) {
        index_remove(best);
        _armies.prev_cell[(size_t)best] = from_cell;
        _armies.cell[(size_t)best] = target;
        _armies.moved_day[(size_t)best] = digest.day;
        _armies.path_len[(size_t)best] = 0;
        _armies.path_cursor[(size_t)best] = 0;
        if (_armies.stance[(size_t)best] == MILITARY_STANCE_EMBARKED) _armies.stance[(size_t)best] = MILITARY_STANCE_HOLD;
        index_insert(best, target);
        _corps_contact_armies_today.push_back(army_handle(best));
    }

    // Credit front occupation score (never battle score!).
    if (const MilitaryWar *w = find_war_const(front.war)) {
        const int side = (victor_slot == w->attacker_slot) ? 0 : 1;
        const int32_t delta = side == 0 ? kFrontCaptureScoreQ16 : -kFrontCaptureScoreQ16;
        front.score_occupation_q16 = clamp_q16_i32((int64_t)front.score_occupation_q16 + delta,
            -60 * MILITARY_Q16, 60 * MILITARY_Q16);
        front.cells_captured[side] += 1;
        front.control_today += (side == 0 ? 1 : -1);
    }
    refresh_contact_neighborhood(target);
    if (from_cell >= 0) refresh_contact_neighborhood(from_cell);
    if (previous >= 0) {
        emit_war_devastation(front.war, target, victor_slot, previous, 3, column,
                             capture_siege_q16, mix_key(front.id, uint64_t(target)), digest, out);
    }
    return true;
}

void MilitaryCore::run_front_skirmishes(const MilitaryWorldDigest &digest, std::vector<MilitaryIntent> &out) {
    if (_fronts.empty()) return;
    // Freeze all exposures before casualties. Each shared bank has a single
    // partition across all wars. Movement and control transfers commit last.
    _front_plans.resize(_fronts.size());
    for (size_t i = 0; i < _fronts.size(); ++i) {
        const auto &line = _fronts[i];
        const auto *w = find_war_const(line.war);
        if (w && w->active && line.last_contact == digest.day && !line.edges.empty())
            measure_front(_front_plans[i],line,*w,digest,line.orders,nullptr,0);
    }
    bool captured_any = false;
    for (auto &front : _fronts) {
        if (front.last_contact != digest.day || front.edges.empty()) continue;
        MilitaryWar *war = find_war(front.war);
        if (!war || !war->active) continue;
        if (front.days_since_battle < 9999) ++front.days_since_battle;

        const int32_t slots[2] = {war->attacker_slot, war->defender_slot};
        auto &plan = _front_plans[size_t(&front - _fronts.data())];
        const auto &clash = plan.sum;
        const auto &total_force = clash.total;
        const auto &pushing = clash.pushing;
        const auto &best_target = clash.best_target;
        const auto &field_heads = clash.field_heads;
        for (int s : {0, 1}) front.focus_target_cell[s] = best_target[s];

        // Neither side actively pushing (both holding or empty) -> stalemate.
        if (!pushing[0] && !pushing[1]) {
            front.daily_push_delta_q16 = 0;
            if (front.push_q16 > 32768) front.push_q16 = std::max(32768, front.push_q16 - kFrontHoldDriftQ16);
            else if (front.push_q16 < 32768) front.push_q16 = std::min(32768, front.push_q16 + kFrontHoldDriftQ16);
            front.battle_meter_q16 = std::max(0, front.battle_meter_q16 - 1092);
            front.posture = front.days_since_battle <= 2 ? MilitaryFront::POSTURE_BATTLE
                : (field_heads[0] == 0 && field_heads[1] == 0 ? MilitaryFront::POSTURE_UNCOVERED
                                                              : MilitaryFront::POSTURE_STALEMATE);
            continue;
        }

        const int32_t width_cell = clash.battle_cell;
        const int64_t s0 = clash.strength[0], s1 = clash.strength[1];
        const int64_t denom = std::max<int64_t>(add_strength(s0,s1), 1);

        const int64_t noise = 58982 + (int64_t)rng_q16(_seed, mix_key(front.id, 0x534b4952ull), digest.day) * 13107 / 65536;
        int64_t delta = mul_q(mul_div(kFrontBaseSkirmishDeltaQ16, s0 - s1, denom), noise);
        if (pushing[0] && !pushing[1] && s0 > s1 && total_force[1].heads() == 0 &&
            clash.local_def[1] == 0 && delta < kFrontMinUnopposedDeltaQ16)
            delta = kFrontMinUnopposedDeltaQ16;
        if (pushing[1] && !pushing[0] && s1 > s0 && total_force[0].heads() == 0 &&
            clash.local_def[0] == 0 && delta > -kFrontMinUnopposedDeltaQ16)
            delta = -kFrontMinUnopposedDeltaQ16;

        // A holding side cannot push past 50/50 into enemy territory.
        int32_t next_push = clamp_q16_i32((int64_t)front.push_q16 + delta, 0, MILITARY_Q16);
        if (!pushing[0] && front.push_q16 <= 32768 && next_push > 32768) next_push = 32768;
        if (!pushing[1] && front.push_q16 >= 32768 && next_push < 32768) next_push = 32768;
        front.daily_push_delta_q16 = next_push - front.push_q16;
        front.push_q16 = next_push;

        // Helper to apply casualties to a side's armies and record on front + war.
        auto apply_side_loss = [&](int s, int64_t want_loss) -> int64_t {
            if (want_loss <= 0) return 0;
            int64_t actual = 0;
            const size_t first = out.size();
            int64_t available = 0;
            for (const auto &src : plan.sources[s]) available += src.exposed;
            int64_t prefix = 0;
            for (auto &src : plan.sources[s]) {
                const auto take = front_share(std::min(want_loss,available),prefix,src.exposed,available);
                prefix += src.exposed;
                if (!take) continue;
                src.exposed -= take;
                const int32_t a = src.army;
                const auto before = _armies.cached_headcount[a];
                apply_casualties(take,a,src.cell,out);
                actual += before - _armies.cached_headcount[a];
            }
            if (actual > 0) {
                front.losses[s] += actual;
                record_campaign_losses(front.war, out, first);
            }
            return actual;
        };

        // Only opposing troops sharing an active approach exchange losses.
        const auto p0 = clash.battle_power[0], p1 = clash.battle_power[1];
        const auto contest = std::max<int64_t>(1,add_strength(p0,p1));
        // Daily skirmish casualties (light continuous attrition: ~0.25%/day * enemy pressure).
        const auto roll_heads = [&](int64_t heads, int64_t opp, int32_t country, uint64_t salt, int32_t rate_permille) -> int64_t {
            if (heads <= 0 || opp <= 0) return 0;
            const int64_t base = mul_div(heads, (int64_t)rate_permille * MILITARY_Q16, 10000);
            const int64_t exposed = mul_div(base, opp, contest);
            const int64_t q16 = mul_q(exposed, stat_q16(digest, country, MSTAT_CASUALTY));
            if (q16 <= 0) return 0;
            const auto r = rng_q16(_seed, mix_key(front.id, salt), digest.day);
            return std::min<int64_t>(heads, q16 / MILITARY_Q16 + (r < q16 % MILITARY_Q16));
        };
        apply_side_loss(0, roll_heads(clash.contested[0], p1, slots[0], 0x46534b30ull, 25));
        apply_side_loss(1, roll_heads(clash.contested[1], p0, slots[1], 0x46534b31ull, 25));
        // Daily skirmish devastation lands on the pushed defender target cell.
        bool front_pitched_battle = false;
        const int64_t front_heads = add_strength(clash.contested[0], clash.contested[1]);
        const auto emit_front_devastation = [&](uint8_t tier, int32_t cell) {
            if (cell < 0) return;
            const int32_t att_side = (pushing[0] && !pushing[1]) ? 0 : (pushing[1] && !pushing[0]) ? 1
                : (best_target[0] == cell ? 0 : 1);
            const int32_t att_slot = slots[att_side];
            const int32_t def_slot = slots[1 - att_side];
            const auto &arm = clash.total[att_side];
            const int32_t siege = arm.guns.heads > 0
                ? int32_t(clamp64(arm.guns.siege / arm.guns.heads, 0, MILITARY_Q16)) : 0;
            emit_war_devastation(front.war, cell, att_slot, def_slot, tier,
                                 front_heads, siege, mix_key(front.id, uint64_t(cell)), digest, out);
        };

        // Pitched battle buildup when both sides have real troops contesting.
        if (clash.battle_cell >= 0) {
            const int64_t minority = std::min(p0, p1);
            const int32_t intensity_q16 = (int32_t)mul_div(minority, MILITARY_Q16, contest);
            int32_t build = kFrontBattleBaseBuildQ16 + (int32_t)mul_div(kFrontBattleIntensityQ16, intensity_q16, MILITARY_Q16);
            if ((pushing[0] && front.orders[0] == 2) || (pushing[1] && front.orders[1] == 2))
                build += kFrontBattleAssaultBonusQ16;
            front.battle_meter_q16 = std::min(MILITARY_Q16, front.battle_meter_q16 + build);

            if (front.battle_meter_q16 >= MILITARY_Q16) {
                front.battle_meter_q16 = 0;
                const uint64_t bkey = mix_key(front.id, 0x42415454ull);
                const int32_t base_r = (int32_t)mul_div(p0, MILITARY_Q16, contest);
                const int32_t r_q16 = clamp_q16_i32((int64_t)base_r + gauss_q16(_seed, bkey, digest.day, kBattleSigmaQ16), 0, MILITARY_Q16);
                const int64_t span = kBattleMinDeltaQ16 + mul_div(kBattleSpanDeltaQ16, std::llabs((int64_t)r_q16 - 32768), 32768);
                const bool att_wins = r_q16 >= 32768;
                const int32_t b_delta = (int32_t)(att_wins ? span : -span);
                const int32_t b_score = (int32_t)(2 * MILITARY_Q16 + mul_div(6 * MILITARY_Q16, intensity_q16, MILITARY_Q16));
                const int32_t win_bp = 150 + (int32_t)(rng_q16(_seed, bkey ^ 0x11u, digest.day) % 151);
                const int32_t los_bp = 400 + (int32_t)(rng_q16(_seed, bkey ^ 0x22u, digest.day) % 401);
                const auto battle_loss = [&](int side, int64_t heads, int bp) {
                    const auto q = mul_div(heads,int64_t(bp) * MILITARY_Q16,10000);
                    const auto roll = rng_q16(_seed,mix_key(bkey,0x4c4f5353ull + side),digest.day);
                    return apply_side_loss(side,q / MILITARY_Q16 + (roll < q % MILITARY_Q16));
                };
                const int64_t loss0 = battle_loss(0,clash.contested[0],att_wins ? win_bp : los_bp);
                const int64_t loss1 = battle_loss(1,clash.contested[1],att_wins ? los_bp : win_bp);

                front.push_q16 = clamp_q16_i32((int64_t)front.push_q16 + b_delta, 0, MILITARY_Q16);
                front.days_since_battle = 0;
                front.last_battle_cell = width_cell;
                front.last_battle_winner = att_wins ? slots[0] : slots[1];
                front.last_battle_delta_q16 = b_delta;
                front.last_battle_losses[0] = loss0;
                front.last_battle_losses[1] = loss1;

                const int32_t signed_score = att_wins ? b_score : -b_score;
                front.score_battle_q16 = clamp_q16_i32((int64_t)front.score_battle_q16 + signed_score,
                    -40 * MILITARY_Q16, 40 * MILITARY_Q16);
                record_battle(digest.day, width_cell, front.war,
                    att_wins ? slots[0] : slots[1], att_wins ? slots[1] : slots[0],
                    att_wins ? loss0 : loss1, att_wins ? loss1 : loss0, b_score);
                if (_battle_log.size() > 0 && _event_counter_control < kEventCapControl) {
                    MilitaryEvent event;
                    event.day = digest.day;
                    event.type = MILITARY_EVENT_BATTLE_RESOLVED;
                    event.war_id = front.war;
                    event.payload_schema = 21;
                    event.cell = width_cell;
                    event.i0 = (uint64_t)(uint32_t)(att_wins ? slots[0] : slots[1]);
                    event.i1 = (uint64_t)(uint32_t)(att_wins ? slots[1] : slots[0]);
                    event.i2 = (uint64_t)(uint32_t)front.push_q16;
                    event.i3 = 0;
                    event.value = att_wins ? loss1 : loss0;
                    push_event(event);
                }
                front_pitched_battle = true;
                emit_front_devastation(2, width_cell);
            }
        }
        if (!front_pitched_battle && front_heads > 0) {
            const int32_t skim_cell = clash.battle_cell >= 0 ? clash.battle_cell
                : (pushing[0] && best_target[0] >= 0 ? best_target[0] : best_target[1]);
            emit_front_devastation(1, skim_cell);
        }

    }
    for (size_t i = 0; i < _fronts.size(); ++i) {
        auto &front = _fronts[i];
        const auto *war = find_war_const(front.war);
        if (!war || !war->active || front.last_contact != digest.day || front.edges.empty()) continue;
        const auto &clash = _front_plans[i].sum;
        if (!clash.pushing[0] && !clash.pushing[1]) continue;
        if (front.push_q16 >= MILITARY_Q16 || front.push_q16 <= 0) {
            const int side = front.push_q16 >= MILITARY_Q16 ? 0 : 1;
            const int slots[] = {war->attacker_slot,war->defender_slot};
            const auto target = clash.best_target[side], from = clash.best_from[side];
            int32_t momentum = 0;
            // Retain progress if a different front took this cell or the
            // assault has no surviving force here. No remote captures.
            const auto origin = from < 0 ? -1 : effective_controller(*this,digest,from);
            if (target >= 0 && from >= 0 && (origin < 0 || origin == slots[side]) && clash.best_margin[side] > 0 &&
                effective_controller(*this,digest,target) == slots[1-side] &&
                capture_front_target(front,slots[side],from,target,digest,out,momentum)) {
                front.push_q16 = 32768 + (side ? -momentum : momentum);
                captured_any = true;
            }
        }

        // Derive front posture for UI & map.
        if (front.days_since_battle <= 2) front.posture = MilitaryFront::POSTURE_BATTLE;
        else if (front.push_q16 >= 39321 || front.daily_push_delta_q16 >= 655) front.posture = MilitaryFront::POSTURE_PUSHING_ATTACKER;
        else if (front.push_q16 <= 26214 || front.daily_push_delta_q16 <= -655) front.posture = MilitaryFront::POSTURE_PUSHING_DEFENDER;
        else front.posture = MilitaryFront::POSTURE_STALEMATE;
    }

    // Re-sync continuous front edges immediately after any hex push so the front
    // stays seamless and never flickers for a single day.
    if (captured_any) sync_fronts(digest, true);
}

void MilitaryCore::rollup_war_scores(const MilitaryWorldDigest &digest) {
    (void)digest;
    for (MilitaryWar &war : _wars) {
        if (!war.active) continue;
        int64_t battle_sum = war.archived_battle_q16;
        int64_t occ_sum = (int64_t)war.archived_occupation_q16 + war.global_occupation_q16;
        for (const auto &f : _fronts) {
            if (f.war != war.id) continue;
            battle_sum += f.score_battle_q16;
            occ_sum += f.score_occupation_q16;
        }
        const int64_t force_total = country_soldiers(war.attacker_slot) + country_soldiers(war.defender_slot);
        war.casualty_baseline = std::max<int64_t>(200, force_total / 5);
        war.score_battle_q16 = clamp_q16_i32(battle_sum, -40 * MILITARY_Q16, 40 * MILITARY_Q16);
        war.score_occupation_q16 = clamp_q16_i32(occ_sum, -60 * MILITARY_Q16, 60 * MILITARY_Q16);
    }
}
