extends "res://tests/game/dawn_journey_test.gd"

const Dawn = preload("res://scripts/game/dawn_chapters.gd")
var visited := []


func launch_world(flow: Node, _config: NewGameConfig) -> bool:
	if not isolated_save_root(): return false
	return await _practice(flow, 0)


func _practice(flow: Node, index: int) -> bool:
	var saves := root.get_node("GameSave")
	var key: String = Dawn.CHECKPOINTS[index]
	await saves.wait_for_pending_io()
	var previous := current_scene.get_instance_id() if current_scene != null else 0
	var source := "" if index == 0 else key
	if index > 0 and "--use-generated-checkpoints" in OS.get_cmdline_user_args():
		source = "checkpoint/" + key
	if not check(saves.use_dawn_profile("practice", source), "select " + key): return false
	var result: Dictionary = flow.begin_new_game(Dawn.config()) if index == 0 else flow.begin_load_game("autosave")
	if not check(result.ok, "load preset " + key + str(result.get("message", ""))): return false
	var deadline := Time.get_ticks_msec() + 45000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if current_scene is PlayerGame and current_scene.get_instance_id() != previous and current_scene.has_node("UI/UIRoot/ModalLayer/ClanGuideBook") and current_scene.get_node("RuntimeHost").is_runtime_ready_for_ticks():
			game = current_scene
			guide = game.get_node("PlayerController").clan_guide
			if index == 0:
				while not game.get_node("PlayerController").family_founding_locked() and Time.get_ticks_msec() < deadline:
					await process_frame
			var expected: String = "founding" if index == 0 else Dawn.STEPS[index][0]
			check(guide.dawn and guide.chapter() == index and guide.current().get("id") == expected, key + " starts at " + str(guide.current().get("id")))
			var overlay = game.get_node("UI")._loading_overlay
			while overlay.visible and Time.get_ticks_msec() < deadline: await process_frame
			if index > 0 and not check(game.get_node("WorldClock").paused, "chapter waits for input " + key): return false
			return check(not overlay.visible, "practice input unblocked " + key)
	return check(false, "timeout " + key)


func enter_chapter(index: int) -> bool:
	if not check(guide.chapter() == index, "completed prior chapter " + str(index - 1)): return false
	if not await _practice(root.get_node("GameFlow"), index): return false
	_bind_session()
	visited.append(Dawn.CHECKPOINTS[index])
	# 只有本地查阅课需要先选中地块。其他章节由战役脚本打开一次正式入口。
	if index in [1, 2]: await book._locate()
	if not captures.is_empty() and DisplayServer.get_name() != "headless":
		for size in [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(2560, 1080)]:
			root.size = size
			await create_timer(0.4).timeout
			check(book.get_global_rect().encloses(book.card.get_global_rect()), "task card fits " + str(size))
			await capture("practice-%s-%dx%d" % [Dawn.CHECKPOINTS[index], size.x, size.y])
	return true


func verify_journey() -> void:
	super.verify_journey()
	check(visited == Dawn.CHECKPOINTS.slice(1), "all packaged chapters were actually visited in order")
	var saves := root.get_node("GameSave")
	check(not saves.dawn_repository("campaign").list_slots()[0].loadable and not saves.dawn_repository("").list_slots()[0].loadable, "practice saves isolated")
	if failures == 0: print("DAWN_VERIFIED=", JSON.stringify(visited))
