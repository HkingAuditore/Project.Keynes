extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

const Campaign := preload("res://tests/runtime/military_postwar_scenario.gd")


func _run() -> void:
	await _run_world(false, true)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var scenario := Campaign.new(host, _expect)
	scenario.automatic = true
	if not await scenario.ready(MAX_SLICES_PER_DAY): return {}
	clock.set_speed(SPEED)
	for day in range(1, 26):
		scenario.issue_for_day(day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, scenario.economy, day):
			_expect("dispatch day %d settles" % day, false)
			break
		await scenario.collect_day(day, MAX_SLICES_PER_DAY)
		if day < 14 or scenario.wars.size() != 2: continue
		var snap: Dictionary = scenario._military.country_snapshot(scenario._player)
		for war in snap.wars:
			_expect("defensive strategy published", war.strategy == 0)
		for i in 2:
			var group: Dictionary = snap.corps[i]
			var expected := int(scenario.wars[i]) if day < [21, 24][i] else 0
			_expect("D%d corps %d assigned only until its peace" % [day, i], group.assigned_war == expected and not group.manual_front)
			if group.front_id:
				_expect("corps cannot cross wars", snap.fronts.any(func(f): return f.front_id == group.front_id and f.war_id == expected and f.order == 0))
	scenario.player.queue_free()
	return {}
