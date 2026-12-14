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
	var last_lane_request := 0
	for day in range(1, 32):
		if day <= 6:
			scenario.issue_for_day(day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, scenario.economy, day):
			_expect("corps personnel day %d settles" % day, false)
			player.queue_free()
			return {}
		if day == 6:
			host.simulation_committed.disconnect(scenario._issue_military_on_boundary)
			clock.current_day = 7.0
			var ticket := player.request_command(&"military.corps.create", {"name": "预备军团",
				"int_pairs": PackedInt32Array([scenario._militia, 3])})
			_expect("admission is dated and needs no army or cell", ticket.get("effective_day") == 7)
		if day < 7:
			continue
		var snap := military.country_snapshot(scenario._player)
		if day == 18:
			var peer := military.country_snapshot(scenario._enemy)
			_expect("owned barracks replace muster and never appear in foreign capacity", snap.post_count > 0
				and not snap.local_muster_limit and not peer.post_count and peer.barracks.is_empty())
		var ledger := military.last_daily_report()
		_expect("only settled movements enter the D%d ledger" % day,
			ledger.get("settled_embarked") == (3 if day == 18 else 0)
			and ledger.get("settled_disembarked") == (2 if day == 23 else (1 if day == 28 else 0))
			and ledger.get("settled_lane_transfers") == 0 and ledger.get("settled_casualties") == 0)
		if day in [17, 22, 27]:
			var request := _lane_request(military.encode_state(), 30 if day == 17 else 31)
			_expect("each transfer has its own durable request D%d" % day, request > last_lane_request)
			last_lane_request = request
		var rows: Array = snap.get("corps", [])
		if (day >= 27 and rows.is_empty()) or day >= 29:
			_expect("disband returns all personnel before deleting the organization on D%d" % day,
				rows.is_empty() and snap.soldiers_total == 4 and snap.soldiers_garrisoned == 4
				and snap.soldiers_in_armies == 0)
			continue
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
			and row.unassigned_heads == maxi(0, row.target_heads - actual - pending) and snap.soldiers_total <= 4
			and snap.soldiers_total == snap.soldiers_garrisoned + actual + pending)
		if day == 17:
			_expect("pending intake has no independent map unit", snap.armies.is_empty() and row.army_handles.is_empty()
				and military.cell_snapshot(scenario._capital, scenario._player).armies.is_empty())
			_expect("unsettled batches cannot promise an arrival or report full readiness",
				row.get("fill_status") == "settling" and row.get("fill_days") == -1 and row.get("organization_q16") == -1)
		if day == 18:
			_expect("actual arrivals advance the organization history once",
				row.get("fill_status") == "full" and row.get("fill_days") == 0 and row.get("arrived_30") == 3)
		if day == 22:
			_expect("shrinking quota is not newly full", row.get("fill_status") == "returning")
		if day in [21, 24]:
			_expect("corps publishes its own settled payroll and history",
				int(row.get("paid_payroll_30", -1)) > 0 and row.get("arrived_30") == 3
				and row.get("losses_30") == 0 and not row.get("history", []).is_empty())
		if day in [21, 24, 27]:
			var frame: Dictionary = military.render_snapshot_for_slot(-1, snap.country_slot)
			var groups: Dictionary = frame.corps_map
			if day == 27:
				_expect("closing corps retires its map marker before personnel are released", groups.id.is_empty())
			else:
				_expect("actual personnel back map marker D%d" % day, frame.published_day == day
					and groups.id == PackedInt64Array([identity]) and groups.heads == PackedInt64Array([actual])
					and groups.target == PackedInt64Array([row.target_heads]) and groups.members == row.army_handles
					and groups.cell[0] == scenario._capital and groups.organization_q16[0] >= 0
					and groups.supply_q16[0] >= 0 and row.get("organization_q16") == groups.organization_q16[0]
					and row.get("supply_q16") == groups.supply_q16[0] and groups.offsets[1] == groups.members.size())
		saw_pending = saw_pending or pending > 0
		if day == 22:
			_expect("surplus remains in custody until return receipt", row.returning_heads == 2 and actual == 3)
		if day == 27:
			_expect("disband retains the organization until return receipt", row.closing and row.returning_heads == 1)
		if day == 21:
			clock.current_day = 22.0
			var edit := player.request_command(&"military.corps.edit", {"other": identity, "name": "预备军团",
				"int_pairs": PackedInt32Array([scenario._militia, 1])})
			_expect("shrink order sealed for D22", edit.get("effective_day") == 22)
		if day >= 24 and day <= 26:
			_expect("surplus returns to garrison on D%d" % day, actual == 1 and snap.soldiers_garrisoned == 3
				and row.target_heads == 1 and military.army(row.army_handles[0]).lane_population == 1)
		if day == 26:
			clock.current_day = 27.0
			var remove := player.request_command(&"military.corps.remove", {"other": identity})
			_expect("disband order sealed for D27", remove.get("effective_day") == 27)
		if actual == 3:
			var posted := 0
			for army in row.army_handles:
				posted += int(military.army(army).get("lane_population", -1))
			_expect("economy personnel lanes back the full corps on D%d" % day,
				posted == 3 and snap.soldiers_garrisoned == 1 and pending == 0)
			saw_full = true
	_expect("embarkation waits for an Economy receipt", saw_pending)
	_expect("national quota forms from real recruits without manual embarkation", saw_full)
	clock.current_day = 32.0
	var scout := player.request_command(&"military.scout.create", {"cell": scenario._capital})
	_expect("player cannot create a detached scout", not scout.ok)
	var direct := military.submit([{"op": "scout.create", "country": scenario._player, "cell": scenario._capital}])
	_expect("normal facade cannot create a detached scout", not direct.ok and direct.code == "front_command_required")
	var legacy := military.submit([{"op": "test.scout.create", "country": scenario._player, "cell": scenario._capital}])
	_expect("legacy scout fixture available for return settlement", legacy.ok)
	for day in [32, 33]:
		_publish_day(host, clock, day)
		_expect("scout day %d settles" % day, await _wait_golden_read_boundary(host, scenario.economy, day))
	var after := military.country_snapshot(scenario._player)
	_expect("only one scout leaves and the post remains staffed", after.armies.size() == 1
		and after.soldiers_total == 4 and after.soldiers_garrisoned == 3 and after.soldiers_in_armies == 1)
	var extra := military.submit([{"op": "test.scout.create", "country": scenario._player, "cell": scenario._capital}])
	_expect("repeated scouting cannot drain the garrison", not extra.ok and extra.code == "scout_already_exists")
	if after.armies.size() == 1:
		var handle := int(after.armies[0].handle)
		_expect("independent scout has exploration controls", military.army(handle).get("scout_actions") == true)
		clock.current_day = 34.0
		var task := player.request_command(&"military.army.explore", {"army": handle, "cell": scenario._capital,
			"cells": PackedInt32Array([scenario._capital]), "radius": 1})
		_expect("peaceful exploration routed through controller", task.get("effective_day") == 34)
		_publish_day(host, clock, 34)
		_expect("exploration day settles", await _wait_golden_read_boundary(host, scenario.economy, 34))
		var route: Dictionary = military.army(handle).get("exploration", {})
		_expect("executor builds the actual exploration ring, not the supplied single cell",
			route.get("started_day") == 34 and int(route.get("selected", 0)) > 1)
		clock.current_day = 35.0
		var station := player.request_command(&"military.army.station", {"army": handle})
		_expect("scout can return to the post", station.get("effective_day") == 35)
		for day in [35, 36]:
			_publish_day(host, clock, day)
			_expect("return day %d settles" % day, await _wait_golden_read_boundary(host, scenario.economy, day))
			var returned := military.country_snapshot(scenario._player)
			var transit := 1 if day == 35 else 0
			_expect("scout does not leave custody before the economy receipt on D%d" % day,
				returned.armies.size() == transit and returned.soldiers_garrisoned == 4 - transit
				and returned.soldiers_in_armies == transit and returned.soldiers_total == 4)
	player.queue_free()
	return {}


static func _lane_request(bytes: PackedByteArray, opcode: int) -> int:
	if bytes.size() < 48:
		return -1
	var at := 12 + bytes.decode_u32(8) + 32
	if at + 4 > bytes.size():
		return -1
	var count := bytes.decode_u32(at)
	at += 4
	if at + count * 92 != bytes.size():
		return -1
	var request := -1
	for i in count:
		if bytes.decode_u32(at + 88) == opcode and bytes.decode_u32(at + 72) == 1:
			if request != -1:
				return -1
			request = bytes.decode_s64(at + 56)
		at += 92
	return request
