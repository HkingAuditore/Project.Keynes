extends RefCounted

## Sandbox GM helpers: era switch, era procurement fill, catalog metadata, and live snapshot.

const EraAdvancementCatalogScript = preload("res://scripts/era/era_advancement_catalog.gd")
const SettlementProfileScript = preload("res://scripts/data/settlement_profile.gd")
const CountryMapQueryScript = preload("res://scripts/ui/country_map_query.gd")
const FLAG_MILESTONE := 2


static func detect_country_era(country_snapshot: Dictionary) -> int:
	var completed: PackedStringArray = country_snapshot.get(
		"technology_ids", PackedStringArray())
	if completed.is_empty():
		return 0
	var max_era := mini(
		EraAdvancementCatalogScript.era_count() - 1,
		EraAdvancementCatalogScript.MAX_ERA_INDEX)
	for era in range(max_era, 0, -1):
		var milestone := String(EraAdvancementCatalogScript.milestone_id(era))
		if not milestone.is_empty() and completed.has(milestone):
			return era
	return 0


static func build_sandbox_catalog(host) -> Dictionary:
	var eras: Array[Dictionary] = []
	var max_era := mini(
		EraAdvancementCatalogScript.era_count() - 1,
		EraAdvancementCatalogScript.MAX_ERA_INDEX)
	for era in range(0, max_era + 1):
		eras.append({
			"index": era,
			"id": EraAdvancementCatalogScript.era_id(era),
			"name": EraAdvancementCatalogScript.era_name(era),
			"milestone_id": String(EraAdvancementCatalogScript.milestone_id(era)),
		})
	var settlement_tiers: Array[Dictionary] = []
	var tier_ids := PackedStringArray()
	var tier_names := PackedStringArray()
	var tier_thresholds := PackedInt64Array()
	var economy = host._generator.get_economy_facade() \
		if host._generator != null and host._generator.has_method("get_economy_facade") else null
	if economy != null and economy.has_method("profile") and economy.profile() != null:
		var eco_profile = economy.profile()
		var sp = eco_profile.get("settlement_profile") if eco_profile is Object else null
		if sp != null:
			tier_ids = sp.get("tier_ids")
			tier_names = sp.get("tier_names")
			tier_thresholds = sp.get("population_thresholds")
	if tier_ids.is_empty():
		var fallback := SettlementProfileScript.new()
		tier_ids = fallback.tier_ids
		tier_names = fallback.tier_names
		tier_thresholds = fallback.population_thresholds
	for i in range(mini(tier_ids.size(), mini(tier_names.size(), tier_thresholds.size()))):
		settlement_tiers.append({
			"tier": i,
			"id": String(tier_ids[i]),
			"name": String(tier_names[i]),
			"threshold": int(tier_thresholds[i]),
		})

	var goods_list: Array[Dictionary] = []
	var buildings_list: Array[Dictionary] = []
	if economy != null:
		var good_ids: PackedStringArray = economy.good_ids() if economy.has_method("good_ids") else PackedStringArray()
		for i in range(good_ids.size()):
			var gid := String(good_ids[i])
			var gname: String = String(economy.good_display_name(i)) if economy.has_method("good_display_name") else gid
			goods_list.append({"id": gid, "name": gname})
		var b_ids: PackedStringArray = economy.building_type_ids() \
			if economy.has_method("building_type_ids") else PackedStringArray()
		for i in range(b_ids.size()):
			var bid := String(b_ids[i])
			var bname: String = String(economy.building_display_name(i)) if economy.has_method("building_display_name") else bid
			buildings_list.append({"id": bid, "name": bname})

	var tech_list: Array[Dictionary] = []
	var country = host._generator.get_country_facade() \
		if host._generator != null and host._generator.has_method("get_country_facade") else null
	if country != null and country.has_method("native_catalog"):
		var cat: Dictionary = country.native_catalog()
		var t_ids: PackedStringArray = cat.get("technology_ids", PackedStringArray())
		var t_names: PackedStringArray = cat.get("technology_display_names", PackedStringArray())
		var t_eras: PackedStringArray = cat.get("technology_era_ids", PackedStringArray())
		var era_order: PackedStringArray = cat.get("technology_era_ids_ordered", PackedStringArray())
		for i in range(t_ids.size()):
			var tid := String(t_ids[i])
			var tname := String(t_names[i]) if i < t_names.size() and not String(t_names[i]).is_empty() else tid
			var e_idx := era_order.find(String(t_eras[i])) if i < t_eras.size() else -1
			tech_list.append({"id": tid, "name": tname, "era_index": e_idx})

	return {
		"eras": eras,
		"settlement_tiers": settlement_tiers,
		"goods": goods_list,
		"buildings": buildings_list,
		"technologies": tech_list,
	}


