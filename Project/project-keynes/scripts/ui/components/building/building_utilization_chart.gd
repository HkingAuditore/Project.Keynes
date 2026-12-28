extends DossierChart
class_name BuildingUtilizationChart

## 建筑开工率因素极简可视化图表：
## - 顶部 0% / 50% / 100% 共享刻度轴；
## - 上限因素（% ）与环境折减因素（×%）自然分组，子项（温度/水分）缩进挂载；
## - 贯穿全图的实际开工率参考竖线，无需文字即可看出各因素与最终开工率的关系。

const AXIS_HEIGHT := 18.0
const ROW_HEIGHT := 24.0
const SUB_ROW_HEIGHT := 20.0
const GROUP_GAP := 6.0
const INDENT_PX := 16.0

var label_width := 112.0
var value_width := 56.0

var _actual := 1.0
var _from_actual := 1.0
var _rows: Array = []
var _values := PackedFloat32Array()
var _from := PackedFloat32Array()
var _row_rects: Array[Rect2] = []
var _hover := -1


func _init() -> void:
	super()
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP


func set_utilization_data(data: Dictionary) -> void:
	_from = _blend_arrays(_from, _values, _blend)
	_from_actual = lerpf(_from_actual, _actual, _blend) if _has_grown else _actual
	_actual = clampf(float(data.get("actual", 0.0)), 0.0, 1.0)
	var rows_raw: Variant = data.get("rows", [])
	_rows = rows_raw if rows_raw is Array else []
	_values = PackedFloat32Array()
	for raw in _rows:
		var row: Dictionary = raw
		_values.append(clampf(float(row.get("value", 0.0)), 0.0, 1.0))
	_rebuild_layout_metrics()
	if _hover >= _rows.size():
		_hover = -1
	_start_animation()


func row_count() -> int:
	return _rows.size()


func _rebuild_layout_metrics() -> void:
	_row_rects.clear()
	if _rows.is_empty():
		custom_minimum_size.y = 0.0
		return
	var y := AXIS_HEIGHT
	var prev_group := ""
	for i in range(_rows.size()):
		var row: Dictionary = _rows[i]
		var group := String(row.get("group", "cap"))
		var indent := int(row.get("indent", 0))
		if i > 0 and indent == 0 and prev_group == "cap" and group == "mul":
			y += GROUP_GAP
		var h := SUB_ROW_HEIGHT if indent > 0 else ROW_HEIGHT
		_row_rects.append(Rect2(Vector2(0.0, y), Vector2(0.0, h)))
		y += h
		if indent == 0:
			prev_group = group
	custom_minimum_size.y = y + 4.0


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var pos := (event as InputEventMouseMotion).position
		var idx := _row_at(pos.y)
		if idx != _hover:
			_hover = idx
			tooltip_text = String((_rows[idx] as Dictionary).get("tooltip", "")) if idx >= 0 else ""
			queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and _hover >= 0:
		_hover = -1
		queue_redraw()


func _row_at(py: float) -> int:
	for i in range(_row_rects.size()):
		var r := _row_rects[i]
		if py >= r.position.y and py < r.position.y + r.size.y:
			return i
	return -1


