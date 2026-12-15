extends SceneTree

const Guide = preload("res://scripts/game/clan_guide.gd")
var failures := 0

class Receipts extends RefCounted:
	var rows := []
	func poll_worker_command_receipts(cursor: int, _limit: int) -> Dictionary:
		return {"last_publication_sequence": cursor + rows.size(), "receipts": rows}


func _check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		push_error(description)


func _initialize() -> void:
	var player := PlayerController.new()
	player._player_country_handle = 7
	var guide = player.clan_guide
	guide.bind(player, 0)
	guide.mode = "active"
	var catalog := {}
	for lesson in Guide.Lessons.MAIN + Guide.Lessons.EVENTS:
		_check(not catalog.has(lesson.id) and not lesson.body.is_empty() and not lesson.hint.is_empty(), lesson.id)
		catalog[lesson.id] = true
	_check(guide.current().id == "home" and guide.events().is_empty(), "fresh campaign")
	player.command_completed.emit(&"construction.build", {"ok": true, "sequence": 23})
	player.command_settled.emit(&"construction.build", {"ok": false, "sequence": 23})
	player.command_settled.emit(&"construction.build", {"ok": true, "cell_idx": 0, "country_handle": 8, "building_id": "farm"})
	_check(not guide.completed.has("build"), "reject failed and foreign construction")
	player.command_settled.emit(&"construction.build", {"ok": true, "cell_idx": 0, "country_handle": 7, "building_id": "farm"})
	_check(guide.completed.has("build") and guide.built_cell == 0 and guide.current().id == "home", "early construction")
	var country := Receipts.new()
	player.command_completed.emit(&"country.tax.set_default", {"ok": true, "request_ids": PackedInt64Array([42])})
	var saved: Dictionary = guide.capture()
	guide.restore(saved)
	country.rows = [{"request_id": 91, "status": "Committed"}, {"request_id": 42, "status": "RejectedAtExecution"}]
	guide.on_commit(country)
	_check(not guide.completed.has("tax") and guide.pending_tax.is_empty(), "rejected tax and unrelated receipt")
	player.command_completed.emit(&"country.tax.set_default", {"ok": true, "request_ids": [43]})
	country.rows = [{"request_id": 43, "status": "Committed"}]
	guide.on_commit(country)
	_check(guide.completed.has("tax"), "published tax")
	for code in ["PREPARING", "STARTED", "RETURNED"]:
		player.command_settled.emit(&"family.colonization.start", {"ok": true, "code": code})
	_check(not guide.completed.has("dispatch") and not guide.completed.has("land"), "return recovers dispatch")
	for handle in [11, 12]:
		player.command_settled.emit(&"family.colonization.start", {"ok": true, "code": "PREPARING", "expedition_handle": handle})
	guide.restore(guide.capture())
	player.command_settled.emit(&"family.colonization.cancel", {"ok": true, "code": "CANCELLED", "expedition_handle": 11})
	_check(guide.completed.has("dispatch"), "another expedition is still preparing")
	player.command_settled.emit(&"family.colonization.cancel", {"ok": true, "code": "CANCELLED", "expedition_handle": 12})
	_check(not guide.completed.has("dispatch"), "cancelling preparations leaves no arrival to wait for")
	player.command_settled.emit(&"family.colonization.start", {"ok": true, "code": "STARTED", "expedition_handle": 13})
	player.command_settled.emit(&"family.colonization.start", {"ok": true, "code": "TARGET_LOST_RETURNING", "expedition_handle": 13})
	_check(not guide.completed.has("dispatch"), "lost destination permits immediate replanning")
	player._on_family_colonization_settled({"ok": true, "code": "CLAIMED", "country_handle": 7, "target_cell": 5})
	_check(guide.new_cell == 5 and guide.events().size() == 1, "new territory and optional event")
	for lesson in Guide.Lessons.MAIN:
		if not guide.completed.has(lesson.id):
			_check(guide.current().id == lesson.id, "order " + lesson.id)
			guide.finish(lesson.id)
	_check(guide.current().is_empty(), "all core lessons reachable")
	_check(guide.has_pending_events(), "events still pending before completion")
	guide.finish("politics")
	guide.finish("military", true)
	_check(guide.has_pending_events(), "diplomacy event still pending")
	guide.finish("diplomacy")
	_check(not guide.has_pending_events(), "all events completed or skipped")
	var fresh := Guide.new()
	for lesson in Guide.Lessons.MAIN:
		if lesson.id == "land":
			break
		fresh.finish(lesson.id, true)
	_check(fresh.current().is_empty(), "skip dispatch omits travel and settlement without a target")
	_check(not fresh.completed.has("land"), "skip records no claim")
	guide.restore({"version": 2})
	_check(guide.mode == "off", "unknown version")
	player.free()
	print("clan guide: %d failures" % failures)
	quit(1 if failures else 0)
