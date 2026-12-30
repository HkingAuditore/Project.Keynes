extends RefCounted
class_name DossierInlinePolicy

## 国民经济卷宗（产业 / 市场章）的就地调控与空间选址辅助：
## 1. 读取当前卷宗范围（全国 / 指定行政区划）下某建筑或物资的生效税率（支持负税率补贴）；
## 2. 通过 PlayerController 提交全国或区划级单项税率覆写 / 恢复默认；
## 3. 按需检索建筑在营地块、国库可营造选址报价、物资短缺/产地热点格与上游生产建筑。

const TAX_INHERIT := -2147483648
const TAX_KIND_IDS := {"income": 0, "consumption": 1, "business": 2, "import": 3, "export": 4}
const TAX_MIN_BP := -10000
const TAX_MAX_BP := 10000


static func format_rate_bp(rate_bp: int) -> String:
	if rate_bp == 0:
		return "免税 0%"
	var abs_pct := float(absi(rate_bp)) / 100.0
	var num_txt := "%d" % int(round(abs_pct)) if is_equal_approx(abs_pct, round(abs_pct)) \
		else "%.1f" % abs_pct
	return ("补贴 -%s%%" % num_txt) if rate_bp < 0 else ("%s%%" % num_txt)


static func resolve_item_tax(
		vm: EconomyDossierViewModel,
		kind: String,
		item_id: String,
		local_pending: Dictionary
) -> Dictionary:
	if vm == null or item_id.is_empty() or not TAX_KIND_IDS.has(kind):
		return {"available": false}
	var shell := vm.shell_model()
	var policy: Dictionary = shell.get("tax_policy", {})
	if not bool(policy.get("ok", false)):
		return {"available": false}
	var kind_id := int(TAX_KIND_IDS[kind])
	var district_id := maxi(0, vm.scope_district)
	var scope_name := vm.scope_label() if district_id > 0 else "全国"
	if scope_name.is_empty():
		scope_name = "区划 #%d" % district_id if district_id > 0 else "全国"

	var nat_defaults := _bp_array(policy.get("default_rates_basis_points", PackedInt32Array()),
		policy.get("default_rates", PackedInt32Array()))
	var nat_default_bp := int(nat_defaults[kind_id]) if kind_id < nat_defaults.size() else 0
	var group: Dictionary = policy.get(kind, {})
	var item_ids: PackedStringArray = group.get("item_ids", policy.get("item_ids", PackedStringArray()))
	var item_idx := item_ids.find(item_id)
	var nat_effective_bp := nat_default_bp
	var nat_has_override := false
	if item_idx >= 0:
		var rates := _bp_array(group.get("rates_basis_points", PackedInt32Array()),
			group.get("rates", PackedInt32Array()))
		var effs := _bp_array(group.get("effective_rates_basis_points", PackedInt32Array()),
			group.get("effective_rates", PackedInt32Array()))
		var flags: PackedByteArray = group.get("has_override", PackedByteArray())
		if item_idx < effs.size():
			nat_effective_bp = int(effs[item_idx])
		elif item_idx < rates.size():
			nat_effective_bp = int(rates[item_idx])
		nat_has_override = item_idx < flags.size() and int(flags[item_idx]) != 0

	var rate_bp := nat_effective_bp
	var has_override := nat_has_override
	var inherited_bp := nat_default_bp
	if district_id > 0:
		var d_entry := _find_district(vm.districts_snapshot(), district_id)
		var tp: Dictionary = d_entry.get("tax_policy", {})
		var d_defaults: PackedInt32Array = tp.get("defaults", PackedInt32Array())
		var has_d_default := kind_id < d_defaults.size() and int(d_defaults[kind_id]) != TAX_INHERIT
		inherited_bp = int(d_defaults[kind_id]) if has_d_default else nat_effective_bp
		rate_bp = inherited_bp
		has_override = false
		for raw_ov in tp.get("overrides", []):
			if not (raw_ov is Dictionary):
				continue
			var ov: Dictionary = raw_ov
			if int(ov.get("kind", -1)) == kind_id and String(ov.get("item_id", "")) == item_id:
				rate_bp = int(ov.get("rate", inherited_bp))
				has_override = true
				break

	var p_key := "%d:%s:%s" % [district_id, kind, item_id]
	var is_pending := false
	if local_pending.has(p_key):
		var pend: Dictionary = local_pending[p_key]
		var want_clear := bool(pend.get("clear", false))
		var want_bp := int(pend.get("rate_bp", rate_bp))
		if (want_clear and not has_override) or (not want_clear and has_override and rate_bp == want_bp):
			local_pending.erase(p_key)
		else:
			rate_bp = inherited_bp if want_clear else want_bp
			has_override = not want_clear
			is_pending = true

	return {
		"available": true,
		"district_id": district_id,
		"scope_label": scope_name,
		"rate_bp": rate_bp,
		"inherited_bp": inherited_bp,
		"has_override": has_override,
		"pending": is_pending,
	}