static func execute_set_era(country_facade, country_handle: int, target_era: int,
		include_current_era: bool, effective_day: int, sequence: int,
		scheduled: bool) -> Dictionary:
	if country_facade == null:
		return {"ok": false, "reason": "country_facade_unavailable"}
	if country_handle == 0:
		return {"ok": false, "reason": "country_handle_invalid"}
	var max_era := mini(
		EraAdvancementCatalogScript.era_count() - 1,
		EraAdvancementCatalogScript.MAX_ERA_INDEX)
	if target_era < 0 or target_era > max_era:
		return {"ok": false, "reason": "era_index_out_of_range"}
	var snap: Dictionary = country_facade.snapshot(country_handle)
	if not bool(snap.get("ok", false)):
		return {"ok": false, "reason": "country_snapshot_unavailable"}
	var current_era := detect_country_era(snap)
	if target_era < current_era:
		return {
			"ok": false,
			"reason": "era_downgrade_not_supported",
			"message": "当前国家已处于第 %d 时代（%s），不支持回退到更低时代。" % [
				current_era, EraAdvancementCatalogScript.era_name(current_era)],
		}
	var completed_set := {}
	for tid in snap.get("technology_ids", PackedStringArray()):
		completed_set[String(tid)] = true

	var catalog: Dictionary = country_facade.native_catalog() \
		if country_facade.has_method("native_catalog") else {}
	var tech_ids: PackedStringArray = catalog.get("technology_ids", PackedStringArray())
	var era_order: PackedStringArray = catalog.get("technology_era_ids_ordered", PackedStringArray())
	var tech_eras: PackedStringArray = catalog.get("technology_era_ids", PackedStringArray())
	var tech_flags: PackedInt32Array = catalog.get("technology_flags", PackedInt32Array())
	if tech_ids.is_empty():
		return {"ok": false, "reason": "technology_catalog_unavailable"}

	var to_grant_indices: Array[int] = []
	var queued_set := {}
	var max_regular_era := target_era if include_current_era else (target_era - 1)
	if max_regular_era >= 0:
		for tech_idx in range(mini(tech_ids.size(), mini(tech_eras.size(), tech_flags.size()))):
			if (int(tech_flags[tech_idx]) & FLAG_MILESTONE) != 0:
				continue
			var tid := String(tech_ids[tech_idx])
			if tid.begins_with("app.") or completed_set.has(tid) or queued_set.has(tid):
				continue
			var pos := era_order.find(String(tech_eras[tech_idx]))
			if pos >= 0 and pos <= max_regular_era:
				queued_set[tid] = true
				to_grant_indices.append(tech_idx)

	# Grant milestones 0..target_era when target_era >= 1 (era 0 keeps opening state).
	if target_era >= 1:
		for era in range(0, target_era + 1):
			var milestone := String(EraAdvancementCatalogScript.milestone_id(era))
			if milestone.is_empty() or completed_set.has(milestone) or queued_set.has(milestone):
				continue
			var m_idx := tech_ids.find(milestone)
			if m_idx >= 0:
				queued_set[milestone] = true
				to_grant_indices.append(m_idx)

	if to_grant_indices.is_empty():
		return {
			"ok": true,
			"effective_day": effective_day,
			"target_era": target_era,
			"era_name": EraAdvancementCatalogScript.era_name(target_era),
			"granted_count": 0,
			"already_satisfied": true,
		}

	var commands: Array[Dictionary] = []
	for tech_idx in to_grant_indices:
		commands.append({
			"opcode": country_facade.Opcode.GRANT_TECHNOLOGY,
			"target_handle": country_handle,
			"technology": tech_idx,
			"effective_day": effective_day,
			"sequence": sequence,
		})
	var res: Dictionary = country_facade.submit(commands, scheduled)
	if not bool(res.get("ok", false)):
		return res
	var merged := res.duplicate(true)
	merged["target_era"] = target_era
	merged["era_name"] = EraAdvancementCatalogScript.era_name(target_era)
	merged["granted_count"] = commands.size()
	return merged


