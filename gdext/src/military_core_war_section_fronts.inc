namespace {
struct WarOccupationTotals {
    bool participant = false;
    int32_t owned_cells = 0;
    int32_t lost_cells = 0;
    int64_t value = 0;
    int64_t lost = 0;
    bool fully_occupied() const { return owned_cells > 0 && lost_cells >= owned_cells; }
};

void track_full_occupation(MilitaryWar &war, int64_t day,
                           const WarOccupationTotals &a, const WarOccupationTotals &b) {
    // True full occupation: every owned cell is held by another controller.
    // Preserve the first day full occupation started so duration bonus accrues.
    if (a.fully_occupied()) {
        if (war.fully_occupied_since_a < 0) war.fully_occupied_since_a = day;
    } else {
        war.fully_occupied_since_a = -1;
    }
    if (b.fully_occupied()) {
        if (war.fully_occupied_since_b < 0) war.fully_occupied_since_b = day;
    } else {
        war.fully_occupied_since_b = -1;
    }
}

void update_war_score(MilitaryWar &war,
                      const WarOccupationTotals &a, const WarOccupationTotals &b) {
    // Whole-war territorial occupation share (max +-30 pts) combined with
    // per-front occupation scores in rollup_war_scores (total capped +-60).
    const int64_t a_value = a.value;
    const int64_t a_lost = a.lost;
    const int64_t b_value = war.attacker_slot == war.defender_slot ? 0 : b.value;
    const int64_t b_lost = war.attacker_slot == war.defender_slot ? 0 : b.lost;
    const int64_t total = std::max<int64_t>(a_value + b_value, 1);
    war.global_occupation_q16 = (int32_t)clamp64(
        mul_div((int64_t)war.global_occupation_q16 + mul_div(b_lost - a_lost, 30 * MILITARY_Q16, total),
                MILITARY_Q16, 2 * MILITARY_Q16),
        -30 * MILITARY_Q16, 30 * MILITARY_Q16);
}
} // namespace

// ================================================================ front

namespace {
void index_front_positions(MilitaryCore &core) {
    for (size_t i = 0; i < core._front_edges.size(); ++i) {
        ++core._report.front_position_rows;
        const uint32_t key = core._front_edges[i];
        if ((size_t)key >= core._front_edge_pos.size()) continue;
        int32_t &position = core._front_edge_pos[(size_t)key];
        position = position == -1 ? (int32_t)i : -2;
    }
}

void remove_front_edge(MilitaryCore &core, int32_t key) {
    ++core._report.front_position_lookups;
    const int32_t position = core._front_edge_pos[(size_t)key];
    if (position == -1) return;
    if (position >= 0 && (size_t)position < core._front_edges.size() &&
        core._front_edges[(size_t)position] == (uint32_t)key) {
        const uint32_t moved = core._front_edges.back();
        core._front_edges[(size_t)position] = moved;
        core._front_edges.pop_back();
        if ((size_t)moved < core._front_edge_pos.size() && core._front_edge_pos[(size_t)moved] >= 0)
            core._front_edge_pos[(size_t)moved] = position;
        core._front_edge_pos[(size_t)key] = -1;
        return;
    }
    // Runtime additions are unique and PKMI does not contain front vectors.
    // Still preserve the old first-match swap/pop if derived input has repeats.
    for (size_t i = 0; i < core._front_edges.size(); ++i) {
        ++core._report.front_removal_fallback_rows;
        if (core._front_edges[i] != (uint32_t)key) continue;
        core._front_edges[i] = core._front_edges.back();
        core._front_edges.pop_back();
        break;
    }
    std::fill(core._front_edge_pos.begin(), core._front_edge_pos.end(), -1);
    index_front_positions(core);
}
} // namespace

