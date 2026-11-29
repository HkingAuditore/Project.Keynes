extends SceneTree

# Requires a windowed renderer for framebuffer readback. Pass -- --capture-dir=<directory>
# to also save the fixed camera captures.
const SOURCE := "res://shaders/weather_overlay.gdshader"
const NOISE := "res://assets/textures/weather/valley_fog_noise.png"
const SIZE := Vector2i(240, 128)
const GRID := Vector2i(6, 4)
const TILE_COLUMNS := 3
const HEX_RADIUS := 40.0 / sqrt(3.0)
const SAMPLE_Y := 69
const LAND := 2.0 / 255.0
const FOG_TOP := 0.30
const FOG_FLOOR := 0.232

var _viewport: SubViewport
var _camera: Camera2D
var _subject: ColorRect
var _capture_dir := ""
var _failures := 0
var _benchmark := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not root.is_node_ready():
		await root.ready
	if DisplayServer.get_name() == "headless":
		push_error("valley_fog_render_test requires a windowed renderer")
		quit(1)
		return
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--capture-dir="):
			_capture_dir = argument.trim_prefix("--capture-dir=")
		if argument == "--benchmark":
			_benchmark = true
	if not _capture_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_capture_dir))
	_viewport = SubViewport.new()
	_viewport.size = SIZE
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_viewport)
	_camera = Camera2D.new()
	_camera.position = Vector2(SIZE) * 0.5
	_viewport.add_child(_camera)
	_subject = ColorRect.new()
	_subject.size = Vector2(SIZE)
	_viewport.add_child(_subject)
	var terrain := _mountain_raster()
	var field := _fog_image(Color(1.0, FOG_FLOOR, 1.0, 0.5))
	var baseline: Image
	for use_field in [true, false]:
		for tiled in [false, true]:
			var variant := ("field" if use_field else "indexed") + ("_tiled" if tiled else "_regular")
			var mat := _material(use_field, tiled, terrain)
			_set_fog(mat, field, field)
			var fog := await _capture(variant)
			_check_cutout(fog, variant)
			if baseline == null:
				baseline = fog
			else:
				_expect(_max_alpha_delta(baseline, fog) <= 2.0 / 255.0,
					"%s matches the regular cell-field ground contour" % variant)
			await _check_visibility(mat, field, variant)
			if use_field and not tiled:
				await _check_tuning(mat, field, fog)
				await _check_range_thresholds(mat)
				await _check_inland_atmosphere(mat)
				await _check_coastal_blend(mat, field)
				await _check_shared_lighting(mat, field)
				await _check_time_and_wrap(mat, field, fog)
				await _check_cloud_composition(mat, field)
	if _benchmark:
		await _measure_gpu(terrain, field)
	print("[valley-fog-render] failures=", _failures)
	_viewport.queue_free()
	await process_frame
	quit(0 if _failures == 0 else 1)


