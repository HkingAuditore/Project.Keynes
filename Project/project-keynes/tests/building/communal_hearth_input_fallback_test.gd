extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryTestHelper = preload("res://tests/country/country_test_helper.gd")

const SEED := 2717
const FILL_STOCK := 100000000
const CANDIDATE_STOCK := 100000000
const FUNDS := 1000000000
const PROTEIN_GOODS := ["meat", "fish", "livestock_products"]

var failures := 0


func _init() -> void:
	_run()
	quit(0 if failures == 0 else 1)


func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		failures += 1


func _run() -> void:
	print("=== communal hearth input fallback test ===")
	var hearth_profile = ResourceLoader.load(
		"res://data/economy/buildings/communal_hearth.tres")
	_expect("communal hearth profile has its player-facing name",
		hearth_profile != null and String(hearth_profile.display_name) == "公共火塘")
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)) or hearth_profile == null:
		return
	var building_ids: PackedStringArray = compiled.building_type_ids
	var hearth_id := building_ids.find("communal_hearth")
	_expect("communal hearth exists in compiled catalog", hearth_id >= 0)
	if hearth_id < 0:
		return

	var inputs := _input_rows(compiled, hearth_id)
	_expect("hearth inputs retain plants, logs, tools, and soft meat",
		inputs.size() == 4
		and _row_equals(inputs.get("gathered_plants", {}), 575, 65536)
		and _row_equals(inputs.get("meat", {}), 287, 32768)
		and _row_equals(inputs.get("logs", {}), 491, 65536)
		and _row_equals(inputs.get("tools", {}), 90, 32768))
	_expect("hearth protein candidate offsets declare one three-way protein slot",
		hearth_profile.input_candidate_offsets == PackedInt32Array([0, 0, 3, 3, 3]))
	var candidate_counts := _candidate_counts(compiled, hearth_id)
	var protein_candidates := _input_candidates(compiled, hearth_id, "meat")
	_expect("compiled protein candidates are equal-efficiency and sorted by stable ID",
		candidate_counts.size() == 4 and int(candidate_counts[1]) == 3
		and protein_candidates == [
			{"id": "fish", "efficiency": 65536},
			{"id": "livestock_products", "efficiency": 65536},
			{"id": "meat", "efficiency": 65536},
		])
	var outputs := _output_quantities(compiled, hearth_id)
	_expect("hearth outputs prepared staples",
		int(outputs.get("prepared_staples", 0)) == 2184)

	var results := {}
	for protein_good in [""] + PROTEIN_GOODS:
		results[protein_good] = _run_scenario(compiled, String(protein_good))
	_expect("all four hearth fixtures bootstrap and commit",
		_fixture_ok(results))
	if not _fixture_ok(results):
		return
	_expect("every hearth scenario conserves population, money, and goods",
		_ledgers_ok(results))

	var baseline: Dictionary = results[""]
	var baseline_output := int(baseline.get("output", 0))
	_expect("hearth still produces prepared staples without any protein input",
		baseline_output > 0
		and int(baseline.get("prepared_stock", 0)) > 0
		and int(baseline.get("protein_stock_after", {}).get("meat", -1)) == 0
		and int(baseline.get("protein_stock_after", {}).get("fish", -1)) == 0
		and int(baseline.get("protein_stock_after", {}).get("livestock_products", -1)) == 0)

	for protein_good in PROTEIN_GOODS:
		var result: Dictionary = results[protein_good]
		var output := int(result.get("output", 0))
		var consumed := int(result.get("local_consumption", {}).get(protein_good, 0))
		var stock_before := int(result.get("protein_stock_before", {}).get(protein_good, 0))
		var stock_after := int(result.get("protein_stock_after", {}).get(protein_good, -1))
		_expect("%s substitute raises output above baseline and yields prepared staples" % protein_good,
			output > baseline_output and consumed > 0 and stock_after < stock_before
			and int(result.get("prepared_stock", 0)) > 0)
		_expect("%s substitute leaves the other two protein shelves empty" % protein_good,
			_other_proteins_empty(result, protein_good))

	_expect("every hearth production cycle reconciles output into sale, retention, and discard",
		_output_conserved(results))
	print("=== communal hearth input fallback %s ===" % (
		"PASS" if failures == 0 else "FAIL"))


func _fixture_ok(results: Dictionary) -> bool:
	for result in results.values():
		if not bool(result.get("configured", false)) \
				or not bool(result.get("bootstrapped", false)) \
				or not bool(result.get("done", false)) \
				or bool(result.get("fatal", false)):
			return false
	return true


