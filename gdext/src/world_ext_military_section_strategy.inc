// Display projection only. The public ribbon contains both participants, but
// assignments, quotas, readiness and orders belong to one observer. Never
// re-read the runtime while projecting an immutable MilitaryInspection.
static void publish_military_strategy(const MilitaryCore &core, int32_t slot, Dictionary &out) {
    const auto country = core.country_handle_for_slot(slot);
    if (!country) return;
    const auto &armies = core.armies();
    struct Coverage { int64_t heads = 0; int32_t groups = 0; };
    std::unordered_map<uint64_t, Coverage> coverage;
    PackedInt64Array ids, fronts, heads, quotas, members;
    PackedInt32Array cells, offsets, activity, supply, organization;
    PackedStringArray names;
    offsets.push_back(0);
    for (const auto &group : core._corps) {
        if (group.country != country || group.closing || group.is_template) continue;
        int64_t total = 0, target = 0, strength = 0, provisions = 0, cohesion = 0;
        int32_t anchor = -1;
        for (size_t k = 1; k < group.quotas.size(); k += 2) target += group.quotas[k];
        for (auto handle : group.armies) {
            int32_t row = -1;
            if (!core.resolve_army(handle, row) || armies.owner_slot[row] != slot) continue;
            const int64_t count = armies.cached_headcount[row];
            if (count <= 0) continue;
            members.push_back(int64_t(handle));
            total += count;
            provisions += count * armies.supply_ratio_q16[row];
            cohesion += count * armies.organization_q16[row];
            const auto cell = armies.cell[row];
            if (count > strength || (count == strength && cell < anchor)) {
                anchor = cell;
                strength = count;
            }
        }
        if (group.front) {
            auto &line = coverage[group.front];
            ++line.groups;
            line.heads += total;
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
    PackedInt64Array line_ids, deployed, needs, gaps;
    PackedInt32Array wars, edges, orders, objectives, assigned, priorities;
    for (const auto &line : core._fronts) {
        if (line.last_contact != core.last_day() || line.edges.empty()) continue;
        const auto *war = core.find_war_const(line.war);
        if (!war || !war->active || (war->attacker_slot != slot && war->defender_slot != slot)) continue;
        const int side = war->attacker_slot == slot ? 0 : 1;
        const auto &roster = coverage[line.id];
        line_ids.push_back(int64_t(line.id));
        wars.push_back(line.war);
        edges.push_back(int32_t(line.edges[line.edges.size() / 2]));
        orders.push_back(int32_t(line.orders[side]));
        objectives.push_back(line.objective[side]);
        priorities.push_back(int32_t(line.supply_priority[side]));
        deployed.push_back(roster.heads);
        assigned.push_back(roster.groups);
        for (const auto &flow : line.supply[side]) {
            needs.push_back(flow.requested);
            gaps.push_back(flow.remaining);
        }
    }
    Dictionary lines;
    lines["id"] = line_ids;
    lines["war"] = wars;
    lines["edge"] = edges;
    lines["order"] = orders;
    lines["objective"] = objectives;
    lines["priority"] = priorities;
    lines["heads"] = deployed;
    lines["assigned"] = assigned;
    lines["need"] = needs;
    lines["gap"] = gaps;
    lines["classes"] = MILITARY_MAX_SUPPLY_CLASSES;
    out["observer_slot"] = slot;
    out["corps_map"] = groups;
    out["front_map"] = lines;
}
