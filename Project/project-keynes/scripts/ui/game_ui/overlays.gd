extends RefCounted

# G5 collaborator. The host owns all mutable state; it is passed per call.

const CellBoardScene = preload("res://scenes/ui/cell_board.tscn")
const UIScreenStackScript = preload("res://scripts/ui/ui_screen_stack.gd")
const DiplomacyTradePickRoutes = preload("res://scripts/ui/game_ui/diplomacy_trade_pick_routes.gd")

var _screen_stack = null
var _screen_stack_host = null

func _ensure_cell_hover_card(host) -> void:
	if host._cell_hover_card != null:
		_ensure_cell_board(host)
		return
	var hud := host.get_node_or_null("UIRoot/HUDLayer") as Control
	if hud == null:
		return
	var card := host.CellHoverCardScene.instantiate() as CellHoverCard
	if card == null:
		return
	card.name = "CellHoverCard"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(card)
	host._cell_hover_card = card
	# 悬停格语义只在这里解析一次；地名纸签与左侧展板都订阅这条信号。
	card.hover_cell_changed.connect(func(cell: int) -> void:
		_on_hover_cell_changed(host, cell))
	# 同格跨日或归属变化时，悬停卡按 REVALIDATE_MSEC 重建载荷；左侧展板借此刷新当日数据。
	card.payload_applied.connect(func(cell: int) -> void:
		_on_hover_payload_applied(host, cell))
	_ensure_cell_board(host)
	host._configure_cell_hover_card()


## 左侧展板：复用悬停卡的「当前悬停格」信号，自己不再解析指针。
## 展板实例与它的布局都挂在 HUD 布局组件上——它是既有各面板引用的落点，
## 宿主只保留悬停卡与展板之间的信号连接。
func _ensure_cell_board(host) -> void:
	var layout = host._hud_layout_component
	if layout == null:
		return
	if layout._cell_board == null:
		var panel_layer := host.get_node_or_null("UIRoot/PanelLayer") as Control
		if panel_layer == null:
			return
		var board := CellBoardScene.instantiate() as CellBoard
		if board == null:
			return
		board.name = "CellBoard"
		panel_layer.add_child(board)
		layout._cell_board = board
		layout._cell_hover_card = host._cell_hover_card
		# 两块浮层不互相遮挡：展板一出现就把自己的矩形推给卡片避让。
		board.visibility_changed.connect(func() -> void:
			if host._map_overlay_toolbar != null:
				host._map_overlay_toolbar.set_board_obscured(board.visible)
			layout.sync_board_avoidance())
		# GameUIManager already routes window resizes through the top bar and
		# right panel layouts. Both update the board with the new safe area.
		if host._cell_hover_card != null:
			board.on_hover_cell_changed(host._cell_hover_card.current_cell_index())
	layout._layout_cell_board()


func _on_military_layer_toggled(host, layer_id: StringName, enabled: bool) -> void:
	if host._diagnostics_source == null:
		return
	var layers = host._diagnostics_source.get("military_map_layers")
	if layers != null and layers.has_method("set_layer_visibility"):
		layers.set_layer_visibility(layer_id, enabled)


func _on_map_overlay_requested(host, request: Dictionary) -> void:
	var mode := int(request.get("mode", OverlayMode.MODE.NONE))
	var title := ""
	var icon_key := ""
	var hint := ""
	var occupancy_bit := -1
	if mode == OverlayMode.MODE.RESOURCE_RESERVE:
		var resource_id := StringName(request.get("resource_id", &""))
		for profile in ResourceProfileRegistry.ordered():
			if profile != null and profile.id == resource_id:
				title = profile.display_name
				icon_key = ResourceProfileRegistry.icon_key(profile)
				break
	elif mode == OverlayMode.MODE.BIO_OCCUPANCY:
		var signal_id := StringName(request.get("signal_id", &""))
		for entry in ResearchSignalCatalog.occupancy_overlay_entries():
			if StringName(entry.get("id", &"")) == signal_id:
				title = String(entry.get("display_name", ""))
				icon_key = String(entry.get("icon_key", &"ecology.growth"))
				occupancy_bit = int(entry.get("occupancy_bit", -1))
				break
	if host._map_overlay_legend != null:
		host._map_overlay_legend.update_for_mode(mode, title, hint, icon_key, occupancy_bit)
		host.call_deferred("_layout_overlay_legend")
	host.map_overlay_requested.emit(request)


