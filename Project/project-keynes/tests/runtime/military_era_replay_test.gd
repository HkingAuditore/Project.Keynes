extends "res://tests/runtime/background_daily_military_replay_test.gd"

const EraScenario := preload("res://tests/runtime/military_era_scenario.gd")


func _checkpoint_days() -> Array:
	return [5, 9, 12]


func _replay_scenario(host: WorldRuntimeHost, restored_day: int) -> MilitaryScenario:
	return EraScenario.new(host, _expect, restored_day)


func _check_checkpoint(_host: WorldRuntimeHost, scenario: RefCounted, day: int) -> void:
	var snap: Dictionary = scenario._military.country_snapshot(scenario._player)
	_expect("snapshot before each tier change and after final milestone D%d" % day,
		snap.effective_target == {5: 40, 9: 48, 12: 60}[day] and snap.soldiers_total == 4)
