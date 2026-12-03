class_name CloudShadowField
extends Node2D

signal wind_lut_changed(current: Texture2D, previous: Texture2D, has_previous: bool)
signal weather_source_changed()
signal lighting_tuning_changed()

const FIELD_SHADER_PATH := "res://shaders/cloud_shadow_field.gdshader"
const COMPOSITE_SHADER_PATH := "res://shaders/cloud_shadow_composite.gdshader"
const DEBUG_SHADER_PATH := "res://shaders/cloud_shadow_debug.gdshader"
const CLOUD_NOISE_TEXTURE_PATH := "res://assets/textures/cloud_shadow/cloud_noise_rgba.res"
const WEATHER_CURTAIN_LUT_PAIR := &"weather_curtain_lut_pair"
const FIELD_UPDATE_HZ := 60.0
const MOBILE_FIELD_UPDATE_HZ := 20.0
const WEATHER_BLEND_MIN_DURATION_USEC := 50000.0
const WEATHER_BLEND_MAX_DURATION_USEC := 4500000.0

const AUTHORED_PARAMS: Array[StringName] = [
	&"cloud_shadow_coverage_gain",
	&"cloud_shadow_motion_speed",
	&"cloud_shadow_uv_scroll_gain",
	&"cloud_shadow_morph_speed",
	&"cloud_shadow_shape_contrast",
	&"cloud_shadow_noise_warp",
	&"cloud_shadow_dynamic_warp_gain",
	&"cloud_shadow_edge_softness",
	&"cloud_shadow_mask_bias",
	&"cloud_shadow_tile_repeat",
	&"cloud_shadow_interior_detail",
	&"cloud_shadow_world_scale",
	&"cloud_shadow_erosion",
]

var _world: WorldData
var _map: MapData
var _bounds := Rect2()
var _wrap_period_x := 0.0
var _hex_world_diameter := 44.0
var _visual_tiles
var _visual_quality := 1
var _mobile_tier := ""
var _direct_mode := false
var _debug_view := false
var _night_factor := 0.0
var _world_time := 0.0
var _world_time_external := false
var _last_lut_update_usec := -1
var _commit_interval_usec := WEATHER_BLEND_MIN_DURATION_USEC
var _interval_pending := false
var _wind_source := preload("res://scripts/rendering/weather_wind_source.gd").new()
var _last_night_visibility := -1.0
var _field_update_accum := 1.0
var _has_weather_source := false
var _dirty := true
var _configured := false
var _shader_tiled := false

# Zero-RT cloud shadow field: C++ NativeCloudShadowField advects a compact R8
# grid (e.g. 128x64 = 8 KB) and uploads directly to _field_texture (ImageTexture).
var _native_field: Object = null
var _native_configured := false
var _field_image: Image = null
var _field_texture: ImageTexture = null
var _field_size := Vector2i.ZERO
var _pending_real_dt := 0.0
var _last_stepped_world_time := -1.0
var _last_step_frame := -1
var _step_count := 0
var _weather_bytes_dirty := true
var _warned_missing_native := false
static var _noise_texture_cache: Texture2D = null

# Retained as the MaterialSyncHub authoring mirror so Material Studio controls,
# reset, and live parameter sync keep working without any SubViewport RT.
var _field_material: ShaderMaterial
var _composite_quad: MeshInstance2D
var _composite_material: ShaderMaterial
var _debug_quad: MeshInstance2D
var _debug_material: ShaderMaterial


static func resolution_for_quality(quality: int, mobile_or_web: bool) -> Vector2i:
	if mobile_or_web:
		return [Vector2i(128, 64), Vector2i(192, 96), Vector2i(256, 128)][clampi(quality, 0, 2)]
	return [Vector2i(128, 64), Vector2i(192, 96), Vector2i(256, 128)][clampi(quality, 0, 2)]


static func quality_for_tier(quality: int, tier: String) -> int:
	var cap := 2
	if tier == "MOBILE_QUALITY_LOW":
		cap = 0
	elif tier == "MOBILE_QUALITY_MID":
		cap = 1
	return mini(clampi(quality, 0, 2), cap)


