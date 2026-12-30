// Project the public arguments before the executor consumes the command.
Dictionary council_military_order(const NativeMilitaryRuntime &runtime, const MilitaryCommand &cmd) {
    Dictionary out;
    Array ids;
    out["country_handle"] = int64_t(cmd.country);
    out["target_cell"] = cmd.cell;
    int64_t subject = int64_t(cmd.army ? cmd.army : cmd.other);
    if (military_corps_batch(cmd.op) && cmd.longs.size() <= 256) {
        for (const auto id : cmd.longs) ids.push_back(id);
        out["destination"] = int64_t(cmd.other);
    } else if (cmd.op == MCMD_CORPS_ASSIGN_FRONT || cmd.op == MCMD_CORPS_RECALL) {
        subject = cmd.count;
        out["destination"] = int64_t(cmd.other);
    } else if (cmd.op == MCMD_DIPLOMACY_RESPOND && cmd.value == DIPLO_PROPOSE_PEACE) {
        subject = -1;
        for (const auto &proposal : runtime.core()._diplo_proposals)
            if (proposal.to_handle == cmd.country && proposal.id == cmd.other && proposal.kind == DIPLO_PROPOSE_PEACE)
                subject = proposal.war_id;
        out["choice"] = cmd.count;
    } else if (cmd.op == MCMD_TRAIN) {
        out["requested"] = cmd.count;
        out["unit_type"] = cmd.unit_to;
    } else if (cmd.op == MCMD_SET_MOBILIZATION || cmd.op == MCMD_FORCE_SET_TARGET || cmd.op == MCMD_FORCE_SET_LEVY ||
            cmd.op == MCMD_POLICY_SET_RESERVE || cmd.op == MCMD_POLICY_SET_WAGE || cmd.op == MCMD_ARMY_STANCE ||
            cmd.op == MCMD_WAR_STRATEGY || cmd.op == MCMD_FRONT_SET_ORDER || cmd.op == MCMD_FRONT_SET_OBJECTIVE ||
            cmd.op == MCMD_BARRACKS_PAUSE || cmd.op == MCMD_FORCE_SET_AUTO_DISCHARGE || military_diplomacy_op(cmd.op)) {
        out["choice"] = cmd.count;
        if (cmd.op == MCMD_FORCE_SET_TARGET || cmd.op == MCMD_POLICY_SET_WAGE || cmd.op == MCMD_DIPLOMACY_TARIFF_DEFAULT ||
                cmd.op == MCMD_DIPLOMACY_TARIFF_GOOD) out["policy_value"] = cmd.value;
    } else if (cmd.op == MCMD_POLICY_SET_BUDGET || cmd.op == MCMD_POLICY_SET_PROCUREMENT) out["policy_value"] = cmd.value;
    if (ids.is_empty()) ids.push_back(subject);
    out["subjects"] = ids;
    return out;
}

