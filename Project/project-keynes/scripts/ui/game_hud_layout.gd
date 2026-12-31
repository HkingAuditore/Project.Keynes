extends RefCounted

## Places existing HUD controls and computes map-safe rectangles. Receives individual controls; owns only overflow diagnostic state.

const DETAIL_LAYOUT_BREAKPOINT := UITokens.DETAIL_BREAKPOINT_COMPACT + UITokens.ARCHIVE_EDGE_INSET * 2.0

const DETAIL_PANEL_MAX_WIDTH := 1040.0

const DETAIL_PANEL_MIN_WIDTH := 860.0

const BUILDING_PANEL_MAX_WIDTH := 1000.0

const BUILDING_PANEL_MIN_WIDTH := 880.0

const MOBILE_BUILDING_PANEL_MIN_WIDTH := 520.0

const MOBILE_BUILDING_PANEL_MAX_WIDTH := 740.0

const MOBILE_DETAIL_PANEL_MAX_WIDTH := 860.0

const LIST_WING_PANEL_MAX_WIDTH := 880.0

const LIST_WING_PANEL_MIN_WIDTH := 800.0

const FAMILY_DETAIL_MAX_WIDTH := 900.0

const FAMILY_DETAIL_MIN_WIDTH := 620.0

const GM_PANEL_MIN_WIDTH := 300.0

const GM_PANEL_TARGET_WIDTH := 560.0

const MAP_REMAINING_MIN_WIDTH := 320.0

const OVERLAY_LEGEND_WIDTH := 236.0

const OVERLAY_TOOLBAR_TOP_GAP := UITokens.SPACE_MD

const RIGHT_PANEL_WIDTH := 460.0

const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const ViewportProfileScript = preload("res://scripts/ui/viewport_profile.gd")
const PortraitLayoutScript = preload("res://scripts/ui/game_hud_portrait_layout.gd")
const HudAlertStripScript = preload("res://scripts/ui/components/hud_alert_strip.gd")

var _portrait := PortraitLayoutScript.new()
var _panel_diag_printed: bool = false
var _panel_right_limit: float = 0.0
var _cell_board: CellBoard
var _cell_hover_card: CellHoverCard
var _colonization_panel: ColonizationPlannerPanel
var _country_action_bar: CountryActionBar
var _country_panel: CountryPanel
var _family_founding_dialog: FamilyFoundingDialog
var _gm_console: Control
var _map_overlay_legend: OverlayLegend
var _map_overlay_toolbar: MapOverlayToolbar
var _military_map_toolbar: Control
var _perf_hud: Control
var _military_dossier_context: Dictionary = {}
var _peace_window = null
var _research_toast: ResearchToast
var _alert_strip: Control
var _right_panel: InspectorPanel
var _top_bar: PlayerTopBar

var _viewport: Viewport
var _window: Window
var _ui_root: Control
var _settings: Node

func map_safe_area() -> Rect2:
	var safe := _base_map_safe_area()
	if PortraitLayoutScript.is_portrait_host(_host_size()):
		return _portrait.apply_map_safe_area_overlays(self, safe)
	if _country_panel != null and _country_panel.visible and _country_panel.is_docked():
		var dock_left := _ui_origin().x + CountryPanel.docked_offset_left(_host_size().x) - UITokens.SPACE_MD
		if dock_left < safe.end.x:
			safe.size.x = maxf(1.0, dock_left - safe.position.x)
	if _peace_window != null and _peace_window.visible:
		# The peace window docks left, so the camera may not frame a target under it.
		var peace_edge: float = _peace_window.get_global_rect().end.x + UITokens.SPACE_MD
		var peace_inset: float = clampf(peace_edge - safe.position.x, 0.0,
			maxf(safe.size.x - 1.0, 0.0))
		safe.position.x += peace_inset
		safe.size.x -= peace_inset
	if _colonization_panel != null and _colonization_panel.visible:
		var edge := _colonization_panel.get_global_rect().end.x + UITokens.SPACE_MD
		if _map_overlay_toolbar != null and _map_overlay_toolbar.visible:
			edge += _map_overlay_toolbar.primary_safe_width()
		var inset := clampf(edge - safe.position.x, 0.0, maxf(safe.size.x - 1.0, 0.0))
		safe.position.x += inset
		safe.size.x -= inset
	if _family_founding_dialog != null:
		var occupied_edge := _family_founding_dialog.map_reserved_right_edge()
		if occupied_edge > safe.position.x:
			var inset := minf(occupied_edge + UITokens.SPACE_MD - safe.position.x,
				maxf(safe.size.x - 1.0, 0.0))
			safe.position.x += inset
			safe.size.x -= inset
	return safe


