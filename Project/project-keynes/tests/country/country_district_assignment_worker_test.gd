extends SceneTree

## Manual cell assignment under COUNTRY worker authority. The worker applies the
## district commands one by one on its own snapshot (pod path), so this is the
## production path of the feature: judged by the same pure functions as the
## reference path, but committed by a different implementation.
##
## Line of ten cells 0-1-...-9. The country owns 0..7 and 9; cell 8 is neutral.
## PLAIN + shrubs costs 16 per step, radius 50 reaches three steps from a seat.

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryFacadeScript = preload("res://scripts/country/country_facade.gd")
const ModifierFacadeScript = preload("res://scripts/modifier/modifier_facade.gd")

const CELLS := 10
const MONEY_SCALE := 10000
const CHANGE_COST := 10000 * MONEY_SCALE

var _checks := 0
var _failures := 0
var _ext: Object
var _input_generation := 1


func _init() -> void:
	_run()
	print("country district assignment worker: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("[FAIL] %s" % label)


func _make_map() -> MapData:
	var map := MapData.new(CELLS, 1)
	for q in range(CELLS):
		var cell := HexCell.new(q, 0)
		cell.terrain = TerrainType.TERRAIN.PLAIN
		cell.landform = LandformType.LF.PLAIN
		map.set_cell(cell)
	map._build_indices()
	map.init_soa_from_bake()
	map.visible_arr.fill(1)
	map.explored_arr.fill(1)
	map.vision_revision = 1
	return map


func _register_environment(ext: Object) -> void:
	var scalar := PackedFloat32Array()
	scalar.resize(CELLS)
	scalar.fill(0.5)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation"]:
		ext.write_f32_range(ext.register_component(slot_name, 0, 1, false), 0, scalar)
	var bytes := PackedByteArray()
	bytes.resize(CELLS)
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation",
			&"cell_is_water", &"cell_has_river"]:
		ext.write_u8_range(ext.register_component(slot_name, 2, 1, false), 0, bytes)


func _publish_day_input(generation: int) -> void:
	var next_day := int(_ext.get_runtime_thread_report().get("simulation_committed_day", 0)) + 1
	var temp := PackedFloat32Array()
	temp.resize(CELLS)
	temp.fill(15.0)
	var moisture := PackedFloat32Array()
	moisture.resize(CELLS)
	moisture.fill(0.5)
	var terrain := PackedByteArray()
	terrain.resize(CELLS)
	terrain.fill(1)
	var offsets := PackedInt32Array()
	offsets.resize(CELLS + 1)
	_ext.capture_runtime_inputs({
		"generation": generation,
		"day": next_day,
		"terrain": terrain,
		"neighbor_offsets": offsets,
		"neighbor_indices": PackedInt32Array(),
		"cell_temp": temp,
		"cell_moisture": moisture,
		"cell_plant_available_water": moisture,
	})


func _pump(steps: int) -> void:
	for _step in range(steps):
		_input_generation += 1
		_publish_day_input(_input_generation)
		_ext.advance_runtime_pulse(0, 0.0, 1.0, 4000)
		_ext.set_runtime_clock(false, 1000.0)
		OS.delay_msec(3)
		_ext.set_runtime_clock(true, 1000.0)


func _pump_until(steps: int, probe: Callable) -> bool:
	for _step in range(steps):
		_pump(1)
		if bool(probe.call()):
			return true
	return false


func _line_neighbors() -> PackedInt32Array:
	var arr := PackedInt32Array()
	arr.resize(CELLS * 6)
	arr.fill(-1)
	for i in range(CELLS):
		if i + 1 < CELLS:
			arr[i * 6 + 0] = i + 1
		if i - 1 >= 0:
			arr[i * 6 + 3] = i - 1
	return arr


func _next_day() -> int:
	return int(_ext.get_runtime_thread_report().get("simulation_committed_day", 0)) + 1


func _did(cell: int) -> int:
	return int(_ext.get_country_cell_district_info(cell).get("district_id", -1))


