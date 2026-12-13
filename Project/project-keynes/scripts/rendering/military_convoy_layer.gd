extends Node2D
class_name MilitaryConvoyLayer

## z=9 军需车队层：沿用贸易商队（vehicles_topdown_v2.png + 地图光照 + 太阳软投影）
## 的俯视载具表现，配以干净的弧形补给线。
##
## 默认关闭全局常驻显示（避免和平期城心堆满无关补给线），玩家选中部队时自动只显
## 示该部队的补给车队与弧线；打开工具条的「军需路线」开关时显示全部可见补给。

const SHADER_PATH: String = "res://shaders/military_convoy.gdshader"
const VEHICLES: TextureLayered = preload("res://assets/vfx/trade/vehicles_topdown_v2.png")
const Z_INDEX := 9
const INSTANCE_CAP := 1024
const ROUTE_CAP := 192
const ERA_ROWS := [0, 2, 2, 2, 4, 4, 6, 8, 10, 10, 10]
const SAFE_LINE_COLOR := Color(0.45, 0.58, 0.39, 0.78)
const RISK_LINE_COLOR := Color(0.76, 0.34, 0.20, 0.84)
const LINE_CASING_COLOR := Color(0.11, 0.09, 0.06, 0.48)

var _batch: MultiMeshInstance2D
var _shadow_batch: MultiMeshInstance2D
var _material: ShaderMaterial
var _shadow_material: ShaderMaterial
var _has_shader := false
var _enabled := false
var _focus_cell := -1
var _era_index := 4
var _visual_quality := 2
var _shader_tiled := false
var _parameters: Dictionary = {}
var _lighting_values: Dictionary = {}

var _map
var _camera: Camera2D
var _hex_size := 22.0
var _wrap := 0.0
var _player_slot := -1
var _camera_zoom := 1.0
var _last_drawn_zoom := -1.0
const Lod := preload("res://scripts/rendering/military_token_lod.gd")
var _lod := Lod.LOD_REPRESENTATIVE
var _aggregate_zoom := Lod.AGGREGATE_REENTER_ZOOM
var _has_rows := false
var _ref_x := NAN
var _wall_time := 0.0

var _count := 0
var _cur := PackedInt32Array()
var _dest := PackedInt32Array()
var _country := PackedInt32Array()
var _risk := PackedInt32Array()
var _visible_cells := PackedByteArray()
var _fog_active := false

var _route_arcs: Array[Dictionary] = []
var _stats := {"convoys": 0, "visible": 0}


func _ready() -> void:
	z_index = Z_INDEX
	top_level = true
	visible = false
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_ensure_nodes()
	set_process(true)


func _ensure_nodes() -> void:
	if _batch != null:
		return
	var shader := load(SHADER_PATH) as Shader
	if shader == null:
		push_warning("MilitaryConvoyLayer: missing shader %s" % SHADER_PATH)
		return
	_material = ShaderMaterial.new()
	_material.shader = shader
	_shadow_material = ShaderMaterial.new()
	_shadow_material.shader = shader
	_shadow_material.set_shader_parameter("shadow_pass", true)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = INSTANCE_CAP
	mm.visible_instance_count = 0
	mm.custom_aabb = AABB(
		Vector3(-1_000_000.0, -1_000_000.0, -1.0),
		Vector3(2_000_000.0, 2_000_000.0, 2.0)
	)
	_shadow_batch = MultiMeshInstance2D.new()
	_shadow_batch.name = "MilitaryConvoyShadows"
	_shadow_batch.multimesh = mm
	_shadow_batch.texture = CountryBorderLayer.get_white_texture()
	_shadow_batch.material = _shadow_material
	_batch = MultiMeshInstance2D.new()
	_batch.name = "MilitaryConvoys"
	_batch.multimesh = mm
	_batch.texture = CountryBorderLayer.get_white_texture()
	_batch.material = _material
	add_child(_shadow_batch)
	add_child(_batch)
	_set_parameter("vehicle_sprites", VEHICLES)
	_set_parameter("visual_quality", _visual_quality)
	_set_parameter("terrain_instance_lighting_enabled", false)
	_set_parameter("shadow_strength", UITokens.TRADE_SHADOW_STRENGTH)
	_set_parameter("shadow_color", UITokens.TRADE_SHADOW_COLOR)
	_set_parameter("shadow_height_ratio", UITokens.TRADE_SHADOW_HEIGHT_RATIO)
	_set_parameter("shadow_max_length_ratio", UITokens.TRADE_SHADOW_MAX_LENGTH_RATIO)
	_set_parameter("shadow_shapes", PackedVector4Array(UITokens.TRADE_SHADOW_SHAPES))
	_set_parameter("shadow_heights", PackedFloat32Array(UITokens.TRADE_SHADOW_HEIGHTS))
	_set_parameter("shadow_footprint", UITokens.TRADE_SHADOW_FOOTPRINT)
	_set_parameter("shadow_edge_softness", UITokens.TRADE_SHADOW_EDGE_SOFTNESS)
	_has_shader = true


