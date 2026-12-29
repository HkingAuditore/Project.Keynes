extends RefCounted

## 随军人口取后台已确认入团人数。临时人员账并入主账期间，同一军团只统计一次。
## 旧的测试视图缺少 serving_population 时才读取经济人员账，绝不采用训练计划数。
## - 地块口径只计入归属本格所有者的友方部队（`owner_slot >= 0`、非 `foreign`、且
##   `army.owner_slot == cell.owner_slot`），他国/敌方过境部队与无主荒野绝不计入。
## - 只读已发布的 `MilitaryFacade` 快照，不直接访问原生绑定，不改写模拟状态。

const SOLDIER_PROFESSION_ID := "soldier"
const SOLDIER_DEFAULT_NAME := "士兵"
const Q16 := 65536
const MONEY_SCALE := 10000.0


static func empty_entry() -> Dictionary:
	return {
		"ok": false,
		"population": 0,
		"funds": 0,
		"observed_population": 0,
		"epoch_income": 0,
		"epoch_expense": 0,
		"income_per_day": 0,
		"expense_per_day": 0,
		"army_count": 0,
		"ration_q16": Q16,
		"satisfaction_q16": Q16,
		"revision": 0,
		"armies": [],
	}


static func empty_country() -> Dictionary:
	return {
		"ok": false,
		"population": 0,
		"funds": 0,
		"observed_population": 0,
		"epoch_income": 0,
		"epoch_expense": 0,
		"income_per_day": 0,
		"expense_per_day": 0,
		"army_count": 0,
		"ration_q16": Q16,
		"satisfaction_q16": Q16,
		"by_cell": {},
	}


## 从门面、生成器、视图模型或壳字典安全解析已配置的 MilitaryFacade。
static func resolve_military_facade(source):
	if source == null:
		return null
	var candidate = null
	if source is Dictionary:
		var dict: Dictionary = source
		candidate = dict.get("military_facade", null)
		if candidate == null and dict.has("generator"):
			return resolve_military_facade(dict.get("generator", null))
	elif source is Object:
		if source.has_method("cell_snapshot") or source.has_method("armies"):
			candidate = source
		elif source.has_method("get_military_facade"):
			candidate = source.get_military_facade()
		elif source.has_method("military_facade"):
			candidate = source.military_facade()
		elif source.has_method("_military_facade"):
			candidate = source._military_facade()
	if candidate == null or not (candidate is Object):
		return null
	if candidate.has_method("is_configured") and not bool(candidate.is_configured()):
		return null
	return candidate


static func _lane_metrics(military_facade, row: Dictionary) -> Dictionary:
	var handle := int(row.get("handle", 0))
	var detail: Dictionary = row
	if not (row.has("lane_supported") and row.has("lane_population")):
		if handle <= 0 or military_facade == null or not military_facade.has_method("army"):
			return {"supported": false, "population": 0, "funds": 0, "ration_q16": Q16}
		var fetched = military_facade.army(handle)
		if not (fetched is Dictionary) or not bool((fetched as Dictionary).get("ok", false)):
			return {"supported": false, "population": 0, "funds": 0, "ration_q16": Q16}
		detail = fetched
	var supported := bool(detail.get("lane_supported", false))
	var lane_pop := int(detail.get("serving_population", detail.get("lane_population", -1)))
	if not supported or lane_pop <= 0:
		return {"supported": supported, "population": 0, "funds": 0, "ration_q16": Q16}
	var lane_funds := maxi(0, int(detail.get("lane_funds", 0)))
	var ration_q16 := clampi(
		int(detail.get("ration_ratio_q16", row.get("ration_ratio_q16", Q16))), 0, Q16)
	return {
		"supported": true,
		"population": lane_pop,
		"funds": lane_funds,
		"consumption": detail.get("lane_consumption", {}),
		"ration_q16": ration_q16,
		"handle": handle,
		"cell": int(detail.get("cell", row.get("cell", -1))),
		"owner_slot": int(detail.get("owner_slot", row.get("owner_slot", -1))),
	}


