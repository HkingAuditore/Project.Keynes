#include "world_ext_military_section_strategy.inc"

Dictionary DCWorldExt::get_military_render_snapshot(int64_t after_revision, int64_t observer_slot) {
    if (!_military) {
        Dictionary out = military_unavailable();
        out["available"] = false;
        out["revision"] = after_revision;
        return out;
    }
    const MilitaryInspection inspection(*_military, military_executor_active());
    if (!inspection.core) return military_unavailable();
    const auto &published = inspection.published;
    const MilitaryCore *core = inspection.core;
    int64_t revision = _military_render_selection_revision +
        (published ? published->revision : _military->_military_render_revision);
    Dictionary out;
    inspection.stamp(out);
    out["ok"] = true;
    out["available"] = true;
    out["revision"] = revision;
    const int64_t control_revision = static_cast<int64_t>(core->control_revision());
    const int64_t front_revision = static_cast<int64_t>(core->front_revision());
    out["control_revision"] = control_revision;
    out["front_revision"] = front_revision;
    if (after_revision == revision &&
        control_revision == _military_render_control_revision &&
        front_revision == _military_render_front_revision) {
        // Unchanged: the feed keeps its previous arrays and does no work.
        out["unchanged"] = true;
        return out;
    }
    out["unchanged"] = false;
    if (after_revision > revision) {
        _military_render_selection_revision += after_revision - revision;
        revision = after_revision;
    }
    _military_render_control_revision = control_revision;
    _military_render_front_revision = front_revision;
    // ---- armies ----
    const MilitaryArmyStore &armies = core->armies();
    const auto visible = military_field_visibility(*core);
    const auto army_count = int32_t(std::count(visible.begin(), visible.end(), 1));
    PackedInt64Array handle, headcount, composition_weight;
    PackedInt32Array owner, cell, prev_cell, moved_day, flags;
    PackedInt32Array composition_offsets, composition_unit;
    PackedInt32Array heading_q16, attack_seq, hit_seq;
    PackedByteArray unit_class;
    handle.resize(army_count);
    headcount.resize(army_count);
    owner.resize(army_count);
    cell.resize(army_count);
    prev_cell.resize(army_count);
    moved_day.resize(army_count);
    flags.resize(army_count);
    unit_class.resize(army_count);
    composition_offsets.resize(static_cast<int64_t>(army_count) + 1);
    composition_offsets[0] = 0;
    composition_unit.resize(static_cast<int64_t>(army_count) * 3);
    composition_weight.resize(static_cast<int64_t>(army_count) * 3);
    heading_q16.resize(army_count);
    attack_seq.resize(army_count);
    hit_seq.resize(army_count);
    std::vector<int32_t> army_lane(armies.active.size(), -1);
    std::vector<int32_t> row_army(army_count, -1);
    int32_t lane = 0;
    const std::vector<MilitaryEngagement> &all_engagements = core->engagements();
    const MilitaryTerrainInput &terrain = core->terrain();
    const int64_t current_day = core->last_day();
    // Map hex direction index (0..5) to q16 heading angle (0 = East, 65536 = 2*PI).
    // HexUtils.CUBE_DIRECTIONS: (1,0)=0°, (1,-1)=-60°, (0,-1)=-120°, (-1,0)=180°, (-1,1)=120°, (0,1)=60°
    static constexpr int32_t kDirHeadingQ16[6] = {
        0, 54613, 43691, 32768, 21845, 10923
    };
    auto heading_between_cells = [&](int32_t from_c, int32_t to_c) -> int32_t {
        if (from_c < 0 || to_c < 0 || from_c == to_c) return 0;
        const size_t base = static_cast<size_t>(from_c) * 6;
        if (base + 5 < terrain.neighbors.size()) {
            for (int32_t d = 0; d < 6; ++d) {
                if (terrain.neighbors[base + static_cast<size_t>(d)] == to_c) {
                    return kDirHeadingQ16[d];
                }
            }
        }
        return 0;
    };
    for (int32_t i = 0; i < static_cast<int32_t>(armies.active.size()); ++i) {
        if (!visible[i]) continue;
        army_lane[static_cast<size_t>(i)] = lane;
        row_army[static_cast<size_t>(lane)] = i;
        handle[lane] = static_cast<int64_t>(core->army_handle(i));
        owner[lane] = armies.owner_slot[static_cast<size_t>(i)];
        cell[lane] = armies.cell[static_cast<size_t>(i)];
        prev_cell[lane] = armies.prev_cell[static_cast<size_t>(i)];
        moved_day[lane] = static_cast<int32_t>(std::clamp<int64_t>(
            armies.moved_day[static_cast<size_t>(i)], -1,
            std::numeric_limits<int32_t>::max()));
        headcount[lane] = armies.cached_headcount[static_cast<size_t>(i)];
        int32_t bits = 0;
        if (armies.supply_ratio_q16[static_cast<size_t>(i)] < MILITARY_Q / 2) bits |= 1 << 0;
        if (armies.ration_ratio_q16[static_cast<size_t>(i)] < MILITARY_Q / 4) bits |= 1 << 1;
        if (armies.pay_ratio_q16[static_cast<size_t>(i)] < (MILITARY_Q * 6) / 10) bits |= 1 << 2;
        if (armies.morale_q16[static_cast<size_t>(i)] < (MILITARY_Q * 4) / 10) bits |= 1 << 3;
        const int32_t eng_idx = armies.engagement[static_cast<size_t>(i)];
        if (eng_idx >= 0) bits |= 1 << 4;
        if (armies.stance[static_cast<size_t>(i)] == MILITARY_STANCE_RETREAT) bits |= 1 << 5;
        flags[lane] = bits;
        // Derive real heading + combat attack/hit cues so formations face their
        // march direction or opponent and play attack/hit animations in combat.
        int32_t h_q16 = 0;
        int32_t atk_seq = 0;
        int32_t hit_s = 0;
        if (eng_idx >= 0 && static_cast<size_t>(eng_idx) < all_engagements.size() &&
            all_engagements[static_cast<size_t>(eng_idx)].active) {
            const MilitaryEngagement &eng = all_engagements[static_cast<size_t>(eng_idx)];
            const int32_t my_cell = armies.cell[static_cast<size_t>(i)];
            const int32_t opp_cell = (my_cell == eng.cell_a) ? eng.cell_b : eng.cell_a;
            h_q16 = heading_between_cells(my_cell, opp_cell);
            const int32_t combat_day = static_cast<int32_t>(
                std::max<int64_t>(1, current_day - eng.start_day + 1));
            atk_seq = combat_day;
            hit_s = combat_day + (eng.days_since_battle == 0 ? 1 : 0);
        } else if (armies.path_cursor[static_cast<size_t>(i)] < armies.path_len[static_cast<size_t>(i)]) {
            const int32_t next_off = armies.path_offset[static_cast<size_t>(i)] +
                                     armies.path_cursor[static_cast<size_t>(i)];
            if (next_off >= 0 && static_cast<size_t>(next_off) < core->_path_cells.size()) {
                h_q16 = heading_between_cells(armies.cell[static_cast<size_t>(i)],
                                              core->_path_cells[static_cast<size_t>(next_off)]);
            }
        } else if (armies.prev_cell[static_cast<size_t>(i)] >= 0 &&
                   armies.prev_cell[static_cast<size_t>(i)] != armies.cell[static_cast<size_t>(i)]) {
            h_q16 = heading_between_cells(armies.prev_cell[static_cast<size_t>(i)],
                                          armies.cell[static_cast<size_t>(i)]);
        }
        heading_q16[lane] = h_q16;
        attack_seq[lane] = atk_seq;
        hit_seq[lane] = hit_s;
        ++lane;
    }

    // Aggregate army lots once by (army lane, dense unit id), then derive both
    // the existing dominant class and the new top-three visual composition.
    const MilitaryLotStore &lots = core->lots();
    const size_t unit_count = core->catalog().units.size();
    std::vector<int64_t> unit_weight_by_army(
        static_cast<size_t>(army_count) * unit_count, 0);
    for (size_t lot = 0; lot < lots.active.size(); ++lot) {
        if (!lots.active[lot] || lots.count[lot] <= 0) continue;
        if (lots.location_kind[lot] != MILITARY_LOT_ARMY) continue;
        const int32_t army_slot = lots.location[lot];
        if (army_slot < 0 || static_cast<size_t>(army_slot) >= army_lane.size()) continue;
        const int32_t lot_lane = army_lane[static_cast<size_t>(army_slot)];
        if (lot_lane < 0) continue;
        const int32_t unit = lots.unit_type[lot];
        if (unit < 0 || static_cast<size_t>(unit) >= unit_count) continue;
        unit_weight_by_army[static_cast<size_t>(lot_lane) * unit_count +
            static_cast<size_t>(unit)] += lots.count[lot];
    }
    int32_t composition_count = 0;
    for (int32_t row = 0; row < army_count; ++row) {
        const size_t weight_base = static_cast<size_t>(row) * unit_count;
        // Horses, vehicles and guns change what a body looks like: their share of
        // it is drawn as itself (code unit_count + gear), the rest as its troops.
        std::vector<std::pair<int64_t, int32_t>> looks;
        int64_t heads = 0;
        int32_t troop = -1;
        for (size_t unit = 0; unit < unit_count; ++unit) {
            const int64_t weight = unit_weight_by_army[weight_base + unit];
            if (weight <= 0) continue;
            if (troop < 0 || weight > unit_weight_by_army[weight_base + size_t(troop)]) troop = int32_t(unit);
            heads += weight;
        }
        const MilitaryCorps *group = row_army[size_t(row)] >= 0 ? core->corps_of_army(row_army[size_t(row)]) : nullptr;
        int64_t mobile = 0, guns = 0, equipped = 0;
        if (group && heads > 0) for (size_t i = 0; i + 1 < group->mix.size(); i += 2) {
            const auto &gear = core->catalog().gear[size_t(group->mix[i])];
            const bool mounted = gear.slot == MILITARY_GEAR_MOBILITY;
            if (!mounted && !(gear.gun && gear.fort_ignore_q16 > 0)) continue;
            const int64_t weight = std::min(heads * group->mix[i + 1] / 10000, heads - equipped);
            if (weight <= 0) continue;
            (mounted ? mobile : guns) += weight;
            equipped += weight;
            looks.emplace_back(weight, int32_t(unit_count) + group->mix[i]);
        }
        if (troop >= 0 && heads > equipped) looks.emplace_back(heads - equipped, troop);
        std::sort(looks.begin(), looks.end(), [](const auto &a, const auto &b) {
            return a.first != b.first ? a.first > b.first : a.second < b.second;
        });
        for (size_t term = 0; term < std::min<size_t>(3, looks.size()); ++term) {
            composition_unit[composition_count] = looks[term].second;
            composition_weight[composition_count] = looks[term].first;
            ++composition_count;
        }
        composition_offsets[row + 1] = composition_count;
        unit_class[row] = mobile * 2 >= heads && mobile > 0 ? MILITARY_CLASS_MOBILE :
            guns * 3 >= heads && guns > 0 ? MILITARY_CLASS_ARTILLERY : MILITARY_CLASS_LINE;
    }
    composition_unit.resize(composition_count);
    composition_weight.resize(composition_count);
    Dictionary army_rows;
    army_rows["handle"] = handle;
    army_rows["owner_slot"] = owner;
    army_rows["cell"] = cell;
    army_rows["prev_cell"] = prev_cell;
    army_rows["moved_day"] = moved_day;
    army_rows["unit_class"] = unit_class;
    army_rows["headcount"] = headcount;
    army_rows["flags"] = flags;
    army_rows["composition_offsets"] = composition_offsets;
    army_rows["composition_unit"] = composition_unit;
    army_rows["composition_weight"] = composition_weight;
    army_rows["heading_q16"] = heading_q16;
    army_rows["attack_seq"] = attack_seq;
    army_rows["hit_seq"] = hit_seq;
    out["armies"] = army_rows;
    out["army_count"] = static_cast<int64_t>(army_count);
    // ---- engagements / pitched battles ----
    // Emit active pitched-battle replays (2-3 day window on fronts) plus legacy engagements
    // that triggered a pitched battle, so BattleLayer highlights real pitched battles cleanly.
    const std::vector<MilitaryEngagement> &engagements = core->engagements();
    PackedInt32Array e_a, e_b, e_progress, e_attacker, e_attacker_cell;
    PackedByteArray e_battle;
    for (const MilitaryFront &f : core->_fronts) {
        if (f.days_since_battle > 2 || f.last_battle_cell < 0 || f.edges.empty()) continue;
        int32_t peer = -1;
        for (uint32_t key : f.edges) {
            const int32_t x = int32_t(key / 6), y = terrain.neighbors[key];
            if (x == f.last_battle_cell) { peer = y; break; }
            if (y == f.last_battle_cell) { peer = x; break; }
        }
        if (peer < 0) peer = int32_t(f.edges.front() / 6);
        e_a.push_back(std::min(f.last_battle_cell, peer));
        e_b.push_back(std::max(f.last_battle_cell, peer));
        e_progress.push_back(f.push_q16);
        e_attacker.push_back(f.last_battle_winner >= 0 ? f.last_battle_winner : 0);
        e_attacker_cell.push_back(f.last_battle_cell);
        e_battle.push_back(f.days_since_battle == 0 ? 1 : 0);
    }
    for (const MilitaryEngagement &e : engagements) {
        if (!e.active || e.days_since_battle > 2) continue;
        e_a.push_back(e.cell_a);
        e_b.push_back(e.cell_b);
        e_progress.push_back(e.progress_q16);
        e_attacker.push_back(engagement_attacker_country(*core, e));
        e_attacker_cell.push_back(e.attacker_side_cell >= 0 ? e.attacker_side_cell : e.cell_a);
        e_battle.push_back(e.days_since_battle == 0 ? 1 : 0);
    }
    const int32_t engagement_count = static_cast<int32_t>(e_a.size());
    Dictionary engagement_rows;
    engagement_rows["cell_a"] = e_a;
    engagement_rows["cell_b"] = e_b;
    engagement_rows["progress_q16"] = e_progress;
    engagement_rows["attacker_slot"] = e_attacker;
    engagement_rows["attacker_cell"] = e_attacker_cell;
    engagement_rows["battle"] = e_battle;
    out["engagements"] = engagement_rows;
    out["engagement_count"] = static_cast<int64_t>(engagement_count);
    // ---- convoys ----
    const std::vector<MilitaryShipment> &shipments = core->shipments();
    int32_t convoy_count = 0;
    for (const MilitaryShipment &s : shipments)
        if (s.qty > 0) ++convoy_count;
    PackedInt32Array c_current, c_dest, c_country, c_risk;
    c_current.resize(convoy_count);
    c_dest.resize(convoy_count);
    c_country.resize(convoy_count);
    c_risk.resize(convoy_count);
    int32_t c_lane = 0;
    for (const MilitaryShipment &s : shipments) {
        if (s.qty <= 0) continue;
        c_current[c_lane] = s.current_cell;
        c_dest[c_lane] = shipment_dest_cell(*core, s);
        c_country[c_lane] = s.country_slot;
        // Risk proxy: stretch of contested route already covered.
        c_risk[c_lane] = std::clamp<int32_t>(s.route_cost_q16, 0, MILITARY_Q * 4);
        ++c_lane;
    }
    Dictionary convoy_rows;
    convoy_rows["current_cell"] = c_current;
    convoy_rows["dest_cell"] = c_dest;
    convoy_rows["country_slot"] = c_country;
    convoy_rows["risk_q16"] = c_risk;
    out["convoys"] = convoy_rows;
    out["convoy_count"] = static_cast<int64_t>(convoy_count);
    // ---- controllers (sparse) ----
    const std::vector<int32_t> &controllers = core->cell_controller();
    PackedInt32Array controller_cells, controller_slots;
    for (size_t i = 0; i < controllers.size(); ++i) {
        if (controllers[i] < 0) continue;
        controller_cells.push_back(static_cast<int32_t>(i));
        controller_slots.push_back(controllers[i]);
    }
    out["controller_cells"] = controller_cells;
    out["controller_slots"] = controller_slots;
    publish_military_contacts(*core, out);
    if (observer_slot >= 0 && observer_slot <= INT32_MAX)
        publish_military_strategy(*core, int32_t(observer_slot), out);
    // ---- selection (set_military_render_selection) ----
    PackedInt32Array area_cells, path_cells;
    int64_t selected = 0;
    int32_t army_slot = -1;
    if (_military_render_selected_army != 0 &&
        core->resolve_army(static_cast<uint64_t>(_military_render_selected_army), army_slot)) {
        selected = _military_render_selected_army;
        const size_t s = static_cast<size_t>(army_slot);
        const int32_t area_id = armies.area_id[s];
        const std::vector<MilitaryArea> &areas = core->areas();
        if (area_id >= 0 && static_cast<size_t>(area_id) < areas.size() &&
            areas[static_cast<size_t>(area_id)].active) {
            const std::vector<int32_t> &cells_ref = areas[static_cast<size_t>(area_id)].cells;
            area_cells.resize(static_cast<int64_t>(cells_ref.size()));
            for (int64_t k = 0; k < area_cells.size(); ++k)
                area_cells[k] = cells_ref[static_cast<size_t>(k)];
        }
        for (int32_t k = armies.path_cursor[s]; k < armies.path_len[s]; ++k) {
            const int32_t offset = armies.path_offset[s] + k;
            if (offset < 0 || static_cast<size_t>(offset) >= core->_path_cells.size()) break;
            path_cells.push_back(core->_path_cells[static_cast<size_t>(offset)]);
        }
    }
    out["selected_army"] = selected;
    out["selected_area_cells"] = area_cells;
    out["selected_path_cells"] = path_cells;
    return out;
}

