Array DCWorldExt::poll_military_events(int64_t after_id, int64_t limit) const {
    Array out;
    const auto frame = read_military_core();
    if (!frame) return out;
    const std::vector<MilitaryEvent> events = frame->events_after(
        static_cast<uint64_t>(std::max<int64_t>(0, after_id)),
        static_cast<size_t>(std::clamp<int64_t>(limit, 1, MILITARY_EVENT_RING_CAPACITY)));
    for (const MilitaryEvent &event : events) {
        Dictionary row;
        row["id"] = static_cast<int64_t>(event.id);
        row["war_id"] = event.war_id;
        row["day"] = event.day;
        row["type"] = static_cast<int64_t>(event.type);
        row["payload_schema"] = static_cast<int64_t>(event.payload_schema);
        row["cell"] = static_cast<int64_t>(event.cell);
        row["i0"] = static_cast<int64_t>(event.i0);
        row["i1"] = static_cast<int64_t>(event.i1);
        row["i2"] = static_cast<int64_t>(event.i2);
        row["i3"] = static_cast<int64_t>(event.i3);
        row["value"] = event.value;
        out.push_back(row);
    }
    return out;
}

Dictionary DCWorldExt::preview_military_path(int64_t army, int64_t cell) {
    const auto frame = read_military_core();
    if (!frame) return military_unavailable();
    if (cell < 0) return military_fail("military_cell_out_of_range");
    std::vector<int32_t> cells;
    int32_t days = 0;
    if (!frame->preview_path(static_cast<uint64_t>(army),
            static_cast<int32_t>(cell), cells, days))
        return military_fail("military_path_unreachable");
    PackedInt32Array out_cells;
    out_cells.resize(static_cast<int64_t>(cells.size()));
    for (int64_t i = 0; i < out_cells.size(); ++i)
        out_cells[i] = cells[static_cast<size_t>(i)];
    Dictionary out;
    out["ok"] = true;
    out["cells"] = out_cells;
    out["days"] = static_cast<int64_t>(days);
    return out;
}

Dictionary DCWorldExt::evaluate_military_peace(int64_t war_id, int64_t proposer,
                                               const Array &terms) const {
    if (!_military) return military_unavailable();
    const MilitaryInspection inspection(*_military, military_executor_active());
    const auto *frame = inspection.core;
    if (!frame) return military_unavailable();
    std::vector<int32_t> ints;
    std::vector<int64_t> longs;
    std::string error;
    if (!encode_peace_terms(terms, ints, longs, error)) {
        Dictionary out;
        out["ok"] = false;
        out["reason"] = String(error.c_str());
        return out;
    }
    Dictionary out;
    inspection.stamp(out);
    std::shared_ptr<const MilitaryPeaceEvaluation> result;
    if (inspection.published) {
        const bool accepted = war_id > 0 && war_id <= INT32_MAX && proposer > 0 && _runtime_host &&
            _runtime_host->poll_peace_read(inspection.published->publication_id, int32_t(war_id),
                uint64_t(proposer), std::move(ints), std::move(longs), result);
        if (!result) {
            out["ok"] = false;
            out["pending"] = accepted;
            out["reason"] = accepted ? "peace_evaluation_pending" : "peace_evaluation_unavailable";
            return out;
        }
    } else {
        // Offline core fixtures have no executor or published frame.
        result = std::make_shared<MilitaryPeaceEvaluation>(frame->evaluate_peace(
            static_cast<int32_t>(war_id), static_cast<uint64_t>(proposer), ints, longs));
    }
    const auto &evaluation = *result;
    out["ok"] = evaluation.valid;
    out["reason"] = String(evaluation.reason.c_str());
    out["price"] = static_cast<double>(evaluation.price_q16) / static_cast<double>(MILITARY_Q);
    out["price_q16"] = static_cast<int64_t>(evaluation.price_q16);
    out["willing"] = static_cast<double>(evaluation.willing_q16) / static_cast<double>(MILITARY_Q);
    out["willing_q16"] = static_cast<int64_t>(evaluation.willing_q16);
    out["gap_q16"] = static_cast<int64_t>(evaluation.gap_q16);
    static const char *const bands[3] = {"low", "mid", "high"};
    const int32_t band = std::clamp<int32_t>(evaluation.acceptance_band, 0, 2);
    out["band"] = String(bands[band]);
    return out;
}