const MilitaryWar *MilitaryCore::engagement_contact_war(uint32_t key, bool undirected) const {
    if (_engagements.empty() || key >= _terrain.neighbors.size()) return nullptr;
    const int32_t from = int32_t(key / 6);
    const int32_t to = _terrain.neighbors[key];
    if (to < 0 || size_t(from) >= _cell_head.size() || size_t(to) >= _cell_head.size()) return nullptr;
    const int32_t a = std::min(from, to), b = std::max(from, to);
    auto probe_cell = [&](int32_t cell) -> const MilitaryWar * {
        for (int32_t slot = _cell_head[(size_t)cell]; slot >= 0; slot = _armies.next_in_cell[(size_t)slot]) {
            const int32_t idx = _armies.engagement[(size_t)slot];
            if (idx < 0 || (size_t)idx >= _engagements.size()) continue;
            const auto &e = _engagements[(size_t)idx];
            if (!e.active || e.war_id < 0 || e.cell_a != a || e.cell_b != b) continue;
            const auto *war = find_war_const(e.war_id);
            if (!war || !war->active || !army_live(_armies, e.attacker_slot)) continue;
            if (undirected) return war;
            const int32_t eng_att = _armies.owner_slot[(size_t)e.attacker_slot];
            if (eng_att != war->attacker_slot && eng_att != war->defender_slot) continue;
            const int32_t att_cell = eng_att == war->attacker_slot
                ? e.attacker_side_cell
                : (e.attacker_side_cell == e.cell_a ? e.cell_b : e.cell_a);
            const int32_t def_cell = att_cell == e.cell_a ? e.cell_b : e.cell_a;
            if (from == att_cell && to == def_cell) return war;
        }
        return nullptr;
    };
    if (const auto *w = probe_cell(from)) return w;
    return probe_cell(to);
}

bool MilitaryCore::has_active_engagement_by(int32_t from_cell, int32_t to_cell, int32_t attacker_country) const {
    if (_engagements.empty() || from_cell < 0 || to_cell < 0 || attacker_country < 0 ||
        size_t(from_cell) >= _cell_head.size()) return false;
    const int32_t a = std::min(from_cell, to_cell), b = std::max(from_cell, to_cell);
    for (int32_t slot = _cell_head[(size_t)from_cell]; slot >= 0; slot = _armies.next_in_cell[(size_t)slot]) {
        if (!_armies.active[(size_t)slot] || _armies.owner_slot[(size_t)slot] != attacker_country) continue;
        const int32_t idx = _armies.engagement[(size_t)slot];
        if (idx < 0 || (size_t)idx >= _engagements.size()) continue;
        const auto &e = _engagements[(size_t)idx];
        if (e.active && e.cell_a == a && e.cell_b == b && e.attacker_side_cell == from_cell)
            return true;
    }
    return false;
}

