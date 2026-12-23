extends RefCounted
class_name CellHoverViewModel

## 地块悬停卡的唯一数据来源。
##
## 回答四个问题：这是什么 / 归谁 / 有多少人 / 有什么。生产效率只附带
## 已偏离中性的部门总加成（「农业+12%」），不展开来源。
## 刻意不复用 CellInspectorViewModel.build()：那是完整档案（历史曲线、市场、
## 建造选项、家族），逐格悬停跑一遍会拖住 50x 模拟；它的 _population_summary_cache
## 也不按日失效，与悬停共用会读到旧人口。
##
## 但三条政策必须共用侧栏的实现：无主地文案、pending 回退、玩家科技视角。

const PAYLOAD_LIMIT := 256
const COUNTRY_LIMIT := 128
const TERRAIN_LIMIT := 64
const RESOURCE_TOP_N := 3
const RESOURCE_EPSILON := 0.000001
const EMPTY_SETTLED_TIER := "无人区"
const OverviewProjection = preload("res://scripts/ui/cell_inspector/cell_overview_projection.gd")
const LocalArmyPopulation = preload("res://scripts/ui/local_army_population.gd")
const DistrictNaming = preload("res://scripts/ui/admin_district_naming.gd")

var _map: MapData
var _generator = null
var _inspector: CellInspectorViewModel
var _world_clock: WorldClock
var _military_layers = null

## cache_key = "cell_idx:day:country_slot:f因子版本"。人口与归属按日提交；
## 部门加成的因子版本单独进键，同一天里效果变了也会换一批文案。
var _payloads: Dictionary = {}
var _payload_order: Array = []
var _country_names: Dictionary = {}
var _terrain_colors: Dictionary = {}
var _stats := {"population_calls": 0, "country_calls": 0, "builds": 0, "hits": 0}


func set_context(map: MapData, generator, inspector: CellInspectorViewModel,
		world_clock: WorldClock) -> void:
	_map = map
	_generator = generator
	_inspector = inspector
	_world_clock = world_clock
	_payloads.clear()
	_payload_order.clear()
	_country_names.clear()
	_terrain_colors.clear()
	_stats = {"population_calls": 0, "country_calls": 0, "builds": 0, "hits": 0}
	ResourceProfileRegistry.ensure_loaded()
	TerrainProfileRegistry.ensure_loaded()


func set_military_layers(layers) -> void:
	if _military_layers == layers:
		return
	_military_layers = layers
	_payloads.clear()
	_payload_order.clear()


func has_military_command_at(screen: Vector2) -> bool:
	return is_instance_valid(_military_layers) and _military_layers.has_method("has_command_at") \
		and _military_layers.has_command_at(screen)


func debug_stats() -> Dictionary:
	return {
		"payload_entries": _payloads.size(),
		"country_names": _country_names.size(),
		"population_calls": int(_stats["population_calls"]),
		"country_calls": int(_stats["country_calls"]),
		"builds": int(_stats["builds"]),
		"hits": int(_stats["hits"]),
	}


## 气候带（纬度 5 档）。阈值与 InfoPanelController._climate_zone_name 同口径，
## 不要改用 data_overlay_baker 的等分五档——那会让悬停与地块面板互相打脸。
static func climate_zone_name(lat_norm: float) -> String:
	var d := absf(clampf(lat_norm, 0.0, 1.0) - 0.5)
	if d < 0.10: return "热带"
	if d < 0.20: return "副热带"
	if d < 0.32: return "温带"
	if d < 0.42: return "副极地"
	return "极地"


# Explored does not mean observable. Resolve this before consulting any live
# facades or looking up a previously visible payload for the same day.
static func map_knowledge(map: MapData, idx: int) -> int:
	if map == null or idx < 0: return VisionSolver.FOG_UNAVAILABLE
	var frame := MapDrawnFrame.for_map(map)
	if frame != null and (not frame.valid or idx >= frame.visible.size() or idx >= frame.explored.size()):
		return VisionSolver.FOG_UNAVAILABLE
	return VisionSolver.displayed_fog_state(map, idx)


