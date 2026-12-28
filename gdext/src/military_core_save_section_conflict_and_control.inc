            case kSection_Engagements: {
                const uint32_t n = r.u32();
                if (n > kMaxRows) {
                    error = "pkmi_bad_engagements";
                    return false;
                }
                tmp._engagements.clear();
                tmp._engagements.reserve(n);
                for (uint32_t i = 0; i < n; ++i) {
                    MilitaryEngagement e;
                    e.cell_a = r.i32();
                    e.cell_b = r.i32();
                    e.attacker_side_cell = r.i32();
                    e.attacker_slot = r.i32();
                    e.defender_slot = r.i32();
                    e.war_id = r.i32();
                    e.progress_q16 = r.i32();
                    e.start_day = r.i64();
                    e.idle_days = r.i32();
                    e.days_since_battle = r.i32();
                    e.casualties_attacker = r.i64();
                    e.casualties_defender = r.i64();
                    e.active = r.u8();
                    if (!r.ok()) break;
                    tmp._engagements.push_back(e);
                }
                const uint32_t gains = r.u32();
                int32_t previous = -1;
                tmp._breakthroughs.clear();
                for (uint32_t i = 0; i < gains && r.ok(); ++i) {
                    MilitaryBreakthrough row;
                    row.cell = r.i32();
                    row.country = r.u64();
                    row.bonus_q16 = r.i32();
                    row.until_day = r.i64();
                    if (!r.ok()) break;
                    if (row.cell <= previous || row.cell >= tmp._terrain.cell_count || !row.country ||
                        row.bonus_q16 <= 0 || row.bonus_q16 > MilitaryBreakthrough::MAX_Q16) {
                        error = "pkmi_bad_breakthrough";
                        return false;
                    }
                    previous = row.cell;
                    tmp._breakthroughs.push_back(row);
                }
                break;
            }
            case kSection_Wars: {
                const uint32_t n = r.u32();
                if (n > kMaxRows) {
                    error = "pkmi_bad_wars";
                    return false;
                }
                tmp._wars.clear();
                tmp._wars.reserve(n);
                bool has_goods_history = false;
                for (uint32_t i = 0; i < n; ++i) {
                    MilitaryWar x;
                    x.id = r.i32();
                    x.attacker_slot = r.i32();
                    x.defender_slot = r.i32();
                    x.attacker_handle = r.u64();
                    x.defender_handle = r.u64();
                    x.start_day = r.i64();
                    x.score_battle_q16 = r.i32();
                    x.score_occupation_q16 = r.i32();
                    x.attacker_losses = r.i64();
                    x.defender_losses = r.i64();
                    x.last_rejected_offer_day_a = r.i64();
                    x.last_rejected_offer_day_b = r.i64();
                    x.fully_occupied_since_a = r.i64();
                    x.fully_occupied_since_b = r.i64();
                    if (r.u8() != 5) { error = "pkmi_bad_war_aim_version"; return false; }
                    x.archived_battle_q16 = r.i32();
                    for (auto &stance : x.strategy) if ((stance = r.u8()) > 3) { error = "pkmi_bad_strategy"; return false; }
                    x.archived_occupation_q16 = r.i32();
                    x.global_occupation_q16 = r.i32();
                    x.casualty_baseline = r.i64();
                    if (x.casualty_baseline < 200) { error = "pkmi_bad_war_score_ledger"; return false; }
                    x.ended = r.i64(); x.campaign_days = r.i64();
                    x.territory_pending = r.i32();
                    const auto repatriate = r.u8();
                    x.repatriate = repatriate != 0;
                    bool valid = repatriate <= 1 && x.territory_pending >= 0 &&
                        (!x.territory_pending || x.repatriate) && x.ended >= -1 && x.campaign_days >= 0 && x.start_day >= 0;
                    for (auto &a : x.account) {
                        MilitaryCampaignAccount::fields(a, [&](int64_t &value) {
                            value = r.i64(); if (value < 0) valid = false;
                        });
                        if (a.annexed > 1 || a.claim_received > 1 || a.home_secured > 1 || a.compensation > a.promised ||
                            a.pending > kMaxRows) valid = false;
                    }
                    if (valid && x.territory_pending > x.account[0].pending + x.account[1].pending) valid = false;
                    x.next_goods = r.u32();
                    const uint32_t due_count = r.u32();
                    has_goods_history |= x.next_goods != MilitaryWar::FIRST_GOODS;
                    if (x.next_goods < MilitaryWar::FIRST_GOODS ||
                        x.next_goods > INT32_MAX || due_count > x.next_goods - MilitaryWar::FIRST_GOODS ||
                        due_count > kMaxRows || due_count > r.section_remaining() / 17 ||
                        (x.next_goods != MilitaryWar::FIRST_GOODS && (x.id <= 0 || !x.attacker_handle ||
                         !x.defender_handle || x.attacker_handle == x.defender_handle))) {
                        error = "pkmi_goods_ledger_invalid"; return false;
                    }
                    uint32_t previous = MilitaryWar::FIRST_GOODS - 1;
                    int64_t outstanding[2] = {};
                    for (uint32_t j = 0; j < due_count; ++j) {
                        const auto serial = r.u32();
                        const MilitaryWar::GoodsDue due{r.i32(), r.i64(), r.u8()};
                        if (serial <= previous || serial >= x.next_goods || due.good < 0 ||
                            due.good >= tmp._catalog.economy_good_count || due.quantity <= 0 ||
                            due.quantity > 100000000LL * MILITARY_GOODS_SCALE || due.payer_side > 1 ||
                            ++outstanding[due.payer_side] > x.account[due.payer_side].pending) {
                            error = "pkmi_goods_ledger_invalid"; return false;
                        }
                        previous = serial;
                        x.goods_due.emplace_hint(x.goods_due.end(), serial, due);
                    }
                    for (auto &aim : x.aims) {
                        aim.kind = r.u8(); aim.value = r.i64();
                        if (!MilitaryWarAim::valid(aim.kind, aim.value, tmp._terrain.cell_count)) {
                            error = "pkmi_bad_war_aim"; return false;
                        }
                    }
                    x.active = r.u8();
                    if (!valid || x.active > 1 || (x.active && x.ended != -1) ||
                        (x.ended != -1 && (x.ended < x.start_day || !x.campaign_days ||
                            x.campaign_days < x.ended - x.start_day))) {
                        error = "pkmi_bad_campaign"; return false;
                    }
                    if (!r.ok()) break;
                    tmp._wars.push_back(std::move(x));
                }
                if (has_goods_history) {
                    std::set<int32_t> ids;
                    for (const auto &war : tmp._wars) if (!ids.insert(war.id).second) {
                        error = "pkmi_goods_ledger_invalid"; return false;
                    }
                }
                break;
            }
            case kSection_Truces: {
                const uint32_t n = r.u32();
                if (n > kMaxRows) {
                    error = "pkmi_bad_truces";
                    return false;
                }
                tmp._truces.clear();
                tmp._truces.reserve(n);
                for (uint32_t i = 0; i < n; ++i) {
                    MilitaryTruce t;
                    t.slot_a = r.i32();
                    t.slot_b = r.i32();
                    t.until_day = r.i64();
                    if (!r.ok()) break;
                    tmp._truces.push_back(t);
                }
                break;
            }
            case kSection_Reparations: {
                if (r.u32() != kReparationsSchema) { error = "pkmi_reparation_schema_invalid"; return false; }
                const uint32_t n = r.u32();
                if (n > kMaxRows) {
                    error = "pkmi_bad_reparations";
                    return false;
                }
                tmp._reparations.clear();
                tmp._reparations.reserve(n);
                for (uint32_t i = 0; i < n; ++i) {
                    MilitaryReparation x;
                    x.payer = r.u64();
                    x.receiver = r.u64();
                    x.installment = r.i64();
                    x.remaining = r.i32();
                    x.next_day = r.i64();
                    x.arrears = r.i64();
                    x.pending_amount = r.i64();
                    x.war_id = r.i32();
                    if (!r.ok()) break;
                    tmp._reparations.push_back(x);
                }
                break;
            }
            case kSection_BattleLog: {
                const uint32_t n = r.u32();
                if (n > (uint32_t)MILITARY_BATTLE_LOG_CAPACITY) {
                    error = "pkmi_bad_battle_log";
                    return false;
                }
                tmp._battle_log.clear();
                tmp._battle_log.reserve(n);
                for (uint32_t i = 0; i < n; ++i) {
                    MilitaryBattleLogRow b;
                    b.day = r.i64();
                    b.cell = r.i32();
                    b.war_id = r.i32();
                    b.winner_slot = r.i32();
                    b.loser_slot = r.i32();
                    b.winner_losses = r.i64();
                    b.loser_losses = r.i64();
                    b.score_gain_q16 = r.i32();
                    if (!r.ok()) break;
                    tmp._battle_log.push_back(b);
                }
                break;
            }
            case kSection_Areas: {
                const uint32_t n = r.u32();
                if (n > kMaxRows) {
                    error = "pkmi_bad_areas";
                    return false;
                }
                tmp._areas.clear();
                tmp._areas.reserve(n);
                for (uint32_t i = 0; i < n; ++i) {
                    MilitaryArea a;
                    a.id = r.i32();
                    a.owner_slot = r.i32();
                    a.last_eval_day = r.i64();
                    a.active = r.u8();
                    const uint32_t m = r.u32();
                    if (m > (uint32_t)MILITARY_MAX_AREA_CELLS) {
                        error = "pkmi_bad_area_cells";
                        return false;
                    }
                    a.cells.resize(m);
                    for (uint32_t k = 0; k < m; ++k) a.cells[k] = r.i32();
                    if (!r.ok()) break;
                    std::sort(a.cells.begin(), a.cells.end());
                    tmp._areas.push_back(std::move(a));
                }
                break;
            }
            case kSection_Policies: {
                const uint32_t n = r.u32();
                if (n > kMaxRows) {
                    error = "pkmi_bad_policies";
                    return false;
                }
                tmp._policies.clear();
                tmp._policy_handle.clear();
                tmp._policies.resize(n);
                tmp._policy_handle.assign(n, 0);
                for (uint32_t i = 0; i < n; ++i) {
                    MilitaryCountryPolicy &p = tmp._policies[i];
                    tmp._policy_handle[i] = r.u64();
                    p.target_mode = r.u8();
                    p.target_value = r.i64();
                    if (r.u8() != 2) { error = "pkmi_bad_mobilization_version"; return false; }
                    for (auto &day : p.paid) {
                        day.payroll = r.i64(); day.procurement = r.i64(); day.upkeep = r.i64();
                        if (!r.ok() || day.payroll < 0 || day.procurement < 0 || day.upkeep < 0) {
                            error = "pkmi_bad_expense_ledger"; return false;
                        }
                    }
                    const auto samples = r.u16();
                    // The archive header records the last full step. Fiscal-only days
                    // can advance up to, but never through, the next recruitment tick.
                    const auto stepped = std::max<int64_t>(0, tmp._last_day);
                    const auto max_samples = (stepped / MILITARY_RECRUIT_PERIOD) * MILITARY_RECRUIT_PERIOD;
                    if (samples > 366 || (samples && (!tmp._policy_handle[i] ||
                        int64_t(samples) - MILITARY_RECRUIT_PERIOD > max_samples))) {
                        error = "pkmi_bad_tax_window"; return false;
                    }
                    p.tax_history.resize(samples);
                    int64_t previous = 0;
                    for (auto &value : p.tax_history) {
                        value = r.i64();
                        if (!r.ok() || value < previous) { error = "pkmi_bad_tax_window"; return false; }
                        previous = value;
                    }
                    p.standing_target = r.i64();
                    p.mobilization = r.u8();
                    p.prewar_mobilization = r.u8();
                    p.wartime = r.u8();
                    p.demobilizing = r.u8();
                    if (p.standing_target < 0 || p.mobilization > 3 || p.prewar_mobilization > 3 ||
                        p.wartime > 1 || p.demobilizing > 1 || (!p.wartime && p.prewar_mobilization)) {
                        error = "pkmi_bad_mobilization"; return false;
                    }
                    p.effective_target = r.i64();
                    p.levy_enabled = r.u8();
                    p.auto_retrain = r.u8();
                    p.auto_discharge = r.u8();
                    p.quality_policy = r.u8();
                    p.wage_mode = r.u8();
                    p.wage_absolute = r.i64();
                    p.reserve_policy = r.u8();
                    if (p.reserve_policy >= tmp._catalog.reserve_days.size()) {
                        error = "pkmi_bad_reserve_policy"; return false;
                    }
                    p.procurement_share_bp = r.i32();
                    p.pay_ratio_30_q16 = r.i32();
                    p.spend_payroll_30 = r.i64();
                    p.spend_procurement_30 = r.i64();
                    p.spend_upkeep_30 = r.i64();
                    p.per_soldier_cost = r.i64();
                    if (!r.ok()) break;
                }
                break;
            }
            case kSection_BudgetEnvelope: {
                if (r.section_remaining() < sizeof(uint32_t)) {
                    error = "pkmi_bad_budget_envelope";
                    return false;
                }
                const uint32_t n = r.u32();
                if (n != tmp._policies.size() || r.section_remaining() != n * 12ULL) {
                    error = "pkmi_bad_budget_envelope";
                    return false;
                }
                for (auto &policy : tmp._policies) {
                    policy.budget_share_bp = r.i32();
                    policy.budget_wage_bp = r.i32();
                    policy.budget_upkeep_bp = r.i32();
                    if (policy.budget_share_bp < 0 || policy.budget_share_bp > 10000 ||
                        policy.budget_wage_bp < 0 || policy.budget_wage_bp > 10000 ||
                        policy.budget_upkeep_bp < 0 || policy.budget_upkeep_bp > 10000) {
                        error = "pkmi_bad_budget_envelope";
                        return false;
                    }
                }
                break;
            }
            case kSection_CellStates: {
                const uint32_t n = r.u32();
                if (n > kMaxRows) {
                    error = "pkmi_bad_cell_states";
                    return false;
                }
                tmp._cell_states.clear();
                tmp._cell_states.reserve(n);
                for (uint32_t i = 0; i < n; ++i) {
                    MilitaryCellState st;
                    st.cell = r.i32();
                    // Derived cache: restored verbatim for hash parity, then
                    // rebuilt from the economy ledger on the first step (see the
                    // writer above and `refresh_state_building_cache`).
                    for (int32_t t = 0; t < 8; ++t) st.barracks_count[t] = r.i32();
                    st.fort_tier = r.i32();
                    st.college_tier = r.i32();
                    st.paused = r.u8();
                    st.disrepair = r.u8();
                    st.pending_enlist = r.i64();
                    st.quota = r.i64();
                    st.requisition_until_day = r.i64();
                    for (int32_t k = 0; k < 3; ++k) {
                        st.construction_done_day[k] = r.i64();
                        st.construction_building[k] = r.i32();
                    }
                    if (!r.ok()) break;
                    if (st.cell < 0 || st.cell >= tmp._terrain.cell_count) {
                        error = "pkmi_bad_cell_state_cell";
                        return false;
                    }
                    tmp._cell_states.push_back(st);
                }
                std::sort(tmp._cell_states.begin(), tmp._cell_states.end(),
                          [](const MilitaryCellState &a, const MilitaryCellState &b) { return a.cell < b.cell; });
                break;
            }
