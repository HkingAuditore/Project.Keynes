extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

## PlayerController submits sparse stable IDs; only the worker can merge them
## with the other same-day edits. Verify the entire published array, not a stub
## that expects the facade to read and replace live military policy.
const WorkspaceScene = preload("res://scenes/ui/military_workspace.tscn")


func _run() -> void:
	await _run_world(false, true)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var scenario := MilitaryScenario.new(host, _expect)
	if not await scenario.ready(MAX_SLICES_PER_DAY):
		return {}
	var facade: MilitaryFacade = scenario._military
	var ids := facade.unit_ids()
	var units := PackedInt32Array()
	for i in ids.size():
		if i != scenario._militia:
			units.append(i)
	_expect("two independent non-militia shares are available", units.size() >= 2)
	if units.size() < 2:
		return {}
	var first := ids[units[0]]
	var second := ids[units[1]]
	var controller := PlayerController.new()
	root.add_child(controller)
	controller.configure(null, null, host, clock, null)
	controller.refresh_country_binding()
	var workspace = WorkspaceScene.instantiate()
	root.add_child(workspace)
	workspace.set_player_controller(controller)
	clock.set_speed(SPEED)
	var expected := PackedInt32Array()
	expected.resize(ids.size())
	expected[units[1]] = 2000
	var labels := ["plus preserves the same-day second share", "second plus accumulates",
		"minus preserves every other share", "prepare share bar", "bar ignores implicit militia remainder"]
	for day in range(1, 7):
		if day > 1:
			clock.current_day = float(day)
			if day == 2:
				var seed_share := controller.request_command(&"military.config.set", {"unit": second, "bp": 2000})
				_expect("second share admitted", seed_share.get("effective_day") == day)
			workspace._forces = {"share_total": expected[units[0]] + 2000, "units": [
				{"id": first, "bp": expected[units[0]]}, {"id": second, "bp": 2000},
				{"id": "militia", "bp": 8000 - expected[units[0]], "is_militia_row": true}]}
			if day == 6:
				workspace._on_share_bar_clicked(first, 0.5)
			else:
				workspace._on_roster_step(first, -500 if day == 4 else 500)
			expected[units[0]] = [500, 1000, 500, 1000, 500][day - 2]
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, scenario.economy, day):
			_expect("military share day %d settles" % day, false)
			break
		if day > 1:
			var snap := facade.country_snapshot(scenario._player)
			_expect(labels[day - 2], snap.get("published_day") == day and snap.get("config_share_bp") == expected)
	var result := facade.submit([{"op": "config.set", "country": scenario._player, "shares": {"missing": 500}}])
	_expect("unknown stable unit explicitly rejected at native admission",
		result.get("accepted") == 0 and result.get("code") == "command_bad_unit"
		and facade.country_snapshot(scenario._player).get("config_share_bp") == expected)
	workspace.queue_free()
	controller.queue_free()
	return {}