func _cash(handle: int) -> int:
	return int(_ext.get_country_treasury_snapshot(handle).get("cash", -1))


func _locked(handle: int, did: int) -> PackedInt32Array:
	for entry in _ext.get_country_districts_snapshot(handle).get("districts", []):
		if int(entry.get("district_id", 0)) == did:
			return entry.get("locked_cells", PackedInt32Array())
	return PackedInt32Array()


func _submit(country, handle: int, rows: Array) -> bool:
	var commands: Array[Dictionary] = []
	var sequence := 0
	for row in rows:
		sequence += 1
		var command: Dictionary = (row as Dictionary).duplicate()
		command["target_handle"] = handle
		command["effective_day"] = _next_day()
		command["sequence"] = sequence
		commands.append(command)
	return bool(country.submit(commands).get("ok", false))


func _run() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		print("[SKIP] DCWorldExt unavailable")
		return
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	var tech_ids: PackedStringArray = compiled.get("technology_ids", PackedStringArray())
	var kingdom_idx := tech_ids.find("tech.kingdom_administration")
	_expect("kingdom tech resolves", kingdom_idx >= 0)
	if kingdom_idx < 0:
		return

	var map := _make_map()
	_ext = ClassDB.instantiate("DCWorldExt")
	_expect("map binds to native world", bool(_ext.bind_map_data(map)))
	_register_environment(_ext)

	var country = CountryFacadeScript.new()
	var modifiers = ModifierFacadeScript.new()
	modifiers.configure(_ext, CELLS)
	var conf: Dictionary = country.configure(_ext, CELLS, 5510,
		load("res://data/country/default_country.tres"), compiled, null,
		modifiers.compiled_catalog())
	_expect("country facade configures", bool(conf.get("ok", false)))
	var water := PackedByteArray()
	water.resize(CELLS)
	var boot: Dictionary = country.bootstrap(water, {
		"country_ids": PackedStringArray(["country.worker_assign"]),
		"country_names": PackedStringArray(["WorkerAssign"]),
		"country_cash": PackedInt64Array([5 * CHANGE_COST]),
		"territory_offsets": PackedInt32Array([0, 9]),
		"territory_cells": PackedInt32Array([0, 1, 2, 3, 4, 5, 6, 7, 9]),
		"capital_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, 1]),
		"technology_indices": PackedInt32Array([kingdom_idx]),
	})
	_expect("country bootstrap accepted", bool(boot.get("ok", false)))
	var handle := int(country.cell_summary(0).get("country_handle", 0))
	_expect("country bootstraps", handle != 0)
	var landforms := PackedByteArray()
	landforms.resize(CELLS)
	landforms.fill(4)
	var vegs := PackedByteArray()
	vegs.resize(CELLS)
	vegs.fill(6)
	var zeros := PackedByteArray()
	zeros.resize(CELLS)
	_expect("district topology captured", bool(country.capture_district_topology(
		_line_neighbors(), landforms, vegs, zeros, zeros).get("ok", false)))
	_ext.run_country_slice({"day_index": 0})
	var cap_did := _did(0)
	_expect("capital district exists", cap_did > 0)

	_ext.capture_country_pod_catalog()
	_ext.capture_country_runtime_snapshot()
	_publish_day_input(1)
	_ext.configure_runtime_graph({"enabled": true, "day": 0})
	var started: Dictionary = _ext.start_runtime_worker({
		"simulation_thread_mode": "ACTIVE",
		"graph_coverage_complete": true,
		"authoritative_domain_mask": 0x004,
		"day": 0,
		"speed_days_per_second": 1000.0,
		"paused": false,
	})
	_expect("Country-only ACTIVE worker starts", bool(started.get("ok", false)))
	if not bool(started.get("ok", false)):
		return
	var granted := false
	for _attempt in range(200):
		if (int(_ext.get_runtime_thread_report().get("authoritative_domain_mask", 0)) & 0x004) != 0:
			granted = true
			break
		OS.delay_msec(2)
	_expect("Country worker grant is observed", granted)
	if not granted:
		_ext.request_runtime_stop()
		return
	_ext.set_runtime_clock(true, 1000.0)
	_pump(16)

	_exercise(country, handle, cap_did)
	_ext.request_runtime_stop()
	_run_era_advance_limit_test(compiled, kingdom_idx)


