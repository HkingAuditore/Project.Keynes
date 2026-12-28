extends RefCounted

## 地块总览与经济页的只读投影。
## 物价、产出和短缺来自已发布的市场与经济总览；生产效率来自
## 与建筑提交同一套加法合成的格部门查询，含事件写在本地的临时产出。

const Q16 := 65536
const GOODS_SCALE := 1000.0
const MONEY_SCALE := 10000.0
const RANK_LIMIT := 4
const SECTORS: Array[String] = ["农业", "采掘", "制造", "能源", "知识"]
const BURDEN_LABELS := {
	"staple_food": "主食开销",
	"work_equipment": "工具开销",
}
const TechPresentation = preload("res://scripts/technology/technology_network_presentation.gd")
const DistrictNaming = preload("res://scripts/ui/admin_district_naming.gd")
const ECONOMY_SEGMENTS: Array[Dictionary] = [
	{"id": "population", "label": "人口"},
	{"id": "market", "label": "物资"},
	{"id": "buildings", "label": "建筑"},
]


static func economy_segments() -> Array:
	return ECONOMY_SEGMENTS.duplicate(true)


static func normalize_segment(segment: String) -> String:
	for spec in ECONOMY_SEGMENTS:
		if String(spec.get("id", "")) == segment:
			return segment
	return "population"


static func row_key_for_segment(segment: String) -> String:
	match normalize_segment(segment):
		"market":
			return "market_rows"
		"buildings":
			return "building_rows"
		_:
			return "cohort_rows"


static func deltas_add_up(total_q16: int, national_q16: int, local_q16: int,
		national_applicable: bool) -> bool:
	if not national_applicable:
		return local_q16 == total_q16
	return (national_q16 - Q16) + (local_q16 - Q16) == total_q16 - Q16


static func multiple_text(q16: int) -> String:
	return "×%.2f" % (float(q16) / float(Q16))


static func signed_percent_text(q16: int) -> String:
	var percent := (float(q16) - float(Q16)) * 100.0 / float(Q16)
	return "%+.1f%%" % percent


## 悬停卡用的短百分数：贴近整数时写成「+12%」，否则保留一位小数。
static func compact_percent_text(q16: int) -> String:
	var percent := (float(q16) - float(Q16)) * 100.0 / float(Q16)
	var nearest := roundf(percent)
	if absf(percent) >= 1.0 and absf(percent - nearest) < 0.05:
		return "%+.0f%%" % nearest
	return "%+.1f%%" % percent


static func efficiency_rows(query: Dictionary) -> Array:
	if not bool(query.get("ok", false)):
		return []
	var totals: PackedInt32Array = query.get("total_q16", PackedInt32Array())
	var nationals: PackedInt32Array = query.get("national_q16", PackedInt32Array())
	var locals: PackedInt32Array = query.get("local_q16", PackedInt32Array())
	var applicable: PackedByteArray = query.get("national_applicable", PackedByteArray())
	var rows: Array = []
	for sector in range(mini(SECTORS.size(), totals.size())):
		var total := int(totals[sector])
		if total == Q16:
			continue
		var national := int(nationals[sector]) if sector < nationals.size() else Q16
		var local := int(locals[sector]) if sector < locals.size() else Q16
		var national_on := sector < applicable.size() and applicable[sector] != 0
		if not deltas_add_up(total, national, local, national_on):
			continue
		rows.append({
			"id": "sector_%d" % sector,
			"label": SECTORS[sector],
			"total": multiple_text(total),
			"total_q16": total,
			"percent": compact_percent_text(total),
			"delta": float(total - Q16) / float(Q16),
		})
	return rows


static func efficiency_badges(query: Dictionary) -> Array:
	var badges: Array = []
	for raw in efficiency_rows(query):
		var row: Dictionary = raw
		var total := int(row.get("total_q16", Q16))
		badges.append({
			"label": String(row.get("label", "")),
			"percent": String(row.get("percent", "")),
			"text": "%s%s" % [String(row.get("label", "")), String(row.get("percent", ""))],
			"positive": total > Q16,
			"delta": total - Q16,
		})
	badges.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da := absi(int(a.get("delta", 0)))
		var db := absi(int(b.get("delta", 0)))
		if da != db:
			return da > db
		return String(a.get("label", "")) < String(b.get("label", ""))
	)
	if not badges.is_empty():
		(badges[0] as Dictionary)["lead"] = true
	return badges


