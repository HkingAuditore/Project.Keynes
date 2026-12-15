extends RefCounted

## 移动端与极窄窗的地块档案三级钻取壳层：
##   L1（总览 + 分类目录卡）→ L2（满宽单页分类清单）→ L3（满宽对象/建造/家族/军务详情）
## 顶部常驻 MobileDrillHeader（「← 返回」/ 面包屑 /「收起看图」/「×」），
## 桌面多栏档（DESKTOP_MULTI_PANE）下完全旁路、零视觉与几何改动。

const ViewportProfileScript := preload("res://scripts/ui/viewport_profile.gd")
const DrillHeaderScene := preload("res://scenes/ui/mobile/mobile_drill_header.tscn")
const DirectoryRowScene := preload("res://scenes/ui/mobile/mobile_directory_row.tscn")
const MapWorkModePillScene := preload("res://scenes/ui/mobile/map_work_mode_pill.tscn")
const PortraitSheetHandleScene := preload("res://scenes/ui/mobile/portrait_sheet_handle.tscn")

const LEVEL_OVERVIEW := 1
const LEVEL_CATEGORY := 2
const LEVEL_DETAIL := 3

var _level: int = LEVEL_OVERVIEW
var _level_before_detail: int = LEVEL_OVERVIEW
var _active_shell: bool = false
var _peeking_map: bool = false
var _header: Control = null
var _sheet_handle: Control = null
var _directory_scroll: ScrollContainer = null
var _directory_box: VBoxContainer = null
var _peek_pill: Control = null
var _tabs_signature: String = ""


func is_active(panel: Control) -> bool:
	if panel == null or not panel.is_inside_tree():
		return false
	var prof := ViewportProfileScript.from_control(panel)
	return bool(prof.get("hierarchical", false))


func is_peeking_map() -> bool:
	return _peeking_map


func level() -> int:
	return _level


func can_go_back(panel) -> bool:
	if not _active_shell:
		return false
	if _peeking_map:
		return true
	if panel.detail_open():
		return true
	return _level > LEVEL_OVERVIEW


func go_back(panel) -> bool:
	if not _active_shell:
		return false
	if _peeking_map:
		restore_from_map_peek(panel)
		return true
	if panel.detail_open():
		panel.close_detail()
		return true
	if _level > LEVEL_OVERVIEW:
		_level = LEVEL_OVERVIEW
		if _header != null:
			_header.call("reset_to_root", panel._scroll)
		sync(panel)
		return true
	return false


func on_model_applied(panel, cell_changed: bool) -> void:
	var active := is_active(panel)
	if cell_changed:
		if not panel.building_workspace_open():
			_level = LEVEL_OVERVIEW
			_level_before_detail = LEVEL_OVERVIEW
		if _peeking_map:
			_dismiss_peek_pill()
			_peeking_map = false
		if _header != null:
			var title := _cell_title(panel)
			_header.call("set_root", &"overview", title)
	if active:
		_ensure_nodes(panel)
		_rebuild_directory(panel)
	sync(panel)


func on_tab_selected(panel, tab_id: String) -> void:
	if not _active_shell:
		return
	var tab_label := _tab_title(panel, tab_id)
	_level = LEVEL_CATEGORY
	if _header != null:
		_header.call("set_root", &"overview", _cell_title(panel))
		_header.call("push_level", StringName("tab:" + tab_id), tab_label, {}, panel._scroll)
	sync(panel)


func on_detail_opened(panel) -> void:
	if not _active_shell:
		return
	if _level != LEVEL_DETAIL:
		_level_before_detail = _level
	_level = LEVEL_DETAIL
	sync(panel)


func on_detail_closed(panel) -> void:
	if not _active_shell:
		return
	_level = _level_before_detail \
		if (_level_before_detail != LEVEL_CATEGORY or _tabs_count(panel) > 1) \
		else LEVEL_OVERVIEW
	sync(panel)


