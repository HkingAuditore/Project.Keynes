extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

## Actual executor publication, not the synthetic UI dictionary. Transfer one
## neighbouring cell on the D4 declaration boundary, before unpopulated land reverts.
func _run() -> void:
	await _run_world(false, true)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var scenario := MilitaryScenario.new(host, _expect)
	if not await scenario.ready(MAX_SLICES_PER_DAY):
		return {}
	var map := host.current_map()
	var neighbors := map.neighbor_indices_packed()
	var adjacent := -1
	var next_contact := -1
	for direction in 6:
		var cell := neighbors[scenario._capital * 6 + direction]
		if cell >= 0 and map.is_water_arr[cell] == 0 and map.country_slot_arr[cell] < 0:
			if adjacent < 0:
				adjacent = cell
			else:
				next_contact = cell
				break
	_expect("fixture has two neutral contacts next to the capital", adjacent >= 0 and next_contact >= 0)
	if adjacent < 0 or next_contact < 0:
		return {}
	var player := PlayerController.new()
	root.add_child(player)
	player.configure(null, null, host, clock, null)
	player.refresh_country_binding()
	var workspace = preload("res://scenes/ui/military_workspace.tscn").instantiate()
	root.add_child(workspace)
	workspace.set_player_controller(player)
	workspace.select_chapter("corps")
	var editor = workspace._corps_page._editor
	clock.set_speed(SPEED)
	for day in range(1, 5):
		if day == 2:
			scenario._transfer(adjacent, scenario._enemy, 4)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, scenario.economy, day):
			print("FRONT_UNSETTLED ", host._runtime_commit_day, " ", host.get_generator().get_runtime_thread_report(),
				" modifier=", scenario.ext.get_modifier_report(), " observed=", host._modifier_worker_snapshot_generation)
			_expect("settled military day %d" % day, false)
			return {}
		if day == 1:
			var merged_cat: Dictionary = CountryViewModel.new()._merge_military_catalog(
				scenario._military.catalog(), scenario._military.catalog_view())
			var section := {"snapshot": scenario._military.country_snapshot(scenario._player),
				"available": true, "catalog": merged_cat, "map": map,
				"researched_tech_ids": scenario._country.snapshot(scenario._player).get("technology_ids", PackedStringArray()),
				"tech_gate_known": true, "country_handle": scenario._player,
				"player_controller": player, "generator": host.get_generator()}
			workspace.set_model({"country_handle": scenario._player, "country_facade": scenario._country, "military": section})
			_expect("corps chapter hides locked militia and disables save before war bands",
				workspace._corps_page._empty.visible and "战团组织" in workspace._corps_page._empty.text)
			var locked_militia: Dictionary = scenario._military.submit([{"op": "corps.create",
				"country": scenario._player, "int_pairs": PackedInt32Array([scenario._militia, 60])}])
			_expect("locked militia refused before war bands", locked_militia.get("code") == "technology_locked")
			var granted: Dictionary = scenario._country.grant_technology(scenario._player,
				&"tech.military.war_bands", 2, 920001, true)
			_expect("war bands granted for D2", bool(granted.get("ok", false)))
		if day == 2:
			var merged_cat: Dictionary = CountryViewModel.new()._merge_military_catalog(
				scenario._military.catalog(), scenario._military.catalog_view())
			var section := {"snapshot": scenario._military.country_snapshot(scenario._player),
				"available": true, "catalog": merged_cat, "map": map,
				"researched_tech_ids": scenario._country.snapshot(scenario._player).get("technology_ids", PackedStringArray()),
				"tech_gate_known": true, "country_handle": scenario._player,
				"player_controller": player, "generator": host.get_generator()}
			workspace.set_model({"country_handle": scenario._player, "country_facade": scenario._country, "military": section})
			workspace._corps_page.edit(0)
			_expect("the editor offers militia after war bands", scenario._militia in editor._units() and editor._save.disabled)
			editor._name.text = "第一军团"
			editor._priority.select(2)
			editor._set_unit(scenario._militia, 60)
			workspace.set_model({"country_handle": scenario._player, "country_facade": scenario._country, "military": section})
			_expect("published refresh keeps unsubmitted quotas", editor._pairs() == PackedInt32Array([scenario._militia, 60]))
			clock.current_day = 3.0
			editor._save.pressed.emit()
			_expect("corps order admitted", not editor.visible and not editor._note.visible)
			var locked: Dictionary = scenario._military.submit([{"op": "corps.create",
				"country": scenario._player, "int_pairs": PackedInt32Array([0, 60])}])
			_expect("locked unit refused in corps quotas", locked.get("code") == "technology_locked")
		if day == 3:
			# Uninhabited cells revert the following day. Keep the contact live
			# on D5 with the next edge, and back on the original edge on D6.
			scenario._transfer(next_contact, scenario._enemy, 5)
			var ticket: Dictionary = scenario._military.declare_war_forced(scenario._player, scenario._enemy)
			_expect("declaration admitted for D4", ticket.get("effective_day") == 4)
	var country: Dictionary = scenario._military.country_snapshot(scenario._player)
	var corps: Array = country.get("corps", [])
	_expect("published registry has a named, unfunded corps without creating people",
		corps.size() == 1 and corps[0].name == "第一军团" and corps[0].priority == 2
		and corps[0].target_heads == 60 and corps[0].actual_heads == 0)
	var render: Dictionary = scenario._military.render_snapshot(-1)
	var report: Dictionary = scenario._military.report()
	var tile := scenario.ext.get_military_cell_snapshot(adjacent, scenario._player)
	var enemy_slot := int(scenario._military.country_snapshot(scenario._enemy).get("country_slot", -2))
	_expect("D4 was stepped by the background executor", report.get("background_day") == 4)
	_expect("country has an embedded roster even before recruitment", country.get("armies") == [])
	_expect("tile ownership belongs to the same committed country frame", tile.get("owner_slot") == enemy_slot)
	var observed: Dictionary = scenario.ext.get_runtime_vision_frame(-1)
	_expect("known enemy border comes from today's exploration without a scout", observed.explored_arr[adjacent] != 0
		and adjacent in country.known_claims.get(enemy_slot, PackedInt32Array()))
	_expect("other country cannot read the observer's claim index", scenario._military.country_snapshot(scenario._enemy).known_claims.is_empty())
	for view in [country, render, tile, report, scenario.ext.get_military_control_snapshot()]:
		_expect("military query pins D4 and its revision", view.get("published_day") == 4
			and view.get("published_revision") == report.get("render_revision"))
	var before := scenario.ext.encode_military_state()
	const Contract = preload("res://scripts/game/save_archive_contract.gd")
	var checkpoint := before.duplicate()
	checkpoint.resize(before.size() + 28)
	checkpoint.encode_u32(before.size(), 0x314a444d)
	_expect("whole save preflight accepts the v9 envelope", Contract.military_archive_error(checkpoint) == "")
	var missing_identity := checkpoint.duplicate()
	missing_identity.encode_u32(4, 4)
	_expect("whole save rejects a bridge predating structural request identity",
		Contract.military_archive_error(missing_identity) == "pkmi_version_incompatible")
	var cell_loss := checkpoint.duplicate()
	cell_loss.encode_u32(4, 5)
	_expect("whole save refuses legacy cell-targeted casualties before installation",
		Contract.military_archive_error(cell_loss) == "pkmi_version_incompatible")
	var legacy := checkpoint.duplicate()
	legacy.encode_u32(16, 8)
	_expect("preflight refuses v8 without tax and treaty history",
		Contract.military_archive_error(legacy) == "pkmi_version_incompatible")
	legacy.encode_u32(16, 7)
	_expect("whole save preflight rejects v7 before provider installation",
		Contract.military_archive_error(legacy) == "pkmi_version_incompatible")
	_expect("missing event cursor cannot be installed", Contract.military_archive_error(before) == "pkmi_bad_envelope")
	var duplicate := checkpoint.duplicate()
	duplicate.encode_u16(62 + checkpoint.decode_u32(58), 1)
	_expect("a save without the diplomacy section is refused",
		Contract.military_archive_error(_without_last_section(checkpoint)) == "pkmi_required_section_missing")
	var unknown := checkpoint.duplicate()
	unknown.encode_u16(56, Contract.MILITARY_LAST_SECTION + 1)
	_expect("an unknown section is refused", Contract.military_archive_error(unknown) == "pkmi_bad_section")
	_expect("duplicate section rejected at package boundary", Contract.military_archive_error(duplicate) == "pkmi_bad_section")
	for rejected in [scenario.ext.run_military_daily({"day_index": 5}), scenario.ext.run_military_catch_up({"day_index": 5})]:
		_expect("ACTIVE rejects a second writer", rejected.get("ok") == false
			and rejected.get("reason") == "military_executor_owns_state")
	_expect("rejected steps do not change state or pending commands", not before.is_empty()
		and scenario.ext.encode_military_state() == before and scenario._military.report().state_hash == report.state_hash)
	_expect("transfer settled before checking the border", scenario.ext.get_country_cell_summary(adjacent).get("country_handle") == scenario._enemy)
	_expect("forced declaration settled", country.get("wars_active") == 1)
	var edges: PackedInt32Array = render.get("front_edges", PackedInt32Array())
	var expected := -1
	for key in edges:
		if key / 6 == mini(adjacent, scenario._capital) and neighbors[key] == maxi(adjacent, scenario._capital):
			expected = key
	_expect("render snapshot has the canonical contact edge", expected >= 0)
	var model := MilitaryViewModel.new()
	model.configure({"military": {"snapshot": country, "available": true, "map": map}})
	var rows := model.front_rows()
	print("FRONT_PUBLICATION edges=", edges, " expected=", expected, " rows=", rows)
	_expect("country snapshot includes its contact without a second live query",
		expected >= 0 and expected in country.get("front_edge_keys", PackedInt32Array()))
	_expect("war workspace reads the native country frame", rows.size() == 1 and rows[0].edges == 1)
	var enemy: Dictionary = scenario._military.country_snapshot(scenario._enemy)
	_expect("each country publishes its own war log beside its contacts", country.get("war_events") is Array
		and enemy.get("war_events") is Array)
	_expect("both participants see one canonical contact", enemy.get("front_edge_keys") == PackedInt32Array([expected]))
	_expect("one war cannot count the fronts of another", model.front_rows(1).size() == 1 and model.front_rows(2).is_empty())
	var ids: PackedInt64Array = country.get("front_edge_ids", PackedInt64Array())
	_expect("one persistent id across countries and directions", ids.size() == 1 and ids[0] > 0
		and enemy.get("front_edge_ids") == ids and render.get("front_edge_ids") == PackedInt64Array([ids[0], ids[0]])
		and rows.size() == 1 and rows[0].front_id == ids[0])
	_expect("both sides read the same war and explicit participants", country.get("fronts", []).size() == 1
		and country.fronts[0].active and country.fronts[0].war_id == 1 and country.fronts[0].attacker_slot == country.country_slot
		and country.fronts[0].defender_slot == enemy_slot and country.fronts[0].front_id == ids[0])
	workspace.set_model({"military": {"snapshot": country, "available": true, "catalog": scenario._military.catalog(),
		"map": map, "country_handle": scenario._player, "player_controller": player, "generator": host.get_generator()}})
	_expect("backend publishes one severe alert per uncovered line, not per edge", country.get("front_alerts", []).size() == 1
		and country.front_alerts[0].code == "uncovered" and country.front_alerts[0].level == 2)
	var card = workspace._situation._card
	_expect("the page opens the uncovered front", workspace.open_front_command(1, ids[0]) and card.visible
		and card._verdict.text == "无人驻守" and card._rows.get_child_count() == 1)
	var outlook: Dictionary = country.fronts[0].assessment
	_expect("the player's front carries an outlook, the enemy's copy does not", outlook.own_heads == 0
		and outlook.verdict == "unknown" and not enemy.fronts[0].has("assessment"))
	var forecast: Dictionary = corps[0].get("deployments", {}).get(ids[0], {})
	_expect("published empty corps has no fictitious immediate arrival", forecast.get("status") == "empty"
		and forecast.get("days") == -1 and "还没有兵员" in card._rows.get_child(0).get_meta("status").text)
	_expect("no invented supply for an empty front", country.fronts[0].get("supply_flow") == []
		and enemy.fronts[0].get("supply_flow") == [])
	_expect("country publishes actual shipment rows even when empty", country.supply_network.get("batches") is Array
		and enemy.supply_network.get("batches") is Array)
	var example := country.duplicate(true)
	example.fronts[0].supply_flow = [{"class_id": 0, "daily_need": 50, "fulfilled": 23, "requested": 500, "local_orders": 180, "remaining": 320,
		"reasons": {"funds": 210, "market": 110}}]
	var example_vm := MilitaryViewModel.new()
	example_vm.configure({"military": {"snapshot": example, "available": true, "map": map}})
	var names := {ids[0]: "战线"}
	var corps_names := {int(example.corps[0].id): "第一军团"}
	card.refresh(example_vm, example.fronts[0], names, corps_names)
	_expect("the report names only published shortage causes", card._details._short.get_child(0).value.text == "只到 46% · 军费不足、市场缺货")
	example.corps[0].front_id = ids[0]
	example.corps[0].order_blockers = [{"reason": "morale", "actual_q16": 49151, "required_q16": 49152},
		{"reason": "ration", "actual_q16": 32768, "required_q16": 49152}]
	example_vm.configure({"military": {"snapshot": example, "available": true, "map": map}})
	card.refresh(example_vm, example.fronts[0], names, corps_names)
	_expect("thresholds do not round a blocked corps up to readiness",
		card._rows.get_child(0).get_meta("status").text == "暂缓进攻：士气 74%、口粮 50%")
	workspace._refresh_now()
	_expect("refresh removes stale blockers", not "暂缓" in card._rows.get_child(0).get_meta("status").text)
	_expect("uncovered front is flagged before deployment", country.fronts[0].get("uncovered") == true
		and country.fronts[0].get("assigned_corps") == 0)
	for op in ["army.move", "army.area_control", "army.stance", "army.disband",
			"army.split", "army.merge", "army.create"]:
		var denied: Dictionary = scenario._military.submit([{"op": op, "country": scenario._player, "army": 1, "cell": adjacent}])
		_expect("normal route refuses %s" % op, not denied.ok and denied.code == "front_command_required")
	var forged: Dictionary = scenario._military.submit([{"op": "test.army.move", "country": scenario._player,
		"caller_sequence": 1, "army": 1, "cell": adjacent}])
	_expect("player commands cannot opt into low level fixtures", not forged.ok and forged.code == "front_command_required")
	var no_scout: Dictionary = scenario._military.submit([{"op": "scout.create", "country": scenario._player, "cell": scenario._capital}])
	_expect("war forbids independent scouting", not no_scout.ok and no_scout.code == "front_command_required")
	scenario._transfer(adjacent, scenario._enemy, 6)
	clock.current_day = 5.0
	card._rows.get_child(0).get_meta("box").button_pressed = true
	card._confirm.pressed.emit()
	_expect("whole corps deployment admitted", card._note.get_meta("waiting", false) and card._note.text.is_empty())
	_expect("only the opposing contact is offered", country.fronts[0].objective_candidates == PackedInt32Array([adjacent]))
	var opposing: Dictionary = scenario._military.submit([{"op": "front.set_objective", "country": scenario._enemy,
		"front_id": ids[0], "objective": scenario._capital}])
	_expect("opposing objective admitted on the same line", opposing.get("effective_day") == 5)
	_expect("both sides start in steady advance", country.fronts[0].order == 1 and enemy.fronts[0].order == 1)
	card._order(1)
	_expect("reselecting the active stance sends no order", card._order_sent.is_empty())
	card._order(2)
	_expect("the assault order shows at once", card._order_sent == [2, 5])
	_expect("landmark admitted", player.request_command(&"military.front.set_objective", {"front_id": ids[0], "objective": adjacent}).ok)
	_expect("admission does not fabricate deployment", not scenario._military.country_snapshot(scenario._player).corps[0].front_id)
	_publish_day(host, clock, 5)
	_expect("orders settle on D5", await _wait_golden_read_boundary(host, scenario.economy, 5))
	var deployed: Dictionary = scenario._military.country_snapshot(scenario._player)
	# The D4 enemy landmark reverts to neutral on D5. Our capital, the
	# opposing participant's landmark, stays on both successive contacts.
	var our_map: Dictionary = scenario._military.render_snapshot_for_slot(-1, deployed.country_slot)
	var other_map: Dictionary = scenario._military.render_snapshot_for_slot(-1, enemy_slot)
	var public_map: Dictionary = scenario._military.render_snapshot(-1)
	_expect("public map and invalid slots disclose no private orders", not public_map.has("front_map")
		and not scenario._military.render_snapshot_for_slot(-1, 4294967296).has("corps_map"))
	_expect("empty front has no invented consumption or percent", our_map.front_map.daily.size() == 6 and our_map.front_map.fulfilled.size() == 6
		and our_map.front_map.focus_class == PackedInt32Array([-1]))
	_expect("strategic map reflects D5 country assignments without fictitious people", our_map.published_day == 5
		and our_map.published_revision == deployed.published_revision and our_map.observer_slot == deployed.country_slot
		and our_map.corps_map.id == PackedInt64Array([deployed.corps[0].id])
		and our_map.corps_map.name == PackedStringArray([deployed.corps[0].name])
		and our_map.corps_map.cell == PackedInt32Array([-1]) and our_map.corps_map.heads == PackedInt64Array([0])
		and our_map.corps_map.offsets == PackedInt32Array([0, 0]) and our_map.corps_map.members.is_empty()
		and our_map.corps_map.supply_q16 == PackedInt32Array([-1]) and our_map.corps_map.front == ids)
	_expect("map shows only its observer's command and objective", our_map.front_map.id == ids
		and our_map.front_map.order == PackedInt32Array([2]) and not our_map.front_map.has("priority")
		and our_map.front_map.objective == PackedInt32Array([-1]) and our_map.front_map.assigned == PackedInt32Array([1])
		and other_map.front_map.objective == PackedInt32Array([scenario._capital])
		and other_map.front_map.assigned == PackedInt32Array([0]) and other_map.corps_map.id.is_empty()
		and our_map.front_map.edge[0] in our_map.front_edges and our_map.front_map.gap.size() == 6)
	var opposing_line: Dictionary = scenario._military.country_snapshot(scenario._enemy).fronts[0]
	_expect("D5 invalidates only the lost landmark", deployed.fronts[0].get("objective") == -1
		and deployed.fronts[0].get("objective_notice") == 2 and deployed.fronts[0].objective_candidates == PackedInt32Array([next_contact])
		and opposing_line.get("objective") == scenario._capital and opposing_line.get("objective_notice") == 0)
	print("COVERAGE_D5 ", deployed.fronts, " enemy=", scenario._military.country_snapshot(scenario._enemy).fronts)
	_expect("unmanned corps has no invented readiness blocker", deployed.corps[0].get("order_blockers") == [])
	_expect("only the assigning country clears the coverage alert", deployed.fronts[0].get("uncovered") == false
		and deployed.fronts[0].get("assigned_corps") == 1
		and scenario._military.country_snapshot(scenario._enemy).fronts[0].get("uncovered") == true)
	_expect("assignment replaces uncovered notice with a warning about actual personnel", deployed.front_alerts.size() == 1
		and deployed.front_alerts[0].level == 1 and deployed.front_alerts[0].code == "understrength"
		and our_map.front_map.staff_alert == PackedInt32Array([1]) and other_map.front_map.staff_alert == PackedInt32Array([2]))
	_expect("D5 holds one stable assignment and one independent order", deployed.fronts.size() == 1
		and deployed.fronts[0].order == 2 and deployed.corps[0].front_id == ids[0]
		and scenario._military.country_snapshot(scenario._enemy).fronts[0].order == 1)
	workspace.set_model({"military": {"snapshot": deployed, "available": true, "map": map,
		"country_handle": scenario._player, "player_controller": player, "generator": host.get_generator()}})
	workspace.open_front_command(1, ids[0])
	var periods: Array = deployed.fronts[0].get("periods", [])
	_expect("D5 battle report stops at publication and excludes an invented prior period", periods.size() == 2
		and periods[0].last == 5 and periods[0].samples > 0 and periods[0].heads == 0 and periods[0].ration_q16 == -1
		and not periods[1].samples)
	_expect("a settled draft and order leave nothing waiting", card._sent.is_empty() and card._order_sent.is_empty() and not card._note.visible)
	clock.current_day = 6.0
	# Request more than the available posts so this exercises an actual shortage.
	var target := player.request_command(&"military.force.set_target", {"mode": 0, "value": 600})
	_expect("explicit manpower target scheduled", target.get("ok", false) and target.get("effective_day") == 6)
	card._rows.get_child(0).get_meta("box").button_pressed = false
	card._confirm.pressed.emit()
	_expect("corps recall admitted", card._sent.size() == 1)
	_expect("landmark release admitted", player.request_command(&"military.front.set_objective", {"front_id": ids[0], "objective": -1}).ok)
	_publish_day(host, clock, 6)
	_expect("recall settles on D6", await _wait_golden_read_boundary(host, scenario.economy, 6))
	var recalled: Dictionary = scenario._military.country_snapshot(scenario._player)
	_expect("releasing the landmark keeps strategy", recalled.fronts[0].get("objective") == -1 and recalled.fronts[0].order == 2
		and recalled.fronts[0].objective_notice == 0 and scenario._military.country_snapshot(scenario._enemy).fronts[0].objective == scenario._capital)
	print("COVERAGE_D6 ", recalled.fronts)
	_expect("recall restores the uncovered alert", recalled.fronts[0].get("uncovered") == true)
	_expect("recall preserves corps and quota", recalled.corps.size() == 1 and recalled.corps[0].front_id == 0
		and recalled.corps[0].target_heads == 60)
	workspace.set_model({"military": {"snapshot": recalled, "available": true, "map": map,
		"country_handle": scenario._player, "player_controller": player, "generator": host.get_generator()}})
	_expect("published reserve defaults to the standard tier", recalled.reserve_target_days == 10)
	var invalid: Dictionary = scenario._military.submit([{"op": "policy.set_reserve", "country": scenario._player, "count": 4}])
	_expect("backend refuses an unknown reserve tier", not invalid.ok and invalid.code == "command_bad_reserve_policy")
	_expect("country publishes physical inventory separately from reserve targets", recalled.supply_network.get("inventory") is Array)
	for retired in [{"op": "policy.set_transport", "count": 1}, {"op": "front.set_supply_priority", "front_id": ids[0], "priority": 1}]:
		retired.country = scenario._player
		invalid = scenario._military.submit([retired])
		_expect("backend refuses retired %s" % retired.op, not invalid.ok)
		_expect("player cannot request retired %s" % retired.op,
			not player.request_command(StringName("military." + retired.op), {"tier": 1, "front_id": ids[0], "priority": 1}).get("ok", false))
	clock.current_day = 7.0
	for bad in [null, false, 1.0, "1", -1, 4, 4294967296]:
		var bad_order := {"op": "set_mobilization", "country": scenario._player}
		if bad != null:
			bad_order.count = bad
		invalid = scenario._military.submit([bad_order])
		_expect("backend refuses malformed mobilization %s" % str(bad), not invalid.ok and invalid.code == "command_bad_mobilization")
	_expect("war starts with restoration", recalled.wars[0].aim == 0 and recalled.wars[0].recommended_term.kind == "white")
	for pair in [[-1, 0], [4, 0], [1, -1], [3, 101], [3, 100000100], [true, 0], [2, 1]]:
		invalid = scenario._military.submit([{"op": "war.set_objective", "country": scenario._player, "other": 1, "aim": pair[0], "aim_value": pair[1]}])
		_expect("refuses malformed aim %s" % str(pair), not invalid.ok)
	_expect("reparations aim admitted", player.request_command(&"military.war.set_objective", {"war_id": 1, "aim": 3, "aim_value": 1200}).ok)
	_expect("reparations remain pending before D7", scenario._military.country_snapshot(scenario._player).wars[0].aim == 0)
	workspace.select_chapter("readiness")
	var mobilization = workspace._readiness
	_expect("four estimates use the explicit wartime target", recalled.mobilization_preview.size() == 4
		and recalled.effective_target == 600 and recalled.mobilization_preview[0].target == 600
		and recalled.mobilization_preview[3].target == 1200)
	_expect("readiness shows the explicit target without a manual tier picker", mobilization._mob_note.visible
		and "兵力定额 600" in mobilization._mob_note.text and not mobilization._tiers.visible
		and not mobilization._ask.visible and mobilization._sent.is_empty())
	var estimate: Dictionary = recalled.mobilization_preview[3]
	_expect("preview identifies the recruiting bottleneck", estimate.posts_short and estimate.employed <= estimate.recruits)
	# The policy command is still supported by the controller independently of the automatic staffing UI.
	var ticket: Dictionary = player.request_command(&"military.set_mobilization", {"tier": 2})
	_expect("mobilization waits for sealed day", ticket.get("ok", false) and ticket.get("effective_day") == 7
		and scenario._military.country_snapshot(scenario._player).mobilization == 0)
	var reserve_ticket: Dictionary = player.request_command(&"military.policy.set_reserve", {"tier": 3})
	_expect("reserve admission does not alter the current snapshot", reserve_ticket.get("ok", false)
		and reserve_ticket.get("effective_day") == 7
		and scenario._military.country_snapshot(scenario._player).reserve_policy == 1)
	_publish_day(host, clock, 7)
	_expect("contact expires on D7", await _wait_golden_read_boundary(host, scenario.economy, 7))
	var dormant: Dictionary = scenario._military.country_snapshot(scenario._player)
	print("AIM_D7 ", dormant.wars, scenario._military.country_snapshot(scenario._enemy).wars)
	_expect("D7 publishes independent war objectives", dormant.wars[0].aim == 3 and dormant.wars[0].aim_value == 1200
		and scenario._military.country_snapshot(scenario._enemy).wars[0].aim == 0)
	_expect("D7 publishes mobilization only for the issuer", dormant.mobilization == 2
		and dormant.effective_target == dormant.mobilization_preview[2].target
		and scenario._military.country_snapshot(scenario._enemy).mobilization == 1) # its own answer to the attack
	_expect("D7 applies the new reserve only to the issuing country", dormant.reserve_policy == 3
		and dormant.reserve_target_days == 30 and scenario._military.country_snapshot(scenario._enemy).reserve_policy == 2)
	_expect("dormant contact is not a recommended campaign", dormant.wars[0].recommended_front == 0)
	_expect("negotiating draft uses the confirmed amount", dormant.wars[0].recommended_term == {"kind": "lump_sum", "amount": 1200})
	_expect("dormant front also clears the overview list", dormant.front_alerts.is_empty())
	_expect("disconnected front concludes immediately without ghost shell", dormant.fronts.is_empty())
	workspace.set_model({"military": {"snapshot": dormant, "available": true, "catalog": scenario._military.catalog(),
		"map": map, "country_handle": scenario._player, "player_controller": player, "generator": host.get_generator()}})
	workspace.select_chapter("situation")
	_expect("war overview stays visible when no front is active", workspace._situation._overview_card.visible
		and workspace._situation._overview_bar.visible)
	workspace.queue_free()
	player.queue_free()
	return {}


## Drops the section before END and reseals the envelope, so only the missing
## section can be the reason for a refusal.
static func _without_last_section(bytes: PackedByteArray) -> PackedByteArray:
	var end := 12 + bytes.decode_u32(8)
	var at := 56
	var last := at
	while bytes.decode_u16(at) != 0xffff:
		last = at
		at += 6 + bytes.decode_u32(at + 2)
	var out := bytes.slice(0, last)
	out.append_array(bytes.slice(at))
	out.encode_u32(8, end - 12 - (at - last))
	out.encode_u32(last + 2, 0x494d4b50 ^ (last + 6 - 16))
	return out