static func price_axis(summary: Dictionary) -> Dictionary:
	var model := EconomyDossierViewModel.price_model(summary)
	if not bool(model.get("ok", false)):
		return {}
	var rows: Array = []
	for raw in model.get("rows", []):
		var row: Dictionary = raw
		if not bool(row.get("valid", false)):
			continue
		rows.append({
			"label": String(row.get("label", "")),
			"index": float(row.get("index", NAN)),
			"text": String(row.get("text", "")),
			"valid": true,
			"tooltip": String(row.get("tooltip", "")),
		})
	if rows.is_empty():
		return {}
	return {"rows": rows, "spread": float(model.get("spread", NAN))}


static func attach_economy_chrome(category: Dictionary, segment: String) -> Dictionary:
	category["economy_segment"] = normalize_segment(segment)
	category["economy_segments"] = economy_segments()
	return category


static func price_levels(summary: Dictionary) -> Dictionary:
	var model := EconomyDossierViewModel.price_model(summary)
	var levels := {"cpi": NAN, "ppi": NAN}
	if not bool(model.get("ok", false)):
		return levels
	for raw in model.get("rows", []):
		var row: Dictionary = raw
		if not bool(row.get("valid", false)):
			continue
		var key := String(row.get("id", ""))
		if key == "cpi" or key == "ppi":
			levels[key] = float(row.get("index", NAN))
	return levels


static func price_compare(local: Dictionary, district: Dictionary, national: Dictionary,
		has_district: bool, national_only: bool = false) -> Dictionary:
	var scopes: Array = [
		{"id": "local", "label": "此地", "summary": local},
		{"id": "district", "label": "本区", "summary": district},
		{"id": "nation", "label": "全国", "summary": national},
	]
	if not has_district:
		scopes = [{"id": "local", "label": "此地", "summary": local},
			{"id": "nation", "label": "全国", "summary": national}]
	if national_only:
		scopes = [{"id": "nation", "label": "全国", "summary": national}]
	var group_specs: Array = [
		{"id": "cpi", "label": "CPI"},
		{"id": "ppi", "label": "PPI"},
	]
	var groups: Array = []
	var peak := 100.0
	for spec in group_specs:
		var series: Array = []
		for scope in scopes:
			var index := float(price_levels(scope["summary"]).get(String(spec["id"]), NAN))
			if is_nan(index):
				continue
			peak = maxf(peak, index)
			var nearest := roundf(index)
			series.append({
				"id": String(scope["id"]),
				"label": String(scope["label"]),
				"index": index,
				"text": "%.0f" % nearest if absf(index - nearest) < 0.05 else "%.1f" % index,
			})
		if not series.is_empty():
			groups.append({"id": String(spec["id"]), "label": String(spec["label"]),
				"series": series})
	if groups.is_empty():
		return {}
	return {"scale_max": maxf(150.0, ceil(peak / 25.0) * 25.0), "groups": groups}


