extends RefCounted

## Handles family dispatch and colonization windows and command requests.




static func _locate_cell_from_family_founding(host, cell_index: int) -> void:
	if host._country_panel != null and host._country_panel.is_panel_open():
		host.close_country_panel()
	if host._player_controller != null and host._player_controller.has_method(
			"focus_family_founding_cell"):
		host._player_controller.focus_family_founding_cell(cell_index)
	elif host._player_controller != null and host._map != null and cell_index >= 0:
		var cell: HexCell = host._map.cell_at(cell_index)
		if cell != null:
			host._player_controller.select_cell(cell)
	host._layout_family_founding_dialog()


static func _on_founding_collapsed_changed(host, collapsed: bool) -> void:
	host._layout_country_action_bar()
	if not collapsed and host._player_controller != null:
		host._player_controller.ensure_selected_visible()


static func _cancel_colonization_targeting(host) -> void:
	host._colonization_targeting.clear()
	if host._colonization_panel == null:
		return
	if host._colonization_panel.is_source_picking():
		host._colonization_panel.cancel_source_selection()
	else:
		host._colonization_panel.cancel_target_selection()


static func _on_colonization_planning_context(host, context: Dictionary) -> void:
	if host._colonization_route == null:
		return
	if context.is_empty():
		host._colonization_route.clear_planning_context()
		return
	var sources: PackedInt32Array = context.get("sources", PackedInt32Array())
	host._colonization_route.set_family_overlay(context)
	if context.get("layer", 0) == 1 and host.has_method("family_board"):
		var board = host.family_board()
		if board != null:
			board.read_registry()
			host._colonization_route.publish_registry(board.last_view)
	host._colonization_route.set_planning_context(sources,
		int(context.get("selected_source", -1)),
		int(context.get("target_cell", -1)))


static func _open_colonization_target(host, target_cell: int, family_handle: int = 0,
		source_cell: int = -1) -> void:
	if host._colonization_panel == null:
		return
	host._close_object_detail_dialog()
	host._suppress_ui_for_dispatch()
	if host._colonization_panel.has_method("set_prospect_context"):
		host._colonization_panel.set_prospect_context(host._map, host._inspector_view_model)
	host._colonization_panel.open_target(target_cell, family_handle, source_cell)
	_sync_dispatch_overlay_layout(host)
	if host._player_controller != null and host._player_controller.has_method("ensure_selected_visible"):
		host._player_controller.ensure_selected_visible()



const DISPATCH_STATUS_RETRY_INTERVAL_SEC := 0.10
const DISPATCH_STATUS_RETRY_MAX := 20


static func _open_dispatch_progress(host) -> void:
	if host._colonization_panel == null:
		return
	host._close_object_detail_dialog()
	host._suppress_ui_for_dispatch()
	if host._colonization_panel.has_method("set_prospect_context"):
		host._colonization_panel.set_prospect_context(host._map, host._inspector_view_model)
	host._colonization_panel.open_expeditions()
	_sync_dispatch_overlay_layout(host)
	host._refresh_dispatch_status()



static func _refresh_dispatch_status(host, from_retry: bool = false) -> void:
	if not from_retry:
		host._dispatch_status_retry_count = 0
	if host._top_bar == null:
		return
	if host._player_controller == null:
		host._top_bar.set_dispatch_status(0, 0, 0)
		host._dispatch_status_retry_count = 0
		return
	var frame := MapDrawnFrame.for_map(host._map)
	var committed_day := frame.day if frame != null and frame.valid else -1
	var counts = [0, 0, 0]
	var offset = 0
	var stale_read_view := false
	while true:
		var page: Dictionary = host._player_controller.get_family_expeditions(offset, 128)
		if not bool(page.get("ok", false)):
			if bool(page.get("read_view_pending", false)) or bool(page.get("busy", false)) \
					or String(page.get("code", "")) == "economy_busy_retry":
				_schedule_dispatch_status_retry(host)
			return
		if page.has("read_view_day") and committed_day >= 0 \
				and int(page.get("read_view_day", -1)) < committed_day:
			stale_read_view = true
		var states: PackedInt32Array = page.get("states", PackedInt32Array())
		for state in states:
			if state == 4:
				counts[0] += 1
			elif state == 3:
				counts[2] += 1
			else:
				counts[1] += 1
		if not bool(page.get("has_more", false)) or states.is_empty():
			break
		offset += states.size()
	host._top_bar.set_dispatch_status(counts[0], counts[1], counts[2])
	var panel = host._colonization_panel
	if panel is ColonizationPlannerPanel and panel._state.awaiting_roster and not stale_read_view:
		panel.refresh_expeditions_if_visible()
	if stale_read_view:
		_schedule_dispatch_status_retry(host)
	else:
		host._dispatch_status_retry_count = 0


