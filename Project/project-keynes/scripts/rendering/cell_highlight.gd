# 选中地块的填色和描边共享地形扭曲坐标。
class_name CellHighlight
extends Node2D

@export var line_color: Color = Color(0.91, 0.72, 0.38, 0.98)
@export var line_width: float = 2.2
@export var inner_color: Color = Color(0.96, 0.91, 0.76, 0.72)
@export var fill_color: Color = Color(0.75, 0.55, 0.25, 0.075)

var _shader_mat := ShaderMaterial.new()
var _center: Vector2 = Vector2.ZERO
var _hex_size: float = 22.0
var _wrap_period_x: float = 0.0
var _draw_shift := Vector2.ZERO
var _draw_scale := 1.0
var _active: bool = false
var _pulse_scale: float = 1.0
var _pulse_tween: Tween = null

func _init() -> void:
	_shader_mat.shader = preload("res://shaders/cell_highlight.gdshader")
	material = _shader_mat


func set_cell(cell: HexCell, hex_size: float) -> void:
	if cell == null:
		clear()
		return
	set_cell_display(cell, hex_size, HexUtils.cube_to_world(cell.q, cell.r, hex_size), 0.0)

func set_cell_display(cell: HexCell, hex_size: float, display_center: Vector2, wrap_period_x: float = 0.0) -> void:
	if cell == null:
		clear()
		return
	_hex_size = hex_size
	_center = display_center
	_wrap_period_x = maxf(0.0, wrap_period_x)
	_active = true
	_shader_mat.set_shader_parameter("hovering", false)
	_pulse_once()
	queue_redraw()

# 悬停只淡入；抬升区划时先反变换到原地图坐标再查同一条边。
func set_hover_display(map: MapData, center: Vector2, size: float, period: float,
		shift: Vector2, lift: float, hidden: int, opacity: float) -> void:
	_center = center
	_hex_size = size
	_wrap_period_x = period
	_active = true
	visible = true
	preload("res://scripts/rendering/border_cells.gd").bind_field(_shader_mat, map, size)
	_shader_mat.set_shader_parameter("hovering", true)
	_shader_mat.set_shader_parameter("hidden_edges", hidden)
	_shader_mat.set_shader_parameter("opacity", opacity)
	_shader_mat.set_shader_parameter("lift_scale", lift)
	_shader_mat.set_shader_parameter("lift_shift", shift)
	_draw_shift = shift
	_draw_scale = lift
	queue_redraw()


func clear() -> void:
	_active = false
	queue_redraw()

func _draw() -> void:
	if not _active:
		return
	_shader_mat.set_shader_parameter("hex_size", _hex_size)
	_shader_mat.set_shader_parameter("selection_center", _center)
	_shader_mat.set_shader_parameter("wrap_period_x", _wrap_period_x)
	_shader_mat.set_shader_parameter("line_color", line_color)
	_shader_mat.set_shader_parameter("inner_color", inner_color)
	_shader_mat.set_shader_parameter("fill_color", fill_color)
	_shader_mat.set_shader_parameter("line_width", line_width * (1.0 + (_pulse_scale - 1.0) * 5.0))
	var extent := Vector2.ONE * (_hex_size * 1.7 * _draw_scale + line_width + 3.0)
	for offset in [0, -1, 1]:
		if offset != 0 and _wrap_period_x <= 0.0001:
			continue
		var center := _center + _draw_shift + Vector2(float(offset) * _wrap_period_x, 0.0)
		draw_rect(Rect2(center - extent, extent * 2.0), Color.WHITE)


func _pulse_once() -> void:
	if _pulse_tween != null and _pulse_tween.is_valid():
		_pulse_tween.kill()
	if UIAnimation.reduced_motion():
		_pulse_scale = 1.0
		return
	_pulse_scale = 1.10
	_pulse_tween = create_tween()
	_pulse_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_pulse_tween.tween_method(func(v: float) -> void:
		_pulse_scale = v
		queue_redraw()
	, 1.10, 1.0, 0.22)
