extends SceneTree

const CountryPanelScene := preload("res://scenes/ui/country_panel.tscn")
const TechnologyWorkspaceScene := preload("res://scenes/ui/technology_workspace.tscn")
const CountryDockRoutesScript := preload("res://scripts/ui/game_ui/country_dock_routes.gd")
const GameHudLayoutScript := preload("res://scripts/ui/game_hud_layout.gd")
const InlinePolicyScript := preload("res://scripts/ui/components/dossier/dossier_inline_policy.gd")
const CompassScript := preload("res://scripts/ui/technology_specialization_compass.gd")

const TAX_INHERIT := -2147483648

var _failures := PackedStringArray()


class MockController:
	var commands: Array[Dictionary] = []

	func request_command(command_type: StringName, payload: Dictionary = {}) -> Dictionary:
		commands.append({"type": command_type, "payload": payload.duplicate(true)})
		return {"ok": true}


class MockEconomyFacade:
	func country_economy_overview(_handle: int, view: String, _scope: int = -1,
			_filter: int = -1, _offset: int = 0, _limit: int = 0) -> Dictionary:
		match view:
			"summary":
				return {
					"ok": true,
					"state_day_min": 10,
					"state_day_max": 10,
					"settled_cells": 2,
					"population": 1200,
					"employed": 900,
					"daily_output_value": 500000,
					"daily_household_income": 300000,
					"daily_tax": 60000,
					"satisfaction_q16": 45875,
					"unemployment_q16": 6554,
				}
			"buildings":
				return {
					"ok": true,
					"type_indices": PackedInt32Array([0, 1]),
					"building_stable_ids": PackedStringArray(["farm", "iron_mine"]),
					"building_display_names": PackedStringArray(["农庄", "铁矿场"]),
					"economic_sectors": PackedInt32Array([0, 1]),
					"units": PackedFloat64Array([4.0, 2.0]),
					"suspended_units": PackedFloat64Array([0.0, 0.0]),
					"pending_units": PackedFloat64Array([0.0, 0.0]),
					"cell_count": PackedInt32Array([2, 1]),
					"utilization_q16": PackedInt32Array([52428, 45875]),
					"revenue_per_day": PackedInt64Array([400000, 250000]),
					"input_cost_per_day": PackedInt64Array([80000, 50000]),
					"wages_paid_per_day": PackedInt64Array([120000, 90000]),
					"wages_due_per_day": PackedInt64Array([120000, 90000]),
					"maintenance_per_day": PackedInt64Array([40000, 30000]),
					"business_tax_per_day": PackedInt64Array([0, 0]),
					"producer_support_per_day": PackedInt64Array([0, 0]),
					"jobs_required": PackedFloat64Array([200.0, 100.0]),
					"jobs_filled": PackedFloat64Array([190.0, 95.0]),
					"output_per_day": PackedFloat64Array([100.0, 60.0]),
				}
			"investment":
				return {
					"ok": true,
					"pending_total_units": 0,
					"pending_type_indices": PackedInt32Array(),
				}
			"goods":
				return {
					"ok": true,
					"goods_scale": 1,
					"good_stable_ids": PackedStringArray(["grain", "iron_ore_good"]),
					"good_display_names": PackedStringArray(["谷物", "铁矿石"]),
					"demand_ema": PackedInt64Array([120, 50]),
					"offered_supply_ema": PackedInt64Array([90, 60]),
					"realized_withdrawal_ema": PackedInt64Array([90, 50]),
					"stock": PackedInt64Array([300, 400]),
					"price": PackedInt64Array([12000, 18000]),
					"cost_anchor_price": PackedInt64Array([10000, 18000]),
					"shortage_q16": PackedInt32Array([16384, 0]),
					"market_cell_count": PackedInt32Array([2, 1]),
					"shortage_cell_count": PackedInt32Array([1, 0]),
					"trade_import_ema": PackedInt64Array([10, 0]),
					"trade_export_ema": PackedInt64Array([0, 5]),
				}
		return {"ok": true}

	func building_visual_catalog() -> Dictionary:
		return {
			"building_type_ids": PackedStringArray(["farm", "iron_mine"]),
			"good_ids": PackedStringArray(["grain", "iron_ore_good"]),
			"building_output_offsets": PackedInt32Array([0, 1, 2]),
			"building_output_good_ids": PackedInt32Array([0, 1]),
		}

	func building_display_name(type_id: int) -> String:
		return "农庄" if type_id == 0 else "铁矿场"

	func building_cell_snapshot(cell_idx: int) -> Dictionary:
		if cell_idx == 10:
			return {
				"building_type_ids": PackedStringArray(["farm"]),
				"type_indices": PackedInt32Array([0]),
				"counts": PackedFloat64Array([2.0]),
			}
		return {}

	func market_cell_snapshot(cell_idx: int) -> Dictionary:
		if cell_idx == 11:
			return {
				"good_ids": PackedStringArray(["grain"]),
				"last_shortage_q16": PackedInt32Array([19660]),
				"offered_supply_ema": PackedFloat64Array([20.0]),
			}
		return {}

	func population_cell_summary(cell_idx: int) -> Dictionary:
		return {
			"settlement_name": "洛阳" if cell_idx == 10 else "长安",
			"name_active": true,
		}

	func construction_quotes(_handle: int, cell_idx: int, type_ids: PackedInt32Array) -> Dictionary:
		var tid := int(type_ids[0]) if not type_ids.is_empty() else -1
		if tid == 0 and cell_idx in [10, 11]:
			return {
				"items": [{
					"eligible": true,
					"cash_required": 150000 if cell_idx == 11 else 220000,
				}]
			}
		return {"items": [{"eligible": false, "reason_code": "construction_conditions_failed"}]}


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  [PASS] %s" % msg)
	else:
		push_error("  [FAIL] %s" % msg)
		_failures.append(msg)


