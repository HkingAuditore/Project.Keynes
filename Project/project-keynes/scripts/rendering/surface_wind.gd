extends RefCounted

## Local near-surface wind field shared by vegetation, water, weather, smoke,
## crops and windmills. NativeCloudShadowField owns the compact periodic grid
## and outputs three RGBA8 bands:
##   0: previous wind (xy direction*speed, gust, pressure)
##   1: current wind
##   2: previous rotor phasor xy, current rotor phasor xy
## The rendered texture is uploaded at 15 Hz on desktop and 8 Hz on limited
## devices; shaders interpolate the two wind bands with surface_wind_phase.

const CellTableUpload = preload("res://scripts/rendering/bakers/cell_table_upload.gd")
const VegetationTypeScript = preload("res://scripts/geography/vegetation_type.gd")
const WeatherWindSourceScript = preload("res://scripts/rendering/weather_wind_source.gd")

const DESKTOP_CELLS_PER_HEX := 3
const LIMITED_CELLS_PER_HEX := 2
const DESKTOP_MAX_DIMS := Vector2i(240, 144)
const LIMITED_MAX_DIMS := Vector2i(160, 96)
const DESKTOP_UPDATE_HZ := 15.0
const LIMITED_UPDATE_HZ := 8.0
const MAX_VISUAL_DELTA := 0.1
const MAX_VISUAL_SPEED := 2.5
const STATIC_REFRESH_SECONDS := 1.0

const GLOBAL_BOUND := &"surface_wind_bound"
const GLOBAL_TIME := &"surface_wind_time"
const GLOBAL_DOMAIN := &"surface_wind_domain"
const GLOBAL_PHASE := &"surface_wind_phase"
const GLOBAL_TEXTURE := &"surface_wind_tex"

var _native_field: Object = null
var _image: Image = null
var _texture: ImageTexture = null
var _field_size := Vector2i.ZERO
var _domain := Rect2()
var _map: MapData = null
var _world: WorldData = null
var _cell_index_revision := -1
var _hex_size := 22.0
var _limited := false
var _update_hz := DESKTOP_UPDATE_HZ
var _offsets := PackedInt32Array()
var _drag := PackedFloat32Array()
var _zero_town := PackedByteArray()
var _published_town := PackedByteArray()
var _wind_bytes := PackedByteArray()
var _wind_source_key: Array = []
var _wind_source_missing := true
var _calm_wind_bytes := PackedByteArray()
var _native_configured := false
var _inputs_seeded := false
var _dirty := true
var _input_accum := 1.0
var _static_refresh_accum := 0.0
var _pending_visual_dt := 0.0
var _wall_since_step := 0.0
var _visual_time := 0.0
var _phase := 0.0
var _step_count := 0
var _warned_missing_native := false


func advance(host, delta: float) -> void:
	if DisplayServer.get_name() == "headless":
		_clear_binding()
		return
	if _disabled_for_quality(host):
		_clear_binding()
		return
	var map: MapData = host._map
	var world: WorldData = host._world
	if map == null or world == null or map.cell_count() <= 0 or map.width <= 0 or map.height <= 0:
		_clear_binding()
		return
	var next_hex := maxf(float(host.hex_size), 4.0)
	var next_limited := _uses_limited_budget(host)
	var next_size := _resolution_for(map, next_hex, next_limited)
	var period := maxf(float(host._wrap_period_x()), 1.0)
	var next_domain := Rect2(0.0, -0.75 * next_hex, period,
		float(map.height) * next_hex * 1.5)
	if not _configure_if_needed(host, map, world, next_hex, next_limited, next_size, next_domain):
		return

	var safe_delta := clampf(delta, 0.0, MAX_VISUAL_DELTA)
	var visual_dt := safe_delta * 0.65
	if bool(host._clock_running):
		var speed := clampf(float(host._clock_speed_multiplier), 0.0, MAX_VISUAL_SPEED)
		visual_dt = safe_delta * maxf(speed, 0.35)
	_visual_time += visual_dt
	_pending_visual_dt += visual_dt
	if visual_dt > 0.0:
		_wall_since_step += safe_delta
	_static_refresh_accum += safe_delta
	if _static_refresh_accum >= STATIC_REFRESH_SECONDS:
		_static_refresh_accum = fmod(_static_refresh_accum, STATIC_REFRESH_SECONDS)
		_dirty = true

	var interval := 1.0 / _update_hz
	if _step_count <= 0:
		if _push_inputs(host):
			_dirty = false
			if _step_and_upload(0.0):
				_pending_visual_dt = 0.0
				_wall_since_step = 0.0
				_phase = 0.0
		else:
			_dirty = true
	else:
		# Input refreshes update the C++ target wind without interrupting the
		# active [0..1] interpolation phase between uploaded texture bands.
		var should_step := _wall_since_step >= interval and _pending_visual_dt > 0.0
		if _dirty or should_step:
			if _push_inputs(host):
				_dirty = false
			else:
				_dirty = true
		if should_step:
			if _step_and_upload(_pending_visual_dt):
				_pending_visual_dt = 0.0
				_wall_since_step = clampf(_wall_since_step - interval, 0.0, interval)
		_phase = clampf(_wall_since_step / interval, 0.0, 1.0)
	_publish_globals()


