# data_overlay_district_borders.gd
# 行政区划地图（OverlayMode.MODE.ADMIN_DISTRICTS）的几何区划边界、治所官印星标与本国区名纸签层。
# 视觉层次：
#   - 本国省界：深墨手绘分隔线 + 省内侧水彩晕染内描边
#   - 外国省界：大幅降饱和压暗为极淡炭灰细线（仅在 DistrictHoverLayer 悬停外国区划时淡显详情）
#   - 治所徽章：本国首都（朱砂金环皇冠大星） / 本国行省治所（古铜官印星） / 外国治所（暗灰微标）
#   - 本国区名纸签：在各行政区质心绘制剪纸羊皮纸名牌（色标圆点 + 区划名）
class_name DataOverlayDistrictBorders
extends Node2D

const Palette = preload("res://scripts/ui/admin_district_palette.gd")

const MITER_INSET_RATIO: float = 0.57735027
const SEAM_WIDTH_RATIO: float = 0.115
const FOREIGN_SEAM_WIDTH_RATIO: float = 0.068
const BEVEL_WIDTH_RATIO: float = 0.30
const FOREIGN_BEVEL_WIDTH_RATIO: float = 0.16

const CAPITAL_SEAL_RING_RATIO: float = 0.62
const CAPITAL_SEAL_INNER_RATIO: float = 0.50
const CAPITAL_STAR_OUTER_RATIO: float = 0.48
const CAPITAL_STAR_INNER_RATIO: float = 0.21

const SEAT_OUTLINE_OUTER_RATIO: float = 0.46
const SEAT_OUTLINE_INNER_RATIO: float = 0.21
const SEAT_FILL_OUTER_RATIO: float = 0.36
const SEAT_FILL_INNER_RATIO: float = 0.16

const FOREIGN_PIN_OUTER_RATIO: float = 0.24
const FOREIGN_PIN_INNER_RATIO: float = 0.11

const SEAM_COLOR := Color(0.15, 0.10, 0.06, 0.92)
const UNCOVERED_SEAM_COLOR := Color(0.28, 0.22, 0.16, 0.60)
const FOREIGN_SEAM_COLOR := Color(0.15, 0.14, 0.13, 0.24)

const CAPITAL_RING_COLOR := Color(0.76, 0.24, 0.18, 0.96)
const CAPITAL_DISC_COLOR := Color(0.20, 0.12, 0.07, 0.94)
const CAPITAL_STAR_COLOR := Color(1.0, 0.88, 0.42, 1.0)

const STAR_OUTLINE_COLOR := Color(0.16, 0.09, 0.04, 0.96)
const STAR_FILL_COLOR := Color(0.95, 0.80, 0.38, 0.98)
const FOREIGN_PIN_COLOR := Color(0.46, 0.43, 0.39, 0.30)
const FOREIGN_PIN_OUTLINE := Color(0.12, 0.11, 0.10, 0.34)

const DISTRICT_PALETTE := Palette.SWATCHES

class _LabelCanvas extends Node2D:
	var labels: Array[Dictionary] = []
	var wrap_offsets: PackedFloat32Array = PackedFloat32Array([0.0])

	func _draw() -> void:
		if labels.is_empty():
			return
		var font: Font = ThemeDB.fallback_font
		if font == null:
			return
		for item in labels:
			var base_pos: Vector2 = item.get("pos", Vector2.ZERO)
			var text: String = String(item.get("text", ""))
			if text.is_empty():
				continue
			var swatch: Color = item.get("color", Color(0.7, 0.5, 0.3))
			var is_cap: bool = bool(item.get("is_capital", false))
			var font_size: int = 12 if is_cap else 11
			var text_sz: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
			var pad_x := 8.0
			var pad_y := 3.5
			var dot_w := 10.0
			var box_w := text_sz.x + pad_x * 2.0 + dot_w
			var box_h := maxf(text_sz.y, 14.0) + pad_y * 2.0
			for ox in wrap_offsets:
				var p := base_pos + Vector2(float(ox), 0.0)
				var rect := Rect2(p - Vector2(box_w * 0.5, box_h * 0.5), Vector2(box_w, box_h))
				var shadow_rect := Rect2(rect.position + Vector2(1.0, 2.0), rect.size)
				draw_rect(shadow_rect, Color(0.09, 0.06, 0.04, 0.32), true)
				var bg := Color(0.96, 0.93, 0.86, 0.92) if is_cap else Color(0.94, 0.90, 0.83, 0.86)
				draw_rect(rect, bg, true)
				var border_col := Color(0.68, 0.24, 0.18, 0.78) if is_cap else Color(0.28, 0.21, 0.15, 0.62)
				draw_rect(rect, border_col, false, 1.2)
				var dot_c := Vector2(rect.position.x + pad_x + 3.0, rect.position.y + box_h * 0.5)
				draw_circle(dot_c, 3.6, Color(0.16, 0.11, 0.07, 0.85))
				draw_circle(dot_c, 2.7, swatch)
				var baseline := Vector2(
					rect.position.x + pad_x + dot_w,
					rect.position.y + pad_y + font.get_ascent(font_size) - 1.0)
				draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
					Color(0.17, 0.12, 0.08, 0.96))


