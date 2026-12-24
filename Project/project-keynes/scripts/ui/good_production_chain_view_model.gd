class_name GoodProductionChainViewModel
extends RefCounted

## 物资产业链图谱视图模型（纯只读投影）。
## 只从已编译经济目录与已发布快照组装单层焦点图谱数据：
##   上游原料 / 自然资源 -> 产出建筑（按科技解锁与升级阶梯排列）-> 聚焦物资 -> 下游去向。

const ChainIndex = preload("res://scripts/ui/good_production_chain_index.gd")
const PlacementCatalog = preload("res://scripts/economy/building_placement_catalog.gd")

const GOODS_SCALE := 1000.0
const Q16_ONE := 65536
const DIRECT_DOWNSTREAM_LIMIT := 6

const SECTOR_IDS := [
	"agriculture", "extractive", "manufacturing", "energy", "knowledge", "military",
]
const SECTOR_LABELS := {
	"agriculture": "农业",
	"extractive": "采掘",
	"manufacturing": "制造",
	"energy": "能源",
	"knowledge": "知识",
	"military": "军事",
}
const SECTOR_ICONS := {
	"agriculture": &"economy.building.farm",
	"extractive": &"economy.building.mine",
	"manufacturing": &"economy.building.factory",
	"energy": &"economy.building.power",
	"knowledge": &"economy.building.science",
	"military": &"military.building.barracks",
}

var _catalog: Dictionary = {}
var _good_ids := PackedStringArray()
var _good_index_by_id: Dictionary = {}
var _good_names: Dictionary = {}
var _good_groups: Dictionary = {}
var _building_ids := PackedStringArray()
var _building_names: Dictionary = {}
var _resource_names: Dictionary = {}
var _need_names: Dictionary = {}
var _tech_names: Dictionary = {}

var _producers_by_good: Dictionary = {}
var _consumers_by_good: Dictionary = {}
var _construction_by_good: Dictionary = {}
var _maintenance_by_good: Dictionary = {}
var _needs_by_good: Dictionary = {}
var _building_input_set: Dictionary = {}

var _has_unlock_filter := false
var _building_unlocked: PackedByteArray = PackedByteArray()
var _completed_techs: Dictionary = {}
var _built_counts_by_type: Dictionary = {}
var _market_context_by_good: Dictionary = {}
var _has_owned_selected_cell := false
var _treasury_construction_allowed := false


func configure_from_catalog(
		catalog: Dictionary,
		display_overrides: Dictionary = {},
		runtime_state: Dictionary = {}
) -> void:
	_catalog = catalog
	_good_ids = catalog.get("good_ids", PackedStringArray())
	_building_ids = catalog.get("building_type_ids", PackedStringArray())
	_good_index_by_id.clear()
	for i in range(_good_ids.size()):
		_good_index_by_id[String(_good_ids[i])] = i

	var names := ChainIndex.load_display_names(catalog, display_overrides)
	_good_names = names.goods
	_good_groups = names.groups
	_resource_names = names.resources
	_tech_names = names.techs
	_building_names = names.buildings
	_need_names = names.needs

	var adj := ChainIndex.build_adjacency(catalog)
	_producers_by_good = adj.producers_by_good
	_consumers_by_good = adj.consumers_by_good
	_construction_by_good = adj.construction_by_good
	_maintenance_by_good = adj.maintenance_by_good
	_needs_by_good = adj.needs_by_good
	_building_input_set = adj.building_input_set
	apply_runtime_state(runtime_state)