func _apply_ui_safe_area() -> void:
	var ui_root := _ui_root as Control
	if ui_root == null:
		return
	var insets := {"left": 0.0, "top": 0.0, "right": 0.0, "bottom": 0.0}
	var settings := _settings
	if settings != null and settings.has_method("ui_scaling"):
		var scaling = settings.call("ui_scaling")
		if scaling != null:
			insets = scaling.call("safe_insets")
	ui_root.offset_left = float(insets.get("left", 0.0))
	ui_root.offset_top = float(insets.get("top", 0.0))
	ui_root.offset_right = -float(insets.get("right", 0.0))
	ui_root.offset_bottom = -float(insets.get("bottom", 0.0))


func _host_size() -> Vector2:
	if _ui_root != null and _ui_root.size.x > 1.0 and _ui_root.size.y > 1.0:
		return _ui_root.size
	if _viewport != null:
		return _viewport.get_visible_rect().size
	return Vector2(1280.0, 720.0)


func _ui_origin() -> Vector2:
	return _ui_root.global_position if _ui_root != null else Vector2.ZERO


func _base_ui_safe_area() -> Rect2:
	var host_size := _host_size()
	if PortraitLayoutScript.is_portrait_host(host_size):
		return _portrait.base_ui_safe_area(self)
	var top_height := _portrait.top_bar_height(self) + 4.0
	var right_width := 0.0
	if _right_panel != null and _right_panel.visible:
		right_width = (_right_panel.size.x if _right_panel.size.x > 0.0 else RIGHT_PANEL_WIDTH) \
			+ UITokens.ARCHIVE_EDGE_INSET + UITokens.SPACE_MD
	var left_width := _map_overlay_toolbar.primary_safe_width() \
		if _map_overlay_toolbar != null else 0.0
	var bottom_height := CountryActionBar.BAR_HEIGHT + UITokens.ARCHIVE_EDGE_INSET
	return Rect2(
		Vector2(left_width, top_height),
		Vector2(
			maxf(host_size.x - right_width - left_width, 1.0),
			maxf(host_size.y - top_height - bottom_height, 1.0)
		)
	)


func _base_map_safe_area() -> Rect2:
	var local := _base_ui_safe_area()
	return Rect2(local.position + _ui_origin(), local.size)


func _layout_family_founding_dialog() -> void:
	if _family_founding_dialog == null:
		return
	var safe := _base_ui_safe_area()
	var inspector_blocks := _right_panel != null and _right_panel.visible and (
		_right_panel.detail_open()
		or safe.size.x < 480.0
		or (_right_panel.has_list_wing() and safe.size.x < 720.0)
	)
	_family_founding_dialog.set_inspector_obscures(inspector_blocks)
	# Overlay the regular inspector without losing its selection, tabs or scroll.
	safe.position.x = 12.0
	safe.size.x = maxf(1, _host_size().x - 24.0)
	_family_founding_dialog.set_safe_area(safe)


## 悬停展板贴 HUD 左边缘、顶栏下方，允许覆盖互斥使用的图例工具栏。
## 高度仍按地图安全区决定能放几张表。
func _layout_cell_board() -> void:
	if _cell_board == null or _viewport == null:
		return
	var safe_global := map_safe_area()
	var origin := _ui_origin()
	var safe_local := Rect2(safe_global.position - origin, safe_global.size)
	_cell_board.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_cell_board.offset_left = UITokens.SPACE_MD
	_cell_board.offset_top = safe_local.position.y + UITokens.SPACE_MD
	_cell_board.offset_right = _cell_board.offset_left + CellBoard.BOARD_WIDTH
	var available := safe_local.size.y - UITokens.SPACE_MD * 2.0
	var expected_end_x := origin.x + _cell_board.offset_right
	if not CellHoverCard.fits_right_of(expected_end_x, safe_global):
		available = 0.0
	_cell_board.apply_available_height(available)
	_cell_board.offset_bottom = _cell_board.offset_top + _cell_board.desired_height()
	sync_board_avoidance()


func sync_board_avoidance() -> void:
	if _cell_hover_card != null and _cell_board != null:
		_cell_hover_card.set_avoid_rect(_cell_board.get_global_rect() if _cell_board.visible else Rect2())


