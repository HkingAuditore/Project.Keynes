extends SceneTree

## Regression test for the 7-day healthy export buffer (previously 15 days).
## Reproduces a same-country adjacent pair matching the day-6996 save report:
## - Cell 0 has active local consumption of `logs`, stock well below 15 days
##   but above 7 days, and price above default/cost anchor (healthy, no glut).
## - Cell 1 is out of `logs` (stock = 0) with high price and active demand.
## With a 7-day buffer, cell 0 exports logs to cell 1 while keeping a positive
## safety reserve and exact money/goods conservation.
## A control case with stock below 5 days (hard_floor) must refuse to export.

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	print("trade export buffer regression: %d checks, %d failures" % [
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

	var goods: PackedStringArray = compiled.good_ids
	var staples := goods.find("prepared_staples")
	_expect("prepared_staples exists in catalog", staples >= 0)
	if staples < 0:
		return

	# Cell 0: 13 days of measured daily staple withdrawal (~95k units/day,
	# matching the day-6996 save's 13.5-day stock ratio) sits strictly between
	# the new 7-day buffer and old 15-day buffer across the dispatch window,
	# while 3 days (~300k) sits below the 5-day hard floor.
	var above_7d := _run_case(compiled, catalog, staples, 13, 7931)
	var below_5d := _run_case(compiled, catalog, staples, 3, 7932)

	_expect("above-7d case builds positive realized withdrawal in cell 0",
		int(above_7d.get("src_daily", 0)) > 0)
	_expect("above-7d case dispatches goods despite stock < 15 days",
		int(above_7d.get("orders_total", 0)) > 0 and
		int(above_7d.get("dst_stock_after", 0)) > 0)
	_expect("above-7d case keeps safety reserve in source market",
		int(above_7d.get("src_stock_after", 0)) > 0)
	_expect("above-7d case preserves exact conservation",
		int(above_7d.get("goods_error", 1)) == 0 and
		int(above_7d.get("money_error", 1)) == 0)

	_expect("below-5d control refuses export below hard floor",
		int(below_5d.get("orders_total", 0)) == 0)
	_expect("below-5d control preserves exact conservation",
		int(below_5d.get("goods_error", 1)) == 0 and
		int(below_5d.get("money_error", 1)) == 0)

	# Relative-spread arbitrage below 1.25x catalog default price:
	# Cell 1 holds ~20 days (>15d normal import target, <30d spread cap) at
	# 1.0x default price. With a 5x spread (cell 0 at 0.2x default), it must
	# dispatch; with a 1.25x spread (cell 0 at 0.8x default), it must refuse.
	var wide_spread := _run_spread_case(compiled, catalog, staples, 0.2, 1.0, 7933)
	var narrow_spread := _run_spread_case(compiled, catalog, staples, 0.8, 1.0, 7934)
	_expect("relative-spread arbitrage dispatches below 1.25x default price (5x spread)",
		int(wide_spread.get("orders_total", 0)) > 0)
	_expect("relative-spread arbitrage preserves exact conservation",
		int(wide_spread.get("goods_error", 1)) == 0 and
		int(wide_spread.get("money_error", 1)) == 0)
	_expect("narrow-spread control (<2x spread) refuses arbitrage below 1.25x default",
		int(narrow_spread.get("orders_total", 0)) == 0)


func _run_spread_case(
		compiled: Dictionary, catalog: Dictionary,
		good_idx: int, src_mult: float, dst_mult: float, seed: int) -> Dictionary:
	var n := 2
	var ext := _setup_line_world(compiled, catalog, n, seed)
	var goods: PackedStringArray = compiled.good_ids
	var signatures: PackedStringArray = compiled.signature_keys
	var merchant := signatures.find("merchant|default")
	var worker := signatures.find("unemployed|default")
	var default_prices: PackedInt32Array = compiled.good_default_price

	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(0)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int(default_prices[g])
	var clothing := goods.find("clothing")
	if clothing >= 0:
		stock[0 * goods.size() + clothing] = 5000000
		stock[1 * goods.size() + clothing] = 5000000
	# Cell 0: abundant cheap stock. Cell 1: ~26 days (>15d normal target even
	# after 8 days of consumption, <30d relative-spread cap).
	stock[0 * goods.size() + good_idx] = 5000000
	prices[0 * goods.size() + good_idx] = maxi(1, int(round(float(default_prices[good_idx]) * src_mult)))
	stock[1 * goods.size() + good_idx] = 2600000
	prices[1 * goods.size() + good_idx] = maxi(1, int(round(float(default_prices[good_idx]) * dst_mult)))

	ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 1, 0, 1]),
		"signature_ids": PackedInt32Array([merchant, merchant, worker, worker]),
		"population": PackedInt64Array([100, 100, 200, 200]),
		"funds": PackedInt64Array([800000000, 800000000, 300000000, 300000000]),
	}, {"stock": stock, "price": prices})

	var orders_total := 0
	var goods_error := 0
	var money_error := 0
	for day in range(8):
		var step := _advance_day(ext, day)
		if int(step.get("goods_error", 0)) != 0:
			goods_error = int(step.get("goods_error", 0))
		if int(step.get("money_error", 0)) != 0:
			money_error = int(step.get("money_error", 0))
		var r: Dictionary = ext.get_economy_report()
		orders_total += int(r.get("trade_orders_dispatched", 0))
	return {
		"orders_total": orders_total,
		"goods_error": goods_error,
		"money_error": money_error,
	}