func _run() -> void:
	print("[macro_ergonomics_ui_test] starting...")
	get_root().size = Vector2i(1440, 900)
	await _test_smart_docking_and_safe_area()
	await _test_inline_dossier_policy_and_refusals()
	await _test_technology_compass_and_endowment_filter()
	if _failures.is_empty():
		print("[macro_ergonomics_ui_test] ALL PASSED")
		quit(0)
	else:
		push_error("[macro_ergonomics_ui_test] %d failures" % _failures.size())
		quit(1)


func _test_smart_docking_and_safe_area() -> void:
	var host := Control.new()
	host.size = Vector2(1440, 900)
	get_root().add_child(host)

	var panel := CountryPanelScene.instantiate() as CountryPanel
	host.add_child(panel)
	await process_frame

	panel.show_section("economy", {"available": false})
	await process_frame
	_check(not panel.is_docked(), "CountryPanel defaults to full-bleed when opened")
	_check(panel.supports_manual_dock(),
		"Economy section supports manual half-screen map docking")
	var desktop_dock_btn := panel.get_node_or_null("%DesktopDockMapButton") as Button
	_check(desktop_dock_btn != null and desktop_dock_btn.visible,
		"Desktop '对照地图' button is visible when Economy section is full-bleed")

	var emitted_dock := [0]
	panel.dock_requested.connect(func() -> void: emitted_dock[0] += 1)
	desktop_dock_btn.pressed.emit()
	_check(emitted_dock[0] == 1, "Clicking '对照地图' emits dock_requested")

	panel.set_docked(true)
	await process_frame
	_check(panel.is_docked() and not desktop_dock_btn.visible,
		"Docking hides '对照地图' button and activates docked layout")

	var hud_layout := GameHudLayoutScript.new()
	hud_layout._ui_root = host
	hud_layout._country_panel = panel
	var safe_rect := hud_layout.map_safe_area()
	_check(safe_rect.end.x <= CountryPanel.docked_offset_left(1440.0) + 1.0 and safe_rect.size.x >= 400.0,
		"GameHudLayout.map_safe_area() reserves the left viewport outside docked CountryPanel")

	_check(not CountryDockRoutesScript.should_preserve_dock(
			panel.is_panel_open(), panel.is_docked(), panel.current_section(), "politics", panel),
		"Switching to Politics when Politics is on 'regime' restores full-bleed")
	panel.focus_politics_chapter("districts", 1)
	_check(CountryDockRoutesScript.should_preserve_dock(
			panel.is_panel_open(), panel.is_docked(), panel.current_section(), "politics", panel),
		"Switching from Economy to Politics · Districts preserves dock")
	_check(not CountryDockRoutesScript.should_preserve_dock(
			panel.is_panel_open(), panel.is_docked(), panel.current_section(), "technology", panel),
		"Switching into Technology wide canvas restores full-bleed instead of preserving manual dock")

	panel.show_section("technology", {"available": false})
	await process_frame
	_check(not panel.supports_manual_dock() and not desktop_dock_btn.visible,
		"Technology section hides manual dock button")

	panel.show_section("economy", {"available": false})
	var dossier := panel.get("_economy_dossier") as EconomyDossier
	dossier.select_chapter("cities")
	_check(panel.desired_dock_overlay_mode() == OverlayMode.MODE.ADMIN_DISTRICTS,
		"Docked Economy · Administrative Districts chapter selects ADMIN_DISTRICTS overlay")
	dossier.select_chapter("strata")
	_check(panel.desired_dock_overlay_mode() == OverlayMode.MODE.SATISFACTION,
		"Docked Economy · Population/Strata chapter selects SATISFACTION overlay")

	host.queue_free()
	await process_frame