func sync(panel) -> void:
	if panel == null or panel._inspector_root == null:
		return
	var active := is_active(panel)
	_active_shell = active
	if not active:
		if _peeking_map:
			_dismiss_peek_pill()
			_peeking_map = false
		_set_desktop_visibility(panel)
		return
	_ensure_nodes(panel)
	panel._inspector_root.custom_minimum_size.x = 0.0
	var header_node := panel._inspector_root.get_node_or_null("Header") as Control
	var content_shell := panel._inspector_root.get_node_or_null("ContentShell") as Control
	var inspecting: bool = panel.detail_open()
	if inspecting:
		if _level != LEVEL_DETAIL:
			_level_before_detail = _level
		_level = LEVEL_DETAIL
	elif _level == LEVEL_DETAIL:
		_level = _level_before_detail \
			if (_level_before_detail != LEVEL_CATEGORY or _tabs_count(panel) > 1) \
			else LEVEL_OVERVIEW

	var tabs: Array = panel._model.get("tabs", [])
	var has_tabs := tabs.size() > 1
	if not has_tabs and _level == LEVEL_OVERVIEW and not inspecting:
		# 未探索或单页签地块直接展示正文，不让用户多点一层空目录。
		_sync_header_bar(panel, false)
		if header_node != null:
			header_node.visible = true
		if panel._summary_band != null:
			panel._summary_band.visible = not (panel._model.get("kpis", []) as Array).is_empty()
		if panel._chapter_nav != null:
			panel._chapter_nav.visible = false
		if _directory_scroll != null:
			_directory_scroll.visible = false
		if content_shell != null:
			content_shell.visible = true
		return

	if _level == LEVEL_OVERVIEW and not inspecting:
		_sync_header_bar(panel, false)
		if header_node != null:
			header_node.visible = true
		if panel._summary_band != null:
			panel._summary_band.visible = not (panel._model.get("kpis", []) as Array).is_empty()
		if panel._chapter_nav != null:
			panel._chapter_nav.visible = false
		if _directory_scroll != null:
			_directory_scroll.visible = true
			_rebuild_directory(panel)
		if content_shell != null:
			content_shell.visible = false
	elif _level == LEVEL_CATEGORY and not inspecting:
		_sync_header_bar(panel, true)
		if header_node != null:
			header_node.visible = false
		if panel._summary_band != null:
			panel._summary_band.visible = false
		if panel._chapter_nav != null:
			panel._chapter_nav.visible = false
		if _directory_scroll != null:
			_directory_scroll.visible = false
		if content_shell != null:
			content_shell.visible = true


func enter_map_peek(panel) -> void:
	if not _active_shell or panel == null or not panel.visible:
		return
	_peeking_map = true
	panel.visible = false
	var host := ViewportProfileScript.modal_host_for(panel)
	if host == null:
		return
	if not is_instance_valid(_peek_pill):
		_peek_pill = MapWorkModePillScene.instantiate() as Control
		_peek_pill.name = "InspectorPeekPill"
		host.add_child(_peek_pill)
	_peek_pill.call("present", {
		"id": &"inspector_peek",
		"prompt": "正在查看地图 · %s" % _cell_title(panel),
		"icon_key": &"geography.terrain",
		"return_label": "回到档案",
		"show_cancel": true,
		"top_offset": 84.0,
		"on_return": func() -> void: restore_from_map_peek(panel),
		"on_cancel": func() -> void:
			_peeking_map = false
			panel.close_requested.emit(),
	})


func restore_from_map_peek(panel) -> void:
	_dismiss_peek_pill()
	if not _peeking_map:
		return
	_peeking_map = false
	if is_instance_valid(panel):
		panel.visible = true
		sync(panel)


func _dismiss_peek_pill() -> void:
	if is_instance_valid(_peek_pill):
		_peek_pill.call("dismiss", &"inspector_peek")


func _set_desktop_visibility(panel) -> void:
	panel._inspector_root.custom_minimum_size.x = 340.0 if panel.building_workspace_open() else 424.0
	if _header != null:
		_header.visible = false
	if _directory_scroll != null:
		_directory_scroll.visible = false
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