## GM 批量繁荣只需要时代里程碑即可改变时代索引。整棵科技树会产生
## 大量国家命令，容易把同一批扩张和政体命令挤出队列。里程碑仍按
## 时代顺序提交，保持每个国家的时代状态可重放且不会依赖机器负载。
static func execute_set_era_milestones_only(country_facade, country_handle: int,
		target_era: int, effective_day: int, sequence: int,
		scheduled: bool) -> Dictionary:
	if country_facade == null or country_handle == 0:
		return {"ok": false, "reason": "country_facade_unavailable"}
	var max_era := mini(EraAdvancementCatalogScript.era_count() - 1,
		EraAdvancementCatalogScript.MAX_ERA_INDEX)
	if target_era < 0 or target_era > max_era:
		return {"ok": false, "reason": "era_index_out_of_range"}
	var snap: Dictionary = country_facade.snapshot(country_handle)
	if not bool(snap.get("ok", false)):
		return {"ok": false, "reason": "country_snapshot_unavailable"}
	var completed := {}
	for tid in snap.get("technology_ids", PackedStringArray()):
		completed[String(tid)] = true
	var catalog: Dictionary = country_facade.native_catalog()
	var tech_ids: PackedStringArray = catalog.get("technology_ids", PackedStringArray())
	var commands: Array[Dictionary] = []
	for era in range(0, target_era + 1):
		var milestone := String(EraAdvancementCatalogScript.milestone_id(era))
		if milestone.is_empty() or completed.has(milestone):
			continue
		var tech_idx := tech_ids.find(milestone)
		if tech_idx < 0:
			continue
		commands.append({"opcode": country_facade.Opcode.GRANT_TECHNOLOGY,
			"target_handle": country_handle, "technology": tech_idx,
			"effective_day": effective_day, "sequence": sequence})
	if commands.is_empty():
		return {"ok": true, "effective_day": effective_day,
			"target_era": target_era,
			"era_name": EraAdvancementCatalogScript.era_name(target_era),
			"granted_count": 0, "already_satisfied": true}
	var result: Dictionary = country_facade.submit(commands, scheduled)
	if not bool(result.get("ok", false)):
		return result
	var merged := result.duplicate(true)
	merged["target_era"] = target_era
	merged["era_name"] = EraAdvancementCatalogScript.era_name(target_era)
	merged["granted_count"] = commands.size()
	return merged


static func execute_fill_era_procurement(host, country_handle: int,
		effective_day: int, sequence: int) -> Dictionary:
	if host._generator == null:
		return {"ok": false, "reason": "world_not_ready"}
	var country = host._generator.get_country_facade() \
		if host._generator.has_method("get_country_facade") else null
	var economy = host._generator.get_economy_facade() \
		if host._generator.has_method("get_economy_facade") else null
	if country == null or economy == null:
		return {"ok": false, "reason": "facade_unavailable"}
	if country_handle == 0:
		return {"ok": false, "reason": "country_handle_invalid"}
	var snap: Dictionary = country.snapshot(country_handle)
	if not bool(snap.get("ok", false)):
		return {"ok": false, "reason": "country_snapshot_unavailable"}
	var treasury: Dictionary = country.treasury_snapshot(country_handle)
	var stock_by_good := {}
	var t_goods: PackedStringArray = treasury.get("good_ids", PackedStringArray())
	var t_qtys: PackedInt64Array = treasury.get("quantities", PackedInt64Array())
	for i in range(mini(t_goods.size(), t_qtys.size())):
		stock_by_good[String(t_goods[i])] = int(t_qtys[i])

	var items: Array[Dictionary] = []
	var current_era := detect_country_era(snap)
	var next_era := current_era + 1
	if not EraAdvancementCatalogScript.is_valid_target(next_era):
		return {"ok": false, "reason": "already_max_era"}
	var territory := maxi(1, int(snap.get("territory_count", 1)))
	for raw_row in EraAdvancementCatalogScript.procurement_goods(next_era):
		var row: Dictionary = raw_row
		var gid := String(row.get("good_id", ""))
		if gid.is_empty():
			continue
		var required := EraAdvancementCatalogScript.required_quantity(row, territory)
		var current := maxi(0, int(stock_by_good.get(gid, 0)))
		var deficit := required - current
		if deficit > 0:
			items.append({"good_id": gid, "quantity_scaled": deficit, "mode": "delta"})

	if items.is_empty():
		return {"ok": true, "effective_day": effective_day, "accepted": 0, "already_satisfied": true}
	return economy.gm_treasury_goods_batch(country_handle, items, effective_day, sequence)