static func build_overview(owner, cell_idx: int, district: Dictionary = {}) -> Dictionary:
	var market: Dictionary = owner._Overview_delegate._market_snapshot(owner, cell_idx)
	var buildings: Dictionary = owner._Overview_delegate._building_snapshot(owner, cell_idx)
	var country: Dictionary = owner._Overview_delegate._country_summary(owner, cell_idx)
	var efficiency_query: Dictionary = _efficiency_query(owner, cell_idx)
	var pending: bool = owner._snapshot_pending(market) or owner._snapshot_pending(buildings) \
		or owner._snapshot_pending(efficiency_query)
	var category := {"id": "overview"}
	if pending:
		category["data_pending"] = true
	var ranks := _category_ranks(market, buildings)
	if not ranks.get("output", []).is_empty():
		category["output_ranks"] = ranks["output"]
	if not ranks.get("shortage", []).is_empty():
		category["shortage_ranks"] = ranks["shortage"]
	var efficiency := efficiency_rows(efficiency_query)
	if bool(country.get("owned", false)):
		efficiency.append_array(technology_output_rows(owner, buildings, country))
	efficiency = sort_modifier_rows(efficiency)
	if not efficiency.is_empty():
		category["factor_version"] = int(efficiency_query.get("factor_version", 0))
	var board := {}
	if bool(country.get("owned", false)):
		district = _resolve_district(owner, cell_idx, country, district)
		var district_id := int(district.get("district_id", 0))
		var covered := bool(district.get("is_covered", false)) and district_id > 0
		var district_name := String(district.get("district_name", "")).strip_edges()
		var player_handle := int(owner._player_country_handle()) if owner.has_method("_player_country_handle") else 0
		var is_player_owned := bool(district.get("is_player_owned", false)) \
			or (player_handle > 0 and int(country.get("country_handle", 0)) == player_handle)
		var is_center := bool(district.get("is_center", false))
		var capital_cell := int(country.get("capital_cell", -1))
		var is_capital_cell := (capital_cell >= 0 and cell_idx == capital_cell) \
			or (is_center and bool(district.get("is_capital_district", false)))
		var other_seat := is_center and not is_capital_cell
		board["district"] = {
			"name": district_name if covered and not district_name.is_empty() else "未划入行政区",
			"district_id": district_id,
			"cell": cell_idx,
			"covered": covered,
			"is_center": is_center,
			"cell_count": int(district.get("district_cell_count", 0)),
			"color": district.get("color", UITokens.ARCHIVE_INK_MUTED),
			"can_edit_boundary": covered and is_player_owned and district_id > 0,
			"can_move_capital": is_player_owned and not is_capital_cell and not other_seat,
		}
	var price := {}
	if bool(country.get("owned", false)):
		var compared := _price_compare(owner, cell_idx, int(country.get("country_handle", 0)), district, int(market.get("market_scope", -1)) == 0)
		if bool(compared.get("pending", false)):
			category["data_pending"] = true
		elif not compared.is_empty():
			price = compared
	if not price.is_empty():
		board["prices"] = price
	if not efficiency.is_empty():
		board["efficiency"] = efficiency
	var burdens := sort_modifier_rows(burden_rows(owner, cell_idx))
	if not burdens.is_empty():
		board["burdens"] = burdens
	if not board.is_empty():
		category["overview_board"] = board
	if market.has("economy_generation"):
		category["economy_generation"] = int(market.get("economy_generation", -1))
	return category


static func sort_modifier_rows(rows: Array) -> Array:
	if rows.size() <= 1:
		return rows
	var sorted := rows.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da := float(a.get("delta", 0.0))
		var db := float(b.get("delta", 0.0))
		var abs_a := absf(da)
		var abs_b := absf(db)
		if absf(abs_a - abs_b) > 0.0001:
			return abs_a > abs_b
		var fav_a := da <= 0.0 if bool(a.get("cost", false)) else da >= 0.0
		var fav_b := db <= 0.0 if bool(b.get("cost", false)) else db >= 0.0
		if fav_a != fav_b:
			return fav_a
		return String(a.get("label", "")) < String(b.get("label", ""))
	)
	return sorted


static func technology_chip(label: String, factor: float) -> Dictionary:
	var q16 := int(round(factor * float(Q16)))
	return {
		"id": "tech_%s" % label,
		"label": label,
		"percent": compact_percent_text(q16),
		"delta": float(q16 - Q16) / float(Q16),
	}


static func technology_stat_label(stat_key: String, families: Dictionary, goods: Dictionary,
		buildings: Dictionary) -> String:
	if stat_key == "country.research.institution_output_factor" \
			and families.has("research_institution"):
		return "科研机构"
	if stat_key.begins_with("country.output.family.") and stat_key.ends_with("_factor"):
		var family_id := stat_key.trim_prefix("country.output.family.").trim_suffix("_factor")
		if not families.has(family_id):
			return ""
		return String(TechPresentation.PRODUCTION_FAMILY_NAMES.get(family_id, family_id))
	if stat_key.begins_with("country.output.good.") and stat_key.ends_with("_factor"):
		var good_id := stat_key.trim_prefix("country.output.good.").trim_suffix("_factor")
		if not goods.has(good_id):
			return ""
		return String(goods[good_id])
	if stat_key.begins_with("country.output.building.") and stat_key.ends_with("_factor"):
		var building_id := stat_key.trim_prefix("country.output.building.").trim_suffix("_factor")
		if not buildings.has(building_id):
			return ""
		return String(buildings[building_id])
	return ""


