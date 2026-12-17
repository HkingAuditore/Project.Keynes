class_name RoadNetworkLayer
extends Node2D

## Pure presentation-only cross-hex road network layer.
## Consumes NativeRoadNetworkCache (C++ terrain-following Ribbon Mesh + shortest-span
## reused river bridges) and mirrors BuildingVisualLayer's fog/lighting/wrap contract.

const BuildingVisualTopology = preload("res://scripts/rendering/building_visual_topology.gd")
const RIBBON_SHADER: Shader = preload("res://shaders/road_network_ribbon.gdshader")
const BRIDGE_SHADER: Shader = preload("res://shaders/road_network_bridge.gdshader")

const Z_BAND_ROAD := 1
const Z_BAND_BRIDGE := 1
const MAX_BRIDGES := 4096

var _cache: Variant = null
var _native_missing_logged := false
var _configured := false
var _map: MapData = null
var _world: WorldData = null
var _hex_size := 22.0
var _wrap_period_x := 0.0
var _camera_zoom := 1.0

var _ribbon_mat: ShaderMaterial = null
var _bridge_mat: ShaderMaterial = null
var _ribbon_nodes: Array[MeshInstance2D] = []
var _bridge_nodes: Array[MultiMeshInstance2D] = []
var _bridge_quad: QuadMesh = null
var _last_trade_day := -999999


func _ready() -> void:
	z_index = 0
	_ensure_materials()
	_ensure_nodes()


func _ensure_materials() -> void:
	if _ribbon_mat == null:
		_ribbon_mat = ShaderMaterial.new()
		_ribbon_mat.shader = RIBBON_SHADER
	if _bridge_mat == null:
		_bridge_mat = ShaderMaterial.new()
		_bridge_mat.shader = BRIDGE_SHADER


func _ensure_nodes() -> void:
	if not _ribbon_nodes.is_empty():
		return
	# 3 copies (-wrap, 0, +wrap) for seamless cylindrical world wrapping, matching BuildingVisualLayer
	for i in 3:
		var mi := MeshInstance2D.new()
		mi.name = "RoadRibbon_%d" % i
		mi.z_index = Z_BAND_ROAD
		mi.material = _ribbon_mat
		mi.visible = (i == 1)
		add_child(mi)
		_ribbon_nodes.append(mi)

	_bridge_quad = QuadMesh.new()
	_bridge_quad.size = Vector2(2.0, 2.0)
	for i in 3:
		var mmi := MultiMeshInstance2D.new()
		mmi.name = "RoadBridges_%d" % i
		mmi.z_index = Z_BAND_BRIDGE
		mmi.material = _bridge_mat
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_2D
		mm.use_custom_data = true
		mm.mesh = _bridge_quad
		mm.instance_count = 0
		mmi.multimesh = mm
		mmi.visible = (i == 1)
		add_child(mmi)
		_bridge_nodes.append(mmi)