var _border_mesh_inst: MeshInstance2D
var _star_mesh_inst: MeshInstance2D
var _label_canvas: _LabelCanvas
var _wrap_period_x: float = 0.0
var _has_geometry: bool = false
var _border_edge_count: int = 0
var _capital_star_count: int = 0
var _cached_topology_hash: int = -1
var _cached_hex_size: float = -1.0
var _cached_wrap_x: float = -1.0

static var _white_tex: ImageTexture = null


static func _get_white_texture() -> ImageTexture:
	if _white_tex == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color(1.0, 1.0, 1.0, 1.0))
		_white_tex = ImageTexture.create_from_image(img)
	return _white_tex


static func palette_color(bucket: int) -> Color:
	return Palette.color_for_bucket(bucket)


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

	_label_canvas = _LabelCanvas.new()
	_label_canvas.name = "DistrictNameBanners"
	_label_canvas.z_index = 2
	add_child(_label_canvas)


func set_horizontal_wrap(period_x: float) -> void:
	_wrap_period_x = maxf(0.0, period_x)


func clear() -> void:
	_has_geometry = false
	_border_edge_count = 0
	_capital_star_count = 0
	_cached_topology_hash = -1
	if _border_mesh_inst != null:
		_border_mesh_inst.mesh = null
	if _star_mesh_inst != null:
		_star_mesh_inst.mesh = null
	if _label_canvas != null:
		_label_canvas.labels.clear()
		_label_canvas.queue_redraw()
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

	var hs := maxf(1.0, hex_size)
	var topo_hash := int(district_data.get("topology_hash", 0))
	if topo_hash > 0 and _has_geometry and topo_hash == _cached_topology_hash \
			and is_equal_approx(hs, _cached_hex_size) \
			and is_equal_approx(_wrap_period_x, _cached_wrap_x):
		visible = true
		return {"edges": _border_edge_count, "stars": _capital_star_count}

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
	var d_foreign: PackedByteArray = district_data.get("district_is_foreign", PackedByteArray())
	var cell_dids: PackedInt32Array = district_data.get("cell_district_id", PackedInt32Array())
	var cell_owners: PackedInt32Array = district_data.get("cell_owner_slot", PackedInt32Array())
	var centers: PackedInt32Array = district_data.get("district_center_cells", PackedInt32Array())
	var district_ids: PackedInt32Array = district_data.get("district_ids", PackedInt32Array())
	var district_names: PackedStringArray = district_data.get("district_name_overrides", PackedStringArray())
	var capital_cells: PackedInt32Array = district_data.get("country_capital_cells", PackedInt32Array())
	var settlement_names: Dictionary = district_data.get("settlement_names_by_cell", {})
	var player_slot := int(district_data.get("player_slot", -1))
	if d_valid.size() < n:
		clear()
		return stats

	var capital_set: Dictionary = {}
	for cap_c in capital_cells:
		if int(cap_c) >= 0:
			capital_set[int(cap_c)] = true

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
	var f_seam_w := hs * FOREIGN_SEAM_WIDTH_RATIO
	var f_seam_miter := f_seam_w * MITER_INSET_RATIO
	var bevel_w := hs * BEVEL_WIDTH_RATIO
	var bevel_miter := bevel_w * MITER_INSET_RATIO
	var f_bevel_w := hs * FOREIGN_BEVEL_WIDTH_RATIO
	var f_bevel_miter := f_bevel_w * MITER_INSET_RATIO

	var b_verts := PackedVector2Array()
	var b_colors := PackedColorArray()
	var b_indices := PackedInt32Array()
	var edge_count := 0

	var centroid_sum_by_did: Dictionary = {}
	var centroid_cnt_by_did: Dictionary = {}
	var bucket_by_did: Dictionary = {}

	for tile_ox in tile_offsets:
		var is_primary_tile := is_zero_approx(float(tile_ox))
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
			var is_for := (idx < d_foreign.size() and d_foreign[idx] != 0)
			var base_col := palette_color(bucket)
			if is_for:
				var luma := base_col.r * 0.299 + base_col.g * 0.587 + base_col.b * 0.114
				base_col = Color(lerpf(luma, base_col.r, 0.15) * 0.35,
					lerpf(luma, base_col.g, 0.15) * 0.35,
					lerpf(luma, base_col.b, 0.15) * 0.35, 1.0)
			var bevel_alpha := 0.11 if is_for else 0.44
			var bevel_inner_col := Color(base_col.r * 0.42, base_col.g * 0.42, base_col.b * 0.42, bevel_alpha)
			var bevel_fade_col := Color(base_col.r * 0.42, base_col.g * 0.42, base_col.b * 0.42, 0.0)

			var center: Vector2 = HexUtils.cube_to_world(cell.q, cell.r, hs) + tile_shift
			if is_primary_tile and not is_for and did > 0:
				centroid_sum_by_did[did] = Vector2(centroid_sum_by_did.get(did, Vector2.ZERO)) + center
				centroid_cnt_by_did[did] = int(centroid_cnt_by_did.get(did, 0)) + 1
				bucket_by_did[did] = bucket

			var base_n := idx * 6
			var bw := f_bevel_w if is_for else bevel_w
			var bm := f_bevel_miter if is_for else bevel_miter
			var sw := f_seam_w if is_for else seam_w
			var sm := f_seam_miter if is_for else seam_miter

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

				if did > 0:
					var q0 := p0 + inward * bw + along * bm
					var q1 := p1 + inward * bw - along * bm
					_append_quad(b_verts, b_colors, b_indices,
						p0, p1, q0, q1,
						bevel_inner_col, bevel_inner_col, bevel_fade_col, bevel_fade_col)

				var is_internal_border := nb_valid and nb_owner == owner and nb_did != did
				if is_internal_border:
					var s0 := p0 + inward * sw + along * sm
					var s1 := p1 + inward * sw - along * sm
					var seam_col := FOREIGN_SEAM_COLOR if is_for \
						else (SEAM_COLOR if (did > 0 or nb_did > 0) else UNCOVERED_SEAM_COLOR)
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

	# 3. 治所徽章（本国首都朱砂金环皇冠大星 / 本国省会官印金星 / 外国暗灰微标）
	var s_verts := PackedVector2Array()
	var s_colors := PackedColorArray()
	var s_indices := PackedInt32Array()
	var star_count := 0
	var seen_centers: Dictionary = {}
	var center_by_did: Dictionary = {}
	var name_by_did: Dictionary = {}
	for i in range(mini(district_ids.size(), centers.size())):
		var did_i := int(district_ids[i])
		var c_i := int(centers[i])
		center_by_did[did_i] = c_i
		if i < district_names.size():
			name_by_did[did_i] = String(district_names[i]).strip_edges()

	for c_val in centers:
		var c := int(c_val)
		if c < 0 or c >= n or d_valid[c] == 0 or seen_centers.has(c):
			continue
		var cell = cells[c]
		if cell == null:
			continue
		seen_centers[c] = true
		star_count += 1
		var is_for_c := (c < d_foreign.size() and d_foreign[c] != 0)
		var is_cap_c := not is_for_c and capital_set.has(c)
		var base_pos: Vector2 = HexUtils.cube_to_world(cell.q, cell.r, hs)
		for tile_ox in tile_offsets:
			var pos := base_pos + Vector2(float(tile_ox), 0.0)
			if is_for_c:
				_append_disc(s_verts, s_colors, s_indices, pos, hs * FOREIGN_PIN_OUTER_RATIO, FOREIGN_PIN_OUTLINE, 10)
				_append_disc(s_verts, s_colors, s_indices, pos, hs * FOREIGN_PIN_INNER_RATIO, FOREIGN_PIN_COLOR, 10)
			elif is_cap_c:
				_append_disc(s_verts, s_colors, s_indices, pos, hs * CAPITAL_SEAL_RING_RATIO, CAPITAL_RING_COLOR, 18)
				_append_disc(s_verts, s_colors, s_indices, pos, hs * CAPITAL_SEAL_INNER_RATIO, CAPITAL_DISC_COLOR, 18)
				_append_star(s_verts, s_colors, s_indices, pos,
					hs * CAPITAL_STAR_OUTER_RATIO, hs * CAPITAL_STAR_INNER_RATIO, CAPITAL_STAR_COLOR)
			else:
				_append_star(s_verts, s_colors, s_indices, pos,
					hs * SEAT_OUTLINE_OUTER_RATIO, hs * SEAT_OUTLINE_INNER_RATIO, STAR_OUTLINE_COLOR)
				_append_star(s_verts, s_colors, s_indices, pos,
					hs * SEAT_FILL_OUTER_RATIO, hs * SEAT_FILL_INNER_RATIO, STAR_FILL_COLOR)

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

	# 4. 本国行政区名纸签（仅渲染本国区划，外国区名留给悬停探查层按需淡显）
	var banner_list: Array[Dictionary] = []
	if player_slot >= 0:
		for did_key in centroid_cnt_by_did.keys():
			var did := int(did_key)
			var cnt := int(centroid_cnt_by_did[did])
			if cnt <= 0:
				continue
			var centroid := Vector2(centroid_sum_by_did[did]) / float(cnt)
			var c_cell := int(center_by_did.get(did, -1))
			var is_cap := capital_set.has(c_cell)
			if c_cell >= 0 and c_cell < n and cells[c_cell] != null:
				var seat_pos := HexUtils.cube_to_world(cells[c_cell].q, cells[c_cell].r, hs)
				if centroid.distance_to(seat_pos) < hs * 0.95:
					centroid = seat_pos + Vector2(0.0, hs * 0.92)
			var label_txt := String(name_by_did.get(did, ""))
			if label_txt.is_empty():
				var sname := String(settlement_names.get(c_cell, ""))
				if is_cap:
					label_txt = "首都直辖区" if sname.is_empty() else ("%s直辖区" % sname)
				else:
					label_txt = ("第 %d 行政区" % did) if sname.is_empty() else ("%s行政区" % sname)
			banner_list.append({
				"pos": centroid,
				"text": label_txt,
				"color": palette_color(int(bucket_by_did.get(did, 1))),
				"is_capital": is_cap,
			})
	_label_canvas.labels = banner_list
	_label_canvas.wrap_offsets = tile_offsets
	_label_canvas.queue_redraw()

	_border_edge_count = edge_count
	_capital_star_count = star_count
	_has_geometry = b_verts.size() > 0 or s_verts.size() > 0
	_cached_topology_hash = topo_hash
	_cached_hex_size = hs
	_cached_wrap_x = _wrap_period_x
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


static func _append_disc(
	verts: PackedVector2Array,
	colors: PackedColorArray,
	indices: PackedInt32Array,
	center: Vector2,
	radius: float,
	col: Color,
	segments: int = 14
) -> void:
	var center_idx := verts.size()
	verts.append(center)
	colors.append(col)
	for i in range(segments):
		var ang := float(i) * (TAU / float(segments))
		verts.append(center + Vector2(cos(ang), sin(ang)) * radius)
		colors.append(col)
	for i in range(segments):
		indices.append(center_idx)
		indices.append(center_idx + 1 + i)
		indices.append(center_idx + 1 + ((i + 1) % segments))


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
