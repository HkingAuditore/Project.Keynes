# 每个国界半边向本国着色。邻格同属一国时在公共顶点形成凹角，
# 两段色带沿反向角平分线拼接。扭曲场只影响显示，不改变领土拓扑。
# z_index:
#   WorldQuad             = 0
#   DataOverlayLayer      = 5
#   CountryBorderLayer    = 6   ← 本节点
#   CellHighlight         = 10
#   FogOfWarLayer         = 12
class_name CountryBorderLayer
extends Node2D

const SHADER_PATH: String = "res://shaders/country_border.gdshader"
const FRONTIER_GRAIN: Texture2D = preload("res://assets/vfx/frontier_grain.png")

## ribbon 的世界宽度 = 本比例 × hex_size。要能容纳最大 zoom-out 时的期望线宽
## （见 _push_border_width 的换算）。
# 必须小于内切圆半径 √3/2，否则两端内缩后次序反转，三角形翻面。
const RIBBON_WIDTH_RATIO: float = 0.80
## 六边形 120° 折角的 miter 系数 tan(30°)：向内偏移 d 时边的每端缩短 d·tan30°，
## 向外偏移 e 时每端加长 e·tan30°。两侧都按这个规律走，相邻 ribbon 才严丝合缝。
const MITER_INSET_RATIO: float = 0.57735027
## ribbon 向国界线外侧多留一点余量（比例 × ribbon 宽度），单纯为了让线的外缘也能
## 抗锯齿。没有这条余量时外缘正好落在三角形边界上，拉近后是一条硬锯齿。
const OUTER_BLEED_RATIO: float = 0.18

## 基准屏幕线宽（像素），在 zoom=1 时取到。
##
## 线宽不做成屏幕空间恒定：恒定宽度在拉近后是一根压在巨大 hex 上的发丝，显得廉价。
## 这里让屏幕宽度随 zoom 次线性增长（指数 WIDTH_ZOOM_EXP），拉近时线变粗、有分量，
## 拉远时收细但不消失。
@export var border_screen_width: float = 6.8
## 屏幕宽度 ∝ zoom^exp。0=屏幕恒定，1=世界恒定。
@export_range(0.0, 1.0) var border_width_zoom_exp: float = 0.28
## 屏幕线宽的上下限（像素），避免极端 zoom 下过细或糊成色块。
@export var border_screen_width_min: float = 4.2
@export var border_screen_width_max: float = 15.0
@export var player_color: Color = Color(0.97, 0.80, 0.32)

const Cells = preload("res://scripts/rendering/border_cells.gd")
const CHUNK_SIZE := 12
var _overlay: CanvasItem
var _names := {}
var _anchors := {}
var _labels: Node2D
var _label_zoom := 0.0
var _signature := []
var _previous := PackedInt32Array()
var _chunk_of := PackedInt32Array()
var _indices_by_chunk := {}
var _chunks := {}
var _summary := {}
var _mesh_inst: MeshInstance2D
var _shader_mat: ShaderMaterial
var _has_valid_shader: bool = false
var _has_geometry: bool = false
var _enabled: bool = true

var _hex_size: float = 22.0
var _wrap_period_x: float = 0.0
var _ribbon_width: float = _hex_size * RIBBON_WIDTH_RATIO
var _player_slot: int = -1
var _last_pushed_world_width: float = -1.0
var _pulse_age := 2.0

static var _white_tex: ImageTexture = null


static func get_white_texture() -> ImageTexture:
	if _white_tex == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color(1.0, 1.0, 1.0, 1.0))
		_white_tex = ImageTexture.create_from_image(img)
	return _white_tex


