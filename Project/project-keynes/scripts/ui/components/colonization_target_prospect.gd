extends RefCounted

## 从已发布的 MapData 与 CellInspectorViewModel 提取目的地的勘察摘要
## （地貌/气候/临河、宜居度、潜在承载力、自然资源丰度与可采性、本地物种）。
## 纯前端只读投影，绝不修改任何模拟或地图状态。

const RESOURCE_EPSILON := 0.000001
const MAX_RESOURCE_BADGES := 6
const MAX_VISIBLE_PROSPECT_BADGES := 3


static func _compact_resource_name(raw_name: String) -> String:
	var clean := raw_name.strip_edges()
	if clean.ends_with("承载力"):
		clean = clean.substr(0, clean.length() - 3)
	return clean


static func build_target_prospect(map: MapData, inspector: CellInspectorViewModel,
		cell_idx: int, controller = null) -> Dictionary:
	if cell_idx < 0:
		return {}
	if map != null:
		var fog := CellHoverViewModel.map_knowledge(map, cell_idx)
		if fog == VisionSolver.FOG_EXPLORED: return CellHoverViewModel.known_geography(map, cell_idx)
		if fog != VisionSolver.FOG_VISIBLE: return {}
	if controller != null and controller.has_method("get_colonization_target_prospect"):
		var custom: Variant = controller.call("get_colonization_target_prospect", cell_idx)
		if custom is Dictionary and not (custom as Dictionary).is_empty():
			return custom as Dictionary
	if map == null:
		return {}
	var cell: HexCell = map.cell_at(cell_idx)
	if cell == null and cell_idx >= map.landform_arr.size():
		return {}
	var landform_v := int(map.landform_arr[cell_idx]) if cell_idx < map.landform_arr.size() else int(cell.landform)
	var terrain_v := int(map.terrain_arr[cell_idx]) if cell_idx < map.terrain_arr.size() else int(cell.terrain)
	var is_water := (int(map.is_water_arr[cell_idx]) != 0) if cell_idx < map.is_water_arr.size() else LandformType.is_water(landform_v)
	var passable_land := not is_water and (bool(cell.passable_land) if cell != null else true)
	var has_river := (int(map.has_river_arr[cell_idx]) != 0) \
		if cell_idx < map.has_river_arr.size() else (bool(cell.has_river) if cell != null else false)
	var temp := float(map.temp_arr[cell_idx]) if cell_idx < map.temp_arr.size() else (float(cell.temperature) if cell != null else 0.5)
	var moist := float(map.moisture_arr[cell_idx]) if cell_idx < map.moisture_arr.size() else (float(cell.moisture) if cell != null else 0.5)
	var elev := float(map.elevation_arr[cell_idx]) if cell_idx < map.elevation_arr.size() else (float(cell.elevation) if cell != null else 0.4)
	var vitality := 0.0 if is_water else (clampf(float(cell.vegetation_vitality), 0.0, 1.0) if cell != null else 0.6)
	var lat := float(map.cell_lat_norm_arr[cell_idx]) if cell_idx < map.cell_lat_norm_arr.size() \
		else (float(cell.r) / float(maxi(1, map.height - 1)) if cell != null else 0.5)

	var landform_name := LandformType.name_cn(landform_v)
	var terrain_name := TerrainType.terrain_name_cn(terrain_v)
	var climate_zone := CellHoverViewModel.climate_zone_name(lat)
	var temp_band := CellInspectorViewModel.temperature_band(temp)
	var moist_band := _moisture_band(moist)
	var habitability := _habitability_score(temp, moist, vitality, elev, passable_land, is_water)
	var habitability_caption := _habitability_caption(habitability)

	var carrying := 0
	var population := 0
	var settlement_name := ""
	var tech_ids := PackedStringArray()
	var species_badges: Array = []
	var owned := false
	var ownership_label := "无主之地"
	if inspector != null:
		tech_ids = inspector.player_technology_ids()
		var pop_sum: Dictionary = inspector.population_summary(cell_idx)
		carrying = int(pop_sum.get("carrying_k_eff", 0))
		population = int(pop_sum.get("population", 0))
		if bool(pop_sum.get("settlement_name_active", false)):
			settlement_name = String(pop_sum.get("settlement_name", "")).strip_edges()
		var country_sum: Dictionary = inspector.country_summary(cell_idx)
		if bool(country_sum.get("owned", false)):
			owned = true
			ownership_label = String(country_sum.get("country_name", "本国领土"))
		species_badges = inspector.local_species_badges(cell_idx, tech_ids)

	var enforce_discovery := inspector != null
	var resources := _collect_resources(map, cell_idx, is_water, tech_ids, enforce_discovery)
	var off := HexUtils.cube_to_offset(cell.q, cell.r) if cell != null \
		else Vector2i(cell_idx % maxi(1, map.width), cell_idx / maxi(1, map.width))
	var geo_parts := PackedStringArray()
	if not landform_name.is_empty():
		geo_parts.append(landform_name)
	if not terrain_name.is_empty() and terrain_name != landform_name:
		geo_parts.append(terrain_name)
	if has_river:
		geo_parts.append("临河")
	var climate_text := "%s · %s%s" % [climate_zone, temp_band, moist_band]
	var title := settlement_name if not settlement_name.is_empty() else (
		" · ".join(geo_parts) if not geo_parts.is_empty() else "地块 %d" % (cell_idx + 1))

	return {
		"ok": true,
		"cell_index": cell_idx,
		"title": title,
		"region": "区域 %d, %d" % [off.x + 1, off.y + 1],
		"ownership": ownership_label,
		"owned": owned,
		"geo_summary": " · ".join(geo_parts),
		"climate_text": climate_text,
		"has_river": has_river,
		"habitability": habitability,
		"habitability_caption": habitability_caption,
		"carrying_k_eff": carrying,
		"population": population,
		"resources": resources.get("rows", []),
		"resource_gated": bool(resources.get("gated", false)),
		"species": species_badges,
	}


