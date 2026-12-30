extends "res://tests/family/family_player_journey_test.gd"

# Run the real cash leg on a day boundary. A second branch reloads with the
# money in flight, opens the overview repeatedly and accelerates the clock.
var paid_at := -1
var sequence := 0
var pending := {}
var samples := {}
var compared := false

func _initialize() -> void:
	if OS.get_environment("PK_SAVE_DIR").is_empty():
		OS.set_environment("PK_SAVE_DIR", OS.get_temp_dir().path_join("journey-council-trade-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]))
	super._initialize()

func launch_world(flow: Node, config: NewGameConfig) -> bool:
	config.country.foreign_count = 3
	return await super.launch_world(flow, config)

func _trade(frame: Dictionary) -> Dictionary:
	var matches: Array = frame.get("records", []).filter(func(row): return row.kind == "trade" and row.sequence == sequence)
	return matches[0] if matches.size() == 1 else {}

func exercise(runtime: WorldRuntimeHost) -> void:
	var player: PlayerController = game.get_node("PlayerController")
	var book = player.panel_access.council
	var clock: WorldClock = game.get_node("WorldClock")
	var ui: GameUIManager = game.get_node("UI")
	var limit := Time.get_ticks_msec() + 30000
	var marker = game._decision_markers._family_marker
	while not marker.is_visible_in_tree() and Time.get_ticks_msec() < limit: await process_frame
	if not check(marker.is_visible_in_tree(), "starting family available"): return
	clock.pause(false)
	marker.pressed.emit()
	await process_frame
	var dialog := ui._family_founding_dialog
	dialog.reveal_all()
	await process_frame
	dialog._cards[0].choose_button().pressed.emit()
	while (dialog.visible or int(book.frame.get("day", -1)) < 2) and Time.get_ticks_msec() < limit: await process_frame
	clock.pause(true)
	var military = player._military_facade()
	var relations: Dictionary = military.country_snapshot(player._player_country_handle).get("diplomacy", {})
	if not check(not relations.is_empty(), "foreign counterparty available"): return
	var target := int(relations.values()[0].handle)
	var request := player.request_command(&"diplomacy.propose_trade", {"target":target, "items":[{"kind":"cash", "side":0, "amount":1}]})
	if not check(request.get("ok", false), "direct offer admitted"): return
	sequence = request.sequence
	clock.pause(false)
	while Time.get_ticks_msec() < limit:
		await process_frame
		var decision := _trade(book.frame)
		if decision.get("status") == "payable" or (not decision.is_empty() and not decision.open): break
	clock.pause(true)
	pending = _trade(book.frame).duplicate(true)
	if not check(pending.get("status") == "payable" and pending.payment == 10000 and pending.open, "observed one pending payment " + str(pending)): return
	received.append(true)

func _branch(reloaded: bool) -> void:
	var clock: WorldClock = game.get_node("WorldClock")
	var player: PlayerController = game.get_node("PlayerController")
	var book = player.panel_access.council
	var overview = game.get_node("UI/UIRoot/PanelLayer/CouncilOverview")
	var through := int(pending.date) + 8
	var last := int(pending.date)
	var deadline := Time.get_ticks_msec() + 30000
	clock.set_speed(5.0 if reloaded else 1.0)
	clock.pause(false)
	while last < through and Time.get_ticks_msec() < deadline:
		await process_frame
		var date := int(book.frame.day)
		if date == last: continue
		if not check(date == last + 1, "received each observation day " + str(date)): break
		last = date
		var outcome := _trade(book.frame)
		if not check(outcome.get("status") == "paid" and not outcome.open and outcome.payment == 10000 and outcome.id == pending.id,
			"one confirmed transfer day " + str(date)): break
		if paid_at < 0: paid_at = outcome.date
		if not check(int(outcome.date) == paid_at, "no repeat transfer " + str(date)): break
		if not reloaded:
			samples[date] = book.frame.duplicate(true)
		else:
			if not check(samples.has(date) and samples[date] == book.frame, "identical advice and cash day " + str(date)): break
			overview.open()
			if not check(overview.visible, "overview does not replace a formal prompt"): break
			overview._tab(2)
			overview.close()
	clock.pause(true)
	if reloaded: compared = last == through and failures == 0

func reload_house(flow: Node) -> void:
	var save: Dictionary = await root.get_node("GameSave").request_manual_save("manual_1")
	if not check(save.get("ok", false), "safe save while waiting for payment"): return
	await _branch(false)
	if not check(samples.size() == 8, "eight days of uninterrupted evidence"): return
	var previous := game.get_instance_id()
	var start: Dictionary = flow.begin_load_game("manual_1")
	if not check(start.get("ok", false), "reload pending payment"): return
	var limit := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < limit:
		if current_scene is PlayerGame and current_scene.get_instance_id() != previous:
			game = current_scene
			if game.get_node("RuntimeHost").is_runtime_ready_for_ticks() and not game.get_node("UI")._loading_overlay.visible and root.get_node("GameSave")._pending_view.is_empty(): break
		await process_frame
	if not check(is_instance_valid(game) and game.get_instance_id() != previous and _trade(game.get_node("PlayerController").panel_access.council.frame) == pending, "same payable record after load"): return
	await _branch(true)

func verify_journey() -> void:
	check(compared, "all eight days match across save, speed and viewing frequency")
