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
    int64_t riders = 0, column = 0;
    if (from_cell >= 0 && (size_t)from_cell < _cell_head.size()) {
        for (int32_t slot = _cell_head[(size_t)from_cell]; slot >= 0; slot = _armies.next_in_cell[(size_t)slot]) {
            if (!_armies.active[(size_t)slot] || _armies.owner_slot[(size_t)slot] != victor_slot ||
                _armies.cached_headcount[(size_t)slot] <= 0) continue;
            if (best < 0 || _armies.organization_q16[(size_t)slot] > _armies.organization_q16[(size_t)best] ||
                (_armies.organization_q16[(size_t)slot] == _armies.organization_q16[(size_t)best] &&
                 army_handle(slot) < army_handle(best))) best = slot;
            const int64_t mounted_q16 = gear_effect(slot).mobile_share_q16;
            military_for_each_lot(*this, (uint8_t)MILITARY_LOT_ARMY, slot, [&](int32_t i) {
                const int32_t unit = _lots.unit_type[(size_t)i];
                if (unit < 0 || (size_t)unit >= _catalog.units.size()) return;
                column += _lots.count[(size_t)i];
                if (_catalog.units[(size_t)unit].unit_class == MILITARY_CLASS_MOBILE) riders += _lots.count[(size_t)i];
                else riders += mil::mul_div(_lots.count[(size_t)i], mounted_q16, MILITARY_Q16);
            });
        }
    }
    momentum_out_q16 = column > 0 ? (int32_t)clamp64(mul_div(kFrontMomentumMaxQ16, riders, column), 0, kFrontMomentumMaxQ16) : 0;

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

    // Cancel training at captured cell.
    for (size_t t = 0; t < _training.size();) {
        if (_training[t].cell == target) {
            _training[t] = _training.back();
            _training.pop_back();
            continue;
        }
        ++t;
    }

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

    // Retreat or scatter previous owner's garrison.
    if (previous >= 0 && previous != victor_slot) {
        const int64_t garrison = garrison_heads_at(target, previous);
        if (garrison > 0) {
            const int32_t refuge = nearest_friendly_cell(target, previous, digest);
            if (refuge >= 0) {
                const int32_t army = create_army(previous, refuge);
                if (army >= 0) {
                    military_for_each_lot(*this, (uint8_t)MILITARY_LOT_GARRISON, target, [&](int32_t i) {
                        if (_lots.count[(size_t)i] <= 0 || _lots.country_slot[(size_t)i] != previous) return;
                        const int64_t move = _lots.count[(size_t)i];
                        const int32_t to = lot_find_or_create((uint8_t)MILITARY_LOT_ARMY, army, previous,
                            _lots.unit_type[(size_t)i], _lots.equip_quality_q8[(size_t)i],
                            _lots.kit_q16[(size_t)i], _lots.partial_equipment[(size_t)i]);
                        if (to < 0) return;
                        _lots.count[(size_t)to] += move;
                        _lots.count[(size_t)i] = 0;
                    });
                    _armies.organization_q16[(size_t)army] = clamp_q16_i32(
                        (int64_t)_armies.organization_q16[(size_t)army] - kOrgLossCaptureQ16, 0, MILITARY_Q16);
                    refresh_army_cache(army);
                    const size_t lane = _lane_intents.size();
                    emit_army_lane_intent(MILITARY_INTENT_ARMY_EMBARK, army, target, garrison);
                    out.insert(out.end(), _lane_intents.begin() + lane, _lane_intents.end());
                    _lane_intents.resize(lane);
                    refresh_contact_neighborhood(refuge);
                }
            } else {
                apply_garrison_casualties(mul_div(garrison, 4, 10), target, previous, out);
                for (int64_t left = garrison_heads_at(target, previous); left > 0;) {
                    const int64_t gone = lot_remove_casualties((uint8_t)MILITARY_LOT_GARRISON, target,
                        std::min(left, MILITARY_DISCHARGE_CHUNK));
                    if (gone <= 0) break;
                    MilitaryIntent row;
                    row.kind = MILITARY_INTENT_DISCHARGE;
                    row.cell = target;
                    row.country_a = country_handle_for_slot(previous);
                    row.count = gone;
                    row.source_id = military_discharge_source(target, previous, gone);
                    out.push_back(row);
                    left -= gone;
                }
            }
            transfer_garrison_owner(target, previous, victor_slot);
        }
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
    return true;
}

