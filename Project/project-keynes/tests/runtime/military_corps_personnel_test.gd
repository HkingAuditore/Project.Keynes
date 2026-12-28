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
	for day in range(1, 47):
		if day == 1:
			var grant: Dictionary = scenario._country.grant_technology(scenario._player, &"tech.military.standing_army", 2, 920001, true)
			_expect("standing troops unlocked for this peacetime scenario", grant.get("ok", false))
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
				"rally_cell": scenario._capital, "int_pairs": PackedInt32Array([military.unit_ids().find("standing"), 3])})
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
			ledger.get("settled_embarked") == (3 if day == 33 else 0)
			and ledger.get("settled_disembarked") == (2 if day == 38 else (1 if day == 43 else 0))
			and ledger.get("settled_lane_transfers") == (3 if day == 34 else 0) and ledger.get("settled_casualties") == 0)
		if day in [32, 37, 42]:
			var request := _lane_request(military.encode_state(), 30 if day == 32 else 31)
			_expect("each transfer has its own durable request D%d" % day, request > last_lane_request)
			last_lane_request = request
		var rows: Array = snap.get("corps", [])
		if (day >= 42 and rows.is_empty()) or day >= 44:
			_expect("disband returns all personnel before deleting the organization on D%d" % day,
				rows.is_empty() and snap.soldiers_total == 0 and snap.soldiers_garrisoned == 0
				and snap.soldiers_in_armies == 0)
			continue
		_expect("one persistent organization on D%d" % day, rows.size() == 1)
		if rows.size() != 1:
			break
		var row: Dictionary = rows.front()
		if day <= 32:
			_expect("no enlisted soldier before the receipt D%d" % day, not snap.soldiers_total and not row.actual_heads and not snap.payroll_paid_today
				and row.rally_cell == scenario._capital and row.effective_rally_cell == scenario._capital)
		if not identity:
			identity = int(row.id)
		var actual := int(row.actual_heads)
		if day in [32, 33, 34, 38]:
			var population := preload("res://scripts/ui/local_army_population.gd")
			_expect("D%d local and national personnel follow the same published corps" % day,
				population.for_cell(military, scenario._capital, scenario._player).population == actual
				and population.for_country(military, scenario._player).population == actual)
		var pending := int(row.incoming_heads)
		print("CORPS_FLOW day=%d total=%d garrison=%d arrived=%d pending=%d" % [day,
			snap.soldiers_total, snap.soldiers_garrisoned, actual, pending])
		_expect("no mint or duplicated claim on D%d" % day, row.id == identity and actual + pending <= 3
			and row.unassigned_heads == maxi(0, row.target_heads - actual - pending) and snap.soldiers_total <= 3 and not snap.soldiers_garrisoned
			and snap.soldiers_total == snap.soldiers_garrisoned + actual + pending)
		if day == 32:
			_expect("pending intake has no independent map unit", snap.armies.is_empty() and row.army_handles.is_empty()
				and military.cell_snapshot(scenario._capital, scenario._player).armies.is_empty())
			_expect("unsettled batches cannot promise an arrival or report full readiness",
				row.get("fill_status") == "settling" and row.get("fill_days") == -1 and row.get("organization_q16") == -1)
		if day == 33:
			_expect("actual arrivals advance the organization history once",
				row.get("fill_status") == "full" and row.get("fill_days") == 0 and row.get("arrived_30") == 3)
		if day == 37:
			_expect("shrinking quota is not newly full", row.get("fill_status") == "returning")
		if day in [36, 39]:
			var consumption: Dictionary = military.army(row.army_handles[0]).get("lane_consumption", {})
			_expect("D%d army consumption reports paid wages" % day, int(consumption.get("income", 0)) > 0)
			var supplied := 0
			var personal := 0
			var valid := int(consumption.get("days", 0)) > 0 and int(consumption.get("people", 0)) == actual
			for need in consumption.get("needs", []):
				valid = valid and need.target > 0 and need.filled >= 0 and need.filled <= need.target and need.cost >= 0
				if need.state:
					supplied += 1
					valid = valid and need.cost == 0
				else:
					personal += 1
			_expect("D%d army publishes ration and personal consumption (%d + %d)" % [day, supplied, personal],
				valid and supplied == 2 and personal > 0)
			var local := preload("res://scripts/ui/local_army_population.gd")
			var cohorts := []
			local.apply_to_cohort_rows(cohorts, {"population": 1},
				local.for_cell(military, scenario._capital, scenario._player), func(v: int) -> String: return str(v))
			_expect("soldier dossier includes all published needs", cohorts.size() == 1
				and cohorts.front().demand_rows.size() == supplied + personal and cohorts.front().demand_groups.size() == 2)
			_expect("corps publishes its own settled payroll and history",
				int(row.get("paid_payroll_30", -1)) > 0 and row.get("arrived_30") == 3
				and row.get("losses_30") == 0 and not row.get("history", []).is_empty())
		if day in [36, 39, 42]:
			var frame: Dictionary = military.render_snapshot_for_slot(-1, snap.country_slot)
			var groups: Dictionary = frame.corps_map
			if day == 42:
				_expect("closing corps retires its map marker before personnel are released", groups.id.is_empty())
			else:
				_expect("actual personnel back map marker D%d" % day, frame.published_day == day
					and groups.id == PackedInt64Array([identity]) and groups.heads == PackedInt64Array([actual])
					and groups.target == PackedInt64Array([row.target_heads]) and groups.members == row.army_handles
					and groups.cell[0] == scenario._capital and groups.organization_q16[0] >= 0
					and groups.supply_q16[0] >= 0 and row.get("organization_q16") == groups.organization_q16[0]
					and row.get("supply_q16") == groups.supply_q16[0] and groups.offsets[1] == groups.members.size())
		saw_pending = saw_pending or row.ready_heads == 3
		if day == 37:
			_expect("surplus remains in custody until return receipt", row.returning_heads == 2 and actual == 3)
		if day == 42:
			_expect("disband retains the organization until return receipt", row.closing and row.returning_heads == 1)
		if day == 36:
			clock.current_day = 37.0
			var edit := player.request_command(&"military.corps.edit", {"other": identity, "name": "预备军团",
				"int_pairs": PackedInt32Array([military.unit_ids().find("standing"), 1])})
			_expect("shrink order sealed for D37", edit.get("effective_day") == 37)
		if day >= 39 and day <= 41:
			_expect("surplus becomes civilian on D%d" % day, actual == 1 and snap.soldiers_garrisoned == 0
				and row.target_heads == 1 and military.army(row.army_handles[0]).lane_population == 1)
		if day == 41:
			clock.current_day = 42.0
			var remove := player.request_command(&"military.corps.remove", {"other": identity})
			_expect("disband order sealed for D42", remove.get("effective_day") == 42)
		if actual == 3:
			var posted := 0
			for army in row.army_handles:
				posted += int(military.army(army).get("lane_population", -1))
			_expect("economy personnel lanes back the full corps on D%d" % day,
				posted == (0 if day == 33 else 3) and snap.soldiers_garrisoned == 0 and pending == 0)
			saw_full = true
	_expect("embarkation waits for an Economy receipt", saw_pending)
	_expect("national quota forms from real recruits without manual embarkation", saw_full)
	clock.current_day = 47.0
	var scout := player.request_command(&"military.scout.create", {"cell": scenario._capital})
	_expect("player cannot create a detached scout", not scout.ok)
	var direct := military.submit([{"op": "scout.create", "country": scenario._player, "cell": scenario._capital}])
	_expect("normal facade cannot create a detached scout", not direct.ok and direct.code == "front_command_required")
	_expect("no surviving personnel after dissolution", military.armies(scenario._player).is_empty())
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
