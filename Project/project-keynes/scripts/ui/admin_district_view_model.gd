extends RefCounted
class_name AdminDistrictViewModel

## 「政务 → 行政区划」纯只读聚合视图模型。
## 只消费已提交的 country_facade / economy_facade / map 只读视图，不回写任何模拟状态。

const ResourceProfileRegistry = preload("res://scripts/data/resource_profile_registry.gd")

const MONEY_SCALE := 10000.0
const Q16 := 65536.0
const TAX_INHERIT := -2147483648
const TAX_MODE_INHERIT := -1
const TAX_MODE_ABSOLUTE := 1
const RESOURCE_EPSILON := 0.0001
const MAX_RESOURCES := 8
const MAX_BUILDINGS := 8

const TAX_KINDS := [
	{"id": 0, "key": "income", "label": "所得税", "page": "income", "icon": &"population.profession.worker"},
	{"id": 1, "key": "consumption", "label": "交易税", "page": "consumption", "icon": &"tax.section"},
	{"id": 2, "key": "business", "label": "营业税", "page": "business", "icon": &"economy.building.factory"},
	{"id": 3, "key": "import", "label": "进口关税", "page": "consumption", "icon": &"metric.trade"},
	{"id": 4, "key": "export", "label": "出口关税", "page": "consumption", "icon": &"metric.trade"},
]

const DISTRICT_SWATCHES: Array[Color] = [
	Color(0.74, 0.36, 0.30),
	Color(0.32, 0.50, 0.70),
	Color(0.40, 0.62, 0.43),
	Color(0.80, 0.62, 0.28),
	Color(0.56, 0.40, 0.64),
	Color(0.28, 0.58, 0.58),
	Color(0.76, 0.48, 0.28),
	Color(0.45, 0.54, 0.68),
	Color(0.60, 0.64, 0.34),
	Color(0.74, 0.46, 0.54),
	Color(0.32, 0.55, 0.45),
	Color(0.66, 0.35, 0.43),
	Color(0.40, 0.62, 0.72),
	Color(0.68, 0.55, 0.38),
	Color(0.52, 0.46, 0.70),
	Color(0.52, 0.68, 0.52),
]


