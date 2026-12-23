extends SceneTree

## Regression test for two trade-signal fixes:
## 1. Regional shared markets with non-zero anchor (market_id != anchor_cell) must
##    resolve market_signal_index / trade_flow_index via market member cells and
##    anchor_cell instead of indexing cell-space arrays with market_id.
## 2. Deflationary glut export floor relaxation: when a market has no shortage,
##    no relief pressure, and price < cost_anchor_price, trade_export_floor
##    smoothly relaxes from target_inventory_days * fraction down toward
##    max(realized * trade_export_floor_days, protected_reserve), allowing
##    excess inventory to clear via trade; when price >= cost_anchor_price,
##    the normal buffer remains intact.

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	print("trade market signal & glut export regression: %d checks, %d failures" % [
		_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1


func _run() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		print("[SKIP] DCWorldExt unavailable")
		return
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")

	_test_nonzero_anchor_shared_market_signal_isolation(compiled, catalog)
	_test_deflationary_glut_relaxes_export_floor_and_dispatches(compiled, catalog)


func _test_nonzero_anchor_shared_market_signal_isolation(
		compiled: Dictionary, catalog: Dictionary) -> void:
	# 6-cell line: country owns {0, 4, 5} with capital at cell 4 (covers {4, 5};
	# cell 0 is beyond district radius -> separate local market).
	# District market 0 has anchor=4, members={4, 5}, while cell 0 has an active
	# iron_tool_workshop creating wrought_iron business_demand_ema (pure industrial
	# input with zero household demand on cell 4/5).
	# Previously trade_local_stock_target(market=0) read market_signal_index(0, good)
	# and pulled cell 0's business_demand_ema into cell 4/5's import target.
	var n := 6
	var ext := _setup_two_country_line_world(compiled, catalog, n, 7701, [4, 5], 4, [0], 0)
	var goods: PackedStringArray = compiled.good_ids
	var wrought_iron := goods.find("wrought_iron")
	var staples := goods.find("prepared_staples")
	var signatures: PackedStringArray = compiled.signature_keys
	var merchant := signatures.find("merchant|default")
	var artisan := signatures.find("artisan|default")
	var worker := signatures.find("unemployed|default")
	var btypes: PackedStringArray = compiled.building_type_ids
	var workshop := btypes.find("iron_tool_workshop")
	_expect("iron_tool_workshop and wrought_iron exist",
		workshop >= 0 and wrought_iron >= 0 and staples >= 0)

	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(0)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int(
				(compiled.good_default_price as PackedInt32Array)[g])
	for g in range(goods.size()):
		stock[0 * goods.size() + g] = 50000000
	stock[4 * goods.size() + staples] = 20000000

	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 4, 5]),
		"signature_ids": PackedInt32Array([merchant, artisan, worker, merchant, merchant]),
		"population": PackedInt64Array([50, 20, 60, 40, 40]),
		"funds": PackedInt64Array([500000000, 100000000, 100000000, 10000, 10000]),
	}, {"stock": stock, "price": prices})
	_expect("nonzero-anchor isolation fixture bootstraps", bool(boot.get("ok", false)))

	var pop0: Dictionary = ext.get_population_cell_snapshot(0)
	var artisan_row := (pop0.signature_ids as PackedInt32Array).find(artisan)
	var owner_handle := int((pop0.handles as PackedInt64Array)[artisan_row]) if artisan_row >= 0 else 0
	var build_ok := bool(ext.submit_economy_commands({
		"opcodes": PackedInt32Array([10]),
		"effective_days": PackedInt64Array([0]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([owner_handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([workshop]),
		"i64_0": PackedInt64Array([10]),
		"i64_1": PackedInt64Array([0]),
	}).get("ok", false))
	_expect("cell 0 iron_tool_workshop build command accepted", owner_handle != 0 and build_ok)

	var last_report: Dictionary = {}
	for day in range(8):
		last_report = _advance_day(ext, day)
	_expect("isolation fixture commits conserved",
		bool(last_report.get("done", false)) and not bool(last_report.get("fatal", false)) and
		int(last_report.get("goods_error", 1)) == 0 and
		int(last_report.get("money_error", 1)) == 0)

	var snap0: Dictionary = ext.get_market_cell_snapshot(0)
	var snap4: Dictionary = ext.get_market_cell_snapshot(4)
	var bdem0 := int((snap0.business_demand_ema as PackedInt64Array)[wrought_iron])
	var bdem4 := int((snap4.business_demand_ema as PackedInt64Array)[wrought_iron])
	var fill0 := int((snap0.trade_import_fill_target as PackedInt64Array)[wrought_iron])
	var fill4 := int((snap4.trade_import_fill_target as PackedInt64Array)[wrought_iron])
	_expect("cell 0 builds positive wrought_iron business demand", bdem0 > 0 and fill0 > 0)
	_expect("cell 4/5 shared market (market_id=0, anchor=4) is not polluted by cell 0 demand",
		bdem4 == 0 and fill4 == 0)


func _test_deflationary_glut_relaxes_export_floor_and_dispatches(
		compiled: Dictionary, catalog: Dictionary) -> void:
	var glut_result := _run_export_floor_case(compiled, catalog, true, 7702)
	var normal_result := _run_export_floor_case(compiled, catalog, false, 7703)

	_expect("glut case establishes positive cost_anchor_price on cell 0",
		int(glut_result.get("cost_anchor", 0)) > 0)
	_expect("glut case keeps price below cost_anchor with zero shortage",
		int(glut_result.get("price", 0)) < int(glut_result.get("cost_anchor", 0)) and
		int(glut_result.get("shortage_q16", 1)) == 0)
	_expect("glut case relaxes trade_export_safety_stock below current stock",
		int(glut_result.get("export_floor", 0)) < int(glut_result.get("stock", 0)))
	_expect("glut case dispatches prepared_staples trade order to deficient cell 1",
		int(glut_result.get("orders_total", 0)) > 0)
	_expect("glut case preserves exact goods and money conservation",
		int(glut_result.get("goods_error", 1)) == 0 and
		int(glut_result.get("money_error", 1)) == 0)
	_expect("normal-price control retains higher export buffer days than glut case",
		int(normal_result.get("export_floor", 0)) * maxi(1, int(glut_result.get("realized", 1))) >
		int(glut_result.get("export_floor", 0)) * maxi(1, int(normal_result.get("realized", 1))))


func _run_export_floor_case(
		compiled: Dictionary, catalog: Dictionary,
		deflationary_glut: bool, seed: int) -> Dictionary:
	var n := 2
	var ext := _setup_line_world(compiled, catalog, n, seed, [0, 1], [0], false)
	var goods: PackedStringArray = compiled.good_ids
	var grain := goods.find("grain")
	var staples := goods.find("prepared_staples")
	var signatures: PackedStringArray = compiled.signature_keys
	var merchant := signatures.find("merchant|default")
	var artisan := signatures.find("artisan|default")
	var worker := signatures.find("unemployed|default")
	var btypes: PackedStringArray = compiled.building_type_ids
	var kitchen := btypes.find("staple_kitchen")

	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(0)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int(
				(compiled.good_default_price as PackedInt32Array)[g])
	# Cell 0: full input stocks for staple_kitchen + ~15 days of prepared_staples
	# (above 5-day hard floor, well below 45-day normal export buffer).
	for g in range(goods.size()):
		stock[0 * goods.size() + g] = 40000000
	stock[0 * goods.size() + staples] = 2500000
	var default_staples_price := int(
		(compiled.good_default_price as PackedInt32Array)[staples])
	if deflationary_glut:
		prices[0 * goods.size() + staples] = maxi(1, default_staples_price / 10)
	else:
		prices[0 * goods.size() + staples] = default_staples_price * 4
	prices[1 * goods.size() + staples] = default_staples_price * 6

	ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 1]),
		"signature_ids": PackedInt32Array([merchant, artisan, worker, merchant]),
		"population": PackedInt64Array([100, 20, 80, 200]),
		"funds": PackedInt64Array([500000000, 100000000, 100000000, 800000000]),
	}, {"stock": stock, "price": prices})

	var pop0: Dictionary = ext.get_population_cell_snapshot(0)
	var artisan_row := (pop0.signature_ids as PackedInt32Array).find(artisan)
	var owner_handle := int((pop0.handles as PackedInt64Array)[artisan_row]) if artisan_row >= 0 else 0
	ext.submit_economy_commands({
		"opcodes": PackedInt32Array([10]),
		"effective_days": PackedInt64Array([0]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([owner_handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([kitchen]),
		"i64_0": PackedInt64Array([4]),
		"i64_1": PackedInt64Array([0]),
	})

	var last_report: Dictionary = {}
	var orders_total := 0
	for day in range(14):
		last_report = _advance_day(ext, day)
		var snap1: Dictionary = ext.get_market_cell_snapshot(1)
		var orders: Dictionary = ext.get_trade_orders_for_cell(0, 0, 64, staples)
		var imported_ema := int((snap1.trade_import_ema as PackedInt64Array)[staples])
		orders_total = maxi(orders_total, maxi(int(orders.get("total", 0)), imported_ema))

	var snap0: Dictionary = ext.get_market_cell_snapshot(0)
	return {
		"stock": int((snap0.stock as PackedInt64Array)[staples]),
		"price": int((snap0.price as PackedInt32Array)[staples]),
		"cost_anchor": int((snap0.cost_anchor_price as PackedInt32Array)[staples]),
		"shortage_q16": int((snap0.shortage_q16 as PackedInt32Array)[staples]),
		"export_floor": int((snap0.trade_export_safety_stock as PackedInt64Array)[staples]),
		"realized": int((snap0.realized_withdrawal_ema as PackedInt64Array)[staples]),
		"orders_total": orders_total,
		"goods_error": int(last_report.get("goods_error", 1)),
		"money_error": int(last_report.get("money_error", 1)),
	}


func _setup_two_country_line_world(
		compiled: Dictionary, catalog: Dictionary, n: int, seed: int,
		alpha_cells: Array, alpha_cap: int,
		beta_cells: Array, beta_cap: int) -> Object:
	var ext := _new_ext(catalog, n)
	var tech_ids: PackedStringArray = catalog.get("technology_ids", PackedStringArray())
	ext.configure_country(
		catalog, {"country_runtime_mode": "ACTIVE", "starting_technology_ids": tech_ids},
		n, seed)
	var water := PackedByteArray()
	var landforms := PackedByteArray()
	var vegs := PackedByteArray()
	var rivers := PackedByteArray()
	var canals := PackedByteArray()
	water.resize(n)
	landforms.resize(n)
	vegs.resize(n)
	rivers.resize(n)
	canals.resize(n)
	for i in range(n):
		water[i] = 0
		landforms[i] = 4
		vegs[i] = 6
		rivers[i] = 0
		canals[i] = 0
	var terr_cells := PackedInt32Array()
	for c in alpha_cells:
		terr_cells.append(int(c))
	var alpha_end := terr_cells.size()
	for c in beta_cells:
		terr_cells.append(int(c))
	var packet := {
		"country_ids": PackedStringArray(["country.alpha", "country.beta"]),
		"country_names": PackedStringArray(["Alpha", "Beta"]),
		"country_cash": PackedInt64Array([0, 0]),
		"territory_offsets": PackedInt32Array([0, alpha_end, terr_cells.size()]),
		"territory_cells": terr_cells,
		"capital_cells": PackedInt32Array([alpha_cap, beta_cap]),
	}
	ext.bootstrap_country(packet, water)
	ext.capture_country_district_topology(_line_neighbors(n), landforms, vegs, rivers, canals)
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_scope = WorldDifficulty.MarketScope.ADMIN_DISTRICT
	profile.market_cycle_days = 2
	profile.market_runtime_mode = "ACTIVE"
	profile.building_runtime_mode = "ACTIVE"
	profile.trade_runtime_mode = "ACTIVE"
	profile.economy_cadence_force_market_days = 1
	profile.economy_cadence_force_slow_days = 2
	profile.economy_cadence_force_investment_days = 9999
	profile.investment_review_days = 9999
	profile.trade_signal_pairs_per_slice = 1048576
	profile.trade_route_searches_per_slice = 64
	profile.trade_max_route_expansions = 1024
	profile.trade_capacity_per_merchant_q16 = 67108864
	profile.trade_min_margin_q16 = 0
	ext.configure_economy(catalog, profile, n, seed)
	_capture_line_trade_topology(ext, n)
	return ext


func _setup_line_world(
		compiled: Dictionary, catalog: Dictionary, n: int, seed: int,
		territory: Array, capitals: Array, with_district_topo: bool = true) -> Object:
	var ext := _new_ext(catalog, n)
	var tech_ids: PackedStringArray = catalog.get("technology_ids", PackedStringArray())
	ext.configure_country(
		catalog, {"country_runtime_mode": "ACTIVE", "starting_technology_ids": tech_ids},
		n, seed)
	var water := PackedByteArray()
	var landforms := PackedByteArray()
	var vegs := PackedByteArray()
	var rivers := PackedByteArray()
	var canals := PackedByteArray()
	water.resize(n)
	landforms.resize(n)
	vegs.resize(n)
	rivers.resize(n)
	canals.resize(n)
	for i in range(n):
		water[i] = 0
		landforms[i] = 4
		vegs[i] = 6
		rivers[i] = 0
		canals[i] = 0
	var terr_cells := PackedInt32Array()
	for c in territory:
		terr_cells.append(int(c))
	var cap_cells := PackedInt32Array()
	for c in capitals:
		cap_cells.append(int(c))
	var packet := {
		"country_ids": PackedStringArray(["country.alpha"]),
		"country_names": PackedStringArray(["Alpha"]),
		"country_cash": PackedInt64Array([500000000]),
		"territory_offsets": PackedInt32Array([0, terr_cells.size()]),
		"territory_cells": terr_cells,
		"capital_cells": cap_cells,
	}
	ext.bootstrap_country(packet, water)
	if with_district_topo:
		ext.capture_country_district_topology(_line_neighbors(n), landforms, vegs, rivers, canals)
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_scope = WorldDifficulty.MarketScope.ADMIN_DISTRICT
	profile.market_cycle_days = 2
	profile.market_runtime_mode = "ACTIVE"
	profile.building_runtime_mode = "ACTIVE"
	profile.trade_runtime_mode = "ACTIVE"
	profile.economy_cadence_force_market_days = 1
	profile.economy_cadence_force_slow_days = 2
	profile.economy_cadence_force_investment_days = 9999
	profile.investment_review_days = 9999
	profile.trade_signal_pairs_per_slice = 1048576
	profile.trade_route_searches_per_slice = 64
	profile.trade_max_route_expansions = 1024
	profile.trade_capacity_per_merchant_q16 = 67108864
	profile.trade_min_margin_q16 = 0
	ext.configure_economy(catalog, profile, n, seed)
	_capture_line_trade_topology(ext, n)
	return ext


func _new_ext(catalog: Dictionary, cells: int) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(cells)
	var scalar := PackedFloat32Array()
	scalar.resize(cells)
	scalar.fill(0.5)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(sid, 0, scalar)
	var terrain := PackedByteArray()
	terrain.resize(cells)
	terrain.fill(2)
	var zero_bytes := PackedByteArray()
	zero_bytes.resize(cells)
	zero_bytes.fill(0)
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation",
			&"cell_is_water", &"cell_has_river", &"cell_weather_type", &"cell_cover"]:
		var sid: int = ext.register_component(slot_name, 2, 1, false)
		ext.write_u8_range(sid, 0, terrain if slot_name == &"cell_terrain" else zero_bytes)
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var extra_slots: PackedStringArray = catalog.building_resource_extra_slots
	var zeros := PackedFloat32Array()
	zeros.resize(cells)
	zeros.fill(0.0)
	for i in range(reserve_slots.size()):
		var reserve_sid: int = ext.register_component(StringName(reserve_slots[i]), 0, 1, false)
		var extra_sid: int = ext.register_component(StringName(extra_slots[i]), 0, 1, false)
		ext.write_f32_range(reserve_sid, 0, zeros)
		ext.write_f32_range(extra_sid, 0, zeros)
	return ext


func _line_neighbors(n: int) -> PackedInt32Array:
	var neighbors := PackedInt32Array()
	neighbors.resize(n * 6)
	neighbors.fill(-1)
	for i in range(n - 1):
		neighbors[i * 6 + 0] = i + 1
		neighbors[(i + 1) * 6 + 3] = i
	return neighbors


func _capture_line_trade_topology(ext: Object, n: int) -> void:
	var neighbors := _line_neighbors(n)
	var terrain := PackedByteArray()
	terrain.resize(n)
	terrain.fill(2)
	var passable := PackedByteArray()
	var costs := PackedInt32Array()
	passable.resize(256)
	costs.resize(256)
	passable[2] = 1
	costs[2] = 10
	ext.capture_economy_trade_topology(neighbors, terrain, passable, costs, 1)


func _advance_day(ext: Object, day: int) -> Dictionary:
	var report: Dictionary = ext.run_economy_slice({"day_index": day})
	for continuation in range(64):
		if bool(report.get("done", false)):
			break
		report = ext.run_economy_slice({"day_index": day, "tick_index": continuation + 1})
	return report
