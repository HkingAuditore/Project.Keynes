// Pending custody and returning CRP2 remnants have no field commands or map markers.
static std::vector<uint8_t> military_field_visibility(const MilitaryCore &core) {
    auto visible = core.armies().active;
    for (const auto &row : core._corps) {
        for (const auto *list : {&row.incoming, &row.armies}) {
            if (list == &row.armies && !row.closing) continue;
            for (auto handle : *list) {
                int32_t slot = -1;
                if (core.resolve_army(handle, slot)) visible[slot] = 0;
            }
        }
    }
    return visible;
}

Array DCWorldExt::get_military_armies(int64_t country) const {
    if (!_military) return {};
    return military_army_rows(MilitaryInspection(*_military, military_executor_active()), country);
}

static Array military_army_rows(const MilitaryInspection &inspection, int64_t country) {
    Array out;
    if (!inspection.core) return out;
    const MilitaryCore *core = inspection.core;
    const int32_t slot = core->country_slot_for_handle(static_cast<uint64_t>(country));
    if (slot < 0) {
        // 0 means "every army", which the map UI uses for the overview.
        if (country != 0) return out;
    }
    const MilitaryArmyStore &armies = core->armies();
    const auto visible = military_field_visibility(*core);
    for (int32_t i = 0; i < static_cast<int32_t>(visible.size()); ++i) {
        if (!visible[i]) continue;
        if (country != 0 && armies.owner_slot[static_cast<size_t>(i)] != slot) continue;
        Dictionary row;
        inspection.stamp(row);
        row["handle"] = static_cast<int64_t>(core->army_handle(i));
        row["owner_slot"] = static_cast<int64_t>(armies.owner_slot[static_cast<size_t>(i)]);
        row["cell"] = static_cast<int64_t>(armies.cell[static_cast<size_t>(i)]);
        row["headcount"] = armies.cached_headcount[static_cast<size_t>(i)];
        row["power"] = core->army_power(i);
        row["attack_q16"] = armies.cached_attack_q16[static_cast<size_t>(i)];
        row["defense_q16"] = armies.cached_defense_q16[static_cast<size_t>(i)];
        row["speed_q16"] = static_cast<int64_t>(armies.cached_speed_q16[static_cast<size_t>(i)]);
        row["morale_q16"] = static_cast<int64_t>(armies.morale_q16[static_cast<size_t>(i)]);
        row["organization_q16"] = static_cast<int64_t>(
            armies.organization_q16[static_cast<size_t>(i)]);
        row["supply_ratio_q16"] = static_cast<int64_t>(
            armies.supply_ratio_q16[static_cast<size_t>(i)]);
        row["ration_ratio_q16"] = static_cast<int64_t>(
            armies.ration_ratio_q16[static_cast<size_t>(i)]);
        row["pay_ratio_q16"] = static_cast<int64_t>(armies.pay_ratio_q16[static_cast<size_t>(i)]);
        row["stance"] = static_cast<int64_t>(armies.stance[static_cast<size_t>(i)]);
        row["mission"] = static_cast<int64_t>(armies.mission[static_cast<size_t>(i)]);
        row["target_cell"] = static_cast<int64_t>(armies.target_cell[static_cast<size_t>(i)]);
        row["engagement"] = static_cast<int64_t>(armies.engagement[static_cast<size_t>(i)]);
        row["moved_day"] = armies.moved_day[static_cast<size_t>(i)];
        row["prev_cell"] = static_cast<int64_t>(armies.prev_cell[static_cast<size_t>(i)]);
        row["reinforce_enabled"] = armies.reinforce_enabled[static_cast<size_t>(i)] != 0;
        row["name_seed"] = static_cast<int64_t>(armies.name_seed[static_cast<size_t>(i)]);
        out.push_back(row);
    }
    return out;
}