static func technology_output_rows(owner, buildings: Dictionary, country: Dictionary) -> Array:
	var handle := int(country.get("country_handle", 0))
	if handle <= 0 or owner._generator == null \
			or not owner._generator.has_method("get_modifier_facade"):
		return []
	var facade = owner._generator.get_modifier_facade()
	if facade == null or not facade.has_method("explain_stat"):
		return []
	var present := _present_production(owner, buildings)
	var families: Dictionary = present["families"]
	var goods: Dictionary = present["goods"]
	var building_names: Dictionary = present["buildings"]
	if families.is_empty() and goods.is_empty() and building_names.is_empty():
		return []
	var stats: Dictionary = {}
	for family_id in families.keys():
		stats["country.output.family.%s_factor" % String(family_id)] = true
	for good_id in goods.keys():
		stats["country.output.good.%s_factor" % String(good_id)] = true
	for building_id in building_names.keys():
		stats["country.output.building.%s_factor" % String(building_id)] = true
	if families.has("research_institution"):
		stats["country.research.institution_output_factor"] = true
	var rows: Array = []
	for stat_key in stats.keys():
		var key := String(stat_key)
		var label := technology_stat_label(key, families, goods, building_names)
		if label.is_empty():
			continue
		var factor := _explained_factor_for(facade, ModifierFacade.Domain.COUNTRY,
			handle, key)
		if absf(factor - 1.0) < 0.0005:
			continue
		rows.append(technology_chip(label, factor))
	return rows


static func _present_production(owner, buildings: Dictionary) -> Dictionary:
	var families: Dictionary = {}
	var goods: Dictionary = {}
	var building_names: Dictionary = {}
	var group_types: PackedInt32Array = buildings.get("group_type_ids", PackedInt32Array())
	var group_counts: PackedInt64Array = buildings.get("group_counts", PackedInt64Array())
	var type_ids: PackedStringArray = buildings.get("building_type_ids", PackedStringArray())
	var type_names: PackedStringArray = buildings.get("building_type_display_names", PackedStringArray())
	var family_ids: PackedStringArray = buildings.get("building_upgrade_family_ids", PackedStringArray())
	var family_indices: PackedInt32Array = buildings.get("building_upgrade_family_indices", PackedInt32Array())
	var output_offsets: PackedInt32Array = buildings.get("building_output_offsets", PackedInt32Array())
	var output_goods: PackedInt32Array = buildings.get("building_output_good_ids", PackedInt32Array())
	var good_ids: PackedStringArray = buildings.get("good_ids", PackedStringArray())
	for index in group_types.size():
		if index < group_counts.size() and int(group_counts[index]) <= 0:
			continue
		var type_index := int(group_types[index])
		if type_index < 0 or type_index >= type_ids.size():
			continue
		var building_id := String(type_ids[type_index])
		var building_name := String(type_names[type_index]) if type_index < type_names.size() else building_id
		building_names[building_id] = building_name
		if type_index < family_indices.size():
			var family_index := int(family_indices[type_index])
			if family_index >= 0 and family_index < family_ids.size():
				families[String(family_ids[family_index])] = true
		if type_index + 1 >= output_offsets.size():
			continue
		for output_index in range(int(output_offsets[type_index]), int(output_offsets[type_index + 1])):
			if output_index < 0 or output_index >= output_goods.size():
				continue
			var good_index := int(output_goods[output_index])
			if good_index < 0 or good_index >= good_ids.size():
				continue
			var good_id := String(good_ids[good_index])
			goods[good_id] = _good_display(owner, good_index, good_id)
	return {"families": families, "goods": goods, "buildings": building_names}


static func _good_display(owner, good_index: int, good_id: String) -> String:
	if owner._generator == null or not owner._generator.has_method("get_economy_facade"):
		return good_id
	var economy = owner._generator.get_economy_facade()
	if economy == null or not economy.has_method("good_display_name"):
		return good_id
	var display := String(economy.good_display_name(good_index)).strip_edges()
	return display if not display.is_empty() else good_id


static func _explained_factor_for(facade, domain: int, entity: int, stat_key: String) -> float:
	var explained: Dictionary = facade.explain_stat(domain, entity, 0, StringName(stat_key), 1.0)
	if not bool(explained.get("ok", false)):
		return 1.0
	return float(explained.get("effective_value", 1.0))