func configure_from_facades(
		economy_facade,
		country_facade,
		player_country_handle: int = 0,
		selected_cell: int = -1,
		dossier_vm = null
) -> bool:
	if economy_facade == null or not economy_facade.has_method("native_catalog"):
		return false
	var catalog: Dictionary = economy_facade.native_catalog()
	if catalog.is_empty():
		return false

	var display_overrides := {"goods": {}, "buildings": {}, "needs": {}}
	var good_ids: PackedStringArray = catalog.get("good_ids", PackedStringArray())
	if economy_facade.has_method("good_display_name"):
		for i in range(good_ids.size()):
			display_overrides.goods[String(good_ids[i])] = String(economy_facade.good_display_name(i))
	var b_ids: PackedStringArray = catalog.get("building_type_ids", PackedStringArray())
	if economy_facade.has_method("building_display_name"):
		for i in range(b_ids.size()):
			display_overrides.buildings[i] = String(economy_facade.building_display_name(i))
	if economy_facade.has_method("need_display_name"):
		for raw_need in catalog.get("need_ids", PackedStringArray()):
			var nid := String(raw_need)
			display_overrides.needs[nid] = String(economy_facade.need_display_name(nid))

	var runtime_state := ChainIndex.collect_runtime_state(
		catalog, economy_facade, country_facade, player_country_handle, selected_cell, dossier_vm)
	configure_from_catalog(catalog, display_overrides, runtime_state)
	return true


func apply_runtime_state(runtime_state: Dictionary) -> void:
	_has_unlock_filter = bool(runtime_state.get("has_unlock_filter", false))
	_building_unlocked = runtime_state.get("building_unlocked", PackedByteArray())
	_completed_techs = runtime_state.get("completed_techs", {})
	_built_counts_by_type = runtime_state.get("built_counts_by_type", {})
	_market_context_by_good = runtime_state.get("market_context_by_good", {})
	_has_owned_selected_cell = bool(runtime_state.get("has_owned_selected_cell", false))
	_treasury_construction_allowed = bool(runtime_state.get("treasury_construction_allowed", false))


func has_good(good_id: String) -> bool:
	return _good_index_by_id.has(good_id)


func good_display_name(good_id: String) -> String:
	return String(_good_names.get(good_id, good_id))


func build_chain_model(
		good_id: String,
		include_locked: bool = false,
		good_context: Dictionary = {}
) -> Dictionary:
	var normalized := good_id.strip_edges()
	if not _good_index_by_id.has(normalized):
		return {"ok": false, "reason": "未找到该物资的产业链目录。"}
	var good_idx := int(_good_index_by_id[normalized])
	var good_info := _build_good_card(normalized, good_context)

	var unlocked_producers: Array[Dictionary] = []
	var locked_producers: Array[Dictionary] = []
	for raw_type in _producers_by_good.get(good_idx, []):
		var entry := _build_producer_entry(int(raw_type), good_idx)
		if bool(entry.unlocked):
			unlocked_producers.append(entry)
		else:
			locked_producers.append(entry)

	_sort_producers(unlocked_producers)
	_sort_producers(locked_producers)

	var visible_producers: Array[Dictionary] = []
	visible_producers.append_array(unlocked_producers)
	if include_locked:
		visible_producers.append_array(locked_producers)

	var visible_inputs := _collect_visible_inputs(visible_producers)
	var downstream := _build_downstream(good_idx, include_locked)

	var locked_hints: Array[String] = []
	for entry in locked_producers:
		if locked_hints.size() >= 4:
			break
		var bname := String(entry.get("name", ""))
		var tlabel := String(entry.get("tech_label", ""))
		if not bname.is_empty():
			locked_hints.append("%s（%s）" % [bname, tlabel] if not tlabel.is_empty() else bname)

	return {
		"ok": true,
		"good": good_info,
		"include_locked": include_locked,
		"unlocked_producer_count": unlocked_producers.size(),
		"locked_producer_count": locked_producers.size(),
		"locked_producer_hints": locked_hints,
		"total_producer_count": unlocked_producers.size() + locked_producers.size(),
		"producers": visible_producers,
		"inputs": visible_inputs,
		"downstream_mode": String(downstream.mode),
		"downstream_direct": downstream.direct,
		"downstream_groups": downstream.groups,
		"downstream_visible_count": int(downstream.visible_count),
		"downstream_locked_hidden": int(downstream.locked_hidden),
		"construction_usage": downstream.construction,
		"maintenance_usage": downstream.maintenance,
		"consumer_needs": downstream.needs,
		"can_open_construction": _has_owned_selected_cell and _treasury_construction_allowed,
	}


