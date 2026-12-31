extends SceneTree

const GraphicsQualitySettings := preload("res://scripts/game/graphics_quality_settings.gd")
const GraphicsOptionsScene := preload("res://scenes/ui/graphics_quality_options.tscn")
const MobileUIScalingScript := preload("res://scripts/ui/mobile_ui_scaling.gd")
const RendererShaderWater := preload("res://scripts/rendering/renderer_shader_water.gd")
const RendererDetailLayers := preload("res://scripts/rendering/renderer_detail_layers.gd")
const ShrubScatter := preload("res://scripts/rendering/shrub/scatter.gd")
const BuildingVisualAssets := preload("res://scripts/rendering/building_visual_assets.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_platform_split()
	var quality := preload("res://scripts/game/graphics_quality_settings.gd")
	var pc := quality.resolve({}, false, true)
	_expect("Web Auto resolves to medium details", pc.render_quality == "medium" and pc.vegetation_detail == 1 and pc.fog_render_scale == 75)
	_expect("Explicit mobile Low remains available", quality.resolve({"render_quality": "low"}, true, true).map_render_scale == 65)
	var budget := preload("res://scripts/rendering/renderer_detail_budget.gd")
	var host := {"_graphics_details": {"vegetation_detail": 0}, "_camera_zoom": 1.0,
		"detail_scatter_mobile_total_instance_budget": 12000, "detail_scatter_desktop_total_instance_budget": 120000}
	Engine.set_meta(DCFeatureFlags.WEB_MOBILE_OVERRIDE_META, true)
	for tier in 3:
		host._graphics_details.vegetation_detail = tier
		_expect("Mobile browser budget %d" % tier, budget._detail_total_instance_budget(host) == [5000, 8000, 12000][tier])
	host._camera_zoom = 0.25
	_expect("Overview reduces mobile submissions", budget._detail_total_instance_budget(host) == 6000)
	Engine.set_meta(DCFeatureFlags.WEB_MOBILE_OVERRIDE_META, false)
	_check_warmup_and_shader_boot()
	_check_layer_and_shadow_policies()
	_check_graphics_options_ui()
	_check_web_hidpi_ui_scaling()
	_check_export_preset_and_downgrade_contracts()
	_cleanup_meta()
	print("web pc quality policy: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _cleanup_meta() -> void:
	for key in [DCFeatureFlags.WEB_MOBILE_OVERRIDE_META, &"pk_web_pc_high_boot"]:
		if Engine.has_meta(key):
			Engine.remove_meta(key)
	DCFeatureFlags.reset_web_platform_cache()


func _check_platform_split() -> void:
	Engine.set_meta(DCFeatureFlags.WEB_MOBILE_OVERRIDE_META, false)
	_expect("PC-Web override marks mobile_web false", not DCFeatureFlags.is_mobile_web())
	if not OS.has_feature("mobile"):
		_expect("PC-Web is not treated as a limited mobile render platform",
			not DCFeatureFlags.is_limited_render_platform())

	Engine.set_meta(DCFeatureFlags.WEB_MOBILE_OVERRIDE_META, true)
	_expect("Mobile-Web override marks mobile_web true", DCFeatureFlags.is_mobile_web())
	_expect("Mobile-Web is treated as a limited render platform",
		DCFeatureFlags.is_limited_render_platform())
	Engine.set_meta(DCFeatureFlags.WEB_MOBILE_OVERRIDE_META, false)


func _check_warmup_and_shader_boot() -> void:
	Engine.set_meta("pk_web_pc_high_boot", true)
	_expect("Prelink matches captured tiers only", WebShaderWarmup._matches_prelink("auto", true)
		and not WebShaderWarmup._matches_prelink("auto", false)
		and not WebShaderWarmup._matches_prelink("high", true)
		and WebShaderWarmup._matches_prelink("high", false))
	var pc_codes := WebShaderWarmup._collect_codes()
	var resources := preload("res://scripts/rendering/resource_shader_variants.gd")
	var programs := resources.web_warmup_shader_codes()
	_expect("Web catalogue contains both resource passes",
		programs.resource_impostor.begins_with(resources.WEB_SURFACE_PREFIX)
		and programs.resource_impostor_geology.begins_with(resources.WEB_GEOLOGY_PREFIX))
	var pc_labels := PackedStringArray()
	for entry in pc_codes:
		pc_labels.append(String(entry.get("label", "")))
	_expect("PC-Web warmup includes high terrain, water, vegetation and building shadow programs",
		pc_labels.has("world_map_high")
		and pc_labels.has("world_water_high")
		and pc_labels.has("building_shadow")
		and pc_labels.has("veg_body_high")
		and pc_labels.has("veg_shadow_high")
		and pc_labels.has("world_map")
		and pc_labels.has("world_water_web"))

	for mobile in [false, true]:
		for tier in ["auto", "low", "medium", "high"]:
			var effects := {}
			for entry in WebShaderWarmup._startup_plan(pc_codes, tier, mobile):
				effects[entry.label] = entry.code
			var high_program: bool = tier == "high"
			var bloom: bool = high_program and not mobile
			var rain: bool = high_program or (tier in ["auto", "medium"] and not mobile)
			var tag := "%s / mobile=%s" % [tier, mobile]
			var optional := {}
			for entry in WebShaderWarmup._startup_plan(pc_codes, tier, mobile, -1, true):
				optional[entry.label] = entry.code
			for veg in ["veg_family", "veg_family_shadow"]:
				var active: String = veg + ("_high" if high_program else "_setup")
				var other: String = veg + ("_setup" if high_program else "_high")
				var drawable: bool = veg == "veg_family" or tier in ["medium", "high"] or (tier == "auto" and not mobile)
				_expect(tag + " optional batches warm only drawable variants " + veg,
					not optional.has(veg) and not optional.has(other) and optional.has(active) == drawable
					and not String(optional.get(active, "")).contains("PK_VEG_FAR_ONLY"))
				_expect(tag + " keeps optional batches available but out of the default plan " + veg,
					pc_labels.has(veg) and pc_labels.has(veg + "_setup") and pc_labels.has(veg + "_high")
					and not effects.has(veg) and not effects.has(veg + "_setup") and not effects.has(veg + "_high"))
			var detailed: bool = tier in ["medium", "high"] or (tier == "auto" and not mobile)
			for veg in ["veg_body", "veg_shadow"]:
				var selected: String = veg + ("_high" if high_program else "_setup")
				var inactive: String = veg + ("_setup" if high_program else "_high")
				var visible: bool = veg == "veg_body" or detailed
				_expect(tag + " warms visible variant only " + veg,
					pc_labels.has(veg) and not effects.has(veg) and effects.has(selected) == visible
					and not effects.has(inactive) and not String(effects.get(selected, "")).contains("PK_VEG_FAR_ONLY"))
			_expect(tag + " keeps the building body and macro", effects.has("building_compound")
				and effects.has("building_macro"))
			_expect(tag + " only warms drawable ground decals", effects.has("building_ground_decal") == detailed)
			_expect(tag + " only warms drawable building shadows", effects.has("building_shadow") == (detailed and not mobile))
			_expect(tag + " Bloom follows viewport", effects.has("map_post_composite") == bloom)
			_expect(tag + " weather follows draw gate", effects.has("weather_overlay") == rain
				and not effects.has("weather_cell_curtain"))
			if rain:
				var layer := WeatherLayer.new()
				layer._mobile_quality_tier_define = "MOBILE_QUALITY_LOW"
				layer.set_visual_quality(2)
				_expect(tag + " pinned Web tier has no curtain instances", layer._curtain_layer_capacity() == 0)
				layer.free()
	var base_plan := WebShaderWarmup._plan_settings({"render_quality": "low"}, true)
	var custom := {"render_quality": "low", "graphics_custom": true, "weather_detail": 2}
	var wet := WebShaderWarmup._plan_settings(custom, true)
	_expect("Custom weather invalidates the menu plan", wet != base_plan and wet.weather == 2)
	custom.weather_detail = 3
	_expect("Invalid custom weather falls back to preset", WebShaderWarmup._plan_settings(custom, true) == base_plan)
	custom.weather_detail = 2
	custom.graphics_custom = false
	_expect("Disabled overrides are ignored", WebShaderWarmup._plan_settings(custom, true) == base_plan)
	var dry_plan := WebShaderWarmup._startup_plan(pc_codes, "low", true)
	var wet_plan := WebShaderWarmup._startup_plan(pc_codes, "low", true, wet.weather)
	WebShaderWarmup.reset()
	for entry in dry_plan:
		WebShaderWarmup._warmed_fp[entry.label] = WebTelemetry.code_fingerprint(entry.code)
	var upgrade := WebShaderWarmup._pending_programs(WebShaderWarmup._startup_plan(pc_codes, "medium", true))
	var upgrade_labels := upgrade.map(func(entry: Dictionary): return entry.label)
	_expect("Mobile upgrade adds vegetation shadows", upgrade_labels.has("veg_shadow_setup"))
	_expect("Mobile upgrade prepares decals without rebuilding the body", upgrade_labels.has("building_ground_decal")
		and not upgrade_labels.has("building_shadow") and not upgrade_labels.has("building_compound"))
	var added := WebShaderWarmup._pending_programs(wet_plan)
	_expect("Only the drawable weather overlay is added", added.size() == 1 and added[0].label == "weather_overlay")
	var curtains := preload("res://scripts/rendering/weather_cell_curtains.gd").new()
	var cache := preload("res://scripts/rendering/web_warmed_shaders.gd")
	var submitted := Shader.new()
	submitted.code = WebShaderWarmup.WEATHER_CURTAIN_PREFIX + preload("res://shaders/weather_cell_curtain.gdshader").code
	cache.remember("weather_cell_curtain", submitted)
	_expect("Curtains reuse the submitted program", curtains.load_materials(2, WebShaderWarmup.WEATHER_CURTAIN_PREFIX)
		and curtains.materials[0].shader == submitted and curtains.materials[1].shader == submitted
		and curtains.materials[0] != curtains.materials[1])
	WebShaderWarmup.reset()
	for tier in ["auto", "high", "medium", "low"]:
		var high: bool = tier == "high"
		var labels := []
		for item in WebShaderWarmup._startup_plan(pc_codes, tier, false):
			labels.append(item.label)
		_expect("%s defers procedural geology" % tier, labels.has("resource_impostor") and not labels.has("resource_impostor_geology"))
		_expect("%s warms only the selected land and water pair" % tier,
			labels.has("world_map_high") == high and labels.has("world_water_high") == high
			and labels.has("world_map") != high and labels.has("world_water_web") != high
			and not labels.has("veg_body") and not labels.has("veg_family")
			and labels.has("veg_body_high") == high and labels.has("veg_body_setup") != high)
	WebShaderWarmup.reset()
	for item in WebShaderWarmup._startup_plan(pc_codes, "auto", false):
		WebShaderWarmup._warmed_fp[item.label] = WebTelemetry.code_fingerprint(item.code)
	var same := WebShaderWarmup._startup_plan(pc_codes, "medium", false)
	_expect("Auto to identical medium preset adds no work", WebShaderWarmup._pending_programs(same).is_empty())
	var changed := WebShaderWarmup._pending_programs(WebShaderWarmup._startup_plan(pc_codes, "low", false))
	var extra := []
	for item in changed:
		extra.append(item.label)
	_expect("Switching down only prepares missing variants", extra == ["fog_of_war"]
		and not extra.has("building_compound") and not extra.has("veg_family"))
	WebShaderWarmup.reset()
	for label in ["world_map", "world_map_high", "world_water_web", "world_water_high"]:
		var surface := WebShaderWarmup._warmup_item(label)
		_expect("%s warms only the canvas rectangle" % label, surface is ColorRect and surface.size == Vector2.ONE)
		surface.free()
	for label in ["fog_of_war"]:
		var item := WebShaderWarmup._warmup_item(label)
		_expect("%s uses the mesh canvas variant" % label, item is MeshInstance2D and item.mesh != null)
		item.free()
	for label in ["building_compound", "veg_body_high", "resource_impostor_geology", "trade_vehicle"]:
		var item := WebShaderWarmup._warmup_item(label)
		_expect("%s uses the instanced canvas variant" % label, item is MultiMeshInstance2D
			and item.multimesh.instance_count == 1 and item.multimesh.use_custom_data)
		item.free()
	Engine.set_meta("pk_web_pc_high_boot", false)
	var mobile_codes := WebShaderWarmup._collect_codes()
	var mobile_labels := PackedStringArray()
	for entry in mobile_codes:
		mobile_labels.append(String(entry.get("label", "")))
	for label in ["trade_vehicle", "country_border", "map_post_composite", "data_overlay"]:
		var direct := pc_codes.filter(func(entry): return entry.label == label)
		var loaded := load("res://shaders/%s.gdshader" % label) as Shader
		_expect("%s warms the resource used by the scene" % label, direct.size() == 1
			and direct[0].get("shader") == loaded and direct[0].code == loaded.code)
	for path in [WorldLightingField.DIRECT_RADIANCE_SHADER_PATH, WorldLightingField.GATHER_SHADER_PATH,
			WorldLightingField.COMPOSITE_SHADER_PATH]:
		var label := String(path).get_file().get_basename()
		var pass_item := WebShaderWarmup._warmup_item(label)
		_expect("%s uses the offscreen rectangle variant" % label, pass_item is ColorRect)
		pass_item.free()
		var passes := pc_codes.filter(func(entry): return entry.label == label)
		var mobile_passes := mobile_codes.filter(func(entry): return entry.label == label)
		_expect("%s keeps its shader alive across warmup plans" % label,
			passes.size() == 1 and mobile_passes.size() == 1 and passes[0].get("shader") is Shader
			and passes[0].shader == mobile_passes[0].shader and passes[0].code == load(path).code
			and passes[0].shader == WorldLightingField.load_pass_shader(path, true))
	_expect("URL low/medium restriction omits high programs while keeping shared shaders",
		not mobile_labels.has("world_map_high")
		and not mobile_labels.has("world_water_high")
		and not mobile_labels.has("veg_body_high")
		and mobile_labels.has("world_map")
		and mobile_labels.has("world_water_web")
		and mobile_labels.has("building_shadow"))


func _check_layer_and_shadow_policies() -> void:
	var renderer := HexRenderer.new()
	var shrub := ShrubLayer.new()
	var cloud := CloudShadowField.new()
	var trade := TradeActivityLayer.new()
	var military := MilitaryArmyTokenLayer.new()

	Engine.set_meta(DCFeatureFlags.WEB_MOBILE_OVERRIDE_META, false)
	if not OS.has_feature("mobile"):
		_expect("PC-Web keeps all vegetation detail layers",
			not RendererDetailLayers._platform_limited_vegetation_render(renderer))
		_expect("PC-Web uses desktop vegetation scatter caps",
			not ShrubScatter._limited_platform_density_tier(shrub))
	cloud._visual_quality = 2
	cloud._mobile_tier = "MOBILE_QUALITY_LOW"
	_expect("PC-Web composite uses the shared authoring strength",
		is_equal_approx(cloud.get_strength(), float(MaterialSyncHub.get_param(
			&"cloud_shadow_composite", &"cloud_shadow_strength"))))
	_expect("PC-Web high uses the 256x128 native advection field",
		CloudShadowField.resolution_for_quality(2, DCFeatureFlags.is_limited_render_platform()) == Vector2i(256, 128))
	trade.set_quality(2)
	_expect("PC-Web high trade layer uses full desktop caps", not trade._low_quality())
	_expect("PC-Web disables building min shader cut", not BuildingVisualAssets.web_building_min_active())

	Engine.set_meta(DCFeatureFlags.WEB_MOBILE_OVERRIDE_META, true)
	_expect("Mobile-Web trims vegetation detail layers",
		RendererDetailLayers._platform_limited_vegetation_render(renderer))
	_expect("Mobile-Web uses mobile vegetation scatter caps",
		ShrubScatter._limited_platform_density_tier(shrub))
	_expect("Mobile-Web cloud shadow field resolution drops to 256x128",
		CloudShadowField.resolution_for_quality(2, DCFeatureFlags.is_limited_render_platform()) == Vector2i(256, 128))
	_expect("Mobile-Web trade layer uses low caps", trade._low_quality())

	military.free()
	trade.free()
	cloud.free()
	shrub.free()
	renderer.free()
	Engine.set_meta(DCFeatureFlags.WEB_MOBILE_OVERRIDE_META, false)


func _check_graphics_options_ui() -> void:
	var options := GraphicsOptionsScene.instantiate()
	root.add_child(options)
	Engine.set_meta(DCFeatureFlags.WEB_MOBILE_OVERRIDE_META, false)
	options.configure({})
	var preset := options.get_node_or_null("RenderQuality") as OptionButton
	var map_scale := options.get_node_or_null("MapRenderScale") as OptionButton
	var cloud := options.get_node_or_null("CloudShadow") as OptionButton
	_expect("graphics options expose custom preset and detail fields on all platforms",
		preset != null and preset.item_count == 5 and map_scale != null and cloud != null)
	if map_scale != null and cloud != null and not OS.has_feature("mobile"):
		_expect("PC-Web auto defaults to 100% map render scale and cloud shadow enabled",
			int(map_scale.get_selected_metadata()) == 100 and bool(cloud.get_selected_metadata()))

	Engine.set_meta(DCFeatureFlags.WEB_MOBILE_OVERRIDE_META, true)
	options.configure({})
	if map_scale != null and cloud != null:
		_expect("Mobile-Web auto defaults to 85% map render scale and cloud shadow disabled",
			int(map_scale.get_selected_metadata()) == 85 and not bool(cloud.get_selected_metadata()))
		options.configure({"render_quality": "high"})
		_expect("Mobile-Web high keeps 100% map render scale and cloud shadow disabled",
			int(map_scale.get_selected_metadata()) == 100 and not bool(cloud.get_selected_metadata()))
	options.free()
	Engine.set_meta(DCFeatureFlags.WEB_MOBILE_OVERRIDE_META, false)


func _check_web_hidpi_ui_scaling() -> void:
	var scaling := MobileUIScalingScript.new()
	root.add_child(scaling)
	var prev_size := DisplayServer.window_get_size()
	var prev_mode := root.content_scale_mode
	var prev_factor := root.content_scale_factor

	# Refuse invalid/negative web_dpr overrides by falling back cleanly.
	scaling.set_qa_override({"profile": "desktop", "web_dpr": -2.0})
	_expect("negative web_dpr override is refused and falls back to 1.0",
		is_equal_approx(scaling._resolve_web_dpr(), 1.0))

	# Refuse runaway web_dpr > 4.0 by clamping.
	scaling.set_qa_override({"profile": "desktop", "web_dpr": 9.0})
	_expect("excessive web_dpr override is clamped to 4.0",
		is_equal_approx(scaling._resolve_web_dpr(), 4.0))

	# Verify desktop CANVAS_ITEMS + EXPAND scaling against 1600x960 baseline without double-scaling web_dpr.
	var win := DisplayServer.window_get_size()
	if win.x <= 0 or win.y <= 0:
		win = Vector2i(1600, 960)
	var ref_size := Vector2i(960, 1600) if win.y > win.x else Vector2i(1600, 960)
	scaling.set_qa_override({"profile": "desktop", "web_dpr": 2.0})
	scaling.configure(100)
	var expected_base := maxf(minf(float(win.x) / float(ref_size.x), float(win.y) / float(ref_size.y)), 0.01)
	_expect("Desktop scaling uses CANVAS_ITEMS + EXPAND at 1600x960 baseline without double-scaling web_dpr",
		is_equal_approx(scaling.total_scale(), expected_base)
		and root.content_scale_mode == Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		and root.content_scale_aspect == Window.CONTENT_SCALE_ASPECT_EXPAND
		and root.content_scale_size == ref_size
		and is_equal_approx(root.content_scale_factor, 1.0))

	scaling.configure(125)
	_expect("Desktop user UI scale percent multiplies base_stretch cleanly",
		is_equal_approx(scaling.total_scale(), expected_base * 1.25)
		and is_equal_approx(root.content_scale_factor, 1.25))

	scaling.clear_qa_override()
	scaling.free()
	root.content_scale_mode = prev_mode
	root.content_scale_factor = prev_factor
	if prev_size.x > 0 and prev_size.y > 0 and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_size(prev_size)


func _check_export_preset_and_downgrade_contracts() -> void:
	# The panorama inputs and unassigned baked profile are authoring resources.
	# If any becomes a scene dependency, revisit the exclusions before shipping.
	var offline := [
		"assets/rendering/dual_day_night_equirect_art_aligned_v6.png",
		"assets/rendering/dual_day_night_equirect_uv_v4.png",
		"assets/rendering/dual_day_night_equirect_uv_v5.png",
		"assets/rendering/dual_day_night_panorama_uv_aligned_v3.png",
		"assets/rendering/dual_day_night_panorama_v1.png",
		"assets/rendering/dual_day_night_panorama_v2.png",
		"assets/rendering/world_lighting_profile_v2.tres",
	]
	var config := ConfigFile.new()
	_expect("Export configuration loads", config.load("res://export_presets.cfg") == OK)
	for platform in ["Web", "Android", "iOS"]:
		var excluded := PackedStringArray()
		for section in config.get_sections():
			if config.get_value(section, "platform", "") == platform:
				excluded = String(config.get_value(section, "exclude_filter", "")).replace(" ", "").split(",")
		for path in offline:
			_expect("%s excludes unused %s" % [platform, path], excluded.has(path))
	var pending := ["res://scenes/player_game.tscn", "res://scenes/main_menu.tscn"]
	var seen := {}
	while not pending.is_empty():
		var current := String(pending.pop_back())
		if seen.has(current):
			continue
		seen[current] = true
		for dep in ResourceLoader.get_dependencies(current):
			var file := dep.get_slice("::", dep.get_slice_count("::") - 1)
			if file.begins_with("uid://"):
				file = ResourceUID.get_id_path(ResourceUID.text_to_id(file))
			if file.begins_with("res://"):
				pending.append(file)
	_expect("Dependency walk reaches the map renderer", seen.has("res://scripts/rendering/hex_renderer.gd"))
	for path in offline:
		_expect("Player and menu do not reference %s" % path, not seen.has("res://" + path))
	var preset_text := FileAccess.get_file_as_string("res://export_presets.cfg")
	var web_idx := preset_text.find("name=\"Web\"")
	_expect("Web export preset exists", web_idx >= 0)
	if web_idx >= 0:
		var next_preset := preset_text.find("[preset.3]", web_idx)
		var web_block := preset_text.substr(web_idx,
			(next_preset - web_idx) if next_preset > web_idx else -1)
		_expect("Web preset ships 1024 prebaked terrain materials",
			not web_block.contains("assets/textures/loading_prebaked_v1/material_1024_*"))
		_expect("Web omits native mobile tiles after deferring LOW sampling",
			web_block.contains("assets/textures/loading_prebaked_v1/material_512_*.res"))
		_expect("Web preset configures adaptive PC-Web HiDPI (max 2.0) and bounded mobile HiDPI",
			web_block.contains("[pk-web-dpi-policy]")
			and web_block.contains("window.__pkIsMobileWeb")
			and web_block.contains("mobileDprCap") and web_block.contains("2.0"))

	var downgrade_py := FileAccess.get_file_as_string("res://../../tools/web_tex_downgrade.py")
	if downgrade_py.is_empty():
		var abs_py := ProjectSettings.globalize_path("res://").path_join("../../tools/web_tex_downgrade.py").simplify_path()
		downgrade_py = FileAccess.get_file_as_string(abs_py)
	_expect("Web export keeps terrain materials and uses the original vehicle mip 2",
		downgrade_py.contains("RES_STUB_TARGETS: list[str] = []")
		and downgrade_py.contains("RESOURCE_ART_SCALE = 0.25")
		and downgrade_py.contains("\"PK_WEB_RESOURCE_ART_SCALE\", RESOURCE_ART_SCALE")
		and downgrade_py.contains("\"PK_WEB_TRADE_VEHICLE_SCALE\", 0.25")
		and downgrade_py.contains("band.reduce(2).reduce(2)"))


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("[FAIL] %s" % label)
