extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

## E2E-01, design §18. Manual acceptance, not a CI smoke test.
## Staged: three technology unlocks, a neutral corridor and rotating southern contact.
## All player construction, recruitment, strategy and peace use PlayerController.
## No stock grants, army orders or fabricated control events. A missing phase fails.
## Run: godot --headless --path Project/project-keynes --script res://tests/runtime/military_two_front_campaign_test.gd
const Border := preload("res://tests/runtime/military_postwar_scenario.gd")
const STANDING := 8
const INDUSTRY := {5: &"deadwood_gathering_camp", 136: &"bowyer_camp"}
const LODGE_DAYS := [4, 171]
const DECLARE := 211
const DEPLOY := DECLARE + 1
const NORTH_PEACE := DEPLOY + 90
const SOUTH_PEACE := NORTH_PEACE + 3
const END_DAY := SOUTH_PEACE + 30
const ORDERS := [1, 0] # Limited advance / hold.
const CORPS_RETURNING := 7
const OBJECTIVE_SECURED := 1
const PRIORITIES := [3, 1]

var _builds := {}
var _settled_builds := {}
var _north_dispatch_day := 0
var _north_bound := {}
var _north_arrival := 0
var _establishments := []
var _reached_day := 0
var _groups := PackedInt64Array()
var _wars := PackedInt64Array()
var _fronts := PackedInt64Array()
var _event_cursor := 0
var _objective := -1
var _secured_day := 0
var _control_day := 0
var _control_war := 0
var _staffed_days := 0
var _updated_after_control := false
var _loss_day := {}
var _combat_claims := {}
var _replacement_route := {}
var _settled_loss := {}
var _qualifying_request := {}
var _layout := {}
var _replaced := false
var _dual_days := 0
var _engaged_days := 0
var _longest_contact := 0
var _peak_progress := 0
var _north_blockers := {}
var _north_activity := {}
var _withdraw_day := 0
var _withdrawing := false
var _lift_day := 0
var _lift_class := -1
var _stations_before := 0
var _restored_supply := false
var _wartime_pay := 0
var _returned := false
var _discharged := 0
var _previous_heads := 0
var _booked_release := 0


func _run() -> void:
	await _run_world(false, true)
	_expect("full campaign reaches the final recovery sample", _reached_day == END_DAY)
	_finish()


# Border.ready() also waits for a market quote for the inherited stock grant.
# This fixture buys through the player route and needs no asynchronous market view.
func _prepare_border(s: Border, host: WorldRuntimeHost, clock: WorldClock) -> bool:
	host.simulation_committed.disconnect(s._issue_military_on_boundary)
	s.economy.construction_command_settled.disconnect(s._print_construction)
	var valid := s._capital >= 0 and s._militia >= 0 and s._player > 0 and s._enemy > 0
	_expect("capital, militia and independent country", valid)
	if not valid: return false
	if not _layout.is_empty():
		if not _layout.ok or _layout.player != s._player or _layout.capital != s._capital: return false
		s.enemies.assign(_layout.enemies)
	else:
		var map := host.current_map()
		for direction in 6:
			var cell := map.neighbor_index(s._capital, direction)
			if cell >= 0 and not map.is_water_arr[cell] and map.country_slot_arr[cell] < 0:
				s.cells.append(cell)
		for cell in map.cell_count():
			if map.country_slot_arr[cell] <= 0: continue
			var handle := int(s._country.cell_summary(cell).get("country_handle", 0))
			if handle > 0 and handle != s._player and not s.enemies.has(handle): s.enemies.append(handle)
			if s.enemies.size() == 2: break
		_expect("four neutral contacts and two independent opponents", s.cells.size() >= 4 and s.enemies.size() == 2)
		if s.cells.size() < 4 or s.enemies.size() != 2: return false
	s.player = PlayerController.new()
	host.add_child(s.player)
	s.player.configure(null, null, host, clock, null)
	s.player.refresh_country_binding()
	s.economy.construction_command_settled.connect(_on_build.bind(s._player, s._capital))
	return true


# One construction per effective day. The two lodge receipts must not satisfy
# one another. An admission ticket is not a terminal, nor is a start a facility.
func _build_order(s: Border, building: StringName, effective: int, state: bool) -> void:
	_expect("unique construction day D%d" % effective, not _builds.has(effective))
	_builds[effective] = building
	if state:
		var index: int = s._military.state_building_ids().find(String(building))
		_expect("catalog contains %s" % building, index >= 0)
		if index >= 0:
			s._order(&"military.state.build", {"cell": s._capital, "building": index}, effective)
	else:
		s._order(&"construction.build", {"cell_idx": s._capital, "building_id": building,
			"ownership_policy": &"treasury_sponsored_private"}, effective)


