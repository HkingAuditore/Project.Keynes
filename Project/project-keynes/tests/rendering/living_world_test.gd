extends SceneTree

const Living = preload("res://scripts/rendering/ambient/living_world.gd")
var failures := 0


class LightingProbe extends RefCounted:
	var texture: Texture2D

	func is_lighting_ready() -> bool:
		return texture != null

	func get_lighting_texture() -> Texture2D:
		return texture

	func get_radiance_scale() -> float:
		return 2.0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	_check(not Living.enabled(0) and not Living.enabled(1) and not Living.enabled(3), "quality gate")
	var world := WorldData.new()
	var dims := Vector2i(64, 40)
	world.cell_table_dims = dims
	world.cell_table_layers = 3
	world.world_bounds = Rect2(0, 0, 4096, 2048)
	world.cell_table_tex = Texture2DArray.new()
	var state := Image.create(dims.x, dims.y, false, Image.FORMAT_RGBA8)
	var aux := Image.create(dims.x, dims.y, false, Image.FORMAT_RGBA8)
	state.fill(Color.TRANSPARENT)
	aux.fill(Color(0, 0.2, 1, 0))
	_check(world.cell_table_tex.create_from_images([state, state, aux]) == OK, "cell table")
	var view := SubViewport.new()
	view.size = Vector2i(1920, 1080)
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var layer := Living.new()
	view.add_child(layer)
	var anchors := PackedVector4Array()
	for i in 45:
		anchors.append(Vector4(120 + i % 9 * 200, 120 + floori(i / 9.0) * 192, i, [0, 8, 10.25, 11, 14][i % 5]))
	var host := {"_world": world, "_camera_world_rect": Rect2(0, 0, 1920, 1080),
		"hex_size": 80.0, "terrain_surface_debug_view": 0,
		"_clock_running": true, "_fog_enabled": true, "_world_lighting_field": null,
		"_tod_ambient_color": Color.WHITE, "_tod_sun_color": Color.WHITE,
		"_runtime_state": {"detail_wind_dir": Vector2.RIGHT},
		"_building_visual_layer": {"ambient_revision": 1, "ambient_anchors": {1: anchors}, "ambient_bounds": {}}}
	layer.sync(host, 0.01, 80.0)
	_check(not layer.visible, "missing table must fail closed")
	world.cell_table_bound = true
	layer.sync(host, 0.01, 80.0)
	_check(layer.visible and layer._count >= 99 and layer._count <= layer._capacity, "instance budget")
	var initial := layer.uploads
	var start := Time.get_ticks_usec()
	for i in 1000:
		layer.sync(host, 0.016, 80.0)
	print("[living] stationary CPU us/frame=", (Time.get_ticks_usec() - start) / 1000.0, " sprites=", layer._count)
	_check(layer.uploads == initial, "idle frames must not rebuild")
	_check_paused_lighting(layer, host)
	if DisplayServer.get_name() != "headless":
		await _pixel_test(view, layer, host, aux)
	var timings := []
	for i in 200:
		host._camera_world_rect.position.x = i * 200.0
		start = Time.get_ticks_usec()
		layer.sync(host, 0.016, 80.0)
		timings.append(Time.get_ticks_usec() - start)
	timings.sort()
	print("[living] moving CPU us/frame p50=", timings[100], " p95=", timings[190])
	host._camera_world_rect = Rect2(0, 0, 1920, 1080)
	layer.sync(host, 0.016, 28.0)
	_check(layer.visible and layer._count > 0, "mid-range flocks must stay visible")
	for i in layer._count:
		_check(layer._data[i * 12 + 8] == 1, "mid-range zoom should only emit flocks")
	layer.sync(host, 0.016, 20.0)
	_check(not layer.visible, "distant view")
	host._camera_world_rect = Rect2(-20000, -20000, 80000, 80000)
	host._building_visual_layer.ambient_anchors = {1: anchors, 2: anchors, 3: anchors, 4: anchors}
	layer.sync(host, 0.016, 80.0)
	_check(layer._count <= layer._capacity, "stress cap")
	_check_wrapped_quay(layer, host)
	_stress_chunks(layer, host)
	_check_flock_stability(layer, dims)
	view.free()
	print("[living] failures=", failures)
	quit(int(failures > 0))


