class_name GameUIManager
extends "res://scripts/ui/game_ui/hud_presentation.gd"

const GoodChainRoutesScript = preload("res://scripts/ui/game_ui/good_chain_routes.gd")

var _good_chain_dialog: Control

## Connects the game HUD scene and player session to the presentation routes.


func _exit_tree() -> void:
	_release_annual_prefetch()
	_overlay_component.release_screen_stack()

func _ready() -> void:
	layer = 20
	# [qa-ui-hide 2026-11-02] 二分"渲染线程崩溃是否由 UI 绘制引起"：
	# PK_UI_HIDE_ALL=1（桌面）或 pk_debug.cfg 的 `[ui] hide_all=true`（安卓）时
	# 整层 UI 隐藏（世界照常渲染）。正式包不设这些开关。
	var hide_all := OS.get_environment("PK_UI_HIDE_ALL") == "1"
	if not hide_all:
		var qa_cfg := ConfigFile.new()
		if qa_cfg.load("user://pk_debug.cfg") == OK:
			hide_all = bool(qa_cfg.get_value("ui", "hide_all", false))
	if hide_all:
		visible = false
		print("[ui] QA: HUD hidden")
	_country_ui_event_refresh_enabled = bool(Engine.get_meta(
		&"country_ui_event_refresh_enabled", true))
	_gm_available = gm_available_for_build(OS.is_debug_build(), Engine.is_editor_hint())
	_bind_ui()
	# 悬停卡和展板统一扫描。族谱随后入树，让动态监听也覆盖下拉框的内部滚动区。
	_apply_touch_hud_metrics()
	_family_pins = $UIRoot/PanelLayer/FamilyPins
	_family_pins.hud = self
	_family_pins.bind_registry()
	if _cell_hover_card != null: _cell_hover_card.bind_pin_board(_family_pins)
	_family_pins.resized.connect(_place_family_pins)
	get_viewport().size_changed.connect(_place_family_pins)
	if _colonization_panel != null:
		_colonization_panel._plans.branch_previewed.connect(_family_pins.preview_branch)
		_colonization_panel._plans.comparison.connect(_family_pins.place)
		_family_pins.registry_updated.connect(_colonization_panel._plans.publish_registry)
		_colonization_panel.visibility_changed.connect(_place_family_pins)
		_colonization_panel.resized.connect(_place_family_pins)
	_place_family_pins()
	_family_pins.registry_updated.connect(func(view: Dictionary):
		if is_instance_valid(_colonization_route): _colonization_route.publish_registry(view))
	if _right_panel != null: _right_panel.family_registry_requested.connect(_family_pins.open_registry)
	if _colonization_panel != null: _colonization_panel._plans.registry_requested.connect(_family_pins.open_registry)
	if _right_panel != null and _right_panel._family_workspace != null:
		var fw := _right_panel._family_workspace
		fw.visibility_changed.connect(_place_family_pins)
		fw.item_rect_changed.connect(_place_family_pins)
		_right_panel.item_rect_changed.connect(_place_family_pins)
		fw.pin_requested.connect(_family_pins.toggle)
		fw.branch_locate_requested.connect(func(cell_idx: int) -> void:
			ColonizationRoutesScript._on_family_branch_locate(self, cell_idx))
		fw.branch_inspect_requested.connect(func(handle: int, cell_idx: int) -> void:
			ColonizationRoutesScript._on_family_branch_inspect(self, handle, cell_idx))
		fw.branch_distribution_toggled.connect(func(handle: int, enabled: bool) -> void:
			ColonizationRoutesScript._on_family_branch_distribution_toggled(self, handle, enabled))
		fw.registry_requested.connect(func(query_text: String) -> void:
			ColonizationRoutesScript._on_family_workspace_registry_requested(self, query_text))
		_family_pins.pins_changed.connect(_right_panel.set_pinned_cells)
		_family_pins.capacity_reached.connect(func(): fw._pin_button.text = "钉选已满")
	show_loading("正在生成世界")


static func gm_available_for_build(debug_build: bool, editor_hint: bool) -> bool:
	return debug_build or editor_hint


func set_diagnostics_source(source: Node) -> void:
	if _diagnostics_source != null and _diagnostics_source.has_signal("gm_toggle_changed"):
		var old_callback := Callable(self, "_on_runtime_gm_toggle_changed")
		if _diagnostics_source.is_connected("gm_toggle_changed", old_callback):
			_diagnostics_source.disconnect("gm_toggle_changed", old_callback)
	if _diagnostics_source != null and _diagnostics_source.has_signal("gm_tod_preview_changed"):
		var old_sun_callback := Callable(self, "_on_gm_tod_preview_changed")
		if _diagnostics_source.is_connected("gm_tod_preview_changed", old_sun_callback):
			_diagnostics_source.disconnect("gm_tod_preview_changed", old_sun_callback)
	_diagnostics_source = source
	if source != null and source.has_signal("gm_toggle_changed"):
		var callback := Callable(self, "_on_runtime_gm_toggle_changed")
		if not source.is_connected("gm_toggle_changed", callback):
			source.connect("gm_toggle_changed", callback)
	if source != null and source.has_signal("gm_tod_preview_changed"):
		var sun_callback := Callable(self, "_on_gm_tod_preview_changed")
		if not source.is_connected("gm_tod_preview_changed", sun_callback):
			source.connect("gm_tod_preview_changed", sun_callback)
	if _gm_console != null:
		_gm_console.set_main(source)
	if _perf_hud != null:
		_perf_hud.set_main(source)
	_sync_military_map_toolbar()