static func build(country_handle: int, country_facade, economy_facade, map_data,
		districts_snapshot: Dictionary, tax_policy: Dictionary, fiscal: Dictionary,
		technology_ids: PackedStringArray) -> Dictionary:
	if not bool(districts_snapshot.get("ok", false)):
		return {"ok": false, "reason": String(districts_snapshot.get("reason", "行政区划数据暂不可用"))}

	var cells_page := {}
	if economy_facade != null and country_handle > 0 \
			and economy_facade.has_method("country_economy_overview"):
		cells_page = economy_facade.country_economy_overview(country_handle, "cells")

	var good_names: PackedStringArray = cells_page.get("good_ids", PackedStringArray())
	var cell_metrics := _index_cell_metrics(cells_page, economy_facade, good_names)
	var nat_defaults := _extract_national_defaults(tax_policy)
	var nat_modes: PackedInt32Array = tax_policy.get("default_assessment_modes", PackedInt32Array())

	var total_collected_daily := _sum_i64(fiscal.get("collected", PackedInt64Array())) / MONEY_SCALE
	var total_subsidy_daily := _sum_i64(fiscal.get("subsidy_paid", PackedInt64Array())) / MONEY_SCALE

	var raw_districts: Array = districts_snapshot.get("districts", [])
	var uncovered_cells: PackedInt32Array = districts_snapshot.get("uncovered_cells", PackedInt32Array())
	var total_owned_land := int(districts_snapshot.get("total_owned_land_cells", 0))
	var district_limit := int(districts_snapshot.get("district_limit", 1))
	var radius_cost := int(districts_snapshot.get("district_radius_cost", 45))
	var water_cap := int(districts_snapshot.get("water_capability", 0))

	var sectors_col := PackedInt32Array()
	if economy_facade != null and economy_facade.has_method("construction_type_columns"):
		var cols: Dictionary = economy_facade.construction_type_columns()
		sectors_col = cols.get("building_economic_sectors", PackedInt32Array())

	ResourceProfileRegistry.ensure_loaded()
	var profiles: Array = ResourceProfileRegistry.ordered()

	var total_country_income := 0.0
	for m in cell_metrics.values():
		total_country_income += float((m as Dictionary).get("daily_income", 0.0))

	var district_rows: Array[Dictionary] = []
	var covered_cells := 0
	var custom_tax_districts := 0
	for raw in raw_districts:
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		var did := int(d.get("district_id", 0))
		if did <= 0:
			continue
		var is_cap := bool(d.get("is_capital", false))
		var center := int(d.get("center_cell", -1))
		var cell_list: PackedInt32Array = d.get("cells", PackedInt32Array())
		var cell_count := int(d.get("cell_count", cell_list.size()))
		covered_cells += cell_count
		var has_custom := bool(d.get("has_custom_tax", false))
		if has_custom:
			custom_tax_districts += 1

		var center_metric: Dictionary = cell_metrics.get(center, {})
		var center_name := String(center_metric.get("name", ""))
		var custom_name := String(d.get("name_override", d.get("name", ""))).strip_edges()
		var display_name := custom_name
		if display_name.is_empty():
			if is_cap:
				display_name = "首都直辖区" if center_name.is_empty() else "%s直辖区" % center_name
			else:
				display_name = ("第 %d 行政区" % did) if center_name.is_empty() else "%s行政区" % center_name
		if center_name.is_empty():
			center_name = "首都治所" if is_cap else "区划治所"

		var agg := _aggregate_cells(cell_list, center, cell_metrics)
		var tax_summary := _summarize_district_tax(d.get("tax_policy", {}), nat_defaults, nat_modes)
		var res_pack := _aggregate_resources(cell_list, map_data, profiles, technology_ids)
		var industries := _aggregate_industries(agg.populated_cells, economy_facade, sectors_col)

		var income_share := (float(agg.daily_income) / total_country_income) if total_country_income > 0.001 else 0.0
		var country_slot := maxi(0, int(districts_snapshot.get("country_slot", 0)))
		var swatch := DISTRICT_SWATCHES[(did * 5 + country_slot * 7) % DISTRICT_SWATCHES.size()]

		district_rows.append({
			"district_id": did,
			"name": display_name,
			"name_override": custom_name,
			"color": swatch,
			"is_capital": is_cap,
			"center_cell": center,
			"center_name": center_name,
			"cells": cell_list,
			"cell_count": cell_count,
			"coverage_share": float(cell_count) / float(maxi(1, total_owned_land)),
			"settled_count": int(agg.settled_count),
			"unsettled_count": maxi(0, cell_count - int(agg.settled_count)),
			"population": float(agg.population),
			"daily_income": float(agg.daily_income),
			"annual_gdp": float(agg.daily_income) * 365.0,
			"per_capita_income": float(agg.daily_income) / maxf(1.0, float(agg.population)),
			"satisfaction": float(agg.satisfaction),
			"survival": float(agg.survival),
			"jobs_filled": float(agg.jobs_filled),
			"jobs_required": float(agg.jobs_required),
			"unemployed": float(agg.unemployed),
			"building_count": float(agg.building_count),
			"inactive_buildings": float(agg.inactive_buildings),
			"daily_profit": float(agg.daily_profit),
			"shortage_ratio": float(agg.shortage_ratio),
			"shortage_good": String(agg.shortage_good),
			"members": agg.members,
			"has_custom_tax": has_custom,
			"tax_summary": tax_summary,
			"income_share": income_share,
			"resources": res_pack.items,
			"total_resource_count": int(res_pack.total),
			"sectors": industries.sectors,
			"top_buildings": industries.top_buildings,
			"total_building_type_count": int(industries.total_types),
			"total_building_units": float(industries.total_units),
		})

	district_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a.is_capital) != bool(b.is_capital):
			return bool(a.is_capital)
		return int(a.district_id) < int(b.district_id))

	var uncovered_agg := _aggregate_cells(uncovered_cells, -1, cell_metrics)
	var uncovered_res_pack := _aggregate_resources(uncovered_cells, map_data, profiles, technology_ids)
	var uncovered_summary := {
		"cells": uncovered_cells,
		"cell_count": uncovered_cells.size(),
		"settled_count": int(uncovered_agg.settled_count),
		"population": float(uncovered_agg.population),
		"daily_income": float(uncovered_agg.daily_income),
		"annual_gdp": float(uncovered_agg.daily_income) * 365.0,
		"satisfaction": float(uncovered_agg.satisfaction),
		"members": uncovered_agg.members,
		"resources": uncovered_res_pack.items,
		"total_resource_count": int(uncovered_res_pack.total),
	}

	return {
		"ok": true,
		"district_limit": district_limit,
		"district_count": district_rows.size(),
		"district_radius_cost": radius_cost,
		"water_capability": water_cap,
		"total_owned_land_cells": total_owned_land,
		"covered_cell_count": covered_cells,
		"uncovered_cell_count": uncovered_cells.size(),
		"coverage_ratio": float(covered_cells) / float(maxi(1, total_owned_land)),
		"custom_tax_district_count": custom_tax_districts,
		"total_collected_daily": total_collected_daily,
		"total_subsidy_daily": total_subsidy_daily,
		"districts": district_rows,
		"uncovered": uncovered_summary,
	}


