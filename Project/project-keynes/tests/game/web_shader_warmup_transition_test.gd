extends SceneTree

## Exercise the Web batch on desktop CI, keeping the real draw signals, shader
## list and GameFlow scene replacement. Only the platform predicate changes.
func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var source := FileAccess.get_file_as_string("res://scripts/rendering/web_shader_warmup.gd")
	var warmup := GDScript.new()
	warmup.source_code = source.replace("class_name WebShaderWarmup", "").replace('OS.has_feature("web")', "true")
	if warmup.reload() != OK:
		quit(1)
		return
	var boot := root.get_node_or_null("OtaBootstrap")
	if boot != null and not boot.services_mounted:
		await boot.services_ready
	var flow := root.get_node("GameFlow")
	var menu := Node.new()
	root.add_child(menu)
	current_scene = menu
	if DisplayServer.get_name() == "headless":
		# The dummy renderer does not schedule any draws by itself.
		process_frame.connect(func(): RenderingServer.force_draw(false))
	warmup.begin(menu)
	# A real Compatibility backend can run a separate capability probe first.
	while warmup.is_running() and warmup.done_count() == 0:
		await RenderingServer.frame_post_draw
	var total: int = warmup.total_count()
	var before: int = warmup.done_count()
	# A fast world pack failure can return to the menu while draws are pending.
	flow.return_to_main_menu()
	var queued: Dictionary = flow.begin_load_game("manual_1")
	await scene_changed
	warmup.begin(current_scene)
	await warmup.await_ready(flow)
	var completed: int = warmup.done_count()
	var ok: bool = not is_instance_valid(menu) and before > 0 and before < total and completed == total \
		and warmup.is_finished() and not warmup.is_running() \
		and queued.code == "transition_pending" and flow.peek_request().is_empty()
	print("Web warmup across menu return: before=", before, " after=", completed,
		" planned=", total, " queued input=", queued.code)
	warmup.reset()
	var progress_ok := await _check_progress_restart(current_scene)
	quit(0 if ok and progress_ok else 1)


func _check_progress_restart(menu) -> bool:
	# Simulate the counters a second quality preset publishes on the same menu.
	WebShaderWarmup._running = true
	WebShaderWarmup._total_count = 4
	WebShaderWarmup._done_count = 3
	menu._spawn_web_shader_progress()
	var strip = menu._shader_progress
	if strip == null or not strip.visible or strip.get_node("%Count").text != "3/4":
		push_error("An active menu warmup must show its real counts")
		WebShaderWarmup.reset()
		return false
	WebShaderWarmup._running = false
	WebShaderWarmup._done_count = 4
	strip._process(0.0)
	var stopped: bool = not strip.is_processing()
	# A settings change can arrive while the previous fade is still playing.
	WebShaderWarmup._running = true
	WebShaderWarmup._total_count = 2
	WebShaderWarmup._done_count = 0
	menu._spawn_web_shader_progress()
	await create_timer(UITokens.ANIM_SLOW * 2.0).timeout
	var resumed: bool = strip == menu._shader_progress and strip.visible and strip.is_processing() \
		and strip.modulate.a == 1.0 and strip.get_node("%Count").text == "0/2"
	WebShaderWarmup._done_count = 1
	strip._process(0.0)
	var updated: bool = strip.get_node("%Count").text == "1/2"
	WebShaderWarmup.reset()
	print("Web warmup progress: stopped=", stopped, " resumed=", resumed, " updated=", updated)
	return stopped and resumed and updated