static func known_geography(map: MapData, idx: int) -> Dictionary:
	var cell := map.cell_at(idx)
	var geo := PackedStringArray()
	if idx < map.landform_arr.size() or cell != null:
		geo.append(LandformType.name_cn(map.landform_arr[idx] if idx < map.landform_arr.size() else cell.landform))
	if idx < map.terrain_arr.size() or cell != null:
		var terrain := TerrainType.terrain_name_cn(map.terrain_arr[idx] if idx < map.terrain_arr.size() else cell.terrain)
		if not terrain.is_empty() and not geo.has(terrain): geo.append(terrain)
	var off := HexUtils.cube_to_offset(cell.q, cell.r) if cell != null else Vector2i(idx % maxi(1, map.width), idx / maxi(1, map.width))
	return {"ok":true, "cell_index":idx, "geography_only":true, "cache_key":"known:%d" % idx,
		"title":" · ".join(geo) if not geo.is_empty() else "地块 %d" % (idx + 1),
		"region":"区域 %d, %d" % [off.x + 1, off.y + 1], "country_name":"视野外"}


func build(cell: HexCell) -> Dictionary:
	if cell == null or _map == null:
		return {"ok": false, "reason": "no_map"}
	var idx := int(cell.index)
	if idx < 0:
		idx = _map.index_of(cell)
	if idx < 0:
		return {"ok": false, "reason": "cell_index_invalid"}

	var fog := map_knowledge(_map, idx)
	if fog == VisionSolver.FOG_EXPLORED: return known_geography(_map, idx)
	if fog != VisionSolver.FOG_VISIBLE: return {"ok":false, "reason":"cell_not_visible"}
	var day := _day()
	var slot := _country_slot(idx)
	var military := _military_summary(idx)
	var local_army := LocalArmyPopulation.for_cell(_generator, idx)
	# 版本号来自五个已冻结系数的合成，比整份档案轻，所以每次解析都查一次。
	var efficiency := _sector_efficiency(idx)
	var factor_version := int(efficiency.get("factor_version", 0))
	var key := "%d:%d:%d:f%d" % [idx, day, slot, factor_version]
	if not military.is_empty():
		key += ":m%d" % int(military.get("revision", 0))
	var army_pop := int(local_army.get("population", 0))
	if army_pop > 0:
		key += ":a%d" % army_pop
	var cached: Dictionary = _payloads.get(key, {})
	if not cached.is_empty():
		_stats["hits"] = int(_stats["hits"]) + 1
		return cached

	var payload := _compose(cell, idx, day, slot, military, efficiency, local_army)
	payload["cache_key"] = key
	_stats["builds"] = int(_stats["builds"]) + 1
	_store_payload(key, payload)
	return payload


# ───────────────────────────── 组装 ─────────────────────────────

func _compose(cell: HexCell, idx: int, day: int, slot: int,
		military: Dictionary = {}, efficiency: Dictionary = {},
		local_army: Dictionary = {}) -> Dictionary:
	var terrain_v := _int_at(_map.terrain_arr, idx, int(cell.terrain))
	var landform_v := _int_at(_map.landform_arr, idx, int(cell.landform))
	var is_water := _bool_at(_map.is_water_arr, idx, LandformType.is_water(landform_v))
	var terrain_name := TerrainType.terrain_name_cn(terrain_v)
	var landform_name := LandformType.name_cn(landform_v)

	var lat := _float_at(_map.cell_lat_norm_arr, idx, _fallback_lat(cell))
	var zone := climate_zone_name(lat)
	var temp := _float_at(_map.temp_arr, idx, float(cell.temperature))
	var temp_band := CellInspectorViewModel.temperature_band(temp)

	var country := _country(idx, slot, is_water)
	var population := _population(idx, local_army)

	var tech_ids := PackedStringArray()
	if _inspector != null:
		tech_ids = _inspector.player_technology_ids()
	var resources := _resources(idx, is_water, tech_ids)

	var tags := _tags(landform_name, terrain_name, zone, temp_band,
		_terrain_color(terrain_v), is_water)
	var settlement_name := String(population.get("settlement_name", ""))
	var name_active := bool(population.get("settlement_name_active", false))
	var settled := bool(population.get("settled", false))
	var title_kind := "settlement" if settled and name_active and not settlement_name.is_empty() else "landform"
	var title := settlement_name if title_kind == "settlement" else landform_name

	var tier := String(population.get("tier", ""))
	if not settled and tier == EMPTY_SETTLED_TIER:
		tier = ""

	var resource_rows: Array = resources.get("rows", [])
	var resource_gated := bool(resources.get("gated", false))
	var resource_note := ""
	if resource_rows.is_empty():
		resource_note = "当前科技尚未识别此地资源" if resource_gated else "此地无明显自然资源"

	var moist := _float_at(_map.moisture_arr, idx, float(cell.moisture))
	var elev := _float_at(_map.elevation_arr, idx, float(cell.elevation))
	var vitality := 0.0 if is_water else float(cell.vegetation_vitality)
	var passable_land := not is_water and bool(cell.passable_land)
	var has_river := _bool_at(_map.has_river_arr, idx, bool(cell.has_river))
	var habitability := _habitability_score(temp, moist, vitality, elev, passable_land, is_water)
	var carrying := int(population.get("carrying_k_eff", 0))

	return {
		"ok": true,
		"cell_index": idx,
		"day": day,
		"is_water": is_water,
		"passable_land": passable_land,
		"has_river": has_river,
		"habitability": habitability,
		"habitability_caption": _habitability_caption(habitability),
		"carrying_k_eff": carrying,
		"title": title,
		"title_kind": title_kind,
		"region": _region_text(cell),
		"country_name": String(country.get("name", "")),
		"district_name": _district_badge_text(idx, bool(country.get("owned", false))),
		"country_owned": bool(country.get("owned", false)),
		"country_known": bool(country.get("known", true)),
		"terrain_name": terrain_name,
		"landform_name": landform_name,
		"climate_zone": zone,
		"tags": tags,
		"population": int(population.get("population", 0)),
		"population_text": String(population.get("text", "")),
		"population_pending": bool(population.get("pending", false)),
		"settled": settled,
		"settlement_name": settlement_name,
		"settlement_tier": tier,
		"tier_pending": bool(population.get("pending", false)),
		"resources": resource_rows,
		"efficiency": OverviewProjection.efficiency_badges(efficiency),
		"species": _inspector.local_species_badges(idx, tech_ids) if _inspector != null else [],
		"resource_note": resource_note,
		"resource_gated": resource_gated,
		"military": military,
	}


