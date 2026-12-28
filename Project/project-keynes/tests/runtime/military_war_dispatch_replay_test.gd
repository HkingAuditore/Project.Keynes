extends "res://tests/runtime/military_postwar_replay_test.gd"

## One war has ended, the second is still delegated with a sealed peace offer.
func _checkpoint_days() -> Array:
	return [23]


func _replay_scenario(host: WorldRuntimeHost, restored_day: int) -> MilitaryScenario:
	var scenario := Campaign.new(host, _expect, restored_day)
	scenario.automatic = true
	return scenario


func _check_checkpoint(host: WorldRuntimeHost, scenario: RefCounted, day: int) -> void:
	super._check_checkpoint(host, scenario, day)
	var frame: Dictionary = scenario._military.country_snapshot(scenario._player)
	_expect("only the active war retains automatic command", not frame.corps[0].assigned_war
		and frame.corps[1].assigned_war == frame.wars[0].war_id and not frame.corps[1].manual_front
		and frame.wars[0].strategy == 0)
