extends RefCounted

## 国家与经济地图专题图只读采样器（严格只读已发布帧）：
## 1. ADMIN_DISTRICT     : 行政区划（CountryFacade.world_district_overlay_snapshot）
## 2. CELL_GDP           : GDP（EconomyFacade.country_economy_overview settlements 口径）
## 3. POPULATION_DENSITY : 人口密度（settlements population 对数归一化）
## 4. SATISFACTION       : 满意度（settlements satisfaction_q16 绝对 0..1）
## 5. AGRICULTURE_OUTPUT : 农业产量（聚落农业建筑 last_output 汇总，对数归一化）
## 6. INDUSTRY_OUTPUT    : 工业产量（聚落制造/采掘/能源建筑 last_output 汇总，对数归一化）

const Palette = preload("res://scripts/ui/admin_district_palette.gd")
const VisionSolverScript = preload("res://scripts/geography/vision_solver.gd")

const PAGE_LIMIT := 512
const MAX_PAGES := 4
const SECTOR_AGRICULTURE := 0
const SECTOR_EXTRACTIVE := 1
const SECTOR_MANUFACTURING := 2
const SECTOR_ENERGY := 3
const DISTRICT_PALETTE_SIZE := Palette.PALETTE_SIZE


## 采样行政区划专题图（只读已发布快照 + MapData.country_slot_arr 领土镜像）。
## 对相邻区划做确定性图着色（1..DISTRICT_PALETTE_SIZE），确保相邻省份色差清晰；
## 0 = 已归属但未被行政区划覆盖的独立散地；并标记本国与外国，供 shader 压暗外国区划。
static func sample_admin_districts(map: MapData, country_facade, generator = null) -> Dictionary:
	if map == null or country_facade == null \
			or not country_facade.has_method("world_district_overlay_snapshot"):
		return {"ok": false}
	var snap: Dictionary = country_facade.world_district_overlay_snapshot()
	if not bool(snap.get("ok", false)):
		return {"ok": false}
	var n_cells := map.cell_count()
	if n_cells <= 0:
		return {"ok": false}
	var d_valid := PackedByteArray()
	var d_buckets := PackedByteArray()
	var d_centers := PackedByteArray()
	var d_foreign := PackedByteArray()
	d_valid.resize(n_cells)
	d_valid.fill(0)
	d_buckets.resize(n_cells)
	d_buckets.fill(0)
	d_centers.resize(n_cells)
	d_centers.fill(0)
	d_foreign.resize(n_cells)
	d_foreign.fill(0)

	var cell_dids: PackedInt32Array = snap.get("cell_district_id", PackedInt32Array())
	var cell_owners: PackedInt32Array = snap.get("cell_owner_slot", PackedInt32Array())
	if cell_owners.size() < n_cells and map.country_slot_arr.size() > 0:
		cell_owners = map.country_slot_arr
	var centers: PackedInt32Array = snap.get("district_center_cells", PackedInt32Array())
	var district_ids: PackedInt32Array = snap.get("district_ids", PackedInt32Array())
	var district_slots: PackedInt32Array = snap.get("district_country_slots", PackedInt32Array())
	var district_names: PackedStringArray = snap.get("district_name_overrides", PackedStringArray())
	var capital_cells: PackedInt32Array = snap.get("country_capital_cells", PackedInt32Array())
	var is_water_arr: PackedByteArray = map.is_water_arr

	var player_slot := _resolve_player_slot(generator, country_facade, cell_owners)
	var slot_by_did: Dictionary = {}
	for i in range(mini(district_ids.size(), district_slots.size())):
		var did_key := int(district_ids[i])
		if did_key > 0:
			slot_by_did[did_key] = int(district_slots[i])

	var color_by_did := Palette.assign_buckets_from_world_snapshot(map, snap)
	var topo_hash: int = 2166136261
	topo_hash = int((topo_hash ^ (player_slot + 2)) * 16777619) & 0x7FFFFFFF

	for i in range(n_cells):
		var is_land := i >= is_water_arr.size() or is_water_arr[i] == 0
		if not is_land:
			continue
		var did := int(cell_dids[i]) if i < cell_dids.size() else -1
		var owner_slot := int(cell_owners[i]) if i < cell_owners.size() else -1
		if owner_slot < 0 and did > 0:
			owner_slot = int(slot_by_did.get(did, -1))
		if owner_slot < 0 and did <= 0:
			continue
		if not _district_cell_shown(map, i):
			continue
		d_valid[i] = 1
		var is_for := 1 if (player_slot >= 0 and owner_slot >= 0 and owner_slot != player_slot) else 0
		d_foreign[i] = is_for
		if did <= 0:
			d_buckets[i] = 0
		else:
			d_buckets[i] = int(color_by_did.get(did, Palette.fallback_bucket(did, owner_slot)))
		topo_hash = int((topo_hash ^ ((did + 3) * 131 + owner_slot * 17 + i)) * 16777619) & 0x7FFFFFFF

	for c in centers:
		if c >= 0 and c < n_cells and _district_cell_shown(map, c):
			d_centers[c] = 1
			if d_valid[c] == 0 and (c >= is_water_arr.size() or is_water_arr[c] == 0):
				d_valid[c] = 1
		topo_hash = int((topo_hash ^ (c + 11)) * 16777619) & 0x7FFFFFFF
	for nm in district_names:
		topo_hash = int((topo_hash ^ nm.hash()) * 16777619) & 0x7FFFFFFF

	var settlement_names_by_cell := _collect_player_settlement_names(generator, country_facade)

	return {
		"ok": true,
		"mode": OverlayMode.MODE.ADMIN_DISTRICTS,
		"player_slot": player_slot,
		"topology_hash": topo_hash,
		"district_valid": d_valid,
		"district_buckets": d_buckets,
		"district_is_center": d_centers,
		"district_is_foreign": d_foreign,
		"cell_district_id": cell_dids,
		"cell_owner_slot": cell_owners,
		"district_ids": district_ids,
		"district_country_slots": district_slots,
		"district_center_cells": centers,
		"district_name_overrides": district_names,
		"country_capital_cells": capital_cells,
		"settlement_names_by_cell": settlement_names_by_cell,
	}


