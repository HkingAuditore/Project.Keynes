extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

const EraScenario := preload("res://tests/runtime/military_era_scenario.gd")


func _run() -> void:
	await _run_world(false, true)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var scenario := EraScenario.new(host, _expect)
	if not await scenario.ready(MAX_SLICES_PER_DAY): return {}
	clock.set_speed(SPEED)
	for day in range(1, 14):
		scenario.issue_for_day(day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, scenario.economy, day):
			_expect("D%d published boundary" % day, false)
			return {}
		await scenario.collect_day(day, MAX_SLICES_PER_DAY)
	return {}
