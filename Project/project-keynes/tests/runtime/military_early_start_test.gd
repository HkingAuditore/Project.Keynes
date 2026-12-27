extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

# Deliberately do not instantiate MilitaryScenario: its boundary hooks issue
# technology, construction, transfers and individual army orders.
const Labor := preload("res://tests/runtime/military_mobilization_test.gd")


func _run() -> void:
	await _run_world(false, true)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var generator := host.get_generator()
	var economy: EconomyFacade = generator.get_economy_facade()
	var military: MilitaryFacade = generator.get_military_facade()
	var country = generator.get_country_facade()
	var cell := int(generator.gameplay_start_report().cell)
	var handle := int(country.cell_summary(cell).country_handle)
	var militia := military.unit_ids().find("militia")
	var player := PlayerController.new()
	root.add_child(player)
	player.configure(null, null, host, clock, null)
	player.refresh_country_binding()
	clock.set_speed(SPEED)
	var panel := preload("res://scripts/ui/components/military/military_readiness_page.gd").new()
	root.add_child(panel)
	var vm := MilitaryViewModel.new()
	var paid := 0
	var purchases := 0
	var settled := 0
	var arrived := 0
	var war_bands: int = country._technology_index(&"tech.military.war_bands")
	for day in range(1, 86):
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, economy, day):
			_expect("early game day %d settles" % day, false)
			break
		var snap := military.country_snapshot(handle)
		var has_war_bands: bool = war_bands >= 0 and country.has_completed_technology(handle, war_bands)
		if day <= 2:
			_expect("D%d panel follows published war bands research" % day,
				player.panel_access.lock_reason("military").is_empty() == has_war_bands)
		_expect("D%d war_bands gate and zero barracks" % day, snap.published_day == day
			and war_bands >= 0 and has_war_bands == (day >= 2)
			and snap.barracks.is_empty() and not snap.post_count and (snap.training.size() == (1 if day in [3, 4] else 0)))
		var ledger := military.last_daily_report()
		if day <= 2:
			_expect("D%d empty opening skips military execution" % day, ledger.get("path") == "native_military_skip"
				and ledger.get("day_index") == day and snap.soldiers_total == 0)
		else:
			_expect("D%d active background ledger" % day, ledger.get("day_index") == day
				and ledger.has("settled_recruits") and ledger.has("settled_embarked"))
			settled += ledger.settled_recruits
			arrived += ledger.settled_embarked
		paid += snap.payroll_paid_today
		purchases += snap.procurement_paid_today
		if day == 1:
			_expect("earliest era without a standing army or muster capacity", country.current_era_index(handle) == 0
				and snap.soldiers_total == 0 and snap.local_muster_limit == 0)
			for locked_cmd in [
				{"op": "corps.create", "country": handle, "name": "河谷军团", "int_pairs": PackedInt32Array([militia, 3])},
				{"op": "corps.create", "country": handle, "name": "空编军团", "int_pairs": PackedInt32Array()},
				{"op": "corps.template", "country": handle, "name": "民兵模板", "int_pairs": PackedInt32Array([militia, 3])},
			]:
				var denied := military.submit([locked_cmd])
				_expect("D1 locked militia refuses %s" % locked_cmd.op,
					not denied.get("ok", true) and denied.get("code") == "technology_locked")
			var merged_cat: Dictionary = CountryViewModel.new()._merge_military_catalog(
				military.catalog(), military.catalog_view())
			vm.configure({"country_handle": handle, "country_facade": country,
				"military": {"snapshot": snap, "available": true, "catalog": merged_cat, "map": host.current_map(),
					"researched_tech_ids": country.snapshot(handle).get("technology_ids", PackedStringArray()),
					"tech_gate_known": true, "country_handle": handle}})
			_expect("D1 UI reports militia locked behind war bands", not vm.unit_unlocked(militia)
				and vm.technology_name(vm.unit_unlock_tech(militia)) == "战团组织")
			var granted: Dictionary = country.grant_technology(handle, &"tech.military.war_bands", 2, 920001, true)
			_expect("war_bands granted for D2", bool(granted.get("ok", false)))
			continue
		if day == 2:
			_expect("D2 unlocks militia on idle skip day without free troops", snap.corps.is_empty() and snap.soldiers_total == 0)
			clock.current_day = 3.0
			var enemy := 0
			for candidate in host.current_map().cell_count():
				var other := int(country.cell_summary(candidate).get("country_handle", 0))
				if other > 0 and other != handle:
					enemy = other
					break
			var declaration := military.declare_war_forced(handle, enemy)
			_expect("war activates the local militia on D3", enemy > 0 and declaration.get("effective_day") == 3)
			for order in [[&"military.corps.create", {"name": "河谷军团", "int_pairs": PackedInt32Array([militia, 3])}],
				[&"military.force.set_target", {"mode": 0, "value": 4}], [&"military.force.set_levy", {"enabled": true}]]:
				var ticket := player.request_command(order[0], order[1])
				_expect("%s sealed for D3" % order[0], ticket.get("ok", false) and ticket.get("effective_day") == 3)
			continue
		_expect("D%d one local organization" % day, snap.corps.size() == 1 and snap.local_muster_limit == (3 if day < 5 else 1))
		if snap.corps.size() != 1: break
		var row: Dictionary = snap.corps[0]
		var actual := 0 if day < 5 else 3
		_expect("D%d personnel accounted for once" % day, snap.soldiers_total == actual and row.actual_heads == actual
			and snap.soldiers_militia == actual and not snap.soldiers_garrisoned and not row.incoming_heads
			and row.target_heads == 3 and snap.soldiers_in_armies == actual and not snap.enlisting_heads)
		if day in [3, 4]:
			_expect("training remains civilian", not settled and not arrived and snap.armies.is_empty()
				and row.training_heads == (3 if day == 3 else 0) and row.ready_heads == (3 if day == 4 else 0))
		if day in [5, 10]:
			vm.configure({"military": {"snapshot": snap, "available": true, "map": host.current_map()}})
			panel.refresh(vm)
			_expect("D%d the page counts each soldier once" % day, panel._title.text == "战时体制"
				and snap.soldiers_total == 3 and snap.effective_target == 4
				and panel._now.text == "3 / 4 人" and panel._manning.visible
				and not panel._school.get_child(3).visible)
		if day >= 6:
			var local := await _published_economy(economy.population_cell_snapshot.bind(cell), day)
			_expect("D%d no resident soldier or double allocation" % day, local.get("read_view_day") == day
				and not Labor._profession_population(local, "soldier") and settled == 3 and arrived == 3
				and row.army_handles.size() == 1 and military.army(row.army_handles[0]).lane_population == 3)
		if day in [10, 30, 45, 77, 80, 82, 85]:
			_expect("D%d actual field troops receive rations" % day, row.army_handles.size() == 1
				and military.army(row.army_handles[0]).ration_ratio_q16 > 0)
	_expect("one funded corps without logistics facilities", settled == 3 and arrived == 3 and paid > 0 and purchases > 0)
	panel.queue_free()
	player.queue_free()
	return {}
