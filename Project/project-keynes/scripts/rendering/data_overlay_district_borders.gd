# data_overlay_district_borders.gd
# 行政区划地图（OverlayMode.MODE.ADMIN_DISTRICTS）的几何区划边界与治所星标层。
# 仿造经典 P 社（EU4 / Victoria 3 / CK3）省级区划图视觉层次：
#   - 内部省界：深墨色细分隔线 + 省内侧柔和深色内描边（比国界线更细，层级清晰）
#   - 治所格（center_cell）：深墨描边金色五角星徽章
# 作为 DataOverlayLayer 的子节点管理，仅在 ADMIN_DISTRICTS 模式可见。
class_name DataOverlayDistrictBorders
extends Node2D

const MITER_INSET_RATIO: float = 0.57735027
const SEAM_WIDTH_RATIO: float = 0.105
const BEVEL_WIDTH_RATIO: float = 0.28
const STAR_OUTLINE_OUTER_RATIO: float = 0.54
const STAR_OUTLINE_INNER_RATIO: float = 0.25
const STAR_FILL_OUTER_RATIO: float = 0.42
const STAR_FILL_INNER_RATIO: float = 0.185

const SEAM_COLOR := Color(0.16, 0.11, 0.07, 0.90)
const UNCOVERED_SEAM_COLOR := Color(0.28, 0.22, 0.16, 0.62)
const STAR_OUTLINE_COLOR := Color(0.16, 0.09, 0.04, 0.96)
const STAR_FILL_COLOR := Color(0.98, 0.84, 0.36, 1.0)

## 与 data_overlay.gdshader 的 DISTRICT_COLORS 严格同步（16 色手绘水彩纸面制图色板）。
const DISTRICT_PALETTE: Array[Color] = [
	Color(0.74, 0.36, 0.30),  # 1  朱砂赭红
	Color(0.32, 0.50, 0.70),  # 2  石青蓝
	Color(0.40, 0.62, 0.43),  # 3  鼠尾草绿
	Color(0.80, 0.62, 0.28),  # 4  琥珀黄铜
	Color(0.56, 0.40, 0.64),  # 5  绛梅紫
	Color(0.28, 0.58, 0.58),  # 6  松石青
	Color(0.76, 0.48, 0.28),  # 7  焦赭橙
	Color(0.45, 0.54, 0.68),  # 8  烟灰蓝
	Color(0.60, 0.64, 0.34),  # 9  苔藓橄榄
	Color(0.74, 0.46, 0.54),  # 10 干玫瑰粉
	Color(0.32, 0.55, 0.45),  # 11 松针绿
	Color(0.66, 0.35, 0.43),  # 12 茜草红
	Color(0.40, 0.62, 0.72),  # 13 霁天青
	Color(0.68, 0.55, 0.38),  # 14 古铜棕
	Color(0.52, 0.46, 0.70),  # 15 紫藤灰
	Color(0.52, 0.68, 0.52),  # 16 青玉绿
]

var _border_mesh_inst: MeshInstance2D
var _star_mesh_inst: MeshInstance2D
var _wrap_period_x: float = 0.0
var _has_geometry: bool = false
var _border_edge_count: int = 0
var _capital_star_count: int = 0

static var _white_tex: ImageTexture = null


static func _get_white_texture() -> ImageTexture:
	if _white_tex == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color(1.0, 1.0, 1.0, 1.0))
		_white_tex = ImageTexture.create_from_image(img)
	return _white_tex


static func palette_color(bucket: int) -> Color:
	if bucket <= 0:
		return Color(0.54, 0.51, 0.46)
	return DISTRICT_PALETTE[(bucket - 1) % DISTRICT_PALETTE.size()]


func _ready() -> void:
	visible = false
	_ensure_nodes()


func _ensure_nodes() -> void:
	if _border_mesh_inst != null:
		return
	_border_mesh_inst = MeshInstance2D.new()
	_border_mesh_inst.name = "DistrictBorderMesh"
	_border_mesh_inst.texture = _get_white_texture()
	add_child(_border_mesh_inst)

	_star_mesh_inst = MeshInstance2D.new()
	_star_mesh_inst.name = "DistrictCapitalStars"
	_star_mesh_inst.texture = _get_white_texture()
	_star_mesh_inst.z_index = 1
	add_child(_star_mesh_inst)


func set_horizontal_wrap(period_x: float) -> void:
	_wrap_period_x = maxf(0.0, period_x)


func clear() -> void:
	_has_geometry = false
	_border_edge_count = 0
	_capital_star_count = 0
	if _border_mesh_inst != null:
		_border_mesh_inst.mesh = null
	if _star_mesh_inst != null:
		_star_mesh_inst.mesh = null
	visible = false


