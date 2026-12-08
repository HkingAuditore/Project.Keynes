extends RefCounted
class_name CountryDockRoutes

## 国家事务卷宗的「左图右卷（半屏停靠）」与空间地图图层联动路由：
## 1. 默认全屏打开；仅在玩家点击「定位 / 分布 / 设治」或主动点「对照地图」时进入侧边停靠；
## 2. 在空间强关联页之间切换（如 政务·区划 ↔ 经济·区划/税率/市场/产业）时保留停靠态，
##    切入非空间宽幅工作台（科技全树、政务·体制章程）时自动恢复全屏；
## 3. 停靠期间自动联动匹配的经济/区划地图图层（不覆盖玩家手动开启的图层），退出停靠或关窗时干净还原。

var _auto_overlay_active := false
var _auto_overlay_mode: int = OverlayMode.MODE.NONE


static func supports_manual_dock(section_id: String, politics_tab: String) -> bool:
	match section_id:
		"economy", "military", "diplomacy":
			return true
		"politics":
			return politics_tab != "regime"
		_:
			return false


static func desired_overlay_mode(section_id: String, politics_tab: String, economy_dossier) -> int:
	if section_id == "politics":
		return OverlayMode.MODE.ADMIN_DISTRICTS if politics_tab == "districts" else OverlayMode.MODE.NONE
	if section_id == "economy" and economy_dossier != null:
		match String(economy_dossier.current_chapter()):
			"cities":
				return OverlayMode.MODE.ADMIN_DISTRICTS
			"tax":
				return OverlayMode.MODE.ADMIN_DISTRICTS \
					if int(economy_dossier.focused_district_id()) > 0 else OverlayMode.MODE.NONE
			"strata":
				return OverlayMode.MODE.SATISFACTION
			"overview":
				return OverlayMode.MODE.CELL_GDP
	return OverlayMode.MODE.NONE


static func should_preserve_dock(
		was_open: bool,
		was_docked: bool,
		_from_section: String,
		to_section: String,
		country_panel
) -> bool:
	if not was_open or not was_docked or country_panel == null:
		return false
	if to_section == "technology":
		return false
	if to_section == "politics":
		if country_panel.has_method("politics_active_tab") \
				and String(country_panel.politics_active_tab()) == "regime":
			return false
		return true
	return to_section in ["economy", "military", "diplomacy"]


func on_dock_requested(host) -> void:
	if host == null or host._country_panel == null or not host._country_panel.is_panel_open():
		return
	host._country_panel.set_docked(true)
	sync_docked_environment(host)


func on_undock_requested(host) -> void:
	if host == null:
		return
	if host._country_panel != null and host._country_panel.is_docked():
		host._country_panel.set_docked(false)
	if host._player_controller != null and host._player_controller.has_method("clear_cell_highlights"):
		host._player_controller.clear_cell_highlights()
	if host._district_hover_layer != null:
		host._district_hover_layer.set_panel_focus_district(0)
	clear_auto_overlay(host)
	_refresh_hud_around_dock(host)


func on_spatial_context_changed(host) -> void:
	if host == null or host._country_panel == null or not host._country_panel.is_panel_open():
		return
	# 停靠态下切入「政务·体制」两栏宽章程卡时自动归还全屏阅读宽度。
	if host._country_panel.is_docked() \
			and host._country_panel.current_section() == "politics" \
			and host._country_panel.has_method("politics_active_tab") \
			and String(host._country_panel.politics_active_tab()) == "regime":
		on_undock_requested(host)
		return
	if host._country_panel.is_docked():
		sync_docked_environment(host)


func locate_cell_from_country_panel(host, cell_index: int) -> void:
	if host == null or host._player_controller == null or host._map == null:
		return
	var cell = host._map.cell_at(cell_index)
	if cell == null:
		return
	if host._country_panel != null and host._country_panel.is_panel_open():
		host._country_panel.set_docked(true)
		sync_docked_environment(host)
		# select_cell 先写入当前选中格并清除旧高亮集，随后用 highlight_cells 把目标格框入左侧地图安全区。
		host._player_controller.select_cell(cell)
		host._player_controller.highlight_cells(PackedInt32Array([cell_index]), true)
		return
	host._player_controller.select_cell(cell)


func target_cells_from_country_panel(host, cells: PackedInt32Array) -> void:
	if host == null or host._player_controller == null:
		return
	if host._country_panel != null and host._country_panel.is_panel_open():
		host._country_panel.set_docked(true)
		sync_docked_environment(host)
	host._player_controller.highlight_cells(cells, true)


func on_panel_closed(host) -> void:
	if host != null and host._district_hover_layer != null:
		host._district_hover_layer.set_panel_focus_district(0)
	clear_auto_overlay(host)
	_refresh_hud_around_dock(host)


func sync_docked_environment(host) -> void:
	if host == null:
		return
	_refresh_hud_around_dock(host)
	if host._country_panel == null or not host._country_panel.is_panel_open() \
			or not host._country_panel.is_docked():
		clear_auto_overlay(host)
		return
	if host.has_method("is_district_planning_active") and bool(host.is_district_planning_active()):
		return
	var desired := OverlayMode.MODE.NONE
	if host._country_panel.has_method("desired_dock_overlay_mode"):
		desired = int(host._country_panel.desired_dock_overlay_mode())
	var user_overlay_active: bool = host._map_overlay_toolbar != null \
		and host._map_overlay_toolbar.has_method("has_active_overlay") \
		and bool(host._map_overlay_toolbar.has_active_overlay())
	if not user_overlay_active or _auto_overlay_active:
		if desired != OverlayMode.MODE.NONE:
			if not _auto_overlay_active or _auto_overlay_mode != desired:
				_auto_overlay_active = true
				_auto_overlay_mode = desired
				host.map_overlay_requested.emit({"mode": desired})
		elif _auto_overlay_active:
			clear_auto_overlay(host)
	if host._district_hover_layer != null and host._country_panel.has_method("focused_dock_district_id"):
		host._district_hover_layer.set_panel_focus_district(
			int(host._country_panel.focused_dock_district_id()))


func clear_auto_overlay(host) -> void:
	if not _auto_overlay_active:
		return
	_auto_overlay_active = false
	_auto_overlay_mode = OverlayMode.MODE.NONE
	if host != null:
		host.map_overlay_cleared.emit()


static func _refresh_hud_around_dock(host) -> void:
	if host == null:
		return
	if host.has_method("_layout_overlay_legend"):
		host._layout_overlay_legend()
	if host._hud_layout_component != null and host._hud_layout_component.has_method("_layout_cell_board"):
		host._hud_layout_component._layout_cell_board()