func mark_inputs_dirty() -> void:
	_dirty = true
	_input_accum = 1.0
	_static_refresh_accum = STATIC_REFRESH_SECONDS


func clear() -> void:
	_clear_binding()
	_native_field = null
	_image = null
	_texture = null
	_field_size = Vector2i.ZERO
	_domain = Rect2()
	_map = null
	_world = null
	_cell_index_revision = -1
	_offsets = PackedInt32Array()
	_drag = PackedFloat32Array()
	_zero_town = PackedByteArray()
	_published_town = PackedByteArray()
	_wind_bytes = PackedByteArray()
	_wind_source_key.clear()
	_wind_source_missing = true
	_calm_wind_bytes = PackedByteArray()
	_native_configured = false
	_inputs_seeded = false
	_dirty = true
	_input_accum = 1.0
	_static_refresh_accum = 0.0
	_pending_visual_dt = 0.0
	_wall_since_step = 0.0
	_visual_time = 0.0
	_phase = 0.0
	_step_count = 0


func diagnostics() -> Dictionary:
	return {
		"configured": _native_configured,
		"field_size": _field_size,
		"domain": _domain,
		"update_hz": _update_hz,
		"limited_budget": _limited,
		"step_count": _step_count,
		"visual_time": _visual_time,
		"phase": _phase,
		"wind_bytes": _wind_bytes.size(),
		"town_bytes": _published_town.size(),
	}


func get_texture() -> Texture2D:
	return _texture


func get_domain() -> Rect2:
	return _domain


func get_field_size() -> Vector2i:
	return _field_size


func get_step_count() -> int:
	return _step_count


func _disabled_for_quality(host) -> bool:
	if OS.has_feature("web") or DCFeatureFlags.is_compatibility_renderer():
		return true
	var tier := String(host._mobile_quality_tier_define)
	if tier == "MOBILE_QUALITY_LOW" or tier == "MOBILE_QUALITY_MID":
		return true
	if DCFeatureFlags.is_limited_render_platform() and int(host.visual_quality) < 2:
		return true
	return false


func _uses_limited_budget(host) -> bool:
	if int(host.visual_quality) <= 0:
		return true
	if OS.has_feature("mobile") or OS.has_feature("web"):
		return true
	if not String(host._mobile_quality_tier_define).is_empty():
		return true
	return DCFeatureFlags.is_limited_render_platform()


func _resolution_for(map: MapData, hex_size: float, limited: bool) -> Vector2i:
	var density := LIMITED_CELLS_PER_HEX if limited else DESKTOP_CELLS_PER_HEX
	var limits := LIMITED_MAX_DIMS if limited else DESKTOP_MAX_DIMS
	var domain_w := maxf(float(map.width) * sqrt(3.0) * hex_size, 1.0)
	var domain_h := maxf(float(map.height) * 1.5 * hex_size, 1.0)
	var width := clampi(map.width * density, 16, limits.x)
	var height := clampi(roundi(float(width) * domain_h / domain_w), 16, limits.y)
	return Vector2i(width, height)


