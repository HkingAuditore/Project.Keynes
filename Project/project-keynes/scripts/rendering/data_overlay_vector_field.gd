# data_overlay_vector_field.gd
# 风向 / 洋流地图 Overlay 的动态矢量箭头层（作为 DataOverlayLayer 的子节点）。
# 使用单个共享 MultiMesh + 最多 3 个水平环绕 MultiMeshInstance2D，
# 在每个有效六边形格中心绘制带沿流向动画的矢量箭头。
class_name DataOverlayVectorField
extends Node2D

const ARROW_SHADER_PATH: String = "res://shaders/data_overlay_vector_arrow.gdshader"
const ARROW_QUAD_WIDTH_FACTOR: float = 1.65
const ARROW_QUAD_HEIGHT_FACTOR: float = 0.96
const MIN_VECTOR_MAG: float = 0.0001

var _multimesh: MultiMesh
var _instances: Array[MultiMeshInstance2D] = []
var _material: ShaderMaterial
var _wrap_period_x: float = 0.0
var _hex_size: float = 22.0
var _has_valid_shader: bool = false
var _active_count: int = 0
var _mode: int = OverlayMode.MODE.NONE
var _cached_map_id: int = -1
var _cached_cell_revision: int = -1
var _cached_hex_size: float = -1.0
var _cell_centers: PackedVector2Array = PackedVector2Array()


func _ready() -> void:
	visible = false
	_ensure_nodes()


func _ensure_nodes() -> void:
	if _multimesh != null:
		return
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_2D
	_multimesh.use_custom_data = true
	_multimesh.mesh = _build_unit_arrow_quad()

	var sh := load(ARROW_SHADER_PATH) as Shader
	if sh == null:
		push_warning("DataOverlayVectorField: failed to load shader '%s'" % ARROW_SHADER_PATH)
		_has_valid_shader = false
		return
	_material = ShaderMaterial.new()
	_material.shader = sh
	_material.set_shader_parameter("base_alpha", 0.92)
	_material.set_shader_parameter("anim_speed_scale", 1.0)
	_has_valid_shader = true
	_rebuild_wrap_instances()


func set_horizontal_wrap(period_x: float) -> void:
	var clamped := maxf(0.0, period_x)
	if is_equal_approx(_wrap_period_x, clamped) and not _instances.is_empty():
		return
	_wrap_period_x = clamped
	if _multimesh != null and _has_valid_shader:
		_rebuild_wrap_instances()


func set_alpha(v: float) -> void:
	if _material != null:
		_material.set_shader_parameter("base_alpha", clampf(v, 0.0, 1.0))


func has_arrows() -> bool:
	return _has_valid_shader and _active_count > 0 and OverlayMode.is_vector(_mode)


func active_arrow_count() -> int:
	return _active_count


func clear() -> void:
	_active_count = 0
	_mode = OverlayMode.MODE.NONE
	if _multimesh != null:
		_multimesh.visible_instance_count = 0
	visible = false


