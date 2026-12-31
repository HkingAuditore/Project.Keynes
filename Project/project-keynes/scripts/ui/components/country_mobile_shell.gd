extends RefCounted

## 移动端与极窄窗的国家事务外壳：
##   - 顶部单行 MobileDrillHeader（「≡ 目录」+「国家 · 章节」+「×」），彻底省掉 132px 窄竖轨与挤爆的横排导航；
##   - 点击「≡ 目录」弹出 MobileDirectoryDrawer 侧滑全高目录；
##   - 停靠看图（set_docked(true)）在移动端折叠为顶部 MapWorkModePill，把 95% 地图还给玩家，
##     在桌面端同步隐藏 Scrim 并放行鼠标，修复停靠后地图仍被遮罩锁死的问题；
##   - 接入 UIScreenStack 的 has_mobile_subview / pop_mobile_subview 逐级返回。

const ViewportProfileScript := preload("res://scripts/ui/viewport_profile.gd")
const GameSettingsServiceScript := preload("res://scripts/game/game_settings_service.gd")
const DrillHeaderScene := preload("res://scenes/ui/mobile/mobile_drill_header.tscn")
const DirectoryDrawerScene := preload("res://scenes/ui/mobile/mobile_directory_drawer.tscn")
const MapWorkModePillScene := preload("res://scenes/ui/mobile/map_work_mode_pill.tscn")

var _header: Control = null
var _drawer: Control = null
var _dock_pill: Control = null
var _active_shell: bool = false
var _portrait_expanded: bool = true


func is_active(panel: Control) -> bool:
	if panel == null or not panel.is_inside_tree():
		return false
	var prof := ViewportProfileScript.from_control(panel)
	return bool(prof.get("hierarchical", false))


func is_header_visible() -> bool:
	return _header != null and _header.visible


func is_portrait_expanded() -> bool:
	return _portrait_expanded


func is_portrait_half_sheet(panel) -> bool:
	if panel == null or not panel.is_inside_tree():
		return false
	var prof := ViewportProfileScript.from_control(panel)
	return bool(prof.get("hierarchical", false)) \
		and bool(prof.get("portrait", false)) \
		and (panel._docked or not _portrait_expanded)


static func _default_expanded(panel = null) -> bool:
	var pref = null
	if panel != null and panel.is_inside_tree():
		var settings: Node = panel.get_node_or_null("/root/GameSettings")
		if settings != null and settings.has_method("values"):
			pref = (settings.call("values") as Dictionary).get("portrait_panel_default", "split")
	return GameSettingsServiceScript.country_panel_default_expanded(pref)


func reset_portrait_sheet(panel = null) -> void:
	_portrait_expanded = _default_expanded(panel)


func set_portrait_expanded(panel, expanded: bool) -> void:
	if _portrait_expanded == expanded:
		return
	_portrait_expanded = expanded
	if panel != null:
		panel._update_responsive_layout()


func toggle_portrait_expanded(panel) -> void:
	set_portrait_expanded(panel, not _portrait_expanded)


