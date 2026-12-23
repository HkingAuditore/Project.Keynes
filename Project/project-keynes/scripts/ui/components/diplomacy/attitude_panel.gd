extends Control

## 对方态度：带刻度的好感条加影响最大的几项原因。点一下展开全部原因。

signal expanded_changed

const TOP := 3
const BAR_Y := 8.0
const BAR_H := 16.0
const ROW_H := 24.0

var expanded := false
var _data := {}


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func set_attitude(data: Dictionary) -> void:
	_data = data
	_resize()


func shown_factors() -> Array:
	var rows: Array = _data.get("factors", [])
	return rows if expanded else rows.slice(0, TOP)


func toggle() -> void:
	if (_data.get("factors", []) as Array).size() <= TOP:
		return
	expanded = not expanded
	_resize()
	expanded_changed.emit()


func _resize() -> void:
	var count: int = (_data.get("factors", []) as Array).size()
	var height := 44.0 + (ROW_H if count > 0 else 0.0)
	if expanded:
		height = 44.0 + ceilf(count / 2.0) * ROW_H + ROW_H
	custom_minimum_size.y = height
	tooltip_text = "收起原因" if expanded else ("查看全部原因" if count > TOP else "")
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			or event.is_action_pressed("ui_accept"):
		toggle()
		accept_event()


func _draw() -> void:
	if _data.is_empty():
		return
	var small := UITokens.dossier_font("sans_medium")
	var bold := UITokens.dossier_font("sans_strong")
	var value := int(_data.opinion)
	var half := size.x * 0.5
	# 分段底色对应 敌视 / 冷淡 / 中立 / 友善 / 亲密。
	for band in [[-100, -60, 0.30, true], [-60, -20, 0.15, true], [20, 60, 0.15, false], [60, 100, 0.30, false]]:
		var from := _x(band[0])
		var hue := UITokens.DOSSIER_OXBLOOD if band[3] else UITokens.DOSSIER_VERDIGRIS
		draw_rect(Rect2(from, BAR_Y, _x(band[1]) - from, BAR_H), Color(hue, band[2]))
	draw_rect(Rect2(_x(-20), BAR_Y, _x(20) - _x(-20), BAR_H), UITokens.DOSSIER_TRACK)
	if value != 0:
		var end := _x(value)
		MilitaryPaperStyle.paper_bar(self, Rect2(minf(half, end), BAR_Y + 2, absf(end - half), BAR_H - 4),
			UITokens.DOSSIER_VERDIGRIS if value > 0 else UITokens.DOSSIER_OXBLOOD, 11)
	draw_line(Vector2(half, BAR_Y - 4), Vector2(half, BAR_Y + BAR_H + 4), UITokens.DOSSIER_INK_SOFT, 1.5)
	var mark := _x(value)
	draw_colored_polygon(PackedVector2Array([Vector2(mark - 6, 0), Vector2(mark + 6, 0), Vector2(mark, 8)]), UITokens.DOSSIER_INK)
	_text(small, Vector2(0, 40), "-100", 13, UITokens.DOSSIER_INK_MUTED)
	_text(small, Vector2(half - 4, 40), "0", 13, UITokens.DOSSIER_INK_MUTED)
	_text(small, Vector2(size.x - 34, 40), "+100", 13, UITokens.DOSSIER_INK_MUTED)
	var rows := shown_factors()
	var columns := 2 if expanded else TOP
	var width := size.x / columns
	for index in rows.size():
		var row: Dictionary = rows[index]
		var at := Vector2((index % columns) * width, 62.0 + (index / columns) * ROW_H)
		var label := String(row.label)
		_text(small, at, label, 15, UITokens.DOSSIER_INK_SOFT)
		_text(bold, at + Vector2(small.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 6, 0),
			DiplomacyText.signed(int(row.delta)), 15,
			UITokens.DOSSIER_VERDIGRIS if int(row.delta) > 0 else UITokens.DOSSIER_OXBLOOD)
	if has_focus():
		draw_rect(Rect2(Vector2.ZERO, size), Color(UITokens.DOSSIER_BRASS, 0.7), false, 1.5)


func _x(value: float) -> float:
	return size.x * (value + 100.0) / 200.0


func _text(font: Font, at: Vector2, text: String, pixels: int, color: Color) -> void:
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)