func _pixel_test(view: SubViewport, layer, host: Dictionary, aux: Image) -> void:
	var rid := view.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	for active in [false, true]:
		layer.visible = active
		var samples := []
		for frame in 48:
			if active:
				layer.sync(host, 0.016, 80.0)
			await RenderingServer.frame_post_draw
			if frame >= 16:
				samples.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
		samples.sort()
		print("[living] active=", active, " GPU ms p50=", samples[16], " p95=", samples[30])
	var image := view.get_texture().get_image()
	_check(image.get_used_rect().has_area(), "visible sprites produced no pixels")
	var pixels := image.get_data()
	for i in 12:
		layer.sync(host, 0.09, 80.0)
	await RenderingServer.frame_post_draw
	_check(view.get_texture().get_image().get_data() != pixels, "sprite animation frozen")
	aux.fill(Color(0, 0.2, 0, 0))
	host._world.cell_table_tex.update_layer(aux, 2)
	await RenderingServer.frame_post_draw
	_check(not view.get_texture().get_image().get_used_rect().has_area(), "fog must mask existing sprites without rebuild")

	# Isolate a single boat to reject dry land, deep sea, ice and the wrong fog cell.
	layer._count = 0
	layer._put(Vector2(200, 200), 3, 0.21, 0, 67)
	layer.multimesh.buffer = layer._data
	layer.multimesh.visible_instance_count = 1
	for probe in [Vector3(0.2, 0, 1), Vector3(0, 0, 0), Vector3(0.9, 0, 0), Vector3(0.2, 1, 0)]:
		var ice := Image.create(aux.get_width(), aux.get_height(), false, Image.FORMAT_RGBA8)
		ice.fill(Color(0, 0, 0, probe.y))
		aux.set_pixel(3, 1, Color(0, probe.x, 1, 0))
		host._world.cell_table_tex.update_layer(ice, 1)
		host._world.cell_table_tex.update_layer(aux, 2)
		await RenderingServer.frame_post_draw
		var present := view.get_texture().get_image().get_used_rect().has_area()
		_check(present == (probe.z == 1.0), "boat depth/ice gate: %s" % probe)

	# The water is visible, but the adjacent fishing settlement is not.
	ice_clear(host, aux)
	layer._count = 0
	layer._put(Vector2(200, 200), 3, 0.21, 67, 67)
	layer._put(Vector2(200, 200), 4, 0.21, 67, 67)
	layer.multimesh.buffer = layer._data
	layer.multimesh.visible_instance_count = 2
	await RenderingServer.frame_post_draw
	_check(not view.get_texture().get_image().get_used_rect().has_area(), "hidden fishery leaked boat or wake")
	aux.set_pixel(2, 1, Color(0, 0, 1, 0))
	host._world.cell_table_tex.update_layer(aux, 2)
	await RenderingServer.frame_post_draw
	_check(view.get_texture().get_image().get_used_rect().has_area(), "visible fishery needs a boat")

	# One north-south street. Test actual UVs and movement, not just shader uniforms.
	layer._count = 0
	layer._put(Vector2(200, 200), 10, 0.12, 0.25, 67)
	layer.multimesh.buffer = layer._data
	layer.multimesh.visible_instance_count = 1
	var centers := PackedVector2Array()
	for t in [0.0, 4.0]:
		layer._mat.set_shader_parameter("clock", t)
		await RenderingServer.frame_post_draw
		var rect := view.get_texture().get_image().get_used_rect()
		_check(rect.has_area(), "walker vanished")
		centers.append(rect.get_center())
	var travel := centers[1] - centers[0]
	_check(absf(travel.x) <= 1 and travel.y >= 6, "walker left street: %s" % travel)

	# Wide-ranging flock must roam well beyond a single hex (> 1.5 * radius)
	# and respect fog at the bird's live hex rather than only its spawn anchor.
	aux.fill(Color(0, 0.2, 1, 0))
	host._world.cell_table_tex.update_layer(aux, 2)
	var anchor := Vector2(6.5 * Living.STEP.x * 80.0, 5.0 * Living.STEP.y * 80.0)
	layer._count = 0
	layer._put(anchor, 1, 0.37, 0, 5 * 64 + 6)
	layer.multimesh.buffer = layer._data
	layer.multimesh.visible_instance_count = 1
	var max_dist := 0.0
	var max_t := 0.0
	var live_pos := Vector2.ZERO
	for t in [0.0, 4.0, 8.0, 12.0, 16.0]:
		layer._mat.set_shader_parameter("clock", t)
		await RenderingServer.frame_post_draw
		var rect := view.get_texture().get_image().get_used_rect()
		_check(rect.has_area(), "roaming bird vanished in clear view")
		var d := rect.get_center().distance_to(anchor)
		if d > max_dist:
			max_dist = d
			max_t = t
			live_pos = rect.get_center()
	_check(max_dist > 140.0, "flock stayed inside one hex: max_dist=%.1f" % max_dist)
	var live_row := roundi(live_pos.y / (Living.STEP.y * 80.0))
	var live_col := roundi(live_pos.x / (Living.STEP.x * 80.0) - 0.5 * (live_row & 1))
	aux.set_pixel(live_col, live_row, Color(0, 0.2, 0, 0))
	host._world.cell_table_tex.update_layer(aux, 2)
	layer._mat.set_shader_parameter("clock", max_t)
	await RenderingServer.frame_post_draw
	_check(not view.get_texture().get_image().get_used_rect().has_area(), "roaming bird leaked into fogged cell")

	layer.sync(host, 0.016, 50.0)
	for i in layer._count:
		_check(layer._data[i * 12 + 8] < 10, "street detail retained at medium zoom")


func ice_clear(host: Dictionary, aux: Image) -> void:
	var state := Image.create(aux.get_width(), aux.get_height(), false, Image.FORMAT_RGBA8)
	state.fill(Color.TRANSPARENT)
	host._world.cell_table_tex.update_layer(state, 1)