static func burden_chip(need_id: String, factor: float, display_name: String) -> Dictionary:
	var q16 := int(round(factor * float(Q16)))
	return {
		"id": "burden_%s" % need_id,
		"label": _burden_label(need_id, display_name),
		"percent": compact_percent_text(q16),
		"delta": float(q16 - Q16) / float(Q16),
		"cost": true,
	}


static func _burden_label(need_id: String, display_name: String) -> String:
	var named := String(BURDEN_LABELS.get(need_id, ""))
	if not named.is_empty():
		return named
	var display := display_name.strip_edges()
	return "%s开销" % display if not display.is_empty() else need_id


static func burden_rows(owner, cell_idx: int) -> Array:
	if owner._generator == null or not owner._generator.has_method("get_modifier_facade"):
		return []
	var facade = owner._generator.get_modifier_facade()
	if facade == null or not facade.has_method("list_for_target") \
			or not facade.has_method("explain_stat"):
		return []
	var listed: Dictionary = facade.list_for_target(ModifierFacade.Domain.ECONOMY, 0)
	if not bool(listed.get("ok", false)):
		return []
	var keys: PackedStringArray = listed.get("definition_keys", PackedStringArray())
	var groups: PackedInt64Array = listed.get("group_handles", PackedInt64Array())
	var scopes: PackedInt32Array = listed.get("scopes", PackedInt32Array())
	var wanted: Dictionary = {}
	for index in keys.size():
		var scope := int(scopes[index]) if index < scopes.size() else -1
		var group := int(groups[index]) if index < groups.size() else -1
		var on_cell := scope == ModifierFacade.Scope.GLOBAL \
			or (scope == ModifierFacade.Scope.GROUP and group == cell_idx)
		if not on_cell:
			continue
		var key := String(keys[index])
		if not key.begins_with("economy.city.need.") or not key.contains(".consumption_factor"):
			continue
		wanted[key.trim_suffix(".cut")] = true
	if wanted.is_empty():
		return []
	var rows: Array = []
	for base in wanted.keys():
		var factor := _explained_factor(facade, cell_idx, String(base))
		if absf(factor - 1.0) < 0.0005:
			continue
		var need_id := String(base).trim_prefix("economy.city.need.").trim_suffix(".consumption_factor")
		rows.append(burden_chip(need_id, factor, _need_display(owner, need_id)))
	return rows


static func _need_display(owner, need_id: String) -> String:
	if owner._generator == null or not owner._generator.has_method("get_economy_facade"):
		return ""
	var economy = owner._generator.get_economy_facade()
	if economy == null or not economy.has_method("need_display_name"):
		return ""
	return String(economy.need_display_name(need_id))


static func _explained_factor(facade, cell_idx: int, stat_key: String) -> float:
	var explained: Dictionary = facade.explain_stat(
		ModifierFacade.Domain.ECONOMY, 0, cell_idx, StringName(stat_key), 1.0)
	if not bool(explained.get("ok", false)):
		return 1.0
	return float(explained.get("effective_value", 1.0))


static func _efficiency_query(owner, cell_idx: int) -> Dictionary:
	if owner._generator == null or not owner._generator.has_method("get_economy_facade"):
		return {}
	var facade = owner._generator.get_economy_facade()
	if facade == null or not facade.has_method("cell_sector_output_efficiency"):
		return {}
	return facade.cell_sector_output_efficiency(cell_idx)


static func _price_compare(owner, cell_idx: int, country_handle: int,
		district: Dictionary, national_only: bool = false) -> Dictionary:
	if country_handle <= 0:
		return {}
	if national_only:
		var shared := _price_summary(owner, country_handle, PackedInt32Array())
		return {"pending": true} if owner._snapshot_pending(shared) else price_compare({}, {}, shared, false, true)
	var local := _price_summary(owner, country_handle, PackedInt32Array([cell_idx]))
	if owner._snapshot_pending(local):
		return {"pending": true}
	var national := _price_summary(owner, country_handle, PackedInt32Array())
	if owner._snapshot_pending(national):
		return {"pending": true}
	var district_summary := {}
	var has_district := bool(district.get("is_covered", false)) \
		and int(district.get("district_id", 0)) > 0
	if has_district:
		var cells := _district_cells(owner, country_handle, int(district.get("district_id", 0)))
		if cells.is_empty():
			var center := int(district.get("center_cell", -1))
			if center >= 0:
				cells = PackedInt32Array([center])
			else:
				has_district = false
		if has_district:
			district_summary = _price_summary(owner, country_handle, cells)
			if owner._snapshot_pending(district_summary):
				return {"pending": true}
	return price_compare(local, district_summary, national, has_district)