func _on_map_overlay_cleared(host) -> void:
	if host._map_overlay_legend != null:
		host._map_overlay_legend.update_for_mode(OverlayMode.MODE.NONE)
	host.map_overlay_cleared.emit()

func bind_gm_sun_camera(host, camera: MapCamera) -> void:
	if host._gm_sun_camera != null and host._gm_sun_camera.view_changed.is_connected(host._on_gm_sun_camera_moved):
		host._gm_sun_camera.view_changed.disconnect(host._on_gm_sun_camera_moved)
	host._gm_sun_camera = camera
	if host._gm_sun_camera != null and not host._gm_sun_camera.view_changed.is_connected(host._on_gm_sun_camera_moved):
		host._gm_sun_camera.view_changed.connect(host._on_gm_sun_camera_moved)


## 悬停卡需要读玩家相机的屏幕→世界换算与平移/缩放状态。
## PlayerGame 在建图前就会调用，所以这里必须容忍 _map 尚未就绪。

func bind_player_camera(host, camera: MapCamera) -> void:
	host._player_camera = camera
	host._configure_cell_hover_card()



func _ensure_gm_sun_handle(host) -> void:
	if host._gm_sun_handle != null and is_instance_valid(host._gm_sun_handle):
		return
	host._gm_sun_handle = UIControlParts.button()
	host._gm_sun_handle.name = "GMTODSunHandle"
	host._gm_sun_handle.text = "☀"
	host._gm_sun_handle.tooltip_text = "拖动太阳位置"
	host._gm_sun_handle.custom_minimum_size = Vector2(38.0, 38.0)
	host._gm_sun_handle.size = Vector2(38.0, 38.0)
	host._gm_sun_handle.focus_mode = Control.FOCUS_NONE
	host._gm_sun_handle.mouse_filter = Control.MOUSE_FILTER_STOP
	host._gm_sun_handle.visible = false
	host._gm_sun_handle.z_index = 20
	host._gm_sun_handle.gui_input.connect(host._on_gm_sun_handle_input)
	host.add_child(host._gm_sun_handle)



func _on_gm_sun_camera_moved(host, _world_rect: Rect2, _center: Vector2, _zoom_value: float) -> void:
	host._position_gm_sun_handle()



func _on_gm_tod_preview_changed(host, _active: bool) -> void:
	host._sync_gm_sun_handle()



func _sync_gm_sun_handle(host) -> void:
	var preview = false
	if host._diagnostics_source != null and host._diagnostics_source.has_method("get_gm_tod_sun_preview"):
		var state: Variant = host._diagnostics_source.call("get_gm_tod_sun_preview")
		if state is Dictionary:
			preview = bool(state.get("preview", false))
	host._ensure_gm_sun_handle()
	host._gm_sun_handle.visible = preview
	if host._gm_sun_handle.visible and not host._gm_sun_dragging:
		host._position_gm_sun_handle()



func _position_gm_sun_handle(host) -> void:
	if host._gm_sun_handle == null or not host._gm_sun_handle.visible:
		return
	if host._diagnostics_source == null or not host._diagnostics_source.has_method("gm_tod_sun_screen_position"):
		return
	var screen: Vector2 = host._diagnostics_source.call("gm_tod_sun_screen_position")
	if not is_finite(screen.x) or not is_finite(screen.y):
		return
	host._gm_sun_handle.position = screen - host._gm_sun_handle.size * 0.5



func _on_gm_sun_handle_input(host, event: InputEvent) -> void:
	if host._diagnostics_source == null or not host._diagnostics_source.has_method("set_gm_tod_sun_preview"):
		return
	if event is InputEventMouseButton:
		var button = event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return
		host._gm_sun_dragging = button.pressed
		if button.pressed:
			host._apply_gm_sun_drag(host.get_viewport().get_mouse_position())
		else:
			host._sync_gm_sun_handle()
		host._gm_sun_handle.accept_event()
	elif event is InputEventMouseMotion and host._gm_sun_dragging:
		host._apply_gm_sun_drag(host.get_viewport().get_mouse_position())
		host._gm_sun_handle.accept_event()
	elif event is InputEventScreenTouch:
		var touch = event as InputEventScreenTouch
		host._gm_sun_dragging = touch.pressed
		if touch.pressed:
			host._apply_gm_sun_drag(touch.position)
		else:
			host._sync_gm_sun_handle()
		host._gm_sun_handle.accept_event()
	elif event is InputEventScreenDrag and host._gm_sun_dragging:
		host._apply_gm_sun_drag((event as InputEventScreenDrag).position)
		host._gm_sun_handle.accept_event()