func _stress_chunks(layer, host: Dictionary) -> void:
	# Distant prefetched settlements must not turn a pan into a scan of every roof.
	var buildings: Dictionary = host._building_visual_layer
	buildings.ambient_anchors.clear()
	for chunk in 128:
		var points := PackedVector4Array()
		var origin := Vector2((chunk % 16) * 600.0, 20000.0 + (chunk >> 4) * 600.0)
		for i in 40:
			var pos := origin + Vector2(i * 9, i * 6)
			points.append(Vector4(pos.x, pos.y, i, 0))
		buildings.ambient_anchors[chunk] = points
		buildings.ambient_bounds[chunk] = Rect2(origin, Vector2(360, 240))
	buildings.ambient_revision += 1
	var timings := []
	for i in 100:
		host._camera_world_rect = Rect2(i * 220, 0, 1920, 1080)
		var start := Time.get_ticks_usec()
		layer.sync(host, 0.016, 80.0)
		timings.append(Time.get_ticks_usec() - start)
	timings.sort()
	print("[living] pan 128 resident chunks us/frame p50=", timings[50], " p95=", timings[95])


func _check_wrapped_quay(layer, host: Dictionary) -> void:
	var period := 64 * sqrt(3.0) * 80.0
	var anchor := Vector4(40.0 * sqrt(3.0), 120, 127, 9)
	var points := PackedVector4Array([anchor, anchor])
	var box := Rect2(Vector2(anchor.x, anchor.y), Vector2.ZERO)
	layer._area = Rect2(period, 0, 300, 300)
	layer._rebuild({1: points}, {1: box}, host._world.cell_table_dims, period)
	_check(layer._quay_waters == PackedInt32Array([64]), "seam quay must survive culling exactly once")
	_check(is_equal_approx(layer._data[3], period + anchor.x) and layer._data[10] == 128.0 \
		and layer._data[11] == 64.0, "quay and water retain independent fog offsets")


func _flocks(layer) -> Dictionary:
	var result := {}
	for i in layer._count:
		if layer._data[i * 12 + 8] == 1:
			result[int(layer._data[i * 12 + 11])] = layer._data[i * 12 + 9]
	return result


func _check_flock_stability(layer, dims: Vector2i) -> void:
	# A settlement streaming in under an otherwise fixed camera may exhaust
	# the tail of the budget, but must not reseed the entire flock lattice.
	layer._capacity = 144
	layer._area = Rect2(0, 0, 2250, 1460)
	layer._rebuild({}, {}, dims, 0.0)
	var original := _flocks(layer)
	var homes := PackedVector4Array()
	for i in 16:
		homes.append(Vector4(60 + i * 120, 130, i, 0))
	layer._rebuild({0: homes}, {}, dims, 0.0)
	var after := _flocks(layer)
	_check(not after.is_empty() and layer._count <= 144, "no room left for flocks")
	for cell in after:
		_check(original.get(cell) == after[cell], "streaming replaced flock at %d" % cell)


func _check_paused_lighting(layer: Living, host: Dictionary) -> void:
	var initial := layer.uploads
	var clock := layer._clock
	host._clock_running = false
	var start := Time.get_ticks_usec()
	for i in 1000:
		layer.sync(host, 0.016, 80.0)
	print("[living] paused CPU us/frame=", (Time.get_ticks_usec() - start) / 1000.0)
	var probe := LightingProbe.new()
	probe.texture = layer.texture
	host._world_lighting_field = probe
	host._runtime_state.detail_wind_dir = Vector2.DOWN
	host._fog_enabled = false
	layer.sync(host, 0.016, 80.0)
	var mat := layer._mat
	_check(mat.get_shader_parameter("world_lighting_tex") == probe.texture and
		mat.get_shader_parameter("world_lighting_tex_bound") == true, "paused lighting field not bound")
	_check(mat.get_shader_parameter("wind") == Vector2.DOWN and mat.get_shader_parameter("fog") == false,
		"paused fog/wind change not propagated")
	probe.texture = null
	host._tod_ambient_color = Color.BLACK
	host._tod_sun_color = Color.BLACK
	layer.sync(host, 0.016, 80.0)
	_check(mat.get_shader_parameter("world_lighting_tex_bound") == false and
		mat.get_shader_parameter("fallback_light") == Vector3.ZERO, "stale field after sunset")
	host._world_lighting_field = null
	host._runtime_state.detail_wind_dir = Vector2.RIGHT
	host._fog_enabled = true
	host._tod_ambient_color = Color.WHITE
	host._tod_sun_color = Color.WHITE
	layer.sync(host, 0.016, 80.0)
	_check(mat.get_shader_parameter("fog") == true and mat.get_shader_parameter("wind") == Vector2.RIGHT and
		mat.get_shader_parameter("fallback_light") == Vector3.ONE * 1.15, "morning light or fog not restored")
	_check(layer._clock == clock and layer.uploads == initial, "paused state advanced or re-uploaded")
	host._clock_running = true
