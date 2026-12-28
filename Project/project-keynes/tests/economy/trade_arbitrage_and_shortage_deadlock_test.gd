extends SceneTree

## Regression test for two domestic trade fixes:
## 1. Price-spread arbitrage: a market with real local demand and an elevated
##    price (>= 1.25x default price) can import cheaper goods even when its
##    stock exceeds the normal 7.5-day deficit target (e.g. chipped_stone_tools).
##    Control cases verify normal-price well-stocked markets and zero-demand
##    high-price markets are refused.
## 2. High-price non-survival shortage deadlock: a non-survival good (e.g. salt)
##    with active shortage and extreme price that crushes demand_ema still gets
##    a shortage-scaled import target so profitable imports can clear the spike.

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	print("trade arbitrage & shortage deadlock regression: %d checks, %d failures" % [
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

	_test_price_spread_arbitrage_imports_above_normal_stock_horizon(compiled, catalog)
	_test_high_price_non_survival_shortage_breaks_deadlock(compiled, catalog)
	_test_latent_soft_input_high_price_arbitrage(compiled, catalog)
	_test_unused_good_high_price_refuses_arbitrage(compiled, catalog)


func _test_price_spread_arbitrage_imports_above_normal_stock_horizon(
		compiled: Dictionary, catalog: Dictionary) -> void:
	var goods: PackedStringArray = compiled.good_ids
	var tools := goods.find("chipped_stone_tools")
	_expect("chipped_stone_tools exists in catalog", tools >= 0)
	if tools < 0:
		return

	var high_spread := _run_arbitrage_case(compiled, catalog, tools, 20.0, 7801)
	var normal_price := _run_arbitrage_case(compiled, catalog, tools, 1.0, 7802)

	_expect("arbitrage case starts well above normal 7.5d deficit target",
		int(high_spread.get("initial_stock", 0)) > int(high_spread.get("fill_target", 0)) and
		int(high_spread.get("demand_ema", 0)) > 0)
	_expect("arbitrage case dispatches chipped_stone_tools despite stock > deficit target",
		int(high_spread.get("orders_total", 0)) > 0)
	_expect("arbitrage case preserves exact goods and money conservation",
		int(high_spread.get("goods_error", 1)) == 0 and
		int(high_spread.get("money_error", 1)) == 0)
	_expect("normal-price well-stocked control refuses arbitrage import",
		int(normal_price.get("orders_total", 0)) == 0)


func _run_arbitrage_case(
		compiled: Dictionary, catalog: Dictionary,
		good_idx: int, dest_price_mult: float, seed: int) -> Dictionary:
	var n := 2
	var ext := _setup_line_world(compiled, catalog, n, seed)
	var goods: PackedStringArray = compiled.good_ids
	var signatures: PackedStringArray = compiled.signature_keys
	var merchant := signatures.find("merchant|default")
	var artisan := signatures.find("artisan|default")
	var worker := signatures.find("unemployed|default")
	var btypes: PackedStringArray = compiled.building_type_ids
	var workshop := btypes.find("fur_sewing_shed")
	if workshop < 0:
		workshop = btypes.find("raw_hide_scraper")

	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(0)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	var default_prices: PackedInt32Array = compiled.good_default_price
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int(default_prices[g])
	# Keep both cells fed with basic food & clothing (no substitute tools in cell 1).
	var staples := goods.find("prepared_staples")
	var clothing := goods.find("clothing")
	for c in range(n):
		if staples >= 0:
			stock[c * goods.size() + staples] = 5000000
		if clothing >= 0:
			stock[c * goods.size() + clothing] = 5000000
	# Cell 0: abundant cheap chipped_stone_tools.
	stock[0 * goods.size() + good_idx] = 2000000
	prices[0 * goods.size() + good_idx] = maxi(1, int(default_prices[good_idx]) / 8)
	# Cell 1: ~200 units of stock (~30+ days of consumption, so normal-price stays
	# above its 11.25-day deficit target across the full 14-day window while the
	# elevated-price case opens arbitrage room above 200 units).
	var cell1_initial_stock := 200000
	stock[1 * goods.size() + good_idx] = cell1_initial_stock
	prices[1 * goods.size() + good_idx] = maxi(
		1, int(round(float(default_prices[good_idx]) * dest_price_mult)))

	ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 1, 1, 1]),
		"signature_ids": PackedInt32Array([merchant, merchant, artisan, worker]),
		"population": PackedInt64Array([100, 100, 20, 60]),
		"funds": PackedInt64Array([500000000, 500000000, 100000000, 100000000]),
	}, {"stock": stock, "price": prices})

	if workshop >= 0:
		var pop1: Dictionary = ext.get_population_cell_snapshot(1)
		var artisan_row := (pop1.signature_ids as PackedInt32Array).find(artisan)
		var owner_handle := int((pop1.handles as PackedInt64Array)[artisan_row]) if artisan_row >= 0 else 0
		if owner_handle != 0:
			ext.submit_economy_commands({
				"opcodes": PackedInt32Array([10]),
				"effective_days": PackedInt64Array([0]),
				"sequences": PackedInt64Array([1]),
				"target_handles": PackedInt64Array([owner_handle]),
				"i32_0": PackedInt32Array([1]),
				"i32_1": PackedInt32Array([workshop]),
				"i64_0": PackedInt64Array([4]),
				"i64_1": PackedInt64Array([0]),
			})

	var last_report: Dictionary = {}
	var orders_total := 0
	var fill_target := 0
	var demand_ema := 0
	for day in range(14):
		last_report = _advance_day(ext, day)
		var snap1: Dictionary = ext.get_market_cell_snapshot(1)
		if day == 2:
			fill_target = int((snap1.trade_import_fill_target as PackedInt64Array)[good_idx])
			demand_ema = int((snap1.demand_ema as PackedInt64Array)[good_idx])
		var orders: Dictionary = ext.get_trade_orders_for_cell(0, 0, 64, good_idx)
		var imported_ema := int((snap1.trade_import_ema as PackedInt64Array)[good_idx])
		orders_total = maxi(orders_total, maxi(int(orders.get("total", 0)), imported_ema))

	return {
		"initial_stock": cell1_initial_stock,
		"fill_target": fill_target,
		"demand_ema": demand_ema,
		"orders_total": orders_total,
		"goods_error": int(last_report.get("goods_error", 1)),
		"money_error": int(last_report.get("money_error", 1)),
	}


