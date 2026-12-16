extends SceneTree
# 运行中切档必须重建 shader，并恢复天气/风场绑定；防止只改 uniform 而仍执行高档。
const WindSource = preload("res://scripts/rendering/weather_wind_source.gd")
const ValleyFogPublication = preload("res://scripts/rendering/bakers/valley_fog_publication.gd")

var failures := 0
func _initialize() -> void:
	call_deferred("run")
func texture(color: Color) -> ImageTexture:
	var image := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return ImageTexture.create_from_image(image)
func check(ok: bool, message: String) -> void:
	print("[cloud-weather-quality] ", "PASS " if ok else "FAIL ", message)
	if not ok: failures += 1
func run() -> void:
	# Window changes during autoload _ready may flush deferred calls early.
	# Wait for root readiness before attaching test nodes (resize can pump frames).
	if not root.is_node_ready():
		await root.ready
	var world := WorldData.new()
	world.world_bounds = Rect2(0,0,1000,500)
	world.lut_dims = Vector2i.ONE
	world.enum_atlas_tex = texture(Color(0,0,0,1))
	world.weather_lut_tex = texture(Color(0,1,0.5,0))
	world.weather_lut_prev_tex = texture(Color(0,1,0.4,0))
	world.weather_lut_update_usec = 1000
	var map := MapData.new(1, 1)
	var cell := HexCell.new(0, 0)
	cell.index = 0
	map.set_cell(cell)
	map.wind_x_arr = PackedFloat32Array([1.0])
	map.wind_y_arr = PackedFloat32Array([0.0])
	map.wind_speed_arr = PackedFloat32Array([1.0])
	var padded_wind := WindSource.build_bytes(map, Vector2i(2, 2))
	check(padded_wind == PackedByteArray([255, 127, 12, 255,
		127, 127, 0, 255, 127, 127, 0, 255, 127, 127, 0, 255]),
		"wind image preserves the real cell and all neutral padding bytes")
	var weather := WeatherLayer.new()
	root.add_child(weather)
	weather.set_world_ref(world)
	weather.setup(world.world_bounds,world.enum_atlas_tex,null,22.0,world.weather_lut_tex,world.lut_dims,1000.0)
	var field := CloudShadowField.new()
	root.add_child(field)
	field.wind_lut_changed.connect(weather.set_wind_luts)
	field.configure(world.world_bounds,world,map,null,1000.0,2,"",true)
	if field._native_configured:
		var before_publication := field.get_step_count()
		world.weather_lut_update_usec += 100000
		field._process(0.016)
		check(field.get_step_count() == before_publication + 1, "coalesce wind and weather into one shadow upload")
	_check_wind_shape_decoupling()
	_check_cloud_shadow_phase_wind_latching()
	for q in [0,1,2,1,0,2]:
		var old_cloud: ShaderMaterial = field.get("_field_material")
		var old_weather: ShaderMaterial = weather.get("_overlay_mat")
		field.set_quality(q,"",q >= 1)
		weather.set_visual_quality(q)
		await process_frame
		await process_frame
		var cloud_mat: ShaderMaterial = field.get("_field_material")
		var weather_mat: ShaderMaterial = weather.get("_overlay_mat")
		check(field.get_quality_resolution() == CloudShadowField.resolution_for_quality(q,false), "cloud resolution q=%d" % q)
		check(cloud_mat != old_cloud and weather_mat != old_weather, "materials rebuilt q=%d" % q)
		check(field.has_weather_source() and field.get_field_texture() != null
			and cloud_mat.get_shader_parameter("weather_lut") == null,
			"cloud field tracks weather without dead shader LUT q=%d" % q)
		check(weather_mat.get_shader_parameter("weather_lut_prev") == world.weather_lut_prev_tex, "weather previous LUT rebound q=%d" % q)
		check(weather_mat.get_shader_parameter("wind_lut") == field._wind_source.current
			and field._wind_source.current != null, "shared wind rebound q=%d" % q)
		check(weather_mat.shader.code.begins_with("#define " + ["PK_WEATHER_LOW","PK_WEATHER_MID","PK_WEATHER_HIGH"][q]), "weather compile tier q=%d" % q)
		check(is_equal_approx(float(cloud_mat.get_shader_parameter("cloud_shadow_tile_repeat")),
			float(MaterialSyncHub.get_param(&"cloud_shadow_field", &"cloud_shadow_tile_repeat", 1.0)))
			and is_equal_approx(float(field._composite_material.get_shader_parameter("cloud_shadow_strength")),
				float(MaterialSyncHub.get_param(&"cloud_shadow_composite", &"cloud_shadow_strength", 0.55))),
			"cloud authoring values survive quality rebuild q=%d" % q)
	field.set_quality(2,"MOBILE_QUALITY_LOW",false)
	check(field.get_quality_resolution() == Vector2i(128,64), "mobile LOW caps requested HIGH")
	field.set_quality(2,"MOBILE_QUALITY_MID",false)
	check(field.get_quality_resolution() == Vector2i(192,96), "mobile MID caps requested HIGH")
	weather.set_mobile_quality_tier("MOBILE_QUALITY_LOW")
	var mobile_mat: ShaderMaterial = weather.get("_overlay_mat")
	check(mobile_mat.shader.code.begins_with("#define PK_WEATHER_LOW"), "weather mobile LOW caps requested HIGH")
	var old_tier_sim := DCFeatureFlags._mobile_tier_sim
	DCFeatureFlags._mobile_tier_sim = 1
	for q in [0, 1, 2]:
		weather.set_weather_detail(q)
		var detail_mat: ShaderMaterial = weather.get("_overlay_mat")
		check(detail_mat.shader.code.begins_with("#define " + ["PK_WEATHER_LOW", "PK_WEATHER_MID", "PK_WEATHER_HIGH"][q]),
			"weather override selects its own compile tier q=%d" % q)
		check(int(weather.get_cell_curtain_diag()["quality"]) == q, "curtain follows weather override q=%d" % q)
	weather.set_mobile_quality_tier("MOBILE_QUALITY_MID")
	weather.set_visual_quality(0)
	check(weather.get("_overlay_mat").shader.code.begins_with("#define PK_WEATHER_HIGH"),
		"total quality and main map tier changes preserve the explicit weather detail")
	weather.set_weather_detail(-1)
	check(weather.get("_overlay_mat").shader.code.begins_with("#define PK_WEATHER_LOW"),
		"clearing the override restores total weather quality")
	DCFeatureFlags._mobile_tier_sim = old_tier_sim
	_check_surface_material_contract()
	_check_weather_profile_contract(weather)
	await _check_cloud_shadow_material_contract(world, map)
	# Production mobile-disabled route must retain weather wind independently.
	var renderer := HexRenderer.new()
	renderer._world = world
	renderer._map = map
	renderer._cloud_shadow_field = field
	renderer._weather_layer = weather
	var old_flags := DCFeatureFlags._debug_render_flags.duplicate()
	var old_loaded := DCFeatureFlags._debug_render_flags_loaded
	DCFeatureFlags._debug_render_flags_loaded = true
	DCFeatureFlags._debug_render_flags = {"cloud_shadow": 0}
	renderer._configure_cloud_shadow_field()
	var step_count_before := field.get_step_count()
	check(weather._wind_lut_tex != null, "disabled cloud shadows retain local weather wind")
	check(field.get_step_count() == step_count_before,
		"wind-only mode never steps the cloud shadow field")
	var first_wind := weather._wind_lut_tex
	field._process(0.1)
	check(weather._wind_lut_tex == first_wind, "unchanged weather does not upload wind again")
	map.wind_x_arr[0] = -1.0
	var baker := MapBaker.new()
	baker._last_bake_map = map
	var report := baker._publish_weather_lut_bytes(PackedByteArray([0, 255, 127, 0]), world, 1, 1)
	check(report.get("weather_table_published", false), "the weather table publishes with shadows disabled")
	map.wind_x_arr[0] = 1.0
	field._process(0.1)
	check(weather._wind_lut_tex != null and weather._wind_lut_tex != first_wind,
		"wind changes continue publishing with cloud shadows disabled")
	if weather._wind_lut_tex != null:
		check(weather._wind_lut_tex.get_image().get_pixel(0, 0).r < 0.01,
			"published wind contains the new westward direction")
	check(field.get_step_count() == step_count_before,
		"weather publication does not reactivate cloud shadow stepping")
	field.set_quality(1, "MOBILE_QUALITY_MID", false)
	field._process(0.1)
	check(field.get_step_count() == step_count_before,
		"quality changes keep the disabled cloud shadow field asleep")
	_check_daily_publication_continuity(field, weather, world)
	field.clear_inputs()
	check(weather._wind_lut_tex == null, "session teardown clears the wind source")
	renderer._configure_cloud_shadow_field()
	check(weather._wind_lut_tex != null, "disabled shadows also support a fresh session")
	var next_world := WorldData.new()
	next_world.lut_dims = Vector2i.ONE
	next_world.weather_lut_update_usec = world.weather_lut_update_usec
	var next_map := MapData.new(1, 1)
	next_map.wind_x_arr = PackedFloat32Array([0.0])
	next_map.wind_y_arr = PackedFloat32Array([1.0])
	next_map.wind_speed_arr = PackedFloat32Array([20.0])
	renderer._world = next_world
	renderer._map = next_map
	renderer._configure_cloud_shadow_field()
	check(weather._wind_lut_tex != null and not weather._has_wind_prev,
		"new world with the same stamp does not interpolate old-world wind")
	if weather._wind_lut_tex != null:
		var pixel := weather._wind_lut_tex.get_image().get_pixel(0, 0)
		check(pixel.g > 0.99 and pixel.b > 0.99, "new world publishes its own wind")
	DCFeatureFlags._debug_render_flags = old_flags
	DCFeatureFlags._debug_render_flags_loaded = old_loaded
	renderer._cloud_shadow_field = null
	renderer._weather_layer = null
	renderer.free()
	field.queue_free()
	weather.queue_free()
	await process_frame
	await _check_curtain_instances()
	_check_valley_fog_publication()
	var encoder := DCWorldExt.new()
	check(encoder.has_method("summarize_valley_fog"), "native fog validation is available")
	if encoder.has_method("summarize_valley_fog"):
		_check_valley_fog_publication(encoder)
		var endpoints := PackedFloat32Array([8.0, 1.0, 0.0, 32.0, 0.0, 0.5, -1.0, 0.0, 3.0, 0.0, 1.0, 1.5])
		var bounds: Dictionary = encoder.summarize_valley_fog(endpoints)
		check(bounds == ValleyFogPublication._summarize(endpoints) and bounds.has_land
			and bounds.max_humidity == 8.0 and bounds.min_wind == 1.5,
			"native and script fog bounds include endpoints and exclude water wind")
		endpoints[11] = NAN
		check(encoder.summarize_valley_fog(endpoints).is_empty() and ValleyFogPublication._summarize(endpoints).is_empty(),
			"invalid last pixel rejects the whole frame after valid extrema")
		check(encoder.call("summarize_valley_fog", PackedFloat32Array()).is_empty()
			and encoder.call("summarize_valley_fog", PackedFloat32Array([0.0, 0.0, 0.0])).is_empty(),
			"native fog validation rejects empty and incomplete pixels")
	# Exercise the documented tuning defaults independently of the artist preset.
	var preset := MaterialSyncHub.load_source_material(&"weather_overlay")
	var fixture := preset.duplicate() as ShaderMaterial
	for key in WeatherLayer.ValleyFogRendering.TUNABLES:
		fixture.set_shader_parameter(key, WeatherLayer.ValleyFogRendering.TUNABLES[key][0])
	MaterialSyncHub._source_cache[&"weather_overlay"] = fixture
	await _check_valley_fog_quality()
	MaterialSyncHub._source_cache[&"weather_overlay"] = preset
	print("[cloud-weather-quality] failures=",failures)
	quit(0 if failures == 0 else 1)


