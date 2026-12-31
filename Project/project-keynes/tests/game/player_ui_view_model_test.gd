extends SceneTree


class CountingEconomyFacade extends RefCounted:
	var summary_calls := 0
	var population_calls := 0
	var market_calls := 0
	var building_calls := 0
	var settlement_generation := 7
	var population := 100

	func population_cell_summary(_cell_idx: int) -> Dictionary:
		summary_calls += 1
		return {"ok": true, "population": population, "cohort_count": 1,
			"settlement_generation": settlement_generation,
			"prosperity_name": "乡村",
			"settlement_name_active": true,
			"settlement_name": "长安"}

	func population_cell_snapshot(_cell_idx: int, _include_details: bool = true) -> Dictionary:
		population_calls += 1
		return {"ok": false}

	func market_cell_snapshot(_cell_idx: int) -> Dictionary:
		market_calls += 1
		return {"ok": false}

	func building_cell_snapshot(_cell_idx: int) -> Dictionary:
		building_calls += 1
		return {"ok": false}


class CountingGenerator extends RefCounted:
	var facade := CountingEconomyFacade.new()

	func get_economy_facade():
		return facade


class EmploymentParityFacade extends RefCounted:
	var include_summary_fields := true

	func population_cell_summary(_cell_idx: int) -> Dictionary:
		return {
			"ok": true,
			"population": 44,
			"cohort_count": 2,
			"job_capacity": 44,
			"jobs_filled": 43,
			"job_openings": 1,
			"employed_population": 43,
			"unemployed_population": 1,
			"settlement_generation": 3,
			"prosperity_name": "聚落",
			"settlement_name_active": true,
			"settlement_name": "罗马",
		}

	func population_cell_snapshot(_cell_idx: int, _include_details: bool = true) -> Dictionary:
		var out := {
			"ok": true,
			"population": 44,
			"cohort_count": 2,
			"job_capacity": 44,
			"jobs_filled": 43,
			"job_openings": 1,
			"settlement_generation": 3,
			"prosperity_name": "聚落",
			"settlement_name_active": true,
			"settlement_name": "罗马",
			"populations": PackedInt64Array([21, 23]),
			"profession_ids": PackedInt32Array([0, 0]),
			"ethnicity_ids": PackedInt32Array([0, 0]),
			"owner_employed_by_cohort": PackedInt64Array([10, 0]),
			"employee_employed_by_cohort": PackedInt64Array([11, 22]),
			"unemployed_by_cohort": PackedInt64Array([0, 1]),
		}
		if include_summary_fields:
			out["employed_population"] = 43
			out["unemployed_population"] = 1
		return out


class EmploymentParityGenerator extends RefCounted:
	var facade := EmploymentParityFacade.new()

	func get_economy_facade():
		return facade


class ProfessionUnlockFacade extends RefCounted:
	func building_cell_snapshot(_cell_idx: int) -> Dictionary:
		return {
			"ok": true,
			"building_type_ids": PackedStringArray(["gathering_ground"]),
			"building_technology_available": PackedByteArray([1]),
			"building_construction_available": PackedByteArray([1]),
			"building_counts_by_type": PackedInt64Array([1]),
			"building_owner_profession_ids": PackedInt32Array([0]),
			"building_employee_offsets": PackedInt32Array([0, 0]),
			"building_employee_profession_ids": PackedInt32Array(),
			"profession_stable_ids": PackedStringArray([
				"forager", "ai_researcher"]),
		}

	func market_cell_snapshot(_cell_idx: int) -> Dictionary:
		return {
			"ok": true,
			"good_ids": PackedStringArray(["unlocked_good", "locked_good"]),
			"good_technology_available": PackedByteArray([1, 0]),
		}

	func native_catalog() -> Dictionary:
		return {
			"need_ids": PackedStringArray(["unlocked_need", "locked_need"]),
			"good_ids": PackedStringArray(["unlocked_good", "locked_good"]),
			"need_stable_ids": PackedInt32Array([0, 1]),
			"need_variant_offsets": PackedInt32Array([0, 1, 2]),
			"variant_component_offsets": PackedInt32Array([0, 1, 2]),
			"component_good_ids": PackedInt32Array([0, 1]),
		}

	func population_cell_snapshot(_cell_idx: int,
			_include_details: bool = true) -> Dictionary:
		return {
			"ok": true,
			"profession_stable_ids": PackedStringArray([
				"forager", "ai_researcher"]),
			"profession_technology_available": PackedByteArray([1, 1]),
			"profession_ids": PackedInt32Array([0]),
		}


class ProfessionUnlockGenerator extends RefCounted:
	func get_economy_facade():
		return ProfessionUnlockFacade.new()


class TradeOrderTestFacade extends RefCounted:
	var orders_calls := 0
	var summary_calls: Array[int] = []
	var good_ids_value := PackedStringArray(["gathered_plants", "cloth"])
	var order_generation := 7
	var order_sample_day := 10
	var order_total := 2
	var recent_orders: Dictionary = {}

	func good_ids() -> PackedStringArray:
		return good_ids_value

	func population_cell_summary(cell_idx: int) -> Dictionary:
		summary_calls.append(cell_idx)
		return {"ok": true, "population": 50, "cohort_count": 1,
			"settlement_name_active": true,
			"settlement_name": "洛阳" if cell_idx == 1 else "长安"}

	func market_cell_snapshot(_cell_idx: int) -> Dictionary:
		return {
			"ok": true, "market_id": 0,
			"good_ids": good_ids_value,
			"good_technology_available": PackedByteArray([1, 1]),
			"good_trade_enabled": PackedByteArray([1, 1]),
			"stock": PackedInt64Array([1000, 0]),
			"price": PackedInt32Array([10000, 10000]),
			"demand_ema": PackedInt64Array([0, 0]),
			"business_demand_ema": PackedInt64Array([0, 0]),
			"offered_supply_ema": PackedInt64Array([0, 0]),
			"cost_anchor_price": PackedInt32Array([0, 0]),
			"shortage_q16": PackedInt32Array([0, 0]),
			"trade_inbound": PackedInt64Array([0, 0]),
			"trade_outbound": PackedInt64Array([0, 0]),
			"trade_import_ema": PackedInt64Array([0, 0]),
			"trade_export_ema": PackedInt64Array([0, 0]),
			"merchant_cash": 0,
			"merchant_trade_sale_cash": 0,
			"merchant_trade_purchase_cash": 0,
			"economy_generation": order_generation,
			"sample_day": order_sample_day,
		}

	func trade_orders_for_cell(_cell_idx: int, offset: int, limit: int,
			good_index: int = -1) -> Dictionary:
		orders_calls += 1
		if good_index < 0:
			return {"ok": false, "reason": "good_out_of_range", "total": 0}
		var total := order_total
		var begin := mini(offset, total)
		var ids := PackedInt64Array()
		var directions := PackedInt32Array()
		var sources := PackedInt32Array()
		var destinations := PackedInt32Array()
		var departures := PackedInt64Array()
		var arrivals := PackedInt64Array()
		var cash := PackedInt64Array()
		var capacity := PackedInt64Array()
		var states := PackedByteArray()
		var delivered := PackedByteArray()
		var flags := PackedByteArray()
		var line_offsets := PackedInt32Array([0])
		var line_goods := PackedInt32Array()
		var line_quantities := PackedInt64Array()
		var line_prices := PackedInt32Array()
		var line_dest_prices := PackedInt32Array()
		var line_base := PackedInt64Array()
		var line_flags := PackedByteArray()
		if begin == 0 and limit >= 2 and total >= 2:
			ids = PackedInt64Array([101, 102])
			directions = PackedInt32Array([1, -1])
			sources = PackedInt32Array([1, 0])
			destinations = PackedInt32Array([0, 1])
			departures = PackedInt64Array([8, 8])
			arrivals = PackedInt64Array([12, 11])
			cash = PackedInt64Array([10000, 20000])
			capacity = PackedInt64Array([3, 5])
			states = PackedByteArray([0, 0])
			delivered = PackedByteArray([0, 0])
			flags = PackedByteArray([0, 1])
			line_offsets = PackedInt32Array([0, 1, 2])
			line_goods = PackedInt32Array([good_index, good_index])
			line_quantities = PackedInt64Array([3000, 4000])
			line_prices = PackedInt32Array([10000, 20000])
			line_dest_prices = PackedInt32Array([15000, 25000])
			line_base = PackedInt64Array([30000, 80000])
			line_flags = PackedByteArray([0, 1])
		var resp := {
			"ok": true, "total": total, "page_begin": begin,
			"offset": offset, "limit": limit,
			"has_more": begin + ids.size() < total,
			"sample_day": order_sample_day,
			"economy_generation": order_generation,
			"good_index": good_index,
			"order_ids": ids, "directions": directions,
			"source_cells": sources, "destination_cells": destinations,
			"departure_days": departures, "arrival_days": arrivals,
			"cash_escrow": cash, "capacity_work": capacity,
			"states": states, "cargo_delivered": delivered,
			"order_flags": flags, "line_offsets": line_offsets,
			"line_good_ids": line_goods,
			"line_quantities": line_quantities,
			"line_unit_prices": line_prices,
			"line_destination_prices": line_dest_prices,
			"line_base_values": line_base, "line_flags": line_flags,
		}
		if not recent_orders.is_empty() and begin == 0:
			resp.merge(recent_orders, true)
		return resp


class TradeOrderTestCountryFacade extends RefCounted:
	var cell_summary_calls: Array[int] = []
	var district_info_calls: Array[int] = []
	var districts_snapshot_calls := 0

	func cell_summary(cell_idx: int) -> Dictionary:
		cell_summary_calls.append(cell_idx)
		return {
			"ok": true,
			"owned": true,
			"country_handle": 7,
			"country_name": "神国",
			"capital_cell": 0,
		}

	func cell_district_info(cell_idx: int) -> Dictionary:
		district_info_calls.append(cell_idx)
		return {
			"ok": true,
			"is_covered": true,
			"district_id": 2,
			"country_handle": 7,
			"center_cell": cell_idx,
			"is_capital_district": false,
		}

	func districts_snapshot(_country_handle: int) -> Dictionary:
		districts_snapshot_calls += 1
		return {
			"ok": true,
			"districts": [
				{"district_id": 1, "center_cell": 0, "is_capital": true},
				{"district_id": 2, "center_cell": 1, "is_capital": false},
			],
		}


