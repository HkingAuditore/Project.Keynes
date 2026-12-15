extends "res://tests/family/family_player_journey_test.gd"

const Routes = preload("res://scripts/ui/game_ui/clan_guide_routes.gd")


func exercise(runtime: WorldRuntimeHost) -> void:
	var ui: GameUIManager = game.get_node("UI")
	var clock: WorldClock = game.get_node("WorldClock")
	var player: PlayerController = game.get_node("PlayerController")
	var guide = player.clan_guide
	var deadline := Time.get_ticks_msec() + 15000
	while not ui.has_node("UIRoot/ModalLayer/ClanGuideBook") and Time.get_ticks_msec() < deadline:
		await process_frame
	var book = ui.get_node_or_null("UIRoot/ModalLayer/ClanGuideBook")
	if not check(book != null and book.card.visible, "teaching invitation in a formal campaign"):
		return
	while ui._loading_overlay.visible and Time.get_ticks_msec() < deadline:
		await process_frame
	await capture("guide-invitation")
	book.page.get_child(-1).get_child(1).pressed.emit()
	check(guide.mode == "off" and not book.card.visible and not book.bookmark.visible, "free play hides card and bookmark")
	for id in ["politics", "military", "diplomacy"]:
		check(not player.panel_access.lock_reason(id).is_empty(), "free play preserves lock " + id)
	book._set_mode("welcome")
	book.page.get_child(-1).get_child(0).pressed.emit()
	var marker = game._decision_markers._family_marker
	while not marker.shown and Time.get_ticks_msec() < deadline:
		await process_frame
	if not check(marker.shown, "starter household offered"):
		return
	check(book.lesson.id == "founding", "family choice takes priority")
	await capture("guide-founding")
	await book._locate()
	await process_frame
	var dialog := ui._family_founding_dialog
	dialog.reveal_all()
	dialog._cards[0].choose_button().pressed.emit()
	while dialog.visible and Time.get_ticks_msec() < deadline:
		await process_frame
	clock.pause(true)
	if not check(not dialog.visible and not player.family_founding_locked(), "founding resolved"):
		return
	for id in ["home", "population", "market", "buildings", "build", "production", "treasury", "tax", "review", "families", "technology", "dispatch"]:
		if not check(guide.current().get("id") == id, "reached " + id):
			return
		await book._locate()
		deadline = Time.get_ticks_msec() + 5000
		while Routes.target(ui, guide, id) == null and Time.get_ticks_msec() < deadline:
			await process_frame
		var target := Routes.target(ui, guide, id)
		if not check(target != null, "locate " + id + " " + book.status):
			return
		if id == "production":
			check(not Routes.building_row(ui._right_panel, guide).is_empty(), "published row for new building")
		if id == "review":
			check(guide.tax_change.contains("所得税") and guide.tax_change.contains("→"), "published tax comparison " + guide.tax_change)
			await book._locate()
		check(book.get_global_rect().encloses(book.card.get_global_rect()), "book fits " + id)
		check(book.card.get_global_rect().grow(-45).encloses(book.page.get_global_rect()), "page margins " + id)
		await capture("guide-" + id)
		if id == "build":
			while not target is Button and Time.get_ticks_msec() < deadline:
				await process_frame
				target = Routes.target(ui, guide, id)
			if not check(target is Button and not target.disabled, "legal construction quote"):
				return
			target.pressed.emit()
		elif id == "tax":
			var spin := target as SpinBox
			var field := spin.get_line_edit()
			field.grab_focus()
			field.text = "6"
			field.text_submitted.emit(field.text)
			field.release_focus()
			await process_frame
			if not check(not guide.pending_tax.is_empty(), "national income tax accepted"):
				return
		elif id == "dispatch":
			if not await _dispatch(ui, guide.home):
				return
		else:
			book._acknowledge()
			continue
		clock.set_speed(4.0)
		clock.pause(false)
		deadline = Time.get_ticks_msec() + 15000
		while not guide.completed.has(id) and Time.get_ticks_msec() < deadline:
			await process_frame
		clock.pause(true)
		if not check(guide.completed.has(id), "committed " + id + " " + str(guide.feedback)):
			return
	if not check(guide.current().get("id") == "land" and not guide.expeditions.is_empty(), "waiting for a tracked expedition"):
		return
	var saves := OS.get_environment("PK_SAVE_DIR").replace("\\", "/").simplify_path()
	if saves.is_absolute_path() and saves.get_file().begins_with("journey-guide-"):
		var before: Dictionary = guide.capture()
		if not await _reload_expedition(saves):
			return
		runtime = game.get_node("RuntimeHost")
		ui = game.get_node("UI")
		player = game.get_node("PlayerController")
		clock = game.get_node("WorldClock")
		guide = player.clan_guide
		book = ui.get_node("UIRoot/ModalLayer/ClanGuideBook")
		deadline = Time.get_ticks_msec() + 5000
		while ui._loading_overlay.visible and Time.get_ticks_msec() < deadline:
			await process_frame
		check(guide.capture() == before and book.lesson.get("id") == "land", "restore full guide at expedition step")
		check(not player.panel_access.lock_reason("politics").is_empty(), "in-flight save keeps politics locked")
	await book._locate()
	check(Routes.target(ui, guide, "land") != null, "open expedition progress")
	await capture("guide-land")
	clock.pause(false)
	deadline = Time.get_ticks_msec() + 30000
	while not guide.completed.has("land") and Time.get_ticks_msec() < deadline:
		await process_frame
	clock.pause(true)
	if not check(guide.new_cell >= 0 and guide.new_cell != guide.home, "settled new territory"):
		return
	ui._colonization_panel.close_panel()
	await process_frame
	await book._locate()
	book._acknowledge()
	check(guide.current().is_empty() and book.lesson.id == "politics", "main path leads to unlocked politics")
	await book._locate()
	book._acknowledge()
	check(guide.completed.has("politics"), "politics learned")
	book.page.get_child(3).pressed.emit()
	check(book.browsing and book.card.visible, "reopen chapter index")
	await capture("guide-index")
	book._read("build")
	check(book.lesson.id == "build" and guide.current().is_empty(), "review does not restart progress")
	book._read("")
	book.page.get_child(2).pressed.emit()
	check(guide.mode == "finished" and not book.card.visible and not book.bookmark.visible, "finish hides card and bookmark when no unread events")
	check(runtime.is_runtime_ready_for_ticks(), "world still playable")