func _test_high_price_non_survival_shortage_breaks_deadlock(
		compiled: Dictionary, catalog: Dictionary) -> void:
	var n := 2
	var ext := _setup_line_world(compiled, catalog, n, 7803)
	var goods: PackedStringArray = compiled.good_ids
	var salt := goods.find("salt")
	_expect("salt exists in catalog", salt >= 0)
	if salt < 0:
		return
	var signatures: PackedStringArray = compiled.signature_keys
	var merchant := signatures.find("merchant|default")
	var worker := signatures.find("unemployed|default")

	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(0)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	var default_prices: PackedInt32Array = compiled.good_default_price
	var staples := goods.find("prepared_staples")
	var clothing := goods.find("clothing")
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int(default_prices[g])
		if staples >= 0:
			stock[c * goods.size() + staples] = 5000000
		if clothing >= 0:
			stock[c * goods.size() + clothing] = 5000000
	# Cell 0: abundant cheap salt (enough to remain in surplus after local consumption).
	stock[0 * goods.size() + salt] = 50000000
	prices[0 * goods.size() + salt] = maxi(1, int(default_prices[salt]) / 10)
	# Cell 1: zero salt stock at extreme price (30x default) -> shortage deadlock.
	stock[1 * goods.size() + salt] = 0
	prices[1 * goods.size() + salt] = int(default_prices[salt]) * 30

	ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 1, 1]),
		"signature_ids": PackedInt32Array([merchant, merchant, worker]),
		"population": PackedInt64Array([100, 100, 400]),
		"funds": PackedInt64Array([500000000, 500000000, 200000000]),
	}, {"stock": stock, "price": prices})

	var last_report: Dictionary = {}
	var orders_total := 0
	var max_fill_target := 0
	var max_cell1_salt_stock := 0
	for day in range(14):
		last_report = _advance_day(ext, day)
		var snap1: Dictionary = ext.get_market_cell_snapshot(1)
		max_fill_target = maxi(max_fill_target,
			int((snap1.trade_import_fill_target as PackedInt64Array)[salt]))
		max_cell1_salt_stock = maxi(max_cell1_salt_stock,
			int((snap1.stock as PackedInt64Array)[salt]))
		var orders: Dictionary = ext.get_trade_orders_for_cell(0, 0, 64, salt)
		var imported_ema := int((snap1.trade_import_ema as PackedInt64Array)[salt])
		orders_total = maxi(orders_total, maxi(int(orders.get("total", 0)), imported_ema))

	_expect("salt shortage scales with destination population (500 pop -> >= 300 units target)",
		max_fill_target >= 300000)
	_expect("salt dispatches from cheap surplus cell 0 to high-price starved cell 1",
		orders_total > 0)
	_expect("cell 1 receives salt inventory from trade",
		max_cell1_salt_stock > 0)
	_expect("salt deadlock fix preserves exact goods and money conservation",
		int(last_report.get("goods_error", 1)) == 0 and
		int(last_report.get("money_error", 1)) == 0)


