extends RefCounted
class_name AdminDistrictViewModel

## 「政务 → 行政区划」纯只读聚合视图模型。
## 只消费已提交的 country_facade / economy_facade / map 只读视图，不回写任何模拟状态。

const ResourceProfileRegistry = preload("res://scripts/data/resource_profile_registry.gd")
const Palette = preload("res://scripts/ui/admin_district_palette.gd")
const DistrictNaming = preload("res://scripts/ui/admin_district_naming.gd")
const LocalArmyPopulation = preload("res://scripts/ui/local_army_population.gd")

const MONEY_SCALE := 10000.0
const GOODS_SCALE := 1000.0
const Q16 := 65536.0
const TAX_INHERIT := -2147483648
const TAX_MODE_INHERIT := -1
const TAX_MODE_ABSOLUTE := 1
const RESOURCE_EPSILON := 0.0001
const MARKET_FLOW_EPSILON := 0.01
const SHORTAGE_THRESHOLD := 0.05
const MAX_RESOURCES := 8
const MAX_BUILDINGS := 8
const MAX_MARKET_BALANCE := 3
const SETTLEMENT_PAGE_LIMIT := 512
const MAX_SETTLEMENT_PAGES := 16

const TAX_KINDS := [
	{"id": 0, "key": "income", "label": "所得税", "page": "income", "icon": &"population.profession.worker"},
	{"id": 1, "key": "consumption", "label": "交易税", "page": "consumption", "icon": &"tax.section"},
	{"id": 2, "key": "business", "label": "营业税", "page": "business", "icon": &"economy.building.factory"},
	{"id": 3, "key": "import", "label": "进口关税", "page": "consumption", "icon": &"metric.trade"},
	{"id": 4, "key": "export", "label": "出口关税", "page": "consumption", "icon": &"metric.trade"},
]

const DISTRICT_SWATCHES := Palette.SWATCHES