## 国色。玩家国家固定高辨识度金色，其余先使用固定色表，再按黄金比 hue 展开，保证任意两个相邻
## slot 的色相差足够大且跨存档稳定（只依赖 slot，不依赖遍历顺序）。
static func country_color(slot: int, player_slot: int, player_col: Color) -> Color:
	if slot < 0:
		return Color(0.0, 0.0, 0.0, 0.0)
	if slot == player_slot:
		return player_col
	var h := fposmod(float(slot) * 0.61803398875 + 0.137, 1.0)
	const INKS := [Color("6289ac"), Color("49af9d"), Color("b98bc1"), Color("cf7056"),
		Color("769cd5"), Color("9aaa61"), Color("bb6380"), Color("5aa4ba")]
	return INKS[slot] if slot < INKS.size() else Color.from_hsv(h, 0.50, 0.78)


func _ready() -> void:
	z_index = 6
	top_level = true
	visible = false
	_ensure_nodes()
	set_process(true)


func _process(delta: float) -> void:
	if not visible or _shader_mat == null:
		return
	_push_border_width()
	if _pulse_age < 1.8:
		_pulse_age = minf(1.8, _pulse_age + delta)
		_shader_mat.set_shader_parameter("frontier_pulse_age",
			2.0 if UIAnimation.reduced_motion() else _pulse_age)


## Purely visual, local response to the committed colony receipt.
func celebrate_cell(center: Vector2) -> void:
	if _shader_mat == null or UIAnimation.reduced_motion():
		return
	_pulse_age = 0.0
	_shader_mat.set_shader_parameter("frontier_pulse_center", center)
	_shader_mat.set_shader_parameter("frontier_pulse_radius", _hex_size * 2.1)
	_shader_mat.set_shader_parameter("frontier_pulse_age", 0.0)


func _ensure_nodes() -> void:
	if _mesh_inst != null:
		return
	_mesh_inst = MeshInstance2D.new()
	_mesh_inst.name = "BorderMesh"
	# 绑定不透明白贴图：canvas_item 的 fragment COLOR = TEXTURE 采样 × 顶点色，
	# 白贴图让顶点色（国色）原样到达 fragment。
	_mesh_inst.texture = get_white_texture()
	add_child(_mesh_inst)
	_labels = Node2D.new()
	_labels.z_index = 1
	add_child(_labels)
	_labels.draw.connect(_draw_names)

	var sh: Shader = load(SHADER_PATH) as Shader
	if sh == null:
		push_warning("CountryBorderLayer: failed to load shader '%s'; borders disabled" % SHADER_PATH)
		_has_valid_shader = false
		return
	_shader_mat = MaterialSyncHub.create_runtime_material(&"country_border", sh, SHADER_PATH)
	_shader_mat.set_shader_parameter("frontier_grain", FRONTIER_GRAIN)
	_shader_mat.set_shader_parameter("frontier_wrap_period", _wrap_period_x)
	_shader_mat.set_shader_parameter("hex_size", _hex_size)
	_shader_mat.set_shader_parameter("ribbon_world_width", _ribbon_width)
	_shader_mat.set_shader_parameter("border_world_width", border_screen_width)
	_mesh_inst.material = _shader_mat
	_has_valid_shader = true


func set_hex_size(size: float) -> void:
	_hex_size = maxf(1.0, size)
	_ribbon_width = _hex_size * RIBBON_WIDTH_RATIO
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("hex_size", _hex_size)
		_shader_mat.set_shader_parameter("ribbon_world_width", _ribbon_width)


func set_horizontal_wrap(period_x: float) -> void:
	_wrap_period_x = maxf(0.0, period_x)
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("frontier_wrap_period", _wrap_period_x)


## 玩家国家的 slot，用于给玩家边界固定配色。-1 表示未知。
func set_player_slot(slot: int) -> void:
	_player_slot = slot


func set_enabled(enabled: bool) -> void:
	_enabled = enabled
	_update_visibility()


func clear() -> void:
	_has_geometry = false
	_previous = PackedInt32Array()
	_signature.clear()
	_indices_by_chunk.clear()
	_chunk_of.clear()
	for chunk in _chunks.values():
		for node in chunk.nodes:
			if node != _mesh_inst:
				node.free()
	_chunks.clear()
	_summary.clear()
	_names.clear()
	_anchors.clear()
	if _labels != null:
		_labels.queue_redraw()
	if _mesh_inst != null:
		_mesh_inst.mesh = null
	_update_visibility()