func _layout_overlay_legend() -> void:
	if _map_overlay_legend == null:
		return
	if PortraitLayoutScript.is_portrait_host(_host_size()):
		_portrait.layout_overlay_legend(self)
		return
	var compact_detail := _right_panel != null and _right_panel.detail_open() \
		and _base_ui_safe_area().size.x < OVERLAY_LEGEND_WIDTH + UITokens.SPACE_MD * 2.0
	_map_overlay_legend.modulate.a = 0.0 if compact_detail else 1.0
	_map_overlay_legend.mouse_filter = Control.MOUSE_FILTER_IGNORE \
		if compact_detail else Control.MOUSE_FILTER_PASS
	var right_inset := UITokens.ARCHIVE_EDGE_INSET
	if _country_panel != null and _country_panel.visible and _country_panel.is_docked():
		var docked_width := maxf(0.0, _host_size().x - CountryPanel.docked_offset_left(_host_size().x))
		right_inset = maxf(right_inset, docked_width + UITokens.SPACE_MD + UITokens.ARCHIVE_EDGE_INSET)
	elif _right_panel != null and _right_panel.visible:
		var panel_width := _right_panel.size.x
		if panel_width <= 0.0:
			panel_width = RIGHT_PANEL_WIDTH
		right_inset += panel_width + UITokens.SPACE_MD + UITokens.ARCHIVE_EDGE_INSET
	_map_overlay_legend.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_map_overlay_legend.offset_right = -right_inset
	_map_overlay_legend.offset_left = -right_inset - OVERLAY_LEGEND_WIDTH
	_map_overlay_legend.offset_bottom = -CountryActionBar.BAR_HEIGHT - UITokens.SPACE_LG
	# A zero-height anchored rect plus BEGIN growth keeps variable legend
	# content attached to the bottom edge instead of growing off-screen.
	_map_overlay_legend.offset_top = _map_overlay_legend.offset_bottom


func _layout_country_action_bar() -> void:
	if _country_action_bar == null:
		return
	if PortraitLayoutScript.is_portrait_host(_host_size()):
		_portrait.layout_country_action_bar(self)
		return
	if _country_action_bar.has_method("set_portrait_compact"):
		_country_action_bar.set_portrait_compact(false)
	_country_action_bar.visible = true
	var host := _host_size()
	var viewport_width := host.x
	var safe := _base_ui_safe_area()
	var bar_width := 412.0
	var compact_bar := viewport_width < 720.0 or TouchUI.is_short_viewport()
	var mobile_sheet_open := _right_panel != null and _right_panel.visible \
		and _right_panel.has_method("is_mobile_hierarchical") \
		and bool(_right_panel.call("is_mobile_hierarchical"))
	_country_action_bar.visible = not mobile_sheet_open and not (_right_panel != null \
		and _right_panel.family_workspace_open() \
		and safe.size.x < bar_width + UITokens.ARCHIVE_EDGE_INSET * 2.0)
	var dock_reserved := 0.0
	var panel_left := viewport_width
	if _right_panel != null and _right_panel.visible:
		if _right_panel.offset_left < 0.0:
			panel_left = viewport_width + _right_panel.offset_left
		else:
			var pw := _right_panel.size.x if _right_panel.size.x > 0.0 else RIGHT_PANEL_WIDTH
			panel_left = viewport_width - pw - UITokens.ARCHIVE_EDGE_INSET
		if _right_panel.has_method("build_dock_reserved_width"):
			dock_reserved = float(_right_panel.call("build_dock_reserved_width"))
	var right_limit := panel_left - dock_reserved - UITokens.SPACE_SM
	if dock_reserved > 0.0 and right_limit - UITokens.ARCHIVE_EDGE_INSET < bar_width:
		compact_bar = true
		bar_width = 350.0
	var side_margin := maxf(safe.position.x + (safe.size.x - bar_width) * 0.5,
		UITokens.ARCHIVE_EDGE_INSET)
	if dock_reserved > 0.0:
		side_margin = maxf(UITokens.ARCHIVE_EDGE_INSET,
			minf(side_margin, right_limit - bar_width))
	var dock_clearance := 0.0
	if dock_reserved > 0.0 and _country_action_bar.visible \
			and side_margin + bar_width + UITokens.SPACE_SM > panel_left - dock_reserved:
		dock_clearance = CountryActionBar.BAR_HEIGHT + UITokens.SPACE_SM
	if _right_panel != null and _right_panel.has_method("set_build_dock_bottom_clearance"):
		_right_panel.call("set_build_dock_bottom_clearance", dock_clearance)
	var right_margin := maxf(viewport_width - side_margin - bar_width,
		UITokens.ARCHIVE_EDGE_INSET)
	_country_action_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_country_action_bar.offset_left = side_margin
	_country_action_bar.offset_right = -right_margin
	_country_action_bar.offset_top = -CountryActionBar.BAR_HEIGHT - UITokens.ARCHIVE_EDGE_INSET
	_country_action_bar.offset_bottom = -UITokens.ARCHIVE_EDGE_INSET
	_country_action_bar.set_compact(compact_bar)
	_layout_research_toast()


func _layout_research_toast() -> void:
	if _research_toast == null:
		return
	var host_h := _host_size().y
	var era_clear_top := 84.0 if host_h < 680.0 else 108.0
	_research_toast.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_research_toast.offset_left = 24.0
	_research_toast.offset_right = -24.0
	_research_toast.offset_top = maxf(PlayerTopBar.BAR_HEIGHT + UITokens.SPACE_SM, era_clear_top)
	_research_toast.offset_bottom = _research_toast.offset_top + 112.0
	_research_toast.z_index = 40


