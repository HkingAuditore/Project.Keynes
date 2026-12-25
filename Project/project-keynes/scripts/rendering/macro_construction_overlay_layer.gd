class_name MacroConstructionOverlayLayer
extends Node2D

## 宏观建造镜头的专用地图渲染层（纯视图，零模拟访问）。
##
## 负责：
## - 三态六边形着色（推荐可建翠绿脉冲 / 次选可建琥珀 / 本国不可建暗红灰）；
## - 鼠标悬停地块高亮加粗外框；
## - 下单成功后的扩散六边形光环与上浮飘字反馈。

const PULSE_SPEED := 3.2
const RING_DURATION := 0.45
const FLOAT_DURATION := 0.85

var _hex_size: float = 22.0
var _wrap_period_x: float = 0.0
var _center_by_cell: Dictionary = {}
var _recommended_cells: PackedInt32Array = PackedInt32Array()
var _secondary_cells: PackedInt32Array = PackedInt32Array()
var _blocked_cells: PackedInt32Array = PackedInt32Array()
var _eligible_by_cell: Dictionary = {}
var _hover_cell: int = -1
var _pulse_time: float = 0.0
var _effects: Array[Dictionary] = []
var _label_font: Font


func _init() -> void:
	top_level = true
	z_index = 11
	visible = false
	set_process(false)


func set_quotes_visual(cells: PackedInt32Array, centers: PackedVector2Array,
		eligible: Dictionary, status_by_cell: Dictionary,
		hex_size: float, wrap_period_x: float = 0.0) -> void:
	_hex_size = maxf(1.0, hex_size)
	_wrap_period_x = maxf(0.0, wrap_period_x)
	_center_by_cell.clear()
	_recommended_cells = PackedInt32Array()
	_secondary_cells = PackedInt32Array()
	_blocked_cells = PackedInt32Array()
	_eligible_by_cell = eligible.duplicate()

	var count := mini(cells.size(), centers.size())
	for i in range(count):
		var c := int(cells[i])
		_center_by_cell[c] = centers[i]
		if bool(eligible.get(c, false)):
			if int(status_by_cell.get(c, 1)) >= 2:
				_recommended_cells.append(c)
			else:
				_secondary_cells.append(c)
		else:
			_blocked_cells.append(c)

	visible = count > 0 or not _effects.is_empty()
	_sync_processing()
	queue_redraw()


func set_hover_cell(cell_idx: int) -> void:
	if _hover_cell == cell_idx:
		return
	_hover_cell = cell_idx
	queue_redraw()


func play_build_pulse(cell_idx: int, label_text: String = "") -> void:
	if not _center_by_cell.has(cell_idx):
		return
	if _label_font == null:
		_label_font = UITokens.dossier_font("sans_strong")
	_effects.append({
		"center": _center_by_cell[cell_idx] as Vector2,
		"elapsed": 0.0,
		"label": label_text,
	})
	visible = true
	_sync_processing()
	queue_redraw()


func clear_overlay() -> void:
	_center_by_cell.clear()
	_recommended_cells = PackedInt32Array()
	_secondary_cells = PackedInt32Array()
	_blocked_cells = PackedInt32Array()
	_eligible_by_cell.clear()
	_hover_cell = -1
	_effects.clear()
	visible = false
	set_process(false)
	queue_redraw()


func _sync_processing() -> void:
	var need_tick := not _recommended_cells.is_empty() or not _effects.is_empty()
	set_process(need_tick)


func _process(delta: float) -> void:
	_pulse_time += delta
	if not _effects.is_empty():
		var alive: Array[Dictionary] = []
		for fx in _effects:
			fx["elapsed"] = float(fx.get("elapsed", 0.0)) + delta
			if float(fx["elapsed"]) < FLOAT_DURATION:
				alive.append(fx)
		_effects = alive
		if _effects.is_empty() and _center_by_cell.is_empty():
			visible = false
	_sync_processing()
	queue_redraw()


