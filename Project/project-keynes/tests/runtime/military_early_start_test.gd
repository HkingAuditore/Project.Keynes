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
	var panel := preload("res://scripts/ui/components/military/military_mobilization_panel.gd").new()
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
		var net: Dictionary = snap.supply_network
		var has_war_bands: bool = war_bands >= 0 and country.has_completed_technology(handle, war_bands)
		if day <= 2:
			_expect("D%d panel follows published war bands research" % day,
				player.panel_access.lock_reason("military").is_empty() == has_war_bands)
		_expect("D%d war_bands gate and zero barracks or network" % day, snap.published_day == day
			and war_bands >= 0 and has_war_bands == (day >= 2)
			and snap.barracks.is_empty() and not snap.post_count and snap.training.is_empty()
			and not net.warehouses and not net.hubs and not net.stations and not net.capacity)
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
			var pre_forces := vm.build("forces")
			_expect("D1 UI reports militia locked behind war bands", not bool(pre_forces.get("militia_unlocked", true))
				and "战团组织" in String(pre_forces.get("roster_empty_text", "")))
			var granted: Dictionary = country.grant_technology(handle, &"tech.military.war_bands", 2, 920001, true)
			_expect("war_bands granted for D2", bool(granted.get("ok", false)))
			continue
		if day == 2:
			_expect("D2 unlocks militia on idle skip day without free troops", snap.corps.is_empty() and snap.soldiers_total == 0)
			clock.current_day = 3.0
			for order in [[&"military.corps.create", {"name": "河谷军团", "int_pairs": PackedInt32Array([militia, 3])}],
				[&"military.force.set_target", {"mode": 0, "value": 4}], [&"military.force.set_levy", {"enabled": true}]]:
				var ticket := player.request_command(order[0], order[1])
				_expect("%s sealed for D3" % order[0], ticket.get("ok", false) and ticket.get("effective_day") == 3)
			continue
		_expect("D%d one local organization" % day, snap.local_muster_limit == 4 and snap.corps.size() == 1)
		if snap.corps.size() != 1: break
		var row: Dictionary = snap.corps[0]
		_expect("D%d personnel accounted for once" % day, snap.soldiers_total <= 4
			and snap.soldiers_total == snap.soldiers_militia and row.target_heads == 3
			and snap.soldiers_total == snap.soldiers_garrisoned + row.actual_heads + row.incoming_heads)
		if day == 3:
			_expect("preview grants no troops or training", snap.soldiers_total == 0 and snap.effective_target == 4
				and snap.mobilization_preview[0].recruits == 4 and not snap.mobilization_preview[0].training_days)
		if day in [5, 10]:
			vm.configure({"military": {"snapshot": snap, "available": true, "map": host.current_map()}})
			panel.refresh(vm)
			_expect("D%d muster limit, only relevant pending counts" % day, panel.visible
				and panel._title.text == "国家动员" and panel._meta.text.count("本地民兵上限 4") == 1
				and not "待退役" in panel._meta.text
				and ("待入伍 4" in panel._meta.text) == (day == 5))
		if day == 5:
			_expect("unsettled levy cannot deploy or draw from an unfilled order", snap.enlisting_heads == 4
				and not settled and not row.actual_heads and not snap.reserve_coverage[0].fulfilled)
		if day == 6:
			var food: Dictionary = snap.reserve_coverage[0]
			_expect("local market settles a paid ration and reserve", purchases > 0 and food.class_id == 0
				and food.daily_need > 0 and food.fulfilled == food.daily_need and food.remaining > 0)
		if day >= 10:
			var local := await _published_economy(economy.population_cell_snapshot.bind(cell), day)
			var resident := Labor._profession_population(local, "soldier")
			# Explicitly release one post, then refill it. This keeps the D77
			# vacancy and D82 replacement independent of random opening mortality.
			if day == 73 or day == 78:
				clock.current_day = float(day + 1)
				var change := player.request_command(&"military.force.set_target", {"mode": 0, "value": 3 if day == 73 else 4})
				_expect("temporary guard release and replacement ordered", change.get("effective_day") == day + 1)
				if day == 73:
					var discharge := player.request_command(&"military.force.set_auto_discharge", {"enabled": true})
					_expect("guard exit ordered", discharge.get("effective_day") == 74)
			_expect("D%d guard matched to employment and unsettled replacements" % day,
				local.get("read_view_day") == day and resident == (0 if day >= 77 and day < 82 else 1)
				and snap.enlisting_heads == (1 if day in [80, 81] else 0)
				and snap.outgoing_heads == (1 if day in [75, 76] else 0)
				and snap.soldiers_garrisoned == resident + snap.enlisting_heads - snap.outgoing_heads)
			_expect("D%d three settled in the field" % day, settled == (5 if day >= 82 else 4) and arrived == 3
				and row.actual_heads == 3 and row.fill_status == "full")
		if day in [10, 30, 45, 77, 80, 82, 85]:
			var army := military.army(row.army_handles[0])
			_expect("D%d army lane matches settled strength" % day,
				army.lane_population == 3 and army.cell == cell and army.ration_ratio_q16 > 0)
			print("EARLY D", day, " settled=", settled, " field=", arrived, " wages=", paid, " purchases=", purchases)
	_expect("one funded corps without logistics facilities", settled == 5 and arrived == 3 and paid > 0 and purchases > 0)
	panel.queue_free()
	player.queue_free()
	return {}