static func direct_mode_for_quality(quality: int, mobile_or_web: bool,
		shader_tier: String) -> bool:
	return quality >= 1 and not mobile_or_web and shader_tier.is_empty()


static func encode_wind(direction: Vector2, speed: float) -> Color:
	return preload("res://scripts/rendering/weather_wind_source.gd").encode_wind(direction, speed)


static func interpolated_cloud_amount(previous_cloud: float, previous_vapor: float,
		current_cloud: float, current_vapor: float, lerp_weight: float) -> float:
	var cloud := lerpf(previous_cloud, current_cloud, clampf(lerp_weight, 0.0, 1.0))
	var vapor := lerpf(previous_vapor, current_vapor, clampf(lerp_weight, 0.0, 1.0))
	return clampf(cloud + 0.45 * vapor, 0.0, 1.0)


static func has_valid_weather_source(texture: Texture2D, dims: Vector2i) -> bool:
	return texture != null and dims.x > 0 and dims.y > 0


var _map_drawn := true


func _ready() -> void:
	top_level = true
	z_as_relative = false
	z_index = 4
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_nodes()
	MaterialSyncHub.register_sync_callback(&"cloud_shadow_field", _on_field_tuning_changed)
	MaterialSyncHub.register_sync_callback(&"cloud_shadow_composite", _on_lighting_tuning_changed)
	var map_renderer := get_parent() as CanvasItem
	if map_renderer != null:
		map_renderer.visibility_changed.connect(_sync_map_visibility.bind(map_renderer))
		_sync_map_visibility(map_renderer)
	set_process(true)


func configure(bounds: Rect2, world: WorldData, map: MapData, visual_tiles,
		wrap_period_x: float, quality: int, mobile_tier: String, direct_mode: bool,
		hex_world_diameter: float = 44.0) -> void:
	var world_changed := _world != world
	var map_changed := _map != map
	var tiled := visual_tiles != null and bool(visual_tiles.ready) \
			and String(visual_tiles.layout.mode) == "tiled"
	var next_quality := quality_for_tier(quality, mobile_tier)
	var shader_changed := not _configured or _shader_tiled != tiled \
			or _direct_mode != direct_mode or _visual_quality != next_quality
	var geometry_changed := not _configured or _bounds != bounds \
			or not is_equal_approx(_wrap_period_x, wrap_period_x) \
			or not is_equal_approx(_hex_world_diameter, maxf(hex_world_diameter, 1.0))
	_world = world
	_map = map
	_bounds = bounds
	_wrap_period_x = maxf(wrap_period_x, 0.0)
	_hex_world_diameter = maxf(hex_world_diameter, 1.0)
	_visual_tiles = visual_tiles
	_visual_quality = next_quality
	_mobile_tier = mobile_tier
	_direct_mode = direct_mode
	z_index = 4
	_ensure_nodes()
	if shader_changed:
		_shader_tiled = tiled
		_configure_shaders()
	var size_changed := _resize_field()
	if geometry_changed:
		_configure_geometry()
	if world_changed:
		_last_lut_update_usec = -1
		_interval_pending = false
	if size_changed or geometry_changed or world_changed or map_changed or not _native_configured:
		_configure_native_field()
	_sync_native_params()
	_wind_source.bind(world, map)
	_sync_weather_sources(shader_changed or world_changed)
	_sync_wind_lut(not _configured or map_changed or world_changed or shader_changed)
	if size_changed or geometry_changed or world_changed or map_changed or shader_changed:
		_push_weather_and_wind_to_native(true)
		_step_field_now(0.0, 0.0)
	_configured = true
	_update_visibility()