func _run_era_advance_limit_test(compiled: Dictionary, kingdom_idx: int) -> void:
	# Regression: a country bootstrapped in Era 0 (district limit 1) must have
	# its worker-side district limit/radius updated when an era milestone tech
	# activates at runtime, rather than staying frozen at the boot-time limit.
	var map := _make_map()
	_ext = ClassDB.instantiate("DCWorldExt")
	_expect("era test map binds to native world", bool(_ext.bind_map_data(map)))
	_register_environment(_ext)
	var country = CountryFacadeScript.new()
	var modifiers = ModifierFacadeScript.new()
	modifiers.configure(_ext, CELLS)
	var conf: Dictionary = country.configure(_ext, CELLS, 5511,
		load("res://data/country/default_country.tres"), compiled, null,
		modifiers.compiled_catalog())
	_expect("era test country facade configures", bool(conf.get("ok", false)))
	var water := PackedByteArray()
	water.resize(CELLS)
	var boot: Dictionary = country.bootstrap(water, {
		"country_ids": PackedStringArray(["country.era_limit_test"]),
		"country_names": PackedStringArray(["EraLimitTest"]),
		"country_cash": PackedInt64Array([5 * CHANGE_COST]),
		"territory_offsets": PackedInt32Array([0, 9]),
		"territory_cells": PackedInt32Array([0, 1, 2, 3, 4, 5, 6, 7, 9]),
		"capital_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, 0]),
		"technology_indices": PackedInt32Array([]),
	})
	_expect("era test country bootstrap accepted", bool(boot.get("ok", false)))
	var handle := int(country.cell_summary(0).get("country_handle", 0))
	var landforms := PackedByteArray()
	landforms.resize(CELLS)
	landforms.fill(4)
	var vegs := PackedByteArray()
	vegs.resize(CELLS)
	vegs.fill(6)
	var zeros := PackedByteArray()
	zeros.resize(CELLS)
	_expect("era test district topology captured", bool(country.capture_district_topology(
		_line_neighbors(), landforms, vegs, zeros, zeros).get("ok", false)))
	_ext.run_country_slice({"day_index": 0})
	var cap_did := _did(0)
	_expect("era test starts with capital district only", cap_did > 0)

	_ext.capture_country_pod_catalog()
	_ext.capture_country_runtime_snapshot()
	_input_generation = 1
	_publish_day_input(1)
	_ext.configure_runtime_graph({"enabled": true, "day": 0})
	var started: Dictionary = _ext.start_runtime_worker({
		"simulation_thread_mode": "ACTIVE",
		"graph_coverage_complete": true,
		"authoritative_domain_mask": 0x004,
		"day": 0,
		"speed_days_per_second": 1000.0,
		"paused": false,
	})
	_expect("era test worker starts", bool(started.get("ok", false)))
	if not bool(started.get("ok", false)):
		return
	var granted := false
	for _attempt in range(200):
		if (int(_ext.get_runtime_thread_report().get("authoritative_domain_mask", 0)) & 0x004) != 0:
			granted = true
			break
		OS.delay_msec(2)
	_expect("era test worker grant observed", granted)
	if not granted:
		_ext.request_runtime_stop()
		return
	_ext.set_runtime_clock(true, 1000.0)
	_pump(16)

	_expect("era test capital starts with cell 1", _did(1) == cap_did)
	_expect("era test cell 1 release is queued", _submit(country, handle, [{
		"opcode": CountryFacadeScript.Opcode.CLEAR_CELL_DISTRICT_ASSIGNMENT,
		"cell": 1,
	}]))
	var released_before_growth := _pump_until(240, func() -> bool: return _did(1) == -1)
	_expect("era test cell 1 starts independent", released_before_growth)
	_expect("era test cell 2 preemptive independent intent queued", _submit(country, handle, [{
		"opcode": CountryFacadeScript.Opcode.CLEAR_CELL_DISTRICT_ASSIGNMENT,
		"cell": 2,
	}]))
	_pump(40)

	# In Era 0 (limit = 1), adding a second district must be refused.
	_expect("era 0 add queued", _submit(country, handle, [
		{"opcode": CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT, "cell": 4}]))
	_pump(40)
	_expect("era 0 worker refuses second district", _did(4) == -1 or _did(4) == cap_did)

	# Grant era-advancing technology on the live worker, then add district again.
	var cash_before_growth := _cash(handle)
	_expect("era milestone grant queued", _submit(country, handle, [
		{"opcode": CountryFacadeScript.Opcode.GRANT_TECHNOLOGY, "technology": kingdom_idx}]))
	var limit_raised := _pump_until(240, func() -> bool:
		_service_peer_pipeline()
		return int(_ext.get_country_districts_snapshot(handle).get("district_limit", 0)) >= 3 \
			and _did(3) == cap_did
	)
	_expect("era milestone raises worker district_limit and expands coverage", limit_raised)
	_expect("automatic growth claims cell 3", _did(3) == cap_did)
	_expect("automatic growth does not reabsorb the released cell 1", _did(1) == -1)
	_expect("automatic growth respects preemptive independent cell 2", _did(2) == -1)
	_expect("automatic growth stops at the new radius", _did(4) == -1)
	_expect("automatic growth does not charge the treasury", _cash(handle) == cash_before_growth)
	_expect("post-era add queued", _submit(country, handle, [
		{"opcode": CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT, "cell": 4}]))
	var east_made := _pump_until(240, func() -> bool:
		_service_peer_pipeline()
		return _did(4) > 0 and _did(4) != cap_did
	)
	_expect("post-era worker commits second district instead of sticking at boot limit", east_made)
	_ext.request_runtime_stop()