func _reload_expedition(saves: String) -> bool:
	if not check(DirAccess.get_files_at(saves).is_empty(), "dedicated empty guide save directory"):
		return false
	var saved: Dictionary = await root.get_node("GameSave").request_manual_save("manual_1")
	if not check(saved.get("ok", false), "save en route " + str(saved.get("code", ""))):
		return false
	var previous := game.get_instance_id()
	var started: Dictionary = root.get_node("GameFlow").begin_load_game("manual_1")
	if not check(started.get("ok", false), "load expedition through GameFlow"):
		return false
	var deadline := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if current_scene is PlayerGame and current_scene.get_instance_id() != previous:
			game = current_scene
			if game.has_node("UI/UIRoot/ModalLayer/ClanGuideBook") and game.get_node("RuntimeHost").is_runtime_ready_for_ticks():
				return true
	return check(false, "loaded world and guide ready")


func _dispatch(ui: GameUIManager, source: int) -> bool:
	var planner := ui._colonization_panel
	var deadline := Time.get_ticks_msec() + 5000
	while planner._quote_row_refs.is_empty() and Time.get_ticks_msec() < deadline:
		await process_frame
	if not check(not planner._quote_row_refs.is_empty(), "local family listed"):
		return false
	planner._quote_row_refs.values()[0].pressed.emit()
	for direction in 6:
		var cell: int = ui._map.neighbor_index(source, direction)
		if cell < 0 or not ui._map.explored_arr[cell]:
			continue
		planner.begin_target_selection()
		planner.handle_map_cell(cell)
		await process_frame
		while not planner._pending_quote_reads.is_empty() and Time.get_ticks_msec() < deadline:
			await process_frame
		if not planner._detail_valid or planner._target_cell != cell:
			continue
		planner._population.value = 1
		while planner._start.disabled and Time.get_ticks_msec() < deadline:
			await process_frame
		if not planner._start.disabled:
			planner._start.pressed.emit()
			return true
	return check(false, "valid target for the opening household")
