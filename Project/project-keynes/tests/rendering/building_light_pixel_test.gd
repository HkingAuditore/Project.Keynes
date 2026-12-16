extends SceneTree

## Render both shader paths with identical lighting and frozen animation time.
## Supply --rendering-method gl_compatibility for the desktop Web approximation.
const KINDS := 14
const ERAS := 11
var failed := false

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("SKIP building pixel readback requires a GPU")
		quit()
		return
	for kind in ["building_compound", "building_ground_decal", "building_macro"]:
		var body := FileAccess.get_file_as_string("res://shaders/" + kind + ".gdshader")
		await _compare(kind, body, "#define PK_BUILDING_SHARED_ONLY\n" + body)
	print("pixel check ", "FAIL" if failed else "PASS")
	quit(int(failed))


func _compare(name_tag: String, original: String, code: String) -> void:
	var view := SubViewport.new()
	view.size = Vector2i(1400, 1100)
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	view.canvas_transform = Transform2D(0.0, Vector2(10, 10), 0.0, Vector2.ZERO)
	var item := MultiMeshInstance2D.new()
	view.add_child(item)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.use_colors = true
	batch.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	batch.mesh = quad
	batch.instance_count = KINDS * ERAS
	item.multimesh = batch
	for index in batch.instance_count:
		var kind := index % KINDS
		var era := floori(float(index) / KINDS)
		batch.set_instance_transform_2d(index, Transform2D(0.0, Vector2(4.5, 4.2), 0.0,
			Vector2(kind * 10 + 5, era * 10 + 5)))
		var scale := 32.0 if name_tag == "building_compound" else 16.0
		batch.set_instance_custom_data(index, Color(era * 6.0 / 65.0,
			fmod(index * 0.613, 1.0), 0, (kind + 0.5) / scale))
	var variants: Array[ShaderMaterial] = []
	for body: String in [original, code]:
		var mat := ShaderMaterial.new()
		mat.shader = Shader.new()
		mat.shader.code = body.replace("TIME", "1.234")
		mat.set_shader_parameter("world_size", Vector2(140, 110))
		if name_tag == "building_macro":
			# Match pointy-top hex spacing (sqrt(3)*5 x 1.5*5) to the 10x10 fixture grid.
			mat.set_shader_parameter("hex_size", 5.0)
		mat.set_shader_parameter("day_night_enabled", true)
		mat.set_shader_parameter("camera_zoom", 0.2 if name_tag == "building_macro" else 10.0)
		mat.set_shader_parameter("visual_quality", 2)
		mat.set_shader_parameter("world_lighting_tex_bound", true)
		mat.set_shader_parameter("terrain_horizon_tex_bound", true)
		var light := Image.create(8, 8, false, Image.FORMAT_RGBA8)
		for x in 8:
			for y in 8:
				light.set_pixel(x, y, Color(x / 9.0, y / 10.0, 0.17, (x + y) / 15.0))
		mat.set_shader_parameter("world_lighting_tex", ImageTexture.create_from_image(light))
		for key in ["enum_lut", "dyn_lut", "weather_lut", "map_index_atlas", "cell_index_high_atlas", "building_macro_lut", "terrain_horizon_tex"]:
			var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
			img.fill(Color.WHITE if key == "enum_lut" else Color(0.4, 0.2, 0, 1))
			mat.set_shader_parameter(key, ImageTexture.create_from_image(img))
		variants.append(mat)
	var rid := view.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var samples := [[], []]
	for params: Color in [Color(0.1, 0, 0), Color(0.32, 1, 0), Color(0.65, 0, 0), Color(0.92, 0, 0)]:
		for mat in variants:
			mat.set_shader_parameter("day_phase", params.r)
		for index in batch.instance_count:
			var color := Color(0.16, 0.28, (index % 16 + 0.5) / 16.0, 0.2)
			batch.set_instance_color(index, color if name_tag == "building_compound" else params)
		var reference := PackedByteArray()
		for slot in [0, 1, 1, 0]:
			item.material = variants[slot]
			for frame in 12:
				await RenderingServer.frame_post_draw
			var image := view.get_texture().get_image()
			if reference.is_empty():
				reference = image.get_data()
				for kind in KINDS:
					for era in ERAS:
						var tile := image.get_region(Rect2i(kind * 100, era * 100, 100, 100))
						_check(not tile.is_invisible(), "visible kind %d era %d" % [kind, era])
			_check(image.get_data() == reference, "pixel parity %s slot %d" % [params, slot])
			for frame in 30:
				await RenderingServer.frame_post_draw
				samples[slot].append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
	for slot in 2:
		samples[slot].sort()
		_check(samples[slot][0] > 0.0, "valid GPU timing samples")
		print(name_tag + " slot=%d gpu_ms n=240 median=%.4f p95=%.4f" % [slot, samples[slot][120], samples[slot][227]])
	view.queue_free()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)
