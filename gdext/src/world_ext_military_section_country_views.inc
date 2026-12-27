#include "world_ext_military_section_diplomacy_views.inc"

Dictionary DCWorldExt::get_military_report() {
    if (!_military) {
        Dictionary out = military_unavailable();
        out["configured"] = false;
        return out;
    }
    const MilitaryInspection inspection(*_military, military_executor_active());
    if (!inspection.core) return military_unavailable();
    const auto &published = inspection.published;
    const MilitaryCore *core = inspection.core;
    const MilitaryReport &report = core->report();
    Dictionary out;
    out["background_day"] = published ? published->executor_day : _military->_military_last_background_day;
    inspection.stamp(out);
    out["ok"] = true;
    out["configured"] = core->configured();
    out["day"] = report.day;
    out["military_day_ms"] = report.day_ms;
    out["armies_active"] = static_cast<int64_t>(report.armies_active);
    out["armies_moving"] = static_cast<int64_t>(report.armies_moving);
    out["engagements_active"] = static_cast<int64_t>(report.engagements_active);
    out["astar_expansions"] = report.astar_expansions;
    out["area_evals"] = static_cast<int64_t>(report.area_evals);
    out["threat_field_cells"] = static_cast<int64_t>(report.threat_field_cells);
    out["convoys_due"] = static_cast<int64_t>(report.convoys_due);
    out["convoy_hops"] = report.convoy_hops;
    out["front_edges_touched"] = static_cast<int64_t>(report.front_edges_touched);
    out["vision_patch_cells"] = static_cast<int64_t>(report.vision_patch_cells);
    out["event_coalesced"] = static_cast<int64_t>(report.event_coalesced);
    out["reconcile_delta"] = report.reconcile_delta;
    // Physical maintenance (design §5). These were exported only on the DAILY
    // return dict, so every reader of `get_military_report()` - the panel, the
    // long-run probe - saw nothing and could not tell "the channel is idle" from
    // "the numbers are not published".
    out["maintenance_spend"] = report.maintenance_spend;
    out["maintenance_need_goods"] = report.maintenance_need_goods;
    out["maintenance_met_goods"] = report.maintenance_met_goods;
    out["maintenance_backlog"] = report.maintenance_backlog;
    out["maintenance_rows"] = static_cast<int64_t>(report.maintenance_rows);
    out["maintenance_disrepair_rows"] = static_cast<int64_t>(report.maintenance_disrepair_rows);
    out["maintenance_ms"] = report.maintenance_ms;
    out["intents_emitted"] = static_cast<int64_t>(report.intents_emitted);
    out["wars_active"] = static_cast<int64_t>(report.wars_active);
    out["soldiers_total"] = report.soldiers_total;
    out["idle"] = report.idle != 0;
    // State building cache diagnostics (requirement 6.4). They are transient:
    // a nonzero `state_cache_repairs` means "the economy ledger disagreed with
    // the cache on this day", not "the save is broken".
    out["state_cache_repairs"] = static_cast<int64_t>(report.state_cache_repairs);
    out["state_ledger_unmapped"] = static_cast<int64_t>(report.state_ledger_unmapped);
    out["state_role_mismatch"] = static_cast<int64_t>(report.state_role_mismatch);
    out["configured_units"] = static_cast<int64_t>(core->catalog().units.size());
    out["catalog_hash"] = static_cast<int64_t>(core->catalog().hash);
    out["last_step_day"] = published ? published->last_step_day : _military->_military_last_step_day;
    out["sequence_cursor"] = published ? published->sequence : _military->_military_sequence;
    out["pending_intents"] = published ? published->pending_intents : static_cast<int64_t>(_military->_military_pending_intents.size());
    out["ledger_received"] = core->_ledger_received;
    out["ledger_consumed"] = core->_ledger_consumed;
    out["ledger_intercepted_in"] = core->_ledger_intercepted_in;
    out["ledger_intercepted_out"] = core->_ledger_intercepted_out;
    out["ledger_returned"] = core->_ledger_returned;
    out["ledger_stock"] = core->ledger_stock_total();
    out["ledger_transit"] = core->ledger_transit_total();
    out["has_terrain"] = core->terrain().cell_count > 0;
    out["cell_count"] = static_cast<int64_t>(core->terrain().cell_count);
    out["state_hash"] = published ? published->state_hash : static_cast<int64_t>(core->state_hash() & 0x7fffffffffffffffll);
    out["render_revision"] = published ? published->revision : _military->_military_render_revision;
    return out;
}

Dictionary DCWorldExt::get_military_daily_result() const {
    if (military_executor_active()) {
        if (const auto published = _military->read()) {
            Dictionary daily = published->result.duplicate(false);
            daily.erase("_declarations");
            return daily.duplicate(true);
        }
    }
    return {};
}

PackedInt64Array DCWorldExt::capture_military_event_progress() const {
    PackedInt64Array out;
    if (!_military) return out;
    const bool active = military_executor_active();
    const auto published = active ? _military->read() : nullptr;
    if (active && !published) return out;
    out.append(published ? published->event_cursor : _military->event_cursor);
    out.append(published ? published->event_tick : _military->event_tick);
    out.append(published ? published->events_forwarded : _military->events_forwarded);
    return out;
}