func set_quality(quality: int, mobile_tier: String, direct_mode: bool) -> void:
	var next_quality := quality_for_tier(quality, mobile_tier)
	var changed := _visual_quality != next_quality \
			or _mobile_tier != mobile_tier or _direct_mode != direct_mode
	if not changed:
		return
	_visual_quality = next_quality
	_mobile_tier = mobile_tier
	_direct_mode = direct_mode
	_configure_shaders()
	var size_changed := _resize_field()
	if size_changed or not _native_configured:
		_configure_native_field()
	_sync_native_params()
	_sync_weather_sources(true)
	_sync_wind_lut(true)
	_push_weather_and_wind_to_native(true)
	_step_field_now(0.0, 0.0)
	_update_visibility()


func set_night_factor(value: float) -> void:
	_night_factor = clampf(value, 0.0, 1.0)
	_push_composite_night_visibility()


func set_world_time(value: float) -> void:
	var next_time := maxf(value, 0.0)
	if next_time < _world_time:
		_last_stepped_world_time = -1.0
		if _native_field != null and _native_configured:
			_native_field.call(&"reset_history", next_time)
	_world_time = next_time
	_world_time_external = true
	if _field_material != null:
		_field_material.set_shader_parameter("world_time", _world_time)


func set_debug_view(enabled: bool) -> void:
	_debug_view = enabled
	_push_debug_material_inputs()
	_update_visibility()


func get_field_texture() -> Texture2D:
	return _field_texture


func get_wrap_origin_uv() -> float:
	return (0.0 - _bounds.position.x) / maxf(_bounds.size.x, 0.0001)


func get_wrap_period_uv() -> float:
	return _wrap_period_x / maxf(_bounds.size.x, 0.0001)


func is_direct_mode() -> bool:
	return _direct_mode


static func get_strength() -> float:
	return float(MaterialSyncHub.get_param(&"cloud_shadow_composite", &"cloud_shadow_strength", 0.8))


func get_ambient_weight() -> float:
	return float(MaterialSyncHub.get_param(&"cloud_shadow_composite", &"cloud_shadow_ambient_weight", 0.97))


func get_water_scale() -> float:
	return float(MaterialSyncHub.get_param(&"cloud_shadow_composite", &"cloud_shadow_water_scale", 0.97))


func _on_field_tuning_changed(parameter: StringName, _value: Variant) -> void:
	if parameter == &"" or parameter == &"cloud_shadow_tile_repeat":
		_push_noise_texel_world()
		if _native_field != null and _native_configured:
			_native_field.call(&"reset_history", _world_time)
	_sync_native_params()
	_mark_dirty()


func _on_lighting_tuning_changed(parameter: StringName, value: Variant) -> void:
	if parameter == &"cloud_shadow_strength":
		MaterialSyncHub.push_param(&"world_map", &"cloud_shadow_strength", value)
		MaterialSyncHub.push_param(&"world_water", &"cloud_shadow_strength", value)
		MaterialSyncHub.push_param(&"forest_canopy", &"cloud_shadow_strength", value)
		MaterialSyncHub.push_param(&"forest_canopy_shadow", &"cloud_shadow_strength", value)
	elif parameter == &"cloud_shadow_ambient_weight":
		MaterialSyncHub.push_param(&"world_map", &"cloud_shadow_ambient_weight", value)
		MaterialSyncHub.push_param(&"world_water", &"cloud_shadow_ambient_weight", value)
	elif parameter == &"cloud_shadow_water_scale":
		MaterialSyncHub.push_param(&"world_map", &"cloud_shadow_water_scale", value)
		MaterialSyncHub.push_param(&"world_water", &"cloud_shadow_water_scale", value)
	lighting_tuning_changed.emit()


func has_weather_source() -> bool:
	return _has_weather_source


func configure_wind_inputs(world: WorldData, map: MapData) -> void:
	_wind_source.bind(world, map)
	_sync_wind_lut(true)


func clear_inputs() -> void:
	_wind_source.bind(null, null)
	_sync_wind_lut(true)
	clear_shadow_inputs()


func clear_shadow_inputs() -> void:
	_world = null
	_map = null
	_visual_tiles = null
	_has_weather_source = false
	_direct_mode = false
	_dirty = false
	_native_configured = false
	_last_stepped_world_time = -1.0
	_pending_real_dt = 0.0
	if _composite_quad != null:
		_composite_quad.visible = false
	if _debug_quad != null:
		_debug_quad.visible = false