static func _collect_resources(map: MapData, idx: int, is_water: bool,
		tech_ids: PackedStringArray, enforce_discovery: bool = true) -> Dictionary:
	ResourceProfileRegistry.ensure_loaded()
	var habitat_mask := 1 if not is_water else 0
	if idx < map.resource_habitat_mask_arr.size():
		habitat_mask = int(map.resource_habitat_mask_arr[idx])
	var rows: Array = []
	var hidden_by_tech := 0
	for profile in ResourceProfileRegistry.ordered():
		if profile == null or not ResourceProfileRegistry.habitat_available(profile, habitat_mask):
			continue
		if enforce_discovery and not ResourceProfileRegistry.discovery_visible(profile, tech_ids):
			hidden_by_tech += 1
			continue
		var field := ResourceProfileRegistry.reserve_map_field(profile)
		if field.is_empty():
			continue
		var reserve_array = map.get(field)
		if not (reserve_array is PackedFloat32Array) or idx >= reserve_array.size():
			continue
		var reserve := float(reserve_array[idx])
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
	if rows.size() > MAX_RESOURCE_BADGES:
		rows = rows.slice(0, MAX_RESOURCE_BADGES)
	return {"rows": rows, "gated": hidden_by_tech > 0}


static func _habitability_score(temp: float, moist: float, vitality: float, elev: float,
		passable_land: bool, is_water: bool) -> float:
	if is_water:
		return clampf((1.0 - absf(temp - 0.48) / 0.52) * 0.35 + moist * 0.20 + 0.20, 0.0, 1.0)
	var temp_score := clampf(1.0 - absf(temp - 0.52) / 0.52, 0.0, 1.0)
	var moist_score := clampf(1.0 - absf(moist - 0.58) / 0.58, 0.0, 1.0)
	var elev_score := clampf(1.0 - maxf(elev - 0.78, 0.0) / 0.22, 0.0, 1.0)
	var pass_score := 1.0 if passable_land else 0.25
	return clampf(temp_score * 0.28 + moist_score * 0.24 + vitality * 0.24 + elev_score * 0.14 + pass_score * 0.10, 0.0, 1.0)


static func _habitability_caption(v: float) -> String:
	if v >= 0.80: return "优良"
	if v >= 0.62: return "可发展"
	if v >= 0.42: return "有约束"
	if v >= 0.24: return "困难"
	return "严峻"


static func _moisture_band(m: float) -> String:
	if m < 0.20: return "极干"
	if m < 0.40: return "干燥"
	if m < 0.60: return "适中"
	if m < 0.80: return "湿润"
	return "极湿"


