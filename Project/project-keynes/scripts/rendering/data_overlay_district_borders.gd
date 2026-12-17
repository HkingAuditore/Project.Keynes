# data_overlay_district_borders.gd
# 行政区划地图（OverlayMode.MODE.ADMIN_DISTRICTS）的几何区划边界、治所剪纸印章与本国区名纸签层。
# 视觉层次：
#   - 本国省界：深墨手绘分隔线 + 省内侧水彩晕染内描边
#   - 外国省界：大幅降饱和压暗为极淡炭灰细线（仅在 DistrictHoverLayer 悬停外国区划时淡显详情）
#   - 治所徽章：本国治所（彩铅剪纸行政中心印章） / 外国治所（暗灰微标）
#   - 本国区名纸签：在各行政区质心绘制剪纸羊皮纸名牌（色标圆点 + 区划名）
class_name DataOverlayDistrictBorders
extends Node2D

const Palette = preload("res://scripts/ui/admin_district_palette.gd")
const TagTexture: Texture2D = preload("res://assets/ui/paper_aux_v1/cut_tag_v1.tres")
const SHADER_PATH: String = "res://shaders/district_border.gdshader"

# 区划纸签压过填色(5)与悬停(8)，留在选中高亮(10)和战争迷雾(12)之下。
# 聚落地名在 HUD 上合成，画面上仍盖住这些纸签。
const DISTRICT_BANNER_Z_INDEX: int = 9

const MITER_INSET_RATIO: float = 0.57735027
const RIBBON_WIDTH_RATIO: float = 0.55
const OUTER_BLEED_RATIO: float = 0.14

# 内部省界单侧屏幕半宽（双侧合计约 2.3px @ zoom=1，随缩放轻微增长并夹限），
# 始终比外圈国界（CountryBorderLayer）更细、更克制。
const SEAM_SCREEN_HALF_WIDTH: float = 1.15
const SEAM_WIDTH_ZOOM_EXP: float = 0.20
const SEAM_SCREEN_HALF_MIN: float = 0.75
const SEAM_SCREEN_HALF_MAX: float = 1.75
const SEAM_WORLD_CAP_RATIO: float = 0.08

# 省内侧柔和的水彩收边宽度（屏幕空间次线性缩放，并限制不超过六角半径的 24%）。
const BEVEL_SCREEN_WIDTH: float = 3.8
const BEVEL_WIDTH_ZOOM_EXP: float = 0.24
const BEVEL_SCREEN_MIN: float = 2.2
const BEVEL_SCREEN_MAX: float = 6.5
const BEVEL_WORLD_CAP_RATIO: float = 0.24

const SEAT_ICON_RATIO: float = 1.30
const FOREIGN_SEAT_ICON_RATIO: float = 0.62

const BANNER_FONT_SIZE: int = 15
const BANNER_CAPITAL_FONT_SIZE: int = 17
const BANNER_PAD_X: float = 10.0
const BANNER_PAD_Y: float = 4.0
const BANNER_DOT_W: float = 10.0
const BANNER_EXPAND_X: float = 11.0
const BANNER_EXPAND_Y: float = 13.0
const BANNER_SEAT_CLEARANCE_RATIO: float = 1.38

const FOREIGN_PIN_COLOR := Color(0.46, 0.43, 0.39, 0.30)

const DISTRICT_PALETTE := Palette.SWATCHES

# Rectangles include the paper texture's margins and use world coordinates.
# Keep the horizontal alignment with the district even when seats are adjacent.
static func place_banner(candidate: Rect2, occupied: Array[Rect2]) -> Rect2:
	for step in occupied.size() + 1:
		var y := candidate.position.y
		for previous in occupied:
			if previous.intersects(candidate):
				y = maxf(y, previous.end.y)
		if y == candidate.position.y:
			break
		candidate.position.y = y
	return candidate