func _sync_map_visibility(map_renderer: CanvasItem) -> void:
	_map_drawn = map_renderer.is_visible_in_tree()
	if _map_drawn and _world != null:
		_mark_dirty()


func get_quality_resolution() -> Vector2i:
	return _field_size


func get_step_count() -> int:
	return _step_count


func note_weather_publication(previous_stamp: int, stamp: int,
		interval_pending: bool, current_interval: float) -> Vector2:
	var interval := current_interval
	var pending := false
	if stamp != previous_stamp:
		if previous_stamp >= 0 and interval_pending:
			var gap := float(stamp - previous_stamp)
			if gap >= WEATHER_BLEND_MIN_DURATION_USEC and gap <= WEATHER_BLEND_MAX_DURATION_USEC:
				interval = gap
		pending = true
	return Vector2(interval, 1.0 if pending else 0.0)


func _process(delta: float) -> void:
	_sync_wind_lut(false)
	if _world == null:
		return
	if not _world_time_external:
		_world_time += maxf(delta, 0.0)
		if _field_material != null:
			_field_material.set_shader_parameter("world_time", _world_time)
	var update_usec := int(_world.weather_lut_update_usec)
	if update_usec != _last_lut_update_usec:
		var publication := note_weather_publication(
				_last_lut_update_usec, update_usec,
				_interval_pending, _commit_interval_usec)
		_last_lut_update_usec = update_usec
		_commit_interval_usec = publication.x
		_interval_pending = publication.y > 0.5
		_sync_weather_sources(false)
		_sync_wind_lut(false)
		_weather_bytes_dirty = true
		_mark_dirty()
	if not _map_drawn:
		return
	var safe_delta := maxf(delta, 0.0)
	_field_update_accum += safe_delta
	_pending_real_dt += safe_delta
	if _has_weather_source:
		if _weather_bytes_dirty:
			_push_weather_and_wind_to_native(false)
		if _mobile_tier.is_empty():
			_dirty = false
			_field_update_accum = 0.0
			_step_field_frame()
		else:
			var interval := 1.0 / MOBILE_FIELD_UPDATE_HZ
			if _dirty or _field_update_accum >= interval:
				_dirty = false
				_field_update_accum = fmod(_field_update_accum, interval)
				_step_field_frame()
	else:
		if _dirty:
			_clear_field_texture()
		_dirty = false


func _ensure_nodes() -> void:
	if _native_field == null and ClassDB.class_exists(&"NativeCloudShadowField"):
		_native_field = ClassDB.instantiate(&"NativeCloudShadowField")
	if _field_texture == null:
		_field_image = Image.create(64, 32, false, Image.FORMAT_R8)
		_field_image.fill(Color(0.0, 0.0, 0.0, 1.0))
		_field_texture = ImageTexture.create_from_image(_field_image)
	if _composite_quad == null:
		_composite_quad = MeshInstance2D.new()
		_composite_quad.name = "CloudShadowComposite"
		_composite_quad.z_as_relative = true
		_composite_quad.z_index = 0
		add_child(_composite_quad)
	if _debug_quad == null:
		_debug_quad = MeshInstance2D.new()
		_debug_quad.name = "CloudShadowDebug"
		_debug_quad.z_as_relative = true
		_debug_quad.z_index = 1
		add_child(_debug_quad)