static func bind_controls(host) -> void:
	host._state.resource_lens_button = host.get_node_or_null("%ResourceLensButton") as Button
	host._state.view_expeditions_button = host.get_node_or_null("%ViewExpeditionsButton") as Button
	host._state.min_population_button = host.get_node_or_null("%MinPopButton") as Button
	host._state.half_population_button = host.get_node_or_null("%HalfPopButton") as Button
	host._state.family_detail_toggle = host.get_node_or_null("%FamilyDetailToggle") as Button
	host._state.prospect_card = host.get_node_or_null("%TargetProspectCard") as Control
	host._state.prospect_icon = host.get_node_or_null("%ProspectIcon") as IconBadge
	host._state.prospect_title = host.get_node_or_null("%ProspectTitle") as Label
	host._state.prospect_subtitle = host.get_node_or_null("%ProspectSubtitle") as Label
	host._state.prospect_locate_button = host.get_node_or_null("%ProspectLocateButton") as Button
	host._state.prospect_retarget_button = host.get_node_or_null("%ProspectRetargetButton") as Button
	host._state.prospect_facts = host.get_node_or_null("%ProspectFactGrid") as InspectorFactGrid
	host._state.prospect_resource_kicker = host.get_node_or_null("%ProspectResourceKicker") as Label
	host._state.prospect_resource_badges = host.get_node_or_null("%ProspectResourceBadges") as BadgeRow
	host._state.prospect_resource_note = host.get_node_or_null("%ProspectResourceNote") as Label
	host._state.prospect_species_kicker = host.get_node_or_null("%ProspectSpeciesKicker") as Label
	host._state.prospect_species_badges = host.get_node_or_null("%ProspectSpeciesBadges") as BadgeRow
	if host._state.prospect_icon != null:
		host._state.prospect_icon.set_semantic(&"system.target", UITokens.DOSSIER_VERDIGRIS)
	if host._state.resource_lens_button != null:
		IconButton.apply(host._state.resource_lens_button, &"hud.overlay.resources", IconButton.SMALL, "切换地图资源透镜（快捷键 Y）")
		host._state.resource_lens_button.custom_minimum_size = Vector2(32.0, 32.0)
		host._state.resource_lens_button.theme_type_variation = &"PKIconButton"
		if not host._state.resource_lens_button.toggled.is_connected(host._on_resource_lens_toggled):
			host._state.resource_lens_button.toggled.connect(host._on_resource_lens_toggled)
	if host._state.prospect_locate_button != null:
		IconButton.apply(host._state.prospect_locate_button, &"system.target", IconButton.SMALL, "定位到此目标地块")
		host._state.prospect_locate_button.custom_minimum_size = Vector2(30.0, 30.0)
		host._state.prospect_locate_button.theme_type_variation = &"PKIconButton"
		if not host._state.prospect_locate_button.pressed.is_connected(host._on_prospect_locate_pressed):
			host._state.prospect_locate_button.pressed.connect(host._on_prospect_locate_pressed)
	if host._state.prospect_retarget_button != null:
		IconButton.apply(host._state.prospect_retarget_button, &"action.refresh", IconButton.SMALL, "点地图更换目的地")
		host._state.prospect_retarget_button.custom_minimum_size = Vector2(30.0, 30.0)
		host._state.prospect_retarget_button.theme_type_variation = &"PKIconButton"
		if not host._state.prospect_retarget_button.pressed.is_connected(host.begin_target_selection):
			host._state.prospect_retarget_button.pressed.connect(host.begin_target_selection)
	if host._state.view_expeditions_button != null \
			and not host._state.view_expeditions_button.pressed.is_connected(host._on_view_expeditions_pressed):
		host._state.view_expeditions_button.pressed.connect(host._on_view_expeditions_pressed)
	if host._state.min_population_button != null \
			and not host._state.min_population_button.pressed.is_connected(host._on_min_population_pressed):
		host._state.min_population_button.pressed.connect(host._on_min_population_pressed)
	if host._state.half_population_button != null \
			and not host._state.half_population_button.pressed.is_connected(host._on_half_population_pressed):
		host._state.half_population_button.pressed.connect(host._on_half_population_pressed)
	if host._state.family_detail_toggle != null \
			and not host._state.family_detail_toggle.pressed.is_connected(host._on_family_detail_toggled):
		host._state.family_detail_toggle.pressed.connect(host._on_family_detail_toggled)


