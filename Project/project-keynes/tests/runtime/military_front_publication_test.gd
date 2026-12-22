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
	var editor = workspace._corps_page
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
				editor.visible and not editor._meters.has(scenario._militia)
				and editor._save.disabled and editor._hint.visible and "战团组织" in editor._hint.text)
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
			_expect("corps chapter exposes militia quota after war bands",
				editor.visible and editor._meters.has(scenario._militia) and not editor._save.disabled)
			if editor._meters.has(scenario._militia):
				editor._title.text = "第一军团"
				editor._priority.select(2)
				editor._meters[scenario._militia].value = 100
				editor._total.value = 60
				workspace.set_model({"country_handle": scenario._player, "country_facade": scenario._country, "military": section})
				_expect("published refresh keeps unsubmitted quotas", editor._pairs() == PackedInt32Array([scenario._militia, 60]))
				clock.current_day = 3.0
				editor._save.pressed.emit()
				_expect("corps order admitted cleanly without queue jargon", not editor._feedback.visible
					and editor._feedback.text.is_empty())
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
	workspace.select_chapter("overview")
	_expect("backend publishes one severe alert per uncovered line, not per edge", country.get("front_alerts", []).size() == 1
		and country.front_alerts[0].code == "uncovered" and country.front_alerts[0].level == 2
		and workspace._alerts.visible and workspace._alerts._badges[0].text == "告急")
	workspace._alerts._actions[0].pressed.emit()
	_expect("overview warning opens the matching command", workspace.current_chapter() == "war"
		and workspace._front_command._id(workspace._front_command._front) == ids[0])
	workspace.select_chapter("war")
	var command = workspace._front_command
	_expect("war page binds actual fronts and corps", command.visible and command._front.item_count == 1
		and command._corps.item_count == 1 and not command._assign.disabled and command._orders.is_item_disabled(0) and command._orders.selected == 0)
	_expect("active edge chart is the only selector", workspace._front_list.selected_id == str(ids[0])
		and workspace.get_node("%WarGrid/FrontCard").visible and not command._front.visible)
	var forecast: Dictionary = corps[0].get("deployments", {}).get(ids[0], {})
	_expect("published empty corps has no fictitious immediate arrival", forecast.get("status") == "empty"
		and forecast.get("days") == -1 and command._estimate.visible and command._estimate.text == "等待兵员")
	_expect("one available corps only shows direct assignment", command._assign.visible and not command._batch.visible
		and not command._recall.visible and not command._summary.text.contains("固守战线"))
	_expect("no invented supply for an empty front", country.fronts[0].get("supply_flow") == []
		and enemy.fronts[0].get("supply_flow") == [] and not command._summary.text.contains("净申请"))
	workspace.select_chapter("armies")
	var logistics = workspace._reserve
	_expect("country publishes actual shipment rows even when empty", country.supply_network.get("batches") is Array
		and enemy.supply_network.get("batches") is Array)
	_expect("logistics links the active front without inventing deliveries", logistics._selected() == ids[0]
		and "今日暂无新增补给申请" in logistics._front_summary.text and not logistics._front_pipeline.visible)
	logistics._go.pressed.emit()
	_expect("logistics opens the same war and stable front", workspace.current_chapter() == "war"
		and workspace._selected_war == 1 and command._id(command._front) == ids[0])
	var example := country.duplicate(true)
	example.fronts[0].supply_flow = [{"class_id": 0, "daily_need": 50, "fulfilled": 23, "requested": 500, "dispatched": 110, "local_orders": 70, "remaining": 320,
		"reasons": {"competition": 90, "transit": 120, "market": 110}}]
	var example_vm := MilitaryViewModel.new()
	example.supply_network.batches = []
	for batch in 9:
		example.supply_network.batches.append({"id": 4294967296 + batch, "good": 0, "qty": 75,
			"origin": scenario._capital, "destination": adjacent, "current": scenario._capital,
			"departed": 1, "eta": 3, "blocked_days": 2 if batch == 0 else 0,
			"status": "blocked" if batch == 0 else "delayed"})
	example_vm.configure({"military": {"snapshot": example, "available": true, "map": map}})
	logistics.refresh(example_vm)
	_expect("logistics pipeline shares disjoint shortage explanation in real units", "他线优先 0.09" in logistics._front_pipeline.text
		and "仓发 0.11" in logistics._front_pipeline.text and "就地 0.07" in logistics._front_pipeline.text)
	_expect("actual use never counts dispatched cargo or local orders", "实供 0.023/0.05（46%）" in logistics._front_pipeline.text)
	_expect("collapsed ledger shows all exceptions across pages", not logistics._ledger.visible
		and "断路 1 批" in logistics._inventory_toggle.text and "延误 8 批" in logistics._inventory_toggle.text)
	logistics._inventory_toggle.button_pressed = true
	_expect("shipment pages distinguish blocked and delayed without raw ids", logistics._batches_table.row_count() == 8
		and logistics._batches_table._rows[0].cells.status.text == "断路 2 天"
		and logistics._batches_table._rows[1].cells.status.text == "延误")
	logistics._next.pressed.emit()
	_expect("shipment page preserves full 64-bit identity", logistics._batches_table.row_count() == 1
		and int(logistics._batches_table._rows[0].id) == 4294967304 and logistics._next.disabled)
	logistics.refresh(model)
	_expect("refresh retires stale cargo and shortage rows", logistics._page == 0
		and logistics._batches_table.row_count() == 0 and not logistics._front_pipeline.visible)
	command.refresh(example_vm, 1)
	_expect("front pipeline surfaces published shortage causes without inventing lift",
		"他线优先 0.09" in command._daily.text and "仓库在途 0.12" in command._daily.text
		and "货源不足 0.11" in command._daily.text and "运力不足" not in command._daily.text)
	example.corps[0].front_id = ids[0]
	example.corps[0].order_blockers = [{"reason": "morale", "actual_q16": 49151, "required_q16": 49152},
		{"reason": "ration", "actual_q16": 32768, "required_q16": 49152}]
	example_vm.configure({"military": {"snapshot": example, "available": true, "map": map}})
	command.refresh(example_vm, 1)
	_expect("decision thresholds do not round a blocked corps up to readiness", "士气 74%（需 75%）" in command._summary.text
		and "口粮 50%（需 75%）" in command._summary.text)
	command.refresh(model, 1)
	_expect("refresh removes stale blockers", not "需 75%" in command._summary.text)
	_expect("uncovered front is flagged before deployment", country.fronts[0].get("uncovered") == true
		and country.fronts[0].get("assigned_corps") == 0 and "无人驻守" in command._summary.text)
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
	command._assign.pressed.emit()
	_expect("whole corps deployment admitted cleanly without queue jargon", not command._feedback.visible)
	_expect("only the opposing contact is offered", command._objective.item_count == 2
		and command._objective.get_item_metadata(1) == adjacent)
	var opposing: Dictionary = scenario._military.submit([{"op": "front.set_objective", "country": scenario._enemy,
		"front_id": ids[0], "objective": scenario._capital}])
	_expect("opposing objective admitted on the same line", opposing.get("effective_day") == 5)
	command._objective.item_selected.emit(1)
	_expect("landmark waits for publication", not command._feedback.visible and command._objective.selected == 0)
	command._supply.item_selected.emit(3)
	_expect("priority request keeps the published value until D5", not command._feedback.visible and command._supply.selected == 1)
	command._order_buttons[1].pressed.emit()
	_expect("front strategy admitted through graphical order bar", command._orders.selected == 0 and not command._feedback.visible)
	_expect("admission does not fabricate deployment", not scenario._military.country_snapshot(scenario._player).corps[0].front_id)
	_publish_day(host, clock, 5)
	_expect("orders settle on D5", await _wait_golden_read_boundary(host, scenario.economy, 5))
	var deployed: Dictionary = scenario._military.country_snapshot(scenario._player)
	_expect("D5 supply priority applies to one participant only", deployed.fronts[0].get("supply_priority") == 3
		and scenario._military.country_snapshot(scenario._enemy).fronts[0].get("supply_priority") == 1)
	# The D4 enemy landmark reverts to neutral on D5. Our capital, the
	# opposing participant's landmark, stays on both successive contacts.
	var our_map: Dictionary = scenario._military.render_snapshot_for_slot(-1, deployed.country_slot)
	var other_map: Dictionary = scenario._military.render_snapshot_for_slot(-1, enemy_slot)
	var public_map: Dictionary = scenario._military.render_snapshot(-1)
	_expect("public map and invalid slots disclose no private orders", not public_map.has("front_map")
		and not scenario._military.render_snapshot_for_slot(-1, 4294967296).has("corps_map"))
	_expect("regional network is private; empty front has no invented consumption or percent",
		not public_map.has("logistics_map") and our_map.logistics_map.cell.size() == our_map.logistics_map.capacity.size()
		and our_map.front_map.daily.size() == 6 and our_map.front_map.fulfilled.size() == 6
		and our_map.front_map.focus_class == PackedInt32Array([-1]))
	_expect("strategic map reflects D5 country assignments without fictitious people", our_map.published_day == 5
		and our_map.published_revision == deployed.published_revision and our_map.observer_slot == deployed.country_slot
		and our_map.corps_map.id == PackedInt64Array([deployed.corps[0].id])
		and our_map.corps_map.name == PackedStringArray([deployed.corps[0].name])
		and our_map.corps_map.cell == PackedInt32Array([-1]) and our_map.corps_map.heads == PackedInt64Array([0])
		and our_map.corps_map.offsets == PackedInt32Array([0, 0]) and our_map.corps_map.members.is_empty()
		and our_map.corps_map.supply_q16 == PackedInt32Array([-1]) and our_map.corps_map.front == ids)
	_expect("map shows only its observer's command and objective", our_map.front_map.id == ids
		and our_map.front_map.order == PackedInt32Array([1]) and our_map.front_map.priority == PackedInt32Array([3])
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
		and deployed.fronts[0].order == 1 and deployed.corps[0].front_id == ids[0]
		and scenario._military.country_snapshot(scenario._enemy).fronts[0].order == 0)
	workspace.set_model({"military": {"snapshot": deployed, "available": true, "map": map,
		"country_handle": scenario._player, "player_controller": player, "generator": host.get_generator()}})
	workspace.select_chapter("war")
	var periods: Array = deployed.fronts[0].get("periods", [])
	_expect("D5 battle report stops at publication and excludes an invented prior period", periods.size() == 2
		and periods[0].last == 5 and periods[0].samples > 0 and periods[0].heads == 0 and periods[0].ration_q16 == -1
		and not periods[1].samples and command._report.visible and WorldClock.date_text_for_day(5) in command._report._trend.text
		and "上期" not in command._report._trend.text)
	_expect("assigned group hides hypothetical redeployment", not command._estimate.visible)
	_expect("assigned corps can be recalled even if contact is interrupted", not command._recall.disabled)
	clock.current_day = 6.0
	_expect("workspace explains the reset and offers only the new candidate", command._objective.selected == 0
		and command._objective.get_item_metadata(1) == next_contact and "原目标已不在本线" in command._summary.text)
	command._objective.item_selected.emit(0)
	command._recall.pressed.emit()
	_expect("corps recall admitted cleanly without queue jargon", not command._feedback.visible)
	_publish_day(host, clock, 6)
	_expect("recall settles on D6", await _wait_golden_read_boundary(host, scenario.economy, 6))
	var recalled: Dictionary = scenario._military.country_snapshot(scenario._player)
	_expect("releasing the landmark keeps strategy", recalled.fronts[0].get("objective") == -1 and recalled.fronts[0].order == 1
		and recalled.fronts[0].objective_notice == 0 and scenario._military.country_snapshot(scenario._enemy).fronts[0].objective == scenario._capital)
	print("COVERAGE_D6 ", recalled.fronts)
	_expect("recall restores the uncovered alert", recalled.fronts[0].get("uncovered") == true)
	_expect("recall preserves corps and quota", recalled.corps.size() == 1 and recalled.corps[0].front_id == 0
		and recalled.corps[0].target_heads == 60)
	workspace.set_model({"military": {"snapshot": recalled, "available": true, "map": map,
		"country_handle": scenario._player, "player_controller": player, "generator": host.get_generator()}})
	workspace.select_chapter("armies")
	var reserve = workspace._reserve
	_expect("published reserve defaults to the standard tier without exposing knob clutter",
		reserve.visible and recalled.reserve_target_days == 10 and not ("_options" in reserve) and not ("_transport" in reserve))
	var invalid: Dictionary = scenario._military.submit([{"op": "policy.set_reserve", "country": scenario._player, "count": 4}])
	_expect("backend refuses an unknown reserve tier", not invalid.ok and invalid.code == "command_bad_reserve_policy")
	_expect("no warehouses still allows local supply", recalled.transport_policy == 2
		and recalled.supply_network.capacity == 0 and reserve._network.text.contains("就地采购"))
	_expect("country publishes physical inventory separately from reserve targets", recalled.supply_network.get("inventory") is Array)
	reserve._refresh_inventory(model, [{"good": 0, "local": 130, "warehouse": 200, "carriers": 20,
		"ordered": 100, "transit": 400, "earliest": 12, "blocked": 40, "delayed": 80}])
	reserve._inventory_toggle.button_pressed = true
	_expect("inventory table formats real units and highlights blocked cargo", reserve._inventory_table.visible
		and reserve._inventory_table.row_count() == 1
		and reserve._inventory_table._rows[0].cells.ordered.text == "0.1"
		and reserve._inventory_table._rows[0].cells.transit.text == "0.4"
		and reserve._inventory_table._rows[0].cells.status.text == "断路 0.04")
	reserve._refresh_inventory(model, [])
	_expect("empty publication removes earlier cargo", not reserve._inventory_table.visible
		and not reserve._inventory_toggle.visible and reserve._inventory_table.row_count() == 0)
	_expect("collapsed ledger stays closed when empty", not reserve._ledger.visible)
	var constrained := recalled.duplicate(true)
	constrained.supply_network.short_lift = 1
	reserve._refresh_network(constrained)
	_expect("transport shortage is not called missing supply", "运力不足" in reserve._network.text and not "货源不足" in reserve._network.text)
	constrained.supply_network.short_lift = 0
	constrained.supply_network.short_supply = 1
	reserve._refresh_network(constrained)
	_expect("market shortage replaces stale transport alert", "货源不足" in reserve._network.text and not "运力不足" in reserve._network.text)
	reserve._refresh_network(recalled)
	invalid = scenario._military.submit([{"op": "policy.set_transport", "country": scenario._player, "count": 4}])
	_expect("backend refuses invalid transport tier", not invalid.ok and invalid.code == "command_bad_transport_policy")
	clock.current_day = 7.0
	for bad in [null, false, 1.0, "1", -1, 4, 4294967296]:
		var bad_order := {"op": "set_mobilization", "country": scenario._player}
		if bad != null:
			bad_order.count = bad
		invalid = scenario._military.submit([bad_order])
		_expect("backend refuses malformed mobilization %s" % str(bad), not invalid.ok and invalid.code == "command_bad_mobilization")
	workspace.select_chapter("forces")
	workspace.select_chapter("war")
	var aim = workspace._aim
	_expect("war card starts with restoration", aim.visible and recalled.wars[0].aim == 0 and recalled.wars[0].recommended_term.kind == "white")
	for pair in [[-1, 0], [4, 0], [1, -1], [3, 101], [3, 100000100], [true, 0], [2, 1]]:
		invalid = scenario._military.submit([{"op": "war.set_objective", "country": scenario._player, "other": 1, "aim": pair[0], "aim_value": pair[1]}])
		_expect("refuses malformed aim %s" % str(pair), not invalid.ok)
	aim._change.pressed.emit()
	aim._kind.select(3)
	aim._kind.item_selected.emit(3)
	aim._amount.value = 1200
	aim._confirm.pressed.emit()
	_expect("reparations remain pending before D7", aim._pending.get("day") == 7 and scenario._military.country_snapshot(scenario._player).wars[0].aim == 0)
	workspace.select_chapter("forces")
	var mobilization = workspace._mobilization
	_expect("four executive estimates", recalled.mobilization_preview.size() == 4 and mobilization.visible
		and recalled.mobilization_preview[0].target == recalled.effective_target)
	_expect("no permanent preview copy", not mobilization._detail.visible and not mobilization._confirm.visible)
	mobilization._options[2].pressed.emit()
	var estimate: Dictionary = recalled.mobilization_preview[2]
	_expect("preview alone never submits", mobilization._pending == -1 and mobilization._confirm.visible
		and mobilization._detail.visible and estimate.posts_short and "缺营位" in mobilization._detail.text
		and ("在职" in mobilization._detail.text) == (estimate.employed > 0)
		and ("口粮" in mobilization._detail.text) == (estimate.ration_delta != 0 or estimate.ration_short))
	# Keep positive coverage of both labels even when this opening has no vacant posts.
	var sample := recalled.duplicate(true)
	sample.mobilization_preview[2].merge({"employed": 2, "recruits": 2, "ration_delta": 4}, true)
	var preview_vm := MilitaryViewModel.new()
	preview_vm.configure({"military": {"snapshot": sample, "available": true, "map": host.current_map()}})
	var probe = mobilization.get_script().new()
	root.add_child(probe)
	probe.refresh(preview_vm)
	probe._options[2].pressed.emit()
	_expect("staffed preview names the employed recruits and ration change", probe._pending == -1
		and probe._detail.visible and "抽调在职 2" in probe._detail.text and "口粮 -4" in probe._detail.text)
	probe.queue_free()
	mobilization._confirm.pressed.emit()
	_expect("mobilization waits for sealed day", mobilization._pending == 2 and mobilization._due == 7
		and scenario._military.country_snapshot(scenario._player).mobilization == 0)
	var transport_ticket: Dictionary = player.request_command(&"military.policy.set_transport", {"tier": 1})
	_expect("transport command waits for publication without UI clutter", transport_ticket.get("ok", false)
		and transport_ticket.get("effective_day") == 7
		and scenario._military.country_snapshot(scenario._player).transport_policy == 2)
	var reserve_ticket: Dictionary = player.request_command(&"military.policy.set_reserve", {"tier": 3})
	_expect("reserve admission does not alter the current snapshot", reserve_ticket.get("ok", false)
		and reserve_ticket.get("effective_day") == 7
		and scenario._military.country_snapshot(scenario._player).reserve_policy == 1)
	_publish_day(host, clock, 7)
	_expect("contact expires on D7", await _wait_golden_read_boundary(host, scenario.economy, 7))
	var dormant: Dictionary = scenario._military.country_snapshot(scenario._player)
	print("AIM_D7 ", aim._pending, dormant.wars, scenario._military.country_snapshot(scenario._enemy).wars)
	_expect("D7 publishes independent war objectives", dormant.wars[0].aim == 3 and dormant.wars[0].aim_value == 1200
		and scenario._military.country_snapshot(scenario._enemy).wars[0].aim == 0)
	_expect("D7 publishes mobilization only for the issuer", dormant.mobilization == 2
		and dormant.effective_target == dormant.mobilization_preview[2].target
		and scenario._military.country_snapshot(scenario._enemy).mobilization == 0)
	_expect("D7 applies the new transport tier only to the issuing country", dormant.transport_policy == 1
		and scenario._military.country_snapshot(scenario._enemy).transport_policy == 2)
	_expect("D7 applies the new reserve only to the issuing country", dormant.reserve_policy == 3
		and dormant.reserve_target_days == 30 and scenario._military.country_snapshot(scenario._enemy).reserve_policy == 1)
	_expect("dormant contact is not a recommended campaign", dormant.wars[0].recommended_front == 0)
	_expect("negotiating draft uses the confirmed amount", dormant.wars[0].recommended_term == {"kind": "lump_sum", "amount": 1200})
	_expect("dormant front also clears the overview list", dormant.front_alerts.is_empty())
	_expect("dormant front suppresses the alert without losing its identity", dormant.fronts.size() == 1
		and dormant.fronts[0].front_id == ids[0] and not dormant.fronts[0].active and not dormant.fronts[0].uncovered)
	workspace.set_model({"military": {"snapshot": dormant, "available": true, "catalog": scenario._military.catalog(),
		"map": map, "country_handle": scenario._player, "player_controller": player, "generator": host.get_generator()}})
	workspace.select_chapter("war")
	_expect("expired edge removes the empty chart, not its command context", not workspace.get_node("%WarGrid/FrontCard").visible
		and command.visible and command._front.visible and command._id(command._front) == ids[0]
		and command._assign.disabled and command._orders.disabled and "接触中断" in command._summary.text)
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