Dictionary DCWorldExt::set_military_render_selection(int64_t army) {
    if (!_military) return military_unavailable();
    const MilitaryInspection inspection(*_military, military_executor_active());
    if (!inspection.core) return military_unavailable();
    const auto &published = inspection.published;
    const MilitaryCore *core = inspection.core;
    if (army != 0) {
        int32_t slot = -1;
        if (!core->resolve_army(static_cast<uint64_t>(army), slot))
            return military_fail("military_army_unknown");
    }
    Dictionary out;
    inspection.stamp(out);
    out["ok"] = true;
    out["selected_army"] = army;
    out["changed"] = army != _military_render_selected_army;
    if (army != _military_render_selected_army) {
        _military_render_selected_army = army;
        ++_military_render_selection_revision;  // the feed rebuilds on revision change
    }

    out["revision"] = _military_render_selection_revision +
        (published ? published->revision : _military->_military_render_revision);
    return out;
}

Dictionary DCWorldExt::get_military_control_snapshot() const {
    if (!_military) return military_unavailable();
    const MilitaryInspection inspection(*_military, military_executor_active());
    if (!inspection.core) return military_unavailable();
    const MilitaryCore *core = inspection.core;
    const std::vector<int32_t> &controllers = core->cell_controller();
    PackedInt32Array cells, slots;
    for (size_t i = 0; i < controllers.size(); ++i) {
        if (controllers[i] < 0) continue;
        cells.push_back(static_cast<int32_t>(i));
        slots.push_back(controllers[i]);
    }
    Dictionary out;
    inspection.stamp(out);
    out["ok"] = true;
    out["revision"] = static_cast<int64_t>(core->control_revision());
    out["cells"] = cells;
    out["controller_slots"] = slots;
    out["count"] = cells.size();
    return out;
}