func _on_build(result: Dictionary, country: int, capital: int) -> void:
	if result.get("country_handle") != country: return
	var day := int(result.get("effective_day", result.get("settled_day", -1)))
	var building := StringName(result.get("building_id", ""))
	var valid: bool = _builds.get(day) == building and not _settled_builds.has(day) \
		and result.get("cell_idx") == capital and result.get("settled_day") == day \
		and result.get("admitted", false) and result.get("ok", false) and result.get("code") == "ok" \
		and int(result.get("receipt_id", 0)) > 0 and not _settled_builds.values().has(result.get("receipt_id"))
	if building in [&"warrior_lodge", &"supply_station", &"supply_warehouse", &"transport_hub"]:
		valid = valid and result.get("command") == "military.state.build"
	# campaign12: deadwood gathering has no construction bill. Other projects
	# must actually consume materials and debit the treasury.
	if building == &"deadwood_gathering_camp":
		valid = valid and result.get("cash_paid") == 0 and result.get("market_goods_used") == 0 \
			and result.get("treasury_goods_used") == 0
	else:
		valid = valid and int(result.get("cash_paid", 0)) > 0 \
			and int(result.get("market_goods_used", 0)) + int(result.get("treasury_goods_used", 0)) > 0
	_expect("D%d %s settled once at capital (%s)" % [day, building, result.get("code")], valid)
	if valid: _settled_builds[day] = result.receipt_id