# 每块只生成一次几何，圆柱副本共享 mesh，按独立包围盒剔除。
func _chunk_nodes(key: int) -> Array:
	if _chunks.has(key) and not _chunks[key].nodes.is_empty():
		return _chunks[key].nodes
	var nodes := []
	for offset in ([0, -1, 1] if _wrap_period_x > 0.0001 else [0]):
		var node := _mesh_inst
		if offset != 0 or key != 0:
			node = MeshInstance2D.new()
			node.texture = get_white_texture()
			node.material = _shader_mat
			node.position.x = offset * _wrap_period_x
			add_child(node)
		nodes.append(node)
	return nodes


func rebuild(map) -> Dictionary:
	_ensure_nodes()
	var empty := {"edges":0, "vertices":0, "countries":0, "tiles":1, "rebuilt_chunks":0}
	if map == null or _shader_mat == null:
		clear()
		return empty
	var slots: PackedInt32Array = map.country_slot_arr
	var n: int = map.cell_count()
	if n <= 0 or slots.size() < n:
		clear()
		return empty
	var warped: bool = map.has_meta(&"display_border_field")
	var field_id: int = map.get_meta(&"display_border_field").get_instance_id() if warped else 0
	var signature := [map.get_instance_id(), map.cell_index_revision, n, _hex_size,
		_wrap_period_x, _player_slot, player_color, field_id]
	var full := signature != _signature
	if not full and slots == _previous:
		var cached := _summary.duplicate()
		cached.rebuilt_chunks = 0
		return cached
	var cells: Array = map.iter_cells()
	var neighbors: PackedInt32Array = map.neighbor_indices_packed()
	if neighbors.size() < n * 6:
		clear()
		return empty
	var dirty := {}
	if full:
		clear()
		_signature = signature
		_chunk_of.resize(n)
		var stride := ceili(float(map.width) / CHUNK_SIZE)
		for i in n:
			var cell = cells[i]
			if cell == null:
				continue
			var off := HexUtils.cube_to_offset(cell.q, cell.r)
			var key := (off.y / CHUNK_SIZE) * stride + off.x / CHUNK_SIZE
			_chunk_of[i] = key
			if not _indices_by_chunk.has(key):
				_indices_by_chunk[key] = []
			_indices_by_chunk[key].append(i)
			dirty[key] = true
	else:
		# 共享边和两端凹凸性只依赖本格和六邻格，包括东西环绕接缝。
		for i in n:
			if slots[i] == _previous[i]:
				continue
			dirty[_chunk_of[i]] = true
			for d in 6:
				var nb := neighbors[i*6+d]
				if nb >= 0:
					dirty[_chunk_of[nb]] = true
	_previous = slots.duplicate()
	_shader_mat.set_shader_parameter("cell_mesh", warped)
	Cells.bind_field(_shader_mat, map, _hex_size)
	for key in dirty:
		var chunk := _build_chunk(_indices_by_chunk[key], cells, neighbors, slots, warped)
		chunk.nodes = _chunk_nodes(key) if chunk.mesh != null else _chunks.get(key, {}).get("nodes", [])
		for node in chunk.nodes:
			node.mesh = chunk.mesh
		_chunks[key] = chunk
	var owners := {}
	var tiles := 3 if _wrap_period_x > 0.0001 else 1
	var stats := {"edges":0, "vertices":0, "countries":0, "tiles":tiles, "rebuilt_chunks":dirty.size()}
	_anchors.clear()
	for chunk in _chunks.values():
		for owner in chunk.anchors:
			var candidate: Dictionary = chunk.anchors[owner]
			if not _anchors.has(owner) or candidate.count > _anchors[owner].count:
				_anchors[owner] = candidate
		stats.edges += chunk.edges
		stats.vertices += chunk.vertices * tiles
		owners.merge(chunk.owners)
	stats.countries = owners.size()
	_summary = stats.duplicate()
	_labels.queue_redraw()
	_has_geometry = stats.vertices > 0
	_update_visibility()
	_push_border_width()
	return stats