func _configure_shaders() -> void:
	var shader := ResourceLoader.load(FIELD_SHADER_PATH, "Shader", ResourceLoader.CACHE_MODE_IGNORE) as Shader
	if shader != null:
		_field_material = ShaderMaterial.new()
		_field_material.shader = shader
		MaterialSyncHub.register_runtime_material(&"cloud_shadow_field", _field_material)
		_push_noise_texel_world()
	var composite_shader := ResourceLoader.load(COMPOSITE_SHADER_PATH, "Shader", ResourceLoader.CACHE_MODE_IGNORE) as Shader
	if composite_shader != null and _composite_quad != null:
		_composite_material = ShaderMaterial.new()
		_composite_material.shader = composite_shader
		MaterialSyncHub.register_runtime_material(&"cloud_shadow_composite", _composite_material)
		_composite_quad.material = _composite_material
		_composite_material.set_shader_parameter("night_visibility", 1.0 - _night_factor)
		_last_night_visibility = 1.0 - _night_factor
		_composite_material.set_shader_parameter("cloud_shadow_tex", get_field_texture())
		_composite_material.set_shader_parameter("wrap_x_enabled", _wrap_period_x > 0.0001)
		_composite_material.set_shader_parameter("wrap_origin_uv", get_wrap_origin_uv())
		_composite_material.set_shader_parameter("wrap_period_uv", get_wrap_period_uv())
	var debug_shader := ResourceLoader.load(DEBUG_SHADER_PATH, "Shader", ResourceLoader.CACHE_MODE_IGNORE) as Shader
	if debug_shader != null and _debug_quad != null:
		_debug_material = ShaderMaterial.new()
		_debug_material.shader = debug_shader
		_debug_quad.material = _debug_material
		_debug_material.set_shader_parameter("cloud_shadow_tex", get_field_texture())
		_debug_material.set_shader_parameter("wrap_x_enabled", _wrap_period_x > 0.0001)
		_debug_material.set_shader_parameter("wrap_origin_uv", get_wrap_origin_uv())
		_debug_material.set_shader_parameter("wrap_period_uv", get_wrap_period_uv())


func _resize_field() -> bool:
	var limited := DCFeatureFlags.is_limited_render_platform() \
		or (not OS.has_feature("web") and not _mobile_tier.is_empty())
	var size := resolution_for_quality(_visual_quality, limited)
	if size == _field_size and _field_image != null and _field_texture != null:
		return false
	_field_size = size
	_field_image = Image.create(size.x, size.y, false, Image.FORMAT_R8)
	_field_image.fill(Color(0.0, 0.0, 0.0, 1.0))
	if _field_texture == null:
		_field_texture = ImageTexture.create_from_image(_field_image)
	else:
		_field_texture.set_image(_field_image)
	_last_stepped_world_time = -1.0
	return true


func _build_offset_to_cell_id() -> PackedInt32Array:
	var table := PackedInt32Array()
	if _map == null or _map.width <= 0 or _map.height <= 0:
		return table
	var mw := _map.width
	var mh := _map.height
	table.resize(mw * mh)
	table.fill(-1)
	for cell in _map.all_cells():
		var col: int = cell.q + ((cell.r - (cell.r & 1)) >> 1)
		var row: int = cell.r
		if col >= 0 and col < mw and row >= 0 and row < mh:
			table[row * mw + col] = cell.index
	return table


func _configure_native_field() -> void:
	if _field_size.x <= 0 or _field_size.y <= 0:
		return
	if _native_field == null:
		if not _warned_missing_native:
			_warned_missing_native = true
			push_warning("[cloud-shadow] NativeCloudShadowField class not found in dots_ext; rebuild gdext to enable 0-RT native advection.")
		return
	var map_w := _map.width if _map != null else 0
	var map_h := _map.height if _map != null else 0
	var cell_table := _build_offset_to_cell_id()
	_native_field.call(&"configure", _field_size.x, _field_size.y, _bounds,
		0.0, _wrap_period_x, _hex_world_diameter, map_w, map_h, cell_table)
	_native_configured = true
	_weather_bytes_dirty = true


func _sync_native_params() -> void:
	if _native_field == null:
		return
	var params := {}
	for key in AUTHORED_PARAMS:
		var val = MaterialSyncHub.get_param(&"cloud_shadow_field", key, null)
		if val != null:
			params[String(key)] = float(val)
	_native_field.call(&"set_params", params)


