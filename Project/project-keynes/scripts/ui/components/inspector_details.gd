extends RefCounted

## Coordinates the inspector detail workspaces and split layout.

const ViewportProfileScript = preload("res://scripts/ui/viewport_profile.gd")
const BUILD_DOCK_LANDSCAPE_SIZE := Vector2(84.0, 84.0)
const BUILD_DOCK_BUTTON_GAP := 6.0
const BUILD_DOCK_PORTRAIT_SIZE := Vector2(84.0, 54.0)
const BUILD_DOCK_PORTRAIT_OVERLAP := 4.0
const BUILD_DOCK_PORTRAIT_TOP_RESERVE := 54.0


const Categories = preload("res://scripts/ui/components/inspector_categories.gd")


static func _build_construction_entry(panel, host: Control, entry_data: Dictionary) -> void:
	Categories._build_construction_entry(panel, host, entry_data)


static func set_construction_model(panel, model: Dictionary) -> void:
	Categories.set_construction_model(panel, model)


static func set_construction_feedback(panel, message: String, ok: bool, building_id: String) -> void:
	panel._construction_feedback = "" if ok else message
	panel._construction_ok = ok
	var dialog: ObjectDetailDialog = panel._object_detail_dialog
	if not building_id.is_empty() and dialog != null and dialog.visible and dialog._building_refs.has("construction_card"):
		dialog._building_refs.construction_card.set_feedback(building_id, message, ok)
	if panel._construction_workspace != null:
		panel._construction_workspace.set_feedback(message, ok, building_id)



static func building_workspace_open(panel) -> bool:
	return panel._construction_workspace != null and panel._construction_workspace.visible


static func military_workspace_open(panel) -> bool:
	return panel._military_workspace != null and panel._military_workspace.visible


static func _active_military_ledger(panel):
	if panel._state.military_workspace_ledger != null \
			and is_instance_valid(panel._state.military_workspace_ledger):
		return panel._state.military_workspace_ledger
	if panel._military_ledger != null and is_instance_valid(panel._military_ledger):
		return panel._military_ledger
	return null


## 官营建筑被拒或结算时释放军事页的临时锁定。
static func release_military_ledger_busy(panel) -> void:
	var ledger = _active_military_ledger(panel)
	if ledger != null:
		ledger.release_busy()


## 官营建筑命令的回执：写在军事台账刚按下那一行上。建造反馈条只在建造窗口
## 打开时可见，地块档案这一页如果也只写那边，被拒的命令就完全没有回音。
static func set_military_ledger_feedback(panel, message: String, ok: bool) -> void:
	var ledger = _active_military_ledger(panel)
	if ledger != null:
		ledger.show_feedback(message, ok)



static func set_military_army_feedback(panel, message: String, ok: bool) -> void:
	var ledger = _active_military_ledger(panel)
	if ledger != null:
		ledger.show_army_feedback(message, ok)


## 次日结算 / 打开窗口后重发同一张目录页的请求（查询身份由窗口自己记住）。
static func request_construction_refresh(panel) -> void:
	if panel._construction_workspace != null and panel._construction_workspace.visible:
		panel._construction_workspace.request_refresh()


## ── 军务档案（部队 / 战线页）──────────────────────────────────────────
## 与对象详情同级：占用 DetailShell，让右栏变宽，并按宽度决定是否保留地块目录列。
static func show_military_dossier(panel, payload: Dictionary) -> void:
	if payload.is_empty() or panel._military_dossier == null:
		return
	panel._state.return_to_construction_after_detail = false
	panel._state.return_to_military_after_detail = military_workspace_open(panel)
	panel._set_family_chrome(false)
	panel._object_detail_dialog.visible = false
	panel._family_workspace.hide_immediately()
	panel._construction_workspace.visible = false
	if panel._military_workspace != null:
		panel._military_workspace.visible = false
	_sync_build_button(panel)
	panel._military_dossier.visible = true
	panel._military_dossier.set_model(payload)
	panel._show_detail_shell()



