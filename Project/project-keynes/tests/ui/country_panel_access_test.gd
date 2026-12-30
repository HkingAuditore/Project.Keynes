extends SceneTree

const CellProjection = preload("res://scripts/ui/cell_inspector_live_projection.gd")
var failures := 0

class PublishedWorld extends RefCounted:
	var map := MapData.new(1, 1)
	var researched := false
	var required := false

	func current_map() -> MapData:
		return map

	func native_catalog() -> Dictionary:
		return {"technology_ids": PackedStringArray(["other", "tech.military.war_bands"])}

	func has_completed_technology(handle: int, tech: int) -> bool:
		return handle == 12 and tech == 1 and researched

	func player_confirmation_view() -> Dictionary:
		return {"reason": "ideology_choice_required" if required else ""}

	func get_military_facade():
		return self

	func cell_snapshot(_cell: int) -> Dictionary:
		return {}


func _initialize() -> void:
	_run.call_deferred()


func _expect(label: String, value: bool) -> void:
	if not value:
		failures += 1
		push_error(label)


func _run() -> void:
	var controller := PlayerController.new()
	var world := PublishedWorld.new()
	controller._player_country_handle = 12
	controller._runtime_host = world
	controller._country_facade = world
	var access = controller.panel_access
	access.bind_country(controller)
	var game = load("res://scenes/player_game.tscn").instantiate()
	var ui: GameUIManager = game.get_node("UI")
	game.remove_child(ui)
	game.free()
	root.add_child(ui)
	ui._inspector_view_model = CellInspectorViewModel.new()
	ui._inspector_view_model._generator = world
	ui.set_player_controller(controller)
	ui._map = world.map
	ui._country_view_model = CountryViewModel.new()
	var book = preload("res://scenes/ui/clan_guide_book.tscn").instantiate()
	book.attach(ui, controller, 0)
	var guide = controller.clan_guide
	_expect("ordinary campaign hides handbook", not book.bookmark.visible and not book.card.visible)
	guide.dawn = true
	book._set_mode("manual")
	_expect("tutorial retains handbook after graduation", book.bookmark.visible and not book.card.visible)
	guide.dawn = false
	for lesson in guide.Lessons.MAIN:
		guide.finish(lesson.id, true)
	book._set_mode("finished")
	_expect("skipping the entire guide grants no events", guide.events().is_empty())
	var bar = ui._country_action_bar._buttons
	var panel := ui._country_panel
	for key in ["technology", "economy"]:
		_expect(key, not bar[key].disabled)
	for key in ["military", "politics", "diplomacy", "ideology"]:
		ui.open_country_section(key)
		_expect("locked route " + key, not panel.is_panel_open())
	_expect("military hidden", not _military_action(ui))
	for code in ["STARTED", "PREPARING", "RELOCATED", "RETURNED"]:
		access.observe_receipt(12, {"country_handle": 12, "code": code, "ok": true})
	access.observe_receipt(12, {"country_handle": 13, "code": "CLAIMED", "ok": true})
	access.observe_receipt(12, {"country_handle": 12, "code": "CLAIMED", "ok": false})
	_expect("only own successful claim counts", bar.politics.disabled)
	world.map.discovered_foreign_country = true
	access.refresh(controller)
	_expect("independent contact", not bar.diplomacy.disabled and bar.military.disabled and bar.politics.disabled)
	await _read_new_event(ui, book, "diplomacy")
	world.researched = true
	access.refresh(controller)
	_expect("both military entries", not bar.military.disabled and _military_action(ui))
	await _read_new_event(ui, book, "military")
	_expect("mobile nav", not panel._mobile_nav_buttons.military.disabled and panel._nav_buttons.politics.disabled)
	world.required = true
	panel.show_section("ideology", {"loading": true})
	_expect("required offer", panel.is_panel_open() and panel.politics_active_tab() == "ideology")
	world.required = false
	ui.sync_panel_access()
	_expect("temporary access ends", not panel.is_panel_open() and bar.politics.disabled)
	access.observe_receipt(12, {"country_handle": 12, "code": "CLAIMED", "ok": true})
	_expect("claim opens politics", not bar.politics.disabled)
	_expect("first claim announces the unlock", ui._research_toast.visible_texts().has("政务面板已解锁"))
	ui._research_toast.dismiss_kind("section_unlocked")
	var saved := controller.capture_view_state()
	world.map.discovered_foreign_country = false
	world.researched = false
	access.restore(controller, {"country_panel_access": {"version": 1, "opened": {"politics": "false"}}})
	_expect("malformed data cannot grant access", bar.politics.disabled and bar.diplomacy.disabled and bar.military.disabled)
	access.restore(controller, saved)
	_expect("restore is silent", ui._research_toast.visible_texts().is_empty())
	_expect("saved milestones survive", not bar.politics.disabled and not bar.diplomacy.disabled and not bar.military.disabled)
	guide.completed.clear()
	book._set_mode("finished")
	book.bookmark.pressed.emit()
	for section in ["politics", "military", "diplomacy"]:
		_expect("next unread chapter " + section, book.lesson.get("id") == section and not book.browsing)
		ui._country_view_model._section_cache[section] = {"available": true, "country_name": "测试聚落"}
		await book._locate()
		book._acknowledge()
	_expect("all late chapters acknowledged", guide.events().is_empty() and guide.collapsed and not book.card.visible and not book.bookmark.visible)
	book.bookmark.pressed.emit()
	_expect("finished guide index can close", book.browsing and book.page.get_child(-1).get_child(0).text == "收起目录")
	book.page.get_child(-1).get_child(0).pressed.emit()
	_expect("closing index preserves future notifications", guide.mode == "finished" and guide.collapsed and not book.bookmark.visible)
	access.council.accept({"country":12, "day":8, "politics":false, "military":false, "diplomacy":false})
	access.restore(controller, saved)
	_expect("published locks override stale presentation history", bar.politics.disabled and bar.military.disabled and bar.diplomacy.disabled)
	var notices := []
	access.changed.connect(func(new_sections): notices.append_array(new_sections))
	access.observe_receipt(12, {"country_handle":12, "code":"CLAIMED", "ok":true})
	_expect("early receipt does not precede published day", bar.politics.disabled and notices.is_empty())
	access.council.accept({"country":12, "day":9, "politics":true, "military":false, "diplomacy":false})
	access.refresh(controller)
	access.refresh(controller)
	_expect("published claim unlocks exactly once", not bar.politics.disabled and notices == ["politics"])
	notices.clear()
	_expect("unknown military prerequisite is not disclosed by a disabled button",
		bar.military.disabled and not bar.military.tooltip_text.contains("战团组织") and not access.lock_reason("military").contains("战团组织"))
	var hints := {"available":"战团组织", "queued":"队列", "activating":"生效", "":"科研"}
	var day := 9
	for state in hints:
		day += 1
		access.council.accept({"country":12, "day":day, "politics":true, "military":false, "diplomacy":false, "war_status":state})
		access.refresh(controller)
		_expect("military tooltip follows published research without granting access " + state,
			bar.military.disabled and notices.is_empty() and bar.military.tooltip_text.contains(hints[state])
			and bar.military.tooltip_text.contains("战团组织") == (state != ""))
	access.council.accept({"country":12, "day":day + 1, "politics":true, "military":true, "diplomacy":false})
	access.refresh(controller)
	_expect("military unlock requires mastery", not bar.military.disabled and notices == ["military"])
	ui.queue_free()
	await process_frame
	controller.free()
	print("country panel access: %d failures" % failures)
	quit(1 if failures else 0)


