extends SceneTree

const CountryPanelScene := preload("res://scenes/ui/country_panel.tscn")
const AdminDistrictViewModelScript := preload("res://scripts/ui/admin_district_view_model.gd")
const DistrictPlanningRoutesScript := preload("res://scripts/ui/game_ui/district_planning_routes.gd")
const TAX_INHERIT := -2147483648
const TAX_MODE_INHERIT := -1

var _failures := PackedStringArray()


class MockPlanningHost extends Node:
	signal map_overlay_requested(request: Dictionary)
	signal map_overlay_cleared()

	var _country_panel = null
	var _district_hover_layer = null
	var _map_overlay_toolbar = null
	var _cell_hover_card = null
	var _player_controller = null
	var _economy_runtime_facade = null
	var _world_clock = null
	var _district_planning_active := false
	var _district_planning_moving_id := 0
	var _district_planning_hover_cell := -1
	var _district_planning_enabled_overlay := false
	var _district_planning_hid_country_panel := false
	var _district_planning_selected_cell := -1
	var _district_planning_selected_preview: Dictionary = {}
	var _district_planning_bar = null
	var _district_boundary_session: Dictionary = {}
	var _district_boundary_bar = null

	func _on_district_planning_toggled(active: bool) -> void:
		DistrictPlanningRoutesScript.set_active(self, active, 0)

	func _on_district_planning_requested(active: bool, moving_district_id: int = 0) -> void:
		DistrictPlanningRoutesScript.set_active(self, active, moving_district_id)

	func is_district_planning_active() -> bool:
		return DistrictPlanningRoutesScript.is_active(self)


class MockMarketFacade:
	var snapshots := {}
	var names := {}

	func market_cell_snapshot(cell: int) -> Dictionary:
		return snapshots.get(cell, {"ok": false})

	func building_cell_snapshot(_cell: int) -> Dictionary:
		return {
			"ok": true,
			"building_type_ids": PackedStringArray(["farm", "kiln"]),
			"building_counts_by_type": PackedInt64Array([12, 5]),
		}

	func building_display_name(idx: int) -> String:
		return "农田" if idx == 0 else "砖窑"

	func good_display_name(idx: int) -> String:
		return String(names.get(idx, "good_%d" % idx))


class MockController:
	var commands: Array[Dictionary] = []
	var districts_snapshot: Dictionary = {}

	func request_command(command_type: StringName, payload: Dictionary = {}) -> Dictionary:
		commands.append({"type": command_type, "payload": payload.duplicate(true)})
		return {"ok": true}

	func get_country_districts_snapshot() -> Dictionary:
		return districts_snapshot


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  [PASS] %s" % msg)
	else:
		push_error("  [FAIL] %s" % msg)
		_failures.append(msg)


func _sample_model() -> Dictionary:
	var d1_defaults := PackedInt32Array([1500, TAX_INHERIT, TAX_INHERIT, TAX_INHERIT, TAX_INHERIT])
	var d1_modes := PackedInt32Array([0, TAX_MODE_INHERIT, TAX_MODE_INHERIT, TAX_MODE_INHERIT, TAX_MODE_INHERIT])
	var d2_defaults := PackedInt32Array([TAX_INHERIT, TAX_INHERIT, 1800, TAX_INHERIT, TAX_INHERIT])
	var d2_modes := PackedInt32Array([TAX_MODE_INHERIT, TAX_MODE_INHERIT, 0, TAX_MODE_INHERIT, TAX_MODE_INHERIT])
	var districts_snap := {
		"ok": true,
		"country_handle": 1,
		"district_limit": 3,
		"district_count": 2,
		"district_radius_cost": 20,
		"water_capability": 1,
		"total_owned_land_cells": 6,
		"uncovered_cells": PackedInt32Array([99]),
		"uncovered_cell_count": 1,
		"districts": [
			{
				"district_id": 1,
				"center_cell": 10,
				"is_capital": true,
				"name_override": "",
				"cells": PackedInt32Array([10, 11, 12]),
				"cell_count": 3,
				"has_custom_tax": true,
				"tax_policy": {
					"defaults": d1_defaults,
					"default_modes": d1_modes,
					"overrides": [
						{"kind": 0, "item": 0, "item_id": "farmer", "rate": 500, "mode": 0},
					],
					"empty": false,
				},
			},
			{
				"district_id": 2,
				"center_cell": 20,
				"is_capital": false,
				"name_override": "江南行省",
				"cells": PackedInt32Array([20, 21]),
				"cell_count": 2,
				"has_custom_tax": true,
				"tax_policy": {
					"defaults": d2_defaults,
					"default_modes": d2_modes,
					"overrides": [],
					"empty": false,
				},
			},
		],
	}
	var tax_policy := {
		"ok": true,
		"policy_version": 1,
		"default_rates_basis_points": PackedInt32Array([1000, 800, 1200, 500, 500]),
		"default_assessment_modes": PackedInt32Array([0, 0, 0, 0, 0]),
		"profession_ids": PackedStringArray(["farmer", "artisan"]),
		"good_ids": PackedStringArray(["grain"]),
		"building_type_ids": PackedStringArray(["farm", "kiln"]),
		"income": {
			"rates_basis_points": PackedInt32Array([1000, 1000]),
			"effective_rates_basis_points": PackedInt32Array([1000, 1000]),
			"has_override": PackedByteArray([0, 0]),
			"assessment_modes": PackedInt32Array([0, 0]),
		},
		"consumption": {
			"rates_basis_points": PackedInt32Array([800]),
			"effective_rates_basis_points": PackedInt32Array([800]),
			"has_override": PackedByteArray([0]),
			"assessment_modes": PackedInt32Array([0]),
		},
		"import": {
			"rates_basis_points": PackedInt32Array([500]),
			"effective_rates_basis_points": PackedInt32Array([500]),
			"has_override": PackedByteArray([0]),
			"assessment_modes": PackedInt32Array([0]),
		},
		"export": {
			"rates_basis_points": PackedInt32Array([500]),
			"effective_rates_basis_points": PackedInt32Array([500]),
			"has_override": PackedByteArray([0]),
			"assessment_modes": PackedInt32Array([0]),
		},
		"business": {
			"rates_basis_points": PackedInt32Array([1200, 1200]),
			"effective_rates_basis_points": PackedInt32Array([1200, 1200]),
			"has_override": PackedByteArray([0, 0]),
			"assessment_modes": PackedInt32Array([0, 0]),
		},
	}
	var tax_presentation := {
		"income": {
			"total_count": 2,
			"unlocked": [
				{"id": "farmer", "display_name": "农夫", "icon_key": "population.profession.farmer"},
				{"id": "artisan", "display_name": "工匠", "icon_key": "population.profession.artisan"},
			],
		},
		"consumption": {
			"total_count": 1,
			"unlocked": [{"id": "grain", "display_name": "谷物", "icon_key": "metric.goods"}],
		},
		"import": {"total_count": 1, "unlocked": [{"id": "grain", "display_name": "谷物"}]},
		"business": {
			"total_count": 2,
			"unlocked": [
				{"id": "farm", "display_name": "农田", "icon_key": "economy.building.farm"},
				{"id": "kiln", "display_name": "窑厂", "icon_key": "economy.building.factory"},
			],
		},
	}
	var fiscal := {
		"collected": PackedInt64Array([500000, 200000, 300000, 0, 0]),
		"subsidy_paid": PackedInt64Array([0, 0, 0, 0, 0]),
		"subsidy_requested": PackedInt64Array([0, 0, 0, 0, 0]),
		"subsidy_reserved": PackedInt64Array([0, 0, 0, 0, 0]),
		"cumulative_subsidy_paid": PackedInt64Array([0, 0, 0, 0, 0]),
	}
	var dossier := AdminDistrictViewModelScript.build(
		1, null, null, null, districts_snap, tax_policy, fiscal, PackedStringArray())
	return {
		"available": true,
		"country_handle": 1,
		"country_name": "测试王国",
		"territory_count": 6,
		"technology_count": 3,
		"current_day": 50,
		"treasury": {"cash_text": "1000", "nonzero_good_count": 0, "goods": []},
		"tax_policy": tax_policy,
		"tax_presentation": tax_presentation,
		"fiscal": fiscal,
		"districts": districts_snap,
		"districts_dossier": dossier,
		"politics": {"available": true, "regime": {}, "ideology": {}, "districts": districts_snap, "districts_dossier": dossier},
	}