func _sector_efficiency(idx: int) -> Dictionary:
	if _generator == null or not _generator.has_method("get_economy_facade"):
		return {}
	var facade = _generator.get_economy_facade()
	if facade == null or not facade.has_method("cell_sector_output_efficiency"):
		return {}
	var raw: Variant = facade.cell_sector_output_efficiency(idx)
	return raw if raw is Dictionary else {}


func _military_summary(idx: int) -> Dictionary:
	if _military_layers == null or not _military_layers.has_method("hover_summary_for_cell"):
		return {}
	var raw: Variant = _military_layers.call("hover_summary_for_cell", idx)
	if not (raw is Dictionary) or (raw as Dictionary).is_empty():
		return {}
	var info := raw as Dictionary
	var parts := PackedStringArray()
	var army_count := int(info.get("army_count", 0))
	var heads := int(info.get("heads", 0))
	var in_battle := bool(info.get("in_battle", false))
	var convoys := int(info.get("convoys", 0))
	var flags := int(info.get("flags", 0))
	if in_battle or (flags & (1 << 4)) != 0:
		parts.append("交战中")
	if army_count > 0:
		var heads_text := UITokens.format_compact_number_cn(float(heads), 1) \
			if heads >= 10000 else "%d" % heads
		parts.append("%d 支部队 · %s 人" % [army_count, heads_text])
	if (flags & (1 << 1)) != 0:
		parts.append("缺粮")
	elif (flags & (1 << 0)) != 0:
		parts.append("低补给")
	if (flags & (1 << 2)) != 0:
		parts.append("欠饷")
	if (flags & (1 << 3)) != 0:
		parts.append("低士气")
	if convoys > 0 and army_count == 0:
		parts.append("军需补给 %d 支" % convoys)
	if parts.is_empty():
		return {}
	var is_risk := in_battle or (flags & ((1 << 1) | (1 << 4))) != 0
	var is_warn := (flags & ((1 << 0) | (1 << 2) | (1 << 3))) != 0
	return {
		"revision": int(info.get("revision", 0)),
		"text": " · ".join(parts),
		"icon": &"military.war.battle" if in_battle else (
			&"military.banner" if army_count > 0 else &"military.ledger.convoy"),
		"tone": "risk" if is_risk else ("warn" if is_warn else "normal"),
	}