## 单格友方在编部队统计：仅计入与地块所有者同槽且已落入经济人员通道的部队。
static func for_cell(source, cell_idx: int, observer_handle: int = 0) -> Dictionary:
	var facade = resolve_military_facade(source)
	if facade == null or cell_idx < 0 or not facade.has_method("cell_snapshot"):
		return empty_entry()
	var snap = facade.cell_snapshot(cell_idx, observer_handle)
	if not (snap is Dictionary) or not bool((snap as Dictionary).get("ok", false)):
		return empty_entry()
	var snap_dict: Dictionary = snap
	var cell_owner_slot := int(snap_dict.get("owner_slot", -1))
	var revision := int(snap_dict.get("revision", snap_dict.get("last_step_day", 0)))
	if cell_owner_slot < 0:
		return {
			"ok": true, "population": 0, "funds": 0, "army_count": 0,
			"ration_q16": Q16, "satisfaction_q16": Q16, "revision": revision, "armies": [],
		}
	var total_pop := 0
	var total_funds := 0
	var ration_weighted := 0
	var army_count := 0
	var matched: Array = []
	for raw in snap_dict.get("armies", []):
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if bool(row.get("foreign", false)):
			continue
		var army_owner_slot := int(row.get("owner_slot", -1))
		if army_owner_slot < 0 or army_owner_slot != cell_owner_slot:
			continue
		var lane := _lane_metrics(facade, row)
		var pop := int(lane.get("population", 0))
		if pop <= 0:
			continue
		total_pop += pop
		total_funds += int(lane.get("funds", 0))
		ration_weighted += int(lane.get("ration_q16", Q16)) * pop
		army_count += 1
		matched.append(lane)
	var avg_ration := int(ration_weighted / total_pop) if total_pop > 0 else Q16
	return {
		"ok": true,
		"population": total_pop,
		"funds": total_funds,
		"army_count": army_count,
		"ration_q16": avg_ration,
		"satisfaction_q16": avg_ration,
		"revision": revision,
		"armies": matched,
	}


## 提取单支部队已结算的收支口径；字段缺失、天数非法、人数不匹配或负值时拒绝。
static func _lane_cashflow(lane: Dictionary) -> Dictionary:
	var report = lane.get("consumption", {})
	if not (report is Dictionary):
		return {"ok": false}
	var report_dict: Dictionary = report
	var days := int(report_dict.get("days", 0))
	var count := int(report_dict.get("people", 0))
	var needs = report_dict.get("needs", [])
	if days <= 0 or count <= 0 or count != int(lane.get("population", 0)) \
			or not (needs is Array) or (needs as Array).is_empty():
		return {"ok": false}
	var income := int(report_dict.get("income", 0))
	if income < 0:
		return {"ok": false}
	var expense := 0
	for raw in (needs as Array):
		if not (raw is Dictionary):
			return {"ok": false}
		var cost := int((raw as Dictionary).get("cost", 0))
		if cost < 0:
			return {"ok": false}
		expense += cost
	return {
		"ok": true,
		"people": count,
		"epoch_income": income,
		"epoch_expense": expense,
		"income_per_day": float(income) / float(days),
		"expense_per_day": float(expense) / float(days),
	}