static func submit_item_tax(
		controller,
		vm: EconomyDossierViewModel,
		kind: String,
		item_id: String,
		target_bp: int,
		clear_override: bool,
		local_pending: Dictionary
) -> Dictionary:
	if controller == null or vm == null or item_id.is_empty() or not TAX_KIND_IDS.has(kind):
		return {"ok": false, "reason": "控制器尚未就绪"}
	var kind_id := int(TAX_KIND_IDS[kind])
	var district_id := maxi(0, vm.scope_district)
	var clamped_bp := clampi(target_bp, TAX_MIN_BP, TAX_MAX_BP)
	var res: Dictionary
	if clear_override:
		if district_id > 0:
			res = controller.request_command(&"country.admin.district.tax.clear_override", {
				"district_id": district_id,
				"kind": kind_id,
				"item_id": StringName(item_id),
			})
		else:
			res = controller.request_command(&"country.tax.clear_override", {
				"kind": kind_id,
				"item_id": StringName(item_id),
			})
	elif district_id > 0:
		res = controller.request_command(&"country.admin.district.tax.set_override", {
			"district_id": district_id,
			"kind": kind_id,
			"item_id": StringName(item_id),
			"rate_basis_points": clamped_bp,
			"tax_assessment_mode": 0,
		})
	else:
		res = controller.request_command(&"country.tax.set_override", {
			"kind": kind_id,
			"item_id": StringName(item_id),
			"rate_basis_points": clamped_bp,
			"tax_assessment_mode": 0,
		})
	if bool(res.get("ok", false)):
		local_pending["%d:%s:%s" % [district_id, kind, item_id]] = {
			"rate_bp": clamped_bp,
			"clear": clear_override,
		}
	return res


static func scoped_owned_cells(vm: EconomyDossierViewModel) -> PackedInt32Array:
	var out := PackedInt32Array()
	if vm == null:
		return out
	if vm.scope_district > 0:
		var d := _find_district(vm.districts_snapshot(), vm.scope_district)
		var covered = d.get("covered_cells", d.get("member_cells", PackedInt32Array()))
		if covered is PackedInt32Array and not (covered as PackedInt32Array).is_empty():
			return covered
		if covered is Array:
			for c in covered:
				out.append(int(c))
		return out
	if vm.scope_cell >= 0 and vm.scope_district <= 0:
		out.append(vm.scope_cell)
		return out
	var shell := vm.shell_model()
	var handle := int(shell.get("country_handle", 0))
	var slot := CountryMapQuery.slot_of_handle(handle)
	var owners := CountryMapQuery.owner_map(shell.get("generator", null), shell, shell.get("map", null))
	if slot >= 0 and not owners.is_empty():
		for cell_idx in range(owners.size()):
			if int(owners[cell_idx]) == slot:
				out.append(cell_idx)
		if not out.is_empty():
			return out
	var dist_snap := vm.districts_snapshot()
	var seen := {}
	for raw in dist_snap.get("districts", []):
		if not (raw is Dictionary):
			continue
		for c in (raw as Dictionary).get("covered_cells", []):
			var ci := int(c)
			if ci >= 0 and not seen.has(ci):
				seen[ci] = true
				out.append(ci)
	for c in dist_snap.get("uncovered_cells_list", dist_snap.get("uncovered_member_cells", [])):
		var ci := int(c)
		if ci >= 0 and not seen.has(ci):
			seen[ci] = true
			out.append(ci)
	return out


static func find_building_operating_cells(
		vm: EconomyDossierViewModel,
		type_id: int,
		stable_id: String
) -> PackedInt32Array:
	var hits := PackedInt32Array()
	if vm == null or (type_id < 0 and stable_id.is_empty()):
		return hits
	var facade = vm.shell_model().get("economy_facade", null)
	if facade == null or not facade.has_method("building_cell_snapshot"):
		return hits
	for cell_idx in scoped_owned_cells(vm):
		var snap: Dictionary = facade.building_cell_snapshot(int(cell_idx))
		var ids: PackedStringArray = snap.get("building_type_ids", PackedStringArray())
		var indices: PackedInt32Array = snap.get("type_indices", PackedInt32Array())
		var counts = snap.get("counts", snap.get("units", []))
		var row_count := maxi(ids.size(), indices.size())
		for i in range(row_count):
			var match_type := (i < indices.size() and int(indices[i]) == type_id) \
				or (not stable_id.is_empty() and i < ids.size() and String(ids[i]) == stable_id)
			if match_type:
				var units := EconomyDossierViewModel._at(counts, i) if counts.size() > i else 1.0
				if units > 0.0:
					hits.append(int(cell_idx))
					break
	return hits