## 辖区图层会画到警告图标之上，因此不能再靠迷雾盖住未揭开的格子。
static func _district_cell_shown(map: MapData, idx: int) -> bool:
	var state := VisionSolverScript.displayed_fog_state(map, idx)
	if state == VisionSolverScript.FOG_UNAVAILABLE:
		state = VisionSolverScript.fog_state(map, idx)
	return state == VisionSolverScript.FOG_VISIBLE


static func _resolve_player_slot(generator, country_facade, cell_owners: PackedInt32Array) -> int:
	if generator != null and generator.has_method("gameplay_start_report"):
		var report: Dictionary = generator.gameplay_start_report()
		if bool(report.get("ok", false)):
			var start_cell := int(report.get("cell", -1))
			if start_cell >= 0 and start_cell < cell_owners.size():
				var slot := int(cell_owners[start_cell])
				if slot >= 0:
					return slot
	var handle := _resolve_player_handle(generator, country_facade)
	if handle > 0 and country_facade != null and country_facade.has_method("districts_snapshot"):
		var ds: Dictionary = country_facade.districts_snapshot(handle)
		if bool(ds.get("ok", false)):
			return int(ds.get("country_slot", -1))
	return -1


static func _collect_player_settlement_names(generator, country_facade) -> Dictionary:
	var out: Dictionary = {}
	if generator == null or not generator.has_method("get_economy_facade"):
		return out
	var eco = generator.get_economy_facade()
	var handle := _resolve_player_handle(generator, country_facade)
	if eco == null or handle <= 0 or not eco.has_method("country_economy_overview"):
		return out
	var offset := 0
	for _p in range(MAX_PAGES):
		var page: Dictionary = eco.country_economy_overview(
			handle, "settlements", -1, -1, offset, PAGE_LIMIT)
		if not bool(page.get("ok", false)):
			break
		var cells: PackedInt32Array = page.get("cell_indices", PackedInt32Array())
		var names: PackedStringArray = page.get("settlement_names", PackedStringArray())
		var active: PackedByteArray = page.get("name_active", PackedByteArray())
		for i in range(cells.size()):
			var is_named := i < active.size() and int(active[i]) != 0
			if is_named and i < names.size():
				var nm := String(names[i]).strip_edges()
				if not nm.is_empty():
					out[int(cells[i])] = nm
		if cells.is_empty() or not bool(page.get("has_more", false)):
			break
		offset += cells.size()
	return out


static func is_civic_overlay_mode(mode: int) -> bool:
	return mode in [
		OverlayMode.MODE.CELL_GDP,
		OverlayMode.MODE.POPULATION_DENSITY,
		OverlayMode.MODE.SATISFACTION,
		OverlayMode.MODE.AGRICULTURE_OUTPUT,
		OverlayMode.MODE.INDUSTRY_OUTPUT,
	]