const MilitaryWar *MilitaryCore::front_contact_war(uint32_t key, bool undirected) const {
    if (key >= _terrain.neighbors.size()) return nullptr;
    const int32_t from = int32_t(key / 6);
    const int32_t to = _terrain.neighbors[key];
    if (from < 0 || to < 0 || from >= _terrain.cell_count || to >= _terrain.cell_count) return nullptr;
    const bool from_water = (size_t)from < _terrain.is_water.size() && _terrain.is_water[(size_t)from] != 0;
    const bool to_water = (size_t)to < _terrain.is_water.size() && _terrain.is_water[(size_t)to] != 0;
    // Sea-to-sea never forms a front line; impassable land splits fronts.
    if (from_water && to_water) return nullptr;
    if (!from_water && !passable_for(from, -1, _last_digest)) return nullptr;
    if (!to_water && !passable_for(to, -1, _last_digest)) return nullptr;

    const int32_t left_ctrl = from_water ? -1 : effective_controller(*this, _last_digest, from);
    const int32_t right_ctrl = to_water ? -1 : effective_controller(*this, _last_digest, to);

    // Tier 1: Territory-to-territory contact (both passable land).
    if (left_ctrl >= 0 && right_ctrl >= 0 && left_ctrl != right_ctrl) {
        if (const auto *war = find_war_const(war_between(left_ctrl, right_ctrl))) {
            if (war->active) {
                if (undirected) return war;
                return left_ctrl == war->attacker_slot ? war : nullptr;
            }
        }
    }

    auto collect_armies = [&](int32_t cell, int32_t (&out)[8]) -> int {
        int n = 0;
        if (size_t(cell) >= _cell_head.size()) return 0;
        for (int32_t slot = _cell_head[(size_t)cell]; slot >= 0; slot = _armies.next_in_cell[(size_t)slot]) {
            if (!_armies.active[(size_t)slot] || _armies.cached_headcount[(size_t)slot] <= 0) continue;
            const int32_t owner = _armies.owner_slot[(size_t)slot];
            if (owner < 0) continue;
            bool dup = false;
            for (int i = 0; i < n; ++i) if (out[i] == owner) { dup = true; break; }
            if (!dup && n < 8) out[n++] = owner;
        }
        return n;
    };
    int32_t left_armies[8], right_armies[8];
    const int n_left = collect_armies(from, left_armies);
    const int n_right = collect_armies(to, right_armies);

    const MilitaryWar *best = nullptr;
    int32_t best_left = -1;
    auto consider = [&](int32_t a, int32_t b) {
        if (a < 0 || b < 0 || a == b) return;
        const auto *war = find_war_const(war_between(a, b));
        if (!war || !war->active) return;
        if (!best || war->id < best->id) {
            best = war;
            best_left = a;
        }
    };

    // Tier 2: Army-to-territory contact (includes embarked army touching enemy coast).
    if (right_ctrl >= 0) for (int i = 0; i < n_left; ++i) consider(left_armies[i], right_ctrl);
    if (left_ctrl >= 0) for (int j = 0; j < n_right; ++j) consider(left_ctrl, right_armies[j]);
    if (best) return (undirected || best_left == best->attacker_slot) ? best : nullptr;

    // Tier 3: Army-to-army contact (e.g. in unowned/third-party land or coastal landing).
    for (int i = 0; i < n_left; ++i)
        for (int j = 0; j < n_right; ++j)
            consider(left_armies[i], right_armies[j]);
    if (best) return (undirected || best_left == best->attacker_slot) ? best : nullptr;

    return engagement_contact_war(key, undirected);
}

void MilitaryCore::update_front_cells(const std::vector<int32_t> &touched_cells) {
    if (touched_cells.empty()) return;
    const int32_t cells = _terrain.cell_count;
    if (cells <= 0) return;
    const size_t edge_total = (size_t)cells * 6;
    if (_front_edge_set.size() < edge_total) _front_edge_set.assign(edge_total, 0);
    if (_front_edge_pos.size() != edge_total) {
        _front_edge_pos.assign(edge_total, -1);
        index_front_positions(*this);
    }
    const int32_t neighbor_total = (int32_t)_terrain.neighbors.size();
    bool changed = false;
    for (int32_t cell : touched_cells) {
        if (cell < 0 || cell >= cells) continue;
        if ((size_t)cell * 6 + 5 >= (size_t)neighbor_total) continue;
        for (int32_t dir = 0; dir < 6; ++dir) {
            const int32_t key = cell * 6 + dir;
            const bool front = front_contact_war((uint32_t)key, true) != nullptr;
            const uint8_t current = _front_edge_set[(size_t)key];
            if (front == (current != 0)) continue;
            _front_edge_set[(size_t)key] = front ? 1 : 0;
            changed = true;
            if (front) {
                int32_t &position = _front_edge_pos[(size_t)key];
                position = position == -1 ? (int32_t)_front_edges.size() : -2;
                _front_edges.push_back((uint32_t)key);
            } else {
                remove_front_edge(*this, key);
            }
            ++_report.front_edges_touched;
        }
    }
    if (changed) _front_revision += 1;
}

// ============================================================ controllers

void MilitaryCore::refresh_contact_neighborhood(int32_t cell) {
    std::vector<int32_t> touched{cell};
    for (size_t edge = size_t(cell) * 6; edge < size_t(cell + 1) * 6 && edge < _terrain.neighbors.size(); ++edge)
        if (_terrain.neighbors[edge] >= 0) touched.push_back(_terrain.neighbors[edge]);
    update_front_cells(touched);
}