static func paint(host) -> void:
	if host._state.prospect_card == null:
		return
	if host._current_tab != "quotes" or host._target_cell < 0:
		host._state.prospect_card.visible = false
		return
	var prospect := build_target_prospect(host._state.prospect_map, host._state.prospect_inspector,
		host._target_cell, host._controller)
	if prospect.is_empty():
		host._state.prospect_card.visible = false
		return
	host._state.prospect_card.visible = true
	var hab := float(prospect.get("habitability", 0.0))
	var hab_caption := String(prospect.get("habitability_caption", ""))
	var carrying := int(prospect.get("carrying_k_eff", 0))
	var population := int(prospect.get("population", 0))
	var limited := bool(prospect.get("geography_only", false))
	var raw_title := String(prospect.get("title", ""))
	if raw_title.is_empty(): raw_title = host._cell_name(host._target_cell)
	var hab_pct := int(round(hab * 100.0))
	var sub_parts := PackedStringArray()
	sub_parts.append("适宜 %d%%（%s）" % [hab_pct, hab_caption])
	if population > 0:
		var carry_text := UITokens.format_compact_number_cn(float(carrying), 0) if carrying > 0 else "—"
		sub_parts.append("人口 %s / %s" % [
			UITokens.format_compact_number_cn(float(population), 0), carry_text])
	elif carrying > 0:
		sub_parts.append("承载 %s" % UITokens.format_compact_number_cn(float(carrying), 0))
	var climate_text := String(prospect.get("climate_text", "")).strip_edges()
	var tip_parts := PackedStringArray([
		String(prospect.get("region", "")),
		String(prospect.get("ownership", "")),
		" · ".join(sub_parts),
	])
	if not climate_text.is_empty():
		tip_parts.append(climate_text)
	if limited:
		sub_parts.clear()
		tip_parts = PackedStringArray([prospect.region, "视野外"])
	if host._state.prospect_title != null:
		host._state.prospect_title.text = raw_title if limited else "%s · 适宜 %d%%" % [raw_title, hab_pct]
		host._state.prospect_title.tooltip_text = " · ".join(tip_parts)
	if host._state.prospect_retarget_button != null:
		host._state.prospect_retarget_button.tooltip_text = "点选地图中…（ESC取消）" if host._target_picking else "点地图更换目的地"
		host._state.prospect_retarget_button.modulate = UITokens.DOSSIER_BRASS if host._target_picking else Color.WHITE
	if host._state.prospect_subtitle != null:
		host._state.prospect_subtitle.text = " · ".join(sub_parts)
		host._state.prospect_subtitle.tooltip_text = " · ".join(tip_parts)
		host._state.prospect_subtitle.visible = false
	if host._state.prospect_facts != null:
		host._state.prospect_facts.visible = false

	var resources: Array = prospect.get("resources", [])
	var res_badges: Array = []
	for raw in resources:
		var item: Dictionary = raw
		var level := int(item.get("density_level", 1))
		var accent := UITokens.DOSSIER_VERDIGRIS if level >= 4 else (
			UITokens.DOSSIER_BRASS if level >= 3 else UITokens.DOSSIER_UMBER)
		var reserve := float(item.get("reserve", 0.0))
		var short_name := _compact_resource_name(String(item.get("name", "")))
		var density_name := String(item.get("density_name", ""))
		var text := short_name
		var tip := "%s：%s（储量 %s）" % [
			String(item.get("name", "")), density_name,
			UITokens.format_compact_number_cn(reserve, 1)] if reserve > 0.0 else text
		var icon_key := String(item.get("icon", "economy.resource"))
		res_badges.append({"text": text, "icon": icon_key, "tooltip": tip, "accent": accent})
	var species: Array = prospect.get("species", [])
	var sp_badges: Array = []
	for raw in species:
		var item: Dictionary = raw
		var label := String(item.get("text", item.get("name", ""))).strip_edges()
		if not label.is_empty():
			sp_badges.append({"text": label, "icon": "ecology.vegetation", "tooltip": label, "accent": UITokens.ECO})
	var ultra_short: bool = host.size.y > 0.0 and host.size.y < 480.0
	if host._state.prospect_resource_badges != null:
		var merged_badges: Array = res_badges + sp_badges
		if ultra_short:
			host._state.prospect_resource_badges.visible = false
			if host._state.prospect_title != null and not merged_badges.is_empty():
				var res_lines := PackedStringArray()
				for entry in merged_badges:
					res_lines.append(String((entry as Dictionary).get("tooltip", (entry as Dictionary).get("text", ""))))
				host._state.prospect_title.tooltip_text += "\n" + "、".join(res_lines)
		else:
			var shown_badges: Array = merged_badges
			if merged_badges.size() > MAX_VISIBLE_PROSPECT_BADGES:
				shown_badges = merged_badges.slice(0, MAX_VISIBLE_PROSPECT_BADGES)
				var overflow_tips := PackedStringArray()
				for extra in merged_badges.slice(MAX_VISIBLE_PROSPECT_BADGES):
					overflow_tips.append(String((extra as Dictionary).get("tooltip", (extra as Dictionary).get("text", ""))))
				shown_badges.append({
					"text": "+%d" % (merged_badges.size() - MAX_VISIBLE_PROSPECT_BADGES),
					"tooltip": "\n".join(overflow_tips),
					"accent": UITokens.DOSSIER_UMBER,
				})
			host._state.prospect_resource_badges.visible = not shown_badges.is_empty()
			host._state.prospect_resource_badges.set_badges(shown_badges)
	if host._state.prospect_resource_note != null:
		var gated := bool(prospect.get("resource_gated", false))
		host._state.prospect_resource_note.visible = not limited and not ultra_short and res_badges.is_empty() and sp_badges.is_empty()
		host._state.prospect_resource_note.text = "当前科技尚未识别此地资源" if gated else "此地无明显自然资源"
	if host._state.prospect_resource_kicker != null:
		host._state.prospect_resource_kicker.visible = false
	if host._state.prospect_species_kicker != null:
		host._state.prospect_species_kicker.visible = false
	if host._state.prospect_species_badges != null:
		host._state.prospect_species_badges.visible = false
