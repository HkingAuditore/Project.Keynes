extends Button

## 名录的一行：国色徽章、国名、轻量国情副标题（时代/人口/GDP）、至多两枚关系标记、好感。

const HEIGHT := 56.0

var row_id := 0
var _data := {}


func _init() -> void:
	custom_minimum_size = Vector2(0, HEIGHT)
	toggle_mode = true
	focus_mode = Control.FOCUS_ALL
	theme_type_variation = &"PKDossierRowButton"
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func set_row(data: Dictionary) -> void:
	row_id = int(data.id)
	tooltip_text = String(data.tooltip)
	if data.hash() == _data.hash():
		return
	_data = data
	queue_redraw()


func _draw() -> void:
	if _data.is_empty():
		return
	var tint: Color = _data.color
	var middle := size.y * 0.5
	if button_pressed:
		draw_rect(Rect2(0, 3, 4, size.y - 6), tint)
	# 圆形剪纸徽章，与宣战长卷同一种画法。
	var center := Vector2(26, middle)
	draw_circle(center + Vector2(1, 2), 15.5, Color(0.16, 0.11, 0.07, 0.2))
	draw_circle(center, 16.0, UITokens.DOSSIER_PAPER)
	draw_circle(center, 13.5, tint.darkened(0.28))
	var hand := UITokens.dossier_font("hand")
	var glyph := String(_data.name).substr(0, 1)
	var glyph_width := hand.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
	draw_string(hand, center + Vector2(-glyph_width * 0.5, 6), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(1, 0.97, 0.9))

	var bold := UITokens.dossier_font("sans_strong")
	var small := UITokens.dossier_font("sans_medium")
	var right := size.x - 10.0
	if bool(_data.has_opinion):
		var value := int(_data.opinion)
		var text := DiplomacyText.signed(value)
		var width := bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		draw_string(bold, Vector2(right - width, 24.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, ink(value))
	right -= 46.0
	for badge in (_data.badges as Array).slice(0, 2):
		right -= 24.0
		IconCatalog.draw_icon(self, StringName(badge.icon), Rect2(right, 8.0, 22, 22))

	draw_string(bold, Vector2(50, 24.0), String(_data.name), HORIZONTAL_ALIGNMENT_LEFT,
		maxf(20.0, right - 54.0), 16, UITokens.DOSSIER_INK)
	var subtitle := String(_data.get("subtitle", ""))
	if not subtitle.is_empty():
		draw_string(small, Vector2(50, 44.0), subtitle, HORIZONTAL_ALIGNMENT_LEFT,
			maxf(20.0, size.x - 62.0), 12, UITokens.DOSSIER_INK_MUTED)
	MilitaryPaperStyle.wobble_line(self, Vector2(8, size.y - 1), Vector2(size.x - 8, size.y - 1),
		UITokens.DOSSIER_RULE, 1.0, row_id & 1023)


static func ink(value: int) -> Color:
	if value >= 20:
		return UITokens.DOSSIER_VERDIGRIS
	return UITokens.DOSSIER_OXBLOOD if value <= -20 else UITokens.DOSSIER_INK_SOFT