func _configure_if_needed(host, map: MapData, world: WorldData, hex_size: float,
		limited: bool, size: Vector2i, domain: Rect2) -> bool:
	var changed := not _native_configured or _map != map or _world != world \
		or _cell_index_revision != map.cell_index_revision \
		or not is_equal_approx(_hex_size, hex_size) or _limited != limited \
		or _field_size != size or _domain != domain
	if not changed:
		return true
	if _native_field == null and ClassDB.class_exists(&"NativeCloudShadowField"):
		_native_field = ClassDB.instantiate(&"NativeCloudShadowField")
	if _native_field == null or not _native_field.has_method(&"update_surface_wind") \
			or not _native_field.has_method(&"step_surface_wind"):
		if not _warned_missing_native:
			_warned_missing_native = true
			push_warning("[surface-wind] NativeCloudShadowField surface-wind API unavailable; shaders keep their legacy fallback.")
		_clear_binding()
		return false
	var cells := map.cell_count()
	var offsets := CellTableUpload._build_offset_to_index(map, map.width, map.height)
	if offsets.size() != map.width * map.height:
		_clear_binding()
		return false

	_map = map
	_world = world
	_cell_index_revision = map.cell_index_revision
	_hex_size = hex_size
	_limited = limited
	_update_hz = LIMITED_UPDATE_HZ if limited else DESKTOP_UPDATE_HZ
	_field_size = size
	_domain = domain
	_offsets = offsets
	_drag = _build_drag_table()
	_zero_town.resize(cells)
	_zero_town.fill(0)
	_published_town = _zero_town
	_wind_bytes = PackedByteArray()
	_wind_source_key.clear()
	_wind_source_missing = true
	_calm_wind_bytes = _make_calm_wind_bytes(cells)
	_native_field.call(&"configure", size.x, size.y, domain, 0.0, domain.size.x,
		2.0 * hex_size, map.width, map.height, _offsets)
	_image = Image.create(size.x, size.y * 3, false, Image.FORMAT_RGBA8)
	_image.fill(Color8(128, 128, 0, 0))
	_image.fill_rect(Rect2i(0, size.y * 2, size.x, size.y), Color8(255, 128, 255, 128))
	if _texture == null or _texture.get_size() != Vector2(size.x, size.y * 3):
		_texture = ImageTexture.create_from_image(_image)
	else:
		_texture.set_image(_image)
	_native_configured = true
	_inputs_seeded = false
	_dirty = true
	_input_accum = 1.0
	_static_refresh_accum = 0.0
	_pending_visual_dt = 0.0
	_wall_since_step = 0.0
	_phase = 0.0
	_step_count = 0
	return true


func _build_drag_table() -> PackedFloat32Array:
	var table := PackedFloat32Array()
	var count := VegetationTypeScript.VEG.size()
	table.resize(count)
	table.fill(0.08)
	for veg in [
		VegetationTypeScript.VEG.TAIGA,
		VegetationTypeScript.VEG.TEMPERATE_DECIDUOUS,
		VegetationTypeScript.VEG.TEMPERATE_CONIFER,
		VegetationTypeScript.VEG.SUBTROPICAL_FOREST,
		VegetationTypeScript.VEG.TROPICAL_RAINFOREST,
		VegetationTypeScript.VEG.TROPICAL_DRY_FOREST,
		VegetationTypeScript.VEG.CLOUD_FOREST,
		VegetationTypeScript.VEG.MONSOON_FOREST,
	]:
		table[int(veg)] = 0.58
	for veg in [
		VegetationTypeScript.VEG.BOREAL_SHRUB,
		VegetationTypeScript.VEG.MEDITERRANEAN_SHRUB,
		VegetationTypeScript.VEG.SAVANNA,
		VegetationTypeScript.VEG.DESERT_SCRUB,
		VegetationTypeScript.VEG.OASIS_VEG,
		VegetationTypeScript.VEG.MANGROVE,
		VegetationTypeScript.VEG.SWAMP,
		VegetationTypeScript.VEG.PEAT_BOG,
	]:
		table[int(veg)] = 0.24
	table[int(VegetationTypeScript.VEG.MANGROVE)] = 0.42
	table[int(VegetationTypeScript.VEG.PEAT_BOG)] = 0.42
	return table


