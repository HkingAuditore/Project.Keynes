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
	var paid := []
	var conversion_id := 0
	var labor := {}
	for day in range(1, 55):
		if day == 1:
			var grant: Dictionary = scenario._country.grant_technology(scenario._player, &"tech.military.conscription", 2, 920001, true)
			_expect("unlock conscription", grant.get("ok", false))
		if day <= 6:
			scenario.issue_for_day(day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, scenario.economy, day):
			_expect("mobilization day %d settles" % day, false)
			break
		if day == 6:
			host.simulation_committed.disconnect(scenario._issue_military_on_boundary)
			clock.current_day = 7.0
			var corps := player.request_command(&"military.corps.create", {"name": "征召军团",
				"int_pairs": PackedInt32Array([military.unit_ids().find("conscript"), 4])})
			_expect("one four-person establishment", corps.get("effective_day") == 7)
			var initial := player.request_command(&"military.force.set_target", {"mode": 0, "value": 2})
			_expect("standing policy accepted", initial.get("effective_day") == 7)
		var snap := military.country_snapshot(scenario._player)
		if day in [23, 34, 38] or (_stand_down and day == 46):
			var request := _conversion_request(military.encode_state(), 30 if day < 38 else 31)
			_expect("distinct durable transfer request D%d" % day, request > conversion_id)
			conversion_id = request
		paid.append(Vector3i(snap.get("payroll_paid_today", 0), snap.get("procurement_paid_today", 0), snap.get("upkeep_paid_today", 0)))
		if paid.size() > 30:
			paid.pop_front()
		if day < 15:
			continue
		var settlement := military.last_daily_report()
		_expect("actual structural movement, including final discharge D%d" % day,
			settlement.get("settled_recruits") == (2 if day in [24, 35] else 0)
			and settlement.get("settled_discharges") == (2 if day == 39 or (_stand_down and day == 47) else 0))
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
		if day == 25:
			clock.current_day = 26.0
			var war := military.submit([{"op": "war.declare_forced", "country": scenario._player, "other": scenario._enemy, "effective_day": 26}])
			var call_up := player.request_command(&"military.set_mobilization", {"tier": 3})
			_expect("mobilization dated D26", war.get("effective_day") == 26 and call_up.get("effective_day") == 26)
		if day == 37:
			_expect("one war through D37", snap.wars.size() == 1)
			if snap.wars.size() == 1:
				var peace := military.submit([{"op": "test.peace.respond", "country": scenario._player,
					"other": snap.wars[0].war_id, "count": 1, "effective_day": 38}])
				_expect("peace dated D38", peace.get("effective_day") == 38)
		if day == 45 and _stand_down:
			clock.current_day = 46.0
			var disband := player.request_command(&"military.corps.remove", {"other": snap.corps[0].id})
			_expect("disband dated D46", disband.get("effective_day") == 46)
		var expected := 0 if day < 24 or (_stand_down and day >= 47) else (4 if day >= 35 and day < 39 else 2)
		_expect("D%d only the corps holds soldiers" % day, snap.soldiers_total == expected and not employed
			and not snap.soldiers_garrisoned and not snap.enlisting_heads and not snap.outgoing_heads
			and snap.soldiers_in_armies == expected and _total_population(pop) == pop.population)
		_expect("D%d training holds no residents" % day, snap.soldiers_training == (2 if day in range(15, 24) or day in range(26, 35) else 0))
		if day in [25, 36, 40]:
			_expect("D%d pay reaches only enlisted people" % day, snap.payroll_paid_today == (44387 if day == 36 else 22193))
		if day >= 45:
			if not _stand_down:
				_baseline[day] = [pop.population, unemployed]
			else:
				var returned := 2 if day >= 47 else 0
				_expect("D%d no phantom refund" % day, pop.population == _baseline[day][0] + returned
					and unemployed == _baseline[day][1] + returned)
	_expect("two volunteers leave and return once", labor[34] - labor[35] == 2 and labor[39] - labor[38] == 2)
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
static func _conversion_request(bytes: PackedByteArray, opcode: int) -> int:
	if bytes.size() < 48: return -1
	var pos := 12 + bytes.decode_u32(8) + 32
	if pos + 4 > bytes.size(): return -1
	var rows := bytes.decode_u32(pos)
	pos += 4
	if pos + rows * 92 != bytes.size(): return -1
	var request := -1
	for i in range(rows):
		if bytes.decode_u32(pos + 88) == opcode and bytes.decode_u32(pos + 72) == 1:
			if request != -1: return -1
			request = bytes.decode_s64(pos + 56)
		pos += 92
	return request
