extends RefCounted
class_name TechnologySpecializationCompass

## 科技工作区的「领土禀赋匹配 + 专精滚雪球乘数」只读投影器：
## 1. 统计本国当前领土（及近岸邻格）中契合某项科技地形、地貌、气候或自然资源的地块集合；
## 2. 聚合全部已掌握科技（含已达成的时代晋升里程碑增益）的累计乘数，计算某项科技掌握前后的
##    滚雪球倍率（当前 ×A → 掌握后 ×B），供详情卡与「契合本国禀赋」筛选使用。
## 纯只读投影，不缓存或改写任何模拟权威对象。

const NetworkPresentation = preload("res://scripts/technology/technology_network_presentation.gd")
const ModifierPresentation = preload("res://scripts/modifier/modifier_catalog_presentation.gd")

const FLAG_RIVER := 1
const FLAG_COASTAL := 2
const RESOURCE_RESERVE_EPSILON := 0.01

var _definitions: Array = []
var _research_definition_count := 0
var _criteria_by_tech: Array[Dictionary] = []

var _map: MapData = null
var _territory_signature := ""
var _owned_land_cells := PackedInt32Array()
var _coastal_land_cells := PackedInt32Array()
var _river_land_cells := PackedInt32Array()
var _adjacent_water_cells := PackedInt32Array()
var _match_cache: Dictionary = {}

var _published := false
var _previews: Dictionary = {}
var _states_signature := 0
var _stat_add: Dictionary = {}
var _stat_mul: Dictionary = {}
var _stat_mult: Dictionary = {}
var _top_specs_cache: Array[Dictionary] = []


func set_catalog(definitions: Array, research_definition_count: int = -1) -> void:
	_definitions = definitions
	_research_definition_count = research_definition_count if research_definition_count >= 0 else definitions.size()
	_criteria_by_tech.clear()
	_criteria_by_tech.resize(_definitions.size())
	for i in range(_definitions.size()):
		_criteria_by_tech[i] = _extract_criteria(_definitions[i] as Dictionary)
	_match_cache.clear()
	_states_signature = 0


func has_territory() -> bool:
	return _map != null and not _owned_land_cells.is_empty()


func sync_territory(model: Dictionary) -> bool:
	var map_obj = model.get("map", null)
	var map_data: MapData = map_obj as MapData if map_obj is MapData else null
	var handle := int(model.get("country_handle", 0))
	if map_data == null or handle <= 0:
		var had_any := _map != null or not _owned_land_cells.is_empty()
		if had_any and model.get("available", true) == true and map_data == null:
			# 局部刷新（仅含 research 字典）可能不带 map 引用；保留上次已解析的领土快照。
			return false
		return false
	var generator = model.get("generator", null)
	var owners := CountryMapQuery.owner_map(generator, model, map_data)
	var slot := CountryMapQuery.slot_of_handle(handle)
	if slot < 0 or owners.is_empty():
		return false
	var owned_count := 0
	var xor_acc := 17
	for idx in range(owners.size()):
		if int(owners[idx]) == slot:
			owned_count += 1
			xor_acc = int(((xor_acc * 31) ^ idx) & 0x7fffffff)
	var sig := "%d:%d:%d:%d:%d" % [
		map_data.get_instance_id(), map_data.cell_index_revision, handle, owned_count, xor_acc]
	if sig == _territory_signature:
		return false
	_territory_signature = sig
	_map = map_data
	_rebuild_territory_sets(map_data, owners, slot)
	_match_cache.clear()
	return true


