extends "res://tests/game/clan_guide_journey_test.gd"

var ui: GameUIManager
var player: PlayerController
var clock: WorldClock
var guide
var book
var graduation_reloaded := false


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
	for entry in menu._load_slots.get_children():
		if entry is Button and entry.is_visible_in_tree():
			var title: Label = entry.get_node("Content/Row/Label")
			check(not title.text.is_empty() and title.size.x >= title.get_theme_font("font").get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, title.get_theme_font_size("font_size")).x, "visible menu label " + title.text)
	if not await _click_button(menu._load_slots.get_child(-1), "practice selector"): return false
	await process_frame
	await process_frame
	await capture("chapter-list")
	var titles := PackedStringArray()
	for entry in menu._load_slots.get_children():
		var title: Label = entry.get_node("Content/Row/Label")
		check(title.size.x > 0 and not title.text.is_empty(), "visible practice " + title.text)
		titles.append(title.text)
	for name in menu.Dawn.TITLES:
		if not check(name in " ".join(titles), "practice title " + name): return false
	var back: Button = menu._load_slots.get_child(-1)
	menu._load_slots.get_parent().ensure_control_visible(back)
	if not await _click_button(back, "back to campaign"): return false
	await process_frame
	await process_frame
	if not await _click_button(menu._load_slots.get_child(0), "start campaign"): return false
	var deadline := Time.get_ticks_msec() + 45000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if current_scene is PlayerGame and current_scene.has_node("UI/UIRoot/ModalLayer/ClanGuideBook") and current_scene.get_node("RuntimeHost").is_runtime_ready_for_ticks():
			game = current_scene
			return true
	return check(false, "teaching world opens")


func _click_cell(cell: int) -> bool:
	var marker = ui.get_node("UIRoot/HUDLayer/DecisionMarkerLayer")
	var point: Vector2 = marker._screen_center(cell)
	return await _click_point(point, "gold ring")


func _click_point(point: Vector2, label: String) -> bool:
	if not check(root.get_visible_rect().has_point(point), label + " on screen"): return false
	var move := InputEventMouseMotion.new()
	move.position = point
	move.global_position = point
	root.push_input(move, true)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		event.pressed = pressed
		root.push_input(event, true)
	await process_frame
	return true


func _inspect_path(id: String) -> bool:
	var panel := ui._right_panel
	var chapter := "geography" if id == "resources" else "economy"
	if id == "build": return await _click_button(panel._build_button, "find construction on the map")
	if panel.current_tab() != chapter:
		var nav := panel._chapter_nav
		var area: Rect2 = nav.chapter_rect(chapter)
		if not check(area.has_area(), "specific chapter cue " + id): return false
		if not await _click_point(nav.get_canvas_transform() * area.get_center(), chapter): return false
		if not check(panel.current_tab() == chapter, "open " + chapter): return false
	var segment := "market" if id == "market" else "population"
	if chapter == "economy" and panel.economy_segment() != segment:
		var tab = panel.find_child("EconomySegment_" + segment, true, false)
		if not await _click_button(tab, "find segment " + segment): return false
	return true


func _inspect_row(id: String) -> bool:
	if not check(not book.coach._seen(), id + " needs a specific observation"): return false
	var until := Time.get_ticks_msec() + 5000
	var row: Button = book.coach.Help.row_button(ui._right_panel, guide, id)
	while row == null and Time.get_ticks_msec() < until:
		await process_frame
		row = book.coach.Help.row_button(ui._right_panel, guide, id)
	if not check(row != null, "available detail row " + id): return false
	var ancestor := row.get_parent_control()
	while ancestor != null:
		if ancestor is ScrollContainer: ancestor.ensure_control_visible(row)
		ancestor = ancestor.get_parent_control()
	if not await _click_button(row, "inspect " + id): return false
	while not book.coach._seen() and Time.get_ticks_msec() < until: await process_frame
	if not check(book.coach._seen(), "detail actually opened " + id): return false
	while book.coach.action != "next" and Time.get_ticks_msec() < until: await process_frame
	if id == "consumer":
		var row_data: Dictionary = ui._right_panel._object_detail_dialog.displayed_row("cohort")
		if not check(not row_data.is_empty() and book.coach._metrics(id).contains(row_data.net), "same net as the displayed cohort"): return false
	await capture(id + "-detail")
	return await _click_button(book.coach.primary, "read evidence and move on " + id)


