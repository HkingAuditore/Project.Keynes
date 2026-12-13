extends "res://tests/family/family_player_journey_test.gd"
## Real opening, two expeditions and three annual reports. Never grant traits or
## alter the economy. Use only a new, empty journey* directory for all four saves.
var autosaves := 0
var restored_campaign := false

func verify_journey() -> void:
	check(restored_campaign, "campaign reached the final restored registry")

func run() -> void:
	var saves := OS.get_environment("PK_SAVE_DIR").replace("\\", "/").simplify_path()
	if OS.get_environment("PK_FAMILY_DISPATCH") != "1" or not saves.is_absolute_path() \
			or not saves.get_file().begins_with("journey") or (DirAccess.dir_exists_absolute(saves) \
			and not DirAccess.get_files_at(saves).is_empty()):
		push_error("campaign requires PK_FAMILY_DISPATCH=1 and a new empty journey* save directory")
		quit(1)
		return
	await super.run()

func reload_house(flow: Node) -> void:
	await super.reload_house(flow)
	if failures or not check(sent_targets.size() == 2, "campaign starts with both expeditions"): return
	var ui := game.get_node("UI") as GameUIManager
	var host := game.get_node("RuntimeHost") as WorldRuntimeHost
	var board = ui.family_board()
	var house: Dictionary = board.registry.rows[0].duplicate(true)
	board.registry.hide()
	var clock := game.get_node("WorldClock") as WorldClock
	var save_service := root.get_node("GameSave")
	save_service.save_completed.connect(_on_save)
	var reports := []
	var deadline := Time.get_ticks_msec() + 120000
	clock.set_speed(50)
	clock.pause(false)
	while clock.day_index() < 1170 and Time.get_ticks_msec() < deadline and not host.is_runtime_fault_paused():
		await process_frame
		if not ui.is_annual_report_open(): continue
		var status := host.annual_report_status()
		var report := int(status.get("ready_report_id", 0))
		if report <= 0 or reports.has(report): continue
		reports.append(report)
		ui._annual_report_workspace.finish_opening()
		ui._annual_report_workspace._close()
	clock.pause(true)
	save_service.save_completed.disconnect(_on_save)
	if not check(clock.day_index() >= 1170 and not host.is_runtime_fault_paused(), "three years of 50x playback without runtime fault"): return
	check(reports == [1,2,3], "dismiss exactly three published reports: %s" % [reports])
	if save_service.is_autosave_enabled(): check(autosaves == 3, "annual autosaves completed before manual save")
	var before := await _read_branches(ui)
	if not check(before.size() == 3, "both expeditions settled and home branch survived"): return
	var cells := [house.cell, sent_targets[0], sent_targets[1]]
	var ids := {}
	for row: Dictionary in before:
		print("[branch] ",row.city," cell=",row.cell," prestige=",row.prestige," day=",row.build.day," ",row.build.applied_keys)
		check(cells.has(row.cell) and row.stable_id == house.stable_id and row.name == house.name and not ids.has(row.branch_id), "branch has unique identity and original house")
		cells.erase(row.cell)
		ids[row.branch_id] = true
		check(row.effect_keys == house.effect_keys and row.trait_names == house.trait_names and row.build.applied_keys.has("family.effect.hedonism"), "founding traits and local modifier survive settlement")
	var book = board.registry
	book.choose(0, "钉选")
	for i in [1,2,0]:
		if not check(book.controls[i].buttons["钉选"].text == "改钉", "unselected branch offers pin transfer"): return
		book.choose(i, "钉选")
		var pin: Dictionary = board.pins.get(house.stable_id,{})
		if not check(board.pins.size() == 1 and pin.get("cell") == before[i].cell and pin.level == before[i].prestige, "same house follows selected branch and prestige"): return
		await process_frame
		await process_frame
		var markers = game._decision_markers
		var seal = markers._pin_marks.get(house.stable_id)
		if not check(is_instance_valid(seal) and seal.visible == markers._can_show(pin.cell), "branch seal follows map visibility"): return
		check(seal.prestige == pin.level and seal.shield == pin.crest.shield and seal.charge == pin.crest.charge, "map and HUD agree on branch rank and identity")
	await capture("07-branches")
	book.hide()
	await process_frame
	await capture("08-branch-pin")
	var result: Dictionary = await save_service.request_manual_save("manual_3")
	if not check(result.get("ok",false), "save three settled branches: " + str(result.get("code"))): return
	var old := game.get_instance_id()
	var started: Dictionary = flow.begin_load_game("manual_3")
	if not check(started.get("ok",false), "load campaign save"): return
	deadline = Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not current_scene is PlayerGame or current_scene.get_instance_id() == old: continue
		var restored := current_scene.get_node("RuntimeHost") as WorldRuntimeHost
		if not restored.is_runtime_ready_for_ticks() or flow.session().is_empty(): continue
		game = current_scene
		ui = game.get_node("UI") as GameUIManager
		board = ui.family_board()
		check(board.pins.is_empty() and board.history.is_empty(), "world session does not inherit old pins or notifications")
		var after := await _read_branches(ui)
		if not check(after.size() == before.size(), "all three branches restored"): return
		for i in before.size():
			for key in ["stable_id","branch_id","cell","name","prestige","effect_keys","trait_names","build"]:
				check(after[i][key] == before[i][key], "branch %d restored %s" % [i,key])
		await _distribution(ui, after)
		restored_campaign = true
		print("[campaign] complete day=",board.registry.day," failures=",failures)
		return
	check(false, "campaign load did not reach the player world")

