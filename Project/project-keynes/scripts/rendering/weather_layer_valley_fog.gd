extends RefCounted

const NOISE_PATH := "res://assets/textures/weather/valley_fog_noise.png"

const INSPECTOR_GROUPS := [
	["Range & Thresholds", "valley_fog_", [
		&"valley_fog_humidity_start",
		&"valley_fog_humidity_full",
		&"valley_fog_humidity_gamma",
		&"valley_fog_wind_calm",
		&"valley_fog_wind_disperse",
		&"valley_fog_wind_floor",
		&"valley_fog_depression_weight",
		&"valley_fog_base_potential",
		&"valley_fog_flat_thickness",
		&"valley_fog_valley_thickness",
		&"valley_fog_elev_min",
		&"valley_fog_elev_max",
		&"valley_fog_edge_start",
		&"valley_fog_edge_full",
	]],
	["Shading & Motion", "valley_fog_", [
		&"valley_fog_extinction",
		&"valley_fog_opacity",
		&"valley_fog_top_offset",
		&"valley_fog_noise_height",
		&"valley_fog_noise_period_hex",
		&"valley_fog_drift",
		&"valley_fog_filament_strength",
		&"valley_fog_side_light",
		&"valley_fog_far_opacity",
		&"valley_fog_shared_light_strength",
		&"valley_fog_detail",
		&"valley_fog_debug",
	]],
	["Inland Atmosphere", "atmosphere_", [
		&"atmosphere_haze_opacity",
		&"atmosphere_haze_strength",
		&"atmosphere_height_base",
		&"atmosphere_height_top",
		&"atmosphere_height_falloff",
		&"atmosphere_valley_boost",
		&"atmosphere_humidity_weight",
		&"atmosphere_sun_scatter",
		&"atmosphere_far_opacity",
		&"atmosphere_color",
	]],
]

const TUNABLES := {
	&"valley_fog_humidity_start": [0.16, "0,1.5,0.01"],
	&"valley_fog_humidity_full": [0.58, "0.05,2.0,0.01"],
	&"valley_fog_humidity_gamma": [0.78, "0.2,3.0,0.02"],
	&"valley_fog_wind_calm": [1.35, "0,4.0,0.05"],
	&"valley_fog_wind_disperse": [2.55, "0.1,6.0,0.05"],
	&"valley_fog_wind_floor": [0.20, "0,1.0,0.01"],
	&"valley_fog_depression_weight": [0.45, "0,1.0,0.01"],
	&"valley_fog_base_potential": [0.0, "0,1.0,0.01"],
	&"valley_fog_flat_thickness": [0.022, "0,0.12,0.001"],
	&"valley_fog_valley_thickness": [0.068, "0,0.20,0.001"],
	&"valley_fog_elev_min": [0.0, "0,1.0,0.01"],
	&"valley_fog_elev_max": [1.0, "0,1.0,0.01"],
	&"valley_fog_edge_start": [0.32, "0,0.95,0.01"],
	&"valley_fog_edge_full": [0.80, "0.05,1.0,0.01"],
	&"valley_fog_extinction": [32.0, "0,128,0.5"],
	&"valley_fog_opacity": [0.78, "0,1,0.01"],
	&"valley_fog_top_offset": [0.0, "-0.10,0.10,0.0005"],
	&"valley_fog_noise_height": [0.005, "0,0.02,0.0005"],
	&"valley_fog_noise_period_hex": [28.0, "4,64,1"],
	&"valley_fog_drift": [40.0, "0,160,1"],
	&"valley_fog_filament_strength": [0.24, "0,0.75,0.01"],
	&"valley_fog_side_light": [0.13, "0,0.5,0.01"],
	&"valley_fog_far_opacity": [0.58, "0,1,0.01"],
	&"valley_fog_shared_light_strength": [0.72, "0,1,0.01"],
	&"valley_fog_detail": [2, "Static,Flow,Flow and Lighting"],
	&"valley_fog_debug": [0, "Off,Ground Height,Thickness,Alpha,Humidity,Depression,Atmosphere"],
	&"atmosphere_haze_opacity": [0.34, "0,1,0.01"],
	&"atmosphere_haze_strength": [1.15, "0,4,0.02"],
	&"atmosphere_height_base": [0.0, "0,0.8,0.01"],
	&"atmosphere_height_top": [0.62, "0.05,1,0.01"],
	&"atmosphere_height_falloff": [1.65, "0.3,5,0.05"],
	&"atmosphere_valley_boost": [0.55, "0,2.5,0.05"],
	&"atmosphere_humidity_weight": [0.45, "0,1,0.01"],
	&"atmosphere_sun_scatter": [0.18, "0,0.8,0.01"],
	&"atmosphere_far_opacity": [0.72, "0,1,0.01"],
	&"atmosphere_color": [Color(0.68, 0.80, 0.92, 1.0), ""],
}