func _ledgers_ok(results: Dictionary) -> bool:
	for result in results.values():
		if int(result.get("population_error", 1)) != 0 \
				or int(result.get("money_error", 1)) != 0 \
				or int(result.get("goods_error", 1)) != 0:
			return false
	return true


func _output_conserved(results: Dictionary) -> bool:
	for result in results.values():
		var output := int(result.get("output", -1))
		var retained := int(result.get("retained", 0))
		var sold := int(result.get("sold", 0))
		var discarded := int(result.get("discarded", 0))
		if output < 0 or output != retained + sold + discarded:
			return false
	return true


func _other_proteins_empty(result: Dictionary, selected: String) -> bool:
	var stocks: Dictionary = result.get("protein_stock_after", {})
	for protein_good in PROTEIN_GOODS:
		if protein_good != selected \
				and int(stocks.get(protein_good, -1)) != 0:
			return false
	return true


func _run_scenario(compiled: Dictionary, protein_good: String) -> Dictionary:
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var ext := _new_ext(catalog)
	var result := {
		"configured": false,
		"bootstrapped": false,
		"done": false,
		"fatal": false,
	}
	if not CountryTestHelper.configure_all_technologies(
			ext, catalog, 1, SEED):
		return result
	var profile = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.market_runtime_mode = "ACTIVE"
	profile.trade_runtime_mode = "OFF"
	profile.startup_demand_runtime_mode = "OFF"
	profile.investment_max_growth_share_q16 = 0
	profile.starvation_death_rate_q32 = 0
	profile.family_runtime_mode = "OFF"
	if not bool(ext.configure_economy(catalog, profile, 1, SEED).get("ok", false)):
		return result
	result["configured"] = true

	var goods: PackedStringArray = compiled.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(FILL_STOCK)
	for good_id in PROTEIN_GOODS + ["prepared_staples"]:
		var good_index := goods.find(good_id)
		if good_index >= 0:
			stock[good_index] = 0
	if protein_good != "":
		var target_index := goods.find(protein_good)
		if target_index >= 0:
			stock[target_index] = CANDIDATE_STOCK
	var signatures: PackedStringArray = compiled.signature_keys
	var artisan := signatures.find("artisan|default")
	var merchant := signatures.find("merchant|default")
	var hearth_id := (compiled.building_type_ids as PackedStringArray).find("communal_hearth")
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([artisan, merchant]),
		"population": PackedInt64Array([1, 1]),
		"funds": PackedInt64Array([FUNDS, FUNDS]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([hearth_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan]),
		"building_counts": PackedInt64Array([1]),
	})
	result["bootstrapped"] = bool(boot.get("ok", false))
	if not result.bootstrapped:
		result["reason"] = String(boot.get("reason", ""))
		return result

	var report := _run_day(ext, 0)
	result["done"] = bool(report.get("done", false))
	result["fatal"] = bool(report.get("fatal", false))
	result["population_error"] = int(report.get("population_error", 1))
	result["money_error"] = int(report.get("money_error", 1))
	result["goods_error"] = int(report.get("goods_error", 1))
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	var group := (buildings.group_type_ids as PackedInt32Array).find(hearth_id)
	if group >= 0:
		result["output"] = int((buildings.last_output as PackedInt64Array)[group])
		result["retained"] = int((buildings.last_retained as PackedInt64Array)[group])
		result["sold"] = int((buildings.last_sold as PackedInt64Array)[group])
		result["discarded"] = int((buildings.last_discarded as PackedInt64Array)[group])
	result["prepared_stock"] = _good_value(market, "stock", "prepared_staples")
	result["local_consumption"] = _good_values(market, "local_consumption")
	var protein_before := {}
	var protein_after := {}
	for id in PROTEIN_GOODS:
		var index := goods.find(id)
		protein_before[id] = int(stock[index]) if index >= 0 else -1
		protein_after[id] = _good_value(market, "stock", id)
	result["protein_stock_before"] = protein_before
	result["protein_stock_after"] = protein_after
	return result


