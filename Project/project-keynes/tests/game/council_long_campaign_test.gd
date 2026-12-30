extends "res://tests/game/council_journey_test.gd"

# Full world calendar, independent from the short-calendar ledger fixtures.
# The host's existing test popup policy runs only after the manual journey.
var crossed_archive := false

func reload_house(flow: Node) -> void:
	await super.reload_house(flow)
	if failures != 0: return
	var host: WorldRuntimeHost = game.get_node("RuntimeHost")
	var player: PlayerController = game.get_node("PlayerController")
	var book = player.panel_access.council
	var length := int(book.frame.year_length)
	var keepers: Array = book.frame.records.filter(func(r): return r.kind == "build" and not r.open)
	var ordinary: Array = book.frame.records.filter(func(r): return r.kind == "tax" and not r.open)
	if not check(length >= 300 and keepers.size() == 1 and ordinary.size() == 1, "normal calendar and two resolved decisions"): return
	var keep_id := int(keepers[0].id)
	var tax_id := int(ordinary[0].id)
	var due := int(ordinary[0].date) + length * 8
	if not check(book.keep(keep_id), "pin a recent investment"): return
	var policy := host.set_gm_toggle("ui.suppress_popups", true)
	if not check(policy.get("ok", false), "admit the long-run simulation's popup policy"): return
	if not await _advance(due - 45): return
	var save: Dictionary = await root.get_node("GameSave").request_manual_save("manual_2")
	if not check(save.get("ok", false), "manual save before archive " + str(save.get("code", ""))): return
	var prior := game.get_instance_id()
	var start: Dictionary = flow.begin_load_game("manual_2")
	if not check(start.get("ok", false), "resume the eight-year campaign"): return
	var deadline := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < deadline:
		if current_scene is PlayerGame and current_scene.get_instance_id() != prior:
			game = current_scene
			if game.get_node("RuntimeHost").is_runtime_ready_for_ticks() and not game.get_node("UI")._loading_overlay.visible and root.get_node("GameSave")._pending_view.is_empty(): break
		await process_frame
	if not check(is_instance_valid(game) and game.get_instance_id() != prior and not game.get_node("UI")._loading_overlay.visible, "reloaded the original world"): return
	host = game.get_node("RuntimeHost")
	player = game.get_node("PlayerController")
	book = player.panel_access.council
	if not check(book.frame.day < due and book.frame.records.any(func(r): return r.id == tax_id), "ordinary record still detailed before deadline"): return
	if not await _advance(due + length / 2): return
	check(not book.frame.records.any(func(r): return r.id == tax_id), "ordinary decision archived after eight years")
	check(book.frame.records.any(func(r): return r.id == keep_id and r.pinned and r.speaker == keepers[0].speaker), "protected decision retains its author")
	check(book.frame.records.filter(func(r): return r.get("unlocked", false) and r.major).size() == 1, "claim still unique and permanent")
	var years: Array = book.frame.years.filter(func(y): return y.year == 0)
	if not check(years.size() == 1, "one report for the first year"): return
	var totals: Dictionary = years[0].totals
	check(years[0].get("built", 0) == 1, "the preserved building contributes one completed unit to its year")
	check(totals.get("tax/settled", 0) == 1 and totals.get("build/" + keepers[0].status, 0) == 1, "archived and pinned results counted once")
	var view = game.get_node("UI/UIRoot/PanelLayer/CouncilOverview")
	view.open()
	if not await _click_button(view.tabs[2], "open history after eight years"): return
	await process_frame
	if not await _click_button(view.page.get_child(0), "view annual summaries"): return
	await process_frame
	var year_link: Button
	for button in view.page.find_children("*", "Button", true, false):
		if button.get_meta("history_year", -1) == 0: year_link = button
	if not check(is_instance_valid(year_link), "first year retains a details link"): return
	view.scroll.ensure_control_visible(year_link)
	if not await _click_button(year_link, "inspect the first year's retained decisions"): return
	await process_frame
	check(view.visible and view._bindings.has(keep_id) and not view._bindings.has(tax_id), "yearly history links to surviving details")
	if not await _click_button(view.page.get_child(0), "return to annual summaries"): return
	check(view._annual and view.visible, "yearly history returns to the list")
	await process_frame
	var history: Array = host.annual_report_history(0, 64).get("reports", [])
	if not check(not history.is_empty(), "published reports can be opened from the council"): return
	var report := {}
	var annual_link: Button
	for button in view.page.find_children("*", "Button", true, false):
		if button.get_meta("route", "") != "annual": continue
		for candidate in history:
			if button.get_meta("subject", -1) == candidate.year and candidate.year == 0:
				annual_link = button
				report = candidate
				break
		if annual_link != null: break
	if not check(is_instance_valid(annual_link), "the selected year has an annual report link"): return
	view.scroll.ensure_control_visible(annual_link)
	if not await _click_button(annual_link, "compare the original annual report"): return
	await process_frame
	var ui: GameUIManager = game.get_node("UI")
	check(ui.is_annual_report_open() and not view.visible and player._annual_report_flow._report_id == report.id,
		"annual report, history and player selection identify the same year")
	var reader: AnnualReaderView = ui._annual_report_workspace.reader()
	var lookup := reader.find_child("CouncilYearToggle", true, false) as Button
	if not check(lookup != null and lookup.is_visible_in_tree(), "the original report can inspect its year's decisions"): return
	reader.scroll().scroll_vertical = int(lookup.get_global_rect().get_center().y - reader.get_global_rect().get_center().y)
	var before_seen := int(book.seen)
	if not await _click_button(lookup, "open decisions without leaving the report"): return
	await process_frame
	await process_frame
	var notes := reader.find_child("CouncilYearNotes", true, false)
	if not check(notes != null and notes.is_visible_in_tree(), "show reviewed decisions"): return
	var kept := notes.find_child("Decision%d" % keep_id, true, false)
	if not check(kept != null and notes.find_child("Decision%d" % tax_id, true, false) == null,
		"yearly report keeps the investment but never reconstructs the expired tax details"): return
	var words := PackedStringArray()
	for label in kept.find_children("*", "Label", true, false): words.append(label.text)
	var text := " ".join(words)
	check(text.contains("实付") and text.contains("竣工 1 座") and text.contains("当时建议") and text.contains(view.Copy.person_name(keepers[0].speaker)),
		"the report shows payment, original advice and the original name")
	if view.Copy.same_person(keepers[0].speaker, keepers[0].get("other", {})):
		check(text.count(view.Copy.person_name(keepers[0].speaker)) == 1 and text.contains("兼任财政顾问"),
			"an adviser with two portfolios signs once and explains both considerations")
	check(ui.is_annual_report_open() and not view.visible and player._annual_report_flow._report_id == report.id
		and book.seen == before_seen, "inspecting a year neither closes the report nor clears unrelated notifications")
	reader.scroll().scroll_vertical += int(kept.get_global_rect().position.y - reader.get_global_rect().position.y - 96.0)
	await process_frame
	await capture("council-year")
	ui.close_annual_report()
	crossed_archive = true

func _advance(target: int) -> bool:
	var player: PlayerController = game.get_node("PlayerController")
	var clock: WorldClock = game.get_node("WorldClock")
	var book = player.panel_access.council
	var last := int(book.frame.day)
	var started := Time.get_ticks_msec()
	var checkpoint := started
	clock.set_speed(50.0)
	clock.pause(false)
	while int(book.frame.day) < target:
		await process_frame
		var now := Time.get_ticks_msec()
		if int(book.frame.day) - last >= 100 or int(book.frame.day) >= target:
			var size := var_to_bytes(book.capture(player._country_facade)).size()
			print("COUNCIL_LONG day=", book.frame.day, " ms/day=", float(now - checkpoint) / (int(book.frame.day) - last),
				" bytes=", size, " records=", book.frame.records.size(), " years=", book.frame.years.size())
			last = int(book.frame.day)
			checkpoint = now
		if now - checkpoint > 60000:
			clock.pause(true)
			return check(false, "long campaign stopped at %s while waiting for %s" % [book.frame.day, player.player_confirmation_reason()])
	clock.pause(true)
	return true

func verify_journey() -> void:
	super.verify_journey()
	check(crossed_archive, "crossed a full eight-year archive boundary")