static func evaluate_construction_sites(
		vm: EconomyDossierViewModel,
		type_id: int
) -> Dictionary:
	if vm == null or type_id < 0:
		return {"ok": false, "eligible_cells": PackedInt32Array(), "reason": "未选择建筑"}
	var shell := vm.shell_model()
	var facade = shell.get("economy_facade", null)
	var handle := int(shell.get("country_handle", 0))
	if facade == null or handle <= 0 or not facade.has_method("construction_quotes"):
		return {"ok": false, "eligible_cells": PackedInt32Array(), "reason": "报价暂不可用"}
	var cells := scoped_owned_cells(vm)
	if cells.is_empty():
		return {"ok": false, "eligible_cells": PackedInt32Array(), "reason": "当前范围内无本国领土"}
	var eligible := PackedInt32Array()
	var best_cell := -1
	var best_cash := INF
	var reason_counts := {}
	var type_arr := PackedInt32Array([type_id])
	# Subscribe to a single country view in multi-cell scopes. Individual
	# subscriptions can evict each other before the last quote is published.
	var by_cell := {}
	var use_map: bool = cells.size() > 1 and facade.has_method("construction_map_quotes") and facade.has_method("building_type_ids")
	if use_map:
		var ids: PackedStringArray = facade.building_type_ids()
		if type_id >= ids.size(): return {"ok": false, "reason": "建筑已失效"}
		var batch: Dictionary = facade.construction_map_quotes(handle, StringName(ids[type_id]))
		if EconomyDossierViewModel.is_pending(batch): return {"ok": false, "pending": true}
		var places: PackedInt32Array = batch.get("cells", PackedInt32Array())
		var available: PackedByteArray = batch.get("eligible", PackedByteArray())
		var costs: PackedInt64Array = batch.get("cash_required", PackedInt64Array())
		var reasons: PackedStringArray = batch.get("reason_codes", PackedStringArray())
		if not batch.get("ok", false) or available.size() != places.size() or costs.size() != places.size():
			return {"ok": false, "reason": "报价暂不可用"}
		for i in places.size():
			by_cell[places[i]] = {"eligible": available[i] != 0, "cash_required": costs[i],
				"reason_code": reasons[i] if i < reasons.size() else ""}
	for cell_idx in cells:
		var q: Dictionary = by_cell.get(cell_idx, {})
		if not use_map:
			var quotes_res: Dictionary = facade.construction_quotes(handle, int(cell_idx), type_arr)
			if EconomyDossierViewModel.is_pending(quotes_res): return {"ok": false, "pending": true}
			var quotes: Array = quotes_res.get("items", [])
			if quotes.is_empty() or not (quotes[0] is Dictionary): continue
			q = quotes[0]
		if q.is_empty(): continue
		if bool(q.get("eligible", false)):
			eligible.append(int(cell_idx))
			var cash := float(q.get("cash_required", 0)) / EconomyDossierViewModel.MONEY_SCALE
			if best_cell < 0 or cash < best_cash:
				best_cell = int(cell_idx)
				best_cash = cash
		else:
			var code := String(q.get("reason_code", q.get("reason", "")))
			if not code.is_empty():
				reason_counts[code] = int(reason_counts.get(code, 0)) + 1
	if best_cell >= 0:
		return {
			"ok": true,
			"eligible_cells": eligible,
			"best_cell": best_cell,
			"best_cell_name": cell_display_name(facade, best_cell),
			"cash_cost": best_cash if is_finite(best_cash) else 0.0,
		}
	var top_code := ""
	var top_n := 0
	for code in reason_counts:
		if int(reason_counts[code]) > top_n:
			top_n = int(reason_counts[code])
			top_code = String(code)
	var reason_txt := String(CellInspectorViewModel.CONSTRUCTION_REASON_TEXT.get(top_code, "暂无合适地块"))
	return {"ok": false, "eligible_cells": eligible, "reason": reason_txt}


