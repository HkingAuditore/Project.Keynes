void MilitaryCore::run_area_missions(const MilitaryWorldDigest &digest) {
    if (_areas.empty()) return;
    // Visit only live assignments. Old area records must not consume time or
    // budget after disband, exploration, STOP or a replacement move.
    std::vector<std::pair<int32_t, int32_t>> members;
    for (int32_t slot = 0; slot < (int32_t)_armies.active.size(); ++slot) {
        if (!_armies.active[slot] || _armies.engagement[slot] >= 0) continue;
        const int32_t id = _armies.area_id[slot];
        if (id < 0 || (size_t)id >= _areas.size()) continue;
        if (corps_member(army_handle(slot)) || _armies.stance[slot] == MILITARY_STANCE_RETREAT ||
            _armies.stance[slot] == MILITARY_STANCE_EMBARKED) continue;
        const auto &area = _areas[id];
        if (!area.active || area.owner_slot < 0 || area.owner_slot != _armies.owner_slot[slot]) continue;
        members.emplace_back(id, slot);
    }
    std::sort(members.begin(), members.end(), [&](const auto &a, const auto &b) {
        const auto &x = _areas[a.first], &y = _areas[b.first];
        if (x.owner_slot != y.owner_slot) return x.owner_slot < y.owner_slot;
        if (x.last_eval_day != y.last_eval_day) return x.last_eval_day < y.last_eval_day;
        return a < b;
    });
    int32_t owner = -1, remaining = 0;
    std::vector<int32_t> slots;
    for (size_t i = 0; i < members.size();) {
        auto &area = _areas[members[i].first];
        if (area.owner_slot != owner) {
            owner = area.owner_slot;
            remaining = MILITARY_AREA_EVALS_PER_COUNTRY_DAY;
        }
        bool due = digest.day - area.last_eval_day >= 5;
        slots.clear();
        const auto id = members[i].first;
        while (i < members.size() && members[i].first == id) {
            const auto slot = members[i++].second;
            slots.push_back(slot);
            if (_armies.target_cell[slot] < 0) due = true;
        }
        if (!due || remaining == 0) continue;
        --remaining;
        area.last_eval_day = digest.day;
        ++_report.area_evals;
        evaluate_area(area, digest, slots);
    }
}

void MilitaryCore::evaluate_area(const MilitaryArea &area, const MilitaryWorldDigest &digest,
                                 std::vector<int32_t> &army_slots) {
    const int32_t owner = area.owner_slot;
    std::sort(army_slots.begin(), army_slots.end(), [this](int32_t a, int32_t b) {
        const int64_t sa = _armies.cached_attack_q16[(size_t)a] + _armies.cached_defense_q16[(size_t)a];
        const int64_t sb = _armies.cached_attack_q16[(size_t)b] + _armies.cached_defense_q16[(size_t)b];
        if (sa != sb) return sa > sb;
        return a < b;
    });
    static thread_local std::vector<std::pair<int32_t, int32_t>> reserved;
    reserved.clear();
    for (int32_t slot : army_slots) {
        const size_t s = (size_t)slot;
        const bool resting = _armies.organization_q16[s] < MILITARY_Q16 * 3 / 10;
        int32_t friendly = -1;
        int32_t nearest = INT32_MAX;
        int32_t best_cell = -1;
        int64_t best_score = 0;
        int32_t best_tier = 0;
        for (int32_t cell : area.cells) {
            if (cell < 0 || cell >= _terrain.cell_count) continue;
            const int32_t controller = effective_controller(*this, digest, cell);
            if (controller == owner) {
                const int32_t distance = cell_distance(_armies.cell[s], cell);
                if (distance < nearest) { nearest = distance; friendly = cell; }
                continue;
            }
            if (controller < 0 || resting) continue;
            if (!at_war(owner, controller)) continue;
            int32_t tier = 0;
            if ((size_t)cell < _terrain.settlement_tier.size()) {
                tier = _terrain.settlement_tier[(size_t)cell];
            }
            const int32_t distance = cell_distance(_armies.cell[s], cell);
            int64_t cell_value = 0;
            if ((size_t)cell < digest.cell_population.size()) {
                cell_value = digest.cell_population[(size_t)cell];
            }
            int64_t score = 0;
            if (tier >= 1) score += cell_value + 100;
            score -= (int64_t)distance * 200;
            for (const std::pair<int32_t, int32_t> &row : reserved) {
                if (row.first == cell) score -= 30 * row.second;
            }
            // Candidate A: an enemy army inside the area.
            for (int32_t other = _cell_head[(size_t)cell]; other >= 0;
                 other = _armies.next_in_cell[(size_t)other]) {
                if (!_armies.active[(size_t)other]) continue;
                if (!at_war(owner, _armies.owner_slot[(size_t)other])) continue;
                score += 150;
                if ((size_t)cell < _threat_stamp.size() && _threat_stamp[cell] == _stamp)
                    score += _threat[cell] / 1024;
                break;
            }
            if (best_cell < 0 || score > best_score) {
                best_cell = cell;
                best_score = score;
                best_tier = tier;
            }
        }
        const int32_t target = best_cell >= 0 ? best_cell : friendly;
        _armies.mission[s] = MILITARY_MISSION_AREA_CONTROL;
        std::vector<int32_t> path;
        if (target < 0 || !find_path(slot, target, digest, path)) {
            // Do not let an obsolete route execute under a different order.
            _armies.path_cursor[s] = _armies.path_len[s] = 0;
            _armies.target_cell[s] = -1;
            continue;
        }
        if (best_cell >= 0) reserved.push_back({best_cell, 1});
        _armies.target_cell[s] = target;
        _armies.stance[s] = best_cell < 0 ? MILITARY_STANCE_HOLD :
            (best_tier >= 2 ? MILITARY_STANCE_ASSAULT : MILITARY_STANCE_ADVANCE);
        assign_path(slot, path);
    }
}

void MilitaryCore::assign_path(int32_t army_slot, const std::vector<int32_t> &path) {
    if (!army_live(_armies, army_slot)) return;
    const size_t s = (size_t)army_slot;
    _armies.path_offset[s] = (int32_t)_path_cells.size();
    _armies.path_len[s] = (int32_t)path.size();
    _armies.path_cursor[s] = 0;
    _path_cells.insert(_path_cells.end(), path.begin(), path.end());
    if (_armies.area_id[s] < 0) _armies.mission[s] = MILITARY_MISSION_MOVE;
}