func set_era_ceremony_suppressed(enabled: bool) -> void:
	_era_ceremony_suppressed = enabled
	if enabled and is_era_ceremony_playing():
		_era_ceremony.skip()


func _ensure_era_panel() -> void:
	if _era_panel != null and is_instance_valid(_era_panel):
		return
	var host := get_node_or_null("UIRoot/EraOverlayLayer") as Control
	if host == null:
		return
	_era_panel = EraAdvancementPanelScene.instantiate() as EraAdvancementPanel
	_era_panel.name = "EraAdvancementPanel"
	host.add_child(_era_panel)
	# 纸笺垫底、晋升光带压在上面。纸徽已归 HUDLayer（面板之下），这里不再需要把它排在纸徽之前。
	host.move_child(_era_panel, 0)
	_bind_era_panel()


func _start_era_ceremony(old_index: int, new_index: int, buffs: PackedStringArray) -> void:
	_era_component._start_era_ceremony(self, old_index, new_index, buffs)


func set_player_controller(controller) -> void:
	if _player_controller is PlayerController and _player_controller.panel_access.changed.is_connected(sync_panel_access):
		_player_controller.panel_access.changed.disconnect(sync_panel_access)
	if _player_controller != null and _player_controller.has_signal("command_completed"):
		var old_audio := Callable(self, "_on_player_command_completed_audio")
		if _player_controller.command_completed.is_connected(old_audio):
			_player_controller.command_completed.disconnect(old_audio)
	if _player_controller != null and _player_controller.has_signal("country_committed"):
		var old_callback := Callable(self, "_on_country_committed")
		if _player_controller.country_committed.is_connected(old_callback):
			_player_controller.country_committed.disconnect(old_callback)
	if _player_controller != null and _player_controller.has_signal("command_settled"):
		var old_settled := Callable(self, "_on_player_command_settled")
		if _player_controller.command_settled.is_connected(old_settled):
			_player_controller.command_settled.disconnect(old_settled)
	_disconnect_era_advancement_signals()
	_player_controller = controller
	if controller is PlayerController:
		controller.panel_access.changed.connect(sync_panel_access)
	sync_panel_access()
	if _pause_menu != null:
		_pause_menu.event_pause_reader = Callable(controller.narrative_service(), "event_pause_mask") \
			if controller != null and controller.has_method("narrative_service") else Callable()
	_connect_era_advancement_signals()
	if _player_controller != null and _player_controller.has_signal("command_completed"):
		var audio_callback := Callable(self, "_on_player_command_completed_audio")
		if not _player_controller.command_completed.is_connected(audio_callback):
			_player_controller.command_completed.connect(audio_callback)
	if _country_panel != null and _country_panel.has_method("set_player_controller"):
		_country_panel.set_player_controller(controller)
	if _right_panel != null and _right_panel.has_method("set_player_controller"):
		_right_panel.set_player_controller(controller)
	if _colonization_panel != null:
		_colonization_panel.set_player_controller(controller)
	_refresh_dispatch_status()
	if _player_controller != null and _player_controller.has_signal("country_committed"):
		var callback := Callable(self, "_on_country_committed")
		if not _player_controller.country_committed.is_connected(callback):
			_player_controller.country_committed.connect(callback)
	if _player_controller != null and _player_controller.has_signal("command_settled"):
		var settled := Callable(self, "_on_player_command_settled")
		if not _player_controller.command_settled.is_connected(settled):
			_player_controller.command_settled.connect(settled)


func sync_panel_access(unlocked: Array = []) -> void:
	_country_component.sync_panel_access(self)
	if _research_toast != null:
		for section in unlocked:
			_research_toast.show_section_unlocked(section)


func _connect_era_advancement_signals() -> void:
	if _player_controller == null:
		return
	if _player_controller.has_signal("era_advancement_changed"):
		var changed := Callable(self, "_on_era_advancement_changed")
		if not _player_controller.era_advancement_changed.is_connected(changed):
			_player_controller.era_advancement_changed.connect(changed)
	if _player_controller.has_signal("era_advanced"):
		var advanced := Callable(self, "_on_player_era_advanced")
		if not _player_controller.era_advanced.is_connected(advanced):
			_player_controller.era_advanced.connect(advanced)