class TradeOrderTestGenerator extends RefCounted:
	var facade := TradeOrderTestFacade.new()
	var country_facade = null

	func get_economy_facade():
		return facade

	func get_country_facade():
		return country_facade


class PlayerDiscoveryCountryFacade extends RefCounted:
	var owned_cells := {}
	var countries := {}

	func cell_summary(cell_idx: int) -> Dictionary:
		if owned_cells.has(cell_idx):
			return {
				"ok": true,
				"owned": true,
				"country_handle": int(owned_cells[cell_idx]),
				"country_name": "新国家",
			}
		return {
			"ok": true,
			"owned": false,
			"country_handle": 0,
			"country_name": "无主之地",
		}

	func snapshot(handle: int) -> Dictionary:
		return countries.get(handle, {"ok": false})


class PlayerDiscoveryGenerator extends RefCounted:
	var country := PlayerDiscoveryCountryFacade.new()
	var start_cell := 0

	func get_country_facade():
		return country

	func gameplay_start_report() -> Dictionary:
		return {"ok": true, "cell": start_cell}


class ConstructionRecipeEconomy extends RefCounted:
	func building_placement_spec(building_id: StringName) -> Dictionary:
		if String(building_id) != "timber_collector":
			return {"ok": false}
		return {
			"ok": true,
			"input_good_ids": PackedStringArray(["tools"]),
			"input_quantities": PackedInt64Array([200]),
			"input_candidate_offsets": PackedInt32Array([0, 4]),
			"input_candidate_good_ids": PackedStringArray([
				"copper_tools", "chipped_stone_tools", "precision_tools", "tools"]),
			"input_candidate_efficiency_q16": PackedInt32Array([
				42598, 32768, 98304, 65536]),
			"output_good_ids": PackedStringArray(["logs"]),
			"output_quantities": PackedInt64Array([7090]),
		}

	func building_job_spec(_building_id: StringName) -> Dictionary:
		return {
			"ok": true,
			"owner_profession": "forager",
			"owner_slots": 2,
			"employee_professions": PackedStringArray(),
			"employee_slots": PackedInt64Array(),
		}

	func profession_display_name(profession_id: StringName) -> String:
		return "采集者" if String(profession_id) == "forager" else String(profession_id)


