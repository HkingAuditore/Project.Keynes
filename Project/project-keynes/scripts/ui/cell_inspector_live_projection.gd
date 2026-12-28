extends RefCounted

## Builds the selected-cell view and its committed live-patch payloads.

const OverviewProjection = preload("res://scripts/ui/cell_inspector/cell_overview_projection.gd")
const LocalArmyPopulation = preload("res://scripts/ui/local_army_population.gd")
const DistrictNaming = preload("res://scripts/ui/admin_district_naming.gd")


static func build(owner: CellInspectorViewModel, cell: HexCell) -> Dictionary:
	if cell == null or owner._map == null:
		return {}
	var idx := int(cell.index)
	var fog := VisionSolver.displayed_fog_state(owner._map, idx)
	if fog in [VisionSolver.FOG_UNAVAILABLE, VisionSolver.FOG_UNEXPLORED]:
		return CellInspectorViewModel._Geography.drawn_cell_summary(cell, fog == VisionSolver.FOG_UNEXPLORED)
	var intel_visible := fog == VisionSolver.FOG_VISIBLE
	var off := HexUtils.cube_to_offset(cell.q, cell.r)
	var terrain_v := owner._Geography_delegate._terrain(owner, cell, idx)
	var landform_v := owner._landform(cell, idx)
	var vegetation_v := owner._Geography_delegate._vegetation(owner, cell, idx)
	var cover_v := owner._cover(cell, idx)
	var temp := owner._temp(cell, idx)
	owner._Geography_delegate._record_temperature_sample(owner, idx, owner._Geography_delegate._current_sample_day(owner), temp)
	var moist := owner._Geography_delegate._moisture(owner, cell, idx)
	var base_moist := owner._Geography_delegate._base_moisture(owner, cell, idx)
	var elev := owner._elevation(cell, idx)
	var wf := owner._weather_field(cell, idx)
	var vitality := owner._Geography_delegate._vitality(owner, cell, landform_v)
	var snow := owner._Geography_delegate._snow_cover(owner, cell, idx)
	var is_water := LandformType.is_water(landform_v)
	var passable_land := TerrainType.is_passable_land(terrain_v)
	var population_summary := owner._Overview_delegate._population_summary(owner, idx) if intel_visible else {}
	var country_summary := owner._Overview_delegate._country_summary(owner, idx) if intel_visible else {}
	var habitability := owner._Geography_delegate._habitability_score(owner, temp, moist, vitality, elev, passable_land, is_water)
	var tabs := _visible_tabs(owner, idx, intel_visible, is_water, population_summary)
	var geography_category := _geography_information_category(owner, cell, idx, terrain_v,
		landform_v, vegetation_v, cover_v, elev, temp, moist, base_moist,
		wf, snow, vitality, passable_land, is_water, intel_visible)
	if intel_visible and not is_water and bool(country_summary.get("owned", false)):
		var district_card := _build_admin_district_card(owner, idx, country_summary)
		if not district_card.is_empty():
			geography_category["admin_district"] = district_card
	var is_settled := intel_visible and int(population_summary.get("population", 0)) > 0
	var default_tab := "overview" if is_settled and _has_tab(tabs, "overview") else "geography"
	var categories := {
		"geography": geography_category,
	}
	if default_tab != "geography":
		categories[default_tab] = owner._build_tab_category(cell, default_tab)
	return {
		"cell_index": idx,
		"default_tab": default_tab,
		"header": owner._build_header(off, terrain_v, landform_v, country_summary,
			population_summary, intel_visible, owner._has_river(cell, idx)),
		"kpis": owner._kpis(intel_visible, temp, moist, habitability, is_water,
			population_summary, country_summary, idx),
		"colonization_action": owner._colonization_action(
			idx, intel_visible, passable_land, is_water, country_summary),
		"diplomacy_action": _diplomacy_action(
			owner, intel_visible, country_summary),
		"construction_action": _construction_action(
			owner, idx, intel_visible, is_water, country_summary),
		"military_action": _military_action(
			owner, idx, intel_visible, is_water),
		"tabs": tabs,
		"categories": categories,
	}



static func _build_unexplored_model(owner: CellInspectorViewModel, cell: HexCell) -> Dictionary:
	return CellInspectorViewModel._Geography.drawn_cell_summary(cell, true)