func _country(idx: int, slot: int, is_water: bool) -> Dictionary:
	if slot < 0:
		return {"name": "无主海域" if is_water else "无主之地", "owned": false, "known": true}
	if _inspector == null:
		return {"name": "归属未知", "owned": false, "known": false}
	_stats["country_calls"] = int(_stats["country_calls"]) + 1
	var summary: Dictionary = _inspector.country_summary(idx)
	if not bool(summary.get("ok", false)):
		return {"name": "归属未知", "owned": false, "known": false}
	var handle := int(summary.get("country_handle", -1))
	var owned := bool(summary.get("owned", false))
	var country_name := String(_country_names.get(handle, ""))
	if country_name.is_empty():
		country_name = String(summary.get("country_name", ""))
		if handle > 0 and not country_name.is_empty():
			if _country_names.size() >= COUNTRY_LIMIT:
				_country_names.clear()
			_country_names[handle] = country_name
	if country_name.is_empty():
		country_name = "归属未知" if not owned else "未知国家"
	return {"name": country_name, "owned": owned, "known": true}


func _population(idx: int, local_army: Dictionary = {}) -> Dictionary:
	if _inspector == null:
		return {"settled": false, "text": "无人定居", "population": 0, "pending": false}
	_stats["population_calls"] = int(_stats["population_calls"]) + 1
	var summary: Dictionary = _inspector.population_summary(idx)
	var pending := bool(summary.get("pending", false))
	var resident := int(summary.get("population", 0))
	var settled := resident > 0
	var population := resident + (int(local_army.get("population", 0)) if settled else 0)
	var text := ""
	if pending and resident <= 0:
		text = "统计中…"
	elif not settled:
		text = "无人定居"
	else:
		text = UITokens.format_compact_number_cn(float(population), 1)
	return {
		"settled": settled,
		"population": population,
		"text": text,
		"pending": pending,
		"carrying_k_eff": int(summary.get("carrying_k_eff", 0)),
		"settlement_name": String(summary.get("settlement_name", "")),
		"settlement_name_active": bool(summary.get("settlement_name_active", false)),
		"tier": String(summary.get("prosperity_name", "")),
	}


static func _habitability_score(temp: float, moist: float, vitality: float, elev: float,
		passable_land: bool, is_water: bool) -> float:
	if is_water:
		return clampf((1.0 - absf(temp - 0.48) / 0.52) * 0.35 + moist * 0.20 + 0.20, 0.0, 1.0)
	var temp_score := clampf(1.0 - absf(temp - 0.52) / 0.52, 0.0, 1.0)
	var moist_score := clampf(1.0 - absf(moist - 0.58) / 0.58, 0.0, 1.0)
	var elev_score := clampf(1.0 - maxf(elev - 0.78, 0.0) / 0.22, 0.0, 1.0)
	var pass_score := 1.0 if passable_land else 0.25
	return clampf(temp_score * 0.28 + moist_score * 0.24 + vitality * 0.24 + elev_score * 0.14 + pass_score * 0.10, 0.0, 1.0)


static func format_population_row(new_payload: Dictionary, dispatch_mode: bool) -> Dictionary:
	var settled := bool(new_payload.get("settled", false))
	if dispatch_mode and not settled and not bool(new_payload.get("is_water", false)) and new_payload.has("habitability"):
		var prospect := dispatch_prospect_summary(new_payload)
		return {"label": "开拓", "value": String(prospect["text"]), "size": 12,
			"color": prospect["color"], "unit_visible": false, "unit": "",
			"tier": String(prospect["badge"]), "tier_alpha": 1.0}
	return {"label": "人口", "value": String(new_payload.get("population_text", "")),
		"size": 20 if settled else 13,
		"color": UITokens.DOSSIER_INK if settled else UITokens.DOSSIER_INK_MUTED,
		"unit_visible": settled, "unit": "人" if settled else "",
		"tier": String(new_payload.get("settlement_tier", "")),
		"tier_alpha": 0.62 if bool(new_payload.get("tier_pending", false)) else 1.0}