void MilitaryCore::set_controller(int32_t cell, int32_t controller) {
    if (cell < 0 || cell >= _terrain.cell_count) return;
    if ((size_t)_cell_controller.size() < (size_t)_terrain.cell_count) {
        _cell_controller.assign((size_t)_terrain.cell_count, -1);
    }
    if (_cell_controller[(size_t)cell] == controller) return;
    _cell_controller[(size_t)cell] = controller;
    _control_revision += 1;
    // Supply connectivity is probed against the live controller map (design
    // 9.3), so pushing this cell's dirty flag is enough to refresh it.
    if ((size_t)cell < _cell_owner_dirty.size()) _cell_owner_dirty[(size_t)cell] = 1;
    refresh_contact_neighborhood(cell);
}

void MilitaryCore::clear_controller(int32_t cell) {
    if (cell < 0 || cell >= _terrain.cell_count) return;
    if ((size_t)_cell_controller.size() < (size_t)_terrain.cell_count) {
        _cell_controller.assign((size_t)_terrain.cell_count, -1);
    }
    if (_cell_controller[(size_t)cell] < 0) return;
    _cell_controller[(size_t)cell] = -1;
    _control_revision += 1;
    if ((size_t)cell < _cell_owner_dirty.size()) _cell_owner_dirty[(size_t)cell] = 1;
    refresh_contact_neighborhood(cell);
}

void MilitaryCore::demobilize_annexed(int defeated, int receiver, const MilitaryWorldDigest &d) {
    const auto victim = country_handle_for_slot(defeated);
    const auto winner = country_handle_for_slot(receiver);
    if (!victim || !winner || defeated == receiver) return;
    MilitaryCorps home;
    home.country = winner;
    int destination = corps_rally(home, d);
    if (destination < 0) {
        const auto it = std::find(d.cell_owner_slot.begin(), d.cell_owner_slot.end(), receiver);
        if (it == d.cell_owner_slot.end()) return;
        destination = int(it - d.cell_owner_slot.begin());
    }
    const auto retire = [&](uint64_t lane, int64_t count) {
        if (count <= 0) return;
        MilitaryIntent in;
        in.kind = MILITARY_INTENT_ARMY_DISEMBARK;
        in.reserved = 1;
        in.country_a = winner;
        in.source_id = lane;
        in.cell = destination;
        in.count = count;
        _lane_intents.push_back(in);
    };
    for (auto &group : _corps) if (group.country == victim) {
        for (const auto &move : group.transfers)
            if (move.phase == MilitaryTransfer::TRAVELLING) retire(move.lane, move.heads);
    }
    for (size_t i = 0; i < _armies.active.size(); ++i) {
        if (!_armies.active[i] || _armies.owner_slot[i] != defeated) continue;
        retire(army_handle(int(i)), _armies.cached_headcount[i]);
        handover_army_stock(int(i), MILITARY_LOT_GARRISON, destination, receiver);
        destroy_army(int(i));
    }
    _corps.erase(std::remove_if(_corps.begin(), _corps.end(), [&](const auto &g) {
        return g.country == victim;
    }), _corps.end());
    _training.erase(std::remove_if(_training.begin(), _training.end(), [&](const auto &o) {
        return o.country_slot == defeated;
    }), _training.end());
    {
        std::vector<MilitaryStockRow> moved;
        size_t write = 0;
        for (size_t i = 0; i < _stocks.size(); ++i) {
            const auto &stock = _stocks[i];
            if (stock.country_slot == defeated) moved.push_back(stock);
            else {
                if (write != i) _stocks[write] = stock;
                ++write;
            }
        }
        if (!moved.empty()) {
            _stocks.resize(write);
            _stock_index_ok = false;
            for (const auto &stock : moved)
                stock_add(stock.holder_kind, stock.holder, receiver, stock.good, stock.qty);
        }
    }
}

