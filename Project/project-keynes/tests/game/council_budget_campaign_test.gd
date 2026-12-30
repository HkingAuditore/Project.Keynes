extends "res://tests/game/council_journey_test.gd"

const Notes = preload("res://scripts/ui/council/council_text.gd")
var submitted := []
var samples := {}
var pending := {}
var compared := false

func _orders(frame: Dictionary) -> Array:
	return frame.get("records", []).filter(func(row): return row.kind == "budget" and row.sequence in submitted)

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
	var era: Dictionary = player.get_era_advancement_snapshot()
	var goals: Array = book.frame.goals.filter(func(g): return g.key == "era")
	if not check(goals.size() == 1 and era.get("conditions", []).size() > 0, "one current advancement target"): return
	var goal: Dictionary = goals[0]
	var tip := Notes.advice(player, goal, book.frame)
	var research: Dictionary = era.conditions[0]
	check(research.mandatory and not research.met and goal.actions.has("technology") and tip.contains("还差 %d 项" % (research.target - research.current)), "mandatory technology gap matches era panel")
	var view = ui.get_node("UIRoot/PanelLayer/CouncilOverview")
	view.open()
	view._expand("era")
	await process_frame
	await process_frame
	view.scroll.scroll_vertical = int(view.scroll.get_v_scroll_bar().max_value)
	check(view._bindings.era.text == tip, "visible era guidance " + tip)
	await capture("council-era")
	view._expand("money")
	await process_frame
	await process_frame
	var treasury: Button
	for button in view.page.find_children("*", "Button", true, false):
		if button.get_meta("route", "") == "treasury": treasury = button
	if not check(is_instance_valid(treasury), "finance goal offers treasury"): return
	view.scroll.ensure_control_visible(treasury)
	print("Finance report ", view._bindings.money.text)
	await capture("council-finance")
	if not await _click_button(treasury, "open procurement from finance"): return
	await process_frame
	var page = ui._country_panel._economy_workspace._fiscal_page
	if not check(page != null and page.national_slider() != null and page.national_slider().is_visible_in_tree(), "treasury link reaches a visible purchase slider"): return
	await capture("budget")
	ui.close_country_panel()
	for shares in [[310, 4000, 2000, 4000], [470, 3000, -1, -1], [610, 8000, 3000, 1000], [500, 6000, -1, -1]]:
		var request := NationalProcurementSlider.submit_policy(player, shares[0], shares[1], shares[2], shares[3])
		if not check(request.get("ok", false), "player submitted budget " + str(request)): return
		submitted.append(request.sequence)
	clock.pause(false)
	while _orders(book.frame).size() < submitted.size() and Time.get_ticks_msec() < limit: await process_frame
	clock.pause(true)
	var rows := _orders(book.frame)
	if not check(rows.size() == 4, "one receipt per budget"): return
	check(rows[2].status == "rejected" and rows[2].reason == "procurement_share_over_allocated", "overallocated shares refused")
	print("Inherited allocation ", player.get_procurement_policy(), " last request ", rows[3].status)
	if not check(rows[3].status == "rejected" and rows[3].reason == "procurement_share_over_allocated", "inherited shares count toward the limit"): return
	var policy := player.get_procurement_policy()
	check(policy.research_share_bp == 3000 and policy.era_share_bp == 2000 and policy.colonization_share_bp == 4000, "original panel also retains previously set shares")
	check(Notes.details(player, rows[2]).contains("合计超过 100%"), "actionable refusal in plain language")
	if not check(rows[0].status in ["budget_wait", "replaced"] and rows[1].open and rows[1].status in ["budget_wait", "budget_active"], "acceptance alone never proves spending"): return
	pending = book.frame.duplicate(true)
	received.append(true)