func _test_inline_dossier_policy_and_refusals() -> void:
	var host := Control.new()
	host.size = Vector2(1440, 900)
	get_root().add_child(host)

	var controller := MockController.new()
	var eco_facade := MockEconomyFacade.new()
	var model := _sample_economy_model(eco_facade)

	var panel := CountryPanelScene.instantiate() as CountryPanel
	host.add_child(panel)
	panel.set_player_controller(controller)
	panel.show_section("economy", model)
	await process_frame
	await process_frame

	var dossier := panel.get("_economy_dossier") as EconomyDossier
	var vm := dossier.view_model()

	# Rule 6: Gate/validator refusal checks on DossierInlinePolicy
	var pending := {}
	var bad_null := InlinePolicyScript.submit_item_tax(null, vm, "business", "farm", 500, false, pending)
	_check(not bool(bad_null.get("ok", true)),
		"DossierInlinePolicy refuses tax submission when controller is null")
	var bad_kind := InlinePolicyScript.submit_item_tax(controller, vm, "invalid_kind", "farm", 500, false, pending)
	_check(not bool(bad_kind.get("ok", true)) and controller.commands.is_empty(),
		"DossierInlinePolicy refuses unknown tax kind without dispatching command")
	var bad_item := InlinePolicyScript.submit_item_tax(controller, vm, "business", "", 500, false, pending)
	_check(not bool(bad_item.get("ok", true)) and controller.commands.is_empty(),
		"DossierInlinePolicy refuses empty item_id without dispatching command")

	# Clamp check on negative subsidy and upper bound
	InlinePolicyScript.submit_item_tax(controller, vm, "business", "farm", -25000, false, pending)
	_check(controller.commands.size() == 1
		and controller.commands[-1].type == &"country.tax.set_override"
		and int(controller.commands[-1].payload.get("rate_basis_points", 0)) == -10000,
		"DossierInlinePolicy clamps negative subsidy rate to -100% (-10000 bp)")
	controller.commands.clear()
	pending.clear()

	# IndustryPage inline business tax & 2-step construction ignition
	dossier.select_chapter("industry")
	await process_frame
	var ind_page := dossier.page("industry")
	var target_signals: Array = []
	panel.target_cells_requested.connect(func(cells: PackedInt32Array) -> void:
		target_signals.append(cells))

	var btn_sub5 := ind_page.get_node_or_null("%BtnTaxSub5") as Button
	_check(btn_sub5 != null and btn_sub5.visible, "IndustryPage renders inline -5% business tax button")
	btn_sub5.pressed.emit()
	_check(controller.commands.size() == 1
		and controller.commands[-1].type == &"country.tax.set_override"
		and int(controller.commands[-1].payload.get("kind", -1)) == 2
		and String(controller.commands[-1].payload.get("item_id", "")) == "farm"
		and int(controller.commands[-1].payload.get("rate_basis_points", 0)) == 700,
		"IndustryPage -5% button steps 12% national business tax down to 7%")

	# District-scoped inline tax override
	dossier.set_district_scope(2, 20)
	await process_frame
	btn_sub5.pressed.emit()
	_check(controller.commands.size() == 2
		and controller.commands[-1].type == &"country.admin.district.tax.set_override"
		and int(controller.commands[-1].payload.get("district_id", 0)) == 2,
		"IndustryPage inline tax follows active administrative district scope")

	# Return to national scope and test 2-step construction ignition
	dossier.set_scope(-1)
	await process_frame
	var btn_build := ind_page.get_node_or_null("%BtnIgniteBuild") as Button
	var cmd_before := controller.commands.size()
	btn_build.pressed.emit()
	_check(controller.commands.size() == cmd_before and not target_signals.is_empty(),
		"1st click on '选址建造' previews & highlights eligible cells without immediately spending treasury")
	btn_build.pressed.emit()
	_check(controller.commands.size() == cmd_before + 1
		and controller.commands[-1].type == PlayerController.COMMAND_CONSTRUCTION_BUILD
		and int(controller.commands[-1].payload.get("cell_idx", -1)) == 11
		and String(controller.commands[-1].payload.get("building_id", "")) == "farm"
		and controller.commands[-1].payload.get("ownership_policy") == &"treasury_sponsored_private",
		"2nd click on '确认建造' dispatches COMMAND_CONSTRUCTION_BUILD on lowest-cash eligible cell")

	# MarketPage detail card omits inline policy/action buttons
	dossier.select_chapter("market")
	await process_frame
	var mkt_page := dossier.page("market")
	_check(mkt_page.get_node_or_null("%PolicyBox") == null
		and mkt_page.get_node_or_null("%BtnKindImport") == null
		and mkt_page.get_node_or_null("%BtnJumpProducer") == null
		and mkt_page.get_node_or_null("%BtnMapHotspots") == null,
		"MarketPage detail card omits removed inline tax and hotspot action buttons")

	host.queue_free()
	await process_frame