static func _schedule_dispatch_status_retry(host) -> void:
	if host._dispatch_status_retry_queued or host._dispatch_status_retry_count >= DISPATCH_STATUS_RETRY_MAX:
		return
	if not host.is_inside_tree():
		return
	host._dispatch_status_retry_queued = true
	host._dispatch_status_retry_count += 1
	host.get_tree().create_timer(DISPATCH_STATUS_RETRY_INTERVAL_SEC).timeout.connect(
		_retry_dispatch_status.bind(weakref(host)), CONNECT_ONE_SHOT)


static func _retry_dispatch_status(target: WeakRef) -> void:
	var host = target.get_ref()
	if host == null:
		return
	host._dispatch_status_retry_queued = false
	if host.is_inside_tree():
		_refresh_dispatch_status(host, true)



static func _on_colonization_requested(host, request: Dictionary) -> void:
	host._open_colonization_target(int(request.get("target_cell", -1)))



static func _on_family_colonization_requested(host, family_handle: int,
		source_cell: int) -> void:
	if host._colonization_panel == null:
		return
	if host._object_detail_context.get("kind", "") != "family":
		host._close_object_detail_dialog()
	host._suppress_ui_for_dispatch()
	if host._colonization_panel.has_method("set_prospect_context"):
		host._colonization_panel.set_prospect_context(host._map, host._inspector_view_model)
	var panel = host._colonization_panel
	if panel.visible and panel._target_cell >= 0:
		panel.open_target(panel._target_cell, family_handle, source_cell)
	else:
		panel.open_source(source_cell, family_handle)
	_sync_dispatch_overlay_layout(host)
	if host._player_controller != null and host._player_controller.has_method("ensure_selected_visible"):
		host._player_controller.ensure_selected_visible()



static func _suppress_ui_for_dispatch(host) -> void:
	if host._dispatch_ui_suppressed:
		return
	host._dispatch_ui_suppressed = true
	# Capture just presentation state. Restoring a game-save view here would rewind
	# command sequences and narrative state after a successful dispatch.
	var context: Dictionary = host._dispatch_return
	context.clear()
	var camera = host.get_viewport().get_camera_2d() if host.is_inside_tree() else null
	if camera is MapCamera:
		context.camera = camera.get_instance_id()
		context.position = camera.global_position
		context.zoom = camera.zoom
	if host._map_overlay_toolbar != null:
		context.overlay = host._map_overlay_toolbar.capture_overlay()
	var renderer = host._diagnostics_source.get_renderer() if host._diagnostics_source != null and host._diagnostics_source.has_method("get_renderer") else null
	if renderer != null and (renderer.has_method("resource_visual_manual_lens_enabled")
			or renderer.has_method("resource_visual_lens_enabled")):
		context.lens = _manual_lens_enabled(renderer)
	host._dispatch_previous_inspector_visible = host._right_panel != null and host._right_panel.visible
	host._dispatch_previous_toolbar_visible = host._map_overlay_toolbar != null and host._map_overlay_toolbar.visible
	if host._right_panel != null:
		host._right_panel.hide()
	# 保留左侧地图图层工具栏（资源/生物/地理热力图）供玩家选点勘察；
	# 由 _sync_dispatch_overlay_layout 将它排在派遣面板右缘。
	if host._hud_layout_component != null and host._hud_layout_component._cell_board != null:
		host._hud_layout_component._cell_board.on_hover_cell_changed(-1)
	if host._cell_hover_card != null:
		host._cell_hover_card.set_dispatch_mode(true)


static func _sync_dispatch_overlay_layout(host) -> void:
	if host.has_method("_layout_map_overlay_toolbar"):
		host._layout_map_overlay_toolbar()
		host.call_deferred("_layout_map_overlay_toolbar")
	if host._colonization_panel != null and host._colonization_panel.has_method("sync_resource_lens_state"):
		var renderer = host._diagnostics_source.get_renderer() \
			if host._diagnostics_source != null and host._diagnostics_source.has_method("get_renderer") else null
		if renderer != null and (renderer.has_method("resource_visual_manual_lens_enabled")
				or renderer.has_method("resource_visual_lens_enabled")):
			host._colonization_panel.sync_resource_lens_state(_manual_lens_enabled(renderer))