func sync(panel) -> void:
	if panel == null or panel._dialog == null or panel._center == null:
		return
	var scrim := panel.get_node_or_null("Scrim") as Control
	var active := is_active(panel)
	_active_shell = active
	var prof := ViewportProfileScript.from_control(panel)
	var portrait := bool(prof.get("portrait", false))
	var portrait_half: bool = active and portrait and (bool(panel._docked) or not _portrait_expanded)
	var pass_through_map: bool = bool(panel._docked) or portrait_half

	# 无论桌面或移动端：停靠看图或竖屏半屏态下必须撤掉全屏遮罩并放行上半屏地图输入。
	if scrim != null:
		scrim.visible = not pass_through_map
		scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE if pass_through_map else Control.MOUSE_FILTER_STOP
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE if pass_through_map else Control.MOUSE_FILTER_STOP

	if panel._docked and panel.is_rally_picking():
		panel._center.visible = false
		_show_dock_pill(panel)
		return

	if not active:
		_dismiss_dock_pill()
		if is_instance_valid(_drawer):
			_drawer.call("close_drawer")
		if _header != null:
			_header.visible = false
		panel._center.visible = true
		return

	_ensure_header(panel)
	if panel._docked and panel.visible and not portrait:
		panel._center.visible = false
		_show_dock_pill(panel)
		return
	if portrait_half:
		# 竖屏默认全屏打开；仅在停靠看图或玩家切到半屏时停靠下半屏，
		# 顶栏右侧提供「半屏 / 展开」（停靠态为「恢复全屏」）按需切换。
		var vp_h := float(prof.get("height", 1280.0))
		_dismiss_dock_pill()
		panel._center.visible = true
		panel._center.offset_left = 4.0
		panel._center.offset_right = -4.0
		panel._center.offset_top = roundf(vp_h * 0.50)
		panel._center.offset_bottom = -4.0
	else:
		_dismiss_dock_pill()
		panel._center.visible = true

	# 移动端与极窄窗：单行页眉 + 侧滑目录，释放左右与顶部有效内容面积。
	panel._nav_rail.visible = false
	panel._header_panel.visible = false
	panel._mobile_nav.visible = false
	var mobile_bar := panel._mobile_nav.get_parent() as Control
	if mobile_bar != null:
		mobile_bar.visible = false
	var compact_close := panel.get_node_or_null("%CompactClose") as Control
	if compact_close != null:
		compact_close.visible = false
	if _header != null:
		_header.visible = true
		var secondary_label := ""
		if portrait:
			if panel._docked:
				secondary_label = "恢复全屏"
			elif _portrait_expanded:
				secondary_label = "半屏"
			else:
				secondary_label = "展开"
		_header.call("configure_actions", secondary_label, true, "≡ 目录")
		update_header(panel)


func update_header(panel) -> void:
	if _header == null or panel == null:
		return
	var country_name := String(panel._model.get("country_name", "")).strip_edges()
	var def: Dictionary = panel._definition_for(panel._section_id)
	var section_title := String(def.get("title", def.get("label", "事务"))).strip_edges()
	var label := "%s · %s" % [country_name, section_title] if not country_name.is_empty() else section_title
	_header.call("set_root", StringName(panel._section_id if not String(panel._section_id).is_empty() else "country"), label)


func on_panel_closed(panel = null) -> void:
	_portrait_expanded = _default_expanded(panel)
	_dismiss_dock_pill()
	if is_instance_valid(_drawer):
		_drawer.call("close_drawer")


func has_mobile_subview(panel) -> bool:
	if panel == null:
		return false
	if is_instance_valid(_drawer) and bool(_drawer.call("is_open")):
		return true
	if _active_shell and panel._docked:
		return true
	var ws := _active_workspace(panel)
	if ws != null and ws.has_method("has_mobile_subview") and bool(ws.call("has_mobile_subview")):
		return true
	if _active_shell and _portrait_expanded and not _default_expanded(panel) \
			and bool(ViewportProfileScript.from_control(panel).get("portrait", false)):
		return true
	return false


func pop_mobile_subview(panel) -> bool:
	if panel == null:
		return false
	if is_instance_valid(_drawer) and bool(_drawer.call("is_open")):
		_drawer.call("close_drawer")
		return true
	if _active_shell and panel._docked:
		panel.set_docked(false)
		return true
	var ws := _active_workspace(panel)
	if ws != null and ws.has_method("pop_mobile_subview") and bool(ws.call("pop_mobile_subview")):
		return true
	if _active_shell and _portrait_expanded and not _default_expanded(panel) \
			and bool(ViewportProfileScript.from_control(panel).get("portrait", false)):
		set_portrait_expanded(panel, false)
		return true
	return false


