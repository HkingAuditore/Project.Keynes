extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

## Actual executor publication, not the synthetic UI dictionary. Transfer one
## neighbouring cell on the D4 declaration boundary, before unpopulated land reverts.
func _run() -> void:
	await _run_world(false, true)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var scenario := MilitaryScenario.new(host, _expect)
	if not await scenario.ready(MAX_SLICES_PER_DAY):
		return {}
	var map := host.current_map()
	var neighbors := map.neighbor_indices_packed()
	var adjacent := -1
	for direction in 6:
		var cell := neighbors[scenario._capital * 6 + direction]
		if cell >= 0 and map.is_water_arr[cell] == 0 and map.country_slot_arr[cell] < 0:
			adjacent = cell
			break
	_expect("fixture has neutral land next to the capital", adjacent >= 0)
	if adjacent < 0:
		return {}
	clock.set_speed(SPEED)
	for day in range(1, 5):
		if day == 2:
			scenario._transfer(adjacent, scenario._enemy, 4)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, scenario.economy, day):
			print("FRONT_UNSETTLED ", host._runtime_commit_day, " ", host.get_generator().get_runtime_thread_report(),
				" modifier=", scenario.ext.get_modifier_report(), " observed=", host._modifier_worker_snapshot_generation)
			_expect("settled military day %d" % day, false)
			return {}
		if day == 3:
			var ticket: Dictionary = scenario._military.declare_war_forced(scenario._player, scenario._enemy)
			_expect("declaration admitted for D4", ticket.get("effective_day") == 4)
	var country: Dictionary = scenario._military.country_snapshot(scenario._player)
	var render: Dictionary = scenario._military.render_snapshot(-1)
	_expect("transfer settled before checking the border", scenario.ext.get_country_cell_summary(adjacent).get("country_handle") == scenario._enemy)
	_expect("forced declaration settled", country.get("wars_active") == 1)
	var edges: PackedInt32Array = render.get("front_edges", PackedInt32Array())
	var expected := -1
	for key in edges:
		if key / 6 == mini(adjacent, scenario._capital) and neighbors[key] == maxi(adjacent, scenario._capital):
			expected = key
	_expect("render snapshot has the canonical contact edge", expected >= 0)
	var model := MilitaryViewModel.new()
	model.configure({"military": {"snapshot": country, "available": true, "map": map}})
	var rows := model.front_rows()
	print("FRONT_PUBLICATION edges=", edges, " expected=", expected, " rows=", rows)
	_expect("country snapshot includes its contact without a second live query",
		expected >= 0 and expected in country.get("front_edge_keys", PackedInt32Array()))
	_expect("war workspace reads the native country frame", rows.size() == 1 and rows[0].edges == 1)
	var enemy: Dictionary = scenario._military.country_snapshot(scenario._enemy)
	_expect("both participants see one canonical contact", enemy.get("front_edge_keys") == PackedInt32Array([expected]))
	_expect("one war cannot count the fronts of another", model.front_rows(1).size() == 1 and model.front_rows(2).is_empty())
	return {}
