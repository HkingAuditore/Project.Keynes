extends SceneTree

## Regression test for chronic non-construction good shortages:
## 1. Overstocked + overpriced goods with low price_adjust_q16 (e.g. medicinal_herbs,
##    fur) must converge toward their adjustment anchor smoothly instead of staying
##    at 10x+ anchor for 100+ days and inverting trade spreads against short markets.
## 2. Precious-metal / jewelry chain input-output ratios (placer_gold_working ->
##    goldsmith_workshop / jewelry_plant) must be economically viable at default
##    prices instead of structurally inverted (55:1 mines-per-workshop & 3.8x cost).

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	print("overpriced glut & luxury chain regression: %d checks, %d failures" % [
		_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1


func _run() -> void:
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	_test_jewelry_chain_ratios()
	if not ClassDB.class_exists("DCWorldExt"):
		print("[SKIP] DCWorldExt unavailable")
		return
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	_test_overpriced_herbs_glut_converges_and_exports(compiled, catalog)


func _test_jewelry_chain_ratios() -> void:
	var placer: Resource = load("res://data/economy/buildings/placer_gold_working.tres")
	var workshop: Resource = load("res://data/economy/buildings/goldsmith_workshop.tres")
	var plant: Resource = load("res://data/economy/buildings/jewelry_plant.tres")
	var gold: Resource = load("res://data/goods/gold.tres")
	var jewelry: Resource = load("res://data/goods/jewelry.tres")
	_expect("jewelry chain resources load",
		placer != null and workshop != null and plant != null
		and gold != null and jewelry != null)
	if placer == null or workshop == null or plant == null or gold == null or jewelry == null:
		return

	var placer_out := int((placer.output_quantities_per_day as PackedInt64Array)[0])
	var ws_gold_in := int((workshop.input_quantities_per_day as PackedInt64Array)[0])
	var ws_jewel_out := int((workshop.output_quantities_per_day as PackedInt64Array)[0])
	var plant_gold_in := int((plant.input_quantities_per_day as PackedInt64Array)[0])
	var plant_jewel_out := int((plant.output_quantities_per_day as PackedInt64Array)[0])
	var gold_val := int(gold.monetary_issue_value)
	var jewel_price := int(jewelry.default_price)

	var mines_per_workshop := float(ws_gold_in) / float(max(1, placer_out))
	_expect("placer_gold_working -> goldsmith_workshop ratio is <= 3.0 (%.2f)" % mines_per_workshop,
		mines_per_workshop <= 3.0)

	var ws_gold_cost := float(ws_gold_in) * float(gold_val)
	var ws_revenue := float(ws_jewel_out) * float(jewel_price)
	_expect("goldsmith_workshop revenue exceeds gold input cost (rev=%.0f > cost=%.0f)" % [
		ws_revenue, ws_gold_cost], ws_revenue > ws_gold_cost * 1.5)

	var plant_gold_cost := float(plant_gold_in) * float(gold_val)
	var plant_revenue := float(plant_jewel_out) * float(jewel_price)
	_expect("jewelry_plant revenue exceeds gold input cost (rev=%.0f > cost=%.0f)" % [
		plant_revenue, plant_gold_cost], plant_revenue > plant_gold_cost * 1.5)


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


func _test_overpriced_herbs_glut_converges_and_exports(
		compiled: Dictionary, catalog: Dictionary) -> void:
	var n := 5
	var ext := _new_ext(catalog, n)
	var ccfg: Dictionary = ext.configure_country(
		catalog, {"country_runtime_mode": "ACTIVE"}, n, 9101)
	_expect("configure_country ok", bool(ccfg.get("ok", false)))
	var cboot: Dictionary = ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.a"]),
		"country_names": PackedStringArray(["产药国"]),
		"regime_ids": PackedStringArray(["subsidized_construction,mandatory_registration,investment_ban"]),
		"territory_offsets": PackedInt32Array([0, 5]),
		"territory_cells": PackedInt32Array([0, 1, 2, 3, 4]),
	}, PackedByteArray([0, 0, 0, 0, 0]))
	_expect("bootstrap_country ok", bool(cboot.get("ok", false)))

	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 2
	profile.market_runtime_mode = "ACTIVE"
	profile.trade_runtime_mode = "ACTIVE"
	profile.worker_enabled = false
	profile.trade_signal_pairs_per_slice = 1048576
	profile.trade_route_searches_per_slice = 64
	profile.trade_max_route_expansions = 1024
	var ecfg: Dictionary = ext.configure_economy(catalog, profile, n, 9101)
	_expect("configure_economy ok", bool(ecfg.get("ok", false)))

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

	var goods: PackedStringArray = compiled.good_ids
	var herbs := goods.find("medicinal_herbs")
	var fur := goods.find("fur")
	var staples := goods.find("prepared_staples")
	var signatures: PackedStringArray = compiled.signature_keys
	var merchant := signatures.find("merchant|default")
	var artisan := signatures.find("artisan|default")
	_expect("medicinal_herbs & fur goods exist",
		herbs >= 0 and fur >= 0 and staples >= 0 and merchant >= 0 and artisan >= 0)

	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(0)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int(
				(compiled.good_default_price as PackedInt32Array)[g])
		stock[c * goods.size() + staples] = 20000000

	var default_herb_price := int((compiled.good_default_price as PackedInt32Array)[herbs])
	var default_fur_price := int((compiled.good_default_price as PackedInt32Array)[fur])
	# Cell 0: massive glut of medicinal_herbs & fur stuck at 10x default price.
	# Cell 4: separate local market (beyond capital district radius), zero stock,
	# initially priced lower (4x default) -> inverted spread!
	stock[0 * goods.size() + herbs] = 5000000
	stock[4 * goods.size() + herbs] = 0
	prices[0 * goods.size() + herbs] = default_herb_price * 10
	prices[4 * goods.size() + herbs] = default_herb_price * 4

	stock[0 * goods.size() + fur] = 5000000
	stock[4 * goods.size() + fur] = 0
	prices[0 * goods.size() + fur] = default_fur_price * 10
	prices[4 * goods.size() + fur] = default_fur_price * 4

	var eboot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 4, 4]),
		"signature_ids": PackedInt32Array([merchant, artisan, merchant, artisan]),
		"population": PackedInt64Array([20, 80, 20, 80]),
		"funds": PackedInt64Array([50000000, 50000000, 50000000, 50000000]),
	}, {"stock": stock, "price": prices})
	_expect("overpriced glut fixture bootstraps", bool(eboot.get("ok", false)))

	var p0_herb_init := prices[0 * goods.size() + herbs]
	var p0_fur_init := prices[0 * goods.size() + fur]
	var last_report: Dictionary = {}
	var fur_delivered := 0
	var fur_outbound := 0
	for day in range(20):
		ext.run_country_slice({"day_index": day})
		last_report = ext.run_economy_slice({"day_index": day})
		for _c in range(64):
			if bool(last_report.get("done", false)):
				break
			last_report = ext.run_economy_slice({"day_index": day})
		var s4_day: Dictionary = ext.get_market_cell_snapshot(4)
		var s0_day: Dictionary = ext.get_market_cell_snapshot(0)
		fur_delivered = max(fur_delivered, int((s4_day.stock as PackedInt64Array)[fur]))
		fur_outbound = max(fur_outbound, int((s0_day.trade_outbound as PackedInt64Array)[fur]))

	_expect("20-day simulation commits with exact conservation",
		bool(last_report.get("done", false))
		and not bool(last_report.get("fatal", false))
		and int(last_report.get("goods_error", 1)) == 0
		and int(last_report.get("money_error", 1)) == 0)

	var snap0: Dictionary = ext.get_market_cell_snapshot(0)
	var snap4: Dictionary = ext.get_market_cell_snapshot(4)
	var p0_herb_after := int((snap0.price as PackedInt32Array)[herbs])
	var p4_herb_after := int((snap4.price as PackedInt32Array)[herbs])
	var p0_fur_after := int((snap0.price as PackedInt32Array)[fur])
	var p4_fur_after := int((snap4.price as PackedInt32Array)[fur])

	# Previously at price_adjust_q16=922 (~1.4%/day), 20 days only dropped ~24%.
	# With accelerated overprice-glut convergence, cell 0 drops substantially toward anchor.
	_expect("overstocked cell 0 medicinal_herbs price drops >40%% toward anchor (%d -> %d, anchor=%d)" % [
		p0_herb_init, p0_herb_after, default_herb_price],
		p0_herb_after < int(float(p0_herb_init) * 0.60) and p0_herb_after >= int(float(default_herb_price) * 0.5))
	_expect("medicinal_herbs price inversion resolves (p0=%d <= p4=%d)" % [
		p0_herb_after, p4_herb_after], p0_herb_after <= p4_herb_after)
	_expect("overstocked cell 0 fur price drops >40%% toward anchor (%d -> %d, anchor=%d)" % [
		p0_fur_init, p0_fur_after, default_fur_price],
		p0_fur_after < int(float(p0_fur_init) * 0.60) and p0_fur_after >= int(float(default_fur_price) * 0.5))
	_expect("fur price inversion resolves (p0=%d <= p4=%d, dem4=%d, out0=%d, max_stock4=%d)" % [
		p0_fur_after, p4_fur_after, int((snap4.demand_ema as PackedInt64Array)[fur]), fur_outbound, fur_delivered],
		p0_fur_after <= p4_fur_after)