func _choose_investment() -> bool:
	var repeat_build: bool = root.get_node("GameSave").dawn_profile == "practice"
	var choice := "再投资一次" if repeat_build else "先查税负"
	var button: Button
	for item in book.page.find_children("*", "Button", true, false):
		if item.text == choice: button = item
	if not await _click_button(button, "economic decision " + choice): return false
	if not repeat_build: return check(guide.current().id == "treasury", "check treasury before spending")
	await capture("find-again")
	if not check(guide.current().id == "reinvest" and not book.outline.visible, "recall without automatic cue"): return false
	if not await _inspect_path("build"): return false
	var until := Time.get_ticks_msec() + 5000
	while not Routes.target(ui, guide, "build") is Button and Time.get_ticks_msec() < until: await process_frame
	await capture("reinvest")
	if not await _click_button(Routes.target(ui, guide, "build"), "reinvest from memory"): return false
	if not await _resume_wait("reinvest"): return false
	while not guide.completed.has("reinvest") and Time.get_ticks_msec() < until: await process_frame
	if not check(guide.evidence.has("reinvestment"), "investment recorded on new receipt"): return false
	await root.get_node("GameSave").wait_for_pending_io()
	await capture("investment-receipt")
	if not await _click_button(book.coach.primary, "pause to inspect treasury"): return false
	return check(clock.paused and guide.current().id == "treasury", "investment review remains paused")


func _resume_wait(id: String) -> bool:
	var until := Time.get_ticks_msec() + 5000
	while book.coach.action != "resume" and Time.get_ticks_msec() < until: await process_frame
	if not check(book.coach.action == "resume" and clock.paused, "paused request " + id): return false
	await capture("resume-" + id)
	if not await _click_button(book.coach.primary, "resume on top of panel " + id): return false
	return check(not clock.paused, "clock runs after " + id)


func _choose_idea() -> bool:
	var ideas = ui._country_panel._politics_workspace._ideology
	var until := Time.get_ticks_msec() + 5000
	while (not ideas.is_visible_in_tree() or ideas._offer_button.disabled) and Time.get_ticks_msec() < until: await process_frame
	if not await _click_button(ideas._offer_button, "draw ideology cards"): return false
	while (not ideas._offer_layer.is_visible_in_tree() or ideas._offer_anim_busy or ideas._draw_waiting()) and Time.get_ticks_msec() < until: await process_frame
	if not check(ideas.offer_choice_summaries().size() >= 2, "compare published ideology choices"): return false
	if not await _click_button(ideas._dismiss_button, "put choices aside"): return false
	while (not player.player_confirmation_reason().is_empty() or not book.coach.instruction.text.contains("查看候选")) and Time.get_ticks_msec() < until: await process_frame
	if not check(ideas._offer_button.text == "查看候选" and book.coach.instruction.text.contains("查看候选") and not book.coach.data_label.text.contains("暂不可抽取"), "return to the same paid offer without drawing twice"): return false
	await capture("idea-return")
	if not await _click_button(ideas._offer_button, "reopen existing choices"): return false
	until = Time.get_ticks_msec() + 5000
	while (not ideas._offer_layer.is_visible_in_tree() or ideas._offer_anim_busy) and Time.get_ticks_msec() < until: await process_frame
	var confirm: Button = ideas._state.confirm_offer_button
	if not check(confirm.disabled and not guide.completed.has("ideology"), "viewing choices is not confirmation"): return false
	var card: Control = ideas._choice(0)
	if not await _click_point(card.get_global_transform_with_canvas() * (card.size * 0.5), "choose a card"): return false
	if not check(not confirm.disabled and not guide.completed.has("ideology"), "armed first card still needs confirmation"): return false
	await capture("idea-choice")
	if not await _click_button(confirm, "confirm selected ideology"): return false
	while (not guide.completed.has("ideology") or ideas._offer_layer.is_visible_in_tree()) and Time.get_ticks_msec() < until: await process_frame
	return check(guide.completed.has("ideology"), "idea choice confirmed through the actual offer")