func _corridor(map: MapData, capital: int, contacts: Array) -> Array[int]:
	var route: Array[int] = [contacts[0]]
	var forbidden: Array = contacts.duplicate()
	forbidden.append(capital)
	while route.size() < 12:
		var tip: int = route.back()
		var choices: Array[int] = []
		for direction in 6:
			var cell := map.neighbor_index(tip, direction)
			if cell < 0 or map.is_water_arr[cell] or map.country_slot_arr[cell] >= 0 or cell in forbidden: continue
			choices.append(cell)
		if choices.is_empty(): break
		forbidden.append_array(choices)
		route.append(choices.min())
	return route


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var s := Border.new(host, _expect)
	if not _prepare_border(s, host, clock): return {}
	var military: MilitaryFacade = s._military
	var contacts := s.cells.duplicate()
	contacts.sort()
	# Keep the northern contact on one continuous land route; the southern
	# flank still rotates. Country releases empty cells nightly. These claims
	# never count as Military control events, nor as a natural populated border.
	var north: Array = _corridor(host.current_map(), s._capital, contacts) if _layout.is_empty() else _layout.route
	_expect("continuous northern land corridor", north.size() >= 6)
	if north.size() < 6: return {}
	print("E2E01 corridor=", north)
	# Start with the technologies for an equipped militia transition. No
	# granted buildings, troops, equipment, supplies or extra treasury cash.
	var warrior := military.unit_ids().find("tribal_warriors")
	_expect("training target present", warrior >= 0 and warrior != s._militia)
	if warrior < 0 or warrior == s._militia: return {}
	# Establish the training demand before expanding the militia pool. The
	# second lodge funds the larger standing target and mixed establishment.
	_establishments = [
		PackedInt32Array([warrior, 1]),
		PackedInt32Array([s._militia, 3]), PackedInt32Array([s._militia, 5]),
	]
	clock.set_speed(SPEED)
	for day in range(1, END_DAY + 1):
		if day == 1:
			var technologies := [&"tech.military.war_bands", &"tech.composite_tools", &"tech.military.legion_logistics"]
			if not _layout.is_empty(): technologies.append_array([&"tech.regional_granaries", &"tech.stone_knapping", &"tech.flint_identification", &"tech.road_engineering"])
			for tech in technologies:
				s._sequence += 1
				var grant: Dictionary = s._country.grant_technology(s._player, tech, 2, s._sequence, true)
				_expect("scenario technology %s" % tech, grant.get("ok", false))
		for side in (2 if _layout.is_empty() else 0):
			var contact_day := day + 2
			if contact_day >= DECLARE and contact_day < [END_DAY + 1, SOUTH_PEACE][side]:
				if side == 0:
					for cell in north: s._transfer(cell, s.enemies[side], contact_day)
				else:
					s._transfer(contacts[-1 - day % 2], s.enemies[side], contact_day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, s.economy, day):
			_expect("E2E-01 D%d committed boundary" % day, false)
			return {}
		var frame := military.country_snapshot(s._player)
		var daily := military.last_daily_report()
		_expect("D%d current military frame and balanced economy" % day, frame.published_day == day
			and daily.day_index == day and ((day <= 2 and daily.path == "native_military_skip" and not frame.soldiers_total)
			or (daily.reconcile_delta == 0 and daily.booked_payroll == daily.settled_payroll_cash
			and daily.booked_procurement + daily.booked_upkeep == daily.settled_purchase_cash)))
		clock.current_day = float(day + 1)
		if day == 1: continue
		if INDUSTRY.has(day + 1): _build_order(s, INDUSTRY[day + 1], day + 1, false)
		if (day + 1) in LODGE_DAYS: _build_order(s, &"warrior_lodge", day + 1, true)
		if not _layout.is_empty():
			if day == 5: _build_order(s, &"deadwood_gathering_camp", 6, false)
			if day == 6: _build_order(s, &"deadwood_gathering_camp", 7, false)
			if day == 7: _build_order(s, &"stone_collector", 8, false)
			if day == 105: _build_order(s, &"supply_warehouse", 106, true)
			if day == 113: _build_order(s, &"transport_hub", 114, true)
		if day == 171:
			s._order(&"military.force.set_target", {"mode": 0, "value": STANDING}, 172)
		if day >= 172:
			_expect("D%d standing target survives mobilization" % day, frame.standing_target == STANDING)
		if day == 2:
			s._order(&"military.force.set_target", {"mode": 0, "value": 4}, 3)
			s._order(&"military.policy.set_reserve", {"tier": 3}, 3)
			s._order(&"military.config.auto_retrain", {"enabled": true}, 3)
			continue
		if day == 3:
			for i in 3:
				s._order(&"military.corps.create", {"name": ["北一", "北二", "南卫"][i],
					"int_pairs": _establishments[i]}, 4)
			continue
		if not _organizations(s, frame, day): return {}
		if day == 171:
			_establishments[0] = PackedInt32Array([mini(warrior, s._militia), 1, maxi(warrior, s._militia), 1])
			s._order(&"military.corps.edit", {"other": _groups[0], "name": "北一", "priority": 1,
				"int_pairs": _establishments[0]}, 172)
		if day == DECLARE - 1:
			_peacetime(s, frame)
		if day == DECLARE:
			if not _deploy(s, frame): return {}
		if day >= DEPLOY:
			if day < NORTH_PEACE:
				_expect("D%d combat ledger published" % day, daily.has("combat_debits") and daily.has("settled_losses"))
			_observe_combat(frame, daily, day)
		if day >= DEPLOY and day < NORTH_PEACE:
			_observe_campaign(s, frame, day)
		if day == NORTH_PEACE - 1 or day == SOUTH_PEACE - 1:
			var side := 0 if day == NORTH_PEACE - 1 else 1
			s._order(&"military.peace.propose", {"war_id": _wars[side], "terms": [{"kind": "white"}]}, day + 1)
		if day >= NORTH_PEACE:
			_observe_peace(frame, daily, day)
		_previous_heads = frame.soldiers_total
		_reached_day = day
	_expect("all requested construction has a unique successful settlement", _settled_builds.size() == _builds.size())
	_expect("90 autonomous dual-front publications", _dual_days == 90)
	_expect("both fronts have three staffed corps simultaneously", _staffed_days > 0)
	_expect("objective secured on the actual capture day", _secured_day > 0 and _secured_day == _control_day)
	_expect("military control change followed by refreshed contact", _updated_after_control)
	_expect("supply pressure leads to an orderly withdrawal before peace", _withdraw_day > 0 and _withdrawing)
	_expect("no outstanding combat debit after recovery", _combat_claims.is_empty())
	_expect("same corps receives replacements after combat loss", _replaced)
	_expect("northern lift shortage leads to a settled station and matching front dispatch",
		_lift_day > 0 and _settled_builds.has(_lift_day + 1) and _north_dispatch_day > _lift_day)
	_expect("north reports a lift-only deficit, then actual delivery after construction", _lift_day > 0 and _restored_supply)
	print("E2E01 north engaged_days=", _engaged_days, " longest=", _longest_contact,
		" peak_q16=", _peak_progress, " corps_days=", _north_activity, " blockers=", _north_blockers)
	print("E2E01 dual_days=", _dual_days, " objective=", _objective, " secured=", _secured_day, " control=", _control_day, " withdrawal=", _withdraw_day, " losses=", _loss_day,
		" replaced=", _replaced, " lift=", _lift_day, " north_dispatch=", _north_dispatch_day, " arrival=", _north_arrival, " restored=", _restored_supply, " discharged=", _discharged)
	return {}