func _branch(reloaded: bool) -> void:
	var clock: WorldClock = game.get_node("WorldClock")
	var player: PlayerController = game.get_node("PlayerController")
	var book = player.panel_access.council
	var last := int(pending.day)
	var through := last + 12
	var deadline := Time.get_ticks_msec() + 30000
	clock.set_speed(5.0 if reloaded else 1.0)
	clock.pause(false)
	while last < through and Time.get_ticks_msec() < deadline:
		await process_frame
		var date := int(book.frame.day)
		if date == last: continue
		if not check(date == last + 1, "budget day " + str(date)): break
		last = date
		if not reloaded:
			samples[date] = book.frame.duplicate(true)
		else:
			if not check(samples.get(date) == book.frame, "same actual spend and policy after load day " + str(date)): break
	clock.pause(true)
	var rows := _orders(book.frame)
	if not check(rows.size() == 4 and rows[0].status == "replaced" and not rows[0].has("budget_paid") and rows[1].status == "budget_settled"
		and rows[2].status == "rejected" and rows[3].status == "rejected", "last valid order alone gets the result"): return
	var row: Dictionary = rows[1]
	check(row.applied.treasury_share_bp == 470 and row.applied.research_share_bp == 3000 and row.applied.era_share_bp == 2000 and row.applied.colonization_share_bp == 4000, "omitted shares preserved and rejected order did not displace policy")
	check(row.daily[0] > 0 and row.budget_paid == PackedInt64Array([0, 0, 0]) and row.date > row.applied_day, "no demand, dated allocation and zero purchases")
	check(Notes.details(player, row).contains("本期实付") and Notes.details(player, row).contains("20%（沿用）"), "history separates real spend and inherited split")
	if reloaded:
		compared = last == through and failures == 0
		var view = game.get_node("UI/UIRoot/PanelLayer/CouncilOverview")
		view.open()
		view._tab(2)
		await process_frame
		await process_frame
		view.scroll.scroll_vertical = 0
		await process_frame
		check(view._bindings[row.id].text == Notes.details(player, row), "history uses the verified budget details")
		await capture("council-budget")
		view.close()
		await _research_budget(player, clock)

