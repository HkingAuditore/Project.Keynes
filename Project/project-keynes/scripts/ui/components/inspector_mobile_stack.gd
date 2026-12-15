extends RefCounted

## 移动端与极窄窗的地块档案外壳：
##   - 常规态直接展示紧凑单头 + 单行横向页签（DossierChapterNav）+ 正文，
##     不再插入冗余的 L1 分类目录页，也不叠加重复的 MobileDrillHeader 与双关闭键；
##   - 详情态（对象详情 / 建造 / 家族 / 军务档案）满宽覆盖，返回键或关闭一步回到页签正文；
##   - 竖屏底部抽屉把手（PortraitSheetHandle）跟随当前可见列（档案或任意详情页）常驻顶部；
##   - 桌面多栏档（DESKTOP_MULTI_PANE）下完全旁路、零视觉与几何改动。

const ViewportProfileScript := preload("res://scripts/ui/viewport_profile.gd")
const PortraitSheetHandleScene := preload("res://scenes/ui/mobile/portrait_sheet_handle.tscn")

const LEVEL_OVERVIEW := 1
const LEVEL_CATEGORY := 2
const LEVEL_DETAIL := 3

var _level: int = LEVEL_OVERVIEW
var _active_shell: bool = false
var _sheet_handle: Control = null


func is_active(panel: Control) -> bool:
	if panel == null or not panel.is_inside_tree():
		return false
	var prof := ViewportProfileScript.from_control(panel)
	return bool(prof.get("hierarchical", false))


func is_peeking_map() -> bool:
	return false


func level() -> int:
	return _level


func can_go_back(panel) -> bool:
	if not _active_shell or panel == null:
		return false
	return panel.detail_open()


func go_back(panel) -> bool:
	if not _active_shell or panel == null:
		return false
	if panel.detail_open():
		panel.close_detail()
		return true
	return false


func on_model_applied(panel, _cell_changed: bool) -> void:
	sync(panel)


func on_tab_selected(panel, _tab_id: String) -> void:
	if not _active_shell:
		return
	_level = LEVEL_OVERVIEW
	sync(panel)


func on_detail_opened(panel) -> void:
	if not _active_shell:
		return
	_level = LEVEL_DETAIL
	sync(panel)


func on_detail_closed(panel) -> void:
	if not _active_shell or _level != LEVEL_DETAIL:
		return
	_level = LEVEL_OVERVIEW
	sync(panel)


func sync(panel) -> void:
	if panel == null or panel._inspector_root == null:
		return
	var prof := ViewportProfileScript.from_control(panel)
	var active := bool(prof.get("hierarchical", false))
	var compact_chrome := bool(prof.get("compact_chrome", false))
	_active_shell = active
	_apply_compact_chrome(panel, compact_chrome)
	if not active:
		_set_desktop_visibility(panel)
		return
	panel._inspector_root.custom_minimum_size.x = 0.0
	var inspecting: bool = panel.detail_open()
	_level = LEVEL_DETAIL if inspecting else LEVEL_OVERVIEW
	var header_node := panel._inspector_root.get_node_or_null("Header") as Control
	var content_shell := panel._inspector_root.get_node_or_null("ContentShell") as Control
	if header_node != null:
		header_node.visible = true
	if panel._summary_band != null:
		panel._summary_band.visible = not (panel._model.get("kpis", []) as Array).is_empty()
		for raw_card in panel._kpi_cards:
			if raw_card is DossierKpiCard:
				(raw_card as DossierKpiCard).dense = true
	if panel._chapter_nav != null:
		var tabs: Array = panel._model.get("tabs", [])
		panel._chapter_nav.visible = tabs.size() > 1
	if content_shell != null:
		content_shell.visible = true


func enter_map_peek(_panel) -> void:
	pass


func restore_from_map_peek(_panel) -> void:
	pass