## 全国在编部队统计：汇总归属该国且已落入经济人员通道的所有部队，并按所在格索引。
static func for_country(source, country_handle: int) -> Dictionary:
	var facade = resolve_military_facade(source)
	if facade == null or country_handle <= 0 or not facade.has_method("armies"):
		return empty_country()
	var raw_armies = facade.armies(country_handle)
	if not (raw_armies is Array):
		return empty_country()
	var total_pop := 0
	var total_funds := 0
	var total_observed := 0
	var total_epoch_income := 0
	var total_epoch_expense := 0
	var total_income_day := 0.0
	var total_expense_day := 0.0
	var total_ration_weighted := 0
	var army_count := 0
	var cell_accum: Dictionary = {}
	for raw in (raw_armies as Array):
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var lane := _lane_metrics(facade, row)
		var pop := int(lane.get("population", 0))
		if pop <= 0:
			continue
		var funds := int(lane.get("funds", 0))
		var ration := int(lane.get("ration_q16", Q16))
		var cashflow := _lane_cashflow(lane)
		var cf_ok := bool(cashflow.get("ok", false))
		total_pop += pop
		total_funds += funds
		total_ration_weighted += ration * pop
		army_count += 1
		if cf_ok:
			total_observed += int(cashflow.get("people", 0))
			total_epoch_income += int(cashflow.get("epoch_income", 0))
			total_epoch_expense += int(cashflow.get("epoch_expense", 0))
			total_income_day += float(cashflow.get("income_per_day", 0.0))
			total_expense_day += float(cashflow.get("expense_per_day", 0.0))
		var cell := int(lane.get("cell", -1))
		if cell >= 0:
			var bucket: Dictionary = cell_accum.get(cell, {
				"ok": true, "population": 0, "funds": 0, "army_count": 0,
				"ration_weighted": 0, "observed_population": 0,
				"epoch_income": 0, "epoch_expense": 0,
				"income_per_day": 0.0, "expense_per_day": 0.0,
			})
			bucket["population"] = int(bucket["population"]) + pop
			bucket["funds"] = int(bucket["funds"]) + funds
			bucket["army_count"] = int(bucket["army_count"]) + 1
			bucket["ration_weighted"] = int(bucket["ration_weighted"]) + ration * pop
			if cf_ok:
				bucket["observed_population"] = int(bucket["observed_population"]) + int(cashflow.get("people", 0))
				bucket["epoch_income"] = int(bucket["epoch_income"]) + int(cashflow.get("epoch_income", 0))
				bucket["epoch_expense"] = int(bucket["epoch_expense"]) + int(cashflow.get("epoch_expense", 0))
				bucket["income_per_day"] = float(bucket["income_per_day"]) + float(cashflow.get("income_per_day", 0.0))
				bucket["expense_per_day"] = float(bucket["expense_per_day"]) + float(cashflow.get("expense_per_day", 0.0))
			cell_accum[cell] = bucket
	var by_cell: Dictionary = {}
	for cell_key in cell_accum.keys():
		var bucket: Dictionary = cell_accum[cell_key]
		var cpop := int(bucket["population"])
		var cration := int(bucket["ration_weighted"]) / cpop if cpop > 0 else Q16
		by_cell[int(cell_key)] = {
			"ok": true,
			"population": cpop,
			"funds": int(bucket["funds"]),
			"observed_population": int(bucket["observed_population"]),
			"epoch_income": int(bucket["epoch_income"]),
			"epoch_expense": int(bucket["epoch_expense"]),
			"income_per_day": roundi(float(bucket["income_per_day"])),
			"expense_per_day": roundi(float(bucket["expense_per_day"])),
			"army_count": int(bucket["army_count"]),
			"ration_q16": cration,
			"satisfaction_q16": cration,
		}
	var avg_ration := int(total_ration_weighted / total_pop) if total_pop > 0 else Q16
	return {
		"ok": true,
		"population": total_pop,
		"funds": total_funds,
		"observed_population": total_observed,
		"epoch_income": total_epoch_income,
		"epoch_expense": total_epoch_expense,
		"income_per_day": roundi(total_income_day),
		"expense_per_day": roundi(total_expense_day),
		"army_count": army_count,
		"ration_q16": avg_ration,
		"satisfaction_q16": avg_ration,
		"by_cell": by_cell,
	}


static func entry_for_scope(country_info: Dictionary, scope_cell: int = -1) -> Dictionary:
	if not bool(country_info.get("ok", false)):
		return empty_entry()
	if scope_cell < 0:
		return country_info
	var by_cell: Dictionary = country_info.get("by_cell", {})
	if by_cell.has(scope_cell):
		return by_cell[scope_cell]
	return empty_entry()


static func soldier_profession_index(economy_facade) -> int:
	if economy_facade == null or not economy_facade.has_method("profession_ids"):
		return -1
	var ids: PackedStringArray = economy_facade.profession_ids()
	return ids.find(SOLDIER_PROFESSION_ID)


static func resolve_soldier_display_name(snapshot: Dictionary) -> String:
	var stable_ids: PackedStringArray = snapshot.get(
		"profession_stable_ids", PackedStringArray())
	var names: PackedStringArray = snapshot.get(
		"profession_display_names", PackedStringArray())
	var idx := stable_ids.find(SOLDIER_PROFESSION_ID)
	if idx >= 0 and idx < names.size() and not String(names[idx]).is_empty():
		return String(names[idx])
	return SOLDIER_DEFAULT_NAME