class _LabelCanvas extends Node2D:
	var labels: Array[Dictionary] = []
	var wrap_offsets: PackedFloat32Array = PackedFloat32Array([0.0])
	var _tag_style: StyleBoxTexture
	var _last_canvas_transform := Transform2D.IDENTITY

	func _ready() -> void:
		z_as_relative = false
		z_index = DISTRICT_BANNER_Z_INDEX
		set_process(true)

	func _process(_delta: float) -> void:
		var vp := get_viewport()
		if vp == null:
			return
		var transform := vp.get_canvas_transform()
		if not transform.is_equal_approx(_last_canvas_transform):
			_last_canvas_transform = transform
			queue_redraw()

	func _tag_stylebox() -> StyleBoxTexture:
		if _tag_style != null:
			return _tag_style
		_tag_style = StyleBoxTexture.new()
		_tag_style.texture = TagTexture
		_tag_style.texture_margin_left = 18.0
		_tag_style.texture_margin_top = 24.0
		_tag_style.texture_margin_right = 26.0
		_tag_style.texture_margin_bottom = 16.0
		_tag_style.expand_margin_left = 6.0
		_tag_style.expand_margin_top = 7.0
		_tag_style.expand_margin_right = 5.0
		_tag_style.expand_margin_bottom = 6.0
		_tag_style.content_margin_left = 2.0
		_tag_style.content_margin_top = 2.0
		_tag_style.content_margin_right = 2.0
		_tag_style.content_margin_bottom = 2.0
		return _tag_style

	func _draw() -> void:
		if labels.is_empty():
			return
		var style := _tag_stylebox()
		var vp := get_viewport()
		var zoom := maxf(0.0001, vp.get_canvas_transform().get_scale().x) if vp != null else 1.0
		var inv_zoom := 1.0 / zoom
		var occupied: Array[Rect2] = []
		for item in labels:
			var base_pos: Vector2 = item.get("pos", Vector2.ZERO)
			var text: String = String(item.get("text", ""))
			if text.is_empty():
				continue
			var swatch: Color = item.get("color", Color(0.7, 0.5, 0.3))
			var is_cap: bool = bool(item.get("is_capital", false))
			var font: Font = UITokens.UI_FONT_BOLD
			var font_size: int = BANNER_CAPITAL_FONT_SIZE if is_cap else BANNER_FONT_SIZE
			var text_sz: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
			var content_w := text_sz.x + BANNER_PAD_X * 2.0 + BANNER_DOT_W
			var content_h := maxf(text_sz.y, float(font_size)) + BANNER_PAD_Y * 2.0
			var rect := Rect2(
				Vector2(-content_w * 0.5 - BANNER_EXPAND_X, -content_h * 0.5 - BANNER_EXPAND_Y),
				Vector2(content_w + BANNER_EXPAND_X * 2.0, content_h + BANNER_EXPAND_Y * 2.0))
			var ink := UITokens.DOSSIER_OXBLOOD if is_cap else UITokens.DOSSIER_INK
			var padded := rect.grow(8.0)
			for ox in wrap_offsets:
				var anchor := base_pos + Vector2(float(ox), 0.0)
				var bounds := Rect2(anchor + padded.position * inv_zoom, padded.size * inv_zoom)
				var placed := DataOverlayDistrictBorders.place_banner(bounds, occupied)
				occupied.append(placed)
				var position_world := anchor + (placed.position - bounds.position)
				draw_set_transform(position_world, 0.0, Vector2.ONE * inv_zoom)
				draw_style_box(style, rect)
				var dot_c := Vector2(rect.position.x + BANNER_EXPAND_X + BANNER_PAD_X + 3.0,
					rect.position.y + rect.size.y * 0.5)
				draw_circle(dot_c, 3.6, Color(UITokens.DOSSIER_INK, 0.85))
				draw_circle(dot_c, 2.7, swatch)
				var baseline := Vector2(
					rect.position.x + BANNER_EXPAND_X + BANNER_PAD_X + BANNER_DOT_W,
					rect.position.y + rect.size.y * 0.5 + font.get_ascent(font_size) * 0.5
						- font.get_descent(font_size) * 0.5 - 1.0)
				draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
		draw_set_transform(Vector2.ZERO)


class _SealCanvas extends Node2D:
	var seals: Array[Dictionary] = []

	func _draw() -> void:
		for item in seals:
			var pos: Vector2 = item.get("pos", Vector2.ZERO)
			var size := float(item.get("size", 0.0))
			var alpha := float(item.get("alpha", 1.0))
			IconCatalog.draw_icon(self, &"map.admin_district_center",
				Rect2(pos - Vector2.ONE * size * 0.5, Vector2.ONE * size), alpha)


var _border_mesh_inst: MeshInstance2D
var _shader_mat: ShaderMaterial
var _seal_canvas: _SealCanvas
var _label_canvas: _LabelCanvas
var _wrap_period_x: float = 0.0
var _has_geometry: bool = false
var _border_edge_count: int = 0
var _capital_star_count: int = 0
var _cached_topology_hash: int = -1
var _cached_hex_size: float = 22.0
var _cached_wrap_x: float = -1.0
var _last_pushed_seam_w: float = -1.0
var _last_pushed_bevel_w: float = -1.0

static func palette_color(bucket: int) -> Color:
	return Palette.color_for_bucket(bucket)


func _ready() -> void:
	visible = false
	_ensure_nodes()
	set_process(true)


func _process(_delta: float) -> void:
	if not visible or _shader_mat == null:
		return
	_push_border_widths()