func _draw() -> void:
	var pts := PackedVector2Array()

	# 1. 本国不可建格：暗红灰半透明蒙层
	for c in _blocked_cells:
		var center: Vector2 = _center_by_cell[c]
		_draw_hex_wrapped(center, pts, _hex_size * 0.96,
			Color(0.58, 0.18, 0.16, 0.20),
			Color(0.72, 0.26, 0.22, 0.52), 1.4)

	# 2. 次选可建格（无失业劳力）：暖琥珀
	for c in _secondary_cells:
		var center: Vector2 = _center_by_cell[c]
		_draw_hex_wrapped(center, pts, _hex_size * 0.96,
			Color(0.90, 0.72, 0.20, 0.26),
			Color(0.98, 0.84, 0.34, 0.90), 2.0)

	# 3. 推荐可建格（有空闲劳力）：翠绿 + 轻微呼吸脉冲
	var pulse := 0.5 + 0.5 * sin(_pulse_time * PULSE_SPEED)
	var rec_fill := Color(0.16, 0.76, 0.44, 0.28 + 0.12 * pulse)
	var rec_line := Color(0.28, 0.96, 0.60, 0.84 + 0.16 * pulse)
	for c in _recommended_cells:
		var center: Vector2 = _center_by_cell[c]
		_draw_hex_wrapped(center, pts, _hex_size * 0.96, rec_fill, rec_line, 2.4)

	# 4. 鼠标悬停高亮外框
	if _hover_cell >= 0 and _center_by_cell.has(_hover_cell):
		var h_center: Vector2 = _center_by_cell[_hover_cell]
		var can_build := bool(_eligible_by_cell.get(_hover_cell, false))
		var h_fill := Color(0.86, 1.0, 0.92, 0.18) if can_build else Color(0.88, 0.28, 0.24, 0.18)
		var h_line := Color(0.96, 1.0, 0.94, 0.98) if can_build else Color(0.95, 0.36, 0.30, 0.92)
		_draw_hex_wrapped(h_center, pts, _hex_size * 0.99, h_fill, h_line, 3.2)

	# 5. 下单扩散光环与上浮飘字
	for fx in _effects:
		var center: Vector2 = fx["center"]
		var t: float = float(fx["elapsed"])
		if t < RING_DURATION:
			var p := clampf(t / RING_DURATION, 0.0, 1.0)
			var ease_p := 1.0 - pow(1.0 - p, 2.0)
			var r := _hex_size * (0.98 + 0.42 * ease_p)
			var alpha := (1.0 - p) * 0.95
			_draw_hex_ring_wrapped(center, pts, r, Color(0.38, 1.0, 0.68, alpha), 3.4 - 1.4 * p)
		var label_text := String(fx.get("label", ""))
		if not label_text.is_empty() and _label_font != null:
			var fp := clampf(t / FLOAT_DURATION, 0.0, 1.0)
			var rise := _hex_size * (0.35 + 0.95 * (1.0 - pow(1.0 - fp, 2.0)))
			var alpha := 1.0 if fp < 0.55 else clampf(1.0 - (fp - 0.55) / 0.45, 0.0, 1.0)
			_draw_floating_label_wrapped(center + Vector2(0.0, -rise), label_text, alpha)


func _draw_hex_wrapped(center: Vector2, pts: PackedVector2Array, radius: float,
		fill: Color, line: Color, width: float) -> void:
	_draw_hex(center, pts, radius, fill, line, width)
	if _wrap_period_x > 0.0001:
		_draw_hex(center + Vector2(_wrap_period_x, 0.0), pts, radius, fill, line, width)
		_draw_hex(center - Vector2(_wrap_period_x, 0.0), pts, radius, fill, line, width)


func _draw_hex(center: Vector2, pts: PackedVector2Array, radius: float,
		fill: Color, line: Color, width: float) -> void:
	pts.clear()
	for i in range(6):
		var ang: float = deg_to_rad(60.0 * float(i) - 30.0)
		pts.append(center + Vector2(cos(ang), sin(ang)) * radius)
	draw_colored_polygon(pts, fill)
	pts.append(pts[0])
	draw_polyline(pts, Color(0.0, 0.0, 0.0, line.a * 0.45), width + 2.2, true)
	draw_polyline(pts, line, width, true)


func _draw_hex_ring_wrapped(center: Vector2, pts: PackedVector2Array, radius: float,
		line: Color, width: float) -> void:
	_draw_hex_ring(center, pts, radius, line, width)
	if _wrap_period_x > 0.0001:
		_draw_hex_ring(center + Vector2(_wrap_period_x, 0.0), pts, radius, line, width)
		_draw_hex_ring(center - Vector2(_wrap_period_x, 0.0), pts, radius, line, width)


func _draw_hex_ring(center: Vector2, pts: PackedVector2Array, radius: float,
		line: Color, width: float) -> void:
	pts.clear()
	for i in range(6):
		var ang: float = deg_to_rad(60.0 * float(i) - 30.0)
		pts.append(center + Vector2(cos(ang), sin(ang)) * radius)
	pts.append(pts[0])
	draw_polyline(pts, line, width, true)


func _draw_floating_label_wrapped(pos: Vector2, text: String, alpha: float) -> void:
	_draw_floating_label(pos, text, alpha)
	if _wrap_period_x > 0.0001:
		_draw_floating_label(pos + Vector2(_wrap_period_x, 0.0), text, alpha)
		_draw_floating_label(pos - Vector2(_wrap_period_x, 0.0), text, alpha)


func _draw_floating_label(pos: Vector2, text: String, alpha: float) -> void:
	var font_size := 14
	var sz := _label_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var origin := Vector2(pos.x - sz.x * 0.5, pos.y)
	draw_string_outline(_label_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1,
		font_size, 4, Color(0.06, 0.08, 0.06, alpha * 0.88))
	draw_string(_label_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1,
		font_size, Color(0.86, 1.0, 0.88, alpha))