func _material(use_field: bool, tiled: bool, terrain: Image, valley_fog: bool = true) -> ShaderMaterial:
	var prefix := "#define PK_WEATHER_HIGH\n"
	if valley_fog:
		prefix += "#define PK_VALLEY_FOG\n"
	if use_field:
		prefix += "#define PK_CELL_FIELD\n"
	if tiled:
		prefix += "#define MAP_VISUAL_TILED\n"
	var shader := Shader.new()
	shader.code = prefix + FileAccess.get_file_as_string(SOURCE)
	var mat := ShaderMaterial.new()
	mat.shader = shader
	_subject.material = mat
	mat.set_shader_parameter("world_size", Vector2(SIZE))
	mat.set_shader_parameter("wrap_period_x", float(SIZE.x))
	mat.set_shader_parameter("hex_size", HEX_RADIUS)
	mat.set_shader_parameter("map_dims", Vector2(GRID))
	mat.set_shader_parameter("day_night_enabled", false)
	mat.set_shader_parameter("valley_fog_active", true)
	mat.set_shader_parameter("valley_fog_sea_level", 0.10)
	mat.set_shader_parameter("valley_fog_cur_layer", 0)
	mat.set_shader_parameter("valley_fog_prev_layer", 1)
	mat.set_shader_parameter("valley_fog_detail", 0)
	mat.set_shader_parameter("atmosphere_haze_opacity", 0.0)
	mat.set_shader_parameter("weather_warp_amp", 0.0)
	mat.set_shader_parameter("world_lighting_tex_bound", false)
	mat.set_shader_parameter("world_lighting_radiance_scale", 2.0)
	_set_visibility(mat, -1)
	var empty_weather := _image(GRID, Color(0, 0, 0, 0))
	if use_field:
		_set_clouds(mat, 0.0)
		mat.set_shader_parameter("weather_table_bound", true)
		mat.set_shader_parameter("weather_table_size", Vector2(GRID))
	else:
		var flat_index := _image(Vector2i.ONE, Color(LAND, 0, 0, 1))
		mat.set_shader_parameter("lut_dims", Vector2(GRID))
		mat.set_shader_parameter("weather_lut", ImageTexture.create_from_image(empty_weather))
		mat.set_shader_parameter("weather_lut_prev", ImageTexture.create_from_image(empty_weather))
		mat.set_shader_parameter("visual_map_index_tiles" if tiled else "map_index_atlas",
			_layers([flat_index, flat_index, flat_index]) if tiled else ImageTexture.create_from_image(flat_index))
	if tiled:
		var interior := Vector2(float(SIZE.x) / TILE_COLUMNS, SIZE.y)
		mat.set_shader_parameter("visual_domain_size", Vector2(SIZE))
		mat.set_shader_parameter("visual_grid_size", Vector2(TILE_COLUMNS, 1))
		mat.set_shader_parameter("visual_interior_size", interior)
		mat.set_shader_parameter("visual_layer_size", interior + Vector2(4, 4))
		mat.set_shader_parameter("visual_logical_resolution", Vector2(SIZE))
		mat.set_shader_parameter("visual_gutter_px", 2.0)
		mat.set_shader_parameter("visual_height_tiles", _split_height(terrain))
	else:
		mat.set_shader_parameter("height_tex", ImageTexture.create_from_image(terrain))
	return mat


func _set_clouds(mat: ShaderMaterial, coverage: float, wind_strength: float = 0.40) -> void:
	var weather := _image(GRID, Color(0, 0, coverage, 0))
	var wind_color := Color(1, 0.5, wind_strength, 1) if wind_strength > 0.0 else Color(0.5, 0.5, 0.0, 1)
	var wind := _image(GRID, wind_color)
	mat.set_shader_parameter("weather_table", _layers([weather, weather, wind, wind]))


func _set_visibility(mat: ShaderMaterial, hidden_col: int, lake_col: int = -1) -> void:
	var terrain_class := _image(GRID, Color(LAND, 0, 0, 1))
	terrain_class.fill_rect(Rect2i(0, 0, 1, GRID.y), Color.BLACK)
	var visibility := _image(GRID, Color(1, 0, 1, 1))
	if hidden_col >= 0:
		for row in GRID.y:
			visibility.set_pixel(hidden_col, row, Color(0.75, 0, 0, 1))
	if lake_col >= 0:
		for row in GRID.y:
			terrain_class.set_pixel(lake_col, row, Color(18.0 / 255.0, 0, 0, 1))
	mat.set_shader_parameter("cell_table", _layers([terrain_class, terrain_class, visibility, terrain_class]))
	mat.set_shader_parameter("cell_table_size", Vector2(GRID))
	mat.set_shader_parameter("cell_table_bound", true)
	mat.set_shader_parameter("valley_fog_visibility_required", hidden_col >= 0)


func _set_fog(mat: ShaderMaterial, current: Image, previous: Image) -> void:
	mat.set_shader_parameter("valley_fog_table", _layers([current, previous]))


func _check_cutout(fog: Image, variant: String) -> void:
	var west := fog.get_pixel(72, SAMPLE_Y).a
	var ridge := fog.get_pixel(120, SAMPLE_Y).a
	var east := fog.get_pixel(172, SAMPLE_Y).a
	var slope := fog.get_pixel(96, SAMPLE_Y).a
	var sea := fog.get_pixel(12, SAMPLE_Y).a
	_expect(west > 0.08 and east > 0.08 and ridge < 0.01 and sea < 0.01,
		"%s clear sky still shows fog in both valleys and clears the ridge and sea (%.3f, %.3f, %.3f, %.3f)"
			% [variant, west, east, ridge, sea])
	_expect(fog.get_pixel(26, SAMPLE_Y).a > 0.08,
		"%s keeps fog over below-sea-level terrain classified as land" % variant)
	_expect(slope > ridge + 0.01 and slope < west - 0.01,
		"%s fog thins continuously up the slope (%.3f)" % [variant, slope])


