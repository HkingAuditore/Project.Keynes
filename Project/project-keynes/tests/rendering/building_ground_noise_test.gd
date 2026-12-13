extends SceneTree

## Compare mobile and full decals with -- --baseline=<saved shader> or
## -- --baseline-form=<saved building_form include>. Freeze water and fire.
const SOURCE := "res://shaders/building_ground_decal.gdshader"
const FORM := "res://shaders/include/building_form.gdshaderinc"
const KINDS := 14
const ERAS := 11
var failed := false
const EARTH_CALL := "bf_fbm(q * 2.0)"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var code := FileAccess.get_file_as_string(SOURCE)
	_check(code.get_slice("#define earth_grain", 0).count(EARTH_CALL) == 1 and code.count("* earth_grain") == 3,
		"plaza, garden and stone ring share one earth grain evaluation")
	var native := Shader.new()
	native.code = code
	_check(not native.get_shader_uniform_list().is_empty(), "native ground decal shader compiles")
	var web := Shader.new()
	web.code = "#define PK_WEB_BUILDING_MIN\n" + code
	_check(not web.get_shader_uniform_list().is_empty(), "Web ground decal shader compiles")
	for arg in OS.get_cmdline_user_args():
		var original: String
		if arg.begins_with("--baseline-form="):
			var form := FileAccess.get_file_as_string(arg.trim_prefix("--baseline-form="))
			if form.is_empty() or form == FileAccess.get_file_as_string(FORM) or not form.contains("#define BUILDING_FORM_INC"):
				_check(false, "comparison requires a distinct building_form include")
				continue
			original = code.replace('#include "%s"' % FORM, form)
		elif arg.begins_with("--baseline="):
			original = FileAccess.get_file_as_string(arg.trim_prefix("--baseline="))
		else:
			continue
		if original.is_empty() or original == code or DisplayServer.get_name() == "headless":
			_check(false, "comparison requires distinct shader sources and a GPU")
			continue
		await _compare(original, code, "#define PK_WEB_BUILDING_MIN\n")
		await _compare(original, code, "")
	print("building ground noise: ", "FAIL" if failed else "PASS")
	quit(int(failed))

func _compare(original: String, code: String, prefix: String) -> void:
	print("ground mode=", "full" if prefix.is_empty() else "mobile")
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
		batch.set_instance_custom_data(index, Color(era * 6.0 / 65.0, fmod(index * 0.613, 1.0), 0, (kind + 0.5) / 16.0))
	var variants: Array[ShaderMaterial] = []
	for body: String in [original, code]:
		var mat := ShaderMaterial.new()
		mat.shader = Shader.new()
		mat.shader.code = prefix + body.replace("TIME", "1.234")
		mat.set_shader_parameter("world_size", Vector2(140, 110))
		mat.set_shader_parameter("day_night_enabled", false)
		mat.set_shader_parameter("camera_zoom", 10.0)
		for key in ["enum_lut", "dyn_lut", "weather_lut"]:
			var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
			img.fill(Color.WHITE if key == "enum_lut" else Color(0.4, 0.2, 0, 1))
			mat.set_shader_parameter(key, ImageTexture.create_from_image(img))
		variants.append(mat)
	var rid := view.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var samples := [[], []]
	for params: Color in [Color(0.1, 0, 0), Color(0.32, 1, 0), Color(0.65, 0, 0), Color(0.92, 0, 0)]:
		for index in batch.instance_count:
			batch.set_instance_color(index, params)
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
		print("ground slot=%d gpu_ms n=240 median=%.4f p95=%.4f" % [slot, samples[slot][120], samples[slot][227]])
	view.queue_free()

func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)
