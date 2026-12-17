extends SceneTree
## Uses the actual new-game flow, committed offer, selection command and HUD.
var failures := 0
var captures := OS.get_environment("PK_FAMILY_CAPTURE_DIR")
var game: Node
var received := []
var sent_targets := PackedInt32Array()

func _initialize() -> void: call_deferred("run")
func check(ok: bool, label: String) -> bool:
	print("[", "PASS" if ok else "FAIL", "] ", label)
	if not ok: failures += 1
	return ok

func capture(label: String) -> void:
	if captures.is_empty() or DisplayServer.get_name() == "headless": return
	DirAccess.make_dir_recursive_absolute(captures)
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(captures.path_join(label + ".png")) == OK, label)

func run() -> void:
	while not root.has_node("GameFlow"): await root.child_entered_tree
	var flow := root.get_node("GameFlow")
	if not flow.is_node_ready(): await flow.ready
	await process_frame
	root.get_node("GameSettings/MobileUIScaling").call("configure", 100)
	var resolution := OS.get_environment("PK_JOURNEY_RESOLUTION")
	root.size = {"1920x1080": Vector2i(1920, 1080), "2560x1440": Vector2i(2560, 1440)}.get(resolution, Vector2i(1280, 720))
	var config := NewGameConfig.create_default()
	var level := OS.get_environment("PK_JOURNEY_DIFFICULTY")
	if not level.is_empty():
		if not level.is_valid_int() or int(level) < 0 or int(level) >= WorldDifficulty.COUNT:
			check(false, "unknown journey difficulty")
			quit(1)
			return
		config.base.difficulty = int(level)
	print("JOURNEY difficulty=%d viewport=%s" % [config.base.difficulty, root.size])
	config.base["initial_seed"] = 20260727
	config.base["map_width"] = 40
	config.base["map_height"] = 28
	config.country["foreign_count"] = 0
	if not await launch_world(flow, config):
		quit(1)
		return
	var runtime: WorldRuntimeHost = game.get_node("RuntimeHost")
	await exercise(runtime)
	var saves := OS.get_environment("PK_SAVE_DIR").replace("\\", "/").simplify_path()
	if not received.is_empty() and saves.is_absolute_path() and saves.get_file().begins_with("journey"):
		if check(not DirAccess.dir_exists_absolute(saves) or DirAccess.get_files_at(saves).is_empty(), "dedicated empty journey save directory"):
			await reload_house(flow)
	verify_journey()
	var closed: Dictionary = await flow._close_world_sessions()
	check(closed.get("ok", false), "world session closes cleanly")
	await preload("res://scripts/game/loading_resource_request.gd").wait_for_pending(self)
	if is_instance_valid(game):
		game.queue_free()
		await game.tree_exited
	await process_frame
	print("family player journey: %d failures" % failures)
	quit(int(failures != 0))

func launch_world(flow: Node, config: NewGameConfig) -> bool:
	flow.set("_pending_request", {"kind":"new_game", "config":config.to_dictionary()})
	game = (load("res://scenes/player_game.tscn") as PackedScene).instantiate()
	game.visual_quality = 0
	var runtime: WorldRuntimeHost = game.get_node("RuntimeHost")
	root.add_child(game)
	current_scene = game
	await runtime.world_ready
	while not runtime.is_runtime_ready_for_ticks(): await process_frame
	return true

func verify_journey() -> void:
	pass # Longer scenarios may require additional checkpoints before teardown.

