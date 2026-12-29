extends SceneTree

const WorldLightingFieldScript = preload("res://scripts/rendering/world_lighting_field.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	_checks += 1
	print("[world-lighting-field] ", "PASS " if ok else "FAIL ", message)
	if not ok:
		_failures += 1


func _make_solid_tex(size: Vector2i, color: Color) -> ImageTexture:
	var img := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)


func _make_solid_array_tex(size: Vector2i, layers: int, color: Color) -> Texture2DArray:
	var imgs: Array[Image] = []
	for _i in range(layers):
		var img := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
		img.fill(color)
		imgs.append(img)
	var arr := Texture2DArray.new()
	arr.create_from_images(imgs)
	return arr


func _uniform_names(shader: Shader) -> Array[String]:
	var names: Array[String] = []
	if shader == null:
		return names
	var raw: Array = shader.get_shader_uniform_list()
	for item in raw:
		if item is Dictionary and item.has("name"):
			names.append(String(item["name"]))
	return names


func _run() -> void:
	if not root.is_node_ready():
		await root.ready
	_test_shader_compilation()
	_test_resolution_tiers()
	_test_bounce_quality_gates()
	await _test_dirty_and_throttling()
	_test_mobile_low_lifecycle()
	_test_tiled_variant_and_fallback()
	if DisplayServer.get_name() != "headless":
		await _test_remote_lighting_on_gpu()
		await _test_night_moonlight_on_gpu()
		await _test_shadow_light_direction_on_gpu()
		await _test_web_lighting_publication_on_gpu()
		if not DCFeatureFlags.is_limited_render_platform() and not OS.has_feature("web") \
				and not DCFeatureFlags.is_compatibility_renderer():
			await _test_second_bounce_on_gpu()
	print("=== world_lighting_field_test: %d checks, %d failures ===" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _test_shader_compilation() -> void:
	var direct_shader := ResourceLoader.load(
		WorldLightingFieldScript.DIRECT_RADIANCE_SHADER_PATH, "Shader", ResourceLoader.CACHE_MODE_IGNORE
	) as Shader
	var gather_shader := ResourceLoader.load(
		WorldLightingFieldScript.GATHER_SHADER_PATH, "Shader", ResourceLoader.CACHE_MODE_IGNORE
	) as Shader
	var comp_shader := ResourceLoader.load(
		WorldLightingFieldScript.COMPOSITE_SHADER_PATH, "Shader", ResourceLoader.CACHE_MODE_IGNORE
	) as Shader

	_check(direct_shader != null and direct_shader.get_rid().is_valid(),
		"Pass 1 shader (world_gi_direct_radiance.gdshader) loads with valid RID")
	_check(gather_shader != null and gather_shader.get_rid().is_valid(),
		"Pass 2 shader (world_gi_gather.gdshader) loads with valid RID")
	_check(comp_shader != null and comp_shader.get_rid().is_valid(),
		"Pass 3 shader (world_lighting_composite.gdshader) loads with valid RID")

	var direct_uniforms := _uniform_names(direct_shader)
	_check(direct_uniforms.has("ptt_albedo_tex")
		and direct_uniforms.has("ptt_coupling_tex")
		and direct_uniforms.has("radiance_scale")
		and direct_uniforms.has("day_phase")
		and direct_uniforms.has("eternal_min_elevation_rad"),
		"Pass 1 shader compiles and exposes daylight + PTT uniforms (count=%d)" % direct_uniforms.size())

	var gather_uniforms := _uniform_names(gather_shader)
	_check(gather_uniforms.has("source_radiance_tex")
		and gather_uniforms.has("ptt_transfer_idx_tex")
		and gather_uniforms.has("ptt_coupling_tex")
		and gather_uniforms.has("gi_size"),
		"Pass 2 shader compiles and exposes gather uniforms (count=%d)" % gather_uniforms.size())

	var second_bounce_shader := gather_shader.duplicate() as Shader
	second_bounce_shader.code = "#define PK_PTT_SECOND_BOUNCE\n" + second_bounce_shader.code
	var second_bounce_uniforms := _uniform_names(second_bounce_shader)
	_check(second_bounce_uniforms.has("source_radiance_tex")
		and second_bounce_uniforms.has("ptt_albedo_tex")
		and second_bounce_uniforms.has("ptt_transfer_idx_tex")
		and second_bounce_uniforms.has("ptt_coupling_tex"),
		"Pass 2 second-bounce variant compiles and binds first-bounce source + albedo")

	var comp_uniforms := _uniform_names(comp_shader)
	_check(comp_uniforms.has("indirect_light_tex")
		and comp_uniforms.has("radiance_scale")
		and comp_uniforms.has("terrain_horizon_tex")
		and comp_uniforms.has("terrain_surface_tex")
		and comp_uniforms.has("terrain_normal_tex_bound")
		and comp_uniforms.has("terrain_normal_strength")
		and comp_uniforms.has("horizon_dir_tex_bound")
		and comp_uniforms.has("direct_shadow_enabled")
		and comp_uniforms.has("macro_irradiance_enabled")
		and comp_uniforms.has("gi_horizon_lut"),
		"Pass 3 non-tiled shader compiles and exposes composite + macro irradiance uniforms (count=%d)" % comp_uniforms.size())

	var comp_tiled := comp_shader.duplicate() as Shader
	comp_tiled.code = "#define MAP_VISUAL_TILED\n" + comp_tiled.code
	var comp_tiled_uniforms := _uniform_names(comp_tiled)
	_check(comp_tiled_uniforms.has("indirect_light_tex")
		and comp_tiled_uniforms.has("visual_horizon_tiles")
		and comp_tiled_uniforms.has("visual_terrain_normal_tiles")
		and comp_tiled_uniforms.has("visual_horizon_dir0_tiles")
		and comp_tiled_uniforms.has("visual_horizon_dir1_tiles")
		and comp_tiled_uniforms.has("visual_domain_origin"),
		"Pass 3 MAP_VISUAL_TILED shader compiles and exposes tiled uniforms (count=%d)" % comp_tiled_uniforms.size())


func _test_resolution_tiers() -> void:
	_check(is_equal_approx(WorldLightingFieldScript.RADIANCE_SCALE, 2.0),
		"RADIANCE_SCALE == 2.0")
	_check(is_equal_approx(WorldLightingFieldScript.UPDATE_HZ, 12.0),
		"UPDATE_HZ == 12.0")

	# Mobile / Web tiers
	_check(WorldLightingFieldScript.composite_resolution_for_quality(0, true) == Vector2i(256, 128),
		"mobile/web LOW composite resolution == 256x128")
	_check(WorldLightingFieldScript.composite_resolution_for_quality(1, true) == Vector2i(384, 192),
		"mobile/web MID composite resolution == 384x192")
	_check(WorldLightingFieldScript.composite_resolution_for_quality(2, true) == Vector2i(512, 256),
		"mobile/web HIGH composite resolution == 512x256")

	# Desktop tiers
	_check(WorldLightingFieldScript.composite_resolution_for_quality(0, false) == Vector2i(384, 192),
		"desktop LOW composite resolution == 384x192")
	_check(WorldLightingFieldScript.composite_resolution_for_quality(1, false) == Vector2i(512, 256),
		"desktop MID composite resolution == 512x256")
	_check(WorldLightingFieldScript.composite_resolution_for_quality(2, false) == Vector2i(1024, 512),
		"desktop HIGH composite resolution == 1024x512")

	# Clamped to hm_size
	_check(WorldLightingFieldScript.composite_resolution_for_quality(2, false, Vector2i(320, 160)) == Vector2i(320, 160),
		"composite resolution clamped to hm_size (320x160)")
	_check(WorldLightingFieldScript.composite_resolution_for_quality(0, false, Vector2i(1024, 256)) == Vector2i(384, 192),
		"composite resolution keeps target when smaller than hm_size")

	# Direct shadow tier gating
	_check(not WorldLightingFieldScript.direct_shadow_enabled_for_quality(0, true, ""),
		"mobile/web LOW disables direct shadow")
	_check(not WorldLightingFieldScript.direct_shadow_enabled_for_quality(2, true, "MOBILE_QUALITY_LOW"),
		"MOBILE_QUALITY_LOW caps HIGH and disables direct shadow")
	_check(not WorldLightingFieldScript.direct_shadow_enabled_for_quality(1, true, "MOBILE_QUALITY_MID"),
		"mobile/web MID disables direct shadow")
	_check(WorldLightingFieldScript.direct_shadow_enabled_for_quality(2, true, "MOBILE_QUALITY_HIGH"),
		"mobile/web HIGH keeps direct shadow enabled")
	_check(WorldLightingFieldScript.direct_shadow_enabled_for_quality(0, false, ""),
		"desktop LOW keeps direct shadow enabled")


func _test_bounce_quality_gates() -> void:
	var field := WorldLightingFieldScript.new()
	root.add_child(field)
	var world := WorldData.new()
	world.hm_size = Vector2i(64, 32)
	world.world_bounds = Rect2(0.0, 0.0, 640.0, 320.0)
	world.terrain_horizon_tex = _make_solid_tex(Vector2i(16, 8), Color(0, 0, 0, 0))

	field.configure(world, world.world_bounds, 640.0, 0, "")
	_check(field.get_bounce_pass_count() == 1,
		"desktop LOW keeps one GI bounce pass")
	field.configure(world, world.world_bounds, 640.0, 1, "")
	_check(field.get_bounce_pass_count() == 1,
		"desktop MID keeps one GI bounce pass")
	field.configure(world, world.world_bounds, 640.0, 2, "MOBILE_QUALITY_MID")
	_check(not field.is_lighting_ready(),
		"mobile MID disables WorldLightingField even when visual quality is HIGH")
	field.configure(world, world.world_bounds, 640.0, 2, "MOBILE_QUALITY_HIGH")
	_check(field.is_lighting_ready() and field.get_bounce_pass_count() == 0,
		"mobile HIGH uses single-pass composite with 0 GI bounce passes")
	field.queue_free()


func _test_dirty_and_throttling() -> void:
	var field := WorldLightingFieldScript.new()
	root.add_child(field)

	var world := WorldData.new()
	world.hm_size = Vector2i(1024, 512)
	world.world_bounds = Rect2(-500.0, -250.0, 1000.0, 500.0)
	world.terrain_horizon_tex = _make_solid_tex(Vector2i(16, 8), Color(0, 0, 0, 0))
	field.configure(world, world.world_bounds, 1000.0, 2, "")
	field.set_process(false) # This test advances the throttle clock manually.
	var vps: Array[Node] = field.get_children()
	var desktop_high := not DCFeatureFlags.is_limited_render_platform() and not OS.has_feature("web") \
		and not DCFeatureFlags.is_compatibility_renderer()
	_check(vps.size() == (4 if desktop_high else 3),
		"only unrestricted native desktop HIGH creates a fourth SubViewport")
	for node in vps:
		var vp := node as SubViewport
		_check(vp != null and vp.transparent_bg and vp.disable_3d
			and vp.render_target_clear_mode == SubViewport.CLEAR_MODE_ALWAYS
			and vp.render_target_update_mode == SubViewport.UPDATE_DISABLED,
			"pass %s starts disabled with a transparent 2D render target" % node.name)

	_check(field.is_lighting_ready(), "is_lighting_ready() is true when horizon source is bound")
	_check(field.get_lighting_texture() != null, "get_lighting_texture() returns non-null ViewportTexture")
	_check(is_equal_approx(field.get_radiance_scale(), 2.0), "get_radiance_scale() returns 2.0")
	var composite_material := field.get("_composite_material") as ShaderMaterial
	_check(composite_material == null
		or composite_material.get_shader_parameter("macro_irradiance_enabled") == true,
		"macro irradiance gate is enabled by default")
	field.set_macro_irradiance_enabled(false)
	_check(composite_material == null
		or composite_material.get_shader_parameter("macro_irradiance_enabled") == false,
		"macro irradiance gate propagates to the composite material")
	field.set_macro_irradiance_enabled(true)
	field.set_macro_lighting_params(0.61, 0.27, 0.42, 0.33, 0.77, 2.0, 0.81, 1.14, 0.36, 2.0, 0.4)
	var light_material := MaterialSyncHub.load_source_material(&"world_lighting_composite")
	var original_bounce_saturation: Variant = light_material.get_shader_parameter(&"ptt_bounce_saturation")
	var original_second_bounce: Variant = light_material.get_shader_parameter(&"ptt_second_bounce_gain")
	var original_sky_gain: Variant = light_material.get_shader_parameter(&"macro_sky_gain")
	var original_sun_gain: Variant = light_material.get_shader_parameter(&"macro_sun_gain")
	MaterialSyncHub.push_param(&"world_lighting_composite", &"ptt_bounce_saturation", 0.4)
	MaterialSyncHub.push_param(&"world_lighting_composite", &"ptt_second_bounce_gain", 2.0)
	MaterialSyncHub.push_param(&"world_lighting_composite", &"macro_sky_gain", 0.81)
	MaterialSyncHub.push_param(&"world_lighting_composite", &"macro_sun_gain", 1.14)
	var material_studio_script: Script = load(
		"res://addons/keynes_material_studio/material_studio_panel.gd") as Script
	var material_studio = material_studio_script.new()
	root.add_child(material_studio)
	await process_frame
	material_studio.call("_select_material", &"world_lighting_composite")
	material_studio.get("_param_search").text = "二次反弹"
	material_studio.call("_rebuild_param_editor")
	_check(material_studio.get("_params_vbox").get_child_count() > 0,
		"Material Studio finds the second-bounce control in the canonical lighting material")
	material_studio.queue_free()
	await process_frame
	_check(composite_material == null
		or (is_equal_approx(float(composite_material.get_shader_parameter("gi_ao_strength")), 0.61)
			and is_equal_approx(float(composite_material.get_shader_parameter("gi_ao_floor")), 0.27)
			and is_equal_approx(float(composite_material.get_shader_parameter("gi_ao_smoothing")), 0.42)
			and is_equal_approx(float(composite_material.get_shader_parameter("macro_bounce_gain")), 2.0)
			and is_equal_approx(float(composite_material.get_shader_parameter("ptt_bounce_saturation")), 0.4)
			and is_equal_approx(float(composite_material.get_shader_parameter("macro_sky_gain")), 0.81)
			and is_equal_approx(float(composite_material.get_shader_parameter("macro_sun_gain")), 1.14)),
		"runtime macro GI parameters propagate to composite uniforms")
	MaterialSyncHub.push_param(&"world_lighting_composite", &"ptt_bounce_saturation", original_bounce_saturation)
	MaterialSyncHub.push_param(&"world_lighting_composite", &"ptt_second_bounce_gain", original_second_bounce)
	MaterialSyncHub.push_param(&"world_lighting_composite", &"macro_sky_gain", original_sky_gain)
	MaterialSyncHub.push_param(&"world_lighting_composite", &"macro_sun_gain", original_sun_gain)
	_check(field.get_bounce_pass_count() == (2 if desktop_high else 1),
		"HIGH enables two GI bounce passes only on unrestricted native backends")
	var bounce2_material := field.get("_bounce2_material") as ShaderMaterial
	if desktop_high:
		_check(bounce2_material != null
			and bounce2_material.get_shader_parameter("source_radiance_tex") == field.get("_gather_texture")
			and composite_material.get_shader_parameter("indirect_light_tex") == field.get("_bounce2_texture"),
			"desktop HIGH chains second gather from first-bounce texture into composite")
	var expected_resolution := Vector2i(512, 256) if DCFeatureFlags.is_limited_render_platform() \
		else Vector2i(1024, 512)
	_check(field.get_composite_resolution() == expected_resolution, "HIGH uses the platform composite resolution")
	_check(field.is_dirty(), "configure() marks field dirty for initial refresh")

	# First _process forces initial refresh immediately even with small delta
	field._process(0.001)
	_check(field.get_render_trigger_count() == 1 and not field.is_dirty(),
		"first _process() immediately triggers initial refresh and clears dirty")
	var composite := field.get("_composite_viewport") as SubViewport
	_check(vps.all(func(node: SubViewport) -> bool:
		var mode := SubViewport.UPDATE_ONCE if node == composite else SubViewport.UPDATE_DISABLED
		return node.render_target_update_mode == mode),
		"without PTT-GI ready only composite runs")

	# Idle / paused: no changes -> 0 updates
	field._process(0.5)
	field._process(0.5)
	_check(field.get_render_trigger_count() == 1,
		"idle frames with clean state trigger 0 GPU updates")

	# First daylight call sets initial values -> dirty
	field.set_daylight_params(0.3, 1.0, 0.4091, true, Vector3(0.2, 0.3, 0.9), false, Vector2(0.5, 0.5), 1.0, 0.1745, 1.2217)
	_check(field.is_dirty(), "set_daylight_params() with changed values marks dirty")

	# Throttling below 1/UPDATE_HZ (~0.0833s)
	field._process(0.03)
	_check(field.get_render_trigger_count() == 1 and field.is_dirty(),
		"throttle holds update when accumulated delta < 1/UPDATE_HZ")
	field._process(0.03)
	_check(field.get_render_trigger_count() == 1 and field.is_dirty(),
		"throttle continues holding at 0.06s < 0.0833s")
	field._process(0.03)
	_check(field.get_render_trigger_count() == 2 and not field.is_dirty(),
		"update fires once accumulated delta >= 1/UPDATE_HZ")

	# Calling set_daylight_params again with identical values does NOT mark dirty
	field.set_daylight_params(0.3, 1.0, 0.4091, true, Vector3(0.2, 0.3, 0.9), false, Vector2(0.5, 0.5), 1.0, 0.1745, 1.2217)
	_check(not field.is_dirty(), "identical set_daylight_params() keeps dirty=false (paused/static sun 0 cost)")
	field._process(0.5)
	_check(field.get_render_trigger_count() == 2,
		"repeated identical daylight params cause 0 GPU triggers")

	# Horizon params change detection
	field.set_horizon_params(WorldLightingFieldScript.DEFAULT_HORIZON_STRENGTH,
		WorldLightingFieldScript.DEFAULT_HORIZON_SOFTNESS)
	_check(not field.is_dirty(), "identical set_horizon_params() keeps dirty=false")
	field.set_horizon_params(0.85, 0.25)
	_check(field.is_dirty(), "changed set_horizon_params() marks dirty")
	field._process(0.1)
	_check(field.get_render_trigger_count() == 3 and not field.is_dirty(),
		"horizon param change flushes after throttle interval")

	# Daily PTT publication invalidates the configured world's lighting field.
	world.ptt_albedo_changed.emit()
	_check(field.is_dirty(), "mark_albedo_dirty() marks field dirty")
	field._process(0.1)
	_check(field.get_render_trigger_count() == 4 and not field.is_dirty(),
		"mark_albedo_dirty() flushes after throttle interval")

	MaterialSyncHub.push_param(&"world_lighting_composite", &"macro_sky_gain", 0.93)
	field._push_macro_lighting_uniforms()
	_check(field.is_dirty() and is_equal_approx(composite_material.get_shader_parameter("macro_sky_gain"), 0.93),
		"local rebind preserves a live sky edit without refreshing other materials")
	MaterialSyncHub.push_param(&"world_lighting_composite", &"macro_sky_gain", original_sky_gain)

	# Clear inputs
	field.clear_inputs()
	world.ptt_albedo_changed.emit()
	_check(not field.is_lighting_ready() and not field.is_dirty(),
		"clear_inputs() resets readiness and dirty state")

	field.queue_free()


func _test_mobile_low_lifecycle() -> void:
	if OS.has_feature("web"):
		return
	var field := WorldLightingFieldScript.new()
	root.add_child(field)
	var world := WorldData.new()
	world.hm_size = Vector2i(16, 8)
	world.derived_size = world.hm_size
	world.world_bounds = Rect2(0, 0, 160, 80)
	world.height_buffer.resize(128)
	world.height_buffer.fill(0.6)
	world.lut_dims = Vector2i(1, 1)
	var owners := PackedInt64Array()
	owners.resize(128)
	var present := PackedByteArray()
	present.resize(128)
	present.fill(1)
	world.publish_pixel_lookup([], owners, present)
	world.terrain_horizon_tex = _make_solid_tex(world.hm_size, Color(0, 0, 0, 0))
	world.ptt_bake_deferred = true

	var baker := MapBaker.new()
	var enums := PackedByteArray([7, 0, 0, 255])
	var dynamics := PackedByteArray([0, 0, 0, 255])
	field.configure(world, world.world_bounds, 160.0, 2, "MOBILE_QUALITY_LOW", 10.0)
	baker._publish_bounce_lut(enums, dynamics, world, 1, 1)
	field._process(1.0)
	_check(field.get_child_count() == 0 and not field.is_lighting_ready() and not field.is_processing()
		and field.get_render_trigger_count() == 0 and world.ptt_bake_deferred
		and world.ptt_transfer_idx_tex == null and world.ptt_albedo_tex == null,
		"cold mobile LOW skips viewports, static transfer and coarse albedo")
	field.configure(world, world.world_bounds, 160.0, 1, "MOBILE_QUALITY_MID", 10.0)
	field._process(1.0)
	_check(field.get_child_count() == 0 and not field.is_lighting_ready() and not field.is_processing()
		and field.get_render_trigger_count() == 0 and world.ptt_bake_deferred
		and world.ptt_transfer_idx_tex == null and world.ptt_albedo_tex == null,
		"mobile MID also skips viewports, static transfer and coarse albedo")
	field.configure(world, world.world_bounds, 160.0, 2, "MOBILE_QUALITY_HIGH", 10.0)
	field._process(1.0)
	_check(field.is_lighting_ready() and field.get_render_trigger_count() == 1
		and field.get_bounce_pass_count() == 0 and world.ptt_bake_deferred
		and world.ptt_transfer_idx_tex == null and world.ptt_albedo_tex == null,
		"upgrading to mobile HIGH runs single-pass composite without baking PTT-GI bounce")
	field.configure(world, world.world_bounds, 160.0, 0, "MOBILE_QUALITY_LOW", 10.0)
	dynamics[2] = 255
	baker._publish_bounce_lut(enums, dynamics, world, 1, 1, PackedInt32Array([0]), false)
	field._process(1.0)
	_check(not field.is_lighting_ready() and not field.is_dirty() and not field.is_processing()
		and field.get_render_trigger_count() == 1
		and field.get_children().all(func(vp: SubViewport) -> bool:
			return vp.render_target_update_mode == SubViewport.UPDATE_DISABLED),
		"downgrade cancels all passes and suspends coarse albedo uploads")
	field.configure(world, world.world_bounds, 160.0, 2, "MOBILE_QUALITY_HIGH", 10.0)
	field._process(1.0)
	_check(field.is_lighting_ready() and field.get_render_trigger_count() == 2
		and field.get_bounce_pass_count() == 0,
		"returning to mobile HIGH resumes single-pass composite")
	field.queue_free()


func _test_remote_lighting_on_gpu() -> void:
	var renderer := HexRenderer.new()
	var field := WorldLightingFieldScript.new()
	root.add_child(field)
	renderer._world_lighting_field = field
	var world := WorldData.new()
	world.hm_size = Vector2i(16, 8)
	world.world_bounds = Rect2(0, 0, 160, 80)
	world.terrain_horizon_tex = _make_solid_tex(world.hm_size, Color.WHITE)
	field.configure(world, world.world_bounds, 160.0, 2, "")
	renderer.set("macro_sun_gain", 0.0)
	renderer.set("macro_moon_gain", 0.0)
	# Fix the AO floor for this contrast test independently of the map preset.
	var saved_floor: float = renderer.gi_ao_floor
	renderer.set("gi_ao_floor", 0.38)
	renderer.set("gi_ao_strength", 0.0)
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var open_sky := field.get_lighting_texture().get_image().get_pixel(8, 4)
	renderer.set("gi_ao_strength", 1.0)
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var shaded := field.get_lighting_texture().get_image().get_pixel(8, 4)
	_check(open_sky.r > shaded.r + 0.02 and is_equal_approx(open_sky.a, shaded.a),
		"inspector AO edit changes rendered RGB and preserves direct visibility")
	renderer.set("macro_sky_gain", 0.0)
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var dark := field.get_lighting_texture().get_image().get_pixel(8, 4)
	_check(shaded.r > dark.r + 0.02 and dark.r < 0.005,
		"inspector sky gain reaches the next composite draw")
	world.terrain_horizon_tex = null
	world.terrain_surface_tex = _make_solid_array_tex(world.hm_size, 8, Color(0.1, 0.5, 0.5, 1.0))
	world.terrain_gi_sky_layer_bound = true
	renderer.set("macro_sky_gain", 0.62)
	field.configure(world, world.world_bounds, 160.0, 2, "")
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var baked_sky := field.get_lighting_texture().get_image().get_pixel(8, 4)
	_check(field.is_lighting_ready() and baked_sky.r > dark.r + 0.02
		and open_sky.r > baked_sky.r + 0.02,
		"baked sky data drives shared AO without a packed horizon texture")
	renderer.gi_ao_floor = saved_floor
	renderer.free()
	field.queue_free()


func _test_night_moonlight_on_gpu() -> void:
	var renderer := HexRenderer.new()
	var field := WorldLightingFieldScript.new()
	root.add_child(field)
	renderer._world_lighting_field = field
	var world := WorldData.new()
	world.hm_size = Vector2i(16, 8)
	world.derived_size = world.hm_size
	world.world_bounds = Rect2(0, 0, 160, 80)
	world.terrain_horizon_tex = _make_solid_tex(world.hm_size, Color(0, 0, 0, 0))
	field.configure(world, world.world_bounds, world.world_bounds.size.x, 2, "")
	field.set_daylight_params(0.0, 0.0, 0.0, true, Vector3(0, 0, 1), false,
		Vector2(0.5, 0.5), 1.0, 0.1745, 1.2217, true)
	renderer.set("macro_sky_gain", 0.0)
	renderer.set("macro_sun_gain", 0.0)
	renderer.set("macro_moon_gain", 0.5)
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var img := field.get_lighting_texture().get_image()
	var midnight_px := img.get_pixel(8, 4)
	var noon_px := img.get_pixel(0, 4)
	_check(midnight_px.b > midnight_px.g and midnight_px.g > midnight_px.r and midnight_px.b > 0.05
		and noon_px.b < 0.005,
		"night side receives upward moonlight without inversion (midnight=%s, noon=%s)"
		% [midnight_px, noon_px])
	renderer.set("macro_sky_gain", 1.05)
	renderer.set("macro_sun_gain", 0.85)
	renderer.set("macro_moon_gain", 0.5)
	renderer.free()
	field.queue_free()


func _test_shadow_light_direction_on_gpu() -> void:
	var field := WorldLightingFieldScript.new()
	root.add_child(field)
	var world := WorldData.new()
	world.hm_size = Vector2i(16, 8)
	world.derived_size = world.hm_size
	world.world_bounds = Rect2(0, 0, 160, 80)
	# East-facing occlusion maxes the high nibble of the first byte. The west is clear.
	world.terrain_horizon_tex = _make_solid_tex(world.hm_size, Color(240.0 / 255.0, 0, 0, 0))
	field.configure(world, world.world_bounds, world.world_bounds.size.x, 2, "")
	field.set_daylight_params(0.5, 1.0, 0.4091, true, Vector3(1, 0, 0.45), false,
		Vector2(0.5, 0.5), 1.0, 0.1745, 1.2217, false)
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var east_vis := field.get_lighting_texture().get_image().get_pixel(8, 4).a
	field.set_daylight_params(0.5, 1.0, 0.4091, true, Vector3(-1, 0, 0.45), false,
		Vector2(0.5, 0.5), 1.0, 0.1745, 1.2217, false)
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var west_vis := field.get_lighting_texture().get_image().get_pixel(8, 4).a
	_check(east_vis < 0.1 and west_vis > 0.9,
		"shared visibility follows the BRDF global light override (east=%.3f, west=%.3f)"
		% [east_vis, west_vis])
	field.queue_free()


func _test_web_lighting_publication_on_gpu() -> void:
	var field := WorldLightingFieldScript.new()
	field.set_macro_irradiance_enabled(false)
	root.add_child(field)
	var world := WorldData.new()
	world.hm_size = Vector2i(1024, 512)
	world.derived_size = world.hm_size
	world.world_bounds = Rect2(0, 0, 160, 80)
	world.terrain_horizon_tex = _make_solid_tex(Vector2i(16, 8), Color(240.0 / 255.0, 0, 0, 0))
	world.ptt_gi_ready = true
	world.ptt_gi_size = Vector2i(3, 3)
	world.ptt_albedo_tex = _make_solid_tex(world.ptt_gi_size, Color(1, 0, 0, 1))
	world.ptt_coupling_tex = _make_solid_tex(world.ptt_gi_size, Color(1, 0.5, 0.5, 1))
	var center_index := 1.0 / 255.0
	world.ptt_transfer_idx_tex = _make_solid_array_tex(world.ptt_gi_size, 4,
		Color(center_index, center_index, center_index, center_index))
	var publications := [0]
	field.lighting_published.connect(func() -> void: publications[0] += 1)
	field.configure(world, world.world_bounds, 160.0, 2, "MOBILE_QUALITY_LOW", 10.0, true)
	field.set_daylight_params(0.5, 1.0, 0.4091, true, Vector3(1, 0, 0.45), false,
		Vector2(0.5, 0.5), 1.0, 0.1745, 1.2217, false)
	field._process(1.0)
	_check(field.get_bounce_pass_count() == 1,
		"Web shared lighting keeps one GI bounce pass")
	_check(field.get_composite_resolution() == Vector2i(512, 256)
		and not field.is_lighting_ready() and publications[0] == 0,
		"Web High ignores the compile tier and waits for the first draw")
	field.clear_inputs()
	await RenderingServer.frame_post_draw
	_check(not field.is_lighting_ready() and publications[0] == 0,
		"a canceled Web draw cannot publish lighting")

	field.configure(world, world.world_bounds, 160.0, 2, "MOBILE_QUALITY_LOW", 10.0, true)
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var first := field.get_lighting_texture().get_image().get_pixel(256, 128)
	_check(field.is_lighting_ready() and publications[0] == 1 and first.a < 0.1
		and first.r > 0.005 and first.g < 0.005,
		"Web High first publication has both shadow alpha and colored bounce (%s)" % first)
	field.set_daylight_params(0.5, 1.0, 0.4091, true, Vector3(-1, 0, 0.45), false,
		Vector2(0.5, 0.5), 1.0, 0.1745, 1.2217, false)
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var second := field.get_lighting_texture().get_image().get_pixel(256, 128)
	_check(publications[0] == 1 and second.a > 0.9 and is_equal_approx(first.r, second.r),
		"Web High updates shadow without republishing the same texture or tinting bounce")
	var renderer := HexRenderer.new()
	renderer._world_lighting_field = field
	field.set_macro_irradiance_enabled(true)
	renderer.set("macro_sky_gain", 0.0)
	renderer.set("macro_sun_gain", 0.0)
	renderer.set("macro_moon_gain", 0.0)
	renderer.set("gi_bounce_strength", 2.0)
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var boosted := field.get_lighting_texture().get_image().get_pixel(256, 128)
	_check(absf(boosted.r - second.r * 2.0) <= 2.0 / 255.0 and boosted.g < 0.005
		and is_equal_approx(boosted.a, second.a),
		"PTT gain above the old limit scales bounce without changing direct visibility")
	renderer.set("ptt_bounce_saturation", 0.0)
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var gray := field.get_lighting_texture().get_image().get_pixel(256, 128)
	_check(gray.r > 0.01 and is_equal_approx(gray.r, gray.g) and is_equal_approx(gray.g, gray.b),
		"zero bounce saturation produces neutral bounce")
	renderer.free()
	field.clear_inputs()
	var hidden := Node2D.new()
	hidden.hide()
	root.add_child(hidden)
	field._sync_map_visibility(hidden)
	field.configure(world, world.world_bounds, 160.0, 2, "MOBILE_QUALITY_LOW", 10.0, true)
	var before := field.get_render_trigger_count()
	field._process(1.0)
	_check(field.get_render_trigger_count() == before, "hidden map stays idle")
	field.prepare_web_lighting()
	field.clear_inputs()
	await RenderingServer.frame_post_draw
	_check(not field.is_lighting_ready() and publications[0] == 1, "canceled load cannot publish a stale composite")
	var next_world := WorldData.new()
	next_world.hm_size = world.hm_size
	next_world.derived_size = world.hm_size
	next_world.world_bounds = world.world_bounds
	field.configure(next_world, world.world_bounds, 160.0, 2, "MOBILE_QUALITY_LOW", 10.0, true)
	before = field.get_render_trigger_count()
	field.prepare_web_lighting()
	await RenderingServer.frame_post_draw
	_check(not field.is_lighting_ready() and field.get_render_trigger_count() == before, "skip missing light inputs")
	field.configure(world, world.world_bounds, 160.0, 2, "MOBILE_QUALITY_LOW", 10.0, true)
	field.prepare_web_lighting()
	field.prepare_web_lighting()
	_check(not field.is_lighting_ready(), "loading still waits for a rendered texture")
	await RenderingServer.frame_post_draw
	_check(field.is_lighting_ready() and publications[0] == 2 and field.get_render_trigger_count() == before + 1,
		"loading publishes exactly one composite before map reveal")
	hidden.free()
	field.queue_free()


func _test_second_bounce_on_gpu() -> void:
	var field := WorldLightingFieldScript.new()
	field.set_macro_irradiance_enabled(false)
	root.add_child(field)
	var world := WorldData.new()
	var size := Vector2i(4, 4)
	world.hm_size = size
	world.world_bounds = Rect2(0, 0, 40, 40)
	world.ptt_gi_ready = true
	world.ptt_gi_size = size
	var albedo := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	var transfer := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	var coupling := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	coupling.fill(Color(0, 0.5, 0.5, 1))
	for y in range(size.y):
		albedo.set_pixel(0, y, Color(1, 0, 0, 1))
		albedo.set_pixel(1, y, Color(0.8, 0, 0, 1))
		# Column 0 supplies direct light to 1, which reflects it into 2.
		coupling.set_pixel(1, y, Color(1, 0.5, 0.5, 1))
		coupling.set_pixel(2, y, Color(1, 0.5, 0.5, 1))
		transfer.set_pixel(1, y, Color(0, 1.0 / 255.0, 0, 1.0 / 255.0))
		transfer.set_pixel(2, y, Color(1, 1, 1, 1) / 255.0)
	world.ptt_albedo_tex = ImageTexture.create_from_image(albedo)
	world.ptt_coupling_tex = ImageTexture.create_from_image(coupling)
	world.ptt_transfer_idx_tex = Texture2DArray.new()
	world.ptt_transfer_idx_tex.create_from_images([transfer, transfer, transfer, transfer])
	field.set_daylight_params(0.25, 1.0, 0.4091, false, Vector3(0, 0, 1), true,
		Vector2(0.5, 0.5), 1.0, 0.1745, 1.2217)

	field.configure(world, world.world_bounds, 40.0, 1, "")
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var once := field.get_lighting_texture().get_image()
	field.configure(world, world.world_bounds, 40.0, 2, "")
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var twice := field.get_lighting_texture().get_image()
	var receiver := Vector2i(2, 1)
	var first := once.get_pixel(1, 1).r
	var delta := twice.get_pixelv(receiver).r - once.get_pixelv(receiver).r
	var expected := first * Color(0.8, 0, 0).srgb_to_linear().r / PI
	_check(first > 0.05 and delta > 0.01 and absf(delta - expected) <= 2.0 / 255.0,
		"HIGH adds transferred first-bounce light in its first draw (delta=%.4f, expected=%.4f)"
		% [delta, expected])
	var renderer := HexRenderer.new()
	renderer._world_lighting_field = field
	renderer.set("ptt_second_bounce_gain", 0.0)
	field._process(1.0)
	await RenderingServer.frame_post_draw
	_check(field.get_lighting_texture().get_image().get_data() == once.get_data(),
		"zero second bounce gain preserves the first bounce byte for byte")
	renderer.set("ptt_second_bounce_gain", 3.0)
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var amplified := field.get_lighting_texture().get_image().get_pixelv(receiver).r
	_check(absf(amplified - once.get_pixelv(receiver).r - expected * 3.0) <= 2.0 / 255.0,
		"second bounce gain amplifies only transferred light")
	renderer.set("ptt_second_bounce_gain", 1.0)
	renderer.free()

	for y in range(size.y):
		albedo.set_pixel(1, y, Color(0.8, 0, 0, 0))
	world.ptt_albedo_tex.update(albedo)
	world.ptt_albedo_changed.emit()
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var masked := field.get_lighting_texture().get_image()
	_check(masked.get_pixelv(receiver).r < 1.0 / 255.0
		and absf(masked.get_pixel(1, 1).r - first) < 1.0 / 255.0,
		"a refreshed water mask stops re-emitting light while keeping incident first bounce")
	for y in range(size.y):
		albedo.set_pixel(1, y, Color(0.8, 0, 0, 1))
	world.ptt_albedo_tex.update(albedo)
	world.ptt_albedo_changed.emit()
	field.configure(world, world.world_bounds, 40.0, 1, "")
	field._process(1.0)
	await RenderingServer.frame_post_draw
	var reverted := field.get_lighting_texture().get_image()
	_check(reverted.get_data() == once.get_data(),
		"downgrading immediately restores the one-bounce output")
	field.queue_free()


func _test_tiled_variant_and_fallback() -> void:
	var field := WorldLightingFieldScript.new()
	root.add_child(field)

	# Empty world with neither horizon nor PTT-GI -> not ready
	var empty_world := WorldData.new()
	empty_world.hm_size = Vector2i(512, 256)
	empty_world.world_bounds = Rect2(0.0, 0.0, 512.0, 256.0)
	field.configure(empty_world, empty_world.world_bounds, 512.0, 1, "")
	_check(not field.is_lighting_ready(),
		"empty world without horizon or PTT-GI reports is_lighting_ready() == false")

	# Non-tiled with 10-layer terrain_surface_tex -> horizon_dir_tex_bound == true
	var surface_world := WorldData.new()
	surface_world.hm_size = Vector2i(512, 256)
	surface_world.world_bounds = Rect2(0.0, 0.0, 512.0, 256.0)
	surface_world.terrain_surface_tex = _make_solid_array_tex(Vector2i(8, 4), 10, Color(0, 0, 0, 0))
	surface_world.terrain_horizon_dir_layers_bound = true
	field.configure(surface_world, surface_world.world_bounds, 512.0, 1, "")
	var comp_mat: ShaderMaterial = field.get("_composite_material")
	_check(field.is_lighting_ready()
		and comp_mat != null
		and comp_mat.get_shader_parameter("horizon_dir_tex_bound") == true
		and comp_mat.get_shader_parameter("terrain_normal_tex_bound") == true
		and int(comp_mat.get_shader_parameter("terrain_surface_layer_count")) == 10,
		"non-tiled 10-layer terrain_surface_tex binds horizon_dir_tex_bound=true")

	# Tiled mock VisualTileSet
	var tiled_world := WorldData.new()
	tiled_world.hm_size = Vector2i(1024, 512)
	tiled_world.world_bounds = Rect2(0.0, 0.0, 1024.0, 512.0)
	var mock_layout := {
		"mode": "tiled",
		"visual_domain": Rect2(0.0, 0.0, 1024.0, 512.0),
		"grid_size": Vector2i(2, 1),
		"interior_size": Vector2i(512, 512),
		"layer_size": Vector2i(516, 516),
		"logical_size": Vector2i(1024, 512),
		"gutter_px": 2,
	}
	var dir_arr := _make_solid_array_tex(Vector2i(8, 8), 2, Color(0, 0, 0, 0))
	var normal_arr := _make_solid_array_tex(Vector2i(8, 8), 2, Color(0.5, 0.5, 0.0, 1.0))
	var mock_vt := {
		"ready": true,
		"layout": mock_layout,
		"horizon": dir_arr,
		"horizon_dir0": dir_arr,
		"horizon_dir1": dir_arr,
		"terrain_normal": normal_arr,
		"horizon_ready": true,
		"horizon_dir_ready": true,
	}
	# WorldData.visual_tiles is typed RefCounted, so wrap in a lightweight RefCounted holder.
	var vt_holder := _MockVisualTiles.new(mock_vt)
	tiled_world.visual_tiles = vt_holder
	field.configure(tiled_world, tiled_world.world_bounds, 1024.0, 2, "")
	var tiled_mat: ShaderMaterial = field.get("_composite_material")
	_check(tiled_mat != null and tiled_mat.shader.code.begins_with("#define MAP_VISUAL_TILED\n"),
		"tiled world compiles Pass 3 shader with #define MAP_VISUAL_TILED")
	_check(field.is_lighting_ready()
		and tiled_mat.get_shader_parameter("horizon_dir_tex_bound") == true
		and tiled_mat.get_shader_parameter("terrain_normal_tex_bound") == true
		and tiled_mat.get_shader_parameter("visual_horizon_dir0_tiles") == dir_arr,
		"tiled world binds visual horizon and terrain normal inputs")

	field.queue_free()


class _MockLayout extends RefCounted:
	var mode: String
	var visual_domain: Rect2
	var grid_size: Vector2i
	var interior_size: Vector2i
	var layer_size: Vector2i
	var logical_size: Vector2i
	var gutter_px: int

	func _init(d: Dictionary) -> void:
		mode = d["mode"]
		visual_domain = d["visual_domain"]
		grid_size = d["grid_size"]
		interior_size = d["interior_size"]
		layer_size = d["layer_size"]
		logical_size = d["logical_size"]
		gutter_px = d["gutter_px"]


class _MockVisualTiles extends RefCounted:
	var gi_sky_ready := false
	var gi_sky: Texture2DArray
	var ready: bool
	var layout: _MockLayout
	var horizon: Texture2DArray
	var horizon_dir0: Texture2DArray
	var horizon_dir1: Texture2DArray
	var terrain_normal: Texture2DArray
	var horizon_ready: bool
	var horizon_dir_ready: bool

	func _init(d: Dictionary) -> void:
		ready = d["ready"]
		layout = _MockLayout.new(d["layout"])
		horizon = d["horizon"]
		horizon_dir0 = d["horizon_dir0"]
		horizon_dir1 = d["horizon_dir1"]
		terrain_normal = d["terrain_normal"]
		horizon_ready = d["horizon_ready"]
		horizon_dir_ready = d["horizon_dir_ready"]