func _layout_gm_panel() -> void:
	if _gm_console == null:
		return
	var viewport_width := _host_size().x
	var compact_detail := _right_panel != null and _right_panel.detail_open() \
		and _base_ui_safe_area().size.x < GM_PANEL_MIN_WIDTH + UITokens.SPACE_MD * 2.0
	_gm_console.modulate.a = 0.0 if compact_detail else 1.0
	_gm_console.mouse_filter = Control.MOUSE_FILTER_IGNORE \
		if compact_detail else Control.MOUSE_FILTER_PASS
	if compact_detail:
		return
	if PortraitLayoutScript.is_portrait_host(_host_size()):
		var max_w := maxf(viewport_width - UITokens.SPACE_SM * 2.0, 200.0)
		var portrait_w := clampf(max_w, minf(GM_PANEL_MIN_WIDTH, max_w), GM_PANEL_TARGET_WIDTH)
		var portrait_top := maxf(_portrait.top_bar_height(self) + UITokens.SPACE_SM,
			roundf(_host_size().y * 0.50))
		_gm_console.offset_left = UITokens.SPACE_SM
		_gm_console.offset_right = UITokens.SPACE_SM + portrait_w
		_gm_console.offset_top = portrait_top
		_gm_console.offset_bottom = -UITokens.SPACE_SM
		return
	var panel_width_right := RIGHT_PANEL_WIDTH
	if _right_panel != null and _right_panel.visible:
		panel_width_right = _right_panel.size.x if _right_panel.size.x > 0.0 \
			else RIGHT_PANEL_WIDTH
	var available := viewport_width - panel_width_right - UITokens.SPACE_MD * 3.0
	var panel_width := clampf(available, GM_PANEL_MIN_WIDTH, GM_PANEL_TARGET_WIDTH)
	_gm_console.offset_left = UITokens.SPACE_SM
	_gm_console.offset_right = UITokens.SPACE_SM + panel_width
	_gm_console.offset_top = PlayerTopBar.BAR_HEIGHT + UITokens.SPACE_SM
	_gm_console.offset_bottom = -UITokens.SPACE_SM


func _layout_top_bar() -> void:
	if _top_bar == null:
		return
	var bar_h := _portrait.top_bar_height(self)
	_top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_top_bar.offset_left = 0.0
	_top_bar.offset_top = 0.0
	_top_bar.offset_right = 0.0
	_top_bar.offset_bottom = bar_h
	UIAnimation.refresh_rest_position(_top_bar)
	if _map_overlay_toolbar != null and _map_overlay_toolbar.has_method("sync_orientation_mode"):
		_map_overlay_toolbar.call("sync_orientation_mode")
	# 顶栏高度一变，左侧图层工具条的安全起点也跟着变，永远不许压到日历纸框。
	_layout_map_overlay_toolbar()
	# 悬停展板贴的是同一块地图安全区，顶栏变高时也要跟着下移。
	_layout_cell_board()
	_layout_alert_strip()
	_layout_military_map_toolbar()
	_layout_perf_hud()


func _layout_map_overlay_toolbar() -> void:
	if _map_overlay_toolbar == null:
		return
	var top_bar_height := PlayerTopBar.BAR_HEIGHT
	if _top_bar != null and _top_bar.size.y > 0.0:
		top_bar_height = maxf(_top_bar.size.y, PlayerTopBar.BAR_HEIGHT)
	var left_edge := UITokens.ARCHIVE_EDGE_INSET
	var origin_x := _ui_origin().x
	var portrait := PortraitLayoutScript.is_portrait_host(_host_size())
	# 派遣/议和面板在横屏停靠左侧时顺移地图图层工具条；竖屏它们停靠底部，不占左侧。
	if not portrait and _colonization_panel != null and _colonization_panel.visible:
		var panel_rect := _colonization_panel.get_global_rect()
		if panel_rect.size.x > 0.0:
			left_edge = maxf(left_edge, panel_rect.end.x - origin_x + UITokens.SPACE_SM)
	if not portrait and _peace_window != null and _peace_window.visible:
		var peace_rect: Rect2 = _peace_window.get_global_rect()
		if peace_rect.size.x > 0.0:
			left_edge = maxf(left_edge, peace_rect.end.x - origin_x + UITokens.SPACE_SM)
	_map_overlay_toolbar.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_overlay_toolbar.offset_left = left_edge
	_map_overlay_toolbar.offset_top = top_bar_height + OVERLAY_TOOLBAR_TOP_GAP
	_map_overlay_toolbar.offset_right = -UITokens.ARCHIVE_EDGE_INSET
	_map_overlay_toolbar.offset_bottom = -UITokens.ARCHIVE_EDGE_INSET
	_layout_alert_strip()