func _set_parameter(param_name: String, value: Variant) -> void:
	_parameters[param_name] = value
	if _material != null:
		_material.set_shader_parameter(param_name, value)
	if _shadow_material != null:
		_shadow_material.set_shader_parameter(param_name, value)


func _apply_shader_variant(tiled: bool) -> void:
	if tiled == _shader_tiled or _material == null:
		return
	var base := load(SHADER_PATH) as Shader
	if base == null:
		return
	_shader_tiled = tiled
	var variant := Shader.new()
	variant.code = ("#define MAP_VISUAL_TILED\n" if tiled else "") + base.code
	_material.shader = variant
	_shadow_material.shader = variant
	for param_name in _parameters:
		_material.set_shader_parameter(param_name, _parameters[param_name])
		_shadow_material.set_shader_parameter(param_name, _parameters[param_name])
	_material.set_shader_parameter("shadow_pass", false)
	_shadow_material.set_shader_parameter("shadow_pass", true)


func configure(map, camera: Camera2D, hex_size: float, wrap_period_x: float) -> void:
	_ensure_nodes()
	_has_rows = false
	_map = map
	_camera = camera
	_hex_size = maxf(4.0, hex_size)
	_wrap = maxf(0.0, wrap_period_x)
	_set_parameter("wrap_period_x", _wrap)


func set_era_index(era: int) -> void:
	var clamped := clampi(era, 0, ERA_ROWS.size() - 1)
	if clamped == _era_index:
		return
	_era_index = clamped
	if _count > 0:
		_refresh_instances()


func set_visual_quality(quality: int) -> void:
	_visual_quality = clampi(quality, 0, 2)
	_set_parameter("visual_quality", _visual_quality)
	_update_visibility()


func set_daylight_parameters(values: Dictionary) -> void:
	_ensure_nodes()
	for param_name in values:
		if _lighting_values.has(param_name) and _lighting_values[param_name] == values[param_name]:
			continue
		_lighting_values[param_name] = values[param_name]
		_set_parameter(param_name, values[param_name])


func set_terrain_lighting(world: WorldData, source: ShaderMaterial) -> void:
	_ensure_nodes()
	if world == null:
		_set_parameter("terrain_instance_lighting_enabled", false)
		for param_name in ["terrain_normal_tex_bound", "terrain_horizon_tex_bound", "gi_lut_bound"]:
			_set_parameter(param_name, false)
		return
	_set_parameter("world_origin", world.world_bounds.position)
	_set_parameter("world_size", world.world_bounds.size.max(Vector2(0.0001, 0.0001)))
	_set_parameter("wrap_origin_x", 0.0)
	_set_parameter("wrap_period_x", world.wrap_period_x)
	var tiles: Variant = world.visual_tiles
	var tiled := tiles != null and bool(tiles.ready) and String(tiles.layout.mode) == "tiled"
	_apply_shader_variant(tiled)
	if tiled:
		_set_parameter("visual_horizon_tiles", tiles.horizon)
		_set_parameter("visual_terrain_normal_tiles", tiles.terrain_normal)
		var layout: Variant = tiles.layout
		_set_parameter("visual_domain_origin", layout.visual_domain.position)
		_set_parameter("visual_domain_size", layout.visual_domain.size)
		for pair in [
			["visual_grid_size", layout.grid_size],
			["visual_interior_size", layout.interior_size],
			["visual_layer_size", layout.layer_size],
			["visual_logical_resolution", layout.logical_size],
		]:
			_set_parameter(pair[0], Vector2(pair[1]))
		_set_parameter("visual_gutter_px", float(layout.gutter_px))
	else:
		_set_parameter("terrain_horizon_tex", world.terrain_horizon_tex)
		_set_parameter("terrain_normal_tex", world.terrain_normal_tex)
	_set_parameter("terrain_horizon_tex_bound",
		bool(tiles.horizon_ready) if tiled else world.terrain_horizon_tex != null)
	_set_parameter("terrain_normal_tex_bound",
		tiles.terrain_normal != null if tiled else world.terrain_normal_tex != null)
	if source != null:
		for param_name in [
			"terrain_horizon_strength", "terrain_horizon_softness",
			"terrain_horizon_max_angle", "terrain_normal_influence",
			"gi_horizon_lut", "gi_lut_bound", "gi_ao_strength", "gi_ao_floor",
			"gi_ao_smoothing", "gi_bent_strength", "gi_normal_floor",
			"sky_ibl_bound", "sky_ambient_strength", "sky_day_sh_l1", "sky_night_sh_l1",
		]:
			var value: Variant = source.get_shader_parameter(param_name)
			if value != null:
				_set_parameter(param_name, value)
	_set_parameter("terrain_instance_lighting_enabled", true)