func _check_wind_shape_decoupling() -> void:
	var source := FileAccess.get_file_as_string("res://shaders/cloud_shadow_field.gdshader")
	var script := FileAccess.get_file_as_string("res://scripts/rendering/cloud_shadow_field.gd")
	check(script.contains("NativeCloudShadowField")
		and script.contains("Image.FORMAT_R8")
		and not script.contains("SubViewport.new()")
		and not script.contains('set_shader_parameter("weather_lut"')
		and not script.contains('set_shader_parameter("wind_lut"')
		and not source.contains("weather_at(")
		and not source.contains("sample_wind_triple(")
		and not source.contains("visual_tile_sampling.gdshaderinc")
		and not source.contains("sampler2D"),
		"cloud shadows use zero-RT native advection with an authoring-only shader surface")
	var weather_source := FileAccess.get_file_as_string("res://shaders/weather_overlay.gdshader")
	var fog_source := FileAccess.get_file_as_string("res://shaders/include/valley_fog.gdshaderinc")
	check(weather_source.contains("cumulus_advect(wp, phase_previous_axis, phases.x, cycles.x)")
		and weather_source.contains("cumulus_advect(wp, phase_current_axis, phases.y, cycles.y)")
		and weather_source.contains("weather_flow_seed(13.0, cycles.x)")
		and weather_source.contains("weather_flow_seed(13.0, cycles.y)")
		and weather_source.contains("weather_flow_cycles")
		and weather_source.contains("weather_flow_gate_wind")
		and weather_source.contains("phases.x)")
		and weather_source.contains("phases.y)")
		and weather_source.contains("phase_previous_axis")
		and weather_source.contains("phase_current_axis")
		and weather_source.contains("vec2 shape_dir = normalize(vec2(1.0, 0.15))")
		and fog_source.contains("weather_flow_cycles")
		and fog_source.contains("weather_flow_gate_wind")
		and fog_source.contains("phase_previous_wind")
		and fog_source.contains("phase_current_wind")
		and fog_source.contains("previous_cycle_shift")
		and fog_source.contains("current_cycle_shift")
		and fog_source.contains("previous_displacement")
		and fog_source.contains("current_displacement")
		and fog_source.contains("mix(current_noise, previous_noise, phases.z)"),
		"weather clouds and valley fog use separate bounded wind phases")
	var publish := FileAccess.get_file_as_string("res://scripts/rendering/weather_layer_material_publish.gd")
	check(weather_source.contains("#if defined(PK_VALLEY_FOG) && !defined(PK_MOBILE_ANY)")
		and not weather_source.contains("#if defined(PK_VALLEY_FOG) && !defined(PK_WEATHER_LOW)")
		and publish.contains("if layer.valley_fog_enabled and not OS.has_feature(\"web\"):")
		and fog_source.contains("valley_fog_noise_height")
		and fog_source.contains("valley_fog_noise_period_hex")
		and source.contains("uniform float cloud_shadow_noise_warp")
		and source.contains("uniform float cloud_shadow_dynamic_warp_gain"),
		"authored cloud and valley fog noise controls remain active below high quality")