func _disconnect_era_advancement_signals() -> void:
	if _player_controller == null:
		return
	if _player_controller.has_signal("era_advancement_changed"):
		var changed := Callable(self, "_on_era_advancement_changed")
		if _player_controller.era_advancement_changed.is_connected(changed):
			_player_controller.era_advancement_changed.disconnect(changed)
	if _player_controller.has_signal("era_advanced"):
		var advanced := Callable(self, "_on_player_era_advanced")
		if _player_controller.era_advanced.is_connected(advanced):
			_player_controller.era_advanced.disconnect(advanced)


func _bind_ui() -> void:
	_top_bar = get_node("UIRoot/HUDLayer/PlayerTopBar") as PlayerTopBar
	_top_bar.pause_toggled.connect(func(paused: bool) -> void: pause_toggled.emit(paused))
	_top_bar.speed_selected.connect(func(speed: float) -> void: speed_selected.emit(speed))
	_top_bar.day_night_toggled.connect(
		func(enabled: bool) -> void: day_night_toggled.emit(enabled))
	_top_bar.setup_requested.connect(toggle_pause_menu)
	_top_bar.gm_requested.connect(toggle_gm_panel)
	_top_bar.annual_history_requested.connect(func() -> void: annual_history_requested.emit())
	_top_bar.dispatch_requested.connect(_open_dispatch_progress)
	_top_bar.layout_height_changed.connect(func(_h: float) -> void: _layout_top_bar())
	_top_bar.set_gm_available(false)
	_layout_top_bar()
	_status_card = get_node_or_null("UIRoot/HUDLayer/HudStatusCard") as HudStatusCard
	if _status_card != null:
		_top_bar.status_hovered.connect(_on_top_bar_status_hovered)
		_top_bar.status_pressed.connect(_on_top_bar_status_pressed)
	_alert_strip = get_node_or_null("UIRoot/HUDLayer/HudAlertStrip") as Control
	if _alert_strip != null and _alert_strip.has_signal("alert_activated"):
		_alert_strip.alert_activated.connect(func(alert_key: String, payload: Dictionary) -> void:
			_era_component.on_hud_alert_activated(self, alert_key, payload))

	_right_panel = get_node("UIRoot/PanelLayer/RightPanel") as InspectorPanel
	_right_panel.set_player_controller(_player_controller)
	_right_panel.close_requested.connect(func() -> void: clear_selection_requested.emit())
	_right_panel.population_discontent_changed.connect(population_discontent_changed.emit)
	_right_panel.tab_data_requested.connect(_on_inspector_tab_data_requested)
	_right_panel.visibility_changed.connect(_on_inspector_visibility_changed)
	_right_panel.object_details_requested.connect(_on_object_details_requested)
	_right_panel.detail_visibility_changed.connect(
		_on_inspector_detail_visibility_changed)
	_right_panel.list_wing_visibility_changed.connect(
		_on_inspector_list_wing_visibility_changed)
	_right_panel.family_colonization_requested.connect(
		_on_family_colonization_requested)
	_right_panel.construction_page_requested.connect(_on_construction_page_requested)
	_right_panel.construction_requested.connect(_on_construction_requested)
	_right_panel.construction_fold_action_requested.connect(
		_on_construction_fold_action_requested)
	_right_panel.colonization_requested.connect(_on_colonization_requested)
	_right_panel.trade_orders_page_requested.connect(
		_on_trade_orders_page_requested)
	_right_panel.trade_order_locate_requested.connect(
		_on_trade_order_locate_requested)
	_right_panel.military_cell_requested.connect(_on_military_cell_requested)
	_right_panel.military_state_building_requested.connect(
		_on_military_state_building_requested)
	_right_panel.military_corps_roster_requested.connect(
		_on_military_corps_roster_requested)
	_right_panel.military_army_selected.connect(
		_on_military_army_selected)
	_right_panel.military_dossier_action_requested.connect(
		_on_military_dossier_action_requested)
	_right_panel.military_dossier_army_selected.connect(
		_on_military_dossier_army_selected)
	_right_panel.tax_paint_mode_requested.connect(open_tax_paint)
	if _right_panel.has_signal("macro_construction_requested"):
		_right_panel.macro_construction_requested.connect(
			func(bid: String, cnt: int, bname: String) -> void:
				open_macro_construction(bid, cnt, -1, bname))
	if _right_panel.has_signal("admin_district_add_requested"):
		_right_panel.admin_district_add_requested.connect(func(center_cell: int) -> void:
			if _player_controller == null:
				return
			var res: Dictionary = _player_controller.request_command(
				PlayerController.COMMAND_ADMIN_DISTRICT_ADD,
				{"center_cell": center_cell})
			if not bool(res.get("ok", false)):
				show_transient_message("无法设立行政中心：%s" % String(res.get("reason", "条件不满足")))
		)
	if _right_panel.has_signal("admin_district_remove_requested"):
		_right_panel.admin_district_remove_requested.connect(func(district_id: int, center_cell: int) -> void:
			if _player_controller == null:
				return
			var res: Dictionary = _player_controller.request_command(
				PlayerController.COMMAND_ADMIN_DISTRICT_REMOVE,
				{"district_id": district_id, "center_cell": center_cell})
			if not bool(res.get("ok", false)):
				show_transient_message("无法撤销行政中心：%s" % String(res.get("reason", "条件不满足")))
		)
	if _right_panel.has_signal("admin_district_preview_requested"):
		_right_panel.admin_district_preview_requested.connect(func(center_cell: int, active: bool) -> void:
			if _player_controller == null:
				return
			if not active:
				if _district_hover_layer != null:
					_district_hover_layer.set_planning_mode(false)
				if _player_controller.has_method("clear_cell_highlights"):
					_player_controller.clear_cell_highlights()
				return
			if _player_controller.has_method("preview_admin_district"):
				var preview: Dictionary = _player_controller.preview_admin_district(center_cell)
				if bool(preview.get("ok", false)):
					var covered: PackedInt32Array = preview.get("covered_cells", PackedInt32Array())
					if _district_hover_layer != null:
						_district_hover_layer.set_planning_mode(true)
						_district_hover_layer.set_planning_preview({
							"valid": bool(preview.get("can_create", true)),
							"center_cell": center_cell,
							"newly_covered_cells": preview.get("newly_covered_cells", covered),
							"reassigned_cells": preview.get("reassigned_cells", PackedInt32Array()),
						})
					else:
						_player_controller.highlight_cells(covered, false)
		)
	if _right_panel.has_signal("open_country_district_tax_requested"):
		_right_panel.open_country_district_tax_requested.connect(open_country_district_tax)
	if _right_panel.has_signal("open_country_business_tax_requested"):
		_right_panel.open_country_business_tax_requested.connect(open_country_business_tax)
	if _right_panel.has_signal("open_country_regime_requested"):
		_right_panel.open_country_regime_requested.connect(open_country_regime)
	if _right_panel.has_signal("open_country_district_politics_requested"):
		_right_panel.open_country_district_politics_requested.connect(open_country_district_politics)
	if _right_panel.has_signal("open_country_district_boundary_requested"):
		_right_panel.open_country_district_boundary_requested.connect(open_country_district_boundary)
	if _right_panel.has_signal("open_country_diplomacy_requested"):
		_right_panel.open_country_diplomacy_requested.connect(open_country_diplomacy)
	_hud_layout().bind_portrait_sheet_signals(_right_panel)
	_layout_right_panel()

	_colonization_panel = get_node(
		"UIRoot/ModalLayer/ColonizationPlannerPanel") as ColonizationPlannerPanel
	_colonization_panel.set_player_controller(_player_controller)
	_colonization_panel.closed.connect(_on_dispatch_closed)
	_colonization_panel.target_selection_requested.connect(func() -> void:
		_colonization_targeting = {"active": true})
	_colonization_panel.source_selection_requested.connect(func() -> void:
		_colonization_targeting = {"active": true})
	_colonization_panel.planning_context_changed.connect(_on_colonization_planning_context)
	_colonization_panel.route_requested.connect(func(detail: Dictionary) -> void:
		if _colonization_route != null:
			_colonization_route.show_quote(detail)
	)
	_colonization_panel.route_cleared.connect(func() -> void:
		if _colonization_route != null:
			_colonization_route.clear_route()
	)
	_colonization_panel.start_requested.connect(_on_colonization_start_requested)
	_colonization_panel.cancel_requested.connect(_on_colonization_cancel_requested)
	_colonization_panel.expedition_selected.connect(_on_expedition_selected)
	if _colonization_panel.has_signal("resource_lens_toggled"):
		_colonization_panel.resource_lens_toggled.connect(func(enabled: bool) -> void:
			ColonizationRoutesScript._on_resource_lens_toggled(self, enabled))
	if _colonization_panel.has_signal("locate_cell_requested"):
		_colonization_panel.locate_cell_requested.connect(func(cell: int) -> void:
			ColonizationRoutesScript._on_locate_cell_requested(self, cell))
	_colonization_panel.resized.connect(_layout_map_overlay_toolbar)
	_refresh_dispatch_status()
	# 议和窗口：与开拓面板同一条「地图作业面」通道，但它的草案是交割地块。
	_peace_window = get_node_or_null("UIRoot/ModalLayer/MilitaryPeaceWindow")
	if _peace_window != null:
		_peace_window.closed.connect(_on_peace_window_closed)
		_peace_window.submit_requested.connect(_on_peace_submit_requested)
		_peace_window.offer_response_requested.connect(func(p: Dictionary) -> void: preload("res://scripts/ui/game_ui/military_peace_routes.gd")._on_peace_offer_response_requested(self, p))
		_peace_window.locate_cell_requested.connect(_on_peace_locate_requested)
	_debug_layer = get_node("UIRoot/DebugLayer") as Control

	if _gm_available:
		# Keep debug panels and recorders out of the release scene's script dependencies.
		var console_script: Script = load("res://scripts/ui/debug_console.gd")
		_gm_console = console_script.new()
		_gm_console.name = "GMConsole"
		_gm_console.console_mode = console_script.ConsoleMode.PLAYER_GM
		_gm_console.set_anchors_preset(Control.PRESET_LEFT_WIDE)
		_gm_console.custom_minimum_size = Vector2.ZERO
		_debug_layer.add_child(_gm_console)
		_gm_console.set_gm_local_toggle_provider(
			Callable(self, "_get_local_gm_toggle_state"),
			Callable(self, "_set_local_gm_toggle"))
		_gm_console.visibility_changed.connect(_sync_gm_sun_handle)
		_gm_console.visibility_changed.connect(func() -> void:
			if not _gm_console.visible:
				notify_workspace_closed())
		_layout_gm_panel()

	_perf_hud = get_node("UIRoot/HUDLayer/PerfMiniHUD") as PerfMiniHUD

	_map_overlay_toolbar = get_node("UIRoot/HUDLayer/MapOverlayToolbar") as MapOverlayToolbar
	_map_overlay_toolbar.overlay_requested.connect(_on_map_overlay_requested)
	_map_overlay_toolbar.overlay_cleared.connect(_on_map_overlay_cleared)
	_map_overlay_toolbar.submenu_visibility_changed.connect(func(_opened: bool) -> void:
		if _hud_layout_component != null:
			_hud_layout_component._layout_alert_strip())
	_layout_map_overlay_toolbar()
	_military_map_toolbar = get_node_or_null("UIRoot/HUDLayer/MilitaryMapToolbar") as MilitaryMapToolbar
	if _military_map_toolbar != null:
		_military_map_toolbar.layer_toggled.connect(_on_military_layer_toggled)
		if _map_overlay_toolbar != null and _map_overlay_toolbar.has_method("set_military_toolbar"):
			_map_overlay_toolbar.call("set_military_toolbar", _military_map_toolbar)

	_country_action_bar = get_node("UIRoot/HUDLayer/CountryActionBar") as CountryActionBar
	_country_action_bar.section_selected.connect(open_country_section)
	_layout_country_action_bar()
	_ensure_research_toast()

	_map_overlay_legend = get_node("UIRoot/HUDLayer/MapOverlayLegend") as OverlayLegend
	if _map_overlay_legend.has_signal("close_requested"):
		_map_overlay_legend.close_requested.connect(func() -> void:
			if _map_overlay_toolbar != null:
				_map_overlay_toolbar.clear_active_overlay())
	# Bottom-right is outside the map's main reading line and the left tool
	# palette. The layout helper shifts it left whenever Inspector is visible.
	_map_overlay_legend.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_map_overlay_legend.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_map_overlay_legend.grow_vertical = Control.GROW_DIRECTION_BEGIN
	get_viewport().size_changed.connect(_apply_ui_safe_area)
	get_viewport().size_changed.connect(_apply_touch_hud_metrics)
	get_viewport().size_changed.connect(_layout_overlay_legend)
	get_viewport().size_changed.connect(_layout_gm_panel)
	get_viewport().size_changed.connect(_layout_country_action_bar)
	get_viewport().size_changed.connect(_layout_top_bar)
	get_viewport().size_changed.connect(_layout_right_panel)
	get_viewport().size_changed.connect(_layout_family_founding_dialog)
	_apply_ui_safe_area()
	_layout_overlay_legend()
	_log_ui_layout_diagnostics("bind_ui")

	if _diagnostics_source != null:
		set_diagnostics_source(_diagnostics_source)

	_country_panel = get_node("UIRoot/PanelLayer/CountryPanel") as CountryPanel
	_country_panel.close_requested.connect(func() -> void:
		if _country_action_bar != null:
			_country_action_bar.set_active("")
		_country_component._dock_routes.on_panel_closed(self)
		_restore_inspector_after_country()
		notify_workspace_closed()
	)
	_country_panel.visibility_changed.connect(func() -> void:
		if not _country_panel.visible:
			notify_workspace_closed())
	_country_panel.section_selected.connect(open_country_section)
	_country_panel.district_family_requested.connect(func(cell: int, family: int) -> void:
		if _map == null or _player_controller == null:
			return
		_locate_cell_from_country_panel(cell)
		_player_controller.select_cell(_map.cell_at(cell))
		call_deferred("_on_object_details_requested", {"kind":"family", "row_id":"family_%d" % family}))
	_country_panel.locate_cell_requested.connect(_locate_cell_from_country_panel)
	_country_panel.target_cells_requested.connect(_on_target_cells_from_country_panel)
	if _country_panel.has_signal("dock_requested"):
		_country_panel.dock_requested.connect(func() -> void:
			_country_component._on_dock_from_country_panel(self))
	if _country_panel.has_signal("undock_requested"):
		_country_panel.undock_requested.connect(_on_undock_from_country_panel)
	if _country_panel.has_signal("spatial_context_changed"):
		_country_panel.spatial_context_changed.connect(func() -> void:
			_country_component._on_country_spatial_context_changed(self))
	if _country_panel.has_signal("district_planning_requested"):
		_country_panel.district_planning_requested.connect(_on_district_planning_requested)
	elif _country_panel.has_signal("district_planning_toggled"):
		_country_panel.district_planning_toggled.connect(_on_district_planning_toggled)
	if _country_panel.has_signal("district_hover_focus_changed"):
		_country_panel.district_hover_focus_changed.connect(func(did: int) -> void:
			if _district_hover_layer != null:
				_district_hover_layer.set_panel_focus_district(did))
	if _country_panel.has_signal("peace_negotiation_requested"):
		_country_panel.peace_negotiation_requested.connect(open_military_peace)
	if _country_panel.has_signal("military_dossier_requested"):
		_country_panel.military_dossier_requested.connect(open_military_dossier)
	if _country_panel.has_signal("tax_paint_requested"):
		_country_panel.tax_paint_requested.connect(open_tax_paint)

	_loading_overlay = get_node("UIRoot/ModalLayer/WorldLoadingOverlay") as WorldLoadingOverlay

	var modal_layer := get_node("UIRoot/ModalLayer") as Control
	modal_layer.visibility_changed.connect(_announce_annual_report_workspace)
	_announce_annual_report_workspace()
	_pause_menu = get_node("UIRoot/ModalLayer/PauseMenu") as PauseMenu
	_pause_menu.visibility_requested.connect(
		func(open: bool) -> void: pause_menu_visibility_changed.emit(open))
	_pause_menu.return_menu_requested.connect(func() -> void: return_main_menu_requested.emit())
	_pause_menu.exit_requested.connect(func() -> void: exit_game_requested.emit())
	_era_reward_dialog = get_node(
		"UIRoot/ModalLayer/EraRewardDialog") as EraRewardDialog
	_era_reward_dialog.choice_requested.connect(
		func(generation: int, index: int) -> void:
			era_reward_choice_requested.emit(generation, index))
	_era_reward_dialog.dismiss_requested.connect(_on_era_popup_dismissed)
	# 时代徽记只是 HUD：挂在 HUDLayer 末位，画在日期栏之上、所有面板之下——
	# 国家卷宗的压暗遮罩、右侧检视面板与全部模态窗都能照常盖住它。
	# 晋升光带与纸笺仍在 EraOverlayLayer（PanelLayer 之上、ModalLayer 之下），
	# 让「徽记飞回日历」这类一次性演出在打开的卷宗之上仍然看得见。
	_era_indicator = get_node("UIRoot/HUDLayer/EraIndicator") as EraIndicator
	_era_flight = get_node("UIRoot/EraOverlayLayer/EraTransitionFlight") as Control
	_era_indicator.era_advanced.connect(_on_era_indicator_advanced)
	# defer 只在大典播放期间为真：大典结束后纸徽必须自己跟上模型，
	# 否则一旦接管的 landed 路径没走到，图标会永远停在旧时代。
	_era_indicator.defer_celebration = false
	_era_flight.landed.connect(_on_era_flight_landed)
	_era_indicator.pressed.connect(_on_era_indicator_pressed)
	_ensure_era_panel()
	_family_founding_dialog = get_node_or_null(
		"UIRoot/ModalLayer/FamilyFoundingDialog") as FamilyFoundingDialog
	if _family_founding_dialog != null:
		_family_founding_dialog.choice_requested.connect(
			func(offer_id: int, generation: int, index: int) -> void:
				family_founding_choice_requested.emit(offer_id, generation, index))
		_family_founding_dialog.locate_cell_requested.connect(
			_locate_cell_from_family_founding)
		_family_founding_dialog.collapsed_changed.connect(_on_founding_collapsed_changed)
		_layout_family_founding_dialog()
	_ensure_cell_hover_card()
	_pause_menu.move_to_front()
	GoodChainRoutesScript.bind_ui(self)


