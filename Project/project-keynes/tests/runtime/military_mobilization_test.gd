extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

## Reuse the real construction/recruitment opening, never the scripted D20
## manual embarkation or the declaration. Verify Economy cohorts independently of the reported target.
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
	var prior_payroll := 0
	var daily_pay := {}
	var labor := {}
	for day in range(1, 38):
		if day <= 6:
			scenario.issue_for_day(day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, scenario.economy, day):
			_expect("mobilization day %d settles" % day, false)
			break
		if day == 6:
			host.simulation_committed.disconnect(scenario._issue_military_on_boundary)
			clock.current_day = 7.0
			var initial := player.request_command(&"military.force.set_target", {"mode": 0, "value": 2})
			_expect("standing policy accepted", initial.get("effective_day") == 7)
		if day < 15:
			continue
		var snap := military.country_snapshot(scenario._player)
		var pop := await _published_economy(scenario.economy.population_cell_snapshot.bind(scenario._capital), day)
		_expect("same-day economy and roster D%d" % day, snap.published_day == day and pop.get("read_view_day") == day)
		var employed := _profession_population(pop, "soldier")
		var unemployed := _profession_population(pop, "unemployed")
		labor[day] = unemployed
		@warning_ignore("integer_division")
		daily_pay[day] = snap.spend_payroll_30 - prior_payroll + prior_payroll / 30
		prior_payroll = snap.spend_payroll_30
		# POD conversion is submitted for E = D+1 after D's roster was booked.
		# Its structural change becomes visible at E+1, not on E's publication.
		var entering := 2 if day in [15, 16, 20, 21] else 0
		var leaving := 2 if day in [30, 31] else 0
		_expect("pending occupation changes are explicit on D%d" % day,
			snap.enlisting_heads == entering and snap.outgoing_heads == leaving)
		_expect("economic occupation plus pending changes equals roster D%d" % day,
			employed + entering - leaving == snap.soldiers_total and pop.population == 40)
		if day in [18, 27]:
			clock.current_day = float(day + 1)
			var change := player.request_command(&"military.set_mobilization", {"tier": 3 if day == 18 else 0})
			_expect("mobilization order dated D%d" % (day + 1), change.get("effective_day") == day + 1)
		if day == 18:
			_expect("preview respects actual post capacity", snap.mobilization_preview[3].recruits == 2)
		if day >= 17:
			var expected := 4 if day >= 20 and day < 30 else 2
			_expect("no immediate headcount change or duplicate refund D%d" % day, snap.soldiers_total == expected)
			var occupation := 4 if day >= 22 and day < 32 else 2
			_expect("economic soldier cohort D%d" % day, employed == occupation)
	_expect("two volunteers leave the labor pool and return once", labor[21] - labor[22] == 2
		and labor[32] - labor[31] == 2 and labor[33] == labor[32])
	_expect("real payroll demand rises and falls with mobilization", daily_pay[19] > 0
		and daily_pay[22] == 2 * daily_pay[19] and daily_pay[32] == daily_pay[19])
	player.queue_free()
	return {}


static func _profession_population(snapshot: Dictionary, stable_id: String) -> int:
	var catalog_ids: PackedStringArray = snapshot.get("profession_stable_ids", PackedStringArray())
	var rows: PackedInt32Array = snapshot.get("profession_ids", PackedInt32Array())
	var pops: PackedInt64Array = snapshot.get("populations", PackedInt64Array())
	var total := 0
	for row in range(mini(rows.size(), pops.size())):
		var profession := int(rows[row])
		if profession >= 0 and profession < catalog_ids.size() \
				and String(catalog_ids[profession]) == stable_id:
			total += int(pops[row])
	return total
