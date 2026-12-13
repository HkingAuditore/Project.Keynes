extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

## No player orders, invented revenues or free soldiers. Observe each foreign
## budget after its scheduled decision, separately from the human country.
func _run() -> void:
	await _run_world(false, true)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var generator := host.get_generator()
	var economy: EconomyFacade = generator.get_economy_facade()
	var military: MilitaryFacade = generator.get_military_facade()
	var country: CountryFacade = generator.get_country_facade()
	var map := host.current_map()
	var handles := {}
	for cell in map.cell_count():
		var slot := int(map.country_slot_arr[cell])
		if slot >= 0 and not handles.has(slot): handles[slot] = country.cell_summary(cell).country_handle
	var human := int(country.cell_summary(int(generator.gameplay_start_report().cell)).country_handle)
	var funded := {}
	var budgets := {}
	var expenses := {}
	var expected := {}
	_expect("four countries at peace", handles.size() == COUNTRY_COUNT and human in handles.values())
	clock.set_speed(SPEED)
	for day in range(1, 92):
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, economy, day):
			_expect("D%d AI fiscal boundary" % day, false)
			return {}
		for slot in handles:
			var handle: int = handles[slot]
			var frame := military.country_snapshot(handle)
			if handle == human:
				_expect("D%d player retains army policy" % day, frame.target_mode == 0 and not frame.target_value)
				continue
			expenses[slot] = expenses.get(slot, 0) + frame.payroll_paid_today + frame.procurement_paid_today + frame.upkeep_paid_today
			var review_day: bool = (day + slot) % 30 == 0
			if not review_day and (day + slot) % 30 != 1: continue
			var tax := await _published_economy(country.fiscal_snapshot.bind(handle), day)
			_expect("D%d country %d fiscal publication" % [day, slot], tax.get("country_handle") == handle)
			if tax.is_empty(): return {}
			var collected := 0
			for cash in tax.cumulative_collected: collected += cash
			if review_day:
				@warning_ignore("integer_division")
				var daily: int = (collected * 365 / day) * 800 / 3650000
				if daily > 0: funded[slot] = true
				var old: int = frame.target_value
				expected[slot] = old if frame.target_mode == 1 and absi(old - daily) * 50 <= daily else daily
				continue
			_expect("D%d slot %d budget matches settled peace taxes on D-1: expected %d got %d" % [
				day, slot, expected[slot], frame.target_value], expected[slot] == frame.target_value)
			if frame.target_mode == 1 and frame.target_value > 0: budgets[slot] = true
			print("AI_FISCAL D", day, " slot=", slot, " received=", collected, " last=", tax.collected,
				" budget=", frame.target_value, " heads=", frame.effective_target, " wage=", frame.daily_wage,
				" corps=", frame.corps.size(), " soldiers=", frame.soldiers_total, " paid=", expenses[slot])
	_expect("at least one foreign treasury collects actual taxes", not funded.is_empty())
	for slot in funded:
		_expect("tax receipts inform AI budget for country %d" % slot, budgets.has(slot))
	return {}