func _layout_military_map_toolbar() -> void:
	if _military_map_toolbar == null:
		return
	if PortraitLayoutScript.is_portrait_host(_host_size()):
		_portrait.layout_military_map_toolbar(self)
		return
	_military_map_toolbar.modulate.a = 1.0
	_military_map_toolbar.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
	var top_bar_height := _portrait.top_bar_height(self)
	var right_inset := float(UITokens.ARCHIVE_EDGE_INSET)
	if _right_panel != null and _right_panel.visible:
		var panel_w := _right_panel.size.x if _right_panel.size.x > 0.0 else RIGHT_PANEL_WIDTH
		right_inset += panel_w + UITokens.SPACE_SM
	var host_h := _ui_root.size.y if _ui_root != null and _ui_root.size.y > 1.0 \
		else (_viewport.get_visible_rect().size.y if _viewport != null else 720.0)
	var top_y := top_bar_height + OVERLAY_TOOLBAR_TOP_GAP
	var max_bottom := maxf(top_y + 120.0, host_h - CountryActionBar.BAR_HEIGHT - UITokens.SPACE_MD)
	_military_map_toolbar.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_military_map_toolbar.offset_right = -right_inset
	_military_map_toolbar.offset_left = -(right_inset + 56.0)
	_military_map_toolbar.offset_top = top_y
	_military_map_toolbar.offset_bottom = minf(top_y + 412.0, max_bottom)


func _layout_perf_hud() -> void:
	if _perf_hud == null:
		return
	var top_bar_height := PlayerTopBar.BAR_HEIGHT
	if _top_bar != null and _top_bar.size.y > 0.0:
		top_bar_height = maxf(_top_bar.size.y, PlayerTopBar.BAR_HEIGHT)
	var right_inset := float(UITokens.ARCHIVE_EDGE_INSET)
	if _right_panel != null and _right_panel.visible:
		var panel_w := _right_panel.size.x if _right_panel.size.x > 0.0 else RIGHT_PANEL_WIDTH
		right_inset += panel_w + UITokens.SPACE_SM
	if _military_map_toolbar != null and _military_map_toolbar.visible:
		right_inset += 64.0
	_perf_hud.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_perf_hud.offset_right = -right_inset
	_perf_hud.offset_left = -(right_inset + 240.0)
	_perf_hud.offset_top = top_bar_height + UITokens.SPACE_SM


## 主屏告警旗帜条：贴顶栏下方、左侧图层栏右侧、中央时代徽记左侧；
## 左侧打开派遣/议和/悬停展板时自动让位隐藏，绝不互相遮挡。
func _layout_alert_strip() -> void:
	if _alert_strip == null or _viewport == null:
		return
	if PortraitLayoutScript.is_portrait_host(_host_size()):
		_portrait.layout_alert_strip(self)
		return
	var top_bar_height := _portrait.top_bar_height(self)
	var obstructed: bool = (_colonization_panel != null and _colonization_panel.visible) \
		or (_peace_window != null and bool(_peace_window.visible)) \
		or (_cell_board != null and _cell_board.visible) \
		or (_map_overlay_toolbar != null and _map_overlay_toolbar.is_submenu_open())
	_alert_strip.modulate.a = 0.0 if obstructed else 1.0
	_alert_strip.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED \
		if obstructed else Control.MOUSE_BEHAVIOR_INHERITED
	var left_x := (_map_overlay_toolbar.primary_safe_width() \
		if _map_overlay_toolbar != null else 96.0) + UITokens.SPACE_XS
	var viewport_w := _host_size().x
	var era_left := viewport_w * 0.5 - UITokens.ERA_BADGE_SIZE * 0.5 - UITokens.SPACE_MD
	var right_x := maxf(left_x + 120.0, era_left)
	_alert_strip.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_alert_strip.offset_left = left_x
	_alert_strip.offset_top = top_bar_height + UITokens.SPACE_SM
	_alert_strip.offset_right = right_x
	_alert_strip.offset_bottom = _alert_strip.offset_top + HudAlertStripScript.STRIP_HEIGHT


func touch_layout_enabled() -> bool:
	var settings := _settings
	if settings == null or not settings.has_method("ui_scaling"):
		return false
	var scaling = settings.call("ui_scaling")
	return scaling != null and bool(scaling.call("is_touch_profile"))


func _dump_panel_children(node: Node, depth: int) -> void:
	if depth > 5:
		return
	for child in node.get_children():
		var control := child as Control
		if control == null:
			continue
		var right_edge := control.global_position.x + control.size.x
		print("[panel-diag/%d] %s(%s) pos=%s size=%s min=%s right_edge=%.1f%s" % [
			depth, String(control.name), control.get_class(), str(control.global_position),
			str(control.size), str(control.get_combined_minimum_size()), right_edge,
			"  <-- OVERFLOW" if right_edge > _panel_right_limit + 0.5 else ""])
		_dump_panel_children(control, depth + 1)