## 归并到全国/单格 summary 快照（不改写原字典）。
static func apply_to_country_summary(summary: Dictionary, country_info: Dictionary,
		scope_cell: int = -1) -> Dictionary:
	if not bool(summary.get("ok", false)):
		return summary
	var entry := entry_for_scope(country_info, scope_cell)
	var army_pop := int(entry.get("population", 0))
	if army_pop <= 0:
		return summary
	var resident_pop := int(summary.get("population", 0))
	if scope_cell >= 0 and resident_pop <= 0:
		return summary
	var out := summary.duplicate(false)
	out["resident_population"] = resident_pop
	out["local_army_population"] = army_pop
	out["local_army_funds"] = int(entry.get("funds", 0))
	out["local_army_count"] = int(entry.get("army_count", 0))
	out["population"] = resident_pop + army_pop
	if out.has("funds"):
		out["funds"] = int(out.get("funds", 0)) + int(entry.get("funds", 0))
	if int(entry.get("observed_population", 0)) > 0:
		if out.has("income_per_day"):
			out["income_per_day"] = int(out.get("income_per_day", 0)) + int(entry.get("income_per_day", 0))
		if out.has("expense_per_day"):
			out["expense_per_day"] = int(out.get("expense_per_day", 0)) + int(entry.get("expense_per_day", 0))
	if resident_pop <= 0:
		var ration := int(entry.get("ration_q16", Q16))
		if out.has("satisfaction_q16"):
			out["satisfaction_q16"] = ration
		if out.has("survival_satisfaction_q16"):
			out["survival_satisfaction_q16"] = ration
	return out


