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
	if not await _click_button(menu.get_node("%NewGameButton"), "new game mode menu"): return false
	await create_timer(0.35).timeout
	await capture("dawn-mode")
	if not await _click_button(menu.get_node("%ChooseDawnButton"), "tutorial menu"): return false
	await create_timer(0.5).timeout
	await capture("dawn-start")
	var chapters_grid: GridContainer = menu.get_node("%DawnChaptersGrid")
	var titles := PackedStringArray()
	for card in chapters_grid.get_children():
		if card is Button and card.is_visible_in_tree():
			var title: Label = card.call("title_label")
			check(title != null and title.size.x > 0 and not title.text.is_empty(), "visible practice " + (title.text if title != null else ""))
			if title != null:
				titles.append(title.text)
	for name in menu.Dawn.TITLES:
		if not check(name in " ".join(titles), "practice title " + name): return false
	if chapters_grid.get_child_count() > 1:
		var second_card: Button = chapters_grid.get_child(1)
		if not await _click_button(second_card, "inspect chapter card"): return false
		await process_frame
		await process_frame
		await capture("chapter-dossier")
		var dossier_title: Label = menu.get_node("%DawnDossierTitle")
		check(menu.Dawn.TITLES[1] in dossier_title.text, "selected chapter dossier title")
		var campaign_btn: Button = menu.get_node("%DawnCampaignSelectButton")
		if not await _click_button(campaign_btn, "back to campaign dossier"): return false
		await process_frame
		await process_frame
	if not await _click_button(menu.get_node("%DawnPrimaryActionButton"), "start campaign"): return false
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
	for item in book.coach.bubble_panel.find_children("*", "Button", true, false):
		if item.text == choice: button = item
	if not await _click_button(button, "economic decision " + choice): return false
	if not repeat_build: return check(guide.current().id == "treasury", "check treasury before spending")
	await capture("find-again")
	if not check(guide.current().id == "reinvest" and book.coach.bubble_panel.visible, "reinvest shows bubble cue"): return false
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
	var paid_generation := int(ideas._snapshot.get("offer_generation", 0))
	if not await _click_button(ideas._dismiss_button, "put choices aside"): return false
	until = Time.get_ticks_msec() + 5000
	while (not player.player_confirmation_reason().is_empty() or not book.coach.cue_label.text.contains("查看候选")) and Time.get_ticks_msec() < until: await process_frame
	if not check(ideas._offer_button.text == "查看候选" and book.coach.cue_label.text.contains("查看候选") and not book.coach._metrics("ideology").contains("暂不可抽取"), "return to the same paid offer without drawing twice"): return false
	await capture("idea-return")
	if not await _click_button(ideas._offer_button, "reopen existing choices"): return false
	until = Time.get_ticks_msec() + 5000
	while (not ideas._offer_layer.is_visible_in_tree() or ideas._offer_anim_busy) and Time.get_ticks_msec() < until: await process_frame
	var confirm: Button = ideas._state.confirm_offer_button
	if not check(paid_generation > 0 and int(ideas._snapshot.get("offer_generation", 0)) == paid_generation, "reopened same paid offer generation"): return false
	if not check(confirm.disabled and not guide.completed.has("ideology"), "viewing choices is not confirmation"): return false
	var card: Control = ideas._choice(0)
	if not await _click_point(card.get_global_transform_with_canvas() * (card.size * 0.5), "choose a card"): return false
	if not check(not confirm.disabled and not guide.completed.has("ideology"), "armed first card still needs confirmation"): return false
	await capture("idea-choice")
	if not await _click_button(confirm, "confirm selected ideology"): return false
	while (not guide.completed.has("ideology") or ideas._offer_layer.is_visible_in_tree()) and Time.get_ticks_msec() < until: await process_frame
	return check(guide.completed.has("ideology"), "idea choice confirmed through the actual offer")


func _book_button(title: String) -> Button:
	for item in book.coach.bubble_panel.find_children("*", "Button", true, false):
		if item.text == title and item.is_visible_in_tree(): return item
	return null


