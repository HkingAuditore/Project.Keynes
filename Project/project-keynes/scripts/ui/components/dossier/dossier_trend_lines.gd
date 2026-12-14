extends DossierChart
class_name DossierTrendLines

## 国库收支的日趋势。收入和支出两条线共用一根纵轴，两线之间的带子按
## 当日净额方向着色：收入在上是绿带，支出在上是红带。
##
## 这样读的是「差额怎么变」，而不是两根各自起伏的曲线——
## 折线本身只负责方向，占比由旁边的堆叠条负责。

const ViewportProfileScript := preload("res://scripts/ui/viewport_profile.gd")
const HEIGHT := 116.0
const HEIGHT_PORTRAIT := 152.0
const TOP_PAD := 26.0
const BOTTOM_PAD := 14.0
const DOT_RADIUS := 2.5
const BAND_ALPHA := 0.16
## 两倍面积低于此值的三角形肉眼已不可见，直接跳过。只做视觉裁剪，
## 不承担引擎防错——色带走 draw_primitive，不经过三角化。
const BAND_AREA_EPSILON := 0.001

var _income := PackedFloat32Array()
var _expense := PackedFloat32Array()
var _from_income := PackedFloat32Array()
var _from_expense := PackedFloat32Array()
var _net_text := "0"
var _net_positive := true
var _scrub_index := -1
var _scrubbing := false


func _init() -> void:
	super()
	custom_minimum_size = Vector2(200.0, HEIGHT)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_RESIZED:
			var want_h := HEIGHT_PORTRAIT if (is_inside_tree() and ViewportProfileScript.is_portrait(self)) else HEIGHT
			if not is_equal_approx(custom_minimum_size.y, want_h):
				custom_minimum_size.y = want_h
			queue_redraw()
		NOTIFICATION_MOUSE_EXIT:
			if not _scrubbing and _scrub_index >= 0:
				_scrub_index = -1
				queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var days := maxi(_income.size(), _expense.size())
	if days < 2 or size.x <= 1.0:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_scrubbing = mb.pressed
			_scrub_index = _index_for_x(mb.position.x, days) if mb.pressed else -1
			queue_redraw()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _scrubbing or event.device != -1:
			var idx := _index_for_x(mm.position.x, days)
			if idx != _scrub_index:
				_scrub_index = idx
				queue_redraw()


func _index_for_x(x: float, days: int) -> int:
	if days <= 1 or size.x <= 1.0:
		return 0
	return clampi(int(round(clampf(x, 0.0, size.x) / size.x * float(days - 1))), 0, days - 1)


## income / expense 是逐日结算读数（货币单位，未结算日沿用上次），末尾是最近一天；
## net_text 是当前展示窗口的净额（滚动展示时为日均），压在折线右端。
## 净额只留数字，单位由右上角那枚金币图标负责（见 MoneyDisplay）。
func set_series(income: PackedFloat32Array, expense: PackedFloat32Array,
		net_text: String = "0", net_positive: bool = true) -> void:
	_from_income = _blend_arrays(_from_income, _income, _blend)
	_from_expense = _blend_arrays(_from_expense, _expense, _blend)
	_income = income
	_expense = expense
	_net_text = MoneyDisplay.strip_unit(net_text)
	_net_positive = net_positive
	_start_animation()


func day_count() -> int:
	return _income.size()


func _draw() -> void:
	var w := size.x
	if w <= 1.0:
		return
	_draw_net(w)
	var top := TOP_PAD
	var bottom := size.y - BOTTOM_PAD
	if bottom <= top:
		return
	var income := _blend_arrays(_from_income, _income, _blend)
	var expense := _blend_arrays(_from_expense, _expense, _blend)
	var days := maxi(income.size(), expense.size())
	draw_line(Vector2(0.0, bottom), Vector2(w, bottom), UITokens.DOSSIER_RULE, 1.0)
	if days < 1:
		return
	var peak := 0.0
	for index in range(days):
		peak = maxf(peak, _point(income, index))
		peak = maxf(peak, _point(expense, index))
	if peak <= 0.0:
		return
	var unit := (bottom - top) / peak
	var slot := w / float(maxi(1, days - 1)) if days > 1 else w
	var income_points := _points(income, days, slot, bottom, unit)
	var expense_points := _points(expense, days, slot, bottom, unit)
	_draw_band(income, expense, days, slot, bottom, unit)
	if income_points.size() >= 2:
		draw_polyline(income_points, UITokens.DOSSIER_VERDIGRIS, 1.5, true)
	if expense_points.size() >= 2:
		draw_polyline(expense_points, UITokens.DOSSIER_OXBLOOD, 1.5, true)
	if not income_points.is_empty():
		draw_circle(income_points[income_points.size() - 1], DOT_RADIUS,
			UITokens.DOSSIER_VERDIGRIS)
	if not expense_points.is_empty():
		draw_circle(expense_points[expense_points.size() - 1], DOT_RADIUS,
			UITokens.DOSSIER_OXBLOOD)
	if _scrub_index >= 0 and _scrub_index < days:
		_draw_scrub_cursor(_scrub_index, days, slot, bottom, unit, income, expense)