static func refresh_military_dossier(panel, payload: Dictionary) -> void:
	if payload.is_empty() or panel._military_dossier == null or not panel._military_dossier.visible:
		return
	panel._military_dossier.set_model(payload)



static func military_dossier_open(panel) -> bool:
	return panel._military_dossier != null and panel._military_dossier.visible



static func military_dossier_identity(panel) -> String:
	return panel._military_dossier.identity() if panel._military_dossier != null else ""



static func update_military_arm_order(panel, state: Dictionary) -> void:
	if panel._military_dossier != null:
		panel._military_dossier.set_order_state(state)



static func set_military_dossier_feedback(panel, message: String, ok: bool) -> void:
	if panel._military_dossier != null:
		panel._military_dossier.show_feedback(message, ok)


## 没有地块档案可看时收起目录列：军务档案独占面板。
static func set_directory_available(panel, available: bool) -> void:
	if available == panel._directory_available:
		return
	panel._directory_available = available
	panel._sync_split_layout()



static func show_object_detail(panel, payload: Dictionary) -> void:
	if payload.is_empty() or panel._object_detail_dialog == null:
		return
	panel._state.return_to_construction_after_detail = building_workspace_open(panel)
	panel._state.return_to_military_after_detail = false
	panel._set_family_chrome(false)
	if panel._military_dossier != null:
		panel._military_dossier.visible = false
	if panel._military_workspace != null:
		panel._military_workspace.visible = false
	panel._construction_workspace.visible = false
	_sync_build_button(panel)
	panel._family_workspace.hide_immediately()
	panel._state.deferred_object_detail_payload.clear()
	panel._object_detail_dialog.visible = true
	panel._object_detail_dialog.show_details(payload)
	panel._rebuild_tax_editor_registry()
	panel._show_detail_shell()



static func show_family_workspace(panel, payload: Dictionary, animate: bool = true) -> void:
	if payload.is_empty() or panel._family_workspace == null:
		return
	var was_open: bool = panel.family_workspace_open()
	panel._state.return_to_construction_after_detail = false
	panel._state.return_to_military_after_detail = false
	panel._set_family_chrome(true)
	panel._state.deferred_object_detail_payload.clear()
	panel._object_detail_dialog.visible = false
	if panel._military_dossier != null:
		panel._military_dossier.visible = false
	if panel._military_workspace != null:
		panel._military_workspace.visible = false
	panel._construction_workspace.visible = false
	_sync_build_button(panel)
	panel._family_workspace.show_family(payload, animate)
	if panel._family_list != null:
		panel._family_list.connect_workspace_focus(panel._family_workspace._close_button)
	if not was_open:
		panel._show_detail_shell()



static func refresh_family_workspace(panel, payload: Dictionary) -> void:
	if payload.is_empty() or panel._family_workspace == null \
			or not panel._family_workspace.visible:
		return
	panel._family_workspace.set_model(payload)



static func family_workspace_open(panel) -> bool:
	return panel._family_workspace != null and panel._family_workspace.visible



static func refresh_object_detail(panel, payload: Dictionary) -> void:
	if payload.is_empty() or panel._object_detail_dialog == null \
			or not panel._object_detail_dialog.visible:
		return
	if not panel._object_detail_dialog.refresh_details(payload):
		panel._state.deferred_object_detail_payload = payload.duplicate(true)
		return
	panel._state.deferred_object_detail_payload.clear()
	panel._rebuild_tax_editor_registry()



static func _on_object_tax_editing_finished(panel) -> void:
	if panel._state.deferred_object_detail_payload.is_empty():
		return
	panel.call_deferred("_apply_deferred_object_detail_refresh")



static func _apply_deferred_object_detail_refresh(panel) -> void:
	if panel._state.deferred_object_detail_payload.is_empty() \
			or panel._object_detail_dialog == null or not panel._object_detail_dialog.visible:
		return
	var payload: Dictionary = panel._state.deferred_object_detail_payload
	if not panel._object_detail_dialog.refresh_details(payload):
		return
	panel._state.deferred_object_detail_payload.clear()
	panel._rebuild_tax_editor_registry()