static func dispatch_prospect_summary(p: Dictionary) -> Dictionary:
	var hab := float(p.get("habitability", 0.0))
	var carrying := int(p.get("carrying_k_eff", 0))
	var parts := PackedStringArray(["适宜 %d%%（%s）" % [
		int(round(hab * 100.0)), String(p.get("habitability_caption", ""))]])
	if carrying > 0:
		parts.append("承载 %s" % UITokens.format_compact_number_cn(float(carrying), 0))
	if bool(p.get("has_river", false)):
		parts.append("临河")
	var passable := bool(p.get("passable_land", true))
	var badge := "不可通行" if not passable else (
		"可开拓" if String(p.get("country_name", "")) == "无主之地" else (
			"本国迁徙" if bool(p.get("country_owned", false)) else "他国领土"))
	var color := UITokens.DOSSIER_VERDIGRIS if hab >= 0.62 else (
		UITokens.DOSSIER_BRASS if hab >= 0.42 else UITokens.DOSSIER_OXBLOOD)
	return {"text": " · ".join(parts), "color": color, "badge": badge}


static func _habitability_caption(v: float) -> String:
	if v >= 0.80: return "优良"
	if v >= 0.62: return "可发展"
	if v >= 0.42: return "有约束"
	if v >= 0.24: return "困难"
	return "严峻"


