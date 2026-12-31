extends RefCounted

## Portrait-specific HUD geometry & bottom-sheet orchestration for GameHudLayout.
## In landscape viewports every entry is bypassed so desktop/landscape mobile
## layouts stay bit-for-bit identical.

const ViewportProfileScript = preload("res://scripts/ui/viewport_profile.gd")
const GameSettingsServiceScript = preload("res://scripts/game/game_settings_service.gd")
const PortraitBottomSheet = preload("res://scripts/ui/components/mobile/portrait_bottom_sheet.gd")
const HudAlertStripScript = preload("res://scripts/ui/components/hud_alert_strip.gd")

var _sheet := PortraitBottomSheet.new()
var _was_detail_open := false
var _detent_before_detail := PortraitBottomSheet.DETENT_HALF


static func is_portrait_host(host_size: Vector2) -> bool:
	return ViewportProfileScript.is_portrait_size(host_size)


func sheet() -> PortraitBottomSheet:
	return _sheet


static func _default_detent(layout = null) -> StringName:
	var pref = null
	if layout != null and layout._settings != null and layout._settings.has_method("values"):
		pref = (layout._settings.call("values") as Dictionary).get("portrait_panel_default", "split")
	return GameSettingsServiceScript.inspector_panel_default_detent(pref)


func reset_sheet(layout) -> void:
	var target := _default_detent(layout)
	_sheet.set_detent(target)
	_was_detail_open = false
	_detent_before_detail = target
	if layout != null and layout._right_panel != null \
			and layout._right_panel.has_method("sync_portrait_sheet_handle"):
		layout._right_panel.call("sync_portrait_sheet_handle",
			is_portrait_host(layout._host_size()), _sheet.detent())


func top_bar_height(layout) -> float:
	if layout._top_bar != null:
		if layout._top_bar.has_method("bar_height"):
			return maxf(float(layout._top_bar.bar_height()), PlayerTopBar.BAR_HEIGHT)
		if layout._top_bar.size.y > 0.0:
			return layout._top_bar.size.y
	return PlayerTopBar.BAR_HEIGHT


func _sheet_top_clearance(layout) -> float:
	var top_h := top_bar_height(layout)
	var panel = layout._right_panel
	if panel != null and panel.has_method("build_dock_portrait_top_reserve"):
		top_h += float(panel.call("build_dock_portrait_top_reserve"))
	return top_h


func _sheet_bottom_margin(layout) -> float:
	if _sheet.detent() == PortraitBottomSheet.DETENT_FULL:
		return 4.0
	if layout._country_action_bar != null:
		return float(CountryActionBar.PORTRAIT_BAR_HEIGHT) + 8.0
	return 8.0


func can_collapse_sheet(layout) -> bool:
	return layout != null and is_portrait_host(layout._host_size()) \
		and layout._right_panel != null and layout._right_panel.visible \
		and _sheet.detent() == PortraitBottomSheet.DETENT_FULL


func collapse_sheet(layout) -> bool:
	if not can_collapse_sheet(layout):
		return false
	_sheet.set_detent(PortraitBottomSheet.DETENT_HALF)
	layout._layout_right_panel()
	layout._layout_overlay_legend()
	layout._layout_country_action_bar()
	return true


func base_ui_safe_area(layout) -> Rect2:
	var host_size: Vector2 = layout._host_size()
	var top_h := top_bar_height(layout) + 4.0
	var bottom_reserved := 0.0
	if layout._right_panel != null and layout._right_panel.visible:
		var rect := _sheet.current_rect(host_size, _sheet_top_clearance(layout),
			4.0, _sheet_bottom_margin(layout))
		bottom_reserved = maxf(bottom_reserved, host_size.y - rect.position.y + UITokens.SPACE_SM)
	elif layout._country_action_bar != null and layout._country_action_bar.visible:
		bottom_reserved = maxf(bottom_reserved,
			float(CountryActionBar.PORTRAIT_BAR_HEIGHT) + UITokens.SPACE_SM)
	return Rect2(
		Vector2(UITokens.SPACE_SM, top_h),
		Vector2(
			maxf(host_size.x - UITokens.SPACE_SM * 2.0, 1.0),
			maxf(host_size.y - top_h - bottom_reserved, 1.0)
		)
	)


