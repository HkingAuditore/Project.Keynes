extends "res://tests/game/clan_guide_journey_test.gd"

var ui: GameUIManager
var player: PlayerController
var clock: WorldClock
var guide
var book


func _bind_session() -> void:
	ui = game.get_node("UI")
	player = game.get_node("PlayerController")
	clock = game.get_node("WorldClock")
	guide = player.clan_guide
	book = ui.get_node("UIRoot/ModalLayer/ClanGuideBook")


func enter_chapter(index: int) -> bool:
	return check(guide.chapter() == index, "continuous chapter " + str(index))


func capture(label: String) -> void:
	if not captures.is_empty() and DisplayServer.get_name() != "headless":
		await create_timer(0.36).timeout
		await super.capture(label)


func isolated_save_root() -> bool:
	var directory := OS.get_environment("PK_SAVE_DIR").replace("\\", "/").simplify_path()
	var repository = root.get_node("GameSave").dawn_repository("")
	return check(directory.is_absolute_path() and repository._save_dir == directory,
		"journey uses an isolated PK_SAVE_DIR")


func launch_world(_flow: Node, _config: NewGameConfig) -> bool:
	if not isolated_save_root(): return false
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	menu._diagnostics_panel.dismiss_modal()
	await create_timer(0.5).timeout
	await capture("dawn-menu")
	if not await _click_button(menu.get_node("%DawnButton"), "tutorial menu"): return false
	await create_timer(0.5).timeout
	await capture("dawn-start")
	if not await _click_button(menu._load_slots.get_child(0), "start campaign"): return false
	var deadline := Time.get_ticks_msec() + 45000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if current_scene is PlayerGame and current_scene.has_node("UI/UIRoot/ModalLayer/ClanGuideBook") and current_scene.get_node("RuntimeHost").is_runtime_ready_for_ticks():
			game = current_scene
			return true
	return check(false, "teaching world opens")


