extends SceneTree

## Capture a real new-game map, without modifying saved quality or player worlds.
func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1440, 900)
	var config := NewGameConfig.create_default()
	config.base.map_width = 40
	config.base.map_height = 28
	config.base.initial_seed = 20260727
	config.country.foreign_count = 0
	root.get_node("GameFlow").set("_pending_request", {"kind": "new_game", "config": config.to_dictionary()})
	var game := (load("res://scenes/player_game.tscn") as PackedScene).instantiate()
	game.visual_quality = 2
	root.add_child(game)
	var runtime: WorldRuntimeHost = game.get_node("RuntimeHost")
	await runtime.world_ready
	for i in 8:
		await process_frame
	game.get_node("WorldClock").pause(true)
	game.get_node("UI").visible = false
	game._player_controller.clear_selection()
	for child in game.get_node("MapViewport/WorldRoot").get_children():
		if child is CellHighlight or child is CellHighlightSet:
			child.hide()
	var renderer := runtime.get_renderer()
	renderer.set_visual_quality(2)
	renderer.set_day_night_enabled(false)
	var map := runtime.current_map()
	var home := int(runtime.call("_resolve_player_start_cell"))
	var city := OS.get_environment("PK_LIVING_CITY_QA") == "1"
	if city and not _city(renderer._building_visual_layer, map, home):
		push_error("Failed to build dense display snapshot")
		quit(1)
		return
	var camera := game.get_node("MapCamera") as MapCamera
	camera.restore_view_state(Vector2(map.cell_pos_x_arr[home], map.cell_pos_y_arr[home]) * renderer.hex_size, 6.0 if city else 5.5)
	for i in 100:
		await process_frame
	if city and renderer._border_layer != null:
		renderer._border_layer.hide() # Keep the country ribbon off the plaza in close-ups.
	var layer = renderer._living_world
	if layer == null or not layer.visible:
		push_error("No active ambient batch on production map")
		quit(1)
		return
	print("[living-map] instances=", layer._count, " anchors=", renderer._building_visual_layer.ambient_anchors.size(), " area=", layer._area, " camera=", camera.zoom)
	# Allow visual animation to run at real speed, keeping the simulated day paused.
	renderer.set_clock_running(true)
	var output := "res://tmp/living_city_qa" if city else "res://tmp/living_qa"
	var kinds := {}
	for i in layer._count:
		var kind := int(layer._data[i * 12 + 8])
		kinds[kind] = kinds.get(kind, 0) + 1
	print("[living-map] kinds=", kinds)
	if city and (not kinds.has(10) or not kinds.has(11)):
		push_error("Dense fixture missing walkers or market stalls")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	# Isolate the extra draw without stopping the other per-frame renderer work.
	var viewport: SubViewport = game.get_node("MapViewport")
	var rid := viewport.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var samples := [[], []]
	var mask: int = layer.visibility_layer
	for slot in [0, 1, 1, 0, 1, 0, 0, 1]:
		layer.visibility_layer = mask if slot else 0
		for i in 48:
			await RenderingServer.frame_post_draw
			if i >= 12:
				samples[slot].append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
		root.get_texture().get_image().save_png(output + ("/map.png" if slot else "/baseline.png"))
	for slot in 2:
		samples[slot].sort()
		print("[living-map] visible=", slot, " map viewport=", viewport.size,
			" GPU ms p50=", samples[slot][72], " p95=", samples[slot][136])
	layer.visibility_layer = mask
	var capture := OS.get_environment("PK_LIVING_CAPTURE_DIR")
	if not capture.is_empty():
		DirAccess.make_dir_recursive_absolute(capture)
		# Deterministic visual time for inspection only, excluded from the benchmark.
		renderer.set_clock_running(false)
		for frame in 100:
			layer._mat.set_shader_parameter("clock", frame / 15.0)
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(capture.path_join("%03d.png" % frame))
	renderer.set_visual_quality(1)
	await process_frame
	await process_frame
	var released := renderer._living_world == null and renderer._building_visual_layer.ambient_anchors.is_empty()
	print("[living-map] released=", released)
	quit(0 if released else 1)


# Feed only the presentation cache. No simulation commands or saved data.
func _city(layer: BuildingVisualLayer, map: MapData, home: int) -> bool:
	var types := PackedInt32Array()
	for family in [5, 8, 11, 14, 21]:
		var index := layer._type_to_family.find(family)
		if index >= 0:
			types.append(index)
	types.sort()
	var center := Vector2(map.cell_pos_x_arr[home], map.cell_pos_y_arr[home])
	var cells := PackedInt32Array()
	var offsets := PackedInt32Array([0])
	var indices := PackedInt32Array()
	var counts := PackedInt64Array()
	var slots := PackedInt32Array()
	var eras := PackedInt32Array()
	var tiers := PackedByteArray()
	var buckets := PackedByteArray()
	for i in map.cell_count():
		var pos := Vector2(map.cell_pos_x_arr[i], map.cell_pos_y_arr[i])
		if map.is_water_arr[i] or pos.distance_squared_to(center) > 25.0:
			continue
		cells.append(i)
		slots.append(0)
		eras.append(2 + i % 4)
		tiers.append(6 if i == home else 4 + i % 3)
		buckets.append(2)
		for index in types:
			indices.append(index)
			counts.append(12 + (i * 17 + index * 7) % 53)
		offsets.append(indices.size())
	var intel := BuildingVisualIntelCache.new()
	intel.configure(map.cell_count())
	var applied := intel.apply_snapshot({"cell_indices": cells, "country_slots": slots,
		"era_indices": eras, "type_offsets": offsets, "type_indices": indices, "counts": counts,
		"settlement_tiers": tiers, "living_levels": tiers, "rich_buckets": buckets, "poor_buckets": buckets})
	print("[living-map] dense cells=", cells.size(), " types=", types, " accepted=", applied.get("ok"))
	if not applied.get("ok", false) or cells.is_empty() or types.is_empty():
		return false
	layer.update_intel(intel, cells)
	return layer.wait_for_layout(5000)