static func cell_display_name(facade, cell_idx: int) -> String:
	if facade != null and facade.has_method("population_cell_summary"):
		var s: Dictionary = facade.population_cell_summary(cell_idx)
		var nm := String(s.get("settlement_name", "")).strip_edges()
		if bool(s.get("name_active", not nm.is_empty())) and not nm.is_empty():
			return nm
	return "地块 #%d" % cell_idx


static func find_good_producers(
		vm: EconomyDossierViewModel,
		good_stable_id: String
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	if vm == null or good_stable_id.is_empty():
		return results
	var facade = vm.shell_model().get("economy_facade", null)
	if facade == null or not facade.has_method("building_visual_catalog"):
		return results
	var cat: Dictionary = facade.building_visual_catalog()
	var good_ids: PackedStringArray = cat.get("good_ids", PackedStringArray())
	var good_idx := good_ids.find(good_stable_id)
	if good_idx < 0:
		return results
	var b_ids: PackedStringArray = cat.get("building_type_ids", PackedStringArray())
	var offsets: PackedInt32Array = cat.get("building_output_offsets", PackedInt32Array())
	var out_goods: PackedInt32Array = cat.get("building_output_good_ids", PackedInt32Array())
	if offsets.size() < 2 or out_goods.is_empty():
		return results
	var built_by_type := {}
	var ind := vm.industry_model(-1)
	if bool(ind.get("ok", false)):
		for r in ind.get("rows", []):
			if r is Dictionary:
				built_by_type[int((r as Dictionary).get("id", -1))] = r
	var candidates: Array[Dictionary] = []
	var type_count := mini(b_ids.size(), offsets.size() - 1)
	for t in range(type_count):
		var start := int(offsets[t])
		var stop := mini(int(offsets[t + 1]), out_goods.size())
		var produces := false
		for k in range(start, stop):
			if int(out_goods[k]) == good_idx:
				produces = true
				break
		if not produces:
			continue
		var built_row: Dictionary = built_by_type.get(t, {})
		var units := float(built_row.get("units", 0.0)) + float(built_row.get("pending", 0.0))
		if units <= 0.0 and not built_by_type.has(t):
			continue
		var b_name := String(built_row.get("name", ""))
		if b_name.is_empty() and facade.has_method("building_display_name"):
			b_name = String(facade.building_display_name(t))
		if b_name.is_empty():
			b_name = String(b_ids[t])
		candidates.append({
			"type_id": t,
			"stable_id": String(b_ids[t]),
			"name": b_name,
			"units": units,
		})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.units) > float(b.units))
	return candidates.slice(0, 2)


static func find_good_hotspot_cells(
		vm: EconomyDossierViewModel,
		good_stable_id: String,
		prefer_shortage: bool
) -> PackedInt32Array:
	var shortage_hits := PackedInt32Array()
	var supply_hits := PackedInt32Array()
	if vm == null or good_stable_id.is_empty():
		return shortage_hits
	var facade = vm.shell_model().get("economy_facade", null)
	if facade == null or not facade.has_method("market_cell_snapshot"):
		return shortage_hits
	for cell_idx in scoped_owned_cells(vm):
		var snap: Dictionary = facade.market_cell_snapshot(int(cell_idx))
		var ids: PackedStringArray = snap.get("good_ids", snap.get("good_stable_ids", PackedStringArray()))
		var idx := ids.find(good_stable_id)
		if idx < 0:
			continue
		var sh := EconomyDossierViewModel._at(snap.get("last_shortage_q16", snap.get("shortage_q16", [])), idx) / EconomyDossierViewModel.Q16
		var sup := EconomyDossierViewModel._at(snap.get("offered_supply_ema", snap.get("stock", [])), idx)
		if sh >= 0.02:
			shortage_hits.append(int(cell_idx))
		if sup > 0.0:
			supply_hits.append(int(cell_idx))
	if prefer_shortage and not shortage_hits.is_empty():
		return shortage_hits
	return supply_hits if not supply_hits.is_empty() else shortage_hits


static func _find_district(dist_snap: Dictionary, district_id: int) -> Dictionary:
	for raw in dist_snap.get("districts", []):
		if raw is Dictionary and int((raw as Dictionary).get("district_id", 0)) == district_id:
			return raw as Dictionary
	return {}


static func _bp_array(bp_raw, pct_raw) -> PackedInt32Array:
	if bp_raw is PackedInt32Array and not (bp_raw as PackedInt32Array).is_empty():
		return bp_raw
	var out := PackedInt32Array()
	if pct_raw is PackedInt32Array:
		for v in (pct_raw as PackedInt32Array):
			out.append(int(v) * 100)
	return out
