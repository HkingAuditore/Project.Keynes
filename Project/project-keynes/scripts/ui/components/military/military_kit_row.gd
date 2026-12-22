extends Button

## One selectable line: a name on the left, a coloured status on the right.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
var title: Label
var status: Label

func _init() -> void:
	custom_minimum_size.y = maxf(42.0, Kit.TouchUI.units(40.0))
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip_contents = true
	var line := UIControlParts.h_box_container()
	line.set_anchors_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 12
	line.offset_right = -8
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", 6)
	add_child(line)
	title = Kit.new_label("", Kit.BODY, Kit.INK, "strong")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(title)
	status = Kit.new_label("", Kit.NOTE, Kit.INK, "strong")
	line.add_child(status)
	mark(false)

func show_row(name_text: String, status_text: String, color: Color, on: bool, off := false) -> void:
	title.text = name_text
	title.tooltip_text = name_text
	title.add_theme_color_override("font_color", Kit.MUTED if off else Kit.INK)
	status.text = status_text
	status.add_theme_color_override("font_color", color)
	disabled = off
	mark(on)

func mark(on: bool) -> void:
	if has_meta("on") and get_meta("on") == on:
		return
	set_meta("on", on)
	var style := Kit.paper(Color(Kit.INK, 0.09) if on else Color(Kit.INK, 0.0), 3)
	var hover := Kit.paper(Color(Kit.INK, 0.09 if on else 0.045), 3)
	for paper in [style, hover]:
		paper.border_color = Kit.INK
		paper.border_width_left = 4 if on else 0
	for state in ["normal", "pressed", "disabled"]:
		add_theme_stylebox_override(state, style)
	for state in ["hover", "hover_pressed"]:
		add_theme_stylebox_override(state, hover)