func configure(map: MapData, world: WorldData, hex_size: float,
		intel: BuildingVisualIntelCache) -> Dictionary:
	_ensure_materials()
	_ensure_nodes()
	_map = map
	_world = world
	_hex_size = maxf(hex_size, 1.0)
	_wrap_period_x = world.wrap_period_x if world != null else 0.0
	_last_trade_day = -999999
	_configured = false

	if _cache == null:
		if ClassDB.class_exists(&"NativeRoadNetworkCache"):
			_cache = ClassDB.instantiate(&"NativeRoadNetworkCache")
		else:
			if not _native_missing_logged:
				_native_missing_logged = true
				push_warning("RoadNetworkLayer: NativeRoadNetworkCache unavailable; cross-hex roads disabled.")
			return {"ok": false, "reason": "native_cache_unavailable"}

	if _map == null or _map.cell_count() <= 0 or not _map.has_indices():
		return {"ok": false, "reason": "invalid_map"}

	var n := _map.cell_count()
	var pos_x := PackedFloat32Array()
	var pos_y := PackedFloat32Array()
	var water := PackedByteArray()
	var neighbors := PackedInt32Array()
	pos_x.resize(n)
	pos_y.resize(n)
	water.resize(n)
	neighbors.resize(n * 6)

	var has_pos := (_map.cell_pos_x_arr.size() >= n and _map.cell_pos_y_arr.size() >= n)
	for c in n:
		if has_pos:
			pos_x[c] = _map.cell_pos_x_arr[c] * _hex_size
			pos_y[c] = _map.cell_pos_y_arr[c] * _hex_size
		else:
			var row_idx := c / maxi(_map.width, 1)
			var col_idx := c % maxi(_map.width, 1)
			pos_x[c] = sqrt(3.0) * _hex_size * (float(col_idx) + 0.5 * float(row_idx & 1))
			pos_y[c] = 1.5 * _hex_size * float(row_idx)
		var is_w := (c < _map.is_water_arr.size() and _map.is_water_arr[c] != 0)
		if not is_w and c < _map.landform_arr.size():
			is_w = LandformType.is_water(int(_map.landform_arr[c]))
		water[c] = 1 if is_w else 0
		for d in 6:
			neighbors[c * 6 + d] = _map.neighbor_index(c, d)

	var cfg := {
		"cell_count": n,
		"hex_size": _hex_size,
		"pos_x": pos_x,
		"pos_y": pos_y,
		"water": water,
		"neighbors": neighbors,
		"river_threshold": 0.42,
		"ford_exclusion_radius": 2,
		"river_penalty": 9.0,
		"road_discount": 0.42,
	}
	BuildingVisualTopology.append_world_terrain_config(cfg, _world)
	var res: Dictionary = _cache.configure(cfg)
	if not bool(res.get("ok", false)):
		return res

	_configured = true
	_sync_wrap_positions()
	_sync_world_bounds()
	_ribbon_mat.set_shader_parameter("hex_size", _hex_size)
	_ribbon_mat.set_shader_parameter("cell_count", float(n))
	_bridge_mat.set_shader_parameter("cell_count", float(n))
	_ribbon_mat.set_shader_parameter("camera_zoom", _camera_zoom)
	_bridge_mat.set_shader_parameter("camera_zoom", _camera_zoom)

	if intel != null:
		var all_cells := PackedInt32Array()
		all_cells.resize(n)
		for i in n:
			all_cells[i] = i
		update_intel(intel, all_cells)
	return res


func update_intel(intel: BuildingVisualIntelCache, changed_cells: PackedInt32Array) -> void:
	if not _configured or _cache == null or intel == null or changed_cells.is_empty():
		return
	var count := changed_cells.size()
	var tiers := PackedByteArray()
	var eras := PackedByteArray()
	var anchors := PackedInt32Array()
	anchors.resize(count)
	tiers.resize(count)
	eras.resize(count)
	for i in count:
		var cell := int(changed_cells[i])
		anchors[i] = intel.market_anchor_for_cell(cell)
		var row: Dictionary = intel.row_for_cell(cell)
		if row.is_empty():
			tiers[i] = 0
			eras[i] = 0
		else:
			# Intel only retains settlements or cells with a building footprint.
			var t := int(row.settlement_tier)
			tiers[i] = 1 if t == BuildingVisualIntelCache.UNKNOWN else clampi(t, 1, 7)
			eras[i] = clampi(int(row.observed_era_index), 0, 10)
	_cache.update_settlements(changed_cells, tiers, eras, anchors)
	_flush_rebuild()


func update_trade_snapshot(snapshot: Dictionary, current_day: int = -1) -> void:
	if not _configured or _cache == null or snapshot.is_empty():
		return
	# Low-frequency cadence: update at most once every 15 simulation days unless day unknown
	if current_day >= 0 and _last_trade_day >= 0 and (current_day - _last_trade_day) < 15:
		return
	var offsets: PackedInt32Array = snapshot.get("route_offsets", PackedInt32Array())
	var cells: PackedInt32Array = snapshot.get("route_cells", PackedInt32Array())
	var modes: PackedByteArray = snapshot.get("edge_modes", PackedByteArray())
	if offsets.size() < 2 or cells.is_empty() or modes.size() != cells.size():
		return
	_last_trade_day = current_day
	_cache.update_trade_flows(offsets, cells, modes)
	_flush_rebuild()


