extends SceneTree

# Verification for same-day instant trade settlement with distance-based physical
# transit loss (retaining tariffs and merchant transport capacity).

const EconomyCatalog = preload("res://scripts/economy/economy_catalog.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	print("trade instant transit loss test: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(label: String, ok: bool) -> void:
	_checks += 1
	if ok:
		print("  [PASS] %s" % label)
	else:
		_failures += 1
		print("  [FAIL] %s" % label)


func _run() -> void:
	var compiled: Dictionary = EconomyCatalog.compile_native_catalog()
	_expect("catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")

	var goods: PackedStringArray = compiled.good_ids
	var salt := goods.find("salt")
	_expect("salt exists in catalog", salt >= 0)
	if salt < 0:
		return

	# Case 1: Short route (distance = 1 step, route_cost = 10) vs Long route (distance = 12 steps, route_cost = 120)
	var short_res := _run_distance_case(compiled, catalog, salt, 2, 10, 7901)
	var long_res := _run_distance_case(compiled, catalog, salt, 13, 10, 7902)

	_expect("short route settles same-day with zero in-flight goods and escrow",
		int(short_res.get("arrived_orders", 0)) > 0 and
		int(short_res.get("max_transit_goods", 1)) == 0 and
		int(short_res.get("max_escrow_cash", 1)) == 0 and
		int(short_res.get("dest_received", 0)) > 0)
	_expect("long route settles same-day with zero in-flight goods and escrow",
		int(long_res.get("arrived_orders", 0)) > 0 and
		int(long_res.get("max_transit_goods", 1)) == 0 and
		int(long_res.get("max_escrow_cash", 1)) == 0 and
		int(long_res.get("dest_received", 0)) > 0)
	_expect("short route preserves exact goods and money conservation",
		int(short_res.get("goods_error", 1)) == 0 and
		int(short_res.get("money_error", 1)) == 0)
	_expect("long route preserves exact goods and money conservation",
		int(long_res.get("goods_error", 1)) == 0 and
		int(long_res.get("money_error", 1)) == 0)
	_expect("longer route incurs strictly higher physical transit loss ratio",
		float(long_res.get("delivery_ratio", 1.0)) < float(short_res.get("delivery_ratio", 0.0)) and
		float(short_res.get("delivery_ratio", 1.0)) < 1.0)
	_expect("merchant capacity work is consumed and bounded on dispatch",
		int(short_res.get("max_capacity_used", 0)) > 0 and
		int(short_res.get("max_capacity_used", 0)) <= int(short_res.get("capacity_available", -1)))


func _run_distance_case(
		compiled: Dictionary, catalog: Dictionary,
		good_idx: int, n_cells: int, step_cost: int, seed: int) -> Dictionary:
	var ext := _setup_line_world(compiled, catalog, n_cells, step_cost, seed)
	var goods: PackedStringArray = compiled.good_ids
	var signatures: PackedStringArray = compiled.signature_keys
	var merchant := signatures.find("merchant|default")
	var worker := signatures.find("unemployed|default")
	var good_count := goods.size()
	var base_prices: PackedInt32Array = compiled.good_default_price
	var staples := goods.find("prepared_staples")
	var clothing := goods.find("clothing")

	var stock := PackedInt64Array()
	var prices := PackedInt32Array()
	stock.resize(n_cells * good_count)
	prices.resize(n_cells * good_count)
	for c in range(n_cells):
		for g in range(good_count):
			prices[c * good_count + g] = base_prices[g]
			stock[c * good_count + g] = 0
		if staples >= 0:
			stock[c * good_count + staples] = 5000000
		if clothing >= 0:
			stock[c * good_count + clothing] = 5000000

	var dst := n_cells - 1
	stock[0 * good_count + good_idx] = 50000000
	prices[0 * good_count + good_idx] = maxi(1000, int(base_prices[good_idx] / 4))
	stock[dst * good_count + good_idx] = 0
	prices[dst * good_count + good_idx] = int(base_prices[good_idx] * 25)

	ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, dst, dst]),
		"signature_ids": PackedInt32Array([merchant, merchant, worker]),
		"population": PackedInt64Array([200, 200, 500]),
		"funds": PackedInt64Array([500000000, 800000000, 300000000]),
	}, {"stock": stock, "price": prices})

	var arrived_orders := 0
	var max_transit_goods := 0
	var max_escrow_cash := 0
	var max_capacity_used := 0
	var capacity_available := 0
	var first_dispatch_src_before := 0
	var first_dispatch_src_after := 0
	var first_dispatch_dst_before := 0
	var first_dispatch_dst_after := 0
	var captured_ratio := false
	var last_report: Dictionary = {}

	var prev_src_stock := stock[0 * good_count + good_idx]
	var prev_dst_stock := stock[dst * good_count + good_idx]

	for day in range(10):
		var src_before := prev_src_stock
		var dst_before := prev_dst_stock
		_advance_day(ext, day)
		last_report = ext.get_economy_report()
		var snap0: Dictionary = ext.get_market_cell_snapshot(0)
		var snap_dst: Dictionary = ext.get_market_cell_snapshot(dst)
		var s0: PackedInt64Array = snap0.get("stock", PackedInt64Array())
		var sd: PackedInt64Array = snap_dst.get("stock", PackedInt64Array())
		var src_after := int(s0[good_idx]) if s0.size() > good_idx else src_before
		var dst_after := int(sd[good_idx]) if sd.size() > good_idx else dst_before
		prev_src_stock = src_after
		prev_dst_stock = dst_after
		var arrived := int(last_report.get("trade_orders_arrived", 0))
		arrived_orders += arrived
		max_transit_goods = maxi(max_transit_goods, int(last_report.get("trade_transit_goods", 0)))
		max_escrow_cash = maxi(max_escrow_cash, int(last_report.get("trade_escrow_cash", 0)))
		max_capacity_used = maxi(max_capacity_used, int(last_report.get("trade_capacity_used", 0)))
		capacity_available = maxi(capacity_available, int(last_report.get("trade_capacity_available", 0)))
		if not captured_ratio and arrived > 0 and dst_after > dst_before and src_before > src_after:
			first_dispatch_src_before = src_before
			first_dispatch_src_after = src_after
			first_dispatch_dst_before = dst_before
			first_dispatch_dst_after = dst_after
			captured_ratio = true

	var shipped := maxi(1, first_dispatch_src_before - first_dispatch_src_after)
	var received := maxi(0, first_dispatch_dst_after - first_dispatch_dst_before)
	var ratio := float(received) / float(shipped) if captured_ratio else 1.0
	print("  [diag] cells=%d arrived=%d shipped=%d received=%d ratio=%.4f transit=%d escrow=%d cap=%d/%d" % [
		n_cells, arrived_orders, shipped, received, ratio, max_transit_goods, max_escrow_cash, max_capacity_used, capacity_available])
	return {
		"arrived_orders": arrived_orders,
		"max_transit_goods": max_transit_goods,
		"max_escrow_cash": max_escrow_cash,
		"max_capacity_used": max_capacity_used,
		"capacity_available": capacity_available,
		"dest_received": received,
		"delivery_ratio": ratio,
		"goods_error": int(last_report.get("goods_error", 1)),
		"money_error": int(last_report.get("money_error", 1)),
	}


