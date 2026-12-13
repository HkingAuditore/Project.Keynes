extends SceneTree

## Render both shader paths with identical lighting and frozen animation time.
## Supply --rendering-method gl_compatibility for the desktop Web approximation.
const Programs = preload("res://scripts/rendering/web_warmed_shaders.gd")
const Variants = preload("res://scripts/rendering/renderer_shader_variants.gd")
var failed := false

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("SKIP map light pixel readback requires a GPU")
		quit()
		return
	var body := FileAccess.get_file_as_string("res://shaders/world_map.gdshader")
	# Keep the real includes and isolate the lighting path from animated map data.
	body = body.left(body.find("void fragment()")) + """void fragment() {
		LightingContext lc = make_lighting_context(0.04, UV, UV.y * 2.0 - 1.0);
		SurfaceParams s = make_surface_params(vec3(UV, 0.55), vec3(0.1, UV.x, 1.0), 0.7, 0.1, 0.9);
		COLOR = vec4(evaluate_brdf(s, lc, 0.9, 0.1) * 0.4, lc.direct_shadow);
	}"""
	for water in [false, true]:
		var full := Variants.web_high_program_prefix(water, Variants.CELL_FIELD_DEFINE, true) + body
		await _compare("water" if water else "land", full, Programs.map_lighting_code(full, true))
	print("pixel check ", "FAIL" if failed else "PASS")
	quit(int(failed))


func _compare(name_tag: String, original: String, code: String) -> void:
	var view := SubViewport.new()
	view.size = Vector2i(1600, 900)
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var item := ColorRect.new()
	item.size = view.size
	view.add_child(item)
	var variants: Array[ShaderMaterial] = []
	for body: String in [original, code]:
		var mat := ShaderMaterial.new()
		mat.shader = Shader.new()
		mat.shader.code = body.replace("TIME", "1.234")
		mat.set_shader_parameter("world_size", Vector2(140, 110))
		mat.set_shader_parameter("day_night_enabled", true)
		mat.set_shader_parameter("world_lighting_tex_bound", true)
		mat.set_shader_parameter("terrain_horizon_tex_bound", true)
		var light := Image.create(8, 8, false, Image.FORMAT_RGBA8)
		for x in 8:
			for y in 8:
				light.set_pixel(x, y, Color(x / 9.0, y / 10.0, 0.17, (x + y) / 15.0))
		mat.set_shader_parameter("world_lighting_tex", ImageTexture.create_from_image(light))
		variants.append(mat)
	var rid := view.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var samples := [[], []]
	for params: Color in [Color(0.1, 0, 0), Color(0.32, 1, 0), Color(0.65, 0, 0), Color(0.92, 0, 0)]:
		for mat in variants:
			mat.set_shader_parameter("day_phase", params.r)
		var reference := PackedByteArray()
		for slot in [0, 1, 1, 0]:
			item.material = variants[slot]
			for frame in 12:
				await RenderingServer.frame_post_draw
			var image := view.get_texture().get_image()
			if reference.is_empty():
				reference = image.get_data()
				_check(not image.is_invisible() and image.get_pixel(200, 200) != image.get_pixel(900, 600), "gradient missing")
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
