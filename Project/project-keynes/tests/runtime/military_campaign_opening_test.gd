extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

const CampaignWorld := preload("res://tests/runtime/military_campaign_world.gd")


func _background_config() -> NewGameConfig:
	return CampaignWorld.campaign_config(super._background_config())


func _create_host() -> WorldRuntimeHost:
	return CampaignWorld.new()


func _run() -> void:
	var result := await _run_world(false, true)
	_expect("populated corridor survives automatic territory release", result.get("day") == 6)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var world := host as CampaignWorld
	var layout := world.opening()
	print("CAMPAIGN_OPENING=", layout)
	_expect("three sovereigns and populated northern depth", layout.ok and layout.settlement_count >= 8
		and layout.north_depth.size() == layout.settlement_count - 7 and layout.population.count(40) == layout.settlement_count)
	if not layout.ok: return {}
	var economy: EconomyFacade = host.get_generator().get_economy_facade()
	clock.set_speed(SPEED)
	for day in range(1, 7):
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, economy, day): return {}
		var current := world.opening()
		_expect("D%d populated corridor and sovereign identities" % day, current.ok and current.route == layout.route
			and current.north_depth == layout.north_depth and current.player == layout.player and current.enemies == layout.enemies)
		clock.current_day = float(day + 1)
	return {"day": 6}
