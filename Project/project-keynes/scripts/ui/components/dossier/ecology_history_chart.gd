extends DossierChart
class_name EcologyHistoryChart

const INK := UITokens.DOSSIER_INK
const SOFT := UITokens.DOSSIER_INK_SOFT
const GREEN := UITokens.DOSSIER_VERDIGRIS
const RED := UITokens.DOSSIER_OXBLOOD
const RULE := UITokens.ARCHIVE_RULE
const HEIGHT := 128.0
const LEFT := 42.0
const BAND := 26.0
# 与 VegetationType.VEG 顺序对应，保留海洋类型。
const COLORS := [
	"98785b", "c5d4d6", "789692", "96aaa7", "99ab66", "33594c", "819055",
	"487445", "346653", "9aaf62", "bfaf6a", "948b48", "40734b", "b2ab56",
	"216048", "668444", "b69550", "d7b877", "74a955", "356f61", "61846e",
	"779c76", "366965", "bb8067", "426d63", "537c42", "5d9b92", "766e50",
]

var _model: Dictionary = {}
var _selected_day := -1
var _plot: Rect2
var _band: Rect2
var _comparison_rect: Rect2
var _section_y := 0.0
var _summary_y := 0.0
var _tip: Label

func _init() -> void:
	super()
	size_flags_horizontal = SIZE_EXPAND_FILL
	resized.connect(_layout)
	visibility_changed.connect(_fade_once)
	mouse_exited.connect(_clear_selection)
	focus_exited.connect(_clear_selection)
	_tip = Label.new()
	_tip.mouse_filter = MOUSE_FILTER_IGNORE
	_tip.add_theme_font_override("font", _font())
	_tip.add_theme_font_size_override("font_size", 13)
	_tip.add_theme_color_override("font_color", INK)
	_tip.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	_tip.add_theme_constant_override("outline_size", 0)
	var paper := StyleBoxFlat.new()
	paper.bg_color = UITokens.ARCHIVE_PAPER_LIGHT
	paper.border_color = UITokens.ARCHIVE_BRASS
	paper.set_border_width_all(1)
	paper.set_content_margin_all(8)
	_tip.add_theme_stylebox_override("normal", paper)
	_tip.hide()
	add_child(_tip)


func set_model(model: Dictionary) -> void:
	if _model.get("cell", -1) != model.cell:
		_clear_selection()
	_model = model
	focus_mode = FOCUS_ALL if _has_plot() else FOCUS_NONE
	_layout()
	_fade_once()


func _fade_once() -> void:
	if not _model.is_empty() and not _has_grown and is_visible_in_tree():
		_has_grown = true
		modulate.a = 0.0
		create_tween().tween_property(self, "modulate:a", 1.0, UITokens.ANIM_MED)


func _has_plot() -> bool:
	return _model.days.size() >= 2


func _layout() -> void:
	if _model.is_empty():
		return
	var narrow := size.x < _text_width("较去年同期 降 100 个百分点", 13) + 133
	var top := 86.0 if narrow else 64.0
	_plot = Rect2(LEFT, top, maxf(1.0, size.x - LEFT - 6.0), HEIGHT)
	_comparison_rect = Rect2(0 if narrow else 116, top - 33, size.x if narrow else size.x - 116, 25)
	_section_y = _plot.end.y + 53.0 if _has_plot() else 83.0
	_band = Rect2(LEFT, _section_y + 12, _plot.size.x, BAND)
	_summary_y = _band.end.y + 26 if _model.changes else _section_y + 24
	custom_minimum_size.y = _summary_y + 12
	_update_tip()
	queue_redraw()


func _x(day: int) -> float:
	return _plot.position.x + _plot.size.x * float(day - _model.start) / (2.0 * _model.year)


func _point(i: int) -> Vector2:
	var day: int = _model.days[i]
	var value: float = _model.current if day == _model.today else _model.values[i]
	return Vector2(_x(day), _plot.end.y - HEIGHT * value)


func _right(y: float, label: String, color: Color = SOFT) -> void:
	_text(Vector2(size.x - _text_width(label, 13), y), label, 13, color)


func _draw() -> void:
	if _model.is_empty():
		return
	draw_line(Vector2.ZERO, Vector2(size.x, 0), RULE)
	_text(Vector2(0, 21), "生态趋势", 16, INK)
	if _has_plot():
		_right(21, _model.span)
		_text(Vector2(0, 46), "植被活力  %d%%" % roundi(_model.current * 100), 15, GREEN)
		var tone := SOFT if _model.delta == 0 else (GREEN if _model.delta > 0 else RED)
		_right(_comparison_rect.position.y + 16, _model.comparison, tone)
		_draw_plot()
	else:
		var message := "正在积累生态记录"
		if _model.days.size() == 1:
			message = "已记录 1 次 · " + WorldClock.date_text_for_day(_model.days[0], _model.year)
		_text(Vector2(0, 46), message, 14, SOFT)
	draw_line(Vector2(0, _section_y - 22), Vector2(size.x, _section_y - 22), RULE)
	_text(Vector2(0, _section_y), "植被演替", 16, INK)
	if _model.changes > 0:
		_right(_section_y, "变化 %d 次" % _model.changes)
		_draw_band()
	elif _has_plot():
		_right(_section_y, "类型稳定", GREEN)
	var prefix := "最近变化  " if _model.changes else ""
	if _text_width(prefix + _model.summary, 13) > size.x:
		prefix = ""
	_text(Vector2(0, _summary_y), prefix + _model.summary, 13, SOFT)
	if _selected_day >= 0:
		var x := _x(_selected_day)
		draw_line(Vector2(x, _plot.position.y), Vector2(x, _plot.end.y), INK)
		if _model.changes:
			draw_line(Vector2(x, _band.position.y), Vector2(x, _band.end.y), INK, 2)
		draw_circle(_point(_model.days.find(_selected_day)), 4, INK, true, -1, true)


