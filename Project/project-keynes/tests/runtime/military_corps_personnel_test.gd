extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

## Reuse the real construction/recruitment opening, never the scripted D20
## manual embarkation or the declaration. All field personnel must be automatic.
func _run() -> void:
	await _run_world(false, true)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var scenario := MilitaryScenario.new(host, _expect)
	if not await scenario.ready(MAX_SLICES_PER_DAY):
		return {}
	var military: MilitaryFacade = scenario._military
	var player := PlayerController.new()
	root.add_child(player)
	player.configure(null, null, host, clock, null)
	player.refresh_country_binding()
	clock.set_speed(SPEED)
	var saw_pending := false
	var saw_full := false
	var identity := 0
	for day in range(1, 26):
		if day <= 6:
			scenario.issue_for_day(day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, scenario.economy, day):
			_expect("corps personnel day %d settles" % day, false)
			break
		if day == 6:
			host.simulation_committed.disconnect(scenario._issue_military_on_boundary)
			clock.current_day = 7.0
			var ticket := player.request_command(&"military.corps.create", {"name": "预备军团",
				"int_pairs": PackedInt32Array([scenario._militia, 3])})
			_expect("admission is dated and needs no army or cell", ticket.get("effective_day") == 7)
		if day < 7:
			continue
		var snap := military.country_snapshot(scenario._player)
		var rows: Array = snap.get("corps", [])
		_expect("one persistent organization on D%d" % day, rows.size() == 1)
		if rows.size() != 1:
			break
		var row: Dictionary = rows.front()
		if not identity:
			identity = int(row.id)
		var actual := int(row.actual_heads)
		var pending := int(row.incoming_heads)
		print("CORPS_FLOW day=%d total=%d garrison=%d arrived=%d pending=%d" % [day,
			snap.soldiers_total, snap.soldiers_garrisoned, actual, pending])
		_expect("no mint or duplicated claim on D%d" % day, row.id == identity and actual + pending <= 3
			and actual + pending + row.unassigned_heads == 3 and snap.soldiers_total <= 4
			and snap.soldiers_total == snap.soldiers_garrisoned + actual + pending)
		saw_pending = saw_pending or pending > 0
		if actual == 3:
			var posted := 0
			for army in row.army_handles:
				posted += int(military.army(army).get("lane_population", -1))
			_expect("economy personnel lanes back the full corps on D%d" % day,
				posted == 3 and snap.soldiers_garrisoned == 1 and pending == 0)
			saw_full = true
	_expect("embarkation waits for an Economy receipt", saw_pending)
	_expect("national quota forms from real recruits without manual embarkation", saw_full)
	player.queue_free()
	return {}
