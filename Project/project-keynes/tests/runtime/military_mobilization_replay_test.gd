extends "res://tests/runtime/background_daily_military_replay_test.gd"

## Same archive/domain comparison as the marching campaign, different commands.
## Save during recruitment, demobilization and the recovered peacetime economy.
class Recovery extends MilitaryScenario:
	func issue_for_day(day: int) -> void:
		if day <= 6:
			super.issue_for_day(day)

	func _issue_military_on_boundary(from_day: int, finished_day: int, generation: int) -> void:
		if finished_day < 6:
			super._issue_military_on_boundary(from_day, finished_day, generation)
			return
		var day := finished_day + 1
		_expected_military_sequence = int(_military.report().get("sequence_cursor", 0))
		match day:
			7:
				_record(_military.set_target(_player, 0, 2), {"op": "military.target", "effective_day": day})
			19:
				_record(_military.declare_war_forced(_player, _enemy), {"op": "military.declare", "effective_day": day})
				_record(_military.submit([{"op": "set_mobilization", "country": _player, "count": 3}]),
					{"op": "military.set_mobilization", "effective_day": day})
			28:
				var wars: Array = _military.country_snapshot(_player).wars
				_check.call("war survives until the scheduled peace", wars.size() == 1)
				if wars.size() == 1:
					_record(_military.submit([{"op": "test.peace.respond", "country": _player, "other": wars[0].war_id, "count": 1}]),
						{"op": "military.peace.respond", "effective_day": day})

	func collect_day(day: int, max_slices: int) -> void:
		var frame: Dictionary
		for _slice in range(max_slices):
			if _military.report().get("sequence_cursor") == _expected_military_sequence:
				frame = _military.country_snapshot(_player)
				break
			await _host.get_tree().process_frame
		_check.call("same-day military publication D%d" % day, frame.get("published_day") == day)
		if day >= 17:
			_check.call("wartime policy applies only until peace D%d" % day,
				frame.get("mobilization") == (3 if day >= 19 and day < 28 else 0))
			if day in [27, 28]:
				_check.call("peace applies on D28, not at admission D%d" % day,
					frame.wars.size() == (1 if day == 27 else 0))
			if day >= 28:
				var reports: Array = frame.get("war_summaries", [])
				_check.call("white peace preserves actual expenses on D%d" % day, reports.size() == 1
					and reports[0].days == 9 and reports[0].end_day == 28 and reports[0].spending > 0
					and not reports[0].pending and not reports[0].gained and not reports[0].lost and reports[0].achieved)
			_check.call("standing strength recovers D%d" % day,
				frame.get("soldiers_total") == (4 if day >= 20 and day < 30 else 2))


func _checkpoint_days() -> Array:
	# D27 includes the sealed response, but D28 has not yet applied it.
	return [20, 27, 31, MilitaryScenario.TREATY_DAY + 1]


func _replay_scenario(host: WorldRuntimeHost, restored_day: int) -> MilitaryScenario:
	return Recovery.new(host, _expect, restored_day)


func _check_checkpoint(_host: WorldRuntimeHost, scenario: RefCounted, day: int) -> void:
	var frame: Dictionary = scenario._military.country_snapshot(scenario._player)
	_expect("occupational custody at save D%d" % day, frame.enlisting_heads == (2 if day == 20 else 0)
		and frame.outgoing_heads == (2 if day == 31 else 0) and frame.wars.size() == (1 if day in [20, 27] else 0))