func exercise(runtime: WorldRuntimeHost) -> void:
	var clock := game.get_node("WorldClock") as WorldClock
	var ui := game.get_node("UI") as GameUIManager
	var board = ui.family_board()
	var marker = game._decision_markers._family_marker
	var until := Time.get_ticks_msec() + 10000
	while not marker.is_visible_in_tree() and Time.get_ticks_msec() < until: await process_frame
	if not check(marker.shown and marker.is_visible_in_tree(), "map decision marker is actionable"): return
	var offer: Dictionary = runtime.player_confirmation_view().get("family_offer", {}).duplicate(true)
	if not check(offer.get("candidates", []).size() == 3, "real world publishes three opening candidates"): return
	board.founded.connect(func(card, cell): received.append([card.stable_id, cell]))
	clock.pause(false)
	marker.pressed.emit()
	check(clock.paused, "opening family cards pauses the running clock")
	await process_frame
	var dialog := ui._family_founding_dialog as FamilyFoundingDialog
	dialog.set_collapsed(true, false)
	check(not clock.paused, "collapsing family cards resumes the clock we paused")
	dialog._collapsed_entry.pressed.emit()
	check(clock.paused, "expanding family cards pauses the clock again")
	dialog.reveal_all()
	await process_frame
	for item in dialog._cards:
		check(not item._card_back.visible and item._margin.modulate.a == 1.0 and item.modulate.a > 0.0,
			"skip reveals illustrated face, not just active controls")
		check(item._effect_preview.get_parsed_text().contains("Ⅰ档预览"), "new house distinguishes first-tier rules from current gains")
	await capture("01-opening")
	if not check(dialog.is_offer_open() and not dialog.is_collapsed() and dialog._cards[0].choose_button().is_visible_in_tree() and not dialog._cards[0].choose_button().disabled, "marker opens visible actionable cards"): return
	for item in dialog._cards:
		check(dialog._cards_scroll.get_global_rect().encloses(item.choose_button().get_global_rect()), "choice fits without scrolling")
	var card = dialog._cards[0]
	var expected := int(offer.candidates[0].stable_id)
	card.choose_button().pressed.emit()
	var limit := Time.get_ticks_msec() + 30000
	while received.is_empty() and clock.day_index() < 8 and Time.get_ticks_msec() < limit:
		await process_frame
	print("journey day=", clock.day_index(), " receipt=", received, " waiting=", board.waiting.keys())
	clock.pause(true)
	check(received == [[expected,offer.cell]], "one confirmation only after publication")
	while dialog.visible and Time.get_ticks_msec() < limit: await process_frame
	if not check(not dialog.visible, "confirmation exits before next interaction"): return
	board.open_registry()
	var book = board.registry
	while book.rows.is_empty() and Time.get_ticks_msec() < limit: await process_frame
	if not check(not book.rows.is_empty() and book.rows[0].stable_id == expected, "national roster contains selected house"): return
	check(book.rows[0].name == card._title.text, "same house name on card and in national register")
	var base_rule := String(book.controls[0].abilities.text)
	check(base_rule.contains("基础档") and base_rule.contains("8%") and base_rule.contains("3%")
		and not base_rule.contains("解锁"), "unpromoted London modifier and cost are shown as a base rule")
	await capture("02-national")
	book.choose(0,"钉选")
	book.hide()
	await process_frame
	check(board.pins.has(expected), "pin survives closing the register")
	check(board.pins[expected].label.text.contains(base_rule), "pinned branch keeps the same base rule")
	await capture("03-pin")
	board.open_registry()
	var camera := game.get_node("MapCamera") as MapCamera
	var origin := camera.global_position
	var zoom_before := camera.zoom
	book.query.text = book.rows[0].name
	book.reset_filter(0)
	var renderer = ui._diagnostics_source.get_renderer()
	var lens_before := bool(renderer.resource_visual_lens_enabled())
	book.choose(0,"布局")
	await process_frame
	var planner = ui._colonization_panel
	check(planner.visible and planner._source_filter == offer.cell, "dispatch opens at the chosen source")
	var traits: RichTextLabel = planner._state.preview_trait_summary
	var effects: RichTextLabel = planner._state.preview_effect_summary
	while (traits.text.contains("读取中") or effects.text.contains("读取中")) and Time.get_ticks_msec() < limit: await process_frame
	check(not traits.text.contains("读取中") and not effects.text.contains("读取中") and not effects.text.is_empty(), "planning reads actual traits and effects")
	planner._plans.activate(100001)
	await process_frame
	var frame := MapDrawnFrame.for_map(ui._map)
	var route = ui._colonization_route
	print("family dates: clock=", clock.day_index(), " economic=", board.last_view.day, " committed=", board.last_view.get("read_view_day"), " drawn=", frame.day, " overlay=", route._registry_day)
	check(frame.valid and route._registry_day == frame.day and route._locations.has(offer.cell), "family distribution matches the drawn map day and city")
	var source_key := "%d:%d" % [offer.cell, book.rows[0].family_handle]
	var branch_row := planner._quote_row_refs.get(source_key) as ColonizationFamilyRow
	var effect_name := String(book.rows[0].names[0])
	planner._search.text = effect_name
	planner._search.text_changed.emit(effect_name)
	check(branch_row != null and branch_row.visible and branch_row._crest_id == expected
		and branch_row._effect.text.contains(effect_name), "same-day dispatch search and crest match the original card")
	check(branch_row != null and branch_row.get_global_rect().encloses(branch_row._crest.get_global_rect()),
		"compact crest fits inside dispatch row")
	var preview_seal := planner.get_node_or_null("%PreviewHouseCrest") as Control
	check(preview_seal != null and preview_seal.is_visible_in_tree() and preview_seal.get("shield") == branch_row._crest.shield
		and preview_seal.get("charge") == branch_row._crest.charge, "preview and list use the same family seal")
	check(effects.get_parsed_text().contains("基础档") and not effects.get_parsed_text().contains("解锁")
		and branch_row._effect.text.contains("基础档"), "dispatch shows base terms rather than a false lock")
	await capture("04a-source-search")
	for line: Label in [branch_row._effect, branch_row._population]:
		var width := line.get_theme_font("font").get_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, -1, line.get_theme_font_size("font_size")).x
		check(width <= line.size.x, "effect and dispatch count fit without clipping: " + line.text)
	planner._search.clear()
	planner._search.text_changed.emit("")
	ui.notify_committed_day()
	check(not board.is_processing(), "paused map does not poll the next uncommitted calendar day")
	var slip: Dictionary = board.pins[expected]
	check(not planner._state.family_step_label.is_visible_in_tree() and planner._preview_title.is_visible_in_tree()
		and not planner._state.family_step_icon.is_visible_in_tree(),
		"the route does not repeat the selected preview title")
	check(not slip.label.is_visible_in_tree() and not slip.node.get_node("Column/Bar/Plan").is_visible_in_tree(),
		"matching source pin rests while the full rule is already visible")
	var stock := slip.node.get_theme_stylebox("panel") as StyleBoxTexture
	check(stock != null and stock.texture == preload("res://assets/ui/family_folio/pin_slip.webp"),
		"pin uses unruled stock without a register divider through its text")
	await capture("04-plan")
	var hover_card: CellHoverCard = ui._cell_hover_card
	var anchor := Vector2(board.get_global_rect().position.x - 48.0, board.get_global_rect().position.y + 8.0)
	var safe: Rect2 = ui.map_safe_area()
	check(safe.has_point(anchor) and hover_card.debug_show_cell(offer.cell, anchor), "real dispatch hover can open beside the pin")
	check(hover_card.visible and hover_card.get_node("Paper").visible and safe.encloses(hover_card.get_global_rect())
		and not hover_card.get_global_rect().intersects(board.get_global_rect())
		and not hover_card.get_global_rect().has_point(anchor), "hover leaves the paper pin and pointed hex unobstructed")
	hover_card.dismiss(true)
	slip.title.pressed.emit()
	check(slip.label.is_visible_in_tree() and slip.label.text.contains(base_rule), "can reopen a resting pin")
	slip.title.pressed.emit()
	check(not board.get_global_rect().intersects(planner.get_global_rect()), "pin avoids planning panel")
	if OS.get_environment("PK_FAMILY_DISPATCH") == "1":
		planner._state.resource_lens_button.button_pressed = not lens_before
		await process_frame
		check(renderer.resource_visual_lens_enabled() != lens_before and board.pins.has(expected), "resource lens toggled while pinned")
		await compare_targets(ui, planner, offer.cell, expected, clock)
		check(renderer.resource_visual_lens_enabled() != lens_before and board.pins.has(expected), "dispatch preserves resource lens and pin")
		planner.begin_target_selection()
	camera.global_position += Vector2(60, 0)
	check(ui.dismiss_overlay_menu() and planner.visible and not planner.is_target_picking(), "first back only cancels temporary picking")
	check(ui.dismiss_overlay_menu() and not planner.visible, "second back exits planning")
	await process_frame
	await process_frame
	check(camera.global_position.is_equal_approx(origin) and camera.zoom.is_equal_approx(zoom_before), "restore pre-planning camera without rewinding commands")
	check(renderer.resource_visual_lens_enabled() == lens_before, "restore original resource lens")
	check(book.visible and book.query.text == book.rows[0].name, "return to the filtered national register")
	if OS.get_environment("PK_FAMILY_DISPATCH") == "1":
		await archive_return(ui, book, expected)
	book.hide()