func _check_collapse_and_restore() -> bool:
	if not await _click_button(book.coach._close_btn, "dismiss bubble guide"): return false
	await process_frame
	if not check(guide.mode == "active" and guide.current().id == "fieldwork", "retain task when dismissed"): return false
	if not check(book.bookmark.visible and not book.coach.bubble_panel.visible and not book.card.visible, "temporary close keeps restore bookmark"): return false
	if not await _click_button(book.bookmark, "restore unfinished bubble guide"): return false
	await process_frame
	return check(book.coach.bubble_panel.visible and not book.card.visible and book.lesson.id == "fieldwork", "restore bubble to the actual exercise")


func _fieldwork() -> bool:
	if not check(guide.current().id == "fieldwork" and not guide.completed.has("recap"), "last exercise before graduation"): return false
	var close_btn := ui._country_panel.get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/Header/HeaderRow/CloseButton") as Button
	if close_btn != null and close_btn.is_visible_in_tree():
		if not await _click_button(close_btn, "return from diplomacy to map"): return false
	else:
		ui.close_country_panel()
	var panel := ui._right_panel
	await create_timer(0.36).timeout
	if not check(not book.coach.answers.visible, "no answer before finding a good"): return false
	var practice: bool = root.get_node("GameSave").dawn_profile == "practice"
	if practice:
		if not await _check_collapse_and_restore(): return false
		await book._locate()
		await process_frame
		var population := panel.find_child("EconomySegment_population", true, false) as Button
		if not await _click_button(population, "look in the wrong segment"): return false
		var limit := Time.get_ticks_msec() + 5000
		while (not book.coach.bubble_panel.visible or not book.coach.cue_label.text.contains("物资")) and Time.get_ticks_msec() < limit: await process_frame
		var goods := panel.find_child("EconomySegment_market", true, false) as Button
		if not check(book.coach.bubble_panel.visible and book.coach.cue_label.text.contains("物资") and book.coach._highlight_rect.has_point(goods.get_global_rect().get_center()), "caption and frame both identify the goods tab"): return false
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
	if not check(guide.current().id == "fieldwork" and book.coach.misread and book.coach.reason_label.text.contains("总需求") and book.coach.reason_label.text.contains("市场供给"), "explain which figures to reread"): return false
	await capture("fieldwork-hint")
	if not await _click_button(book.coach.answers.get_child(answer), "compare the displayed daily flows"): return false
	return check(guide.completed.has("fieldwork") and guide.current().id == "recap" and String(guide.feedback.get("recap", "")).contains(row.name), "verified independent reading")