func _apply_gm_sun_drag(host, screen_pos: Vector2) -> void:
	var height = 1.0
	var uv = Vector2(0.25, 0.5)
	if host._diagnostics_source.has_method("get_gm_tod_sun_preview"):
		var state: Variant = host._diagnostics_source.call("get_gm_tod_sun_preview")
		if state is Dictionary:
			height = float(state.get("height_scale", 1.0))
			var current: Variant = state.get("uv", uv)
			if current is Vector2:
				uv = current
	if host._diagnostics_source.has_method("gm_tod_screen_to_sun_uv"):
		uv = host._diagnostics_source.call("gm_tod_screen_to_sun_uv", screen_pos)
	host._diagnostics_source.call("set_gm_tod_sun_preview", true, uv, height)
	if host._gm_sun_handle != null:
		host._gm_sun_handle.position = screen_pos - host._gm_sun_handle.size * 0.5



func _get_local_gm_toggle_state(host, toggle_id: String) -> Dictionary:
	if toggle_id == "diagnostics.perf_hud" and host._perf_hud != null:
		return {"ok": true, "enabled": host._perf_hud.visible}
	return {"ok": false, "message": "未知本地 GM 开关。"}



func _set_local_gm_toggle(host, toggle_id: String, enabled: bool) -> Dictionary:
	if toggle_id != "diagnostics.perf_hud" or host._perf_hud == null:
		return {"ok": false, "message": "未知本地 GM 开关。"}
	if host._perf_hud.visible != enabled:
		host._perf_hud.toggle_visible()
	return {"ok": true, "enabled": host._perf_hud.visible, "message": "Perf HUD 已更新。"}



func _on_runtime_gm_toggle_changed(host, toggle_id: String, enabled: bool) -> void:
	if toggle_id == "visual.day_night":
		host.set_day_night_enabled(enabled)



func show_annual_report(host, model: Dictionary, ceremonial: bool) -> void:
	if host.can_open_annual_report():
		if host._annual_report_workspace == null:
			host._mount_annual_report()
		host._annual_report_workspace.present(model, ceremonial)



func set_annual_history(host, rows: Array, offset: int, has_more: bool) -> void:
	if host._annual_report_workspace != null:
		host._annual_report_workspace.set_history(rows, offset, has_more)



func is_annual_report_open(host) -> bool:
	return is_instance_valid(host._annual_report_workspace) and host._annual_report_workspace.is_visible_in_tree()



func close_annual_report(host) -> void:
	if host._annual_report_workspace != null and host._annual_report_workspace.has_method("_close"):
		host._annual_report_workspace.call("_close")


func show_narrative_event_offer(host, offer: Dictionary) -> void:
	host._ensure_narrative_ui()
	if host._narrative_event_dialog != null and host._narrative_event_dialog.has_method("present_offer"):
		host._narrative_event_dialog.present_offer(offer)



func show_narrative_event_outcome(host, resolution: Dictionary) -> void:
	host._ensure_narrative_ui()
	if host._narrative_event_dialog != null and host._narrative_event_dialog.has_method("show_outcome"):
		host._narrative_event_dialog.show_outcome(resolution)



func show_narrative_event_error(host, message: String) -> void:
	if host._narrative_event_dialog != null and host._narrative_event_dialog.has_method("show_error"):
		host._narrative_event_dialog.show_error(message)



func set_narrative_event_illustration(host, tex: Texture2D) -> void:
	if host._narrative_event_dialog != null and host._narrative_event_dialog.has_method("set_illustration_texture"):
		host._narrative_event_dialog.set_illustration_texture(tex)



func close_narrative_event_offer(host) -> void:
	if host._narrative_event_dialog != null and host._narrative_event_dialog.has_method("close_offer"):
		host._narrative_event_dialog.close_offer()