func _draw_plot() -> void:
	draw_rect(_plot, Color(SOFT, 0.04))
	for tick in 5:
		var y := _plot.end.y - tick * HEIGHT / 4
		_text(Vector2(0, y + 4), "%d%%" % (tick * 25), 12, SOFT, "sans", HORIZONTAL_ALIGNMENT_RIGHT, LEFT - 7)
		draw_line(Vector2(LEFT, y), Vector2(_plot.end.x, y), Color(RULE, 0.28))
	var labels := ["两年前", "一年前", "现在"]
	for i in 3:
		if i == 1 and _plot.size.x < 160:
			continue
		var width := _text_width(labels[i], 12)
		_text(Vector2(LEFT + (_plot.size.x - width) * i / 2, _plot.end.y + 17), labels[i], 12, SOFT)
	var points := PackedVector2Array()
	# 两个真实样本跨越窗口左边界时，将线段裁到边界。
	var first: int = _model.first
	if first > 0 and first < _model.days.size() and _model.days[first] > _model.start:
		var a := _point(first - 1)
		var b := _point(first)
		points.append(a.lerp(b, (LEFT - a.x) / (b.x - a.x)))
	for i in range(first, _model.days.size()):
		points.append(_point(i))
	if points.size() >= 2:
		var tint := PackedColorArray([Color(GREEN, 0.12)])
		for i in range(1, points.size()):
			var left := points[i - 1]
			var right := points[i]
			draw_primitive(PackedVector2Array([left, right, Vector2(right.x, _plot.end.y),
				Vector2(left.x, _plot.end.y)]), tint, PackedVector2Array())
		draw_polyline(points, GREEN, 2.2, true)
	if not points.is_empty() and _model.days[-1] != _model.today:
		draw_circle(points[-1], 3.5, GREEN, true, -1, true)
	var current := Vector2(_plot.end.x, _plot.end.y - HEIGHT * _model.current)
	draw_circle(current, 4.5, UITokens.ARCHIVE_PAPER_LIGHT, true, -1, true)
	draw_circle(current, 3.5, GREEN, true, -1, true)


func _draw_band() -> void:
	for segment in _model.segments:
		var x := _x(segment.start)
		var width := _x(segment.end) - x
		var color := Color(COLORS[segment.type]) if segment.type < COLORS.size() else SOFT
		var rect := Rect2(x, _band.position.y, maxf(width, 1.0), BAND)
		draw_rect(rect, color)
		var label := VegetationType.name_cn(segment.type)
		if _text_width(label, 12) + 8 <= width:
			var ink := INK if color.srgb_to_linear().get_luminance() > 0.21 else Color.WHITE
			_text(Vector2(x, rect.position.y + 17), label, 12, ink, "sans", HORIZONTAL_ALIGNMENT_CENTER, width)


func _get_tooltip(at_position: Vector2) -> String:
	if not _model.is_empty() and _has_plot() and _comparison_rect.has_point(at_position):
		return _model.comparison_tip
	return ""


func _gui_input(event: InputEvent) -> void:
	if _model.is_empty() or not _has_plot() or _model.first >= _model.days.size():
		return
	var days: PackedInt64Array = _model.days
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		grab_focus()
	if event is InputEventMouseMotion:
		var pos: Vector2 = event.position
		if not (_plot.has_point(pos) or (_model.changes > 0 and _band.has_point(pos))) or pos.x < _x(days[0]) - 3:
			_clear_selection()
			return
		var day: float = _model.start + (pos.x - LEFT) / _plot.size.x * 2 * _model.year
		var i := clampi(days.bsearch(ceili(day)), _model.first, days.size() - 1)
		if i > _model.first and day - days[i - 1] <= days[i] - day:
			i -= 1
		_selected_day = days[i]
	elif event.is_action_pressed("ui_left", true) or event.is_action_pressed("ui_right", true):
		var step := -1 if event.is_action_pressed("ui_left", true) else 1
		var i := days.find(_selected_day)
		if i < 0:
			i = days.size() - 1 if step < 0 else _model.first
		else:
			i = clampi(i + step, _model.first, days.size() - 1)
		_selected_day = days[i]
		accept_event()
	else:
		return
	_update_tip()
	queue_redraw()


func _clear_selection() -> void:
	_selected_day = -1
	_tip.hide()
	queue_redraw()


func _update_tip() -> void:
	if _selected_day < 0:
		return
	var i: int = _model.days.find(_selected_day)
	if i < _model.first or not _has_plot():
		_clear_selection()
		return
	var types: PackedByteArray = _model.types
	var value: float = _model.current if _selected_day == _model.today else _model.values[i]
	var lines := PackedStringArray([WorldClock.date_text_for_day(_selected_day, _model.year),
		"%s · 活力 %d%%" % [VegetationType.name_cn(types[i]), roundi(100 * value)]])
	if i > 0:
		var delta := roundi(100 * (value - _model.values[i - 1]))
		lines.append("与上次采样持平" if delta == 0 else "较上次采样 %+d 个百分点" % delta)
		if types[i] != types[i - 1]:
			lines.append("由%s转变为%s" % [VegetationType.name_cn(types[i - 1]), VegetationType.name_cn(types[i])])
	_tip.text = "\n".join(lines)
	_tip.reset_size()
	var x := _x(_selected_day)
	var left := x + 9 if x + 9 + _tip.size.x < size.x else x - 9 - _tip.size.x
	_tip.position = Vector2(maxf(0, left), _plot.position.y + 4)
	_tip.show()
