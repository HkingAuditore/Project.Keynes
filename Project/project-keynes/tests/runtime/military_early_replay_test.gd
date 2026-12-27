extends "res://tests/runtime/background_daily_military_replay_test.gd"

# Mobilized militia require an active war to draw from local residents;
# no barracks construction, artificial geography or army commands.
class LocalMuster extends MilitaryScenario:
	func issue_for_day(day: int) -> void:
		if day != 1:
			return
		_sequence += 1
		_record(_country.grant_technology(_player, &"tech.military.war_bands", 2, _sequence, true),
			{"op": "grant", "country": _player, "tech": &"tech.military.war_bands",
				"effective_day": 2, "sequence": _sequence})

	func _issue_military_on_boundary(_from_day: int, finished_day: int, _generation: int) -> void:
		_expected_military_sequence = int(_military.report().get("sequence_cursor", 0))
		if finished_day == 1:
			var denied: Dictionary = _military.submit([{"op": "corps.create", "country": _player, "name": "河谷军团",
				"int_pairs": PackedInt32Array([_militia, 3])}])
			_check.call("D1 locked militia refuses corps.create",
				not denied.get("ok", true) and denied.get("code") == "technology_locked")
			return
		if finished_day != 2:
			return
		_record(_military.declare_war_forced(_player, _enemy),
			{"op": "military.declare_war", "country": _player, "enemy": _enemy, "effective_day": 3})
		_record(_military.set_target(_player, 0, 4), {"op": "military.target", "effective_day": 3})
		_record(_military.submit([{"op": "corps.create", "country": _player, "name": "河谷军团",
			"int_pairs": PackedInt32Array([_militia, 3])}]), {"op": "military.corps.create", "effective_day": 3})

	func collect_day(day: int, _max_slices: int) -> void:
		var frame: Dictionary = _military.country_snapshot(_player)
		_check.call("local muster projection D%d" % day, frame.published_day == day and not frame.post_count
			and frame.local_muster_limit == (3 if day in [3, 4] else (1 if day >= 5 else 0)))
		if day < 3:
			_check.call("no field formation before the declaration", frame.corps.is_empty() and frame.soldiers_total == 0)
			return
		var total := 3 if day >= 5 else 0
		_check.call("D%d local levy, receipt and field custody" % day, frame.soldiers_total == total
			and not frame.enlisting_heads and frame.corps.size() == 1 and not frame.soldiers_garrisoned
			and frame.corps[0].actual_heads == total and not frame.corps[0].incoming_heads
			and frame.corps[0].ready_heads == (3 if day == 4 else 0))


func _checkpoint_days() -> Array:
	return [4, 5, 7, 30]


func _replay_scenario(host: WorldRuntimeHost, restored_day: int) -> MilitaryScenario:
	return LocalMuster.new(host, _expect, restored_day)


func _check_checkpoint(_host: WorldRuntimeHost, scenario: RefCounted, day: int) -> void:
	var frame: Dictionary = scenario._military.country_snapshot(scenario._player)
	var actual := 3 if day >= 5 else 0
	_expect("D%d muster preserves pending versus settled personnel" % day, frame.corps.size() == 1
		and not frame.enlisting_heads and frame.soldiers_total == actual and not frame.corps[0].incoming_heads
		and frame.corps[0].actual_heads == actual and frame.corps[0].ready_heads == (3 if day == 4 else 0))