static func _request_object_detail(panel, request: Dictionary) -> void:
	var row_id := String(request.get("row_id", ""))
	for list in [panel._cohort_list, panel._market_list, panel._building_list, panel._resource_list, panel._family_list]:
		if list != null and list.has_method("set_selected"):
			list.set_selected(row_id)
	panel.object_details_requested.emit(request)



static func close_detail(panel, notify: bool = true) -> void:
	panel._state.deferred_object_detail_payload.clear()
	var any_open: bool = detail_open(panel) \
		or (panel._family_workspace != null and panel._family_workspace.visible) \
		or (panel._object_detail_dialog != null and panel._object_detail_dialog.visible) \
		or building_workspace_open(panel) \
		or military_workspace_open(panel) \
		or military_dossier_open(panel)
	if not any_open:
		panel._state.return_to_construction_after_detail = false
		panel._state.return_to_military_after_detail = false
		panel._state.detail_change_notify = true
		return
	panel._state.detail_change_notify = notify
	if panel._family_workspace != null and panel._family_workspace.visible:
		if notify:
			panel._family_workspace.request_close()
		else:
			panel._family_workspace.hide_immediately()
			panel._on_detail_closed()
	elif panel._object_detail_dialog != null and panel._object_detail_dialog.visible:
		panel._object_detail_dialog.close_dialog()
	else:
		panel._on_detail_closed()



static func detail_open(panel) -> bool:
	return panel._detail_shell != null and panel._detail_shell.visible



static func set_compact_detail_mode(panel, compact: bool) -> void:
	panel._state.compact_detail = compact
	panel._sync_split_layout()


static func set_list_wing_enabled(panel, enabled: bool) -> void:
	if panel._state.list_wing_enabled == enabled:
		panel._sync_split_layout()
		return
	panel._state.list_wing_enabled = enabled
	if panel._state.has_list_wing and not panel._model.is_empty():
		panel._render_content(false)
	else:
		panel._sync_split_layout()


static func toggle_building_workspace(panel) -> bool:
	if building_workspace_open(panel):
		close_detail(panel)
		return true
	var action: Dictionary = panel._model.get("construction_action", {})
	if not bool(action.get("available", false)):
		_sync_build_button(panel)
		return false
	open_construction_for_building(panel, panel._state.last_construction_sector,
		panel._state.last_construction_search, panel._state.last_construction_sort)
	return true


static func on_construction_page_requested(panel, sector: String, search: String,
		sort_id: String, offset: int) -> void:
	panel._state.last_construction_sector = sector
	panel._state.last_construction_search = search
	if not sort_id.is_empty():
		panel._state.last_construction_sort = sort_id
	panel.construction_page_requested.emit(sector, search, sort_id, offset)


static func refresh_building_workspace_for_new_cell(panel) -> void:
	if not building_workspace_open(panel):
		return
	_sync_build_button(panel)
	var sort_id: String = panel._state.last_construction_sort \
		if not panel._state.last_construction_sort.is_empty() else "recommended"
	panel.construction_page_requested.emit(
		panel._state.last_construction_sector,
		panel._state.last_construction_search,
		sort_id,
		0
	)


static func _open_building_workspace(panel) -> void:
	var query: Dictionary = panel._state.construction_model.get("query", {})
	var sector := String(query.get("sector", panel._state.last_construction_sector))
	var search := String(query.get("search", panel._state.last_construction_search))
	var sort_id := String(query.get("sort", panel._state.last_construction_sort))
	open_construction_for_building(panel, sector, search, sort_id)