static func _price_summary(owner, country_handle: int, cells: PackedInt32Array) -> Dictionary:
	if owner._generator == null or not owner._generator.has_method("get_economy_facade"):
		return {}
	var facade = owner._generator.get_economy_facade()
	if facade == null or not facade.has_method("price_indices_for_cells"):
		return {}
	return facade.price_indices_for_cells(country_handle, cells)


static func find_district_record(records: Array, cell_idx: int, capital_cell: int) -> Dictionary:
	for raw in records:
		if not (raw is Dictionary):
			continue
		var district: Dictionary = raw
		var center := int(district.get("center_cell", -1))
		var is_capital := bool(district.get("is_capital", false)) \
			or (capital_cell >= 0 and center == capital_cell)
		var cells: PackedInt32Array = district.get("cells", PackedInt32Array())
		var inside := false
		for listed in cells:
			if int(listed) == cell_idx:
				inside = true
				break
		if inside or center == cell_idx or (is_capital and cell_idx == capital_cell):
			return district
	return {}


static func _resolve_district(owner, cell_idx: int, country: Dictionary,
		card: Dictionary) -> Dictionary:
	if int(card.get("district_id", 0)) > 0 and bool(card.get("is_covered", false)) \
			and not String(card.get("district_name", "")).strip_edges().is_empty():
		return card
	var handle := int(country.get("country_handle", 0))
	var capital := int(country.get("capital_cell", -1))
	if owner._generator == null or not owner._generator.has_method("get_country_facade"):
		return card
	var facade = owner._generator.get_country_facade()
	if facade == null or not facade.has_method("districts_snapshot"):
		return card
	var snap: Dictionary = facade.districts_snapshot(handle)
	if not bool(snap.get("ok", false)):
		return card
	var found := find_district_record(snap.get("districts", []), cell_idx, capital)
	if found.is_empty():
		return card
	var center := int(found.get("center_cell", -1))
	var is_capital := bool(found.get("is_capital", false)) \
		or (capital >= 0 and center == capital)
	var custom_name := DistrictNaming.custom_name_from_record(found)
	var center_name := ""
	if center >= 0 and owner._Overview_delegate != null:
		var population: Dictionary = owner._Overview_delegate._population_summary(owner, center)
		if bool(population.get("settlement_name_active", false)):
			center_name = String(population.get("settlement_name", "")).strip_edges()
	var did := int(found.get("district_id", 0))
	var ordinals := DistrictNaming.country_ordinals(snap.get("districts", []))
	var name := DistrictNaming.resolve_name(
		is_capital, custom_name, center_name, int(ordinals.get(did, 0)))
	var cells: PackedInt32Array = found.get("cells", PackedInt32Array())
	return {
		"is_covered": true,
		"is_player_owned": bool(card.get("is_player_owned", false)),
		"district_id": int(found.get("district_id", 0)),
		"district_name": name,
		"center_cell": center,
		"is_center": center == cell_idx,
		"is_capital_district": is_capital,
		"district_cell_count": int(found.get("cell_count", cells.size())),
		"color": card.get("color", UITokens.ARCHIVE_INK_MUTED),
		"cells": cells,
	}


static func _district_cells(owner, country_handle: int, district_id: int) -> PackedInt32Array:
	if owner._generator == null or not owner._generator.has_method("get_country_facade"):
		return PackedInt32Array()
	var facade = owner._generator.get_country_facade()
	if facade == null or not facade.has_method("districts_snapshot"):
		return PackedInt32Array()
	var snap: Dictionary = facade.districts_snapshot(country_handle)
	if not bool(snap.get("ok", false)):
		return PackedInt32Array()
	for raw in snap.get("districts", []):
		if not (raw is Dictionary):
			continue
		var district: Dictionary = raw
		if int(district.get("district_id", 0)) != district_id:
			continue
		return district.get("cells", PackedInt32Array())
	return PackedInt32Array()