## 统一入口：返回 {ok, mode, buckets: PackedByteArray, values: PackedFloat32Array, valid: PackedByteArray}
static func sample(map: MapData, generator, mode: int, player_handle: int = 0) -> Dictionary:
	if map == null or generator == null:
		return {"ok": false}
	var n_cells := map.cell_count()
	if n_cells <= 0:
		return {"ok": false}
	var country_facade = generator.get_country_facade() \
		if generator.has_method("get_country_facade") else null
	var economy_facade = generator.get_economy_facade() \
		if generator.has_method("get_economy_facade") else null
	var handle := player_handle if player_handle > 0 else _resolve_player_handle(generator, country_facade)
	if handle <= 0 or economy_facade == null:
		return {"ok": false}
	if mode == OverlayMode.MODE.AGRICULTURE_OUTPUT or mode == OverlayMode.MODE.INDUSTRY_OUTPUT:
		return _sample_sector_output(map, economy_facade, handle, mode)
	return _sample_settlement_metric(map, economy_facade, handle, mode)


static func _sample_settlement_metric(map: MapData, economy_facade, country_handle: int,
		mode: int) -> Dictionary:
	var settlements := _collect_settlements(economy_facade, country_handle)
	if settlements.is_empty():
		return {"ok": false}
	var n_cells := map.cell_count()
	var raw_values := PackedFloat32Array()
	raw_values.resize(n_cells)
	raw_values.fill(0.0)
	var valid := PackedByteArray()
	valid.resize(n_cells)
	valid.fill(0)
	var max_val := 0.0
	for row_val in settlements:
		var row: Dictionary = row_val
		var cell := int(row.get("cell", -1))
		if cell < 0 or cell >= n_cells:
			continue
		valid[cell] = 1
		var v := 0.0
		match mode:
			OverlayMode.MODE.CELL_GDP:
				v = maxf(0.0, float(row.get("gdp_per_day", 0.0)))
			OverlayMode.MODE.POPULATION_DENSITY:
				v = maxf(0.0, float(row.get("population", 0)))
			OverlayMode.MODE.SATISFACTION:
				v = clampf(float(row.get("satisfaction_q16", 0)) / 65536.0, 0.0, 1.0)
		raw_values[cell] = v
		if v > max_val:
			max_val = v
	var values := PackedFloat32Array()
	values.resize(n_cells)
	values.fill(0.0)
	if mode == OverlayMode.MODE.SATISFACTION:
		values = raw_values
	else:
		var denom := log(1.0 + max_val)
		for idx in range(n_cells):
			if valid[idx] != 0:
				values[idx] = clampf(log(1.0 + raw_values[idx]) / denom, 0.0, 1.0) if denom > 0.0 else 0.0
	return {
		"ok": true,
		"mode": mode,
		"buckets": PackedByteArray(),
		"values": values,
		"valid": valid,
	}


static func _sample_sector_output(map: MapData, economy_facade, country_handle: int,
		mode: int) -> Dictionary:
	if not economy_facade.has_method("building_cell_snapshot"):
		return {"ok": false}
	var settlements := _collect_settlements(economy_facade, country_handle)
	if settlements.is_empty():
		return {"ok": false}
	var sector_by_building := _building_sector_map(economy_facade)
	var want_agri := mode == OverlayMode.MODE.AGRICULTURE_OUTPUT
	var n_cells := map.cell_count()
	var raw_values := PackedFloat32Array()
	raw_values.resize(n_cells)
	raw_values.fill(0.0)
	var valid := PackedByteArray()
	valid.resize(n_cells)
	valid.fill(0)
	var max_val := 0.0
	for row_val in settlements:
		var cell := int((row_val as Dictionary).get("cell", -1))
		if cell < 0 or cell >= n_cells:
			continue
		var snap: Dictionary = economy_facade.building_cell_snapshot(cell)
		if not bool(snap.get("ok", false)):
			continue
		var type_ids: PackedStringArray = snap.get("building_type_ids", PackedStringArray())
		var group_types: PackedInt32Array = snap.get("group_type_ids", PackedInt32Array())
		var group_counts: PackedInt64Array = snap.get("group_counts", PackedInt64Array())
		var last_output: PackedInt64Array = snap.get("last_output", PackedInt64Array())
		var total_out := 0.0
		var has_sector := false
		var count := mini(group_types.size(), last_output.size())
		for i in range(count):
			var t_idx := int(group_types[i])
			if t_idx < 0 or t_idx >= type_ids.size():
				continue
			if i < group_counts.size() and int(group_counts[i]) <= 0:
				continue
			var sec := int(sector_by_building.get(String(type_ids[t_idx]), -1))
			var matches := (sec == SECTOR_AGRICULTURE) if want_agri \
				else (sec == SECTOR_MANUFACTURING or sec == SECTOR_EXTRACTIVE or sec == SECTOR_ENERGY)
			if matches:
				has_sector = true
				total_out += maxf(0.0, float(last_output[i]))
		if has_sector:
			valid[cell] = 1
			raw_values[cell] = total_out
			if total_out > max_val:
				max_val = total_out
	var values := PackedFloat32Array()
	values.resize(n_cells)
	values.fill(0.0)
	var denom := log(1.0 + max_val)
	for idx in range(n_cells):
		if valid[idx] != 0:
			values[idx] = clampf(log(1.0 + raw_values[idx]) / denom, 0.0, 1.0) if denom > 0.0 else 0.0
	return {
		"ok": true,
		"mode": mode,
		"buckets": PackedByteArray(),
		"values": values,
		"valid": valid,
	}