func _check_visibility(mat: ShaderMaterial, field: Image, variant: String) -> void:
	_set_visibility(mat, 2)
	var hidden_wet := await _capture(variant + "_hidden_wet")
	var hidden_dry := field.duplicate()
	for row in GRID.y:
		hidden_dry.set_pixel(2, row, Color(0.0, 0.95, 0.0, 0.0))
	_set_fog(mat, hidden_dry, hidden_dry)
	var hidden_changed := await _capture(variant + "_hidden_dry")
	_expect(_max_alpha_delta(hidden_wet, hidden_changed) <= 1.0 / 255.0,
		"%s neither density nor fog top leak from hidden cells into visible neighbours" % variant)
	_expect(hidden_wet.get_pixel(80, SAMPLE_Y).a < 0.01 and hidden_wet.get_pixel(160, SAMPLE_Y).a > 0.08,
		"%s exact cell visibility masks hidden fog and retains visible fog" % variant)
	mat.set_shader_parameter("cell_table_bound", false)
	var missing_mask := await _capture(variant + "_missing_visibility")
	_expect(_alpha_sum(missing_mask) < 0.01, "%s fails closed when required visibility is missing" % variant)
	_set_fog(mat, field, field)
	_set_visibility(mat, -1, 4)
	var lake := await _capture(variant + "_lake")
	_expect(lake.get_pixel(160, SAMPLE_Y).a < 0.01 and lake.get_pixel(72, SAMPLE_Y).a > 0.08,
		"%s excludes an elevated lake using the cell's water class" % variant)
	_set_visibility(mat, -1)


func _check_time_and_wrap(mat: ShaderMaterial, field: Image, wet: Image) -> void:
	_set_fog(mat, _fog_image(Color(0.0, FOG_FLOOR, 1.0, 0.5)), field)
	mat.set_shader_parameter("weather_lerp", 0.5)
	var transition := await _capture("transition")
	mat.set_shader_parameter("weather_lerp", 1.0)
	var dry := await _capture("dry")
	var middle := transition.get_pixel(72, SAMPLE_Y).a
	_expect(dry.get_pixel(72, SAMPLE_Y).a < 0.01 and middle > 0.02 and middle < wet.get_pixel(72, SAMPLE_Y).a,
		"fog interpolates from the still-contributing previous weather layer to a dry current frame")
	_set_fog(mat, field, field)
	mat.set_shader_parameter("valley_fog_detail", 2)
	var noise := load(NOISE) as Texture2D
	_expect(noise != null and noise.get_image().has_mipmaps(), "production noise is bound with mipmaps")
	mat.set_shader_parameter("valley_fog_noise", noise)
	_set_clouds(mat, 0.0, 1.0)
	mat.set_shader_parameter("world_time", 2.0)
	var detail := await _capture("flow_and_light")
	mat.set_shader_parameter("world_time", 9.0)
	var moved := await _capture("flow_moved")
	var wind_delta := _max_alpha_delta(detail, moved)
	_expect(wind_delta > 0.5 / 255.0, "local wind moves the detailed fog surface (alpha delta %.4f)" % wind_delta)
	_set_clouds(mat, 0.0, 0.0)
	var calm := await _capture("calm")
	mat.set_shader_parameter("world_time", 2.0)
	var calm_next := await _capture("calm_later")
	_expect(_max_alpha_delta(calm, calm_next) < 0.5 / 255.0, "calm weather keeps the fog pattern fixed")
	_set_clouds(mat, 0.0, 1.0)
	mat.set_shader_parameter("world_time", 2.0)
	_subject.position.x += SIZE.x
	_camera.position.x += SIZE.x
	_camera.force_update_scroll()
	var wrapped := await _capture("wrap_copy")
	_expect(_max_alpha_delta(detail, wrapped) <= 2.0 / 255.0,
		"animated fog repeats with the map when the camera crosses the wrap")
	_subject.position.x = 0.0
	_camera.position.x = SIZE.x * 0.5
	_camera.force_update_scroll()
	mat.set_shader_parameter("day_night_enabled", true)
	mat.set_shader_parameter("tod_debug_sun_position_enabled", true)
	mat.set_shader_parameter("tod_debug_sun_uv", Vector2(0.30, 0.50))
	var day := await _capture("valley_day")
	mat.set_shader_parameter("tod_debug_sun_uv", Vector2(0.80, 0.50))
	var night := await _capture("valley_night")
	var daylight_sample := day.get_pixel(72, SAMPLE_Y)
	var night_sample := night.get_pixel(72, SAMPLE_Y)
	_expect(daylight_sample.r > night_sample.r + 0.08 and absf(daylight_sample.a - night_sample.a) < 0.01,
		"night dims the local fog color while preserving its optical thickness")
	mat.set_shader_parameter("day_night_enabled", false)
	mat.set_shader_parameter("tod_debug_sun_position_enabled", false)
	mat.set_shader_parameter("valley_fog_active", false)
	var disabled := await _capture("disabled")
	_expect(_max_alpha_delta(dry, disabled) <= 1.0 / 255.0,
		"shader bypass and zero density both leave the same clear weather")