func _is_building_unlocked(type_id: int) -> bool:
	if not _has_unlock_filter:
		return true
	if type_id >= 0 and type_id < _building_unlocked.size():
		return int(_building_unlocked[type_id]) != 0
	return true


## 物资是否已解锁：至少有一座已解锁建筑能够产出它。自然采集源不是物资，不走这条。
func _is_good_unlocked(good_id: String) -> bool:
	if not _has_unlock_filter or good_id.is_empty() or not _good_index_by_id.has(good_id):
		return true
	var good_idx := int(_good_index_by_id[good_id])
	for raw_type in _producers_by_good.get(good_idx, []):
		if _is_building_unlocked(int(raw_type)):
			return true
	return false


func _build_good_card(good_id: String, context: Dictionary) -> Dictionary:
	var status_text := String(context.get("status_text", "")).strip_edges()
	var status_tone := String(context.get("status_tone", "neutral"))
	if status_text.is_empty() and _market_context_by_good.has(good_id):
		var mk: Dictionary = _market_context_by_good[good_id]
		status_text = String(mk.get("status_text", ""))
		status_tone = String(mk.get("status_tone", "neutral"))
	return {
		"id": good_id,
		"name": good_display_name(good_id),
		"group": String(_good_groups.get(good_id, "")),
		"icon": IconCatalog.good_semantic(good_id),
		"status_text": status_text,
		"status_tone": status_tone,
	}


func _build_producer_entry(type_id: int, target_good_idx: int) -> Dictionary:
	var stable_id := String(_building_ids[type_id])
	var unlocked := _is_building_unlocked(type_id)
	var sectors: PackedInt32Array = _catalog.get("building_economic_sectors", PackedInt32Array())
	var sector_idx := int(sectors[type_id]) if type_id < sectors.size() else -1
	var sector_id := String(SECTOR_IDS[sector_idx]) if sector_idx >= 0 and sector_idx < SECTOR_IDS.size() else "manufacturing"
	var kinds: PackedInt32Array = _catalog.get("building_kinds", PackedInt32Array())
	var kind_val := int(kinds[type_id]) if type_id < kinds.size() else 1
	var maturities: PackedStringArray = _catalog.get("building_maturity_display_names", PackedStringArray())
	var maturity := String(maturities[type_id]) if type_id < maturities.size() else ""
	var steps: PackedInt32Array = _catalog.get("building_progression_steps", PackedInt32Array())
	var step := int(steps[type_id]) if type_id < steps.size() else 0
	var out_qty := _output_quantity_for(type_id, target_good_idx)
	var out_good_id := String(_good_ids[target_good_idx]) if target_good_idx >= 0 and target_good_idx < _good_ids.size() else ""

	return {
		"type_id": type_id,
		"stable_id": stable_id,
		"name": String(_building_names.get(type_id, stable_id)),
		"icon": _building_icon(type_id, out_good_id, kind_val, sector_id),
		"sector_id": sector_id,
		"sector_label": String(SECTOR_LABELS.get(sector_id, "制造")),
		"kind": kind_val,
		"unlocked": unlocked,
		"built_count": int(_built_counts_by_type.get(type_id, 0)),
		"maturity": maturity,
		"progression_step": step,
		"output_qty_text": "%s/日" % _format_goods_qty(out_qty) if out_qty > 0 else "",
		"tech_label": _locked_tech_label(type_id) if not unlocked else "",
		"predecessor_ids": _predecessor_stable_ids(type_id),
		"inputs": _build_building_inputs(type_id, target_good_idx),
		"can_jump_industry": true,
	}