func is_narrative_event_modal_open(host) -> bool:
	return host._narrative_event_dialog != null and host._narrative_event_dialog.has_method("is_offer_open") \
		and bool(host._narrative_event_dialog.is_offer_open())



func show_narrative_chronicle(host, records: Array) -> void:
	host._ensure_narrative_ui(true)
	if host._narrative_chronicle_panel != null and host._narrative_chronicle_panel.has_method("open_panel"):
		host._narrative_chronicle_panel.open_panel(records)



func close_narrative_chronicle(host) -> void:
	if host._narrative_chronicle_panel != null and host._narrative_chronicle_panel.has_method("close_panel"):
		host._narrative_chronicle_panel.close_panel()



func is_narrative_chronicle_open(host) -> bool:
	return host._narrative_chronicle_panel != null and host._narrative_chronicle_panel.visible


## [popup-deferral 2026-11-20] 玩家正占着屏幕的显式窗口。叙事弹窗遇到这些窗口时不抢焦点，
## 由 NarrativeEventFlow 先静置（停表 + 提示音），窗口关掉后再展示。
## 右侧地块档案与暂停菜单不算：前者是选格后的常驻看板，后者本来就停了表。
func is_player_workspace_open(host) -> bool:
	if host._country_panel != null and host._country_panel.is_panel_open():
		return true
	if host._colonization_panel != null and host._colonization_panel.visible:
		return true
	if host.is_peace_window_open():
		return true
	if host.is_era_panel_open():
		return true
	if host._gm_console != null and host._gm_console.is_panel_open():
		return true
	if host.is_narrative_chronicle_open() or host.is_annual_report_open():
		return true
	if host._right_panel != null and host._right_panel.visible \
			and (host._right_panel.building_workspace_open()
			or host._right_panel.family_workspace_open()
			or host._right_panel.military_dossier_open()):
		return true
	return false


## 窗口关掉后把静置事件交回展示流程。必须延后一帧：关窗与开窗常常在同一个输入回合
## （时代纸笺 → 国家卷宗），同步重查会在「旧的关了、新的还没显示」的缝隙里把弹窗抢进来。
func notify_workspace_closed(host) -> void:
	if host._player_controller == null \
			or not host._player_controller.has_method("recheck_narrative_popup"):
		return
	host._player_controller.call_deferred("recheck_narrative_popup")


func release_screen_stack() -> void:
	# Registered closures capture this router; break the cycle when its HUD exits.
	if _screen_stack != null: _screen_stack.clear()
	_screen_stack = null
	_screen_stack_host = null