func _check_cloud_shadow_phase_wind_latching() -> void:
	var world := WorldData.new()
	world.world_bounds = Rect2(0, 0, 1000, 500)
	world.lut_dims = Vector2i.ONE
	world.enum_atlas_tex = texture(Color(0, 0, 0, 1))
	world.weather_lut_tex = texture(Color(0, 1, 0.8, 0.2))
	world.weather_lut_prev_tex = texture(Color(0, 1, 0.7, 0.2))
	world.weather_lut_update_usec = 1000
	var map := MapData.new(1, 1)
	var cell := HexCell.new(0, 0)
	cell.index = 0
	map.set_cell(cell)
	map.wind_x_arr = PackedFloat32Array([1.0])
	map.wind_y_arr = PackedFloat32Array([0.0])
	map.wind_speed_arr = PackedFloat32Array([8.0])
	var field := CloudShadowField.new()
	root.add_child(field)
	field.set_process(false)
	field.configure(world.world_bounds, world, map, null, 1000.0, 2, "", true)
	var has_subviewport := false
	for child in field.get_children():
		if child is SubViewport:
			has_subviewport = true
	check(not has_subviewport and field.get_field_texture() is ImageTexture,
		"cloud shadow field uses zero SubViewport RTs and outputs an ImageTexture")
	field.set_world_time(1.0)
	field._process(0.016)
	field.set_world_time(1.05)
	field._process(0.016)
	check(field.get_field_texture() != null
		and field.get_field_texture().get_size() == Vector2(field.get_quality_resolution()),
		"zero-RT cloud shadow field texture matches quality resolution")
	field.queue_free()


func _check_daily_publication_continuity(field: CloudShadowField, weather: WeatherLayer, world: WorldData) -> void:
	var base := 10_000_000
	var cloud_pending := false
	var weather_pending := false
	var cloud_interval := 1_200_000.0
	var weather_interval := 1_200_000.0
	var first_cloud := field.note_weather_publication(-1, base, false, cloud_interval)
	var first_weather := weather.note_weather_publication(0, base, false, weather_interval)
	cloud_interval = first_cloud.x
	weather_interval = first_weather.x
	cloud_pending = first_cloud.y > 0.5
	weather_pending = first_weather.y > 0.5
	check(is_equal_approx(cloud_interval, 1_200_000.0)
		and is_equal_approx(weather_interval, 1_200_000.0)
		and cloud_pending and weather_pending,
		"the first publication starts tracking without inventing a blend duration")
	var second_cloud := field.note_weather_publication(base, base + 1_000_000, cloud_pending, cloud_interval)
	var second_weather := weather.note_weather_publication(base, base + 1_000_000, weather_pending, weather_interval)
	cloud_interval = second_cloud.x
	weather_interval = second_weather.x
	cloud_pending = second_cloud.y > 0.5
	weather_pending = second_weather.y > 0.5
	check(is_equal_approx(cloud_interval, 1_000_000.0)
		and is_equal_approx(weather_interval, 1_000_000.0)
		and cloud_pending and weather_pending,
		"one publication gap sets both current blend durations (cloud=%s weather=%s)" % [cloud_interval, weather_interval])
	var repeated_cloud := field.note_weather_publication(base + 1_000_000, base + 1_000_000, true, cloud_interval)
	var repeated_weather := weather.note_weather_publication(base + 1_000_000, base + 1_000_000, true, weather_interval)
	check(is_equal_approx(repeated_cloud.x, 1_000_000.0)
		and is_equal_approx(repeated_weather.x, 1_000_000.0)
		and repeated_cloud.y <= 0.5 and repeated_weather.y <= 0.5,
		"the same publication stamp does not restart either blend")
	var rejected_cloud := field.note_weather_publication(base + 1_000_000, base + 1_010_000, false, cloud_interval)
	var rejected_weather := weather.note_weather_publication(base + 1_000_000, base + 7_000_000, false, weather_interval)
	check(is_equal_approx(rejected_cloud.x, 1_000_000.0)
		and is_equal_approx(rejected_weather.x, 1_000_000.0),
		"gaps outside the visual cadence cannot replace the current blend duration")