static func build(country_handle: int, country_facade, economy_facade, map_data,
		districts_snapshot: Dictionary, tax_policy: Dictionary, fiscal: Dictionary,
		technology_ids: PackedStringArray, military_facade = null) -> Dictionary:
	if not bool(districts_snapshot.get("ok", false)):
		return {"ok": false, "reason": String(districts_snapshot.get("reason", "行政区划数据暂不可用"))}

	var pending := {}
	var cell_metrics := _collect_all_cell_metrics(country_handle, economy_facade, military_facade, pending)
	var nat_defaults := _extract_national_defaults(tax_policy)
	var nat_modes: PackedInt32Array = tax_policy.get("default_assessment_modes", PackedInt32Array())

	var total_collected_daily := _sum_i64(fiscal.get("collected", PackedInt64Array())) / MONEY_SCALE
	var total_subsidy_daily := _sum_i64(fiscal.get("subsidy_paid", PackedInt64Array())) / MONEY_SCALE

	var raw_districts: Array = districts_snapshot.get("districts", [])
	var uncovered_cells: PackedInt32Array = districts_snapshot.get("uncovered_cells", PackedInt32Array())
	var total_owned_land := int(districts_snapshot.get("total_owned_land_cells", 0))
	var district_limit := int(districts_snapshot.get("district_limit", 1))
	var radius_cost := int(districts_snapshot.get("district_radius_cost", 25))
	var water_cap := int(districts_snapshot.get("water_capability", 0))
	var country_slot := maxi(0, int(districts_snapshot.get("country_slot", 0)))

	var bucket_by_did := Palette.assign_buckets_for_country(
		raw_districts, country_slot, map_data, country_facade)

	var sectors_col := PackedInt32Array()
	if economy_facade != null and economy_facade.has_method("construction_type_columns"):
		var cols: Dictionary = economy_facade.construction_type_columns()
		sectors_col = cols.get("building_economic_sectors", PackedInt32Array())

	ResourceProfileRegistry.ensure_loaded()
	var profiles: Array = ResourceProfileRegistry.ordered()

	var total_country_income := 0.0
	var total_country_tax := 0.0
	for m in cell_metrics.values():
		var md: Dictionary = m
		total_country_income += float(md.get("daily_income", 0.0))
		total_country_tax += float(md.get("daily_tax", 0.0))

	var registry := {}
	if economy_facade != null and economy_facade.has_method("country_family_registry"):
		registry = economy_facade.country_family_registry(country_handle)
	var summaries: Dictionary = registry.get("districts", {})
	var areas := {}
	for branch in registry.get("branches", []):
		if not branch.has("district_branches"):
			continue
		var district := int(branch.district_id)
		if not areas.has(district):
			areas[district] = []
		areas[district].append(branch)
	var scope := int(registry.get("market_scope", -1))
	var district_rows: Array[Dictionary] = []
	var covered_cells := 0
	var custom_tax_districts := 0
	var ordinals := DistrictNaming.country_ordinals(raw_districts)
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

		var tax_summary := _summarize_district_tax(d.get("tax_policy", {}), nat_defaults, nat_modes)
		var has_custom := bool(d.get("has_custom_tax", false)) or not bool(tax_summary.get("empty", true))
		if has_custom:
			custom_tax_districts += 1

		var center_metric: Dictionary = cell_metrics.get(center, {})
		var center_name := String(center_metric.get("name", ""))
		var custom_name := DistrictNaming.custom_name_from_record(d)
		var display_name := DistrictNaming.resolve_name(
			is_cap, custom_name, center_name, int(ordinals.get(did, 0)))
		if center_name.is_empty():
			center_name = "首都治所" if is_cap else ("治所 #%d" % center if center >= 0 else "区划治所")

		var agg := _aggregate_cells(cell_list, center, cell_metrics)
		var res_pack := _aggregate_resources(cell_list, map_data, profiles, technology_ids)
		var industries := _aggregate_industries(agg.populated_cells, economy_facade, sectors_col)
		var summary: Dictionary = summaries.get(did, {})
		var market_balance := {"top_shortages": [], "top_surpluses": []} if scope == 0 else _aggregate_market_balance(
			agg.populated_cells, economy_facade,
			float(agg.shortage_ratio), String(agg.shortage_good))

		var income_share := (float(agg.daily_income) / total_country_income) if total_country_income > 0.001 else 0.0
		var tax_share := (float(agg.daily_tax) / total_country_tax) if total_country_tax > 0.001 else 0.0
		var bucket := int(bucket_by_did.get(did, Palette.fallback_bucket(did, country_slot)))
		var swatch := Palette.color_for_bucket(bucket)

		district_rows.append({
			"family_summary": summary,
			"families": areas.get(did, []),
			"market_scope": scope,
			"district_id": did,
			"name": display_name,
			"name_override": custom_name,
			"palette_bucket": bucket,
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
			"daily_tax": float(agg.daily_tax),
			"daily_subsidy": float(agg.daily_subsidy),
			"net_fiscal_daily": float(agg.daily_tax) - float(agg.daily_subsidy),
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
			"top_shortages": market_balance.top_shortages,
			"top_surpluses": market_balance.top_surpluses,
			"members": agg.members,
			"has_custom_tax": has_custom,
			"tax_summary": tax_summary,
			"income_share": income_share,
			"tax_share": tax_share,
			"resources": res_pack.items,
			"all_resources": res_pack.all_items,
			"max_resource_score": float(res_pack.max_score),
			"total_resource_count": int(res_pack.total),
			"sectors": industries.sectors,
			"top_buildings": industries.top_buildings,
			"all_buildings": industries.all_buildings,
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
		"market_scope": scope,
		"cells": uncovered_cells,
		"cell_count": uncovered_cells.size(),
		"settled_count": int(uncovered_agg.settled_count),
		"unsettled_count": maxi(0, uncovered_cells.size() - int(uncovered_agg.settled_count)),
		"population": float(uncovered_agg.population),
		"daily_income": float(uncovered_agg.daily_income),
		"daily_tax": float(uncovered_agg.daily_tax),
		"daily_subsidy": float(uncovered_agg.daily_subsidy),
		"net_fiscal_daily": float(uncovered_agg.daily_tax) - float(uncovered_agg.daily_subsidy),
		"annual_gdp": float(uncovered_agg.daily_income) * 365.0,
		"per_capita_income": float(uncovered_agg.daily_income) / maxf(1.0, float(uncovered_agg.population)),
		"satisfaction": float(uncovered_agg.satisfaction),
		"survival": float(uncovered_agg.survival),
		"jobs_filled": float(uncovered_agg.jobs_filled),
		"jobs_required": float(uncovered_agg.jobs_required),
		"unemployed": float(uncovered_agg.unemployed),
		"building_count": float(uncovered_agg.building_count),
		"inactive_buildings": float(uncovered_agg.inactive_buildings),
		"shortage_ratio": float(uncovered_agg.shortage_ratio),
		"shortage_good": String(uncovered_agg.shortage_good),
		"members": uncovered_agg.members,
		"resources": uncovered_res_pack.items,
		"all_resources": uncovered_res_pack.all_items,
		"max_resource_score": float(uncovered_res_pack.max_score),
		"total_resource_count": int(uncovered_res_pack.total),
	}

	return {
		"ok": true,
		"country_slot": country_slot,
		"palette_buckets": bucket_by_did,
		"read_view_pending": not pending.is_empty() or CountryViewModel.is_economy_pending(registry),
		"family_count": int(registry.get("family_count", -1)),
		"market_scope": scope,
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
		"national_tax_defaults": nat_defaults,
		"national_tax_modes": nat_modes,
		"districts": district_rows,
		"uncovered": uncovered_summary,
	}


static func _collect_all_cell_metrics(country_handle: int, economy_facade,
		military_facade, pending: Dictionary) -> Dictionary:
	var out := {}
	if economy_facade == null or country_handle <= 0 \
			or not economy_facade.has_method("country_economy_overview"):
		return out
	var army_info := LocalArmyPopulation.for_country(military_facade, country_handle)
	var offset := 0
	for _page_idx in range(MAX_SETTLEMENT_PAGES):
		var page: Dictionary = economy_facade.country_economy_overview(
			country_handle, "settlements", -1, -1, offset, SETTLEMENT_PAGE_LIMIT)
		if CountryViewModel.is_economy_pending(page): pending.settlements = true
		if not bool(page.get("ok", false)):
			break
		page = LocalArmyPopulation.apply_to_country_settlements(page, army_info)
		var good_names: PackedStringArray = page.get("good_ids", PackedStringArray())
		var indexed := _index_cell_metrics(page, economy_facade, good_names)
		for k in indexed.keys():
			out[k] = indexed[k]
		var cells: PackedInt32Array = page.get("cell_indices", PackedInt32Array())
		var total_rows := int(page.get("total_rows", cells.size()))
		offset += cells.size()
		if cells.is_empty() or offset >= total_rows:
			break
	return out


static func _index_cell_metrics(page: Dictionary, economy_facade,
		good_names: PackedStringArray) -> Dictionary:
	var out := {}
	if not bool(page.get("ok", false)):
		return out
	var cells: PackedInt32Array = page.get("cell_indices", PackedInt32Array())
	var names: PackedStringArray = page.get("settlement_names", PackedStringArray())
	var named: PackedByteArray = page.get("name_active",
		page.get("settlement_named", PackedByteArray()))
	var tiers: PackedStringArray = page.get("prosperity_names", PackedStringArray())
	var pops = page.get("population", [])
	var sats = page.get("satisfaction_q16", [])
	var survs = page.get("survival_satisfaction_q16", [])
	var reqs = page.get("jobs_required", [])
	var fills = page.get("jobs_filled", [])
	var incs = page.get("income_per_day", [])
	var profs = page.get("profit_per_day", [])
	var taxes = page.get("tax_per_day", [])
	var btaxes = page.get("business_tax_per_day", [])
	var subs = page.get("subsidy_per_day", [])
	var units = page.get("building_units", [])
	var susps = page.get("building_suspended_units", [])
	var unemps = page.get("unemployed", [])
	var shorts = page.get("worst_shortage_q16", [])
	var sgoods = page.get("worst_shortage_good", [])
	for row in range(cells.size()):
		var c := int(cells[row])
		var raw_nm := String(names[row]).strip_edges() if row < names.size() else ""
		var is_named := (row < named.size() and int(named[row]) != 0) or (named.is_empty() and not raw_nm.is_empty())
		var nm := raw_nm if is_named and not raw_nm.is_empty() else ("聚落 #%d" % c)
		var worst_good := int(_at(sgoods, row))
		var good_label := ""
		if worst_good >= 0:
			if economy_facade != null and economy_facade.has_method("good_display_name"):
				good_label = String(economy_facade.good_display_name(worst_good))
			elif worst_good < good_names.size():
				good_label = String(good_names[worst_good])
		var row_tax := (_at(taxes, row) + _at(btaxes, row)) / MONEY_SCALE
		var row_sub := _at(subs, row) / MONEY_SCALE
		out[c] = {
			"cell": c,
			"name": nm,
			"is_named": is_named and not raw_nm.is_empty(),
			"prosperity": String(tiers[row]) if row < tiers.size() else "",
			"population": _at(pops, row),
			"satisfaction": _at(sats, row) / Q16,
			"survival": _at(survs, row) / Q16,
			"jobs_required": _at(reqs, row),
			"jobs_filled": _at(fills, row),
			"daily_income": _at(incs, row) / MONEY_SCALE,
			"daily_profit": _at(profs, row) / MONEY_SCALE,
			"daily_tax": row_tax,
			"daily_subsidy": row_sub,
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
	var daily_tax := 0.0
	var daily_subsidy := 0.0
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
					"name": "行政治所 #%d" % c,
					"is_center": true,
					"population": 0.0,
					"daily_income": 0.0,
					"daily_tax": 0.0,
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
		daily_tax += float(m.get("daily_tax", 0.0))
		daily_subsidy += float(m.get("daily_subsidy", 0.0))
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
			"daily_tax": float(m.get("daily_tax", 0.0)),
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
		"daily_tax": daily_tax,
		"daily_subsidy": daily_subsidy,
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


static func summarize_district_tax(tp_raw, nat_defaults: PackedInt32Array,
		nat_modes: PackedInt32Array) -> Dictionary:
	return _summarize_district_tax(tp_raw, nat_defaults, nat_modes)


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
		var delta_bp := (eff_r - nat_r) if (eff_m == 0 and nat_m == 0) else 0
		var delta_text := ""
		if is_custom:
			if eff_m == 0 and nat_m == 0:
				if delta_bp != 0:
					var dpct := float(delta_bp) / 100.0
					var sgn := "+" if dpct > 0.0 else ""
					delta_text = ("%s%d%%" % [sgn, int(round(dpct))]) \
						if is_equal_approx(dpct, round(dpct)) else ("%s%.1f%%" % [sgn, dpct])
				else:
					delta_text = "同全国"
			else:
				delta_text = "特设"
		kinds.append({
			"id": k,
			"key": String(meta.key),
			"label": String(meta.label),
			"page": String(meta.page),
			"icon": meta.get("icon", &"tax.section"),
			"rate": eff_r,
			"mode": eff_m,
			"national_rate": nat_r,
			"national_mode": nat_m,
			"national_rate_text": format_tax_rate(nat_r, nat_m, k),
			"delta_bp": delta_bp,
			"delta_text": delta_text,
			"is_absolute": eff_m == TAX_MODE_ABSOLUTE,
			"rate_coins": float(eff_r) / MONEY_SCALE,
			"is_custom_default": is_custom,
			"override_count": int(ov_count_by_kind[k]),
			"rate_text": format_tax_rate(eff_r, eff_m, k),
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
		return {"items": [], "all_items": [], "total": 0, "max_score": 1.0}
	var habitat_arr = map_data.get("resource_habitat_mask_arr")
	var has_habitat := habitat_arr is PackedInt32Array
	var results: Array[Dictionary] = []
	for profile in profiles:
		if profile == null or not ResourceProfileRegistry.discovery_visible(profile, technology_ids):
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
	var max_score := float(results[0].score) if not results.is_empty() else 1.0
	var top_items := results.slice(0, MAX_RESOURCES) if results.size() > MAX_RESOURCES else results.duplicate()
	return {"items": top_items, "all_items": results, "total": total, "max_score": maxf(max_score, 0.01)}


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
			var counts: PackedInt64Array = snap.get(
				"building_counts_by_type",
				snap.get("building_type_counts", PackedInt64Array()))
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
					by_type[tid] = {"type_id": tid, "stable_id": String(type_ids[tid]), "name": bname, "sector": sec, "units": 0.0, "cells": 0}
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
	var all_buildings: Array[Dictionary] = []
	for rec in by_type.values():
		all_buildings.append(rec as Dictionary)
	all_buildings.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.units) > float(b.units))
	var total_types := all_buildings.size()
	var top_buildings := all_buildings.slice(0, MAX_BUILDINGS) if all_buildings.size() > MAX_BUILDINGS else all_buildings.duplicate()
	return {"sectors": sectors, "top_buildings": top_buildings, "all_buildings": all_buildings, "total_types": total_types, "total_units": total_units}


static func _aggregate_market_balance(populated_cells: PackedInt32Array, economy_facade,
		fallback_shortage_ratio: float = 0.0, fallback_shortage_good: String = "") -> Dictionary:
	var by_market := {}
	var good_ids := PackedStringArray()
	if economy_facade != null and economy_facade.has_method("market_cell_snapshot"):
		for c_raw in populated_cells:
			var cell := int(c_raw)
			var snap: Dictionary = economy_facade.market_cell_snapshot(cell)
			if not bool(snap.get("ok", false)) or not snap.has("good_ids"):
				continue
			var snap_gids: PackedStringArray = snap.get("good_ids", PackedStringArray())
			if snap_gids.is_empty():
				continue
			if good_ids.is_empty():
				good_ids = snap_gids
			var mid := int(snap.get("market_id", cell))
			if mid < 0:
				mid = cell
			var gcount := mini(good_ids.size(), snap_gids.size())
			if not by_market.has(mid):
				var hh := PackedFloat64Array()
				var st := PackedFloat64Array()
				var sh := PackedFloat64Array()
				var pr := PackedFloat64Array()
				var bz := PackedFloat64Array()
				var sp := PackedFloat64Array()
				var im := PackedFloat64Array()
				var ex := PackedFloat64Array()
				hh.resize(gcount); st.resize(gcount); sh.resize(gcount); pr.resize(gcount)
				bz.resize(gcount); sp.resize(gcount); im.resize(gcount); ex.resize(gcount)
				var raw_hh = snap.get("demand_ema", PackedInt64Array())
				var raw_st = snap.get("stock", PackedInt64Array())
				var raw_sh = snap.get("shortage_q16", PackedInt32Array())
				var raw_pr = snap.get("price", PackedInt32Array())
				for g in range(gcount):
					hh[g] = maxf(0.0, _at(raw_hh, g)) / GOODS_SCALE
					st[g] = maxf(0.0, _at(raw_st, g)) / GOODS_SCALE
					sh[g] = clampf(_at(raw_sh, g) / Q16, 0.0, 1.0)
					pr[g] = maxf(0.0, _at(raw_pr, g)) / MONEY_SCALE
				by_market[mid] = {"hh": hh, "st": st, "sh": sh, "pr": pr,
					"bz": bz, "sp": sp, "im": im, "ex": ex}
			var m_entry: Dictionary = by_market[mid]
			var raw_bz = snap.get("business_demand_ema", PackedInt64Array())
			var raw_sp = snap.get("offered_supply_ema", PackedInt64Array())
			var raw_im = snap.get("trade_import_ema", PackedInt64Array())
			var raw_ex = snap.get("trade_export_ema", PackedInt64Array())
			var bz_arr: PackedFloat64Array = m_entry["bz"]
			var sp_arr: PackedFloat64Array = m_entry["sp"]
			var im_arr: PackedFloat64Array = m_entry["im"]
			var ex_arr: PackedFloat64Array = m_entry["ex"]
			for g in range(mini(gcount, bz_arr.size())):
				bz_arr[g] += maxf(0.0, _at(raw_bz, g)) / GOODS_SCALE
				sp_arr[g] += maxf(0.0, _at(raw_sp, g)) / GOODS_SCALE
				im_arr[g] += maxf(0.0, _at(raw_im, g)) / GOODS_SCALE
				ex_arr[g] += maxf(0.0, _at(raw_ex, g)) / GOODS_SCALE
			m_entry["bz"] = bz_arr
			m_entry["sp"] = sp_arr
			m_entry["im"] = im_arr
			m_entry["ex"] = ex_arr

	var shortages: Array[Dictionary] = []
	var surpluses: Array[Dictionary] = []
	if not by_market.is_empty() and not good_ids.is_empty():
		var has_display_fn: bool = economy_facade != null \
			and economy_facade.has_method("good_display_name")
		for g in range(good_ids.size()):
			var hh_demand := 0.0
			var biz_demand := 0.0
			var supply := 0.0
			var import_flow := 0.0
			var export_flow := 0.0
			var stock := 0.0
			var shortage_num := 0.0
			var price_num := 0.0
			var weight_den := 0.0
			for raw_m in by_market.values():
				var m: Dictionary = raw_m
				if g >= (m.hh as PackedFloat64Array).size():
					continue
				var m_hh := float((m.hh as PackedFloat64Array)[g])
				var m_bz := float((m.bz as PackedFloat64Array)[g])
				hh_demand += m_hh
				biz_demand += m_bz
				supply += float((m.sp as PackedFloat64Array)[g])
				import_flow += float((m.im as PackedFloat64Array)[g])
				export_flow += float((m.ex as PackedFloat64Array)[g])
				stock += float((m.st as PackedFloat64Array)[g])
				var w := maxf(1.0, m_hh + m_bz)
				shortage_num += float((m.sh as PackedFloat64Array)[g]) * w
				price_num += float((m.pr as PackedFloat64Array)[g]) * w
				weight_den += w
			var total_demand := hh_demand + biz_demand
			var shortage_ratio := (shortage_num / weight_den) if weight_den > 0.0 else 0.0
			var unit_price := (price_num / weight_den) if weight_den > 0.0 else 1.0
			if unit_price <= 0.0:
				unit_price = 1.0
			var deficit := maxf(0.0, total_demand - supply)
			var surplus := maxf(0.0, supply - total_demand)
			var net_import := maxf(0.0, import_flow - export_flow)
			var net_export := maxf(0.0, export_flow - import_flow)
			var is_shortage := shortage_ratio >= SHORTAGE_THRESHOLD
			var is_import := net_import > MARKET_FLOW_EPSILON
			var is_export := net_export > MARKET_FLOW_EPSILON
			var is_local_deficit := total_demand > MARKET_FLOW_EPSILON \
				and deficit > MARKET_FLOW_EPSILON and supply < total_demand * 0.90 and not is_export
			var is_local_surplus := supply > MARKET_FLOW_EPSILON \
				and surplus > MARKET_FLOW_EPSILON and supply > total_demand * 1.05 and not is_import
			if not (is_shortage or is_import or is_local_deficit or is_export or is_local_surplus):
				continue
			var gid := String(good_ids[g])
			var gname := String(economy_facade.good_display_name(g)) if has_display_fn else gid
			if gname.is_empty():
				gname = gid
			if is_shortage or is_import or is_local_deficit:
				var gap_qty := maxf(shortage_ratio * total_demand, maxf(net_import, deficit))
				var score := maxf(gap_qty, shortage_ratio * 0.1) * maxf(0.1, unit_price) \
					* (1.5 if shortage_ratio >= 0.15 else 1.0)
				shortages.append({
					"id": gid, "name": gname, "shortage_ratio": shortage_ratio,
					"demand": total_demand, "supply": supply, "deficit": deficit,
					"import_flow": import_flow, "export_flow": export_flow,
					"net_import": net_import, "stock": stock, "score": score,
				})
			elif is_export or is_local_surplus:
				var surplus_qty := maxf(net_export, surplus)
				var score := surplus_qty * maxf(0.1, unit_price) * (1.25 if is_export else 1.0)
				surpluses.append({
					"id": gid, "name": gname, "demand": total_demand, "supply": supply,
					"surplus": surplus, "import_flow": import_flow, "export_flow": export_flow,
					"net_export": net_export, "stock": stock, "score": score,
				})

	var by_score := func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a.score), float(b.score)):
			return float(a.score) > float(b.score)
		return String(a.id) < String(b.id)
	shortages.sort_custom(by_score)
	surpluses.sort_custom(by_score)
	if shortages.is_empty() and fallback_shortage_ratio >= 0.15 and not fallback_shortage_good.is_empty():
		shortages.append({
			"id": fallback_shortage_good, "name": fallback_shortage_good,
			"shortage_ratio": fallback_shortage_ratio, "demand": 0.0, "supply": 0.0,
			"deficit": 0.0, "import_flow": 0.0, "export_flow": 0.0,
			"net_import": 0.0, "stock": 0.0, "score": fallback_shortage_ratio,
		})
	return {
		"top_shortages": shortages.slice(0, MAX_MARKET_BALANCE) if shortages.size() > MAX_MARKET_BALANCE else shortages,
		"top_surpluses": surpluses.slice(0, MAX_MARKET_BALANCE) if surpluses.size() > MAX_MARKET_BALANCE else surpluses,
	}


static func format_tax_rate(rate: int, mode: int, kind: int = -1) -> String:
	if mode == TAX_MODE_ABSOLUTE:
		var coins := float(rate) / MONEY_SCALE
		var sign_txt := "+" if coins > 0.0001 else ""
		var unit := "/人" if kind == 0 else "/件"
		return "%s%.2f%s" % [sign_txt, coins, unit]
	var pct := float(rate) / 100.0
	if is_equal_approx(pct, round(pct)):
		return "%d%%" % int(round(pct))
	return "%.1f%%" % pct


static func extract_national_defaults(tax_policy: Dictionary) -> PackedInt32Array:
	return _extract_national_defaults(tax_policy)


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