func set_player_slot(slot: int) -> void:
	_player_slot = slot


func set_enabled(enabled: bool) -> void:
	if _enabled == enabled:
		return
	_enabled = enabled
	_refresh_instances()


## 选中部队时只展示与该格相关的补给（即使全局军需图层开关为关）。
func set_focus_cell(cell: int) -> void:
	if _focus_cell == cell:
		return
	_focus_cell = cell
	_refresh_instances()


func clear() -> void:
	_has_rows = false
	_count = 0
	_route_arcs.clear()
	if _batch != null:
		_batch.multimesh.visible_instance_count = 0
		_batch.visible = false
	if _shadow_batch != null:
		_shadow_batch.visible = false
	_stats["convoys"] = 0
	_stats["visible"] = 0
	_update_visibility()
	queue_redraw()


func set_convoys(current_cell: PackedInt32Array, dest_cell: PackedInt32Array,
		country_slot: PackedInt32Array, risk_q16: PackedInt32Array,
		visible_cells: PackedByteArray, fog_active: bool) -> void:
	var ref_x := _camera.global_position.x if is_instance_valid(_camera) and _wrap > 0.0 else 0.0
	if _has_rows and ref_x == _ref_x and fog_active == _fog_active and (not fog_active or visible_cells == _visible_cells) \
			and _cur == current_cell and _dest == dest_cell and _country == country_slot and _risk == risk_q16:
		return
	_ref_x = ref_x
	_has_rows = true
	_cur = current_cell
	_dest = dest_cell
	_country = country_slot
	_risk = risk_q16
	_visible_cells = visible_cells
	_fog_active = fog_active
	_count = _cur.size()
	_refresh_instances()


func _cell_visible(cell: int) -> bool:
	if not _fog_active or _visible_cells.is_empty():
		return true
	return cell >= 0 and cell < _visible_cells.size() and _visible_cells[cell] != 0


func _cell_is_water(cell: int) -> bool:
	if _map == null or cell < 0 or cell >= _map.is_water_arr.size():
		return false
	return _map.is_water_arr[cell] != 0


func _cell_world(cell: int, ref_x: float) -> Vector2:
	var cell_obj = _map.cell_at(cell) if _map != null else null
	if cell_obj == null:
		return Vector2(NAN, NAN)
	var p := HexUtils.cube_to_world(cell_obj.q, cell_obj.r, _hex_size)
	if _wrap > 0.0001 and not is_nan(ref_x):
		p = HexUtils.nearest_display_world(p, ref_x, _wrap)
	return p


func _should_show_convoy(cur: int, dst: int) -> bool:
	if _enabled:
		return true
	return _focus_cell >= 0 and (cur == _focus_cell or dst == _focus_cell)