func _organizations(s: Border, frame: Dictionary, day: int) -> bool:
	_expect("D%d three distinct organizations" % day, frame.corps.size() == 3)
	if frame.corps.size() != 3: return false
	for i in 3:
		var group: Dictionary = frame.corps[i]
		if day == 4: _groups.append(group.id)
		_expect("D%d corps %d identity and establishment" % [day, i], group.id == _groups[i]
			and group.id > 0 and _groups.find(group.id) == i and not group.closing
			and group.int_pairs == _establishments[i])
	return true


func _peacetime(s: Border, frame: Dictionary) -> void:
	for effective in LODGE_DAYS + INDUSTRY.keys():
		_expect("peace: D%d construction settled" % effective, _settled_builds.has(effective))
	for effective in _builds:
		if effective < DECLARE and effective not in LODGE_DAYS and not INDUSTRY.has(effective):
			_expect("peace: D%d additional construction settled" % effective, _settled_builds.has(effective))
	if not _layout.is_empty():
		var network: Dictionary = frame.supply_network
		_expect("peace: depot and transport hub operational before declaration",
			network.warehouses > 0 and network.hubs > 0 and network.storage > 0 and network.capacity > 0)
	var posts := 0
	for barracks in frame.barracks:
		if barracks.cell == s._capital and not barracks.paused and not barracks.disrepair:
			posts += int(barracks.post_count)
	_expect("peace: both paid lodges provide active posts at the capital", posts >= STANDING)
	var stock := 0
	for item in frame.supply_network.inventory: stock += item.local + item.warehouse
	_expect("peace: paid reserve is physical, not a procurement order", frame.wars.is_empty()
		and frame.reserve_policy == 3 and stock > 0 and frame.spend_procurement_30 > 0 and frame.spend_payroll_30 > 0)
	for group in frame.corps:
		_expect("peace: staffed corps %d" % group.id, group.actual_heads > 0 and not group.front_id)
	# Militia joining is not evidence of completing formal training.
	_expect("peace: trained personnel published before war", frame.soldiers_trained > 0)
	for enemy in s.enemies.slice(0, 2):
		s._order(&"military.war.declare", {"target": enemy}, DECLARE)
	# Keep the D172 standing target unchanged through mobilization and both treaties.
	s._order(&"military.set_mobilization", {"tier": 3}, DECLARE)


func _deploy(s: Border, frame: Dictionary) -> bool:
	_expect("two independent wars and contacts", frame.wars.size() == 2 and frame.fronts.size() == 2)
	for side in 2:
		var enemy: Dictionary = s._military.country_snapshot(s.enemies[side])
		for line in frame.fronts:
			if line.active and line.attacker_slot == frame.country_slot and line.defender_slot == enemy.country_slot:
				_fronts.append(line.front_id)
				_wars.append(line.war_id)
				if side == 0 and not line.objective_candidates.is_empty():
					_objective = line.objective_candidates[0]
		if _fronts.size() != side + 1:
			_expect("one active contact for enemy %d" % side, false)
			return false
	_expect("north exposes a strategic objective", _objective >= 0)
	if _objective < 0: return false
	s._order(&"military.front.set_objective", {"front_id": _fronts[0], "objective": _objective}, DEPLOY)
	_expect("independent war and front identities", _wars[0] != _wars[1] and _fronts[0] != _fronts[1])
	for side in 2:
		var ids := _groups.slice(0, 2) if side == 0 else _groups.slice(2)
		ids.sort()
		s._order(&"military.corps.deploy_batch", {"corps_ids": ids, "front_id": _fronts[side]}, DEPLOY)
		s._order(&"military.front.set_order", {"front_id": _fronts[side], "order": ORDERS[side]}, DEPLOY)
		s._order(&"military.front.set_supply_priority", {"front_id": _fronts[side], "priority": PRIORITIES[side]}, DEPLOY)
	return true


