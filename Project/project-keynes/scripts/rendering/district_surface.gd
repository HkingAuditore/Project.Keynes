extends Node2D

# VERTEX 始终是抬升前的世界坐标，只有绘制矩阵跟随动画，扭曲场不随动画滑动。
const Cells = preload("res://scripts/rendering/border_cells.gd")
var mat: ShaderMaterial
var mesh: ArrayMesh
var offsets := PackedFloat32Array()
var transform_local := Transform2D.IDENTITY


func _init() -> void:
	mat = MaterialSyncHub.create_runtime_material(&"district_surface", preload("res://shaders/district_surface.gdshader"))
	material = mat
	show_behind_parent = true


func present(layer, geometry: ArrayMesh, copies: PackedFloat32Array, xform := Transform2D.IDENTITY,
		alpha := 1.0, fill := 0.15, is_shadow := false) -> void:
	mesh = geometry
	visible = mesh != null
	if not visible:
		return
	offsets = copies
	transform_local = xform
	Cells.bind_field(mat, layer._map, layer._hex_size)
	mat.set_shader_parameter("opacity", alpha)
	mat.set_shader_parameter("fill_alpha", fill)
	mat.set_shader_parameter("shadow", is_shadow)
	queue_redraw()


func _draw() -> void:
	if mesh == null:
		return
	for ox in offsets:
		draw_mesh(mesh, CountryBorderLayer.get_white_texture(),
			transform_local.translated(Vector2(ox, 0.0)))