func _check_tuning(mat: ShaderMaterial, field: Image, baseline: Image) -> void:
	_set_fog(mat, field, field)
	mat.set_shader_parameter("valley_fog_opacity", 0.0)
	var transparent := await _capture("tuning_zero_opacity")
	_expect(_alpha_sum(transparent) < 1.0, "editing fog opacity immediately clears the fog")
	mat.set_shader_parameter("valley_fog_opacity", 0.78)
	mat.set_shader_parameter("valley_fog_top_offset", 0.04)
	var raised := await _capture("tuning_raised_top")
	_expect(raised.get_pixel(96, SAMPLE_Y).a > baseline.get_pixel(96, SAMPLE_Y).a + 0.1,
		"raising the fog top immediately increases opacity on the slope")
	mat.set_shader_parameter("valley_fog_top_offset", 0.0)


func _check_range_thresholds(mat: ShaderMaterial) -> void:
	var inland := _fog_image(Color(0.32, FOG_FLOOR, 0.35, 1.80))
	_set_fog(mat, inland, inland)
	mat.set_shader_parameter("atmosphere_haze_opacity", 0.0)
	var base_inland := await _capture("range_inland_default")
	var base_alpha := base_inland.get_pixel(72, SAMPLE_Y).a
	_expect(base_alpha > 0.05,
		"relaxed default range produces visible inland valley fog at moderate humidity and wind (%.3f)" % base_alpha)
	mat.set_shader_parameter("valley_fog_humidity_start", 0.45)
	var raised_hum := await _capture("range_hum_cut")
	_expect(raised_hum.get_pixel(72, SAMPLE_Y).a < 0.01,
		"raising humidity_start above cell humidity clears inland fog")
	mat.set_shader_parameter("valley_fog_base_potential", 0.50)
	var with_base := await _capture("range_base_potential")
	_expect(with_base.get_pixel(72, SAMPLE_Y).a > 0.05,
		"base_potential allows fog even when humidity is below humidity_start")
	mat.set_shader_parameter("valley_fog_base_potential", 0.0)
	mat.set_shader_parameter("valley_fog_humidity_start", 0.10)
	mat.set_shader_parameter("valley_fog_depression_weight", 0.0)
	var lowered_hum := await _capture("range_hum_open")
	_expect(lowered_hum.get_pixel(72, SAMPLE_Y).a > base_alpha + 0.04,
		"lowering humidity_start and depression_weight thickens inland fog (%.3f vs %.3f)"
			% [lowered_hum.get_pixel(72, SAMPLE_Y).a, base_alpha])
	mat.set_shader_parameter("valley_fog_wind_calm", 0.50)
	mat.set_shader_parameter("valley_fog_wind_disperse", 1.20)
	mat.set_shader_parameter("valley_fog_wind_floor", 0.0)
	var wind_cut := await _capture("range_wind_cut")
	_expect(wind_cut.get_pixel(72, SAMPLE_Y).a < 0.01,
		"tightening wind_disperse with zero wind_floor disperses windy fog")
	mat.set_shader_parameter("valley_fog_wind_floor", 0.60)
	var wind_kept := await _capture("range_wind_floor")
	_expect(wind_kept.get_pixel(72, SAMPLE_Y).a > 0.05,
		"wind_floor preserves residual fog under strong wind")
	mat.set_shader_parameter("valley_fog_elev_min", 0.45)
	var elev_cut := await _capture("range_elev_cut")
	_expect(elev_cut.get_pixel(72, SAMPLE_Y).a < 0.01,
		"raising elev_min excludes low-elevation valley fog")
	mat.set_shader_parameter("valley_fog_humidity_start", 0.16)
	mat.set_shader_parameter("valley_fog_depression_weight", 0.45)
	mat.set_shader_parameter("valley_fog_wind_calm", 1.35)
	mat.set_shader_parameter("valley_fog_wind_disperse", 2.55)
	mat.set_shader_parameter("valley_fog_wind_floor", 0.20)
	mat.set_shader_parameter("valley_fog_elev_min", 0.0)


