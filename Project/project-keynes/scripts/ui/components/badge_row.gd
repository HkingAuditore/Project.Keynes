extends HFlowContainer
class_name BadgeRow

const BadgeLabelScene := preload("res://scenes/ui/badge_label.tscn")
const IconBadgeScene := preload("res://scenes/ui/icon_badge.tscn")

# Ellipsis trimming drops the text out of a Label's minimum size, so a badge in
# an HBoxContainer would otherwise shrink to its padding and render blank. The
# natural text width is reserved explicitly, capped so one long badge cannot push
# the row past its panel.
@export var max_badge_width := 132.0

var _items: Array[Control] = []


func set_badges(badges: Array) -> void:
	for child in get_children():
		child.queue_free()
	_items.clear()
	add_theme_constant_override("h_separation", 6)
	add_theme_constant_override("v_separation", 4)
	for item in badges:
		var data: Dictionary = item
		var icon_key := String(data.get("icon", "")).strip_edges()
		if icon_key.is_empty():
			var badge := BadgeLabelScene.instantiate() as Label
			add_child(badge)
			_apply_label_badge(badge, data)
			_items.append(badge)
		else:
			var chip := _create_icon_badge(data, StringName(icon_key))
			add_child(chip)
			_items.append(chip)


func update_badges(badges: Array) -> void:
	if badges.size() != _items.size():
		set_badges(badges)
		return
	for i in range(badges.size()):
		var data: Dictionary = badges[i]
		var icon_key := String(data.get("icon", "")).strip_edges()
		var item := _items[i]
		if icon_key.is_empty() and item is Label:
			_apply_label_badge(item as Label, data)
		else:
			set_badges(badges)
			return


func _create_icon_badge(data: Dictionary, icon_key: StringName) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.tooltip_text = String(data.get("tooltip", "")).strip_edges()
	var accent: Color = data.get("accent", UITokens.ACCENT)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(UITokens.DOSSIER_PAPER, 0.92).lerp(accent, 0.08)
	style.border_color = Color(accent, 0.48)
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 6
	style.content_margin_right = 7
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	panel.add_theme_stylebox_override("panel", style)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 4)
	panel.add_child(row)

	var icon := IconBadgeScene.instantiate() as IconBadge
	icon.custom_minimum_size = Vector2(14.0, 14.0)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.set_semantic(icon_key, accent)
	row.add_child(icon)

	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.text = String(data.get("text", "—"))
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", accent.lerp(UITokens.ARCHIVE_INK, 0.42))
	var measured := lbl.get_theme_font("font").get_string_size(lbl.text,
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12).x
	lbl.custom_minimum_size.x = minf(measured, max_badge_width - 20.0)
	row.add_child(lbl)
	return panel


func _apply_label_badge(badge: Label, data: Dictionary) -> void:
	badge.text = String(data.get("text", "—"))
	var measured := badge.get_theme_font("font").get_string_size(badge.text,
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, badge.get_theme_font_size("font_size")).x
	var paper := badge.get_theme_stylebox("normal")
	badge.custom_minimum_size.x = minf(measured, max_badge_width) \
		+ paper.content_margin_left + paper.content_margin_right
	var accent: Color = data.get("accent", UITokens.ACCENT)
	badge.add_theme_color_override("font_color", accent.lerp(UITokens.ARCHIVE_INK, 0.38))
	badge.tooltip_text = String(data.get("tooltip", "")).strip_edges()
	badge.mouse_filter = Control.MOUSE_FILTER_PASS
