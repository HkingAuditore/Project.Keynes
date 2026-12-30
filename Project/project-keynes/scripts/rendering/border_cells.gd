extends RefCounted

# 每格一张包围四边形。UV 符号标记四角，绝对值编码六边掩码和样式。
const CORNERS := [Vector2(-1,-1), Vector2(1,-1), Vector2(1,1), Vector2(-1,1)]
var verts := PackedVector2Array()
var uvs := PackedVector2Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()


static func bind_field(mat: ShaderMaterial, map: MapData, size: float) -> void:
	mat.set_shader_parameter("hex_size", size)
	if map.has_meta(&"display_border_field"):
		map.get_meta(&"display_border_field").bind(mat)
	else:
		mat.set_shader_parameter("border_field", null)
		mat.set_shader_parameter("warp_scale", 0.0)


func add(center: Vector2, size: float, mask: int, color: Color, style := 0) -> void:
	var start := verts.size()
	var code := Vector2(mask + 1, style + 1)
	for corner: Vector2 in CORNERS:
		verts.append(center + corner * (size * 1.7))
		uvs.append(corner * code)
		colors.append(color)
	indices.append_array(PackedInt32Array([start, start+1, start+2, start, start+2, start+3]))


func build() -> ArrayMesh:
	if verts.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