static func _category_ranks(market: Dictionary, buildings: Dictionary) -> Dictionary:
	var table := GoodCategoryTable.load_default()
	if table == null or not bool(market.get("ok", false)) or not market.has("good_ids"):
		return {"output": [], "shortage": []}
	var good_ids: PackedStringArray = market.get("good_ids", PackedStringArray())
	var price: PackedInt32Array = market.get("price", PackedInt32Array())
	var supply: PackedInt64Array = market.get(
		"market_offered_supply_ema", market.get("offered_supply_ema", PackedInt64Array()))
	var shortage: PackedInt32Array = market.get("shortage_q16", PackedInt32Array())
	var demand: PackedInt64Array = market.get("demand_ema", PackedInt64Array())
	var business: PackedInt64Array = market.get("business_demand_ema", PackedInt64Array())
	var technology: PackedByteArray = market.get("good_technology_available", PackedByteArray())
	var enforce := technology.size() == good_ids.size()
	var buckets: Array[Dictionary] = []
	for cat_idx in range(table.category_count()):
		if not table.is_shown_in_board(cat_idx):
			continue
		var meta := table.category(cat_idx)
		buckets.append({
			"id": String(meta.get("id", "")),
			"label": String(meta.get("name", "")),
			"icon": String(meta.get("icon", "metric.goods")),
			"color": meta.get("color", UITokens.DOSSIER_BRASS),
			"supply_value": 0.0,
			"shortage_weight": 0.0,
			"supply_good": "",
			"supply_good_value": 0.0,
			"shortage_good": "",
			"shortage_good_weight": 0.0,
		})
	var index_by_id := {}
	for i in range(buckets.size()):
		index_by_id[String(buckets[i].get("id", ""))] = i
	for i in range(good_ids.size()):
		var raw_price := int(price[i]) if i < price.size() else 0
		if raw_price <= 0 or (enforce and technology[i] == 0):
			continue
		var stable_id := String(good_ids[i])
		var cat_idx := table.category_index_for(stable_id)
		if cat_idx < 0:
			continue
		var meta := table.category(cat_idx)
		var bucket_index = index_by_id.get(String(meta.get("id", "")), -1)
		if int(bucket_index) < 0:
			continue
		var bucket: Dictionary = buckets[int(bucket_index)]
		var supply_u := float(supply[i]) / GOODS_SCALE if i < supply.size() else 0.0
		var supply_value := supply_u * float(raw_price) / MONEY_SCALE
		var demand_u := (float(demand[i]) / GOODS_SCALE if i < demand.size() else 0.0) \
			+ (float(business[i]) / GOODS_SCALE if i < business.size() else 0.0)
		var shortage_v := clampf(float(shortage[i]) / float(Q16), 0.0, 1.0) \
			if i < shortage.size() else 0.0
		var shortage_weight := demand_u * shortage_v
		bucket["supply_value"] = float(bucket["supply_value"]) + supply_value
		bucket["shortage_weight"] = float(bucket["shortage_weight"]) + shortage_weight
		if supply_value > float(bucket["supply_good_value"]):
			bucket["supply_good_value"] = supply_value
			bucket["supply_good"] = stable_id
		if shortage_weight > float(bucket["shortage_good_weight"]):
			bucket["shortage_good_weight"] = shortage_weight
			bucket["shortage_good"] = stable_id
	var output_rows: Array = []
	var shortage_rows: Array = []
	for raw in buckets:
		var bucket: Dictionary = raw
		if float(bucket["supply_value"]) > 0.0:
			output_rows.append(bucket)
		if float(bucket["shortage_weight"]) > 0.0:
			shortage_rows.append(bucket)
	output_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["supply_value"]) > float(b["supply_value"]))
	shortage_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["shortage_weight"]) > float(b["shortage_weight"]))
	output_rows = output_rows.slice(0, RANK_LIMIT)
	shortage_rows = shortage_rows.slice(0, RANK_LIMIT)
	var output_peak := 0.0
	var shortage_peak := 0.0
	for raw in output_rows:
		output_peak = maxf(output_peak, float((raw as Dictionary)["supply_value"]))
	for raw in shortage_rows:
		shortage_peak = maxf(shortage_peak, float((raw as Dictionary)["shortage_weight"]))
	return {
		"output": _rank_rows(output_rows, "supply_value", output_peak, "buildings",
			_best_building_by_category(buildings, table)),
		"shortage": _rank_rows(shortage_rows, "shortage_weight", shortage_peak, "market", {}),
	}