static func open_construction_for_building(panel, sector_id: String, search: String,
		sort_id: String = "") -> void:
	panel._state.return_to_construction_after_detail = false
	panel._state.return_to_military_after_detail = false
	var wing_was_active: bool = panel._state.has_list_wing \
		and panel._state.list_wing_enabled and not building_workspace_open(panel) \
		and not military_workspace_open(panel)
	panel._set_family_chrome(false)
	panel._object_detail_dialog.visible = false
	panel._family_workspace.hide_immediately()
	if panel._military_dossier != null:
		panel._military_dossier.visible = false
	if panel._military_workspace != null:
		panel._military_workspace.visible = false
	if int(panel._state.construction_model.get("cell", -1)) != panel._cell_index:
		panel._state.construction_model = {}
	panel._construction_workspace.visible = true
	if int(panel._state.construction_model.get("build_count", 1)) != panel._construction_workspace.build_count:
		panel._state.construction_model = {}
	panel._construction_workspace.set_model(panel._state.construction_model)
	panel._rebuild_tax_editor_registry()
	panel._show_detail_shell()
	_sync_build_button(panel)
	if wing_was_active and not panel._model.is_empty():
		panel._render_content(false)
	var query: Dictionary = panel._state.construction_model.get("query", {})
	var resolved_sort := sort_id if not sort_id.is_empty() \
		else String(query.get("sort", panel._state.last_construction_sort))
	if resolved_sort.is_empty():
		resolved_sort = "recommended"
	panel._state.last_construction_sector = sector_id
	panel._state.last_construction_search = search
	panel._state.last_construction_sort = resolved_sort
	panel.construction_page_requested.emit(sector_id, search, resolved_sort, 0)


static func toggle_military_workspace(panel) -> bool:
	if military_workspace_open(panel):
		close_detail(panel)
		return true
	var action: Dictionary = panel._model.get("military_action", {})
	if not bool(action.get("available", false)):
		_sync_build_button(panel)
		return false
	open_military_workspace(panel)
	return true


static func open_military_workspace(panel) -> void:
	if panel._military_workspace == null:
		return
	panel._state.return_to_construction_after_detail = false
	panel._state.return_to_military_after_detail = false
	var wing_was_active: bool = panel._state.has_list_wing \
		and panel._state.list_wing_enabled and not building_workspace_open(panel) \
		and not military_workspace_open(panel)
	panel._set_family_chrome(false)
	panel._object_detail_dialog.visible = false
	panel._family_workspace.hide_immediately()
	if panel._military_dossier != null:
		panel._military_dossier.visible = false
	panel._construction_workspace.visible = false
	panel._military_workspace.visible = true
	if panel._state.military_scroll != null:
		panel._state.military_scroll.scroll_vertical = 0
	var cached: Dictionary = (panel._model.get("categories", {}) as Dictionary).get("military", {})
	if not cached.is_empty():
		set_military_cell_model(panel, cached)
	elif not panel._state.military_cell_model.is_empty():
		var cached_cell := int((panel._state.military_cell_model.get("military_cell", {}) as Dictionary).get("cell", -1))
		if cached_cell == panel._cell_index:
			set_military_cell_model(panel, panel._state.military_cell_model)
	panel._rebuild_tax_editor_registry()
	panel._show_detail_shell()
	_sync_build_button(panel)
	if wing_was_active and not panel._model.is_empty():
		panel._render_content(false)
	panel.military_cell_requested.emit()


static func refresh_military_workspace_for_new_cell(panel) -> void:
	if not military_workspace_open(panel):
		return
	_sync_build_button(panel)
	if panel._state.military_scroll != null:
		panel._state.military_scroll.scroll_vertical = 0
	panel.military_cell_requested.emit()


static func set_military_cell_model(panel, category: Dictionary) -> void:
	panel._state.military_cell_model = category
	var host := panel._state.military_content as VBoxContainer
	if host == null:
		return
	if category.has("military_cell"):
		var cell_model: Dictionary = category.get("military_cell", {})
		var ledger = panel._state.military_workspace_ledger
		if ledger != null and is_instance_valid(ledger) and ledger.get_parent() == host:
			for child in host.get_children():
				if child != ledger:
					host.remove_child(child)
					child.queue_free()
			ledger.visible = true
			ledger.set_model(cell_model)
			panel._military_ledger = ledger
		else:
			for child in host.get_children():
				host.remove_child(child)
				child.queue_free()
			panel._state.military_workspace_ledger = null
			panel._build_military_ledger(host, cell_model)
			panel._state.military_workspace_ledger = panel._military_ledger
		return
	for child in host.get_children():
		host.remove_child(child)
		child.queue_free()
	panel._state.military_workspace_ledger = null
	var insights: Array = category.get("insights", [])
	if not insights.is_empty():
		var notes := panel.NoteListScene.instantiate() as InspectorNoteList
		host.add_child(notes)
		notes.set_notes(insights)


