extends RefCounted

## Coordinates the inspector detail workspaces and split layout.


static func set_construction_model(panel, model: Dictionary) -> void:
	panel._state.construction_model = model
	if not model.is_empty():
		var sec := String(model.get("sector", ""))
		if not sec.is_empty():
			panel._state.last_construction_sector = sec
		var srt := String(model.get("sort", ""))
		if not srt.is_empty():
			panel._state.last_construction_sort = srt
		if model.has("search"):
			panel._state.last_construction_search = String(model.get("search", ""))
	if panel._construction_workspace != null:
		panel._construction_workspace.set_model(panel._state.construction_model)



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


## 官营建筑被拒或结算时释放军事页的临时锁定。
static func release_military_ledger_busy(panel) -> void:
	if panel._military_ledger != null:
		panel._military_ledger.release_busy()


## 官营建筑命令的回执：写在军事台账刚按下那一行上。建造反馈条只在建造窗口
## 打开时可见，地块档案这一页如果也只写那边，被拒的命令就完全没有回音。
static func set_military_ledger_feedback(panel, message: String, ok: bool) -> void:
	if panel._military_ledger != null:
		panel._military_ledger.show_feedback(message, ok)



static func set_military_army_feedback(panel, message: String, ok: bool) -> void:
	if panel._military_ledger != null:
		panel._military_ledger.show_army_feedback(message, ok)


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
	panel._set_family_chrome(false)
	panel._object_detail_dialog.visible = false
	panel._family_workspace.hide_immediately()
	panel._construction_workspace.visible = false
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
	panel._set_family_chrome(false)
	if panel._military_dossier != null:
		panel._military_dossier.visible = false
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
	panel._set_family_chrome(true)
	panel._state.deferred_object_detail_payload.clear()
	panel._object_detail_dialog.visible = false
	if panel._military_dossier != null:
		panel._military_dossier.visible = false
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


## 建筑页签里的「建造新建筑」纸笺。页签每日重建时只刷新这句话，报价留给
## 真正打开建造窗口的那一次请求。无国库建造权体制下切为民间自主建造引导卡。
static func _build_construction_entry(panel, host: Control, entry_data: Dictionary) -> void:
	if entry_data.has("visible") and not bool(entry_data.get("visible", true)):
		return
	var entry := panel.ConstructionEntryScene.instantiate() as PanelContainer
	var mode := String(entry_data.get("mode", "build"))
	var icon := entry.get_node("%Icon") as IconBadge
	icon.set_semantic(
		&"country.politics" if mode == "regime_private" else &"economy.building",
		UITokens.DOSSIER_BRASS)
	var title := entry.get_node("%Title") as Label
	title.text = String(entry_data.get("title", "建造新建筑"))
	var hint := entry.get_node_or_null("%Hint") as Label
	if hint != null:
		var hint_text := String(entry_data.get("hint", ""))
		hint.text = hint_text
		hint.visible = not hint_text.is_empty()
		panel._construction_entry_hint = hint
	var open_button := entry.get_node("%OpenButton") as Button
	var action_row := entry.get_node_or_null("%ActionRow") as Control
	var tax_button := entry.get_node_or_null("%TaxButton") as Button
	var secondary_button := entry.get_node_or_null("%SecondaryButton") as Button
	if mode == "regime_private":
		open_button.visible = false
		if action_row != null:
			action_row.visible = true
		var district_id := int(entry_data.get("district_id", 0))
		if tax_button != null:
			tax_button.text = "调营业税"
			tax_button.disabled = false
			tax_button.tooltip_text = "打开经济卷宗调整营业税与补贴，引导民间建造"
			tax_button.pressed.connect(func() -> void:
				panel.open_country_business_tax_requested.emit(district_id))
		if secondary_button != null:
			secondary_button.visible = true
			secondary_button.text = "查看体制"
			secondary_button.tooltip_text = "查看或切换国家体制"
			secondary_button.pressed.connect(func() -> void:
				panel.open_country_regime_requested.emit())
	else:
		var available := bool(entry_data.get("available", false))
		open_button.visible = true
		open_button.text = "选择项目"
		open_button.disabled = not available
		open_button.tooltip_text = "" if available \
			else String(entry_data.get("message", "只能在玩家领土内建造。"))
		open_button.pressed.connect(panel._open_building_workspace)
		if action_row != null:
			action_row.visible = false
	host.add_child(entry)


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
	var wing_was_active: bool = panel._state.has_list_wing \
		and panel._state.list_wing_enabled and not building_workspace_open(panel)
	panel._set_family_chrome(false)
	panel._object_detail_dialog.visible = false
	panel._family_workspace.hide_immediately()
	if panel._military_dossier != null:
		panel._military_dossier.visible = false
	if int(panel._state.construction_model.get("cell", -1)) != panel._cell_index:
		panel._state.construction_model = {}
	panel._construction_workspace.visible = true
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