Dictionary DCWorldExt::evaluate_diplomacy_trade(int64_t proposer, int64_t target,
                                                const Array &items) const {
    const auto frame = read_military_core();
    if (!frame) return military_unavailable();
    std::vector<DiplomacyTradeItem> decoded;
    std::string error;
    if (!encode_diplomacy_trade_items(items, decoded, error)) {
        Dictionary out;
        out["ok"] = false;
        out["valid"] = false;
        out["accepted"] = false;
        out["reason"] = String(error.c_str());
        return out;
    }
    const int32_t prop_slot = frame->country_slot_for_handle(static_cast<uint64_t>(proposer));
    const int32_t targ_slot = frame->country_slot_for_handle(static_cast<uint64_t>(target));
    const DiplomacyTradeEvaluation ev =
        frame->evaluate_trade_offer(prop_slot, targ_slot, decoded, frame->_last_digest);
    Dictionary out;
    out["ok"] = true;
    out["valid"] = ev.valid;
    out["accepted"] = ev.accepted;
    out["give_value"] = static_cast<int64_t>(ev.give_value);
    out["want_value"] = static_cast<int64_t>(ev.want_value);
    out["required_ratio_bp"] = static_cast<int64_t>(ev.required_ratio_bp);
    out["net_score"] = static_cast<int64_t>(ev.net_score);
    out["opinion"] = static_cast<int64_t>(ev.opinion);
    out["proposer_reputation"] = static_cast<int64_t>(ev.proposer_reputation);
    out["cash_to_balance"] = static_cast<int64_t>(ev.cash_to_balance);
    out["reason"] = String(ev.reason ? ev.reason : "");
    Array item_rows;
    for (const DiplomacyTradeItemValuation &v : ev.items) {
        Dictionary row;
        row["kind"] = static_cast<int64_t>(v.kind);
        row["side"] = static_cast<int64_t>(v.side);
        row["subject"] = static_cast<int64_t>(v.subject);
        row["amount"] = static_cast<int64_t>(v.amount);
        row["value"] = static_cast<int64_t>(v.value);
        row["note"] = String(v.note ? v.note : "");
        item_rows.push_back(row);
    }
    out["items"] = item_rows;
    return out;
}

Dictionary DCWorldExt::get_diplomacy_tradeable_cells(int64_t owner, int64_t other) const {
    const auto frame = read_military_core();
    if (!frame) return military_unavailable();
    const int32_t owner_slot = frame->country_slot_for_handle(static_cast<uint64_t>(owner));
    const int32_t other_slot = frame->country_slot_for_handle(static_cast<uint64_t>(other));
    Dictionary out;
    if (owner_slot < 0 || other_slot < 0 || owner_slot == other_slot) {
        out["ok"] = false;
        out["cells"] = Array();
        return out;
    }
    const MilitaryWorldDigest &digest = frame->_last_digest;
    const auto &owners = digest.cell_owner_slot;
    Array rows;
    for (size_t c = 0; c < owners.size(); ++c) {
        if (owners[c] != owner_slot) continue;
        const int32_t cell = static_cast<int32_t>(c);
        if (!frame->cell_tradeable(owner_slot, cell, digest)) continue;
        Dictionary row;
        row["cell"] = static_cast<int64_t>(cell);
        row["owner_value"] = static_cast<int64_t>(
            frame->trade_cell_value_for(cell, owner_slot, owner_slot, true, digest));
        row["buyer_value"] = static_cast<int64_t>(
            frame->trade_cell_value_for(cell, owner_slot, other_slot, false, digest));
        rows.push_back(row);
    }
    out["ok"] = true;
    out["cells"] = rows;
    return out;
}