## 归并到全国/单格 professions 快照（不改写原字典）。
static func apply_to_country_professions(professions: Dictionary, country_info: Dictionary,
		scope_cell: int = -1, soldier_name: String = SOLDIER_DEFAULT_NAME,
		soldier_prof_idx: int = -1) -> Dictionary:
	if not bool(professions.get("ok", false)):
		return professions
	var entry := entry_for_scope(country_info, scope_cell)
	var army_pop := int(entry.get("population", 0))
	if army_pop <= 0:
		return professions
	var raw_pops: PackedInt64Array = professions.get("population", PackedInt64Array())
	if scope_cell >= 0:
		var resident_sum := 0
		for v in raw_pops:
			resident_sum += maxi(0, int(v))
		if resident_sum <= 0:
			return professions
	var out := professions.duplicate(false)
	var stable_ids: PackedStringArray = PackedStringArray(
		professions.get("profession_stable_ids", PackedStringArray()))
	var pops: PackedInt64Array = PackedInt64Array(raw_pops)
	var army_funds := int(entry.get("funds", 0))
	var has_cashflow := int(entry.get("observed_population", 0)) > 0
	var army_epoch_income := int(entry.get("epoch_income", 0)) if has_cashflow else 0
	var army_epoch_expense := int(entry.get("epoch_expense", 0)) if has_cashflow else 0
	var army_income_day := int(entry.get("income_per_day", 0)) if has_cashflow else 0
	var army_expense_day := int(entry.get("expense_per_day", 0)) if has_cashflow else 0
	var soldier_row := stable_ids.find(SOLDIER_PROFESSION_ID)
	if soldier_row >= 0 and soldier_row < pops.size():
		pops[soldier_row] = int(pops[soldier_row]) + army_pop
		out["population"] = pops
		_add_i64(out, "funds", soldier_row, army_funds)
		if has_cashflow:
			_add_i64(out, "epoch_income", soldier_row, army_epoch_income)
			_add_i64(out, "epoch_expense", soldier_row, army_epoch_expense)
			_add_i64(out, "income_per_day", soldier_row, army_income_day)
			_add_i64(out, "expense_per_day", soldier_row, army_expense_day)
		return out
	# 本范围内无常驻士兵队列时，补出一条随军补给的士兵职业行。
	var ration := int(entry.get("ration_q16", Q16))
	var army_cells := 1 if scope_cell >= 0 else maxi(1, (country_info.get("by_cell", {}) as Dictionary).size())
	var army_count := maxi(1, int(entry.get("army_count", 1)))
	stable_ids.append(SOLDIER_PROFESSION_ID)
	out["profession_stable_ids"] = stable_ids
	if out.has("profession_display_names"):
		var names := PackedStringArray(out.get("profession_display_names", PackedStringArray()))
		names.append(soldier_name if not soldier_name.is_empty() else SOLDIER_DEFAULT_NAME)
		out["profession_display_names"] = names
	if out.has("profession_indices"):
		var indices := PackedInt32Array(out.get("profession_indices", PackedInt32Array()))
		indices.append(soldier_prof_idx)
		out["profession_indices"] = indices
	pops.append(army_pop)
	out["population"] = pops
	_append_i64(out, "cohort_count", army_count)
	_append_i64(out, "cell_count", army_cells)
	_append_i64(out, "funds", army_funds)
	for zero_key in ["owner_employed", "employee_employed", "unemployed",
			"tax_per_day", "subsidy_per_day", "in_kind_income_per_day"]:
		_append_i64(out, zero_key, 0)
	_append_i64(out, "epoch_income", army_epoch_income)
	_append_i64(out, "epoch_expense", army_epoch_expense)
	_append_i64(out, "income_per_day", army_income_day)
	_append_i64(out, "expense_per_day", army_expense_day)
	_append_i32(out, "satisfaction_q16", ration)
	_append_i32(out, "survival_satisfaction_q16", ration)
	# 口粮保障直接对应 0..3（赤贫..温饱）的展示生活档，避免把吃饱的部队标成「赤贫」。
	var living_q16 := roundi(clampf(float(ration) / float(Q16), 0.0, 1.0) * 3.0 * float(Q16))
	_append_i32(out, "living_standard_level_q16", living_q16)
	var dim_count := int(out.get("satisfaction_dimension_count", 8))
	if out.has("satisfaction_dims_q16") and dim_count > 0:
		var dims := PackedInt32Array(out.get("satisfaction_dims_q16", PackedInt32Array()))
		for d in range(dim_count):
			dims.append(ration if d == 0 else -1)
		out["satisfaction_dims_q16"] = dims
	if out.has("satisfaction_dims_population") and dim_count > 0:
		var dims_pop := PackedInt64Array(out.get("satisfaction_dims_population", PackedInt64Array()))
		for d in range(dim_count):
			dims_pop.append(army_pop if d == 0 else 0)
		out["satisfaction_dims_population"] = dims_pop
	var need_count := int(out.get("need_count", 0))
	if out.has("worst_need_population") and need_count > 0:
		var worst := PackedInt64Array(out.get("worst_need_population", PackedInt64Array()))
		for _n in range(need_count):
			worst.append(0)
		out["worst_need_population"] = worst
	return out