func _test_latent_soft_input_high_price_arbitrage(
		compiled: Dictionary, catalog: Dictionary) -> void:
	var goods: PackedStringArray = compiled.good_ids
	var tools := goods.find("chipped_stone_tools")
	var building_ids: PackedStringArray = compiled.building_type_ids
	var hunting_camp := building_ids.find("stone_age_hunting_camp")
	_expect("latent-soft-input fixture has tools and a hunting camp",
		tools >= 0 and hunting_camp >= 0)
	if tools < 0 or hunting_camp < 0:
		return

	var n := 2
	var ext := _setup_line_world(compiled, catalog, n, 7805)
	var signatures: PackedStringArray = catalog.signature_keys
	var merchant := signatures.find("merchant|default")
	var forager := signatures.find("forager|default")
	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(0)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	var default_prices: PackedInt32Array = compiled.good_default_price
	var staples := goods.find("prepared_staples")
	var clothing := goods.find("clothing")
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int(default_prices[g])
		if staples >= 0:
			stock[c * goods.size() + staples] = 5000000
		if clothing >= 0:
			stock[c * goods.size() + clothing] = 5000000
	stock[0 * goods.size() + tools] = 2000000
	prices[0 * goods.size() + tools] = maxi(1, int(default_prices[tools]) / 8)
	# Give the destination a cheaper stocked substitute so startup selection
	# prefers it over the high-priced stone-tool candidate. The latter must
	# still be discovered as a valid soft-input candidate for arbitrage.
	var substitute_tools := goods.find("copper_tools")
	if substitute_tools >= 0:
		stock[1 * goods.size() + substitute_tools] = 512
		prices[1 * goods.size() + substitute_tools] = maxi(
			1, int(default_prices[substitute_tools]) / 8)
	# Zero stock, no household/business/realized demand, but a productive
	# installed consumer with a soft-tool recipe at a prohibitive local price.
	stock[1 * goods.size() + tools] = 0
	prices[1 * goods.size() + tools] = int(default_prices[tools]) * 40

	var resource_ids: PackedStringArray = catalog.building_resource_ids
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var wild_game := resource_ids.find("wild_game")
	if wild_game >= 0 and wild_game < reserve_slots.size():
		ext.write_f32_range(
			ext.component_id(StringName(reserve_slots[wild_game])),
			1, PackedFloat32Array([1000000000.0]))

	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 1, 1]),
		"signature_ids": PackedInt32Array([merchant, merchant, forager]),
		"population": PackedInt64Array([100, 100, 20]),
		"funds": PackedInt64Array([500000000, 500000000, 100000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([1]),
		"building_type_ids": PackedInt32Array([hunting_camp]),
		"building_owner_signature_ids": PackedInt32Array([forager]),
		"building_counts": PackedInt64Array([4]),
	})
	_expect("latent-soft-input fixture bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		return

	var last_report: Dictionary = {}
	var orders_total := 0
	var saw_zero_real_demand := false
	var max_target_stock := 0
	for day in range(20):
		last_report = _advance_day(ext, day)
		var snap1: Dictionary = ext.get_market_cell_snapshot(1)
		var demand := int((snap1.demand_ema as PackedInt64Array)[tools])
		var business := int((snap1.business_demand_ema as PackedInt64Array)[tools])
		var realized := int((snap1.realized_withdrawal_ema as PackedInt64Array)[tools])
		if demand == 0 and business == 0 and realized == 0:
			saw_zero_real_demand = true
		max_target_stock = maxi(max_target_stock,
			int((snap1.stock as PackedInt64Array)[tools]))
		var orders: Dictionary = ext.get_trade_orders_for_cell(0, 0, 64, tools)
		var imported_ema := int((snap1.trade_import_ema as PackedInt64Array)[tools])
		orders_total = maxi(orders_total,
			maxi(int(orders.get("total", 0)), imported_ema))

	_expect("latent tools arbitrage starts with zero real demand",
		saw_zero_real_demand)
	_expect("installed soft-input use opens an arbitrage import signal",
		orders_total > 0 and max_target_stock > 0)
	_expect("latent tools arbitrage preserves exact goods and money conservation",
		int(last_report.get("goods_error", 1)) == 0 and
		int(last_report.get("money_error", 1)) == 0)


func _test_unused_good_high_price_refuses_arbitrage(
		compiled: Dictionary, catalog: Dictionary) -> void:
	var n := 2
	var ext := _setup_line_world(compiled, catalog, n, 7804)
	var goods: PackedStringArray = compiled.good_ids
	var wrought_iron := goods.find("wrought_iron")
	_expect("wrought_iron exists in catalog", wrought_iron >= 0)
	if wrought_iron < 0:
		return
	var signatures: PackedStringArray = compiled.signature_keys
	var merchant := signatures.find("merchant|default")

	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(0)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	var default_prices: PackedInt32Array = compiled.good_default_price
	var staples := goods.find("prepared_staples")
	var clothing := goods.find("clothing")
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int(default_prices[g])
		if staples >= 0:
			stock[c * goods.size() + staples] = 5000000
		if clothing >= 0:
			stock[c * goods.size() + clothing] = 5000000
	stock[0 * goods.size() + wrought_iron] = 2000000
	prices[0 * goods.size() + wrought_iron] = maxi(1, int(default_prices[wrought_iron]) / 8)
	# Cell 1 has no industrial buildings and zero demand for wrought_iron,
	# but its price is 20x default. Arbitrage must refuse to import it.
	stock[1 * goods.size() + wrought_iron] = 1000
	prices[1 * goods.size() + wrought_iron] = int(default_prices[wrought_iron]) * 20

	ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 1]),
		"signature_ids": PackedInt32Array([merchant, merchant]),
		"population": PackedInt64Array([100, 100]),
		"funds": PackedInt64Array([500000000, 500000000]),
	}, {"stock": stock, "price": prices})

	var orders_total := 0
	for day in range(14):
		_advance_day(ext, day)
		var orders: Dictionary = ext.get_trade_orders_for_cell(0, 0, 64, wrought_iron)
		orders_total = maxi(orders_total, int(orders.get("total", 0)))

	_expect("zero-demand high-price industrial good refuses arbitrage import",
		orders_total == 0)