static func _rank_rows(buckets: Array, value_key: String, peak: float, segment: String,
		building_rows: Dictionary) -> Array:
	var rows: Array = []
	for raw in buckets:
		var bucket: Dictionary = raw
		var magnitude := float(bucket[value_key])
		var focus_row := ""
		var kind := "good" if segment == "market" else "building"
		if segment == "market":
			var good_id := String(bucket.get("shortage_good", ""))
			if not good_id.is_empty():
				focus_row = "market_%s" % good_id
		else:
			focus_row = String(building_rows.get(String(bucket.get("id", "")), ""))
		rows.append({
			"id": "%s:%s" % [segment, String(bucket.get("id", ""))],
			"label": String(bucket.get("label", "")),
			"icon": String(bucket.get("icon", "metric.goods")),
			"color": bucket.get("color", UITokens.DOSSIER_BRASS),
			"value": magnitude / peak if peak > 0.0 else 0.0,
			"text": UITokens.format_compact_number_cn(magnitude, 1),
			"segment": segment,
			"row_id": focus_row,
			"kind": kind,
		})
	return rows


static func _best_building_by_category(buildings: Dictionary, table: GoodCategoryTable) -> Dictionary:
	var found := {}
	if not bool(buildings.get("ok", false)):
		return found
	var groups: PackedInt32Array = buildings.get("group_type_ids", PackedInt32Array())
	var output: PackedInt64Array = buildings.get("last_output", PackedInt64Array())
	var offsets: PackedInt32Array = buildings.get("building_output_offsets", PackedInt32Array())
	var output_goods: PackedInt32Array = buildings.get("building_output_good_ids", PackedInt32Array())
	var good_ids: PackedStringArray = buildings.get("good_ids", PackedStringArray())
	var best_output := {}
	for i in range(groups.size()):
		var type_idx := int(groups[i])
		if type_idx < 0 or type_idx + 1 >= offsets.size():
			continue
		var begin := int(offsets[type_idx])
		var ending := int(offsets[type_idx + 1])
		var produced := float(output[i]) if i < output.size() else 0.0
		var seen := {}
		for cursor in range(begin, ending):
			if cursor < 0 or cursor >= output_goods.size():
				continue
			var good_idx := int(output_goods[cursor])
			if good_idx < 0 or good_idx >= good_ids.size():
				continue
			var cat_idx := table.category_index_for(String(good_ids[good_idx]))
			if cat_idx < 0 or not table.is_shown_in_board(cat_idx):
				continue
			var cat_id := String(table.category(cat_idx).get("id", ""))
			if cat_id.is_empty() or seen.has(cat_id):
				continue
			seen[cat_id] = true
			if produced >= float(best_output.get(cat_id, -1.0)):
				best_output[cat_id] = produced
				found[cat_id] = "building_%d_%d" % [type_idx, i]
	return found


static func market_has_activity(snapshot: Dictionary) -> bool:
	if not bool(snapshot.get("ok", false)):
		return false
	var good_ids: PackedStringArray = snapshot.get("good_ids", PackedStringArray())
	var stock: PackedInt64Array = snapshot.get("stock", PackedInt64Array())
	var demand: PackedInt64Array = snapshot.get("demand_ema", PackedInt64Array())
	var business: PackedInt64Array = snapshot.get("business_demand_ema", PackedInt64Array())
	var supply: PackedInt64Array = snapshot.get(
		"market_offered_supply_ema", snapshot.get("offered_supply_ema", PackedInt64Array()))
	for i in range(good_ids.size()):
		if (i < stock.size() and stock[i] > 0) \
				or (i < demand.size() and demand[i] > 0) \
				or (i < business.size() and business[i] > 0) \
				or (i < supply.size() and supply[i] > 0):
			return true
	return false


static func buildings_present(snapshot: Dictionary) -> bool:
	if not bool(snapshot.get("ok", false)):
		return false
	var groups: PackedInt32Array = snapshot.get("group_type_ids", PackedInt32Array())
	return not groups.is_empty()