## 归并到全国 settlements/cells 快照（同时更新逐城职业分布中的士兵人数）。
static func apply_to_country_settlements(page: Dictionary, country_info: Dictionary,
		soldier_prof_idx: int = -1) -> Dictionary:
	if not bool(page.get("ok", false)) or not bool(country_info.get("ok", false)):
		return page
	var by_cell: Dictionary = country_info.get("by_cell", {})
	if by_cell.is_empty():
		return page
	var cells: PackedInt32Array = page.get("cell_indices", PackedInt32Array())
	if cells.is_empty():
		return page
	var any_match := false
	for c in cells:
		if by_cell.has(int(c)) and int((by_cell[int(c)] as Dictionary).get("population", 0)) > 0:
			any_match = true
			break
	if not any_match:
		return page
	var out := page.duplicate(false)
	var pops := PackedInt64Array(out.get("population", PackedInt64Array()))
	var has_funds := out.has("funds")
	var funds_arr := PackedInt64Array(out.get("funds", PackedInt64Array())) if has_funds else PackedInt64Array()
	for row in range(cells.size()):
		var c := int(cells[row])
		if not by_cell.has(c):
			continue
		var entry: Dictionary = by_cell[c]
		var apop := int(entry.get("population", 0))
		if apop <= 0:
			continue
		if row < pops.size():
			pops[row] = int(pops[row]) + apop
		if has_funds and row < funds_arr.size():
			funds_arr[row] = int(funds_arr[row]) + int(entry.get("funds", 0))
	out["population"] = pops
	if has_funds:
		out["funds"] = funds_arr
	var offsets: PackedInt32Array = out.get("profession_offsets", PackedInt32Array())
	if soldier_prof_idx >= 0 and offsets.size() == cells.size() + 1:
		var old_idx: PackedInt32Array = out.get("profession_indices", PackedInt32Array())
		var old_pop: PackedInt64Array = out.get("profession_population", PackedInt64Array())
		var old_sat: PackedInt32Array = out.get("profession_satisfaction_q16", PackedInt32Array())
		var new_offsets := PackedInt32Array([0])
		var new_idx := PackedInt32Array()
		var new_pop := PackedInt64Array()
		var new_sat := PackedInt32Array()
		for row in range(cells.size()):
			var c := int(cells[row])
			var entry: Dictionary = by_cell.get(c, {})
			var apop := int(entry.get("population", 0))
			var begin := clampi(int(offsets[row]), 0, old_idx.size())
			var end := clampi(int(offsets[row + 1]), begin, old_idx.size())
			var merged := false
			for k in range(begin, end):
				var p := int(old_idx[k])
				var ppop := int(old_pop[k]) if k < old_pop.size() else 0
				var psat := int(old_sat[k]) if k < old_sat.size() else Q16
				if p == soldier_prof_idx and apop > 0 and not merged:
					ppop += apop
					merged = true
				new_idx.append(p)
				new_pop.append(ppop)
				new_sat.append(psat)
			if apop > 0 and not merged:
				new_idx.append(soldier_prof_idx)
				new_pop.append(apop)
				new_sat.append(int(entry.get("ration_q16", Q16)))
			new_offsets.append(new_idx.size())
		out["profession_offsets"] = new_offsets
		out["profession_indices"] = new_idx
		out["profession_population"] = new_pop
		out["profession_satisfaction_q16"] = new_sat
	return out


## 按 country_economy_overview 的 view 名称统一套用部队人口归并。
static func apply_to_overview_page(view: String, page: Dictionary, country_info: Dictionary,
		scope_cell: int = -1, economy_facade = null) -> Dictionary:
	if not bool(page.get("ok", false)) or not bool(country_info.get("ok", false)):
		return page
	match view:
		"summary":
			return apply_to_country_summary(page, country_info, scope_cell)
		"professions":
			return apply_to_country_professions(
				page, country_info, scope_cell, SOLDIER_DEFAULT_NAME,
				soldier_profession_index(economy_facade))
		"settlements", "cells":
			return apply_to_country_settlements(
				page, country_info, soldier_profession_index(economy_facade))
	return page


static func apply_to_overview_page_cached(memo: Dictionary, source, country_handle: int,
		view: String, page: Dictionary, scope_cell: int = -1,
		economy_facade = null) -> Dictionary:
	if not bool(page.get("ok", false)) or view not in ["summary", "professions", "settlements", "cells"]:
		return page
	if not memo.has("__local_army__"):
		memo["__local_army__"] = for_country(source, country_handle)
	return apply_to_overview_page(view, page, memo["__local_army__"], scope_cell, economy_facade)