func _unhandled_input(event: InputEvent) -> void:
	# 议和窗口没有独立的「选点模式」——窗口开着时任何左键都算交割，Esc 通过统一返回栈关窗。
	if is_peace_window_open() and event is InputEventKey and event.pressed \
			and not event.echo and event.keycode == KEY_ESCAPE:
		dismiss_overlay_menu()
		get_viewport().set_input_as_handled()
		return
	if _status_card != null and _status_card.is_open() and TouchUI.is_touch():
		if (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
			_status_card_generation += 1
			_status_card_kind = ""
			_status_card.hide_card(true)
			get_viewport().set_input_as_handled()
			return
	if _colonization_panel == null or not (_colonization_panel.is_source_picking() \
			or _colonization_panel.is_target_picking()):
		return
	# 只有 Esc 退出显式选点。右键是地图平移键，吃掉它等于废掉拖动视角。
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_ESCAPE:
		_cancel_colonization_targeting()
		get_viewport().set_input_as_handled()


func show_era_reward_offer(offer: Dictionary) -> void:
	_era_component.show_era_reward_offer(self, offer)


func _build_era_overview() -> Dictionary:
	return _era_component._build_era_overview(self)


func _on_era_indicator_pressed() -> void:
	_era_component._on_era_indicator_pressed(self)


func _bind_era_panel() -> void:
	_era_panel.close_requested.connect(_close_era_panel)
	_era_panel.command_requested.connect(_on_era_panel_command)
	_era_panel.treasury_requested.connect(func() -> void:
		_close_era_panel()
		open_country_section("economy", "overview"))
	_era_panel.reward_requested.connect(func() -> void:
		era_reward_open_requested.emit())


func _close_era_panel() -> void:
	_era_component._close_era_panel(self)


func is_era_panel_open() -> bool:
	return _era_component.is_era_panel_open(self)


func _on_era_panel_command(command: StringName) -> void:
	_era_component._on_era_panel_command(self, command)


func _era_advancement_model(fresh: bool = false) -> Dictionary:
	return _era_component._era_advancement_model(self, fresh)


func _on_era_advancement_changed(snapshot: Dictionary) -> void:
	_era_component._on_era_advancement_changed(self, snapshot)


func _apply_era_advancement(snapshot: Dictionary) -> void:
	_era_component._apply_era_advancement(self, snapshot)


func _on_era_popup_dismissed() -> void:
	_era_component._on_era_popup_dismissed(self)


func _on_good_chain_requested(good_id: String, context: Dictionary = {}) -> void:
	GoodChainRoutesScript.open_good_chain(self, good_id, context)


func is_good_chain_open() -> bool:
	return GoodChainRoutesScript.is_open(self)


func close_good_chain() -> void:
	GoodChainRoutesScript.close(self)


func notify_era_reward_offer(offer: Dictionary) -> void:
	_era_component.notify_era_reward_offer(self, offer)


func _queue_era_indicator_refresh() -> void:
	if _era_refresh_queued or not is_inside_tree():
		return
	_era_refresh_queued = true
	get_tree().create_timer(0.10).timeout.connect(func() -> void:
		_era_refresh_queued = false
		_refresh_era_indicator())


func _refresh_era_indicator() -> void:
	if publication_views != null and publication_views.defer_ui_refresh(_refresh_era_indicator):
		return
	_era_component._refresh_era_indicator(self)


func _refresh_player_country_status(country_facade, economy_facade, handle: int,
		research: Dictionary = {}) -> void:
	_era_component._refresh_player_country_status(self, country_facade, economy_facade, handle, research)


func _on_top_bar_status_hovered(kind: String, entered: bool) -> void:
	if _status_card == null or not is_inside_tree() or _top_bar == null:
		return
	if TouchUI.is_touch():
		return
	_status_card_generation += 1
	var generation := _status_card_generation
	if not entered:
		await get_tree().create_timer(STATUS_CARD_HIDE_DELAY).timeout
		if generation == _status_card_generation and _status_card != null:
			_status_card.hide_card()
			_status_card_kind = ""
		return
	await get_tree().create_timer(STATUS_CARD_SHOW_DELAY).timeout
	if generation != _status_card_generation or _status_card == null:
		return
	var model := _build_status_card_model(kind)
	if model.is_empty():
		return
	_status_card_kind = kind
	_status_card_next_refresh_ms = Time.get_ticks_msec() + STATUS_CARD_REFRESH_MSEC
	_status_card.show_card(model, _top_bar.status_anchor(kind))


func _on_top_bar_status_pressed(kind: String) -> void:
	_era_component._on_top_bar_status_pressed(self, kind)


func _refresh_status_card() -> void:
	_era_component._refresh_status_card(self)


func _build_status_card_model(kind: String) -> Dictionary:
	return _era_component._build_status_card_model(self, kind)


func _on_era_indicator_advanced(model: Dictionary) -> void:
	_era_component._on_era_indicator_advanced(self, model)


func _on_player_era_advanced(old_index: int, new_index: int, buffs: PackedStringArray) -> void:
	_era_component._on_player_era_advanced(self, old_index, new_index, buffs)


func _ceremony_buffs_from_snapshot(new_index: int) -> PackedStringArray:
	return _era_component._ceremony_buffs_from_snapshot(self, new_index)


func is_era_ceremony_playing() -> bool:
	return _era_component.is_era_ceremony_playing(self)


func _on_era_ceremony_landed(new_index: int) -> void:
	_era_component._on_era_ceremony_landed(self, new_index)


func _land_era_on_badge(era_name: String) -> void:
	_era_component._land_era_on_badge(self, era_name)


func _on_era_ceremony_finished() -> void:
	_era_component._on_era_ceremony_finished(self)


func _abort_era_ceremony() -> void:
	_era_component._abort_era_ceremony(self)


func _notify_era_promoted(model: Dictionary) -> void:
	_era_component._notify_era_promoted(self, model)


func _on_era_flight_landed() -> void:
	_era_component._on_era_flight_landed(self)


func show_era_reward_error(message: String) -> void:
	_era_component.show_era_reward_error(self, message)


func show_era_reward_pending() -> void:
	_era_component.show_era_reward_pending(self)


func close_era_reward_offer() -> void:
	_era_component.close_era_reward_offer(self)


func is_era_reward_modal_open() -> bool:
	return _era_component.is_era_reward_modal_open(self)


func watch_family_choice(sequence: int, offer: int, index: int) -> void:
	var dlg := _family_founding_dialog
	if dlg == null or dlg.current_offer_id() != offer or dlg._is_split: return
	if index < 0 or index >= dlg._cards.size(): return
	_family_pins.watch(sequence, offer, dlg.current_cell_index(), dlg._cards[index]._candidate)


func _place_family_pins() -> void:
	if not is_instance_valid(_family_pins): return
	var left := _map_overlay_toolbar.primary_safe_width() if _map_overlay_toolbar != null else 96.0
	var y := 136.0
	if _colonization_panel != null and _colonization_panel.visible:
		left = get_viewport().get_visible_rect().size.x - _family_pins.size.x - UITokens.ARCHIVE_EDGE_INSET
		y = 94.0
	_family_pins.position = Vector2(left, y)
	# The dossier shares the inspector's sliding shell. On narrow screens
	# preserve the entire board (including folded cards) behind the book.
	var workspace := _right_panel._family_workspace if is_instance_valid(_right_panel) else null
	_family_pins.visible = not (is_instance_valid(workspace) and workspace.is_visible_in_tree()
		and _family_pins.get_global_rect().intersects(workspace.get_global_rect().grow(UITokens.ARCHIVE_EDGE_INSET)))


func family_board():
	return _family_pins


func _reopen_family_branch_dossier(request: Dictionary, resume_page: String) -> void:
	if _right_panel != null:
		_right_panel.select_tab("families")
	_on_object_details_requested(request)
	if _right_panel != null and _right_panel.family_workspace_open() and not resume_page.is_empty():
		_right_panel._family_workspace.select_page(resume_page, false)


func show_family_founding_offer(offer: Dictionary) -> void:
	_era_component.show_family_founding_offer(self, offer)

func show_family_founding_error(message: String) -> void:
	_era_component.show_family_founding_error(self, message)

func close_family_founding_offer() -> void:
	_era_component.close_family_founding_offer(self)

func is_family_founding_modal_open() -> bool:
	return _era_component.is_family_founding_modal_open(self)


func is_family_founding_holding_clock() -> bool:
	return _era_component.is_family_founding_holding_clock(self)


func bind_gm_sun_camera(camera: MapCamera) -> void:
	_overlay_component.bind_gm_sun_camera(self, camera)


func bind_player_camera(camera: MapCamera) -> void:
	_overlay_component.bind_player_camera(self, camera)


func _ensure_gm_sun_handle() -> void:
	_overlay_component._ensure_gm_sun_handle(self)


func _on_gm_sun_camera_moved(_world_rect: Rect2, _center: Vector2, _zoom_value: float) -> void:
	_overlay_component._on_gm_sun_camera_moved(self, _world_rect, _center, _zoom_value)


func _on_gm_tod_preview_changed(_active: bool) -> void:
	_overlay_component._on_gm_tod_preview_changed(self, _active)


func _sync_gm_sun_handle() -> void:
	_overlay_component._sync_gm_sun_handle(self)


func _position_gm_sun_handle() -> void:
	_overlay_component._position_gm_sun_handle(self)


func _on_gm_sun_handle_input(event: InputEvent) -> void:
	_overlay_component._on_gm_sun_handle_input(self, event)


func _apply_gm_sun_drag(screen_pos: Vector2) -> void:
	_overlay_component._apply_gm_sun_drag(self, screen_pos)


func _get_local_gm_toggle_state(toggle_id: String) -> Dictionary:
	return _overlay_component._get_local_gm_toggle_state(self, toggle_id)


func _set_local_gm_toggle(toggle_id: String, enabled: bool) -> Dictionary:
	return _overlay_component._set_local_gm_toggle(self, toggle_id, enabled)


func _on_runtime_gm_toggle_changed(toggle_id: String, enabled: bool) -> void:
	_overlay_component._on_runtime_gm_toggle_changed(self, toggle_id, enabled)
