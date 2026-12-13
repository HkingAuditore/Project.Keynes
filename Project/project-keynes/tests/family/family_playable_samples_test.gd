extends "res://tests/family/family_player_journey_test.gd"
## Prepare playable saves only in a dedicated, empty scratch directory. The
## player journey uses the real local player, never a test-side simulation write.

func exercise(runtime: WorldRuntimeHost) -> void:
	var folder := OS.get_environment("PK_SAVE_DIR").replace("\\", "/").simplify_path()
	if not check(folder.is_absolute_path() and folder.get_file().begins_with("family-samples-") and
			(not DirAccess.dir_exists_absolute(folder) or DirAccess.get_files_at(folder).is_empty()), "dedicated empty sample directory"): return
	var clock := game.get_node("WorldClock") as WorldClock
	var marker = game._decision_markers._family_marker
	var ready_by := Time.get_ticks_msec() + 10000
	while not marker.is_visible_in_tree() and Time.get_ticks_msec() < ready_by: await process_frame
	# The normal save gate requires a committed settlement; leave the offer pending.
	clock.pause(false)
	while clock.day_index() < 2 and Time.get_ticks_msec() < ready_by: await process_frame
	clock.pause(true)
	var before: Dictionary = runtime.player_confirmation_view().get("family_offer", {}).duplicate(true)
	if not check(before.get("candidates", []).size() == 3, "three pending starter cards"): return
	var save: Dictionary = await root.get_node("GameSave").request_manual_save("manual_2")
	if not check(save.get("ok", false), "save pending choice: " + str(save.get("code", ""))): return
	var previous := game.get_instance_id()
	var flow := root.get_node("GameFlow")
	var started: Dictionary = flow.begin_load_game("manual_2")
	if not check(started.get("ok", false), "load pending choice"): return
	var deadline := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not current_scene is PlayerGame or current_scene.get_instance_id() == previous: continue
		game = current_scene
		var host := game.get_node("RuntimeHost") as WorldRuntimeHost
		if not host.is_runtime_ready_for_ticks() or flow.session().is_empty(): continue
		if not game._decision_markers._family_marker.is_visible_in_tree(): continue
		var after: Dictionary = host.player_confirmation_view().get("family_offer", {})
		if not check(host._web_worker_start_ok and before.candidates == after.get("candidates"), "same sealed candidates and active executor"): return
		await super.exercise(host)
		if failures: return
		save = await root.get_node("GameSave").request_manual_save("manual_3")
		check(save.get("ok", false), "save founded house before dispatch")
		return
	check(false, "load pending world before deadline")