var compiled := false
var _tuning: Dictionary = {}
var _texture: Texture2DArray
var _noise: Texture2D
var _height: TextureLayered
var _height_legacy: Texture2D
var _world_id := 0
var _stamp := -1
var _current_layer := 0
var _previous_layer := 0
var _generation := 0
var _active := false
var upload_usec := 0
var _world_lighting_tex: Texture2D
var _world_lighting_bound := false
var _world_lighting_radiance_scale := 2.0


func set_world_lighting_inputs(texture: Texture2D, bound: bool, radiance_scale: float,
		material: ShaderMaterial = null) -> void:
	_world_lighting_tex = texture
	_world_lighting_bound = bound and texture != null
	_world_lighting_radiance_scale = maxf(radiance_scale, 0.001)
	if material != null:
		push_world_lighting_inputs(material)


func push_world_lighting_inputs(material: ShaderMaterial) -> void:
	if material == null:
		return
	if _world_lighting_tex != null:
		material.set_shader_parameter("world_lighting_tex", _world_lighting_tex)
	material.set_shader_parameter("world_lighting_tex_bound", _world_lighting_bound)
	material.set_shader_parameter("world_lighting_radiance_scale", _world_lighting_radiance_scale)


static func inspector_properties() -> Array[Dictionary]:
	var properties: Array[Dictionary] = [{
		"name": "Valley Fog", "type": TYPE_NIL, "usage": PROPERTY_USAGE_CATEGORY,
	}]
	for group in INSPECTOR_GROUPS:
		properties.append({
			"name": group[0], "type": TYPE_NIL, "usage": PROPERTY_USAGE_GROUP,
			"hint_string": group[1],
		})
		for parameter in group[2]:
			var setting: Array = TUNABLES[parameter]
			var type := typeof(setting[0])
			var hint := PROPERTY_HINT_RANGE
			if type == TYPE_INT:
				hint = PROPERTY_HINT_ENUM
			elif type == TYPE_COLOR:
				hint = PROPERTY_HINT_COLOR_NO_ALPHA
			properties.append({"name": parameter, "type": type, "usage": PROPERTY_USAGE_EDITOR,
				"hint": hint, "hint_string": setting[1]})
	return properties


func get_tuning(parameter: StringName, material: ShaderMaterial) -> Variant:
	if not TUNABLES.has(parameter):
		return null
	if compiled and material != null:
		var live: Variant = material.get_shader_parameter(parameter)
		if live != null:
			return live
	return MaterialSyncHub.get_param(&"weather_overlay", parameter, _tuning.get(parameter, TUNABLES[parameter][0]))


func set_tuning(parameter: StringName, value: Variant, material: ShaderMaterial,
		layer: WeatherLayer = null) -> bool:
	if not TUNABLES.has(parameter):
		return false
	_tuning[parameter] = value
	MaterialSyncHub.push_param(&"weather_overlay", parameter, value)
	if compiled and material != null:
		material.set_shader_parameter(parameter, value)
		if layer != null:
			push(layer)
	return true


# Material Inspector edits can also be made directly on the overlay resource.
func capture_tuning(material: ShaderMaterial) -> void:
	if not compiled or material == null:
		return
	_tuning.clear()
	for parameter in TUNABLES:
		var value: Variant = material.get_shader_parameter(parameter)
		if value != null and value != MaterialSyncHub.get_param(&"weather_overlay", parameter, null):
			_tuning[parameter] = value


func restore_tuning(material: ShaderMaterial) -> void:
	if not compiled:
		return
	for parameter in _tuning:
		material.set_shader_parameter(parameter, _tuning[parameter])


func release(material: ShaderMaterial) -> void:
	if compiled and material != null:
		material.set_shader_parameter("valley_fog_active", false)
		material.set_shader_parameter("valley_fog_table", null)
		material.set_shader_parameter("valley_fog_noise", null)
		material.set_shader_parameter("visual_height_tiles", null)
		material.set_shader_parameter("height_tex", null)
	_texture = null
	_noise = null
	_height = null
	_height_legacy = null
	_world_id = 0
	_stamp = -1
	_generation = 0
	_active = false
	upload_usec = 0


func _frame_can_contribute(material: ShaderMaterial, has_land: bool,
		max_humidity: float, min_wind: float) -> bool:
	if not has_land:
		return false
	if int(get_tuning(&"valley_fog_debug", material)) != 0:
		return true
	var humidity_start := float(get_tuning(&"valley_fog_humidity_start", material))
	var base_potential := float(get_tuning(&"valley_fog_base_potential", material))
	var atmos_opacity := float(get_tuning(&"atmosphere_haze_opacity", material))
	var atmos_strength := float(get_tuning(&"atmosphere_haze_strength", material))
	var atmos_hum_weight := float(get_tuning(&"atmosphere_humidity_weight", material))
	if atmos_opacity > 0.0 and atmos_strength > 0.0 \
			and (atmos_hum_weight < 0.999 or max_humidity > humidity_start):
		return true
	var fog_opacity := float(get_tuning(&"valley_fog_opacity", material))
	var fog_extinction := float(get_tuning(&"valley_fog_extinction", material))
	if fog_opacity <= 0.0 or fog_extinction <= 0.0:
		return false
	var elev_min := float(get_tuning(&"valley_fog_elev_min", material))
	var elev_max := float(get_tuning(&"valley_fog_elev_max", material))
	if elev_min >= elev_max:
		return false
	if base_potential > 0.0:
		return true
	var wind_floor := float(get_tuning(&"valley_fog_wind_floor", material))
	var wind_disperse := float(get_tuning(&"valley_fog_wind_disperse", material))
	return max_humidity > humidity_start and (wind_floor > 0.0 or min_wind < wind_disperse)


