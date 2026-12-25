// Display projection only. The public ribbon contains both participants, but
// assignments, quotas, readiness and orders belong to one observer. Never
// re-read the runtime while projecting an immutable MilitaryInspection.
static void publish_military_strategy(const MilitaryCore &core, int32_t slot, Dictionary &out) {
    const auto country = core.country_handle_for_slot(slot);
    if (!country) return;
    const auto &armies = core.armies();
    struct Coverage { int64_t heads = 0; int32_t groups = 0; };
    std::unordered_map<uint64_t, Coverage> coverage;
    std::unordered_map<uint64_t, std::vector<int32_t>> front_banks;
    const auto &neighbors = core.terrain().neighbors;
    for (const auto &line : core._fronts) {
        if (line.last_contact != core.last_day() || line.edges.empty()) continue;
        const auto *war = core.find_war_const(line.war);
        if (!war || !war->active || (war->attacker_slot != slot && war->defender_slot != slot)) continue;
        const int side = war->attacker_slot == slot ? 0 : 1;
        auto &banks = front_banks[line.id];
        banks.reserve(line.edges.size());
        for (auto key : line.edges) {
            const int32_t x = int32_t(key / 6), y = neighbors[key];
            banks.push_back(side ? y : x);
        }
        std::sort(banks.begin(), banks.end());
        banks.erase(std::unique(banks.begin(), banks.end()), banks.end());
    }
    PackedInt64Array ids, fronts, heads, quotas, members;
    PackedInt32Array cells, offsets, activity, supply, organization, morale;
    Dictionary routes_by_member, scouting_areas, scouting_targets;
    PackedStringArray names;
    PackedInt64Array member_heads;
    PackedInt32Array member_tasks;
    offsets.push_back(0);
    for (const auto &group : core._corps) {
        if (group.country != country || group.closing || group.is_template) continue;
        int64_t total = 0, arrived = 0, target = 0, strength = 0, provisions = 0, cohesion = 0, spirits = 0;
        int32_t anchor = -1;
        const auto bank_it = group.front && !group.recalling ? front_banks.find(group.front) : front_banks.end();
        for (size_t k = 1; k < group.quotas.size(); k += 2) target += group.quotas[k];
        for (auto handle : group.armies) {
            int32_t row = -1;
            if (!core.resolve_army(handle, row) || armies.owner_slot[row] != slot) continue;
            const int64_t count = armies.cached_headcount[row];
            if (count <= 0) continue;
            members.push_back(int64_t(handle));
            member_heads.push_back(count);
            const bool scouting = core.exploration_is_live_for_army(row);
            member_tasks.push_back(scouting ? int(MILITARY_MISSION_EXPLORE) : int(armies.mission[row]));
            spirits += count * armies.morale_q16[row];
            if (armies.path_cursor[row] < armies.path_len[row]) {
                PackedInt32Array path;
                for (int k = armies.path_cursor[row]; k < armies.path_len[row]; ++k) {
                    const auto offset = armies.path_offset[row] + k;
                    if (offset < 0 || size_t(offset) >= core._path_cells.size()) break;
                    path.push_back(core._path_cells[size_t(offset)]);
                }
                routes_by_member[int64_t(handle)] = path;
            }
            if (scouting) {
                const auto *task = core.exploration_task_for_army(row);
                if (task) {
                    PackedInt32Array area;
                    for (int k = 0; k < task->selected_count; ++k) area.push_back(task->selected_cells[size_t(k)]);
                    scouting_areas[int64_t(handle)] = area;
                    if (task->focus_index >= 0 && task->focus_index < task->selected_count)
                        scouting_targets[int64_t(handle)] = task->selected_cells[size_t(task->focus_index)];
                }
            }
            total += count;
            provisions += count * armies.supply_ratio_q16[row];
            cohesion += count * armies.organization_q16[row];
            const auto cell = armies.cell[row];
            if (bank_it != front_banks.end() &&
                std::binary_search(bank_it->second.begin(), bank_it->second.end(), cell)) {
                arrived += count;
            }
            if (count > strength || (count == strength && cell < anchor)) {
                anchor = cell;
                strength = count;
            }
        }
        if (group.front && !group.recalling) {
            auto &line = coverage[group.front];
            ++line.groups;
            line.heads += arrived;
        }
        String name;
        for (auto c : group.name) name += String::chr(c);
        names.push_back(name);
        ids.push_back(int64_t(group.id));
        fronts.push_back(int64_t(group.front));
        cells.push_back(anchor);
        heads.push_back(total);
        quotas.push_back(target);
        activity.push_back(int32_t(group.activity));
        supply.push_back(total ? int32_t(provisions / total) : -1);
        morale.push_back(total ? int32_t(spirits / total) : -1);
        organization.push_back(total ? int32_t(cohesion / total) : -1);
        offsets.push_back(int32_t(members.size()));
    }
    Dictionary groups;
    groups["id"] = ids;
    groups["name"] = names;
    groups["front"] = fronts;
    groups["cell"] = cells;
    groups["heads"] = heads;
    groups["target"] = quotas;
    groups["activity"] = activity;
    groups["supply_q16"] = supply;
    groups["organization_q16"] = organization;
    groups["offsets"] = offsets;
    groups["members"] = members;
    groups["member_heads"] = member_heads;
    groups["member_tasks"] = member_tasks;
    groups["morale_q16"] = morale;
    groups["routes"] = routes_by_member;
    groups["scouting_areas"] = scouting_areas;
    groups["scouting_targets"] = scouting_targets;
    PackedInt64Array line_ids, deployed, needs, gaps, daily, fulfilled;
    PackedInt32Array focus, staff_alert, supply_alert, verdicts;
    PackedInt32Array wars, edges, orders, objectives, assigned, push_q16, push_delta, postures, battle_meters;
    PackedInt32Array targets, days_min, days_max, battle_cells, battle_ages, battle_won, battle_ours, battle_enemy;
    for (const auto &line : core._fronts) {
        if (line.last_contact != core.last_day() || line.edges.empty()) continue;
        const auto *war = core.find_war_const(line.war);
        if (!war || !war->active || (war->attacker_slot != slot && war->defender_slot != slot)) continue;
        const int side = war->attacker_slot == slot ? 0 : 1;
        const int32_t sign = side == 0 ? 1 : -1;
        const auto &roster = coverage[line.id];
        line_ids.push_back(int64_t(line.id));
        wars.push_back(line.war);
        edges.push_back(int32_t(line.edges[line.edges.size() / 2]));
        orders.push_back(int32_t(line.orders[side]));
        objectives.push_back(line.objective[side]);
        deployed.push_back(roster.heads);
        assigned.push_back(roster.groups);
        push_q16.push_back(side == 0 ? line.push_q16 : (MILITARY_Q16 - line.push_q16));
        push_delta.push_back(line.daily_push_delta_q16 * sign);
        int32_t p_code = int32_t(line.posture);
        if (side == 1 && p_code == MilitaryFront::POSTURE_PUSHING_ATTACKER) p_code = MilitaryFront::POSTURE_PUSHING_DEFENDER;
        else if (side == 1 && p_code == MilitaryFront::POSTURE_PUSHING_DEFENDER) p_code = MilitaryFront::POSTURE_PUSHING_ATTACKER;
        postures.push_back(p_code);
        battle_meters.push_back(line.battle_meter_q16);
        const auto &brief = line.brief[side];
        staff_alert.push_back(brief.staff_level);
        supply_alert.push_back(brief.supply_level);
        verdicts.push_back(slot == core._exploration_observer_slot ? line.assessment.verdict : 0);
        const bool forecast = slot == core._exploration_observer_slot && line.assessment.attacking;
        targets.push_back(line.focus_target_cell[side]);
        days_min.push_back(forecast ? line.assessment.days_min : -1);
        days_max.push_back(forecast ? line.assessment.days_max : -1);
        const bool fought = line.days_since_battle <= 2 && line.last_battle_cell >= 0;
        battle_cells.push_back(fought ? line.last_battle_cell : -1);
        battle_ages.push_back(fought ? line.days_since_battle : -1);
        battle_won.push_back(fought && line.last_battle_winner == slot ? 1 : 0);
        battle_ours.push_back(fought ? line.last_battle_losses[side] : 0);
        battle_enemy.push_back(fought ? line.last_battle_losses[1 - side] : 0);
        for (const auto &flow : line.supply[side]) {
            daily.push_back(flow.daily_need);
            fulfilled.push_back(flow.fulfilled);
            needs.push_back(flow.requested);
            gaps.push_back(flow.remaining);
        }
        focus.push_back(brief.focus);
    }
    Dictionary lines;
    lines["id"] = line_ids;
    lines["war"] = wars;
    lines["edge"] = edges;
    lines["order"] = orders;
    lines["objective"] = objectives;
    lines["heads"] = deployed;
    lines["assigned"] = assigned;
    lines["need"] = needs;
    lines["gap"] = gaps;
    lines["daily"] = daily;
    lines["fulfilled"] = fulfilled;
    lines["focus_class"] = focus;
    lines["staff_alert"] = staff_alert;
    lines["supply_alert"] = supply_alert;
    lines["verdict"] = verdicts;
    lines["push_q16"] = push_q16;
    lines["push_delta_q16"] = push_delta;
    lines["posture"] = postures;
    lines["battle_meter_q16"] = battle_meters;
    lines["target_cell"] = targets;
    lines["days_min"] = days_min;
    lines["days_max"] = days_max;
    lines["battle_cell"] = battle_cells;
    lines["battle_age"] = battle_ages;
    lines["battle_won"] = battle_won;
    lines["battle_our_losses"] = battle_ours;
    lines["battle_enemy_losses"] = battle_enemy;
    lines["classes"] = MILITARY_MAX_SUPPLY_CLASSES;
    out["observer_slot"] = slot;
    out["corps_map"] = groups;
    out["front_map"] = lines;
}