func archive_return(ui: GameUIManager, book, stable: int) -> void:
	book.choose(0, "档案")
	var workspace := ui._right_panel._family_workspace as FamilyWorkspace
	var until := Time.get_ticks_msec() + 5000
	while not workspace.is_visible_in_tree() and Time.get_ticks_msec() < until: await process_frame
	if not check(workspace.is_visible_in_tree() and workspace._model.get("actions", {}).get("stable_id") == stable, "open the same family dossier from the registry"): return
	var pins := ui.family_board() as Control
	check(workspace._title.text == book.filtered[0].name, "published family name matches dossier and register")
	var toggle := workspace._pin_button
	check(toggle.is_visible_in_tree() and toggle.text == "取消钉选" and workspace.get_global_rect().encloses(toggle.get_global_rect()),
		"dossier reflects registry pin even when the board is tucked away")
	toggle.pressed.emit()
	check(not ui.family_board().pins.has(stable) and toggle.text == "钉选", "dossier unpins without leaving the archive")
	toggle.pressed.emit()
	check(ui.family_board().pins.has(stable) and toggle.text == "取消钉选", "dossier restores a pin before entering layout")
	var positions := {}
	for page in FamilyWorkspace.PAGE_ORDER:
		workspace.select_page(page, false)
		await process_frame
		await process_frame
		workspace._page_scroll.scroll_vertical = 75
		positions[page] = workspace._page_scroll.scroll_vertical
		check(not pins.is_visible_in_tree() or not pins.get_global_rect().intersects(workspace.get_global_rect()),
			"pinned HUD does not cover dossier page %s" % page)
	print("dossier offsets=", positions)
	await capture("04d-dossier")
	var action: Button
	for button in workspace.find_children("*", "Button", true, false):
		if button.text == "从此城派遣家族" and button.is_visible_in_tree(): action = button
	if not check(action != null and not action.disabled, "dispatch is available from the real branch page"): return
	action.pressed.emit()
	await process_frame
	var panel := ui._colonization_panel as ColonizationPlannerPanel
	if not check(panel.visible and not workspace.is_visible_in_tree(), "plan over the branch page"): return
	check(pins.is_visible_in_tree() and ui.family_board().pins.has(stable), "resume pins on dispatch without re-pinning")
	if panel.is_target_picking(): ui.dismiss_overlay_menu()
	ui.dismiss_overlay_menu()
	await process_frame
	await process_frame
	check(not pins.is_visible_in_tree() or not pins.get_global_rect().intersects(workspace.get_global_rect()),
		"restoring branch page also protects its tabs")
	check(workspace.is_visible_in_tree() and workspace.current_page() == "branches", "restore branch page after planning")
	for page in FamilyWorkspace.PAGE_ORDER:
		workspace.select_page(page, false)
		await process_frame
		await process_frame
		check(workspace._page_scroll.scroll_vertical == positions[page], "restore scroll on %s: %d / %d" % [page, workspace._page_scroll.scroll_vertical, positions[page]])

