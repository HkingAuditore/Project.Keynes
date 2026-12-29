extends "res://tests/family/family_player_journey_test.gd"

const Planning = preload("res://scripts/ui/game_ui/district_planning_routes.gd")
const Routes = preload("res://scripts/ui/game_ui/clan_guide_routes.gd")


var selected_level := WorldDifficulty.DEFAULT


# Route input through the viewport so a modal cover, disabled button or
# off-screen hit target actually fails the journey instead of bypassing it.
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


func launch_world(_flow: Node, config: NewGameConfig) -> bool:
	var menu = (load("res://scenes/main_menu.tscn") as PackedScene).instantiate()
	root.add_child(menu)
	current_scene = menu
	menu._diagnostics_panel.dismiss_modal()
	await create_timer(0.5).timeout
	if not await _click_button(menu.get_node("%NewGameButton"), "new campaign"): return false
	await process_frame
	var options: OptionButton = menu.get_node("%DifficultyOption")
	check(options.item_count == WorldDifficulty.COUNT and options.selected == WorldDifficulty.DEFAULT,
		"new campaign offers configured levels, default normal")
	selected_level = config.base.difficulty
	options.select(selected_level)
	options.item_selected.emit(selected_level)
	check(menu._selected_difficulty() == selected_level and menu._difficulty_hint.text == WorldDifficulty.hint_of(selected_level),
		"menu description matches selected rule")
	menu._size_option.select(0)
	menu._size_option.item_selected.emit(0)
	menu._seed_box.value = config.base.initial_seed
	menu._foreign_count_box.value = config.country.foreign_count
	await process_frame
	var start: Button = menu.get_node("%StartButton")
	if not check(start.is_visible_in_tree() and not start.disabled, "main menu start is available"):
		return false
	await capture("menu-world")
	if not await _click_button(start, "start campaign"): return false
	var deadline := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if current_scene is PlayerGame:
			game = current_scene
			if game.get_node("RuntimeHost").is_runtime_ready_for_ticks():
				return true
	return check(false, "main menu opened a playable campaign")


func exercise(runtime: WorldRuntimeHost) -> void:
	var ui: GameUIManager = game.get_node("UI")
	var clock: WorldClock = game.get_node("WorldClock")
	var player: PlayerController = game.get_node("PlayerController")
	var guide = player.clan_guide
	var deadline := Time.get_ticks_msec() + 15000
	while not ui.has_node("UIRoot/ModalLayer/ClanGuideBook") and Time.get_ticks_msec() < deadline:
		await process_frame
	var book = ui.get_node_or_null("UIRoot/ModalLayer/ClanGuideBook")
	if not check(book != null and book.bookmark.visible and not book.card.visible and guide.mode == "manual", "campaign starts with collapsed handbook"):
		return
	while ui._loading_overlay.visible and Time.get_ticks_msec() < deadline:
		await process_frame
	book.bookmark.pressed.emit()
	check(book.card.visible and book.browsing, "open handbook")
	await capture("guide-handbook")
	book._collapse()
	check(book.bookmark.visible and not book.card.visible, "collapse handbook")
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
	if not await _click_button(dialog._cards[0].choose_button(), "found a family"): return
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
		if id == "market":
			var national := int(WorldDifficulty.preset(selected_level).market_scope) == WorldDifficulty.MarketScope.NATIONAL
			var expected := "全国市场" if national else "贸易运输"
			check(book.page.get_child(2).text.contains(expected), "market lesson explains this world's scope")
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
		check(guide.mode == "manual" and guide.collapsed, "ordinary reload opens in handbook mode")
		book._set_mode("active")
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
	var economy = runtime.get_generator().get_economy_facade()
	var home := {}
	var colony := {}
	# The settlement receipt and on-demand market views can publish separately.
	for frame in 256:
		home = economy.market_cell_snapshot(guide.home)
		colony = economy.market_cell_snapshot(guide.new_cell)
		if home.get("ok", false) and colony.get("ok", false) and home.get("read_view_day", -1) == colony.get("read_view_day", -2):
			break
		await process_frame
	if not check(home.get("ok", false) and colony.get("ok", false) and home.get("read_view_day", -1) == colony.get("read_view_day", -2), "both markets published for the same date"):
		print("JOURNEY_UNAVAILABLE ", colony.get("reason"), " ", colony.get("code"))
		return
	var level := selected_level
	var scope := int(WorldDifficulty.preset(level).market_scope)
	check(home.world_difficulty == level and colony.world_difficulty == level
		and home.market_scope == scope and colony.market_scope == scope, "world rules survive expedition reload")
	check(home.district_id > 0 and colony.district_id == 0 and colony.family_remaining == 0
		and colony.family_founding_reason == "no_district" and not player.family_founding_locked(),
		"unassigned settlement cannot found or block play")
	if scope == WorldDifficulty.MarketScope.NATIONAL:
		check(home.market_id == colony.market_id and home.stock == colony.stock and home.price == colony.price,
			"new territory shares national inventory and prices")
	else:
		check(home.market_id != colony.market_id, "extreme settlement retains its own market")
	print("JOURNEY_MARKETS ", [guide.home, guide.new_cell, home.get("market_scope"), home.get("district_id"),
		home.get("market_id"), colony.get("district_id"), colony.get("market_id"), colony.get("family_founding_reason"),
		home.get("read_view_day"), colony.get("read_view_day")])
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
	await _district_journey(runtime, ui, player, clock, guide.home, guide.new_cell, scope)