func exercise(_runtime: WorldRuntimeHost) -> void:
	_bind_session()
	var deadline := Time.get_ticks_msec() + 15000
	while (ui._loading_overlay.visible or not player.family_founding_locked()) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(guide.dawn and book.card.visible, "tutorial active")
	check(ui._map.cell_at(guide.home).has_river, "river settlement")
	await process_frame
	await root.get_node("GameSave").wait_for_pending_io()
	await capture("opening")
	await book._locate()
	await process_frame
	var dialog := ui._family_founding_dialog
	dialog.reveal_all()
	if not await _click_button(dialog._cards[0].choose_button(), "choose founding family"): return
	while player.family_founding_locked() and Time.get_ticks_msec() < deadline:
		await process_frame
	await root.get_node("GameSave").wait_for_pending_io()
	await book._locate()
	await process_frame
	book.coach._advance()
	ui.pause_toggled.emit(false)
	ui.speed_selected.emit(4.0)
	await process_frame
	await root.get_node("GameSave").wait_for_pending_io()
	if not await enter_chapter(1): return
	for step in ["population", "resources", "build"]:
		if not check(guide.current().id == step, "reached " + step): return
		await book._locate()
		deadline = Time.get_ticks_msec() + 5000
		var target := Routes.target(ui,guide,step)
		while (target == null or not target.is_visible_in_tree() or (step == "build" and not target is Button)) and Time.get_ticks_msec() < deadline:
			await process_frame
			target = Routes.target(ui,guide,step)
		if not check(target != null and target.is_visible_in_tree(), "target " + step): return
		await capture(step)
		if step != "build":
			book.coach._advance()
		else:
			await create_timer(0.35).timeout
			if not await _click_button(Routes.target(ui, guide, "build"), "invest in recommended industry"): return
	clock.pause(false)
	deadline = Time.get_ticks_msec() + 20000
	while guide.built_cell < 0 and Time.get_ticks_msec() < deadline:
		await process_frame
	await book._locate()
	deadline = Time.get_ticks_msec() + 22000
	while not guide.completed.has("production") and Time.get_ticks_msec() < deadline:
		await process_frame
	check(guide.completed.has("production"), "real output")
	await root.get_node("GameSave").wait_for_pending_io()
	if not guide.completed.has("production"): return
	clock.pause(true)
	await capture("harvest")
	book.coach._to_market()
	for id in ["market", "consumer", "treasury", "tax", "review", "technology", "dispatch", "land", "settlement", "politics", "district"]:
		var starts := {"market":2, "treasury":3, "technology":4, "politics":5}
		if starts.has(id) and not await enter_chapter(starts[id]): return
		if not check(guide.current().id == id, "reached " + id + " got " + guide.current().id): return
		await book._locate()
		await process_frame
		await process_frame
		await root.get_node("GameSave").wait_for_pending_io()
		await capture(id)
		var until := Time.get_ticks_msec() + 6000
		match id:
			"tax":
				while Routes.default_tax_editor(ui) == null and Time.get_ticks_msec() < until: await process_frame
				var spin := Routes.default_tax_editor(ui)
				if not check(spin != null, "tax editor"): return
				var field := spin.get_line_edit()
				field.grab_focus()
				field.text = "9"
				field.text_submitted.emit(field.text)
				field.release_focus()
			"technology":
				var country = player._country_facade
				var handle := player.get_player_country_handle()
				var first: int = country.native_catalog().technology_ids.find("tech.early_knowledge_institution")
				var tech = ui._country_panel._technology_workspace
				while tech._selected_technology != first and Time.get_ticks_msec() < until: await process_frame
				if not await _click_button(tech._detail._action, "research thinking"): return
				clock.pause(false)
				until = Time.get_ticks_msec() + 20000
				while not country.has_completed_technology(handle,first) and Time.get_ticks_msec() < until: await process_frame
				while tech._selected_technology != guide.war_bands and Time.get_ticks_msec() < until: await process_frame
				if not check(tech._selected_technology == guide.war_bands, "focus unlocked technology"): return
				if not await _click_button(tech._detail._action, "research war bands"): return
			"dispatch":
				var planner := ui._colonization_panel
				while planner._quote_row_refs.is_empty() and Time.get_ticks_msec() < until: await process_frame
				if not check(not planner._quote_row_refs.is_empty(), "a family can settle"): return
				planner._quote_row_refs.values()[0].pressed.emit()
				planner.begin_target_selection()
				while book.coach.candidate_cells.size() < 2 and Time.get_ticks_msec() < until: await process_frame
				if not check(book.coach.candidate_cells.size() == 2, "two explored destinations " + str(book.coach.candidate_cells)): return
				await capture("valley-destinations")
				planner.handle_map_cell(book.coach.candidate_cells.keys()[0])
				until = Time.get_ticks_msec() + 5000
				while not planner._detail_valid and Time.get_ticks_msec() < until: await process_frame
				planner._population.value = 1
				while planner._start.disabled and Time.get_ticks_msec() < until: await process_frame
				if not check(not planner._start.disabled, "dispatch quote ready"): return
				planner._start.pressed.emit()
			"land": pass
			"district":
				var view: Dictionary = player.get_country_districts_snapshot()
				if not check(player.request_command(&"country.admin.district.rename", {"district_id":view.districts[0].district_id, "display_name":"河谷"}).ok, "admitted country.admin.district.rename"): return
			_:
				while not book.coach._seen() and Time.get_ticks_msec() < until: await process_frame
				if not check(book.coach._seen(), "visible " + id + str(book.status)): return
				book.coach._advance()
				if id == "consumer": book.coach._decide("treasury")
				continue
		clock.pause(false)
		until = Time.get_ticks_msec() + 35000
		while not guide.completed.has(id) and Time.get_ticks_msec() < until:
			await process_frame
		if id == "tax":
			clock.pause(false)
			while not guide.evidence.has("after_tax") and Time.get_ticks_msec() < until: await process_frame
		clock.pause(true)
		if id == "land": ui._colonization_panel.close_panel()
		if not check(guide.completed.has(id), "confirmed "+id): return
		await root.get_node("GameSave").wait_for_pending_io()
	await book._locate()
	if player.ideology_offer_eligibility().get("can_draw", false):
		if not check(player.request_command(&"ideology.offer").ok, "admitted ideology.offer"): return
		clock.pause(false)
		deadline = Time.get_ticks_msec() + 5000
		while player.ideology_draw_phase() != "presenting" and Time.get_ticks_msec() < deadline: await process_frame
		var snapshot: Dictionary = player._ideology_facade.snapshot(player.get_player_country_handle())
		if not check(player.request_command(&"ideology.choose", {"offer_generation":snapshot.offer_generation,"choice_index":0}).ok, "admitted ideology.choose"): return
		clock.pause(false)
		deadline = Time.get_ticks_msec() + 5000
		while guide.current().id == "ideology" and Time.get_ticks_msec() < deadline: await process_frame
	if not check(guide.completed.has("ideology"), "idea choice confirmed"): return
	if not await enter_chapter(6): return
	await book._locate()
	await process_frame
	await process_frame
	await root.get_node("GameSave").wait_for_pending_io()
	if not check(book.coach._seen(), "military tab"): return
	book.coach._advance()
	var military = player._military_facade()
	var handle: int = player.get_player_country_handle()
	var conscript: int = military.unit_ids().find("conscript")
	if not check(guide.current().id == "lodge", "ready to build lodge"): return
	await book._locate()
	deadline = Time.get_ticks_msec() + 5000
	while not Routes.target(ui,guide,"lodge") is Button and Time.get_ticks_msec() < deadline: await process_frame
	var lodge := Routes.target(ui, guide, "lodge") as Button
	if not check(lodge != null and not lodge.disabled, "lodge button"): return
	lodge.pressed.emit()
	clock.pause(false)
	deadline = Time.get_ticks_msec() + 6000
	while not guide.completed.has("lodge") and Time.get_ticks_msec() < deadline: await process_frame
	if not check(guide.current().id == "recruit", "lodge committed"): return
	await book._locate()
	if not check(player.request_command(&"military.corps.create", {"name":"河谷巡卫", "rally_cell":guide.home, "int_pairs":PackedInt32Array([conscript, 2])}).ok, "admitted military.corps.create"): return
	clock.pause(false)
	deadline = Time.get_ticks_msec() + 25000
	while Time.get_ticks_msec() < deadline and clock.day_index() < 90:
		await process_frame
		if guide.completed.has("recruit"): break
	var snap: Dictionary = military.country_snapshot(handle)
	if not check(not snap.corps.is_empty() and snap.corps[0].actual_heads > 0, "trained garrison"): return
	clock.pause(true)
	if not check(guide.current().id == "station", "ready to march"): return
	book.coach._march()
	if not check(player.military_arm_order_click(guide.new_cell) and player.confirm_military_arm_order().ok, "march confirmed"): return
	clock.pause(false)
	deadline = Time.get_ticks_msec() + 9000
	while not guide.completed.has("station") and Time.get_ticks_msec() < deadline: await process_frame
	clock.pause(true)
	if not check(guide.completed.has("station"), "arrival at new settlement"): return
	for step in ["expenses", "diplomacy"]:
		if step == "diplomacy" and not await enter_chapter(7): return
		await book._locate()
		await process_frame
		await root.get_node("GameSave").wait_for_pending_io()
		if not check(book.coach._seen(), "visible " + step): return
		book.coach._advance()
	await book._locate()
	for frame in 8: await process_frame
	var workspace = ui._country_panel._diplomacy_workspace
	var ids: Array = workspace.visible_country_ids()
	if not ids.is_empty():
		workspace.select_country(ids[0])
		await create_timer(0.36).timeout
		if not await _click_button(workspace._gift_button, "offer gift"): return
		await create_timer(0.36).timeout
		if not await _click_button(workspace._confirm._choices.get_child(0), "confirm affordable gift"): return
		await process_frame
		if not check(guide.evidence.has("diplomacy_sequence") or guide.completed.has("peace"), "gift submitted"): return
		clock.pause(false)
		deadline = Time.get_ticks_msec() + 2500
		while not guide.completed.has("peace") and Time.get_ticks_msec() < deadline: await process_frame
		clock.pause(true)
	await root.get_node("GameSave").wait_for_pending_io()
	if not check(guide.current().id == "recap", "diplomacy receipt and recap " + str([guide.current().id, guide.feedback, clock.day_index(), player.player_confirmation_reason()])): return
	await capture("recap")
	book.coach._graduate()
	check(guide.mode == "manual" and book.bookmark.visible, "free play")
	book.bookmark.pressed.emit()
	check(book.card.visible and book.browsing, "open handbook")
	await capture("guide-handbook")
	book._collapse()
	check(book.bookmark.visible and not book.card.visible, "collapse handbook")
	var saved: Dictionary = await root.get_node("GameSave").request_autosave("dawn_graduation")
	check(saved.ok, "graduated campaign save")
	if not await _reload_slot("manual_1"): return
	var restored = game.get_node("PlayerController").clan_guide
	check(restored.mode == "manual" and restored.completed.has("recap"), "graduation retained on reload")