func _layout_right_panel() -> void:
	if _right_panel == null:
		return
	var host_sz := _host_size()
	if PortraitLayoutScript.is_portrait_host(host_sz):
		_portrait.layout_right_panel(self)
		return
	if _right_panel.has_method("sync_portrait_sheet_handle"):
		_right_panel.call("sync_portrait_sheet_handle", false, &"half")
	# PRESET_RIGHT_WIDE：anchor_left=anchor_right=1.0（贴右边）且 anchor_bottom=1.0
	# （随视口高度伸展），必须用这个而不是 PRESET_TOP_RIGHT，否则 offset_bottom
	# 会被解释成"相对顶部锚点"而不是"相对底部锚点"，面板会被压扁到顶部一小条。
	var viewport_width := host_sz.x
	var profile := ViewportProfileScript.from_size(
		host_sz, TouchUI.is_touch(), ViewportProfileScript.shell_preference())
	var detail_open := _right_panel.detail_open()
	var family_open := _right_panel.family_workspace_open()
	var building_open := _right_panel.building_workspace_open() \
		or _right_panel.military_workspace_open()
	var list_wing_open := _right_panel.has_list_wing()
	var army_open := _right_panel.military_dossier_open() and \
		String(_military_dossier_context.get("kind", "")) in ["army", "field"]
	var top_bar_height := _top_bar.size.y if _top_bar != null and _top_bar.size.y > 0.0 \
		else PlayerTopBar.BAR_HEIGHT
	if bool(profile.get("hierarchical", false)):
		_right_panel.set_compact_detail_mode(true)
		_right_panel.set_list_wing_enabled(false)
		var margin := 10.0
		var sheet_w := mobile_landscape_sheet_width(
			viewport_width, detail_open, family_open, building_open, army_open, margin)
		_right_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
		_right_panel.offset_left = -sheet_w - margin
		_right_panel.offset_right = -margin
		_right_panel.offset_top = top_bar_height + UITokens.SPACE_SM
		_right_panel.offset_bottom = -margin
		_right_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_right_panel.grow_vertical = Control.GROW_DIRECTION_END
		_right_panel.custom_minimum_size.x = sheet_w
		UIAnimation.refresh_rest_position(_right_panel)
		_layout_cell_board()
		_layout_country_action_bar()
		return
	var layout := inspector_layout_for_width(
		viewport_width, detail_open, family_open, list_wing_open, building_open)
	# 部队指挥常驻地图旁；单页不携带地块目录，也不占用整幅地图。
	if army_open:
		layout["panel_width"] = minf(520.0, viewport_width - UITokens.ARCHIVE_EDGE_INSET * 2.0)
		layout["compact"] = true
	var compact := bool(layout.get("compact", false))
	var wing_allowed := bool(layout.get("wing_allowed", false))
	_right_panel.set_compact_detail_mode(compact)
	_right_panel.set_list_wing_enabled(wing_allowed and not army_open)
	var panel_width := float(layout.get("panel_width", RIGHT_PANEL_WIDTH))
	panel_width = resolve_panel_content_width(
		viewport_width, panel_width, panel_content_min_width(_right_panel))
	_right_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_right_panel.offset_left = -panel_width - UITokens.ARCHIVE_EDGE_INSET
	var full_height_touch := touch_layout_enabled() and (detail_open or family_open)
	_right_panel.offset_top = 8.0 if full_height_touch else (top_bar_height + UITokens.SPACE_MD)
	_right_panel.offset_right = -UITokens.ARCHIVE_EDGE_INSET
	_right_panel.offset_bottom = -8.0 if full_height_touch else -UITokens.ARCHIVE_EDGE_INSET
	_right_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_right_panel.grow_vertical = Control.GROW_DIRECTION_END
	_right_panel.custom_minimum_size.x = panel_width
	# [panel-diag 2026-11-02] 真机上右侧面板内容被屏幕右缘切掉。这一行把
	# 视口/根节点/父层/面板的坐标系一次性打出来，直接判断是"锚点算错"还是
	# "父层尺寸是物理像素而面板是逻辑像素"。
	if detail_open and not _panel_diag_printed:
		_panel_diag_printed = true
		var root := _viewport.get_tree().root
		var ui_root := _ui_root as Control
		var panel_layer := _right_panel.get_parent() as Control
		print("[panel-diag] viewport=%s root=%s ui_root=%s layer=%s panel_pos=%s panel_size=%s panel_min=%s panel_width=%.1f inset=%.1f"
			% [
				str(_viewport.get_visible_rect().size),
				str(root.size if root != null else Vector2.ZERO),
				str(ui_root.size if ui_root != null else Vector2.ZERO),
				str(panel_layer.size if panel_layer != null else Vector2.ZERO),
				str(_right_panel.global_position), str(_right_panel.size),
				str(_right_panel.get_combined_minimum_size()), panel_width,
				UITokens.ARCHIVE_EDGE_INSET])
		# 面板自身尺寸是对的（右缘 = viewport - inset），所以溢出的必然是某个子控件。
		# 把两层子节点的 rect 打出来，直接定位谁比面板宽。
		_panel_right_limit = _right_panel.global_position.x + _right_panel.size.x
		_dump_panel_children(_right_panel, 0)
	# 关键一步：UIAnimation.fade_slide_in/out 会把"第一次调用时的 control.position"
	# 永久缓存成 rest position。如果不在这里主动刷新，等玩家第一次点开地块面板时，
	# fade_slide_in 可能会缓存到一个还没被上面这套 offset 结算过的旧/零值，
	# 之后每次开合面板都会被带回那个错误坐标——这正是"详情框缩在左上角"的成因。
	UIAnimation.refresh_rest_position(_right_panel)
	_layout_cell_board()
	_layout_country_action_bar()


