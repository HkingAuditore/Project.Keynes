extends RefCounted

## 地块悬停卡的军事摘要行：无军事活动时完全隐藏，不改变默认 CARD_SIZE。

const ROW_HEIGHT := 24.0


static func apply(body: VBoxContainer, military: Dictionary) -> float:
	if body == null:
		return 0.0
	var row := body.get_node_or_null("MilitaryRow") as HBoxContainer
	var text := String(military.get("text", ""))
	if text.is_empty():
		if row != null:
			row.visible = false
		return 0.0
	if row == null:
		row = UIControlParts.h_box_container()
		row.name = "MilitaryRow"
		row.custom_minimum_size = Vector2(0, ROW_HEIGHT)
		row.add_theme_constant_override("separation", 5)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon := IconBadge.new()
		icon.name = "Icon"
		icon.custom_minimum_size = Vector2(18, 18)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(icon)
		var label := UIControlParts.label()
		label.name = "Text"
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.add_theme_font_size_override("font_size", 13)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(label)
		body.add_child(row)
	var tone := String(military.get("tone", "normal"))
	var color := UITokens.DOSSIER_OXBLOOD if tone == "risk" else (
		UITokens.DOSSIER_BRASS if tone == "warn" else UITokens.DOSSIER_INK)
	(row.get_node("Icon") as IconBadge).set_semantic(
		StringName(military.get("icon", &"military.banner")), color)
	var text_label := row.get_node("Text") as Label
	text_label.text = text
	text_label.add_theme_color_override("font_color", color)
	row.visible = true
	return ROW_HEIGHT + 2.0