func has_geometry() -> bool:
	return _has_geometry


func border_edge_count() -> int:
	return _border_edge_count


func capital_star_count() -> int:
	return _capital_star_count


func rebuild(map: MapData, district_data: Dictionary, hex_size: float = 22.0) -> Dictionary:
	_ensure_nodes()
	var stats := {"edges": 0, "stars": 0}
	if map == null or district_data.is_empty() or not bool(district_data.get("ok", false)):
		clear()
		return stats
	var cells: Array = map.iter_cells()
	var n: int = cells.size()
	if n <= 0:
		clear()
		return stats
	var neighbors: PackedInt32Array = map.neighbor_indices_packed()
	if neighbors.size() < n * 6:
		clear()
		return stats

	var d_valid: PackedByteArray = district_data.get("district_valid", PackedByteArray())
	var d_buckets: PackedByteArray = district_data.get("district_buckets", PackedByteArray())
	var cell_dids: PackedInt32Array = district_data.get("cell_district_id", PackedInt32Array())
	var cell_owners: PackedInt32Array = district_data.get("cell_owner_slot", PackedInt32Array())
	var centers: PackedInt32Array = district_data.get("district_center_cells", PackedInt32Array())
	if d_valid.size() < n:
		clear()
		return stats

	var hs := maxf(1.0, hex_size)
	var corners := PackedVector2Array()
	corners.resize(6)
	for i in range(6):
		var ang: float = deg_to_rad(60.0 * float(i) - 30.0)
		corners[i] = Vector2(cos(ang), sin(ang)) * hs

	var tile_offsets := PackedFloat32Array([0.0])
	if _wrap_period_x > 0.0001:
		tile_offsets = PackedFloat32Array([-_wrap_period_x, 0.0, _wrap_period_x])

	var seam_w := hs * SEAM_WIDTH_RATIO
	var seam_miter := seam_w * MITER_INSET_RATIO
	var bevel_w := hs * BEVEL_WIDTH_RATIO
	var bevel_miter := bevel_w * MITER_INSET_RATIO

	var b_verts := PackedVector2Array()
	var b_colors := PackedColorArray()
	var b_indices := PackedInt32Array()
	var edge_count := 0

	for tile_ox in tile_offsets:
		var tile_shift := Vector2(float(tile_ox), 0.0)
		for idx in range(n):
			if d_valid[idx] == 0:
				continue
			var cell = cells[idx]
			if cell == null:
				continue
			var did := int(cell_dids[idx]) if idx < cell_dids.size() else -1
			var owner := int(cell_owners[idx]) if idx < cell_owners.size() else -1
			var bucket := int(d_buckets[idx]) if idx < d_buckets.size() else 0
			var base_col := palette_color(bucket)
			var bevel_inner_col := Color(base_col.r * 0.44, base_col.g * 0.44, base_col.b * 0.44, 0.36)
			var bevel_fade_col := Color(base_col.r * 0.44, base_col.g * 0.44, base_col.b * 0.44, 0.0)

			var center: Vector2 = HexUtils.cube_to_world(cell.q, cell.r, hs) + tile_shift
			var base_n := idx * 6
			for d in range(6):
				var nb := int(neighbors[base_n + d])
				var nb_valid := nb >= 0 and nb < n and d_valid[nb] != 0
				var nb_did := int(cell_dids[nb]) if (nb_valid and nb < cell_dids.size()) else -1
				var nb_owner := int(cell_owners[nb]) if (nb_valid and nb < cell_owners.size()) else -1
				if nb_valid and nb_owner == owner and nb_did == did:
					continue

				var va := (6 - d) % 6
				var p0: Vector2 = center + corners[va]
				var p1: Vector2 = center + corners[(va + 1) % 6]
				var edge_vec := p1 - p0
				var edge_len := edge_vec.length()
				if edge_len < 0.0001:
					continue
				var along := edge_vec / edge_len
				var inward := (center - (p0 + p1) * 0.5).normalized()

				# 1. 柔和的省内侧深色内描边（经典 P 社省份立体边缘感）
				if did > 0:
					var q0 := p0 + inward * bevel_w + along * bevel_miter
					var q1 := p1 + inward * bevel_w - along * bevel_miter
					_append_quad(b_verts, b_colors, b_indices,
						p0, p1, q0, q1,
						bevel_inner_col, bevel_inner_col, bevel_fade_col, bevel_fade_col)

				# 2. 内部省界深墨细线（同国相邻不同区划，或区划与散地之间；外侧国界由 CountryBorderLayer 负责）
				var is_internal_border := nb_valid and nb_owner == owner and nb_did != did
				if is_internal_border:
					var s0 := p0 + inward * seam_w + along * seam_miter
					var s1 := p1 + inward * seam_w - along * seam_miter
					var seam_col := SEAM_COLOR if (did > 0 or nb_did > 0) else UNCOVERED_SEAM_COLOR
					_append_quad(b_verts, b_colors, b_indices,
						p0, p1, s0, s1,
						seam_col, seam_col, seam_col, seam_col)
					edge_count += 1

	if b_verts.size() > 0:
		var b_mesh := ArrayMesh.new()
		var b_arrays := []
		b_arrays.resize(Mesh.ARRAY_MAX)
		b_arrays[Mesh.ARRAY_VERTEX] = b_verts
		b_arrays[Mesh.ARRAY_COLOR] = b_colors
		b_arrays[Mesh.ARRAY_INDEX] = b_indices
		b_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, b_arrays)
		_border_mesh_inst.mesh = b_mesh
	else:
		_border_mesh_inst.mesh = null

	# 3. 治所金色五角星徽章（深墨描边 + 亮金填充）
	var s_verts := PackedVector2Array()
	var s_colors := PackedColorArray()
	var s_indices := PackedInt32Array()
	var star_count := 0
	var seen_centers: Dictionary = {}
	for c_val in centers:
		var c := int(c_val)
		if c < 0 or c >= n or d_valid[c] == 0 or seen_centers.has(c):
			continue
		var cell = cells[c]
		if cell == null:
			continue
		seen_centers[c] = true
		star_count += 1
		var base_pos: Vector2 = HexUtils.cube_to_world(cell.q, cell.r, hs)
		for tile_ox in tile_offsets:
			var pos := base_pos + Vector2(float(tile_ox), 0.0)
			_append_star(s_verts, s_colors, s_indices, pos,
				hs * STAR_OUTLINE_OUTER_RATIO, hs * STAR_OUTLINE_INNER_RATIO, STAR_OUTLINE_COLOR)
			_append_star(s_verts, s_colors, s_indices, pos,
				hs * STAR_FILL_OUTER_RATIO, hs * STAR_FILL_INNER_RATIO, STAR_FILL_COLOR)

	if s_verts.size() > 0:
		var s_mesh := ArrayMesh.new()
		var s_arrays := []
		s_arrays.resize(Mesh.ARRAY_MAX)
		s_arrays[Mesh.ARRAY_VERTEX] = s_verts
		s_arrays[Mesh.ARRAY_COLOR] = s_colors
		s_arrays[Mesh.ARRAY_INDEX] = s_indices
		s_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s_arrays)
		_star_mesh_inst.mesh = s_mesh
	else:
		_star_mesh_inst.mesh = null

	_border_edge_count = edge_count
	_capital_star_count = star_count
	_has_geometry = b_verts.size() > 0 or s_verts.size() > 0
	visible = _has_geometry
	stats["edges"] = edge_count
	stats["stars"] = star_count
	return stats