static func _index_cell_metrics(page: Dictionary, economy_facade,
		good_names: PackedStringArray) -> Dictionary:
	var out := {}
	if not bool(page.get("ok", false)):
		return out
	var cells: PackedInt32Array = page.get("cell_indices", PackedInt32Array())
	var names: PackedStringArray = page.get("settlement_names", PackedStringArray())
	var named: PackedByteArray = page.get("settlement_named", PackedByteArray())
	var tiers: PackedStringArray = page.get("prosperity_names", PackedStringArray())
	var pops = page.get("population", [])
	var sats = page.get("satisfaction_q16", [])
	var survs = page.get("survival_satisfaction_q16", [])
	var reqs = page.get("jobs_required", [])
	var fills = page.get("jobs_filled", [])
	var incs = page.get("income_per_day", [])
	var profs = page.get("profit_per_day", [])
	var units = page.get("building_units", [])
	var susps = page.get("building_suspended_units", [])
	var unemps = page.get("unemployed", [])
	var shorts = page.get("worst_shortage_q16", [])
	var sgoods = page.get("worst_shortage_good", [])
	for row in range(cells.size()):
		var c := int(cells[row])
		var is_named := row < named.size() and int(named[row]) != 0
		var nm := String(names[row]) if is_named and row < names.size() else "村落"
		var worst_good := int(_at(sgoods, row))
		var good_label := ""
		if worst_good >= 0:
			if economy_facade != null and economy_facade.has_method("good_display_name"):
				good_label = String(economy_facade.good_display_name(worst_good))
			elif worst_good < good_names.size():
				good_label = String(good_names[worst_good])
		out[c] = {
			"cell": c,
			"name": nm,
			"prosperity": String(tiers[row]) if row < tiers.size() else "",
			"population": _at(pops, row),
			"satisfaction": _at(sats, row) / Q16,
			"survival": _at(survs, row) / Q16,
			"jobs_required": _at(reqs, row),
			"jobs_filled": _at(fills, row),
			"daily_income": _at(incs, row) / MONEY_SCALE,
			"daily_profit": _at(profs, row) / MONEY_SCALE,
			"building_count": _at(units, row),
			"inactive_buildings": _at(susps, row),
			"unemployed": _at(unemps, row),
			"shortage_ratio": _at(shorts, row) / Q16,
			"shortage_good": good_label,
		}
	return out


static func _aggregate_cells(cell_list: PackedInt32Array, center_cell: int,
		cell_metrics: Dictionary) -> Dictionary:
	var population := 0.0
	var daily_income := 0.0
	var sat_weight := 0.0
	var surv_weight := 0.0
	var jobs_req := 0.0
	var jobs_fill := 0.0
	var unemployed := 0.0
	var buildings := 0.0
	var inactive := 0.0
	var profit := 0.0
	var worst_shortage := 0.0
	var worst_good := ""
	var members: Array[Dictionary] = []
	var populated_cells := PackedInt32Array()

	for c_raw in cell_list:
		var c := int(c_raw)
		if not cell_metrics.has(c):
			if c == center_cell:
				members.append({
					"cell": c,
					"name": "行政治所",
					"is_center": true,
					"population": 0.0,
					"daily_income": 0.0,
					"satisfaction": 0.0,
					"building_count": 0.0,
					"shortage_ratio": 0.0,
					"shortage_good": "",
				})
			continue
		var m: Dictionary = cell_metrics[c]
		var p := float(m.get("population", 0.0))
		population += p
		daily_income += float(m.get("daily_income", 0.0))
		sat_weight += float(m.get("satisfaction", 0.0)) * p
		surv_weight += float(m.get("survival", 0.0)) * p
		jobs_req += float(m.get("jobs_required", 0.0))
		jobs_fill += float(m.get("jobs_filled", 0.0))
		unemployed += float(m.get("unemployed", 0.0))
		buildings += float(m.get("building_count", 0.0))
		inactive += float(m.get("inactive_buildings", 0.0))
		profit += float(m.get("daily_profit", 0.0))
		var sh := float(m.get("shortage_ratio", 0.0))
		if sh > worst_shortage:
			worst_shortage = sh
			worst_good = String(m.get("shortage_good", ""))
		populated_cells.append(c)
		members.append({
			"cell": c,
			"name": String(m.get("name", "聚落 #%d" % c)),
			"prosperity": String(m.get("prosperity", "")),
			"is_center": c == center_cell,
			"population": p,
			"daily_income": float(m.get("daily_income", 0.0)),
			"satisfaction": float(m.get("satisfaction", 0.0)),
			"building_count": float(m.get("building_count", 0.0)),
			"inactive_buildings": float(m.get("inactive_buildings", 0.0)),
			"shortage_ratio": sh,
			"shortage_good": String(m.get("shortage_good", "")),
		})

	members.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a.is_center) != bool(b.is_center):
			return bool(a.is_center)
		return float(a.population) > float(b.population))

	return {
		"settled_count": populated_cells.size(),
		"populated_cells": populated_cells,
		"population": population,
		"daily_income": daily_income,
		"satisfaction": (sat_weight / population) if population > 0.0 else 0.0,
		"survival": (surv_weight / population) if population > 0.0 else 0.0,
		"jobs_required": jobs_req,
		"jobs_filled": jobs_fill,
		"unemployed": unemployed,
		"building_count": buildings,
		"inactive_buildings": inactive,
		"daily_profit": profit,
		"shortage_ratio": worst_shortage,
		"shortage_good": worst_good,
		"members": members,
	}