func _check_inland_atmosphere(mat: ShaderMaterial) -> void:
	var inland := _fog_image(Color(0.35, FOG_FLOOR, 0.60, 1.0))
	_set_fog(mat, inland, inland)
	mat.set_shader_parameter("valley_fog_opacity", 0.0)
	mat.set_shader_parameter("atmosphere_haze_opacity", 0.45)
	mat.set_shader_parameter("atmosphere_height_top", 0.42)
	var atmos := await _capture("inland_atmosphere")
	var valley := atmos.get_pixel(72, SAMPLE_Y).a
	var slope := atmos.get_pixel(96, SAMPLE_Y).a
	var ridge := atmos.get_pixel(120, SAMPLE_Y).a
	var sea := atmos.get_pixel(12, SAMPLE_Y).a
	_expect(valley > 0.08 and valley > slope + 0.02 and slope > ridge + 0.02 and sea < 0.01,
		"inland atmosphere gives valley > slope > ridge depth and clears sea (%.3f, %.3f, %.3f, %.3f)"
			% [valley, slope, ridge, sea])
	mat.set_shader_parameter("atmosphere_height_top", 0.90)
	var taller := await _capture("inland_atmosphere_tall")
	_expect(taller.get_pixel(120, SAMPLE_Y).a > ridge + 0.04,
		"raising atmosphere_height_top extends atmospheric depth onto the ridge")
	_set_visibility(mat, 2)
	var hidden_atmos := await _capture("inland_atmosphere_hidden")
	_expect(hidden_atmos.get_pixel(80, SAMPLE_Y).a < 0.01 and hidden_atmos.get_pixel(160, SAMPLE_Y).a > 0.08,
		"inland atmosphere respects cell visibility without leaking into hidden cells")
	_set_visibility(mat, -1)
	mat.set_shader_parameter("valley_fog_debug", 6)
	var debug_atmos := await _capture("inland_atmosphere_debug")
	_expect(debug_atmos.get_pixel(72, SAMPLE_Y).r > 0.08 and debug_atmos.get_pixel(12, SAMPLE_Y).r < 0.01,
		"debug view 6 visualizes inland atmosphere alpha on land only")
	mat.set_shader_parameter("valley_fog_debug", 0)
	mat.set_shader_parameter("atmosphere_height_top", 0.62)
	mat.set_shader_parameter("atmosphere_haze_opacity", 0.0)
	mat.set_shader_parameter("valley_fog_opacity", 0.78)


func _check_coastal_blend(mat: ShaderMaterial, field: Image) -> void:
	_set_fog(mat, field, field)
	mat.set_shader_parameter("weather_warp_amp", 0.0)
	mat.set_shader_parameter("valley_fog_opacity", 0.78)
	mat.set_shader_parameter("atmosphere_haze_opacity", 0.0)
	var fog := await _capture("coastal_fog_blend")
	var fog_stats := _coastal_blend_stats(fog)
	_expect(fog.get_pixel(12, SAMPLE_Y).a < 0.01
			and int(fog_stats["intermediate"]) >= 4 and float(fog_stats["max_jump"]) < 0.25,
		"coastal valley fog fades across several pixels without a hex edge step")

	mat.set_shader_parameter("valley_fog_opacity", 0.0)
	mat.set_shader_parameter("atmosphere_haze_opacity", 0.45)
	var atmos := await _capture("coastal_atmosphere_blend")
	var atmos_stats := _coastal_blend_stats(atmos)
	_expect(atmos.get_pixel(12, SAMPLE_Y).a < 0.01
			and int(atmos_stats["intermediate"]) >= 4 and float(atmos_stats["max_jump"]) < 0.25,
		"coastal inland atmosphere uses the same soft land mask")

	mat.set_shader_parameter("valley_fog_opacity", 0.78)
	mat.set_shader_parameter("atmosphere_haze_opacity", 0.0)
	mat.set_shader_parameter("weather_warp_amp", 0.75)
	var warped := await _capture("coastal_fog_warped")
	var y_min := 1.0
	var y_max := 0.0
	for y in range(24, 112):
		var alpha := warped.get_pixel(26, y).a
		y_min = minf(y_min, alpha)
		y_max = maxf(y_max, alpha)
	_expect(y_max - y_min > 0.005,
		"weather warp gives the coastal fog edge a non-straight contour")
	mat.set_shader_parameter("weather_warp_amp", 0.0)
	mat.set_shader_parameter("atmosphere_haze_opacity", 0.0)