func sync_states(states: PackedInt32Array, previews: Variant = null) -> bool:
	var sig := hash([states, previews])
	if sig == _states_signature and not _stat_mult.is_empty():
		return false
	_states_signature = sig
	_stat_add.clear()
	_stat_mul.clear()
	_stat_mult.clear()
	_top_specs_cache.clear()
	_previews.clear()
	_published = previews is Dictionary
	if _published:
		for index in previews:
			if index < 0 or index >= mini(states.size(), _definitions.size()) or states[index] < 2:
				continue
			var rows: Dictionary = previews[index]
			_previews[_definitions[index].get("id", "")] = rows
			for stat in rows:
				if is_multiplier_stat(stat):
					_stat_mult[stat] = rows[stat][0]
		_build_top_specializations()
		return true
	# Standalone catalog fixtures have no published country.
	var limit := mini(states.size(), _definitions.size())
	for idx in range(limit):
		if int(states[idx]) < 5:
			continue
		var def: Dictionary = _definitions[idx]
		if _is_application(def):
			continue
		for term_val in def.get("modifier_terms", []):
			var term: Dictionary = term_val
			var stat := String(term.get("stat", ""))
			if not is_multiplier_stat(stat):
				continue
			_accumulate_term(stat, term, _stat_add, _stat_mul)
	for stat_key in _stat_add.keys():
		var s := String(stat_key)
		var add_v := float(_stat_add.get(s, 0.0))
		var mul_v := float(_stat_mul.get(s, 1.0))
		_stat_mult[s] = maxf(0.0, (1.0 + add_v) * mul_v)
	_build_top_specializations()
	return true


static func is_multiplier_stat(stat: String) -> bool:
	if stat.is_empty() or stat.ends_with("_bp") or stat.ends_with("_add"):
		return false
	if stat == "country.ideology.offer_choice_bonus" or stat == "country.ideology.opinion_factor_floor":
		return false
	return stat.ends_with("_factor") or stat.ends_with("_efficiency") or stat.ends_with("_rate")


static func is_inverse_good_stat(stat: String) -> bool:
	return stat.ends_with("input_factor") or stat.begins_with("country.input.") or stat.contains("loss_factor") or stat.contains("stress_factor") \
		or stat.contains("cost_factor") or stat.contains("time_factor") \
		or stat.contains("use_factor") or stat.contains("consumption_factor") \
		or stat.contains("death_factor") or stat.contains("casualty_factor") \
		or stat.contains("desertion_factor") or stat.contains("attrition_factor")


func current_multiplier(stat: String) -> float:
	return float(_stat_mult.get(stat, 1.0))


func projected_multiplier_for_tech(stat: String, definition: Dictionary, already_mastered: bool) -> float:
	var cur := current_multiplier(stat)
	if already_mastered:
		return cur
	var add_map := {stat: float(_stat_add.get(stat, 0.0))}
	var mul_map := {stat: float(_stat_mul.get(stat, 1.0))}
	for term_val in definition.get("modifier_terms", []):
		var term: Dictionary = term_val
		if String(term.get("stat", "")) == stat:
			_accumulate_term(stat, term, add_map, mul_map)
	return maxf(0.0, (1.0 + float(add_map[stat])) * float(mul_map[stat]))


func multiplier_lines(definition: Dictionary, state: int) -> Array:
	var items: Array = []
	var seen_stats := {}
	var mastered := state >= 5
	for term_val in definition.get("modifier_terms", []):
		var term: Dictionary = term_val
		var stat := String(term.get("stat", ""))
		if not is_multiplier_stat(stat) or seen_stats.has(stat):
			continue
		seen_stats[stat] = true
		var subject := NetworkPresentation.modifier_effect_subject(term)
		if subject.is_empty():
			continue
		if _published:
			var rows: Dictionary = _previews.get(definition.get("id", ""), {})
			if rows.has(stat):
				items.append(_preview_item(subject, stat, rows[stat], mastered))
			continue
		var cur := current_multiplier(stat)
		var after := projected_multiplier_for_tech(stat, definition, mastered)
		if not mastered and is_equal_approx(cur, after):
			continue
		var compound_note := _compound_sector_note(stat, after)
		var text := ""
		if mastered:
			text = "%s：当前累计 ×%.2f%s" % [subject, cur, compound_note]
		else:
			text = "%s：当前 ×%.2f → 掌握后 ×%.2f%s" % [subject, cur, after, compound_note]
		var inverse := is_inverse_good_stat(stat)
		var beneficial := (after < cur) if inverse else (after > cur or (mastered and cur > 1.0))
		items.append({
			"text": text,
			"icon": &"metric.technology",
			"accent": UITokens.DOSSIER_VERDIGRIS if beneficial else UITokens.CLIMATE,
		})
	return items