static func _build_admin_district_card(owner: CellInspectorViewModel, cell_index: int,
		country_summary: Dictionary) -> Dictionary:
	var country_facade = owner._country_facade() if owner.has_method("_country_facade") else null
	if country_facade == null or not country_facade.has_method("cell_district_info"):
		return {}
	var info: Dictionary = country_facade.cell_district_info(cell_index)
	if not bool(info.get("ok", false)):
		return {}
	var Palette := preload("res://scripts/ui/admin_district_palette.gd")
	var DistrictVM := preload("res://scripts/ui/admin_district_view_model.gd")
	var country_handle := int(country_summary.get("country_handle", info.get("country_handle", 0)))
	var player_handle := int(owner._player_country_handle()) if owner.has_method("_player_country_handle") else 0
	var is_player_owned := (player_handle > 0 and country_handle == player_handle) \
		or bool(country_summary.get("is_player", false))
	var did := int(info.get("district_id", 0))
	var is_cap := bool(info.get("is_capital_district", false))
	var center_cell := int(info.get("center_cell", -1))
	var covered := bool(info.get("is_covered", false)) and did > 0
	var custom_name := String(info.get("name_override", info.get("district_name", ""))).strip_edges()
	var district_count := 0
	var district_limit := 1
	var district_cell_count := 0
	var swatch_col := UITokens.ARCHIVE_INK_MUTED
	var tax_summary: Dictionary = {}
	var snap: Dictionary = {}
	if country_handle > 0 and country_facade.has_method("districts_snapshot"):
		snap = country_facade.districts_snapshot(country_handle)
	# 治所格有时没写进辖区格子表，查询会把它当成未划入。首都和治所仍属于该行政区。
	if not covered and bool(snap.get("ok", false)):
		var found := OverviewProjection.find_district_record(
			snap.get("districts", []), cell_index,
			int(country_summary.get("capital_cell", -1)))
		if not found.is_empty():
			did = int(found.get("district_id", 0))
			center_cell = int(found.get("center_cell", -1))
			var capital_cell := int(country_summary.get("capital_cell", -1))
			is_cap = bool(found.get("is_capital", false)) \
				or (capital_cell >= 0 and center_cell == capital_cell)
			covered = did > 0
			info["is_center"] = center_cell == cell_index
			info["is_capital_district"] = is_cap
			info["is_covered"] = covered
			if custom_name.is_empty():
				custom_name = String(found.get("name_override", "")).strip_edges()

	if did > 0:
		var owner_slot := maxi(0, int(info.get("country_slot", 0)))
		swatch_col = Palette.fallback_color(did, owner_slot)
	if is_player_owned and bool(snap.get("ok", false)):
		district_count = int(snap.get("district_count", 0))
		district_limit = int(snap.get("district_limit", 1))
		var raw_list: Array = snap.get("districts", [])
		var c_slot := maxi(0, int(snap.get("country_slot", 0)))
		var buckets := Palette.assign_buckets_for_country(raw_list, c_slot, owner._map, country_facade)
		if did > 0 and buckets.has(did):
			swatch_col = Palette.color_for_bucket(int(buckets[did]))
		var tax_pol: Dictionary = country_facade.tax_policy_snapshot(country_handle) \
			if country_facade.has_method("tax_policy_snapshot") else {}
		var nat_defs := DistrictVM.extract_national_defaults(tax_pol)
		var nat_modes: PackedInt32Array = tax_pol.get("default_assessment_modes", PackedInt32Array())
		for raw_d in raw_list:
			if raw_d is Dictionary and int((raw_d as Dictionary).get("district_id", 0)) == did:
				var d_dict: Dictionary = raw_d
				district_cell_count = int(d_dict.get("cell_count", (d_dict.get("cells", PackedInt32Array()) as PackedInt32Array).size()))
				if custom_name.is_empty():
					custom_name = String(d_dict.get("name_override", "")).strip_edges()
				tax_summary = DistrictVM.summarize_district_tax(d_dict.get("tax_policy", {}), nat_defs, nat_modes)
				break
	if covered and district_cell_count <= 0 and center_cell >= 0:
		district_cell_count = 1

	var center_name := ""
	if center_cell >= 0 and owner._Overview_delegate != null:
		var cpop: Dictionary = owner._Overview_delegate._population_summary(owner, center_cell)
		if bool(cpop.get("settlement_name_active", false)):
			center_name = String(cpop.get("settlement_name", "")).strip_edges()
	var ordinals := DistrictNaming.country_ordinals(snap.get("districts", [])) \
		if bool(snap.get("ok", false)) else {}
	var disp_name := DistrictNaming.resolve_name(
		is_cap, custom_name, center_name, int(ordinals.get(did, 0))) if did > 0 else custom_name

	var rules: Dictionary = owner._Overview_delegate._market_snapshot(owner, cell_index) if is_player_owned else {}
	return {
		"market_scope": int(rules.get("market_scope", -1)),
		"family_count": int(rules.get("family_count", -1)),
		"family_limit": int(rules.get("family_limit", 4)),
		"family_remaining": int(rules.get("family_remaining", 0)),
		"cell": cell_index,
		"is_player_owned": is_player_owned,
		"is_covered": covered,
		"district_id": did,
		"district_name": disp_name,
		"center_cell": center_cell,
		"center_name": center_name,
		"district_cell_count": district_cell_count,
		"color": swatch_col,
		"is_center": bool(info.get("is_center", false)),
		"is_capital_district": is_cap,
		"capital_cell": int(country_summary.get("capital_cell", -1)),
		"has_custom_tax": bool(info.get("has_custom_tax", false)) or not bool(tax_summary.get("empty", true)),
		"tax_summary": tax_summary,
		"district_count": district_count,
		"district_limit": district_limit,
	}



