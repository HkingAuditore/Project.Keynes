extends SceneTree

const MapPostProcess := preload("res://scripts/rendering/map_post_process.gd")
const SIZE := Vector2i(320, 180)
const BACKGROUND := Color(0.12, 0.43, 0.68)

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not root.is_node_ready():
		await root.ready
	for quality in 3:
		_check(MapPostProcess.quality_for(quality, false, false) == quality,
			"desktop tier %d" % quality)
		for platform in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			var is_mobile := bool(platform.x)
			var expected := 0 if is_mobile else (1 if quality == 2 else 0)
			_check(MapPostProcess.quality_for(quality, is_mobile, bool(platform.y))
				== expected, "tier %d on platform %s" % [quality, platform])
	_check_scene_controls()
	if DisplayServer.get_name() != "headless":
		await _check_pixels()
		if "--benchmark" in OS.get_cmdline_user_args():
			await _benchmark_disabled_pass()
	print("map post process: %d failures" % _failures)
	quit(0 if _failures == 0 else 1)


func _check_scene_controls() -> void:
	var player := load("res://scenes/player_game.tscn").instantiate() as Node
	var viewport := player.get_node("MapViewport")
	var expected := {"bloom_strength": 0.10, "bloom_threshold": 0.86,
		"bloom_full_threshold": 0.99, "bloom_radius_scale": 1.0}
	for property in viewport.get_property_list():
		if expected.has(property.name) and property.usage & PROPERTY_USAGE_EDITOR:
			_check(is_equal_approx(viewport.get(property.name), expected[property.name]),
				"Inspector field %s has its original default" % property.name)
			expected.erase(property.name)
	_check(expected.is_empty(), "MapViewport exposes all four Bloom fields")
	player.free()


func _check_pixels() -> void:
	var target := _viewport(root)
	var source := _viewport(target)
	var paper := ColorRect.new()
	paper.size = Vector2(SIZE)
	paper.color = BACKGROUND
	source.add_child(paper)
	var light := ColorRect.new()
	light.size = Vector2(24, 24)
	light.position = Vector2(64, 64)
	light.color = Color.WHITE
	source.add_child(light)
	var output := TextureRect.new()
	output.texture = source.get_texture()
	output.size = Vector2(SIZE)
	target.add_child(output)
	var bloom := MapPostProcess.new()
	var baseline: Image = await _draw(target)
	light.hide()
	var without_highlight: Image = await _draw(target)
	light.show()
	var near := Vector2i(91, 76)
	var far := Vector2i(240, 76)
	_check(baseline.get_pixelv(near).b > 0.6, "baseline contains the blue map")
	bloom.prepare(source, 2)
	var authored := MaterialSyncHub.load_source_material(&"map_post_composite")
	_check(bloom._material.get_shader_parameter("strength") == authored.get_shader_parameter("strength"),
		"default viewport follows authored strength")
	MaterialSyncHub.sync_material_to_runtime(&"map_post_composite")
	_check(bloom._material.get_shader_parameter("wide") == true, "preset refresh preserves high quality taps")
	bloom._material.set_shader_parameter("strength", 0.0)
	bloom.prepare(source, 2)
	var disabled: Image = await _draw(target)
	_check(not bloom._quad.visible and disabled.get_data() == baseline.get_data(),
		"zero live strength removes the screen reader and preserves every pixel")
	bloom._material.set_shader_parameter("strength", authored.get_shader_parameter("strength"))
	for quality in [1, 2]:
		bloom.prepare(source, quality)
		var result: Image = await _draw(target)
		_check(result.get_pixelv(far) == baseline.get_pixelv(far), "distant color is identical")
		_check(result.get_pixelv(near).r > baseline.get_pixelv(near).r, "highlight creates a halo")
		_check(result.get_pixel(74, 74) == baseline.get_pixel(74, 74), "white source stays white")
		light.hide()
		bloom.prepare(source, quality)
		result = await _draw(target)
		_check(result.get_data() == without_highlight.get_data(),
			"removing the highlight restores every pixel on the same frame")
		light.show()
		bloom.stop()
		result = await _draw(target)
		_check(result.get_data() == baseline.get_data(), "disabling restores every pixel")
	light.color = Color(0.9, 0.9, 0.9)
	var dim_baseline: Image = await _draw(target)
	bloom.set_parameters(0.3, Vector2(0.80, 0.85), 1.5)
	bloom.prepare(source, 1)
	var tuned: Image = await _draw(target)
	_check(tuned.get_pixelv(near).r > dim_baseline.get_pixelv(near).r,
		"live settings affect passes that were already created")
	_check(is_equal_approx(bloom._material.get_shader_parameter("radius_scale"), 1.5),
		"radius reaches the shader on an existing pass")
	bloom.set_parameters(0.3, Vector2(0.95, 0.80), 1.0)
	bloom.prepare(source, 1)
	var rejected: Image = await _draw(target)
	_check(rejected.get_data() == dim_baseline.get_data(), "reversed thresholds retain a valid ramp")
	bloom.stop()
	light.color = Color.WHITE
	bloom.set_parameters(0.3, Vector2(0.80, 0.85), 1.0)
	for z in [5, 6, 7, 10, 12, 13]:
		light.z_index = z
		var overlay_baseline: Image = await _draw(target)
		bloom.prepare(source, 2)
		var overlay_with_bloom: Image = await _draw(target)
		_check(overlay_with_bloom.get_data() == overlay_baseline.get_data(),
			"bright map overlay at z=%d leaves all pixels unchanged" % z)
		bloom.stop()
	light.z_index = 0
	var fog := ColorRect.new()
	fog.z_index = 12
	fog.color = Color.BLACK
	fog.position = Vector2(89, 70)
	fog.size = Vector2(12, 12)
	source.add_child(fog)
	bloom.prepare(source, 2)
	var covered: Image = await _draw(target)
	_check(covered.get_pixelv(near) == Color.BLACK, "opaque fog covers the terrain halo")
	_check(covered.get_pixel(91, 84).r > baseline.get_pixel(91, 84).r,
		"the same terrain halo remains visible just outside the fog")
	fog.hide()
	var resized := Vector2i(400, 240)
	target.size = resized
	source.size = resized
	source.size_2d_override = resized / 2
	source.size_2d_override_stretch = true
	source.canvas_transform = Transform2D(0.0, Vector2(1.25, 1.25), 0.0, Vector2(-32, -25))
	output.size = Vector2(resized)
	light.position = Vector2(147, 64)
	var moved_near := Vector2i(367, 140)
	bloom.stop()
	var moved_baseline: Image = await _draw(target)
	bloom.prepare(source, 2)
	var moved: Image = await _draw(target)
	_check(moved.get_pixelv(moved_near).r > moved_baseline.get_pixelv(moved_near).r,
		"viewport resize and camera movement preserve the same-frame halo")
	target.queue_free()
	await process_frame


