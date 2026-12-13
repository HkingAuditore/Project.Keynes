extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

## M7-W02/W04/W05: four founding handles, two commanded wars, then hands off.
## Survival here means the same country still holds land, not population health.
const Opening := preload("res://tests/runtime/military_postwar_scenario.gd")
const LAST_DAY := 365
var _nations := {}
var _active := {}
var _closed := {}
var _sampled := 0


func _run() -> void:
	if _world_fingerprint_precheck():
		await _run_world(false, true)
	_expect("all four founders held land through D365", _sampled == LAST_DAY and _nations.size() == COUNTRY_COUNT)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var scenario := Opening.new(host, _expect)
	if not await scenario.ready(MAX_SLICES_PER_DAY): return {}
	var founders := [scenario._player] + scenario.enemies
	_expect("player, two opponents and an uninvolved fourth founder", founders.size() == COUNTRY_COUNT)
	if founders.size() != COUNTRY_COUNT: return {}
	clock.set_speed(SPEED)
	for day in range(1, LAST_DAY + 1):
		if day <= 22: scenario.issue_for_day(day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, scenario.economy, day):
			_expect("D%d published read boundary" % day, false)
			return {}
		# Stop before the short fixture starts asserting permanent peace.
		if day <= 23: scenario.collect_day(day, MAX_SLICES_PER_DAY)
		var frames := {}
		for handle in founders:
			var state: Dictionary = scenario._country.snapshot(handle)
			var frame: Dictionary = scenario._military.country_snapshot(handle)
			if not _sample_country(day, handle, state, frame): return {}
			frames[frame.country_slot] = frame
		if frames.size() != COUNTRY_COUNT or not _audit_wars(day, frames):
			_expect("D%d bilateral campaign audit; previous=%s" % [day, _active], false)
			return {}
		if day == 24:
			_expect("two distinct funded wars closed after 8 and 11 days",
				_opening_closed(scenario))
		_sampled = day
		if day in [1, 24, 90, 180, 270, LAST_DAY]:
			print("MULTINATION=", JSON.stringify({"day": day, "countries": _nations,
				"closed_count": _closed.size(), "active": _active}))
	return {}


func _sample_country(day: int, handle: int, state: Dictionary, frame: Dictionary) -> bool:
	var slot := int(state.get("country_slot", -1))
	var land := int(state.get("territory_count", 0))
	if slot < 0 or land <= 0 or state.get("country_handle") != handle \
			or frame.get("published_day") != day or frame.get("country") != handle \
			or frame.get("country_slot") != slot or not frame.get("has_policy", false):
		_expect("D%d founder %d land=%d slot=%d military_day=%s" % [day, handle,
			land, slot, frame.get("published_day")], false)
		return false
	if day == 1:
		_nations[slot] = {"handle": handle, "min_land": land, "min_cash": state.cash,
			"war_days": 0, "paid": 0, "wartime_paid": 0, "closed_paid": 0, "in_war": false}
	if not _nations.has(slot) or _nations[slot].handle != handle:
		_expect("D%d founder %d changed slot to %d" % [day, handle, slot], false)
		return false
	var nation: Dictionary = _nations[slot]
	nation.land = land
	nation.cash = state.cash
	nation.min_land = mini(nation.min_land, land)
	nation.min_cash = mini(nation.min_cash, state.cash)
	# D+1 receipts belong to D's posture. Count overlapping wars only once.
	var paid: int = frame.payroll_paid_today + frame.procurement_paid_today + frame.upkeep_paid_today
	nation.paid += paid
	if nation.in_war: nation.wartime_paid += paid
	nation.in_war = not frame.wars.is_empty()
	if nation.in_war: nation.war_days += 1
	return true


func _audit_wars(day: int, frames: Dictionary) -> bool:
	var current := {}
	var reports := {}
	for slot in frames:
		for row in frames[slot].wars:
			var id: int = row.war_id
			var sides := [row.attacker_slot, row.defender_slot]
			if slot not in sides or _closed.has(id): return false
			if not current.has(id):
				current[id] = {"sides": sides, "start": row.start_day, "seen": []}
			var war: Dictionary = current[id]
			if war.sides != sides or war.start != row.start_day or slot in war.seen: return false
			war.seen.append(slot)
		for row in frames[slot].war_summaries:
			if _closed.has(row.war_id):
				var original: Dictionary = _closed[row.war_id].get(slot, {})
				if original.is_empty() or original.spending != row.spending or original.days != row.days \
						or original.end_day != row.end_day or original.enemy_slot != row.enemy_slot: return false
			elif not _active.has(row.war_id): return false
			if not reports.has(row.war_id): reports[row.war_id] = {}
			if reports[row.war_id].has(slot): return false
			reports[row.war_id][slot] = row
	for id in current:
		var war: Dictionary = current[id]
		if war.seen.size() != 2 or reports.has(id): return false
		if _active.has(id):
			if war.sides != _active[id].sides or war.start != _active[id].start: return false
		elif war.start != day: return false
	for id in _active:
		if current.has(id): continue
		var war: Dictionary = _active[id]
		var rows: Dictionary = reports.get(id, {})
		if rows.size() != 2: return false
		for i in 2:
			var row: Dictionary = rows.get(war.sides[i], {})
			if row.get("enemy_slot") != war.sides[1 - i] or row.end_day != day \
					or row.days != day - war.start or row.spending < 0 or row.consumed < 0: return false
			_nations[war.sides[i]].closed_paid += row.spending
		_closed[id] = rows
		print("MULTINATION_WAR=", JSON.stringify({"id": id, "start": war.start, "accounts": rows}))
	# Compare only once all concurrent wars for this country have settled.
	for slot in _nations:
		var nation: Dictionary = _nations[slot]
		if not nation.in_war and nation.closed_paid != nation.wartime_paid:
			print("MULTINATION_MISMATCH slot=", slot, " nation=", nation)
			return false
	_active = current
	return true


# Reconcile national totals independently of how the engine splits concurrent
# bills. A neutral country must not inherit another country's war or expenses.
func _opening_closed(scenario: Opening) -> bool:
	if scenario.wars.size() != 2 or _closed.size() != 2 or not _active.is_empty(): return false
	var player_slot := int(scenario._country.snapshot(scenario._player).country_slot)
	var opponents := []
	for i in 2:
		var rows: Dictionary = _closed.get(scenario.wars[i], {})
		if not rows.has(player_slot) or rows[player_slot].spending <= 0: return false
		var enemy: int = rows[player_slot].enemy_slot
		if enemy in opponents or _nations[enemy].handle not in scenario.enemies.slice(0, 2): return false
		opponents.append(enemy)
		if rows[player_slot].days != 8 + 3 * i or _nations[enemy].war_days != 8 + 3 * i: return false
	for slot in _nations:
		if slot != player_slot and slot not in opponents and _nations[slot].war_days != 0: return false
	return _nations[player_slot].war_days == 11