func _run_days(clock: WorldClock, player: PlayerController, days: int, expected_rewards := 0) -> bool:
	var target := clock.day_index() + days
	var until := Time.get_ticks_msec() + 15000
	var chosen := -1
	var rewards := 0
	while clock.day_index() < target and Time.get_ticks_msec() < until:
		if player.era_reward_locked():
			var generation := int(player.get("_era_reward_generation"))
			if chosen != generation:
				var reply: Dictionary = player.request_command(&"era_reward.choose", {
					"offer_generation": generation, "choice_index": 0})
				if not check(reply.get("ok", false), "choose new era reward " + str(reply.get("reason", ""))):
					return false
				chosen = generation
				rewards += 1
		elif clock.paused:
			clock.pause(false)
		await process_frame
	clock.pause(true)
	check(rewards == expected_rewards, "only the expected era rewards were issued")
	return check(clock.day_index() >= target, "campaign advances to day %d" % target)


func _district_journey(runtime: WorldRuntimeHost, ui: GameUIManager, player: PlayerController,
		clock: WorldClock, capital: int, cell: int, scope: int) -> void:
	var economy = runtime.get_generator().get_economy_facade()
	var view: Dictionary = player.get_country_districts_snapshot()
	var plan: Dictionary
	for frame in 128:
		plan = player.preview_admin_district(cell, 0)
		if plan.get("impact", {}).get("ok", false): break
		await process_frame
	if not check(plan.get("reason") == "district_limit_reached" and plan.get("impact", {}).get("population") == 1,
			"opening limit blocks premature district despite valid population preview"):
		return
	# Advance the test economy with GM commands. Keep zoning and family choices on player paths.
	var era := runtime.execute_gm_command("country.set_era", {"country_handle": view.country_handle,
		"era": 3, "include_current_era": "false"})
	var cash := runtime.execute_gm_command("economy.treasury_cash", {"amount": 1000000, "mode": "delta"})
	if not check(era.get("ok", false) and cash.get("ok", false), "test world queues first era and budget"):
		return
	if not await _run_days(clock, player, 6, 3): return
	var ceremony_deadline := Time.get_ticks_msec() + 10000
	while ui.is_era_ceremony_playing() and Time.get_ticks_msec() < ceremony_deadline:
		if ui._era_ceremony.can_skip(): ui._era_ceremony.skip()
		await process_frame
	if not check(not ui.is_era_ceremony_playing(), "map clear after era ceremony"): return
	clock.pause(true)
	for frame in 128:
		plan = player.preview_admin_district(cell, 0)
		if plan.get("can_create", false) and plan.get("impact", {}).get("ok", false): break
		await process_frame
	print("JOURNEY_DISTRICT ", plan)
	if not check(plan.get("can_create", false) and plan.get("impact", {}).get("ok", false), "available district and family preview"): return
	var impact: Dictionary = plan.impact
	var expected_changes := 0 if scope == WorldDifficulty.MarketScope.NATIONAL else 1
	check(impact.limit == 4 and impact.market_scope == scope and impact.market_cells_changed == expected_changes
		and impact.families.size() == 1 and impact.districts.back().after == 1, "family counted once in proposed district")
	Planning.set_active(ui, true)
	Planning.handle_map_cell(ui, cell)
	if not check(ui._district_planning_selected_cell == cell, "select district seat on map"): return
	check(Planning.clear_selected_candidate(ui) and ui._district_planning_selected_cell == -1, "cancel without charging")
	Planning.set_active(ui, false)
	Planning.set_active(ui, true)
	Planning.handle_map_cell(ui, cell)
	await process_frame
	var planning_rect: Rect2 = ui._district_planning_bar.get_global_rect()
	check(root.get_visible_rect().encloses(planning_rect) and planning_rect.end.y <= root.get_visible_rect().end.y - 96,
		"planning preview clears navigation")
	await capture("district-new")
	ui._district_planning_bar._name_input.text = "河谷"
	if not await _click_button(ui._district_planning_bar._confirm, "confirm district from map"): return
	if not check(not Planning.is_active(ui), "creation accepted"): return
	if not await _run_days(clock, player, 3): return
	var home: Dictionary
	var colony: Dictionary
	for frame in 128:
		home = economy.market_cell_snapshot(capital)
		colony = economy.market_cell_snapshot(cell)
		if home.get("ok", false) and colony.get("ok", false) and home.read_view_day == colony.read_view_day and colony.district_id != home.district_id: break
		await process_frame
	if not check(colony.get("district_id", 0) > 0 and colony.district_id != home.get("district_id")
		and colony.family_count == 1 and home.family_count == 1 and colony.family_remaining == 3
		and (home.market_id == colony.market_id) == (scope == WorldDifficulty.MarketScope.NATIONAL),
		"one household active in both districts and correct market sharing"): return
	print("JOURNEY_NEW_DISTRICT ", [home.district_id, colony.district_id, home.market_id, colony.market_id])
	for direction in 6:
		var neighbor: int = ui._map.neighbor_index(capital, direction)
		if neighbor < 0 or neighbor == cell or ui._map.is_water_arr[neighbor] != 0: continue
		check(runtime.execute_gm_command("economy.set_cell_population", {
			"cell": neighbor, "amount": 12, "mode": "set"}).get("ok", false), "populate neighboring territory")
		check(runtime.execute_gm_command("country.transfer_territory", {
			"cell": neighbor, "country_handle": view.country_handle}).get("ok", false), "transfer neighboring territory")
	if not await _run_days(clock, player, 2): return
	var front: Dictionary = player.preview_cell_assignment(colony.district_id, PackedInt32Array(), PackedInt32Array())
	if not check(not front.get("legal_frontier", []).is_empty(), "legal frontier for boundary planning"): return
	var pick: int = front.legal_frontier[0]
	# 优先覆盖跨区调整。未划区的边界格只影响目标区。
	for candidate in front.legal_frontier:
		if economy.market_cell_snapshot(candidate).get("district_id", 0) == home.district_id:
			pick = candidate
			break
	var affected := [int(colony.district_id)]
	var source_district := int(economy.market_cell_snapshot(pick).get("district_id", 0))
	if source_district > 0 and source_district != colony.district_id:
		affected.append(source_district)
	Planning.set_active(ui, true, -int(colony.district_id))
	Planning.handle_map_cell(ui, pick)
	for frame in 128:
		Planning.BoundaryRoutes.refresh(ui)
		if ui._district_boundary_session.view.get("impact", {}).get("ok", false): break
		await process_frame
	var edit: Dictionary = ui._district_boundary_session.view
	if not check(edit.get("accepted_assign_cells", []).has(pick) and edit.get("affordable", false)
		and edit.get("impact", {}).get("population") == 12 and edit.impact.market_cells_changed == expected_changes
		and edit.impact.districts.size() == affected.size() and edit.impact.districts.all(func(row): return row.id in affected)
		and edit.impact.families.is_empty(), "published boundary preview and cost"): return
	await process_frame
	var boundary_rect: Rect2 = ui._district_boundary_bar.get_global_rect()
	check(root.get_visible_rect().encloses(boundary_rect) and boundary_rect.end.y <= root.get_visible_rect().end.y - 96,
		"boundary preview clears navigation")
	await capture("district-boundary")
	if not await _click_button(ui._district_boundary_bar._confirm, "confirm boundary"): return
	check(ui._district_boundary_session.submitted.has(pick), "confirm assignment")
	Planning.set_active(ui, false)
	if not await _run_days(clock, player, 2): return
	var after: Dictionary = player.get_country_districts_snapshot()
	var matched := false
	for district in after.districts:
		if district.district_id == colony.district_id: matched = district.locked_cells.has(pick)
	check(matched, "boundary edit is committed to the selected district")
	# Give existing professions enough households, private businesses and goods
	# to qualify for three distinct milestones. No GM command creates a family.
	var pop: Dictionary
	for frame in 128:
		pop = economy.population_cell_snapshot(capital)
		if pop.get("ok", false) and pop.has("handles"): break
		await process_frame
	if not check(not pop.get("handles", []).is_empty(), "capital professions published"): return
	for handle in pop.handles:
		check(runtime.execute_gm_command("economy.add_population", {
			"cohort_handle": handle, "amount": 800}).get("ok", false), "grow incumbent profession")
	for good in ["gathered_plants", "grain", "clothing"]:
		check(runtime.execute_gm_command("economy.market_stock", {"cell": capital, "good_id": good,
			"quantity": 2000000, "mode": "delta"}).get("ok", false), "supply " + good)
	for building in ["gathering_ground", "subsistence_farm", "deadwood_gathering_camp"]:
		check(runtime.execute_gm_command("economy.adjust_building", {"cell": capital, "building_id": building,
			"count": 400, "mode": "delta"}).get("ok", false), "staff " + building)
	clock.set_speed(20.0)
	var until := Time.get_ticks_msec() + 30000
	var choices := 0
	var chosen := -1
	while clock.day_index() < 82 and Time.get_ticks_msec() < until:
		if player.family_founding_locked():
			var id := int(player.get("_family_founding_offer_id"))
			if chosen != id:
				var reward: Dictionary = runtime.player_confirmation_view().get("family_offer", {})
				if not reward.is_empty():
					var marker = game._decision_markers._family_marker
					if not marker.shown:
						await process_frame
						continue
					choices += 1
					if not check(choices <= 3 and reward.get("family_count") == choices and reward.get("cell") == capital,
						"only eligible district milestones can interrupt play"): return
					marker.pressed.emit()
					var dialog := ui._family_founding_dialog
					if choices == 3:
						while dialog._dealing and Time.get_ticks_msec() < until:
							await process_frame
						if not check(not dialog._dealing and dialog._archive_surface.modulate.a == 1.0,
							"fourth family fully revealed"): return
						check(dialog._prompt.text.contains("直辖区") and dialog._prompt.text.contains("3/4"),
							"fourth offer names the district and remaining place")
						await capture("district-fourth-family")
					else:
						dialog.reveal_all()
					if not check(dialog.visible and not dialog._cards[0].choose_button().disabled, "additional household selectable"): return
					if not await _click_button(dialog._cards[0].choose_button(), "found a family"): return
					chosen = id
			player._sync_family_founding_offer()
		elif clock.paused: clock.pause(false)
		await process_frame
	clock.pause(true)
	for frame in 128:
		home = economy.market_cell_snapshot(capital)
		if home.get("read_view_day", -1) >= 81: break
		await process_frame
	if not check(choices == 3 and home.get("family_count") == 4 and home.get("family_reserved") == 0
		and home.family_founding_reason == "district_full" and not player.family_founding_locked()
		and home.read_view_day >= 81, "four households and no fifth interruption across the next review"): return
	# Relocate the seat to the populated cell assigned above. Keep its identity
	# and the original colony's family even if the nearest boundaries change.
	var moving := int(colony.district_id)
	for frame in 128:
		plan = player.preview_admin_district(pick, moving)
		if plan.get("impact", {}).get("ok", false): break
		await process_frame
	print("JOURNEY_MOVE ",plan)
	if not check(plan.get("can_create", false) and plan.get("impact", {}).get("ok", false),
			"published seat relocation preview"): return
	check(plan.changed_cells.is_empty() and plan.impact.market_cells_changed == 0
		and plan.impact.population == 0 and plan.covered_cells.has(cell) and plan.covered_cells.has(pick)
		and plan.impact.families.is_empty() and plan.impact.districts.is_empty(),
		"moving the seat retains reachable members and their family")
	Planning.set_active(ui, true, moving)
	Planning.handle_map_cell(ui, pick)
	await process_frame
	if not check(ui._district_planning_selected_cell == pick, "map locks the new seat"): return
	await capture("district-move")
	if not await _click_button(ui._district_planning_bar._confirm, "confirm relocation from map"): return
	if not check(not Planning.is_active(ui), "relocation accepted"): return
	if not await _run_days(clock, player, 3): return
	var relocated := false
	for frame in 128:
		for row in player.get_country_districts_snapshot().get("districts", []):
			if row.district_id == moving and row.center_cell == pick and row.name_override == "河谷":
				relocated = true
		if relocated: break
		await process_frame
	if not check(relocated, "district keeps its name and identity after moving the seat"): return
	var seat: Dictionary
	for frame in 128:
		seat = economy.market_cell_snapshot(pick)
		colony = economy.market_cell_snapshot(cell)
		if seat.get("ok", false) and colony.get("ok", false) and seat.read_view_day == colony.read_view_day \
				and seat.district_id == moving and colony.district_id == moving: break
		await process_frame
	if not check(seat.get("district_id") == moving and seat.get("family_count") == 1
		and colony.get("family_count") == 1 and seat.market_id == colony.market_id,
		"relocation updates both actual family counts and the correct market scope"): return
	ui._right_panel.admin_district_remove_requested.emit(moving, pick)
	if not await _run_days(clock, player, 3): return
	for frame in 128:
		colony = economy.market_cell_snapshot(cell)
		seat = economy.market_cell_snapshot(pick)
		if seat.get("ok", false) and colony.get("ok", false) and seat.read_view_day == colony.read_view_day \
				and seat.district_id <= 0 and colony.district_id <= 0: break
		await process_frame
	check(seat.get("district_id", 1) <= 0 and colony.get("district_id", 1) <= 0
		and (seat.get("market_id") == colony.get("market_id")) == (expected_changes == 0)
		and colony.get("family_founding_reason") == "no_district",
		"disbanded district releases its members and applies market scope")
	var saves := OS.get_environment("PK_SAVE_DIR").replace("\\", "/").simplify_path()
	if not saves.is_absolute_path() or not saves.get_file().begins_with("journey-guide-"): return
	if not await _reload_slot("manual_2"): return
	var resumed: WorldRuntimeHost = game.get_node("RuntimeHost")
	var restored = resumed.get_generator().get_economy_facade()
	var restored_clock: WorldClock = game.get_node("WorldClock")
	var restored_player: PlayerController = game.get_node("PlayerController")
	if not await _run_days(restored_clock, restored_player, 8): return
	for frame in 128:
		home = restored.market_cell_snapshot(capital)
		colony = restored.market_cell_snapshot(cell)
		if home.get("ok", false) and colony.get("ok", false) and home.read_view_day == colony.read_view_day: break
		await process_frame
	check(home.get("family_count") == 4 and colony.get("district_id", 1) <= 0 and home.market_scope == scope
		and home.district_id > 0 and (home.market_id == colony.market_id) == (expected_changes == 0)
		and home.family_remaining == 0 and not restored_player.family_founding_locked(), "restored capital remains full after district removal")


func _reload_expedition(saves: String) -> bool:
	if not check(DirAccess.get_files_at(saves).is_empty(), "dedicated empty guide save directory"):
		return false
	return await _reload_slot("manual_1")


func _reload_slot(slot: String) -> bool:
	var saved: Dictionary = await root.get_node("GameSave").request_manual_save(slot)
	if not check(saved.get("ok", false), "save " + slot + " " + str(saved.get("code", ""))):
		return false
	var previous := game.get_instance_id()
	var started: Dictionary = root.get_node("GameFlow").begin_load_game(slot)
	if not check(started.get("ok", false), "load through GameFlow " + slot):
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