static func _sync_build_button(panel) -> void:
	sync_build_dock(panel)


static func should_show_build_dock(panel) -> bool:
	var action: Dictionary = panel._model.get("construction_action", {})
	var available := bool(action.get("available", false))
	var other_detail: bool = panel.detail_open() and not building_workspace_open(panel)
	return panel.visible and panel.is_inside_tree() and available \
		and panel._directory_available and not other_detail


static func sync_build_dock(panel, hovered: bool = false) -> void:
	var dock := panel._state.build_dock as PanelContainer
	var button := panel._build_button as Button
	var action: Dictionary = panel._model.get("construction_action", {})
	var available := bool(action.get("available", false))
	var show_dock := should_show_build_dock(panel)
	var active := show_dock and building_workspace_open(panel)
	if dock != null:
		dock.visible = show_dock
		dock.modulate.a = panel.modulate.a
	if button != null:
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
	if dock != null and show_dock:
		var dock_size := Vector2(84.0, 84.0)
		dock.size = dock_size
		var left_x: float = panel.global_position.x - 72.0
		if panel.is_mobile_hierarchical() or left_x < 8.0:
			left_x = 8.0
		var clearance: float = maxf(0.0, float(panel._state.build_dock_bottom_clearance))
		var bottom_y: float = panel.global_position.y + panel.size.y - 2.0 - dock_size.y - clearance
		dock.global_position = Vector2(left_x, maxf(8.0, bottom_y))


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
	var closed_construction: bool = building_workspace_open(panel)
	var return_to_construction: bool = panel._state.return_to_construction_after_detail \
		and not closed_construction \
		and not panel.family_workspace_open() \
		and not panel.military_dossier_open() \
		and panel._state.detail_change_notify \
		and bool((panel._model.get("construction_action", {}) as Dictionary).get("available", false))
	panel._state.return_to_construction_after_detail = false
	if return_to_construction:
		panel._object_detail_dialog.visible = false
		for list in [panel._cohort_list, panel._market_list, panel._building_list, panel._resource_list, panel._family_list]:
			if list != null and list.has_method("set_selected"):
				list.set_selected("")
		panel._state.detail_change_notify = true
		open_construction_for_building(panel, panel._state.last_construction_sector,
			panel._state.last_construction_search, panel._state.last_construction_sort)
		return
	var restore_family_focus: bool = panel._state.family_chrome_active and panel._state.detail_change_notify
	panel._object_detail_dialog.visible = false
	panel._family_workspace.hide_immediately()
	if panel._military_dossier != null:
		panel._military_dossier.visible = false
	panel._construction_workspace.visible = false
	panel._detail_shell.visible = false
	_sync_build_button(panel)
	panel._set_family_chrome(false)
	panel._mobile_stack.on_detail_closed(panel)
	if closed_construction and panel._state.has_list_wing \
			and panel._state.list_wing_enabled and not panel._model.is_empty():
		panel._render_content(false)
	else:
		panel._sync_split_layout()
	panel._state.list_wing_notified = has_list_wing(panel)
	panel._inspector_root.visible = true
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
	var split := panel._inspector_root.get_parent() as Control
	if split != null:
		split.clip_contents = not panel._state.family_chrome_active
	var inspecting: bool = panel._detail_shell.visible
	panel._detail_shell.clip_contents = not panel._state.family_chrome_active
	var mobile_hier: bool = panel.is_mobile_hierarchical()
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
	var split_min_w: float = 680.0 if building_open else panel.SPLIT_DETAIL_MIN_WIDTH
	var can_split: bool = not mobile_hier and (family_open or (not panel._state.compact_detail \
		and (panel.size.x >= split_min_w or wing_visible)))
	var show_dossier: bool = (not inspecting or can_split) and panel._directory_available
	panel._inspector_root.visible = show_dossier
	panel._mobile_stack.sync(panel)
	panel._inspector_root.custom_minimum_size.x = 340.0 \
		if (building_open and not mobile_hier) else (0.0 if mobile_hier else 424.0)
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
