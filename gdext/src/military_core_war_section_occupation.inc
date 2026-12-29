void MilitaryCore::capture_cell(int32_t index, const MilitaryWorldDigest &digest,
                                std::vector<MilitaryIntent> &out) {
    if ((size_t)index >= _engagements.size()) return;
    const MilitaryEngagement e = _engagements[(size_t)index];
    if (!army_live(_armies, e.attacker_slot)) {
        close_engagement(index);
        return;
    }
    const int32_t attacker = _armies.owner_slot[(size_t)e.attacker_slot];
    const int32_t from_cell = _armies.cell[(size_t)e.attacker_slot];
    const int32_t target = (from_cell == e.cell_a) ? e.cell_b : e.cell_a;
    if (target < 0 || target >= _terrain.cell_count) {
        close_engagement(index);
        return;
    }
    // Pick a living participant at the origin BEFORE changing control. The
    // nominal leader may have lost its last member in this day's replay.
    int32_t best = -1;
    if (from_cell == e.attacker_side_cell) {
        for (int slot = _cell_head[from_cell]; slot >= 0; slot = _armies.next_in_cell[slot]) {
            if (!_armies.active[slot] || _armies.owner_slot[slot] != attacker ||
                _armies.engagement[slot] != index || _armies.cached_headcount[slot] <= 0) continue;
            if (best < 0 || _armies.organization_q16[slot] > _armies.organization_q16[best] ||
                (_armies.organization_q16[slot] == _armies.organization_q16[best] &&
                 army_handle(slot) < army_handle(best))) best = slot;
        }
    }
    int64_t riders = 0, column = 0, siege_weighted = 0;
    for (int slot = _cell_head[from_cell]; slot >= 0; slot = _armies.next_in_cell[slot]) {
        if (!_armies.active[slot] || _armies.owner_slot[slot] != attacker || _armies.engagement[slot] != index) continue;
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
    const int32_t capture_siege_q16 = column > 0
        ? int32_t(clamp64(siege_weighted / column, 0, MILITARY_Q16)) : 0;
    const int32_t previous = effective_controller(*this, digest, target);
    if (best < 0 || previous == attacker) {
        close_engagement(index);
        return;
    }
    // Occupation changes Military control only. Sovereignty requires a signed treaty.
    MilitaryIntent control;
    control.kind = MILITARY_INTENT_CONTROL_OBSERVED;
    control.cell = target;
    control.country_a = country_handle_for_slot(previous >= 0 ? previous : attacker);
    control.country_b = country_handle_for_slot(attacker);
    control.source_id = e.war_id;
    out.push_back(control);
    ++_report.intents_emitted;
    set_controller(target, attacker);
    // The push built up against this cell is spent with it; it must not fall
    // through onto the next cell behind it.
    for (auto &front : _fronts) {
        if (front.focus_target_cell[0] != target && front.focus_target_cell[1] != target) continue;
        front.push_q16 = 32768;
        front.focus_target_cell[0] = front.focus_target_cell[1] = -1;
    }
    // Whoever held an opening from this cell has just lost it.
    auto gain = std::lower_bound(_breakthroughs.begin(), _breakthroughs.end(), target,
        [](const auto &row, int32_t cell) { return row.cell < cell; });
    if (gain != _breakthroughs.end() && gain->cell == target) gain = _breakthroughs.erase(gain);
    if (const auto bonus = (int32_t)mul_div(MilitaryBreakthrough::MAX_Q16, riders, std::max<int64_t>(1, column)))
        _breakthroughs.insert(gain, {target, country_handle_for_slot(attacker), bonus,
            digest.day + MilitaryBreakthrough::DAYS});
    ++_report.cells_captured;
    _ai_lost_ground.push_back(previous);
    if (_event_counter_control < kEventCapControl) {
        MilitaryEvent event;
        event.day = digest.day;
        event.type = MILITARY_EVENT_CELL_CONTROL_CHANGED;
        event.war_id = e.war_id;
        event.payload_schema = 22;
        event.cell = target;
        event.i0 = (uint64_t)(uint32_t)(attacker >= 0 ? attacker : 0);
        event.i1 = (uint64_t)(uint32_t)(previous >= 0 ? previous : 0);
        event.i2 = (uint64_t)(uint32_t)std::max(0, owner_of_cell(digest, target));
        event.i3 = (uint64_t)((size_t)target < _terrain.settlement_tier.size()
                                  ? _terrain.settlement_tier[(size_t)target]
                                  : 0);
        push_event(event);
        ++_event_counter_control;
    } else {
        ++_report.event_coalesced;
    }
    // Occupation suspends the local training queue until control returns.
    // Defender armies retreat or are annihilated (sec 11.6.2/3).
    std::vector<int32_t> defenders;
    for (int32_t other = _cell_head[(size_t)target]; other >= 0;
         other = _armies.next_in_cell[(size_t)other]) {
        if (!_armies.active[(size_t)other]) continue;
        if (_armies.owner_slot[(size_t)other] == attacker) continue;
        defenders.push_back(other);
    }
    for (int32_t other : defenders) {
        retreat_or_annihilate(other, target, attacker, digest, out);
    }
    index_remove(best);
    _armies.prev_cell[(size_t)best] = from_cell;
    _armies.cell[(size_t)best] = target;
    _armies.moved_day[(size_t)best] = digest.day;
    _armies.path_len[(size_t)best] = 0;
    _armies.path_cursor[(size_t)best] = 0;
    if (exploration_is_live_for_army(best)) {
        record_exploration_trail(best, _armies.owner_slot[(size_t)best], target);
        pause_exploration_for_battle(best);
    } else {
        _armies.mission[best] = _armies.area_id[best] >= 0 ? MILITARY_MISSION_AREA_CONTROL : MILITARY_MISSION_NONE;
    }
    index_insert(best, target);
    _corps_contact_armies_today.push_back(army_handle(best));
    int32_t capture_score = 6 * MILITARY_Q16;
    if (MilitaryWar *w = find_war(e.war_id)) {
        const int side = (attacker == w->attacker_slot) ? 0 : 1;
        capture_score = side == 0 ? (6 * MILITARY_Q16) : (-6 * MILITARY_Q16);
        // Credit occupation score to the matching front (or archived war ledger), never battle score.
        bool credited = false;
        for (auto &f : _fronts) {
            if (f.war != e.war_id) continue;
            if (!f.faces(side, target, _terrain.neighbors)) continue;
            f.score_occupation_q16 = clamp_q16_i32((int64_t)f.score_occupation_q16 + capture_score,
                -60 * MILITARY_Q16, 60 * MILITARY_Q16);
            f.cells_captured[side] += 1;
            credited = true;
            break;
        }
        if (!credited) {
            w->archived_occupation_q16 = clamp_q16_i32((int64_t)w->archived_occupation_q16 + capture_score,
                -60 * MILITARY_Q16, 60 * MILITARY_Q16);
        }
    }
    close_engagement(index);
    emit_war_devastation(e.war_id, target, attacker, previous, 3, column,
                         capture_siege_q16, edge_key(e.cell_a, e.cell_b), digest, out);
    update_front_cells({target, from_cell});
    (void)out;
}

void MilitaryCore::retreat_or_annihilate(int32_t army, int32_t from_cell, int32_t victor,
                                         const MilitaryWorldDigest &digest,
                                         std::vector<MilitaryIntent> &out) {
    if (!army_live(_armies, army)) return;
    const int32_t owner = _armies.owner_slot[(size_t)army];
    const int64_t heads = _armies.cached_headcount[(size_t)army];
    int32_t refuge = nearest_friendly_cell(from_cell, owner, digest);
    if (refuge < 0) {
        // Annihilated (sec 11.6.3): 40% dead, 60% routed with zero organisation.
        //
        // Army personnel lane (army-personnel contract §2.1): the formation's
        // people live in an Economy lane row, not in the home cell's soldier
        // cohort, so the lane must be released here or it keeps ghosts forever.
        // Debit the dead from the lane before returning only the survivors.
        const int64_t dead = mul_div(heads, 4, 10);
        emit_army_personnel_loss(army, from_cell, heads, dead, out);
        if (dead > 0) {
            lot_remove_casualties((uint8_t)MILITARY_LOT_ARMY, army, dead);
            _report.casualties_annihilation += dead;
        }
        // The survivors return directly to civilian life via the disembark receipt.
        // The victor seizes the supply stock of the annihilated formation.
        if (victor >= 0) {
            int32_t victor_army = -1;
            for (int32_t other = _cell_head[(size_t)from_cell]; other >= 0;
                 other = _armies.next_in_cell[(size_t)other]) {
                if (!_armies.active[(size_t)other]) continue;
                if (_armies.owner_slot[(size_t)other] != victor) continue;
                victor_army = other;
                break;
            }
            if (victor_army >= 0) handover_army_stock(army, MILITARY_LOT_ARMY, victor_army, victor);
            else handover_army_stock(army, MILITARY_LOT_GARRISON, from_cell, victor);
        }
        MilitaryEvent event;
        event.day = digest.day;
        event.type = MILITARY_EVENT_ARMY_DESTROYED;
        event.war_id = war_between(victor, owner);
        event.payload_schema = 21;
        event.cell = from_cell;
        event.i0 = (uint64_t)(uint32_t)(victor >= 0 ? victor : 0);
        event.i1 = (uint64_t)(uint32_t)(owner >= 0 ? owner : 0);
        event.value = heads;
        push_event(event);
        destroy_army(army);
        return;
    }
    // Retreat: organisation -25% (sec 11.6.2).
    index_remove(army);
    _armies.prev_cell[(size_t)army] = from_cell;
    _armies.cell[(size_t)army] = refuge;
    _armies.moved_day[(size_t)army] = digest.day;
    _armies.stance[(size_t)army] = (uint8_t)MILITARY_STANCE_RETREAT;
    _armies.path_len[(size_t)army] = 0;
    _armies.path_cursor[(size_t)army] = 0;
    if (exploration_is_live_for_army(army)) {
        record_exploration_trail(army, _armies.owner_slot[(size_t)army], refuge);
        pause_exploration_for_battle(army);
    } else {
        _armies.mission[army] = _armies.area_id[army] >= 0 ? MILITARY_MISSION_AREA_CONTROL : MILITARY_MISSION_NONE;
    }
    _armies.organization_q16[(size_t)army] = clamp_q16_i32(
        (int64_t)_armies.organization_q16[(size_t)army] - kOrgLossCaptureQ16, 0, MILITARY_Q16);
    index_insert(army, refuge);
    ++_report.armies_retreated;
}

int32_t MilitaryCore::nearest_friendly_cell(int32_t from, int32_t owner,
                                            const MilitaryWorldDigest &digest) const {
    if (from < 0 || owner < 0) return -1;
    static thread_local std::vector<int32_t> queue;
    static thread_local std::vector<uint32_t> stamp;
    const int32_t n = _terrain.cell_count;
    if ((int32_t)stamp.size() < n) stamp.assign((size_t)n, 0);
    static thread_local uint32_t generation = 0;
    generation += 1;
    if (generation == 0) {
        std::fill(stamp.begin(), stamp.end(), 0);
        generation = 1;
    }
    queue.clear();
    queue.push_back(from);
    stamp[(size_t)from] = generation;
    size_t head = 0;
    int32_t visited = 0;
    while (head < queue.size() && visited < kBfsExpansionCap) {
        const int32_t cell = queue[head++];
        ++visited;
        if (cell != from && effective_controller(*this, digest, cell) == owner) return cell;
        if ((size_t)cell * 6 + 5 >= _terrain.neighbors.size()) continue;
        for (int32_t dir = 0; dir < 6; ++dir) {
            const int32_t next = _terrain.neighbors[(size_t)(cell * 6 + dir)];
            if (next < 0 || stamp[(size_t)next] == generation) continue;
            if ((size_t)next < _terrain.is_water.size() && _terrain.is_water[(size_t)next]) continue;
            stamp[(size_t)next] = generation;
            queue.push_back(next);
        }
    }
    return -1;
}

int64_t MilitaryCore::garrison_heads_at(int32_t cell, int32_t country_slot) const {
    ++_report.garrison_queries;
    int64_t total = 0;
    auto add = [&](size_t i) {
        ++_report.garrison_lots_visited;
        if (!_lots.active[i]) return;
        if (_lots.location_kind[i] != (uint8_t)MILITARY_LOT_GARRISON) return;
        if (_lots.location[i] != cell) return;
        if (country_slot >= 0 && _lots.country_slot[i] != country_slot) return;
        total += _lots.count[i];
    };
    if (_lot_index_ok && _lot_garrison_lookup_complete &&
        _lot_next.size() == _lots.active.size() && cell >= 0 &&
        (size_t)cell < _lot_cell_head.size()) {
        for (int32_t row = _lot_cell_head[(size_t)cell]; row >= 0; row = _lot_next[(size_t)row]) {
            add((size_t)row);
        }
    } else {
        // Do not rebuild here: unlike other lot consumers this query never
        // changed saved continuation lists, including accepted incomplete ones.
        ++_report.garrison_scan_fallbacks;
        for (size_t i = 0; i < _lots.active.size(); ++i) add(i);
    }
    return total;
}

void MilitaryCore::emit_war_devastation(int32_t war_id, int32_t target_cell,
                                        int32_t attacker_slot, int32_t defender_slot,
                                        uint8_t tier, int64_t engaged_heads,
                                        int32_t siege_q16, uint64_t event_key,
                                        const MilitaryWorldDigest &digest,
                                        std::vector<MilitaryIntent> &out) {
    if (war_id < 0 || target_cell < 0 || target_cell >= _terrain.cell_count) return;
    if (attacker_slot < 0 || defender_slot < 0 || attacker_slot == defender_slot) return;
    if (tier < 1 || tier > 3) return;
    if (engaged_heads <= 0 && tier != 3) return;
    // Only devastate cells that still have buildings or non-zero population.
    const bool has_pop = size_t(target_cell) < digest.cell_population.size() &&
                         digest.cell_population[size_t(target_cell)] > 5;
    if (!has_pop && tier == 1) return;

    int32_t base_civil = 0, base_state = 0, base_pop = 0;
    int32_t cap_civil = 0, cap_state = 0, cap_pop = 0;
    switch (tier) {
        case 1: base_civil = 6;   base_state = 8;   base_pop = 3;   cap_civil = 10;   cap_state = 15;   cap_pop = 5;   break;
        case 2: base_civil = 150; base_state = 250; base_pop = 50;  cap_civil = 350;  cap_state = 500;  cap_pop = 120; break;
        case 3: base_civil = 550; base_state = 900; base_pop = 150; cap_civil = 1000; cap_state = 1600; cap_pop = 300; break;
        default: return;
    }

    const int64_t heads = std::max<int64_t>(0, engaged_heads);
    const int64_t scale_q16 = heads <= 1000
        ? (49152 + (heads * 16384) / 1000)
        : (65536 + (std::min<int64_t>(4000, heads - 1000) * 32768) / 4000);
    const int64_t siege = clamp64(siege_q16, 0, MILITARY_Q16);
    const int64_t civil_siege_q16 = MILITARY_Q16 + siege / 2;
    const int64_t state_siege_q16 = MILITARY_Q16 + siege;
    const int64_t pop_siege_q16 = MILITARY_Q16 + (siege * 3) / 10;

    const int64_t fort = std::max<int64_t>(MILITARY_Q16, fort_q16(*this, target_cell));
    const int64_t extra_fort = fort - MILITARY_Q16;
    const int64_t pop_fort_q16 = std::max<int64_t>(
        32768, mul_div(MILITARY_Q16, MILITARY_Q16, MILITARY_Q16 + extra_fort));
    const int64_t civil_fort_q16 = std::max<int64_t>(
        49152, mul_div(MILITARY_Q16, MILITARY_Q16, MILITARY_Q16 + extra_fort / 2));

    const auto finish_bp = [](int32_t base, int64_t scale, int64_t siege_mul,
                              int64_t fort_mul, int32_t cap) -> int32_t {
        int64_t v = mul_q(mul_q(mul_q(int64_t(base) * MILITARY_Q16, scale), siege_mul), fort_mul);
        v = (v + MILITARY_Q16 / 2) / MILITARY_Q16;
        return int32_t(clamp64(v, 0, cap));
    };
    const int32_t civil_bp = finish_bp(base_civil, scale_q16, civil_siege_q16, civil_fort_q16, cap_civil);
    const int32_t state_bp = finish_bp(base_state, scale_q16, state_siege_q16, MILITARY_Q16, cap_state);
    const int32_t pop_bp = finish_bp(base_pop, scale_q16, pop_siege_q16, pop_fort_q16, cap_pop);
    if (civil_bp <= 0 && state_bp <= 0 && pop_bp <= 0) return;

    MilitaryIntent intent;
    intent.kind = MILITARY_INTENT_WAR_DEVASTATION;
    intent.reserved = tier;
    intent.cell = target_cell;
    intent.country_a = country_handle_for_slot(attacker_slot);
    intent.country_b = country_handle_for_slot(defender_slot);
    intent.count = pack_war_devastation_bp(civil_bp, state_bp, pop_bp);
    uint64_t seed = mix_key(_seed, mix_key(event_key,
        uint64_t(std::max<int64_t>(0, digest.day)) ^ (uint64_t(tier) * 0x9e3779b97f4a7c15ull)));
    seed &= 0x7FFFFFFFFFFFFFFFull;
    if (seed == 0) seed = 1;
    intent.amount = int64_t(seed);
    intent.source_id = uint64_t(uint32_t(war_id));
    out.push_back(intent);
    ++_report.intents_emitted;
}