func _ensure_nodes() -> void:
	if _border_mesh_inst != null:
		return
	_border_mesh_inst = MeshInstance2D.new()
	_border_mesh_inst.name = "DistrictBorderMesh"
	_border_mesh_inst.texture = CountryBorderLayer.get_white_texture()
	add_child(_border_mesh_inst)

	var sh := load(SHADER_PATH) as Shader
	if sh != null:
		_shader_mat = ShaderMaterial.new()
		_shader_mat.shader = sh
		_border_mesh_inst.material = _shader_mat
	else:
		push_warning("DataOverlayDistrictBorders: failed to load shader '%s'" % SHADER_PATH)

	_seal_canvas = _SealCanvas.new()
	_seal_canvas.name = "DistrictSeatSeals"
	_seal_canvas.z_index = 1
	add_child(_seal_canvas)

	_label_canvas = _LabelCanvas.new()
	_label_canvas.name = "DistrictNameBanners"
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
	if _seal_canvas != null:
		_seal_canvas.seals.clear()
		_seal_canvas.queue_redraw()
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

	var ribbon_w := hs * RIBBON_WIDTH_RATIO
	var ribbon_miter := ribbon_w * MITER_INSET_RATIO
	var bleed := ribbon_w * OUTER_BLEED_RATIO
	var bleed_miter := bleed * MITER_INSET_RATIO

	var b_verts := PackedVector2Array()
	var b_uvs := PackedVector2Array()
	var b_colors := PackedColorArray()
	var b_indices := PackedInt32Array()
	var edge_count := 0

	var centroid_sum_by_did: Dictionary = {}
	var centroid_cos_by_did: Dictionary = {}
	var centroid_sin_by_did: Dictionary = {}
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

			var center: Vector2 = HexUtils.cube_to_world(cell.q, cell.r, hs) + tile_shift
			if is_primary_tile and not is_for and did > 0:
				centroid_sum_by_did[did] = Vector2(centroid_sum_by_did.get(did, Vector2.ZERO)) + center
				if _wrap_period_x > 0.0001:
					var ang := (center.x / _wrap_period_x) * TAU
					centroid_cos_by_did[did] = float(centroid_cos_by_did.get(did, 0.0)) + cos(ang)
					centroid_sin_by_did[did] = float(centroid_sin_by_did.get(did, 0.0)) + sin(ang)
				centroid_cnt_by_did[did] = int(centroid_cnt_by_did.get(did, 0)) + 1
				bucket_by_did[did] = bucket

			var base_n := idx * 6
			var has_bevel := did > 0

			for d in range(6):
				var nb := int(neighbors[base_n + d])
				var nb_valid := nb >= 0 and nb < n and d_valid[nb] != 0
				var nb_did := int(cell_dids[nb]) if (nb_valid and nb < cell_dids.size()) else -1
				var nb_owner := int(cell_owners[nb]) if (nb_valid and nb < cell_owners.size()) else -1
				if nb_valid and nb_owner == owner and nb_did == did:
					continue

				var is_internal_border := nb_valid and nb_owner == owner and nb_did != did
				if not has_bevel and not is_internal_border:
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
				var inset := inward * ribbon_w
				var out_off := inward * bleed
				var a0 := p0 - out_off - along * bleed_miter
				var a1 := p1 - out_off + along * bleed_miter
				var b0 := p0 + inset + along * ribbon_miter
				var b1 := p1 + inset - along * ribbon_miter

				var local_mode := (1 if is_internal_border else 0) if has_bevel else 2
				var style_mode := local_mode + (3 if is_for else 0)
				var vcol := Color(base_col.r, base_col.g, base_col.b, float(style_mode) / 7.0)
				var phase_off := _edge_seed(idx, d) * 100.0

				var base_v := b_verts.size()
				b_verts.append(a0)
				b_verts.append(a1)
				b_verts.append(b1)
				b_verts.append(b0)
				b_uvs.append(Vector2(phase_off - bleed_miter, -bleed))
				b_uvs.append(Vector2(phase_off + edge_len + bleed_miter, -bleed))
				b_uvs.append(Vector2(phase_off + edge_len - ribbon_miter, ribbon_w))
				b_uvs.append(Vector2(phase_off + ribbon_miter, ribbon_w))
				for _k in range(4):
					b_colors.append(vcol)
				b_indices.append(base_v)
				b_indices.append(base_v + 1)
				b_indices.append(base_v + 2)
				b_indices.append(base_v)
				b_indices.append(base_v + 2)
				b_indices.append(base_v + 3)

				if is_internal_border:
					edge_count += 1

	if b_verts.size() > 0:
		var b_mesh := ArrayMesh.new()
		var b_arrays := []
		b_arrays.resize(Mesh.ARRAY_MAX)
		b_arrays[Mesh.ARRAY_VERTEX] = b_verts
		b_arrays[Mesh.ARRAY_TEX_UV] = b_uvs
		b_arrays[Mesh.ARRAY_COLOR] = b_colors
		b_arrays[Mesh.ARRAY_INDEX] = b_indices
		b_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, b_arrays)
		_border_mesh_inst.mesh = b_mesh
	else:
		_border_mesh_inst.mesh = null

	# 3. 治所徽章（本国彩铅剪纸行政中心印章 / 外国治所暗灰淡化印章）
	var seal_list: Array[Dictionary] = []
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
		var icon_size := hs * (FOREIGN_SEAT_ICON_RATIO if is_for_c \
			else SEAT_ICON_RATIO * (1.12 if is_cap_c else 1.0))
		var base_pos: Vector2 = HexUtils.cube_to_world(cell.q, cell.r, hs)
		for tile_ox in tile_offsets:
			seal_list.append({
				"pos": base_pos + Vector2(float(tile_ox), 0.0),
				"size": icon_size,
				"alpha": 1.0 if not is_for_c else FOREIGN_PIN_COLOR.a,
			})
	_seal_canvas.seals = seal_list
	_seal_canvas.queue_redraw()

	# 4. 本国行政区名纸签（仅渲染本国区划，外国区名留给悬停探查层按需淡显）
	var banner_list: Array[Dictionary] = []
	if player_slot >= 0:
		for did_key in centroid_cnt_by_did.keys():
			var did := int(did_key)
			var cnt := int(centroid_cnt_by_did[did])
			if cnt <= 0:
				continue
			var centroid := Vector2(centroid_sum_by_did[did]) / float(cnt)
			if _wrap_period_x > 0.0001:
				var sum_cos := float(centroid_cos_by_did.get(did, 0.0))
				var sum_sin := float(centroid_sin_by_did.get(did, 0.0))
				if absf(sum_cos) >= 1e-6 or absf(sum_sin) >= 1e-6:
					centroid.x = fposmod(atan2(sum_sin, sum_cos) / TAU, 1.0) * _wrap_period_x
			var c_cell := int(center_by_did.get(did, -1))
			var is_cap := capital_set.has(c_cell)
			if c_cell >= 0 and c_cell < n and cells[c_cell] != null:
				var seat_pos := HexUtils.cube_to_world(cells[c_cell].q, cells[c_cell].r, hs)
				var dx_seat := HexUtils.wrap_min_image_dx(centroid.x - seat_pos.x, _wrap_period_x)
				var dy_seat := centroid.y - seat_pos.y
				if sqrt(dx_seat * dx_seat + dy_seat * dy_seat) < hs * 0.95:
					centroid = seat_pos + Vector2(0.0, hs * BANNER_SEAT_CLEARANCE_RATIO)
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
	_has_geometry = b_verts.size() > 0 or not seal_list.is_empty()
	_cached_topology_hash = topo_hash
	_cached_hex_size = hs
	_cached_wrap_x = _wrap_period_x
	_last_pushed_seam_w = -1.0
	_last_pushed_bevel_w = -1.0
	visible = _has_geometry
	_push_border_widths()
	stats["edges"] = edge_count
	stats["stars"] = star_count
	return stats