static func _sync_build_button(panel) -> void:
	sync_build_dock(panel)


static func should_show_build_dock(panel) -> bool:
	var build_available := bool((panel._model.get("construction_action", {}) as Dictionary).get("available", false))
	var military_available := bool((panel._model.get("military_action", {}) as Dictionary).get("available", false))
	var other_detail: bool = panel.detail_open() \
		and not building_workspace_open(panel) \
		and not military_workspace_open(panel)
	return panel.visible and panel.is_inside_tree() and (build_available or military_available) \
		and panel._directory_available and not other_detail


static func sync_build_dock(panel, hovered: Variant = null) -> void:
	if hovered is bool:
		panel._state.build_button_hovered = hovered
	var dock := panel._state.build_dock as PanelContainer
	var build_btn := panel._build_button as Button
	var mil_btn := panel._military_button as Button
	var build_available := bool((panel._model.get("construction_action", {}) as Dictionary).get("available", false))
	var mil_available := bool((panel._model.get("military_action", {}) as Dictionary).get("available", false))
	var show_dock := should_show_build_dock(panel)
	var portrait := ViewportProfileScript.is_portrait(panel)
	var build_active := show_dock and build_available and building_workspace_open(panel)
	var mil_active := show_dock and mil_available and military_workspace_open(panel)
	# 竖屏下将建造与军事按钮内嵌进地块 Header 行，隐藏外挂 BuildDock，省回顶部整条横带。
	_sync_portrait_inline_button(panel, "PortraitMilitaryButton", "军事",
		portrait and show_dock and mil_available, mil_available, mil_active,
		func() -> void: toggle_military_workspace(panel))
	_sync_portrait_inline_button(panel, "PortraitBuildButton", "建造",
		portrait and show_dock and build_available, build_available, build_active,
		func() -> void: toggle_building_workspace(panel))
	var show_floating_dock := show_dock and not portrait
	if dock != null:
		dock.visible = show_floating_dock
		dock.modulate.a = panel.modulate.a
	_sync_dock_button_visual(build_btn, build_available, build_active,
		bool(panel._state.build_button_hovered))
	_sync_dock_button_visual(mil_btn, mil_available, mil_active,
		bool(panel._state.military_button_hovered))
	if dock != null and show_floating_dock:
		_apply_build_dock_orientation_style(panel, build_btn, false)
		var visible_count := (1 if mil_available and mil_btn != null else 0) \
			+ (1 if build_available and build_btn != null else 0)
		visible_count = maxi(1, visible_count)
		var dock_height := float(visible_count) * BUILD_DOCK_LANDSCAPE_SIZE.y \
			+ float(maxi(0, visible_count - 1)) * BUILD_DOCK_BUTTON_GAP
		var dock_size := Vector2(BUILD_DOCK_LANDSCAPE_SIZE.x, dock_height)
		dock.custom_minimum_size = dock_size
		dock.size = dock_size
		var left_x: float = maxf(8.0, panel.global_position.x - 72.0)
		var clearance: float = maxf(0.0, float(panel._state.build_dock_bottom_clearance))
		var bottom_y: float = panel.global_position.y + panel.size.y - 2.0 - dock_size.y - clearance
		dock.global_position = Vector2(left_x, maxf(8.0, bottom_y))


