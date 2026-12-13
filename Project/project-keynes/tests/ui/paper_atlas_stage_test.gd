extends SceneTree

## Six menu previews. Freeze shader time so before/after pixel hashes are comparable.

const Stage = preload("res://scripts/ui/components/paper_atlas_stage.gd")
var failures := 0
var additions := 0


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _run() -> void:
	var settings := root.get_node("GameSettings")
	var original: Dictionary = settings.values()
	var shader: Shader = Stage.ArtLayerShader
	var original_shader := shader.code
	shader.code = original_shader.replace("TIME", "1.234")
	var view := SubViewport.new()
	view.size = Vector2i(900, 400)
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var page := Control.new()
	page.hide()
	view.add_child(page)
	var stages: Array[PaperAtlasStage] = []
	node_added.connect(_count_pieces)
	for i in 6:
		var stage := Stage.new()
		stage.size = Vector2(300, 200)
		stage.position = Vector2((i % 3) * 300, floori(i / 3.0) * 200)
		page.add_child(stage)
		stage.set_layout_state({"num_continents": 2, "seed": 29})
		stage.set_layout_state({"num_continents": [1, 2, 3, 4, 6, 8][i], "seed": 73 + i})
		stages.append(stage)
	await process_frame
	node_added.disconnect(_count_pieces)
	var pieces := 0
	for stage in stages:
		pieces += stage._piece_entries.size()
	print("atlas added=", additions, " live=", pieces)
	_expect(pieces > 0 and additions == pieces, "one initial build per configured stage")
	_expect(stages.all(func(s): return not s.is_processing()), "hidden stages must be idle")
	page.show()
	await process_frame
	_expect(stages.all(func(s): return not s.is_processing()), "static stages must be idle")
	for amount in [0.25, 0.65, 1.0]:
		for stage in stages:
			stage.reveal = amount
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var image := view.get_texture().get_image()
			_expect(not image.is_invisible(), "visible map")
			var hash_ctx := HashingContext.new()
			hash_ctx.start(HashingContext.HASH_SHA256)
			hash_ctx.update(image.get_data())
			print("atlas pixels ", amount, " ", hash_ctx.finish().hex_encode())
	var fallback := Stage.new()
	fallback._layers.append(TextureRect.new())
	fallback.reveal = 0.10
	_expect(is_zero_approx(fallback._layers[0].modulate.a), "uncached fallback starts transparent")
	fallback._ready_layers = true
	fallback.reveal = 0.10
	_expect(is_equal_approx(fallback._layers[0].modulate.a, 0.70), "cached fallback follows reveal without polling")
	fallback._layers[0].free()
	fallback.free()
	var sample := stages[0]
	sample.size = Vector2(192, 100)
	_expect(sample._island_canvas.position.is_equal_approx(Vector2(20, 0)), "resize without polling")
	settings.settings_changed.emit(original.merged({"reduce_motion": false}, true))
	sample.interactive_parallax = true
	_expect(sample.is_processing(), "interactive stage uses parallax")
	page.hide()
	_expect(not sample.is_processing(), "hidden parallax stopped")
	page.show()
	_expect(sample.is_processing(), "parallax resumes")
	settings.settings_changed.emit(original.merged({"reduce_motion": true}, true))
	_expect(not sample.is_processing(), "reduced motion stops polling")
	_expect(sample._piece_entries[0].mat.get_shader_parameter("motion_scale") == 0.0, "motion uniform updated")
	settings.settings_changed.emit(original.merged({"reduce_motion": false}, true))
	_expect(sample.is_processing(), "motion re-enabled")
	sample.interactive_parallax = false
	_expect(not sample.is_processing(), "runtime parallax disable")
	settings.settings_changed.emit(original)
	shader.code = original_shader
	view.queue_free()
	print("atlas scheduling failures=", failures)
	quit(int(failures > 0))


func _count_pieces(node: Node) -> void:
	if node is TextureRect and node.get_parent().get_parent() is PaperAtlasStage:
		additions += 1