static func _apply_army_consumption(row: Dictionary, army: Dictionary, money: Callable, mixed: bool) -> void:
	var people := int(army.population)
	var observed := 0
	var satisfied := 0.0
	var income := 0.0
	var expense := 0.0
	var totals := {}
	for lane in army.get("armies", []):
		var report: Dictionary = lane.get("consumption", {})
		var days := int(report.get("days", 0))
		var count := int(report.get("people", 0))
		if days <= 0 or count != int(lane.population) or report.get("needs", []).is_empty():
			continue
		observed += count
		satisfied += float(report.satisfaction_q16) * count / Q16
		income += float(report.income) / days
		for item in report.needs:
			var id := String(item.id)
			if not totals.has(id):
				totals[id] = {"target": 0.0, "filled": 0.0, "cost": 0.0, "state": item.state}
			var total: Dictionary = totals[id]
			total.target += float(item.target) / days
			total.filled += float(item.filled) / days
			total.cost += float(item.cost) / days
			expense += float(item.cost) / days
	if observed == 0:
		return
	var names := EconomyCatalog.need_display_names()
	var prefix := "随军·" if mixed else ""
	var groups := {}
	for id in totals:
		var item: Dictionary = totals[id]
		var source := "国家配给" if item.state else "个人自费"
		if not groups.has(source):
			groups[source] = {"target": 0.0, "filled": 0.0, "cost": 0.0}
		var group: Dictionary = groups[source]
		group.target += item.target
		group.filled += item.filled
		group.cost += item.cost
		var qty := float(item.target) / observed
		var cost := roundi(float(item.cost) / observed)
		var ratio := float(item.filled) / maxf(item.target, 0.001)
		row.demand_rows.append({
			"id": "army_need_" + id, "name": prefix + String(names.get(id, id)),
			"quantity_raw": qty, "quantity": "%.3f" % (qty / 1000.0),
			"daily_cost_raw": cost, "daily_cost": "—" if item.state else money.call(cost),
			"army_source": source, "army_ratio": ratio,
			"army_filled": float(item.filled) / observed / 1000.0,
		})
	for source in groups:
		var group: Dictionary = groups[source]
		var ratio := float(group.filled) / maxf(group.target, 0.001)
		row.demand_groups.append({"id": "army_" + source, "name": prefix + source,
			"satisfaction_ratio": ratio, "daily_cost_raw": roundi(float(group.cost) / observed)})
		if not mixed:
			row.satisfaction_rows.append({"name": source, "value": "%.1f%%" % (ratio * 100.0)})
	if mixed:
		return # 驻防的职业收入和满意度仍只代表常住队列。
	if observed != people:
		row.demand_summary.value = "已结算 %d/%d 人" % [observed, people]
		return
	var inc := roundi(income / people)
	var exp_pc := roundi(expense / people)
	var net := inc - exp_pc
	row.satisfaction_float = satisfied / people
	row.satisfaction = "%.1f%%" % (row.satisfaction_float * 100.0)
	row.income = "+%s" % money.call(inc)
	row.expense = "−%s" % money.call(exp_pc)
	row.net = ("−" if net < 0 else ("+" if net > 0 else "")) + String(money.call(absi(net)))
	row.net_positive = net >= 0
	row.income_pc_float = inc / MONEY_SCALE
	row.expense_pc_float = exp_pc / MONEY_SCALE
	row.net_pc_float = net / MONEY_SCALE
	row.demand_summary.total_daily_cost = money.call(exp_pc)
	if inc > 0:
		row.income_rows.append({"name": "军饷", "value": row.income, "raw_per_capita": row.income_pc_float})
	if exp_pc > 0:
		row.expense_rows.append({"name": "自费消费", "value": row.expense, "raw_per_capita": row.expense_pc_float})