func _output_quantity_for(type_id: int, good_idx: int) -> int:
	var off: PackedInt32Array = _catalog.get("building_output_offsets", PackedInt32Array())
	var ids: PackedInt32Array = _catalog.get("building_output_good_ids", PackedInt32Array())
	var qtys: PackedInt64Array = _catalog.get("building_output_quantities", PackedInt64Array())
	if type_id + 1 >= off.size():
		return 0
	var total := 0
	for edge in range(int(off[type_id]), mini(int(off[type_id + 1]), mini(ids.size(), qtys.size()))):
		if int(ids[edge]) == good_idx:
			total += int(qtys[edge])
	return total


func _locked_tech_label(type_id: int) -> String:
	var missing := PackedStringArray()
	_collect_missing_techs(type_id,
		_catalog.get("building_technology_tag_offsets", PackedInt32Array()),
		_catalog.get("building_technology_tags", PackedStringArray()), missing)
	_collect_missing_techs(type_id,
		_catalog.get("building_required_technology_tag_offsets", PackedInt32Array()),
		_catalog.get("building_required_technology_tags", PackedStringArray()), missing)
	if missing.is_empty():
		return "待科技解锁"
	return "需科技：%s" % "、".join(missing.slice(0, 2))


func _collect_missing_techs(
		type_id: int,
		offsets: PackedInt32Array,
		tags: PackedStringArray,
		out: PackedStringArray
) -> void:
	if type_id + 1 >= offsets.size():
		return
	for edge in range(int(offsets[type_id]), mini(int(offsets[type_id + 1]), tags.size())):
		var tid := String(tags[edge]).strip_edges()
		if not tid.begins_with("tech."):
			continue
		if _has_unlock_filter and not _completed_techs.is_empty() and bool(_completed_techs.get(tid, false)):
			continue
		var tname := String(_tech_names.get(tid, tid))
		if not out.has(tname):
			out.append(tname)


func _predecessor_stable_ids(type_id: int) -> PackedStringArray:
	var out := PackedStringArray()
	var off: PackedInt32Array = _catalog.get("building_progression_predecessor_offsets", PackedInt32Array())
	var indices: PackedInt32Array = _catalog.get("building_progression_predecessor_indices", PackedInt32Array())
	if type_id + 1 >= off.size():
		return out
	for edge in range(int(off[type_id]), mini(int(off[type_id + 1]), indices.size())):
		var pred_idx := int(indices[edge])
		if pred_idx >= 0 and pred_idx < _building_ids.size():
			out.append(String(_building_ids[pred_idx]))
	return out


