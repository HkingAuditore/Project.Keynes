// A field order addresses the corps body. Only an explicit split allocates a second body.
namespace {
template<class Rows>
auto field_group(Rows &rows, uint64_t id) {
    return std::lower_bound(rows.begin(), rows.end(), id,
        [](const auto &group, uint64_t key) { return group.id < key; });
}

std::vector<int32_t> quota_pairs(const std::map<int32_t, int64_t> &counts) {
    std::vector<int32_t> pairs;
    for (auto [unit, heads] : counts) {
        if (heads <= 0) continue;
        pairs.push_back(unit);
        pairs.push_back(int32_t(heads));
    }
    return pairs;
}
}

const char *MilitaryCore::field_order_error(const MilitaryCommand &cmd) const {
    if (!cmd.other || cmd.army || !cmd.ints.empty() || !cmd.longs.empty() || !cmd.cells.empty()) return "corps_bad_order";
    const auto owner = country_slot_for_handle(cmd.country);
    if (owner < 0) return "command_unknown_country";
    const bool explore = cmd.op == MCMD_CORPS_EXPLORE;
    const bool split = cmd.op == MCMD_CORPS_SPLIT;
    if (explore && cmd.count != 0) return "corps_bad_order";
    const bool merge = cmd.op == MCMD_CORPS_MERGE;
    if ((cmd.op == MCMD_CORPS_MOVE || cmd.op == MCMD_CORPS_EXPLORE) &&
        (cmd.cell < 0 || cmd.cell >= _terrain.cell_count)) return "command_bad_cell";
    if (cmd.op == MCMD_CORPS_EXPLORE && (cmd.radius < 1 || cmd.radius > MILITARY_MAX_AREA_RADIUS))
        return "command_bad_exploration_radius";
    if (merge && (cmd.count <= 0 || uint64_t(cmd.count) == cmd.other)) return "corps_bad_order";
    if (cmd.op == MCMD_CORPS_SPLIT && (_next_corps_id >= INT64_MAX || _corps.size() >= 65536))
        return "corps_capacity_full";
    int32_t cell = -1;
    std::map<int32_t, int64_t> quotas;
    for (int side = 0; side < (merge ? 2 : 1); ++side) {
        const auto id = side ? uint64_t(cmd.count) : cmd.other;
        auto group = field_group(_corps, id);
        if (group == _corps.end() || group->id != id || group->country != cmd.country || group->is_template)
            return "corps_unknown";
        if (group->assigned_war || group->front || group->opening) return "front_command_required";
        if (group->closing || group->recalling || group->armies.empty() || !group->returns.empty() ||
            ((merge || split) && (!group->incoming.empty() || !group->transfers.empty()))) return "corps_busy";
        if (group->armies.size() != 1) return "corps_scattered";
        if (merge || split) {
            for (size_t i = 0; i < group->quotas.size(); i += 2)
                if ((quotas[group->quotas[i]] += group->quotas[i+1]) > INT32_MAX) return "corps_bad_quotas";
        }
        int64_t total = 0;
        for (auto handle : group->armies) {
            int32_t s = -1;
            if (!resolve_army(handle, s) || _armies.owner_slot[s] != owner || ((split || merge) && army_lane_pending(s)) ||
                _armies.engagement[s] >= 0 || _armies.stance[s] == MILITARY_STANCE_RETREAT) return "corps_busy";
            if (cell < 0) cell = _armies.cell[s];
            if ((split || explore || merge) && cell != _armies.cell[s]) return "corps_scattered";
            if ((split || explore || merge) && (_armies.mission[s] != MILITARY_MISSION_NONE || exploration_is_live_for_army(s))) return "corps_busy";
            total += _armies.cached_headcount[s];
            if (cmd.op == MCMD_CORPS_SPLIT) {
                military_for_each_lot(*this, MILITARY_LOT_ARMY, s, [&](int32_t lot) {
                    quotas[_lots.unit_type[lot]] -= _lots.count[lot];
                });
            }
        }
        if (merge) {
            for (auto handle : group->armies) {
                int32_t s = -1;
                if (!resolve_army(handle, s)) continue;
                military_for_each_lot(*this, MILITARY_LOT_ARMY, s, [&](int32_t lot) { quotas[_lots.unit_type[lot]] += 0; });
            }
            if (quotas.size() > 1) return "corps_mixed_service";
        }
        if (split && (cmd.count <= 0 || cmd.count >= total)) return "corps_keep_one";
        if (cmd.op == MCMD_CORPS_SPLIT)
            for (auto [unit, left] : quotas) if (left < 0) return "corps_busy";
    }
    return nullptr;
}