bool DCWorldExt::restore_military_event_progress(const PackedInt64Array &progress) {
    if (!_military || military_executor_active() || progress.size() != 3 ||
        progress[0] < 0 || progress[1] < -1 || progress[2] < 0) return false;
    _military->event_cursor = progress[0];
    _military->event_tick = progress[1];
    _military->events_forwarded = progress[2];
    return true;
}

// Physical maintenance view (design §4 / D7). Read-only: it never mutates the
// core, never books a purchase and never touches the ledger. Everything is a
// Packed array of the same length so the panel can render a table from one poll.
Dictionary DCWorldExt::get_military_maintenance_snapshot(int64_t country) const {
    if (!_military) return military_unavailable();
    const MilitaryInspection inspection(*_military, military_executor_active());
    if (!inspection.core) return military_unavailable();
    const MilitaryCore *core = inspection.core;
    PackedInt32Array out_country, out_cell, out_kind, out_object, out_ratio,
        out_days, out_disrepair, out_reason;
    PackedInt64Array out_units, out_need, out_stock, out_inbound;
    // `country` follows the facade contract: 0 or -1 means "every country", a
    // positive handle filters to that payer. The GDScript facade probes this
    // method's arity and passes -1 for "all", so both spellings must work.
    const int32_t only_slot = country <= 0
        ? -1 : core->country_slot_for_handle(static_cast<uint64_t>(country));
    const std::vector<MilitaryMaintenanceRow> &rows = core->maintenance_rows();
    for (size_t row_index = 0; row_index < rows.size(); ++row_index) {
        const MilitaryMaintenanceRow &row = rows[row_index];
        if (only_slot >= 0 && row.country_slot != only_slot) continue;
        const std::vector<MilitaryRepairMaterial> *recipe = nullptr;
        if (row.kind == 0) {
            if (row.object_id >= 0 && row.object_id < (int32_t)core->catalog().state_buildings.size())
                recipe = &core->catalog().state_buildings[(size_t)row.object_id].repair_materials;
        } else if (row.object_id >= 0 && row.object_id < (int32_t)core->catalog().units.size()) {
            recipe = &core->catalog().units[(size_t)row.object_id].repair_materials;
        }
        int64_t daily = 0, stock = 0, inbound = 0;
        if (recipe != nullptr) {
            for (const MilitaryRepairMaterial &mat : *recipe) {
                if (mat.good < 0 || mat.rate_q32 <= 0) continue;
                const int64_t per_day = row.kind == 0
                                            ? mat.rate_q32 * (int64_t)std::max(0, row.units)
                                            : (mat.rate_q32 * (int64_t)std::max(0, row.units)) / 100;
                daily += per_day >> 32;
                stock += std::max<int64_t>(0, core->stock_get(row.holder_kind, row.holder,
                                                              row.country_slot, mat.good));
                for (const MilitaryShipment &shipment : core->shipments()) {
                    if (shipment.dest_kind != row.holder_kind || shipment.dest != row.holder ||
                        shipment.country_slot != row.country_slot || shipment.good != mat.good)
                        continue;
                    inbound += std::max<int64_t>(0, shipment.qty);
                }
                for (const MilitaryPurchaseOrder &order : core->purchase_orders()) {
                    if (order.channel != 1 || order.dest_kind != row.holder_kind ||
                        order.dest != row.holder || order.stock_good != mat.good)
                        continue;
                    inbound += std::max<int64_t>(0, order.intent.count);
                }
            }
        }
        int32_t reason = 0;
        if (daily > 0 && stock <= 0) reason = inbound > 0 ? 3 : 1;
        // Diagnostic only (design R1): when the buy pass also refused this row,
        // report WHY. 4 = no spendable cash, 5 = no reachable market row,
        // 6 = an order was queued (so the failure is downstream, at settlement).
        if (daily > 0 && stock <= 0) {
            const std::vector<uint8_t> &buy = core->maintenance_buy_state();
            if (row_index < buy.size()) {
                // Folded back into the PUBLISHED 0..3 contract (design D7) so the
                // panel never sees an undocumented code: 1 = no stock/market,
                // 2 = budget, 3 = transport. The finer internal states (1 no cash,
                // 4 no reachable market row, 5 ordered but unsettled) are what the
                // comment above records.
                const uint8_t state = buy[row_index];
                if (state == 1) reason = 2;
                else if (state == 4) reason = 1;
                else if (state == 5) reason = 3;
            }
        }
        out_country.push_back(row.country_slot);
        out_cell.push_back(row.cell);
        out_kind.push_back((int32_t)row.kind);
        out_object.push_back(row.object_id);
        out_units.push_back((int64_t)row.units);
        out_need.push_back(daily);
        out_stock.push_back(stock);
        out_inbound.push_back(inbound);
        out_ratio.push_back(row.ratio_bp);
        out_days.push_back(daily > 0 ? (int32_t)std::min<int64_t>(INT32_MAX,
                                                                 (stock + inbound) * 10 / daily)
                                     : -1);
        out_disrepair.push_back(row.disrepair ? 1 : 0);
        out_reason.push_back(reason);
    }
    Dictionary out;
    inspection.stamp(out);
    out["ok"] = true;
    out["country_slot"] = out_country;
    out["cell"] = out_cell;
    out["kind"] = out_kind;
    out["object_id"] = out_object;
    out["units"] = out_units;
    out["daily_need_goods"] = out_need;
    out["stock_goods"] = out_stock;
    out["inbound_goods"] = out_inbound;
    out["ratio_bp"] = out_ratio;
    out["days_cover_x10"] = out_days;
    out["disrepair"] = out_disrepair;
    out["shortage_reason"] = out_reason;
    return out;
}