func _push_border_widths() -> void:
	if _shader_mat == null:
		return
	var zoom := 1.0
	var vp := get_viewport()
	if vp != null:
		zoom = maxf(0.0001, vp.get_canvas_transform().get_scale().x)
	var hs := maxf(1.0, _cached_hex_size)
	var ribbon_w := hs * RIBBON_WIDTH_RATIO

	var seam_px := clampf(
		SEAM_SCREEN_HALF_WIDTH * pow(zoom, SEAM_WIDTH_ZOOM_EXP),
		SEAM_SCREEN_HALF_MIN, SEAM_SCREEN_HALF_MAX)
	var seam_w := clampf(seam_px / zoom, 0.12, minf(hs * SEAM_WORLD_CAP_RATIO, ribbon_w * 0.45))

	var bevel_px := clampf(
		BEVEL_SCREEN_WIDTH * pow(zoom, BEVEL_WIDTH_ZOOM_EXP),
		BEVEL_SCREEN_MIN, BEVEL_SCREEN_MAX)
	var bevel_w := clampf(bevel_px / zoom, seam_w * 1.4, minf(hs * BEVEL_WORLD_CAP_RATIO, ribbon_w * 0.92))

	if absf(seam_w - _last_pushed_seam_w) >= 0.001:
		_last_pushed_seam_w = seam_w
		_shader_mat.set_shader_parameter("seam_world_width", seam_w)
	if absf(bevel_w - _last_pushed_bevel_w) >= 0.001:
		_last_pushed_bevel_w = bevel_w
		_shader_mat.set_shader_parameter("bevel_world_width", bevel_w)


static func _edge_seed(idx: int, dir: int) -> float:
	var h: int = (idx * 6 + dir) * 2654435761
	h = (h ^ (h >> 15)) & 0xFFFFFF
	return float(h) / 16777215.0