func _ensure_screen_stack(host):
	if _screen_stack != null and _screen_stack_host == host:
		return _screen_stack
	release_screen_stack()
	_screen_stack_host = host
	var stack = UIScreenStackScript.new()
	var L_TRANSIENT: int = UIScreenStackScript.LAYER_TRANSIENT
	var L_MODAL: int = UIScreenStackScript.LAYER_MODAL
	var L_SUBVIEW: int = UIScreenStackScript.LAYER_SUBVIEW
	var L_WORKSPACE: int = UIScreenStackScript.LAYER_WORKSPACE
	var L_INSPECTOR: int = UIScreenStackScript.LAYER_INSPECTOR

	stack.register(&"touch_transient", L_TRANSIENT + 40,
		func() -> bool: return _find_top_touch_transient(host) != null,
		func() -> bool: return _dismiss_top_touch_transient(host))
	stack.register(&"military_arm_order", L_TRANSIENT + 30,
		func() -> bool:
			return host._player_controller != null and not String(
				host._player_controller.military_arm_order().get("mode", "")).is_empty(),
		func() -> bool:
			host._player_controller.cancel_military_arm_order()
			return true)
	stack.register(&"status_card", L_TRANSIENT + 20,
		func() -> bool: return host._status_card != null and host._status_card.is_open(),
		func() -> bool:
			host._status_card_generation += 1
			host._status_card_kind = ""
			host._status_card.hide_card(true)
			return true)

	stack.register(&"pause_menu", L_MODAL + 60,
		func() -> bool: return host._pause_menu != null and host._pause_menu.visible,
		func() -> bool: return host._pause_menu.go_back())
	stack.register(&"era_ceremony", L_MODAL + 50,
		func() -> bool: return host.is_era_ceremony_playing(),
		func() -> bool:
			host._era_ceremony.skip()
			return true)
	stack.register(&"narrative_chronicle", L_MODAL + 45,
		func() -> bool: return host.is_narrative_chronicle_open(),
		func() -> bool:
			host.close_narrative_chronicle()
			return true)
	stack.register(&"annual_report", L_MODAL + 35,
		func() -> bool: return host.is_annual_report_open(),
		func() -> bool:
			host._annual_report_workspace.call("_close")
			return true)
	stack.register(&"era_reward", L_MODAL + 30,
		func() -> bool: return host._era_reward_dialog != null and host._era_reward_dialog.visible,
		func() -> bool:
			host._on_era_popup_dismissed()
			return true)
	stack.register(&"good_production_chain", L_MODAL + 28,
		func() -> bool: return host.has_method("is_good_chain_open") and bool(host.is_good_chain_open()),
		func() -> bool:
			host.close_good_chain()
			return true)
	stack.register(&"era_panel", L_MODAL + 25,
		func() -> bool: return host._era_panel != null and host._era_panel.is_open(),
		func() -> bool:
			host._close_era_panel()
			return true)
	stack.register(&"diplomacy_trade_pick", L_MODAL + 24,
		func() -> bool: return DiplomacyTradePickRoutes.is_active(host),
		func() -> bool:
			DiplomacyTradePickRoutes.finish(host, false)
			return true)
	stack.register(&"diplomacy_trade_table", L_MODAL + 22,
		func() -> bool:
			if host._country_panel == null:
				return false
			var diplo = host._country_panel.get("_diplomacy_workspace")
			return diplo != null and diplo.has_method("is_trade_table_open") and bool(diplo.is_trade_table_open()),
		func() -> bool:
			if host._country_panel == null:
				return false
			var diplo = host._country_panel.get("_diplomacy_workspace")
			if diplo != null and diplo.has_method("close_trade_table"):
				diplo.close_trade_table()
				return true
			return false)
	stack.register(&"peace_window", L_MODAL + 20,
		func() -> bool: return host.is_peace_window_open(),
		func() -> bool:
			if host._peace_window != null and host._peace_window.has_method("is_map_pick_mode") \
					and bool(host._peace_window.call("is_map_pick_mode")):
				host._peace_window.call("exit_map_pick_mode")
				return true
			host.close_military_peace()
			return true)
	stack.register(&"family_founding", L_MODAL + 15,
		func() -> bool: return host.is_family_founding_modal_open(),
		func() -> bool:
			if host._right_panel != null and host._right_panel.detail_open():
				host._right_panel.close_detail()
				return true
			if host._family_founding_dialog != null:
				host._family_founding_dialog.toggle_collapsed()
			return true)

	stack.register(&"colonization_targeting", L_SUBVIEW + 20,
		func() -> bool:
			return host._colonization_panel != null and (host._colonization_panel.is_source_picking() \
				or host._colonization_panel.is_target_picking()),
		func() -> bool:
			host._cancel_colonization_targeting()
			return true)
	stack.register(&"district_planning", L_SUBVIEW + 18,
		func() -> bool:
			return host.has_method("is_district_planning_active") and bool(host.is_district_planning_active()),
		func() -> bool:
			if host.has_method("cancel_district_planning_step"):
				return bool(host.cancel_district_planning_step())
			host._on_district_planning_toggled(false)
			return true)
	stack.register(&"country_panel_docked", L_SUBVIEW + 15,
		func() -> bool:
			return host._country_panel != null and host._country_panel.is_panel_open() \
				and host._country_panel.is_docked(),
		func() -> bool:
			host._on_undock_from_country_panel()
			return true)
	stack.register(&"country_mobile_subview", L_SUBVIEW + 10,
		func() -> bool:
			return host._country_panel != null and host._country_panel.is_panel_open() \
				and host._country_panel.has_method("has_mobile_subview") \
				and bool(host._country_panel.call("has_mobile_subview")),
		func() -> bool:
			return bool(host._country_panel.call("pop_mobile_subview")))
	stack.register(&"gm_console", L_SUBVIEW + 5,
		func() -> bool: return host._gm_console != null and host._gm_console.is_panel_open(),
		func() -> bool:
			host._gm_console.close_panel()
			return true)

	stack.register(&"colonization_panel", L_WORKSPACE + 20,
		func() -> bool: return host._colonization_panel != null and host._colonization_panel.visible,
		func() -> bool:
			host._colonization_panel.close_panel()
			return true)
	stack.register(&"country_panel", L_WORKSPACE + 10,
		func() -> bool: return host._country_panel != null and host._country_panel.is_panel_open(),
		func() -> bool:
			if host._country_panel.current_section() == "politics" and host._player_controller != null:
				host._player_controller.dismiss_displayed_ideology_offer()
			host.close_country_panel()
			return true)

	stack.register(&"map_overlay_submenu", L_INSPECTOR + 50,
		func() -> bool:
			return host._map_overlay_toolbar != null and host._map_overlay_toolbar.is_submenu_open(),
		func() -> bool:
			return host._map_overlay_toolbar.dismiss_submenu())
	stack.register(&"inspector_mobile_step", L_INSPECTOR + 30,
		func() -> bool:
			return host._right_panel != null and host._right_panel.visible \
				and host._right_panel.has_method("can_go_back_mobile_step") \
				and bool(host._right_panel.call("can_go_back_mobile_step")),
		func() -> bool:
			return bool(host._right_panel.call("go_back_mobile_step")))
	stack.register(&"inspector_detail", L_INSPECTOR + 20,
		func() -> bool:
			return host._right_panel != null and host._right_panel.visible \
				and host._right_panel.detail_open(),
		func() -> bool:
			host._right_panel.close_detail()
			return true)
	stack.register(&"portrait_sheet_collapse", L_INSPECTOR + 15,
		func() -> bool:
			return host._hud_layout_component != null \
				and host._hud_layout_component.can_collapse_portrait_sheet(),
		func() -> bool:
			return host._hud_layout_component != null \
				and host._hud_layout_component.collapse_portrait_sheet())
	stack.register(&"inspector_root", L_INSPECTOR + 10,
		func() -> bool: return host._right_panel != null and host._right_panel.visible,
		func() -> bool:
			host.clear_selection_requested.emit()
			return true)
	stack.register(&"resource_visual_lens", L_INSPECTOR + 5,
		func() -> bool:
			var renderer = host._diagnostics_source.get_renderer() \
				if host._diagnostics_source != null and host._diagnostics_source.has_method("get_renderer") else null
			return renderer != null and renderer.has_method("resource_visual_manual_lens_enabled") \
				and bool(renderer.resource_visual_manual_lens_enabled()),
		func() -> bool:
			var renderer = host._diagnostics_source.get_renderer() \
				if host._diagnostics_source != null and host._diagnostics_source.has_method("get_renderer") else null
			if renderer != null and renderer.has_method("set_resource_visual_lens"):
				renderer.set_resource_visual_lens(false)
			if host._colonization_panel != null and host._colonization_panel.has_method("sync_resource_lens_state"):
				host._colonization_panel.sync_resource_lens_state(false)
			return true)

	_screen_stack = stack
	return _screen_stack