func _refresh_instances() -> void:
	if _batch == null or _map == null:
		return
	var mm := _batch.multimesh
	var emitted := 0
	_route_arcs.clear()
	if _lod == Lod.LOD_AGGREGATE or (not _enabled and _focus_cell < 0):
		mm.visible_instance_count = 0
		_stats["convoys"] = _count
		_stats["visible"] = 0
		_update_visibility()
		queue_redraw()
		return
	var ref_x := NAN
	if _camera != null and is_instance_valid(_camera):
		ref_x = _camera.global_position.x
	var base_row: int = ERA_ROWS[clampi(_era_index, 0, ERA_ROWS.size() - 1)]
	var trim := _hex_size * 0.36
	var seen_routes := {}
	var lanes := {}
	var indices := PackedInt32Array()
	for i in _count:
		var from := _cur[i]
		var to := _dest[i] if i < _dest.size() else -1
		if not _should_show_convoy(from, to) or not _cell_visible(from):
			continue
		if _lod == Lod.LOD_REPRESENTATIVE:
			var owner := _country[i] if i < _country.size() else -1
			var lane := Vector3i(from, to if _cell_visible(to) else -1, owner)
			if lanes.has(lane):
				var at: int = lanes[lane]
				var prior := indices[at]
				if i < _risk.size() and _risk[i] > _risk[prior]:
					indices[at] = i
				continue
			lanes[lane] = indices.size()
		indices.append(i)
		if indices.size() >= INSTANCE_CAP:
			break
	for i in indices:
		var cur := _cur[i]
		var dst := _dest[i] if i < _dest.size() else -1
		var pos := _cell_world(cur, ref_x)
		if is_nan(pos.x):
			continue
		var risk := clampf(float(_risk[i]) / 65536.0, 0.0, 1.0) if i < _risk.size() else 0.0
		var phase_seed := float((cur * 2654435761 + i * 1013904223) & 0xFFFF) / 65535.0
		var sprite_row := float(base_row + (1 if _cell_is_water(cur) else 0))
		var mid := pos + Vector2(_hex_size * 0.28, -_hex_size * 0.16)
		var heading := 0.0
		var span := 0.0
		if dst >= 0 and dst != cur and _cell_visible(dst):
			var dst_pos := _cell_world(dst, pos.x)
			if not is_nan(dst_pos.x):
				var delta := dst_pos - pos
				var dist := delta.length()
				if dist > trim * 2.1:
					var dir := delta / dist
					heading = dir.angle()
					var start := pos + dir * trim
					var end := dst_pos - dir * trim
					mid = (start + end) * 0.5
					span = maxf(0.0, dist - trim * 2.0)
					var route_key := Vector2i(cur, dst)
					if _route_arcs.size() < ROUTE_CAP and not seen_routes.has(route_key):
						seen_routes[route_key] = true
						var sign := 1.0 if ((cur + dst) & 1) == 0 else -1.0
						var bow := clampf(dist * 0.13, 3.5, _hex_size * 0.42) * sign
						var perp := Vector2(-dir.y, dir.x)
						_route_arcs.append({
							"start": start,
							"ctrl": mid + perp * bow,
							"end": end,
							"dir": dir,
							"risk": risk,
						})
				elif dist > 0.01:
					var dir_short := delta / dist
					heading = dir_short.angle()
					mid = (pos + dst_pos) * 0.5
		mm.set_instance_transform_2d(emitted, Transform2D(heading, mid))
		mm.set_instance_custom_data(emitted, Color(sprite_row, risk, span, phase_seed))
		emitted += 1
	mm.visible_instance_count = emitted
	_stats["convoys"] = _count
	_stats["visible"] = emitted
	_update_visibility()
	queue_redraw()