Dictionary DCWorldExt::get_military_army(int64_t army) {
    if (!_military) return military_unavailable();
    const MilitaryInspection inspection(*_military, military_executor_active());
    if (!inspection.core) return military_unavailable();
    const auto &published = inspection.published;
    const MilitaryCore *core = inspection.core;
    int32_t slot = -1;
    if (!core->resolve_army(static_cast<uint64_t>(army), slot))
        return military_fail("military_army_unknown");
    const MilitaryArmyStore &armies = core->armies();
    const size_t s = static_cast<size_t>(slot);
    Dictionary out;
    inspection.stamp(out);
    out["ok"] = true;
    out["handle"] = static_cast<int64_t>(core->army_handle(slot));
    out["owner_slot"] = static_cast<int64_t>(armies.owner_slot[s]);
    out["scout_actions"] = armies.scout[s] == pk::SCOUT_READY && !core->army_lane_pending(int32_t(s)) &&
        !core->country_at_war(armies.owner_slot[s]);
    out["cell"] = static_cast<int64_t>(armies.cell[s]);
    out["next_cell"] = static_cast<int64_t>(armies.next_cell[s]);
    out["headcount"] = armies.cached_headcount[s];
    out["power"] = core->army_power(slot);
    out["attack_q16"] = armies.cached_attack_q16[s];
    out["defense_q16"] = armies.cached_defense_q16[s];
    out["speed_q16"] = static_cast<int64_t>(armies.cached_speed_q16[s]);
    out["organization_q16"] = static_cast<int64_t>(armies.organization_q16[s]);
    out["morale_q16"] = static_cast<int64_t>(armies.morale_q16[s]);
    out["supply_ratio_q16"] = static_cast<int64_t>(armies.supply_ratio_q16[s]);
    out["ration_ratio_q16"] = static_cast<int64_t>(armies.ration_ratio_q16[s]);
    out["pay_ratio_q16"] = static_cast<int64_t>(armies.pay_ratio_q16[s]);
    out["stance"] = static_cast<int64_t>(armies.stance[s]);
    out["mission"] = static_cast<int64_t>(armies.mission[s]);
    out["target_cell"] = static_cast<int64_t>(armies.target_cell[s]);
    out["area_id"] = static_cast<int64_t>(armies.area_id[s]);
    out["engagement"] = static_cast<int64_t>(armies.engagement[s]);
    out["move_points_q16"] = static_cast<int64_t>(armies.move_points_q16[s]);
    out["reinforce_enabled"] = armies.reinforce_enabled[s] != 0;
    out["funds"] = armies.funds[s];
    // ---- personnel lane (army-personnel contract §2.1) --------------------
    // `headcount` is what Military books; `personnel` is what Economy actually
    // holds in the formation's lane row. They are the same people and must stay
    // equal, so both are reported (an older economy without the lane bindings
    // reports the military book and lane_supported = false).
    // Lane cash: what the formation's people actually hold in Economy. Army pay
    // (contract §3) lands here, so the smoke test asserts on this instead of the
    // Military-side `funds` mirror, which only the pre-lane bookkeeping touched.
    const int64_t lane_population = published
        ? (published->lane_supported ? published->lane_population[s] : -1)
        : economy_army_lane_population(_economy_runtime, core->army_handle(slot));
    const int64_t lane_funds = published
        ? (published->lane_supported ? published->lane_funds[s] : -1)
        : economy_army_lane_funds(_economy_runtime, core->army_handle(slot));
    out["lane_supported"] = published ? published->lane_supported : economy_army_lane_supported(_economy_runtime);
    out["lane_population"] = lane_population;
    // Confirmed replacements already belong to the corps while Economy
    // folds their individual custody records into its main lane.
    out["serving_population"] = core->corps_member(core->army_handle(slot)) ? armies.cached_headcount[s] : 0;
    out["lane_funds"] = lane_funds;
    if (published && s < published->lane_consumption.size() && published->lane_consumption[s]) {
        const auto &view = *published->lane_consumption[s];
        Dictionary report;
        report["people"] = view.people;
        report["days"] = view.days;
        report["income"] = view.income;
        report["satisfaction_q16"] = view.satisfaction_q16;
        Array needs;
        for (const auto &item : view.needs) {
            Dictionary need;
            need["id"] = String::utf8(item.id.c_str());
            need["target"] = item.target;
            need["filled"] = item.filled;
            need["cost"] = item.cost;
            need["state"] = item.state;
            needs.push_back(need);
        }
        report["needs"] = needs;
        out["lane_consumption"] = report;
    }
    out["lane_pay_supported"] = published ? published->lane_pay_supported :
        army_lane_pay_supported(static_cast<const NativeEconomyRuntime *>(_economy_runtime));
    out["personnel"] = lane_population >= 0 ? lane_population : armies.cached_headcount[s];
    out["personnel_pending"] = core->army_lane_pending(slot);
    // Ration still in the formation's store (need units of the ration class).
    out["ration_stock"] = core->stock_units(armies.owner_slot[s], MILITARY_LOT_ARMY,
        slot, MILITARY_SUPPLY_RATION);
    out["moved_day"] = armies.moved_day[s];
    out["prev_cell"] = static_cast<int64_t>(armies.prev_cell[s]);
    out["name_seed"] = static_cast<int64_t>(armies.name_seed[s]);
    // commander: v1 keeps the seat open (design §6.4).
    Dictionary commander;
    commander["open"] = true;
    commander["slot"] = static_cast<int64_t>(armies.commander_slot[s]);
    commander["handle"] = static_cast<int64_t>(0);
    out["commander"] = commander;
    // ---- composition ----
    Array composition;
    const MilitaryLotStore &lots = core->lots();
    for (size_t i = 0; i < lots.active.size(); ++i) {
        if (!lots.active[i] || lots.count[i] <= 0) continue;
        if (lots.location_kind[i] != MILITARY_LOT_ARMY || lots.location[i] != slot) continue;
        Dictionary row;
        row["unit"] = static_cast<int64_t>(lots.unit_type[i]);
        row["count"] = lots.count[i];
        row["quality_q8"] = static_cast<int64_t>(lots.equip_quality_q8[i]);
        row["condition_q16"] = static_cast<int64_t>(lots.condition_q16[i]);
        composition.push_back(row);
    }
    out["composition"] = composition;
    // ---- supply days by class (true daily need divisor) ----
    PackedInt64Array supply_days;
    supply_days.resize(MILITARY_SUPPLY_CLASSES);
    const MilitaryCatalog &cat = core->catalog();
    const int32_t army_cell = armies.cell[s];
    int64_t terrain_mult_q16 = MILITARY_Q;
    if (army_cell >= 0 && static_cast<size_t>(army_cell) < core->terrain().landform.size()) {
        const uint8_t lf = core->terrain().landform[static_cast<size_t>(army_cell)];
        if (static_cast<size_t>(lf) < cat.landform_supply_q8.size() && cat.landform_supply_q8[lf] > 0) {
            terrain_mult_q16 = static_cast<int64_t>(cat.landform_supply_q8[lf]) << 8;
        }
    }
    const bool army_in_combat = armies.engagement[s] >= 0;
    const int32_t ration_per_head_q16 =
        cat.ration_need_per_head_q16 > 0 ? cat.ration_need_per_head_q16 : MILITARY_Q;
    std::array<int64_t, MILITARY_SUPPLY_CLASSES> daily_need{};
    for (size_t i = 0; i < lots.active.size(); ++i) {
        if (!lots.active[i] || lots.count[i] <= 0) continue;
        if (lots.location_kind[i] != MILITARY_LOT_ARMY || lots.location[i] != slot) continue;
        const int32_t u = lots.unit_type[i];
        if (u < 0 || static_cast<size_t>(u) >= cat.units.size()) continue;
        const int64_t heads = lots.count[i];
        int64_t per_head = army_in_combat ? ((int64_t)ration_per_head_q16 * 5) >> 2 : ration_per_head_q16;
        int64_t r = (heads * per_head) >> 16;
        daily_need[MILITARY_SUPPLY_RATION] += (r * terrain_mult_q16) >> 16;
        const MilitaryUnitType &ut = cat.units[static_cast<size_t>(u)];
        for (int32_t cls = MILITARY_SUPPLY_FODDER; cls < MILITARY_SUPPLY_CLASSES; ++cls) {
            if (cls == 5) continue;
            if (cat.supply_goods[static_cast<size_t>(cls)].empty()) continue;
            int64_t per_100 = ut.idle_per_100_day[static_cast<size_t>(cls)];
            if (army_in_combat) per_100 += ut.combat_per_100_day[static_cast<size_t>(cls)];
            if (per_100 <= 0) continue;
            int64_t need = std::max<int64_t>(1, (heads * per_100) / 100);
            daily_need[static_cast<size_t>(cls)] += std::max<int64_t>(1, (need * terrain_mult_q16) >> 16);
        }
    }
    for (int32_t cls = 0; cls < MILITARY_SUPPLY_CLASSES; ++cls) {
        const int64_t units = core->stock_units(armies.owner_slot[s],
            MILITARY_LOT_ARMY, slot, cls);
        const int64_t need = daily_need[static_cast<size_t>(cls)];
        supply_days[cls] = need > 0 ? units / need : -1;
    }
    out["supply_days"] = supply_days;
    // Supply diagnostic info so UI can explain why supply is low or missing.
    out["supply_radius"] = static_cast<int64_t>(MILITARY_SUPPLY_RADIUS);
    int32_t nearby_markets = 0;
    if (army_cell >= 0 && army_cell < core->terrain().cell_count) {
        const int32_t owner_slot = armies.owner_slot[s];
        const auto &owner_vec = core->last_digest().cell_owner_slot;
        const auto &has_merchant = core->last_digest().cell_has_merchant;
        std::vector<int32_t> ring = core->ring_cells(army_cell, MILITARY_SUPPLY_RADIUS);
        for (int32_t rc : ring) {
            if (rc < 0 || static_cast<size_t>(rc) >= owner_vec.size()) continue;
            const int32_t ctrl = core->controller_of(rc);
            const int32_t eff = ctrl >= 0 ? ctrl : owner_vec[static_cast<size_t>(rc)];
            if (owner_vec[static_cast<size_t>(rc)] != owner_slot || eff != owner_slot) continue;
            if (static_cast<size_t>(rc) < has_merchant.size() && has_merchant[static_cast<size_t>(rc)] != 0) {
                ++nearby_markets;
            }
        }
    }
    out["supply_nearby_markets"] = static_cast<int64_t>(nearby_markets);
    // ---- convoys bound for this army ----
    Array convoys;
    for (const MilitaryShipment &shipment : core->shipments()) {
        if (shipment.qty <= 0) continue;
        if (shipment.dest_kind != 1 || shipment.dest != slot) continue;
        Dictionary row;
        row["id"] = static_cast<int64_t>(shipment.id);
        row["good"] = static_cast<int64_t>(shipment.good);
        row["qty"] = shipment.qty;
        row["current_cell"] = static_cast<int64_t>(shipment.current_cell);
        row["eta_day"] = shipment.eta_day;
        row["progress_q16"] = static_cast<int64_t>(shipment.progress_q16);
        convoys.push_back(row);
    }
    out["convoys"] = convoys;
    // ---- path preview ----
    PackedInt32Array path;
    const int32_t path_begin = armies.path_cursor[s];
    for (int32_t k = path_begin; k < armies.path_len[s]; ++k) {
        const int32_t offset = armies.path_offset[s] + k;
        if (offset < 0 || static_cast<size_t>(offset) >= core->_path_cells.size()) break;
        path.push_back(core->_path_cells[static_cast<size_t>(offset)]);
    }
    out["path"] = path;
    // ---- player auto-exploration (counts only; never the 256-cell selection)
    Dictionary exploration;
    const MilitaryExplorationTask *explore_task =
        core->exploration_task_for_army(slot);
    if (explore_task != nullptr) {
        int32_t seen = 0, visited = 0, blocked = 0, resolved = 0;
        for (int32_t i = 0; i < explore_task->selected_count; ++i) {
            const size_t word = static_cast<size_t>(i >> 6);
            const uint64_t bit = 1ull << static_cast<uint32_t>(i & 63);
            const bool is_seen = (explore_task->seen_mask[word] & bit) != 0;
            const bool is_visited = (explore_task->visited_mask[word] & bit) != 0;
            const bool is_blocked = (explore_task->blocked_mask[word] & bit) != 0;
            if (is_seen) ++seen;
            if (is_visited) ++visited;
            if (is_blocked) ++blocked;
            if (is_seen || is_visited || is_blocked) ++resolved;
        }
        exploration["phase"] = static_cast<int64_t>(explore_task->phase);
        exploration["result"] = static_cast<int64_t>(explore_task->result);
        exploration["pause_reason"] = static_cast<int64_t>(explore_task->pause_reason);
        exploration["selected"] = static_cast<int64_t>(explore_task->selected_count);
        exploration["resolved"] = static_cast<int64_t>(resolved);
        exploration["seen"] = static_cast<int64_t>(seen);
        exploration["visited"] = static_cast<int64_t>(visited);
        exploration["blocked"] = static_cast<int64_t>(blocked);
        exploration["origin"] = static_cast<int64_t>(explore_task->origin_cell);
        exploration["return"] = static_cast<int64_t>(explore_task->return_cell);
        exploration["started_day"] = explore_task->started_day;
        exploration["last_progress_day"] = explore_task->last_progress_day;
        exploration["complete_day"] = explore_task->complete_day;
        exploration["return_fallback"] =
            static_cast<int64_t>(explore_task->return_fallback);
    }
    out["exploration"] = exploration;
    return out;
}