func _read_new_event(ui: GameUIManager, book, id: String) -> void:
	var guide = book.guide
	_expect("new event bookmark " + id, book.bookmark.visible and book.bookmark.text.contains("新见闻"))
	book.bookmark.pressed.emit()
	_expect("bookmark opens unread event " + id, not book.browsing and book.lesson.get("id") == id)
	book._acknowledge()
	_expect("cannot confirm before viewing " + id, not guide.completed.has(id))
	ui._country_view_model._section_cache[id] = {"available": true, "country_name": "测试聚落"}
	await book._locate()
	_expect("event navigates to " + id, ui._country_panel.is_panel_open() and ui._country_panel.current_section() == id)
	book._acknowledge()
	_expect("event read " + id, guide.completed.has(id) and guide.events().is_empty())
	_expect("hide finished guide after late event " + id, not book.bookmark.visible and not book.card.visible and guide.mode == "finished")
	ui.close_country_panel()


func _military_action(ui: GameUIManager) -> bool:
	var tabs := CellProjection._visible_tabs(ui._inspector_view_model, 0, true, false, {"population": 1})
	_expect("no duplicate military top tab", not CellProjection._has_tab(tabs, "military"))
	return bool(CellProjection._military_action(ui._inspector_view_model, 0, true, false).available)