func _build_chunk(ids: Array, cells: Array, neighbors: PackedInt32Array,
		slots: PackedInt32Array, warped: bool) -> Dictionary:
	# pointy-top hex 的 6 个角，角度 60°*i - 30°（与 cell_highlight 同约定）。
	var corners := PackedVector2Array()
	corners.resize(6)
	for i in range(6):
		var ang: float = deg_to_rad(60.0 * float(i) - 30.0)
		corners[i] = Vector2(cos(ang), sin(ang)) * _hex_size

	var batch := Cells.new()
	var miter: float = _ribbon_width * MITER_INSET_RATIO
	var bleed: float = _ribbon_width * OUTER_BLEED_RATIO
	var bleed_miter: float = bleed * MITER_INSET_RATIO
	var color_cache: Dictionary = {}
	var edge_count: int = 0
	var anchors := {}

	for idx: int in ids:
		var owner: int = slots[idx]
		if owner < 0:
			continue
		var cell = cells[idx]
		if cell == null:
			continue
		var center: Vector2 = HexUtils.cube_to_world(cell.q, cell.r, _hex_size)
		var base_n: int = idx * 6
		if not color_cache.has(owner):
			color_cache[owner] = country_color(owner, _player_slot, player_color)
		var mask := 0
		var shared := 0
		for d in range(6):
			var nb: int = neighbors[base_n + d]
			var nb_owner: int = slots[nb] if nb >= 0 else -1
			if nb_owner == owner:
				continue
			edge_count += 1
			if warped:
				mask |= 1 << d
				if nb_owner >= 0:
					shared |= 1 << d
				continue
			# dir d 对应的两个 hex 角：va = (6 - d) % 6，vb = va + 1。
			var va: int = (6 - d) % 6
			var p0: Vector2 = center + corners[va]
			var p1: Vector2 = center + corners[(va + 1) % 6]
			var edge_vec := p1 - p0
			var edge_len := edge_vec.length()
			if edge_len < 0.0001:
				continue
			var along := edge_vec / edge_len
			var inward := (center - (p0 + p1) * 0.5).normalized()
			var inset := inward * _ribbon_width
			var out_off := inward * bleed
			# 起点靠 d+1，终点靠 d-1。凸角收短，凹角延长。
			var prev := neighbors[base_n + (d + 1) % 6]
			var next := neighbors[base_n + (d + 5) % 6]
			var left := -1.0 if prev >= 0 and slots[prev] == owner else 1.0
			var right := -1.0 if next >= 0 and slots[next] == owner else 1.0
			var a0 := p0 - out_off - along * bleed_miter * left
			var a1 := p1 - out_off + along * bleed_miter * right
			var b0 := p0 + inset + along * miter * left
			var b1 := p1 + inset - along * miter * right

			var base_col: Color = color_cache[owner]
			var base_v: int = batch.verts.size()
			batch.verts.append(a0)
			batch.verts.append(a1)
			batch.verts.append(b1)
			batch.verts.append(b0)
			batch.uvs.append(Vector2(-bleed_miter * left, -bleed))
			batch.uvs.append(Vector2(edge_len + bleed_miter * right, -bleed))
			batch.uvs.append(Vector2(edge_len - miter * right, _ribbon_width))
			batch.uvs.append(Vector2(miter * left, _ribbon_width))
			for _k in range(4):
				batch.colors.append(base_col)
			batch.indices.append_array(PackedInt32Array([
				base_v, base_v + 1, base_v + 2,
				base_v, base_v + 2, base_v + 3,
			]))
		if warped:
			batch.add(center, _hex_size, mask, color_cache[owner], shared)
			# 只在六邻都属于本国的腹地落字，避免质心落海或落在邻国。
			if mask == 0:
				if not anchors.has(owner):
					anchors[owner] = {"sum": Vector2.ZERO, "points": {}, "count": 0}
				var anchor: Dictionary = anchors[owner]
				anchor.sum += center
				anchor.points[idx] = center
				anchor.count += 1
	for anchor in anchors.values():
		var mean: Vector2 = anchor.sum / anchor.count
		var best := INF
		for idx in anchor.points:
			var point: Vector2 = anchor.points[idx]
			var score := point.distance_squared_to(mean)
			if score < best:
				best = score
				anchor.index = idx
				anchor.center = point
		anchor.erase("points")
	return {"anchors":anchors, "mesh":batch.build(), "vertices":batch.verts.size(), "edges":edge_count, "owners":color_cache}


