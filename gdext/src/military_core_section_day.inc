namespace {

double g_stage_ms[MILITARY_STAGE_COUNT] = {};

double now_ms(const std::chrono::steady_clock::time_point &start) {
    const auto end = std::chrono::steady_clock::now();
    return (double)std::chrono::duration_cast<std::chrono::nanoseconds>(end - start).count() / 1000000.0;
}

} // namespace

const double *military_stage_ms() { return g_stage_ms; }

const char *military_stage_name(int32_t stage) {
    static const char *kNames[MILITARY_STAGE_COUNT] = {
        "commands", "force_targets", "supply_fields", "threat_fields", "recruitment", "training", "reinforcement",
        "movement", "area_missions", "engagements", "wars", "procurement", "convoys", "consumption", "requisition",
        "morale_org", "wages", "reparations", "ai", "ledger_report"};
    return (stage >= 0 && stage < MILITARY_STAGE_COUNT) ? kNames[stage] : "?";
}

bool MilitaryCore::step_day(int64_t day, const MilitaryWorldDigest &digest,
                            const std::vector<MilitaryIntentReceipt> &receipts,
                            std::vector<MilitaryIntent> &intents, std::string &error) {
    error.clear();
    if (!_configured) {
        error = "military_not_configured";
        return false;
    }
    const auto start = std::chrono::steady_clock::now();
    const int64_t previous_day = _last_day;
    _last_day = day;
    _report = MilitaryReport();
    _report.day = day;
    MilitaryWorldDigest view = digest;
    normalize_digest(_terrain, view);

    const size_t cells = (size_t)std::max(0, _terrain.cell_count);
    if (_cell_head.size() < cells) {
        _cell_head.resize(cells, -1);
        _cell_engagement_mask.resize(cells, 0);
        _front_edge_set.assign(cells * 6, 0);
        _front_edge_pos.clear();
        _threat.assign(cells, 0);
        _guard.assign(cells, 0);
        _threat_stamp.assign(cells, 0);
        _dij_dist.resize(cells, 0);
        _dij_parent.resize(cells, -1);
        _dij_stamp.assign(cells, 0);
        _cell_controller.resize(cells, -1);
        rebuild_cell_index();
    }
    if ((size_t)_path_daily_requests.size() < _policies.size()) {
        _path_daily_requests.resize(_policies.size(), 0);
    }
    for (int32_t &n : _path_daily_requests) n = 0;
    if ((size_t)_exploration_daily_path_requests.size() < _policies.size()) {
        _exploration_daily_path_requests.resize(_policies.size(), 0);
    }
    for (int32_t &n : _exploration_daily_path_requests) n = 0;

    const size_t intents_before = intents.size();
    const uint64_t first_new_front = _next_front_id;
    _ai_lost_ground.clear();
    _attrition_intents.clear();
    _corps_contact_armies_today.clear();
    // Mirror the committed view for cold queries and the AI agenda.
    if (!_wars.empty() && _last_digest.cell_owner_slot != view.cell_owner_slot) _front_recompute = 1;
    // A trade submitted against the last published day uses that day's income conversion.
    // The persisted tax window gives the same rate after cold load, unlike the digest cache.
    const bool trade_due = std::any_of(_pending.begin(), _pending.end(), [day](const MilitaryCommand &cmd) {
        return cmd.effective_day <= day && (cmd.op == MCMD_DIPLOMACY_TRADE_PROPOSE || cmd.op == MCMD_DIPLOMACY_DEAL);
    });
    if (trade_due) _trade_quote_income.assign(_policies.size(), -1);
    for (size_t i = 0; i < _policies.size() && i < view.country_tax_received.size() && i < view.country_handle.size(); ++i) {
        const auto value = _policy_handle[i] && _policy_handle[i] == view.country_handle[i] ? view.country_tax_received[i] : -1;
        if (trade_due && value >= 0 && _policies[i].tax_history.size() >= 2)
            _trade_quote_income[i] = _policies[i].annual_tax();
        view.country_annual_revenue[i] = _policies[i].observe_tax(value, day);
    }
    _last_digest = view;
    // The state building cache is a derived read of the economy ledger, so it
    // is rebuilt before anything downstream (posts, upkeep, training speed,
    // fortification strength, the AI's barracks planner) consults it
    // (requirement 6.1-6.4).
    refresh_state_building_cache(view);
    _country_annual_revenue.assign(view.country_annual_revenue.begin(), view.country_annual_revenue.end());
    _country_era.assign(view.country_era.begin(), view.country_era.end());
    // A new era changes militia strength without moving a single lot. Refresh
    // advanced rosters at the same boundary on a live day and after cold load;
    // never infer a transition from a non-persisted previous digest.
    if (std::any_of(_country_era.begin(), _country_era.end(), [](int era) { return era > 0; })) {
        for (size_t i = 0; i < _armies.active.size(); ++i)
            if (_armies.active[i] && militia_era(_armies.owner_slot[i]) > 0) refresh_army_cache(int32_t(i));
    }
    _cell_owner_dirty.assign((size_t)view.cell_owner_slot.size(), 0);
    double *stage = g_stage_ms;
    for (int32_t i = 0; i < MILITARY_STAGE_COUNT; ++i) stage[i] = 0.0;
    auto mark = std::chrono::steady_clock::now();
    auto lap = [&](int32_t idx) {
        const auto t = std::chrono::steady_clock::now();
        stage[idx] += (double)std::chrono::duration_cast<std::chrono::nanoseconds>(t - mark).count() / 1e6;
        mark = t;
    };
    // Reconcile against the committed Economy view before applying today's
    // commands.  In particular, an army.create must board the post-reconcile
    // garrison lots after natural Economy-side deaths have been observed.
    // Attribute receipts before returns or command processing retire their handles.
    std::map<uint64_t, MilitaryCorps *> payees;
    for (auto &group : _corps) {
        auto &h = group.history;
        h.erase(h.begin(), std::lower_bound(h.begin(), h.end(), day - 29,
            [](const auto &entry, int64_t from) { return entry.day < from; }));
        for (const auto &move : group.transfers) payees.emplace(move.lane, &group);
        for (const auto *list : {&group.armies, &group.incoming})
            for (auto handle : *list) payees.emplace(handle, &group);
    }
    for (const auto &r : receipts) {
        if (r.ok && r.country_handle && r.committed_count > 0 &&
            (r.kind == MILITARY_INTENT_ENLIST || r.kind == MILITARY_INTENT_LEVY || r.kind == MILITARY_INTENT_DISCHARGE)) {
            auto &row = _report.personnel[r.country_handle];
            MilitaryCampaignAccount::credit(r.kind == MILITARY_INTENT_DISCHARGE ? row.discharged : row.recruited,
                                            r.committed_count);
        }
        if (r.kind != MILITARY_INTENT_ARMY_PAY || !r.ok || r.committed_amount <= 0) continue;
        const auto owner = payees.find(r.source_id);
        if (owner != payees.end() && owner->second->country == r.country_handle)
            MilitaryCampaignAccount::credit(owner->second->sample(day).payroll, r.committed_amount);
    }
    reconcile_receipts(receipts);
    // Reconcile the final payroll, losses and inductions before retiring a country.
    for (const auto &r : receipts) {
        if (r.kind != MILITARY_INTENT_ANNEX_COUNTRY || !r.ok) continue;
        const auto *war = find_war_const(r.source_id);
        if (!war) continue;
        const int side = r.country_handle == war->attacker_handle ? 0 : 1;
        if (!war->account[side].annexed || (!side ? war->attacker_handle : war->defender_handle) != r.country_handle) continue;
        demobilize_annexed(side ? war->defender_slot : war->attacker_slot,
                           side ? war->attacker_slot : war->defender_slot, view);
    }
    _corps.erase(std::remove_if(_corps.begin(), _corps.end(), [&](const MilitaryCorps &row) {
        const int32_t owner = country_slot_for_handle(row.country);
        return owner < 0 || size_t(owner) >= view.country_handle.size() || view.country_handle[owner] != row.country;
    }), _corps.end());
    allocate_campaign_expenses(true);
    reconcile_soldier_roster(view);
    // Same-day declaration and mobilization use yesterday's posture as baseline.
    for (auto &p : _policies) if (!p.wartime) p.prewar_mobilization = p.mobilization;
    run_diplomacy_daily(day, previous_day, view);
    apply_due_commands(day);
    repatriate_corps(view);
    _trade_quote_income.clear();
    for (size_t i = 0; i < _policies.size(); ++i) {
        auto &p = _policies[i];
        if (country_at_war(int32_t(i))) { p.wartime = 1; continue; }
        if (p.wartime) {
            if (p.mobilization > p.prewar_mobilization) p.demobilizing = 1;
            p.mobilization = p.prewar_mobilization;
        }
        p.wartime = p.prewar_mobilization = 0;
    }
    for (MilitaryCellState &st : _cell_states) for (int32_t k = 0; k < 3; ++k) {   // A3: finish state builds
        const int32_t b = st.construction_building[k];
        if (b < 0 || st.construction_done_day[k] > day || (size_t)b >= _catalog.state_buildings.size()) continue;
        // No cache increment: the economy ledger owns the count (requirement
        // 6.1/6.5) and the next `refresh_state_building_cache` reads the
        // finished lot back. This pass only expires the local schedule slot,
        // which is a cache of the economy's completion day - the economy also
        // applies the country construction time factor this local sum cannot
        // see, so booking anything here would double count.
        st.construction_building[k] = -1; st.construction_done_day[k] = -1;
    }
    // Army personnel lane rows queued by today's command application (create /
    // station / disband / merge) join the same D+1 batch as every other intent.
    for (const MilitaryIntent &row : _lane_intents) intents.push_back(row);
    _lane_intents.clear();
    lap(0);
    update_force_targets(view);
    lap(1);
    // Supply fields: daily logistics indexes are built by the logistics pass
    // (design 9.3) inside build_threat_fields' shared prep step; the old
    // nationwide nearest-market field no longer exists.
    lap(2);
    build_threat_fields(view);
    lap(3);
    run_recruitment(view, intents);
    lap(4);
    run_training(view);
    plan_inductions(view, intents);
    lap(5);
    // A sealed order names the published front, not a particular hex. Resolve
    // the successor after command application but before spending movement.
    // The usual post-battle sync still picks up same-day control changes.
    // Restores invalidate the geometry cache. Grace expiry must happen at
    // the same stage on a live day even if no other ownership changed.
    if (!_fronts.empty() && (_front_recompute || std::any_of(_fronts.begin(), _fronts.end(),
            [day](const auto &f) { return f.last_contact < day - 1; }))) {
        const bool fighting = std::any_of(_wars.begin(), _wars.end(), [](const auto &war) { return war.active; });
        sync_fronts(view, fighting);
    }
    dispatch_war_corps(view);
    run_corps_reinforcement(view);
    intents.insert(intents.end(), _lane_intents.begin(), _lane_intents.end());
    _lane_intents.clear();
    run_reinforcement(view);
    run_corps_gear(view);
    lap(6);
    // Exploration plans after today's commands land and before movement, using
    // the frozen explored snapshot the host pushed on the day boundary.
    prepare_exploration_day(view);
    FrontJournal journal(*this, intents.size());
    run_movement(view);
    lap(7);
    // Soldier losses from harsh-environment attrition drain into the batch.
    for (const MilitaryIntent &row : _attrition_intents) intents.push_back(row);
    _attrition_intents.clear();
    run_area_missions(view);
    lap(8);
    for (auto &f : _fronts) f.control_today = 0;
    const auto engagement_begin = intents.size();
    run_engagements(view, intents);
    journal.settle(*this, intents, engagement_begin);
    lap(9);
    const auto wars_begin = intents.size();
    run_wars_prepared(view, intents);
    repatriate_corps(view);
    journal.settle_post_war_casualties(*this, intents, wars_begin);
    // Battles can open or close; resume only tasks whose army is no longer
    // engaged. The next day's prepare revalidates every route.
    settle_exploration_day();
    lap(10);
    // Order matters (design S4-1): payroll claims cash first, then the
    // maintenance channel, then general procurement. All three clip against the
    // same frozen treasury snapshot, so emitting payroll first is what makes the
    // D+1 batch fund the soldiers before it funds goods.
    {
        MilitaryMarketDayReuse market_reuse(*this, view);
        run_wages_and_upkeep(view, intents);
        run_maintenance(view, intents);
        run_procurement(view, intents);
        lap(11);
        run_convoys(view, intents);
        lap(12);
        run_consumption(view, intents);
        lap(13);
        run_requisition(view, intents);
    } // Return parked capacities and end the borrowed view before later passes.
    lap(14);
    update_morale_org(view);
    journal.finish(*this);
    allocate_campaign_expenses(false);
    lap(15);
    // Payroll already ran at the top of the day (design S4-1); the lap stays so
    // the stage index/name table keeps its shape for the perf log.
    lap(16);
    run_reparations(view, intents);
    lap(17);
    withdraw_void_proposals(day);
    if (ai_decision_due(day)) run_country_ai(view, intents);
    raise_ai_alarms(day, first_new_front);
    lap(18);

    if (cells > 0) _control_revision += 0;   // bumped by whoever mutates control
    _report.intents_emitted = (int32_t)(intents.size() - intents_before);
    _report.armies_active = 0;
    _report.armies_moving = 0;
    for (int32_t slot = 0; slot < (int32_t)_armies.active.size(); ++slot) {
        if (!_armies.active[(size_t)slot]) continue;
        ++_report.armies_active;
        if (_armies.mission[(size_t)slot] == (uint8_t)MILITARY_MISSION_MOVE ||
            _armies.path_cursor[(size_t)slot] < _armies.path_len[(size_t)slot]) {
            ++_report.armies_moving;
        }
    }
    _report.engagements_active = 0;
    for (const MilitaryEngagement &e : _engagements) {
        if (e.active) ++_report.engagements_active;
    }
    _report.wars_active = 0;
    for (const MilitaryWar &w : _wars) {
        if (w.active) ++_report.wars_active;
    }
    int64_t soldiers = 0;
    for (size_t i = 0; i < _lots.active.size(); ++i) {
        if (_lots.active[i]) soldiers += _lots.count[i];
    }
    for (const auto &group : _corps) for (const auto &move : group.transfers) if (!move.course) soldiers += move.heads;
    _report.soldiers_total = soldiers;
    reconcile_ledger();   // A3: report.reconcile_delta is the sec 9.7 goods residual
    lap(19);
    _report.day_ms = now_ms(start);
    _report.idle = (_report.armies_moving == 0 && _report.engagements_active == 0 &&
                    _report.wars_active == 0 && _report.intents_emitted == 0)
                       ? 1
                       : 0;
    return true;
}