## 右栏"内容最小宽度"：量之前先把本函数上一轮写进 custom_minimum_size 的宽度清零。
## get_combined_minimum_size() 会把 custom_minimum_size 本身算进结果，直接读它就会
## 把上一帧为详情撑开的宽面板当成"内容最小宽度"再写回去——面板只增不减，详情关闭后
## 再也回不到 460px。清零后重新取最小值，得到的才是子节点真正需要的宽度。
static func panel_content_min_width(panel: Control) -> float:
	if panel == null:
		return 0.0
	panel.custom_minimum_size.x = 0.0
	return panel.get_combined_minimum_size().x


## 内容比请求宽度更宽时按内容兜底，但上限压在视口 55%（至少 RIGHT_PANEL_WIDTH），
## 避免宽面板把地图挤没。请求宽度已经够宽时原样返回，保证关闭详情能回到窄档。
static func resolve_panel_content_width(viewport_width: float,
		requested_width: float, content_min_width: float) -> float:
	if content_min_width <= requested_width:
		return requested_width
	return minf(content_min_width,
		maxf(viewport_width * 0.55, RIGHT_PANEL_WIDTH))


static func mobile_landscape_sheet_width(viewport_width: float, detail_open: bool,
		family_open: bool = false, building_open: bool = false,
		army_open: bool = false, margin: float = 10.0) -> float:
	if not is_finite(viewport_width) or viewport_width <= 0.0:
		return RIGHT_PANEL_WIDTH
	var safe_margin := clampf(margin, 0.0, viewport_width * 0.25)
	var max_w := maxf(viewport_width - safe_margin * 2.0, 280.0)
	if army_open:
		return minf(520.0, max_w)
	if building_open:
		if viewport_width < ViewportProfileScript.WIDTH_NARROW_MAX:
			return minf(maxf(RIGHT_PANEL_WIDTH, viewport_width * 0.78), max_w)
		var target := clampf(viewport_width * 0.52,
			MOBILE_BUILDING_PANEL_MIN_WIDTH, MOBILE_BUILDING_PANEL_MAX_WIDTH)
		var map_cap := maxf(RIGHT_PANEL_WIDTH, max_w - MAP_REMAINING_MIN_WIDTH)
		return minf(minf(target, map_cap), max_w)
	if detail_open or family_open:
		if viewport_width < ViewportProfileScript.WIDTH_NARROW_MAX:
			return max_w
		return minf(max_w, clampf(viewport_width * 0.62, 620.0, MOBILE_DETAIL_PANEL_MAX_WIDTH))
	if viewport_width < ViewportProfileScript.WIDTH_NARROW_MAX:
		return clampf(viewport_width * 0.72, 300.0, minf(RIGHT_PANEL_WIDTH, max_w))
	return minf(RIGHT_PANEL_WIDTH, max_w)