void MilitaryCore::run_front_skirmishes(const MilitaryWorldDigest &digest, std::vector<MilitaryIntent> &out) {
    if (_fronts.empty()) return;
    bool captured_any = false;
    for (auto &front : _fronts) {
        if (front.last_contact != digest.day || front.edges.empty()) continue;
        MilitaryWar *war = find_war(front.war);
        if (!war || !war->active) continue;
        if (front.days_since_battle < 9999) ++front.days_since_battle;

        const int32_t slots[2] = {war->attacker_slot, war->defender_slot};
        const MilitaryFrontClash clash = measure_front(front, *war, digest, front.orders, nullptr, 0);
        const auto &side_armies = clash.armies;
        const auto &total_force = clash.total;
        const auto &line0 = clash.line[0];
        const auto &line1 = clash.line[1];
        const auto &pushing = clash.pushing;
        const auto &best_from = clash.best_from;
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

        const int32_t width_cell = clash.width_cell;
        const int64_t s0 = clash.strength[0], s1 = clash.strength[1];
        const int64_t denom = std::max<int64_t>(s0 + s1, 1);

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

        // Helper to apply casualties to a side's armies/garrison and record on front + war.
        auto apply_side_loss = [&](int s, int64_t want_loss) -> int64_t {
            if (want_loss <= 0) return 0;
            int64_t actual = 0;
            const size_t first = out.size();
            if (!side_armies[s].empty()) {
                int64_t total_h = 0;
                for (int32_t a : side_armies[s]) total_h += _armies.cached_headcount[(size_t)a];
                if (total_h > 0) {
                    const int64_t cap = std::min(want_loss, total_h);
                    int64_t rem = cap;
                    for (size_t i = 0; i < side_armies[s].size() && rem > 0; ++i) {
                        const int32_t a = side_armies[s][i];
                        const int64_t h = _armies.cached_headcount[(size_t)a];
                        const int64_t take = (i + 1 == side_armies[s].size()) ? std::min(rem, h) : mul_div(h, cap, total_h);
                        if (take <= 0) continue;
                        const int64_t before = h;
                        apply_casualties(take, a, _armies.cell[(size_t)a], out);
                        const int64_t lost = before - _armies.cached_headcount[(size_t)a];
                        actual += lost;
                        rem -= lost;
                    }
                }
            } else if (best_target[1 - s] >= 0) {
                actual += apply_garrison_casualties(want_loss, best_target[1 - s], slots[s], out);
            }
            if (actual > 0) {
                front.losses[s] += actual;
                record_campaign_losses(front.war, out, first);
            }
            return actual;
        };

        // Daily skirmish casualties (light continuous attrition: ~0.25%/day * enemy pressure).
        const auto roll_heads = [&](int64_t heads, int64_t opp, int32_t country, uint64_t salt, int32_t rate_permille) -> int64_t {
            if (heads <= 0 || opp <= 0) return 0;
            const int64_t base = mul_div(heads, (int64_t)rate_permille * MILITARY_Q16, 10000);
            const int64_t exposed = mul_div(base, opp, denom);
            const int64_t q16 = mul_q(exposed, stat_q16(digest, country, MSTAT_CASUALTY));
            if (q16 <= 0) return 0;
            const auto r = rng_q16(_seed, mix_key(front.id, salt), digest.day);
            return std::min<int64_t>(heads, q16 / MILITARY_Q16 + (r < q16 % MILITARY_Q16));
        };
        apply_side_loss(0, roll_heads(line0.heads, s1, slots[0], 0x46534b30ull, 25));
        apply_side_loss(1, roll_heads(line1.heads, s0, slots[1], 0x46534b31ull, 25));

        // Pitched battle buildup when both sides have real troops contesting.
        if (total_force[0].heads() > 0 && total_force[1].heads() > 0) {
            const int64_t minority = std::min(s0, s1);
            const int32_t intensity_q16 = (int32_t)mul_div(minority, MILITARY_Q16, denom);
            int32_t build = kFrontBattleBaseBuildQ16 + (int32_t)mul_div(kFrontBattleIntensityQ16, intensity_q16, MILITARY_Q16);
            if ((pushing[0] && front.orders[0] == 2) || (pushing[1] && front.orders[1] == 2))
                build += kFrontBattleAssaultBonusQ16;
            front.battle_meter_q16 = std::min(MILITARY_Q16, front.battle_meter_q16 + build);

            if (front.battle_meter_q16 >= MILITARY_Q16) {
                front.battle_meter_q16 = 0;
                const uint64_t bkey = mix_key(front.id, 0x42415454ull);
                const int32_t base_r = (int32_t)mul_div(s0, MILITARY_Q16, denom);
                const int32_t r_q16 = clamp_q16_i32((int64_t)base_r + gauss_q16(_seed, bkey, digest.day, kBattleSigmaQ16), 0, MILITARY_Q16);
                const int64_t span = kBattleMinDeltaQ16 + mul_div(kBattleSpanDeltaQ16, std::llabs((int64_t)r_q16 - 32768), 32768);
                const bool att_wins = r_q16 >= 32768;
                const int32_t b_delta = (int32_t)(att_wins ? span : -span);
                const int32_t b_score = (int32_t)(2 * MILITARY_Q16 + mul_div(6 * MILITARY_Q16, intensity_q16, MILITARY_Q16));
                const int32_t win_bp = 150 + (int32_t)(rng_q16(_seed, bkey ^ 0x11u, digest.day) % 151);
                const int32_t los_bp = 400 + (int32_t)(rng_q16(_seed, bkey ^ 0x22u, digest.day) % 401);
                const int64_t loss0 = apply_side_loss(0, mul_div(line0.heads, att_wins ? win_bp : los_bp, 10000));
                const int64_t loss1 = apply_side_loss(1, mul_div(line1.heads, att_wins ? los_bp : win_bp, 10000));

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
            }
        }

        // Check 100/0 or 0/100 push -> capture target hex, preserve breakthrough momentum, keep front alive!
        if (front.push_q16 >= MILITARY_Q16 || front.push_q16 <= 0) {
            const int victor_side = front.push_q16 >= MILITARY_Q16 ? 0 : 1;
            const int32_t target = best_target[victor_side];
            int32_t momentum_q16 = 0;
            if (target >= 0 && capture_front_target(front, slots[victor_side], best_from[victor_side], target, digest, out, momentum_q16)) {
                front.push_q16 = 32768 + (victor_side == 0 ? momentum_q16 : -momentum_q16);
                captured_any = true;
            } else {
                front.push_q16 = 32768;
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