func _setup_line_world(
		compiled: Dictionary, catalog: Dictionary, n: int, seed: int) -> Object:
	var ext := _new_ext(catalog, n)
	var tech_ids: PackedStringArray = catalog.get("technology_ids", PackedStringArray())
	ext.configure_country(
		catalog, {"country_runtime_mode": "ACTIVE", "starting_technology_ids": tech_ids},
		n, seed)
	var water := PackedByteArray()
	water.resize(n)
	water.fill(0)
	var terr_cells := PackedInt32Array()
	for c in range(n):
		terr_cells.append(c)
	var packet := {
		"country_ids": PackedStringArray(["country.alpha"]),
		"country_names": PackedStringArray(["Alpha"]),
		"country_cash": PackedInt64Array([500000000]),
		"territory_offsets": PackedInt32Array([0, terr_cells.size()]),
		"territory_cells": terr_cells,
		"capital_cells": PackedInt32Array([0]),
	}
	ext.bootstrap_country(packet, water)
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
	profile.trade_min_margin_q16 = 3277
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


func _capture_line_trade_topology(ext: Object, n: int) -> void:
	var neighbors := PackedInt32Array()
	neighbors.resize(n * 6)
	neighbors.fill(-1)
	for i in range(n - 1):
		neighbors[i * 6 + 0] = i + 1
		neighbors[(i + 1) * 6 + 3] = i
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