static func _preview_item(subject: String, stat: String, row: PackedFloat64Array, mastered: bool) -> Dictionary:
	var cur := row[0]
	var after := row[1]
	var limit := int(row[4])
	var lower := is_inverse_good_stat(stat)
	var clipped := limit == 2 and not mastered
	var color := UITokens.DOSSIER_VERDIGRIS if (after < cur if lower else after > cur) else UITokens.ARCHIVE_INK
	var text := subject + "：当前 ×%.2f" % cur
	var detail := "科技累计系数 ×%.2f" % row[2]
	if clipped:
		color = Color("727272")
		text += "（已达下限）" if lower else "（已达上限）"
	elif not mastered and cur != after:
		var digits := 2
		while digits < 8 and String.num(cur, digits) == String.num(after, digits):
			digits += 1
		text = "%s：当前 ×%.*f → 掌握后 ×%.*f" % [subject, digits, cur, digits, after]
		if limit == 1:
			text += "（部分生效）"
	if not mastered:
		detail += " → ×%.2f" % row[3]
	return {"text":text, "icon":&"metric.technology", "accent":color,
		"action":"点击展开或收起科技贡献", "contribution":detail}


func top_specializations(limit: int = 5) -> Array[Dictionary]:
	if limit <= 0 or _top_specs_cache.is_empty():
		return []
	return _top_specs_cache.slice(0, mini(limit, _top_specs_cache.size()))


func compass_summary_text(limit: int = 4) -> String:
	var top := top_specializations(limit)
	if top.is_empty():
		return ""
	var parts := PackedStringArray()
	for entry in top:
		parts.append("%s ×%.2f" % [String(entry.label), float(entry.mult)])
	return " · ".join(parts)


func territory_match(tech_index: int) -> Dictionary:
	if tech_index < 0 or tech_index >= _criteria_by_tech.size():
		return {"has_specialization": false, "territory_known": has_territory(), "count": 0,
			"total_owned": _owned_land_cells.size(), "cells": PackedInt32Array(),
			"focus_label": "", "resource_only": false}
	var criteria: Dictionary = _criteria_by_tech[tech_index]
	if not bool(criteria.get("has_specialization", false)):
		return {"has_specialization": false, "territory_known": has_territory(), "count": 0,
			"total_owned": _owned_land_cells.size(), "cells": PackedInt32Array(),
			"focus_label": "", "resource_only": false}
	if not has_territory():
		return {
			"has_specialization": true,
			"territory_known": false,
			"matched": false,
			"count": 0,
			"total_owned": 0,
			"cells": PackedInt32Array(),
			"focus_label": String(criteria.get("focus_label", "")),
			"resource_only": bool(criteria.get("resource_only", false)),
		}
	if _match_cache.has(tech_index):
		return _match_cache[tech_index]
	var cells := _evaluate_matching_cells(criteria)
	var focus_label := String(criteria.get("focus_label", "专长地形"))
	var result := {
		"has_specialization": true,
		"territory_known": true,
		"matched": not cells.is_empty(),
		"count": cells.size(),
		"total_owned": _owned_land_cells.size(),
		"cells": cells,
		"focus_label": focus_label,
		"resource_only": bool(criteria.get("resource_only", false)),
	}
	_match_cache[tech_index] = result
	return result


