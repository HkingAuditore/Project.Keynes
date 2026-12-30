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
	guide.restore({"version": 1, "mode":"active", "completed":{"build":true}})
	_check(not guide.dawn and guide.completed.has("build"), "legacy progress retained")
	var campaign := Guide.new()
	campaign.start_dawn()
	campaign.collapsed = true
	campaign.completed.founding = true
	campaign.pending_build = 11
	campaign.pending_dispatch = 18
	campaign.pending_tax = {42:true}
	campaign.evidence = {"diplomacy_sequence":35, "order":{"corps":7, "cell":418, "day":9}, "before_tax":{"实收":100}}
	campaign.checkpoint = 3
	var restored := Guide.new()
	restored.restore(campaign.capture())
	_check(restored.capture() == campaign.capture(), "pending orders and baselines survive reload")
	restored._dawn_result("diplomacy.open_borders", {"sequence":34, "ok":true})
	_check(not restored.completed.has("peace"), "ignore unrelated receipt")
	restored._dawn_result("diplomacy.open_borders", {"sequence":35, "ok":false, "code":"invalid_target"})
	_check(not restored.completed.has("peace"), "invalid diplomacy must be retried")
	_check(not restored.evidence.has("diplomacy_sequence"), "completed request cleared before retry")
	restored.evidence.diplomacy_sequence = 36
	restored._dawn_result("diplomacy.open_borders", {"sequence":36, "ok":false, "code":"opinion_too_low"})
	_check(restored.completed.has("peace"), "legal proposal may be declined")
	for id in Guide.Dawn.CONTENT:
		var step := Guide.Dawn.lesson(id)
		_check(step.body.length() <= 32 and step.action.length() <= 24, "concise instruction " + id)
	var request := {"sequence":38, "day":20, "id":0, "previous":PackedInt64Array([3])}
	var row := {"id":4, "actual_heads":1, "target_heads":2, "service_type":1}
	_check(Guide._matches_recruit(row, request, 20), "new two-head conscript corps")
	_check(not Guide._matches_recruit(row, request, 19), "ignore unpublished order")
	for invalid in [{"id":3}, {"actual_heads":0}, {"target_heads":20}, {"service_type":0}]:
		_check(not Guide._matches_recruit(row.merged(invalid, true), request, 21), "reject unrelated corps or composition")
	campaign.evidence.recruit_requested = request
	restored.restore(campaign.capture())
	_check(restored.capture() == campaign.capture(), "restore pending recruit request")
	var broken := campaign.capture()
	broken.evidence.recruit_requested.erase("previous")
	restored.restore(broken)
	_check(restored.mode == "off" and not restored.dawn and restored.completed.is_empty() and restored.evidence.is_empty() and restored.pending_build < 0, "reject incomplete guide as a whole")
	var legacy := campaign.capture()
	legacy.version = 2
	legacy.evidence.recruit_requested = true
	restored.restore(legacy)
	_check(restored.dawn and restored.mode == "active" and not restored.evidence.has("recruit_requested"), "legacy orders do not certify a new corps")
	for invalid in [{"pending_tax":{0:true}}, {"version":4}, {"scenario":2}, {"completed": {"build":"yes"}}, {"evidence":{"consumer_note":5}}]:
		restored.restore(campaign.capture().merged(invalid, true))
		_check(restored.mode == "off" and restored.evidence.is_empty() and restored.pending_tax.is_empty(), "reject incomplete continuation " + str(invalid))
	var active := Guide.new()
	active.start_dawn()
	active.track_order(&"research.enqueue", {"technology_id":"tech.early_knowledge_institution"}, {"request_ids":[81]})
	country.rows = [{"request_id":80, "status":"RejectedAtExecution"}]
	active.on_commit(country)
	_check(active.evidence.has("research_requested"), "unrelated receipt must not dismiss research")
	country.rows = [{"request_id":81, "status":"RejectedAtExecution"}]
	active.on_commit(country)
	_check(not active.evidence.has("research_requested") and active.feedback.has("technology"), "rejected research can be resubmitted")
	active.completed.tax = true
	active.pending_tax = {82:true}
	country.rows = [{"request_id":82,"status":"RejectedAtExecution"}]
	active.on_commit(country)
	_check(active.pending_tax.is_empty() and active.feedback.has("review"), "tax reversal rejection stays on review")
	var skipped := Guide.new()
	skipped.start_dawn()
	for group in Guide.Dawn.STEPS:
		for id in group:
			if id == "station": break
			skipped.finish(id, true)
		if "station" in group: break
	_check(skipped.current().id not in ["station", "expenses"], "no deployment or payroll without a corps or settlement")
	_check(not skipped.completed.has("station"), "skipping prerequisites is not arrival")
	skipped.finish("expenses", true)
	skipped.finish("diplomacy", true)
	_check(skipped.current().id == "recap", "skip unavailable diplomatic proposals together with the roster")
	var away := Guide.new()
	away.start_dawn()
	for id in ["home", "clock", "population", "resources", "build", "speed"]: away.finish(id)
	away.built_cell = 0
	_check(away.current().id == "production", "production follows the purchase")
	away.finish("production", true)
	_check(away.current().id == "market" and not away.completed.has("harvest"), "no harvest report without observing production")
	away.restore(away.capture())
	_check(away.current().id == "market", "an omitted harvest stays omitted after reload")
	var detour := Guide.new()
	detour.start_dawn()
	for id in ["home", "clock", "population", "resources"]: detour.finish(id)
	player._world_clock = WorldClock.new()
	detour.bind(player, 0)
	detour.admitted(&"construction.build", {"ok":true, "sequence":123})
	detour.finish("build", true)
	_check(detour.current().id == "market" and detour.pending_build < 0, "skip cancels the teaching wait only")
	detour.settled(&"construction.build", {"ok":true, "sequence":123, "cell_idx":0, "settled_day":6, "building_id":"farm"})
	_check(detour.current().id == "market" and detour.skipped.has("build") and not detour.completed.has("build"), "late receipt must not rewind lessons after a skip")
	detour.finish("market")
	detour.finish("consumer")
	detour.finish("decision", true)
	detour.finish("treasury")
	_check(detour.current().id == "tax", "ready for the income tax trial")
	var unrelated := {"ok":true, "request_ids":[641]}
	detour.track_order(&"country.tax.set_default", {"kind":2}, unrelated)
	detour.admitted(&"country.tax.set_default", unrelated)
	_check(detour.pending_tax.is_empty() and not detour.evidence.has("original_tax"), "another tax kind is not an income tax trial")
	player._world_clock.free()
	player._world_clock = null
	detour.finish("tax", true)
	detour.finish("technology", true)
	detour.finish("dispatch", true)
	detour.new_cell = 14
	_check(detour.current().id == "diplomacy", "unrelated territorial changes do not send the player back to skipped content")
	var investing := Guide.new()
	investing.start_dawn()
	for id in ["home", "clock", "population", "resources", "build", "market", "consumer", "decision"]:
		investing.finish(id, true)
	investing.evidence.decision = "build"
	investing.bind(player, 0)
	investing.admitted(&"construction.build", {"ok":true,"sequence":201})
	for seq in [202, 201]:
		investing.settled(&"construction.build", {"ok":seq == 202,"sequence":seq})
		_check(not investing.completed.has("reinvest"), "failed and unrelated orders do not count as reinvestment")
	investing.admitted(&"construction.build", {"ok":true,"sequence":203})
	investing.settled(&"construction.build", {"ok":true,"sequence":203,"cash_paid":320})
	_check(investing.completed.has("reinvest") and investing.evidence.reinvestment == 320, "match actual reinvestment receipt")
	var final_lesson := Guide.new()
	final_lesson.start_dawn()
	final_lesson.new_cell = 55
	for group in Guide.Dawn.STEPS:
		for id in group:
			if id == "fieldwork": break
			final_lesson.finish(id, true)
	_check(final_lesson.current().id == "fieldwork", "independent check after reaching a second town")
	restored.restore(final_lesson.capture())
	_check(restored.current().id == "fieldwork" and restored.new_cell == 55, "return to the same town on reload")
	restored.finish("fieldwork", true)
	_check(restored.current().id == "recap" and not restored.completed.has("fieldwork"), "skip final exercise without awarding credit")
	final_lesson.completed.recap = true
	_check(final_lesson.current().is_empty(), "previous graduation stays final")
	var help = preload("res://scripts/ui/components/dawn_guidance.gd")
	var good := {"good_id":"grain", "name":"谷物", "household_demand_float":2.0, "business_demand_float":1.0,
		"procurement_demand_float":1.0, "supply_float":3.0}
	_check(help.flow_question(good).answer == 0, "demand includes procurement and industry")
	good.import_flow_float = 1.001
	_check(help.flow_question(good).answer == 2, "identical rounded amounts read as equal")
	good.import_flow_float = 2.0
	_check(help.flow_question(good).answer == 1, "displayed supply includes market imports")
	for invalid in [{}, {"good_id":"grain"}, good.merged({"supply_float":NAN}, true), good.merged({"import_flow_float":INF}, true), good.merged({"household_demand_float":"?"}, true)]:
		_check(help.flow_question(invalid).is_empty(), "incomplete flow is not a valid question")
	var bar = preload("res://scripts/ui/components/military/military_headcount_bar.gd").new()
	root.add_child(bar)
	await process_frame
	bar.set_context(0, 20)
	bar._step(1, false)
	bar._step(1, false)
	_check(bar.value == 2, "two clicks should let a small settlement recruit two people")
	bar.free()
	guide.restore({"version": 99})
	_check(guide.mode == "off", "unknown version")
	player.free()
	print("clan guide: %d failures" % failures)
	quit(1 if failures else 0)
