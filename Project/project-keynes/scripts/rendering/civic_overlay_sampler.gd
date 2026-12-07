extends RefCounted

## 国家与经济地图专题图只读采样器（严格只读已发布帧）：
## 1. ADMIN_DISTRICT     : 行政区划（CountryFacade.world_district_overlay_snapshot）
## 2. CELL_GDP           : GDP（EconomyFacade.country_economy_overview settlements 口径）
## 3. POPULATION_DENSITY : 人口密度（settlements population 对数归一化）
## 4. SATISFACTION       : 满意度（settlements satisfaction_q16 绝对 0..1）
## 5. AGRICULTURE_OUTPUT : 农业产量（聚落农业建筑 last_output 汇总，对数归一化）
## 6. INDUSTRY_OUTPUT    : 工业产量（聚落制造/采掘/能源建筑 last_output 汇总，对数归一化）

const PAGE_LIMIT := 512
const MAX_PAGES := 4
const SECTOR_AGRICULTURE := 0
const SECTOR_EXTRACTIVE := 1
const SECTOR_MANUFACTURING := 2
const SECTOR_ENERGY := 3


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
		var last_output: PackedInt64Array = snap.get("last_output", PackedInt64Array())
		var total_out := 0.0
		var count := mini(group_types.size(), last_output.size())
		for i in range(count):
			var t_idx := int(group_types[i])
			if t_idx < 0 or t_idx >= type_ids.size():
				continue
			var sec := int(sector_by_building.get(String(type_ids[t_idx]), -1))
			var matches := (sec == SECTOR_AGRICULTURE) if want_agri \
				else (sec == SECTOR_MANUFACTURING or sec == SECTOR_EXTRACTIVE or sec == SECTOR_ENERGY)
			if matches:
				total_out += maxf(0.0, float(last_output[i]))
		if total_out > 0.0:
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


static func _building_sector_map(economy_facade) -> Dictionary:
	var out := {}
	if economy_facade == null or not economy_facade.has_method("display_catalog"):
		return out
	var catalog: Dictionary = economy_facade.display_catalog()
	var cols: Dictionary = catalog.get("construction_type_columns", {})
	var ids: PackedStringArray = cols.get("building_ids", PackedStringArray())
	var sectors: PackedInt32Array = cols.get("building_sectors", PackedInt32Array())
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