func _draw_scrub_cursor(idx: int, days: int, slot: float, bottom: float, unit: float,
		income: PackedFloat32Array, expense: PackedFloat32Array) -> void:
	var x := slot * float(idx)
	var in_v := _point(income, idx)
	var out_v := _point(expense, idx)
	draw_line(Vector2(x, TOP_PAD), Vector2(x, bottom), Color(UITokens.DOSSIER_INK, 0.35), 1.0)
	draw_circle(Vector2(x, bottom - in_v * unit), DOT_RADIUS + 1.5, UITokens.DOSSIER_VERDIGRIS)
	draw_circle(Vector2(x, bottom - out_v * unit), DOT_RADIUS + 1.5, UITokens.DOSSIER_OXBLOOD)
	var ago := days - 1 - idx
	var day_lbl := "今日" if ago == 0 else "%d日前" % ago
	var summary := "%s  入 %s / 出 %s" % [
		day_lbl,
		UITokens.format_compact_number_cn(in_v, 1),
		UITokens.format_compact_number_cn(out_v, 1),
	]
	_text(Vector2(2.0, 14.0), _fit_text(summary, 11, maxf(80.0, size.x * 0.58), "sans_strong"),
		11, UITokens.DOSSIER_INK_SOFT, "sans_strong")


## 当日净额压在右端：折线的最右一点就是今天，数字放在这里不用再指一次。
## 净额带一枚金币图标当单位，所以宽度按「图标 + 数字」整段量。
func _draw_net(w: float) -> void:
	var label := "净入" if _net_positive else "净出"
	var label_width := _text_width(label, 11, "sans_strong")
	var value_width := _money_width(_net_text, 17, "serif")
	var color := UITokens.DOSSIER_VERDIGRIS if _net_positive else UITokens.DOSSIER_OXBLOOD
	_text(Vector2(w - label_width - 8.0 - value_width, 13.0), label, 11,
		UITokens.DOSSIER_INK_MUTED, "sans_strong")
	_money_text(Vector2(w - value_width, 17.0), _net_text, 17, color, "serif")


## 两线之间按日填充，用当日净额的正负决定这一段的颜色；交叉段拆开绘制，避免自交多边形。
func _draw_band(income: PackedFloat32Array, expense: PackedFloat32Array,		days: int, slot: float, bottom: float, unit: float) -> void:
	for index in range(days - 1):
		var x0 := slot * float(index)
		var x1 := slot * float(index + 1)
		var in0 := _point(income, index)
		var in1 := _point(income, index + 1)
		var out0 := _point(expense, index)
		var out1 := _point(expense, index + 1)
		var income0 := Vector2(x0, bottom - in0 * unit)
		var income1 := Vector2(x1, bottom - in1 * unit)
		var expense0 := Vector2(x0, bottom - out0 * unit)
		var expense1 := Vector2(x1, bottom - out1 * unit)
		if not _finite_point(income0) or not _finite_point(income1) \
				or not _finite_point(expense0) or not _finite_point(expense1):
			continue
		var delta0 := in0 - out0
		var delta1 := in1 - out1
		if is_zero_approx(delta0) and is_zero_approx(delta1):
			continue
		var crosses := (delta0 < 0.0 and delta1 > 0.0) \
			or (delta0 > 0.0 and delta1 < 0.0)
		if crosses and is_finite(delta0) and is_finite(delta1):
			# 收支在这一段内交换上下关系。原四边形会自交，按交点拆成两块三角形。
			var crossing_t := delta0 / (delta0 - delta1)
			var crossing_value := lerpf(in0, in1, crossing_t)
			var crossing := Vector2(lerpf(x0, x1, crossing_t), bottom - crossing_value * unit)
			_draw_band_triangle(PackedVector2Array([income0, expense0, crossing]),
				_band_color(delta0))
			_draw_band_triangle(PackedVector2Array([crossing, income1, expense1]),
				_band_color(delta1))
			continue
		var color := _band_color(delta1)
		_draw_band_triangle(PackedVector2Array([income0, income1, expense1]), color)
		_draw_band_triangle(PackedVector2Array([income0, expense1, expense0]), color)


## 只提交三角形图元，不走 draw_colored_polygon：那条路径会先做耳切三角化，
## 用绝对坐标的 shoelace 判绕向，扁三角形会被浮点抵消判错方向，引擎报
## "Invalid polygon data, triangulation failed." 并整片放弃绘制。
## canvas_item_add_primitive 直接收 1~4 个点，不需要三角化。
func _draw_band_triangle(points: PackedVector2Array, color: Color) -> void:
	if points.size() != 3:
		return
	var area := (points[1] - points[0]).cross(points[2] - points[0])
	if not is_finite(area) or absf(area) <= BAND_AREA_EPSILON:
		return
	var colors := PackedColorArray([color, color, color])
	var uvs := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	draw_primitive(points, colors, uvs)


static func _band_color(delta: float) -> Color:
	return Color(UITokens.DOSSIER_VERDIGRIS, BAND_ALPHA) if delta >= 0.0 \
		else Color(UITokens.DOSSIER_OXBLOOD, BAND_ALPHA)


static func _finite_point(point: Vector2) -> bool:
	return is_finite(point.x) and is_finite(point.y)


static func _points(series: PackedFloat32Array, days: int, slot: float, bottom: float,
		unit: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for index in range(days):
		points.append(Vector2(slot * float(index), bottom - _point(series, index) * unit))
	return points


## 这一天没有读数（财政快照未发布）时按 0 画，不参与峰值统计。
static func _point(series: PackedFloat32Array, index: int) -> float:
	if index < 0 or index >= series.size():
		return 0.0
	var value := series[index]
	return 0.0 if not is_finite(value) else value