// Resolve against committed borders. Never infer a handover from proposed terms.
void MilitaryCore::repatriate_corps(const MilitaryWorldDigest &digest) {
    // Retire the war task first. Successful repatriation clears the recall,
    // and another active war must keep its own corps in the field.
    release_war_corps();
    for (auto &war : _wars) {
        if (!war.repatriate || war.territory_pending) continue;
        war.repatriate = false;
        for (auto &group : _corps) {
            if (group.assigned_war || group.is_template || (group.country != war.attacker_handle && group.country != war.defender_handle)) continue;
            const auto owner = country_slot_for_handle(group.country);
            if (owner < 0) continue;
            for (const auto *members : {&group.armies, &group.incoming}) for (auto handle : *members) {
                int slot = -1;
                if (!resolve_army(handle, slot)) continue;
                auto &a = _armies;
                const int from = a.cell[slot];
                if (owner_of_cell(digest, from) == owner) continue;
                int home = -1, distance = INT32_MAX;
                for (int c = 0; c < _terrain.cell_count; ++c) {
                    if (owner_of_cell(digest, c) != owner || (controller_of(c) >= 0 && controller_of(c) != owner) ||
                        (size_t(c) < _terrain.is_water.size() && _terrain.is_water[c])) continue;
                    const int steps = cell_distance(from, c);
                    if (steps < distance) { home = c; distance = steps; }
                }
                if (home < 0) { war.repatriate = true; continue; }
                if (exploration_is_live_for_army(slot)) cancel_exploration_task(slot, MILITARY_EXPLORATION_RESULT_CANCELLED);
                if (a.engagement[slot] >= 0) set_army_engagement(slot, -1);
                index_remove(slot);
                a.cell[slot] = a.prev_cell[slot] = home;
                a.target_cell[slot] = a.next_cell[slot] = a.area_id[slot] = -1;
                a.moved_day[slot] = digest.day;
                a.path_len[slot] = a.path_cursor[slot] = 0;
                a.mission[slot] = MILITARY_MISSION_NONE;
                a.stance[slot] = MILITARY_STANCE_HOLD;
                index_insert(slot, home);
                refresh_contact_neighborhood(from);
                refresh_contact_neighborhood(home);
                group.front = group.opening = 0;
                group.recalling = false;
                group.activity = CORPS_IDLE;
            }
        }
    }
}

void MilitaryCore::on_cells_ceded_or_annexed(const std::vector<int32_t> &cells, int32_t new_owner) {
    for (int32_t cell : cells) {
        if (cell < 0 || cell >= _terrain.cell_count) continue;
        clear_controller(cell);   // occupation is void after a cession
        if (new_owner >= 0) {
            std::vector<MilitaryStockRow> moved;
            size_t write = 0;
            for (size_t i = 0; i < _stocks.size(); ++i) {
                const auto &stock = _stocks[i];
                if (stock.holder_kind == MILITARY_LOT_GARRISON &&
                    stock.holder == cell && stock.country_slot != new_owner) {
                    moved.push_back(stock);
                } else {
                    if (write != i) _stocks[write] = stock;
                    ++write;
                }
            }
            if (!moved.empty()) {
                _stocks.resize(write);
                _stock_index_ok = false;
                for (const auto &stock : moved)
                    stock_add(stock.holder_kind, stock.holder, new_owner, stock.good, stock.qty);
            }
        }

        // Supply connectivity follows the live owner/controller map (design
        // 9.3), so only the ceded cells themselves need a refresh.
        if ((size_t)cell < _cell_owner_dirty.size()) _cell_owner_dirty[(size_t)cell] = 1;
    }
}

// ================================================================ wars day

void MilitaryCore::run_wars(const MilitaryWorldDigest &digest, std::vector<MilitaryIntent> &out) {
    if (_last_digest.cell_owner_slot != digest.cell_owner_slot) _front_recompute = 1;
    _last_digest = digest;
    if (_country_annual_revenue.size() < digest.country_annual_revenue.size()) {
        _country_annual_revenue.resize(digest.country_annual_revenue.size(), 0);
    }
    for (size_t slot = 0; slot < digest.country_annual_revenue.size(); ++slot) {
        _country_annual_revenue[slot] = digest.country_annual_revenue[slot];
    }
    run_wars_prepared(digest, out);
}