static func _sync_dock_button_visual(button: Button, available: bool,
		active: bool, hovered: bool) -> void:
	if button == null:
		return
	button.visible = available
	button.disabled = not available
	button.set_pressed_no_signal(active)
	IconButton.set_active(button, active)
	var icon := button.get_node_or_null("Column/Icon") as TextureRect
	if icon != null:
		icon.modulate = Color(1.08, 1.05, 0.98, 1.0) if (active or hovered) else Color.WHITE
	var caption := button.get_node_or_null("Column/Caption") as Label
	if caption != null:
		caption.add_theme_color_override("font_color",
			Color(0.99, 0.94, 0.80, 1.0) if active else UITokens.HUD_INK)


static func _sync_portrait_inline_button(panel, node_name: String, label_text: String,
		visible_now: bool, available: bool, active: bool, on_press: Callable) -> void:
	if panel == null or panel._inspector_root == null:
		return
	var header_row := panel._inspector_root.get_node_or_null("Header/Row") as HBoxContainer
	if header_row == null:
		return
	var inline_btn := header_row.get_node_or_null(node_name) as Button
	if inline_btn == null:
		if not visible_now:
			return
		inline_btn = UIControlParts.button()
		inline_btn.name = node_name
		inline_btn.text = label_text
		inline_btn.toggle_mode = true
		inline_btn.focus_mode = Control.FOCUS_NONE
		inline_btn.custom_minimum_size = Vector2(54.0, 34.0)
		inline_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		inline_btn.theme_type_variation = &"PKPrimaryButton"
		inline_btn.pressed.connect(on_press)
		header_row.add_child(inline_btn)
		var close_btn := header_row.get_node_or_null("CloseButton")
		if close_btn != null:
			header_row.move_child(inline_btn, close_btn.get_index())
	inline_btn.visible = visible_now
	inline_btn.disabled = not available
	inline_btn.set_pressed_no_signal(active)


static func _apply_build_dock_orientation_style(panel, button: Button, portrait: bool) -> void:
	if button == null:
		return
	if panel._state.build_dock_landscape_styles.is_empty():
		for style_key in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]:
			panel._state.build_dock_landscape_styles[style_key] = button.get_theme_stylebox(style_key)
	if bool(panel._state.build_dock_portrait_styled) == portrait:
		return
	panel._state.build_dock_portrait_styled = portrait
	var column := button.get_node_or_null("Column") as Control
	var icon := button.get_node_or_null("Column/Icon") as TextureRect
	if portrait:
		button.custom_minimum_size = BUILD_DOCK_PORTRAIT_SIZE
		if column != null:
			column.offset_left = 6.0
			column.offset_top = 4.0
			column.offset_right = -6.0
			column.offset_bottom = -6.0
		if icon != null:
			icon.custom_minimum_size = Vector2(26.0, 26.0)
		var normal := _make_portrait_dock_style(
			Color(0.95, 0.90, 0.78, 1.0), Color(0.49, 0.34, 0.17, 0.85))
		var hover := _make_portrait_dock_style(
			Color(0.98, 0.94, 0.84, 1.0), Color(0.58, 0.40, 0.19, 0.92))
		var active := _make_portrait_dock_style(
			Color(0.44, 0.12, 0.08, 1.0), Color(0.76, 0.56, 0.24, 0.95))
		button.add_theme_stylebox_override(&"normal", normal)
		button.add_theme_stylebox_override(&"hover", hover)
		button.add_theme_stylebox_override(&"pressed", active)
		button.add_theme_stylebox_override(&"hover_pressed", active)
		button.add_theme_stylebox_override(&"disabled", normal)
	else:
		button.custom_minimum_size = BUILD_DOCK_LANDSCAPE_SIZE
		if column != null:
			column.offset_left = 8.0
			column.offset_top = 8.0
			column.offset_right = -14.0
			column.offset_bottom = -8.0
		if icon != null:
			icon.custom_minimum_size = Vector2(40.0, 40.0)
		for style_key in panel._state.build_dock_landscape_styles.keys():
			var style: StyleBox = panel._state.build_dock_landscape_styles[style_key]
			if style != null:
				button.add_theme_stylebox_override(style_key, style)


