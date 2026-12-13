extends "res://tests/game/player_scene_handoff_probe.gd"

## Exercise the real player scene and settings signal, including a live upgrade.
func _run() -> void:
	Engine.set_meta(DCFeatureFlags.WEB_MOBILE_OVERRIDE_META, true)
	var settings := root.get_node("GameSettings")
	settings.update({"render_quality": "auto", "graphics_custom": false,
		"autosave_enabled": false, "ai_narrative_enabled": false}, false)
	var cfg := NewGameConfig.new()
	cfg.apply_land_layout(NewGameConfig.DEFAULT_LAND_LAYOUT)
	cfg.base.map_width = WIDTH
	cfg.base.map_height = HEIGHT
	cfg.base.initial_seed = SEED
	cfg.country.foreign_count = 3
	var state := await _start_player_scene(root.get_node("GameFlow"), cfg)
	if not state.ok:
		print(state)
		quit(1)
		return
	_host = _player_host()
	current_scene.get_node("WorldClock").pause(true)
	var renderer := _host.get_renderer()
	var world := _host.world_data()
	var lazy: bool = world.terrain_material_deferred and renderer.visual_quality == 0 \
		and not world.terrain_material_tex_bound \
		and world.terrain_material_tex == null and MapBaker._shared_terrain_material_tex_by_size.is_empty()
	print("LOW lazy=", lazy, " arrays=", MapBaker._shared_terrain_material_tex_by_size.keys())
	var ok := true
	for path in MapBaker._prebaked_images:
		ok = ok and not String(path).contains("/material_")
	var first: Texture2DArray
	var micro_layer := -1 if renderer._visual_tiles_active() else 4
	for tier in ["high", "low", "high"]:
		settings.update({"render_quality": tier}, false)
		await RenderingServer.frame_post_draw
		var sm: ShaderMaterial = renderer._shader_mat
		var bound := sm.get_shader_parameter("terrain_material_tex") as Texture2DArray
		if tier == "high":
			if first == null:
				first = bound
			ok = ok and renderer.visual_quality == 2 and not world.terrain_material_deferred \
				and world.terrain_material_tex_bound \
				and bound != null and bound == first and bound == world.terrain_material_tex \
				and bound.get_layers() == 5 and bound.has_mipmaps() \
				and sm.get_shader_parameter("terrain_material_tex_bound") == true \
				and sm.get_shader_parameter("terrain_material_micro_layer") == micro_layer
		else:
			ok = ok and renderer.visual_quality == 0
		print("TIER ", tier, " visual=", renderer.visual_quality, " texture=", bound,
			" micro=", sm.get_shader_parameter("terrain_material_micro_layer"))
	Engine.remove_meta(DCFeatureFlags.WEB_MOBILE_OVERRIDE_META)
	await _host.close_world()
	print("SWITCH_PASS=", ok)
	ok = ok and lazy
	print("LAZY_MATERIAL_PASS=", ok)
	quit(0 if ok else 1)
