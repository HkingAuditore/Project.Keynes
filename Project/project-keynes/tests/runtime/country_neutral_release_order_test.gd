extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

# A worker request id has bit 62 set. Using that id for release.sequence
# sorted automatic depopulation after a new territorial order for the day.
var _last_sample := 0


func _run() -> void:
	await _run_world(false, true)
	_expect("observed both automatic releases", _last_sample == 6)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var generator := host.get_generator()
	var economy: EconomyFacade = generator.get_economy_facade()
	var country: CountryFacade = generator.get_country_facade()
	var map := host.current_map()
	var capital := int(generator.gameplay_start_report().cell)
	var owner := int(country.cell_summary(capital).country_handle)
	var foreign := 0
	var vacant := -1
	for cell in map.cell_count():
		if map.is_water_arr[cell]: continue
		if map.country_slot_arr[cell] < 0 and vacant < 0: vacant = cell
		if map.country_slot_arr[cell] > 0 and not foreign:
			foreign = int(country.cell_summary(cell).country_handle)
		if vacant >= 0 and foreign: break
	_expect("uninhabited land and two distinct owners", vacant >= 0 and owner > 0 and foreign > 0 and foreign != owner)
	if vacant < 0 or not foreign: return {}
	clock.set_speed(SPEED)
	var expected := [0, 0, owner, foreign, 0, owner, 0]
	for day in range(1, 7):
		if day in [1, 2, 4]:
			var result := country.transfer_territory(vacant, expected[day + 1], day + 1, 1 if day == 2 else 100 + day, true)
			_expect("territory order sealed for D%d" % (day + 1), result.get("ok", false))
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, economy, day): return {}
		var actual := int(country.cell_summary(vacant).get("country_handle", -1))
		_expect("D%d release precedes reassignment: expected %d got %d" % [day, expected[day], actual], actual == expected[day])
		_last_sample = day
	var release := country.transfer_territory(capital, 0, 7, 107, true)
	_expect("manual last-cell release enters the command boundary", release.get("ok", false))
	_publish_day(host, clock, 7)
	if not await _wait_golden_read_boundary(host, economy, 7): return {}
	_expect("manual release cannot dissolve a populated country",
		int(country.cell_summary(capital).get("country_handle", -1)) == owner)
	return {}