func matches_endowment_or_build(tech_index: int) -> bool:
	if tech_index < 0 or tech_index >= _definitions.size():
		return false
	var tm := territory_match(tech_index)
	if bool(tm.get("territory_known", false)) and bool(tm.get("has_specialization", false)):
		if int(tm.get("count", 0)) > 0:
			return true
		# 明确要求某类地形/资源但本国 0 格匹配时，即使其它词条有通用加成也不算契合禀赋。
		return false
	var def: Dictionary = _definitions[tech_index]
	for term_val in def.get("modifier_terms", []):
		var stat := String((term_val as Dictionary).get("stat", ""))
		if is_multiplier_stat(stat) and absf(current_multiplier(stat) - 1.0) >= 0.015:
			return true
	return false


static func _accumulate_term(stat: String, term: Dictionary, add_map: Dictionary, mul_map: Dictionary) -> void:
	if not add_map.has(stat):
		add_map[stat] = 0.0
	if not mul_map.has(stat):
		mul_map[stat] = 1.0
	var op := int(term.get("operation", 0))
	var val := float(term.get("value", 0.0))
	if not is_finite(val):
		return
	match op:
		0: add_map[stat] = float(add_map[stat]) + val
		1: add_map[stat] = float(add_map[stat]) - val
		2: mul_map[stat] = float(mul_map[stat]) * val
		3:
			if not is_zero_approx(val):
				mul_map[stat] = float(mul_map[stat]) / val


func _compound_sector_note(stat: String, after_mult: float) -> String:
	var sector := ""
	var parts := stat.split(".")
	if parts.size() == 5 and parts[0] == "country" and parts[1] == "output" \
			and (parts[2] == "terrain" or parts[2] == "landform"):
		sector = parts[4].trim_suffix("_factor")
	if sector.is_empty():
		return ""
	var sector_stat := "country.output.%s_factor" % sector
	var sector_mult := current_multiplier(sector_stat)
	var eco_mult := current_multiplier("country.economy_output_factor")
	var base_stack := sector_mult * eco_mult
	if absf(base_stack - 1.0) < 0.01:
		return ""
	var sector_cn := String(ModifierPresentation.SECTOR_DISPLAY_NAMES.get(sector, "部门"))
	return "（叠%s乘数后 ×%.2f）" % [sector_cn, after_mult * base_stack]


func _build_top_specializations() -> void:
	var rows: Array[Dictionary] = []
	for stat_key in _stat_mult.keys():
		var stat := String(stat_key)
		var mult := float(_stat_mult[stat])
		if absf(mult - 1.0) < 0.01:
			continue
		var inverse := is_inverse_good_stat(stat)
		if (not inverse and mult < 1.0) or (inverse and mult > 1.0):
			continue
		var label := NetworkPresentation.modifier_effect_subject({"stat": stat})
		if label.is_empty():
			continue
		var magnitude := (1.0 / maxf(0.05, mult)) if inverse else mult
		rows.append({
			"stat": stat,
			"label": label,
			"mult": mult,
			"magnitude": magnitude,
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a.magnitude), float(b.magnitude)):
			return float(a.magnitude) > float(b.magnitude)
		return String(a.stat) < String(b.stat))
	_top_specs_cache = rows