func _check_surface_material_contract() -> void:
	var land := MaterialSyncHub.load_source_material(&"world_map")
	var water := MaterialSyncHub.load_source_material(&"world_water")
	var combined := MaterialSyncHub.create_runtime_material(&"world_map")
	MaterialSyncHub.register_runtime_material(&"world_water", combined)
	var compact_source := load("res://shaders/world_water_web.gdshader") as Shader
	var compact_shader := Shader.new()
	compact_shader.code = HexRenderer.RendererShaderWater.WATER_PASS_PREFIX + compact_source.code
	var compact := MaterialSyncHub.create_runtime_material(&"world_water", compact_shader)
	MaterialSyncHub.register_runtime_material(&"world_map", compact)
	var original: Variant = water.get_shader_parameter(&"water_flow_advection")
	var original_atlas: Variant = land.get_shader_parameter(&"parchment_strength")
	check(MaterialSyncHub.push_param(&"world_water", &"water_flow_advection", 2.2)
		and is_equal_approx(float(combined.get_shader_parameter(&"water_flow_advection")), 2.2)
		and is_equal_approx(float(compact.get_shader_parameter(&"water_flow_advection")), 2.2),
		"one water edit reaches both combined and compact programs")
	check(MaterialSyncHub.push_param(&"world_map", &"parchment_strength", 0.15)
		and is_equal_approx(float(compact.get_shader_parameter(&"parchment_strength")), 0.15),
		"compact water shares the terrain atlas material parameter")
	var weather_cloud_original: Variant = MaterialSyncHub.get_param(&"weather_overlay", &"cloud_opacity_scale", 0.72)
	check(not MaterialSyncHub.push_param(&"world_map", &"water_flow_advection", 1.5)
		and not MaterialSyncHub.push_param(&"world_water", &"parchment_strength", 0.1)
		and not MaterialSyncHub.push_param(&"world_map", &"world_time", 10.0)
		and not MaterialSyncHub.push_param(&"world_map", &"shore_band_height", 0.1)
		and not MaterialSyncHub.push_param(&"world_water", &"water_flow_advection", Vector2.ZERO)
		and MaterialSyncHub.push_param(&"weather_overlay", &"cloud_opacity_scale", 0.5),
		"edit routing rejects duplicate owners, dynamic uniforms and wrong types while accepting weather material controls")
	MaterialSyncHub.push_param(&"weather_overlay", &"cloud_opacity_scale", weather_cloud_original)
	var rebuilt := MaterialSyncHub.create_runtime_material(&"world_water", compact_shader)
	check(is_equal_approx(float(rebuilt.get_shader_parameter(&"water_flow_advection")), 2.2),
		"water variant created after an edit reads the same authoring value")
	MaterialSyncHub.push_param(&"world_water", &"water_flow_advection", original)
	MaterialSyncHub.push_param(&"world_map", &"parchment_strength", original_atlas)
	for material_id in [&"world_map", &"world_water"]:
		var source := MaterialSyncHub.load_source_material(material_id)
		var path := "user://%s_material_contract.tres" % material_id
		var saved := MaterialSyncHub.save_authoring_material(StringName(material_id), source, path) == OK
		var count := 0
		var all_owned := true
		for line in FileAccess.get_file_as_string(path).split("\n"):
			if not line.begins_with("shader_parameter/"):
				continue
			var parameter := StringName(line.get_slice(" =", 0).trim_prefix("shader_parameter/"))
			all_owned = all_owned and MaterialCatalog.is_authoring_uniform(material_id, parameter, TYPE_NIL)
			count += 1
		check(saved and count > 0 and all_owned, "saved material %s contains only authoring values" % material_id)


func _check_weather_profile_contract(weather: WeatherLayer) -> void:
	var original: CloudMaterialProfile = weather.cloud_material_profile
	var source := MaterialSyncHub.load_source_material(&"weather_overlay")
	var original_opacity: Variant = source.get_shader_parameter(&"cloud_opacity_scale")
	var original_warp: Variant = source.get_shader_parameter(&"weather_warp_amp")
	MaterialSyncHub.push_param(&"weather_overlay", &"cloud_opacity_scale", 0.33)
	MaterialSyncHub.push_param(&"weather_overlay", &"weather_warp_amp", 0.82)
	var material: ShaderMaterial = weather.get("_overlay_mat")
	check(is_equal_approx(float(material.get_shader_parameter(&"cloud_opacity_scale")), 0.33),
		"weather material reads cloud opacity from the Material Studio source")
	check(is_equal_approx(float(material.get_shader_parameter(&"cloud_opacity_scale")), 0.33)
		and is_equal_approx(float(material.get_shader_parameter(&"weather_warp_amp")), 0.82),
		"weather material edits reach the live weather shader")
	weather.set_visual_quality(1)
	material = weather.get("_overlay_mat")
	check(is_equal_approx(float(material.get_shader_parameter(&"cloud_opacity_scale")), 0.33)
		and is_equal_approx(float(material.get_shader_parameter(&"weather_warp_amp")), 0.82),
		"weather shader rebuild replays the Material Studio values")
	MaterialSyncHub.push_param(&"weather_overlay", &"cloud_opacity_scale", original_opacity)
	MaterialSyncHub.push_param(&"weather_overlay", &"weather_warp_amp", original_warp)
	weather.cloud_material_profile = original