func _initialize() -> void:
	var failures := PackedStringArray()
	var map := MapData.new(1, 1)
	map.res_timber_reserve_arr = PackedFloat32Array([12500.0])
	map.res_iron_ore_reserve_arr = PackedFloat32Array([10000.0])
	map.res_pasture_reserve_arr = PackedFloat32Array([80.0])

	var cell := HexCell.new(0, 0)
	cell.index = 0
	cell.terrain = TerrainType.TERRAIN.PLAIN
	cell.landform = LandformType.LF.PLAIN
	cell.vegetation = VegetationType.VEG.TEMPERATE_GRASSLAND
	cell.base_vegetation = VegetationType.VEG.TEMPERATE_GRASSLAND
	cell.cover = CoverType.CV.NONE
	cell.elevation = 0.55
	cell.moisture = 0.58
	cell.base_moisture = 0.50
	cell.temperature = 0.52
	cell.vegetation_vitality = 0.72
	_seed_research_signals(map, 0, PackedStringArray([
		"bio.maize", "bio.wheat", "bio.rice", "resource.timber", "landform.grassland"]),
		PackedInt32Array([1, 1, 0, 1, 1]))

	var view_model := CellInspectorViewModel.new()
	view_model.set_context(map, null, null, null, 0.42, 22.0)
	var before_reserve := float(map.res_timber_reserve_arr[0])
	var model := view_model.build(cell)
	var counting_generator := CountingGenerator.new()
	var lazy_view_model := CellInspectorViewModel.new()
	lazy_view_model.set_context(map, counting_generator, null, null, 0.42, 22.0)
	var first_dossier := lazy_view_model.build(cell)
	if first_dossier.default_tab != "overview" or first_dossier.categories.size() != 2 \
			or not first_dossier.categories.has_all(["overview", "geography"]) \
			or first_dossier.tabs.map(func(tab): return tab.id) != ["overview", "geography", "economy", "families"] \
			or counting_generator.facade.summary_calls != 1 or counting_generator.facade.population_calls != 0 \
			or counting_generator.facade.market_calls != 1 or counting_generator.facade.building_calls != 1:
		failures.append("settled overview must read ranks once without building a population detail")
	lazy_view_model.set_economy_segment("market")
	var goods_tab := lazy_view_model.build_tab_category(cell, "economy")
	if goods_tab.economy_segment != "market" or goods_tab.economy_segments != [
			{"id":"population", "label":"人口"}, {"id":"market", "label":"物资"}, {"id":"buildings", "label":"建筑"}] \
			or counting_generator.facade.market_calls != 2 or counting_generator.facade.population_calls != 0 \
			or counting_generator.facade.building_calls != 2:
		failures.append("market segment must read goods and local production costs once, not population")
	lazy_view_model.set_economy_segment("population")
	var population_revision := lazy_view_model.live_patch_revision(cell, "population")
	var population_patch := lazy_view_model.build_live_patch(
		cell, "population", false, population_revision.get("population_summary", {}))
	if int(population_revision.get("category_generation", -1)) != 7 \
			or population_patch.has("category") \
			or counting_generator.facade.population_calls != 0 \
			or counting_generator.facade.market_calls != 2 or counting_generator.facade.building_calls != 2:
		failures.append("population generation gate queried or built unchanged detail")
	var common_hash_before := int(population_revision.get("common_hash", 0))
	counting_generator.facade.population = 101
	var changed_revision := lazy_view_model.live_patch_revision(cell, "population")
	if int(changed_revision.get("common_hash", 0)) == common_hash_before \
			or int(changed_revision.get("category_generation", -1)) != 7:
		failures.append("population common hash did not track rendered summary independently")
	lazy_view_model.build_live_patch(cell, "population", true)
	if counting_generator.facade.population_calls != 1 \
			or counting_generator.facade.market_calls != 3 or counting_generator.facade.building_calls != 2:
		failures.append("dirty population generation did not build both detail snapshots")
	lazy_view_model.build_live_patch(cell, "population", true, {}, false)
	if counting_generator.facade.population_calls != 2 \
			or counting_generator.facade.market_calls != 3 or counting_generator.facade.building_calls != 2:
		failures.append("population list live patch queried market demand detail")
	var named_model := lazy_view_model.build(cell)
	if String(named_model.get("header", {}).get("title", "")) != "长安 · 乡村":
		failures.append("named settlement header did not replace terrain title")

	if model.is_empty():
		failures.append("view model returned an empty model")
	if String(model.get("header", {}).get("subtitle", "")).contains("cube"):
		failures.append("player header still exposes debug cube text")
	if String(model.get("header", {}).get("subtitle", "")).contains("档案 #"):
		failures.append("player header still exposes a redundant dossier number")
	var header_title := String(model.get("header", {}).get("title", ""))
	if header_title.contains("气候区"):
		failures.append("player header still exposes a redundant climate-zone label")
	if not header_title.contains(TerrainType.terrain_name_cn(int(cell.terrain))):
		failures.append("player header does not show the biome name")
	var tabs: Array = model.get("tabs", [])
	var expected_tabs := ["geography", "economy", "families"]
	var expected_labels := ["地理", "经济", "家族"]
	if tabs.size() != expected_tabs.size(): failures.append("unexpected unsettled dossier tabs")
	for i in range(expected_tabs.size()):
		if i >= tabs.size() or String(tabs[i].get("id", "")) != expected_tabs[i] \
				or String(tabs[i].get("label", "")) != expected_labels[i]:
			failures.append("dossier tab order or label mismatch at %d" % i)
	if UITokens.format_compact_number_cn(12500.0, 2) != "1.25万":
		failures.append("Chinese compact number formatting regressed")

	if model.has("summary_cards") or model.has("score"):
		failures.append("dossier model still carries the retired gauge/summary cards")
	var kpis: Array = model.get("kpis", [])
	if kpis.size() != 4:
		failures.append("KPI band should hold exactly four facts: %d" % kpis.size())
	for raw in kpis:
		var kpi: Dictionary = raw
		if String(kpi.get("id", "")).is_empty() or String(kpi.get("title", "")).is_empty():
			failures.append("KPI missing stable id or title")
		if _is_legacy_icon(String(kpi.get("icon", ""))):
			failures.append("KPI still uses a legacy Unicode icon")
		if String(kpi.get("kind", "")) == "text" and String(kpi.get("text", "")).is_empty():
			failures.append("text KPI %s has no text" % String(kpi.get("id", "")))
		if String(kpi.get("title", "")).length() > 4:
			failures.append("KPI label too long for the narrow band: %s" % String(kpi.get("title", "")))
	var expected_kpis := ["kpi_population", "kpi_gdp", "kpi_satisfaction", "kpi_jobs"] \
		if not _find_by_id(kpis, "kpi_population").is_empty() \
		else ["kpi_suitability", "kpi_climate", "kpi_owner"]
	for kpi_id in expected_kpis:
		if _find_by_id(kpis, kpi_id).is_empty():
			failures.append("KPI band missing %s" % kpi_id)
	if _find_by_id(kpis, "kpi_population").is_empty() \
			and _find_by_id(kpis, "kpi_carrying").is_empty() \
			and _find_by_id(kpis, "kpi_resource").is_empty():
		failures.append("unsettled KPI band should show carrying capacity or the main resource")
	var named_kpis: Array = named_model.get("kpis", [])
	if _find_by_id(named_kpis, "kpi_population").is_empty() \
			or _find_by_id(named_kpis, "kpi_gdp").is_empty():
		failures.append("settled cell did not switch the KPI band to livelihood facts")
	# 页头四格只有 100px 宽，标签必须短到能挤在图标右边；顺序与措辞是玩家可读性的契约。
	var settled_titles := []
	for raw in named_kpis:
		settled_titles.append(String((raw as Dictionary).get("title", "")))
	if settled_titles != ["人口", "GDP", "满意度", "就业率"]:
		failures.append("settled KPI band labels drifted: %s" % str(settled_titles))
	var header_kicker := String(model.get("header", {}).get("kicker", ""))
	var cell_offset := HexUtils.cube_to_offset(cell.q, cell.r)
	var expected_header_kicker := "区域 %d, %d" % [cell_offset.x + 1, cell_offset.y + 1]
	if header_kicker != expected_header_kicker:
		failures.append("header kicker should carry the dossier region label")
	var unexplored: Dictionary = view_model._build_unexplored_model(cell) \
		if view_model.has_method("_build_unexplored_model") else {}
	if not unexplored.is_empty() and not (unexplored.get("kpis", []) as Array).is_empty():
		failures.append("unexplored dossier should not render KPIs")

	var categories: Dictionary = model.get("categories", {})
	if categories.size() != 1 or not categories.has("geography"):
		failures.append("initial dossier model eagerly built hidden tab data")
	for lazy_tab in ["population", "families", "market", "buildings"]:
		categories[lazy_tab] = view_model.build_tab_category(cell, lazy_tab)
	for banned in ["原生", "MarketStore", "测试人口", "硬前置", "揭示证据", "安全边界", "中性环境"]:
		if _player_text_contains(categories, banned) or _player_text_contains(model, banned):
			failures.append("player copy still contains '%s'" % banned)
	var geography: Dictionary = categories.get("geography", {})
	var physical: Dictionary = _find_section(geography.get("sections", []), "physical_geography")
	var climate: Dictionary = _find_section(geography.get("sections", []), "climate_hydrology")
	var ecology: Dictionary = _find_section(geography.get("sections", []), "vegetation_ecology")
	var biogeography: Dictionary = _find_section(geography.get("sections", []), "biogeography")
	if physical.is_empty() or climate.is_empty() or ecology.is_empty():
		failures.append("geography tab is missing grouped sections")
	if bool(physical.get("collapsed", false)):
		failures.append("landform section should stay expanded by default")
	if bool(climate.get("collapsed", false)):
		failures.append("climate section carries the key temperature/moisture facts and should start expanded")
	if not bool(ecology.get("collapsed", false)):
		failures.append("ecology details should start collapsed")
	var section_order := PackedStringArray()
	for raw_section in geography.get("sections", []):
		section_order.append(String((raw_section as Dictionary).get("id", "")))
	if section_order.size() >= 2 and section_order[0] == "physical_geography" \
			and section_order.has("natural_resources") \
			and section_order[1] != "natural_resources":
		failures.append("natural resources should follow the landform section: %s" % [section_order])
	for retired_metric in ["climate_wind", "climate_current", "hydrology_upwelling"]:
		if not _find_by_id(climate.get("metrics", []), retired_metric).is_empty():
			failures.append("climate section still shows %s" % retired_metric)
	if biogeography.is_empty() or String(biogeography.get("title", "")) != "本地物种":
		failures.append("geography tab is missing local species facts")
	var maize_badge := _find_by_id(biogeography.get("badges", []), "bio.maize")
	var wheat_badge := _find_by_id(biogeography.get("badges", []), "bio.wheat")
	if String(maize_badge.get("text", "")) != "玉米" \
			or String(wheat_badge.get("text", "")) != "小麦":
		failures.append("local species badges did not use catalog display names")
	if not _find_by_id(biogeography.get("badges", []), "bio.rice").is_empty() \
			or not _find_by_id(biogeography.get("badges", []), "resource.timber").is_empty() \
			or not _find_by_id(biogeography.get("badges", []), "landform.grassland").is_empty():
		failures.append("local species section leaked zero-value, resource, or landform signals")
	var climate_zone_metric := _find_by_id(climate.get("metrics", []), "geography_terrain")
	var vegetation_metric := _find_by_id(ecology.get("metrics", []), "ecology_vegetation")
	if _find_by_id(physical.get("metrics", []), "geography_landform").is_empty():
		failures.append("geography tab is missing landform")
	if String(climate_zone_metric.get("title", "")) != "气候区":
		failures.append("terrain/biome axis is not explicitly presented as climate zone")
	if String(vegetation_metric.get("title", "")) != "当前植被":
		failures.append("vegetation axis is not explicitly presented as current vegetation")
	if (climate.get("gauges", []) as Array).size() != 2:
		# Climate and hydrology are intentionally merged; require at least temp/moisture.
		if _find_by_id(climate.get("gauges", []), "climate_temp_gauge").is_empty() \
				or _find_by_id(climate.get("gauges", []), "climate_moisture_gauge").is_empty():
			failures.append("geography climate section is missing temperature or moisture")
	var initial_temp_chart := _find_by_id(climate.get("charts", []), "climate_temperature")
	var initial_temp_values: Array = initial_temp_chart.get("values", [])
	if initial_temp_values.size() != 1 or not is_equal_approx(float(initial_temp_values[0]), 0.52):
		failures.append("temperature chart did not start from the actual observed value")
	if float(initial_temp_chart.get("min_value", -1.0)) != 0.0 \
			or float(initial_temp_chart.get("max_value", -1.0)) != 1.0:
		failures.append("temperature chart did not keep a stable normalized axis")
	if int(initial_temp_chart.get("window_size", 0)) != CellInspectorViewModel.TEMPERATURE_HISTORY_CAPACITY:
		failures.append("temperature chart is missing its fixed right-growing window")
	for tab_id in categories.keys():
		var category: Dictionary = categories[tab_id]
		for raw in category.get("metrics", []):
			var metric: Dictionary = raw
			if String(metric.get("id", "")).is_empty():
				failures.append("%s metric missing stable id" % tab_id)
			if _is_legacy_icon(String(metric.get("icon", ""))):
				failures.append("%s metric uses a legacy Unicode icon" % tab_id)
		for raw in category.get("gauges", []):
			if String((raw as Dictionary).get("id", "")).is_empty():
				failures.append("%s gauge missing stable id" % tab_id)
		for raw in category.get("charts", []):
			if String((raw as Dictionary).get("id", "")).is_empty():
				failures.append("%s chart missing stable id" % tab_id)

	var resource_rows: Array = _find_section(
		geography.get("sections", []), "natural_resources").get("resource_rows", [])
	var expected_land_rows := ResourceProfileRegistry.ordered().filter(
		func(p): return ResourceProfileRegistry.habitat_available(p, 1)).size()
	if resource_rows.size() != expected_land_rows:
		failures.append("resource dossier must retain all habitat-valid rows for stable live updates")
	for raw in resource_rows:
		var row: Dictionary = raw
		if String(row.get("id", "")).is_empty():
			failures.append("resource row missing stable id")
		if _is_legacy_icon(String(row.get("icon", ""))):
			failures.append("resource row uses a legacy Unicode icon")
	var timber_row := _find_by_id(resource_rows, "timber")
	var iron_row := _find_by_id(resource_rows, "iron_ore")
	var pasture_row := _find_by_id(resource_rows, "pasture")
	if String(timber_row.get("density", "")) != _expected_density("timber", 12500.0):
		failures.append("timber density did not use its resource-specific reference scale")
	if String(iron_row.get("density", "")) != _expected_density("iron_ore", 10000.0):
		failures.append("iron density still behaves like a raw absolute threshold")
	if pasture_row.is_empty() or String(pasture_row.get("icon", "")) \
			!= String(_resource_icon("pasture")):
		failures.append("pasture capacity did not replace species livestock resource rows")
	var gated_resources: Array = view_model._resource_state(0, false, {
		"enforce_discovery": true,
		"technology_ids": PackedStringArray([
			"tech.deadwood_collection", "tech.iron_ore_identification"]),
		"enforce_extraction": true,
		"extractable_resource_ids": {&"timber": true, &"rare_earth": true},
	})
	var gated_timber := _find_by_id(gated_resources, "timber")
	var gated_iron := _find_by_id(gated_resources, "iron_ore")
	if gated_timber.is_empty() or not bool(gated_timber.get("extractable", false)) \
			or not _find_by_id(gated_resources, "rare_earth").is_empty() \
			or gated_iron.is_empty() or bool(gated_iron.get("extractable", true)):
		failures.append("resource dossier did not enforce discovery and extraction technology")
	var opening_resources: Array = view_model._resource_state(0, false, {
		"enforce_discovery": true,
		"technology_ids": PackedStringArray(["tech.gathering", "tech.hunting"]),
	})
	if _find_by_id(opening_resources, "arable_land").is_empty() \
			or _find_by_id(opening_resources, "wild_game").is_empty() \
			or not _find_by_id(opening_resources, "iron_ore").is_empty() \
			or not _find_by_id(opening_resources, "copper_ore").is_empty() \
			or not _find_by_id(opening_resources, "timber").is_empty():
		failures.append("opening techs must name soil/game without naming unidentified minerals")
	var undiscovered := view_model._resources_category([], {"enforce_discovery": true})
	var undiscovered_insight := _find_by_id(
		undiscovered.get("insights", []), "resource_undiscovered")
	if undiscovered_insight.is_empty() \
			or String(undiscovered_insight.get("text", "")).find("尚未识别") < 0:
		failures.append("gated empty resource lists must not claim types are unconfigured")

	var explored_map := MapData.new(1, 1)
	_seed_research_signals(explored_map, 0, PackedStringArray(["bio.maize"]), PackedInt32Array([1]))
	explored_map.visible_arr = PackedByteArray([0])
	explored_map.explored_arr = PackedByteArray([1])
	var explored_view_model := CellInspectorViewModel.new()
	explored_view_model.set_context(explored_map, null, null, null, 0.42, 22.0)
	var explored_model := explored_view_model.build(cell)
	var explored_geo: Dictionary = explored_model.get("categories", {}).get("geography", {})
	var explored_bio := _find_section(explored_geo.get("sections", []), "biogeography")
	if explored_bio.is_empty() or _find_by_id(explored_bio.get("badges", []), "bio.maize").is_empty():
		failures.append("remembered geography must keep local species facts")
	var unnamed_bio: Array = explored_view_model._cell_bio_badges(0, {
		"enforce_discovery": true,
		"technology_ids": PackedStringArray(["tech.gathering"]),
	})
	if not _find_by_id(unnamed_bio, "bio.maize").is_empty():
		failures.append("undiscovered species must not be named after gathering-only techs")
	var named_bio: Array = explored_view_model._cell_bio_badges(0, {
		"enforce_discovery": true,
		"technology_ids": PackedStringArray(["tech.maize_identification"]),
	})
	if _find_by_id(named_bio, "bio.maize").is_empty():
		failures.append("identified species must keep their display names")
	if not _find_section(explored_geo.get("sections", []), "natural_resources").is_empty():
		failures.append("explored-but-unseen cells must not expose live natural-resource intel")

	var unexplored_map := MapData.new(1, 1)
	_seed_research_signals(unexplored_map, 0, PackedStringArray(["bio.maize"]), PackedInt32Array([1]))
	unexplored_map.visible_arr = PackedByteArray([0])
	unexplored_map.explored_arr = PackedByteArray([0])
	var unexplored_view_model := CellInspectorViewModel.new()
	unexplored_view_model.set_context(unexplored_map, null, null, null, 0.42, 22.0)
	var unexplored_model := unexplored_view_model.build(cell)
	if not (unexplored_model.get("categories", {}) as Dictionary).is_empty() \
			or String(unexplored_model.get("header", {}).get("title", "")) != "未探索区域":
		failures.append("unexplored cells must not leak local species facts")

	var empty_bio_map := MapData.new(1, 1)
	var empty_bio_view_model := CellInspectorViewModel.new()
	empty_bio_view_model.set_context(empty_bio_map, null, null, null, 0.42, 22.0)
	var empty_bio_geo: Dictionary = empty_bio_view_model.build(cell).get(
		"categories", {}).get("geography", {})
	if not _find_section(empty_bio_geo.get("sections", []), "biogeography").is_empty():
		failures.append("empty occupancy bits must not invent a local species section")

	var discovery_map := MapData.new(2, 1)
	discovery_map.res_timber_reserve_arr = PackedFloat32Array([12500.0, 8000.0])
	discovery_map.res_rare_earth_reserve_arr = PackedFloat32Array([5000.0, 4000.0])
	discovery_map.resource_habitat_mask_arr = PackedByteArray([1, 1])
	var discovery_generator := PlayerDiscoveryGenerator.new()
	discovery_generator.country.owned_cells[0] = 42
	discovery_generator.country.countries[42] = {
		"ok": true,
		"technology_ids": PackedStringArray(["tech.deadwood_collection", "tech.gathering"]),
	}
	var discovery_view_model := CellInspectorViewModel.new()
	discovery_view_model.set_context(discovery_map, discovery_generator, null, null, 0.42, 22.0)
	var unowned_visibility: Dictionary = discovery_view_model._resource_visibility_context(1)
	var unowned_techs: PackedStringArray = unowned_visibility.get(
		"technology_ids", PackedStringArray())
	if not bool(unowned_visibility.get("enforce_discovery", false)) \
			or not unowned_techs.has("tech.deadwood_collection"):
		failures.append("unowned cells must use the player country's completed technologies")
	var unowned_resources: Array = discovery_view_model._resource_state(
		1, false, unowned_visibility)
	if _find_by_id(unowned_resources, "timber").is_empty() \
			or not _find_by_id(unowned_resources, "rare_earth").is_empty():
		failures.append("unowned cells must show player-identified deposits instead of hiding the dossier")
	var unowned_category: Dictionary = discovery_view_model._resources_category(
		unowned_resources, unowned_visibility)
	if not _find_by_id(unowned_category.get("insights", []), "resource_unconfigured").is_empty() \
			or _find_by_id(unowned_category.get("resource_rows", []), "timber").is_empty():
		failures.append("unowned identified deposits must render as resource rows")

	var population_category: Dictionary = view_model._population_category({
		"ok": true,
		"population": 100,
		"funds": 40000000,
		"cohort_count": 1,
		"handles": PackedInt64Array([1]),
		"profession_ids": PackedInt32Array([0]),
		"ethnicity_ids": PackedInt32Array([0]),
		"profession_stable_ids": PackedStringArray(["worker"]),
		"ethnicity_stable_ids": PackedStringArray(["default"]),
		"profession_display_names": PackedStringArray(["工人"]),
		"ethnicity_display_names": PackedStringArray(["本地人口"]),
		"populations": PackedInt64Array([100]),
		"funds_by_cohort": PackedInt64Array([40000000]),
		"satisfaction_by_cohort_q16": PackedInt32Array([52428]),
		"merchant_flags": PackedByteArray([0]),
		"settlement_detail_available": true,
		"settlement_period_days": 5,
		"settlement_cashflow_source_stable_ids": PackedStringArray(["wages", "owner_operations", "merchant_household_sales", "merchant_business_sales", "transfer", "household_consumption", "producer_support_issuance"]),
		"settlement_cashflow_offsets": PackedInt32Array([0, 3]),
		"settlement_cashflow_source_indices": PackedInt32Array([0, 5, 6]),
		"settlement_cashflow_income": PackedInt64Array([1000000, 0, 500000]),
		"settlement_cashflow_expense": PackedInt64Array([0, 500000, 0]),
		"settlement_income_by_cohort": PackedInt64Array([1500000]),
		"settlement_expense_by_cohort": PackedInt64Array([500000]),
		"demand_good_offsets": PackedInt32Array([0, 3]),
		"demand_good_indices": PackedInt32Array([0, 1, 3]),
		"demand_per_capita_daily": PackedInt64Array([800, 40, 25]),
		"demand_good_stable_ids": PackedStringArray(["grain", "cloth", "fur", "clothing"]),
		"demand_need_stable_ids": PackedStringArray(["staple_food", "produce", "clothing"]),
		"demand_need_offsets": PackedInt32Array([0, 3]),
		"demand_need_indices": PackedInt32Array([0, 1, 2]),
		"demand_need_variant_offsets": PackedInt32Array([0, 1, 2, 5]),
		"demand_variant_component_offsets": PackedInt32Array([0, 1, 2, 3, 4, 5]),
		"demand_component_good_indices": PackedInt32Array([0, 0, 1, 2, 3]),
		"demand_component_per_capita_daily": PackedInt64Array([500, 300, 40, 0, 0]),
		"demand_preview_environment_ready": true,
	}, {
		"ok": true,
		"good_ids": PackedStringArray(["grain", "cloth", "fur", "clothing"]),
		"price": PackedInt32Array([12500, 25000, 24000, 32000]),
		"good_technology_available": PackedByteArray([1, 1, 1, 0]),
	})
	var cohort_rows: Array = population_category.get("cohort_rows", [])
	if cohort_rows.size() != 1 or not String(cohort_rows[0].get("wealth", "")).contains("40"):
		failures.append("population dossier did not calculate per-capita wealth")
	elif (cohort_rows[0].get("demand_rows", []) as Array).filter(
		func(row: Dictionary) -> bool: return bool(row.get("visible", false))
	).size() != 3:
		failures.append("population dossier did not expose positive and unlocked alternative demands")
	elif String(cohort_rows[0].get("income", "")) != "+1.5" \
			or String(cohort_rows[0].get("expense", "")) != "−0.5":
		failures.append("population dossier did not expose last-settlement per-capita cashflow")
	elif (cohort_rows[0].get("income_rows", []) as Array).size() != 2 \
			or (cohort_rows[0].get("expense_rows", []) as Array).size() != 1:
		failures.append("population dossier did not expose non-zero cashflow sources")
	elif String(_find_by_id(cohort_rows[0].get("income_rows", []),
			"income_producer_support_issuance").get("name", "")) != "托底收购":
		failures.append("population dossier did not label producer support issuance")
	elif String((cohort_rows[0].get("demand_summary", {}) as Dictionary).get("value", "")) \
			!= "2 项用途 · 3 种商品":
		failures.append("population dossier did not collapse demands into a readable summary")
	else:
		var demand_rows: Array = cohort_rows[0].get("demand_rows", [])
		var demand_groups: Array = cohort_rows[0].get("demand_groups", [])
		var grain_demand := _find_by_id(demand_rows, "demand_grain")
		var cloth_demand := _find_by_id(demand_rows, "demand_cloth")
		var fur_demand := _find_by_id(demand_rows, "demand_fur")
		var locked_clothing := _find_by_id(demand_rows, "demand_clothing")
		var demand_summary: Dictionary = cohort_rows[0].get("demand_summary", {})
		if String(grain_demand.get("quantity", "")) != "0.800" \
				or String(grain_demand.get("price", "")) != "1.25" \
				or String(grain_demand.get("daily_cost", "")) != "1":
			failures.append("population demand detail did not combine quantity with the local grain price")
		elif String(cloth_demand.get("daily_cost", "")) != "0.1" \
				or String(demand_summary.get("total_daily_cost", "")) != "1.1":
			failures.append("population demand detail did not calculate per-capita daily spending")
		elif demand_groups.size() != 2 \
				or String((demand_groups[0] as Dictionary).get("name", "")) != "食品" \
				or String((demand_groups[1] as Dictionary).get("name", "")) != "衣着" \
				or ((demand_groups[1] as Dictionary).get("rows", []) as Array).size() != 2:
			failures.append("population demand detail did not group goods by player-facing usage")
		elif demand_rows.any(func(row: Dictionary) -> bool:
			return String(row.get("category_text", "")).contains("替代品")):
			failures.append("population demand rows still expose redundant substitute wording")
		elif String(fur_demand.get("quantity", "")) != "0.000" \
				or not bool(fur_demand.get("visible", false)) \
				or not bool(fur_demand.get("is_unallocated_alternative", false)):
			failures.append("unlocked zero-allocation substitute disappeared from demand detail")
		elif bool(locked_clothing.get("visible", true)):
			failures.append("technology-locked substitute leaked into demand detail")

	var unavailable_population: Dictionary = view_model._population_category({
		"ok": true,
		"busy": true,
		"population": 1000,
		"funds": 400000000,
		"cohort_count": 4,
	})
	if _find_by_id(unavailable_population.get("insights", []), "snapshot_pending").is_empty():
		failures.append("incomplete population snapshot did not report a pending read")

	var unavailable_market: Dictionary = view_model._market_category({
		"ok": true,
		"busy": true,
		"market_id": 0,
	})
	if _find_by_id(unavailable_market.get("insights", []), "snapshot_pending").is_empty():
		failures.append("incomplete market snapshot did not report a pending read")
	var gated_market: Dictionary = view_model._market_category({
		"ok": true,
		"market_id": 0,
		"good_ids": PackedStringArray(["gathered_plants", "autonomous_systems"]),
		"good_technology_available": PackedByteArray([1, 0]),
		"stock": PackedInt64Array([1000, 0]),
		"price": PackedInt32Array([10000, 10000]),
		"demand_ema": PackedInt64Array([0, 0]),
		"business_demand_ema": PackedInt64Array([0, 0]),
		"offered_supply_ema": PackedInt64Array([0, 0]),
		"cost_anchor_price": PackedInt32Array([0, 0]),
		"shortage_q16": PackedInt32Array([0, 0]),
	})
	var gated_market_rows: Array = gated_market.get("market_rows", [])
	if gated_market_rows.size() != 1 \
			or String(gated_market_rows[0].get("id", "")) != "market_gathered_plants":
		failures.append("market dossier exposed technology-locked goods")
	if (gated_market.get("metrics", []) as Array).size() != 2 \
			or _find_by_id(gated_market.get("metrics", []), "merchant_cash").is_empty() \
			or _find_by_id(gated_market.get("metrics", []), "merchant_trade_net").is_empty():
		failures.append("market dossier should keep cash and trade net as summary facts")
	var merchant_accounts: Dictionary = _find_section(
		gated_market.get("sections", []), "merchant_accounts")
	if merchant_accounts.is_empty() or not bool(merchant_accounts.get("collapsed", false)):
		failures.append("merchant accounts should remain a collapsed dossier")
	var gated_plants: Dictionary = gated_market_rows[0] if gated_market_rows.size() == 1 else {}
	if String(gated_plants.get("stock", "")).contains("在途") \
			or not _find_by_id(gated_plants.get("detail_rows", []), "trade_inbound").is_empty() \
			or not _find_by_id(gated_market.get("insights", []),
				"market_trade_in_transit").is_empty() \
			or String(_find_by_id(gated_market.get("metrics", []),
				"merchant_trade_net").get("subtitle", "")) != "":
		failures.append("zero-flow market dossier leaked cross-cell trade copy")

	var trade_market: Dictionary = view_model._market_category({
		"ok": true,
		"market_id": 0,
		"good_ids": PackedStringArray(["gathered_plants", "cloth", "autonomous_systems"]),
		"good_technology_available": PackedByteArray([1, 1, 0]),
		"good_trade_enabled": PackedByteArray([1, 0, 1]),
		"stock": PackedInt64Array([1000, 2000, 0]),
		"price": PackedInt32Array([10000, 10000, 10000]),
		"demand_ema": PackedInt64Array([0, 0, 0]),
		"business_demand_ema": PackedInt64Array([0, 0, 0]),
		"offered_supply_ema": PackedInt64Array([0, 0, 0]),
		"cost_anchor_price": PackedInt32Array([0, 0, 0]),
		"shortage_q16": PackedInt32Array([0, 0, 0]),
		"trade_inbound": PackedInt64Array([3000, 4000, 5000]),
		"trade_outbound": PackedInt64Array([0, 0, 0]),
		"trade_import_ema": PackedInt64Array([1500, 0, 0]),
		"trade_export_ema": PackedInt64Array([0, 0, 0]),
		"trade_next_arrival_day": 4,
		"merchant_trade_sale_cash": 20000,
		"merchant_trade_purchase_cash": 5000,
	})
	var trade_rows: Array = trade_market.get("market_rows", [])
	if trade_rows.size() != 2:
		failures.append("trade market dossier changed technology gating")
	else:
		var plants: Dictionary = trade_rows[0]
		var cloth: Dictionary = trade_rows[1]
		if String(plants.get("id", "")) != "market_gathered_plants" \
				or String(plants.get("stock", "")) != "1 · 在途" \
				or String(plants.get("stock_plain", "")) != "1 单位" \
				or String(plants.get("trade_inbound", "")) != "3 单位" \
				or String(plants.get("trade_outbound", "")) != "" \
				or String(_find_by_id(plants.get("detail_rows", []),
					"trade_inbound").get("value", "")) != "3 单位" \
				or String(_find_by_id(plants.get("detail_rows", []),
					"trade_import_flow").get("value", "")) != "1.5 单位" \
				or not _find_by_id(plants.get("detail_rows", []),
					"trade_outbound").is_empty():
			failures.append("in-transit good did not expose curated inbound trade facts")
		if String(cloth.get("stock", "")).contains("在途") \
				or String(cloth.get("trade_inbound", "")) != "" \
				or not _find_by_id(cloth.get("detail_rows", []),
					"trade_inbound").is_empty():
			failures.append("trade-disabled good still showed inbound cargo")
		var imported_supply: Dictionary = CellInspectorViewModel.good_dossier_model(plants)
		var imported_supply_bar: Dictionary = imported_supply.get("supply_demand_bar", {})
		if absf(float(imported_supply_bar.get("right_value", 0.0)) - 1.5) > 1e-4 \
				or not String(imported_supply_bar.get("right_text", "")).contains("1.5"):
			failures.append("goods dossier market supply did not include delivered import flow")
	var trade_insight: Dictionary = _find_by_id(
		trade_market.get("insights", []), "market_trade_in_transit")
	var trade_net_card: Dictionary = _find_by_id(
		trade_market.get("metrics", []), "merchant_trade_net")
	if String(trade_insight.get("text", "")) != "1 种物资在途，下一批还有 4 日到货。" \
			or String(trade_net_card.get("subtitle", "")) != "" \
			or (trade_market.get("metrics", []) as Array).size() != 2:
		failures.append("market trade summary cards did not stay curated")
	var aggregated_market: Dictionary = view_model._market_category({
		"ok": true,
		"market_id": 0,
		"good_ids": PackedStringArray(["gathered_plants"]),
		"good_technology_available": PackedByteArray([1]),
		"good_trade_enabled": PackedByteArray([1]),
		"stock": PackedInt64Array([0]),
		"price": PackedInt32Array([10000]),
		"demand_ema": PackedInt64Array([8000]),
		"business_demand_ema": PackedInt64Array([0]),
		"offered_supply_ema": PackedInt64Array([0]),
		"trade_import_ema": PackedInt64Array([0]),
		"trade_inbound": PackedInt64Array([0]),
		"trade_outbound": PackedInt64Array([0]),
		"market_offered_supply_ema": PackedInt64Array([5000]),
		"market_trade_import_ema": PackedInt64Array([2500]),
		"market_trade_export_ema": PackedInt64Array([0]),
		"market_trade_inbound": PackedInt64Array([6000]),
		"market_trade_outbound": PackedInt64Array([0]),
		"market_trade_next_arrival_day": 5,
		"cost_anchor_price": PackedInt32Array([0]),
		"shortage_q16": PackedInt32Array([0]),
	})
	var aggregated_rows: Array = aggregated_market.get("market_rows", [])
	var aggregated_row: Dictionary = aggregated_rows[0] if aggregated_rows.size() == 1 else {}
	var aggregated_dossier: Dictionary = CellInspectorViewModel.good_dossier_model(aggregated_row)
	var aggregated_bar: Dictionary = aggregated_dossier.get("supply_demand_bar", {})
	if absf(float(aggregated_row.get("supply_float", 0.0)) - 5.0) > 1e-4 \
			or absf(float(aggregated_row.get("import_flow_float", 0.0)) - 2.5) > 1e-4 \
			or absf(float(aggregated_row.get("inbound_float", 0.0)) - 6.0) > 1e-4 \
			or absf(float(aggregated_bar.get("right_value", 0.0)) - 7.5) > 1e-4:
		failures.append("goods dossier did not prefer whole-market supply and trade flow")

	var procured_market: Dictionary = view_model._market_category({
		"ok": true,
		"market_id": 0,
		"good_ids": PackedStringArray(["technology_points"]),
		"good_technology_available": PackedByteArray([1]),
		"good_trade_enabled": PackedByteArray([0]),
		"stock": PackedInt64Array([0]),
		"price": PackedInt32Array([114600]),
		"demand_ema": PackedInt64Array([0]),
		"business_demand_ema": PackedInt64Array([0]),
		"procurement_demand_daily": PackedInt64Array([22350]),
		"research_demand_daily": PackedInt64Array([22350]),
		"offered_supply_ema": PackedInt64Array([22350]),
		"cost_anchor_price": PackedInt32Array([26600]),
		"shortage_q16": PackedInt32Array([0]),
	})
	var procured_rows: Array = procured_market.get("market_rows", [])
	var procured_row: Dictionary = procured_rows[0] if procured_rows.size() == 1 else {}
	var procured_dossier: Dictionary = CellInspectorViewModel.good_dossier_model(procured_row)
	var procured_kpis: Array = procured_dossier.get("kpis", [])
	var procured_balance: Dictionary = procured_kpis[3] if procured_kpis.size() > 3 else {}
	if absf(float(procured_row.get("procurement_demand_float", 0.0)) - 22.35) > 1e-4 \
			or _find_by_id(procured_row.get("detail_rows", []), "procurement_demand").is_empty() \
			or String(procured_balance.get("text", "")) != "供需平衡":
		failures.append("market projection did not fold procurement_demand_daily into goods dossier")

	var daily_cache := {}
	var first_delta: float = view_model._sample_daily_delta(daily_cache, "0:wheat_grain", 10.0, 4)
	var same_day_delta: float = view_model._sample_daily_delta(daily_cache, "0:wheat_grain", 20.0, 4)
	var next_day_delta: float = view_model._sample_daily_delta(daily_cache, "0:wheat_grain", 30.0, 5)
	var stable_delta: float = view_model._sample_daily_delta(daily_cache, "0:wheat_grain", 45.0, 5)
	if not is_nan(first_delta) or not is_nan(same_day_delta):
		failures.append("daily stock delta should remain unknown until the calendar day advances")
	if not is_equal_approx(next_day_delta, 20.0) or not is_equal_approx(stable_delta, 20.0):
		failures.append("daily stock delta was overwritten by same-day UI refreshes")
	if view_model._daily_delta_text(20.0) != "+20" or view_model._daily_delta_text(-3.0) != "-3":
		failures.append("market delta still contains a redundant daily-change prefix")

	var building_category: Dictionary = view_model._building_category({
		"ok": true,
		"building_type_ids": PackedStringArray(["textile_workshop"]),
		"building_type_display_names": PackedStringArray(["纺织工坊"]),
		"group_type_ids": PackedInt32Array([0]),
		"owner_signature_ids": PackedInt32Array([0]),
		"group_counts": PackedInt64Array([2]),
		"filled_owner": PackedInt64Array([2]),
		"employee_fill_offsets": PackedInt32Array([0, 1]),
		"employee_profession_ids": PackedInt32Array([1]),
		"employee_required": PackedInt64Array([40]),
		"employee_filled": PackedInt64Array([30]),
		"capacity_q16": PackedInt64Array([49152]),
		"last_input": PackedInt64Array([3000]),
		"last_output": PackedInt64Array([12000]),
		"last_sold": PackedInt64Array([10000]),
		"last_discarded": PackedInt64Array([2000]),
		"last_resource": PackedInt64Array([0]),
		"last_revenue": PackedInt64Array([900000]),
		"last_input_cost": PackedInt64Array([200000]),
		"last_wages_paid": PackedInt64Array([300000]),
		"building_counts_by_type": PackedInt64Array([2]),
		"building_owner_slots": PackedInt64Array([1]),
		"signature_profession_ids": PackedInt32Array([0]),
		"profession_stable_ids": PackedStringArray(["landlord", "worker"]),
		"profession_display_names": PackedStringArray(["地主", "工人"]),
		"building_input_offsets": PackedInt32Array([0, 1]),
		"building_input_good_ids": PackedInt32Array([0]),
		"building_input_quantities": PackedInt64Array([2000]),
		"building_output_offsets": PackedInt32Array([0, 1]),
		"building_output_good_ids": PackedInt32Array([1]),
		"building_output_quantities": PackedInt64Array([8000]),
		"building_resource_offsets": PackedInt32Array([0, 0]),
		"building_production_resource_ids": PackedInt32Array(),
		"building_production_resource_quantities": PackedInt64Array(),
		"building_resource_ids": PackedStringArray(),
		"good_ids": PackedStringArray(["grain", "cloth"]),
	})
	var building_rows: Array = building_category.get("building_rows", [])
	if building_rows.size() != 1 or String(building_rows[0].get("owner", "")) != "业主 · 地主":
		failures.append("building dossier did not resolve owner class")
	elif String(building_rows[0].get("profit", "")) != "+40":
		failures.append("building dossier profit did not subtract input and wage costs")
	elif String(_find_by_id(building_rows[0].get("job_rows", []), "job_0").get("value", "")) != "30 / 40":
		failures.append("building dossier did not expose employee attendance")
	else:
		var production_rows: Array = building_rows[0].get("production_rows", [])
		if not _find_by_id(production_rows, "sales").is_empty():
			failures.append("building dossier still exposes a sales row")
		var output_row := _find_by_id(production_rows, "output_0")
		if output_row.is_empty() \
				or float(output_row.get("daily_per_building_float", 0.0)) <= 0.0 \
				or not String(output_row.get("value", "")).ends_with("单位/栋/日"):
			failures.append("building output is not normalized to actual units per building per day")
		var finance: Dictionary = building_rows[0].get("finance", {})
		if String(finance.get("revenue", "")) != "90" or String(finance.get("cost", "")) != "50" or String(finance.get("profit", "")) != "+40":
			failures.append("building dossier finance card did not expose revenue, total cost and profit")
		for detail in production_rows:
			var text := "%s %s" % [detail.get("name", ""), detail.get("value", "")]
			if text.contains("实付") or text.contains("应付") or text.contains("有效储量"):
				failures.append("building dossier still exposes diagnostic bookkeeping labels")

	var suspended_building_category: Dictionary = view_model._building_category({
		"ok": true,
		"period_days": 5,
		"building_type_ids": PackedStringArray(["placer_gold_working"]),
		"building_type_display_names": PackedStringArray(["露天银矿"]),
		"building_technology_available": PackedByteArray([1]),
		"group_type_ids": PackedInt32Array([0]),
		"owner_signature_ids": PackedInt32Array([0]),
		"group_counts": PackedInt64Array([1247]),
		"owner_capacity": PackedInt64Array([1247]),
		"owner_required": PackedInt64Array([0]),
		"filled_owner": PackedInt64Array([0]),
		"owner_openings": PackedInt64Array([0]),
		"employee_fill_offsets": PackedInt32Array([0, 1]),
		"employee_profession_ids": PackedInt32Array([1]),
		"employee_required": PackedInt64Array([0]),
		"employee_filled": PackedInt64Array([0]),
		"operating_state": PackedByteArray([1]),
		"pending_operating_state": PackedByteArray([255]),
		"severe_loss_cycles": PackedInt32Array([3]),
		"recovery_cycles": PackedInt32Array([0]),
		"realized_profit_margin_q16": PackedInt32Array([-32768]),
		"planned_utilization_q16": PackedInt32Array([0]),
		"capacity_q16": PackedInt64Array([0]),
		"last_input": PackedInt64Array([0]),
		"last_output": PackedInt64Array([0]),
		"last_resource": PackedInt64Array([0]),
		"last_resource_generated": PackedInt64Array([0]),
		"last_revenue": PackedInt64Array([0]),
		"last_input_cost": PackedInt64Array([0]),
		"last_wages_paid": PackedInt64Array([0]),
		"last_wages_due": PackedInt64Array([0]),
		"last_operating_cost": PackedInt64Array([0]),
		"wage_suspended": PackedByteArray([0]),
		"building_counts_by_type": PackedInt64Array([1247]),
		"building_owner_slots": PackedInt64Array([1]),
		"signature_profession_ids": PackedInt32Array([0]),
		"profession_stable_ids": PackedStringArray(["merchant", "miner"]),
		"profession_display_names": PackedStringArray(["商人", "矿工"]),
		"building_input_offsets": PackedInt32Array([0, 0]),
		"building_input_good_ids": PackedInt32Array(),
		"building_input_quantities": PackedInt64Array(),
		"building_output_offsets": PackedInt32Array([0, 1]),
		"building_output_good_ids": PackedInt32Array([0]),
		"building_output_quantities": PackedInt64Array([2000]),
		"building_resource_offsets": PackedInt32Array([0, 0]),
		"building_production_resource_ids": PackedInt32Array(),
		"building_production_resource_quantities": PackedInt64Array(),
		"building_resource_ids": PackedStringArray(),
		"good_ids": PackedStringArray(["gold"]),
	})
	var suspended_rows: Array = suspended_building_category.get("building_rows", [])
	if suspended_rows.size() != 1:
		failures.append("loss-suspended building disappeared from the dossier")
	else:
		var suspended_row: Dictionary = suspended_rows[0]
		var suspended_state: Dictionary = suspended_row.get("state_summary", {})
		if String(suspended_row.get("status", "")) != "亏损停产" \
				or String(suspended_row.get("profit_label", "")) != "状态" \
				or String(suspended_row.get("profit", "")) != "停产":
			failures.append("loss-suspended building header still looks like an active zero-profit business")
		elif String(_find_by_id(suspended_row.get("job_rows", []),
				"owner_job").get("value", "")) != "0 / 0（物理容量 1247）":
			failures.append("suspended owner row did not distinguish period demand from physical capacity")
		elif not String(_find_by_id(suspended_row.get("job_rows", []),
				"job_0").get("value", "")).contains("岗位已释放"):
			failures.append("suspended employee row did not explain why its period demand is zero")
		elif not String(suspended_state.get("detail", "")).contains("连续亏损停产") \
				or not String(suspended_state.get("meta", "")).contains("上一经营期利润率 -50.0%") \
				or not String(suspended_state.get("meta", "")).contains("连续亏损 3 期"):
			failures.append("suspended state summary did not expose the cause and prior operating result")
		elif not String((suspended_row.get("finance", {}) as Dictionary).get(
				"warning", "")).contains("停产中"):
			failures.append("suspended finance card still presents zero cashflow without context")

	map.res_timber_reserve_arr[0] = 12600.0
	view_model.build_live_patch(cell, "geography")

	cell.temperature = 0.64
	view_model.observe_temperature(cell, 1)
	var climate_patch := view_model.build_live_patch(cell, "geography")
	var climate_patch_section := _find_section(
		(climate_patch.get("category", {}) as Dictionary).get("sections", []),
		"climate_hydrology"
	)
	var updated_temp_chart := _find_by_id(
		climate_patch_section.get("charts", []),
		"climate_temperature"
	)
	var updated_temp_values: Array = updated_temp_chart.get("values", [])
	if updated_temp_values.size() != 2 \
			or not is_equal_approx(float(updated_temp_values[0]), 0.52) \
			or not is_equal_approx(float(updated_temp_values[1]), 0.64):
		failures.append("temperature chart rewrote its history instead of appending the new day")

	view_model.set_context(map, null, null, null, 0.42, 22.0)
	view_model.build_live_patch(cell, "geography")
	if not is_equal_approx(float(map.res_timber_reserve_arr[0]), 12600.0):
		failures.append("UI view model mutated simulation reserve data")
	if not is_equal_approx(before_reserve, 12500.0):
		failures.append("test reserve baseline was unexpectedly changed")
	var family_visibility := {
		"enforce_buildings": true, "buildings": {"unlocked_building": true},
		"enforce_goods": true, "goods": {"unlocked_good": true},
		"enforce_professions": true, "professions": {"artisan": true},
		"enforce_needs": true, "needs": {"unlocked_need": true},
	}
	var family_name_view := CellInspectorViewModel.new()
	var family_category: Dictionary = family_name_view._family_category({
		"ok": true,
		"family_handles": PackedInt64Array([7]),
		"surnames": PackedStringArray(["李"]),
		"family_names": PackedStringArray(["长安李氏"]),
		"surname_disambiguators": PackedInt32Array([0]),
		"populations": PackedInt64Array([12]),
		"cash_claims": PackedInt64Array([0]),
		"owned_buildings": PackedInt64Array([1]),
		"notable_person_counts": PackedInt32Array([1]),
		"prestige_levels": PackedInt32Array([1]),
	})
	var family_rows: Array = family_category.get("family_rows", [])
	if family_rows.size() != 1 \
			or String(family_rows[0].get("name", "")) != "长安李氏":
		failures.append("family list did not use origin settlement display names")
	if CellInspectorViewModel._family_behavior_selector_visible(
			0, "locked_building", family_visibility) \
			or CellInspectorViewModel._family_behavior_selector_visible(
			3, "locked_good", family_visibility) \
			or CellInspectorViewModel._family_behavior_selector_visible(
			1, "locked_profession", family_visibility) \
			or CellInspectorViewModel._family_behavior_selector_visible(
			2, "locked_need", family_visibility) \
			or not CellInspectorViewModel._family_behavior_selector_visible(
			0, "unlocked_building", family_visibility):
		failures.append("family detail did not filter locked behavior selectors")
	var profession_mask_view := CellInspectorViewModel.new()
	profession_mask_view._generator = ProfessionUnlockGenerator.new()
	var profession_visibility: Dictionary = \
		profession_mask_view._family_behavior_visibility(0)
	var profession_rows: Array = profession_mask_view._family_behavior_rows({
		"behavior_axes": PackedInt32Array([1, 1, 2, 2]),
		"behavior_selector_stable_ids": PackedStringArray([
			"forager", "ai_researcher", "unlocked_need", "locked_need"]),
		"behavior_selector_display_names": PackedStringArray([
			"采集者", "AI 研究员", "已解锁需求", "未解锁需求"]),
		"behavior_factors_q16": PackedInt32Array([65536, 65536, 65536, 65536]),
	}, 0)
	if not bool(profession_visibility.get("enforce_professions", false)) \
			or not (profession_visibility.get("professions", {}) as Dictionary).has(
				"forager") \
			or (profession_visibility.get("professions", {}) as Dictionary).has(
				"ai_researcher") \
			or profession_rows.size() != 2 \
			or String(profession_rows[0].get("name", "")).find("采集者") < 0 \
			or String(profession_rows[0].get("name", "")).find("AI") >= 0 \
			or String(profession_rows[1].get("name", "")).find("已解锁需求") < 0 \
			or String(profession_rows[1].get("name", "")).find("未解锁") >= 0:
		failures.append("family behavior rows listed a locked selector")

	var recipe_view_model := CellInspectorViewModel.new()
	var recipe_economy := ConstructionRecipeEconomy.new()
	var placement: Dictionary = recipe_economy.building_placement_spec(&"timber_collector")
	var stone_inputs: Array = recipe_view_model._construction_input_recipe_rows(
		placement, {"chipped_stone_tools": true})
	var stone_input_name := String((stone_inputs[0] as Dictionary).get("name", "")) \
		if not stone_inputs.is_empty() else ""
	var stone_input_qty := String((stone_inputs[0] as Dictionary).get("quantity", "")) \
		if not stone_inputs.is_empty() else ""
	if not stone_input_name.begins_with("打制石器") \
			or stone_input_name.contains("金属工具") \
			or stone_input_name.contains("铜工具") \
			or stone_input_name.contains("精密工具") or stone_input_name.contains("precision_tools") \
			or stone_input_qty.is_empty() \
			or not stone_input_qty.ends_with("/日"):
		failures.append("stone-age construction list still labels logging inputs as metal tools")
	var later_inputs: Array = recipe_view_model._construction_input_recipe_rows(
		placement, {"chipped_stone_tools": true, "copper_tools": true, "tools": true})
	var later_input_name := String((later_inputs[0] as Dictionary).get("name", "")) \
		if not later_inputs.is_empty() else ""
	if not later_input_name.contains("打制石器") \
			or not later_input_name.contains("铜工具 65%") \
			or not later_input_name.contains("金属工具") \
			or later_input_name.contains("精密工具") or later_input_name.contains("precision_tools"):
		failures.append("unlocked logging input substitutes were not listed by current technology")

	# ── 逐单商路：generation 缓存、迷雾遮蔽与 ETA 行文本 ──────────────────
	var trade_map := MapData.new(2, 1)
	trade_map.visible_arr = PackedByteArray([1, 0])
	trade_map.explored_arr = PackedByteArray([1, 1])
	trade_map.fog_solved = true
	trade_map.vision_revision = 3
	var trade_generator := TradeOrderTestGenerator.new()
	var trade_vm := CellInspectorViewModel.new()
	trade_vm.set_context(trade_map, trade_generator, null, null, 0.42, 22.0)
	var trade_facade := trade_generator.facade
	var page_model: Dictionary = trade_vm.trade_orders_model(
		0, "gathered_plants", 0, 12, 7, 10)
	var order_rows: Array = page_model.get("rows", [])
	if not bool(page_model.get("ok", false)) or order_rows.size() != 2 \
			or trade_facade.orders_calls != 1:
		failures.append("trade order page did not build from one native query")
	var inbound: Dictionary = order_rows[0] if not order_rows.is_empty() else {}
	var inbound_cells: Dictionary = inbound.get("cells", {})
	if String((inbound_cells.get("dir", {}) as Dictionary).get("text", "")) != "运入" \
			or String((inbound_cells.get("counterpart", {}) as Dictionary).get(
				"text", "")) != "视野外" \
			or int(inbound.get("locate_cell", 1)) != -1 \
			or String((inbound_cells.get("price", {}) as Dictionary).get(
				"text", "")) != "—" \
			or not String(inbound.get("tooltip", "")).contains("视野外"):
		failures.append("hidden counterpart was not masked in trade order row")
	if not trade_facade.summary_calls.is_empty():
		failures.append("hidden counterpart settlement name was queried")
	if String((inbound_cells.get("route", {}) as Dictionary).get(
			"text", "")) != "剩 2 日":
		failures.append("trade order ETA was not derived from the sample day")
	# 同 generation 下 200 次日刷新（含 sample_day 变化）不应再查询原生。
	for step in range(200):
		trade_vm.trade_orders_model(0, "gathered_plants", 0, 12, 7,
			10 + (step % 3) - 1)
	if trade_facade.orders_calls != 1:
		failures.append("trade order live refresh re-queried native")
	# 订单页的 native sample_day 是 committed 边界；UI 倒计时应跟随当前
	# 世界日（本用例以入参 sample_day 表达），因此 ETA 行文本必须随之刷新。
	var eta_model: Dictionary = trade_vm.trade_orders_model(
		0, "gathered_plants", 0, 12, 7, 12)
	var eta_rows: Array = eta_model.get("rows", [])
	var eta_route := String((((eta_rows[0] as Dictionary).get("cells", {})
		as Dictionary).get("route", {}) as Dictionary).get("text", "")) \
		if not eta_rows.is_empty() else ""
	if eta_route != "今日到达":
		failures.append("trade order route did not refresh with sample day")
	if trade_facade.orders_calls != 1:
		failures.append("sample-day ETA refresh re-queried native order page")
	# generation 变化：只失效订单页；隐藏对端仍不查询结算名。
	var next_generation: Dictionary = trade_vm.trade_orders_model(
		0, "gathered_plants", 0, 12, 8, 10)
	if trade_facade.orders_calls != 2 or not trade_facade.summary_calls.is_empty():
		failures.append("generation change did not invalidate only the order page")
	# 视野变化：订单页不重查，只对刚可见的对端取一次结算名。
	trade_map.visible_arr[1] = 1
	trade_map.vision_revision = 4
	var visible_model: Dictionary = trade_vm.trade_orders_model(
		0, "gathered_plants", 0, 12, 8, 10)
	var visible_rows: Array = visible_model.get("rows", [])
	var visible_inbound: Dictionary = visible_rows[0] if not visible_rows.is_empty() else {}
	var visible_cells: Dictionary = visible_inbound.get("cells", {})
	var visible_counterpart: Dictionary = visible_cells.get("counterpart", {})
	if trade_facade.orders_calls != 2 \
			or trade_facade.summary_calls.size() != 1 \
			or int(trade_facade.summary_calls[0]) != 1 \
			or String(visible_counterpart.get("text", "")) != "洛阳" \
			or int(visible_inbound.get("locate_cell", -1)) != 1:
		failures.append("vision refresh did not reveal counterpart without re-querying orders")
	var price_text := String((visible_cells.get("price", {}) as Dictionary).get("text", ""))
	if price_text == "—" or not price_text.contains("→"):
		failures.append("visible counterpart price was not displayed")
	# The economy can already have day N+1 visibility while the map still paints day N.
	var drawn_trade := MapDrawnFrame.new()
	drawn_trade.attach(trade_map)
	drawn_trade.valid = true
	drawn_trade.day = 10
	drawn_trade.vision_revision = 3
	drawn_trade.visible = PackedByteArray([1, 0])
	drawn_trade.explored = PackedByteArray([1, 1])
	var hidden_trade := trade_vm.trade_orders_model(0, "gathered_plants", 0, 12, 8, 10)
	if hidden_trade.rows[0].locate_cell != -1 or hidden_trade.rows[0].cells.price.text != "—" \
		or "洛阳" in str(hidden_trade) or hidden_trade.get("signature") == visible_model.get("signature"):
		failures.append("a previously visible trade partner leaked through the undrawn revision")
	drawn_trade.visible[1] = 1
	drawn_trade.vision_revision = 4
	var restored_trade := trade_vm.trade_orders_model(0, "gathered_plants", 0, 12, 8, 10)
	if restored_trade.rows[0].locate_cell != 1 or trade_facade.orders_calls != 2:
		failures.append("drawn visibility should restore the trade row without another native page query")
	drawn_trade.detach(trade_map)
	var unknown_order: Dictionary = trade_vm.trade_orders_model(
		0, "missing_good", 0, 12, 8, 10)
	if bool(unknown_order.get("ok", true)) or trade_facade.orders_calls != 2:
		failures.append("unknown good still queried trade orders")
	# build_object_detail 必须把逐单模型挂到物资详情 payload 上。
	var detail_cell := HexCell.new(0, 0)
	detail_cell.index = 0
	var good_detail := trade_vm.build_object_detail(
		detail_cell, {"kind": "good", "row_id": "market_gathered_plants"})
	var detail_orders: Dictionary = good_detail.get("trade_orders", {})
	if good_detail.is_empty() or not bool(detail_orders.get("ok", false)) \
			or (detail_orders.get("rows", []) as Array).size() != 2:
		failures.append("good detail payload did not carry the trade order page")
	if String(next_generation.get("signature", "")) == \
			String(visible_model.get("signature", "")):
		failures.append("trade order signature ignored vision revision")
	# 有国家/行政区数据时，逐单商路对端应显示「国家 · 行政区 · 地名」，
	# 且不可见对端仍不得查询国家或行政区接口。
	var named_map := MapData.new(2, 1)
	named_map.visible_arr = PackedByteArray([1, 0])
	named_map.explored_arr = PackedByteArray([1, 1])
	named_map.fog_solved = true
	named_map.vision_revision = 6
	var named_gen := TradeOrderTestGenerator.new()
	var named_country := TradeOrderTestCountryFacade.new()
	named_gen.country_facade = named_country
	var named_vm := CellInspectorViewModel.new()
	named_vm.set_context(named_map, named_gen, null, null, 0.42, 22.0)
	var named_hidden := named_vm.trade_orders_model(
		0, "gathered_plants", 0, 12, 11, 10)
	if not named_country.cell_summary_calls.is_empty() \
			or not named_country.district_info_calls.is_empty() \
			or not named_gen.facade.summary_calls.is_empty():
		failures.append("hidden counterpart queried country or district facade")
	named_map.visible_arr[1] = 1
	named_map.vision_revision = 7
	var named_visible := named_vm.trade_orders_model(
		0, "gathered_plants", 0, 12, 11, 10)
	var named_rows: Array = named_visible.get("rows", [])
	var named_cp: Dictionary = ((named_rows[0] as Dictionary).get("cells", {})
		as Dictionary).get("counterpart", {}) if not named_rows.is_empty() else {}
	if String(named_cp.get("text", "")) != "神国 · 洛阳行政区 · 洛阳" \
			or String(named_cp.get("sub", "")) != "地块 2" \
			or named_gen.facade.summary_calls.size() != 1:
		failures.append("visible counterpart did not show country, district, and settlement name: %s" % str(named_cp))
	# 当日即时结算后无存活订单时，应显示最近成交单并保持迷雾遮蔽与「已结算」状态。
	trade_facade.order_total = 0
	trade_facade.recent_orders = {
		"recent_order_ids": PackedInt64Array([302, 301]),
		"recent_directions": PackedInt32Array([-1, 1]),
		"recent_source_cells": PackedInt32Array([0, 2]),
		"recent_destination_cells": PackedInt32Array([1, 0]),
		"recent_days": PackedInt64Array([10, 9]),
		"recent_quantities": PackedInt64Array([1500, 2500]),
		"recent_unit_prices": PackedInt32Array([10000, 12000]),
		"recent_destination_prices": PackedInt32Array([14000, 16000]),
		"recent_base_values": PackedInt64Array([15000, 30000]),
		"recent_capacity_work": PackedInt64Array([2, 3]),
		"recent_flags": PackedByteArray([0, 1]),
	}
	var recent_map := MapData.new(3, 1)
	recent_map.visible_arr = PackedByteArray([1, 1, 0])
	recent_map.explored_arr = PackedByteArray([1, 1, 1])
	recent_map.fog_solved = true
	recent_map.vision_revision = 5
	var recent_vm := CellInspectorViewModel.new()
	recent_vm.set_context(recent_map, trade_generator, null, null, 0.42, 22.0)
	var recent_model: Dictionary = recent_vm.trade_orders_model(
		0, "gathered_plants", 0, 12, 9, 10)
	var recent_rows: Array = recent_model.get("rows", [])
	if recent_rows.size() != 2 \
			or not String(recent_model.get("hint", "")).begins_with("最近 2 笔"):
		failures.append("recent settled trade orders did not render when live orders are empty")
	else:
		var r0_cells: Dictionary = (recent_rows[0] as Dictionary).get("cells", {})
		var r1_cells: Dictionary = (recent_rows[1] as Dictionary).get("cells", {})
		if String((r0_cells.get("status", {}) as Dictionary).get("text", "")) != "已结算" \
				or String((r0_cells.get("route", {}) as Dictionary).get("text", "")) != "今日" \
				or String((r0_cells.get("counterpart", {}) as Dictionary).get("text", "")) != "洛阳" \
				or int((recent_rows[0] as Dictionary).get("locate_cell", -1)) != 1:
			failures.append("visible recent settled trade order row mismatch")
		if String((r1_cells.get("route", {}) as Dictionary).get("text", "")) != "昨日" \
				or String((r1_cells.get("counterpart", {}) as Dictionary).get("text", "")) != "视野外" \
				or String((r1_cells.get("price", {}) as Dictionary).get("text", "")) != "—" \
				or int((recent_rows[1] as Dictionary).get("locate_cell", 0)) != -1:
			failures.append("hidden recent settled trade order was not masked")
	trade_facade.recent_orders = {}
	trade_facade.order_total = 2

	# 切到人口页签时，页头「就业率」KPI 必须与地理/汇总口径一致，不得回落为 0%。
	var emp_generator := EmploymentParityGenerator.new()
	var emp_vm := CellInspectorViewModel.new()
	emp_vm.set_context(map, emp_generator, null, null, 0.42, 22.0)
	var geo_patch := emp_vm.build_live_patch(cell, "geography", true)
	var pop_patch := emp_vm.build_live_patch(cell, "population", true, {}, false)
	var geo_jobs_kpi := _find_by_id(geo_patch.get("kpis", []), "kpi_jobs")
	var pop_jobs_kpi := _find_by_id(pop_patch.get("kpis", []), "kpi_jobs")
	var expected_emp_rate := 43.0 / 44.0
	if not is_equal_approx(float(geo_jobs_kpi.get("value", -1.0)), expected_emp_rate) \
			or not is_equal_approx(float(pop_jobs_kpi.get("value", -1.0)), expected_emp_rate) \
			or not String(pop_jobs_kpi.get("caption", "")).contains("失业 1"):
		failures.append("population tab live patch employment rate drifted from summary KPI")
	# 防御回退：即使旧快照缺少 employed_population 汇总键，也能从分人群就业数组推导。
	emp_generator.facade.include_summary_fields = false
	var pop_fallback_patch := emp_vm.build_live_patch(cell, "population", true, {}, false)
	var pop_fallback_kpi := _find_by_id(pop_fallback_patch.get("kpis", []), "kpi_jobs")
	if not is_equal_approx(float(pop_fallback_kpi.get("value", -1.0)), expected_emp_rate) \
			or not String(pop_fallback_kpi.get("caption", "")).contains("失业 1"):
		failures.append("population tab employment KPI fallback failed when summary keys are absent")

	if failures.is_empty():
		print("[player-ui-view-model] PASS")
		quit(0)
	else:
		for failure in failures:
			push_error("[player-ui-view-model] FAIL: %s" % failure)
		quit(1)