func _check_shared_lighting(mat: ShaderMaterial, field: Image) -> void:
	_set_fog(mat, field, field)
	mat.set_shader_parameter("weather_warp_amp", 0.0)
	mat.set_shader_parameter("valley_fog_opacity", 0.78)
	mat.set_shader_parameter("atmosphere_haze_opacity", 0.0)
	_set_shared_lighting(mat, false, Color(0.18, 0.12, 0.08, 0.20))
	var fog_unlit := await _capture("shared_light_fog_unlit")
	_set_shared_lighting(mat, true, Color(0.18, 0.12, 0.08, 0.20))
	var fog_lit := await _capture("shared_light_fog_lit")
	_expect(fog_lit.get_pixel(72, SAMPLE_Y).r < fog_unlit.get_pixel(72, SAMPLE_Y).r - 0.02,
		"shared macro irradiance changes valley fog color")

	mat.set_shader_parameter("valley_fog_opacity", 0.0)
	mat.set_shader_parameter("atmosphere_haze_opacity", 0.45)
	_set_shared_lighting(mat, false, Color(0.18, 0.12, 0.08, 0.20))
	var atmos_unlit := await _capture("shared_light_atmos_unlit")
	_set_shared_lighting(mat, true, Color(0.18, 0.12, 0.08, 0.20))
	var atmos_lit := await _capture("shared_light_atmos_lit")
	_expect(atmos_lit.get_pixel(72, SAMPLE_Y).r < atmos_unlit.get_pixel(72, SAMPLE_Y).r - 0.02,
		"shared macro irradiance changes inland atmosphere color")
	_set_shared_lighting(mat, false, Color(0.18, 0.12, 0.08, 0.20))
	mat.set_shader_parameter("valley_fog_opacity", 0.78)
	mat.set_shader_parameter("atmosphere_haze_opacity", 0.0)


func _set_shared_lighting(mat: ShaderMaterial, bound: bool, color: Color) -> void:
	mat.set_shader_parameter("world_lighting_tex", ImageTexture.create_from_image(
		_image(Vector2i.ONE, color)))
	mat.set_shader_parameter("world_lighting_radiance_scale", 2.0)
	mat.set_shader_parameter("world_lighting_tex_bound", bound)


func _coastal_blend_stats(image: Image) -> Dictionary:
	var intermediate := 0
	var max_jump := 0.0
	var previous := -1.0
	for x in range(13, 40):
		var alpha := image.get_pixel(x, SAMPLE_Y).a
		if alpha > 0.005 and alpha < 0.995:
			intermediate += 1
		if previous >= 0.0:
			max_jump = maxf(max_jump, absf(alpha - previous))
		previous = alpha
	return {"intermediate": intermediate, "max_jump": max_jump}


func _check_cloud_composition(mat: ShaderMaterial, field: Image) -> void:
	_set_clouds(mat, 0.92)
	var clouds := await _capture("clouds_only")
	_set_fog(mat, field, field)
	mat.set_shader_parameter("valley_fog_active", true)
	var composite := await _capture("clouds_and_fog")
	_expect(_max_alpha_delta(clouds, composite) > 0.08 and _alpha_sum(clouds) > 100.0,
		"clouds and valley fog both contribute to a single composite")
	_expect(absf(composite.get_pixel(120, SAMPLE_Y).a - clouds.get_pixel(120, SAMPLE_Y).a) < 0.01,
		"the uncovered ridge retains its cloud coverage")