static func drawn_cell_summary(owner: CellInspectorViewModel, cell: HexCell) -> Dictionary:
	return CellInspectorViewModel._Geography.drawn_cell_summary(cell,
		VisionSolver.displayed_fog_state(owner._map, int(cell.index)) == VisionSolver.FOG_UNEXPLORED)



static func live_patch_revision(owner: CellInspectorViewModel, cell: HexCell, current_tab: String,
		include_hashes: bool = true) -> Dictionary:
	if cell == null or owner._map == null:
		return {}
	var idx := int(cell.index)
	var tab_id := current_tab if current_tab != "" else "geography"
	var fog := VisionSolver.displayed_fog_state(owner._map, idx)
	var intel_visible := fog == VisionSolver.FOG_VISIBLE
	var population_summary := owner._Overview_delegate._population_summary(owner, idx) if intel_visible else {}
	var country_summary := owner._Overview_delegate._country_summary(owner, idx) if intel_visible else {}
	var revision := {
		"tab_id": tab_id,
		"selection_context": "%d/%d/%d/%d/%d/%d" % [
			fog,
			1 if bool(country_summary.get("owned", false)) else 0,
			int(country_summary.get("country_handle", -1)),
			1 if (intel_visible and owner._country_allows_treasury_construction(country_summary)) else 0,
			1 if bool(_military_action(owner, idx, intel_visible, LandformType.is_water(owner._landform(cell, idx))).get("available", false)) else 0,
			1 if owner.diplomacy_lock_reason.is_empty() else 0,
		],
		"tabs_signature": _tabs_signature(owner, cell, idx, intel_visible, population_summary),
		"population_summary": population_summary,
	}
	# Only population lists retain revision hashes across daily patches.
	if not include_hashes:
		return revision
	var local_army := LocalArmyPopulation.for_cell(owner, idx, owner._player_country_handle()) \
		if intel_visible else LocalArmyPopulation.empty_entry()
	var economy_segment := OverviewProjection.normalize_segment(owner.economy_segment()) \
		if tab_id == "economy" else ""
	var tax_policy_version := owner._cell_tax_policy_version(idx) \
		if intel_visible and (tab_id in ["population", "market", "buildings", "tax"] \
			or economy_segment in ["population", "market", "buildings"]) else -1
	# fog 参与哈希：视野状态一变，页签集合也变，面板必须整体重建而不是打补丁。
	var common_state := [
		owner._map.ecology_day if tab_id == "geography" and owner._map != null else -1,
		fog,
		idx,
		owner._Geography_delegate._terrain(owner, cell, idx),
		owner._landform(cell, idx),
		owner._temp(cell, idx),
		owner._Geography_delegate._moisture(owner, cell, idx),
		owner._elevation(cell, idx),
		owner._Geography_delegate._vitality(owner, cell, owner._landform(cell, idx)),
		bool(population_summary.get("ok", false)),
		int(population_summary.get("population", 0)),
		int(population_summary.get("cohort_count", 0)),
		int(population_summary.get("funds", 0)),
		int(population_summary.get("epoch_income", 0)),
		int(population_summary.get("epoch_expense", 0)),
		int(population_summary.get("state_day", -1)),
		int(population_summary.get("satisfaction_q16", 0)),
		# 页头「满意度」读的是格级综合值：它变了而生存没变时也必须打补丁。
		int(roundf(owner._Overview_delegate._cell_composite_satisfaction(owner, idx) * 1000.0)) if intel_visible else -1,
		int(population_summary.get("job_capacity", 0)),
		int(population_summary.get("jobs_filled", 0)),
		int(population_summary.get("employed_population", 0)),
		int(population_summary.get("unemployed_population", 0)),
		int(population_summary.get("carrying_k_eff", 0)),
		int(population_summary.get("food_access_q16", 0)),
		int(population_summary.get("prosperity_generation", 0)),
		int(population_summary.get("name_roll_generation", 0)),
		String(population_summary.get("settlement_name", "")),
		String(country_summary.get("country_name", "")),
		int(country_summary.get("cash", 0)),
		int(country_summary.get("nonzero_good_count", 0)),
		int(country_summary.get("technology_count", 0)),
		int(local_army.get("population", 0)),
		int(local_army.get("funds", 0)),
		int(local_army.get("army_count", 0)),
	]
	revision.merge({
		"common_hash": hash(common_state),
		"category_generation": int(population_summary.get(
			"settlement_generation", -1)) if tab_id == "population" \
			or economy_segment == "population" \
			else tax_policy_version \
			if tab_id in ["market", "buildings", "tax"] \
			or economy_segment in ["market", "buildings"] else -1,
		"tax_policy_version": tax_policy_version,
	})
	return revision