func exercise(_runtime: WorldRuntimeHost) -> void:
	_bind_session()
	var deadline := Time.get_ticks_msec() + 15000
	while (ui._loading_overlay.visible or not player.family_founding_locked()) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(guide.dawn and not book.card.visible and book.coach.bubble_panel.visible, "tutorial bubble active without heavy card")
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
	for id in ["market", "consumer", "treasury", "tax", "review", "dispatch", "land", "settlement", "politics"]:
		var starts := {"market":2, "treasury":3, "dispatch":4, "politics":5}
		if starts.has(id) and not await enter_chapter(starts[id]): return
		if not check(guide.current().id == id, "reached " + id + " got " + guide.current().id): return
		if id == "dispatch":
			await process_frame
			await process_frame
			check(not book.coach.instruction.text.contains("丘陵") and not book.coach.reason_label.text.contains("丘陵"), "dispatch uses real settlement name instead of landform")
			if ui._country_panel.is_panel_open():
				check(book.coach.cue_label.text.contains("关闭国家面板"), "dispatch guides closing country panel first")
				ui.close_country_panel()
				await process_frame
				await process_frame
				await process_frame
			var col_btn = ui._right_panel._colonization_button as Control
			if ui._right_panel.visible and is_instance_valid(col_btn) and col_btn.is_visible_in_tree():
				check(not book.coach.bubble_panel.get_global_rect().intersects(col_btn.get_global_rect()), "bubble does not cover colonization button")
			check(not book.coach.pins.is_empty() or (ui._right_panel.visible and is_instance_valid(col_btn) and col_btn.is_visible_in_tree()), "dispatch provides map pin or colonization button cue before planner opens")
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
					if not await _click_button(book.coach.restore_tax_btn, "request previous tax rate"): return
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
	# 第 6 章「守卫家园」从研究「思考 → 战团组织」开始。
	if not check(guide.current().id == "technology", "guard chapter begins with war bands research"): return
	await book._locate()
	await process_frame
	await process_frame
	await root.get_node("GameSave").wait_for_pending_io()
	await capture("technology")
	var tech_until := Time.get_ticks_msec() + 6000
	var tech_country = player._country_facade
	var tech_handle := player.get_player_country_handle()
	var first_tech: int = guide.thinking
	var tech_ws = ui._country_panel._technology_workspace
	if not check(first_tech >= 0 and guide.war_bands >= 0, "teaching technology ids resolved"): return
	while (tech_ws._selected_technology != first_tech or not Routes.target(ui, guide, "technology") is Button) and Time.get_ticks_msec() < tech_until: await process_frame
	if not check(tech_ws._selected_technology == first_tech and Routes.target(ui, guide, "technology") == tech_ws._detail._action, "visible thinking action matches the guide"): return
	if not await _click_button(tech_ws._detail._action, "research thinking"): return
	if not await _resume_wait("technology"): return
	tech_until = Time.get_ticks_msec() + 20000
	while not tech_country.has_completed_technology(tech_handle, first_tech) and Time.get_ticks_msec() < tech_until: await process_frame
	while tech_ws._selected_technology != guide.war_bands and Time.get_ticks_msec() < tech_until: await process_frame
	if not check(tech_ws._selected_technology == guide.war_bands, "focus unlocked technology"): return
	if not await _click_button(tech_ws._detail._action, "research war bands"): return
	clock.pause(false)
	tech_until = Time.get_ticks_msec() + 35000
	while not guide.completed.has("technology") and Time.get_ticks_msec() < tech_until: await process_frame
	clock.pause(true)
	if not check(guide.completed.has("technology"), "confirmed technology"): return
	if not check(guide.current().id == "knowledge", "knowledge-building lesson follows research"): return
	await book._locate()
	var knowledge_until := Time.get_ticks_msec() + 8000
	while not Routes.target(ui, guide, "knowledge") is Button and Time.get_ticks_msec() < knowledge_until: await process_frame
	if not await _click_button(Routes.target(ui, guide, "knowledge"), "build early knowledge institution"): return
	if not await _resume_wait("knowledge"): return
	knowledge_until = Time.get_ticks_msec() + 20000
	while not guide.completed.has("knowledge") and Time.get_ticks_msec() < knowledge_until: await process_frame
	clock.pause(true)
	if not check(guide.completed.has("knowledge") and guide.current().id == "military", "knowledge building committed before military page"): return
	await root.get_node("GameSave").wait_for_pending_io()
	await book._locate()
	await process_frame
	await process_frame
	await root.get_node("GameSave").wait_for_pending_io()
	var military_until := Time.get_ticks_msec() + 8000
	while not book.coach._seen() and Time.get_ticks_msec() < military_until: await process_frame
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
	check(guide.mode == "manual" and not book.coach.bubble_panel.visible and not book.card.visible and not book.bookmark.visible, "free play without guide UI")
	var saved: Dictionary = await root.get_node("GameSave").request_autosave("dawn_graduation")
	check(saved.ok, "graduated campaign save")
	if not await _reload_slot("manual_1"): return
	var restored = game.get_node("PlayerController").clan_guide
	graduation_reloaded = check(restored.mode == "manual" and restored.completed.has("recap") and restored.completed.has("fieldwork"), "graduation retained on reload")


func verify_journey() -> void:
	check(graduation_reloaded, "whole journey reached the final save and load")
