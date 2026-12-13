extends "res://tests/runtime/background_daily_military_replay_test.gd"

# No grants, construction, artificial geography or army commands. Reuse the
# common save/replay driver, not the scripted campaign's opening or orders.
class LocalMuster extends MilitaryScenario:
	func issue_for_day(_day: int) -> void:
		pass

	func _issue_military_on_boundary(_from_day: int, finished_day: int, _generation: int) -> void:
		_expected_military_sequence = int(_military.report().get("sequence_cursor", 0))
		if finished_day != 1:
			return
		_record(_military.set_target(_player, 0, 4), {"op": "military.target", "effective_day": 2})
		_record(_military.submit([{"op": "corps.create", "country": _player, "name": "河谷军团",
			"int_pairs": PackedInt32Array([_militia, 3])}]), {"op": "military.corps.create", "effective_day": 2})

	func collect_day(day: int, _max_slices: int) -> void:
		var frame: Dictionary = _military.country_snapshot(_player)
		_check.call("local muster projection D%d" % day, frame.get("published_day") == day
			and not frame.post_count and (day == 1 or frame.get("local_muster_limit") == 4))
		if day in [4, 5, 6, 7]:
			_check.call("first sample and economic handoff D%d" % day,
				frame.soldiers_total == (0 if day == 4 else 4) and frame.enlisting_heads == (4 if day in [5, 6] else 0)
				and frame.corps.size() == 1 and frame.corps[0].actual_heads == 0
				and frame.corps[0].incoming_heads == (3 if day == 7 else 0))
		if day >= 10:
			# Economy removes the only resident soldier on D77. D80 opens
			# exactly one replacement request; the army never loses a member.
			var resident := 1 if day < 77 else 0
			var pending := 1 if day == 80 else 0
			_check.call("replay preserves local capacity and custody D%d" % day,
				frame.soldiers_total == 3 + resident + pending and frame.enlisting_heads == pending
				and frame.soldiers_garrisoned == resident + pending and frame.corps.size() == 1
				and frame.corps[0].actual_heads == 3 and frame.corps[0].incoming_heads == 0)


func _checkpoint_days() -> Array:
	return [4, 5, 7, 30]


func _replay_scenario(host: WorldRuntimeHost, restored_day: int) -> MilitaryScenario:
	return LocalMuster.new(host, _expect, restored_day)


func _check_checkpoint(_host: WorldRuntimeHost, scenario: RefCounted, day: int) -> void:
	var frame: Dictionary = scenario._military.country_snapshot(scenario._player)
	_expect("D%d muster preserves pending versus settled personnel" % day, frame.corps.size() == 1
		and frame.enlisting_heads == (4 if day == 5 else 0) and frame.soldiers_total == (0 if day == 4 else 4)
		and frame.corps[0].incoming_heads == (3 if day == 7 else 0))