func _extract_weather_bytes() -> PackedByteArray:
	if _world == null or _world.weather_lut_tex == null:
		return PackedByteArray()
	var tex: Texture2D = _world.weather_lut_tex
	if tex.has_meta(WEATHER_CURTAIN_LUT_PAIR):
		var pair = tex.get_meta(WEATHER_CURTAIN_LUT_PAIR)
		if pair is Array and pair.size() >= 2 and pair[1] is PackedByteArray:
			return pair[1]
	var img := tex.get_image()
	if img == null:
		return PackedByteArray()
	if img.get_format() != Image.FORMAT_RGBA8:
		img = img.duplicate()
		img.convert(Image.FORMAT_RGBA8)
	return img.get_data()


func _extract_wind_bytes() -> PackedByteArray:
	if not _wind_source._current_wind_bytes.is_empty():
		return _wind_source._current_wind_bytes
	if _world != null and _map != null:
		var published = _world.published_weather_wind_bytes(_map)
		if published is PackedByteArray:
			return published
	return PackedByteArray()


func _push_weather_and_wind_to_native(snap_immediately: bool) -> void:
	_weather_bytes_dirty = false
	if _native_field == null or not _native_configured:
		return
	var weather_bytes := _extract_weather_bytes()
	var wind_bytes := _extract_wind_bytes()
	_native_field.call(&"update_weather_and_wind", weather_bytes, wind_bytes, snap_immediately)


func _step_field_frame() -> void:
	var current_frame := Engine.get_process_frames()
	if _last_step_frame == current_frame:
		return
	var real_dt := clampf(_pending_real_dt, 0.0, 0.1)
	var advect_dt := 0.0
	if _last_stepped_world_time >= 0.0:
		if _world_time < _last_stepped_world_time:
			if _native_field != null and _native_configured:
				_native_field.call(&"reset_history", _world_time)
		else:
			advect_dt = clampf(_world_time - _last_stepped_world_time, 0.0, 0.25)
	_pending_real_dt = 0.0
	_last_stepped_world_time = _world_time
	_last_step_frame = current_frame
	_step_field_now(real_dt, advect_dt)


func _step_field_now(real_dt: float, advect_dt: float) -> void:
	if not _has_weather_source or _field_image == null or _field_texture == null:
		return
	if _native_field == null or not _native_configured:
		return
	var bytes: PackedByteArray = _native_field.call(&"step", real_dt, advect_dt, _world_time)
	var expected := _field_size.x * _field_size.y
	if bytes.size() != expected:
		return
	_field_image.set_data(_field_size.x, _field_size.y, false, Image.FORMAT_R8, bytes)
	_field_texture.update(_field_image)
	_step_count += 1


func _clear_field_texture() -> void:
	if _field_image == null or _field_texture == null:
		return
	_field_image.fill(Color(0.0, 0.0, 0.0, 1.0))
	_field_texture.update(_field_image)