static func _summarize_district_tax(tp_raw, nat_defaults: PackedInt32Array,
		nat_modes: PackedInt32Array) -> Dictionary:
	var tp: Dictionary = tp_raw if tp_raw is Dictionary else {}
	var d_defaults: PackedInt32Array = tp.get("defaults", PackedInt32Array())
	var d_modes: PackedInt32Array = tp.get("default_modes", PackedInt32Array())
	var overrides: Array = tp.get("overrides", [])
	var ov_count_by_kind := [0, 0, 0, 0, 0]
	for raw_ov in overrides:
		if raw_ov is Dictionary:
			var k := int((raw_ov as Dictionary).get("kind", -1))
			if k >= 0 and k < 5:
				ov_count_by_kind[k] += 1

	var kinds: Array[Dictionary] = []
	var custom_default_count := 0
	for meta in TAX_KINDS:
		var k := int(meta.id)
		var nat_r := int(nat_defaults[k]) if k < nat_defaults.size() else 0
		var nat_m := int(nat_modes[k]) if k < nat_modes.size() else 0
		var dr := int(d_defaults[k]) if k < d_defaults.size() else TAX_INHERIT
		var dm := int(d_modes[k]) if k < d_modes.size() else TAX_MODE_INHERIT
		var is_custom := dr != TAX_INHERIT
		if is_custom:
			custom_default_count += 1
		var eff_r := dr if is_custom else nat_r
		var eff_m := (dm if dm != TAX_MODE_INHERIT else nat_m) if is_custom else nat_m
		kinds.append({
			"id": k,
			"key": String(meta.key),
			"label": String(meta.label),
			"page": String(meta.page),
			"icon": meta.get("icon", &"tax.section"),
			"rate": eff_r,
			"mode": eff_m,
			"is_absolute": eff_m == TAX_MODE_ABSOLUTE,
			"rate_coins": float(eff_r) / MONEY_SCALE,
			"is_custom_default": is_custom,
			"override_count": int(ov_count_by_kind[k]),
			"rate_text": format_tax_rate(eff_r, eff_m),
		})
	return {
		"kinds": kinds,
		"custom_default_count": custom_default_count,
		"override_count": overrides.size(),
		"empty": bool(tp.get("empty", custom_default_count == 0 and overrides.is_empty())),
	}


static func _aggregate_resources(cell_list: PackedInt32Array, map_data, profiles: Array,
		technology_ids: PackedStringArray) -> Dictionary:
	if map_data == null or cell_list.is_empty() or profiles.is_empty():
		return {"items": [], "total": 0}
	var habitat_arr = map_data.get("resource_habitat_mask_arr")
	var has_habitat := habitat_arr is PackedInt32Array
	var results: Array[Dictionary] = []
	for profile in profiles:
		if profile == null:
			continue
		if not ResourceProfileRegistry.discovery_visible(profile, technology_ids):
			continue
		var field := ResourceProfileRegistry.reserve_map_field(profile)
		if field.is_empty():
			continue
		var reserve_arr = map_data.get(field)
		if not (reserve_arr is PackedFloat32Array):
			continue
		var arr: PackedFloat32Array = reserve_arr
		var total_reserve := 0.0
		var cell_hits := 0
		for c_raw in cell_list:
			var c := int(c_raw)
			if c < 0 or c >= arr.size():
				continue
			if has_habitat and c < (habitat_arr as PackedInt32Array).size():
				if not ResourceProfileRegistry.habitat_available(profile, int((habitat_arr as PackedInt32Array)[c])):
					continue
			var r := float(arr[c])
			if r > RESOURCE_EPSILON:
				total_reserve += r
				cell_hits += 1
		if cell_hits <= 0:
			continue
		var reference := maxf(ResourceProfileRegistry.reference_reserve(profile), RESOURCE_EPSILON)
		results.append({
			"id": String(profile.id),
			"name": String(profile.display_name) if String(profile.display_name) != "" else String(profile.id),
			"icon": ResourceProfileRegistry.icon_key(profile),
			"reserve": total_reserve,
			"cell_hits": cell_hits,
			"score": total_reserve / reference,
		})
	results.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.score) > float(b.score))
	var total := results.size()
	if results.size() > MAX_RESOURCES:
		results = results.slice(0, MAX_RESOURCES)
	return {"items": results, "total": total}