func _test_technology_compass_and_endowment_filter() -> void:
	var map_data := MapData.new(3, 2)
	var player_handle: int = (1 << 32) | 0
	# 6 cells: 0..3 owned by slot 0 (generation 1 -> player_handle); 4 is adjacent ocean; 5 owned by slot 1
	map_data.country_slot_arr = PackedInt32Array([0, 0, 0, 0, -1, 1])
	map_data.is_water_arr = PackedByteArray([0, 0, 0, 0, 1, 0])
	map_data.landform_arr = PackedByteArray([
		LandformType.LF.HILL,
		LandformType.LF.HILL,
		LandformType.LF.PLAIN,
		LandformType.LF.PLAIN,
		LandformType.LF.COAST,
		LandformType.LF.SALT_FLAT,
	])
	map_data.terrain_arr = PackedByteArray([
		TerrainType.TERRAIN.HILL,
		TerrainType.TERRAIN.FOREST,
		TerrainType.TERRAIN.PLAIN,
		TerrainType.TERRAIN.PLAIN,
		TerrainType.TERRAIN.COAST,
		TerrainType.TERRAIN.SALT_FLAT,
	])
	map_data.has_river_arr = PackedByteArray([0, 0, 1, 0, 0, 0])
	# Cell 3 neighbors ocean cell 4 on direction 0
	var neighbors := PackedInt32Array()
	neighbors.resize(36)
	neighbors.fill(-1)
	neighbors[3 * 6 + 0] = 4
	map_data._neighbor_indices = neighbors
	map_data.res_iron_ore_reserve_arr = PackedFloat32Array([50.0, 25.0, 0.0, 0.0, 0.0, 80.0])
	map_data.res_arable_land_reserve_arr = PackedFloat32Array([0.0, 0.0, 40.0, 30.0, 0.0, 0.0])
	map_data.res_salt_reserve_arr = PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 90.0])

	var definitions := [
		{
			"id": "tech.agri_base",
			"display_name": "轮作基础",
			"era_id": "era_1",
			"domain_id": "agriculture",
			"cost_points": 10,
			"modifier_terms": [
				{"stat": "country.output.agriculture_factor", "operation": 0, "value": 0.20},
			],
			"content_effects": [],
		},
		{
			"id": "tech.hill_farming_1",
			"display_name": "山地梯田初阶",
			"era_id": "era_1",
			"domain_id": "agriculture",
			"cost_points": 12,
			"modifier_terms": [
				{"stat": "country.output.landform.hill.agriculture_factor", "operation": 0, "value": 0.15},
			],
			"content_effects": [],
		},
		{
			"id": "tech.hill_farming_2",
			"display_name": "高阶梯田工程",
			"era_id": "era_1",
			"domain_id": "agriculture",
			"cost_points": 18,
			"modifier_terms": [
				{"stat": "country.output.landform.hill.agriculture_factor", "operation": 0, "value": 0.25},
			],
			"content_effects": [],
		},
		{
			"id": "tech.salt_flat_mining",
			"display_name": "干盐湖晒盐",
			"era_id": "era_1",
			"domain_id": "engineering",
			"cost_points": 15,
			"modifier_terms": [
				{"stat": "country.output.terrain.salt_flat.extractive_factor", "operation": 0, "value": 0.30},
			],
			"content_effects": [
				{"kind": "resource", "id": "salt", "display_name": "盐矿", "operation": "unlock"},
			],
		},
		{
			"id": "tech.coastal_sailing",
			"display_name": "近岸航行",
			"era_id": "era_1",
			"domain_id": "engineering",
			"cost_points": 14,
			"modifier_terms": [],
			"content_effects": [
				{"kind": "runtime", "id": "water.shallow_sea_transport", "display_name": "浅海航道", "operation": "unlock"},
			],
		},
	]
	var states := PackedInt32Array([5, 5, 2, 2, 2])
	var compass := CompassScript.new()
	compass.set_catalog(definitions, definitions.size())
	compass.sync_territory({"country_handle": player_handle, "map": map_data})
	compass.sync_states(states)

	var base_tm := compass.territory_match(0)
	_check(not bool(base_tm.get("has_specialization", true)),
		"Universal sector tech does not claim geographic specialization")
	var hill_tm := compass.territory_match(2)
	_check(bool(hill_tm.get("has_specialization", false)) and int(hill_tm.get("count", -1)) == 2,
		"Hill specialization tech matches exact 2 player-owned hill cells (excluding foreign cells)")
	var salt_tm := compass.territory_match(3)
	_check(bool(salt_tm.get("has_specialization", false)) and int(salt_tm.get("count", -1)) == 0,
		"Salt-flat tech reports 0 player-owned cells even when foreign slot owns salt flat")
	_check(compass.matches_endowment_or_build(2) and not compass.matches_endowment_or_build(3),
		"Endowment filter accepts matched hill tech and refuses 0-cell salt-flat tech")
	var coast_tm := compass.territory_match(4)
	_check(int(coast_tm.get("count", 0)) == 1 and (coast_tm.get("cells") as PackedInt32Array)[0] == 3,
		"Shallow-sea navigation tech matches coastal land cell 3")

	var lines := compass.multiplier_lines(definitions[2], 2)
	_check(lines.size() == 1
		and String(lines[0].text).contains("当前 ×1.15 → 掌握后 ×1.40")
		and String(lines[0].text).contains("×1.68"),
		"Snowball multiplier shows ×1.15 -> ×1.40 plus compound agriculture sector ×1.68")

	var input_key := "country.production.input_factor"
	var logistics := {"id":"tech.automated_logistics", "modifier_terms":[
		{"stat":input_key, "operation":0, "value":-0.06}]}
	var previews := {0:{input_key:PackedFloat64Array([0.8, 0.8, 0.0045, -0.0555, 2])}}
	compass.set_catalog([logistics], 1)
	compass.sync_states(PackedInt32Array([2]), previews)
	var limited := compass.multiplier_lines(logistics, 2)
	_check(limited.size() == 1 and "已达下限" in limited[0].text and "×0.00" not in limited[0].text,
		"Published floor wins over raw technology sum")
	previews[0][input_key] = PackedFloat64Array([0.83, 0.8, 0.83, 0.77, 1])
	compass.sync_states(PackedInt32Array([2]), previews)
	var partial := compass.multiplier_lines(logistics, 2)
	_check(partial.size() == 1 and "部分生效" in partial[0].text and "×0.83" in partial[0].text,
		"External changes invalidate the projection without a technology change")
	previews[0][input_key] = PackedFloat64Array([0.804, 0.801, 0.804, 0.801, 0])
	compass.sync_states(PackedInt32Array([2]), previews)
	var tiny := compass.multiplier_lines(logistics, 2)
	_check(tiny.size() == 1 and "×0.804" in tiny[0].text and "下限" not in tiny[0].text,
		"Small improvements do not round to a false floor")
	# End-to-end TechnologyWorkspace UI check
	var host := Control.new()
	host.size = Vector2(1280, 720)
	get_root().add_child(host)
	var ws := TechnologyWorkspaceScene.instantiate() as TechnologyWorkspace
	host.add_child(ws)
	var eras := [{"id": "era_1", "display_name": "古典时代"}]
	var domains := [
		{"id": "agriculture", "display_name": "农业", "accent": Color(0.4, 0.65, 0.3)},
		{"id": "engineering", "display_name": "工程", "accent": Color(0.7, 0.5, 0.25)},
		{"id": "science", "display_name": "科学", "accent": Color(0.3, 0.55, 0.75)},
		{"id": "society", "display_name": "社会", "accent": Color(0.65, 0.35, 0.35)},
	]
	ws.set_model({
		"available": true,
		"country_handle": player_handle,
		"map": map_data,
		"technology_definitions": definitions,
		"technology_research_definition_count": definitions.size(),
		"technology_eras": eras,
		"technology_domains": domains,
		"technology_lanes": [],
		"technology_visual_edges": [],
		"research": {
			"ok": true,
			"country_handle": player_handle,
			"technology_states": states,
			"technology_progress": PackedInt64Array([10000, 12000, 0, 0, 0]),
			"queue_offsets": PackedInt32Array([0, 0, 0, 0, 0]),
			"queue_technology_indices": PackedInt32Array(),
			"domain_weights_bp": PackedInt32Array([2500, 2500, 2500, 2500]),
		},
	})
	await process_frame
	var avail_view := ws.available_view() as TechnologyAvailableView
	_check(int(avail_view.available_report().get("count", 0)) == 3,
		"TechnologyAvailableView initially shows all 3 researchable techs")
	var filter_btn := ws.get_node_or_null("Root/Toolbar/Row/EndowmentFilter") as Button
	filter_btn.button_pressed = true
	await process_frame
	_check(int(avail_view.available_report().get("count", 0)) == 2,
		"Toggling '契合本国禀赋' hides 0-cell salt-flat tech and keeps 2 matching techs")

	ws._on_available_selected(2)
	await process_frame
	var detail_card := ws.get_node_or_null("Root/Main/DetailHost/Body/Detail") as TechnologyDetailCard
	var terr_btn := detail_card.get_node_or_null("%TerritoryMatchButton") as Button
	var emitted_cells: Array = []
	ws.target_cells_requested.connect(func(c: PackedInt32Array) -> void: emitted_cells.append(c))
	_check(terr_btn != null and terr_btn.visible and not terr_btn.disabled and terr_btn.text.contains("2 格"),
		"TechnologyDetailCard shows clickable 2-cell territory match button")
	terr_btn.pressed.emit()
	_check(emitted_cells.size() == 1 and (emitted_cells[0] as PackedInt32Array).size() == 2,
		"Clicking TechnologyDetailCard territory button emits target_cells_requested up through TechnologyWorkspace")

	host.queue_free()
	await process_frame