func _build_building_inputs(type_id: int, target_good_idx: int) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var res_off: PackedInt32Array = _catalog.get("building_resource_offsets", PackedInt32Array())
	var prod_res_ids: PackedInt32Array = _catalog.get("building_production_resource_ids", PackedInt32Array())
	var prod_res_qtys: PackedInt64Array = _catalog.get("building_production_resource_quantities", PackedInt64Array())
	var res_table: PackedStringArray = _catalog.get("building_resource_ids", PackedStringArray())
	if type_id + 1 < res_off.size():
		for edge in range(int(res_off[type_id]), mini(int(res_off[type_id + 1]), prod_res_ids.size())):
			var res_idx := int(prod_res_ids[edge])
			if res_idx < 0 or res_idx >= res_table.size():
				continue
			var res_id := String(res_table[res_idx])
			var qty := int(prod_res_qtys[edge]) if edge < prod_res_qtys.size() else 0
			rows.append({
				"key": "res:" + res_id,
				"kind": "resource",
				"good_id": "",
				"resource_id": res_id,
				"name": String(_resource_names.get(res_id, res_id)),
				"icon": IconCatalog.resource_semantic(res_id),
				"qty_text": "%s/日" % _format_goods_qty(qty) if qty > 0 else "地块采集",
				"required": true,
				"substitution_text": "自然储量",
				"cycle": false,
				"clickable": false,
			})

	var in_off: PackedInt32Array = _catalog.get("building_input_offsets", PackedInt32Array())
	var in_goods: PackedInt32Array = _catalog.get("building_input_good_ids", PackedInt32Array())
	var in_qtys: PackedInt64Array = _catalog.get("building_input_quantities", PackedInt64Array())
	var in_req: PackedInt32Array = _catalog.get("building_input_required_q16", PackedInt32Array())
	var in_bonus: PackedInt32Array = _catalog.get("building_input_bonus_q16", PackedInt32Array())
	var cand_off: PackedInt32Array = _catalog.get("building_input_candidate_offsets", PackedInt32Array())
	var cand_goods: PackedInt32Array = _catalog.get("building_input_candidate_good_ids", PackedInt32Array())
	if type_id + 1 < in_off.size():
		var begin_edge := int(in_off[type_id])
		var end_edge := mini(int(in_off[type_id + 1]), in_goods.size())
		var soft_weight_sum := 0
		for edge in range(begin_edge, end_edge):
			var r_v := clampi(int(in_req[edge]) if edge < in_req.size() else Q16_ONE, 0, Q16_ONE)
			var b_v := int(in_bonus[edge]) if edge < in_bonus.size() else 0
			if r_v > 0 and r_v < Q16_ONE and b_v <= 0:
				soft_weight_sum += r_v
		for edge in range(begin_edge, end_edge):
			var g_idx := int(in_goods[edge])
			if g_idx < 0 or g_idx >= _good_ids.size():
				continue
			var gid := String(_good_ids[g_idx])
			var qty := int(in_qtys[edge]) if edge < in_qtys.size() else 0
			var req_q16 := int(in_req[edge]) if edge < in_req.size() else Q16_ONE
			var explicit_bonus := int(in_bonus[edge]) if edge < in_bonus.size() else 0
			var eff_bonus := PlacementCatalog.soft_input_marginal_bonus_q16(req_q16, explicit_bonus, soft_weight_sum)
			var bonus_text := "+%d%%" % int(round(float(eff_bonus) * 100.0 / float(Q16_ONE))) \
				if eff_bonus > 0 else ""
			var substitutes := _substitution_entries(edge, g_idx, cand_off, cand_goods)
			rows.append({
				"key": "good:" + gid,
				"kind": "good",
				"good_id": gid,
				"resource_id": "",
				"name": good_display_name(gid),
				"icon": IconCatalog.good_semantic(gid),
				"qty_text": "%s/日" % _format_goods_qty(qty) if qty > 0 else "",
				"required": req_q16 <= 0 or req_q16 >= Q16_ONE,
				"bonus_q16": eff_bonus,
				"bonus_text": bonus_text,
				"substitutes": substitutes,
				"substitution_text": _format_substitution(substitutes),
				"cycle": _is_mutual_dependency(g_idx, target_good_idx),
				"clickable": true,
			})
	return rows


func _substitution_entries(
		edge: int,
		primary_good_idx: int,
		cand_off: PackedInt32Array,
		cand_goods: PackedInt32Array
) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if edge + 1 >= cand_off.size():
		return entries
	var seen := {}
	for idx in range(int(cand_off[edge]), mini(int(cand_off[edge + 1]), cand_goods.size())):
		var g := int(cand_goods[idx])
		if g == primary_good_idx or g < 0 or g >= _good_ids.size():
			continue
		var alt_id := String(_good_ids[g])
		if alt_id.is_empty() or seen.has(alt_id) or not _is_good_unlocked(alt_id):
			continue
		seen[alt_id] = true
		entries.append({"good_id": alt_id, "name": good_display_name(alt_id)})
	return entries


func _format_substitution(entries: Array[Dictionary]) -> String:
	if entries.is_empty():
		return ""
	var alts := PackedStringArray()
	for entry in entries:
		alts.append(String(entry.get("name", "")))
	if alts.size() <= 2:
		return "可替：%s" % "、".join(alts)
	return "可替：%s 等%d种" % ["、".join(alts.slice(0, 2)), alts.size()]


