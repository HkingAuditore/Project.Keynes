extends "res://tests/runtime/background_daily_military_scenario.gd"

## Fixture only: choose neutral border geography before the first day. All
## player orders, including both white peace offers, go through PlayerController.
var automatic := false
var player: PlayerController
var wars := []
var lines := []
var cells := []
var enemies := []


func ready(max_slices: int) -> bool:
	_host.simulation_committed.disconnect(_issue_military_on_boundary)
	if not await super.ready(max_slices): return false
	# All four checkpoints are after the last player order has been sealed.
	if ext.runtime_committed_day() >= 23: return true
	var map := _host.current_map()
	var neighbors := map.neighbor_indices_packed()
	for i in 6:
		var cell := neighbors[_capital * 6 + i]
		if cell >= 0 and not map.is_water_arr[cell] and map.country_slot_arr[cell] < 0: cells.append(cell)
	for cell in map.cell_count():
		if map.country_slot_arr[cell] <= 0: continue
		var handle := int(ext.get_country_cell_summary(cell).get("country_handle", 0))
		if handle and not enemies.has(handle): enemies.append(handle)
	_check.call("fixture has two independent neighbors", cells.size() >= 4 and enemies.size() >= 2)
	if cells.size() < 4 or enemies.size() < 2: return false
	player = PlayerController.new()
	_host.add_child(player)
	player.configure(null, null, _host, _host.get_world_clock_ref(), null)
	player.refresh_country_binding()
	return true


func _order(id: StringName, args: Dictionary, day: int) -> void:
	var ticket := player.request_command(id, args)
	_check.call("%s sealed for D%d: %s" % [id, day, ticket.get("code")], ticket.get("ok", false) and ticket.get("effective_day") == day)
	if ticket.get("ok", false):
		_expected_military_sequence += 1


func _drain_orders(max_slices: int) -> void:
	for _slice in range(max_slices):
		if int(_military.report().get("sequence_cursor", -1)) >= _expected_military_sequence:
			return
		await _host.get_tree().process_frame


func issue_for_day(day: int) -> void:
	if day == 1:
		_sequence += 1
		_record(_country.grant_technology(_player, &"tech.military.war_bands", 1, _sequence, true),
			{"op": "grant", "country": _player, "tech": &"tech.military.war_bands",
				"effective_day": 1, "sequence": _sequence})
	if day >= 11 and day <= 22:
		for i in 2:
			if i == 0 and day + 2 >= 21: continue
			_transfer(cells[i + (day % 2) * 2], enemies[i], day + 2)


func collect_day(day: int, max_slices: int) -> void:
	_expected_military_sequence = int(_military.report().get("sequence_cursor", 0))
	var snap: Dictionary = _military.country_snapshot(_player)
	_check.call("D%d current campaign frame" % day, snap.get("published_day") == day)
	if day >= 24:
		_check.call("D%d settled peace retains both organizations and accounts" % day,
			snap.wars.is_empty() and snap.fronts.is_empty() and snap.corps.size() == 2
			and snap.war_summaries.size() == 2 and snap.mobilization == 0)
		return
	_host.get_world_clock_ref().current_day = float(day + 1)
	if day == 1:
		for i in 2:
			_order(&"military.corps.create", {"name": ["北方军团", "南方军团"][i],
				"int_pairs": PackedInt32Array([_militia, i + 1])}, 2)
		_order(&"military.force.set_target", {"mode": 0, "value": 2}, 2)
	if day in [9, 18]:
		_order(&"military.policy.set_budget", {"total_bp": 10000, "wage_bp": 5000,
			"upkeep_bp": 0, "procurement_bp": 0 if day == 9 else 5000}, day + 1)
	if day == 12:
		for i in 2: _order(&"military.war.declare", {"target": enemies[i]}, 13)
		_order(&"military.set_mobilization", {"tier": 3}, 13)
	if day == 13:
		for war in snap.wars: wars.append(war.war_id)
		_check.call("independent wars and contacts", wars.size() == 2 and snap.fronts.size() == 2)
		if wars.size() != 2 or snap.fronts.size() != 2: return
		wars.sort()
		for i in 2:
			lines.append(snap.fronts[i].front_id)
			if automatic:
				_order(&"military.war.set_strategy", {"war_id": wars[i], "strategy": 0}, 14)
				_order(&"military.corps.assign_war", {"war_id": wars[i], "corps_ids": PackedInt64Array([snap.corps[i].id])}, 14)
				continue
			# Keep the alternating border intact for the two separate peace offers.
			_order(&"military.front.set_order", {"front_id": lines[i], "order": 0}, 14)
			_check.call("contact follows the correct conflict", snap.fronts[i].war_id == wars[i])
			_order(&"military.corps.assign_front", {"corps_id": snap.corps[i].id, "front_id": snap.fronts[i].front_id}, 14)
	if day in [20, 23] and wars.size() == 2:
		_order(&"military.peace.propose", {"war_id": wars[0 if day == 20 else 1], "terms": [{"kind": "white"}]}, day + 1)
	await _drain_orders(max_slices)
