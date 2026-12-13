extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

var _baseline: Dictionary = {}
var _stand_down := false


## Reuse the real construction/recruitment opening, never the scripted D20
## manual embarkation or the declaration. Verify Economy cohorts independently of the reported target.
func _run() -> void:
	await _run_world(false, true)
	_stand_down = true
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
	var paid := []
	var conversion_id := 0
	var labor := {}
	for day in range(1, 46):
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
		var snap := military.country_snapshot(scenario._player)
		if day in [15, 16, 20, 21, 30, 31, 40, 41] and (day < 40 or _stand_down):
			var request := _conversion_request(military.encode_state())
			_expect("one stable request while occupation change waits D%d" % day,
				request > 0 and (request > conversion_id if day % 5 == 0 else request == conversion_id))
			conversion_id = request
		paid.append(Vector3i(snap.get("payroll_paid_today", 0), snap.get("procurement_paid_today", 0), snap.get("upkeep_paid_today", 0)))
		if paid.size() > 30:
			paid.pop_front()
		if day < 15:
			continue
		var settlement := military.last_daily_report()
		_expect("actual structural movement, including final discharge D%d" % day,
			settlement.get("settled_recruits") == (2 if day in [17, 22] else 0)
			and settlement.get("settled_discharges") == (2 if day == 32 or (_stand_down and day == 42) else 0))
		_expect("aggregate expense agrees with Economy terminals D%d" % day,
			settlement.get("booked_payroll", -1) == settlement.get("settled_payroll_cash", -2)
			and settlement.get("booked_upkeep", -1) + settlement.get("booked_procurement", -1)
			== settlement.get("settled_purchase_cash", -3))
		var totals := Vector3i.ZERO
		for cash in paid:
			totals += cash
		_expect("exact trailing 30 receipt days D%d" % day, totals == Vector3i(snap.spend_payroll_30, snap.spend_procurement_30, snap.spend_upkeep_30))
		var pop := await _published_economy(scenario.economy.population_cell_snapshot.bind(scenario._capital), day)
		_expect("same-day economy and roster D%d" % day, snap.published_day == day and pop.get("read_view_day") == day)
		var employed := _profession_population(pop, "soldier")
		var unemployed := _profession_population(pop, "unemployed")
		labor[day] = unemployed
		@warning_ignore("integer_division")
		daily_pay[day] = snap.planned_payroll_30 - prior_payroll + prior_payroll / 30
		prior_payroll = snap.planned_payroll_30
		if day in [19, 24, 34]:
			_expect("treasury actually pays the standing cohort D%d" % day,
				int(snap.get("payroll_paid_today", -1)) == daily_pay[day - 1] and daily_pay[day - 1] > 0)
		if day == 37 and _stand_down:
			clock.current_day = 38.0
			var stand_down := player.request_command(&"military.force.set_target", {"mode": 0, "value": 0})
			var discharge := player.request_command(&"military.force.set_auto_discharge", {"enabled": true})
			_expect("zero-strength policy and discharge accepted", stand_down.get("effective_day") == 38 and discharge.get("effective_day") == 38)
		if day >= 38:
			# The same opening gains one resident on D41, before either army
			# can settle a conversion. Compare with the independent control.
			if not _stand_down:
				_baseline[day] = [pop.population, unemployed]
				_expect("control keeps standing strength D%d" % day, not snap.auto_discharge
					and snap.soldiers_total == 2 and employed == 2 and not snap.outgoing_heads
					and pop.population == (40 if day < 41 else 41) and _total_population(pop) == pop.population)
				continue
			_expect("discharge switch delivered D%d" % day, snap.auto_discharge)
			print("ZERO_DISCHARGE D", day, " roster=", snap.soldiers_total, " employees=", employed,
				" outgoing=", snap.outgoing_heads, " total=", pop.population, " rows=", _total_population(pop), " labor=", unemployed, " target=", snap.effective_target)
			_expect("zero-strength demobilization D%d" % day, snap.soldiers_total == (2 if day < 40 else 0)
				and snap.outgoing_heads == (2 if day in [40, 41] else 0) and employed == (2 if day < 42 else 0))
			_expect("no phantom refund D%d" % day, employed - snap.outgoing_heads == snap.soldiers_total
				and _baseline.has(day) and pop.population == _baseline[day][0] and _total_population(pop) == pop.population
				and unemployed == _baseline[day][1] + (2 if day >= 42 else 0))
			continue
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


static func _total_population(snapshot: Dictionary) -> int:
	var total := 0
	for heads in snapshot.populations:
		total += int(heads)
	return total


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


# PKMI bridge tail: four u64 cursors, count, then 92-byte pending rows.
static func _conversion_request(bytes: PackedByteArray) -> int:
	if bytes.size() < 48: return -1
	var pos := 12 + bytes.decode_u32(8) + 32
	if pos + 4 > bytes.size(): return -1
	var rows := bytes.decode_u32(pos)
	pos += 4
	if pos + rows * 92 != bytes.size(): return -1
	var request := -1
	for i in range(rows):
		if bytes.decode_u32(pos + 88) == 24 and bytes.decode_u32(pos + 72) == 1:
			if request != -1: return -1
			request = bytes.decode_s64(pos + 56)
		pos += 92
	return request