static func build_live_patch(owner: CellInspectorViewModel,
		cell: HexCell,
		current_tab: String,
		include_category: bool = true,
		population_summary_override: Dictionary = {},
		include_details: bool = true
) -> Dictionary:
	if cell == null or owner._map == null:
		return {}
	var idx := int(cell.index)
	var fog := VisionSolver.displayed_fog_state(owner._map, idx)
	if fog in [VisionSolver.FOG_UNAVAILABLE, VisionSolver.FOG_UNEXPLORED]:
		return CellInspectorViewModel._Geography.drawn_cell_summary(cell, fog == VisionSolver.FOG_UNEXPLORED)
	var intel_visible := fog == VisionSolver.FOG_VISIBLE
	var off := HexUtils.cube_to_offset(cell.q, cell.r)
	var terrain_v := owner._Geography_delegate._terrain(owner, cell, idx)
	var landform_v := owner._landform(cell, idx)
	var vegetation_v := owner._Geography_delegate._vegetation(owner, cell, idx)
	var cover_v := owner._cover(cell, idx)
	var temp := owner._temp(cell, idx)
	owner._Geography_delegate._record_temperature_sample(owner, idx, owner._Geography_delegate._current_sample_day(owner), temp)
	var moist := owner._Geography_delegate._moisture(owner, cell, idx)
	var base_moist := owner._Geography_delegate._base_moisture(owner, cell, idx)
	var elev := owner._elevation(cell, idx)
	var wf := owner._weather_field(cell, idx)
	var vitality := owner._Geography_delegate._vitality(owner, cell, landform_v)
	var snow := owner._Geography_delegate._snow_cover(owner, cell, idx)
	var is_water := LandformType.is_water(landform_v)
	var passable_land := TerrainType.is_passable_land(terrain_v)
	var habitability := owner._Geography_delegate._habitability_score(owner, temp, moist, vitality, elev, passable_land, is_water)
	var tab_id := current_tab if current_tab != "" else "geography"
	if not intel_visible:
		tab_id = "geography"
	var population_summary: Dictionary
	var country_summary := owner._Overview_delegate._country_summary(owner, idx) if intel_visible else {}
	var category: Dictionary
	if not intel_visible:
		if include_category:
			category = _geography_information_category(owner, cell, idx, terrain_v,
				landform_v, vegetation_v, cover_v, elev, temp, moist, base_moist,
				wf, snow, vitality, passable_land, is_water, intel_visible)
	elif tab_id == "population" or (tab_id == "economy" \
			and OverviewProjection.normalize_segment(owner.economy_segment()) == "population"):
		if include_category:
			# 列表 live patch 不拉需求预览和市场价；对象详情仍走完整 snapshot。
			population_summary = owner._Overview_delegate._population_snapshot(owner, idx, include_details)
			var market := owner._Overview_delegate._market_snapshot(owner, idx) if include_details else {}
			category = owner._population_category(population_summary, market, idx)
			category = owner._decorate_category_with_tax(idx, "population", category)
			if tab_id == "economy":
				category = OverviewProjection.attach_economy_chrome(category, "population")
			if bool(category.get("data_pending", false)):
				population_summary = owner._Overview_delegate._population_summary(owner, idx)
		else:
			population_summary = population_summary_override if not \
				population_summary_override.is_empty() else owner._Overview_delegate._population_summary(owner, idx)
	else:
		population_summary = owner._Overview_delegate._population_summary(owner, idx)
		if include_category:
			category = _geography_information_category(owner, cell, idx, terrain_v,
				landform_v, vegetation_v, cover_v, elev, temp, moist, base_moist,
				wf, snow, vitality, passable_land, is_water, intel_visible) if tab_id == "geography" \
				else owner.build_tab_category(cell, tab_id)
	if include_category and category.is_empty():
		tab_id = "geography"
		category = _geography_information_category(owner, cell, idx, terrain_v,
			landform_v, vegetation_v, cover_v, elev, temp, moist, base_moist,
			wf, snow, vitality, passable_land, is_water, intel_visible)
	var patch := {
		"header": owner._build_header(off, terrain_v, landform_v, country_summary,
			population_summary, intel_visible, owner._has_river(cell, idx)),
		"kpis": owner._kpis(intel_visible, temp, moist, habitability, is_water,
			population_summary, country_summary, idx),
		"diplomacy_action": _diplomacy_action(
			owner, intel_visible, country_summary),
		"construction_action": _construction_action(
			owner, idx, intel_visible, is_water, country_summary),
		"military_action": _military_action(
			owner, idx, intel_visible, is_water),
		"tab_id": tab_id,
	}
	if include_category:
		patch["category"] = category
	return patch


