extends "res://tests/runtime/background_daily_military_replay_test.gd"

# A country without barracks, corps or trained troops is attacked on D23.
# It may not wait for its monthly review on D29: the alarm makes it decide on
# D24, D25 carries the levy, D27 the receipt, and D28 the first men in line.
# Never inject the missing AI order here.
const LAST_DAY := 51


func _checkpoint_days() -> Array:
	return [24, 25]


func _replay_days() -> int:
	return LAST_DAY


func _sample_replay_days(host: WorldRuntimeHost, clock: WorldClock, restored_day: int,
		_slot_index: int, checkpoints: bool) -> Array:
	var generator := host.get_generator()
	var country: CountryFacade = generator.get_country_facade()
	var military: MilitaryFacade = generator.get_military_facade()
	var economy: EconomyFacade = generator.get_economy_facade()
	var map := host.current_map()
	var human := int(country.cell_summary(int(generator.gameplay_start_report().cell)).country_handle)
	var defender := 0
	for cell in map.cell_count():
		if map.country_slot_arr[cell] == 1:
			defender = country.cell_summary(cell).country_handle
			break
	_expect("independent first defender", defender > 0 and defender != human)
	var player := PlayerController.new()
	host.add_child(player)
	player.configure(null, null, host, clock, null)
	player.refresh_country_binding()
	clock.set_speed(SPEED)
	var rows: Array = []
	# Both cuts precede the first settled recruit and first wage. The entire
	# defender payroll therefore still fits in its 30-day window at D51.
	var recruited := 0
	var discharged := 0
	var paid := 0
	var field := false
	var last: int = _checkpoint_days().back() if checkpoints else LAST_DAY
	for day in range(restored_day + 1, last + 1):
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, economy, day):
			_expect("D%d military boundary" % day, false)
			return rows
		var frame := military.country_snapshot(defender)
		var report := military.last_daily_report()
		_expect("D%d defender publication" % day, frame.published_day == day)
		if day >= 23:
			_expect("D%d war; muster proceeds without barracks" % day, frame.wars.size() == 1 and frame.barracks.is_empty())
		if day >= 23:
			var human_frame := military.country_snapshot(human)
			_expect("D%d military receipts are attributed to the actual country" % day,
				frame.get("settled_recruits", -1) == (4 if day == 27 else 0)
				and frame.get("settled_discharges", -1) == (1 if day == 47 else 0)
				and human_frame.get("settled_recruits", -1) == 0 and human_frame.get("settled_discharges", -1) == 0)
			recruited += int(report.settled_recruits)
			discharged += int(report.settled_discharges)
		paid += int(frame.payroll_paid_today)
		if day == 24:
			_expect("review seals rather than creates", frame.corps.is_empty() and not frame.soldiers_total
				and not frame.effective_target and not recruited and not paid)
		if day == 25:
			_expect("real budget can pay a guard and a field party", frame.target_mode == 1 and frame.effective_target == 4)
			_expect("one empty establishment before the recruitment receipt", frame.corps.size() == 1
				and not frame.corps[0].actual_heads and frame.enlisting_heads == 4
				and frame.soldiers_total == frame.enlisting_heads and recruited == 0 and paid == 0)
		if day == 41:
			_expect("paid supplies reduce the affordable roster", frame.effective_target == 3 and frame.soldiers_total == 4)
		if day >= 25:
			field = field or frame.soldiers_in_armies > 0
			# D41 paid supply costs lower the affordable target. D45 books the
			# surplus guard out; the economic occupation changes only on D47.
			_expect("D%d receipts and pending release" % day, recruited == (4 if day >= 27 else 0)
				and discharged == (1 if day >= 47 else 0) and frame.outgoing_heads == (1 if day in [45, 46] else 0))
			_expect("D%d unique formation and personnel custody" % day, frame.corps.size() == 1
				and frame.soldiers_total == recruited - discharged + frame.enlisting_heads - frame.outgoing_heads
				and frame.soldiers_total == frame.soldiers_garrisoned + frame.soldiers_in_armies)
			_expect("D%d defender payroll and economy receipts" % day, frame.spend_payroll_30 == paid
				and report.booked_payroll == report.settled_payroll_cash
				and report.booked_upkeep + report.booked_procurement == report.settled_purchase_cash)
		if day in [23, 24, 25, 27, 28, 30, 32, 37, 51]:
			print("AI_MUSTER D", day, " budget=", frame.target_value, " target=", frame.effective_target,
				" corps=", frame.corps.size(), " troops=", frame.soldiers_total, " field=", frame.soldiers_in_armies,
				" paid=", paid, " recruited=", recruited)
		var row := await _summary(host, economy.world_ext(), day)
		row["pkmi"] = await _military_archive_hash(host)
		if row.pkmi.is_empty():
			return rows
		row["muster"] = [defender, frame.target_mode, frame.target_value, frame.effective_target,
			frame.enlisting_heads, frame.soldiers_total, frame.soldiers_garrisoned, frame.soldiers_in_armies,
			report.get("settled_recruits"), recruited, discharged, frame.outgoing_heads, frame.payroll_paid_today, paid, report.get("settled_payroll_cash")]
		for group in frame.corps:
			row.muster.append([group.id, group.int_pairs, group.actual_heads, group.incoming_heads, group.returning_heads])
		var index := _checkpoint_days().find(day)
		if checkpoints and index >= 0:
			var saved: Dictionary = await root.get_node("GameSave").request_manual_save(SLOTS[index])
			_expect("save AI muster D%d" % day, saved.get("ok", false))
			if not saved.get("ok", false):
				return rows
		rows.append(row)
		# Submit next-day sealed commands after sampling and PKMI checkpointing
		# so the background worker never races between command ingress and save.
		if day == 1:
			# Fix the fixture's tax rate rather than injecting an AI order or cash.
			# At the default rate the D30 budget already covers only two posts,
			# so the supply-cost increase cannot exercise the fourth post's release.
			var income := country.set_tax_default(defender, CountryFacade.TaxKind.INCOME, 16, 2, 940003)
			_expect("defender tax policy accepted for D2", income.get("ok", false))
			var militia := military.unit_ids().find("militia")
			for actor in [human, defender]:
				var locked := military.submit([{"op": "corps.create", "country": actor, "name": "未解锁",
					"int_pairs": PackedInt32Array([militia, 1])}])
				_expect("D1 locked militia refuses corps.create",
					not locked.get("ok", true) and locked.get("code") == "technology_locked")
			_expect("human war_bands granted for D2",
				bool(country.grant_technology(human, &"tech.military.war_bands", 2, 940001, true).get("ok", false)))
			_expect("defender war_bands granted for D2",
				bool(country.grant_technology(defender, &"tech.military.war_bands", 2, 940002, true).get("ok", false)))
		if day == 2:
			clock.current_day = 3.0
			for order in [[&"military.corps.create", {"name": "河谷", "int_pairs": PackedInt32Array([military.unit_ids().find("militia"), 1])}],
				[&"military.force.set_target", {"mode": 0, "value": 2}]]:
				var answer := player.request_command(order[0], order[1])
				_expect("human army sealed", answer.get("ok", false) and answer.effective_day == 3)
		if day == 22:
			clock.current_day = 23.0
			var ticket := player.request_command(&"military.war.declare", {"target": defender})
			_expect("player declares war for D23", ticket.get("ok", false) and ticket.effective_day == 23)
	if not checkpoints:
		_expect("defender recruits and pays a field force by D51", field and paid > 0 and recruited == 4 and discharged == 1)
	return rows