func _rebuild_territory_sets(map_data: MapData, owners: PackedInt32Array, slot: int) -> void:
	_owned_land_cells = PackedInt32Array()
	_coastal_land_cells = PackedInt32Array()
	_river_land_cells = PackedInt32Array()
	_adjacent_water_cells = PackedInt32Array()
	var water_seen := {}
	var has_lf := not map_data.landform_arr.is_empty()
	var has_water_arr := not map_data.is_water_arr.is_empty()
	var has_rivers := not map_data.has_river_arr.is_empty()
	var neighbors := map_data._neighbor_indices
	for idx in range(owners.size()):
		if int(owners[idx]) != slot:
			continue
		var cell_is_water := (idx < map_data.is_water_arr.size() and int(map_data.is_water_arr[idx]) != 0) \
			if has_water_arr else (has_lf and idx < map_data.landform_arr.size() \
				and LandformType.is_water(int(map_data.landform_arr[idx])))
		if cell_is_water:
			if not water_seen.has(idx):
				water_seen[idx] = true
				_adjacent_water_cells.append(idx)
			continue
		_owned_land_cells.append(idx)
		var near_ocean := false
		var near_lake := false
		var base := idx * 6
		if base + 5 < neighbors.size():
			for d in range(6):
				var n_idx := int(neighbors[base + d])
				if n_idx < 0:
					continue
				var n_lf := int(map_data.landform_arr[n_idx]) \
					if has_lf and n_idx < map_data.landform_arr.size() else -1
				var n_water := (n_idx < map_data.is_water_arr.size() and int(map_data.is_water_arr[n_idx]) != 0) \
					if has_water_arr else (n_lf >= 0 and LandformType.is_water(n_lf))
				if n_water:
					if n_lf == LandformType.LF.LAKE:
						near_lake = true
					else:
						near_ocean = true
					if not water_seen.has(n_idx):
						water_seen[n_idx] = true
						_adjacent_water_cells.append(n_idx)
		if near_ocean:
			_coastal_land_cells.append(idx)
		var on_river := (has_rivers and idx < map_data.has_river_arr.size() and int(map_data.has_river_arr[idx]) != 0) \
			or near_lake
		if on_river:
			_river_land_cells.append(idx)


static func _extract_criteria(definition: Dictionary) -> Dictionary:
	var terrains := PackedInt32Array()
	var landforms := PackedInt32Array()
	var resources := PackedStringArray()
	var climates := PackedStringArray()
	var tile_flags := 0
	var labels := PackedStringArray()

	for eff_val in definition.get("content_effects", []):
		var eff: Dictionary = eff_val
		var kind := String(eff.get("kind", ""))
		var sid := String(eff.get("id", "")).strip_edges()
		if sid.is_empty():
			continue
		match kind:
			"terrain":
				_add_terrain(sid, terrains, labels)
			"landform":
				_add_landform(sid, landforms, labels)
			"resource":
				_add_resource(sid, NetworkPresentation.content_effect_name(eff), resources, labels)
			"climate":
				_add_climate(sid, climates, labels)
			"tile":
				tile_flags = _add_tile_flag(sid, tile_flags, labels)
			"runtime":
				if sid == "water.river_transport":
					tile_flags |= FLAG_RIVER
					_append_unique_str(labels, "河湖水系")
				elif sid.begins_with("water.") or sid == "military.coastal_transport":
					tile_flags |= FLAG_COASTAL
					_append_unique_str(labels, "沿海港口")

	for term_val in definition.get("modifier_terms", []):
		var stat := String((term_val as Dictionary).get("stat", ""))
		var parts := stat.split(".")
		if parts.size() == 5 and parts[0] == "country" and parts[1] == "output":
			if parts[2] == "terrain":
				_add_terrain(parts[3], terrains, labels)
			elif parts[2] == "landform":
				_add_landform(parts[3], landforms, labels)
		elif parts.size() == 4 and parts[0] == "country" and parts[1] == "resource":
			_add_resource(parts[2], ModifierPresentation.display_name_of(&"resource", parts[2]), resources, labels)
		elif parts.size() == 5 and parts[0] == "country" and parts[1] == "climate" and parts[2] == "profile":
			if parts[3] != "controlled_environment":
				_add_climate(parts[3], climates, labels)

	for r_val in definition.get("required_resource_ids", []):
		var rid := _id_of(r_val)
		if not rid.is_empty():
			_add_resource(rid, ModifierPresentation.display_name_of(&"resource", rid), resources, labels)
	for t_val in definition.get("required_terrain_ids", []):
		var tid := _id_of(t_val)
		if not tid.is_empty():
			_add_terrain(tid, terrains, labels)
	for l_val in definition.get("required_landform_ids", []):
		var lid := _id_of(l_val)
		if not lid.is_empty():
			_add_landform(lid, landforms, labels)
	for tile_val in definition.get("required_tile_condition_ids", []):
		var cid := _id_of(tile_val)
		if not cid.is_empty():
			tile_flags = _add_tile_flag(cid, tile_flags, labels)

	var has_spec := not terrains.is_empty() or not landforms.is_empty() \
		or not resources.is_empty() or not climates.is_empty() or tile_flags != 0
	var shown_labels := labels.slice(0, mini(2, labels.size()))
	var focus_txt := " / ".join(shown_labels)
	if labels.size() > 2:
		focus_txt += " 等"
	return {
		"has_specialization": has_spec,
		"terrains": terrains,
		"landforms": landforms,
		"resources": resources,
		"climates": climates,
		"tile_flags": tile_flags,
		"focus_label": focus_txt,
		"resource_only": not resources.is_empty() and terrains.is_empty() \
			and landforms.is_empty() and climates.is_empty() and tile_flags == 0,
	}