func open_section_drawer(panel) -> void:
	var host := ViewportProfileScript.modal_host_for(panel)
	if host == null:
		return
	if not is_instance_valid(_drawer):
		_drawer = DirectoryDrawerScene.instantiate() as Control
		_drawer.name = "MobileDirectoryDrawer"
		_drawer.item_selected.connect(func(item_id: StringName, _item: Dictionary) -> void:
			var target := String(item_id)
			if not target.is_empty():
				panel._request_section(target))
		host.add_child(_drawer)
	var items: Array = []
	for raw in panel.SECTION_DEFINITIONS:
		var def := raw as Dictionary
		var sid := String(def.get("id", ""))
		var title := String(def.get("title", def.get("label", sid)))
		var sub := String(def.get("subtitle", ""))
		items.append({
			"id": StringName(sid),
			"label": title,
			"badge": panel.section_locks.get(sid, "当前" if sid == String(panel._section_id) else sub),
			"icon_key": def.get("icon", &"country.affairs"),
			"disabled": panel.section_locks.has(sid) or not bool(def.get("available", true)),
			"active": sid == String(panel._section_id),
		})
	var country_name := String(panel._model.get("country_name", "")).strip_edges()
	_drawer.call("open_items", country_name if not country_name.is_empty() else "国家事务",
		items, StringName(panel._section_id), "left")


func _ensure_header(panel) -> void:
	if _header != null:
		return
	var page_area := panel.get_node_or_null("Center/Dialog/Main/PageSurface/PageArea") as VBoxContainer
	if page_area == null:
		return
	_header = DrillHeaderScene.instantiate() as Control
	_header.name = "CountryMobileHeader"
	_header.call("configure_actions", "", true, "≡ 目录")
	_header.back_requested.connect(func(_popped: Dictionary, _cur: Dictionary) -> void:
		open_section_drawer(panel))
	_header.secondary_pressed.connect(func() -> void:
		if panel._docked:
			_portrait_expanded = true
			panel.undock_from_player()
		elif bool(ViewportProfileScript.from_control(panel).get("portrait", false)):
			toggle_portrait_expanded(panel))
	_header.close_pressed.connect(func() -> void: panel.close_from_player())
	page_area.add_child(_header)
	page_area.move_child(_header, 0)


func _show_dock_pill(panel) -> void:
	var host := ViewportProfileScript.modal_host_for(panel)
	if host == null:
		return
	if not is_instance_valid(_dock_pill):
		_dock_pill = MapWorkModePillScene.instantiate() as Control
		_dock_pill.name = "CountryDockPill"
		host.add_child(_dock_pill)
	if panel.is_rally_picking():
		_dock_pill.call("present", {
			"id": &"country_dock", "prompt": panel._military_workspace.rally_prompt,
			"icon_key": &"military.plan.target", "return_label": "取消选点", "show_cancel": false,
			"on_return": panel.undock_from_player,
		})
		return
	var def: Dictionary = panel._definition_for(panel._section_id)
	var sec_label := String(def.get("title", def.get("label", "国家事务")))
	var portrait := bool(ViewportProfileScript.from_control(panel).get("portrait", false))
	_dock_pill.call("present", {
		"id": &"country_dock",
		"prompt": "地图定位预览 · %s" % sec_label,
		"icon_key": def.get("icon", &"country.affairs"),
		"return_label": "回到卷宗",
		"show_cancel": true,
		"top_offset": 114.0 if portrait else 84.0,
		"on_return": func() -> void: panel.set_docked(false),
		"on_cancel": func() -> void:
			panel.set_docked(false)
			panel.close_from_player(),
	})


func _dismiss_dock_pill() -> void:
	if is_instance_valid(_dock_pill):
		_dock_pill.call("dismiss", &"country_dock")


func _active_workspace(panel) -> Control:
	match String(panel._section_id):
		"technology":
			return panel._technology_workspace
		"economy":
			return panel._economy_dossier
		"politics":
			return panel._politics_workspace
		"military":
			return panel._military_workspace
		"diplomacy":
			return panel._diplomacy_workspace
	return null