# Match only an actual battle debit, not march attrition or another nation's
# casualties. A replacement already marching on the loss day is not evidence.
func _observe_combat(frame: Dictionary, daily: Dictionary, day: int) -> void:
	for debit in daily.get("combat_debits", []):
		var valid: bool = debit.request > 0 and debit.count > 0 and not _combat_claims.has(debit.request)
		_expect("D%d unique combat debit" % day, valid)
		if not valid: continue
		_combat_claims[debit.request] = debit
		for group in frame.corps:
			if group.id != debit.corps or group.incoming_heads or _loss_day.has(group.id): continue
			for sample in group.history:
				if sample.day == day and sample.lost >= debit.count:
					_loss_day[group.id] = day
					_qualifying_request[group.id] = debit.request
	for request in daily.get("settled_losses", {}):
		if not _combat_claims.has(request): continue
		var debit: Dictionary = _combat_claims[request]
		var exact: bool = daily.settled_losses[request] == debit.count
		_expect("D%d exact combat settlement %d" % [day, request], exact)
		if exact and _qualifying_request.get(debit.corps) == request: _settled_loss[debit.corps] = true
		_combat_claims.erase(request)
	if day >= NORTH_PEACE: return
	for group in frame.corps:
		if not _loss_day.has(group.id) or day <= _loss_day[group.id]: continue
		if group.incoming_heads > 0 and not _replacement_route.has(group.id): _replacement_route[group.id] = day
		if not _settled_loss.has(group.id) or day <= _replacement_route.get(group.id, day): continue
		for sample in group.history:
			if sample.day == day and sample.arrived > 0: _replaced = true


func _observe_campaign(s: Border, frame: Dictionary, day: int) -> void:
	var engaged := false
	for contact in frame.engagements:
		if contact.war_id != _wars[0]: continue
		engaged = true
		_longest_contact = maxi(_longest_contact, day - contact.start_day + 1)
		_peak_progress = maxi(_peak_progress, contact.progress_q16)
	if engaged: _engaged_days += 1
	for i in 2:
		var activity: int = frame.corps[i].activity
		_north_activity[activity] = _north_activity.get(activity, 0) + 1
		for blocker in frame.corps[i].order_blockers:
			_north_blockers[blocker.reason] = _north_blockers.get(blocker.reason, 0) + 1
	# After two months in the field, respond to published shortages once,
	# at front level. Neither membership nor the standing target changes.
	if not _withdraw_day and day >= DEPLOY + 60 and day + 1 < NORTH_PEACE and _updated_after_control:
		for i in 2:
			if not frame.corps[i].order_blockers.any(func(b): return b.reason == "supply"): continue
			_withdraw_day = day + 1
			s._order(&"military.front.set_order", {"front_id": _fronts[0], "order": 3}, _withdraw_day)
			break
	var withdrawing := _withdraw_day > 0 and day >= _withdraw_day
	if withdrawing and frame.corps[0].activity == CORPS_RETURNING and frame.corps[1].activity == CORPS_RETURNING:
		_withdrawing = true
	var covered := 0
	for line in frame.fronts:
		var side := _fronts.find(line.front_id)
		if side < 0 or not line.active or line.war_id != _wars[side]: continue
		var priority: int = 0 if side == 1 and _lift_day > 0 and day > _lift_day else PRIORITIES[side]
		if line.last_contact == day and line.edges > 0 and line.assigned_corps == 2 - side \
				and line.order == (3 if side == 0 and withdrawing else ORDERS[side]) and line.supply_priority == priority:
			covered |= 1 << side
		if side == 0:
			if day == DEPLOY:
				_expect("north publishes selected objective", line.objective == _objective and not line.objective_notice)
			if not _secured_day and line.objective == -1 and line.objective_notice == OBJECTIVE_SECURED:
				_secured_day = day
			_observe_supply(s, frame, line, day)
	var staffed := true
	var deployed: bool = covered == 3 and frame.wars.size() == 2 and frame.mobilization == 3
	for i in 3:
		var group: Dictionary = frame.corps[i]
		staffed = staffed and group.actual_heads > 0 and not group.recalling
		deployed = deployed and group.front_id == _fronts[0 if i < 2 else 1]
	_expect("D%d 2+1 deployment, distinct strategy and priority" % day, deployed)
	if deployed: _dual_days += 1
	if deployed and staffed: _staffed_days += 1
	for event in s._military.poll_events(_event_cursor):
		_event_cursor = event.id
		if event.type == MilitaryScenario.CONTROL_CHANGED and event.war_id == _wars[0] \
				and event.cell == _objective and event.i0 == frame.country_slot and not _control_day:
			_control_day = event.day
			_control_war = event.war_id
	if _control_day > 0 and day > _control_day and deployed:
		for line in frame.fronts:
			if line.war_id != _control_war or line.last_contact != day: continue
			for period in line.periods:
				if period.first <= _control_day and period.last >= _control_day and period.control != 0:
					_updated_after_control = true
	_wartime_pay = maxi(_wartime_pay, frame.payroll_paid_today)


