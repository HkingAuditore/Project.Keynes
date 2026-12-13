extends "res://tests/family/family_player_journey_test.gd"
## Starts on a copy of the natural London offer. No commands until the second load.
func run() -> void:
	var saves := OS.get_environment("PK_SAVE_DIR").replace("\\", "/").simplify_path()
	if not saves.is_absolute_path() or not saves.get_file().begins_with("journey") or not FileAccess.file_exists(saves.path_join("manual_2.pksv")):
		push_error("requires the second London offer in an isolated journey* directory")
		quit(1)
		return
	while not root.has_node("GameFlow"): await root.child_entered_tree
	var flow := root.get_node("GameFlow")
	if not flow.is_node_ready(): await flow.ready
	await process_frame
	root.get_node("GameSettings/MobileUIScaling").call("configure", 100)
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1280,720)
	var first := await _load_offer(flow)
	if not first.is_empty():
		var second := await _load_offer(flow)
		if check(first == second, "pending offer and all candidate data stable across world replacement"):
			await _choose(second)
	else: check(false, "missing initial offer")
	await flow._close_world_sessions()
	await preload("res://scripts/game/loading_resource_request.gd").wait_for_pending(self)
	if is_instance_valid(game):
		game.queue_free()
		await game.tree_exited
	await process_frame
	print("family second founding: %d failures" % failures)
	quit(int(failures != 0))

func _load_offer(flow: Node) -> Dictionary:
	var old := game.get_instance_id() if is_instance_valid(game) else 0
	var started: Dictionary = flow.begin_load_game("manual_2")
	if not check(started.get("ok",false), "load natural second offer"): return {}
	var deadline := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not current_scene is PlayerGame or current_scene.get_instance_id() == old: continue
		var host := current_scene.get_node("RuntimeHost") as WorldRuntimeHost
		if not host.is_runtime_ready_for_ticks() or flow.session().is_empty(): continue
		game = current_scene
		var clock := game.get_node("WorldClock") as WorldClock
		clock.pause(true)
		if not game._decision_markers._family_marker.is_visible_in_tree(): continue
		var offer: Dictionary = host.player_confirmation_view().get("family_offer", {})
		if not check(offer.get("offer_id") == 2 and offer.get("candidates", []).size() == 3, "second London offer contains three candidates"): return {}
		for c in offer.candidates:
			print("[pick] ",clock.day_index()," ",offer.cell," ",c.stable_id," ",c.surname," ",c.effect_keys," ",c.trait_keys)
			check(not c.effect_keys.is_empty(), "ordinary player founding has a core effect")
		return offer.duplicate(true)
	check(false, "player world did not expose the second offer")
	return {}

func _choose(offer: Dictionary) -> void:
	var ui := game.get_node("UI") as GameUIManager
	var board = ui.family_board()
	var clock := game.get_node("WorldClock") as WorldClock
	board.founded.connect(func(card, cell): received.append([card.stable_id,cell]))
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1280,720)
	await process_frame
	check(root.get_visible_rect().size == Vector2(1280,720), "verify compact layout at 1280x720")
	game._decision_markers._family_marker.pressed.emit()
	await process_frame
	var dialog := ui._family_founding_dialog as FamilyFoundingDialog
	dialog.reveal_all()
	await process_frame
	for frame in 5: await process_frame
	await capture("09-second-offer")
	for item in dialog._cards:
		print("[layout] ", dialog._cards_scroll.get_global_rect(), " ", item.choose_button().get_global_rect(), " ", item.get_combined_minimum_size(), " ", item._scene_art.size)
		check(dialog._cards_scroll.get_global_rect().encloses(item.choose_button().get_global_rect()), "dual-effect cards fit without scrolling")
	var choice: Dictionary = offer.candidates[0]
	var card = dialog._cards[0]
	var title: String = card._title.text
	if not check(card.choose_button().is_visible_in_tree() and not card.choose_button().disabled, "second offer can be chosen"): return
	card.choose_button().pressed.emit()
	clock.pause(false)
	var until := Time.get_ticks_msec() + 30000
	while (received.is_empty() or dialog.visible) and Time.get_ticks_msec() < until: await process_frame
	clock.pause(true)
	if not check(received == [[choice.stable_id,offer.cell]], "one receipt for the saved candidate"): return
	board.open_registry()
	var book = board.registry
	while book.rows.size() != 4 and Time.get_ticks_msec() < until: await process_frame
	if not check(book.rows.size() == 4, "new founding preserves three older branches"): return
	var houses := {}
	for i in book.filtered.size():
		var row: Dictionary = book.filtered[i]
		print("[registered] ",row.name," ",row.cell," ",row.effect_keys)
		if row.cell != offer.cell: continue
		houses[row.stable_id] = true
		if row.stable_id == choice.stable_id:
			check(row.name == title and row.effect_keys == choice.effect_keys, "identity and core rules match candidate")
		book.choose(i,"钉选")
	await process_frame
	check(houses.size() == 2 and houses.has(choice.stable_id) and board.pins.size() == 2, "two London houses can be pinned independently")
	await capture("10-two-houses")
	book.hide()
	await process_frame
	await capture("11-two-pins")
	var pin: Dictionary = board.pins[choice.stable_id]
	pin.node.get_node("Column/Bar/Plan").pressed.emit()
	await process_frame
	var planner = ui._colonization_panel
	check(planner.visible and planner._source_filter == offer.cell and board.pins.size() == 2, "pinned house opens London planning without dropping the other house")