func _make_calm_wind_bytes(cells: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(maxi(cells, 0) * 4)
	for i in cells:
		var offset := i * 4
		bytes[offset] = 128
		bytes[offset + 1] = 128
	return bytes


func _push_inputs(host) -> bool:
	if not _native_configured or _native_field == null or _map == null or _world == null:
		return false
	var cells := _map.cell_count()
	var wind_bytes := _resolve_wind_bytes(host, cells)
	if wind_bytes.size() < cells * 4:
		wind_bytes = _calm_wind_bytes
	if wind_bytes.size() < cells * 4:
		return false
	_published_town = _resolve_town_bytes(host, cells)
	var elevation := PackedFloat32Array()
	if _map.elevation_arr.size() == cells:
		elevation = _map.elevation_arr
	var vegetation := PackedByteArray()
	if _map.vegetation_arr.size() == cells:
		vegetation = _map.vegetation_arr
	var inputs := {
		"wind": wind_bytes,
		"offsets": _offsets,
		"elevation": elevation,
		"vegetation": vegetation,
		"drag": _drag,
		"town": _published_town,
		"columns": _map.width,
		"rows": _map.height,
		"reset": not _inputs_seeded,
	}
	_wind_bytes = wind_bytes
	var accepted := bool(_native_field.call(&"update_surface_wind", inputs))
	if accepted:
		_inputs_seeded = true
	return accepted


func _resolve_wind_bytes(host, cells: int) -> PackedByteArray:
	var world := host._world as WorldData
	var map := host._map as MapData
	if world == null or map == null:
		return PackedByteArray()
	var published = world.published_weather_wind_bytes(map)
	if published is PackedByteArray:
		var key := [map.get_instance_id(), int(map.cell_index_revision),
			int(world.weather_lut_update_usec), world.lut_dims]
		if key == _wind_source_key and not _wind_source_missing \
				and _wind_bytes.size() >= cells * 4:
			return _wind_bytes
		_wind_source_key = key
		_wind_source_missing = false
		var bytes := PackedByteArray(published)
		if bytes.is_empty() or bytes.size() < cells * 4:
			bytes = _calm_wind_bytes
		_wind_bytes = bytes
		return bytes
	# Standalone previews and saves that have not published a weather LUT still
	# expose map wind arrays. Rebuild each tick so preview edits stay visible.
	var dims := world.lut_dims
	if dims.x <= 0 or dims.y <= 0 or dims.x * dims.y < cells:
		dims = Vector2i(maxi(map.width, 1), maxi(map.height, 1))
	var built := WeatherWindSourceScript.build_bytes(map, dims, host._world_ext)
	if built.size() >= cells * 4:
		_wind_source_key.clear()
		_wind_source_missing = false
		return built
	_wind_source_key.clear()
	_wind_source_missing = true
	return _calm_wind_bytes


func _resolve_town_bytes(host, cells: int) -> PackedByteArray:
	var buildings = host._building_visual_layer
	if buildings != null:
		var intel = buildings.get(&"_intel")
		if intel != null and intel.has_method(&"settlement_core_buckets"):
			var buckets: PackedByteArray = intel.settlement_core_buckets()
			if buckets.size() == cells:
				return buckets
		if buildings.has_method(&"settlement_core_bucket"):
			var buckets := PackedByteArray()
			buckets.resize(cells)
			for i in cells:
				buckets[i] = clampi(int(buildings.settlement_core_bucket(i)), 0, 255)
			return buckets
	return _zero_town


func _step_and_upload(dt: float) -> bool:
	if not _native_configured or _native_field == null or _image == null or _texture == null:
		return false
	var bytes: PackedByteArray = _native_field.call(&"step_surface_wind", dt, _visual_time)
	var expected := _field_size.x * _field_size.y * 12
	if bytes.size() != expected:
		return false
	_image.set_data(_field_size.x, _field_size.y * 3, false, Image.FORMAT_RGBA8, bytes)
	_texture.update(_image)
	_step_count += 1
	return true


func _publish_globals() -> void:
	if not _native_configured or _texture == null or _step_count <= 0:
		_clear_binding()
		return
	RenderingServer.global_shader_parameter_set(GLOBAL_DOMAIN,
		Vector4(_domain.position.x, _domain.position.y,
			1.0 / maxf(_domain.size.x, 0.0001), 1.0 / maxf(_domain.size.y, 0.0001)))
	RenderingServer.global_shader_parameter_set(GLOBAL_TEXTURE, _texture)
	RenderingServer.global_shader_parameter_set(GLOBAL_TIME, _visual_time)
	RenderingServer.global_shader_parameter_set(GLOBAL_PHASE, clampf(_phase, 0.0, 1.0))
	RenderingServer.global_shader_parameter_set(GLOBAL_BOUND, true)


func _clear_binding() -> void:
	if DisplayServer.get_name() == "headless":
		return
	RenderingServer.global_shader_parameter_set(GLOBAL_BOUND, false)
	RenderingServer.global_shader_parameter_set(GLOBAL_TEXTURE, null)
	RenderingServer.global_shader_parameter_set(GLOBAL_DOMAIN, Vector4(0.0, 0.0, 1.0, 1.0))
	RenderingServer.global_shader_parameter_set(GLOBAL_PHASE, 0.0)
	RenderingServer.global_shader_parameter_set(GLOBAL_TIME, 0.0)
