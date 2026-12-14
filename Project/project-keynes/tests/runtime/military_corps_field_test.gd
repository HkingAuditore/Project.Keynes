extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"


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
	player.command_settled.connect(func(command, result):
		if String(command).begins_with("military.corps."):
			_expect("field command accepted: %s" % command, result.ok))
	clock.set_speed(SPEED)
	var id := 0
	var body := 0
	var destination := -1
	for direction in 6:
		var neighbor := host.current_map().neighbor_index(scenario._capital, direction)
		if neighbor >= 0 and not host.current_map().is_water_arr[neighbor] and host.current_map().country_slot_arr[neighbor] < 0:
			destination = neighbor
			break
	_expect("reachable field target", destination >= 0)
	for day in range(1, 57):
		if day <= 6:
			scenario.issue_for_day(day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, scenario.economy, day):
			_expect("field day %d settles" % day, false)
			break
		clock.current_day = float(day + 1)
		if day == 6:
			host.simulation_committed.disconnect(scenario._issue_military_on_boundary)
			var ticket := player.request_command(&"military.corps.create", {"name": "公民兵",
				"int_pairs": PackedInt32Array([scenario._militia, 3])})
			_expect("create field corps", ticket.get("effective_day") == 7)
		if day < 18:
			continue
		var snap := military.country_snapshot(scenario._player)
		var row: Dictionary = snap.corps[0]
		_expect("D%d conserved roster" % day, snap.soldiers_total == 4
			and snap.soldiers_in_armies + snap.soldiers_garrisoned == 4
			and snap.soldiers_in_armies == row.actual_heads + row.incoming_heads
				+ (snap.corps[1].actual_heads if snap.corps.size() == 2 else 0))
		if day <= 34:
			_expect("D%d full field strength" % day, snap.soldiers_in_armies == 3)
		if day == 18:
			id = row.id
			body = row.army_handles[0]
			var vm := MilitaryViewModel.new()
			vm.configure({"military": {"available": true, "snapshot": snap, "catalog": military.catalog(),
				"country_handle": scenario._player, "map": host.current_map()}})
			var panel = preload("res://scenes/ui/military_dossier.tscn").instantiate()
			root.add_child(panel)
			panel.set_model(vm.MilitaryDossiers.corps_dossier(vm, id, -1))
			_expect("same command deck for the full roster", panel.identity() == "field:%d" % id and panel._field.heads.max_value == 2 and not panel._explore_button.disabled)
			panel.queue_free()
			var denied := military.submit([{"op": "corps.explore", "country": scenario._player,
				"corps_id": id, "cell": destination, "radius": 1, "count": 1}])
			_expect("partial scouting is rejected", not denied.ok)
			_expect("targeting starts", player.begin_corps_order(id, "explore").ok)
			_expect("map click previews", player.military_arm_order_click(destination))
			_expect("confirm scout", player.confirm_military_arm_order().get("effective_day") == 19)
		if day in [19, 28]:
			var slot := int(host.current_map().country_slot_arr[scenario._capital])
			var frame := military.render_snapshot_for_slot(-1, slot)
			var groups: Dictionary = frame.get("corps_map", {})
			if day == 19:
				_expect("map publishes scout range and morale", groups.get("scouting_areas", {}).size() == 1
					and groups.get("morale_q16", []).size() == 1 and groups.morale_q16[0] == row.morale_q16)
			else:
				_expect("map publishes current paths and retires scout range", not groups.get("routes", {}).is_empty()
					and groups.get("scouting_areas", {}).is_empty())
		if day == 19:
			var found := false
			for handle in row.army_handles:
				var detail := military.army(handle)
				if detail.get("exploration", {}).get("started_day") == 19:
					found = detail.headcount == 3 and handle == body and row.army_handles.size() == 1
			_expect("whole corps explores with its original identity", found and row.actual_heads == 3 and row.target_heads == 3)
		if day == 21:
			_expect("recall by regrouping", player.request_command(&"military.corps.move", {"corps_id": id, "cell": scenario._capital}).ok)
		if day == 24:
			_expect("split after return", player.request_command(&"military.corps.split", {"corps_id": id, "count": 1}).ok)
		if day == 26:
			_expect("two independently selectable corps", snap.corps.size() == 2 and row.actual_heads == 2 and row.target_heads == 2)
			if snap.corps.size() == 2:
				_expect("merge at same cell", player.request_command(&"military.corps.merge", {"corps_id": id, "count": snap.corps[1].id}).ok)
		if day == 27:
			_expect("merge restores original strength", snap.corps.size() == 1 and row.actual_heads == 3 and row.target_heads == 3)
			var local := military.cell_snapshot(scenario._capital, scenario._player)
			var inspector = preload("res://scripts/ui/cell_inspector/military.gd").new()
			var rows: Array = inspector._military_troop_rows(null, local)
			_expect("local corps regroups under one command", row.army_handles == PackedInt64Array([body]) and rows.size() == 1
				and rows[0].command and rows[0].name == "公民兵" and rows[0].heads == 3)
			var public_cell := military.cell_snapshot(scenario._capital, 0)
			for army in public_cell.get("armies", []):
				_expect("public view excludes corps identity", not army.has("corps_id") and not army.has("corps_name"))
			_expect("march starts", player.begin_corps_order(id, "move").ok and player.military_arm_order_click(destination) and player.confirm_military_arm_order().ok)
		if day >= 28 and day <= 34:
			_expect("D%d one personnel lane and one move" % day, row.army_handles == PackedInt64Array([body])
				and military.army(body).lane_population == 3 and row.marching_heads in [0, 3])
		if day == 34:
			for handle in row.army_handles:
				var member := military.army(handle)
				_expect("whole corps arrived and stopped", member.cell == destination and member.mission == 0)
			_expect("return route takes 14 days", military.preview_path(body, scenario._capital).days == 14)
			_expect("return to the capital", player.request_command(&"military.corps.move",
				{"corps_id": id, "cell": scenario._capital}).ok)
		if day == 48:
			_expect("corps still marching under current conditions", row.anchor_cell == destination and row.marching_heads == 3)
		if day == 50:
			_expect("whole corps back in the capital", row.anchor_cell == scenario._capital and row.marching_heads == 0)
		if day in [48, 51]:
			var quota := 1 if day == 48 else 3
			_expect("D%d adjust roster" % day, player.request_command(&"military.corps.edit",
				{"other": id, "name": "公民兵", "int_pairs": PackedInt32Array([scenario._militia, quota])}).ok)
		if day >= 49:
			_expect("D%d one map identity during intake" % day, row.army_handles == PackedInt64Array([body])
				and snap.armies.size() == 1 and snap.armies[0].handle == body)
		if day == 51:
			_expect("two await return settlement", row.actual_heads == 3 and row.returning_heads == 2 and snap.soldiers_garrisoned == 1)
		if day == 52:
			_expect("two incoming heads without a map unit", row.incoming_heads == 2 and row.actual_heads == 1
				and military.army(body).lane_population == 1 and military.last_daily_report().settled_disembarked == 2)
		if day == 53:
			_expect("intake enters original corps before lane receipt", row.actual_heads == 3 and not row.incoming_heads
				and military.last_daily_report().settled_embarked == 2 and military.army(body).lane_population == 1)
		if day == 54:
			_expect("single merger receipt covers both replacements", military.last_daily_report().settled_lane_transfers == 2)
		if day >= 54:
			_expect("D%d original Economy lane holds all replacements" % day, military.army(body).lane_population == 3
				and row.actual_heads == 3 and row.incoming_heads == 0 and snap.soldiers_garrisoned == 1)
	player.queue_free()
	return {}
