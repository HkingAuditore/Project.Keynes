extends RefCounted


static func setup(panel) -> void:
	for definition in panel.SECTION_DEFINITIONS:
		var section_id := String(definition.id)
		var node_name := section_id.capitalize()
		var desktop := panel._nav_column.get_node_or_null(node_name) as Button
		var mobile := panel._mobile_nav.get_node_or_null(
			"Buttons/%s" % node_name) as Button
		if desktop == null or mobile == null:
			continue
		var available := bool(definition.available)
		desktop.focus_mode = Control.FOCUS_NONE
		var nav_icon_key: StringName = definition.get("hud_icon", definition.icon)
		var icon := desktop.get_node("Row/Icon") as TextureRect
		icon.texture = IconCatalog.texture_for_key(nav_icon_key)
		var caption := desktop.get_node("Row/Caption") as Label
		caption.text = String(definition.label)
		mobile.focus_mode = Control.FOCUS_NONE
		mobile.icon = IconCatalog.texture_for_key(nav_icon_key)
		mobile.add_theme_constant_override("icon_max_width", 22)
		if available:
			desktop.pressed.connect(panel._request_section.bind(section_id))
			mobile.pressed.connect(panel._request_section.bind(section_id))
		panel._nav_buttons[section_id] = desktop
		panel._mobile_nav_buttons[section_id] = mobile
	refresh(panel)


## The military tabs replace the section heading: the rail already names it.
static func place_military_tabs(panel) -> void:
	var workspace = panel._military_workspace
	var row: Control = panel._header_panel.get_node("HeaderRow")
	var hosted: bool = panel._section_id == "military" and panel._header_panel.visible
	for part in ["HeaderDivider", "SectionIcon", "SectionBlock"]:
		row.get_node(part).visible = not hosted
	var bar: Control = workspace.header_bar()
	if bar == null:
		return
	if not hosted:
		workspace.take_header_back()
	elif bar.get_parent() != row:
		bar.reparent(row, false)
		row.move_child(bar, row.get_node("CountryBlock").get_index() + 1)


static func refresh(panel) -> void:
	for definition in panel.SECTION_DEFINITIONS:
		var section := String(definition.id)
		var desktop := panel._nav_buttons.get(section) as Button
		var mobile := panel._mobile_nav_buttons.get(section) as Button
		if desktop == null or mobile == null:
			continue
		var disabled: bool = panel.section_locks.has(section) or not definition.available
		var active: bool = section == panel._section_id and not disabled
		for button: Button in [desktop, mobile]:
			button.disabled = disabled
			button.button_pressed = active
			button.tooltip_text = panel.section_locks.get(section, definition.subtitle)
		var caption := desktop.get_node("Row/Caption") as Label
		var ink := Color("#8a7a62") if disabled else Color("#3a2414")
		caption.add_theme_color_override("font_color", Color("#fff0c8") if active else ink)
		var icon := desktop.get_node("Row/Icon") as TextureRect
		var tint := Color(0.76, 0.72, 0.64, 0.48) if disabled else Color.WHITE
		icon.modulate = Color(1.08, 1.05, 0.98, 1.0) if active else tint


static func apply_rail_density(panel, compact_rail: bool) -> void:
	if panel._nav_rail == null or panel._nav_column == null:
		return
	panel._nav_rail.custom_minimum_size.x = 132.0 if compact_rail else 196.0
	var brand := panel._nav_column.get_node_or_null("Brand") as Control
	var rule := panel._nav_column.get_node_or_null("BrandRule") as Control
	if brand != null:
		brand.visible = not compact_rail
	if rule != null:
		rule.visible = not compact_rail
	for button in panel._nav_buttons.values():
		var btn := button as Button
		if btn == null:
			continue
		btn.custom_minimum_size.y = 50.0 if compact_rail else 52.0
		var row := btn.get_node_or_null("Row") as Control
		if row != null:
			row.offset_left = 14.0 if compact_rail else 28.0
			row.offset_right = -10.0 if compact_rail else -18.0
	var rail_close := panel.get_node_or_null("%RailClose") as Control
	if rail_close != null:
		rail_close.visible = compact_rail


static func bind_workspace_routes(panel, close_button: Button) -> void:
	IconButton.apply(close_button, &"action.close", IconButton.SMALL, "关闭国家事务")
	close_button.pressed.connect(panel.close_from_player)
	var compact_close := panel.get_node("%CompactClose") as Button
	IconButton.apply(compact_close, &"action.close", IconButton.SMALL, "关闭国家事务")
	compact_close.pressed.connect(panel.close_from_player)
	UIAnimation.bind_tactile_button(compact_close)
	for dock_path in ["%DockMapButton", "%DesktopDockMapButton"]:
		var dock_btn := panel.get_node_or_null(dock_path) as Button
		if dock_btn != null:
			dock_btn.pressed.connect(panel.dock_from_player)
			UIAnimation.bind_tactile_button(dock_btn)
	for restore_path in ["%RestoreFullButton", "%DesktopRestoreFullButton"]:
		var restore_btn := panel.get_node_or_null(restore_path) as Button
		if restore_btn != null:
			restore_btn.pressed.connect(panel.undock_from_player)
			UIAnimation.bind_tactile_button(restore_btn)
	var rail_close := panel.get_node_or_null("%RailClose") as Button
	if rail_close != null:
		IconButton.apply_with_text(rail_close, &"action.close", "返回", IconButton.SMALL, "返回地图")
		rail_close.add_theme_color_override("font_color", Color("#3a2414"))
		rail_close.add_theme_color_override("font_hover_color", Color("#3a2414"))
		rail_close.add_theme_color_override("font_pressed_color", Color("#fff0c8"))
		rail_close.pressed.connect(panel.close_from_player)
		UIAnimation.bind_tactile_button(rail_close)
	if not panel._mobile_nav.resized.is_connected(panel._sync_mobile_nav_width):
		panel._mobile_nav.resized.connect(panel._sync_mobile_nav_width)
	panel._economy_dossier.locate_cell_requested.connect(func(cell): panel.locate_cell_requested.emit(cell))
	if panel._economy_dossier.has_signal("target_cells_requested"):
		panel._economy_dossier.target_cells_requested.connect(func(cells: PackedInt32Array) -> void:
			panel.target_cells_requested.emit(cells))
	if panel._economy_dossier.has_signal("district_hover_focus_changed"):
		panel._economy_dossier.district_hover_focus_changed.connect(func(did: int) -> void:
			panel.district_hover_focus_changed.emit(did))
	if panel._economy_dossier.has_signal("chapter_changed"):
		panel._economy_dossier.chapter_changed.connect(func(_ch: String) -> void:
			panel._sync_docked_chrome()
			panel.spatial_context_changed.emit())
	panel._technology_return.bind_panel(panel)
	if panel._technology_workspace.has_signal("target_cells_requested"):
		panel._technology_workspace.connect("target_cells_requested", func(cells: PackedInt32Array) -> void:
			panel.target_cells_requested.emit(cells))
	if panel._economy_dossier.has_signal("open_district_tax_requested"):
		panel._economy_dossier.open_district_tax_requested.connect(func(did: int) -> void:
			panel.focus_economy_district_tax(did))
	if panel._economy_dossier.has_signal("inspect_district_requested"):
		panel._economy_dossier.inspect_district_requested.connect(func(did: int) -> void:
			panel.section_selected.emit("politics")
			panel.focus_politics_chapter("districts", did))