static func _on_dispatch_closed(host) -> void:
	host._colonization_targeting.clear()
	if host._cell_hover_card != null:
		host._cell_hover_card.set_dispatch_mode(false)
	if not host._dispatch_ui_suppressed:
		if host.has_method("_layout_map_overlay_toolbar"):
			host._layout_map_overlay_toolbar()
		host.notify_workspace_closed()
		return
	host._dispatch_ui_suppressed = false
	var context: Dictionary = host._dispatch_return
	host._dispatch_return = {}
	if host._map_overlay_toolbar != null and context.has("overlay"):
		host._map_overlay_toolbar.restore_overlay(context.overlay)
	if context.has("lens"): _on_resource_lens_toggled(host, context.lens)
	if host._right_panel != null:
		host._right_panel.visible = host._dispatch_previous_inspector_visible
	if host._map_overlay_toolbar != null:
		host._map_overlay_toolbar.visible = host._dispatch_previous_toolbar_visible
	if host.has_method("_layout_map_overlay_toolbar"):
		host._layout_map_overlay_toolbar()
	if host._object_detail_context.get("kind", "") == "family":
		host._refresh_object_detail(true)
	elif host._dispatch_previous_inspector_visible and host._player_controller != null \
			and host._player_controller.has_method("selected_cell"):
		var cell = host._player_controller.selected_cell()
		if cell != null:
			host.show_cell_panel(cell)
	var camera = host.get_viewport().get_camera_2d() if host.is_inside_tree() else null
	if camera != null and camera.get_instance_id() == context.get("camera", 0):
		camera.restore_view_state(context.position, context.zoom)
	if context.get("registry", false) and host._family_pins != null:
		host._family_pins.open_registry()
	# 派遣 / 议和窗口关掉：静置的叙事弹窗在同一拍接上。
	host.notify_workspace_closed()


static func _on_colonization_start_requested(host, args: Dictionary) -> void:
	if host._player_controller == null or host._colonization_panel == null:
		return
	var result: Dictionary = host._player_controller.request_command(
		&"family.colonization.start", args)
	host._colonization_panel.set_command_result(result)
	host._refresh_dispatch_status()
	if bool(result.get("ok", false)) and result.has("expedition_handle"):
		host._on_expedition_selected(int(result.expedition_handle))



static func _on_colonization_cancel_requested(host, expedition_handle: int) -> void:
	if host._player_controller == null or host._colonization_panel == null:
		return
	var result: Dictionary = host._player_controller.request_command(
		&"family.colonization.cancel", {"expedition_handle": expedition_handle})
	host._colonization_panel.set_command_result(result)
	host._refresh_dispatch_status()
	if bool(result.get("ok", false)):
		host._on_expedition_selected(expedition_handle)



static func _manual_lens_enabled(renderer) -> bool:
	if renderer == null:
		return false
	if renderer.has_method("resource_visual_manual_lens_enabled"):
		return bool(renderer.resource_visual_manual_lens_enabled())
	if renderer.has_method("resource_visual_lens_enabled"):
		return bool(renderer.resource_visual_lens_enabled())
	return false


static func _on_resource_lens_toggled(host, enabled: bool) -> void:
	var renderer = host._diagnostics_source.get_renderer() \
		if host._diagnostics_source != null and host._diagnostics_source.has_method("get_renderer") else null
	if renderer != null and renderer.has_method("set_resource_visual_lens"):
		renderer.set_resource_visual_lens(enabled)
		if host._colonization_panel != null and host._colonization_panel.has_method("sync_resource_lens_state"):
			host._colonization_panel.sync_resource_lens_state(_manual_lens_enabled(renderer))


static func _on_locate_cell_requested(host, cell: int) -> void:
	if cell < 0 or host._player_controller == null:
		return
	if host._player_controller.has_method("focus_map_cell"):
		host._player_controller.focus_map_cell(cell)
	elif host._player_controller.has_method("focus_cell"):
		host._player_controller.focus_cell(cell)


static func _on_expedition_selected(host, expedition_handle: int) -> void:
	if host._player_controller == null or host._colonization_route == null:
		return
	var snapshot: Dictionary = host._player_controller.get_family_expedition_snapshot(
		expedition_handle)
	if bool(snapshot.get("ok", false)):
		host._colonization_route.show_expedition(snapshot)


static func _on_family_branch_locate(host, cell_idx: int) -> void:
	_on_locate_cell_requested(host, cell_idx)


static func _on_family_branch_inspect(host, family_handle: int, cell_idx: int) -> void:
	if family_handle == 0 or cell_idx < 0 or host._map == null or host._player_controller == null:
		return
	var cell: HexCell = host._map.cell_at(cell_idx)
	if cell == null:
		return
	var resume_page := "branches"
	if host._right_panel != null and host._right_panel._family_workspace != null:
		resume_page = host._right_panel._family_workspace.current_page()
	host._player_controller.select_cell(cell)
	_on_locate_cell_requested(host, cell_idx)
	var request := {"kind": "family", "row_id": "family_%d" % family_handle}
	host.call_deferred("_reopen_family_branch_dossier", request, resume_page)


static func _on_family_branch_distribution_toggled(host, family_handle: int, enabled: bool) -> void:
	if host._colonization_route == null:
		return
	if not enabled or family_handle == 0:
		if host._colonization_panel == null or not host._colonization_panel.visible:
			host._colonization_route.clear_planning_context()
		return
	if host._family_pins != null:
		host._family_pins.read_registry()
		host._colonization_route.publish_registry(host._family_pins.last_view)
	host._colonization_route.set_family_overlay({"layer": 1, "family": family_handle})


static func _on_family_workspace_registry_requested(host, filter_query: String) -> void:
	if host._family_pins != null:
		host._family_pins.open_registry(filter_query)