func _run() -> void:
	var model := _sample_model()
	var dossier: Dictionary = model.districts_dossier
	_check(bool(dossier.get("ok", false)), "AdminDistrictViewModel builds valid dossier")
	_check(int(dossier.get("district_count", 0)) == 2, "dossier reports 2 districts")
	_check(int(dossier.get("uncovered_cell_count", 0)) == 1, "dossier reports 1 uncovered cell")
	var d1: Dictionary = (dossier.get("districts", []) as Array)[0]
	var d1_tax: Dictionary = d1.get("tax_summary", {})
	_check(int(d1_tax.get("custom_default_count", 0)) == 1, "district 1 has 1 custom default tax")
	_check(int(d1_tax.get("override_count", 0)) == 1, "district 1 has 1 item override")
	var d1_kinds: Array = d1_tax.get("kinds", [])
	_check(String((d1_kinds[0] as Dictionary).get("rate_text", "")) == "15%", "district 1 income default formatted as 15%")
	_check(String((d1_kinds[2] as Dictionary).get("rate_text", "")) == "12%", "district 1 business inherits national 12%")

	var panel: CountryPanel = CountryPanelScene.instantiate()
	root.add_child(panel)
	await process_frame
	var ctrl := MockController.new()
	ctrl.districts_snapshot = model.districts
	panel.set_player_controller(ctrl)

	var undock_count := [0]
	var section_requests: Array[String] = []
	panel.undock_requested.connect(func() -> void: undock_count[0] += 1)
	panel.section_selected.connect(func(sec: String) -> void: section_requests.append(sec))

	# 1. Dock / Restore Fullscreen lifecycle
	panel.show_section("politics", model)
	panel.focus_politics_chapter("districts", 1)
	await process_frame
	panel.set_docked(true)
	await process_frame
	_check(panel.is_docked(), "CountryPanel enters docked state")
	var restore_btn := panel.get_node("%RestoreFullButton") as Button
	var desktop_restore_btn := panel.get_node("%DesktopRestoreFullButton") as Button
	_check(restore_btn != null and restore_btn.visible, "MobileHeader RestoreFullButton visible when docked")
	_check(desktop_restore_btn != null and desktop_restore_btn.visible, "DesktopHeader RestoreFullButton visible when docked")

	var districts_ws: AdminDistrictsWorkspace = panel.get_node("Center/Dialog/Main/PageSurface/PageArea/SectionHost/PoliticsWorkspace/Root/Pages/Districts")
	# A hidden page must settle optimistic state without rebuilding its dossier per rejection.
	var parent_page := Control.new()
	root.add_child(parent_page)
	var probe := preload("res://scenes/ui/admin_districts_workspace.tscn").instantiate() as AdminDistrictsWorkspace
	parent_page.add_child(probe)
	_check(probe.is_visible_in_tree(), "district probe starts visible")
	parent_page.hide()
	probe._pending_added_count = 1
	probe._dossier = {"hidden_probe": true}
	probe.notify_command_settled(&"country.admin.district.add", {"ok": false})
	for i in 6:
		probe.notify_command_settled(&"country.admin.district.assign_cell", {"ok": false})
	_check(probe._pending_added_count == 0, "hidden rejection rolls back pending seat")
	_check(probe._dossier.has("hidden_probe"), "hidden rejections do not rebuild district dossier")
	parent_page.show()
	_check(not probe._dossier.has("hidden_probe"), "showing districts consumes deferred refresh")
	probe._dossier = {"visible_probe": true}
	probe.notify_command_settled(&"country.admin.district.assign_cell", {"ok": false})
	_check(not probe._dossier.has("visible_probe"), "visible rejection refreshes immediately")
	parent_page.queue_free()
	var edit_tax_btn := districts_ws.get_node("%BtnEditTax") as Button
	_check(edit_tax_btn != null and edit_tax_btn.get_parent().name == "TaxHeader",
		"经济面板细调 sits in the district tax header")
	var highlight_btn := districts_ws.get_node("%BtnHighlight") as Button
	_check(highlight_btn.text == "恢复全屏视图", "AdminDistrictsWorkspace highlight button switches to restore fullscreen when docked")

	# Verify P0 fix: text-based KPIs display real strings rather than "0"
	var top_count_kpi := districts_ws.get_node("%TopKpiCount") as DossierKpiCard
	var top_radius_kpi := districts_ws.get_node("%TopKpiRadius") as DossierKpiCard
	var top_cov_kpi := districts_ws.get_node("%TopKpiCoverage") as DossierKpiCard
	_check(top_count_kpi.value_text().contains("/"), "TopKpiCount renders real count/limit text, got %s" % top_count_kpi.value_text())
	_check(top_radius_kpi.value_text().contains("格"), "TopKpiRadius renders real radius text, got %s" % top_radius_kpi.value_text())
	_check(top_cov_kpi.value_text().contains("%"), "TopKpiCoverage renders real coverage percent, got %s" % top_cov_kpi.value_text())

	# Verify map-docked district planning mode toggle & live preview
	var plan_events := []
	panel.district_planning_toggled.connect(func(active: bool) -> void: plan_events.append(active))
	var plan_btn := districts_ws.get_node("%BtnPlanNew") as Button
	_check(plan_btn != null and not plan_btn.disabled, "BtnPlanNew is enabled when under district limit")
	plan_btn.pressed.emit()
	await process_frame
	_check(districts_ws.is_planning_mode() and plan_events == [true], "Clicking BtnPlanNew enters map-docked planning mode")
	districts_ws.update_planning_preview({"valid": true, "name": "平原", "covered_count": 5, "newly_covered_count": 3, "covered_population": 420.0})
	_check((districts_ws.get_node("%PlanPreviewTitle") as Label).text.contains("5 格"), "Planning banner shows live hover preview")
	districts_ws.set_planning_mode(false, true)
	await process_frame
	_check(not districts_ws.is_planning_mode() and plan_events.size() == 2 and plan_events[1] == false,
		"Exiting planning mode emits district_planning_toggled(false)")

	# Verify 2-step confirmation on BtnRemove (district 2 is non-capital)
	districts_ws.select_district(2)
	await process_frame
	ctrl.commands.clear()
	var remove_btn := districts_ws.get_node("%BtnRemove") as Button
	_check(remove_btn.visible and remove_btn.text == "撤销区划", "BtnRemove visible for non-capital district")
	remove_btn.pressed.emit()
	_check(ctrl.commands.is_empty() and remove_btn.text == "确认撤销？", "First click arms BtnRemove without submitting")
	remove_btn.pressed.emit()
	_check(ctrl.commands.size() == 1 and ctrl.commands[0].type == &"country.admin.district.remove",
		"Second click submits country.admin.district.remove")

	# Pressing highlight button while docked restores fullscreen cleanly
	highlight_btn.pressed.emit()
	await process_frame
	_check(not panel.is_docked(), "Clicking highlight button while docked restores fullscreen")
	_check(undock_count[0] == 1, "undock_requested emitted on restore")
	_check(not restore_btn.visible and not desktop_restore_btn.visible, "RestoreFullButtons hide after undocking")
	_check(highlight_btn.text == "地图高亮辖区", "Highlight button text reverts after undocking")

	# Re-dock then close_panel() must never leave panel stuck docked
	panel.set_docked(true)
	await process_frame
	panel.close_panel()
	await process_frame
	_check(not panel.is_docked(), "close_panel resets docked state so reopening is fullscreen")

	# 2. Cross-panel jump Politics -> Economy Tax (district-scoped detailed editing)
	panel.show_section("economy", model)
	panel.focus_economy_district_tax(1, "income")
	await process_frame
	var eco_dossier: EconomyDossier = panel.get_node("%EconomyDossier")
	var eco_ws: EconomyWorkspace = eco_dossier.economy_workspace()
	_check(eco_dossier.current_chapter() == "tax", "focus_economy_district_tax opens Economy tax chapter")
	_check(eco_ws.selected_district_id() == 1, "EconomyWorkspace locks tax scope to district 1")
	_check((eco_dossier.get_node("%ScopeBox") as Control).visible, "Unified EconomyDossier ScopeBox is visible on tax page")
	_check(not (eco_ws.get_node("%DistrictTaxScopeBar") as Control).visible,
		"Embedded EconomyWorkspace hides redundant DistrictTaxScopeBar")
	_check(eco_ws.tax_row_rate("income", "__default__", "income") == 15, "district 1 default income displays 15%")
	_check(eco_ws.tax_row_rate("income", "farmer", "income") == 5, "district 1 farmer override displays 5%")
	_check(eco_ws.tax_row_rate("income", "artisan", "income") == 15, "district 1 artisan inherits district 15%")

	# Submit district default tax change
	ctrl.commands.clear()
	eco_ws.preview_default_rate_for_test("income", "income", 22)
	eco_ws.confirm_default_rate_for_test("income", "income")
	_check(ctrl.commands.size() == 1, "district default edit submits 1 command")
	if ctrl.commands.size() >= 1:
		_check(ctrl.commands[0].type == &"country.admin.district.tax.set_default", "uses country.admin.district.tax.set_default")
		_check(int(ctrl.commands[0].payload.get("district_id", 0)) == 1, "payload carries district_id=1")
		_check(int(ctrl.commands[0].payload.get("rate_basis_points", 0)) == 2200, "payload carries 2200 bp")

	# Submit district item override
	ctrl.commands.clear()
	var artisan_card: Dictionary = (eco_ws.get("_rows") as Dictionary).get("income:artisan", {})
	eco_ws.preview_item_rate_for_test("income", "artisan", "income", 18)
	(artisan_card.spins["income"] as SpinBox).get_line_edit().text = "18"
	eco_ws.confirm_item_rate_for_test("income", "artisan", "income")
	_check(ctrl.commands.size() == 1, "district item override submits 1 command")
	if ctrl.commands.size() >= 1:
		_check(ctrl.commands[0].type == &"country.admin.district.tax.set_override", "uses country.admin.district.tax.set_override")
		_check(int(ctrl.commands[0].payload.get("district_id", 0)) == 1, "override payload carries district_id=1")
		_check(StringName(ctrl.commands[0].payload.get("item_id", &"")) == &"artisan", "override payload carries item_id=artisan")
		_check(int(ctrl.commands[0].payload.get("rate_basis_points", 0)) == 1800, "override payload carries 1800 bp")

	# Clear district item override
	ctrl.commands.clear()
	eco_ws.call("_on_reset_pressed", "income:farmer", "income")
	_check(ctrl.commands.size() == 1 and ctrl.commands[0].type == &"country.admin.district.tax.clear_override" \
		and int(ctrl.commands[0].payload.get("district_id", 0)) == 1 \
		and StringName(ctrl.commands[0].payload.get("item_id", &"")) == &"farmer",
		"district item reset submits country.admin.district.tax.clear_override")

	# Reset district policy button
	ctrl.commands.clear()
	eco_ws.reset_selected_district_tax()
	_check(ctrl.commands.size() == 1 and ctrl.commands[0].type == &"country.admin.district.tax.clear_policy",
		"reset_selected_district_tax submits country.admin.district.tax.clear_policy")

	# Switch back to national scope (0) -> commands revert to national tax
	ctrl.commands.clear()
	eco_ws.set_tax_district_scope(0)
	await process_frame
	_check(eco_ws.selected_district_id() == 0, "switches back to national tax scope")
	_check(eco_ws.tax_row_rate("income", "__default__", "income") == 10, "national default income displays 10%")
	eco_ws.preview_default_rate_for_test("income", "income", 14)
	eco_ws.confirm_default_rate_for_test("income", "income")
	_check(ctrl.commands.size() == 1 and ctrl.commands[0].type == &"country.tax.set_default",
		"national scope still submits country.tax.set_default")

	# 3. Cross-panel jump Politics -> Economy Dossier District Overview & Return to Politics
	panel.focus_economy_district_overview(2, 20, "industry")
	await process_frame
	_check(eco_dossier.current_chapter() == "industry", "focus_economy_district_overview opens target chapter")
	_check(eco_dossier.view_model().scope_district == 2 and eco_dossier.scope_cell() == 20,
		"focus_economy_district_overview locks EconomyDossier scope to district 2 / cell 20")
	var back_politics_btn := eco_dossier.get_node("%ScopeBackPolitics") as Button
	_check(back_politics_btn != null and back_politics_btn.visible, "ScopeBackPolitics button visible when district scope active")
	section_requests.clear()
	back_politics_btn.pressed.emit()
	await process_frame
	_check(section_requests.has("politics"), "ScopeBackPolitics navigates back to politics section")

	# 4. Docked mode scrim & input pass-through + Inline Coarse Tax + Rename + Relocate in AdminDistrictsWorkspace
	panel.show_section("politics", model)
	panel.focus_politics_chapter("districts", 2)
	await process_frame
	panel.set_docked(true)
	await process_frame
	var scrim := panel.get_node("Scrim") as Control
	_check(not scrim.visible and panel.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"Docked CountryPanel hides Scrim and lets left map receive mouse hover/clicks")

	# Inline Rename
	ctrl.commands.clear()
	var rename_btn := districts_ws.get_node("%BtnRename") as Button
	var rename_row := districts_ws.get_node("%InlineRenameRow") as Control
	var rename_input := districts_ws.get_node("%RenameInput") as LineEdit
	var rename_save := districts_ws.get_node("%BtnRenameSave") as Button
	rename_btn.pressed.emit()
	_check(rename_row.visible, "Clicking BtnRename opens InlineRenameRow")
	rename_input.text = "浙东行省"
	rename_save.pressed.emit()
	_check(ctrl.commands.size() == 1 and ctrl.commands[0].type == &"country.admin.district.rename"
		and int(ctrl.commands[0].payload.get("district_id", 0)) == 2
		and String(ctrl.commands[0].payload.get("display_name", "")) == "浙东行省",
		"Saving rename submits country.admin.district.rename")

	# Inline Coarse Tax Drawer (tap slot 2 = business tax on district 2, currently 18%)
	ctrl.commands.clear()
	var tax_slot2 := districts_ws.get_node("%TaxSlot2") as Button
	var coarse_drawer := districts_ws.get_node("%CoarseTaxDrawer") as Control
	tax_slot2.pressed.emit()
	await process_frame
	_check(coarse_drawer.visible and districts_ws.active_coarse_tax_kind() == 2,
		"Clicking TaxSlot2 opens inline CoarseTaxDrawer for business tax")
	var plus5_btn := districts_ws.get_node("%BtnTaxPlus5") as Button
	plus5_btn.pressed.emit()
	_check(ctrl.commands.size() == 1 and ctrl.commands[0].type == &"country.admin.district.tax.set_default"
		and int(ctrl.commands[0].payload.get("district_id", 0)) == 2
		and int(ctrl.commands[0].payload.get("kind", -1)) == 2
		and int(ctrl.commands[0].payload.get("rate_basis_points", 0)) == 2300,
		"Inline +5% stepper submits country.admin.district.tax.set_default (2300 bp)")
	ctrl.commands.clear()
	var inherit_btn := districts_ws.get_node("%BtnInheritKind") as Button
	inherit_btn.pressed.emit()
	_check(ctrl.commands.size() == 1 and ctrl.commands[0].type == &"country.admin.district.tax.clear_default"
		and int(ctrl.commands[0].payload.get("district_id", 0)) == 2
		and int(ctrl.commands[0].payload.get("kind", -1)) == 2,
		"Inline inherit button submits country.admin.district.tax.clear_default")

	# Relocate mode (BtnRelocate on non-capital district 2)
	var relocate_btn := districts_ws.get_node("%BtnRelocate") as Button
	_check(relocate_btn.visible, "BtnRelocate visible on non-capital district")
	relocate_btn.pressed.emit()
	await process_frame
	_check(districts_ws.is_planning_mode() and districts_ws.planning_moving_district_id() == 2,
		"Clicking BtnRelocate enters relocate planning mode for district 2")
	districts_ws.update_planning_preview({
		"valid": true, "name": "临河平原", "covered_count": 4,
		"newly_covered_count": 2, "abandoned_count": 1, "covered_population": 300.0})
	_check((districts_ws.get_node("%PlanPreviewMeta") as Label).text.contains("迁出退回散地 1 格"),
		"Relocate preview displays abandoned cell count")
	districts_ws.set_planning_mode(false, true)
	panel.set_docked(false)

	# Manual boundary editing: BtnBoundary requests planning mode with moving id -district
	var boundary_btn := districts_ws.get_node("BtnBoundary") if districts_ws.has_node("BtnBoundary") else null
	if boundary_btn == null:
		boundary_btn = districts_ws.find_child("BtnBoundary", true, false)
	_check(boundary_btn != null and boundary_btn.visible, "BtnBoundary is installed next to BtnRelocate")
	var boundary_requests: Array = []
	districts_ws.district_planning_requested.connect(func(active: bool, moving_id: int) -> void:
		boundary_requests.append([active, moving_id]))
	if boundary_btn != null:
		(boundary_btn as Button).pressed.emit()
	await process_frame
	_check(districts_ws.is_planning_mode() and districts_ws.planning_moving_district_id() == -2,
		"Clicking BtnBoundary enters boundary mode for district 2")
	_check(boundary_requests.size() == 1 and boundary_requests[0] == [true, -2],
		"BtnBoundary asks the host for boundary mode with moving id -2")
	_check((districts_ws.get_node("%PlanPreviewTitle") as Label).text.contains("点击与该区相邻的己方地块"),
		"Boundary banner explains the click interaction")
	_check(String((boundary_btn as Button).text) == "退出调整边界", "BtnBoundary turns into an exit button")
	districts_ws.set_planning_mode(false, true)
	panel.set_docked(false)

	# Direct entry from CellOverviewBoard district row -> CountryPanel.focus_politics_chapter(..., true)
	var overview_board := CellOverviewBoard.new()
	root.add_child(overview_board)
	overview_board.size = Vector2(320.0, 80.0)
	overview_board.set_model({
		"district": {
			"name": "北泉村直辖区",
			"district_id": 2,
			"covered": true,
			"is_center": true,
			"cell_count": 2,
			"color": Color(0.3, 0.5, 0.7),
			"can_edit_boundary": true,
		},
	})
	overview_board.queue_redraw()
	await process_frame
	var overview_boundary_clicks: Array[int] = []
	overview_board.boundary_edit_requested.connect(func(did: int) -> void: overview_boundary_clicks.append(did))
	var click_ev := InputEventMouseButton.new()
	click_ev.button_index = MOUSE_BUTTON_LEFT
	click_ev.pressed = true
	click_ev.position = overview_board._boundary_btn_rect.get_center()
	overview_board._gui_input(click_ev)
	_check(overview_board._boundary_btn_rect.size.x > 0.0 and overview_boundary_clicks == [2],
		"CellOverviewBoard district row click emits boundary_edit_requested(2)")
	# Foreign/uncovered district row must not expose a boundary button
	overview_board.set_model({
		"district": {
			"name": "未划入行政区",
			"district_id": 0,
			"covered": false,
			"can_edit_boundary": false,
		},
	})
	overview_board.queue_redraw()
	await process_frame
	_check(overview_board._boundary_btn_rect.size.x <= 0.0,
		"CellOverviewBoard hides boundary button for uncovered/foreign cells")
	overview_board.queue_free()

	panel.focus_politics_chapter("districts", 2, true)
	await process_frame
	_check(districts_ws.is_planning_mode() and districts_ws.planning_moving_district_id() == -2,
		"focus_politics_chapter(..., true) directly starts boundary editing for district 2")
	districts_ws.set_planning_mode(false, true)
	panel.set_docked(false)

	# 5. InspectorDistrictCard inline coarse tax adjustment & jump to fine tax
	var InspectorCardScript := preload("res://scripts/ui/components/inspector_district_card.gd")
	var inspector_host := VBoxContainer.new()
	var fake_panel := Control.new()
	fake_panel.set_meta("_dummy", true)
	fake_panel.add_user_signal("open_country_district_tax_requested", [{"name": "district_id", "type": TYPE_INT}])
	fake_panel.add_user_signal("open_country_district_politics_requested", [{"name": "district_id", "type": TYPE_INT}])
	fake_panel.add_user_signal("admin_district_preview_requested", [{"name": "cell", "type": TYPE_INT}, {"name": "active", "type": TYPE_BOOL}])
	fake_panel.add_user_signal("admin_district_add_requested", [{"name": "cell", "type": TYPE_INT}])
	fake_panel.add_user_signal("admin_district_remove_requested", [{"name": "did", "type": TYPE_INT}, {"name": "cell", "type": TYPE_INT}])
	var inspector_script := GDScript.new()
	inspector_script.source_code = "extends Control\nvar _player_controller\nsignal open_country_district_tax_requested(did)\nsignal open_country_district_politics_requested(did)\nsignal admin_district_preview_requested(c, a)\nsignal admin_district_add_requested(c)\nsignal admin_district_remove_requested(d, c)\n"
	inspector_script.reload()
	var typed_fake_panel := inspector_script.new() as Control
	typed_fake_panel.set("_player_controller", ctrl)
	root.add_child(typed_fake_panel)
	typed_fake_panel.add_child(inspector_host)
	InspectorCardScript.build(typed_fake_panel, inspector_host, {
		"cell": 11, "is_player_owned": true, "is_covered": true, "district_id": 1,
		"district_name": "首都直辖区", "district_cell_count": 3, "is_center": false,
		"is_capital_district": true, "has_custom_tax": true, "tax_summary": d1_tax,
		"district_count": 2, "district_limit": 3,
	})
	await process_frame
	ctrl.commands.clear()
	var icard := inspector_host.get_child(0) as PanelContainer
	var icoarse_btn := icard.get_node("Body/BtnRow/CoarseToggleBtn") as Button
	var idrawer := icard.get_node("Body/TaxSection/CoarseDrawer") as Control
	icoarse_btn.pressed.emit()
	_check(idrawer.visible, "InspectorDistrictCard CoarseToggleBtn opens inline coarse drawer")
	var iplus1 := icard.get_node("Body/TaxSection/CoarseDrawer/Col/SliderRow/Plus1Btn") as Button
	iplus1.pressed.emit()
	_check(ctrl.commands.size() == 1 and ctrl.commands[0].type == &"country.admin.district.tax.set_default"
		and int(ctrl.commands[0].payload.get("rate_basis_points", 0)) == 1600,
		"InspectorDistrictCard inline +1% submits country.admin.district.tax.set_default (1600 bp)")
	var ilocal_status := icard.get_node("Body/LocalStatus") as Label
	_check(not ilocal_status.visible and idrawer.get_node("Col/SliderRow/RateVal").text == "16%",
		"InspectorDistrictCard updates the rate in place without a receipt")
	# InspectorDistrictCard AddBtn requires two-step confirmation
	ctrl.commands.clear()
	var iadd_btn := icard.get_node("Body/BtnRow/AddBtn") as Button
	iadd_btn.pressed.emit()
	_check(ctrl.commands.is_empty() and iadd_btn.text == "确认设为治所？",
		"InspectorDistrictCard first click arms AddBtn without submitting")
	iadd_btn.pressed.emit()
	_check(ctrl.commands.size() == 1 and ctrl.commands[0].type == &"country.admin.district.add"
		and int(ctrl.commands[0].payload.get("center_cell", -1)) == 11,
		"InspectorDistrictCard second click submits country.admin.district.add")

	# PoliticsWorkspace forwards current_day so pending district state clears next day,
	# and command_settled rejection rolls back optimistic count & surfaces reason.
	var p_model_day10 := model.duplicate(false)
	p_model_day10["current_day"] = 10
	panel.refresh_summary(p_model_day10)
	await process_frame
	panel.notify_district_planning_result(true, "已落印设立新行政中心，次日生效。", 0, 15)
	_check((districts_ws.get_node("%ListCount") as Label).text == "+1 待生效",
		"Pending district add shows +1 待生效 on day 10")
	panel.notify_district_command_settled(&"country.admin.district.add", {
		"ok": false, "code": "country_admin_district_limit_reached",
		"message": "已达到当前国家行政区划上限。",
	})
	_check((districts_ws.get_node("%ListCount") as Label).text.is_empty(),
		"Rejected command_settled rolls back optimistic +1 待生效")
	_check((districts_ws.get_node("%StatusBannerText") as Label).text.contains("已达到当前国家行政区划上限"),
		"Rejected command_settled surfaces reason in WorkspaceStatusBanner")
	panel.notify_district_planning_result(true, "已落印设立新行政中心，次日生效。", 0, 15)
	var p_model_day11 := model.duplicate(false)
	p_model_day11["current_day"] = 11
	panel.refresh_summary(p_model_day11)
	await process_frame
	_check((districts_ws.get_node("%ListCount") as Label).text.is_empty(),
		"Advancing current_day clears optimistic +1 待生效 via PoliticsWorkspace")
	_check(not (districts_ws.get_node("%WorkspaceStatusBanner") as Control).visible,
		"Advancing current_day auto-dismisses stale pending status banner")

	# 6. Gate negative-input refusal tests (PlayerCommandValidation)
	var ValidationScript := preload("res://scripts/game/player_command_validation.gd")
	var no_milestone := func(_id: String) -> bool: return false
	_check(not bool(ValidationScript._validate_command_args(null, null, no_milestone, &"country.admin.district.move", {"district_id": 0, "center_cell": 5}).get("ok", true)),
		"Validator refuses move with district_id <= 0")
	_check(not bool(ValidationScript._validate_command_args(null, null, no_milestone, &"country.admin.district.move", {"district_id": 2, "center_cell": -1}).get("ok", true)),
		"Validator refuses move with center_cell < 0")
	_check(not bool(ValidationScript._validate_command_args(null, null, no_milestone, &"country.admin.district.rename", {"district_id": 2, "display_name": "测".repeat(25)}).get("ok", true)),
		"Validator refuses rename with >=64 UTF-8 bytes")
	_check(not bool(ValidationScript._validate_command_args(null, null, no_milestone, &"country.admin.district.tax.clear_default", {"district_id": 2, "kind": 5}).get("ok", true)),
		"Validator refuses tax.clear_default with out-of-range kind=5")
	_check(not bool(ValidationScript._validate_command_args(null, null, no_milestone, &"country.admin.district.assign_cells", {"district_id": 0, "cells": PackedInt32Array([3])}).get("ok", true)),
		"Validator refuses assign_cells with district_id <= 0")
	_check(not bool(ValidationScript._validate_command_args(null, null, no_milestone, &"country.admin.district.assign_cells", {"district_id": 2, "cells": PackedInt32Array()}).get("ok", true)),
		"Validator refuses assign_cells without any cell")
	_check(not bool(ValidationScript._validate_command_args(null, null, no_milestone, &"country.admin.district.assign_cells", {"district_id": 2, "cells": PackedInt32Array([3, -1])}).get("ok", true)),
		"Validator refuses assign_cells with a negative cell")
	_check(not bool(ValidationScript._validate_command_args(null, null, no_milestone, &"country.admin.district.clear_cells", {"cells": PackedInt32Array()}).get("ok", true)),
		"Validator refuses clear_cells without any cell")
	_check(not bool(ValidationScript._validate_command_args(null, null, no_milestone, &"country.admin.district.clear_cells", {"cells": PackedInt32Array([-5])}).get("ok", true)),
		"Validator refuses clear_cells with a negative cell")
	var too_many := PackedInt32Array()
	for i in range(ValidationScript.ADMIN_DISTRICT_CELL_CHANGE_LIMIT + 1):
		too_many.append(i)
	_check(not bool(ValidationScript._validate_command_args(null, null, no_milestone, &"country.admin.district.assign_cells", {"district_id": 2, "cells": too_many}).get("ok", true)),
		"Validator refuses an oversized boundary request")
	_check(bool(ValidationScript._validate_command_args(null, null, no_milestone, &"country.admin.district.assign_cells", {"district_id": 2, "cells": PackedInt32Array([3]), "release_cells": PackedInt32Array([4])}).get("ok", false)),
		"Validator accepts a well formed boundary request")

	# 7. Real CountryPanel + DistrictPlanningRoutes integration:
	# Hiding CountryPanel during map planning must not re-entrantly cancel planning
	# via AdminDistrictsWorkspace._on_visibility_changed().
	var route_host := MockPlanningHost.new()
	var ui_root := Control.new()
	ui_root.name = "UIRoot"
	var modal_layer := Control.new()
	modal_layer.name = "ModalLayer"
	ui_root.add_child(modal_layer)
	route_host.add_child(ui_root)
	root.add_child(route_host)
	route_host._country_panel = panel
	route_host._player_controller = ctrl
	var on_req := func(active: bool, moving_id: int) -> void:
		route_host._on_district_planning_requested(active, moving_id)
	panel.district_planning_requested.connect(on_req)
	panel.show_section("politics", model)
	panel.focus_politics_chapter("districts", 2)
	await process_frame
	plan_btn.pressed.emit()
	await process_frame
	_check(route_host.is_district_planning_active(),
		"Clicking BtnPlanNew with real CountryPanel keeps DistrictPlanningRoutes active")
	_check(not panel.visible and route_host._district_planning_hid_country_panel,
		"Clicking BtnPlanNew hides CountryPanel to expose the map")
	_check(districts_ws.is_planning_mode(),
		"AdminDistrictsWorkspace stays in planning mode while CountryPanel is hidden for planning")
	_check(route_host._district_planning_bar != null and is_instance_valid(route_host._district_planning_bar)
		and route_host._district_planning_bar.visible,
		"DistrictPlanningBar is visible while CountryPanel is hidden")
	# Exiting planning mode restores CountryPanel and dismisses the bar cleanly.
	route_host._on_district_planning_toggled(false)
	await process_frame
	_check(not route_host.is_district_planning_active(),
		"Exiting planning mode deactivates DistrictPlanningRoutes")
	_check(panel.visible and not route_host._district_planning_hid_country_panel,
		"Exiting planning mode restores CountryPanel visibility")
	_check(not districts_ws.is_planning_mode(),
		"Exiting planning mode clears AdminDistrictsWorkspace planning state")
	# Relocate mode also hides CountryPanel and stays active.
	relocate_btn.pressed.emit()
	await process_frame
	_check(route_host.is_district_planning_active() and route_host._district_planning_moving_id == 2
		and not panel.visible,
		"Clicking BtnRelocate with real CountryPanel hides panel and stays active")
	route_host._on_district_planning_toggled(false)
	await process_frame
	_check(panel.visible and not route_host.is_district_planning_active(),
		"Exiting relocate planning restores CountryPanel")
	# Boundary mode also hides CountryPanel and stays active.
	if boundary_btn != null:
		(boundary_btn as Button).pressed.emit()
		await process_frame
		_check(route_host.is_district_planning_active() and not route_host._district_boundary_session.is_empty()
			and not panel.visible,
			"Clicking BtnBoundary with real CountryPanel hides panel and keeps boundary session active")
		route_host._on_district_planning_toggled(false)
		await process_frame
		_check(panel.visible and not route_host.is_district_planning_active()
			and route_host._district_boundary_session.is_empty(),
			"Exiting boundary planning restores CountryPanel and clears session")
	panel.district_planning_requested.disconnect(on_req)
	route_host.queue_free()

	# 8. Market balance (top 3 shortages/imports & top 3 surpluses/exports) + building_counts_by_type
	var m_facade := MockMarketFacade.new()
	m_facade.names = {0: "白银", 1: "铁矿", 2: "木材", 3: "盐", 4: "粮食", 5: "丝绸", 6: "茶叶", 7: "陶罐"}
	var gids := PackedStringArray(["silver", "iron", "wood", "salt", "grain", "silk", "tea", "pottery"])
	# Cells 10 and 11 share market_id=10: hh demand & shortage must not double-count, cell supply/trade sum.
	m_facade.snapshots[10] = {
		"ok": true, "market_id": 10, "good_ids": gids,
		"demand_ema": PackedInt64Array([5000, 8000, 10000, 2000, 5000, 2000, 3000, 1000]),
		"business_demand_ema": PackedInt64Array([0, 2000, 0, 0, 0, 0, 0, 0]),
		"offered_supply_ema": PackedInt64Array([0, 2000, 4000, 500, 15000, 8000, 9000, 3000]),
		"stock": PackedInt64Array([0, 1000, 2000, 500, 20000, 10000, 12000, 4000]),
		"shortage_q16": PackedInt32Array([65536, 32768, 0, 16384, 0, 0, 0, 0]),
		"price": PackedInt32Array([500000, 120000, 40000, 20000, 15000, 200000, 80000, 10000]),
		"trade_import_ema": PackedInt64Array([0, 3000, 6000, 0, 0, 0, 0, 0]),
		"trade_export_ema": PackedInt64Array([0, 0, 0, 0, 10000, 5000, 4000, 1000]),
	}
	m_facade.snapshots[11] = {
		"ok": true, "market_id": 10, "good_ids": gids,
		"demand_ema": PackedInt64Array([5000, 8000, 10000, 2000, 5000, 2000, 3000, 1000]),
		"business_demand_ema": PackedInt64Array([0, 0, 0, 0, 0, 0, 0, 0]),
		"offered_supply_ema": PackedInt64Array([0, 0, 0, 0, 5000, 2000, 1000, 0]),
		"stock": PackedInt64Array([0, 1000, 2000, 500, 20000, 10000, 12000, 4000]),
		"shortage_q16": PackedInt32Array([65536, 32768, 0, 16384, 0, 0, 0, 0]),
		"price": PackedInt32Array([500000, 120000, 40000, 20000, 15000, 200000, 80000, 10000]),
		"trade_import_ema": PackedInt64Array([0, 1000, 2000, 0, 0, 0, 0, 0]),
		"trade_export_ema": PackedInt64Array([0, 0, 0, 0, 2000, 1000, 0, 0]),
	}
	var mb := AdminDistrictViewModelScript._aggregate_market_balance(
		PackedInt32Array([10, 11]), m_facade)
	var top_sh: Array = mb.get("top_shortages", [])
	var top_su: Array = mb.get("top_surpluses", [])
	_check(top_sh.size() == 3, "Market balance caps top_shortages at 3")
	_check(top_su.size() == 3, "Market balance caps top_surpluses at 3")
	_check(String((top_sh[0] as Dictionary).get("name", "")) == "白银",
		"Highest-value 100%% shortage ranks first in top_shortages")
	_check(is_equal_approx(float((top_sh[0] as Dictionary).get("demand", 0.0)), 5.0),
		"Shared common-market household demand is not double-counted across member cells")
	_check(String((top_su[0] as Dictionary).get("name", "")) == "丝绸",
		"Highest-value export/surplus good ranks first in top_surpluses")
	_check(is_equal_approx(float((top_su[0] as Dictionary).get("net_export", 0.0)), 6.0),
		"Per-cell trade export flows sum across member cells in the same district")
	var ind_agg := AdminDistrictViewModelScript._aggregate_industries(
		PackedInt32Array([10]), m_facade, PackedInt32Array([0, 1]))
	_check(is_equal_approx(float(ind_agg.get("total_units", 0.0)), 17.0),
		"Industry aggregation reads native building_counts_by_type")
	var CardsScript := preload("res://scripts/ui/components/admin_districts_cards.gd")
	var mb_box := districts_ws.get_node("%MarketBalanceBox") as VBoxContainer
	var ind_card := districts_ws.get_node("%IndustryCard") as PanelContainer
	var sec_bar := districts_ws.get_node("%SectorBar") as DossierStackedBar
	var ind_list := districts_ws.get_node("%IndustryList") as VBoxContainer
	var ind_pool: Array[HBoxContainer] = []
	var mb_pools: Dictionary = {"shortages": [], "surpluses": []}
	var rendered := CardsScript.render_industries(ind_card, sec_bar, null, mb_box, ind_list,
		ind_pool, mb_pools, {"top_shortages": top_sh, "top_surpluses": top_su,
		"sectors": ind_agg.sectors, "top_buildings": ind_agg.top_buildings,
		"all_buildings": ind_agg.all_buildings, "total_building_type_count": ind_agg.total_types,
		"total_building_units": ind_agg.total_units}, false)
	_check(rendered and mb_box.visible, "IndustryCard renders MarketBalanceBox when shortages/surpluses exist")
	var sh_rows := (mb_box.get_node("ShortageSection/ShortageList") as VBoxContainer).get_children()
	var su_rows := (mb_box.get_node("SurplusSection/SurplusList") as VBoxContainer).get_children()
	_check(sh_rows.size() == 3 and (sh_rows[0] as Control).visible,
		"ShortageList renders 3 visible shortage/import rows")
	_check(su_rows.size() == 3 and (su_rows[0] as Control).visible,
		"SurplusList renders 3 visible surplus/export rows")
	_check(((sh_rows[0] as Control).get_node("Val") as Label).text.contains("缺口 100%"),
		"Shortage row formats shortage percentage")
	_check(((su_rows[0] as Control).get_node("Val") as Label).text.contains("出口"),
		"Surplus row formats surplus and export flow")

	# 8. Unified AdminDistrictNaming & EconomyDossierViewModel name_override consistency
	var NamingScript := preload("res://scripts/ui/admin_district_naming.gd")
	var sample_rows: Array = [
		{"district_id": 1, "center_cell": 10, "is_capital": true, "name_override": ""},
		{"district_id": 14, "center_cell": 20, "is_capital": false, "name_override": ""},
		{"district_id": 27, "center_cell": 30, "is_capital": false, "name_override": "江南行省"},
		{"district_id": 41, "center_cell": 40, "is_capital": false, "name_override": ""},
	]
	var map_no_cities := NamingScript.resolve_country_map(sample_rows)
	_check(String(map_no_cities.get(1, "")) == "首都直辖区",
		"Capital without settlement name resolves to 首都直辖区")
	_check(String(map_no_cities.get(14, "")) == "第一辖区",
		"Non-capital district with global id 14 uses country-local ordinal 第一辖区")
	_check(String(map_no_cities.get(27, "")) == "江南行省",
		"Custom name_override takes precedence over ordinal")
	_check(String(map_no_cities.get(41, "")) == "第三辖区",
		"Country-local ordinal advances deterministically without exposing global id 41")
	var map_with_cities := NamingScript.resolve_country_map(sample_rows, {10: "洛阳", 20: "青州", 30: "建康"})
	_check(String(map_with_cities.get(1, "")) == "洛阳直辖区",
		"Capital with named seat resolves to {seat}直辖区")
	_check(String(map_with_cities.get(14, "")) == "青州行政区",
		"Non-capital with named seat resolves to {seat}行政区")
	_check(String(map_with_cities.get(27, "")) == "江南行省",
		"Custom name_override overrides seat settlement name")
	var world_map := NamingScript.resolve_world_map({
		"district_ids": PackedInt32Array([1, 14, 2, 19]),
		"district_country_slots": PackedInt32Array([0, 0, 1, 1]),
		"district_center_cells": PackedInt32Array([10, 20, 50, 60]),
		"district_name_overrides": PackedStringArray(["", "", "", ""]),
		"country_capital_cells": PackedInt32Array([10, 50]),
	})
	_check(String(world_map.get(14, "")) == "第一辖区" and String(world_map.get(19, "")) == "第一辖区",
		"World overlay naming numbers each country's non-capital districts independently")

	var DossierVM := preload("res://scripts/ui/economy_dossier_view_model.gd")
	var dossier_vm := DossierVM.new()
	dossier_vm.configure({
		"country_handle": 1,
		"districts": {
			"ok": true,
			"districts": [
				{"district_id": 1, "center_cell": 10, "is_capital": true, "name_override": "", "cell_count": 3},
				{"district_id": 14, "center_cell": 20, "is_capital": false, "name_override": "", "cell_count": 2},
				{"district_id": 27, "center_cell": 30, "is_capital": false, "name_override": "江南行省", "cell_count": 2},
			],
		},
	})
	dossier_vm.scope_district = 27
	dossier_vm.scope_cell = 30
	_check(dossier_vm.scope_label() == "江南行省",
		"EconomyDossierViewModel.scope_label reads name_override")
	dossier_vm.scope_district = 14
	dossier_vm.scope_cell = 20
	_check(dossier_vm.scope_label() == "第一辖区",
		"EconomyDossierViewModel.scope_label uses country-local ordinal instead of #14")
	var scope_opts: Array = dossier_vm.scope_options()
	var opt_labels := PackedStringArray()
	for opt in scope_opts:
		opt_labels.append(String((opt as Dictionary).get("label", "")))
	_check(opt_labels.has("区划：江南行省（2 格）") and opt_labels.has("区划：第一辖区（2 格）"),
		"EconomyDossierViewModel.scope_options reads name_override and hides global district_id")

	fake_panel.free()
	typed_fake_panel.queue_free()
	panel.queue_free()
	if _failures.is_empty():
		print("PASS admin_district_ui_flow_test")
		quit(0)
	else:
		print("FAIL admin_district_ui_flow_test (%d failures)" % _failures.size())
		quit(1)