func _draw(target: SubViewport) -> Image:
	await RenderingServer.frame_post_draw
	return target.get_texture().get_image()


func _viewport(parent: Node) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = SIZE
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	parent.add_child(viewport)
	return viewport


func _check(ok: bool, message: String) -> void:
	print("[map-post-process] ", "PASS " if ok else "FAIL ", message)
	if not ok:
		_failures += 1


func _benchmark_disabled_pass() -> void:
	var source := _viewport(root)
	source.size = Vector2i(1920, 1080)
	var paper := ColorRect.new()
	paper.size = Vector2(source.size)
	paper.color = BACKGROUND
	source.add_child(paper)
	var light := ColorRect.new()
	light.size = Vector2(240, 240)
	light.position = Vector2(640, 640)
	source.add_child(light)
	var bloom := MapPostProcess.new()
	bloom.prepare(source, 2)
	bloom._material.set_shader_parameter("strength", 0.0)
	var rid := source.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var samples := {"before": [], "after": []}
	var reference := PackedByteArray()
	for label in ["before", "after", "after", "before"]:
		bloom.prepare(source, 2)
		if label == "before":
			bloom._quad.show() # Reproduce the old zero-strength screen copy.
		for frame in 20:
			await RenderingServer.frame_post_draw
		var pixels := source.get_texture().get_image().get_data()
		if reference.is_empty():
			reference = pixels
		_check(reference == pixels, "1080p zero-strength %s pixel parity" % label)
		for frame in 90:
			await RenderingServer.frame_post_draw
			samples[label].append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
	for label in samples:
		var times: Array = samples[label]
		times.sort()
		print("Bloom 1080p %s GPU p50=%.4f p95=%.4f ms n=%d" % [
			label, times[times.size() / 2], times[int(times.size() * 0.95)], times.size()])
	source.queue_free()
	await process_frame