Dictionary DCWorldExt::get_military_catalog_view() const {
    const auto frame = read_military_core();
    if (!frame) return military_unavailable();
    const MilitaryCatalog &catalog = frame->catalog();
    Dictionary out;
    out["ok"] = true;
    out["catalog_hash"] = static_cast<int64_t>(catalog.hash);
    out["militia_unit"] = static_cast<int64_t>(catalog.militia_unit);
    out["economy_good_count"] = static_cast<int64_t>(catalog.economy_good_count);
    out["unlock_count"] = static_cast<int64_t>(catalog.unlock_count);
    out["ration_need_per_head_q16"] = static_cast<int64_t>(catalog.ration_need_per_head_q16);
    Array units;
    for (size_t i = 0; i < catalog.units.size(); ++i) {
        const MilitaryUnitType &unit = catalog.units[i];
        Dictionary row;
        row["index"] = static_cast<int64_t>(i);
        row["id"] = String(unit.id.c_str());
        row["class"] = static_cast<int64_t>(unit.unit_class);
        row["militia"] = unit.is_default_militia != 0;
        row["era"] = static_cast<int64_t>(unit.era_index);
        row["unlock_bit"] = static_cast<int64_t>(unit.unlock_bit);
        row["attack_q16"] = static_cast<int64_t>(unit.attack_q16);
        row["defense_q16"] = static_cast<int64_t>(unit.defense_q16);
        row["speed_q16"] = static_cast<int64_t>(unit.speed_q16);
        row["fortification_ignore_q16"] = static_cast<int64_t>(unit.fortification_ignore_q16);
        row["training_days"] = static_cast<int64_t>(unit.training_days);
        Array equipment;
        for (int32_t s = 0; s < unit.slot_count && s < MILITARY_MAX_EQUIP_SLOTS; ++s) {
            Dictionary slot;
            slot["category"] = static_cast<int64_t>(unit.slot_category[static_cast<size_t>(s)]);
            slot["core"] = unit.slot_core[static_cast<size_t>(s)] != 0;
            slot["min_quality"] = static_cast<int64_t>(unit.slot_min_quality[static_cast<size_t>(s)]);
            slot["qty_per_100"] = unit.slot_qty_per_100[static_cast<size_t>(s)];
            slot["weight_q16"] = static_cast<int64_t>(
                unit.slot_power_weight_q16[static_cast<size_t>(s)]);
            equipment.push_back(slot);
        }
        row["wage_q16"] = static_cast<int64_t>(unit.wage_q16);
        row["mobilized"] = unit.mobilized != 0;
        PackedInt32Array proficiency;
        for (auto value : unit.proficiency_q16) proficiency.push_back(value);
        row["proficiency_q16"] = proficiency;
        row["equipment"] = equipment;
        PackedInt64Array idle, combat;
        idle.resize(MILITARY_SUPPLY_CLASSES);
        combat.resize(MILITARY_SUPPLY_CLASSES);
        for (int32_t cls = 0; cls < MILITARY_SUPPLY_CLASSES; ++cls) {
            idle[cls] = unit.idle_per_100_day[static_cast<size_t>(cls)];
            combat[cls] = unit.combat_per_100_day[static_cast<size_t>(cls)];
        }
        row["supply_idle_per_100"] = idle;
        row["supply_combat_per_100"] = combat;
        units.push_back(row);
    }
    out["units"] = units;
    Array gear_rows;
    for (size_t i = 0; i < catalog.gear.size(); ++i) {
        const MilitaryGear &gear = catalog.gear[i];
        Dictionary row;
        row["index"] = static_cast<int64_t>(catalog.units.size() + i);
        row["id"] = String(gear.id.c_str());
        row["slot"] = static_cast<int64_t>(gear.slot);
        row["gun"] = gear.gun != 0;
        row["vehicle"] = gear.vehicle != 0;
        row["complexity"] = static_cast<int64_t>(gear.complexity);
        row["era"] = static_cast<int64_t>(gear.era);
        row["category"] = static_cast<int64_t>(gear.category);
        row["unlock_bit"] = static_cast<int64_t>(gear.unlock_bit);
        row["per_100"] = gear.per_100;
        row["attack_q16"] = static_cast<int64_t>(gear.attack_q16);
        row["defense_q16"] = static_cast<int64_t>(gear.defense_q16);
        row["speed_q16"] = static_cast<int64_t>(gear.speed_q16);
        row["fortification_ignore_q16"] = static_cast<int64_t>(gear.fort_ignore_q16);
        Array upgrades;
        for (const auto &upgrade : gear.upgrades) {
            Dictionary step;
            step["unlock_bit"] = static_cast<int64_t>(upgrade.unlock_bit);
            step["attack_q16"] = static_cast<int64_t>(upgrade.attack_q16);
            step["defense_q16"] = static_cast<int64_t>(upgrade.defense_q16);
            upgrades.push_back(step);
        }
        row["upgrades"] = upgrades;
        gear_rows.push_back(row);
    }
    out["gear"] = gear_rows;
    Array categories;
    for (size_t i = 0; i < catalog.categories.size(); ++i) {
        const MilitaryEquipCategory &category = catalog.categories[i];
        Dictionary row;
        row["index"] = static_cast<int64_t>(i);
        row["id"] = String(category.id.c_str());
        PackedInt32Array goods, qualities;
        goods.resize(static_cast<int64_t>(category.good_ids.size()));
        qualities.resize(static_cast<int64_t>(category.good_ids.size()));
        for (int64_t k = 0; k < goods.size(); ++k) {
            goods[k] = category.good_ids[static_cast<size_t>(k)];
            qualities[k] = static_cast<int64_t>(category.good_quality[static_cast<size_t>(k)]);
        }
        row["goods"] = goods;
        row["qualities"] = qualities;
        categories.push_back(row);
    }
    out["categories"] = categories;
    Array buildings;
    for (size_t i = 0; i < catalog.state_buildings.size(); ++i) {
        const MilitaryStateBuilding &building = catalog.state_buildings[i];
        Dictionary row;
        row["index"] = static_cast<int64_t>(i);
        row["id"] = String(building.id.c_str());
        row["economy_building_id"] = static_cast<int64_t>(building.economy_building_id);
        row["role"] = static_cast<int64_t>(building.role);
        row["tier"] = static_cast<int64_t>(building.tier);
        row["unlock_bit"] = static_cast<int64_t>(building.unlock_bit);
        row["capacity"] = static_cast<int64_t>(building.capacity);
        row["fort_bonus_q16"] = static_cast<int64_t>(building.fort_bonus_q16);
        row["training_speed_q16"] = static_cast<int64_t>(building.training_speed_q16);
        row["upkeep_per_day"] = building.upkeep_per_day;
        row["build_days"] = static_cast<int64_t>(building.build_days);
        buildings.push_back(row);
    }
    out["state_buildings"] = buildings;
    Array supply_goods, supply_yields;
    for (int32_t cls = 0; cls < MILITARY_SUPPLY_CLASSES; ++cls) {
        const std::vector<int32_t> &goods = catalog.supply_goods[static_cast<size_t>(cls)];
        const std::vector<int32_t> &yields = catalog.supply_yield_q16[static_cast<size_t>(cls)];
        PackedInt32Array goods_row, yield_row;
        goods_row.resize(static_cast<int64_t>(goods.size()));
        yield_row.resize(static_cast<int64_t>(yields.size()));
        for (int64_t k = 0; k < goods_row.size(); ++k)
            goods_row[k] = goods[static_cast<size_t>(k)];
        for (int64_t k = 0; k < yield_row.size(); ++k)
            yield_row[k] = yields[static_cast<size_t>(k)];
        supply_goods.push_back(goods_row);
        supply_yields.push_back(yield_row);
    }
    out["supply_goods"] = supply_goods;
    out["supply_yield_q16"] = supply_yields;
    return out;
}