void MilitaryCore::run_wars_prepared(const MilitaryWorldDigest &digest, std::vector<MilitaryIntent> &out) {
    _event_counter_control = 0;
    // Treaty batches queued by commands flush here, before the daily passes.
    if (!_war_intents.empty()) {
        out.insert(out.end(), _war_intents.begin(), _war_intents.end());
        _report.intents_emitted += (int32_t)_war_intents.size();
        _war_intents.clear();
    }
    // Scratch is rebuilt from today's owner, controller, tier and population
    // inputs. It survives neither a day boundary nor a restored world.
    static thread_local std::vector<WarOccupationTotals> totals;
    totals.assign(_policy_handle.size(), {});
    bool has_war = false;
    // Close wars whose participants no longer exist. This also validates both
    // indices before they may address the dense per-country scratch below:
    // country_handle_for_slot returns zero for negative/out-of-range slots.
    for (MilitaryWar &war : _wars) {
        if (!war.active) continue;
        if (country_handle_for_slot(war.attacker_slot) == 0 ||
            country_handle_for_slot(war.defender_slot) == 0) {
            _front_recompute = 1;
            war.finish(digest.day);
            continue;
        }
        totals[(size_t)war.attacker_slot].participant = true;
        totals[(size_t)war.defender_slot].participant = true;
        has_war = true;
    }
    // Clear any stale military occupation whose owner no longer exists,
    // matches the controller, or is no longer at war with the controller.
    for (int32_t cell = 0; cell < int32_t(_cell_controller.size()); ++cell) {
        const int32_t ctrl = _cell_controller[(size_t)cell];
        if (ctrl < 0) continue;
        const int32_t owner = owner_of_cell(digest, cell);
        if (owner < 0 || owner == ctrl || !at_war(owner, ctrl)) {
            clear_controller(cell);
        }
    }
    if (has_war) {
        // Every country's additions retain ascending cell order, matching the
        // former per-war scan, including the population's original units.
        for (int32_t cell = 0; cell < _terrain.cell_count; ++cell) {
            ++_report.war_cells_visited;
            const int32_t owner = owner_of_cell(digest, cell);
            if (owner < 0 || (size_t)owner >= totals.size()) continue;
            WarOccupationTotals &sum = totals[(size_t)owner];
            if (!sum.participant) continue;
            sum.owned_cells += 1;
            int64_t value = cell_value_q16(cell);
            if ((size_t)cell < digest.cell_population.size()) value += digest.cell_population[(size_t)cell];
            sum.value += value;
            if (effective_controller(*this, digest, cell) != owner) {
                sum.lost_cells += 1;
                sum.lost += value;
            }
        }
    }
    for (MilitaryWar &war : _wars) {
        if (!war.active) continue;
        const WarOccupationTotals &a = totals[(size_t)war.attacker_slot];
        const WarOccupationTotals &b = totals[(size_t)war.defender_slot];
        track_full_occupation(war, digest.day, a, b);
        update_war_score(war, a, b);
    }
    sync_fronts(digest, has_war);
    run_front_skirmishes(digest, out);
    rollup_war_scores(digest);
    // Expire old truce rows so the save stays small.
    _truces.erase(std::remove_if(_truces.begin(), _truces.end(),
                                 [&digest](const MilitaryTruce &t) { return t.until_day <= digest.day; }),
                  _truces.end());
}

void MilitaryCore::front_rebuild(const MilitaryWorldDigest &digest) {
    (void)digest;
    if (_front_edge_pos.size() != _front_edge_set.size())
        _front_edge_pos.assign(_front_edge_set.size(), -1);
    // The incremental set is already authoritative; only drop stale keys.
    size_t write = 0;
    for (size_t i = 0; i < _front_edges.size(); ++i) {
        const uint32_t key = _front_edges[i];
        if ((size_t)key < _front_edge_pos.size()) _front_edge_pos[(size_t)key] = -1;
        if ((size_t)key < _front_edge_set.size() && _front_edge_set[(size_t)key] != 0) {
            _front_edges[write++] = key;
        }
    }
    if (write != _front_edges.size()) {
        _front_edges.resize(write);
        _front_revision += 1;
    }
    std::sort(_front_edges.begin(), _front_edges.end());
    index_front_positions(*this);
}