static func _append_quad(
	verts: PackedVector2Array,
	colors: PackedColorArray,
	indices: PackedInt32Array,
	p0: Vector2, p1: Vector2, q0: Vector2, q1: Vector2,
	c_p0: Color, c_p1: Color, c_q0: Color, c_q1: Color
) -> void:
	var base := verts.size()
	verts.append(p0)
	verts.append(p1)
	verts.append(q1)
	verts.append(q0)
	colors.append(c_p0)
	colors.append(c_p1)
	colors.append(c_q1)
	colors.append(c_q0)
	indices.append(base)
	indices.append(base + 1)
	indices.append(base + 2)
	indices.append(base)
	indices.append(base + 2)
	indices.append(base + 3)


static func _append_star(
	verts: PackedVector2Array,
	colors: PackedColorArray,
	indices: PackedInt32Array,
	center: Vector2,
	outer_r: float,
	inner_r: float,
	col: Color
) -> void:
	var center_idx := verts.size()
	verts.append(center)
	colors.append(col)
	var pts := 10
	for i in range(pts):
		var r := outer_r if (i % 2 == 0) else inner_r
		var ang := -PI * 0.5 + float(i) * (TAU / float(pts))
		verts.append(center + Vector2(cos(ang), sin(ang)) * r)
		colors.append(col)
	for i in range(pts):
		var a := center_idx + 1 + i
		var b := center_idx + 1 + ((i + 1) % pts)
		indices.append(center_idx)
		indices.append(a)
		indices.append(b)
