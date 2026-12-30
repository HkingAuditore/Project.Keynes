extends "res://tests/runtime/golden_day_hash_test.gd"

# Probe an actual worker publication. Starter technologies have no numeric terms.
var _player_handle := 0


func _run_day(host: WorldRuntimeHost, economy, clock: WorldClock, day: int) -> Dictionary:
	if day == 1:
		var start: Dictionary = host.get_generator().gameplay_start_report()
		_player_handle = int(economy.world_ext().get_country_cell_summary(int(start.cell)).country_handle)
		var receipt := host.execute_gm_command("country.grant_technology", {
			"country_handle": _player_handle, "technology_id": "tech.automated_logistics", "day": 2})
		_expect("automated logistics grant admitted", bool(receipt.get("ok", false)))
	return await super._run_day(host, economy, clock, day)


func _wait_golden_read_boundary(host: WorldRuntimeHost, economy, day: int) -> bool:
	var settled := await super._wait_golden_read_boundary(host, economy, day)
	if settled and day >= 4:
		var snap: Dictionary = economy.world_ext().get_country_research_snapshot(_player_handle)
		var found := false
		for stats in snap.get("technology_previews", {}).values():
			var row: PackedFloat64Array = stats.get("country.trade.capacity_factor", PackedFloat64Array())
			if row.size() == 5 and is_equal_approx(row[2], 1.35):
				found = is_equal_approx(row[0], row[1]) and is_equal_approx(row[2], row[3])
		_expect("published logistics contribution counted once on day %d" % day, found)
	return settled