bool MilitaryCore::ai_decision_due(int64_t day) const {
    const size_t n = _ai_country.size();
    for (size_t i = 0; i < n; ++i) {
        if (!_ai_country[i]) continue;
        const int64_t next = i < _ai_next_decision_day.size() ? _ai_next_decision_day[i] : 0;
        if (day >= next) return true;
    }
    return false;
}

bool MilitaryCore::should_run(int64_t day) const {
    if (!_configured) return false;
    if (std::any_of(_pending.begin(), _pending.end(), [day](const MilitaryCommand &command) {
        return command.effective_day <= day;
    })) return true;
    // Physical maintenance (design S3/S4): a country whose only work is keeping
    // its buildings repaired, or waiting on a paid purchase, must still step -
    // otherwise the maintenance pass never runs and the orders never settle.
    if (!_maint_rows.empty() || !_purchase_orders.empty()) return true;
    if (has_exploration_work(day)) return true;
    for (const auto &group : _corps)
        if (!group.transfers.empty() || (!group.history.empty() && day - group.history.front().day >= 30)) return true;
    const bool upkeep_day = (day % kUpkeepPeriod) == 0;
    const bool recruit_day = (day % kRecruitCheckPeriod) == 0;
    for (int32_t slot = 0; slot < (int32_t)_armies.active.size(); ++slot) {
        if (!_armies.active[(size_t)slot]) continue;
        if (_armies.cached_headcount[(size_t)slot] > 0) return true;
        if (_armies.mission[(size_t)slot] != (uint8_t)MILITARY_MISSION_NONE) return true;
        if (_armies.path_cursor[(size_t)slot] < _armies.path_len[(size_t)slot]) return true;
    }
    for (const MilitaryEngagement &e : _engagements) {
        if (e.active) return true;
    }
    for (const MilitaryWar &w : _wars) {
        if (w.active) return true;
    }
    for (const MilitaryShipment &sh : _shipments) {
        if (sh.qty > 0) return true;
    }
    for (const MilitaryTrainingOrder &o : _training) {
        if (o.count > 0) return true;
    }
    for (const MilitaryReparation &r : _reparations) {
        if (r.remaining > 0) return true;
    }
    for (size_t i = 0; i < _lots.active.size(); ++i) {
        if (_lots.active[i] && _lots.count[i] > 0) return true;
    }
    for (size_t slot = 0; slot < _policies.size(); ++slot) {
        if (_policy_handle[slot] == 0) continue;
        const MilitaryCountryPolicy &p = _policies[slot];
        // Expire expenses on calendar days, including the last month after discharge.
        for (const auto &paid : p.paid)
            if (paid.payroll || paid.procurement || paid.upkeep) return true;
        if (p.effective_target > 0 || p.target_value > 0) return true;
        if (recruit_day) return true;
        if (upkeep_day && !_cell_states.empty()) return true;
    }
    if (ai_decision_due(day)) return true;
    return false;
}