func apply_map_safe_area_overlays(layout, safe: Rect2) -> Rect2:
	var host_size: Vector2 = layout._host_size()
	var origin: Vector2 = layout._ui_origin()
	var bottom_cut := safe.end.y
	if layout._country_panel != null and layout._country_panel.visible \
			and (layout._country_panel.is_docked() \
				or (layout._country_panel.has_method("is_portrait_half_sheet") \
					and bool(layout._country_panel.call("is_portrait_half_sheet")))):
		var dock_top := origin.y + host_size.y * 0.50 - UITokens.SPACE_SM
		bottom_cut = minf(bottom_cut, dock_top)
	if layout._peace_window != null and layout._peace_window.visible:
		var peace_rect: Rect2 = layout._peace_window.get_global_rect()
		if peace_rect.size.y > 0.0 and peace_rect.position.y > origin.y + host_size.y * 0.25:
			bottom_cut = minf(bottom_cut, peace_rect.position.y - UITokens.SPACE_SM)
	if layout._colonization_panel != null and layout._colonization_panel.visible:
		var col_rect: Rect2 = layout._colonization_panel.get_global_rect()
		if col_rect.size.y > 0.0 and col_rect.position.y > origin.y + host_size.y * 0.25:
			bottom_cut = minf(bottom_cut, col_rect.position.y - UITokens.SPACE_SM)
	safe.size.y = maxf(1.0, bottom_cut - safe.position.y)
	return safe


func layout_right_panel(layout) -> void:
	var panel: InspectorPanel = layout._right_panel
	if panel == null:
		return
	var host_sz: Vector2 = layout._host_size()
	var top_clearance := _sheet_top_clearance(layout)
	var detail_open := panel.detail_open()
	var family_open := panel.family_workspace_open()
	var detail_now := detail_open or family_open
	if detail_now and not _was_detail_open:
		_detent_before_detail = _sheet.detent()
		# 竖屏详情/工作台默认保持半屏，仅在用户收起至 peek 条时自动抬回半屏。
		if _sheet.detent() == PortraitBottomSheet.DETENT_PEEK:
			_sheet.set_detent(PortraitBottomSheet.DETENT_HALF)
	elif not detail_now and _was_detail_open:
		if _detent_before_detail == PortraitBottomSheet.DETENT_PEEK:
			_sheet.set_detent(_detent_before_detail)
	_was_detail_open = detail_now
	var rect := _sheet.current_rect(host_sz, top_clearance, 4.0, _sheet_bottom_margin(layout))
	panel.set_compact_detail_mode(true)
	panel.set_list_wing_enabled(false)
	panel.custom_minimum_size.x = 0.0
	panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	panel.offset_left = rect.position.x
	panel.offset_right = -(host_sz.x - rect.end.x)
	panel.offset_top = -(host_sz.y - rect.position.y)
	panel.offset_bottom = -(host_sz.y - rect.end.y)
	panel.grow_horizontal = Control.GROW_DIRECTION_END
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	if panel.has_method("sync_portrait_sheet_handle"):
		panel.call("sync_portrait_sheet_handle", true, _sheet.detent())
	UIAnimation.refresh_rest_position(panel)
	layout._layout_cell_board()
	layout._layout_country_action_bar()