static func _collect_settlements(economy_facade, country_handle: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if economy_facade == null or not economy_facade.has_method("country_economy_overview"):
		return out
	var offset := 0
	var pages := 0
	while pages < MAX_PAGES:
		var page: Dictionary = economy_facade.country_economy_overview(
			country_handle, "settlements", -1, -1, offset, PAGE_LIMIT)
		pages += 1
		if not bool(page.get("ok", false)):
			break
		var cells: PackedInt32Array = page.get("cell_indices", PackedInt32Array())
		var pops: PackedInt64Array = page.get("population", PackedInt64Array())
		var sats: PackedInt32Array = page.get("satisfaction_q16", PackedInt32Array())
		var profits: PackedInt64Array = page.get("profit_per_day", PackedInt64Array())
		var wages: PackedInt64Array = page.get("wages_paid_per_day", PackedInt64Array())
		for i in range(cells.size()):
			var p_day := float(profits[i]) if i < profits.size() else 0.0
			var w_day := float(wages[i]) if i < wages.size() else 0.0
			out.append({
				"cell": int(cells[i]),
				"population": int(pops[i]) if i < pops.size() else 0,
				"satisfaction_q16": int(sats[i]) if i < sats.size() else 0,
				"gdp_per_day": p_day + w_day,
			})
		if cells.is_empty() or not bool(page.get("has_more", false)):
			break
		offset += cells.size()
	return out


static func _sector_columns(source: Dictionary) -> Array:
	var ids: PackedStringArray = source.get("building_type_ids", PackedStringArray())
	if ids.is_empty():
		ids = source.get("building_ids", PackedStringArray())
	var sectors: PackedInt32Array = source.get("building_economic_sectors", PackedInt32Array())
	if sectors.is_empty():
		sectors = source.get("building_sectors", PackedInt32Array())
	return [ids, sectors]


## 正式门面只有 `construction_type_columns()`，列名是 building_type_ids /
## building_economic_sectors。旧测试夹具把列塞在 display_catalog 里，两种都认。
static func _building_sector_map(economy_facade) -> Dictionary:
	var out := {}
	if economy_facade == null:
		return out
	var ids := PackedStringArray()
	var sectors := PackedInt32Array()
	if economy_facade.has_method("construction_type_columns"):
		var pair: Array = _sector_columns(economy_facade.construction_type_columns())
		ids = pair[0]
		sectors = pair[1]
	if ids.is_empty() and economy_facade.has_method("display_catalog"):
		var catalog: Dictionary = economy_facade.display_catalog()
		var nested: Dictionary = catalog.get("construction_type_columns", {})
		var pair: Array = _sector_columns(nested if not nested.is_empty() else catalog)
		ids = pair[0]
		sectors = pair[1]
	for i in range(mini(ids.size(), sectors.size())):
		out[String(ids[i])] = int(sectors[i])
	return out


static func _resolve_player_handle(generator, country_facade) -> int:
	if generator == null or country_facade == null:
		return 0
	if not generator.has_method("gameplay_start_report") \
			or not country_facade.has_method("cell_summary"):
		return 0
	var report: Dictionary = generator.gameplay_start_report()
	if not bool(report.get("ok", false)):
		return 0
	var start_cell := int(report.get("cell", -1))
	if start_cell < 0:
		return 0
	var cs: Dictionary = country_facade.cell_summary(start_cell)
	return int(cs.get("country_handle", 0)) if bool(cs.get("owned", false)) else 0