func _check_cloud_shadow_material_contract(world: WorldData, map: MapData) -> void:
	var field_material := MaterialSyncHub.load_source_material(&"cloud_shadow_field")
	var composite_material := MaterialSyncHub.load_source_material(&"cloud_shadow_composite")
	check(field_material != null and composite_material != null, "cloud shadow authoring materials load")
	if field_material == null or composite_material == null:
		return
	var field := CloudShadowField.new()
	root.add_child(field)
	var renderer := HexRenderer.new()
	renderer._world = world
	renderer._map = map
	renderer._cloud_shadow_field = field
	renderer._shader_mat = ShaderMaterial.new()
	var terrain_shader := (load("res://shaders/world_map.gdshader") as Shader).duplicate() as Shader
	terrain_shader.code = "#define PK_CLOUD_SHADOW_DIRECT\n" + terrain_shader.code
	renderer._shader_mat.shader = terrain_shader
	renderer._configure_cloud_shadow_field()
	check(is_equal_approx(field.get_strength(), float(composite_material.get_shader_parameter(&"cloud_shadow_strength"))),
		"shared shadow strength resolves from the composite material")
	var original_strength: Variant = composite_material.get_shader_parameter(&"cloud_shadow_strength")
	check(not MaterialSyncHub.push_param(&"world_map", &"cloud_shadow_strength", 0.9)
		and not MaterialSyncHub.push_param(&"cloud_shadow_field", &"world_time", 30.0)
		and not MaterialSyncHub.push_param(&"cloud_shadow_composite", &"cloud_shadow_strength", -1.0)
		and not MaterialSyncHub.push_param(&"cloud_shadow_composite", &"cloud_shadow_strength", NAN)
		and composite_material.get_shader_parameter(&"cloud_shadow_strength") == original_strength,
		"cloud authoring rejects duplicate, runtime, out-of-range, and non-finite writes")
	var edited_repeat := float(field_material.get_shader_parameter(&"cloud_shadow_tile_repeat"))
	check(not MaterialSyncHub.push_param(&"cloud_shadow_field", &"cloud_shadow_tile_repeat", 2.5),
		"invalid non-integral tiling edits are rejected")
	var before_repeat_dirty: bool = field._dirty
	field._dirty = false
	check(MaterialSyncHub.push_param(&"cloud_shadow_field", &"cloud_shadow_tile_repeat", 2.0),
		"valid field edits are accepted")
	check(not ResourceLoader.has_cached("res://assets/textures/cloud_shadow/cloud_noise_rgba.res")
		and not field.has_method("_shared_noise_texture"), "native cloud field needs no legacy GPU noise allocation")
	check(is_equal_approx(float(field._field_material.get_shader_parameter(&"cloud_shadow_tile_repeat")), 2.0)
		and field._dirty,
		"runtime tiling edits sync to the authoring mirror and mark the native field dirty")
	field._dirty = before_repeat_dirty
	var cloud_tres := FileAccess.get_file_as_string("res://materials/cloud_shadow_field_material.tres")
	var cloud_tres_count := 0
	var cloud_tres_all_authoring := true
	for line in cloud_tres.split("\n"):
		if not line.begins_with("shader_parameter/"):
			continue
		var parameter := StringName(line.get_slice(" =", 0).trim_prefix("shader_parameter/"))
		cloud_tres_all_authoring = cloud_tres_all_authoring \
			and MaterialCatalog.is_authoring_uniform(&"cloud_shadow_field", parameter, TYPE_FLOAT)
		cloud_tres_count += 1
	check(cloud_tres_count > 0 and cloud_tres_all_authoring,
		"cloud_shadow_field_material.tres stores only authoring uniforms")
	check(MaterialSyncHub.push_param(&"cloud_shadow_field", &"cloud_shadow_tile_repeat", edited_repeat),
		"field material values can be restored after the edit probe")
	check(MaterialSyncHub.push_param(&"cloud_shadow_composite", &"cloud_shadow_strength", 0.55),
		"composite strength accepts its declared range")
	check(is_equal_approx(field.get_strength(), 0.55),
		"live strength edit reaches consumers without quality overrides")
	check(is_equal_approx(float(renderer._shader_mat.get_shader_parameter(&"cloud_shadow_strength")), 0.55),
		"live strength edit reaches the direct terrain consumer")
	check(not MaterialCatalog.is_authoring_uniform(&"world_map", &"cloud_shadow_strength", TYPE_FLOAT)
		and not MaterialCatalog.is_authoring_uniform(&"cloud_shadow_field", &"world_time", TYPE_FLOAT)
		and MaterialCatalog.is_authoring_uniform(&"cloud_shadow_field", &"cloud_shadow_tile_repeat", TYPE_FLOAT),
		"material catalog separates author controls from consumers and runtime inputs")
	var panel_script := load("res://addons/keynes_material_studio/material_studio_panel.gd") as Script
	check(panel_script != null, "material studio panel script loads")
	if panel_script != null:
		var panel = panel_script.new()
		root.add_child(panel)
		await process_frame
		panel.call("_select_material", &"cloud_shadow_field")
		check(panel.get("_selected_id") == &"cloud_shadow_field"
			and panel.get("_params_vbox").get_child_count() > 0,
			"material studio builds the cloud field author controls")
		panel.call("_apply_param_edit", field_material, &"cloud_shadow_tile_repeat", 3.0)
		check(panel.get("_dirty_ids").has(&"cloud_shadow_field")
			and is_equal_approx(float(field._field_material.get_shader_parameter(&"cloud_shadow_tile_repeat")), 3.0),
			"studio edit marks the asset dirty and reaches the runtime field")
		panel.call("_on_reset_all_pressed")
		check(not panel.get("_dirty_ids").has(&"cloud_shadow_field")
			and is_equal_approx(float(field._field_material.get_shader_parameter(&"cloud_shadow_tile_repeat")), edited_repeat),
			"studio reset restores the saved value on the runtime field")
		panel.queue_free()
		await process_frame
	MaterialSyncHub.push_param(&"cloud_shadow_composite", &"cloud_shadow_strength", original_strength)
	renderer._cloud_shadow_field = null
	renderer.free()
	field.queue_free()
	await process_frame