func _configure_geometry() -> void:
	if _composite_quad == null:
		return
	var bounds := _bounds
	var x0 := bounds.position.x
	var span := bounds.size.x
	var u0 := 0.0
	var u_span := 1.0
	if _wrap_period_x > 0.0001:
		x0 = 0.0
		span = _wrap_period_x
		u0 = get_wrap_origin_uv()
		u_span = get_wrap_period_uv()
	var y0 := bounds.position.y
	var y1 := bounds.position.y + bounds.size.y
	var vertices := PackedVector2Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	var offsets := PackedFloat32Array([0.0])
	if _wrap_period_x > 0.0001:
		offsets = PackedFloat32Array([-_wrap_period_x, 0.0, _wrap_period_x])
	for offset_index in range(offsets.size()):
		var x_offset := offsets[offset_index]
		var first := vertices.size()
		vertices.append_array(PackedVector2Array([
			Vector2(x0 + x_offset, y0),
			Vector2(x0 + span + x_offset, y0),
			Vector2(x0 + span + x_offset, y1),
			Vector2(x0 + x_offset, y1),
		]))
		uv.append_array(PackedVector2Array([
			Vector2(u0, 0.0), Vector2(u0 + u_span, 0.0),
			Vector2(u0 + u_span, 1.0), Vector2(u0, 1.0),
		]))
		indices.append_array(PackedInt32Array([
			first, first + 1, first + 2, first, first + 2, first + 3,
		]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_composite_quad.mesh = mesh
	if _debug_quad != null:
		_debug_quad.mesh = mesh


static func _shared_noise_texture() -> Texture2D:
	if _noise_texture_cache != null:
		return _noise_texture_cache
	var image := ResourceLoader.load(
		CLOUD_NOISE_TEXTURE_PATH, "Image", ResourceLoader.CACHE_MODE_IGNORE) as Image
	if image == null:
		return null
	_noise_texture_cache = ImageTexture.create_from_image(image)
	return _noise_texture_cache


func _push_noise_texel_world() -> void:
	if _field_material == null:
		return
	var texture := _shared_noise_texture()
	var width := float(texture.get_width()) if texture != null else 512.0
	var period := maxf(_wrap_period_x, 1.0) / maxf(round(float(MaterialSyncHub.get_param(
		&"cloud_shadow_field", &"cloud_shadow_tile_repeat", 1.0))), 1.0)
	_field_material.set_shader_parameter("cloud_noise_texel_world", period / maxf(width, 1.0))


func _sync_weather_sources(force: bool) -> void:
	var had_weather_source := _has_weather_source
	if _world == null:
		_has_weather_source = false
		if had_weather_source:
			weather_source_changed.emit()
		_update_visibility()
		return
	var current: Texture2D = _world.weather_lut_tex
	var previous: Texture2D = _world.weather_lut_prev_tex
	_has_weather_source = has_valid_weather_source(current, _world.lut_dims)
	if _field_material != null and (force or _has_weather_source):
		_field_material.set_shader_parameter("weather_lut", current)
		_field_material.set_shader_parameter("weather_lut_prev", previous if previous != null else current)
		_field_material.set_shader_parameter("has_weather_prev", previous != null)
		_field_material.set_shader_parameter("lut_dims", Vector2(_world.lut_dims))
	if had_weather_source != _has_weather_source:
		weather_source_changed.emit()
	_weather_bytes_dirty = true
	_update_visibility()


func _sync_wind_lut(force: bool) -> void:
	var changed: bool = _wind_source.update()
	if not changed and not force:
		return
	if changed:
		_weather_bytes_dirty = true
		_mark_dirty()
	if _field_material != null:
		_field_material.set_shader_parameter("wind_lut", _wind_source.current)
		_field_material.set_shader_parameter("wind_lut_prev", _wind_source.previous)
		_field_material.set_shader_parameter("has_wind_prev", _wind_source.has_previous)
		_field_material.set_shader_parameter("has_local_wind", _wind_source.current != null)
	wind_lut_changed.emit(_wind_source.current, _wind_source.previous, _wind_source.has_previous)


func _mark_dirty() -> void:
	_dirty = true
	if _map_drawn and _world != null and _has_weather_source and _native_configured:
		if _weather_bytes_dirty:
			_push_weather_and_wind_to_native(false)
		_step_field_now(0.0, 0.0)


func _update_visibility() -> void:
	var ready := _has_weather_source and get_field_texture() != null
	if _composite_quad != null:
		_composite_quad.visible = ready and not _direct_mode and not _debug_view
	if _debug_quad != null:
		_debug_quad.visible = ready and _debug_view
	_push_composite_night_visibility()
	_push_debug_material_inputs()


func _push_debug_material_inputs() -> void:
	if _debug_material == null:
		return
	_debug_material.set_shader_parameter("cloud_shadow_tex", get_field_texture())
	_debug_material.set_shader_parameter("wrap_x_enabled", _wrap_period_x > 0.0001)
	_debug_material.set_shader_parameter("wrap_origin_uv", get_wrap_origin_uv())
	_debug_material.set_shader_parameter("wrap_period_uv", get_wrap_period_uv())


func _push_composite_night_visibility() -> void:
	if _composite_material == null:
		return
	var visibility := 1.0 - _night_factor
	if is_equal_approx(visibility, _last_night_visibility):
		return
	_composite_material.set_shader_parameter("night_visibility", visibility)
	_last_night_visibility = visibility