func _find_by_id(items: Array, target_id: String) -> Dictionary:
	for raw in items:
		var item: Dictionary = raw
		if String(item.get("id", "")) == target_id:
			return item
	return {}


func _find_section(items: Array, target_id: String) -> Dictionary:
	return _find_by_id(items, target_id)


func _resource_profile(resource_id: String):
	for profile in ResourceProfileRegistry.ordered():
		if String(profile.id) == resource_id:
			return profile
	return null


func _resource_icon(resource_id: String) -> StringName:
	return ResourceProfileRegistry.icon_key(_resource_profile(resource_id))


func _expected_density(resource_id: String, reserve: float) -> String:
	var ratio := reserve / ResourceProfileRegistry.reference_reserve(
		_resource_profile(resource_id))
	if ratio < 0.05: return "贫乏"
	if ratio < 0.25: return "稀少"
	if ratio < 0.55: return "可采"
	if ratio < 0.80: return "富集"
	return "丰饶"


func _is_legacy_icon(icon: String) -> bool:
	return icon in ["⚙", "▶", "Ⅱ", "☼", "♣", "◆", "▰", "☁", "✦", "⌖", "≈", "↗", "↟", "✤", "♞", "◈", "◇"]


func _seed_research_signals(map: MapData, cell_idx: int, signal_ids: PackedStringArray,
		values_in: PackedInt32Array) -> void:
	var catalog: Dictionary = ResearchSignalCatalog.compile_native_catalog()
	var dense := PackedInt32Array()
	var values := PackedInt32Array()
	var occupancy_bits_for_cell := 0
	var occupancy_lookup: PackedInt32Array = catalog.get(
		"research_signal_occupancy_bit", PackedInt32Array())
	for i in range(signal_ids.size()):
		var signal_index := ResearchSignalCatalog.signal_index(
			catalog, StringName(signal_ids[i]))
		if signal_index < 0:
			continue
		dense.append(signal_index)
		var value := int(values_in[i]) if i < values_in.size() else 1
		values.append(value)
		if value > 0 and signal_index < occupancy_lookup.size():
			var bit := int(occupancy_lookup[signal_index])
			if bit >= 0 and bit < 32:
				occupancy_bits_for_cell |= 1 << bit
	var cell_n := maxi(cell_idx + 1, 1)
	var offsets := PackedInt32Array()
	offsets.resize(cell_n + 1)
	var out_ids := PackedInt32Array()
	var out_values := PackedInt32Array()
	for map_cell in range(cell_n):
		offsets[map_cell] = out_ids.size()
		if map_cell == cell_idx:
			out_ids.append_array(dense)
			out_values.append_array(values)
	offsets[cell_n] = out_ids.size()
	map.cell_research_signal_offsets = offsets
	map.cell_research_signal_ids = out_ids
	map.cell_research_signal_values = out_values
	var occupancy := PackedInt32Array()
	occupancy.resize(cell_n)
	if cell_idx < occupancy.size():
		occupancy[cell_idx] = occupancy_bits_for_cell
	map.bio_occupancy_bits_arr = occupancy


func _player_text_contains(value, needle: String) -> bool:
	if value is String:
		return (value as String).contains(needle)
	if value is Dictionary:
		for key in value:
			if _player_text_contains(value[key], needle):
				return true
	elif value is Array:
		for item in value:
			if _player_text_contains(item, needle):
				return true
	return false