func _evaluate_matching_cells(criteria: Dictionary) -> PackedInt32Array:
	var hits := PackedInt32Array()
	if _map == null:
		return hits
	var seen := {}
	var terrains: PackedInt32Array = criteria.get("terrains", PackedInt32Array())
	var landforms: PackedInt32Array = criteria.get("landforms", PackedInt32Array())
	var resources: PackedStringArray = criteria.get("resources", PackedStringArray())
	var climates: PackedStringArray = criteria.get("climates", PackedStringArray())
	var tile_flags := int(criteria.get("tile_flags", 0))

	if (tile_flags & FLAG_RIVER) != 0:
		for c in _river_land_cells:
			_mark_hit(c, seen, hits)
	if (tile_flags & FLAG_COASTAL) != 0:
		for c in _coastal_land_cells:
			_mark_hit(c, seen, hits)

	for res_id in resources:
		var arr_val = _map.get("res_%s_reserve_arr" % String(res_id))
		if not (arr_val is PackedFloat32Array):
			continue
		var arr: PackedFloat32Array = arr_val
		if String(res_id) == "marine_fish":
			for wc in _adjacent_water_cells:
				if wc < arr.size() and float(arr[wc]) > RESOURCE_RESERVE_EPSILON:
					_mark_hit(wc, seen, hits)
		for lc in _owned_land_cells:
			if lc < arr.size() and float(arr[lc]) > RESOURCE_RESERVE_EPSILON:
				_mark_hit(lc, seen, hits)

	if not terrains.is_empty() or not landforms.is_empty() or not climates.is_empty():
		var t_arr := _map.terrain_arr
		var lf_arr := _map.landform_arr
		for lc in _owned_land_cells:
			if seen.has(lc):
				continue
			var tv := int(t_arr[lc]) if lc < t_arr.size() else -1
			var lfv := int(lf_arr[lc]) if lc < lf_arr.size() else -1
			if terrains.has(tv) or landforms.has(lfv) or _matches_climate_profiles(lc, tv, lfv, climates):
				_mark_hit(lc, seen, hits)
	return hits


func _matches_climate_profiles(cell_idx: int, terrain_v: int, landform_v: int, profiles: PackedStringArray) -> bool:
	for p in profiles:
		match String(p):
			"dryland_crop":
				if _cell_has_resource(cell_idx, "arable_land"):
					return true
			"paddy_crop":
				if _cell_has_resource(cell_idx, "paddy_land"):
					return true
			"plantation_crop":
				if _cell_has_resource(cell_idx, "plantation_land"):
					return true
			"pasture_livestock":
				if _cell_has_resource(cell_idx, "pasture"):
					return true
			"highland_crop":
				if landform_v in [LandformType.LF.HILL, LandformType.LF.MOUNTAIN,
						LandformType.LF.PEAK, LandformType.LF.PLATEAU]:
					return true
			"polar_crop":
				if terrain_v in [TerrainType.TERRAIN.TUNDRA, TerrainType.TERRAIN.SNOW,
						TerrainType.TERRAIN.TAIGA, TerrainType.TERRAIN.GLACIER]:
					return true
			"xeric_crop":
				if terrain_v in [TerrainType.TERRAIN.DESERT, TerrainType.TERRAIN.COLD_DESERT,
						TerrainType.TERRAIN.STEPPE, TerrainType.TERRAIN.BADLANDS,
						TerrainType.TERRAIN.SALT_FLAT, TerrainType.TERRAIN.SHRUBLAND,
						TerrainType.TERRAIN.OASIS]:
					return true
	return false