func _new_ext(catalog: Dictionary) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	var scalar := PackedFloat32Array([0.5])
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(sid, 0, scalar)
	var zero_u8 := PackedByteArray([0])
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation",
			&"cell_is_water", &"cell_has_river", &"cell_weather_type", &"cell_cover"]:
		var sid: int = ext.register_component(slot_name, 2, 1, false)
		ext.write_u8_range(sid, 0, zero_u8)
	var resource_ids: PackedStringArray = catalog.building_resource_ids
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var extra_slots: PackedStringArray = catalog.building_resource_extra_slots
	for index in resource_ids.size():
		var reserve_sid: int = ext.register_component(
			StringName(reserve_slots[index]), 0, 1, false)
		var extra_sid: int = ext.register_component(
			StringName(extra_slots[index]), 0, 1, false)
		ext.write_f32_range(reserve_sid, 0, PackedFloat32Array([1000.0]))
		ext.write_f32_range(extra_sid, 0, PackedFloat32Array([0.0]))
	return ext


func _run_day(ext: Object, day: int) -> Dictionary:
	var report := {}
	for slice in range(256):
		report = ext.run_economy_slice({
			"day_index": day,
			"tick_index": day * 1000 + slice,
		})
		if bool(report.get("fatal", false)) or bool(report.get("done", false)):
			return report
	return report


func _input_rows(catalog: Dictionary, building: int) -> Dictionary:
	var good_ids: PackedStringArray = catalog.good_ids
	var offsets: PackedInt32Array = catalog.building_input_offsets
	var goods: PackedInt32Array = catalog.building_input_good_ids
	var quantities: PackedInt64Array = catalog.building_input_quantities
	var required: PackedInt32Array = catalog.building_input_required_q16
	var result := {}
	for edge in range(int(offsets[building]), int(offsets[building + 1])):
		result[String(good_ids[int(goods[edge])])] = {
			"quantity": int(quantities[edge]),
			"required_q16": int(required[edge]),
		}
	return result


func _candidate_counts(catalog: Dictionary, building: int) -> PackedInt32Array:
	var offsets: PackedInt32Array = catalog.building_input_offsets
	var candidate_offsets: PackedInt32Array = catalog.building_input_candidate_offsets
	var result := PackedInt32Array()
	for edge in range(int(offsets[building]), int(offsets[building + 1])):
		result.append(
			int(candidate_offsets[edge + 1]) - int(candidate_offsets[edge]))
	return result


func _input_candidates(catalog: Dictionary, building: int,
		input_good: String) -> Array[Dictionary]:
	var good_ids: PackedStringArray = catalog.good_ids
	var offsets: PackedInt32Array = catalog.building_input_offsets
	var input_goods: PackedInt32Array = catalog.building_input_good_ids
	var candidate_offsets: PackedInt32Array = catalog.building_input_candidate_offsets
	var candidate_goods: PackedInt32Array = catalog.building_input_candidate_good_ids
	var efficiencies: PackedInt32Array = catalog.building_input_candidate_efficiency_q16
	var result: Array[Dictionary] = []
	for edge in range(int(offsets[building]), int(offsets[building + 1])):
		if String(good_ids[int(input_goods[edge])]) != input_good:
			continue
		for candidate in range(
				int(candidate_offsets[edge]), int(candidate_offsets[edge + 1])):
			result.append({
				"id": String(good_ids[int(candidate_goods[candidate])]),
				"efficiency": int(efficiencies[candidate]),
			})
		break
	return result


func _output_quantities(catalog: Dictionary, building: int) -> Dictionary:
	var good_ids: PackedStringArray = catalog.good_ids
	var offsets: PackedInt32Array = catalog.building_output_offsets
	var goods: PackedInt32Array = catalog.building_output_good_ids
	var quantities: PackedInt64Array = catalog.building_output_quantities
	var result := {}
	for edge in range(int(offsets[building]), int(offsets[building + 1])):
		result[String(good_ids[int(goods[edge])])] = int(quantities[edge])
	return result


func _row_equals(row: Dictionary, quantity: int, required_q16: int) -> bool:
	return int(row.get("quantity", 0)) == quantity \
		and int(row.get("required_q16", 0)) == required_q16


func _good_value(snapshot: Dictionary, column: String, good_id: String) -> int:
	var index := (snapshot.good_ids as PackedStringArray).find(good_id)
	if index < 0 or not snapshot.has(column):
		return -1
	var values: PackedInt64Array = snapshot[column]
	return int(values[index]) if index < values.size() else -1


func _good_values(snapshot: Dictionary, column: String) -> Dictionary:
	var result := {}
	var good_ids: PackedStringArray = snapshot.good_ids
	var values: PackedInt64Array = snapshot[column]
	for index in range(mini(good_ids.size(), values.size())):
		result[String(good_ids[index])] = int(values[index])
	return result