static func _geography_information_category(owner: CellInspectorViewModel,
		cell: HexCell,
		idx: int,
		terrain_v: int,
		landform_v: int,
		vegetation_v: int,
		cover_v: int,
		elev: float,
		temp: float,
		moist: float,
		base_moist: float,
		wf: Dictionary,
		snow: float,
		vitality: float,
		passable_land: bool,
		is_water: bool,
		intel_visible: bool
) -> Dictionary:
	var geography = owner._geography_category(
		cell, idx, terrain_v, elev, passable_land, is_water, landform_v, vegetation_v, cover_v)
	var climate = owner._Overview_delegate._climate_category(owner, cell, idx, temp, moist, base_moist, wf)
	var hydrology = owner._Overview_delegate._hydrology_category(owner, cell, idx, wf, snow, is_water)
	var ecology = owner._Overview_delegate._ecology_category(owner, cell, idx, vegetation_v, vitality)
	if is_water:
		ecology["gauges"] = []
		ecology["metrics"] = (ecology.get("metrics", []) as Array).slice(0, 1)
	var physical_metrics = [
		{"id": "geography_landform", "title": "地貌", "value": LandformType.name_cn(landform_v), "subtitle": "", "accent": UITokens.GEO, "icon": "geo"},
	]
	physical_metrics.append_array(geography.get("metrics", []))
	if cover_v != CoverType.CV.NONE:
		physical_metrics.append({"id": "geography_cover", "title": "地表覆盖", "value": CoverType.name_cn(cover_v), "subtitle": "", "accent": UITokens.WATER, "icon": "surface"})
	# Keep the legacy metric id for live-patch compatibility, but render the
	# value in the climate section under its actual biome/climate-zone meaning.
	var climate_metrics: Array = [
		{"id": "geography_terrain", "title": "气候区", "value": TerrainType.terrain_name_cn(terrain_v), "subtitle": "", "accent": UITokens.CLIMATE, "icon": "climate"},
		{"id": "climate_weather", "title": "当前天气", "value": owner._Geography_delegate._weather_name(owner, cell, idx), "subtitle": "", "accent": UITokens.WATER, "icon": "weather"},
	]
	climate_metrics.append_array(climate.get("metrics", []))
	climate_metrics.append_array(hydrology.get("metrics", []))
	var climate_gauges: Array = climate.get("gauges", []).duplicate()
	climate_gauges.append_array(hydrology.get("gauges", []))
	var category = {
		"sections": [
			{
				"id": "physical_geography",
				"title": "地貌与地表",
				"icon": "geo",
				"accent": UITokens.GEO,
				"insights": geography.get("insights", []),
				"metrics": physical_metrics,
				"gauges": geography.get("gauges", []),
			},
			{
				"id": "climate_hydrology",
				"title": "气候与水文",
				"icon": "water",
				"accent": UITokens.WATER,
				"metrics": climate_metrics,
				"gauges": climate_gauges,
				"charts": climate.get("charts", []),
			},
			{
				"id": "vegetation_ecology",
				"title": "植被与生态",
				"icon": "eco",
				"accent": UITokens.ECO,
				"collapsed": true,
				"insights": ecology.get("insights", []),
				"metrics": ecology.get("metrics", []),
				"gauges": ecology.get("gauges", []),
				"charts": ecology.get("charts", []),
			},
		],
	}
	# Resolve observer technologies and building availability once per projection.
	var visibility: Dictionary = owner._resource_visibility_context(idx)
	_append_bio_facts_to_geography(owner, category, idx, visibility)
	if intel_visible:
		_append_resources_to_geography(owner, category, idx, is_water, visibility)
	return category