Dictionary DCWorldExt::get_military_country_snapshot(int64_t country) const {
    if (!_military) return military_unavailable();
    const MilitaryInspection inspection(*_military, military_executor_active());
    if (!inspection.core) return military_unavailable();
    const MilitaryCore *core = inspection.core;
    const int32_t slot = core->country_slot_for_handle(static_cast<uint64_t>(country));
    if (slot < 0) return military_fail("military_country_slot_unknown");
    Dictionary out;
    inspection.stamp(out);
    out["ok"] = true;
    out["country"] = static_cast<int64_t>(core->country_handle_for_slot(slot));
    out["country_slot"] = static_cast<int64_t>(slot);
    if (inspection.published && inspection.published->result.has("_declarations")) {
        const Dictionary declarations = inspection.published->result["_declarations"];
        if (int64_t(declarations["country"]) == country) out["declarations"] = declarations.duplicate(true);
    }
    const auto &daily = core->report();
    const auto receipt = daily.personnel.find(uint64_t(country));
    const bool current = (!inspection.published || daily.day == inspection.published->published_day) &&
        receipt != daily.personnel.end();
    out["settled_recruits"] = current ? receipt->second.recruited : 0;
    out["settled_discharges"] = current ? receipt->second.discharged : 0;
    out["armies"] = military_army_rows(inspection, country);
    Dictionary claims;
    if (slot == core->_exploration_observer_slot) for (const auto &[owner, cells] : core->_known_claims) {
        PackedInt32Array choices;
        choices.resize(int64_t(cells.size()));
        std::copy(cells.begin(), cells.end(), choices.ptrw());
        claims[owner] = choices;
    }
    out["known_claims"] = claims;

    std::map<int32_t, std::map<int32_t, int64_t>> units_by_army;
    const auto &personnel = core->lots();
    for (size_t i = 0; i < personnel.active.size(); ++i) {
        if (personnel.active[i] && personnel.country_slot[i] == slot && personnel.location_kind[i] == MILITARY_LOT_ARMY)
            units_by_army[personnel.location[i]][personnel.unit_type[i]] += personnel.count[i];
    }
    PackedInt32Array rally_cells;
    for (int c = 0; c < core->terrain().cell_count; ++c)
        if (core->rally_eligible(slot, c, core->last_digest())) rally_cells.push_back(c);
    out["rally_cells"] = rally_cells;
    Array corps, templates;
    for (const auto &row : core->_corps) {
        if (row.country != static_cast<uint64_t>(country)) continue;
        Dictionary entry;
        entry["id"] = int64_t(row.id);
        entry["country"] = country;
        entry["front_id"] = int64_t(row.front);
        entry["recalling"] = row.recalling;
        entry["opening"] = row.opening;
        entry["activity"] = int32_t(row.activity);
        Array blockers;
        constexpr const char *factors[] = {"supply", "ration", "organization", "morale"};
        for (size_t i = 0; i < row.blocked_q16.size(); ++i) {
            if (row.blocked_q16[i] < 0) continue;
            Dictionary blocker;
            blocker["reason"] = String(factors[i]);
            blocker["actual_q16"] = row.blocked_q16[i];
            blocker["required_q16"] = row.resume_q16;
            blockers.push_back(blocker);
        }
        entry["order_blockers"] = blockers;
        entry["rally_cell"] = row.rally_cell;
        entry["effective_rally_cell"] = core->corps_rally(row, core->last_digest());
        entry["priority"] = int32_t(row.priority);
        String name;
        for (auto c : row.name) name += String::chr(c);
        entry["name"] = name;
        PackedInt32Array quotas;
        int64_t total = 0;
        for (auto value : military_establishment_wire(row, int32_t(core->catalog().units.size())))
            quotas.push_back(value);
        for (size_t i = 1; i < row.quotas.size(); i += 2) total += row.quotas[i];
        int64_t effective_total = 0;
        int32_t primary_unit = -1;
        int64_t primary_heads = -1;
        for (size_t i = 0; i + 1 < row.quotas.size(); i += 2) {
            effective_total += core->quota_heads(row, i);
            if (row.quotas[i + 1] > primary_heads) {
                primary_heads = row.quotas[i + 1];
                primary_unit = row.quotas[i];
            }
        }
        int32_t service_type = 2; // 0 = militia, 1 = conscript, 2 = standing
        int32_t max_org_q16 = MILITARY_Q;
        if (primary_unit >= 0 && static_cast<size_t>(primary_unit) < core->catalog().units.size()) {
            const auto &ut = core->catalog().units[static_cast<size_t>(primary_unit)];
            if (ut.is_default_militia) {
                service_type = 0;
                max_org_q16 = (MILITARY_Q * 60 + 50) / 100;
            } else if (ut.mobilized) {
                service_type = 1;
                max_org_q16 = (MILITARY_Q * 80 + 50) / 100;
            }
        }
        entry["int_pairs"] = quotas;
        // How much of each mixed piece the body actually holds, in q16.
        PackedInt32Array gear_held;
        for (auto value : core->corps_gear_held(row, slot)) gear_held.push_back(value);
        entry["gear_held"] = gear_held;
        entry["target_heads"] = total;
        entry["effective_target_heads"] = effective_total;
        entry["service_type"] = service_type;
        entry["max_organization_q16"] = max_org_q16;
        entry["quota_daily_cost"] = row.quota_daily_cost;
        if (!row.is_template) {
            if (slot == core->_exploration_observer_slot) {
                Dictionary deployments;
                for (const auto &quote : row.deployments) {
                    Dictionary estimate;
                    estimate["status"] = String(quote.status);
                    estimate["days"] = quote.days;
                    estimate["daily_cost"] = quote.daily_cost;
                    estimate["daily_rations"] = quote.daily_rations;
                    estimate["ration_delta"] = quote.ration_delta;
                    deployments[int64_t(quote.front)] = estimate;
                }
                entry["deployments"] = deployments;
            }
            const MilitaryCorpsStrength strength = core->corps_strength(row);
            entry["power"] = strength.now;
            entry["power_full"] = strength.full;
            entry["power_short_heads"] = strength.short_heads;
            entry["power_short_gear"] = strength.short_gear;
            entry["power_short_condition"] = strength.short_condition;
            entry["fill_status"] = row.fill_status;
            entry["fill_days"] = row.fill_days;
            entry["organization_q16"] = row.organization;
            entry["supply_q16"] = row.supply;
            entry["morale_q16"] = row.morale;
            entry["ration_q16"] = row.ration;
            entry["pay_ratio_q16"] = row.pay_ratio;
            entry["arrived_30"] = row.recent.joined;
            entry["losses_30"] = row.recent.lost;
            entry["paid_payroll_30"] = row.recent.payroll;
            Array history;
            for (auto it = row.history.rbegin(); it != row.history.rend(); ++it) {
                Dictionary sample;
                sample["day"] = it->day;
                sample["arrived"] = it->joined;
                sample["lost"] = it->lost;
                sample["payroll"] = it->payroll;
                history.push_back(sample);
            }
            entry["history"] = history;
        }
        if (row.is_template) entry["template_locked"] = row.template_locked;
        PackedInt64Array members;
        int64_t actual = 0, scouting = 0, marching = 0;
        int32_t anchor = -1, scout_cell = -1, primary_stance = 0;
        std::array<int64_t, MILITARY_MAX_SUPPLY_CLASSES> corps_supply_stock{};
        std::array<int64_t, MILITARY_MAX_SUPPLY_CLASSES> corps_supply_need{};
        const MilitaryCatalog &cat = core->catalog();
        const int32_t ration_per_head_q16 =
            cat.ration_need_per_head_q16 > 0 ? cat.ration_need_per_head_q16 : MILITARY_Q;
        std::map<int32_t, int64_t> composition;
        for (auto handle : row.armies) {
            int32_t army = -1;
            if (!core->resolve_army(handle, army)) continue;
            members.push_back(int64_t(handle));
            const auto &a = core->armies();
            if (members.size() == 1) primary_stance = int32_t(a.stance[army]);
            const int64_t army_heads = a.cached_headcount[army];
            actual += army_heads;
            if (core->exploration_is_live_for_army(army)) {
                scouting += army_heads;
                scout_cell = a.cell[army];
            } else if (anchor < 0) anchor = a.cell[army];
            if (a.mission[army] == MILITARY_MISSION_MOVE) marching += army_heads;
            for (auto [unit, count] : units_by_army[army]) composition[unit] += count;
            if (army_heads > 0) {
                const bool in_combat = a.engagement[army] >= 0;
                int64_t per_head = in_combat ? ((int64_t)ration_per_head_q16 * 5) >> 2 : ration_per_head_q16;
                corps_supply_need[MILITARY_SUPPLY_RATION] += std::max<int64_t>(1, (army_heads * per_head) >> 16);
                core->add_gear_supply(army, army_heads, corps_supply_need, false);
                for (int32_t cls = 0; cls < MILITARY_MAX_SUPPLY_CLASSES; ++cls) {
                    corps_supply_stock[static_cast<size_t>(cls)] +=
                        core->stock_units(slot, MILITARY_LOT_ARMY, army, cls);
                }
            }
        }
        PackedInt64Array supply_days;
        PackedInt64Array supply_need;
        supply_days.resize(MILITARY_MAX_SUPPLY_CLASSES);
        supply_need.resize(MILITARY_MAX_SUPPLY_CLASSES);
        for (int32_t cls = 0; cls < MILITARY_MAX_SUPPLY_CLASSES; ++cls) {
            const int64_t need = corps_supply_need[static_cast<size_t>(cls)];
            supply_need[cls] = need;
            supply_days[cls] = need > 0 ? (corps_supply_stock[static_cast<size_t>(cls)] / need) : -1;
        }
        entry["stance"] = primary_stance;
        entry["supply_days"] = supply_days;
        entry["supply_daily_need"] = supply_need;
        PackedInt64Array actual_pairs;
        for (auto [unit, count] : composition) {
            actual_pairs.push_back(unit);
            actual_pairs.push_back(count);
        }
        entry["actual_pairs"] = actual_pairs;
        entry["anchor_cell"] = anchor >= 0 ? anchor : scout_cell;
        entry["scout_cell"] = scout_cell;
        entry["scouting_heads"] = scouting;
        entry["marching_heads"] = marching;
        if (!row.is_template) {
            MilitaryCommand probe;
            probe.country = row.country;
            probe.other = row.id;
            probe.op = MCMD_CORPS_HOLD;
            const char *reason = core->field_order_error(probe);
            entry["field_error"] = String(reason ? reason : "");
            probe.op = MCMD_CORPS_SPLIT;
            probe.count = 1;
            reason = core->field_order_error(probe);
            entry["split_error"] = String(reason ? reason : "");
            probe.op = MCMD_CORPS_EXPLORE;
            probe.count = 0;
            probe.cell = anchor >= 0 ? anchor : scout_cell;
            probe.radius = 1;
            reason = core->field_order_error(probe);
            entry["explore_error"] = String(reason ? reason : "");
        }
        entry["army_handles"] = members;
        entry["actual_heads"] = actual;
        int64_t incoming = 0;
        for (auto handle : row.incoming) {
            int32_t army = -1;
            if (core->resolve_army(handle, army)) incoming += core->armies().cached_headcount[army];
        }
        for (const auto &move : row.transfers) if (!move.course) incoming += move.heads;
        int64_t studying = 0, waiting = 0, frozen = 0;
        for (const auto &order : core->training()) if (order.corps == row.id) {
            const int controller = core->controller_of(order.cell);
            if (controller >= 0 && controller != slot) frozen += order.count;
            else if (order.days_done == order.days_total) waiting += order.count;
            else studying += order.count;
        }
        entry["training_heads"] = studying;
        entry["ready_heads"] = waiting;
        entry["frozen_heads"] = frozen;
        entry["unscheduled_heads"] = std::max<int64_t>(0, total - actual - incoming - studying - waiting - frozen);
        entry["incoming_heads"] = incoming;
        entry["closing"] = row.closing;
        int64_t returning = 0;
        for (const auto &move : row.returns) returning += move.count;
        entry["returning_heads"] = returning;
        entry["unassigned_heads"] = std::max<int64_t>(0, total - actual - incoming);
        (row.is_template ? templates : corps).push_back(entry);
    }
    out["corps"] = corps;
    out["corps_templates"] = templates;
    publish_open_front_options(*core, slot, out);

    // ---- force overview ----
    int64_t militia = 0, trained = 0, in_armies = 0, garrisoned = 0;
    const MilitaryLotStore &lots = core->lots();
    for (size_t i = 0; i < lots.active.size(); ++i) {
        if (!lots.active[i] || lots.count[i] <= 0) continue;
        if (lots.country_slot[i] != slot) continue;
        const int32_t unit = lots.unit_type[i];
        const bool is_militia = unit >= 0 &&
            unit < static_cast<int32_t>(core->catalog().units.size()) &&
            core->catalog().units[static_cast<size_t>(unit)].is_default_militia != 0;
        if (is_militia) militia += lots.count[i];
        else trained += lots.count[i];
        if (lots.location_kind[i] == MILITARY_LOT_ARMY) in_armies += lots.count[i];
        else garrisoned += lots.count[i];
    }
    for (const auto &group : core->_corps) if (group.country == core->country_handle_for_slot(slot)) {
        for (const auto &move : group.transfers) {
            if (move.course) continue;
            in_armies += move.heads;
            if (core->catalog().units[move.unit].is_default_militia) militia += move.heads;
            else trained += move.heads;
        }
    }
    int64_t training = 0;
    for (const MilitaryTrainingOrder &order : core->training()) {
        if (order.country_slot == slot) training += std::max<int64_t>(0, order.count);
    }
    out["soldiers_total"] = core->country_soldiers(slot);
    out["soldiers_militia_reserve"] = core->mobilizable_militia_quota(slot);
    out["can_declare_force"] = core->can_declare_with_force(slot);
    out["soldiers_militia"] = militia;
    out["soldiers_trained"] = trained;
    out["soldiers_garrisoned"] = garrisoned;
    out["soldiers_in_armies"] = in_armies;
    out["soldiers_training"] = training;

    // ---- policy / target / config ----
    const std::vector<MilitaryCountryPolicy> &policies = core->policies();
    if (static_cast<size_t>(slot) < policies.size()) {
        const MilitaryCountryPolicy &policy = policies[static_cast<size_t>(slot)];
        out["has_policy"] = true;
        out["target_mode"] = static_cast<int64_t>(policy.target_mode);
        out["target_value"] = policy.target_value;
        out["effective_target"] = policy.effective_target;
        out["standing_target"] = policy.standing_target;
        out["mobilization"] = int32_t(policy.mobilization);
        out["demobilizing"] = policy.demobilizing != 0;
        out["enlisting_heads"] = policy.enlisting_heads;
        out["outgoing_heads"] = policy.outgoing_heads;
        Array previews;
        if (policy.preview_ready) for (const auto &r : policy.preview) {
            Dictionary option;
            option["target"] = r.target;
            option["recruits"] = r.recruits;
            option["employed"] = r.employed;
            option["release"] = r.release;
            option["field_limit"] = r.field_limit;
            option["daily_cost_delta"] = r.daily_cost_delta;
            option["ration_delta"] = r.ration_delta;
            option["training_days"] = r.training_days;
            option["cash_short"] = r.cash_short;
            option["ration_short"] = r.ration_short;
            option["posts_short"] = r.posts_short;
            previews.push_back(option);
        }
        out["mobilization_preview"] = previews;
        out["local_muster_limit"] = policy.local_muster_limit;
        out["levy_enabled"] = policy.levy_enabled != 0;
        out["auto_retrain"] = policy.auto_retrain != 0;
        out["auto_discharge"] = policy.auto_discharge != 0;
        out["quality_policy"] = static_cast<int64_t>(policy.quality_policy);
        out["wage_mode"] = static_cast<int64_t>(policy.wage_mode);
        out["wage_absolute"] = policy.wage_absolute;
        PackedInt32Array reserve_days;
        for (auto days : core->catalog().reserve_days) reserve_days.push_back(days);
        Array coverage;
        for (int32_t cls = 0; cls < MILITARY_MAX_SUPPLY_CLASSES; ++cls) {
            const auto &metric = policy.coverage[cls];
            if (!metric.daily_need) continue;
            Dictionary item;
            item["class_id"] = cls;
            item["daily_need"] = metric.daily_need;
            item["fulfilled"] = metric.fulfilled;
            item["remaining"] = metric.remaining;
            item["least_days"] = metric.least_days;
            item["weakest_cell"] = metric.weakest_cell;
            coverage.push_back(item);
        }
        Dictionary network;
        Array inventory;
        for (const auto &[good, metric] : core->inventory_by_good(slot)) {
            Dictionary item;
            item["good"] = good;
            item["local"] = metric.local;
            item["warehouse"] = metric.warehouse;
            item["carriers"] = metric.carriers;
            item["transit"] = metric.transit;
            item["ordered"] = metric.ordered;
            item["blocked"] = metric.blocked;
            item["delayed"] = metric.delayed;
            item["earliest"] = metric.earliest;
            inventory.push_back(item);
        }
        network["inventory"] = inventory;
        Array batches;
        for (const auto &shipment : core->shipments()) {
            if (shipment.country_slot != slot || shipment.qty <= 0) continue;
            Dictionary batch;
            batch["id"] = int64_t(shipment.id);
            batch["good"] = shipment.good;
            batch["qty"] = shipment.qty;
            batch["origin"] = shipment.origin_cell;
            batch["current"] = shipment.current_cell;
            batch["destination"] = shipment_dest_cell(*core, shipment);
            batch["departed"] = shipment.departure_day;
            batch["eta"] = shipment.eta_day;
            batch["blocked_days"] = shipment.blocked_days;
            batch["status"] = shipment.blocked_days > 0 ? "blocked" :
                shipment.eta_day <= core->last_day() ? "delayed" : "in_transit";
            batches.push_back(batch);
        }
        network["batches"] = batches;
        Array deliveries;
        if (!inspection.published || daily.day == inspection.published->published_day) {
            for (const auto &delivery : daily.deliveries) {
                if (delivery.country != slot) continue;
                Dictionary row;
                row["id"] = int64_t(delivery.batch);
                row["army"] = int64_t(delivery.army);
                row["class_id"] = delivery.supply_class;
                row["good"] = delivery.good;
                row["qty"] = delivery.quantity;
                row["departed"] = delivery.departed;
                deliveries.push_back(row);
            }
        }
        network["deliveries"] = deliveries;
        out["supply_network"] = network;
        out["reserve_coverage"] = coverage;
        out["reserve_options"] = reserve_days;
        out["reserve_policy"] = int32_t(policy.reserve_policy);
        out["reserve_target_days"] = core->catalog().reserve_days[policy.reserve_policy];
        out["procurement_share_bp"] = static_cast<int64_t>(policy.procurement_share_bp);
        // ---- budget envelope (任务 6). `budget_enabled == false` is the
        // documented "no envelope" state: the panel keeps the read-only block
        // and the native settlement keeps the legacy cash-driven path, so both
        // sides agree on what an absent policy means.
        out["budget_share_bp"] = static_cast<int64_t>(policy.budget_share_bp);
        out["budget_enabled"] = policy.budget_share_bp > 0;
        out["budget_wage_bp"] = static_cast<int64_t>(policy.budget_wage_bp);
        out["budget_upkeep_bp"] = static_cast<int64_t>(policy.budget_upkeep_bp);
        // The channel ceilings need the envelope base, which is the country's
        // committed treasury cash (需求 5.1). Publish the split so the panel and
        // the settlement cannot drift apart.
        const MilitaryCore::MilitaryBudgetSplit split =
            core->budget_split(slot, core->last_country_cash(slot));
        out["budget_envelope_daily"] = split.envelope_daily;
        out["budget_wage_daily"] = split.enabled ? split.wage_ceiling : -1;
        out["budget_upkeep_daily"] = split.enabled ? split.upkeep_ceiling : -1;
        out["budget_procurement_daily"] = split.enabled ? split.procurement_ceiling : -1;
        out["pay_ratio_30_q16"] = static_cast<int64_t>(policy.pay_ratio_30_q16);
        const auto paid = policy.paid_window();
        out["planned_payroll_30"] = policy.spend_payroll_30;
        out["payroll_paid_today"] = policy.paid.front().payroll;
        out["procurement_paid_today"] = policy.paid.front().procurement;
        out["upkeep_paid_today"] = policy.paid.front().upkeep;
        out["spend_payroll_30"] = paid.payroll;
        out["spend_procurement_30"] = paid.procurement;
        out["spend_upkeep_30"] = paid.upkeep;
        // ---- budget settlement outcome (任务 7 / 需求 5.2, 5.3, 7.1) -------
        // Per-step, non-cumulative: these describe the LAST settled day, so the
        // panel paints today's shortfall/overspend and forgets it tomorrow. All
        // six stay 0 when the country has no envelope.
        out["budget_wage_demand"] = policy.wage_demand;
        out["budget_wage_arrears"] = policy.wage_arrears;
        out["budget_wage_overspend"] = policy.wage_overspend;
        out["budget_upkeep_demand"] = policy.upkeep_demand;
        out["budget_upkeep_arrears"] = policy.upkeep_arrears;
        out["budget_upkeep_overspend"] = policy.upkeep_overspend;
        // ---- procurement quota outcome (任务 8 / 需求 5.4, 6.2, 7.1) ------
        // `procurement_budget_used` is money committed to markets on the last
        // procurement pass, read off the same `cost` the intents carry, so it
        // reconciles with the treasury one-for-one. `procurement_deferred_units`
        // is the need-unit gap the QUOTA refused (not the gap no market could
        // fill), which is what the panel labels 待购. Both stay 0 with no
        // envelope, so a country without budget control looks exactly as before.
        out["budget_procurement_used"] = policy.procurement_budget_used;
        out["budget_procurement_deferred_units"] = policy.procurement_deferred_units;
        out["per_soldier_cost"] = policy.per_soldier_cost;
        // The per-head DAILY WAGE both pay paths use (army-pay contract §2.2):
        // ABSOLUTE takes the policy value, AUTO is living cost x the MSTAT_WAGE
        // stat. `country_soldier_living_cost` is the input the AUTO branch reads,
        // published so a test can recompute the same number instead of guessing.
        out["daily_wage"] = core->soldier_daily_wage(slot);
        out["soldier_living_cost"] = core->soldier_living_cost(slot);
    } else {
        out["has_policy"] = false;
    }

    // ---- barracks (cell states + posts) ----
    Array barracks;
    int64_t posts_total = 0;
    const std::vector<MilitaryCellState> &states = core->cell_states();
    for (const MilitaryCellState &state : states) {
        const auto &owners = core->last_digest().cell_owner_slot;
        if (size_t(state.cell) >= owners.size() || owners[state.cell] != slot) continue;
        int32_t building_count = 0;
        for (int32_t tier = 0; tier < 8; ++tier) building_count += state.barracks_count[tier];
        const int32_t posts = core->posts_for_cell(state.cell, slot);
        if (building_count == 0 && posts == 0 && state.quota == 0) continue;
        Dictionary row;
        row["cell"] = static_cast<int64_t>(state.cell);
        row["post_count"] = static_cast<int64_t>(posts);
        int64_t seats = 0;
        for (const auto &course : core->training()) if (course.cell == state.cell && course.country_slot == slot)
            seats += course.count;
        row["present"] = seats;
        row["open"] = std::max<int64_t>(0, posts - seats);
        row["quota"] = state.quota;
        row["pending_enlist"] = state.pending_enlist;
        row["paused"] = state.paused != 0;
        row["disrepair"] = state.disrepair != 0;
        row["fort_tier"] = static_cast<int64_t>(state.fort_tier);
        row["college_tier"] = static_cast<int64_t>(state.college_tier);
        barracks.push_back(row);
        posts_total += posts;
    }
    out["barracks"] = barracks;
    out["post_count"] = posts_total;

    // ---- garrison cells: every cell where this country holds garrison heads.
    // A stationed army is destroyed and becomes garrison lots, so the map's
    // "garrisoned" tag must read this list, not only the live armies.
    {
        std::vector<int32_t> garrison_cells;
        const MilitaryLotStore &lots = core->lots();
        for (size_t i = 0; i < lots.active.size(); ++i) {
            if (!lots.active[i] || lots.count[i] <= 0) continue;
            if (lots.location_kind[i] != (uint8_t)MILITARY_LOT_GARRISON) continue;
            if (lots.country_slot[i] != slot) continue;
            garrison_cells.push_back(lots.location[i]);
        }
        std::sort(garrison_cells.begin(), garrison_cells.end());
        garrison_cells.erase(std::unique(garrison_cells.begin(), garrison_cells.end()),
                             garrison_cells.end());
        PackedInt32Array packed;
        packed.resize(static_cast<int64_t>(garrison_cells.size()));
        for (int64_t i = 0; i < packed.size(); ++i)
            packed[i] = garrison_cells[static_cast<size_t>(i)];
        out["garrison_cells"] = packed;
    }

    // ---- training queue ----
    Array queue;
    for (const MilitaryTrainingOrder &order : core->training()) {
        if (order.country_slot != slot) continue;
        Dictionary row;
        row["id"] = static_cast<int64_t>(order.id);
        row["corps_id"] = static_cast<int64_t>(order.corps);
        row["cell"] = static_cast<int64_t>(order.cell);
        row["from_unit"] = static_cast<int64_t>(order.from_unit);
        row["to_unit"] = static_cast<int64_t>(order.to_unit);
        row["count"] = order.count;
        row["days_total"] = static_cast<int64_t>(order.days_total);
        row["days_done"] = static_cast<int64_t>(order.days_done);
        row["equipment_ready"] = order.equipment_ready != 0;
        row["quality_q8"] = static_cast<int64_t>(order.quality_q8);
        queue.push_back(row);
    }
    out["training"] = queue;

    // ---- wars ----
    Array wars;
    std::map<int32_t, int> war_rows;
    for (const MilitaryWar &war : core->wars()) {
        if (!war.active) continue;
        if (war.attacker_slot != slot && war.defender_slot != slot) continue;
        const bool attacker = war.attacker_slot == slot;
        const int32_t sign = attacker ? 1 : -1;
        const int64_t our_losses = attacker ? war.attacker_losses : war.defender_losses;
        const int64_t their_losses = attacker ? war.defender_losses : war.attacker_losses;
        const int32_t score = static_cast<int32_t>(core->war_score(war.id, slot));
        Dictionary score_parts;
        score_parts["battle"] = static_cast<int64_t>(war.score_battle_q16 * sign);
        score_parts["occupation"] = static_cast<int64_t>(war.score_occupation_q16 * sign);
        score_parts["casualties"] = static_cast<int64_t>(war.score_casualties_q16() * sign);
        Dictionary row;
        row["war_id"] = static_cast<int64_t>(war.id);
        row["attacker_slot"] = static_cast<int64_t>(war.attacker_slot);
        row["defender_slot"] = static_cast<int64_t>(war.defender_slot);
        row["start_day"] = war.start_day;
        row["score_q16"] = static_cast<int64_t>(score);
        row["score_parts"] = score_parts;
        row["archived_battle_q16"] = static_cast<int64_t>(war.archived_battle_q16 * sign);
        row["archived_occupation_q16"] = static_cast<int64_t>(war.archived_occupation_q16 * sign);
        row["global_occupation_q16"] = static_cast<int64_t>(war.global_occupation_q16 * sign);
        row["casualty_baseline"] = war.casualty_baseline;
        const auto &aim = war.aims[attacker ? 0 : 1];
        row["aim"] = int32_t(aim.kind);
        row["aim_value"] = aim.value;
        row["aim_progress_bp"] = aim.progress_bp;
        row["aim_obsolete"] = aim.obsolete;
        row["recommended_front"] = int64_t(aim.suggested_front);
        Dictionary term;
        term["kind"] = "white";
        if (aim.draft_ready) {
            if (aim.kind == MPEACE_CEDE_CELL) { term["kind"] = "cede"; term["cell"] = aim.value; }
            if (aim.kind == MPEACE_LUMP_SUM) { term["kind"] = "lump_sum"; term["amount"] = aim.value; }
            if (aim.kind == MPEACE_ANNEX) term["kind"] = "annex";
        }
        row["recommended_term"] = term;
        row["attacker_losses"] = war.attacker_losses;
        row["defender_losses"] = war.defender_losses;
        row["fully_occupied"] = (attacker ? war.fully_occupied_since_b
                                         : war.fully_occupied_since_a) >= 0;
        row["coalition_id"] = static_cast<int64_t>(war.coalition_id);
        row["lead_war_id"] = static_cast<int64_t>(war.lead_war_id);
        row["join_reason"] = static_cast<int32_t>(war.join_reason);
        row["coalition_size"] = int64_t(std::count_if(core->wars().begin(), core->wars().end(),
            [&](const MilitaryWar &w) { return w.active && w.coalition_id == war.coalition_id; }));
        if (const DiplomacyProposal *incoming = core->peace_offer(war.id, static_cast<uint64_t>(country))) {
            row["incoming_offer"] = pack_incoming_peace_offer(*core, *incoming);
        }
        war_rows.emplace(war.id, 0);
        wars.push_back(row);
    }
    // Keep recent rows per war, not a shared cut of the global event stream.
    // Both identity and score confirmation come from the same pinned frame.
    Array log;
    if (!war_rows.empty()) {
        const auto events = core->events_after(0, MILITARY_EVENT_RING_CAPACITY);
        for (auto it = events.rbegin(); it != events.rend(); ++it) {
            const auto &e = *it;
            auto active = war_rows.find(e.war_id);
            if (active == war_rows.end() || active->second >= 8) continue;
            if (e.type != MILITARY_EVENT_BATTLE_RESOLVED && e.type != MILITARY_EVENT_CELL_CONTROL_CHANGED &&
                e.type != MILITARY_EVENT_ARMY_DESTROYED && e.type != MILITARY_EVENT_CONVOY_INTERCEPTED) continue;
            ++active->second;
            Dictionary item;
            item["id"] = int64_t(e.id); item["day"] = e.day; item["war_id"] = e.war_id;
            item["cell"] = e.cell; item["type"] = int32_t(e.type); item["value"] = e.value;
            item["i0"] = int64_t(e.i0); item["i1"] = int64_t(e.i1);
            if (e.type == MILITARY_EVENT_BATTLE_RESOLVED) {
                const auto &scores = core->battle_log();
                item["scored_battle"] = std::any_of(scores.begin(), scores.end(), [&](const auto &b) {
                    return b.war_id == e.war_id && b.day == e.day && b.cell == e.cell &&
                        b.winner_slot == int32_t(e.i0) && b.loser_slot == int32_t(e.i1);
                });
            }
            log.push_back(item);
        }
    }
    out["war_events"] = log;
    out["wars"] = wars;
    out["war_summaries"] = campaign_summaries(*core, uint64_t(country));
    out["wars_active"] = static_cast<int64_t>(wars.size());
    publish_military_contacts(*core, out, slot);
    // ---- active truces for this country (slot -> until_day) ----
    Dictionary truces;
    for (const MilitaryTruce &tr : core->truces()) {
        if (tr.slot_a == slot) {
            truces[static_cast<int64_t>(tr.slot_b)] = tr.until_day;
        } else if (tr.slot_b == slot) {
            truces[static_cast<int64_t>(tr.slot_a)] = tr.until_day;
        }
    }
    out["truces"] = truces;

    publish_diplomacy_views(*core, out, slot,
        inspection.published ? inspection.published->published_day : core->last_day());
    return out;
}
