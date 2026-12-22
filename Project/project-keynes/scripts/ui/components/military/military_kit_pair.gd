extends HBoxContainer

## A muted key and its value on one line.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
var key: Label
var value: Label

func _init() -> void:
	add_theme_constant_override("separation", 8)
	key = Kit.new_label("", Kit.BODY, Kit.MUTED)
	key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value = Kit.new_label("", Kit.BODY, Kit.INK, "strong")
	add_child(key)
	add_child(value)

func show_pair(key_text: String, value_text: String, color := Kit.INK) -> void:
	key.text = key_text
	value.text = value_text
	value.add_theme_color_override("font_color", color)