void MilitaryCore::absorb_corps_body(int32_t body, int32_t source) {
    const auto here = _armies.cached_headcount[body];
    const auto added = _armies.cached_headcount[source];
    if (here + added > 0) {
        for (auto *column : {&_armies.organization_q16, &_armies.morale_q16, &_armies.pay_ratio_q16,
                            &_armies.supply_ratio_q16, &_armies.ration_ratio_q16}) {
            (*column)[body] = int32_t((here * (*column)[body] + added * (*column)[source]) / (here + added));
        }
    }
    _armies.move_points_q16[body] = std::min(_armies.move_points_q16[body], _armies.move_points_q16[source]);
    transfer_army_to_army(*this, source, body, -1, added);
    emit_army_lane_intent(MILITARY_INTENT_ARMY_MERGE_LANES, body, _armies.cell[body], added, army_handle(source));
    handover_army_stock(source, MILITARY_LOT_ARMY, body, _armies.owner_slot[body]);
    destroy_army(source);
    refresh_army_cache(body);
}

void MilitaryCore::apply_field_order(const MilitaryCommand &cmd, int64_t day) {
    auto reject = [&](const char *reason) {
        static constexpr const char *names[] = {"military.corps.move", "military.corps.hold", "military.corps.stop",
            "military.corps.explore", "military.corps.split", "military.corps.merge"};
        if (cmd.value > 0) _player_command_rejections.push_back({names[cmd.op - MCMD_CORPS_MOVE], cmd.value, reason});
    };
    if (auto reason = field_order_error(cmd)) return reject(reason);
    auto group = field_group(_corps, cmd.other);
    const auto owner = country_slot_for_handle(cmd.country);
    int32_t body = -1;
    if (!resolve_army(group->armies.front(), body)) return reject("corps_busy");
    if (cmd.op == MCMD_CORPS_EXPLORE) {
        if (owner != _exploration_observer_slot) return reject("command_not_owner");
        MilitaryCommand task = cmd;
        task.cells = ring_cells(cmd.cell, cmd.radius);
        std::sort(task.cells.begin(), task.cells.end());
        if (!create_exploration_task(task, day, body, owner)) return reject("command_exploration_capacity_full");
        return;
    }
    if (cmd.op <= MCMD_CORPS_STOP) {
        std::vector<int32_t> path;
        if (cmd.op == MCMD_CORPS_MOVE && _armies.cell[body] != cmd.cell) {
            if (!find_path(body, cmd.cell, _last_digest, path, true))
                return reject("military_path_unreachable");
        }
        group->front = 0;
        group->recalling = false;
        cancel_exploration_task(body, MILITARY_EXPLORATION_RESULT_CANCELLED);
        _armies.area_id[body] = -1;
        _armies.path_len[body] = _armies.path_cursor[body] = 0;
        _armies.mission[body] = MILITARY_MISSION_NONE;
        _armies.target_cell[body] = -1;
        if (cmd.op == MCMD_CORPS_HOLD && _armies.stance[body] != MILITARY_STANCE_EMBARKED)
            _armies.stance[body] = MILITARY_STANCE_HOLD;
        if (!path.empty()) {
            assign_path(body, path);
            _armies.target_cell[body] = cmd.cell;
        }
        return;
    }
    std::map<int32_t, int64_t> quotas;
    for (size_t i = 0; i < group->quotas.size(); i += 2) quotas[group->quotas[i]] = group->quotas[i+1];
    if (cmd.op == MCMD_CORPS_MERGE) {
        auto source = field_group(_corps, cmd.count);
        // Gear shares follow the establishment they were set for.
        int64_t mine = 0, theirs = 0;
        std::map<int32_t, int64_t> mix;
        for (size_t i = 1; i < group->quotas.size(); i += 2) mine += group->quotas[i];
        for (size_t i = 1; i < source->quotas.size(); i += 2) theirs += source->quotas[i];
        for (size_t i = 0; i < group->mix.size(); i += 2) mix[group->mix[i]] += group->mix[i+1] * mine;
        for (size_t i = 0; i < source->mix.size(); i += 2) mix[source->mix[i]] += source->mix[i+1] * theirs;
        group->mix.clear();
        for (const auto &[gear, weighted] : mix) {
            const auto share = weighted / std::max<int64_t>(1, mine + theirs);
            if (share > 0) group->mix.insert(group->mix.end(), {gear, int32_t(share)});
        }
        for (size_t i = 0; i < source->quotas.size(); i += 2) quotas[source->quotas[i]] += source->quotas[i+1];
        group->quotas = quota_pairs(quotas);
        int32_t other = -1;
        resolve_army(source->armies.front(), other);
        absorb_corps_body(body, other);
        for (const auto &sample : source->history) {
            auto it = std::lower_bound(group->history.begin(), group->history.end(), sample.day,
                [](const auto &entry, int64_t date) { return entry.day < date; });
            if (it == group->history.end() || it->day != sample.day) group->history.insert(it, sample);
            else {
                MilitaryCampaignAccount::credit(it->joined, sample.joined);
                MilitaryCampaignAccount::credit(it->lost, sample.lost);
                MilitaryCampaignAccount::credit(it->payroll, sample.payroll);
            }
        }
        _corps.erase(source);
        return;
    }
    const auto cell = _armies.cell[body];
    const auto created = create_army(owner, cell);
    if (created < 0) return reject("corps_capacity_full");
    const auto original = _armies.cached_headcount[body];
    transfer_army_to_army(*this, body, created, -1, cmd.count);
    _armies.move_points_q16[created] = _armies.move_points_q16[body];
    _armies.stance[created] = _armies.stance[body];
    _armies.organization_q16[created] = _armies.organization_q16[body];
    _armies.morale_q16[created] = _armies.morale_q16[body];
    _armies.pay_ratio_q16[created] = _armies.pay_ratio_q16[body];
    _armies.supply_ratio_q16[created] = _armies.supply_ratio_q16[body];
    _armies.ration_ratio_q16[created] = _armies.ration_ratio_q16[body];
    const auto n = _stocks.size();
    for (size_t i = 0; i < n; ++i) {
        const auto stock = _stocks[i];
        if (stock.holder_kind != MILITARY_LOT_ARMY || stock.holder != body || stock.qty <= 0) continue;
        const auto qty = mil::mul_div(stock.qty, cmd.count, original);
        if (!qty) continue;
        stock_add(MILITARY_LOT_ARMY, body, owner, stock.good, -qty);
        stock_add(MILITARY_LOT_ARMY, created, owner, stock.good, qty);
    }
    emit_army_lane_intent(MILITARY_INTENT_ARMY_SPLIT_LANES, created, cell, cmd.count, army_handle(body));
    refresh_army_cache(body);
    refresh_army_cache(created);
    MilitaryCorps child;
    child.id = _next_corps_id++;
    child.country = cmd.country;
    child.rally_cell = group->rally_cell;
    child.priority = group->priority;
    child.mix = group->mix;
    std::map<int32_t, int64_t> assigned;
    child.armies.push_back(army_handle(created));
    military_for_each_lot(*this, MILITARY_LOT_ARMY, created, [&](int32_t lot) {
        assigned[_lots.unit_type[lot]] += _lots.count[lot];
        quotas[_lots.unit_type[lot]] -= _lots.count[lot];
    });
    group->quotas = quota_pairs(quotas);
    child.quotas = quota_pairs(assigned);
    _corps.push_back(std::move(child));
}