func _observe_supply(s: Border, frame: Dictionary, line: Dictionary, day: int) -> void:
	var network: Dictionary = frame.supply_network
	for flow in line.supply_flow:
		if not _lift_day:
			if flow.remaining <= 0 or flow.reasons != {"lift": flow.remaining} or network.short_lift <= 0: continue
			_lift_day = day
			_lift_class = flow.class_id
			_stations_before = network.stations
			s._order(&"military.policy.set_transport", {"tier": 3}, day + 1)
			s._order(&"military.front.set_supply_priority", {"front_id": _fronts[1], "priority": 0}, day + 1)
			_build_order(s, &"supply_station", day + 1, true)
			continue
		if day <= _lift_day or flow.class_id != _lift_class or frame.transport_policy != 3: continue
		if not _settled_builds.has(_lift_day + 1) or network.stations <= _stations_before: continue
		# Dispatch is allocated to this front/class, not just somewhere in the
		# national network. Fulfillment is physical consumption; neither orders
		# nor an in-transit batch prove that the northern force was supplied.
		if flow.dispatched > 0 and network.dispatched > 0:
			if not _north_dispatch_day: _north_dispatch_day = day
			var members := PackedInt64Array()
			for group in frame.corps:
				if group.front_id == line.front_id: members.append_array(group.army_handles)
			for batch in network.batches:
				if batch.departed == day: _north_bound[batch.id] = members
		for receipt in network.deliveries:
			if receipt.class_id != _lift_class or receipt.qty <= 0 or receipt.departed >= day: continue
			if not _north_bound.has(receipt.id) or receipt.army not in _north_bound[receipt.id]: continue
			if not _north_arrival: _north_arrival = day
			_north_bound.erase(receipt.id)
		if _north_arrival > _north_dispatch_day and _north_dispatch_day > 0 and flow.daily_need > 0 \
				and flow.fulfilled == flow.daily_need and not flow.remaining and not flow.local_orders \
				and network.dispatched > 0:
			_restored_supply = true


func _observe_peace(frame: Dictionary, daily: Dictionary, day: int) -> void:
	if day < SOUTH_PEACE:
		_expect("D%d first peace leaves south mobilized" % day, frame.wars.size() == 1
			and frame.wars[0].war_id == _wars[1] and frame.mobilization == 3
			and not frame.corps[0].front_id and not frame.corps[1].front_id and frame.corps[2].front_id == _fronts[1])
		return
	_expect("D%d final peace and automatic stand-down" % day, frame.wars.is_empty()
		and frame.fronts.is_empty() and frame.mobilization == 0 and frame.war_summaries.size() == 2)
	for group in frame.corps:
		_expect("D%d no lingering assignment" % day, group.front_id == 0)
		if group.returning_heads > 0: _returned = true
	if frame.soldiers_total < _previous_heads and frame.outgoing_heads > 0:
		_booked_release += _previous_heads - int(frame.soldiers_total)
	# The global daily total includes the opposing armies standing down.
	_expect("D%d national discharge reconciles to worldwide receipts" % day,
		frame.settled_discharges >= 0 and frame.settled_discharges <= daily.settled_discharges)
	_discharged += int(frame.settled_discharges)
	if day != END_DAY: return
	for war in _wars:
		var settled := false
		for report in frame.war_summaries:
			if report.war_id == war and report.spending > 0 and report.consumed > 0 \
					and not report.pending and not report.unconfirmed: settled = true
		_expect("settled campaign account %d" % war, settled)
	_expect("automatic returns, economic discharge and lower real payroll", _returned and _discharged > 0 and _discharged == _booked_release
		and not frame.demobilizing and not frame.outgoing_heads and frame.soldiers_total == STANDING
		and frame.payroll_paid_today > 0 and frame.payroll_paid_today < _wartime_pay)