## 归并到地块检查器「人口」页的阶层列表（不重复叠加多族群，不扭曲常住人均收支）。
static func apply_to_cohort_rows(rows: Array, snapshot: Dictionary, local_army: Dictionary,
		money_formatter: Callable) -> Dictionary:
	var army_pop := int(local_army.get("population", 0))
	var army_funds := int(local_army.get("funds", 0))
	var resident_total := int(snapshot.get("population", 0))
	if army_pop <= 0 or resident_total <= 0:
		return {"applied": false, "army_pop": 0, "army_funds": 0}
	var best_idx := -1
	var best_pop := -1
	for i in range(rows.size()):
		var row: Dictionary = rows[i]
		if String(row.get("profession_id", "")) != SOLDIER_PROFESSION_ID:
			continue
		var rpop := int(row.get("population_raw", 0))
		if best_idx < 0 or rpop > best_pop:
			best_idx = i
			best_pop = rpop
	var army_text := UITokens.format_compact_number_cn(float(army_pop), 1)
	if best_idx >= 0:
		var target: Dictionary = rows[best_idx]
		var res_pop := int(target.get("population_raw", 0))
		var combined_pop := res_pop + army_pop
		var res_funds := int(target.get("funds_raw",
			roundi(float(target.get("wealth_raw", 0.0)) * MONEY_SCALE) * res_pop))
		var combined_funds := res_funds + army_funds
		var wealth_pc := combined_funds / maxi(combined_pop, 1)
		target["resident_population_raw"] = res_pop
		target["local_army_population_raw"] = army_pop
		target["local_army_count"] = int(local_army.get("army_count", 0))
		target["local_army_funds_raw"] = army_funds
		target["population_raw"] = combined_pop
		target["population"] = "%s 人" % UITokens.format_compact_number_cn(float(combined_pop), 1)
		target["funds_raw"] = combined_funds
		target["wealth"] = String(money_formatter.call(wealth_pc))
		target["wealth_raw"] = float(wealth_pc) / MONEY_SCALE
		var base_status := String(target.get("status", ""))
		var breakdown := "驻防 %s · 在编部队 %s" % [
			UITokens.format_compact_number_cn(float(res_pop), 1), army_text]
		target["status"] = "%s · %s" % [base_status, breakdown] \
			if not base_status.is_empty() else breakdown
		_apply_army_consumption(target, local_army, money_formatter, true)
		return {"applied": true, "army_pop": army_pop, "army_funds": army_funds}
	var wealth_pc := army_funds / maxi(army_pop, 1)
	var ration := float(local_army.get("ration_q16", Q16)) / Q16
	rows.append({
		"id": "cohort_local_army_soldier",
		"name": resolve_soldier_display_name(snapshot),
		"cohort_identity": "",
		"profession_id": SOLDIER_PROFESSION_ID,
		"cohort_handle": -1,
		"population": "%s 人" % army_text,
		"population_raw": army_pop,
		"resident_population_raw": 0,
		"local_army_population_raw": army_pop,
		"local_army_count": int(local_army.get("army_count", 0)),
		"local_army_funds_raw": army_funds,
		"funds_raw": army_funds,
		"employed_raw": 0,
		"owners_raw": 0,
		"employees_raw": 0,
		"wealth": String(money_formatter.call(wealth_pc)),
		"wealth_raw": float(wealth_pc) / MONEY_SCALE,
		"income": "+—",
		"expense": "−—",
		"net": "—",
		"income_pc_float": 0.0,
		"expense_pc_float": 0.0,
		"net_pc_float": 0.0,
		"net_positive": true,
		"status": "驻防 0 · 在编部队 %s · 随军补给" % army_text,
		"accent": UITokens.ACCENT,
		"icon": IconCatalog.profession_semantic(SOLDIER_PROFESSION_ID),
		"living_level": -1,
		"living_icon": &"action.history",
		"living_accent": UITokens.TEXT_MUTED,
		"living_standard": "随军补给",
		"satisfaction": "待结算",
		"satisfaction_float": 0.0,
		"army_ration_caption": "口粮供应 %.1f%%" % (ration * 100.0),
		"satisfaction_rows": [],
		"satisfaction_dims_float": PackedFloat32Array(),
		"cell_reference_dims_float": PackedFloat32Array(),
		"worst_dimension": "—",
		"worst_dimension_index": -1,
		"satisfaction_spark": PackedFloat32Array(),
		"satisfaction_delta": NAN,
		"net_spark": PackedFloat32Array(),
		"net_delta": NAN,
		"demand_rows": [],
		"demand_groups": [],
		"income_rows": [],
		"expense_rows": [],
		"demand_summary": {
			"value": "等待随军消费结算",
			"total_daily_cost": "—",
		},
		"visible": true,
	})
	_apply_army_consumption(rows.back(), local_army, money_formatter, false)
	return {"applied": true, "army_pop": army_pop, "army_funds": army_funds}


static func _add_i64(target: Dictionary, key: String, index: int, delta: int) -> void:
	if not target.has(key):
		return
	var arr := PackedInt64Array(target.get(key, PackedInt64Array()))
	if index >= 0 and index < arr.size():
		arr[index] = int(arr[index]) + delta
		target[key] = arr


static func _append_i64(target: Dictionary, key: String, value: int) -> void:
	if not target.has(key):
		return
	var arr := PackedInt64Array(target.get(key, PackedInt64Array()))
	arr.append(value)
	target[key] = arr


static func _append_i32(target: Dictionary, key: String, value: int) -> void:
	if not target.has(key):
		return
	var arr := PackedInt32Array(target.get(key, PackedInt32Array()))
	arr.append(value)
	target[key] = arr