func _flush_rebuild() -> void:
	if not _configured or _cache == null:
		return
	var res: Dictionary = _cache.rebuild_if_dirty()
	if not bool(res.get("ok", false)) or not bool(res.get("changed", false)):
		return

	var verts: PackedVector2Array = res.get("vertices", PackedVector2Array())
	var uvs: PackedVector2Array = res.get("uvs", PackedVector2Array())
	var uv2s: PackedVector2Array = res.get("uv2s", PackedVector2Array())
	var cols: PackedColorArray = res.get("colors", PackedColorArray())
	var idx: PackedInt32Array = res.get("indices", PackedInt32Array())

	var mesh: ArrayMesh = null
	if not verts.is_empty() and not idx.is_empty():
		mesh = ArrayMesh.new()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		arrays[Mesh.ARRAY_COLOR] = cols
		arrays[Mesh.ARRAY_INDEX] = idx
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	for mi in _ribbon_nodes:
		mi.mesh = mesh

	var bridge_data: PackedFloat32Array = res.get("bridges", PackedFloat32Array())
	var bcount := mini(bridge_data.size() / 8, MAX_BRIDGES)
	for mmi in _bridge_nodes:
		var mm := mmi.multimesh
		mm.instance_count = bcount
		for b in bcount:
			var o := b * 8
			var bx := bridge_data[o]
			var by := bridge_data[o + 1]
			var ux := bridge_data[o + 2]
			var uy := bridge_data[o + 3]
			var hl := bridge_data[o + 4]
			var hw := bridge_data[o + 5]
			var era_norm := bridge_data[o + 6]
			var cell_norm := bridge_data[o + 7]
			var xform := Transform2D(Vector2(ux * hl, uy * hl), Vector2(-uy * hw, ux * hw), Vector2(bx, by))
			mm.set_instance_transform_2d(b, xform)
			mm.set_instance_custom_data(b, Color(era_norm, cell_norm, 0.0, 0.0))


func _sync_wrap_positions() -> void:
	var has_wrap := _wrap_period_x > 1.0e-3
	for i in 3:
		var offset_x := (float(i - 1) * _wrap_period_x) if has_wrap else 0.0
		var show_copy := (i == 1) or has_wrap
		if i < _ribbon_nodes.size():
			_ribbon_nodes[i].position = Vector2(offset_x, 0.0)
			_ribbon_nodes[i].visible = show_copy
		if i < _bridge_nodes.size():
			_bridge_nodes[i].position = Vector2(offset_x, 0.0)
			_bridge_nodes[i].visible = show_copy


func _sync_world_bounds() -> void:
	if _world == null:
		return
	var bounds := _world.world_bounds
	for mat in [_ribbon_mat, _bridge_mat]:
		if mat == null:
			continue
		mat.set_shader_parameter("world_origin", bounds.position)
		mat.set_shader_parameter("world_size", bounds.size)
		mat.set_shader_parameter("wrap_origin_x", bounds.position.x)
		mat.set_shader_parameter("wrap_period_x", _world.wrap_period_x)


func set_camera_zoom(value: float) -> void:
	var next := clampf(value, 0.01, 16.0)
	if next == _camera_zoom:
		return
	_camera_zoom = next
	if _ribbon_mat != null:
		_ribbon_mat.set_shader_parameter("camera_zoom", _camera_zoom)
	if _bridge_mat != null:
		_bridge_mat.set_shader_parameter("camera_zoom", _camera_zoom)


func set_terrain_lighting(source: ShaderMaterial) -> void:
	if source == null:
		return
	for param in ["dyn_lut", "enum_lut", "weather_lut", "lut_dims",
			"world_lighting_tex", "world_lighting_tex_bound", "world_lighting_radiance_scale"]:
		var val = source.get_shader_parameter(param)
		if val != null:
			if _ribbon_mat != null:
				_ribbon_mat.set_shader_parameter(param, val)
			if _bridge_mat != null and param in ["enum_lut", "dyn_lut", "lut_dims",
					"world_lighting_tex", "world_lighting_tex_bound", "world_lighting_radiance_scale"]:
				_bridge_mat.set_shader_parameter(param, val)


func set_tod_parameter(param: StringName, value: Variant) -> void:
	if _ribbon_mat != null:
		_ribbon_mat.set_shader_parameter(param, value)
	if _bridge_mat != null and param == &"tod_exposure":
		_bridge_mat.set_shader_parameter(param, value)


func set_world_lighting_inputs(tex: Texture2D, bound: bool, radiance_scale: float) -> void:
	for mat in [_ribbon_mat, _bridge_mat]:
		if mat == null:
			continue
		mat.set_shader_parameter("world_lighting_tex", tex)
		mat.set_shader_parameter("world_lighting_tex_bound", bound)
		mat.set_shader_parameter("world_lighting_radiance_scale", radiance_scale)


func diagnostics() -> Dictionary:
	if _cache == null:
		return {"ok": false, "configured": false}
	var d: Dictionary = _cache.diagnostics()
	d["ok"] = _configured
	return d