func _run_case(
		compiled: Dictionary, catalog: Dictionary,
		good_idx: int, stock_days: int, seed: int) -> Dictionary:
	var n := 2
	var ext := _setup_line_world(compiled, catalog, n, seed)
	var goods: PackedStringArray = compiled.good_ids
	var signatures: PackedStringArray = compiled.signature_keys
	var merchant := signatures.find("merchant|default")
	var worker := signatures.find("unemployed|default")
	var default_prices: PackedInt32Array = compiled.good_default_price

	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(0)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int(default_prices[g])

	# Keep both cells clothed so only the tested good drives trade.
	var clothing := goods.find("clothing")
	if clothing >= 0:
		stock[0 * goods.size() + clothing] = 5000000
		stock[1 * goods.size() + clothing] = 5000000

	# Cell 0: healthy price (2x default, above cost anchor). Size initial stock
	# around 300 population's measured daily staple withdrawal (~95k units/day)
	# so 10 days (~1.0M) sits strictly between the new 7-day buffer and old
	# 15-day buffer, while 3 days (~300k) sits below the 5-day hard floor.
	var estimated_daily := 100000
	stock[0 * goods.size() + good_idx] = estimated_daily * stock_days
	prices[0 * goods.size() + good_idx] = int(default_prices[good_idx]) * 2
	# Cell 1: starved (stock = 0) with very high price (30x default).
	stock[1 * goods.size() + good_idx] = 0
	prices[1 * goods.size() + good_idx] = int(default_prices[good_idx]) * 30

	ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 1, 0, 1]),
		"signature_ids": PackedInt32Array([merchant, merchant, worker, worker]),
		"population": PackedInt64Array([100, 100, 200, 200]),
		"funds": PackedInt64Array([800000000, 800000000, 300000000, 300000000]),
	}, {"stock": stock, "price": prices})

	var orders_total := 0
	var goods_error := 0
	var money_error := 0
	for day in range(12):
		var step := _advance_day(ext, day)
		if int(step.get("goods_error", 0)) != 0:
			goods_error = int(step.get("goods_error", 0))
		if int(step.get("money_error", 0)) != 0:
			money_error = int(step.get("money_error", 0))
		var r: Dictionary = ext.get_economy_report()
		orders_total += int(r.get("trade_orders_dispatched", 0))
		var m0_step: Dictionary = ext.get_market_cell_snapshot(0)
		var m1_step: Dictionary = ext.get_market_cell_snapshot(1)
		var o0: Dictionary = ext.get_trade_orders_for_cell(0, 0, 16, good_idx)
		if day in [0, 2, 3, 4, 6, 11]:
			var m0_price := int((m0_step.price as PackedInt32Array)[good_idx]) if m0_step.has("price") else -1
			var m1_price := int((m1_step.price as PackedInt32Array)[good_idx]) if m1_step.has("price") else -1
			print("    day=%d days=%d m0_st=%d m0_dem=%d m0_p=%d m1_st=%d m1_p=%d known=%d chk=%d qt=%d disp=%d rej_s=%d rej_m=%d rej_p=%d" % [
				day, stock_days,
				int((m0_step.stock as PackedInt64Array)[good_idx]),
				int((m0_step.demand_ema as PackedInt64Array)[good_idx]),
				m0_price,
				int((m1_step.stock as PackedInt64Array)[good_idx]),
				m1_price,
				int(r.get("trade_known_routes", -1)),
				int(r.get("trade_routes_checked", -1)),
				int(r.get("trade_routes_quoted", -1)),
				int(r.get("trade_orders_dispatched", -1)),
				int(r.get("trade_rejected_no_spread", -1)),
				int(r.get("trade_rejected_margin", -1)),
				int(r.get("trade_rejected_profit", -1)),
			])

	var m0: Dictionary = ext.get_market_cell_snapshot(0)
	var m1: Dictionary = ext.get_market_cell_snapshot(1)
	var src_daily := 0
	var src_stock_after := 0
	var dst_stock_after := 0
	if bool(m0.get("ok", false)) and m0.has("demand_ema"):
		var d0: PackedInt64Array = m0.demand_ema
		if good_idx < d0.size():
			src_daily = int(d0[good_idx])
	if bool(m0.get("ok", false)) and m0.has("stock"):
		var s0: PackedInt64Array = m0.stock
		if good_idx < s0.size():
			src_stock_after = int(s0[good_idx])
	if bool(m1.get("ok", false)) and m1.has("stock"):
		var s1: PackedInt64Array = m1.stock
		if good_idx < s1.size():
			dst_stock_after = int(s1[good_idx])
	return {
		"orders_total": orders_total,
		"src_daily": src_daily,
		"src_stock_after": src_stock_after,
		"dst_stock_after": dst_stock_after,
		"goods_error": goods_error,
		"money_error": money_error,
	}


func _setup_line_world(compiled: Dictionary, catalog: Dictionary, n: int, seed: int) -> Object:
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
		var arr := scalar.duplicate()
		if slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_temp_365d"]:
			arr.fill(-10.0)
		ext.write_f32_range(sid, 0, arr)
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