func _service_peer_pipeline() -> void:
	_ext.service_country_worker_peer_adapter(64, true)


func _exercise(country, handle: int, cap_did: int) -> void:
	# East district on cell 4: claims uncovered 4..7 and MUST NOT steal capital cells 0..3.
	_expect("east district is admitted", _submit(country, handle, [
		{"opcode": CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT, "cell": 4}]))
	var east_made := _pump_until(240, func() -> bool: return _did(4) > 0 and _did(4) != cap_did)
	_expect("worker commits the east district", east_made)
	if not east_made:
		return
	var east_did := _did(4)
	_expect("cell 3 stays in capital (not stolen by east)", _did(3) == cap_did)
	_expect("cell 5 absorbed into east", _did(5) == east_did)
	_expect("cell 7 absorbed into east", _did(7) == east_did)
	var before_cash := _cash(handle)

	# Refusals leave the world exactly as it was and never charge.
	_expect("out-of-target-reach pick (cell 5 for capital) is admitted to queue", _submit(country, handle, [{
		"opcode": CountryFacadeScript.Opcode.ASSIGN_CELL_TO_DISTRICT,
		"cell": 5, "technology": cap_did}]))
	_pump(40)
	_expect("out-of-target-reach pick changes nothing", _did(5) == east_did)
	_expect("seat pick is queued", _submit(country, handle, [{
		"opcode": CountryFacadeScript.Opcode.ASSIGN_CELL_TO_DISTRICT,
		"cell": 4, "technology": cap_did}]))
	_pump(40)
	_expect("the seat stays with its district", _did(4) == east_did)
	_expect("out of range pick is queued", _submit(country, handle, [{
		"opcode": CountryFacadeScript.Opcode.ASSIGN_CELL_TO_DISTRICT,
		"cell": 9, "technology": cap_did}]))
	_pump(40)
	_expect("cell beyond neutral land is not governed", _did(9) == -1)
	_expect("treasury unchanged after refusals", _cash(handle) == before_cash)

	# Free non-adjacent assignment within east's reach: cell 1 (cost 48 <= 50 from cell 4) joins east.
	_expect("legal free pick is queued", _submit(country, handle, [{
		"opcode": CountryFacadeScript.Opcode.ASSIGN_CELL_TO_DISTRICT,
		"cell": 1, "technology": east_did}]))
	var assigned := _pump_until(240, func() -> bool: return _did(1) == east_did)
	_expect("worker commits the free assignment", assigned)
	if not assigned:
		return
	_expect("snapshot lists member cell 1 in east", _locked(handle, east_did).has(1))
	_expect("boundary change is free (cash unchanged)", _cash(handle) == before_cash)

	# Release cell 1: becomes independent (-1) for free, and stays -1 across later days.
	_expect("release is queued", _submit(country, handle, [{
		"opcode": CountryFacadeScript.Opcode.CLEAR_CELL_DISTRICT_ASSIGNMENT, "cell": 1}]))
	var released := _pump_until(240, func() -> bool: return _did(1) == -1)
	_expect("worker commits release to independent (-1)", released)
	_expect("release is free (cash unchanged)", _cash(handle) == before_cash)
	_pump(20)
	_expect("released cell remains independent (-1) without snapping back", _did(1) == -1)

	# Seat move 4 -> 6: preserves reachable members (old seat 4, 3, 5, 7) and prunes out-of-reach member 2 to -1.
	_expect("assign cells 2 and 3 to east before move", _submit(country, handle, [
		{"opcode": CountryFacadeScript.Opcode.ASSIGN_CELL_TO_DISTRICT, "cell": 2, "technology": east_did},
		{"opcode": CountryFacadeScript.Opcode.ASSIGN_CELL_TO_DISTRICT, "cell": 3, "technology": east_did},
	]))
	var pre_move := _pump_until(240, func() -> bool: return _did(2) == east_did and _did(3) == east_did)
	_expect("worker commits pre-move east assignments", pre_move)
	_expect("seat move is queued", _submit(country, handle, [{
		"opcode": CountryFacadeScript.Opcode.MOVE_ADMIN_DISTRICT,
		"cell": 6, "technology": east_did}]))
	var moved := _pump_until(240, func() -> bool: return _did(2) == -1)
	_expect("moving seat prunes out-of-reach member 2 to -1 under worker", moved)
	_expect("old seat 4 stays in east after move", _did(4) == east_did)
	_expect("reachable member 3 stays in east after move", _did(3) == east_did)
	_expect("reachable member 5 stays in east after move", _did(5) == east_did)

	# Add a third district behind the neutral gap, then claim that gap. Cell 8 is
	# reachable from both east (seat 6) and the new district (seat 9), so it must
	# join the closer new district without changing the released cell 1.
	_expect("third district seat at cell 9 is admitted", _submit(country, handle, [
		{"opcode": CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT, "cell": 9},
	]))
	var ninth_made := _pump_until(240, func() -> bool: return _did(9) > 0 and _did(9) != east_did)
	_expect("worker commits the third district", ninth_made)
	if not ninth_made:
		return
	var ninth_did := _did(9)
	_expect("future claim target starts without a district", _did(8) == -1)
	_expect("new unowned cell claim is queued", _submit(country, handle, [{
		"opcode": CountryFacadeScript.Opcode.CLAIM_UNOWNED_TERRITORY,
		"cell": 8,
	}]))
	var claimed := _pump_until(240, func() -> bool: return _did(8) == ninth_did)
	_expect("newly claimed cell joins nearest eligible district", claimed and _did(8) != east_did)
	_expect("released cell stays independent after new claim", _did(1) == -1)

	# Preview reads the same published frame.
	var view: Dictionary = country.preview_cell_assignment(handle, cap_did, PackedInt32Array([1]), PackedInt32Array())
	_expect("preview works under worker authority", bool(view.get("ok", false)))
	_expect("preview reports free cost", int(view.get("total_cost", -1)) == 0 and bool(view.get("affordable", false)))