func layout_overlay_legend(layout) -> void:
	var legend: OverlayLegend = layout._map_overlay_legend
	if legend == null:
		return
	var host_sz: Vector2 = layout._host_size()
	var full_sheet: bool = layout._right_panel != null and bool(layout._right_panel.visible) \
		and _sheet.detent() == PortraitBottomSheet.DETENT_FULL
	legend.modulate.a = 0.0 if full_sheet else 1.0
	legend.mouse_filter = Control.MOUSE_FILTER_IGNORE if full_sheet else Control.MOUSE_FILTER_PASS
	var legend_w: float = minf(float(layout.OVERLAY_LEGEND_WIDTH), maxf(168.0, host_sz.x * 0.46))
	var bottom_offset := float(CountryActionBar.PORTRAIT_BAR_HEIGHT) + UITokens.SPACE_MD
	if layout._right_panel != null and layout._right_panel.visible:
		var rect := _sheet.current_rect(host_sz, _sheet_top_clearance(layout),
			4.0, _sheet_bottom_margin(layout))
		bottom_offset = maxf(bottom_offset, host_sz.y - rect.position.y + UITokens.SPACE_SM)
	elif layout._country_panel != null and layout._country_panel.visible \
			and (layout._country_panel.is_docked() \
				or (layout._country_panel.has_method("is_portrait_half_sheet") \
					and bool(layout._country_panel.call("is_portrait_half_sheet")))):
		bottom_offset = maxf(bottom_offset, host_sz.y * 0.50 + UITokens.SPACE_SM)
	legend.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	legend.offset_right = -UITokens.SPACE_SM
	legend.offset_left = -(UITokens.SPACE_SM + legend_w)
	legend.offset_bottom = -bottom_offset
	legend.offset_top = legend.offset_bottom


func layout_alert_strip(layout) -> void:
	var strip: Control = layout._alert_strip
	if strip == null:
		return
	var top_h := top_bar_height(layout)
	var obstructed: bool = (layout._colonization_panel != null and layout._colonization_panel.visible) \
		or (layout._peace_window != null and bool(layout._peace_window.visible)) \
		or (layout._cell_board != null and layout._cell_board.visible) \
		or (layout._map_overlay_toolbar != null and layout._map_overlay_toolbar.is_submenu_open())
	strip.modulate.a = 0.0 if obstructed else 1.0
	strip.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED \
		if obstructed else Control.MOUSE_BEHAVIOR_INHERITED
	var left_x: float = (float(layout._map_overlay_toolbar.primary_safe_width()) \
		if layout._map_overlay_toolbar != null else 72.0) + UITokens.SPACE_XS
	var right_x: float = maxf(left_x + 120.0, float(layout._host_size().x) - UITokens.SPACE_MD)
	strip.set_anchors_preset(Control.PRESET_TOP_LEFT)
	strip.offset_left = left_x
	strip.offset_top = top_h + UITokens.SPACE_SM
	strip.offset_right = right_x
	strip.offset_bottom = strip.offset_top + HudAlertStripScript.STRIP_HEIGHT


func layout_military_map_toolbar(layout) -> void:
	var toolbar: Control = layout._military_map_toolbar
	if toolbar == null:
		return
	# In portrait, military layer toggles are consolidated into MapOverlayToolbar's drawer.
	toolbar.modulate.a = 0.0
	toolbar.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED


func layout_country_action_bar(layout) -> void:
	var bar: CountryActionBar = layout._country_action_bar
	if bar == null:
		return
	var host: Vector2 = layout._host_size()
	var viewport_width: float = host.x
	# 竖屏半屏或收起看地块时保持底栏国家入口常驻，一步直达科技/经济/军事/外交；
	# 仅在全屏抽屉态隐藏底栏给详情腾出最大空间。
	var full_sheet: bool = layout._right_panel != null and layout._right_panel.visible \
		and _sheet.detent() == PortraitBottomSheet.DETENT_FULL
	bar.visible = not full_sheet
	if bar.has_method("set_portrait_compact"):
		bar.set_portrait_compact(true)
	var compact := viewport_width < 460.0
	var bar_h := float(bar.bar_height())
	var bar_width := minf(360.0 if not compact else 320.0, viewport_width - 8.0)
	var side_margin := maxf((viewport_width - bar_width) * 0.5, 4.0)
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_left = side_margin
	bar.offset_right = -side_margin
	bar.offset_top = -bar_h - 4.0
	bar.offset_bottom = -4.0
	bar.set_compact(compact)
	layout._layout_research_toast()