func _draw() -> void:
	if _lod == Lod.LOD_AGGREGATE or _route_arcs.is_empty():
		return
	if _lod == Lod.LOD_AGGREGATE or (not _enabled and _focus_cell < 0):
		return
	var inv_z := 1.0 / maxf(_camera_zoom, 0.35)
	var fade := smoothstep(_aggregate_zoom, 0.55, _camera_zoom)
	var casing_w := 3.2 * inv_z
	var line_w := 1.6 * inv_z
	var dash_len := 5.0 * inv_z
	var gap_len := 4.5 * inv_z
	var arrow_len := 5.0 * inv_z
	for arc in _route_arcs:
		var start: Vector2 = arc["start"]
		var ctrl: Vector2 = arc["ctrl"]
		var end: Vector2 = arc["end"]
		var risk: float = float(arc["risk"])
		var col := SAFE_LINE_COLOR.lerp(RISK_LINE_COLOR, clampf(risk, 0.0, 1.0))
		col.a *= fade
		var casing := Color(LINE_CASING_COLOR.r, LINE_CASING_COLOR.g,
			LINE_CASING_COLOR.b, LINE_CASING_COLOR.a * fade)
		var pts := _sample_quad(start, ctrl, end, 10)
		_draw_dashed_polyline(pts, casing, casing_w, dash_len, gap_len)
		_draw_dashed_polyline(pts, col, line_w, dash_len, gap_len)
		# Midpoint directional chevron shows supply flow clearly without arrows colliding with cities.
		var mid_pt := 0.25 * start + 0.5 * ctrl + 0.25 * end
		var tangent := (end - start).normalized()
		if tangent.length_squared() > 0.01:
			var perp := Vector2(-tangent.y, tangent.x)
			var tip := mid_pt + tangent * (arrow_len * 0.65)
			var wing_l := mid_pt - tangent * (arrow_len * 0.55) + perp * (arrow_len * 0.55)
			var wing_r := mid_pt - tangent * (arrow_len * 0.55) - perp * (arrow_len * 0.55)
			draw_polyline(PackedVector2Array([wing_l, tip, wing_r]), casing, casing_w * 0.85, true)
			draw_polyline(PackedVector2Array([wing_l, tip, wing_r]), col, line_w * 1.1, true)


static func _sample_quad(p0: Vector2, p1: Vector2, p2: Vector2, steps: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(steps + 1)
	for i in steps + 1:
		var t := float(i) / float(steps)
		var inv := 1.0 - t
		pts[i] = p0 * (inv * inv) + p1 * (2.0 * inv * t) + p2 * (t * t)
	return pts


func _draw_dashed_polyline(points: PackedVector2Array, color: Color, width: float,
		dash: float, gap: float) -> void:
	var period := maxf(dash + gap, 0.5)
	var travelled := 0.0
	for i in range(1, points.size()):
		var a := points[i - 1]
		var b := points[i]
		var seg := a.distance_to(b)
		if seg < 0.0001:
			continue
		var direction := (b - a) / seg
		var pos := 0.0
		while pos < seg:
			var phase := fmod(travelled + pos, period)
			if phase < dash:
				var p_start := a + direction * pos
				var p_end := a + direction * minf(seg, pos + (dash - phase))
				draw_line(p_start, p_end, color, width, true)
			pos += maxf(period - phase, 0.5)
		travelled += seg


func _update_visibility() -> void:
	var has_instances := _batch != null and _batch.multimesh.visible_instance_count > 0
	var active := (_enabled or _focus_cell >= 0) and _lod != Lod.LOD_AGGREGATE
	if _batch != null:
		_batch.visible = _has_shader and active and has_instances
	if _shadow_batch != null:
		_shadow_batch.visible = _batch != null and _batch.visible \
			and _visual_quality >= 2 and not DCFeatureFlags.is_mobile_web()
	visible = _has_shader and active and (has_instances or not _route_arcs.is_empty())


func _process(delta: float) -> void:
	_wall_time += delta
	if _material == null:
		return
	var vp := get_viewport()
	if vp != null:
		_camera_zoom = maxf(0.0001, vp.get_canvas_transform().get_scale().x)
	var next := Lod.lod_for_zoom_with_hysteresis(_camera_zoom, _lod)
	if next != _lod:
		_lod = next
		_refresh_instances()
	_update_visibility()
	if not visible:
		return
	var vehicle_world := clampf(_hex_size * 0.78, 12.0 / _camera_zoom, 34.0 / _camera_zoom)
	_set_parameter("wall_seconds", _wall_time)
	_set_parameter("reduced_motion", UIAnimation.reduced_motion())
	_set_parameter("vehicle_world_size", vehicle_world)
	_set_parameter("layer_alpha", smoothstep(_aggregate_zoom, 0.55, _camera_zoom))
	if absf(_camera_zoom - _last_drawn_zoom) > 0.015:
		_last_drawn_zoom = _camera_zoom
		queue_redraw()


func debug_snapshot() -> Dictionary:
	var out := _stats.duplicate()
	out["visible_layer"] = visible
	out["camera_zoom"] = _camera_zoom
	out["focus_cell"] = _focus_cell
	out["route_arcs"] = _route_arcs.size()
	out["shadow_visible"] = _shadow_batch != null and _shadow_batch.visible
	return out