func _find_top_touch_transient(host) -> Control:
	var containers: Array[Node] = []
	var modal_layer: Node = host.get_node_or_null("UIRoot/ModalLayer")
	if modal_layer != null:
		containers.append(modal_layer)
	var tree: SceneTree = host.get_tree() if host != null and host.is_inside_tree() else null
	if tree != null and tree.root != null:
		containers.append(tree.root)
	for container in containers:
		var count := container.get_child_count()
		for i in range(count - 1, -1, -1):
			var child := container.get_child(i) as Control
			if child == null or not child.visible:
				continue
			if child.name == &"TouchNumberPad" and child.has_method("is_open") and bool(child.call("is_open")):
				return child
			if child.name == &"TouchTaxSheet" or child.name == &"TouchInfoBubble" \
					or child.name == &"MobileDirectoryDrawer":
				return child
	return null


func _dismiss_top_touch_transient(host) -> bool:
	var target := _find_top_touch_transient(host)
	if target == null:
		return false
	if target.has_method("close_drawer"):
		target.call("close_drawer")
		return true
	if target.has_method("close"):
		target.call("close")
		return true
	if target.has_method("close_sheet"):
		target.call("close_sheet")
		return true
	if target.has_method("dismiss"):
		target.call("dismiss")
		return true
	target.visible = false
	return true