func sync_portrait_sheet_handle(panel, active: bool, detent_id: StringName) -> void:
	if panel == null or panel._inspector_root == null:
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
		panel._inspector_root.add_child(_sheet_handle)
		panel._inspector_root.move_child(_sheet_handle, 0)
	if _sheet_handle != null:
		_sheet_handle.visible = active
		if active:
			panel._inspector_root.move_child(_sheet_handle, 0)
			if _header != null and _header.get_parent() == panel._inspector_root:
				panel._inspector_root.move_child(_header, 1)
			_sheet_handle.call("set_detent_label", detent_id)


func _ensure_nodes(panel) -> void:
	if _header == null:
		_header = DrillHeaderScene.instantiate() as Control
		_header.name = "MobileDrillHeader"
		_header.call("configure_actions", "收起看图", true, "")
		_header.back_requested.connect(func(_popped: Dictionary, _cur: Dictionary) -> void:
			_level = LEVEL_OVERVIEW
			sync(panel))
		_header.secondary_pressed.connect(func() -> void: enter_map_peek(panel))
		_header.close_pressed.connect(func() -> void:
			if panel.detail_open():
				panel.close_detail(false)
			panel.close_requested.emit())
		panel._inspector_root.add_child(_header)
		panel._inspector_root.move_child(_header, 0)
	if _directory_scroll == null:
		_directory_scroll = UIControlParts.scroll_container()
		_directory_scroll.name = "MobileCategoryDirectory"
		_directory_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_directory_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_directory_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_directory_box = UIControlParts.v_box_container()
		_directory_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_directory_box.add_theme_constant_override("separation", 8)
		_directory_scroll.add_child(_directory_box)
		panel._inspector_root.add_child(_directory_scroll)


func _sync_header_bar(panel, in_category: bool) -> void:
	if _header == null:
		return
	_header.visible = true
	var title := _cell_title(panel)
	if not in_category:
		_header.call("set_root", &"overview", title)
	else:
		_header.call("set_root", &"overview", title)
		_header.call("push_level", StringName("tab:" + String(panel._current_tab)),
			_tab_title(panel, String(panel._current_tab)))


func _rebuild_directory(panel) -> void:
	if _directory_box == null:
		return
	var tabs: Array = panel._model.get("tabs", [])
	var sig := "%s|%s" % [panel._tabs_signature(tabs), String(panel._current_tab)]
	if sig == _tabs_signature and _directory_box.get_child_count() == tabs.size():
		return
	_tabs_signature = sig
	for child in _directory_box.get_children():
		child.queue_free()
	for raw in tabs:
		if not (raw is Dictionary):
			continue
		var tab := raw as Dictionary
		var tab_id := String(tab.get("id", ""))
		if tab_id.is_empty():
			continue
		var row := DirectoryRowScene.instantiate() as Button
		if row == null:
			continue
		row.toggle_mode = false
		var icon := row.get_node_or_null("%Icon") as IconBadge
		var title_lbl := row.get_node_or_null("%Title") as Label
		var badge_lbl := row.get_node_or_null("%Badge") as Label
		if icon != null:
			var icon_key := IconBadge.normalize_icon(tab.get("icon", ""))
			icon.visible = not icon_key.is_empty()
			if icon.visible:
				icon.set_semantic(StringName(icon_key), UITokens.DOSSIER_INK)
		if title_lbl != null:
			title_lbl.text = String(tab.get("label", tab_id))
		if badge_lbl != null:
			badge_lbl.text = "查看 ›"
			badge_lbl.visible = true
		var captured_id := tab_id
		row.pressed.connect(func() -> void:
			if String(panel._current_tab) != captured_id:
				panel._on_tab_selected(captured_id)
			else:
				on_tab_selected(panel, captured_id))
		_directory_box.add_child(row)


func _cell_title(panel) -> String:
	var header: Dictionary = panel._model.get("header", {})
	var t := String(header.get("title", "")).strip_edges()
	return t if not t.is_empty() else "地块档案"


func _tab_title(panel, tab_id: String) -> String:
	for raw in panel._model.get("tabs", []):
		if raw is Dictionary and String((raw as Dictionary).get("id", "")) == tab_id:
			return String((raw as Dictionary).get("label", tab_id))
	return tab_id


func _tabs_count(panel) -> int:
	return (panel._model.get("tabs", []) as Array).size()