func _cell_has_resource(cell_idx: int, res_id: String) -> bool:
	if _map == null:
		return false
	var arr_val = _map.get("res_%s_reserve_arr" % res_id)
	if arr_val is PackedFloat32Array:
		var arr: PackedFloat32Array = arr_val
		return cell_idx >= 0 and cell_idx < arr.size() and float(arr[cell_idx]) > RESOURCE_RESERVE_EPSILON
	return false


static func _mark_hit(cell_idx: int, seen: Dictionary, out: PackedInt32Array) -> void:
	if cell_idx >= 0 and not seen.has(cell_idx):
		seen[cell_idx] = true
		out.append(cell_idx)


static func _add_terrain(sid: String, out: PackedInt32Array, labels: PackedStringArray) -> void:
	var key := sid.trim_prefix("terrain.").to_upper()
	var val := int(TerrainType.TERRAIN.get(key, -1))
	if val >= 0:
		if not out.has(val):
			out.append(val)
		_append_unique_str(labels, TerrainType.terrain_name_cn(val))


static func _add_landform(sid: String, out: PackedInt32Array, labels: PackedStringArray) -> void:
	var key := sid.trim_prefix("landform.").to_upper()
	var val := int(LandformType.LF.get(key, -1))
	if val >= 0:
		if not out.has(val):
			out.append(val)
		_append_unique_str(labels, LandformType.name_cn(val))


static func _add_resource(sid: String, disp: String, out: PackedStringArray, labels: PackedStringArray) -> void:
	var clean := sid.trim_prefix("resource.")
	if clean.is_empty():
		return
	_append_unique_str(out, clean)
	_append_unique_str(labels, disp if not disp.is_empty() else clean)


static func _add_climate(sid: String, out: PackedStringArray, labels: PackedStringArray) -> void:
	var clean := sid.trim_prefix("climate.")
	if clean.is_empty():
		return
	_append_unique_str(out, clean)
	var nm := String(ModifierPresentation.PRODUCTION_CLIMATE_PROFILE_DISPLAY_NAMES.get(
		clean, NetworkPresentation.EXTRA_CLIMATE_PROFILE_NAMES.get(clean, clean)))
	_append_unique_str(labels, nm)


static func _add_tile_flag(sid: String, flags: int, labels: PackedStringArray) -> int:
	var clean := sid.trim_prefix("tile.")
	if clean.contains("river") or clean.contains("freshwater") or clean.contains("lake"):
		_append_unique_str(labels, "河湖水系")
		return flags | FLAG_RIVER
	if clean.contains("coast") or clean.contains("sea") or clean.contains("ocean"):
		_append_unique_str(labels, "沿海港口")
		return flags | FLAG_COASTAL
	return flags


static func _append_unique_str(arr: PackedStringArray, val: String) -> void:
	if not val.is_empty() and not arr.has(val):
		arr.append(val)


static func _id_of(val) -> String:
	if val is Dictionary:
		return String((val as Dictionary).get("id", "")).strip_edges()
	return String(val).strip_edges()


static func _is_application(definition: Dictionary) -> bool:
	return bool(definition.get("is_application", false)) \
		or String(definition.get("anchor_kind", "")) == "application" \
		or String(definition.get("id", "")).begins_with("app.")