func _book_button(title: String) -> Button:
	for item in book.page.find_children("*", "Button", true, false):
		if item.text == title and item.is_visible_in_tree(): return item
	return null


func _check_handbook() -> bool:
	for title in ["更多", "手册", "当前  ·  自己查一次供需", "返回目录", "全部章节", "第6章    守卫家园", "已做  ·  组建巡卫军团", "返回目录", "结束引导…", "暂时收起"]:
		if not await _click_button(_book_button(title), "handbook " + title): return false
		await process_frame
		if not check(guide.mode == "active" and guide.current().id == "fieldwork", "retain task while reading " + title): return false
	if not check(book.bookmark.visible and not book.card.visible, "temporary close keeps the task bookmark"): return false
	if not await _click_button(book.bookmark, "return to unfinished exercise"): return false
	await process_frame
	return check(book.card.visible and not book.browsing and book.reading.is_empty() and book.lesson.id == "fieldwork", "return from handbook to the actual exercise")


func _fieldwork() -> bool:
	if not check(guide.current().id == "fieldwork" and not guide.completed.has("recap"), "last exercise before graduation"): return false
	if not check(book.coach.action == "close" and not book.outline.visible, "no automatic route during recall"): return false
	if not await _click_button(book.coach.primary, "return from diplomacy to map"): return false
	var panel := ui._right_panel
	await create_timer(0.36).timeout
	if not check(not book.coach.answers.visible, "no answer before finding a good"): return false
	var practice: bool = root.get_node("GameSave").dawn_profile == "practice"
	if practice:
		if not await _check_handbook(): return false
		if not await _click_button(_book_button("提示"), "ask for help"): return false
		await process_frame
		if not check(_book_button("带我去当前页面") == null, "show a single action to find the settlement"): return false
		if not await _click_button(_book_button("查看新聚落物资"), "locate the new settlement"): return false
		await process_frame
		var population := panel.find_child("EconomySegment_population", true, false) as Button
		if not await _click_button(population, "look in the wrong segment"): return false
		var limit := Time.get_ticks_msec() + 5000
		while (not book.coach.bubble.visible or book.coach.bubble.text != "点物资") and Time.get_ticks_msec() < limit: await process_frame
		var goods := panel.find_child("EconomySegment_market", true, false) as Button
		if not check(book.coach.bubble.visible and book.coach.bubble.text == "点物资" and book.outline.get_global_rect().has_point(goods.get_global_rect().get_center()), "caption and frame both identify the goods tab"): return false
		if not await _click_button(goods, "return to the indicated goods segment"): return false
	else:
		if not panel.visible or panel._cell_index != guide.new_cell:
			if not await _click_cell(guide.new_cell): return false
		# 无头环境不绘制驻军徽记。仍用正式军务档案覆盖同格选错时的恢复路径。
		if DisplayServer.get_name() == "headless" and not ui.military_dossier_open():
			if not check(ui.open_military_dossier("field", guide.evidence.corps, guide.new_cell), "inspect the garrison at the destination"): return false
		if ui.military_dossier_open():
			var until_town := Time.get_ticks_msec() + 5000
			while book.coach.action != "town" and Time.get_ticks_msec() < until_town: await process_frame
			if not check(book.coach.action == "town" and not book.coach.answers.visible, "distinguish the garrison from its settlement"): return false
			await capture("fieldwork-garrison")
			if not await _click_button(book.coach.primary, "open the settlement under its garrison"): return false
		if not check(panel._cell_index == guide.new_cell and not ui.military_dossier_open(), "new settlement dossier selected"): return false
		if not await _inspect_path("market"): return false
	var until := Time.get_ticks_msec() + 5000
	while (panel._cell_index != guide.new_cell or not panel._market_list.is_visible_in_tree() or panel._market_list._row_refs.is_empty()) and Time.get_ticks_msec() < until: await process_frame
	if not check(panel._cell_index == guide.new_cell and panel._market_list.is_visible_in_tree() and not book.coach.answers.visible, "market list alone cannot answer"): return false
	await capture("fieldwork-find")
	var good: Button = book.coach.Help.row_button(panel, guide, "fieldwork")
	if not await _click_button(good, "inspect any traded good in new settlement"): return false
	while not book.coach.answers.visible and Time.get_ticks_msec() < until: await process_frame
	if not check(book.coach.answers.visible, "choices follow actual detail"): return false
	var row: Dictionary = panel._object_detail_dialog.displayed_row("good")
	var bar: Dictionary = CellInspectorViewModel.good_dossier_model(row).supply_demand_bar
	var answer: int = 2 if bar.left_text == bar.right_text else (0 if bar.left_value > bar.right_value else 1)
	await capture("fieldwork-read")
	if not await _click_button(book.coach.answers.get_child((answer + 1) % 3), "try a mistaken reading"): return false
	if not check(guide.current().id == "fieldwork" and book.coach.instruction.text.contains("再看"), "explain which figures to reread"): return false
	await capture("fieldwork-hint")
	if not await _click_button(book.coach.answers.get_child(answer), "compare the displayed daily flows"): return false
	return check(guide.completed.has("fieldwork") and guide.current().id == "recap" and String(guide.feedback.get("recap", "")).contains(row.name), "verified independent reading")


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
	if not await _click_button(Routes.target(ui, guide, "founding"), "open the marked family crest"): return
	await process_frame
	var dialog := ui._family_founding_dialog
	dialog.reveal_all()
	if not check(dialog._prompt.text.contains("临河") and dialog._prompt.text.contains("收起看图"), "terrain and its map shortcut precede the irreversible choice"): return
	var family_effect: String = dialog._cards[0]._effect_preview.get_parsed_text().strip_edges()
	if not check(not family_effect.is_empty(), "candidate describes its actual benefit"): return
	await capture("founding-context")
	if not await _click_button(dialog._cards[0].choose_button(), "choose founding family"): return
	while (player.family_founding_locked() or dialog.visible) and Time.get_ticks_msec() < deadline:
		await process_frame
	await root.get_node("GameSave").wait_for_pending_io()
	if not ui._right_panel.visible:
		if not await _click_cell(guide.home): return
	while book.coach.action != "next" and Time.get_ticks_msec() < deadline: await process_frame
	if not check(book.coach._metrics("home").contains(family_effect), "recall the chosen benefit on the map"): return
	await capture("home")
	if not await _click_button(book.coach.primary, "identify home"): return
	await process_frame
	if not check(guide.current().id == "clock", "running world still teaches clock"): return
	if clock.paused:
		if not await _click_button(ui._top_bar._pause_button, "resume clock to practice"): return
		await process_frame
	await capture("clock")
	if root.get_node("GameSave").dawn_profile == "practice":
		for pressed in [true, false]:
			var key := InputEventKey.new()
			key.pressed = pressed
			key.keycode = KEY_SPACE
			key.physical_keycode = KEY_SPACE
			root.push_input(key, true)
	elif not await _click_button(ui._top_bar._pause_button, "pause to read"): return
	await process_frame
	if not check(clock.paused and guide.current().id == "population", "pause before reading employment"): return
	await process_frame
	await root.get_node("GameSave").wait_for_pending_io()
	if not await enter_chapter(1): return
	for step in ["population", "resources", "build"]:
		if not check(guide.current().id == step, "reached " + step): return
		if not await _inspect_path(step): return
		deadline = Time.get_ticks_msec() + 5000
		var target := Routes.target(ui,guide,step)
		while (target == null or not target.is_visible_in_tree() or (step == "build" and not target is Button)) and Time.get_ticks_msec() < deadline:
			await process_frame
			target = Routes.target(ui,guide,step)
		if not check(target != null and target.is_visible_in_tree(), "target " + step): return
		await capture(step)
		if step != "build":
			if not await _inspect_row(step): return
		else:
			await create_timer(0.35).timeout
			if not await _click_button(Routes.target(ui, guide, "build"), "invest in recommended industry"): return
	if not await _resume_wait("build"): return
	deadline = Time.get_ticks_msec() + 20000
	while guide.built_cell < 0 and Time.get_ticks_msec() < deadline:
		await process_frame
	if not check(guide.current().id == "speed", "speed lesson when waiting for production"): return
	if not await _click_button(ui._top_bar._speed_button, "change speed"): return
	ui.speed_selected.emit(4.0)
	await book._locate()
	deadline = Time.get_ticks_msec() + 22000
	while not guide.completed.has("production") and Time.get_ticks_msec() < deadline:
		await process_frame
	check(guide.completed.has("production"), "real output")
	await root.get_node("GameSave").wait_for_pending_io()
	if not guide.completed.has("production"): return
	await capture("harvest")
	if not await _click_button(book.coach.primary, "pause and investigate the market"): return
	if not check(clock.paused and guide.current().id == "market", "time to read the market"): return
	for id in ["market", "consumer", "treasury", "tax", "review", "technology", "dispatch", "land", "settlement", "politics", "district"]:
		var starts := {"market":2, "treasury":3, "technology":4, "politics":5}
		if starts.has(id) and not await enter_chapter(starts[id]): return
		if not check(guide.current().id == id, "reached " + id + " got " + guide.current().id): return
		if id in ["market", "consumer"]:
			if not await _inspect_path(id): return
		else:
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
				var workspace = ui._country_panel._economy_dossier.economy_workspace()
				for page in ["consumption", "business"]:
					if not await _click_button(workspace._tax_tabs._buttons[page], "inspect " + page): return
					await process_frame
					var target := Routes.target(ui, guide, "tax")
					if not check(Routes.default_tax_editor(ui) == null and target == workspace._tax_tabs._buttons.income, "another tax must redirect to income"): return
					if not await _click_button(target, "return to income tab"): return
					await process_frame
				spin = Routes.default_tax_editor(ui)
				if not check(spin != null and spin == workspace._rows["income:__default__"].spins.income and guide.pending_tax.is_empty(), "return to the actual income editor without changing any rate"): return
				var field := spin.get_line_edit()
				field.grab_focus()
				field.text = "9"
				field.text_submitted.emit(field.text)
				field.release_focus()
				if not await _resume_wait("tax"): return
			"technology":
				var country = player._country_facade
				var handle := player.get_player_country_handle()
				var first: int = guide.thinking
				var tech = ui._country_panel._technology_workspace
				if not check(first >= 0 and guide.war_bands >= 0, "teaching technology ids resolved"): return
				while (tech._selected_technology != first or not Routes.target(ui, guide, id) is Button) and Time.get_ticks_msec() < until: await process_frame
				if not check(tech._selected_technology == first and Routes.target(ui, guide, id) == tech._detail._action, "visible thinking action matches the guide"): return
				if not await _click_button(tech._detail._action, "research thinking"): return
				if not await _resume_wait("technology"): return
				until = Time.get_ticks_msec() + 20000
				while not country.has_completed_technology(handle,first) and Time.get_ticks_msec() < until: await process_frame
				while tech._selected_technology != guide.war_bands and Time.get_ticks_msec() < until: await process_frame
				if not check(tech._selected_technology == guide.war_bands, "focus unlocked technology"): return
				if not await _click_button(tech._detail._action, "research war bands"): return
			"dispatch":
				var planner := ui._colonization_panel
				while planner._quote_row_refs.is_empty() and Time.get_ticks_msec() < until: await process_frame
				if not check(not planner._quote_row_refs.is_empty(), "a family can settle"): return
				if not await _click_button(planner._quote_row_refs.values()[0], "choose family"): return
				if not await _click_button(planner._state.target_button, "pick a destination"): return
				while book.coach.candidate_cells.size() < 2 and Time.get_ticks_msec() < until: await process_frame
				if not check(book.coach.candidate_cells.size() == 2, "two explored destinations " + str(book.coach.candidate_cells)): return
				await capture("valley-destinations")
				if not await _click_cell(book.coach.candidate_cells.keys()[0]): return
				until = Time.get_ticks_msec() + 5000
				while not planner._detail_valid and Time.get_ticks_msec() < until: await process_frame
				if not check(planner._population.value == 1, "guided quote defaults to one before confirmation"): return
				while planner._start.disabled and Time.get_ticks_msec() < until: await process_frame
				if not check(not planner._start.disabled, "dispatch quote ready"): return
				await capture("dispatch-quote")
				if not await _click_button(planner._start, "send one settler"): return
			"land": pass
			"politics":
				if not check(not book.coach._seen(), "capital alone does not answer where the new settlement belongs"): return
				if not await _click_button(Routes.target(ui, guide, id), "check the new settlement in the district roster"): return
				var districts = ui._country_panel._politics_workspace._districts
				if not check(guide.new_cell in districts._selected_district_cells() and clock.paused, "new settlement is selected without unpausing"): return
				while districts._dossier.get("read_view_pending", false) and Time.get_ticks_msec() < until:
					if book.coach._seen():
						check(false, "pending district details cannot complete a reading task")
						return
					await process_frame
				if not check(clock.paused and book.coach._seen(), "verified new settlement membership"): return
				if districts.selected_district_id() == districts.UNCOVERED_ID:
					if not check(districts._detail_tag.text == "全国共同市场" and districts._kpi_sat.caption == districts._detail_tag.text, "tutorial district market matches national goods"): return
				await capture("membership")
				book.coach._advance()
				continue
			"district":
				var workspace = ui._country_panel._politics_workspace._districts
				if not await _click_button(Routes.target(ui, guide, id), "return to the capital district"): return
				if not await _click_button(workspace._btn_rename, "rename home district"): return
				workspace._rename_input.text = "河谷"
				if not await _click_button(workspace._btn_rename_save, "confirm district name"): return
				if not await _resume_wait("district"): return
			_:
				if id in ["market", "consumer"]:
					if not await _inspect_row(id): return
					if id == "consumer":
						await capture("decision")
						if not await _choose_investment(): return
					continue
				while not book.coach._seen() and Time.get_ticks_msec() < until: await process_frame
				if not check(book.coach._seen(), "visible " + id + str(book.status)): return
				if id == "review" and root.get_node("GameSave").dawn_profile == "practice":
					if not check(guide.can_restore_tax(), "offer to restore the initial rate"): return
					var restore: Button
					for child in book.page.get_children():
						if child is Button and child.text == "恢复调整前的税率": restore = child
					if not await _click_button(restore, "request previous tax rate"): return
					if not await _resume_wait("restore tax"): return
					while not guide.pending_tax.is_empty() and Time.get_ticks_msec() < until: await process_frame
					clock.pause(true)
					if not check(guide.pending_tax.is_empty() and not guide.can_restore_tax() and book.coach._seen(), "original rate committed"): return
				book.coach._advance()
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
	if not await _choose_idea(): return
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
	if not await _click_button(lodge, "build lodge"): return
	clock.pause(false)
	deadline = Time.get_ticks_msec() + 6000
	while not guide.completed.has("lodge") and Time.get_ticks_msec() < deadline: await process_frame
	if not check(guide.current().id == "recruit", "lodge committed"): return
	await book._locate()
	await create_timer(0.35).timeout
	var corps = ui._country_panel._military_workspace._corps_page
	if not await _click_button(Routes.target(ui, guide, "military"), "new corps"): return
	await create_timer(0.35).timeout
	var editor = corps._editor
	if editor._service != conscript:
		if not await _click_button(Routes.target(ui, guide, "military"), "choose conscripts"): return
	for count in [1, 2]:
		if not await _click_button(editor._total._plus, "add conscript"): return
		if not check(editor._total.value == count, "one click per recruit"): return
	await capture("two-recruits")
	if not check(Routes.target(ui, guide, "military") == editor._save, "cue the save button"): return
	if not await _click_button(editor._save, "save two conscripts"): return
	clock.pause(false)
	deadline = Time.get_ticks_msec() + 25000
	while Time.get_ticks_msec() < deadline and clock.day_index() < 90:
		await process_frame
		if guide.completed.has("recruit"): break
	var snap: Dictionary = military.country_snapshot(handle)
	if not check(not snap.corps.is_empty() and snap.corps[0].actual_heads > 0, "trained garrison"): return
	clock.pause(true)
	if not check(guide.current().id == "station", "ready to march"): return
	if not check(Routes.target(ui, guide, "military") == null, "station does not point to creation"): return
	if not await _click_button(book.coach.primary, "start march"): return
	await create_timer(0.50).timeout
	if not await _click_cell(guide.new_cell): return
	if not check(player.military_arm_order().get("target") == guide.new_cell and not guide.evidence.has("order"), "first click only previews"): return
	await capture("march-preview")
	if not await _click_cell(guide.new_cell): return
	if not check(guide.evidence.has("order"), "second click confirms"): return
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
		if step == "diplomacy":
			if not check(Routes.target(ui, guide, "diplomacy") != ui._country_panel._diplomacy_workspace._gift_button, "reading the roster never points to a purchase"): return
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
		if not await _resume_wait("diplomacy"): return
		deadline = Time.get_ticks_msec() + 2500
		while not guide.completed.has("peace") and Time.get_ticks_msec() < deadline: await process_frame
		clock.pause(true)
	await root.get_node("GameSave").wait_for_pending_io()
	await create_timer(0.35).timeout
	if not await _fieldwork(): return
	if not check(guide.current().id == "recap", "diplomacy receipt and recap " + str([guide.current().id, guide.feedback, clock.day_index(), player.player_confirmation_reason()])): return
	await capture("recap")
	if not await _click_button(book.coach.primary, "finish campaign"): return
	check(guide.mode == "manual" and book.bookmark.visible, "free play")
	if not await _click_button(book.bookmark, "open the graduation handbook"): return
	check(book.card.visible and book.browsing, "open handbook")
	await capture("guide-handbook")
	if not await _click_button(_book_button("收起目录"), "put the handbook away"): return
	check(book.bookmark.visible and not book.card.visible, "collapse handbook")
	var saved: Dictionary = await root.get_node("GameSave").request_autosave("dawn_graduation")
	check(saved.ok, "graduated campaign save")
	if not await _reload_slot("manual_1"): return
	var restored = game.get_node("PlayerController").clan_guide
	graduation_reloaded = check(restored.mode == "manual" and restored.completed.has("recap") and restored.completed.has("fieldwork"), "graduation retained on reload")


func verify_journey() -> void:
	check(graduation_reloaded, "whole journey reached the final save and load")