func _check_curtain_instances() -> void:
	var weather := WeatherLayer.new()
	root.add_child(weather)
	weather.set_process(false)
	weather.set_weather_detail(2)
	var world := WorldData.new()
	world.lut_dims = Vector2i(4, 1)
	var map := MapData.new(4, 1)
	for column in range(4):
		var cube := HexUtils.offset_to_cube(column, 0)
		map.set_cell(HexCell.new(cube.x, cube.y))
	map._build_indices()
	var current := PackedByteArray([
		WeatherType.WT.CLEAR, 0, 0, 0, WeatherType.WT.RAIN, 0, 0, 0,
		WeatherType.WT.BLIZZARD, 0, 0, 0, WeatherType.WT.FOG, 0, 0, 0,
	])
	var previous := current.duplicate()
	previous[0] = WeatherType.WT.RAIN
	previous[1] = 255
	previous[13] = 128
	var baker := MapBaker.new()
	DCCellLutBaker._upload_weather_lut_pair(baker, world, 4, 1, previous, current)
	weather.set_world_ref(world)
	weather.setup(Rect2(0, 0, 160, 44), null, null, 22.0, world.weather_lut_tex, world.lut_dims, 160.0, map)
	var instances := weather._curtains.multimeshes[0]
	check(instances.visible_instance_count == 9 and weather._curtains.draw_cells == PackedInt32Array([1, 2, 3]),
		"rain and snow survive at zero intensity, and only current type participates in the blend")
	if DisplayServer.get_name() != "headless":
		var cube := HexUtils.offset_to_cube(1, 0)
		var center := HexUtils.cube_to_world(cube.x, cube.y, 22.0)
		var offsets := [-160.0, 0.0, 160.0]
		for copy_index in offsets.size():
			var transform := instances.get_instance_transform_2d(copy_index)
			var custom := instances.get_instance_custom_data(copy_index)
			check(transform.origin.is_equal_approx(center + Vector2(offsets[copy_index], 0.0))
				and roundi(custom.r * 255.0) == 1 and roundi(custom.g * 255.0) == 0,
				"the first contributing cell retains its position, index and wrap order")
	weather._refresh_curtain_instances(world.weather_lut_update_usec, false)
	check(instances.instance_count == 12 and instances.visible_instance_count == 6
		and weather._curtains.draw_cells == PackedInt32Array([1, 2]),
		"fog at zero intensity stops submitting instances after the blend")
	var texture_before := world.weather_lut_tex
	current = current.duplicate()
	current[0] = WeatherType.WT.RAIN
	current[4] = WeatherType.WT.CLEAR
	DCCellLutBaker._upload_weather_lut_pair(baker, world, 4, 1, previous, current)
	weather._refresh_curtain_instances(world.weather_lut_update_usec, false)
	check(world.weather_lut_tex == texture_before and weather._curtains.draw_cells == PackedInt32Array([0, 2]),
		"an in-place LUT upload refreshes contributors even when the instance count is unchanged")
	var expected := weather._curtains._full_instance_buffers.duplicate(true)
	weather.set_render_gate(false)
	check(weather._curtains.multimeshes.is_empty() and weather._curtains._full_instance_buffers.is_empty()
		and weather._curtains._curtain_built_for_map == null, "closed weather releases the map and curtain buffers")
	weather.setup(Rect2(0, 0, 160, 44), null, null, 22.0, world.weather_lut_tex, world.lut_dims, 160.0, map)
	weather._rebuild_weather_materials()
	check(weather._curtains.multimeshes.is_empty() and weather._curtains._full_instance_buffers.is_empty()
		and weather._curtains.instance_count == 0, "closed setup and material rebuild allocate no curtain batches")
	current = current.duplicate()
	current[0] = WeatherType.WT.CLEAR
	current[4] = WeatherType.WT.RAIN
	DCCellLutBaker._upload_weather_lut_pair(baker, world, 4, 1, previous, current)
	weather.set_render_gate(true)
	check(weather._curtains._full_instance_buffers == expected and weather._curtains.root.visible
		and weather._curtains.draw_cells == PackedInt32Array([1, 2, 3]),
		"reopening restores the same seeds and wrap geometry with current weather")
	weather.set_render_gate(false)
	weather.setup(Rect2(0, 0, 160, 44), null, null, 22.0, world.weather_lut_tex, world.lut_dims, 0.0, map)
	world.weather_lut_tex = null
	world.weather_lut_prev_tex = null
	DCCellLutBaker._upload_weather_lut_pair(baker, world, 4, 1, previous, current)
	weather.set_render_gate(true)
	check(weather._curtains.draw_cells == PackedInt32Array([1, 2, 3])
		and weather._curtains.materials[0].get_shader_parameter("weather_lut") == world.weather_lut_tex
		and weather._curtains.materials[0].get_shader_parameter("weather_lut_prev") == world.weather_lut_prev_tex,
		"a replacement LUT pair is bound before reopening the first curtain frame")
	check(not weather._curtains.multimeshes.is_empty() and weather._curtains.multimeshes[0].instance_count == 4,
		"reopening uses the latest non-wrapping map setup")
	weather.set_weather_strength(0.0)
	check(not weather._curtains.root.visible, "zero global weather strength hides all curtain layers")
	weather.queue_free()
	await process_frame


