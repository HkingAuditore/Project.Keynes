extends "res://tests/family/family_player_journey_test.gd"

var original := []
var last_seen := 0
var restored_session := false
var playtest_saved := false

func _initialize() -> void:
	if OS.get_environment("PK_SAVE_DIR").is_empty():
		OS.set_environment("PK_SAVE_DIR", OS.get_temp_dir().path_join("journey-council-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]))
	super._initialize()

# Off-screen GPU capture can suppress presentation to an occluded desktop window.
# Submit an actual frame for each image even when Godot uses --disable-render-loop.
func capture(label: String) -> void:
	if captures.is_empty() or DisplayServer.get_name() == "headless": return
	if not RenderingServer.render_loop_enabled:
		DirAccess.make_dir_recursive_absolute(captures)
		RenderingServer.force_draw(false)
		check(root.get_texture().get_image().save_png(captures.path_join(label + ".png")) == OK, label)
	else:
		await super.capture(label)

func _click_button(button: BaseButton, label: String) -> bool:
	await process_frame
	if not check(is_instance_valid(button) and button.is_visible_in_tree() and not button.disabled,
			label + " is available"): return false
	var point := button.get_global_transform_with_canvas() * (button.size * 0.5)
	if not check(root.get_visible_rect().has_point(point), label + " is on screen"): return false
	var move := InputEventMouseMotion.new()
	move.position = point
	move.global_position = point
	root.push_input(move, true)
	var hit := root.gui_get_hovered_control()
	if not check(hit == button or (hit != null and button.is_ancestor_of(hit)),
			label + " receives mouse input, hit " + (str(hit.get_path()) if hit != null else "none")): return false
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		event.pressed = pressed
		root.push_input(event, true)
	return true

func _touch_button(button: Button) -> void:
	# OS input uses window pixels. Exercise Godot's touch-to-mouse emulation,
	# including the content scale, without emitting a button signal directly.
	var point := root.get_final_transform() * button.get_global_transform_with_canvas() * (button.size * 0.5)
	for down in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = point
		touch.pressed = down
		Input.parse_input_event(touch)
		await process_frame
	await process_frame

func exercise(runtime: WorldRuntimeHost) -> void:
	var clock: WorldClock = game.get_node("WorldClock")
	var ui: GameUIManager = game.get_node("UI")
	var player: PlayerController = game.get_node("PlayerController")
	var book = player.panel_access.council
	var marker = game._decision_markers._family_marker
	var until := Time.get_ticks_msec() + 30000
	while not marker.is_visible_in_tree() and Time.get_ticks_msec() < until: await process_frame
	if not check(marker.shown and not player.clan_guide.dawn, "ordinary campaign starts with a genuine founding offer"): return
	clock.pause(false)
	marker.pressed.emit()
	await process_frame
	var dialog := ui._family_founding_dialog
	dialog.reveal_all()
	await process_frame
	dialog._cards[0].choose_button().pressed.emit()
	while (dialog.visible or int(book.frame.get("day", -1)) < 2) and Time.get_ticks_msec() < until:
		await process_frame
	clock.pause(true)
	while ui._loading_overlay.visible and Time.get_ticks_msec() < until: await process_frame
	await process_frame
	if not check(not book.frame.is_empty() and runtime.council_frame().get("country") == book.frame.country, "ordinary campaign publishes advice"): return
	var view = ui.get_node("UIRoot/PanelLayer/CouncilOverview")
	if not check(not book.frame.state.is_empty() and book.frame.frontier.size() >= 2, "a resident and two quoted sites"): return
	if OS.get_environment("PK_COUNCIL_PLAYTEST") == "1":
		var dir := OS.get_environment("PK_SAVE_DIR").replace("\\", "/").simplify_path()
		if not check(dir.is_absolute_path() and dir.get_file().begins_with("journey-council-") and (not DirAccess.dir_exists_absolute(dir) or DirAccess.get_files_at(dir).is_empty()),
			"empty isolated playtest directory"): return
		if not RenderingServer.render_loop_enabled and DisplayServer.get_name() != "headless": RenderingServer.force_draw(false)
		var start: Dictionary = await root.get_node("GameSave").request_manual_save("manual_2")
		playtest_saved = check(start.get("ok", false), "fresh common starting point for playtests")
		return
	check(not book.frame.politics and not book.frame.military and not book.frame.diplomacy, "no unearned chapters")
	check(not ui._country_action_bar._buttons.military.tooltip_text.contains("战团组织") and book.frame.war_status == "",
		"the action bar cannot spoil an undiscovered military prerequisite")
	check(book.frame.records.any(func(r): return r.kind == "family" and r.status == "founded" and r.get("choice", -1) == 0 and r.subject > 0),
		"the chosen family has a matching domestic identity")
	if not await _click_button(view.entry, "open national overview"): return
	await process_frame
	await process_frame
	check(view.visible and clock.paused and view.get_rect().encloses(view.sheet.get_rect()), "drawer fits and preserves clock")
	check(view.session.seen == book.frame.serial and not view._bindings.has("go/military"), "already seen and locked military stays hidden")
	await capture("council-land")
	var window_size := root.size
	root.size = Vector2i(720, 1600)
	await process_frame
	await process_frame
	await process_frame
	check(view.get_rect().encloses(view.sheet.get_rect()) and view.sheet.size.x <= view.size.x, "portrait drawer remains within bounds")
	check(view.sheet.size.y < view.size.y * 0.55, "short opening agenda leaves the map visible in portrait")
	await capture("council-portrait")
	if DisplayServer.get_name() != "headless":
		await _touch_button(view.tabs[2])
		check(view.active == 2 and view.visible, "portrait touch opens decision history")
		await _touch_button(view.tabs[0])
		check(view.active == 0 and view.visible and clock.paused, "portrait touch returns to unchanged agenda")
	root.size = window_size
	await process_frame
	await process_frame
	view._expand("work")
	await process_frame
	check(view._bindings.work.text.contains("空岗"), "compare local employment and vacancies")
	await capture("council-work")
	view._tab(2)
	await process_frame
	var quoted_site := view.page.find_child("QuotedSite*", true, false) as Button
	check(is_instance_valid(quoted_site) and book.frame.frontier.any(func(s): return quoted_site.get_meta("target") == s.cell),
		"history can revisit a newly quoted place still visible in the frontier")
	view._keep(book.frame.records[0].id)
	check(book.frame.records[0].pinned, "mark a decision for permanent retention")
	view._tab(0)
	view._expand("land")
	await process_frame
	var tech: int = book.frame.research
	var catalog: Dictionary = player._country_facade.native_catalog()
	if not check(tech >= 0 and tech < catalog.technology_ids.size(), "research candidate belongs to catalog"): return
	var queue_before: Dictionary = book.frame.studies.duplicate(true)
	view._expand("science")
	await process_frame
	var technology: Button
	for button in view.page.find_children("*", "Button", true, false):
		if button.get_meta("route", "") == "technology" and button.get_meta("subject", -1) == tech:
			technology = button
			break
	if not check(is_instance_valid(technology), "technology candidate has a navigation link"): return
	view.scroll.ensure_control_visible(technology)
	await capture("council-science")
	if not await _click_button(technology, "inspect a revealed technology"): return
	await process_frame
	await process_frame
	var workspace = ui._country_panel._technology_workspace
	check(workspace.is_visible_in_tree() and workspace._selected_technology == tech, "research link lands on the chosen technology")
	check(workspace._detail._summary.text.contains("国事总览"), "advice follows the revealed technology onto its original card")
	var tree: Control = workspace.tree_view()
	while tree.has_meta("_technology_reveal_tween") and Time.get_ticks_msec() < until: await process_frame
	check(tree.is_visible_in_tree() and not tree.has_meta("_technology_reveal_tween"), "research tree reveal finished")
	await capture("council-technology")
	ui.close_country_panel()
	await process_frame
	check(book.frame.studies == queue_before and not view.visible, "leaving comparison preserves queue")
	view.open()
	view._expand("land")
	await process_frame
	var research := player.request_command(PlayerController.COMMAND_RESEARCH_ENQUEUE,
		{"technology_id":catalog.technology_ids[tech], "domain":catalog.technology_domain_indices[tech]})
	check(research.ok, "independent research request " + str(research.get("code")))
	var tax := player.request_command(PlayerController.COMMAND_COUNTRY_TAX_SET_DEFAULT,
		{"kind":0, "rate_basis_points":600, "assessment_mode":0})
	check(tax.ok, "independent tax request " + str(tax.get("code")))
	var targets: Array = book.frame.frontier.slice(0, 2)
	var planner := ui._colonization_panel
	for i in targets.size():
		var target: int = targets[i].cell
		if i == 0:
			var button: Button
			for b in view.page.find_children("*", "Button", true, false):
				if b.get_meta("route", "") == "site":
					button = b
					break
			if not await _click_button(button, "compare site without submitting"): return
		else:
			ui._open_colonization_target(target)
		var limit := Time.get_ticks_msec() + 5000
		while planner._quote_row_refs.is_empty() and Time.get_ticks_msec() < limit: await process_frame
		if not check(planner.visible and planner._target_cell == target and not planner._quote_row_refs.is_empty(), "formal quote for %d" % target): return
		planner._quote_row_refs.values()[0].pressed.emit()
		await process_frame
		planner._population.value = 2
		while (not planner._detail_valid or planner._start.disabled) and Time.get_ticks_msec() < limit: await process_frame
		if not check(not planner._start.disabled and planner._detail_valid, "player makes final selection " + planner._feedback.text): return
		if i == 0:
			var old_orders: int = book.frame.serial
			view.open()
			var conflict := preload("res://scripts/ui/council/council_routes.gd").locate(ui, player, "site", targets[1].cell, -1)
			check(not conflict.is_empty() and not view.visible and planner._target_cell == target and planner._population.value == 2
				and planner._detail_valid and book.frame.serial == old_orders, "comparing another site cannot replace a dispatch draft or give orders")
		planner._start.pressed.emit()
		clock.pause(false)
		while not book.frame.records.any(func(r): return r.kind == "expedition" and r.cell == target and r.subject > 0) and Time.get_ticks_msec() < limit: await process_frame
		clock.pause(true)
		planner.close_panel()
		await process_frame
	original = book.frame.records.filter(func(r): return r.kind == "expedition" and r.open)
	check(book.frame.records.any(func(r): return r.kind == "tax" and r.get("rate") == 600), "tax receipt from regular controls")
	check(book.frame.records.any(func(r): return r.kind == "tax" and r.get("opinion") == "cash" and r.get("scope", "").begins_with("country/")), "national tax scope and original advice")
	check(book.frame.records.any(func(r): return r.kind == "research" and r.subject == tech and r.status in ["queued", "activating", "learned"]), "research queue from regular controls")
	print("PARTIES ", original.map(func(r): return [r.cell,r.sequence,r.subject,r.status]))
	if not check(original.size() == 2 and original[0].subject != original[1].subject and original[0].sequence > 0 and original[1].sequence > 0, "two independent admissions, including a direct action"): return
	view.open()
	view._tab(1)
	last_seen = book.seen
	view.close()
	received.append(true)

func reload_house(flow: Node) -> void:
	var before: Dictionary = game.get_node("PlayerController").panel_access.council.frame.duplicate(true)
	if not RenderingServer.render_loop_enabled and DisplayServer.get_name() != "headless": RenderingServer.force_draw(false)
	var save: Dictionary = await root.get_node("GameSave").request_manual_save("manual_1")
	if not check(save.get("ok", false), "manual save en route " + str(save.get("code", ""))): return
	var previous := game.get_instance_id()
	var issues := []
	var failed := func(issue): issues.append(issue)
	flow.player_start_failed.connect(failed)
	var start: Dictionary = flow.begin_load_game("manual_1")
	if not check(start.get("ok", false), "load the same campaign"): return
	var deadline := Time.get_ticks_msec() + 60000
	var ready_for_play := false
	while issues.is_empty() and Time.get_ticks_msec() < deadline:
		if current_scene is PlayerGame and current_scene.get_instance_id() != previous:
			game = current_scene
			if (game.get_node("RuntimeHost").is_runtime_ready_for_ticks() and not flow.session().is_empty()
					and not game.get_node("UI")._loading_overlay.visible and root.get_node("GameSave")._pending_view.is_empty()):
				ready_for_play = true
				break
		await process_frame
	flow.player_start_failed.disconnect(failed)
	if not check(ready_for_play and issues.is_empty() and game.get_instance_id() != previous, "restore campaign " + str(issues)): return
	var player: PlayerController = game.get_node("PlayerController")
	var book = player.panel_access.council
	var clock: WorldClock = game.get_node("WorldClock")
	check(book.frame.get("records", []) == before.records, "pins and original speakers restored")
	check(book.seen == last_seen, "read position restored")
	check(game.get_node("UI/UIRoot/HUDLayer/CouncilEntry").text == "国事总览", "no stale notification after applying player view")
	var returning := 0
	var saw_return := false
	clock.pause(false)
	while int(book.frame.get("day", -1)) < before.day + 16 and Time.get_ticks_msec() < deadline:
		await process_frame
		if OS.get_environment("PK_COUNCIL_RECALL") != "1": continue
		if int(book.frame.day) >= before.day + 2 and returning == 0:
			for row in book.frame.records:
				if row.kind == "expedition" and row.status == "STARTED":
					returning = row.subject
					var answer := player.request_command(PlayerController.COMMAND_FAMILY_COLONIZATION_CANCEL, {"expedition_handle":returning})
					check(answer.ok, "recall a single marching party via regular command")
					break
		for row in book.frame.records:
			if row.kind == "expedition" and row.subject == returning and row.status == "CANCELLED_RETURNING":
				saw_return = row.open
	clock.pause(true)
	var rows: Array = book.frame.get("records", []).filter(func(r): return r.kind == "expedition" and r.subject > 0)
	print("RESULTS ", rows.map(func(r): return [r.cell, r.sequence, r.subject, r.status]))
	check(rows.all(func(r): return r.get("opinion") == "second" and not r.speaker.is_empty()), "both departures retain the pre-claim advice and speaker")
	if OS.get_environment("PK_COUNCIL_RECALL") == "1":
		check(saw_return and returning > 0, "return leg remains open until arrival")
		check(rows.size() == 2 and rows.all(func(r): return not r.open and r.status == ("RETURNED" if r.subject == returning else "CLAIMED")), "one returns while the other claims")
	else:
		check(rows.size() == 2 and rows.all(func(r): return not r.open and r.status == "CLAIMED"), "each expedition closes once")
	check(player.panel_access.lock_reason("politics").is_empty() and rows.filter(func(r): return r.get("unlocked", false)).size() == 1, "first claim grants access once")
	var view = game.get_node("UI/UIRoot/PanelLayer/CouncilOverview")
	view.open()
	view._tab(2)
	await process_frame
	await capture("council-history")
	view._tab(0)
	view._expand("politics")
	view._locate("districts", -1, -1)
	var ui: GameUIManager = game.get_node("UI")
	check(ui._country_panel.is_panel_open() and ui._country_panel.current_section() == "politics", "newly available politics links to its chapter")
	ui.close_country_panel()
	restored_session = true
	await process_frame
	await _exercise_industry(player, clock)

func _exercise_industry(player: PlayerController, clock: WorldClock) -> void:
	var book = player.panel_access.council
	var home := int(book.frame.capital)
	var facade = player._economy_facade
	var types := PackedInt32Array(range(facade.building_type_ids().size()))
	var quotes: Dictionary = facade.construction_quotes(book.frame.country, home, types)
	var quote_deadline := Time.get_ticks_msec() + 5000
	while EconomyDossierViewModel.is_pending(quotes) and Time.get_ticks_msec() < quote_deadline:
		await process_frame
		quotes = facade.construction_quotes(book.frame.country, home, types)
	var view = game.get_node("UI/UIRoot/PanelLayer/CouncilOverview")
	var ui: GameUIManager = game.get_node("UI")
	view.open()
	view._tab(0)
	if view.expanded != "work": view._expand("work")
	await process_frame
	var buttons := {}
	for button in view.page.find_children("*", "Button", true, false):
		if button.has_meta("industry_type"): buttons[button.get_meta("industry_type")] = button
	var candidates: Array = quotes.get("items", []).filter(func(q): return q.eligible and buttons.has(q.type_id))
	if not check(not candidates.is_empty(), "capital offers a buildable industry " + str(quotes.get("reason", ""))): return
	var choice: Dictionary = candidates.front()
	for item in candidates:
		if item.cash_required > 0 or item.treasury_goods_used > 0:
			choice = item
			break
	view.scroll.ensure_control_visible(buttons[choice.type_id])
	if not await _click_button(buttons[choice.type_id], "locate the selected local industry"): return
	var dossier := ui._country_panel._economy_dossier
	var page = dossier.page("industry")
	var open_limit := Time.get_ticks_msec() + 5000
	while (not page.is_visible_in_tree() or page._selected_row.get("id", -1) != choice.type_id) and Time.get_ticks_msec() < open_limit:
		await process_frame
	if not check(page.is_visible_in_tree() and dossier.scope_cell() == home and page._selected_row.get("id", -1) == choice.type_id,
		"landed on the requested settlement and industry"): return
	check(page._advice.text.contains("国事总览"), "local industry advice also appears in the original panel")
	await capture("council-industry")
	var actual := []
	var receipt := func(r: Dictionary): actual.append(r)
	facade.construction_command_settled.connect(receipt)
	await page._on_ignite_build_pressed()
	check(page._armed_build_cell == home and actual.is_empty(), "industry first click arms a quoted location")
	await page._on_ignite_build_pressed()
	ui.close_country_panel()
	var stop_day := int(book.frame.day) + 16
	var limit := Time.get_ticks_msec() + 30000
	var states := PackedStringArray()
	var result := {}
	clock.pause(false)
	while int(book.frame.day) < stop_day and Time.get_ticks_msec() < limit:
		await process_frame
		for row in book.frame.records:
			if row.kind != "build" or row.cell != home or row.subject != choice.type_id: continue
			if not states.has(row.status): states.append(row.status)
			result = row
		if not result.is_empty() and not result.open: break
	clock.pause(true)
	facade.construction_command_settled.disconnect(receipt)
	print("INDUSTRY ", choice.building_id, " states=", states, " actual=", actual,
		" due=", result.get("due"), " operating=", result.get("first_output_day"), " employed=", result.get("now"))
	if not check(actual.size() == 1 and actual[0].ok and not result.is_empty(), "industry confirmation yields one genuine construction receipt"): return
	var accepted: Dictionary = actual[0]
	check(result.sequence == accepted.sequence and result.paid == accepted.cash_paid and result.goods == accepted.treasury_goods_used
		and result.market_goods == accepted.market_goods_used, "cash and materials agree with the receipt")
	check(result.has("first_output_day") and result.first_output_day >= result.get("due", result.start) and result.has("now"), "capacity and local employment follow construction")
	check(result.has("opinion") and result.topic == "work", "preserved the original employment advice")
	await process_frame
	view.open()
	view._tab(2)
	view.scroll.scroll_vertical = 0
	await process_frame
	await process_frame
	check(result.get("ordered_units", 0) == 1 and result.get("accepted_units", 0) == 1 and result.get("completed_units", 0) == 1,
		"the treasury receipt and the completed order identify the same unit")
	await capture("council-outcome")
	if result.status == "check_sales":
		check(result.has("followup") and book.frame.records.any(func(r): return r.kind == "sales" and r.origin == result.id),
			"market opportunity links back to the original order")
		var market: Button
		for button in view.page.find_children("*", "Button", true, false):
			if button.get_meta("route", "") == "market":
				market = button
				break
		if is_instance_valid(market): view.scroll.ensure_control_visible(market)
		if not await _click_button(market, "follow the sales reminder to market"): return
		check(dossier.current_chapter() == "market" and dossier.scope_cell() == home, "follow-up points at the local market")
		ui.close_country_panel()

func verify_journey() -> void:
	if OS.get_environment("PK_COUNCIL_PLAYTEST") == "1":
		check(playtest_saved, "playtest save produced")
		return
	check(not received.is_empty(), "reached the save checkpoint")
	check(restored_session, "ordinary campaign resumed from an isolated journey save")