static func _append_resources_to_geography(owner: CellInspectorViewModel, category: Dictionary, idx: int,
		is_water: bool, visibility: Dictionary) -> void:
	var resource_section = owner._resources_category(
		owner._resource_state(idx, is_water, visibility), visibility)
	if resource_section.is_empty():
		return
	resource_section["id"] = "natural_resources"
	resource_section["title"] = "自然资源"
	resource_section["icon"] = "resource"
	resource_section["accent"] = UITokens.RESOURCE
	if resource_section.has("resource_rows"):
		var any_change = false
		for row in resource_section["resource_rows"]:
			var delta_text := String((row as Dictionary).get("delta", "")).strip_edges()
			if not delta_text.is_empty() and delta_text != "—":
				any_change = true
				break
		var columns = [{"text": "丰度", "width": 40.0}, {"text": "储量", "width": 80.0}]
		if any_change:
			columns.append({"text": "日变化", "width": 64.0})
		else:
			for row in resource_section["resource_rows"]:
				(row as Dictionary)["delta"] = ""
				(row as Dictionary)["show_delta_col"] = false
		resource_section["list_header"] = {"lead": "资源", "indent": 37.0, "columns": columns}
	var sections: Array = category.get("sections", [])
	sections.insert(mini(1, sections.size()), resource_section)
	category["sections"] = sections


## 本地物种是当前占领层目击，会随气候、植被、承载储量和人类活动变化。
## 不是可采集储量；国家知识另计，局部灭绝不会撤销已发现证据。

static func _append_bio_facts_to_geography(owner: CellInspectorViewModel, category: Dictionary, idx: int,
		visibility: Dictionary) -> void:
	var badges = owner._cell_bio_badges(idx, visibility)
	if badges.is_empty():
		return
	var section = {
		"id": "biogeography",
		"title": "本地物种",
		"icon": "crop",
		"accent": UITokens.ECO,
		"collapsed": true,
		"summary": "%d 种" % badges.size(),
		"badges": badges,
	}
	var sections: Array = category.get("sections", [])
	sections.append(section)
	category["sections"] = sections


static func _construction_action(owner: CellInspectorViewModel, cell_idx: int,
		intel_visible: bool, is_water: bool, country_summary: Dictionary) -> Dictionary:
	var owned := bool(country_summary.get("owned", false))
	var player_handle := int(owner._player_country_handle())
	var player_owned := owned and player_handle > 0 \
		and int(country_summary.get("country_handle", 0)) == player_handle
	var regime_allowed := player_owned \
		and owner._country_allows_treasury_construction(country_summary)
	var available := intel_visible and not is_water and player_owned and (regime_allowed \
		or owner._Construction_delegate._construction_military_count(owner) > 0)
	return {
		"available": available,
		"player_owned": intel_visible and not is_water and player_owned,
		"regime_allowed": regime_allowed,
		"target_cell": cell_idx,
	}