static func _make_portrait_dock_style(bg: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 0
	style.corner_radius_top_left = 8
	style.corner_radius_top_right = 8
	style.corner_radius_bottom_left = 0
	style.corner_radius_bottom_right = 0
	style.content_margin_left = 6.0
	style.content_margin_top = 4.0
	style.content_margin_right = 6.0
	style.content_margin_bottom = 6.0
	return style


static func build_dock_portrait_top_reserve(_panel) -> float:
	# 竖屏建造按钮已内嵌进 Header 行，不再额外预留 54px 顶部整条横带。
	return 0.0


static func build_dock_left_edge(panel) -> float:
	var dock := panel._state.build_dock as PanelContainer
	if dock != null and dock.visible:
		return dock.global_position.x
	return panel.global_position.x


static func build_dock_reserved_width(panel) -> float:
	if not should_show_build_dock(panel):
		return 0.0
	return 72.0


static func set_build_dock_bottom_clearance(panel, clearance: float) -> void:
	var clamped := maxf(0.0, clearance)
	if is_equal_approx(float(panel._state.build_dock_bottom_clearance), clamped):
		return
	panel._state.build_dock_bottom_clearance = clamped
	sync_build_dock(panel)



static func _show_detail_shell(panel) -> void:
	panel._detail_shell.visible = true
	panel._mobile_stack.on_detail_opened(panel)
	panel._sync_split_layout()
	panel._state.list_wing_notified = has_list_wing(panel)
	panel.detail_visibility_changed.emit(true)



static func _on_detail_closed(panel) -> void:
	if panel._detail_shell == null:
		return
	var was_open: bool = panel._detail_shell.visible
	var any_child_open: bool = building_workspace_open(panel) \
		or military_workspace_open(panel) \
		or panel.family_workspace_open() \
		or panel.military_dossier_open() \
		or (panel._object_detail_dialog != null and panel._object_detail_dialog.visible)
	if not was_open and not any_child_open:
		panel._state.return_to_construction_after_detail = false
		panel._state.return_to_military_after_detail = false
		panel._state.detail_change_notify = true
		return
	var closed_construction: bool = building_workspace_open(panel)
	if closed_construction:
		panel._construction_workspace.reset_quantity()
	var closed_military_ws: bool = military_workspace_open(panel)
	var closed_military_dossier: bool = panel.military_dossier_open()
	var return_to_construction: bool = panel._state.return_to_construction_after_detail \
		and not closed_construction \
		and not panel.family_workspace_open() \
		and not closed_military_dossier \
		and panel._state.detail_change_notify \
		and bool((panel._model.get("construction_action", {}) as Dictionary).get("available", false))
	var return_to_military: bool = panel._state.return_to_military_after_detail \
		and closed_military_dossier \
		and panel._state.detail_change_notify \
		and panel._directory_available \
		and bool((panel._model.get("military_action", {}) as Dictionary).get("available", false))
	panel._state.return_to_construction_after_detail = false
	panel._state.return_to_military_after_detail = false
	if return_to_construction:
		panel._object_detail_dialog.visible = false
		for list in [panel._cohort_list, panel._market_list, panel._building_list, panel._resource_list, panel._family_list]:
			if list != null and list.has_method("set_selected"):
				list.set_selected("")
		panel._state.detail_change_notify = true
		open_construction_for_building(panel, panel._state.last_construction_sector,
			panel._state.last_construction_search, panel._state.last_construction_sort)
		return
	if return_to_military:
		if panel._military_dossier != null:
			panel._military_dossier.visible = false
		panel._state.detail_change_notify = true
		open_military_workspace(panel)
		return
	var restore_family_focus: bool = panel._state.family_chrome_active and panel._state.detail_change_notify
	panel._object_detail_dialog.visible = false
	panel._family_workspace.hide_immediately()
	if panel._military_dossier != null:
		panel._military_dossier.visible = false
	if panel._military_workspace != null:
		panel._military_workspace.visible = false
	panel._construction_workspace.visible = false
	panel._detail_shell.visible = false
	_sync_build_button(panel)
	panel._set_family_chrome(false)
	panel._mobile_stack.on_detail_closed(panel)
	if (closed_construction or closed_military_ws) and panel._state.has_list_wing \
			and panel._state.list_wing_enabled and not panel._model.is_empty():
		panel._render_content(false)
	else:
		panel._sync_split_layout()
	panel._state.list_wing_notified = has_list_wing(panel)
	panel._inspector_root.visible = panel._directory_available
	if restore_family_focus and panel._family_list != null:
		panel._family_list.focus_selected()
	for list in [panel._cohort_list, panel._market_list, panel._building_list, panel._resource_list, panel._family_list]:
		if list != null and list.has_method("set_selected"):
			list.set_selected("")
	if was_open:
		panel.detail_visibility_changed.emit(false)
	panel._state.detail_change_notify = true
	panel._rebuild_tax_editor_registry()



static func _set_family_chrome(panel, active: bool) -> void:
	if panel._state.family_chrome_active == active:
		return
	panel._state.family_chrome_active = active
	if active:
		# 只撤掉左侧详情的重复外框；右侧地块档案保留原有材质和边距。
		if panel._detail_shell != null:
			panel._detail_shell.add_theme_stylebox_override(&"panel", panel._state.empty_panel_style)
	else:
		if panel._detail_shell != null:
			panel._detail_shell.remove_theme_stylebox_override(&"panel")



static func _sync_split_layout(panel) -> void:
	if panel._inspector_root == null or panel._detail_shell == null:
		return
	var mobile_hier: bool = panel.is_mobile_hierarchical()
	var split := panel._inspector_root.get_parent() as Control
	if split != null:
		split.clip_contents = mobile_hier or not panel._state.family_chrome_active
	var inspecting: bool = panel._detail_shell.visible
	panel._detail_shell.clip_contents = mobile_hier or not panel._state.family_chrome_active
	var wing_visible: bool = not mobile_hier and panel._state.list_shell != null \
		and panel._state.has_list_wing \
		and panel._state.list_wing_enabled and not inspecting \
		and panel._directory_available
	if panel._state.list_shell != null:
		panel._state.list_shell.visible = wing_visible
		panel._state.list_shell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel._state.list_shell.size_flags_stretch_ratio = 1.0
	var has_left: bool = inspecting or wing_visible
	# 桌面家族栏保留右侧目录；移动端/极窄窗全宽单页钻取，避免分栏挤压。
	var family_open: bool = panel._family_workspace != null and panel._family_workspace.visible
	var building_open: bool = building_workspace_open(panel)
	var military_open: bool = military_workspace_open(panel)
	var side_workspace_open: bool = building_open or military_open
	var split_min_w: float = 680.0 if side_workspace_open else panel.SPLIT_DETAIL_MIN_WIDTH
	var can_split: bool = not mobile_hier and (family_open or (not panel._state.compact_detail \
		and (panel.size.x >= split_min_w or wing_visible)))
	var show_dossier: bool = (not inspecting or can_split) and panel._directory_available
	panel._inspector_root.visible = show_dossier
	panel._mobile_stack.sync(panel)
	panel._inspector_root.custom_minimum_size.x = 340.0 \
		if (side_workspace_open and not mobile_hier) else (0.0 if mobile_hier else 424.0)
	panel._inspector_root.size_flags_horizontal = Control.SIZE_FILL if has_left \
		else Control.SIZE_EXPAND_FILL
	panel._inspector_root.size_flags_stretch_ratio = 0.0 if has_left else 1.0
	panel._detail_shell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel._detail_shell.size_flags_stretch_ratio = 1.0
	sync_build_dock(panel)


static func has_list_wing(panel) -> bool:
	return panel._state.has_list_wing and not panel.detail_open() and panel._directory_available


static func list_wing_open(panel) -> bool:
	return panel._state.list_shell != null and panel._state.list_shell.visible


static func _notify_list_wing_changed(panel) -> void:
	var active := has_list_wing(panel)
	if active == panel._state.list_wing_notified:
		return
	panel._state.list_wing_notified = active
	panel.list_wing_visibility_changed.emit(active)