func _measure_gpu(terrain: Image, field: Image) -> void:
	_viewport.size = Vector2i(1280, 720)
	_camera.zoom = Vector2(_viewport.size) / Vector2(SIZE)
	_camera.force_update_scroll()
	var rid := _viewport.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	for coverage in [0.0, 0.92]:
		for detail in [-2, -1, 0, 1, 2]:
			var label: String = ["old_high", "inactive", "thickness", "flow", "side_light"][detail + 2]
			var mat := _material(true, false, terrain, detail != -2)
			_set_clouds(mat, coverage)
			_set_fog(mat, field, field)
			mat.set_shader_parameter("valley_fog_noise", load(NOISE))
			mat.set_shader_parameter("valley_fog_active", detail >= 0)
			mat.set_shader_parameter("valley_fog_detail", maxi(detail, 0))
			for frame in 30:
				await process_frame
				await RenderingServer.frame_post_draw
			var samples: Array[float] = []
			for frame in 90:
				await process_frame
				await RenderingServer.frame_post_draw
				var duration := RenderingServer.viewport_get_measured_render_time_gpu(rid)
				if duration > 0.0:
					samples.append(duration)
			samples.sort()
			if samples.is_empty():
				print("[valley-fog-gpu] timing unavailable for ", RenderingServer.get_current_rendering_method())
				return
			print("[valley-fog-gpu] synthetic 1280x720 cloud=%.2f %s avg=%.4f ms p95=%.4f ms n=%d %s %s" % [
				coverage, label, float(samples.reduce(func(total: float, duration: float): return total + duration, 0.0)) / samples.size(),
				samples[ceili(0.95 * samples.size()) - 1], samples.size(), RenderingServer.get_current_rendering_method(),
				RenderingServer.get_video_adapter_name()])


func _mountain_raster() -> Image:
	var image := _image(SIZE, Color.BLACK)
	for x in SIZE.x:
		var rise := clampf((38.0 - absf(x - 120.0)) / 40.0, 0.0, 1.0)
		var height := 0.18 + rise * 0.26
		if x >= 20 and x < 32:
			height = 0.05
		var bits := roundi(height * 65535.0)
		image.fill_rect(Rect2i(x, 0, 1, SIZE.y), Color(float(bits >> 8) / 255.0, float(bits & 255) / 255.0, 0, 1))
	return image


func _split_height(terrain: Image) -> Texture2DArray:
	var images: Array[Image] = []
	@warning_ignore("integer_division")
	var interior := SIZE.x / TILE_COLUMNS
	for tile in TILE_COLUMNS:
		var image := _image(Vector2i(interior + 4, SIZE.y + 4), Color.BLACK)
		for y in image.get_height():
			for x in image.get_width():
				image.set_pixel(x, y, terrain.get_pixel(posmod(tile * interior + x - 2, SIZE.x), clampi(y - 2, 0, SIZE.y - 1)))
		images.append(image)
	return _layers(images)


func _image(size: Vector2i, value: Color, format: Image.Format = Image.FORMAT_RGBA8) -> Image:
	var result := Image.create(size.x, size.y, false, format)
	result.fill(value)
	return result


func _fog_image(value: Color) -> Image:
	return _image(GRID, value, Image.FORMAT_RGBAH)


func _layers(images: Array[Image]) -> Texture2DArray:
	var result := Texture2DArray.new()
	var error := result.create_from_images(images)
	if error != OK:
		_expect(false, "test texture array creation failed (%d)" % error)
	return result


func _capture(label: String) -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := _viewport.get_texture().get_image()
	if not _capture_dir.is_empty():
		image.save_png(_capture_dir.path_join(label + ".png"))
	return image


func _max_alpha_delta(a: Image, b: Image) -> float:
	var delta := 0.0
	for y in a.get_height():
		for x in a.get_width():
			delta = maxf(delta, absf(a.get_pixel(x, y).a - b.get_pixel(x, y).a))
	return delta


func _alpha_sum(image: Image) -> float:
	var total := 0.0
	for y in image.get_height():
		for x in image.get_width():
			total += image.get_pixel(x, y).a
	return total


func _expect(ok: bool, label: String) -> void:
	print("[valley-fog-render] ", "PASS " if ok else "FAIL ", label)
	if not ok:
		_failures += 1