func _merge_substitutes(left: Array, right: Array) -> Array[Dictionary]:
	var merged: Array[Dictionary] = []
	var seen := {}
	for source in [left, right]:
		for raw in source:
			if not (raw is Dictionary):
				continue
			var alt_id := String((raw as Dictionary).get("good_id", ""))
			if alt_id.is_empty() or seen.has(alt_id):
				continue
			seen[alt_id] = true
			merged.append({
				"good_id": alt_id,
				"name": String((raw as Dictionary).get("name", alt_id)),
			})
	return merged


func _is_mutual_dependency(input_good_idx: int, target_good_idx: int) -> bool:
	if input_good_idx == target_good_idx:
		return true
	for raw_t in _producers_by_good.get(input_good_idx, []):
		var in_set: Dictionary = _building_input_set.get(int(raw_t), {})
		if in_set.has(target_good_idx):
			return true
	return false


func _collect_visible_inputs(producers: Array[Dictionary]) -> Array[Dictionary]:
	var by_key := {}
	var ordered: Array[Dictionary] = []
	for p in producers:
		var producer_unlocked := bool(p.get("unlocked", true))
		for raw_inp in p.get("inputs", []):
			var inp: Dictionary = raw_inp
			var key := String(inp.get("key", ""))
			if key.is_empty():
				continue
			if producer_unlocked and String(inp.get("kind", "")) == "good" \
					and not _is_good_unlocked(String(inp.get("good_id", ""))):
				continue
			if not by_key.has(key):
				var copy := inp.duplicate(true)
				by_key[key] = copy
				ordered.append(copy)
			else:
				var existing: Dictionary = by_key[key]
				if bool(inp.get("required", false)):
					existing["required"] = true
				if bool(inp.get("cycle", false)):
					existing["cycle"] = true
				var cand_bonus := int(inp.get("bonus_q16", 0))
				if cand_bonus > int(existing.get("bonus_q16", 0)):
					existing["bonus_q16"] = cand_bonus
					existing["bonus_text"] = String(inp.get("bonus_text", ""))
				var merged := _merge_substitutes(existing.get("substitutes", []), inp.get("substitutes", []))
				existing["substitutes"] = merged
				if not merged.is_empty():
					existing["substitution_text"] = _format_substitution(merged)
				elif String(existing.get("substitution_text", "")).is_empty():
					existing["substitution_text"] = String(inp.get("substitution_text", ""))
	return ordered