func _check_valley_fog_publication(encoder = null) -> void:
	var fog := ValleyFogPublication.new()
	var dimensions := Vector2i(2, 1)
	var map_id := 42
	var source := {
		"map_id": map_id, "generation": 7, "size": dimensions, "terrain_generation": 1,
		"rgba": PackedFloat32Array([0.8, 0.34, 0.65, 1.1, 0.0, 0.21, -1.0, 0.0]),
		"has_land": true,
	}
	check(fog.publish(source, map_id, dimensions, 100, false, encoder), "fog accepts the first matching weather frame")
	check(fog.current == fog.previous and fog.generation == 7 and fog.previous_generation == 7
		and fog.has_land and fog.previous_has_land
		and is_equal_approx(fog.max_humidity, 0.8) and is_equal_approx(fog.min_wind, 1.1),
		"first fog frame interpolates to itself and tracks land humidity/wind bounds")
	var initial_current: Variant = fog.current
	check(fog.publish(source, map_id, dimensions, 100, false, encoder) and fog.current == initial_current and fog.stamp == 100,
		"repeated submission is idempotent")
	var next := source.duplicate()
	next["generation"] = 8
	next["rgba"] = PackedFloat32Array([0.0, 0.35, -1.0, 0.0, 0.0, 0.21, -1.0, 0.0])
	next["has_land"] = false
	check(fog.publish(next, map_id, dimensions, 200, false, encoder), "fog accepts the next weather generation")
	check(fog.previous == initial_current and fog.generation == 8 and fog.previous_generation == 7
		and not fog.has_land and fog.previous_has_land
		and is_zero_approx(fog.max_humidity) and is_zero_approx(fog.min_wind)
		and is_equal_approx(fog.previous_max_humidity, 0.8) and is_equal_approx(fog.previous_min_wind, 1.1),
		"contiguous water weather retains the previous land layer bounds")
	var accepted_current: Variant = fog.current
	var refused_cases := {
		"missing payload": null,
		"missing values": {"generation": 9},
		"wrong world": _fog_patch(source, {"map_id": 43, "generation": 9}),
		"wrong dimensions": _fog_patch(source, {"size": Vector2i.ONE, "generation": 9}),
		"wrong length": _fog_patch(source, {"rgba": PackedFloat32Array([0.8, 0.34, 0.5, 1.0]), "generation": 9}),
		"wrong array type": _fog_patch(source, {"rgba": [0.8, 0.34, 0.65, 1.1, 0.0, 0.21, -1.0, 0.0], "generation": 9}),
		"invalid terrain generation": _fog_patch(source, {"terrain_generation": 0, "generation": 9}),
		"stale generation": source,
		"non-finite humidity": _fog_patch(source, {"rgba": PackedFloat32Array([NAN, 0.34, 0.65, 1.1, 0.0, 0.21, -1.0, 0.0]), "generation": 9}),
		"non-finite floor": _fog_patch(source, {"rgba": PackedFloat32Array([0.8, INF, 0.65, 1.1, 0.0, 0.21, -1.0, 0.0]), "generation": 9}),
		"non-finite depression": _fog_patch(source, {"rgba": PackedFloat32Array([0.8, 0.34, NAN, 1.1, 0.0, 0.21, -1.0, 0.0]), "generation": 9}),
		"non-finite wind": _fog_patch(source, {"rgba": PackedFloat32Array([0.8, 0.34, 0.65, INF, 0.0, 0.21, -1.0, 0.0]), "generation": 9}),
		"negative humidity": _fog_patch(source, {"rgba": PackedFloat32Array([-0.1, 0.34, 0.65, 1.1, 0.0, 0.21, -1.0, 0.0]), "generation": 9}),
		"humidity above max": _fog_patch(source, {"rgba": PackedFloat32Array([8.01, 0.34, 0.65, 1.1, 0.0, 0.21, -1.0, 0.0]), "generation": 9}),
		"floor outside altitude range": _fog_patch(source, {"rgba": PackedFloat32Array([0.8, 1.01, 0.65, 1.1, 0.0, 0.21, -1.0, 0.0]), "generation": 9}),
		"invalid negative depression": _fog_patch(source, {"rgba": PackedFloat32Array([0.8, 0.34, -0.5, 1.1, 0.0, 0.21, -1.0, 0.0]), "generation": 9}),
		"depression above one": _fog_patch(source, {"rgba": PackedFloat32Array([0.8, 0.34, 1.01, 1.1, 0.0, 0.21, -1.0, 0.0]), "generation": 9}),
		"water with humidity": _fog_patch(source, {"rgba": PackedFloat32Array([0.8, 0.34, 0.65, 1.1, 0.2, 0.21, -1.0, 0.0]), "generation": 9}),
		"water with wind": _fog_patch(source, {"rgba": PackedFloat32Array([0.8, 0.34, 0.65, 1.1, 0.0, 0.21, -1.0, 0.4]), "generation": 9}),
		"negative wind": _fog_patch(source, {"rgba": PackedFloat32Array([0.8, 0.34, 0.65, -0.1, 0.0, 0.21, -1.0, 0.0]), "generation": 9}),
		"wind above max": _fog_patch(source, {"rgba": PackedFloat32Array([0.8, 0.34, 0.65, 32.01, 0.0, 0.21, -1.0, 0.0]), "generation": 9}),
		"incorrect no-land summary": _fog_patch(source, {"has_land": false, "generation": 9}),
		"incorrect has-land summary": _fog_patch(next, {"has_land": true, "generation": 9}),
	}
	for channel in 4:
		for invalid in [NAN, INF, -INF]:
			var rgba: PackedFloat32Array = source.rgba.duplicate()
			rgba[channel] = invalid
			refused_cases["channel %d value %s" % [channel, invalid]] = _fog_patch(source, {"rgba": rgba, "generation": 9})
	for label in refused_cases:
		check(not fog.publish(refused_cases[label], map_id, dimensions, 300, false, encoder), "fog rejects %s" % label)
		check(fog.generation == 8 and fog.previous_generation == 7 and fog.stamp == 200
			and fog.current == accepted_current and fog.previous == initial_current,
			"rejecting %s preserves the accepted pair" % label)
	var later := _fog_patch(source, {"generation": 10})
	check(fog.publish(later, map_id, dimensions, 400, false, encoder) and fog.current == fog.previous
		and fog.previous_generation == 10, "skipping a weather generation starts from the latest pair")
	var restored := _fog_patch(source, {"generation": 11})
	check(fog.publish(restored, map_id, dimensions, 500, true, encoder) and fog.current == fog.previous
		and fog.previous_generation == 11, "restore forces both layers to the same generation")
	var reterrain := _fog_patch(next, {"generation": 12, "terrain_generation": 2})
	check(fog.publish(reterrain, map_id, dimensions, 600, false, encoder) and fog.current == fog.previous
		and fog.previous_generation == 12 and not fog.previous_has_land,
		"changing terrain resets interpolation even on consecutive weather generations")
	fog.invalidate(700)
	check(fog.current.is_empty() and fog.previous.is_empty() and fog.generation == 12 and fog.stamp == 700,
		"missing fog for a new weather generation drops both drawable endpoints")
	var recovered := _fog_patch(source, {"generation": 14, "terrain_generation": 2})
	check(fog.publish(recovered, map_id, dimensions, 800, false, encoder) and fog.current == fog.previous
		and fog.previous_generation == 14 and fog.has_land, "valid weather recovers after a missing fog publication")


func _fog_patch(source: Dictionary, values: Dictionary) -> Dictionary:
	var result := source.duplicate()
	result.merge(values, true)
	return result