void MilitaryCore::apply_scout_order(const MilitaryCommand &cmd, int64_t day) {
    const auto country = country_slot_for_handle(cmd.country);
    if (const auto *reason = scout_error(cmd)) {
        static constexpr const char *names[] = {"military.scout.create", "military.army.explore",
            "military.army.stop", "military.army.station"};
        if (cmd.value > 0) _player_command_rejections.push_back({names[cmd.op - MCMD_SCOUT_CREATE], cmd.value, reason});
        return;
    }
    if (cmd.op == MCMD_SCOUT_CREATE) {
        const auto scout = military_embark_army(*this, country, cmd.cell, 1);
        if (scout >= 0) {
            _armies.scout[scout] = SCOUT_READY;
            if (cmd.value > 0) _report.orders.assignments.push_back({cmd.country, army_handle(scout), cmd.value});
        }
        else if (cmd.value > 0) _player_command_rejections.push_back({"military.scout.create", cmd.value, "command_no_local_garrison"});
        return;
    }
    if (cmd.op == MCMD_SCOUT_STATION) {
        int32_t slot = -1;
        if (!resolve_army(cmd.army, slot)) return;
        cancel_exploration_task(slot, MILITARY_EXPLORATION_RESULT_CANCELLED);
        _armies.scout[slot] = SCOUT_RETURN_PENDING;
        emit_army_lane_intent(MILITARY_INTENT_ARMY_DISEMBARK, slot, _armies.cell[slot], 1);
        return;
    }
    auto task = cmd;
    task.op = cmd.op == MCMD_SCOUT_EXPLORE ? MCMD_ARMY_EXPLORE : MCMD_ARMY_STOP;
    if (task.op == MCMD_ARMY_EXPLORE) task.cells = ring_cells(cmd.cell, cmd.radius);
    apply_command(task, day);
    return;
}