func dismiss_overlay_menu(host) -> bool:
	var stack = _ensure_screen_stack(host)
	return bool(stack.dismiss_top())

func toggle_pause_menu(host) -> void:
	if host._player_controller != null:
		host._player_controller.cancel_military_arm_order()
	if host._pause_menu != null and not host.is_era_reward_modal_open():
		host._pause_menu.toggle()
		if host._pause_menu.visible:
			host._pause_menu.move_to_front()


func set_all_ui_suppressed(host, enabled: bool) -> void:
	if host._gm_all_ui_suppressed == enabled:
		return
	host._gm_all_ui_suppressed = enabled
	var paths := ["UIRoot/HUDLayer", "UIRoot/PanelLayer", "UIRoot/ModalLayer",
		"UIRoot/EraOverlayLayer"]
	if enabled:
		host._gm_saved_ui_visibility.clear()
		for path in paths:
			var node := host.get_node_or_null(path) as CanvasItem
			if node == null:
				continue
			host._gm_saved_ui_visibility[path] = node.visible
			node.visible = false
		# DebugLayer 可能包含旧的诊断控件；只保留 GM 面板可见。
		if host._debug_layer != null:
			for child in host._debug_layer.get_children():
				if child != host._gm_console and child is CanvasItem:
					var key := String(child.get_path())
					host._gm_saved_ui_visibility[key] = (child as CanvasItem).visible
					(child as CanvasItem).visible = false
			if host._gm_console != null:
				host._gm_console.visible = true
	else:
		for path in paths:
			if host._gm_saved_ui_visibility.has(path):
				var restore_node := host.get_node_or_null(path) as CanvasItem
				if restore_node != null:
					restore_node.visible = bool(host._gm_saved_ui_visibility[path])
		if host._debug_layer != null:
			for child in host._debug_layer.get_children():
				var key := String(child.get_path())
				if host._gm_saved_ui_visibility.has(key) and child is CanvasItem:
					(child as CanvasItem).visible = bool(host._gm_saved_ui_visibility[key])
		host._gm_saved_ui_visibility.clear()
	host._layout_gm_panel()


func _hud_layout(host):
	host._hud_layout_component._colonization_panel = host._colonization_panel
	host._hud_layout_component._country_action_bar = host._country_action_bar
	host._hud_layout_component._country_panel = host._country_panel
	host._hud_layout_component._family_founding_dialog = host._family_founding_dialog
	host._hud_layout_component._gm_console = host._gm_console
	host._hud_layout_component._map_overlay_legend = host._map_overlay_legend
	host._hud_layout_component._map_overlay_toolbar = host._map_overlay_toolbar
	host._hud_layout_component._military_map_toolbar = host._military_map_toolbar
	host._hud_layout_component._perf_hud = host._perf_hud
	host._hud_layout_component._military_dossier_context = host._military_dossier_context
	host._hud_layout_component._peace_window = host._peace_window
	host._hud_layout_component._research_toast = host._research_toast
	host._hud_layout_component._alert_strip = host._alert_strip
	host._hud_layout_component._right_panel = host._right_panel
	host._hud_layout_component._top_bar = host._top_bar
	host._hud_layout_component._viewport = host.get_viewport()
	host._hud_layout_component._window = host.get_window()
	host._hud_layout_component._ui_root = host.get_node_or_null("UIRoot") as Control
	host._hud_layout_component._settings = host.get_node_or_null("/root/GameSettings")
	return host._hud_layout_component

# G5 responsibility adapters. Mutable state remains in this host.


func toggle_gm_panel(host) -> void:
	if not host._gm_available or host._gm_console == null:
		return
	if host._gm_console.is_panel_open():
		host._gm_console.close_panel()
	else:
		host._gm_console.open_panel()


func toggle_perf_hud(host) -> void:
	if host._perf_hud != null:
		host._perf_hud.toggle_visible()


func is_gm_available(host) -> bool:
	return host._gm_available and host._gm_console != null


func set_colonization_route_layer(host, layer: ColonizationRouteLayer) -> void:
	host._colonization_route = layer


func _configure_cell_hover_card(host) -> void:
	if host._cell_hover_card == null or host._map == null or host._cell_hover_view_model == null:
		return
	host._cell_hover_card.configure(host._map, host._player_camera, host._hover_hex_size,
		host._cell_hover_view_model, host._hover_blocked, host.map_safe_area)
	_configure_cell_board(host)