func _setup_line_world(
		compiled: Dictionary, catalog: Dictionary,
		n: int, step_cost: int, seed: int) -> Object:
	var ext := _new_ext(catalog, n)
	var tech_ids: PackedStringArray = catalog.get("technology_ids", PackedStringArray())
	ext.configure_country(
		catalog, {"country_runtime_mode": "ACTIVE", "starting_technology_ids": tech_ids}, n, seed)
	var water := PackedByteArray()
	water.resize(n)
	water.fill(0)
	var cells := PackedInt32Array()
	for i in range(n):
		cells.append(i)
	var packet := {
		"country_ids": PackedStringArray(["country.alpha"]),
		"country_names": PackedStringArray(["Alpha"]),
		"country_cash": PackedInt64Array([500000000]),
		"territory_offsets": PackedInt32Array([0, n]),
		"territory_cells": cells,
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
	profile.trade_speed_cost_per_day = 4
	ext.configure_economy(catalog, profile, n, seed)
	_capture_line_trade_topology(ext, n, step_cost)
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


func _capture_line_trade_topology(ext: Object, n: int, step_cost: int) -> void:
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
	costs[2] = step_cost
	ext.capture_economy_trade_topology(neighbors, terrain, passable, costs, 1)


func _advance_day(ext: Object, day: int) -> Dictionary:
	var report: Dictionary = ext.run_economy_slice({"day_index": day})
	for continuation in range(64):
		if bool(report.get("done", false)):
			break
		report = ext.run_economy_slice({"day_index": day, "tick_index": continuation + 1})
	return report