func _resources(idx: int, is_water: bool, tech_ids: PackedStringArray) -> Dictionary:
	var habitat_mask := 1 if not is_water else 0
	if idx < _map.resource_habitat_mask_arr.size():
		habitat_mask = int(_map.resource_habitat_mask_arr[idx])
	var rows: Array = []
	var hidden_by_tech := 0
	for profile in ResourceProfileRegistry.ordered():
		if not ResourceProfileRegistry.habitat_available(profile, habitat_mask):
			continue
		if not ResourceProfileRegistry.discovery_visible(profile, tech_ids):
			hidden_by_tech += 1
			continue
		var field := ResourceProfileRegistry.reserve_map_field(profile)
		if field.is_empty():
			continue
		var reserve_array = _map.get(field)
		if not (reserve_array is PackedFloat32Array):
			continue
		var reserve := 0.0
		if idx < reserve_array.size():
			reserve = float(reserve_array[idx])
		if reserve <= RESOURCE_EPSILON:
			continue
		var reference := maxf(ResourceProfileRegistry.reference_reserve(profile), RESOURCE_EPSILON)
		var ratio := reserve / reference
		rows.append({
			"id": String(profile.id),
			"name": String(profile.display_name) if String(profile.display_name) != "" else String(profile.id),
			"icon": ResourceProfileRegistry.icon_key(profile),
			"reserve": reserve,
			"density_ratio": ratio,
			"density_level": CellInspectorViewModel.resource_density_level(ratio),
			"density_name": CellInspectorViewModel.resource_density_band(ratio),
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da := float(a.get("density_ratio", 0.0))
		var db := float(b.get("density_ratio", 0.0))
		if not is_equal_approx(da, db):
			return da > db
		return float(a.get("reserve", 0.0)) > float(b.get("reserve", 0.0))
	)
	if rows.size() > RESOURCE_TOP_N:
		rows = rows.slice(0, RESOURCE_TOP_N)
	return {"rows": rows, "gated": hidden_by_tech > 0}


## 三枚纸签：地貌 → 地形 → 气候带。
## 地形名常自带气候前缀（「温带草原」），此时气候签补温度档，避免两枚签读起来重复。
func _tags(landform_name: String, terrain_name: String, zone: String,
		temp_band: String, terrain_color: Color, is_water: bool) -> Array:
	var tags: Array = []
	if not landform_name.is_empty():
		tags.append({"kind": "landform", "name": landform_name, "color": UITokens.DOSSIER_UMBER})
	if not terrain_name.is_empty() and terrain_name != landform_name and not is_water:
		# 水面地形名多是「海洋·海滨」这类地貌细化，和地貌纸签说的是同一件事；
		# 水面只要地貌 + 气候带两枚，信息密度更高。
		tags.append({"kind": "terrain", "name": terrain_name, "color": terrain_color})
	var climate_text := zone
	# 地形名里已经带了气候区名（如"温带森林"里的"温带"），纸签只补更细的温度档，
	# 免得同一句话在两张纸签上重复；也省下卡片本来就紧张的横向空间。
	if not zone.is_empty() and terrain_name.find(zone) >= 0 and not temp_band.is_empty():
		climate_text = temp_band
	if not climate_text.is_empty():
		tags.append({"kind": "climate", "name": climate_text, "color": UITokens.CLIMATE})
	if is_water and tags.size() > 2:
		tags = tags.slice(0, 2)
	return tags


func _terrain_color(terrain_v: int) -> Color:
	var cached: Color = _terrain_colors.get(terrain_v, Color(0, 0, 0, 0))
	if cached.a > 0.0:
		return cached
	var profile := TerrainProfileRegistry.get_profile(terrain_v)
	var color := UITokens.ECO
	if profile != null:
		color = profile.base_color
	if _terrain_colors.size() >= TERRAIN_LIMIT:
		_terrain_colors.clear()
	_terrain_colors[terrain_v] = color
	return color


# ───────────────────────────── 读取工具 ─────────────────────────────

func _day() -> int:
	var frame := MapDrawnFrame.for_map(_map)
	if frame != null:
		return frame.received_day
	if _inspector != null:
		return _inspector.sample_day()
	if _world_clock != null:
		return _world_clock.day_index()
	return 0


func _country_slot(idx: int) -> int:
	if idx < 0 or idx >= _map.country_slot_arr.size():
		return -1
	return int(_map.country_slot_arr[idx])


func _fallback_lat(cell: HexCell) -> float:
	if _map == null or _map.height <= 1:
		return 0.5
	return float(cell.r) / float(_map.height - 1)


func _region_text(cell: HexCell) -> String:
	var off := HexUtils.cube_to_offset(cell.q, cell.r)
	return "区域 %d, %d" % [off.x + 1, off.y + 1]


func _district_badge_text(idx: int, owned: bool) -> String:
	if not owned or _generator == null or not _generator.has_method("get_country_facade"):
		return ""
	var cf = _generator.get_country_facade()
	if cf == null or not cf.has_method("cell_district_info"):
		return ""
	var info: Dictionary = cf.cell_district_info(idx)
	if not bool(info.get("ok", false)):
		return ""
	if not bool(info.get("is_covered", false)):
		return "未划区 · 不可新立族"
	var did := int(info.get("district_id", 0))
	var custom := String(info.get("name_override", "")).strip_edges()
	var is_cap := bool(info.get("is_capital_district", false))
	var is_ctr := bool(info.get("is_center", false))
	var center_cell := int(info.get("center_cell", -1))
	var center_name := ""
	if custom.is_empty() and center_cell >= 0 and _generator.has_method("get_economy_facade"):
		var eco_for_name = _generator.get_economy_facade()
		if eco_for_name != null and eco_for_name.has_method("settlement_name"):
			var c_snap: Dictionary = eco_for_name.market_cell_snapshot(center_cell) \
				if eco_for_name.has_method("market_cell_snapshot") else {}
			if bool(c_snap.get("settlement_name_active", false)):
				center_name = String(c_snap.get("settlement_name", "")).strip_edges()
	var base_nm := custom
	if base_nm.is_empty():
		var ord_idx := 0
		if not is_cap and center_name.is_empty() and cf.has_method("world_district_overlay_snapshot"):
			var w_names := DistrictNaming.resolve_world_map(cf.world_district_overlay_snapshot())
			if w_names.has(did):
				base_nm = String(w_names[did])
		if base_nm.is_empty():
			base_nm = DistrictNaming.resolve_name(is_cap, custom, center_name, ord_idx)
	var text := ("%s·治所" % base_nm) if is_ctr else base_nm
	if _generator.has_method("get_economy_facade"):
		var economy = _generator.get_economy_facade()
		if economy != null and economy.has_method("market_cell_snapshot"):
			var view: Dictionary = economy.market_cell_snapshot(idx)
			if view.has("family_count") and int(view.get("district_id", 0)) == did:
				text += " · 家族 %d/%d" % [view.family_count, view.family_limit]
				if view.get("family_founding_reason", "") == "district_full":
					text += " 已满"
	return text


func _int_at(array, idx: int, fallback: int) -> int:
	if array == null or idx < 0 or idx >= array.size():
		return fallback
	return int(array[idx])


func _float_at(array, idx: int, fallback: float) -> float:
	if array == null or idx < 0 or idx >= array.size():
		return fallback
	return float(array[idx])


func _bool_at(array, idx: int, fallback: bool) -> bool:
	if array == null or idx < 0 or idx >= array.size():
		return fallback
	return int(array[idx]) != 0


func _store_payload(key: String, payload: Dictionary) -> void:
	if _payloads.size() >= PAYLOAD_LIMIT:
		var drop := _payload_order.slice(0, PAYLOAD_LIMIT / 4)
		_payload_order = _payload_order.slice(drop.size(), _payload_order.size())
		for stale in drop:
			_payloads.erase(stale)
	_payloads[key] = payload
	_payload_order.append(key)