func _research_budget(player: PlayerController, clock: WorldClock) -> void:
	var book = player.panel_access.council
	var catalog: Dictionary = player._country_facade.native_catalog()
	var tech: int = book.frame.research
	if not check(tech >= 0 and tech < catalog.technology_ids.size(), "real research candidate available"): return
	check(not player.panel_access.lock_reason("military").contains("战团组织") and book.frame.war_status.is_empty(), "unknown research hidden before prerequisite")
	var research := player.request_command(PlayerController.COMMAND_RESEARCH_ENQUEUE,
		{"technology_id":catalog.technology_ids[tech], "domain":catalog.technology_domain_indices[tech]})
	if not check(research.ok, "player independently queued research"): return
	var deadline := Time.get_ticks_msec() + 30000
	var queued_at := int(book.frame.day)
	clock.set_speed(1.0)
	clock.pause(false)
	while book.frame.day == queued_at and Time.get_ticks_msec() < deadline: await process_frame
	clock.pause(true)
	# Starter points cover only the first study. The next study has a real
	# demand for purchases and is the military prerequisite in this campaign.
	var war: int = book.frame.war_tech
	if not check(book.frame.records.any(func(r): return r.kind == "research" and r.subject == tech and r.status == "learned")
		and war >= 0 and book.frame.war_status == "available" and player.panel_access.lock_reason("military").contains("战团组织"), "starter study reveals the military prerequisite"): return
	var next := player.request_command(PlayerController.COMMAND_RESEARCH_ENQUEUE,
		{"technology_id":catalog.technology_ids[war], "domain":catalog.technology_domain_indices[war]})
	if not check(next.ok, "player queues the revealed military research"): return
	clock.pause(false)
	while book.frame.day < next.effective_day and Time.get_ticks_msec() < deadline: await process_frame
	clock.pause(true)
	if not check(book.frame.studies.has(war) and book.frame.war_status == "queued" and not book.frame.military, "research demand appears before budget freeze"): return
	var first := await _research_spend(player, clock)
	if not check(first.get("daily", [0,0])[1] > 0 and first.budget_paid[0] == 0, "research is funded but no points were purchased"): return
	var hint: Dictionary = first.get("research_source", {})
	if not check(hint.get("missing", 0) > 0 and hint.cell == book.frame.capital and player._economy_facade.building_type_ids()[hint.type] == "early_knowledge_institution",
		"funded research shows the actual prerequisite building and material gap " + str(hint)): return
	var ui: GameUIManager = game.get_node("UI")
	var view = ui.get_node("UIRoot/PanelLayer/CouncilOverview")
	view.open()
	view._tab(0)
	view._expand("science")
	await process_frame
	await process_frame
	var producer: Button
	for button in view.page.find_children("*", "Button", true, false):
		if button.get_meta("route", "") == "producer": producer = button
	if not check(is_instance_valid(producer) and view._bindings.supply.text.contains("还缺"), "research recommends checking a producer"): return
	view.scroll.ensure_control_visible(producer)
	await capture("council-supply")
	var serial: int = book.frame.serial
	if not await _click_button(producer, "inspect a research producer"): return
	await process_frame
	var panel = ui._right_panel
	if not check(panel.building_workspace_open() and panel._state.last_construction_search == player._economy_facade.building_display_name(hint.type)
		and serial == book.frame.serial and clock.paused, "producer opens the correct construction search and never gives orders"): return
	panel.close_detail()
	var plan := {"cell_idx":book.frame.capital, "building_id":&"early_knowledge_institution", "ownership_policy":&"treasury_sponsored_private"}
	var lack := player.request_command(PlayerController.COMMAND_CONSTRUCTION_BUILD, plan)
	if not check(lack.ok, "player tries construction without enough supplies"): return
	clock.pause(false)
	while book.frame.day < lack.effective_day and Time.get_ticks_msec() < deadline: await process_frame
	clock.pause(true)
	var declined: Array = book.frame.records.filter(func(r): return r.kind == "build" and r.sequence == lack.sequence)
	if not check(declined.size() == 1 and declined[0].status == "rejected" and declined[0].reason == "construction_materials_insufficient"
		and Notes.details(player, declined[0]).contains("建材不足"), "real material refusal kept without recording a completion"): return
	# Controlled contrast after the ordinary journey. Supply logs through the
	# test console. The producer, its staff, purchases and payments stay real.
	var host: WorldRuntimeHost = game.get_node("RuntimeHost")
	var logs := host.execute_gm_command("economy.treasury_good", {"country_handle":book.frame.country,
		"good_id":"logs", "quantity":100.0, "mode":"delta"})
	if not check(logs.ok, "test fixture provides construction timber"): return
	var delivery := int(book.frame.day)
	clock.pause(false)
	while book.frame.day == delivery and Time.get_ticks_msec() < deadline: await process_frame
	clock.pause(true)
	var building := player.request_command(PlayerController.COMMAND_CONSTRUCTION_BUILD, plan)
	if not check(building.ok, "fund a local producer of research points " + str(building)): return
	var finish := int(book.frame.day) + 10
	clock.pause(false)
	var works := {}
	while book.frame.day < finish and Time.get_ticks_msec() < deadline:
		await process_frame
		for row in book.frame.records:
			if row.kind == "build" and row.sequence == building.sequence: works = row
		if works.has("first_output_day") or works.get("status") == "rejected": break
	clock.pause(true)
	if not check(works.has("first_output_day"), "knowledge institution delivered " + str(works.get("reason"))): return
	var second := await _research_spend(player, clock)
	check(second.get("daily", [0,0])[1] > 0 and second.budget_paid[0] > 0, "active research actually pays for technology points")
	check(not second.has("research_source") and not book.frame.goals.any(func(g): return g.has("research_source")), "supply hint retired after production")
	view.open()
	view._tab(2)
	await process_frame
	await process_frame
	view.scroll.scroll_vertical = 0
	await process_frame
	await capture("council-spend")
	view.close()
	var before_hint := hint.duplicate(true)
	var end := int(book.frame.day) + 300
	var until := Time.get_ticks_msec() + 30000
	var progress := 0
	clock.set_speed(50.0)
	clock.pause(false)
	while book.frame.day < end and not book.frame.military and Time.get_ticks_msec() < until:
		await process_frame
		progress = maxi(progress, book.frame.studies.get(war, {}).get("points", 0))
	clock.pause(true)
	print("Military access day ", book.frame.day, " progress ", progress, " status ", book.frame.war_status, " confirmation ", player.player_confirmation_reason())
	if not check(progress > 0 and book.frame.military and player.panel_access.lock_reason("military").is_empty(), "actual research leads to an open military workspace"): return
	check(book.frame.records.filter(func(r): return r.kind == "military" and r.status == "unlocked").size() == 1, "one military unlock")
	check(book.frame.records.any(func(r): return r.id == first.id and r.research_source == before_hint), "later production cannot rewrite the original shortage")
	view.open()
	view._tab(0)
	view._expand("military")
	await process_frame
	await process_frame
	var army: Button
	for button in view.page.find_children("*", "Button", true, false):
		if button.get_meta("route", "") == "military": army = button
	if not check(is_instance_valid(army), "newly opened military action visible"): return
	view.scroll.ensure_control_visible(army)
	await capture("council-military")
	if not await _click_button(army, "visit military workspace"): return
	await process_frame
	check(ui._country_panel._military_workspace.is_visible_in_tree() and clock.paused, "military link opens the panel while paused")
	ui.close_country_panel()