# --- 内部 -----------------------------------------------------

## 屏幕线宽随 zoom 次线性增长：screen = base × zoom^exp（再夹到上下限），
## 世界线宽 = screen / zoom。exp=0 退化为屏幕恒定，exp=1 为世界恒定。
## canvas transform 的 scale 就是当前 zoom，不需要把 MapCamera 引用注入本层。
func _push_border_width() -> void:
	if _shader_mat == null:
		return
	var zoom: float = 1.0
	var vp := get_viewport()
	if vp != null:
		var s := vp.get_canvas_transform().get_scale()
		zoom = maxf(0.0001, s.x)
	if zoom != _label_zoom:
		_label_zoom = zoom
		if _labels != null:
			_labels.queue_redraw()
	var screen_width := border_screen_width * pow(zoom, border_width_zoom_exp)
	screen_width = clampf(screen_width, border_screen_width_min, border_screen_width_max)
	var world_width := clampf(screen_width / zoom, 0.35, _ribbon_width)
	if absf(world_width - _last_pushed_world_width) < 0.001:
		return
	_last_pushed_world_width = world_width
	_shader_mat.set_shader_parameter("border_world_width", world_width)


func _update_visibility() -> void:
	visible = _enabled and _has_valid_shader and _has_geometry


func bind_overlay(overlay: CanvasItem) -> void:
	if _overlay == overlay:
		return
	if is_instance_valid(_overlay):
		_overlay.visibility_changed.disconnect(_sync_overlay)
	_overlay = overlay
	if _overlay != null:
		_overlay.visibility_changed.connect(_sync_overlay)
	_sync_overlay()


func _sync_overlay() -> void:
	var active := is_instance_valid(_overlay) and _overlay.visible
	_shader_mat.set_shader_parameter("thematic_overlay", active)
	_labels.visible = not active


func country_name_samples() -> Dictionary:
	var samples := {}
	for slot in _anchors:
		samples[slot] = _anchors[slot].index
	return samples


func set_country_names(names: Dictionary) -> void:
	if _names != names:
		_names = names.duplicate()
		_labels.queue_redraw()


func _draw_names() -> void:
	var radius := _hex_size * _label_zoom
	var opacity := 1.0 - smoothstep(28.0, 51.0, radius)
	if opacity <= 0.0 or radius < 5.0:
		return
	var font := UITokens.CHRONICLE_SERIF
	for slot in _anchors:
		var title := String(_names.get(slot, "")).strip_edges()
		if title.is_empty():
			continue
		var anchor: Dictionary = _anchors[slot]
		var size := clampi(roundi(20.0 + 2.1 * sqrt(float(anchor.count))), 20, 36)
		var width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		if width > 4.4 * radius:
			continue
		var baseline := Vector2(-width * 0.5, (font.get_ascent(size) - font.get_descent(size)) * 0.5)
		for offset in ([-1, 0, 1] if _wrap_period_x > 0.0 else [0]):
			var pos: Vector2 = anchor.center + Vector2(offset * _wrap_period_x, 0)
			_labels.draw_set_transform(pos, 0.0, Vector2.ONE / _label_zoom)
			_labels.draw_string_outline(font, baseline, title, HORIZONTAL_ALIGNMENT_LEFT, -1,
				size, 4, Color(0.10, 0.075, 0.055, 0.76 * opacity))
			_labels.draw_string(font, baseline, title, HORIZONTAL_ALIGNMENT_LEFT, -1,
				size, Color(1.0, 0.94, 0.79, opacity))