func _build_downstream(good_idx: int, include_locked: bool) -> Dictionary:
	var sectors: PackedInt32Array = _catalog.get("building_economic_sectors", PackedInt32Array())
	var kinds: PackedInt32Array = _catalog.get("building_kinds", PackedInt32Array())
	var out_off: PackedInt32Array = _catalog.get("building_output_offsets", PackedInt32Array())
	var out_goods: PackedInt32Array = _catalog.get("building_output_good_ids", PackedInt32Array())

	var visible_items: Array[Dictionary] = []
	var locked_hidden := 0
	for raw_t in _consumers_by_good.get(good_idx, []):
		var t := int(raw_t)
		var unlocked := _is_building_unlocked(t)
		if not include_locked and not unlocked:
			locked_hidden += 1
			continue
		var s_idx := int(sectors[t]) if t < sectors.size() else -1
		var sector_id := String(SECTOR_IDS[s_idx]) if s_idx >= 0 and s_idx < SECTOR_IDS.size() else "manufacturing"
		var out_good_id := ""
		var out_good_name := ""
		var out_icon := &"metric.goods"
		if t + 1 < out_off.size() and int(out_off[t]) < int(out_off[t + 1]):
			var first_out := int(out_goods[int(out_off[t])])
			if first_out >= 0 and first_out < _good_ids.size():
				out_good_id = String(_good_ids[first_out])
				out_good_name = good_display_name(out_good_id)
				out_icon = IconCatalog.good_semantic(out_good_id)
		var kind_val := int(kinds[t]) if t < kinds.size() else 1
		visible_items.append({
			"type_id": t,
			"stable_id": String(_building_ids[t]),
			"building_name": String(_building_names.get(t, String(_building_ids[t]))),
			"sector_id": sector_id,
			"sector_label": String(SECTOR_LABELS.get(sector_id, "制造")),
			"icon": _building_icon(t, out_good_id, kind_val, sector_id),
			"output_good_id": out_good_id,
			"output_good_name": out_good_name,
			"output_icon": out_icon,
			"unlocked": unlocked,
			"built_count": int(_built_counts_by_type.get(t, 0)),
			"clickable": not out_good_id.is_empty(),
		})

	visible_items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a.unlocked) != bool(b.unlocked):
			return bool(a.unlocked)
		if int(a.built_count) != int(b.built_count):
			return int(a.built_count) > int(b.built_count)
		return String(a.building_name) < String(b.building_name))

	var mode := "direct"
	var groups: Array[Dictionary] = []
	var direct_items: Array[Dictionary] = []
	if visible_items.size() <= DIRECT_DOWNSTREAM_LIMIT:
		direct_items = visible_items
	else:
		mode = "grouped"
		var by_sector := {}
		for item in visible_items:
			var sid := String(item.sector_id)
			if not by_sector.has(sid):
				by_sector[sid] = []
			(by_sector[sid] as Array).append(item)
		for sid in by_sector:
			var items: Array = by_sector[sid]
			groups.append({
				"sector_id": String(sid),
				"sector_label": String(SECTOR_LABELS.get(String(sid), "制造")),
				"icon": SECTOR_ICONS.get(String(sid), &"economy.building"),
				"count": items.size(),
				"items": items,
			})
		groups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if int(a.count) != int(b.count):
				return int(a.count) > int(b.count)
			return String(a.sector_id) < String(b.sector_id))

	var con_list: Array = []
	for raw_t in _construction_by_good.get(good_idx, []):
		if include_locked or _is_building_unlocked(int(raw_t)):
			con_list.append(int(raw_t))
	var con_samples := PackedStringArray()
	for raw_t in con_list.slice(0, 3):
		con_samples.append(String(_building_names.get(int(raw_t), "")))
	var maint_count := 0
	for raw_t in _maintenance_by_good.get(good_idx, []):
		if include_locked or _is_building_unlocked(int(raw_t)):
			maint_count += 1

	var need_rows: Array[Dictionary] = []
	for raw_need in _needs_by_good.get(good_idx, []):
		var nid := String(raw_need)
		need_rows.append({"id": nid, "name": String(_need_names.get(nid, nid))})

	return {
		"mode": mode,
		"direct": direct_items,
		"groups": groups,
		"visible_count": visible_items.size(),
		"locked_hidden": locked_hidden,
		"construction": {"count": con_list.size(), "samples": con_samples},
		"maintenance": {"count": maint_count},
		"needs": need_rows,
	}


func _building_icon(type_id: int, primary_good_id: String, kind_val: int, sector_id: String) -> StringName:
	if type_id >= 0 and type_id < _building_ids.size():
		var semantic := IconCatalog.building_semantic(String(_building_ids[type_id]), primary_good_id, kind_val)
		if semantic != &"economy.building" and not String(semantic).is_empty():
			return semantic
	return SECTOR_ICONS.get(sector_id, &"economy.building")


static func _sort_producers(list: Array[Dictionary]) -> void:
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa := int(a.progression_step)
		var sb := int(b.progression_step)
		if sa != sb:
			return sa < sb
		var ba := int(a.built_count)
		var bb := int(b.built_count)
		if ba != bb:
			return ba > bb
		return String(a.name) < String(b.name))


static func _format_goods_qty(scaled_qty: int) -> String:
	var val := float(scaled_qty) / GOODS_SCALE
	if val < 0.01 and val > 0.0:
		return "%.4f" % val
	return UITokens.format_compact_number_cn(val, 3)