func compare_targets(ui: GameUIManager, planner: ColonizationPlannerPanel, source: int, stable: int, clock: WorldClock) -> void:
	var targets := PackedInt32Array()
	for direction in 6:
		var cell: int = ui._map.neighbor_index(source, direction)
		if cell < 0 or not ui._map.explored_arr[cell]: continue
		planner.begin_target_selection()
		planner.handle_map_cell(cell)
		var until := Time.get_ticks_msec() + 5000
		await process_frame
		while not planner._pending_quote_reads.is_empty() and Time.get_ticks_msec() < until: await process_frame
		print("target=", cell, " current=", planner._target_cell, " valid=", planner._detail_valid,
			" disabled=", planner._start.disabled, " feedback=", planner._feedback.text, " pending=", planner._pending_quote_reads.keys())
		if not planner._detail_valid or planner._target_cell != cell: continue
		var quote: Dictionary = planner._selected_quote
		if not check(quote.get("placement", {}).get("stable_id") == stable and quote.target_cell == cell, "target has a current signed quote"): return
		var layer := ui._colonization_route as ColonizationRouteLayer
		check(layer._route == quote.route_cells and not layer._route.is_empty() and layer._placement.get("stable_id") == stable
			and layer._placement.get("target_cell") == cell, "real map receives the selected route and only its placement")
		planner._population.value = 2
		while planner._pending_quote_reads.has(&"detail") and Time.get_ticks_msec() < until: await process_frame
		if not check(planner._detail_valid and planner._population.value == 2, "quote for two before saving this draft"): return
		planner._plans.activate(0)
		targets.append(cell)
		if targets.size() == 2: break
	check(targets.size() == 2 and planner._plans.plans.size() == 2, "compare two real targets and retain two drafts")
	await capture("04b-quote")
	if planner._plans.plans.size() != 2: return
	var token: int = planner._selected_quote.quote_token
	var focused := int(planner._target_cell)
	var menu = planner._plans
	var overlay := ui._colonization_route as ColonizationRouteLayer
	var repaints := [0]
	var count_draw := func(): repaints[0] += 1
	overlay.draw.connect(count_draw)
	for mode in [2, 3, 0]:
		menu.activate(100000 + mode)
		await process_frame
		var presented := MapDrawnFrame.for_map(ui._map)
		check(overlay._overlay == mode and overlay._placement.day == presented.day
			and overlay._placement.target_cell == focused and overlay._placement.stable_id == stable
			and planner._selected_quote.quote_token == token and planner._detail_valid and menu.placement.visible,
			"layer %d compares the same displayed day, branch and signed target" % mode)
		if mode != 0:
			await capture("04b-layer-%d" % mode)
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				var before := int(repaints[0])
				var camera := overlay.get_canvas_transform()
				var start := Time.get_ticks_usec()
				for i in 24: await RenderingServer.frame_post_draw
				print("[layer-draw] layer=", mode, " frames=24 usec=", Time.get_ticks_usec()-start, " draws=", repaints[0]-before)
				check(camera == overlay.get_canvas_transform() and repaints[0] == before,
					"stationary overlay does not rebuild projection on the route animation timer")
		elif DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var initial_phase := overlay._phase
			var prior := int(repaints[0])
			for i in 12: await RenderingServer.frame_post_draw
			check(overlay._phase > initial_phase and (overlay._reduced_motion or repaints[0] > prior),
				"return to the route layer resumes its animated path unless motion is reduced")
	overlay.draw.disconnect(count_draw)
	menu.show_popup()
	await process_frame
	var popup: PopupMenu = menu.get_popup()
	check(popup.visible and popup.get_item_text(0) == "移除此项" and "2人" in popup.get_item_text(1)
		and "需重新报价" in popup.get_item_text(1) and "可派遣" in popup.get_item_text(2), "draft menu shows only current signed route as ready")
	await capture("04ba-drafts")
	popup.hide()
	await process_frame
	if check(menu.has_method("hover_cell"), "planner supports hover comparison"):
		var hidden := ui._map.explored_arr.find(0)
		if hidden >= 0:
			ui._cell_hover_card.hover_cell_changed.emit(hidden)
			check(menu._hover_key.is_empty() and menu._hover_timer.is_stopped() and not menu.hover_note.visible, "no placement request outside visibility")
		ui._cell_hover_card.hover_cell_changed.emit(targets[1])
		ui._cell_hover_card.hover_cell_changed.emit(targets[0])
		var until := Time.get_ticks_msec() + 5000
		while not menu.hover_note.visible and Time.get_ticks_msec() < until: await process_frame
		check(menu.hover_note.visible and menu.hover_target == targets[0], "latest hover has separate published preview")
		check(planner._target_cell == focused and planner._selected_quote.quote_token == token and planner._detail_valid, "hover never replaces signed selection")
		await capture("04bb-hover")
		ui._cell_hover_card.hover_cell_changed.emit(-1)
		check(not menu.hover_note.visible and menu.placement.visible, "leaving map restores fixed comparison")
	for index in [1, 0]:
		if index == 0:
			planner._tabs.tab_selected.emit("expeditions")
			var settle_by := Time.get_ticks_msec() + 5000
			while planner._expedition_row_refs.is_empty() and Time.get_ticks_msec() < settle_by: await process_frame
			if not check(planner._current_tab == "expeditions" and not planner._expedition_row_refs.is_empty(),
				"progress page lists the first committed expedition"): return
			check(not menu.placement.visible and not menu.hover_note.visible and not planner._feedback.visible,
				"progress does not repeat the ready row or a previous target comparison")
			var board = ui.family_board()
			# An expedition row can arrive while the renderer still presents day 1.
			# Check the activation against the actual day-2 registry, not the order receipt.
			var drawn := MapDrawnFrame.for_map(ui._map)
			var duplicate_banner := false
			while (not drawn.valid or drawn.day < 2 or board.last_view.day != drawn.day) and Time.get_ticks_msec() < settle_by:
				duplicate_banner = duplicate_banner or board.notice.visible
				await process_frame
			var records: Array = board.history.filter(func(line): return "享乐主义" in line)
			check(drawn.valid and drawn.day >= 2 and board.last_view.day == drawn.day
				and board.last_view.branches[0].build.applied_keys.has("family.effect.hedonism")
				and board.pins[stable].label.is_visible_in_tree() and "已生效" in board.pins[stable].label.text
				and not duplicate_banner and not board.notice.visible and records.size() == 1 and records[0].count("伦敦") == 1 and "第2日" in records[0],
				"expanded pin replaces duplicate activation banner but keeps the dated record")
			await capture("04bc-progress")
			print("progress before pick: ", planner._selected_quote.get("family_handle"), " target=", planner._target_cell, " notes=",planner._plans.plans.size(), " token=",token)
			ui.show_cell_panel(ui._map.cell_at(targets[0]))
			var pick_by := Time.get_ticks_msec() + 5000
			while (planner._target_cell != targets[0] or not planner._detail_valid) and Time.get_ticks_msec() < pick_by: await process_frame
			print("progress after pick: ", planner._current_tab, " target=", planner._target_cell, " wanted=",targets[0],
				" notes=",planner._plans.plans.size(), " token=",planner._selected_quote.get("quote_token"), " valid=",planner._detail_valid,
				" house=",planner._selected_quote.get("placement", {}).get("stable_id"), " wanted=",stable, " pending=",planner._pending_quote_reads.keys(), " message=", planner._feedback.text)
			if not check(planner._current_tab == "quotes" and planner._target_cell == targets[0]
				and planner._detail_valid and planner._selected_quote.get("placement", {}).get("stable_id") == stable
				and planner._selected_quote.get("quote_token") != token and planner._plans.plans.size() == 2,
				"map click from progress restores the same house with a new target quote and both notes"): return
			if not check(planner.get_node("%PreviewQuickRead").is_visible_in_tree()
				and not planner._state.preview_state_pill.visible and not planner._state.preview_effect_summary.text.is_empty(),
				"progress returns to branch abilities before draft restore"): return
			if not check("可派 %d/" % planner._selected_quote.maximum_population in planner._state.preview_origin.text,
				"retarget displays the dispatch allowance from the new quote"): return
			if not check(planner.get_node("%PreviewHouseCrest").is_visible_in_tree()
				and not planner._state.preview_crest.is_visible_in_tree(), "retarget shows only the stable house seal"): return
			await capture("04bd-retarget")
			planner._population.value = 3
			if not check(planner._population.value == 3, "different count before reopening saved draft"): return
			planner._plans.activate(1)
			var due := Time.get_ticks_msec() + 5000
			while (planner._target_cell != targets[index] or not planner._detail_valid) and Time.get_ticks_msec() < due: await process_frame
		print("restored=", planner._target_cell, " expected=", targets[index], " feedback=", planner._feedback.text, " quote=", planner._detail_valid)
		if not check(planner._detail_valid and planner._target_cell == targets[index], "draft restores a fresh quote"): return
		if not check(planner._population.value == 2, "saved party size restored without manual correction"): return
		var deadline := Time.get_ticks_msec() + 5000
		await process_frame
		while planner._start.disabled and Time.get_ticks_msec() < deadline: await process_frame
		if not check(not planner._start.disabled and planner._selected_quote.get("placement", {}).get("stable_id") == stable, "quote valid for same house"): return
		planner._start.pressed.emit()
		clock.pause(false)
		var end_day := clock.day_index() + 4
		var seen := false
		while not seen and clock.day_index() < end_day and Time.get_ticks_msec() < deadline:
			await process_frame
			var page: Dictionary = planner._controller.get_family_expeditions(0, 128)
			seen = page.get("target_cells", PackedInt32Array()).has(targets[index])
		clock.pause(true)
		print("dispatch ", index, " seen=", seen, " message=", planner._feedback.text)
		if not check(seen and planner.visible, "dispatch is published without closing layout"): return
		sent_targets.append(targets[index])
	await capture("04c-dispatched")