func _check_valley_fog_quality() -> void:
	if OS.has_feature("web") or OS.has_feature("mobile"):
		return
	var weather := WeatherLayer.new()
	weather.weather_cell_field_enabled = false
	weather.valley_fog_enabled = true
	root.add_child(weather)
	weather.set_process(false)
	var world := WorldData.new()
	world.world_bounds = Rect2(0, 0, 40, 40)
	world.lut_dims = Vector2i.ONE
	world.weather_table_dims = Vector2i.ONE
	world.height_tex = texture(Color(0.18, 0, 0, 1))
	world.weather_lut_tex = texture(Color(0, 0, 0, 0))
	world.weather_lut_update_usec = 200
	var payload := {"map_id": 41, "generation": 1, "terrain_generation": 1, "size": Vector2i.ONE,
		"rgba": PackedFloat32Array([0.7, 0.23, 0.8, 0.9]), "has_land": true}
	check(world.valley_fog.publish(payload, 41, Vector2i.ONE, 200), "accept the clear-sky valley-fog fixture")
	weather.set_world_ref(world)
	weather.setup(world.world_bounds, null, null, 22.0, world.weather_lut_tex, world.lut_dims, 40.0)
	var mat: ShaderMaterial = weather.get("_overlay_mat")
	check(weather.visible and mat.get_shader_parameter("valley_fog_active") == true,
		"high weather keeps the overlay live for a clear sky with valley fog")
	check(mat.get_shader_parameter("valley_fog_cur_layer") == mat.get_shader_parameter("valley_fog_prev_layer"),
		"first bound fog frame uses one texture layer at both interpolation endpoints")
	var editor_props := weather.get_property_list().filter(func(entry: Dictionary) -> bool:
		return (entry.usage & PROPERTY_USAGE_EDITOR) != 0)
	var editor_names := editor_props.map(func(entry: Dictionary) -> StringName: return entry.name)
	check(editor_names.has(&"valley_fog_opacity") and editor_names.has(&"valley_fog_humidity_start")
		and editor_names.has(&"atmosphere_haze_opacity") and editor_names.has(&"atmosphere_color")
		and is_equal_approx(weather.get("valley_fog_opacity"), 0.78)
		and is_equal_approx(weather.get("valley_fog_humidity_start"), 0.16)
		and is_equal_approx(weather.get("atmosphere_haze_opacity"), 0.34),
		"the Remote Inspector exposes range, shading, and inland atmosphere controls with defaults")
	weather.set("valley_fog_opacity", 0.35)
	weather.set("valley_fog_humidity_start", 0.12)
	weather.set("atmosphere_color", Color(0.62, 0.76, 0.90, 1.0))
	mat.set_shader_parameter("valley_fog_side_light", 0.21)
	check(is_equal_approx(mat.get_shader_parameter("valley_fog_opacity"), 0.35)
		and is_equal_approx(mat.get_shader_parameter("valley_fog_humidity_start"), 0.12)
		and is_equal_approx(weather.get("valley_fog_side_light"), 0.21),
		"Remote node and material edits resolve to the same live uniforms")
	for quality in [0, 1]:
		weather.set_visual_quality(quality)
		check(not weather._valley_fog.compiled and weather._valley_fog._texture == null,
			"weather quality %d releases the valley-fog texture" % quality)
		check(world.valley_fog.generation == 1 and world.valley_fog.has_land,
			"render quality %d preserves the published fog data" % quality)
	weather.set("valley_fog_detail", 1)
	weather.set_visual_quality(2)
	mat = weather.get("_overlay_mat")
	check(is_equal_approx(mat.get_shader_parameter("valley_fog_opacity"), 0.35)
		and is_equal_approx(mat.get_shader_parameter("valley_fog_humidity_start"), 0.12)
		and is_equal_approx(mat.get_shader_parameter("valley_fog_side_light"), 0.21)
		and mat.get_shader_parameter("valley_fog_detail") == 1,
		"fog tuning survives shader rebuilds and accepts edits while a lower tier is bound")
	check(mat.get_shader_parameter("valley_fog_active") == true and weather._valley_fog._texture != null,
		"returning to high quality binds the latest valley fog frame")
	weather.set_render_gate(false)
	check(not weather.visible and weather._valley_fog._texture == null,
		"closing the weather layer gate releases all dedicated fog texture state")
	weather.set_render_gate(true)
	check(weather.visible and mat.get_shader_parameter("valley_fog_active") == true,
		"reopening the weather gate restores the current fog frame")
	weather.set("atmosphere_haze_opacity", 0.0)
	weather.set("valley_fog_humidity_start", 0.16)
	var dry := _fog_patch(payload, {"generation": 2, "has_land": true,
		"rgba": PackedFloat32Array([0.05, 0.21, 0.4, 0.8])})
	check(world.valley_fog.publish(dry, 41, Vector2i.ONE, 300), "accept dry weather after the foggy frame")
	world.weather_lut_update_usec = 300
	weather._wx_lut_last_usec = 300
	weather._wx_lut_t0_usec = Time.get_ticks_usec() - 2000
	weather._wx_commit_interval_usec = 1000.0
	weather._wx_pushed_lerp = 0.9985
	weather._valley_fog.push(weather)
	check(mat.get_shader_parameter("valley_fog_active") == true,
		"a contributing previous frame remains active just before the interpolation endpoint")
	weather._process(0.0)
	check(mat.get_shader_parameter("weather_lerp") == 1.0 and mat.get_shader_parameter("valley_fog_active") == false,
		"the final sub-threshold interpolation step still completes and stops sampling fog")
	weather.set("valley_fog_humidity_start", 0.02)
	check(mat.get_shader_parameter("valley_fog_active") == true,
		"lowering humidity_start below the frame humidity immediately reactivates valley fog")
	weather.set("valley_fog_humidity_start", 0.16)
	check(mat.get_shader_parameter("valley_fog_active") == false,
		"raising humidity_start back above the frame humidity deactivates valley fog")
	weather.set("atmosphere_haze_opacity", 0.34)
	check(mat.get_shader_parameter("valley_fog_active") == true,
		"enabling inland atmosphere immediately reactivates the pass on a dry land frame")
	var table := weather._valley_fog._texture
	var missed := _fog_patch(dry, {"generation": 3, "rgba": PackedFloat32Array([0.3, 0.1, 0.5, 0.6])})
	var latest := _fog_patch(payload, {"generation": 4})
	check(world.valley_fog.publish(missed, 41, Vector2i.ONE, 400)
		and world.valley_fog.publish(latest, 41, Vector2i.ONE, 500), "publish two fog frames between draws")
	world.weather_lut_update_usec = 500
	weather._valley_fog.push(weather)
	var cur := int(mat.get_shader_parameter("valley_fog_cur_layer"))
	var prev := int(mat.get_shader_parameter("valley_fog_prev_layer"))
	check(table == weather._valley_fog._texture and cur != prev,
		"catching up both valley fog endpoints reuses the same array")
	if DisplayServer.get_name() != "headless":
		# GL readback quantizes RGBAH. Compare the old create-from-images path on the same device.
		var reference := Texture2DArray.new()
		var pair: Array[Image] = []
		for values in [latest.rgba, missed.rgba]:
			var image := Image.create_from_data(1, 1, false, Image.FORMAT_RGBAF, values.to_byte_array())
			image.convert(Image.FORMAT_RGBAH)
			pair.append(image)
		check(reference.create_from_images(pair) == OK
			and reference.get_layer_data(0).get_data() != reference.get_layer_data(1).get_data()
			and table.get_layer_data(cur).get_data() == reference.get_layer_data(0).get_data()
			and table.get_layer_data(prev).get_data() == reference.get_layer_data(1).get_data(),
			"both updated fog layers match a freshly allocated array byte for byte")
	var replacement := WorldData.new()
	replacement.weather_lut_update_usec = world.weather_lut_update_usec
	weather.set_world_ref(replacement)
	check(weather._valley_fog._texture == null and mat.get_shader_parameter("valley_fog_active") == false,
		"world replacement drops the previous fog even if its weather stamp matches")
	weather.queue_free()
	await process_frame
