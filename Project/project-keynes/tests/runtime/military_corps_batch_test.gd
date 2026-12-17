extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"


func _run() -> void:
	await _run_world(false, true)
	_finish()


func _choose_both(selector) -> void:
	selector._toggle.button_pressed = true
	_expect("two choices", selector._list.item_count == 2)
	if selector._list.item_count != 2:
		return
	for i in [1, 0]:
		selector._list.select(i, false)
		selector._list.multi_selected.emit(i, true)
	_expect("selection is stable, not click order", selector._ids().size() == 2 and selector._ids()[0] < selector._ids()[1])


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var scenario := MilitaryScenario.new(host, _expect)
	if not await scenario.ready(MAX_SLICES_PER_DAY):
		return {}
	var map := host.current_map()
	var contacts := []
	for direction in 6:
		var cell := map.neighbor_index(scenario._capital, direction)
		if cell >= 0 and not map.is_water_arr[cell] and map.country_slot_arr[cell] < 0:
			contacts.append(cell)
	_expect("two reachable land contacts", contacts.size() >= 2)
	if contacts.size() < 2:
		return {}
	var player := PlayerController.new()
	root.add_child(player)
	player.configure(null, null, host, clock, null)
	player.refresh_country_binding()
	var workspace = preload("res://scenes/ui/military_workspace.tscn").instantiate()
	root.add_child(workspace)
	workspace.set_player_controller(player)
	workspace.select_chapter("corps")
	var line := 0
	clock.set_speed(SPEED)
	for day in range(1, 7):
		if day == 3:
			scenario._transfer(contacts[0], scenario._enemy, 5)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, scenario.economy, day):
			_expect("batch day %d settles" % day, false)
			break
		var snap: Dictionary = scenario._military.country_snapshot(scenario._player)
		workspace.set_model({"country_handle": scenario._player, "country_facade": scenario._country,
			"military": {"snapshot": snap, "available": true, "catalog": scenario._military.catalog(),
			"map": map, "country_handle": scenario._player, "player_controller": player, "generator": host.get_generator()}})
		clock.current_day = float(day + 1)
		if day == 1:
			for op in ["corps.create", "corps.template"]:
				var locked: Dictionary = scenario._military.submit([{"op": op, "country": scenario._player,
					"name": "未解锁编制", "int_pairs": PackedInt32Array([scenario._militia, 10])}])
				_expect("D1 locked militia refuses %s" % op,
					not locked.get("ok", true) and locked.get("code") == "technology_locked")
			var granted: Dictionary = scenario._country.grant_technology(scenario._player,
				&"tech.military.war_bands", 2, 920001, true)
			_expect("war_bands granted for D2", bool(granted.get("ok", false)))
		if day == 2:
			for n in [10, 20, 40]:
				var op := &"military.corps.template" if n == 40 else &"military.corps.create"
				var result := player.request_command(op, {"name": "编制%d" % n, "priority": n / 10 % 3,
					"int_pairs": PackedInt32Array([scenario._militia, n])})
				_expect("D3 registry command admitted", result.get("effective_day") == 3)
		if day == 3:
			_expect("D3 has two corps and one template", snap.corps.size() == 2 and snap.corps_templates.size() == 1)
			if snap.corps.size() != 2 or snap.corps_templates.size() != 1:
				break
			var source: Dictionary = snap.corps_templates[0]
			_expect("published native quote", source.quota_daily_cost == snap.per_soldier_cost * 40 and source.quota_daily_cost > 0)
			var a := int(snap.corps[0].id)
			var b := int(snap.corps[1].id)
			for ids in [[], PackedInt64Array(), PackedInt64Array([b, a]), PackedInt64Array([a, a]), PackedInt64Array([0])]:
				var denied := player.request_command(&"military.corps.deploy_batch", {"front_id": 1, "corps_ids": ids})
				_expect("malformed selection rejected before queue", not denied.ok)
			for ids in [[a, b], PackedInt64Array([a, a]), PackedInt64Array([a, source.id]), PackedInt64Array([a, 999])]:
				var raw: Dictionary = scenario._military.submit([{"op": "corps.apply_template", "country": scenario._player,
					"template_id": source.id, "int_pairs": source.int_pairs, "corps_ids": ids}])
				_expect("bridge and core independently reject malformed or missing targets", not raw.ok)
			var page = workspace._corps_page
			page._select(source.id)
			var batch = page._batch
			_choose_both(batch)
			_expect("quote precedes confirmation", batch._summary.text.count("30 → 80") == 2 and "满编日成本" in batch._summary.text
				and not batch._confirm.disabled and snap.corps[0].target_heads == 10)
			batch._confirm.pressed.emit()
			_expect("one template submission waits for D4 without noisy queue receipt", not batch._feedback.visible
				and scenario._military.country_snapshot(scenario._player).corps[1].target_heads == 20)
		if day == 4:
			for i in 2:
				var group: Dictionary = snap.corps[i]
				_expect("only quotas changed on D4", group.target_heads == 40 and group.actual_heads == 0
					and group.priority == i + 1 and group.name == "编制%d" % (10 * (i + 1)))
			scenario._transfer(contacts[1], scenario._enemy, 6)
			_expect("war D5", scenario._military.declare_war_forced(scenario._player, scenario._enemy).get("effective_day") == 5)
		if day == 5:
			_expect("D5 active front", snap.fronts.size() == 1)
			if snap.fronts.is_empty():
				break
			line = snap.fronts[0].front_id
			_expect("front workspace opens", workspace.open_front_command(snap.fronts[0].war_id, line))
			var batch = workspace._front_command._batch
			_choose_both(batch)
			_expect("batch reports shared blocker once instead of summing unknown quotes", batch._summary.text.count("等待兵员") == 1
				and not workspace._front_command._estimate.visible and not "日到齐" in batch._summary.text)
			# This workspace now displays individual checkboxes. Exercise the
			# atomic batch command through the public controller, never a hidden button.
			var choices = workspace._front_command._corps_list
			_expect("both corps appear in the current deployment checklist", choices.visible
				and choices.get_child_count() == 2 and not batch.visible)
			var ticket := player.request_command(&"military.corps.deploy_batch",
				{"front_id": line, "corps_ids": batch._ids()})
			_expect("one batch admitted for D6", ticket.get("ok", false) and ticket.get("effective_day") == 6)
			_expect("both wait for D6 without noisy queue receipt", not batch._feedback.visible
				and not snap.corps[0].front_id and not snap.corps[1].front_id)
		if day == 6:
			_expect("both assigned on the same publication", line > 0 and snap.corps[0].front_id == line and snap.corps[1].front_id == line)
	workspace.queue_free()
	player.queue_free()
	return {}
