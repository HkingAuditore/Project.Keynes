extends RefCounted

## Mobile Master -> Detail drill-down helper for DiplomacyWorkspace.
## On wide desktop screens, CountriesGrid and WarsGrid show list and detail
## side by side. On mobile/narrow viewports, Countries and Wars show the list
## first and drill into a full-width detail card with a back bar when a row is tapped.

const ViewportProfile = preload("res://scripts/ui/viewport_profile.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const DRILL_BREAKPOINT := 720.0


class DrillState extends RefCounted:
	var country_detail_open := false
	var war_detail_open := false
	var country_back_bar: HBoxContainer
	var war_back_bar: HBoxContainer


static func is_drill_mode(host) -> bool:
	if host == null:
		return false
	var width: float = host.size.x
	if width <= 0.0 and host.is_inside_tree():
		width = ViewportProfile.safe_size_for(host).x
	if width > 0.0 and width < DRILL_BREAKPOINT:
		return true
	return ViewportProfile.is_mobile_hierarchical(host)


static func setup(host, state: DrillState) -> void:
	if host == null or state == null:
		return
	var countries_grid := host.get_node_or_null("%CountriesGrid") as GridContainer
	if countries_grid != null and countries_grid.get_child_count() >= 2 and state.country_back_bar == null:
		var sheet_card := countries_grid.get_child(1)
		var sheet_col := sheet_card.get_child(0) if sheet_card.get_child_count() > 0 else null
		if sheet_col is VBoxContainer:
			state.country_back_bar = _build_back_bar("返回国家名录", func() -> void:
				state.country_detail_open = false
				apply(host, state))
			sheet_col.add_child(state.country_back_bar)
			sheet_col.move_child(state.country_back_bar, 0)
	var wars_grid := host.get_node_or_null("%WarsGrid") as GridContainer
	if wars_grid != null and wars_grid.get_child_count() >= 2 and state.war_back_bar == null:
		var war_sheet := wars_grid.get_child(1)
		var war_col := war_sheet.get_child(0) if war_sheet.get_child_count() > 0 else null
		if war_col is VBoxContainer:
			state.war_back_bar = _build_back_bar("返回战事列表", func() -> void:
				state.war_detail_open = false
				apply(host, state))
			war_col.add_child(state.war_back_bar)
			war_col.move_child(state.war_back_bar, 0)
	for entry in host._log_rows:
		if entry is Label:
			var lbl := entry as Label
			lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			lbl.clip_text = false


static func _build_back_bar(label_text: String, on_back: Callable) -> HBoxContainer:
	var bar := UIControlParts.h_box_container()
	bar.visible = false
	bar.add_theme_constant_override("separation", 8)
	var btn := UIControlParts.button()
	btn.text = "← %s" % label_text
	btn.theme_type_variation = &"PKHUDButton"
	btn.custom_minimum_size = Vector2(128.0, maxf(36.0, TouchUI.min_units()))
	btn.pressed.connect(on_back)
	bar.add_child(btn)
	return bar


static func open_country_detail(host, state: DrillState) -> void:
	if state == null:
		return
	if is_drill_mode(host):
		state.country_detail_open = true
		apply(host, state)


static func open_war_detail(host, state: DrillState) -> void:
	if state == null:
		return
	if is_drill_mode(host):
		state.war_detail_open = true
		apply(host, state)


static func on_chapter_changed(host, state: DrillState) -> void:
	if state == null:
		return
	state.country_detail_open = false
	state.war_detail_open = false
	apply(host, state)


static func has_subview(host, state: DrillState) -> bool:
	if host == null or state == null or not is_drill_mode(host):
		return false
	if host._chapter == "countries" and state.country_detail_open:
		return true
	if host._chapter == "wars" and state.war_detail_open:
		return true
	return false


static func pop_subview(host, state: DrillState) -> bool:
	if not has_subview(host, state):
		return false
	if host._chapter == "countries":
		state.country_detail_open = false
	elif host._chapter == "wars":
		state.war_detail_open = false
	apply(host, state)
	return true


static func apply(host, state: DrillState) -> void:
	if host == null or state == null:
		return
	var drill := is_drill_mode(host)
	var tight := drill or TouchUI.is_touch()
	var countries_grid := host.get_node_or_null("%CountriesGrid") as GridContainer
	if countries_grid != null:
		countries_grid.add_theme_constant_override(&"h_separation", 8 if tight else 24)
	if countries_grid != null and countries_grid.get_child_count() >= 2:
		var roster := countries_grid.get_child(0) as Control
		var sheet := countries_grid.get_child(1) as Control
		roster.visible = not drill or not state.country_detail_open
		sheet.visible = not drill or state.country_detail_open
		if state.country_back_bar != null:
			state.country_back_bar.visible = drill and state.country_detail_open
	var wars_grid := host.get_node_or_null("%WarsGrid") as GridContainer
	if wars_grid != null:
		wars_grid.add_theme_constant_override(&"h_separation", 8 if tight else 24)
	if wars_grid != null and wars_grid.get_child_count() >= 2:
		var war_list := wars_grid.get_child(0) as Control
		var war_sheet := wars_grid.get_child(1) as Control
		war_list.visible = not drill or not state.war_detail_open
		war_sheet.visible = not drill or state.war_detail_open
		if state.war_back_bar != null:
			state.war_back_bar.visible = drill and state.war_detail_open