func _draw() -> void:
	if _rows.is_empty():
		return
	var w := size.x
	var values := _blend_arrays(_from, _values, _blend)
	var actual_shown := (lerpf(_from_actual, _actual, _blend) if _has_grown else _actual) * _grow
	var bar_left := label_width
	var bar_right := maxf(bar_left + 32.0, w - value_width - 8.0)
	var bar_width := bar_right - bar_left
	var chart_top := AXIS_HEIGHT
	var chart_bottom := _row_rects[_row_rects.size() - 1].end.y

	# 顶部共享刻度轴（0% / 50% / 100%）与极淡竖向引导线
	var axis_color := Color(UITokens.DOSSIER_INK_MUTED, 0.72)
	var grid_color := Color(UITokens.DOSSIER_RULE, 0.22)
	for tick: float in [0.0, 0.5, 1.0]:
		var tx: float = bar_left + bar_width * tick
		draw_line(Vector2(tx, chart_top - 2.0), Vector2(tx, chart_bottom), grid_color, 1.0)
		var label := "%d%%" % int(round(tick * 100.0))
		var tw := _text_width(label, 10, "sans")
		var lx: float = tx if tick == 0.0 else (tx - tw if tick == 1.0 else tx - tw * 0.5)
		_text(Vector2(lx, 11.0), label, 10, axis_color, "sans")
	draw_line(Vector2(bar_left, chart_top - 1.0), Vector2(bar_right, chart_top - 1.0),
		Color(UITokens.DOSSIER_RULE, 0.45), 1.0)

	# 绘制各因素条
	var prev_group := ""
	for i in range(_rows.size()):
		var row: Dictionary = _rows[i]
		var rect := _row_rects[i]
		var top := rect.position.y
		var rh := rect.size.y
		var indent := int(row.get("indent", 0))
		var group := String(row.get("group", "cap"))
		if i > 0 and indent == 0 and prev_group == "cap" and group == "mul":
			var sep_y := top - GROUP_GAP * 0.5
			draw_line(Vector2(4.0, sep_y), Vector2(w - 4.0, sep_y),
				Color(UITokens.DOSSIER_RULE, 0.35), 1.0)
		if i == _hover:
			draw_rect(Rect2(Vector2(0.0, top), Vector2(w, rh)),
				Color(UITokens.DOSSIER_HOVER, 0.65))

		var is_sub := indent > 0
		var x := 4.0 + (INDENT_PX if is_sub else 0.0)
		if is_sub:
			# 左侧极简树形折线，直接表达“温度/水分归属气候出力”
			var branch_x := 11.0
			var mid_y := top + rh * 0.5
			draw_line(Vector2(branch_x, top), Vector2(branch_x, mid_y),
				Color(UITokens.DOSSIER_RULE, 0.55), 1.0)
			draw_line(Vector2(branch_x, mid_y), Vector2(x - 2.0, mid_y),
				Color(UITokens.DOSSIER_RULE, 0.55), 1.0)

		var icon_sz := 13.0 if is_sub else 15.0
		var icon_key := StringName(row.get("icon", &""))
		if icon_key != &"":
			_icon(icon_key, Rect2(Vector2(x, top + (rh - icon_sz) * 0.5), Vector2(icon_sz, icon_sz)),
				row.get("color", UITokens.DOSSIER_INK_SOFT))
			x += icon_sz + 5.0

		var label_size := 11 if is_sub else 12
		var label_color := UITokens.DOSSIER_INK_MUTED if is_sub else UITokens.DOSSIER_INK
		var baseline := top + rh * 0.5 + (4.0 if is_sub else 4.5)
		_text(Vector2(x, baseline), _fit_text(String(row.get("label", "")), label_size,
			bar_left - x - 6.0), label_size, label_color, "sans")

		var bar_h := 5.0 if is_sub else 8.0
		var bar_y := top + (rh - bar_h) * 0.5
		var track := Rect2(Vector2(bar_left, bar_y), Vector2(bar_width, bar_h))
		_rounded_bar(track, UITokens.DOSSIER_TRACK, 2.0)
		var val := (values[i] if i < values.size() else 0.0) * _grow
		var fill_color: Color = row.get("color", UITokens.DOSSIER_BRASS)
		_rounded_bar(Rect2(track.position, Vector2(bar_width * val, bar_h)), fill_color, 2.0)

		var val_size := 11 if is_sub else 12
		var val_color: Color = UITokens.DOSSIER_INK_MUTED if is_sub else UITokens.DOSSIER_INK
		_text(Vector2(bar_right + 8.0, baseline), _fit_text(String(row.get("text", "")), val_size,
			value_width, "sans_strong"), val_size, val_color, "sans_strong",
			HORIZONTAL_ALIGNMENT_RIGHT, value_width)

		if indent == 0:
			prev_group = group

	# 贯穿全图的实际开工率参考竖线
	var actual_x := bar_left + bar_width * clampf(actual_shown, 0.0, 1.0)
	var line_color := UITokens.DOSSIER_OXBLOOD if _actual < 0.25 else (
		UITokens.DOSSIER_BRASS if _actual < 0.75 else UITokens.DOSSIER_INK)
	draw_line(Vector2(actual_x, chart_top - 2.0), Vector2(actual_x, chart_bottom + 2.0),
		Color(line_color, 0.85), 1.5)
	# 顶部小三角指针
	var tri := PackedVector2Array([
		Vector2(actual_x - 3.5, chart_top - 6.0),
		Vector2(actual_x + 3.5, chart_top - 6.0),
		Vector2(actual_x, chart_top - 1.0),
	])
	draw_colored_polygon(tri, line_color)
