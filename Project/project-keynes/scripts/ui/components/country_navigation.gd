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