static func _military_action(owner: CellInspectorViewModel, cell_idx: int,
		intel_visible: bool, is_water: bool) -> Dictionary:
	var available := intel_visible and owner.military_available \
		and not is_water and owner._military_facade() != null
	return {
		"available": available,
		"target_cell": cell_idx,
	}



static func build_tab_category(owner: CellInspectorViewModel, cell: HexCell, tab_id: String) -> Dictionary:
	if cell == null or owner._map == null:
		return {}
	var idx := int(cell.index)
	var fog := VisionSolver.displayed_fog_state(owner._map, idx)
	if fog <= VisionSolver.FOG_UNEXPLORED or (fog != VisionSolver.FOG_VISIBLE and tab_id != "geography"):
		owner._category_cache.clear()
		return {}
	if idx != owner._category_cache_cell:
		owner._category_cache_cell = idx
		owner._category_cache.clear()
	var category := owner._build_tab_category(cell, tab_id)
	if bool(category.get("data_pending", false)):
		var cached: Dictionary = owner._category_cache.get(tab_id, {})
		if not cached.is_empty():
			category = cached.duplicate(true)
			category["data_pending"] = true
	elif not category.is_empty():
		owner._category_cache[tab_id] = category.duplicate(true)
	return category



static func _build_tab_category(owner: CellInspectorViewModel, cell: HexCell, tab_id: String) -> Dictionary:
	if cell == null or owner._map == null:
		return {}
	var idx := int(cell.index)
	# 兜底：页签栏本来就不会给出被门控掉的页签，但延迟请求可能跨越一次视野变化。
	var fog := VisionSolver.displayed_fog_state(owner._map, idx)
	if fog <= VisionSolver.FOG_UNEXPLORED or (fog != VisionSolver.FOG_VISIBLE and tab_id != "geography"):
		return {}
	match tab_id:
		"overview":
			var overview_country := owner._Overview_delegate._country_summary(owner, idx)
			return OverviewProjection.build_overview(owner, idx,
				_build_admin_district_card(owner, idx, overview_country))
		"economy":
			return _economy_category(owner, cell, idx)
		"population":
			return owner._decorate_category_with_tax(idx, tab_id,
				owner._population_category(owner._Overview_delegate._population_snapshot(owner, idx), owner._Overview_delegate._market_snapshot(owner, idx), idx))
		"families":
			return owner._family_category(owner._Overview_delegate._family_cell_snapshot(owner, idx))
		"market":
			return owner._decorate_category_with_tax(idx, tab_id,
				owner._market_category(
					owner._Overview_delegate._market_snapshot(owner, idx),
					owner._Overview_delegate._building_snapshot(owner, idx)))
		"buildings":
			return owner._decorate_category_with_tax(idx, tab_id,
				owner._building_category(owner._Overview_delegate._building_snapshot(owner, idx), idx))
		"natural_resources":
			var visibility := owner._resource_visibility_context(idx)
			return owner._resources_category(owner._resource_state(
				idx, LandformType.is_water(owner._landform(cell, idx)), visibility),
				visibility)
		"military":
			return owner._military_category(idx) if owner.military_available else {}
		"tax":
			return owner.TaxProjection._build_tax_hub_category(owner, idx)
		"geography":
			var terrain_v := owner._Geography_delegate._terrain(owner, cell, idx)
			var landform_v := owner._landform(cell, idx)
			var vegetation_v := owner._Geography_delegate._vegetation(owner, cell, idx)
			var cover_v := owner._cover(cell, idx)
			var temp := owner._temp(cell, idx)
			var moist := owner._Geography_delegate._moisture(owner, cell, idx)
			var base_moist := owner._Geography_delegate._base_moisture(owner, cell, idx)
			var elev := owner._elevation(cell, idx)
			var is_water := LandformType.is_water(landform_v)
			var category := _geography_information_category(
				owner, cell, idx, terrain_v, landform_v, vegetation_v, cover_v, elev,
				temp, moist, base_moist, owner._weather_field(cell, idx),
				owner._Geography_delegate._snow_cover(owner, cell, idx), owner._Geography_delegate._vitality(owner, cell, landform_v),
				TerrainType.is_passable_land(terrain_v), is_water, fog == VisionSolver.FOG_VISIBLE)
			return category
	return {}