func update_from_map(map: MapData, mode: int, hex_size: float) -> bool:
	_ensure_nodes()
	if not _has_valid_shader or map == null or not OverlayMode.is_vector(mode):
		clear()
		return false

	_mode = mode
	_hex_size = maxf(1.0, hex_size)
	_ensure_cell_centers(map, _hex_size)

	var n_cells: int = mini(map.cell_count(), _cell_centers.size())
	if n_cells <= 0:
		clear()
		return false

	var is_ocean := (mode == OverlayMode.MODE.OCEAN_CURRENT_DIR)
	var vx_arr: PackedFloat32Array = map.ocean_current_x_arr if is_ocean else map.wind_x_arr
	var vy_arr: PackedFloat32Array = map.ocean_current_y_arr if is_ocean else map.wind_y_arr
	var speed_arr: PackedFloat32Array = PackedFloat32Array() if is_ocean else map.wind_speed_arr
	var is_water_arr: PackedByteArray = map.is_water_arr
	var norm_max: float = DataOverlayBaker.OCEAN_CURRENT_NORM_MAX if is_ocean \
		else DataOverlayBaker.WIND_SPEED_NORM_MAX
	var mode_flag: float = 1.0 if is_ocean else 0.0

	if _multimesh.instance_count < n_cells:
		_multimesh.instance_count = n_cells

	var quad_scale := Vector2(
		_hex_size * ARROW_QUAD_WIDTH_FACTOR,
		_hex_size * ARROW_QUAD_HEIGHT_FACTOR
	)
	var written: int = 0
	var vx_n := vx_arr.size()
	var vy_n := vy_arr.size()
	var sp_n := speed_arr.size()
	var water_n := is_water_arr.size()

	for idx in range(n_cells):
		if is_ocean and (idx >= water_n or is_water_arr[idx] == 0):
			continue
		if idx >= vx_n or idx >= vy_n:
			continue
		var vx: float = vx_arr[idx]
		var vy: float = vy_arr[idx]
		if is_nan(vx) or is_nan(vy) or is_inf(vx) or is_inf(vy):
			continue
		var mag: float = sqrt(vx * vx + vy * vy)
		if mag < MIN_VECTOR_MAG:
			continue
		var intensity: float
		if is_ocean:
			intensity = clampf(mag / norm_max, 0.0, 1.0)
		else:
			var sp: float = speed_arr[idx] if idx < sp_n else mag
			if is_nan(sp) or is_inf(sp) or sp <= MIN_VECTOR_MAG:
				sp = mag
			intensity = clampf(sp / norm_max, 0.0, 1.0)

		var angle: float = atan2(vy, vx)
		var center: Vector2 = _cell_centers[idx]
		var xform := Transform2D(angle, quad_scale, 0.0, center)
		_multimesh.set_instance_transform_2d(written, xform)
		var phase: float = fposmod(float(idx) * 0.61803398875, 1.0)
		_multimesh.set_instance_custom_data(written, Color(intensity, phase, mode_flag, 1.0))
		written += 1

	_active_count = written
	_multimesh.visible_instance_count = written
	visible = written > 0
	return written > 0


func _ensure_cell_centers(map: MapData, hex_size: float) -> void:
	var map_id := map.get_instance_id()
	var rev := map.cell_index_revision
	if _cached_map_id == map_id and _cached_cell_revision == rev \
			and is_equal_approx(_cached_hex_size, hex_size) \
			and _cell_centers.size() == map.cell_count():
		return
	var n: int = map.cell_count()
	_cell_centers.resize(n)
	for idx in range(n):
		var cell: HexCell = map.cell_at(idx)
		if cell != null:
			_cell_centers[idx] = HexUtils.cube_to_world(cell.q, cell.r, hex_size)
		else:
			_cell_centers[idx] = Vector2.ZERO
	_cached_map_id = map_id
	_cached_cell_revision = rev
	_cached_hex_size = hex_size


func _rebuild_wrap_instances() -> void:
	for inst in _instances:
		if is_instance_valid(inst):
			inst.queue_free()
	_instances.clear()
	var offsets: Array[float] = [0.0]
	if _wrap_period_x > 0.0001:
		offsets = [-_wrap_period_x, 0.0, _wrap_period_x]
	for i in range(offsets.size()):
		var mmi := MultiMeshInstance2D.new()
		mmi.name = "VectorArrows_%d" % i
		mmi.multimesh = _multimesh
		mmi.material = _material
		mmi.texture = DataOverlayBaker.get_empty_texture()
		mmi.position = Vector2(offsets[i], 0.0)
		add_child(mmi)
		_instances.append(mmi)


static func _build_unit_arrow_quad() -> ArrayMesh:
	var verts := PackedVector2Array([
		Vector2(-0.5, -0.5),
		Vector2(0.5, -0.5),
		Vector2(0.5, 0.5),
		Vector2(-0.5, 0.5),
	])
	var uvs := PackedVector2Array([
		Vector2(0.0, 0.0),
		Vector2(1.0, 0.0),
		Vector2(1.0, 1.0),
		Vector2(0.0, 1.0),
	])
	var indices := PackedInt32Array([0, 1, 2, 0, 2, 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