func _research_spend(player: PlayerController, clock: WorldClock) -> Dictionary:
	var book = player.panel_access.council
	var deadline := Time.get_ticks_msec() + 30000
	var request := NationalProcurementSlider.submit_policy(player, 400, 10000, 0, 0)
	if not check(request.get("ok", false), "research budget submitted"): return {}
	var until := int(book.frame.day) + 5
	clock.pause(false)
	while book.frame.day < until and Time.get_ticks_msec() < deadline:
		await process_frame
		var matches: Array = book.frame.records.filter(func(r): return r.kind == "budget" and r.sequence == request.sequence)
		if matches.is_empty() or matches[0].open: continue
		clock.pause(true)
		var result: Dictionary = matches[0]
		var actual: Dictionary = player._economy_facade.country_procurement_snapshot(player._player_country_handle)
		while actual.get("read_view_pending", false) and Time.get_ticks_msec() < deadline:
			await process_frame
			actual = player._economy_facade.country_procurement_snapshot(player._player_country_handle)
		print("Research budget ", Notes.details(player, result), " economy ", actual.get("research_cash_spent_last_epoch"), " on day ", actual.get("read_view_day"))
		check(book.frame.day == result.date and actual.get("ok", false) and not actual.get("policy_pending", true)
			and actual.get("read_view_day") == result.date and result.status == "budget_settled" and result.budget_paid[0] == actual.get("research_cash_spent_last_epoch", -1), "research purchase agrees with economic ledger on the same day")
		return result
	clock.pause(true)
	check(false, "research budget settled within five days")
	return {}

func reload_house(flow: Node) -> void:
	var save: Dictionary = await root.get_node("GameSave").request_manual_save("manual_1")
	if not check(save.get("ok", false), "safe save while observing budget"): return
	await _branch(false)
	if not check(samples.size() == 12, "twelve days of uninterrupted evidence"): return
	var previous := game.get_instance_id()
	var start: Dictionary = flow.begin_load_game("manual_1")
	if not check(start.get("ok", false), "reload budget"): return
	var limit := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < limit:
		if current_scene is PlayerGame and current_scene.get_instance_id() != previous:
			game = current_scene
			if game.get_node("RuntimeHost").is_runtime_ready_for_ticks() and not game.get_node("UI")._loading_overlay.visible and root.get_node("GameSave")._pending_view.is_empty(): break
		await process_frame
	if not check(is_instance_valid(game) and game.get_instance_id() != previous and game.get_node("PlayerController").panel_access.council.frame == pending, "same purchase records after load"): return
	await _branch(true)

func verify_journey() -> void:
	check(compared, "all twelve days match across save, speed and budget settlement")