static func inspector_layout_for_width(viewport_width: float,
		detail_open: bool, family_open: bool = false,
		list_wing_open: bool = false, building_open: bool = false) -> Dictionary:
	var available_width := maxf(viewport_width - UITokens.ARCHIVE_EDGE_INSET * 2.0, 1.0)
	if detail_open and family_open:
		# 地块栏的 460 已含外框与分栏间距；窄窗先让地图，再压缩家族正文。
		var family_width := clampf(available_width - RIGHT_PANEL_WIDTH \
			- MAP_REMAINING_MIN_WIDTH, FAMILY_DETAIL_MIN_WIDTH, FAMILY_DETAIL_MAX_WIDTH)
		family_width = minf(family_width, maxf(available_width - RIGHT_PANEL_WIDTH, 1.0))
		var panel_width := RIGHT_PANEL_WIDTH + family_width
		return {
			"compact": false,
			"panel_width": panel_width,
			"detail_width": family_width,
			"list_wing_width": 0.0,
			"map_width": maxf(available_width - panel_width, 0.0),
		}
	var compact := viewport_width < DETAIL_LAYOUT_BREAKPOINT \
		or (TouchUI.is_touch() and TouchUI.is_short_viewport())
	var wing_allowed := viewport_width >= DETAIL_LAYOUT_BREAKPOINT
	var panel_width := RIGHT_PANEL_WIDTH
	var list_wing_width := 0.0
	if detail_open:
		if compact:
			panel_width = available_width
		elif building_open:
			panel_width = clampf(viewport_width * 0.525,
				BUILDING_PANEL_MIN_WIDTH, BUILDING_PANEL_MAX_WIDTH)
			panel_width = minf(panel_width,
				maxf(RIGHT_PANEL_WIDTH,
					available_width - MAP_REMAINING_MIN_WIDTH))
		else:
			panel_width = minf(DETAIL_PANEL_MAX_WIDTH,
				maxf(DETAIL_PANEL_MIN_WIDTH, viewport_width * 0.62))
			panel_width = minf(panel_width,
				maxf(RIGHT_PANEL_WIDTH,
					available_width - MAP_REMAINING_MIN_WIDTH))
	elif list_wing_open and wing_allowed:
		panel_width = minf(LIST_WING_PANEL_MAX_WIDTH,
			maxf(LIST_WING_PANEL_MIN_WIDTH, viewport_width * 0.46))
		panel_width = minf(panel_width,
			maxf(RIGHT_PANEL_WIDTH,
				available_width - MAP_REMAINING_MIN_WIDTH))
		list_wing_width = maxf(panel_width - RIGHT_PANEL_WIDTH, 0.0)
	return {
		"compact": compact,
		"wing_allowed": wing_allowed,
		"panel_width": panel_width,
		"detail_width": maxf(panel_width - RIGHT_PANEL_WIDTH, 0.0) \
			if detail_open and not compact else panel_width if detail_open else 0.0,
		"list_wing_width": list_wing_width,
		"map_width": 0.0 if compact and detail_open \
			else maxf(available_width - panel_width, 0.0),
	}


func bind_portrait_sheet_signals(panel: Control) -> void:
	if panel == null:
		return
	panel.portrait_sheet_drag_delta.connect(handle_portrait_sheet_drag_delta)
	panel.portrait_sheet_drag_finished.connect(handle_portrait_sheet_drag_finished)
	panel.portrait_sheet_detent_toggled.connect(handle_portrait_sheet_toggle)


func handle_portrait_sheet_drag_delta(dy: float) -> void:
	if not PortraitLayoutScript.is_portrait_host(_host_size()):
		return
	_portrait.sheet().apply_drag_delta(dy, _host_size().y, _portrait._sheet_top_clearance(self))
	_layout_right_panel()
	_layout_overlay_legend()
	_layout_country_action_bar()


func handle_portrait_sheet_drag_finished(total_dy: float) -> void:
	if not PortraitLayoutScript.is_portrait_host(_host_size()):
		return
	_portrait.sheet().finish_drag(total_dy, _host_size().y)
	_layout_right_panel()
	_layout_overlay_legend()
	_layout_country_action_bar()


func handle_portrait_sheet_toggle() -> void:
	if not PortraitLayoutScript.is_portrait_host(_host_size()):
		return
	_portrait.sheet().toggle_expand()
	_layout_right_panel()
	_layout_overlay_legend()
	_layout_country_action_bar()


func can_collapse_portrait_sheet() -> bool:
	return _portrait.can_collapse_sheet(self)


func collapse_portrait_sheet() -> bool:
	return _portrait.collapse_sheet(self)


func reset_portrait_sheet() -> void:
	_portrait.reset_sheet(self)


func _log_ui_layout_diagnostics(tag: String) -> void:
	var vp_rect := _viewport.get_visible_rect()
	var win := _window
	var win_size := win.size if win != null else Vector2i.ZERO
	var scale_factor := win.content_scale_factor if win != null else -1.0
	var scale_mode := win.content_scale_mode if win != null else -1
	var top_bar_rect := _top_bar.get_rect() if _top_bar != null else Rect2()
	var right_panel_rect := _right_panel.get_rect() if _right_panel != null else Rect2()
	var country_bar_rect := _country_action_bar.get_rect() if _country_action_bar != null else Rect2()
	var device_pixel_ratio := -1.0
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var js_result = JavaScriptBridge.eval("window.devicePixelRatio", true)
		if js_result != null:
			device_pixel_ratio = float(js_result)
	print(("[ui-layout-diag/%s] is_web=%s viewport_visible_rect=%s window_size=%s " +
		"content_scale_factor=%.3f content_scale_mode=%d device_pixel_ratio=%.3f " +
		"top_bar_rect=%s right_panel_rect=%s country_action_bar_rect=%s") % [
		tag, OS.has_feature("web"), vp_rect, win_size, scale_factor, scale_mode,
		device_pixel_ratio, top_bar_rect, right_panel_rect, country_bar_rect,
	])