func reload_house(flow: Node) -> void:
	var before = game.get_node("UI").family_board().last_view.branches[0].duplicate(true)
	var save: Dictionary = await root.get_node("GameSave").request_manual_save("manual_1")
	if not check(save.get("ok", false), "save committed house: " + str(save.get("code", ""))): return
	var previous := game.get_instance_id()
	var issues: Array[Dictionary] = []
	var failed := func(issue): issues.append(issue)
	flow.player_start_failed.connect(failed)
	var started: Dictionary = flow.begin_load_game("manual_1")
	if not check(started.get("ok", false), "load through GameFlow"): return
	while issues.is_empty():
		if current_scene is PlayerGame and current_scene.get_instance_id() != previous:
			game = current_scene
			var host: WorldRuntimeHost = game.get_node("RuntimeHost")
			if host.is_runtime_ready_for_ticks() and not flow.session().is_empty(): break
			if host.session_report().state in ["FAULTED", "CLOSING", "CLOSED"]:
				issues.append(host.session_report())
				break
		await process_frame
	flow.player_start_failed.disconnect(failed)
	if not check(issues.is_empty(), "restore player world " + str(issues)): return
	var restored_host := game.get_node("RuntimeHost") as WorldRuntimeHost
	var worker := restored_host.get_generator().get_runtime_thread_report()
	check(restored_host._web_worker_start_ok, "restored executor active: " + str(worker.get("fault_code", "")))
	var board = game.get_node("UI").family_board()
	check(board.pins.is_empty() and board.history.is_empty(), "load clears local pins and silent baseline")
	board.open_registry()
	var until := Time.get_ticks_msec() + 10000
	while board.registry.rows.is_empty() and Time.get_ticks_msec() < until: await process_frame
	if not check(board.registry.rows.size() == 1, "restored registry has one starter house"): return
	var restored: Dictionary = board.registry.rows[0]
	for field in ["stable_id", "branch_id", "cell", "effect_keys", "trait_names", "build"]:
		check(restored[field] == before[field], "restored " + field)
	await capture("05-reloaded")
	if not restored_host._web_worker_start_ok or sent_targets.is_empty(): return
	var ui := game.get_node("UI") as GameUIManager
	var page: Dictionary = ui._player_controller.get_family_expeditions(0, 128)
	var deadline := Time.get_ticks_msec() + 10000
	while page.get("read_view_pending", false) and Time.get_ticks_msec() < deadline:
		await process_frame
		page = ui._player_controller.get_family_expeditions(0, 128)
	var targets: PackedInt32Array = page.get("target_cells", PackedInt32Array())
	for cell in sent_targets: check(targets.count(cell) == 1, "exactly one restored expedition to %d" % cell)
	var clock := game.get_node("WorldClock") as WorldClock
	var start_day := int(board.last_view.day)
	clock.pause(false)
	while board.last_view.get("day", -1) < start_day + 5 and Time.get_ticks_msec() < deadline: await process_frame
	clock.pause(true)
	check(board.last_view.get("day", -1) >= start_day + 5, "restored worker commits five more economic days")
	var current: Dictionary = board.registry.rows[0]
	check(current.build.get("applied_keys", []).has("family.effect.hedonism"), "executor publishes acknowledged London effect after reload")
	var entry: Dictionary = board.registry.controls[0]
	check(entry.abilities.text.contains("已生效 · 享乐主义") and entry.abilities.text.contains("8%")
		and entry.abilities.text.contains("3%") and not entry.progress.text.contains("享乐主义"),
		"registry identifies the active effect by name once beside its benefit and cost")
	board.registry.state.select(3)
	board.registry.reset_filter(0)
	check(board.registry.filtered.size() == 1 and board.registry.filtered[0].stable_id == restored.stable_id,
		"active filter includes the unpromoted London house without combo stacks")
	await capture("06-active")