func _read_branches(ui: GameUIManager) -> Array:
	var board = ui.family_board()
	board.open_registry()
	var deadline := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var frame := MapDrawnFrame.for_map(ui._map)
		if frame.valid and frame.day >= 1169 and board.registry.day == frame.day and not board.is_processing():
			return board.registry.rows.duplicate(true)
	check(false, "registry must converge on the paused map day: %d vs %d" % [board.registry.day,MapDrawnFrame.for_map(ui._map).day])
	return []

func _on_save(slot: String, result: Dictionary) -> void:
	if slot == "autosave" and result.get("ok",false): autosaves += 1

func _distribution(ui: GameUIManager, branches: Array) -> void:
	var board = ui.family_board()
	var book = board.registry
	var index := -1
	for i in book.filtered.size():
		if book.filtered[i].cell == book.filtered[i].origin: index = i
	if not check(index >= 0, "original branch still available for planning"): return
	var home: Dictionary = book.filtered[index]
	book.choose(index,"布局")
	await process_frame
	var panel = ui._colonization_panel
	if not check(panel.visible and panel._source_filter == home.cell, "plan from the restored origin"): return
	panel._plans.activate(100001)
	var marks = game._decision_markers
	var deadline := Time.get_ticks_msec() + 10000
	while marks._branch_marks.size() != branches.size() and Time.get_ticks_msec() < deadline: await process_frame
	if not check(marks._branch_marks.size() == branches.size() and board.pins.is_empty(), "distribution shows all three branches without HUD pins"): return
	for row: Dictionary in branches:
		var mark = marks._branch_marks.get(row.cell)
		if not check(is_instance_valid(mark) and mark.prestige == row.prestige and mark._identity == absi(row.stable_id), "correct map identity and prestige at %d" % row.cell): return
		check(mark.visible == marks._can_show(row.cell), "branch visibility uses the presented map at %d" % row.cell)
	while (panel._selected_quote.is_empty() or panel._state.preview_effect_summary.text.contains("读取中")) and Time.get_ticks_msec() < deadline: await process_frame
	check(panel._selected_quote.get("maximum_population") == home.dispatchable and panel._population.max_value == home.dispatchable, "source allowance agrees with the national registry")
	var page: Dictionary = ui._player_controller.get_family_dispatch_candidates(home.cell, 0, 256)
	var slot: int = page.get("family_handles", PackedInt64Array()).find(home.family_handle)
	if not check(slot >= 0 and page.has("local_populations"), "resident population published on a restored branch"): return
	print("[residents] ", page.local_populations[slot], " of ", page.populations[slot], " dispatchable=", home.dispatchable)
	check(panel._selected_quote.population == page.local_populations[slot] and page.local_populations[slot] < page.populations[slot], "separate local and total multi-branch populations")
	check(panel._state.preview_origin.text.contains("可派 %d/%d" % [home.dispatchable,page.local_populations[slot]]), "visible caption uses the same local denominator")
	print("[names] first=", home.city," source=", panel._state.source_pick_button.text," preview=",panel._state.preview_origin.text," latest=",panel._plans.source_city(panel._selected_quote,"?"))
	check(panel._state.source_pick_button.text == home.city and home.city in panel._state.preview_origin.text, "route and preview identify the registered city instead of a terrain fallback")
	await capture("12-distribution")
	panel._plans.activate(100000)
	await process_frame
	await process_frame
	check(marks._branch_marks.is_empty(), "returning to route layer removes temporary seals")