static func _aggregate_industries(populated_cells: PackedInt32Array, economy_facade,
		sectors_col: PackedInt32Array) -> Dictionary:
	var sector_totals := [0.0, 0.0, 0.0, 0.0, 0.0]
	var by_type := {}
	var total_units := 0.0
	if economy_facade != null and economy_facade.has_method("building_cell_snapshot"):
		for c_raw in populated_cells:
			var snap: Dictionary = economy_facade.building_cell_snapshot(int(c_raw))
			if not bool(snap.get("ok", false)):
				continue
			var counts: PackedInt64Array = snap.get("building_type_counts", PackedInt64Array())
			var type_ids: PackedStringArray = snap.get("building_type_ids", PackedStringArray())
			for tid in range(mini(counts.size(), type_ids.size())):
				var cnt := float(counts[tid])
				if cnt <= 0.0:
					continue
				total_units += cnt
				var sec := int(sectors_col[tid]) if tid < sectors_col.size() else 0
				if sec >= 0 and sec < 5:
					sector_totals[sec] += cnt
				if not by_type.has(tid):
					var bname := String(economy_facade.building_display_name(tid)) \
						if economy_facade.has_method("building_display_name") else String(type_ids[tid])
					by_type[tid] = {"type_id": tid, "name": bname, "sector": sec, "units": 0.0, "cells": 0}
				var rec: Dictionary = by_type[tid]
				rec["units"] = float(rec["units"]) + cnt
				rec["cells"] = int(rec["cells"]) + 1

	var sectors: Array[Dictionary] = []
	for i in range(EconomyDossierViewModel.SECTORS.size()):
		var meta: Dictionary = EconomyDossierViewModel.SECTORS[i]
		sectors.append({
			"id": i,
			"name": String(meta.name),
			"color": meta.color,
			"units": float(sector_totals[i]),
			"share": float(sector_totals[i]) / maxf(1.0, total_units),
		})
	var top_buildings: Array[Dictionary] = []
	for rec in by_type.values():
		top_buildings.append(rec as Dictionary)
	top_buildings.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.units) > float(b.units))
	var total_types := top_buildings.size()
	if top_buildings.size() > MAX_BUILDINGS:
		top_buildings = top_buildings.slice(0, MAX_BUILDINGS)
	return {"sectors": sectors, "top_buildings": top_buildings, "total_types": total_types, "total_units": total_units}


static func format_tax_rate(rate: int, mode: int) -> String:
	if mode == TAX_MODE_ABSOLUTE:
		var coins := float(rate) / MONEY_SCALE
		var sign_txt := "+" if coins > 0.0001 else ""
		return "%s%.2f/件" % [sign_txt, coins]
	var pct := float(rate) / 100.0
	if is_equal_approx(pct, round(pct)):
		return "%d%%" % int(round(pct))
	return "%.1f%%" % pct


static func _extract_national_defaults(tax_policy: Dictionary) -> PackedInt32Array:
	var bp: PackedInt32Array = tax_policy.get("default_rates_basis_points", PackedInt32Array())
	if not bp.is_empty():
		return bp
	var raw: PackedInt32Array = tax_policy.get("default_rates", PackedInt32Array())
	var out := PackedInt32Array()
	out.resize(raw.size())
	for i in range(raw.size()):
		out.set(i, int(raw[i]) * 100)
	return out


static func _sum_i64(values) -> float:
	var total := 0.0
	if values is PackedInt64Array or values is Array:
		for v in values:
			total += float(v)
	return total


static func _at(arr, index: int) -> float:
	if (arr is Array or arr is PackedInt64Array or arr is PackedInt32Array \
			or arr is PackedFloat32Array or arr is PackedFloat64Array) \
			and index >= 0 and index < arr.size():
		return float(arr[index])
	return 0.0