func push(layer: WeatherLayer) -> void:
	if not compiled or not layer._render_gate_open or layer._overlay_mat == null:
		return
	var world: WorldData = layer._world_ref
	var material := layer._overlay_mat
	if world == null:
		if _world_id != 0:
			release(material)
		return
	if _world_id != world.get_instance_id():
		release(material)
		_world_id = world.get_instance_id()
	var tiled := layer._visual_tiles_active()
	var tiled_height: TextureLayered = layer._visual_tiles.height if tiled else null
	var legacy_height: Texture2D = world.height_tex if not tiled else null
	if _height != tiled_height or _height_legacy != legacy_height:
		_height = tiled_height
		_height_legacy = legacy_height
		if tiled:
			material.set_shader_parameter("visual_height_tiles", _height)
		else:
			material.set_shader_parameter("height_tex", _height_legacy)
		material.set_shader_parameter("valley_fog_sea_level", world.sea_level)
	var frame := world.valley_fog
	var height_ready := (_height != null or _height_legacy != null) \
		and (layer._state.weather_map == null or frame.belongs_to(layer._state.weather_map))
	var stamp := world.weather_lut_update_usec
	var needs_data := height_ready and stamp == frame.stamp and not frame.current.is_empty() and (
		_frame_can_contribute(material, frame.has_land, frame.max_humidity, frame.min_wind)
		or (layer._wx_pushed_lerp < 1.0 and _frame_can_contribute(material,
			frame.previous_has_land, frame.previous_max_humidity, frame.previous_min_wind)))
	if needs_data \
			and (stamp != _stamp or _texture == null or _generation != frame.generation):
		if frame.generation == _generation and _texture != null:
			# Retime an unchanged endpoint without uploading it again.
			_stamp = stamp
		else:
			if _noise == null:
				_noise = ResourceLoader.load(NOISE_PATH, "Texture2D") as Texture2D
				material.set_shader_parameter("valley_fog_noise", _noise)
			if _noise != null:
				var started := Time.get_ticks_usec()
				_upload(layer, frame)
				upload_usec = Time.get_ticks_usec() - started
				_stamp = stamp
	elif height_ready and stamp == frame.stamp and not needs_data:
		_stamp = stamp
	var active := height_ready and _texture != null and stamp == frame.stamp and stamp == _stamp \
			and _generation == frame.generation and needs_data
	if active != _active:
		_active = active
		material.set_shader_parameter("valley_fog_active", active)


func _upload(layer: WeatherLayer, frame) -> void:
	var map_dims := Vector2i(layer._resolve_map_dims())
	if map_dims.x <= 0 or map_dims.y <= 0 or frame.current.size() != map_dims.x * map_dims.y * 4:
		return
	var image := _image(map_dims, frame.current)
	if _texture != null and frame.previous_generation == _generation and frame.generation != _generation:
		_previous_layer = _current_layer
		_current_layer = 1 - _current_layer
		_texture.update_layer(image, _current_layer)
	elif _texture != null and frame.previous_generation == frame.generation:
		_current_layer = 1 - _current_layer
		_previous_layer = _current_layer
		_texture.update_layer(image, _current_layer)
	else:
		var previous := image if frame.previous_generation == frame.generation else _image(map_dims, frame.previous)
		# Multiple publications can arrive between draws. Refill the existing pair.
		if _texture != null:
			_texture.update_layer(image, 0)
			_texture.update_layer(previous, 1)
		else:
			var images: Array[Image] = [image, previous]
			var texture := Texture2DArray.new()
			if texture.create_from_images(images) != OK:
				return
			_texture = texture
			layer._overlay_mat.set_shader_parameter("valley_fog_table", _texture)
		_current_layer = 0
		_previous_layer = 0 if frame.previous_generation == frame.generation else 1
	_generation = frame.generation
	layer._overlay_mat.set_shader_parameter("valley_fog_cur_layer", _current_layer)
	layer._overlay_mat.set_shader_parameter("valley_fog_prev_layer", _previous_layer)


func _image(dims: Vector2i, values: PackedFloat32Array) -> Image:
	var image := Image.create_from_data(dims.x, dims.y, false, Image.FORMAT_RGBAF, values.to_byte_array())
	image.convert(Image.FORMAT_RGBAH)
	return image