static func _visible_tabs(owner: CellInspectorViewModel, idx: int, intel_visible: bool,
		is_water: bool, population_summary: Dictionary) -> Array:
	var tabs: Array = []
	if not intel_visible:
		tabs.append({"id": "geography", "label": "地理", "icon": "geo"})
		return tabs
	if _overview_visible(owner, idx, population_summary):
		tabs.append({"id": "overview", "label": "总览", "icon": "summary.overview"})
	tabs.append({"id": "geography", "label": "地理", "icon": "geo"})
	tabs.append({"id": "economy", "label": "经济", "icon": "metric.goods"})
	tabs.append({"id": "families", "label": "家族", "icon": "family.house"})
	# 军事页已迁至左侧边槽动作工作区（见 military_action），顶栏仅保留信息类页签。
	return tabs


static func _overview_visible(owner: CellInspectorViewModel, idx: int,
		population_summary: Dictionary) -> bool:
	if int(population_summary.get("population", 0)) > 0:
		return true
	var market: Dictionary = owner._Overview_delegate._market_snapshot(owner, idx)
	if not owner._snapshot_pending(market) and OverviewProjection.market_has_activity(market):
		return true
	var buildings: Dictionary = owner._Overview_delegate._building_snapshot(owner, idx)
	return not owner._snapshot_pending(buildings) and OverviewProjection.buildings_present(buildings)


static func _tabs_signature(owner: CellInspectorViewModel, cell: HexCell, idx: int,
		intel_visible: bool, population_summary: Dictionary) -> String:
	var tabs := _visible_tabs(owner, idx, intel_visible,
		LandformType.is_water(owner._landform(cell, idx)), population_summary)
	var ids := PackedStringArray()
	for raw in tabs:
		ids.append(String((raw as Dictionary).get("id", "")))
	return "|".join(ids)


static func _has_tab(tabs: Array, tab_id: String) -> bool:
	for raw in tabs:
		if String((raw as Dictionary).get("id", "")) == tab_id:
			return true
	return false


static func _economy_category(owner: CellInspectorViewModel, cell: HexCell, idx: int) -> Dictionary:
	var segment := OverviewProjection.normalize_segment(owner.economy_segment())
	var category: Dictionary = {}
	match segment:
		"market":
			category = owner._decorate_category_with_tax(idx, "market",
				owner._market_category(
					owner._Overview_delegate._market_snapshot(owner, idx),
					owner._Overview_delegate._building_snapshot(owner, idx)))
		"buildings":
			category = owner._decorate_category_with_tax(idx, "buildings",
				owner._building_category(owner._Overview_delegate._building_snapshot(owner, idx), idx))
		_:
			category = owner._decorate_category_with_tax(idx, "population",
				owner._population_category(
					owner._Overview_delegate._population_snapshot(owner, idx),
					owner._Overview_delegate._market_snapshot(owner, idx), idx))
	return OverviewProjection.attach_economy_chrome(category, segment)


static func _diplomacy_action(owner: CellInspectorViewModel, intel_visible: bool,
		country_summary: Dictionary) -> Dictionary:
	if not intel_visible or not bool(country_summary.get("owned", false)):
		return {"visible": false, "available": false}
	var handle := int(country_summary.get("country_handle", 0))
	var slot := int(country_summary.get("country_slot", -1))
	var player_handle := int(owner._player_country_handle())
	if handle <= 0 and slot < 0:
		return {"visible": false, "available": false}
	if player_handle > 0 and handle == player_handle:
		return {"visible": false, "available": false}
	var country_name := String(country_summary.get("country_name", "")).strip_edges()
	var lock_reason := String(owner.diplomacy_lock_reason).strip_edges()
	return {
		"visible": true,
		"available": lock_reason.is_empty(),
		"country_handle": handle,
		"country_slot": slot,
		"country_name": country_name,
		"reason": lock_reason,
	}