static func build_sandbox_snapshot(host, context: Dictionary = {}) -> Dictionary:
	var countries: Array[Dictionary] = []
	var player_handle := int(host._player_country_handle)
	var country = host._generator.get_country_facade() \
		if host._generator != null and host._generator.has_method("get_country_facade") else null
	var economy = host._generator.get_economy_facade() \
		if host._generator != null and host._generator.has_method("get_economy_facade") else null

	var seen_handles := {}
	if country != null:
		var owners := CountryMapQueryScript.owner_map(host._generator, {}, host._current_map)
		var first_cells := CountryMapQueryScript.first_cell_by_slot(owners)
		for slot in CountryMapQueryScript.occupied_slots(owners):
			var handle := CountryMapQueryScript.handle_for_slot(owners, slot, country, {}, first_cells)
			if handle == 0 or seen_handles.has(handle):
				continue
			seen_handles[handle] = true
			countries.append(_country_row(country, handle, slot, handle == player_handle))
		if player_handle != 0 and not seen_handles.has(player_handle):
			seen_handles[player_handle] = true
			countries.insert(0, _country_row(
				country, player_handle, CountryMapQueryScript.slot_of_handle(player_handle), true))
	countries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a.is_player) != bool(b.is_player):
			return bool(a.is_player)
		return int(a.slot) < int(b.slot))

	var target_country_handle := int(context.get("country_handle", player_handle))
	if target_country_handle == 0 and not countries.is_empty():
		target_country_handle = int(countries[0].handle)
	var target_treasury_goods := {}
	var target_country := {}
	if country != null and target_country_handle != 0:
		for row in countries:
			if int(row.handle) == target_country_handle:
				target_country = row
				break
		var tr: Dictionary = country.treasury_snapshot(target_country_handle)
		var g_ids: PackedStringArray = tr.get("good_ids", PackedStringArray())
		var g_qty: PackedInt64Array = tr.get("quantities", PackedInt64Array())
		for i in range(mini(g_ids.size(), g_qty.size())):
			if int(g_qty[i]) != 0:
				target_treasury_goods[String(g_ids[i])] = int(g_qty[i])

	var selected_cell := {}
	if host._selected_cell != null and host._current_map != null:
		var cell_idx := int(host._selected_cell.index)
		var c_sum: Dictionary = country.cell_summary(cell_idx) if country != null else {}
		var pop_sum: Dictionary = economy.population_cell_summary(cell_idx) \
			if economy != null and economy.has_method("population_cell_summary") else {}
		var b_snap: Dictionary = economy.building_cell_snapshot(cell_idx) \
			if economy != null and economy.has_method("building_cell_snapshot") else {}
		var m_snap: Dictionary = economy.market_cell_snapshot(cell_idx) \
			if economy != null and economy.has_method("market_cell_snapshot") else {}
		var b_rows: Array[Dictionary] = []
		var b_ids: PackedStringArray = b_snap.get("building_type_ids", PackedStringArray())
		var b_counts: PackedInt64Array = b_snap.get("building_counts_by_type",
			b_snap.get("building_counts", PackedInt64Array()))
		for i in range(mini(b_ids.size(), b_counts.size())):
			if int(b_counts[i]) <= 0:
				continue
			var bid := String(b_ids[i])
			var b_type_id: int = economy.building_type_id(StringName(bid)) \
				if economy != null and economy.has_method("building_type_id") else -1
			var b_name: String = economy.building_display_name(b_type_id) \
				if economy != null and b_type_id >= 0 and economy.has_method("building_display_name") else bid
			b_rows.append({"id": bid, "name": b_name, "count": int(b_counts[i])})
		var m_stock := {}
		var m_ids: PackedStringArray = m_snap.get("good_ids", PackedStringArray())
		var m_qtys: PackedInt64Array = m_snap.get("stock", PackedInt64Array())
		for i in range(mini(m_ids.size(), m_qtys.size())):
			if int(m_qtys[i]) != 0:
				m_stock[String(m_ids[i])] = int(m_qtys[i])
		selected_cell = {
			"index": cell_idx,
			"q": int(host._selected_cell.q),
			"r": int(host._selected_cell.r),
			"country_handle": int(c_sum.get("country_handle", 0)),
			"country_name": String(c_sum.get("country_name", "无主之地")),
			"settlement_name": String(pop_sum.get("settlement_name", "")),
			"tier": int(pop_sum.get("prosperity_tier", 0)),
			"tier_name": String(pop_sum.get("prosperity_name", "无人区")),
			"population": int(pop_sum.get("population", 0)),
			"cohort_count": int(pop_sum.get("cohort_count", 0)),
			"buildings": b_rows,
			"market_stock": m_stock,
		}

	return {
		"world_ready": host._current_map != null and host._generator != null,
		"player_country_handle": player_handle,
		"target_country_handle": target_country_handle,
		"target_country": target_country,
		"target_treasury_goods": target_treasury_goods,
		"countries": countries,
		"selected_cell": selected_cell,
	}


static func _country_row(country_facade, handle: int, slot: int, is_player: bool) -> Dictionary:
	var snap: Dictionary = country_facade.snapshot(handle)
	var era := detect_country_era(snap)
	return {
		"handle": handle,
		"slot": slot,
		"is_player": is_player,
		"name": String(snap.get("display_name", "国家 #%d" % slot)),
		"cash": int(snap.get("cash", 0)),
		"era_index": era,
		"era_name": EraAdvancementCatalogScript.era_name(era),
		"technology_count": (snap.get("technology_ids", PackedStringArray()) as PackedStringArray).size(),
		"territory_count": int(snap.get("territory_count", 0)),
	}
