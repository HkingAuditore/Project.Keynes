extends "res://tests/runtime/military_populated_campaign_test.gd"

## M7-W03..05. multi01 ended both wars by order at 8/11 days; the AI paid
## nothing. The populated acceptance also scripts peace. Neither measures
## incremental expense or the tail without a peace order. Independent paired
## protocol, not an alternative pass for either acceptance test.
## Pipe the complete log to tools/ci/military_balance.py after normal exit.
const ARMS := ["control", "offers", "open"]
const HORIZON := 365
const SHOCK := 91
const OFFER_DAYS := [151, 154]
var _arm := ""
var _initial_layout := {}


func _run() -> void:
	if not _world_fingerprint_precheck():
		_finish()
		return
	for arm in ARMS:
		_arm = arm
		var result := await _run_world(false, true)
		_expect("%s: all daily ledgers captured" % arm, result.get("day") == HORIZON)
		if _failures:
			_finish()
			return
	print("MILITARY_BALANCE_DONE=", JSON.stringify({"seed": SEED, "days": HORIZON, "arms": ARMS}))
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	_layout = (host as CampaignWorld).opening()
	if _initial_layout.is_empty(): _initial_layout = _layout.duplicate(true)
	_expect("same populated founders and geography", _layout.ok and _layout == _initial_layout)
	if not _layout.ok or _layout != _initial_layout: return {}
	var s := Border.new(host, _expect)
	# Disconnect the inherited grant/transfer callbacks before admitting D1.
	if not _prepare_border(s, host, clock): return {}
	var founders := [s._player] + s.enemies
	var conflicts := [0, 0]
	clock.set_speed(SPEED)
	for day in range(1, HORIZON + 1):
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, s.economy, day):
			_expect("%s D%d committed boundary" % [_arm, day], false)
			return {}
		var frames: Array[Dictionary] = []
		var countries: Array[Dictionary] = []
		for slot in 3:
			var handle: int = founders[slot]
			var state: Dictionary = s._country.snapshot(handle)
			var frame: Dictionary = s._military.country_snapshot(handle)
			if state.get("country_handle") != handle or state.get("country_slot") != slot \
					or int(state.get("territory_count", 0)) <= 0 or frame.get("country") != handle \
					or frame.get("country_slot") != slot or not frame.get("has_policy", false) \
					or frame.get("published_day") != day:
				_expect("%s D%d founder %d lost land/identity or publication: %s" % [
					_arm, day, handle, state], false)
				return {}
			var row := _account(state, frame)
			if day in [SHOCK - 1, HORIZON]:
				var fiscal := await _published_economy(s._country.fiscal_snapshot.bind(handle), day)
				if fiscal.get("country_handle") != handle or not fiscal.has("cumulative_collected"):
					_expect("%s D%d slot %d actual taxes" % [_arm, day, slot], false)
					return {}
				var collected := 0
				for amount in fiscal.cumulative_collected: collected += amount
				row.tax = collected
			frames.append(frame)
			countries.append(row)
		var daily: Dictionary = s._military.last_daily_report()
		var ledger := _ledger(daily, countries, day)
		if ledger.is_empty():
			_expect("%s D%d invalid settled accounts: %s" % [_arm, day, daily], false)
			return {}
		clock.current_day = float(day + 1)
		var offers := _orders(s, frames[0], day, conflicts)
		if _failures: return {}
		print("MILITARY_BALANCE=", JSON.stringify({"arm": _arm, "day": day,
			"countries": countries, "ledger": ledger, "offers": offers}))
	return {"day": HORIZON}


# Same modest volunteer target in every arm. No grants, scripted AI budgets,
# territory transfers or compulsory settlements. An offer is not an end date.
func _orders(s: Border, frame: Dictionary, day: int, conflicts: Array) -> Array:
	var offers := []
	if day == 1:
		var founders := [s._player] + s.enemies
		for i in founders.size():
			_expect("war_bands granted for founder %d" % i,
				bool(s._country.grant_technology(founders[i], &"tech.military.war_bands", 2, 950001 + i, true).get("ok", false)))
	if day == 2:
		for i in 2:
			s._order(&"military.corps.create", {"name": ["北卫", "南卫"][i],
				"int_pairs": PackedInt32Array([s._militia, 1])}, 3)
		s._order(&"military.force.set_target", {"mode": 0, "value": 2}, 3)
	if day == SHOCK - 1:
		_expect("funded common posture before treatment", frame.wars.is_empty() and frame.corps.size() == 2
			and frame.soldiers_total > 0 and frame.spend_payroll_30 > 0)
	if _arm == "control": return offers
	if day == SHOCK - 1:
		for enemy in s.enemies: s._order(&"military.war.declare", {"target": enemy}, SHOCK)
		s._order(&"military.set_mobilization", {"tier": 3}, SHOCK)
	if day == SHOCK:
		for line in frame.fronts:
			if not line.active or line.attacker_slot != 0 or line.defender_slot not in [1, 2]: continue
			var side: int = line.defender_slot - 1
			if conflicts[side] != 0: continue
			conflicts[side] = line.war_id
			s._order(&"military.corps.assign_front", {"corps_id": frame.corps[side].id,
				"front_id": line.front_id}, day + 1)
			s._order(&"military.front.set_order", {"front_id": line.front_id, "order": ORDERS[side]}, day + 1)
		_expect("two distinct populated conflicts", 0 not in conflicts and conflicts[0] != conflicts[1])
	if _arm == "offers" and day + 1 in OFFER_DAYS:
		var id: int = conflicts[OFFER_DAYS.find(day + 1)]
		for war in frame.wars:
			if war.war_id == id:
				s._order(&"military.peace.propose", {"war_id": id, "terms": [{"kind": "white"}]}, day + 1)
				offers.append(id)
	return offers


func _account(state: Dictionary, frame: Dictionary) -> Dictionary:
	var wars := []
	for war in frame.wars:
		wars.append([war.war_id, war.attacker_slot, war.defender_slot, war.start_day])
	var closed := []
	for result in frame.war_summaries:
		closed.append([result.war_id, result.enemy_slot, result.end_day, result.days,
			result.spending, result.consumed, result.losses])
	return {"handle": str(frame.country), "land": state.territory_count, "cash": state.cash,
		"paid": [frame.payroll_paid_today, frame.procurement_paid_today, frame.upkeep_paid_today],
		"arrears": frame.budget_wage_arrears + frame.budget_upkeep_arrears,
		"budget": frame.target_value if frame.target_mode == 1 else 0,
		"target": frame.effective_target, "heads": frame.soldiers_total, "field": frame.soldiers_in_armies,
		"recruits": frame.settled_recruits, "discharges": frame.settled_discharges,
		"contacts": frame.engagements.size(), "wars": wars, "closed": closed}


func _ledger(daily: Dictionary, countries: Array[Dictionary], day: int) -> Dictionary:
	if daily.get("day_index") != day: return {}
	var paid := [0, 0, 0]
	for row in countries:
		for i in 3: paid[i] += row.paid[i]
	if daily.get("path") == "native_military_skip":
		if day != 1 or paid != [0, 0, 0]: return {}
		for row in countries:
			if row.heads or not row.wars.is_empty(): return {}
		return {"skip": true}
	if not daily.get("ok", false) or daily.get("reconcile_delta") != 0: return {}
	var booked := [daily.booked_payroll, daily.booked_procurement, daily.booked_upkeep]
	var settled := [daily.settled_payroll_cash, daily.settled_purchase_cash]
	if paid != booked or settled != [paid[0], paid[1] + paid[2]]: return {}
	return {"booked": booked, "settled": settled, "casualties": daily.settled_casualties}