func _sample_economy_model(eco_facade) -> Dictionary:
	var d2_defaults := PackedInt32Array([TAX_INHERIT, TAX_INHERIT, 1500, TAX_INHERIT, TAX_INHERIT])
	var districts_snap := {
		"ok": true,
		"country_handle": 1,
		"district_limit": 3,
		"district_count": 2,
		"districts": [
			{
				"district_id": 1,
				"center_cell": 10,
				"is_capital": true,
				"covered_cells": PackedInt32Array([10, 11]),
				"cell_count": 2,
				"has_custom_tax": false,
				"tax_policy": {"defaults": PackedInt32Array(), "overrides": []},
			},
			{
				"district_id": 2,
				"center_cell": 20,
				"is_capital": false,
				"name_override": "河东行省",
				"covered_cells": PackedInt32Array([20]),
				"cell_count": 1,
				"has_custom_tax": true,
				"tax_policy": {"defaults": d2_defaults, "overrides": []},
			},
		],
	}
	var tax_policy := {
		"ok": true,
		"policy_version": 1,
		"default_rates_basis_points": PackedInt32Array([1000, 800, 1200, 500, 500]),
		"business": {
			"item_ids": PackedStringArray(["farm", "iron_mine"]),
			"rates_basis_points": PackedInt32Array([1200, 1200]),
			"effective_rates_basis_points": PackedInt32Array([1200, 1200]),
			"has_override": PackedByteArray([0, 0]),
		},
		"consumption": {
			"item_ids": PackedStringArray(["grain", "iron_ore_good"]),
			"rates_basis_points": PackedInt32Array([800, 800]),
			"effective_rates_basis_points": PackedInt32Array([800, 800]),
			"has_override": PackedByteArray([0, 0]),
		},
		"import": {
			"item_ids": PackedStringArray(["grain", "iron_ore_good"]),
			"rates_basis_points": PackedInt32Array([500, 500]),
			"effective_rates_basis_points": PackedInt32Array([500, 500]),
			"has_override": PackedByteArray([0, 0]),
		},
	}
	return {
		"available": true,
		"country_handle": 1,
		"country_name": "测试汉国",
		"economy_facade": eco_facade,
		"districts": districts_snap,
		"tax_policy": tax_policy,
	}