// Part of the military display bridge. Read only the committed player-owned rows.
Dictionary council_military_facts(const RuntimeMilitaryFrame &frame, uint64_t player, int64_t day) {
    const auto &view = *frame.view;
    Dictionary out, armies, groups, payments;
    const auto slot = view.country_slot_for_handle(player);
    if (slot < 0) return out;
    Dictionary assigned, completed, courses, strength, replies, pending_envoys, transfers;
    if (view.report().day == day) {
        for (const auto &row : view.report().orders.envoy_answers) {
            if (row.country != player) continue;
            replies[int64_t(row.proposal)] = row.accepted ? int64_t(row.payment) : int64_t(-1);
        }
        for (const auto &row : view.report().orders.envoy_payments)
            if (row.from == player || row.to == player) transfers[int64_t(row.payment)] = row.paid;
        for (const auto &row : view.report().orders.assignments)
            if (row.country == player) assigned[row.caller] = int64_t(row.id);
        for (const auto &entry : view.report().orders.trained_heads)
            if (entry.first.first == slot) completed[int64_t(entry.first.second)] = entry.second;
    }
    int64_t training = 0;
    for (const auto &order : view.training()) {
        if (order.country_slot != slot) continue;
        training += std::max<int64_t>(0, order.count);
        if (!order.manual) continue;
        Dictionary course;
        course["in_course"] = order.count;
        course["days_done"] = order.days_done;
        course["days_total"] = order.days_total;
        course["equipped"] = bool(order.equipment_ready);
        courses[int64_t(order.id)] = course;
    }
    if (size_t(slot) < view.policies().size()) {
        const auto &policy = view.policies()[slot];
        strength["soldiers"] = view.country_soldiers(slot);
        strength["training"] = training;
        strength["target_heads"] = policy.effective_target;
        strength["enlisting"] = policy.enlisting_heads;
        strength["mobilization"] = int(policy.mobilization);
        strength["target_mode"] = int(policy.target_mode);
        strength["target_value"] = policy.target_value;
        strength["levy"] = int(policy.levy_enabled);
    }
    out["strength"] = strength;
    out["assigned"] = assigned;
    out["completed"] = completed;
    out["courses"] = courses;
    out["settled"] = view.report().day == day;
    Array wars;
    const auto &units = view.armies();
    for (size_t i = 0; i < units.active.size(); ++i) {
        if (!units.active[i] || view.country_handle_for_slot(units.owner_slot[i]) != player) continue;
        Dictionary unit;
        unit["cell"] = units.cell[i];
        unit["target"] = units.target_cell[i];
        unit["supply"] = units.supply_ratio_q16[i];
        unit["heads"] = units.cached_headcount[i];
        unit["holding"] = units.stance[i] == MILITARY_STANCE_HOLD && units.mission[i] == MILITARY_MISSION_NONE;
        unit["patrol"] = units.mission[i] == MILITARY_MISSION_AREA_CONTROL;
        unit["stance"] = int(units.stance[i]);
        unit["returning"] = units.scout[i] == SCOUT_RETURN_PENDING;
        armies[int64_t(view.army_handle(int32_t(i)))] = unit;
    }
    for (const auto &task : view._explorations) {
        if (task.owner_handle != player || !armies.has(int64_t(task.army_handle))) continue;
        Dictionary unit = armies[int64_t(task.army_handle)];
        if (task.started_day < int64_t(unit.get("exploration_day", -1))) continue;
        unit["exploration_day"] = task.started_day;
        unit["exploration"] = task.result == MILITARY_EXPLORATION_RESULT_CANCELLED ? "redirected" :
            task.phase == MILITARY_EXPLORATION_FAILED_NO_RETURN ? "stranded" :
            task.phase == MILITARY_EXPLORATION_RETURNING ? "scout_returning" :
            task.phase == MILITARY_EXPLORATION_PAUSED_BATTLE ? "explore_paused" :
            task.result == MILITARY_EXPLORATION_RESULT_ALL_SEEN ? "explored" :
            task.result == MILITARY_EXPLORATION_RESULT_SEEN_WITH_UNOBSERVABLE ? "partly_explored" : "exploring";
    }
    for (const auto &corps : view._corps) {
        if (corps.country != player || corps.is_template) continue;
        Dictionary row;
        if (!corps.armies.empty()) row = Dictionary(armies.get(int64_t(corps.armies.front()), Dictionary())).duplicate();
        row["assembling"] = !corps.incoming.empty() || !corps.transfers.empty();
        row["rally"] = corps.rally_cell;
        row["recalling"] = corps.recalling;
        row["front"] = int64_t(corps.front);
        row["assigned_war"] = corps.assigned_war;
        row["blocked"] = corps.activity == CORPS_NO_ROUTE || corps.activity == CORPS_HOME_UNAVAILABLE;
        row["deployed"] = corps.activity == CORPS_HOLDING || corps.activity == CORPS_ENGAGED || corps.activity == CORPS_ADVANCING;
        int64_t quota = 0;
        for (size_t index = 1; index < corps.quotas.size(); index += 2) quota += corps.quotas[index];
        row["quota"] = quota;
        groups[int64_t(corps.id)] = row;
    }
    for (const auto &payment : view._diplo_payments) {
        if (payment.from_handle != player && payment.to_handle != player) continue;
        Dictionary intent;
        intent["amount"] = payment.amount;
        intent["outgoing"] = payment.from_handle == player;
        if (payment.caller > 0) payments[payment.caller] = intent;
        else if (payment.caller < 0) pending_envoys[int64_t(payment.id)] = intent;
    }
    for (const auto &war : view.wars()) {
        if (war.attacker_handle != player && war.defender_handle != player) continue;
        const auto rejected = war.attacker_handle == player ? war.last_rejected_offer_day_a : war.last_rejected_offer_day_b;
        if (war.start_day != day && war.ended != day && rejected != day) continue;
        Dictionary row;
        row["id"] = war.id;
        row["other"] = int64_t(war.attacker_handle == player ? war.defender_handle : war.attacker_handle);
        row["began"] = war.start_day == day;
        row["ended"] = war.ended == day;
        row["refused"] = rejected == day;
        wars.push_back(row);
    }
    out["army"] = armies;
    out["corps"] = groups;
    out["wars"] = wars;
    out["payments"] = payments;
    out["envoy_answers"] = replies;
    out["envoy_intents"] = pending_envoys;
    out["envoy_payments"] = transfers;
    return out;
}