Dictionary DCWorldExt::get_military_cell_snapshot(int64_t cell, int64_t observer) const {
    if (!_military) return military_unavailable();
    const MilitaryInspection inspection(*_military, military_executor_active());
    if (!inspection.core) return military_unavailable();
    const MilitaryCore *core = inspection.core;
    if (cell < 0 || cell >= core->terrain().cell_count)
        return military_fail("military_cell_out_of_range");
    const int32_t c = static_cast<int32_t>(cell);
    // Owner comes from Country (Military only stores controllers).
    int32_t owner_slot = -1;
    if (inspection.published) {
        const auto &owners = inspection.published->owner_slots;
        if (static_cast<size_t>(c) >= owners.size()) return military_fail("military_owner_not_published");
        owner_slot = owners[c];
    } else if (_country_runtime != nullptr)
        owner_slot = country_api::country_slot_for_cell(
            *static_cast<NativeCountryRuntime *>(_country_runtime), c);
    const int32_t controller = core->controller_of(c);
    Dictionary out;
    inspection.stamp(out);
    out["ok"] = true;
    out["cell"] = static_cast<int64_t>(c);
    out["owner_slot"] = static_cast<int64_t>(owner_slot);
    out["controller_slot"] = static_cast<int64_t>(
        controller >= 0 ? controller : owner_slot);
    out["post_count"] = static_cast<int64_t>(core->posts_for_cell(c, owner_slot));
    int64_t training_seats = 0;
    for (const auto &order : core->training()) if (order.cell == c && order.country_slot == owner_slot)
        training_seats += order.count;
    out["present"] = training_seats;
    out["garrison"] = core->garrison_heads_at(c, owner_slot);
    int64_t quota = 0, pending = 0, fort_tier = -1, college_tier = -1;
    bool paused = false, disrepair = false;
    // Per-tier barracks counts and running state builds, so the tile dossier can
    // show "how many of which tier" and target a demolish at the exact catalog
    // row instead of guessing from `post_count`.
    PackedInt32Array barracks_tiers;
    barracks_tiers.resize(MILITARY_STATE_BARRACKS_TIERS);
    barracks_tiers.fill(0);
    PackedInt32Array construction_buildings;
    construction_buildings.resize(MILITARY_STATE_BUILD_SLOTS);
    construction_buildings.fill(-1);
    PackedInt32Array construction_done_days;
    construction_done_days.resize(MILITARY_STATE_BUILD_SLOTS);
    construction_done_days.fill(-1);
    for (const MilitaryCellState &state : core->cell_states()) {
        if (state.cell != c) continue;
        quota = state.quota;
        pending = state.pending_enlist;
        fort_tier = state.fort_tier;
        college_tier = state.college_tier;
        paused = state.paused != 0;
        disrepair = state.disrepair != 0;
        for (int32_t tier = 0; tier < MILITARY_STATE_BARRACKS_TIERS; ++tier)
            barracks_tiers[tier] = state.barracks_count[tier];
        for (int32_t k = 0; k < MILITARY_STATE_BUILD_SLOTS; ++k) {
            construction_buildings[k] = state.construction_building[k];
            construction_done_days[k] = static_cast<int32_t>(std::clamp<int64_t>(
                state.construction_done_day[k], -1,
                std::numeric_limits<int32_t>::max()));
        }
        break;
    }
    out["quota"] = quota;
    out["pending_enlist"] = pending;
    out["fort_tier"] = fort_tier;
    out["college_tier"] = college_tier;
    out["paused"] = paused;
    out["disrepair"] = disrepair;
    out["barracks_tiers"] = barracks_tiers;
    out["construction_buildings"] = construction_buildings;
    out["construction_done_days"] = construction_done_days;
    // Garrison composition (lots located in this cell).
    Array garrison;
    const MilitaryLotStore &lots = core->lots();
    for (size_t i = 0; i < lots.active.size(); ++i) {
        if (!lots.active[i] || lots.count[i] <= 0) continue;
        if (lots.location_kind[i] != MILITARY_LOT_GARRISON || lots.location[i] != c) continue;
        Dictionary row;
        row["country_slot"] = static_cast<int64_t>(lots.country_slot[i]);
        row["unit"] = static_cast<int64_t>(lots.unit_type[i]);
        row["count"] = lots.count[i];
        row["quality_q8"] = static_cast<int64_t>(lots.equip_quality_q8[i]);
        garrison.push_back(row);
    }
    out["garrison_lots"] = garrison;
    // Visiting armies (design §5.4 "in-station / foreign").
    // Resolve only the observer's command links from this same published frame.
    std::unordered_map<uint64_t, const MilitaryCorps *> local_corps;
    for (const auto &group : core->_corps) {
        if (group.country != uint64_t(observer) || group.closing || group.is_template) continue;
        for (const auto handle : group.armies) {
            int32_t slot = -1;
            if (core->resolve_army(handle, slot) && core->armies().cell[slot] == c)
                local_corps.emplace(handle, &group);
        }
    }
    Array armies_here;
    const MilitaryArmyStore &armies = core->armies();
    const auto visible = military_field_visibility(*core);
    for (size_t i = 0; i < visible.size(); ++i) {
        if (!visible[i] || armies.cell[i] != c) continue;
        Dictionary row;
        row["handle"] = static_cast<int64_t>(core->army_handle(static_cast<int32_t>(i)));
        row["owner_slot"] = static_cast<int64_t>(armies.owner_slot[i]);
        row["headcount"] = armies.cached_headcount[i];
        row["foreign"] = armies.owner_slot[i] != owner_slot;
        const auto member = local_corps.find(core->army_handle(int32_t(i)));
        if (member != local_corps.end()) {
            const auto &group = *member->second;
            String name;
            for (auto ch : group.name) name += String::chr(ch);
            row["corps_id"] = int64_t(group.id);
            row["corps_name"] = name;
            row["cell"] = c;
            row["mission"] = core->exploration_is_live_for_army(int32_t(i)) ? int(MILITARY_MISSION_EXPLORE) : int(armies.mission[i]);
        }
        armies_here.push_back(row);
    }
    out["armies"] = armies_here;
    // Local training queue.
    Array training;
    for (const MilitaryTrainingOrder &order : core->training()) {
        if (order.cell != c) continue;
        Dictionary row;
        row["id"] = static_cast<int64_t>(order.id);
        row["country_slot"] = static_cast<int64_t>(order.country_slot);
        if (observer && core->country_handle_for_slot(order.country_slot) == uint64_t(observer))
            row["corps_id"] = int64_t(order.corps);
        row["from_unit"] = static_cast<int64_t>(order.from_unit);
        row["to_unit"] = static_cast<int64_t>(order.to_unit);
        row["count"] = order.count;
        row["days_done"] = static_cast<int64_t>(order.days_done);
        row["days_total"] = static_cast<int64_t>(order.days_total);
        training.push_back(row);
    }
    out["training"] = training;
    return out;
}