func _apply_compact_chrome(panel, compact: bool) -> void:
	if not panel._state.family_chrome_active:
		ViewportProfileScript.apply_compact_stylebox_margins(
			panel, &"panel", compact, 8.0, 6.0, 8.0, 6.0)
	var outer_margin := panel.get_node_or_null("Margin") as MarginContainer
	if outer_margin != null:
		outer_margin.add_theme_constant_override(&"margin_top", 2 if compact else 12)
		outer_margin.add_theme_constant_override(&"margin_bottom", 4 if compact else 16)
	if panel._inspector_root != null:
		panel._inspector_root.add_theme_constant_override(&"separation", 4 if compact else 8)


func _set_desktop_visibility(panel) -> void:
	var side_ws_open: bool = panel.building_workspace_open() or panel.military_workspace_open()
	panel._inspector_root.custom_minimum_size.x = 340.0 if side_ws_open else 424.0
	var header_node := panel._inspector_root.get_node_or_null("Header") as Control
	if header_node != null:
		header_node.visible = true
	var content_shell := panel._inspector_root.get_node_or_null("ContentShell") as Control
	if content_shell != null:
		content_shell.visible = true
	if panel._summary_band != null:
		panel._summary_band.visible = not (panel._model.get("kpis", []) as Array).is_empty()
	if panel._chapter_nav != null:
		var tabs: Array = panel._model.get("tabs", [])
		panel._chapter_nav.visible = tabs.size() > 1


func _portrait_handle_target(panel) -> Control:
	if panel._inspector_root != null and panel._inspector_root.visible:
		return panel._inspector_root
	if panel.building_workspace_open() and panel._construction_workspace != null:
		var ws_body := panel._construction_workspace.get_node_or_null("Margin/Body") as Control
		if ws_body != null:
			return ws_body
	if panel.military_workspace_open() and panel._military_workspace != null:
		var mil_ws_body := panel._military_workspace.get_node_or_null("Body") as Control
		if mil_ws_body != null:
			return mil_ws_body
	if panel.family_workspace_open() and panel._family_workspace != null:
		var fam_body := panel._family_workspace.get_node_or_null("SafeMargin/Main/PageArea") as Control
		if fam_body != null:
			return fam_body
	if panel.military_dossier_open() and panel._military_dossier != null:
		var mil_body := panel._military_dossier.get_node_or_null("Sheet/Margin/Body") as Control
		if mil_body != null:
			return mil_body
	if panel._object_detail_dialog != null and panel._object_detail_dialog.visible:
		var obj_body := panel._object_detail_dialog.get_node_or_null("Center/Dialog/Body") as Control
		if obj_body != null:
			return obj_body
	return panel._inspector_root


func sync_portrait_sheet_handle(panel, active: bool, detent_id: StringName) -> void:
	if panel == null or panel._inspector_root == null:
		return
	var target_parent: Control = _portrait_handle_target(panel) if active else (panel._inspector_root as Control)
	if target_parent == null:
		return
	if active and _sheet_handle == null:
		_sheet_handle = PortraitSheetHandleScene.instantiate() as Control
		_sheet_handle.name = "PortraitSheetHandle"
		_sheet_handle.drag_delta.connect(func(dy: float) -> void:
			panel.portrait_sheet_drag_delta.emit(dy))
		_sheet_handle.drag_finished.connect(func(total_dy: float) -> void:
			panel.portrait_sheet_drag_finished.emit(total_dy))
		_sheet_handle.detent_toggle_requested.connect(func() -> void:
			panel.portrait_sheet_detent_toggled.emit())
		target_parent.add_child(_sheet_handle)
		target_parent.move_child(_sheet_handle, 0)
	if _sheet_handle != null:
		_sheet_handle.visible = active
		if active:
			if _sheet_handle.get_parent() != target_parent:
				if _sheet_handle.get_parent() != null:
					_sheet_handle.get_parent().remove_child(_sheet_handle)
				target_parent.add_child(_sheet_handle)
			target_parent.move_child(_sheet_handle, 0)
			_sheet_handle.call("set_detent_label", detent_id)
