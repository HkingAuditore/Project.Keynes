extends SceneTree
## Compare the same isolated stage and driver in two exports. No readback in timed frames.
const SCENE := preload("res://scenes/ui/family/family_founding_dialog.tscn")
const RUNS := 5

func _initialize() -> void:
	call_deferred("run")

func offer() -> Dictionary:
	var facade := EconomyFacade.new()
	facade._building_display_names = {"gathering_ground":"采集营地"}
	facade._profession_display_names = {"forager":"采集者"}
	facade._load_family_effect_displays()
	var cards := []
	for i in 3:
		var key: String = ["expansionism", "trade_sparks_industry", "valley_farm"][i]
		var card := {"surname":["孟", "王", "邓"][i], "stable_id":1181 + i * 7169,
			"building_type_id":"gathering_ground", "owner_profession_id":"forager", "founders":50,
			"effect_key":key, "effect_keys":PackedStringArray([key]),
			"trait_keys":PackedStringArray(["c003_vegetarian"]), "trait_strength_q16":PackedInt32Array([18000])}
		facade._decorate_family_founding_card(card, "洛阳")
		cards.append(card)
	return {"offer_id":1, "generation":1, "cell":3, "settlement_name":"洛阳", "candidates":cards}

func stats(values: Array[float]) -> Dictionary:
	values.sort()
	if values.is_empty(): return {"n":0}
	return {"n":values.size(), "median_ms":values[values.size() >> 1], "p95_ms":values[ceili(values.size() * 0.95) - 1]}

func run() -> void:
	if DisplayServer.get_name() == "headless" or UIAnimation.reduced_motion():
		push_error("Needs a real display and animations enabled")
		quit(1)
		return
	await process_frame
	root.get_node("GameSettings/MobileUIScaling").call("configure", 100)
	root.size = Vector2i(1920, 1080)
	await process_frame
	var stage := Control.new()
	stage.theme = load("res://assets/themes/player_session_theme.tres")
	root.add_child(stage)
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var rect := root.get_visible_rect()
	var dialog := SCENE.instantiate() as FamilyFoundingDialog
	stage.add_child(dialog)
	dialog.set_safe_area(rect.grow(-12))
	var sample := offer()
	var rid := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var intervals: Array[float] = []
	var gpu: Array[float] = []
	var cpu: Array[float] = []
	for cycle in RUNS + 1:
		sample.offer_id = cycle + 1
		var start := Time.get_ticks_usec()
		var last := start
		dialog.present_offer(sample)
		while last - start < 1450000:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			if cycle > 0:
				intervals.append((now - last) / 1000.0)
				gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
				cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(rid))
			last = now
		dialog.close_offer()
		while dialog.visible: await process_frame
	RenderingServer.viewport_set_measure_render_time(rid, false)
	var result := {"size":str(rect.size), "device":RenderingServer.get_video_adapter_name(), "runs":RUNS,
		"wall":stats(intervals), "gpu":stats(gpu), "cpu":stats(cpu)}
	print("FAMILY_REVEAL_PERF=", JSON.stringify(result))
	stage.queue_free()
	await process_frame
	quit(int(result.gpu.get("median_ms", 0) <= 0))
