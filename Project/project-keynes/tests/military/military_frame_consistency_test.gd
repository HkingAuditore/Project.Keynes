extends SceneTree

const View := preload("res://scripts/ui/military_view_model.gd")
const Peace := preload("res://scripts/ui/military_peace_view_model.gd")
var failures := 0
var day := 40
var revision := 9


func army(handle: int) -> Dictionary:
	return {"ok": true, "handle": handle, "published_day": day, "published_revision": revision,
		"headcount": day}


func evaluate_peace(_id: int, _country: int, _terms: Array) -> Dictionary:
	return {"ok": true, "published_day": day, "published_revision": revision, "price": 7.0}


func check(value: bool, label: String) -> void:
	if not value:
		failures += 1
		print("[FAIL] ", label)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var vm := View.new()
	var peace := Peace.new()
	var war := {"war_id": 2, "start_day": 35, "attacker_slot": 1, "defender_slot": 3}
	var snapshot := {"country_slot": 1, "published_day": 40, "published_revision": 9,
		"wars": [war], "armies": [army(4)], "corps": [{"id": 3, "actual_heads": 40}]}
	var model := {"current_day": 45, "military": {"available": true, "snapshot": snapshot,
		"facade": self, "armies": [army(4)]}}
	vm.configure(model)
	peace.configure(model)
	check(vm.war_card(war).days == 5, "war duration uses the military publication")
	check(vm.convoy_rows([{"eta_day": 42}])[0].eta == 2, "transport ETA uses that same day")
	check(vm.build("corps").corps[0].actual_heads == 40, "corps use the same snapshot")
	check(vm._dossier_army(4).get("headcount") == 40, "matching detail allowed")
	day = 41
	check(vm._dossier_army(5).is_empty(), "reject detail from the next day even at equal revision")
	check(not peace._evaluate(2, 0, []).ok, "do not quote a future peace evaluation")
	snapshot.published_day = 41
	snapshot.armies = [army(4)]
	vm.configure(model)
	check(vm._dossier_army(4).get("headcount") == 41, "old dossier cache discarded on rebind")
	check(vm._armies[0].headcount == 41, "prefer embedded formations to stale outer list")
	revision = 10
	check(vm._dossier_army(6).is_empty(), "reject same-day detail from another revision")
	vm.configure({"current_day": 7, "military": {"available": true, "snapshot": {}}})
	check(vm._day == 7, "unstamped offline fixture retains its calendar")
	var fixture = preload("res://tests/military/military_workspace_screenshot.gd")
	var session = fixture.FixtureSession.new()
	var workspace = preload("res://scenes/ui/military_workspace.tscn").instantiate()
	root.add_child(workspace)
	var first: Dictionary = fixture.session_model(session)
	workspace.set_model(first)
	var overview: Dictionary = workspace.view_model().build("overview")
	for card in workspace._kpi_row.get_children():
		check(card.dense, "overview never repeats readiness notes under the metrics")
	check(overview.insights.any(func(item): return item.id == "morale"), "low morale stays visible in the readiness note")
	var heads := 0
	for segment in overview.composition:
		heads += int(segment.value)
	check(heads == 18640 and overview.composition.size() == 2, "training is a subset, not a third force")
	check(overview.kpis[0].caption.contains("3360"), "in-training residents do not reduce the deficit twice")
	check(overview.get("training_note", "") == "其中在训 1450 人", "training is shown as context, not a second total")
	var start := int(first.military.snapshot.published_day)
	var next := first.duplicate(true)
	next.military.snapshot.published_day = start + 1
	workspace._last_refresh_ms = Time.get_ticks_msec()
	workspace.refresh_model(next)
	check(workspace.view_model().published_day() == start, "throttle does not advance the model behind visible widgets")
	var latest := next.duplicate(true)
	latest.military.snapshot.published_day = start + 2
	latest.military.snapshot.corps[0].actual_heads = 3141
	latest.military.snapshot.soldiers_training = 0
	workspace.refresh_model(latest)
	for chapter in ["corps", "war", "armies", "forces", "overview"]:
		workspace.select_chapter(chapter)
		var current = workspace.view_model()
		check(current.published_day() == start + 2 and current.build("corps").corps[0].actual_heads == 3141
			and current.front_rows(7).size() == 2 and current.war_cards()[0].days == start + 2 - int(latest.military.snapshot.wars[0].start_day),
			"chapter switches to the latest whole frame: " + chapter)
	check(workspace._composition_bar.total_text.is_empty() and workspace._spend_bar.total_text.is_empty(),
		"zero trainees clear the note without repeating either KPI total")
	check(not workspace._refresh_pending, "chapter draw consumes pending refresh exactly once")
	workspace.refresh_model(first)
	workspace.set_model(latest)
	workspace._flush_pending_refresh()
	check(workspace.view_model().published_day() == start + 2, "rebind cancels an older pending publication")
	var ready := latest.duplicate(true)
	ready.military.snapshot.published_day = start + 3
	ready.military.snapshot.effective_target = 18640
	ready.military.snapshot.training = []
	for unit in ready.military.armies:
		unit.morale_q16 = 65536
		unit.supply_ratio_q16 = 65536
	workspace.set_model(ready)
	check(not workspace.get_node("%InsightNote").visible, "no empty paper or all-clear filler when readiness has no issues")
	workspace.set_model(first)
	check(workspace.get_node("%InsightNote").visible, "a later warning restores the readiness note")
	workspace.queue_free()
	await process_frame
	print("military frame consistency: %d failures" % failures)
	quit(int(failures != 0))