## 底座 cell_board 的 configure 是 4 参（不接悬停 view model），展板自身按悬停格信号取数。
func _configure_cell_board(host) -> void:
	var layout = host._hud_layout_component
	if layout == null or layout._cell_board == null or host._map == null \
			or host._inspector_view_model == null:
		return
	# 经济门面按需解析：世界绑定早于经济运行时绑定时，这里还拿不到对象。
	layout._cell_board.configure(host._map,
		func() -> Object: return host._economy_runtime_facade,
		host._inspector_view_model, host._world_clock)
	layout._layout_cell_board()


## 悬停格变化的唯一分发点：地图地名纸签 + 左侧展板。
func _on_hover_cell_changed(host, cell_index: int) -> void:
	if host.has_method("is_macro_construction_open") and host.is_macro_construction_open():
		if host.has_method("handle_macro_construction_hover"):
			host.handle_macro_construction_hover(cell_index)
		if host._cell_hover_card != null:
			host._cell_hover_card.visible = false
		var macro_layout = host._hud_layout_component
		if macro_layout != null and macro_layout._cell_board != null:
			macro_layout._cell_board.on_hover_cell_changed(-1)
		return
	if host.has_method("is_district_planning_active") and host.is_district_planning_active():
		if host.has_method("handle_district_planning_hover"):
			host.handle_district_planning_hover(cell_index)
		return
	if host._colonization_panel != null and host._colonization_panel.visible:
		host._colonization_panel._plans.hover_cell(cell_index)
	var layer = _settlement_label_layer(host)
	if layer != null:
		layer.set_hover_cell(cell_index)
	if host._map_overlay_legend != null and host._map_overlay_legend.visible \
			and host._map_overlay_legend.has_method("highlight_cell"):
		host._map_overlay_legend.highlight_cell(host._map, cell_index, host._country_runtime_facade)
	var layout = host._hud_layout_component
	if layout != null and layout._cell_board != null:
		# 派遣面板停靠在左侧时抑制左侧悬停展板，避免两块面板重叠；悬停卡本身继续贴鼠标显示。
		var dispatch_open: bool = host._colonization_panel != null and host._colonization_panel.visible
		layout._cell_board.on_hover_cell_changed(-1 if dispatch_open else cell_index)


func _on_hover_payload_applied(host, cell_index: int) -> void:
	var layout = host._hud_layout_component
	if layout != null and layout._cell_board != null:
		var dispatch_open: bool = host._colonization_panel != null and host._colonization_panel.visible
		if not dispatch_open:
			layout._cell_board.on_hover_cell_refreshed(cell_index)


## 地名层由世界运行期持有；UI 只借用它的悬停纸签入口。
func _settlement_label_layer(host):
	if host._diagnostics_source == null \
			or not host._diagnostics_source.has_method("settlement_label_layer"):
		return null
	return host._diagnostics_source.call("settlement_label_layer")


func touch_layout_enabled(host) -> bool:
	return host._hud_layout().touch_layout_enabled()


## 递归打印子控件 rect（只在 panel-diag 触发一次）。


func update_time_state(host, year_idx: int,
		month: int,
		day_of_month: int,
		paused: bool,
		speed: float) -> void:
	if host._top_bar != null:
		host._top_bar.update_time_state(
			year_idx,
			month,
			day_of_month,
			paused,
			speed
		)


func set_world_summary(host, width: int, height: int, cells: int, seed: int) -> void:
	if host._top_bar != null:
		host._top_bar.set_world_summary(width, height, cells, seed)


func set_day_night_enabled(host, enabled: bool) -> void:
	if host._top_bar != null:
		host._top_bar.set_day_night_enabled(enabled)


func show_loading(host, message: String) -> void:
	if host._loading_overlay != null:
		host._loading_overlay.show_message(message)


func set_generation_progress(host, stage: String, fraction: float) -> void:
	if host._loading_overlay != null:
		host._loading_overlay.set_progress(stage, fraction)


func hide_loading(host) -> void:
	if host._loading_overlay != null:
		host._loading_overlay.hide_completed()


func show_exit_save_failure(host, action: String, result: Dictionary) -> void:
	if host._pause_menu != null:
		host._pause_menu.show_save_failure(action, result)
