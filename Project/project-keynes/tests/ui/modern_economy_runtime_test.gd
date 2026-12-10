extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryTestHelper = preload("res://tests/country/country_test_helper.gd")
const ModifierCatalogScript = preload("res://scripts/modifier/modifier_catalog.gd")

var failures := 0

func _init() -> void:
	_run()
	print("=== modern economy runtime %s ===" % ("PASS" if failures == 0 else "FAIL"))
	quit(0 if failures == 0 else 1)

func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition: failures += 1

func _run() -> void:
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)): return
	var ext := _new_ext(compiled)
	var native_catalog := compiled.duplicate(true)
	native_catalog.erase("ok")
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.market_runtime_mode = "ACTIVE"
	_expect("all-technology production country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, native_catalog, 1, 2200))
	var configure_report: Dictionary = ext.configure_economy(native_catalog, profile, 1, 2200)
	_expect("native runtime configures: %s" % String(configure_report.get("reason", "ok")),
		bool(configure_report.get("ok", false)))
	_expect("bullion diagnostic trace registers",
		bool(ext.set_economy_inspector_trace_cell(0).get("ok", false)))

	var signatures: PackedStringArray = compiled.signature_keys
	var industrialist := signatures.find("industrialist|default")
	var merchant := signatures.find("merchant|default")
	var miner := signatures.find("miner|default")
	var industrial_worker := signatures.find("industrial_worker|default")
	var electrician := signatures.find("electrician|default")
	var engineer := signatures.find("engineer|default")
	var metallurgist := signatures.find("metallurgist|default")
	var technician := signatures.find("technician|default")
	var manager := signatures.find("manager|default")
	var goods: PackedStringArray = compiled.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(0)
	stock[goods.find("coal")] = 100000
	stock[goods.find("tools")] = 100000
	stock[goods.find("explosives")] = 100000
	stock[goods.find("bauxite")] = 100000
	stock[goods.find("industrial_machinery")] = 100000
	var types: PackedStringArray = compiled.building_type_ids
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			industrialist, merchant, miner, industrial_worker, electrician, engineer,
			metallurgist, technician, manager]),
		"population": PackedInt64Array([10, 10, 50, 80, 20, 15, 20, 20, 20]),
		"funds": PackedInt64Array([
			100000000, 100000000, 1000000, 1000000, 1000000, 1000000, 1000000, 1000000,
			1000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 0, 0, 0]),
		"building_type_ids": PackedInt32Array([
			types.find("electricity_plant"), types.find("gold_mine"), types.find("silver_mine"),
			types.find("aluminum_plant")]),
		"building_owner_signature_ids": PackedInt32Array([
			industrialist, industrialist, industrialist, industrialist]),
		"building_counts": PackedInt64Array([3, 1, 1, 1]),
	})
	var boot_ok := bool(boot.get("ok", false))
	_expect("power and bullion buildings bootstrap" if boot_ok else
		"power and bullion buildings bootstrap: %s" % String(boot.get("reason", "unknown")),
		boot_ok)
	if not boot_ok:
		return
	var report := _run_day(ext, 0)
	if bool(report.get("fatal", false)):
		print("  runtime report: ", report)
	_expect("production cycle commits", bool(report.get("done", false)) and not bool(report.get("fatal", false)))
	var gold_accepted := int(report.get("gold_accepted", 0))
	var silver_accepted := int(report.get("silver_accepted", 0))
	var gold_issued := int(report.get("gold_money_issued", 0))
	var silver_issued := int(report.get("silver_money_issued", 0))
	var issue_values: PackedInt64Array = compiled.get(
		"good_monetary_issue_values", PackedInt64Array())
	var gold_face_value := int(issue_values[goods.find("gold")]) \
		if goods.find("gold") >= 0 and goods.find("gold") < issue_values.size() else 0
	var silver_face_value := int(issue_values[goods.find("silver")]) \
		if goods.find("silver") >= 0 and goods.find("silver") < issue_values.size() else 0
	var bullion_quota_initial := int(report.get("bullion_quota_initial", 0))
	var bullion_quota_remaining := int(report.get("bullion_quota_remaining", 0))
	_expect("gold monetary receipt never exceeds configured face value (accepted=%d issued=%d)" %
		[gold_accepted, gold_issued],
		gold_issued <= gold_accepted * gold_face_value / 1000)
	_expect("silver monetary receipt never exceeds configured face value (accepted=%d issued=%d)" %
		[silver_accepted, silver_issued],
		silver_issued <= silver_accepted * silver_face_value / 1000)
	_expect("only accepted bullion contributes monetary issue",
		int(report.get("bullion_money_issued", 0)) == gold_issued + silver_issued)
	_expect("bullion quotas are retired", bullion_quota_initial == 0 and
		bullion_quota_remaining == 0)
	var flow_produced := int(report.get("cycle_flow_produced", 0))
	var flow_consumed := int(report.get("cycle_flow_consumed", 0))
	var flow_discarded := int(report.get("cycle_flow_discarded", 0))
	_expect("utility prepass supplies same-cycle electricity",
		flow_produced > 0 and flow_consumed > 0 and flow_produced >= flow_consumed)
	_expect("unused electricity is cleared", flow_discarded == flow_produced - flow_consumed)
	_expect("all ledgers conserve exactly", int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and int(report.get("goods_error", 1)) == 0)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("accepted bullion is consumed by monetary issuance",
		_good_value(market, "stock", "gold") == 0 and
		_good_value(market, "stock", "silver") == 0 and
		int(report.get("bullion_stock_consumed", 0)) == gold_accepted + silver_accepted)
	_expect("bullion market prices stay pinned to configured face values",
		_good_value(market, "price", "gold") == gold_face_value and
		_good_value(market, "price", "silver") == silver_face_value)
	_expect("cycle-flow inventory does not cross boundary", _good_value(market, "stock", "electricity") == 0)
	var catalog_storage_modes: PackedInt32Array = compiled.get(
		"good_storage_modes", PackedInt32Array())
	var catalog_issue_values: PackedInt64Array = compiled.get(
		"good_monetary_issue_values", PackedInt64Array())
	var snapshot_storage_modes: PackedInt32Array = market.get(
		"good_storage_modes", PackedInt32Array())
	var snapshot_issue_values: PackedInt64Array = market.get(
		"good_monetary_issue_values", PackedInt64Array())
	_expect("market snapshot exposes metadata",
		snapshot_storage_modes.size() == catalog_storage_modes.size() and
		snapshot_issue_values.size() == catalog_issue_values.size() and
		snapshot_storage_modes == catalog_storage_modes and
		snapshot_issue_values == catalog_issue_values and
		snapshot_storage_modes[goods.find("electricity")] == 1 and
		snapshot_issue_values[goods.find("gold")] > 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var aluminum_group := (buildings.group_type_ids as PackedInt32Array).find(
		types.find("aluminum_plant"))
	var selected_offsets: PackedInt32Array = buildings.group_input_selected_offsets
	var selected_goods: PackedInt32Array = buildings.group_input_selected_good_ids
	var selected_begin := int(selected_offsets[aluminum_group]) if aluminum_group >= 0 else -1
	_expect("building snapshot reports actual per-slot input selections",
		aluminum_group >= 0 and aluminum_group + 1 < selected_offsets.size() and
		int(selected_offsets[aluminum_group + 1]) - selected_begin == 4 and
		selected_goods[selected_begin] == goods.find("bauxite") and
		selected_goods[selected_begin + 1] == goods.find("electricity") and
		selected_goods[selected_begin + 2] == goods.find("tools") and
		selected_goods[selected_begin + 3] == goods.find("industrial_machinery"))
	_expect("building snapshot exposes kind and technology tags",
		(buildings.building_kinds as PackedInt32Array).size() == types.size() and
		(buildings.building_technology_tag_offsets as PackedInt32Array).size() == types.size() + 1 and
		(buildings.building_technology_tags as PackedStringArray).size() > 0)
	_test_household_wealth_and_price_response(compiled)
	_test_cultivated_staple_zero_inventory_demand(compiled)
	_test_bullion_absorption_feedback(ext, goods, types)
	_test_bullion_business_tax(compiled, native_catalog)
	_test_bullion_entry_valuation(compiled, native_catalog)
	if OS.get_cmdline_user_args().has("--bullion-only"):
		return
	_test_technology_gating(compiled, native_catalog)
	_test_upgrade_gating(compiled, native_catalog)

func _test_household_wealth_and_price_response(compiled: Dictionary) -> void:
	var low_wealth := _household_good_demand(compiled, 1000000, 10000)
	var high_wealth := _household_good_demand(compiled, 10000000, 10000)
	var cheap := _household_good_demand(compiled, 1000000, 1000)
	var expensive := _household_good_demand(compiled, 1000000, 1000000)
	_expect("household wheat demand is positive at reference wealth", low_wealth > 0)
	_expect("same class buys at least as much wheat when wealth rises",
		high_wealth >= low_wealth)
	_expect("lower wheat price does not reduce household demand",
		cheap >= expensive)

func _household_good_demand(compiled: Dictionary, funds: int, wheat_price: int) -> int:
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var goods: PackedStringArray = catalog.good_ids
	var wheat := goods.find("wheat_grain")
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var maximums: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	prices[wheat] = wheat_price
	maximums[wheat] = maxi(int(maximums[wheat]), wheat_price)
	catalog.good_default_price = prices
	catalog.good_reference_max_price = maximums
	var ext := _new_ext(catalog)
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.market_runtime_mode = "ACTIVE"
	profile.startup_demand_runtime_mode = "OFF"
	var seed := 2250 + int(funds / 100000)
	_expect("household response country configures",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, seed))
	_expect("household response runtime configures", bool(
		ext.configure_economy(catalog, profile, 1, seed).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var forager := signatures.find("forager|default")
	var merchant := signatures.find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000000)
	_expect("household response bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([forager, merchant]),
		"population": PackedInt64Array([10, 10]),
		"funds": PackedInt64Array([funds, funds]),
	}, {"stock": stock}).get("ok", false)))
	var report := _run_day(ext, 0)
	_expect("household response cycle commits",
		bool(report.get("done", false)) and not bool(report.get("fatal", false)))
	return _good_value(ext.get_market_cell_snapshot(0), "demand_ema", "wheat_grain")

func _test_cultivated_staple_zero_inventory_demand(compiled: Dictionary) -> void:
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var ext := _new_ext(catalog)
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.market_runtime_mode = "ACTIVE"
	profile.startup_demand_runtime_mode = "ACTIVE"
	_expect("zero-inventory staple country configures",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 2251))
	_expect("zero-inventory staple runtime configures", bool(
		ext.configure_economy(catalog, profile, 1, 2251).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var forager := signatures.find("forager|default")
	var merchant := signatures.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(0)
	_expect("zero-inventory staple population bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([forager, merchant]),
		"population": PackedInt64Array([10, 10]),
		"funds": PackedInt64Array([1000000, 1000000]),
	}, {"stock": stock}).get("ok", false)))
	var report := _run_day(ext, 0)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("zero-inventory staple cycle commits",
		bool(report.get("done", false)) and not bool(report.get("fatal", false)))
	for good in ["wheat_grain", "rice_grain", "corn_grain"]:
		_expect("zero-inventory cultivated staple emits demand: %s" % good,
			_good_value(market, "demand_ema", good) > 0)
	_expect("startup demand remains transient and off EMA",
		_good_value(market, "business_demand_ema", "wheat_grain") == 0)

func _test_bullion_absorption_feedback(ext: Object, goods: PackedStringArray,
		types: PackedStringArray) -> void:
	var day5 := _run_day(ext, 5)
	var day10 := _run_day(ext, 10)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var group_types: PackedInt32Array = buildings.group_type_ids
	var driver_goods: PackedInt32Array = buildings.investment_driver_good_id
	var driver_merchant_sold: PackedInt64Array = \
		buildings.investment_driver_merchant_sold
	var driver_sell_through: PackedInt64Array = \
		buildings.investment_driver_sell_through_q16
	for pair in [
		[types.find("gold_mine"), goods.find("gold")],
		[types.find("silver_mine"), goods.find("silver")],
	]:
		var group := group_types.find(int(pair[0]))
		var good := int(pair[1])
		_expect("bullion feedback keeps the monetary driver bounded: %s" %
				String(types[int(pair[0])]),
			group >= 0 and driver_goods[group] == good and
			driver_merchant_sold[group] == 0 and
			driver_sell_through[group] >= 0 and driver_sell_through[group] <= 65536)
	_expect("bullion feedback cycles conserve exactly",
		int(day5.get("population_error", 1)) == 0 and
		int(day5.get("money_error", 1)) == 0 and
		int(day5.get("goods_error", 1)) == 0 and
		int(day10.get("population_error", 1)) == 0 and
		int(day10.get("money_error", 1)) == 0 and
		int(day10.get("goods_error", 1)) == 0)


func _test_bullion_business_tax(compiled: Dictionary,
		native_catalog: Dictionary) -> void:
	var ext := _new_ext(compiled)
	var profile: Dictionary = load(
		"res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.market_runtime_mode = "ACTIVE"
	_expect("bullion-tax country bootstraps",
		CountryTestHelper.configure_all_technologies(
			ext, native_catalog, 1, 2252))
	var country: Dictionary = ext.get_country_cell_summary(0)
	var handle := int(country.get("country_handle", 0))
	var tax_command := {
		"opcodes": PackedInt32Array([11]),
		"effective_days": PackedInt64Array([1]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([handle]),
		"cell_indices": PackedInt32Array([-1]),
		"aux_i32": PackedInt32Array([-1]),
		"domain_i32": PackedInt32Array([-1]),
		"position_i32": PackedInt32Array([-1]),
		"weight0_bp": PackedInt32Array([0]),
		"weight1_bp": PackedInt32Array([0]),
		"weight2_bp": PackedInt32Array([0]),
		"weight3_bp": PackedInt32Array([0]),
		"value_i64": PackedInt64Array([0]),
		"tax_kinds": PackedInt32Array([2]),
		"tax_item_indices": PackedInt32Array([-1]),
		"tax_rate_basis_points": PackedInt32Array([9500]),
		"stable_ids": PackedStringArray([""]),
		"display_names": PackedStringArray([""]),
	}
	_expect("bullion-tax economy configures", bool(ext.configure_economy(
		native_catalog, profile, 1, 2252).get("ok", false)))
	var signatures: PackedStringArray = compiled.signature_keys
	var types: PackedStringArray = compiled.building_type_ids
	var placer_gold := types.find("placer_gold_working")
	var merchant := signatures.find("merchant|default")
	var miner := signatures.find("miner|default")
	var goods := native_catalog.good_ids as PackedStringArray
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(0)
	for good_id in ["logs", "bast_fiber"]:
		var good_idx := goods.find(good_id)
		if good_idx >= 0:
			stock[good_idx] = 100000000
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([merchant, miner]),
		"population": PackedInt64Array([8, 8]),
		"funds": PackedInt64Array([100000000, 1000000]),
	}, {"stock": stock})
	_expect("bullion-tax placer fixture bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		return
	var gold_resource := (native_catalog.building_resource_ids as PackedStringArray).find("gold_ore")
	if gold_resource >= 0:
		var reserve_slots: PackedStringArray = native_catalog.building_resource_reserve_slots
		var reserve_slot := int(ext.component_id(StringName(reserve_slots[gold_resource])))
		if reserve_slot >= 0:
			ext.write_f32_range(reserve_slot, 0, PackedFloat32Array([1000000000.0]))
	# Construct through the normal command path. Unlike a raw building bootstrap,
	# construction commits its initial owner fill, so the following production
	# epoch exercises a real mint receipt instead of a cold, vacant group.
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var merchant_handle := _handle_for_signature(population, merchant)
	var build_command := {
		"opcodes": PackedInt32Array([10]),
		"effective_days": PackedInt64Array([0]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([merchant_handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([placer_gold]),
		"i64_0": PackedInt64Array([8]),
		"i64_1": PackedInt64Array([0]),
	}
	_expect("bullion-tax placer construction queues",
		merchant_handle != 0 and bool(ext.submit_economy_commands(
			build_command).get("ok", false)))
	var report := _run_day(ext, 0)
	var tax_queued := bool(ext.submit_country_commands(tax_command).get("ok", false))
	var tax_committed := tax_queued and bool(
		ext.run_country_slice({"day_index": 1}).get("done", false))
	_expect("95% bullion business tax commits", tax_committed)
	var tax_policy_debug: Dictionary = ext.get_country_cell_tax_policy_snapshot(0)
	var tax_business_debug: Dictionary = tax_policy_debug.get("business", {})
	var tax_ids_debug: PackedStringArray = tax_business_debug.get("item_ids", PackedStringArray())
	var tax_idx_debug := tax_ids_debug.find("placer_gold_working")
	_expect("95% bullion business tax is authoritative",
		tax_idx_debug >= 0 and
		int((tax_business_debug.get("final_base_rates_basis_points", PackedInt32Array()) as PackedInt32Array)[tax_idx_debug]) == 9500 and
		int((tax_business_debug.get("effective_rates_basis_points", PackedInt32Array()) as PackedInt32Array)[tax_idx_debug]) == 9500)
	report = _run_day(ext, 1)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var group := (buildings.group_type_ids as PackedInt32Array).find(placer_gold)
	var mint_receipt := int((buildings.last_bullion_mint_receipt \
		as PackedInt64Array)[group]) if group >= 0 else 0
	var business_tax := int((buildings.last_business_tax_paid \
		as PackedInt64Array)[group]) if group >= 0 else 0
	var net_revenue := int((buildings.last_revenue \
		as PackedInt64Array)[group]) if group >= 0 else -1
	var fiscal: Dictionary = ext.get_country_fiscal_snapshot(handle)
	var collected: PackedInt64Array = fiscal.get("collected", PackedInt64Array())
	var expected_tax := int(mint_receipt * 9500 / 10000)
	_expect("95% business tax withholds bullion support receipts",
		mint_receipt > 0 and business_tax == expected_tax and
		net_revenue == mint_receipt - expected_tax)
	_expect("bullion business tax reaches the country fiscal ledger",
		collected.size() > 2 and int(collected[2]) == expected_tax)
	_expect("bullion business tax conserves all ledgers",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_bullion_entry_valuation(compiled: Dictionary,
		native_catalog: Dictionary) -> void:
	var ext := _new_ext(compiled)
	var profile: Dictionary = load(
		"res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.market_runtime_mode = "ACTIVE"
	_expect("bullion-entry country bootstraps",
		CountryTestHelper.configure_all_technologies(
			ext, native_catalog, 1, 2203))
	_expect("bullion-entry runtime configures", bool(ext.configure_economy(
		native_catalog, profile, 1, 2203).get("ok", false)))
	_expect("bullion-entry diagnostic trace registers",
		bool(ext.set_economy_inspector_trace_cell(0).get("ok", false)))
	var signatures: PackedStringArray = compiled.signature_keys
	var industrialist := signatures.find("industrialist|default")
	var merchant := signatures.find("merchant|default")
	var miner := signatures.find("miner|default")
	var manager := signatures.find("manager|default")
	var goods: PackedStringArray = compiled.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(100000000)
	stock[goods.find("gold")] = 0
	stock[goods.find("silver")] = 0
	_expect("bullion-entry population bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			industrialist, merchant, miner, manager]),
		"population": PackedInt64Array([10, 10, 50, 10]),
		"funds": PackedInt64Array([
			1000000000000, 1000000000000, 1000000, 1000000]),
	}, {"stock": stock}).get("ok", false)))
	_run_day(ext, 0)
	var review := _run_day(ext, 10)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var diagnostic_types: PackedInt32Array = \
		buildings.investment_candidate_type_ids
	var pressures: PackedInt64Array = \
		buildings.investment_candidate_driver_pressure_q16
	var utilizations: PackedInt64Array = \
		buildings.investment_candidate_driver_utilization_q16
	var profits: PackedInt64Array = \
		buildings.investment_candidate_projected_profit_per_day
	var reasons: PackedInt32Array = \
		buildings.investment_candidate_rejection_reasons
	var quota_daily: PackedInt64Array = \
		buildings.investment_candidate_monetary_quota_daily
	var monetary_units: PackedInt64Array = \
		buildings.investment_candidate_monetary_units
	var candidate_slots: PackedInt64Array = \
		buildings.investment_candidate_monetary_candidate_slots
	var expected_monetary_revenue: PackedInt64Array = \
		buildings.investment_candidate_monetary_expected_revenue_per_day
	var types: PackedStringArray = compiled.building_type_ids
	var combined_expected_revenue := 0
	for type_name in ["gold_mine", "silver_mine"]:
		var row := diagnostic_types.find(types.find(type_name))
		_expect("mint face value makes new bullion entry viable: %s "
				% type_name + "(row=%d pressure=%d utilization=%d profit=%d reason=%d)" % [
					row,
					pressures[row] if row >= 0 else -1,
					utilizations[row] if row >= 0 else -1,
					profits[row] if row >= 0 else -1,
					reasons[row] if row >= 0 else -1,
				],
			row >= 0 and pressures[row] == 65536 and
			utilizations[row] == 65536 and profits[row] > 0)
		_expect("greenfield bullion candidate uses face-value support: %s" % type_name,
			row >= 0 and row < quota_daily.size() and row < monetary_units.size() and
			row < candidate_slots.size() and row < expected_monetary_revenue.size() and
			quota_daily[row] == 0 and monetary_units[row] == 0 and candidate_slots[row] == 0 and
			expected_monetary_revenue[row] >= 0)
		if row >= 0 and row < expected_monetary_revenue.size():
			combined_expected_revenue += int(expected_monetary_revenue[row])
	_expect("gold and silver greenfield forecasts use independent face-value receipts",
		combined_expected_revenue >= 0)
	_expect("bullion-entry review conserves exactly",
		int(review.get("population_error", 1)) == 0 and
		int(review.get("money_error", 1)) == 0 and
		int(review.get("goods_error", 1)) == 0)

func _test_technology_gating(compiled: Dictionary, native_catalog: Dictionary) -> void:
	var ext := _new_ext(compiled)
	_configure_modifiers(ext)
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.market_runtime_mode = "ACTIVE"
	_expect("stone-start runtime configures", bool(ext.configure_economy(
		native_catalog, profile, 1, 2201).get("ok", false)))
	var signatures: PackedStringArray = compiled.signature_keys
	_expect("stone-start runtime bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([
			signatures.find("forager|default"), signatures.find("merchant|default")]),
		"population": PackedInt64Array([10, 10]),
		"funds": PackedInt64Array([1000000, 1000000]),
	}, {}).get("ok", false)))
	var goods: PackedStringArray = compiled.good_ids
	var types: PackedStringArray = compiled.building_type_ids
	var country_summary: Dictionary = ext.get_country_cell_summary(0)
	var initial_technologies: Dictionary = ext.get_country_snapshot(country_summary.country_handle)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var demand_indices: PackedInt32Array = population.get(
		"demand_good_indices", PackedInt32Array())
	var demand_quantities: PackedInt64Array = population.get(
		"demand_per_capita_daily", PackedInt64Array())
	var good_technology_available: PackedByteArray = market.get(
		"good_technology_available", PackedByteArray())
	var demand_uses_only_discovered_goods := good_technology_available.size() == goods.size()
	var locked_demand_goods := PackedStringArray()
	for demand_cursor in range(demand_indices.size()):
		var good_index := int(demand_indices[demand_cursor])
		var quantity := int(demand_quantities[demand_cursor]) \
			if demand_cursor < demand_quantities.size() else 0
		if quantity <= 0:
			continue
		if good_index < 0 or good_index >= good_technology_available.size() \
				or good_technology_available[good_index] == 0:
			demand_uses_only_discovered_goods = false
			if good_index >= 0 and good_index < goods.size():
				locked_demand_goods.append(String(goods[good_index]))
	_expect("stone-start demand excludes undiscovered goods",
		demand_uses_only_discovered_goods and locked_demand_goods.is_empty())
	var advanced_type := types.find("subsistence_farm")
	var early_gold_type := types.find("placer_gold_working")
	var early_silver_type := types.find("surface_silver_working")
	var advanced_technology := _building_technology_id(compiled, advanced_type)
	_expect("stone start unlocks hunting and gathering",
		(initial_technologies.technology_ids as PackedStringArray).has("tech.hunting") and
		(initial_technologies.technology_ids as PackedStringArray).has("tech.gathering"))
	_expect("post-industrial technology starts locked",
		not (initial_technologies.technology_ids as PackedStringArray).has("tech.autonomous_systems"))
	_expect("stone start hides legacy modern goods but exposes gathered food",
		(market.good_technology_available as PackedByteArray)[goods.find("computers")] == 0 and
		(market.good_technology_available as PackedByteArray)[goods.find("gathered_plants")] == 1)
	_expect("stone start keeps unresearched bullion workings unavailable",
		early_gold_type >= 0 and early_silver_type >= 0 and
		(buildings.building_technology_available as PackedByteArray)[early_gold_type] == 0 and
		(buildings.building_technology_available as PackedByteArray)[early_silver_type] == 0)
	_expect("unresearched agrarian building is unavailable",
		advanced_type >= 0 and
		(buildings.building_technology_available as PackedByteArray)[advanced_type] == 0)
	var profession_catalog: PackedStringArray = compiled.get(
		"profession_ids", PackedStringArray())
	var owner_professions: PackedInt32Array = compiled.get(
		"building_owner_profession_ids", PackedInt32Array())
	var employee_offsets: PackedInt32Array = compiled.get(
		"building_employee_offsets", PackedInt32Array())
	var employee_professions: PackedInt32Array = compiled.get(
		"building_employee_profession_ids", PackedInt32Array())
	var type_available: PackedByteArray = buildings.get(
		"building_technology_available", PackedByteArray())
	var hired := {}
	for type_index in range(mini(types.size(), type_available.size())):
		if int(type_available[type_index]) == 0:
			continue
		if type_index < owner_professions.size():
			var owner_id := int(owner_professions[type_index])
			if owner_id >= 0 and owner_id < profession_catalog.size():
				hired[String(profession_catalog[owner_id])] = true
		if type_index + 1 >= employee_offsets.size():
			continue
		for role in range(int(employee_offsets[type_index]),
				int(employee_offsets[type_index + 1])):
			if role < 0 or role >= employee_professions.size():
				continue
			var employee_id := int(employee_professions[role])
			if employee_id >= 0 and employee_id < profession_catalog.size():
				hired[String(profession_catalog[employee_id])] = true
	_expect("stone start hides locked professions from family behavior",
		bool(hired.get("forager", false))
		and not bool(hired.get("ai_researcher", false))
		and not bool(hired.get("data_scientist", false)))
	_grant_building_technology(ext, compiled, advanced_type, 1, 1)
	_expect("economy observes the committed technology epoch",
		bool(_run_day(ext, 1).get("done", false)))
	var unlocked: Dictionary = ext.get_country_snapshot(country_summary.country_handle)
	var unlocked_buildings: Dictionary = ext.get_building_cell_snapshot(0)
	_expect("technology grant becomes committed cell state",
		advanced_technology != "" and
		(unlocked.technology_ids as PackedStringArray).has(advanced_technology))
	_expect("granted technology unlocks tagged building",
		advanced_technology != "" and
		(unlocked.technology_ids as PackedStringArray).has(advanced_technology) and
		(unlocked_buildings.building_technology_available as PackedByteArray)[advanced_type] == 1)

	# early_knowledge_institution is the production unlock that previously showed
	# 「技术停用」when Country worker AUTH left the sync technology bitset stale.
	# Live building_technology_available must follow has_technology(), which pins
	# country_asset_snapshot under worker authority (same as copy_economy_snapshot).
	var knowledge_type := types.find("early_knowledge_institution")
	_expect("early knowledge institution is catalogued", knowledge_type >= 0)
	_expect("early knowledge starts locked without the institution tech",
		knowledge_type >= 0 and
		(buildings.building_technology_available as PackedByteArray)[knowledge_type] == 0)
	var knowledge_technology := _building_technology_id(compiled, knowledge_type)
	_grant_building_technology(ext, compiled, knowledge_type, 2, 2)
	_expect("economy observes the knowledge-institution epoch",
		bool(_run_day(ext, 2).get("done", false)))
	var knowledge_buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var knowledge_country: Dictionary = ext.get_country_snapshot(
		country_summary.country_handle)
	_expect("early knowledge technology becomes committed",
		knowledge_technology != "" and
		(knowledge_country.technology_ids as PackedStringArray).has(knowledge_technology))
	_expect("early knowledge technology unlocks the institution building",
		knowledge_type >= 0 and
		(knowledge_buildings.building_technology_available as PackedByteArray)[
			knowledge_type] == 1)


func _test_upgrade_gating(compiled: Dictionary, native_catalog: Dictionary) -> void:
	var ext := _new_ext(compiled)
	_configure_modifiers(ext)
	var starting_technologies := PackedStringArray()
	var starting_seen := {}
	var technology_ids: PackedStringArray = compiled.technology_ids
	for technology_id in ["tech.gathering", "tech.weaving"]:
		_collect_technology_closure(compiled, technology_ids.find(technology_id),
			starting_seen, starting_technologies)
	_expect("upgrade test country configures", bool(ext.configure_country(
		native_catalog, {
			"country_runtime_mode": "ACTIVE",
			"starting_technology_ids": starting_technologies,
		}, 1, 2202).get("ok", false)))
	_expect("upgrade test country bootstraps", bool(ext.bootstrap_country(
		{}, PackedByteArray([0])).get("ok", false)))
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.market_runtime_mode = "ACTIVE"
	_expect("upgrade test runtime configures", bool(ext.configure_economy(
		native_catalog, profile, 1, 2202).get("ok", false)))
	var signatures: PackedStringArray = compiled.signature_keys
	var forager := signatures.find("forager|default")
	var artisan := signatures.find("artisan|default")
	var farmer := signatures.find("subsistence_farmer|default")
	var merchant := signatures.find("merchant|default")
	var goods: PackedStringArray = compiled.good_ids
	var construction_stock := PackedInt64Array()
	construction_stock.resize(goods.size())
	construction_stock.fill(0)
	construction_stock[goods.find("logs")] = 1000000
	construction_stock[goods.find("bast_fiber")] = 1000000
	_expect("upgrade test population bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([forager, artisan, farmer, merchant]),
		"population": PackedInt64Array([4, 4, 4, 4]),
		"funds": PackedInt64Array([10000000, 10000000, 10000000, 10000000]),
	}, {"stock": construction_stock}).get("ok", false)))
	var types: PackedStringArray = compiled.building_type_ids
	var gathering := types.find("gathering_ground")
	var early_farm := types.find("subsistence_farm")
	var guild_farm := types.find("three_field_smallholding")
	var steam_farm := types.find("improved_smallholding")
	var early_weaving := types.find("household_weaving_shelter")
	var pottery_weaving := types.find("household_loom")
	var guild_weaving := types.find("cottage_weaving")
	var steam_weaving := types.find("improved_domestic_loom")
	var forager_handle := _handle_for_signature(ext.get_population_cell_snapshot(0), forager)
	_expect("stone tier build command queues", bool(ext.submit_economy_commands(
		_build_command(0, 1, forager_handle, gathering)).get("ok", false)))
	var stone_report := _run_day(ext, 0)
	var stone_buildings: Dictionary = ext.get_building_cell_snapshot(0)
	_expect("stone tier builds before replacement",
		int(stone_report.get("rejected_commands", 0)) == 0 and
		_building_count(stone_buildings, gathering) == 1)
	var first_production_report := _run_day(ext, 5)
	stone_buildings = ext.get_building_cell_snapshot(0)
	_expect("zero-day construction produces from the following cycle",
		_building_last_output(stone_buildings, gathering) > 0)

	# Expected highest tiers come from the catalog tiers of the buildings this
	# test has unlocked so far; the runtime derives them from country state.
	var unlocked_types := PackedInt32Array([gathering, early_farm, early_weaving, pottery_weaving])
	_grant_building_technologies(ext, compiled, PackedInt32Array([
		early_farm, early_weaving, pottery_weaving]), 10, 1)
	# Employment migration may replace the cohort slot and therefore its
	# generation-tagged handle; commands must target the current owner handle.
	forager_handle = _handle_for_signature(ext.get_population_cell_snapshot(0), forager)
	_expect("unlocked stone build command remains queueable", bool(
		ext.submit_economy_commands(_build_command(11, 3, forager_handle, gathering)).get("ok", false)))
	var pottery_report := _run_day(ext, 11)
	var pottery_buildings: Dictionary = ext.get_building_cell_snapshot(0)
	_expect("higher technology adds choices instead of banning old construction",
		int(pottery_report.get("rejected_commands", 0)) == 0)
	_expect("new stone building and existing asset both keep producing",
		_building_count(pottery_buildings, gathering) >= 2 and
		_building_last_output(pottery_buildings, gathering) > 0)
	_expect("all unlocked pottery-era family tiers remain constructible",
		_tier_state(pottery_buildings, gathering, _unlocked_family_tier(compiled, unlocked_types, gathering), true) and
		_tier_state(pottery_buildings, early_farm, _unlocked_family_tier(compiled, unlocked_types, early_farm), true) and
		_tier_state(pottery_buildings, early_weaving, _unlocked_family_tier(compiled, unlocked_types, early_weaving), true) and
		_tier_state(pottery_buildings, pottery_weaving, _unlocked_family_tier(compiled, unlocked_types, pottery_weaving), true))

	unlocked_types.append_array(PackedInt32Array([guild_farm, guild_weaving]))
	_grant_building_technologies(ext, compiled, PackedInt32Array([
		guild_farm, guild_weaving]), 15, 4)
	_run_day(ext, 15)
	var guild_buildings: Dictionary = ext.get_building_cell_snapshot(0)
	_expect("guild tier extends construction choices without deleting old assets",
		_tier_state(guild_buildings, early_farm, _unlocked_family_tier(compiled, unlocked_types, early_farm), true) and
		_tier_state(guild_buildings, guild_farm, _unlocked_family_tier(compiled, unlocked_types, guild_farm), true) and
		_tier_state(guild_buildings, pottery_weaving, _unlocked_family_tier(compiled, unlocked_types, pottery_weaving), true) and
		_tier_state(guild_buildings, guild_weaving, _unlocked_family_tier(compiled, unlocked_types, guild_weaving), true) and
		_building_count(guild_buildings, gathering) >= 2)

	unlocked_types.append_array(PackedInt32Array([steam_farm, steam_weaving]))
	_grant_building_technologies(ext, compiled, PackedInt32Array([
		steam_farm, steam_weaving]), 20, 6)
	_run_day(ext, 20)
	var steam_buildings: Dictionary = ext.get_building_cell_snapshot(0)
	_expect("steam tier joins the constructible subsistence choices",
		_tier_state(steam_buildings, guild_farm, _unlocked_family_tier(compiled, unlocked_types, guild_farm), true) and
		_tier_state(steam_buildings, steam_farm, _unlocked_family_tier(compiled, unlocked_types, steam_farm), true) and
		_tier_state(steam_buildings, guild_weaving, _unlocked_family_tier(compiled, unlocked_types, guild_weaving), true) and
		_tier_state(steam_buildings, steam_weaving, _unlocked_family_tier(compiled, unlocked_types, steam_weaving), true))

	_grant_technology(ext, compiled, "tech.autonomous_systems", 25, 8)
	_run_day(ext, 25)
	var post_industrial: Dictionary = ext.get_building_cell_snapshot(0)
	_expect("post-industrial technology adds no subsistence tier beyond steam",
		_tier_state(post_industrial, steam_farm, _unlocked_family_tier(compiled, unlocked_types, steam_farm), true) and
		_tier_state(post_industrial, steam_weaving, _unlocked_family_tier(compiled, unlocked_types, steam_weaving), true) and
		_max_family_tier(post_industrial, "subsistence_food") ==
			_max_family_tier(steam_buildings, "subsistence_food") and
		_max_family_tier(post_industrial, "household_cloth") ==
			_max_family_tier(steam_buildings, "household_cloth"))
	_expect("upgrade cycles conserve all ledgers",
		int(stone_report.get("population_error", 1)) == 0 and
		int(first_production_report.get("population_error", 1)) == 0 and
		int(pottery_report.get("population_error", 1)) == 0 and
		int(pottery_report.get("money_error", 1)) == 0 and
		int(pottery_report.get("goods_error", 1)) == 0)


func _building_technology_id(compiled: Dictionary, type_id: int) -> String:
	var ids := _building_unlock_technologies(compiled, type_id)
	return String(ids[0]) if not ids.is_empty() else ""


## A building is available when one dependency branch holds: its direct
## technology plus every required technology, and for each operating
## dependency group (inputs, outputs, resources) at least one accepted tag.
## Construction-good groups do not gate availability.  Returns the first
## branch's technologies plus the first tag of each group the branch leaves open.
func _building_unlock_technologies(compiled: Dictionary, type_id: int) -> PackedStringArray:
	var result := PackedStringArray()
	var technologies: PackedStringArray = compiled.technology_ids
	var branch_offsets: PackedInt32Array = compiled.building_dependency_branch_offsets
	if type_id < 0 or type_id + 1 >= branch_offsets.size() \
			or int(branch_offsets[type_id]) >= int(branch_offsets[type_id + 1]):
		return result
	var branch := int(branch_offsets[type_id])
	var branch_technology_offsets: PackedInt32Array = \
		compiled.building_dependency_branch_technology_offsets
	var branch_technologies: PackedInt32Array = compiled.building_dependency_branch_technologies
	for edge in range(branch_technology_offsets[branch], branch_technology_offsets[branch + 1]):
		var technology_id := String(technologies[branch_technologies[edge]])
		if not result.has(technology_id):
			result.append(technology_id)
	var group_offsets: PackedInt32Array = compiled.building_dependency_branch_group_offsets
	var kinds = compiled.building_dependency_kinds
	var tag_offsets: PackedInt32Array = compiled.building_dependency_tag_offsets
	var tags: PackedInt32Array = compiled.building_dependency_tags
	for group in range(group_offsets[branch], group_offsets[branch + 1]):
		if int(kinds[group]) == 1 or tag_offsets[group] >= tag_offsets[group + 1]:
			continue
		var satisfied := false
		for edge in range(tag_offsets[group], tag_offsets[group + 1]):
			satisfied = satisfied or result.has(String(technologies[tags[edge]]))
		if not satisfied:
			result.append(String(technologies[tags[tag_offsets[group]]]))
	return result


func _grant_building_technology(ext: Object, compiled: Dictionary, type_id: int,
		day: int, sequence: int) -> void:
	_grant_building_technologies(ext, compiled, PackedInt32Array([type_id]), day, sequence)


func _grant_building_technologies(ext: Object, compiled: Dictionary,
		type_ids: PackedInt32Array, day: int, sequence: int) -> void:
	var technology_ids := PackedStringArray()
	for type_id in type_ids:
		for technology_id in _building_unlock_technologies(compiled, type_id):
			if not technology_ids.has(technology_id):
				technology_ids.append(technology_id)
	_grant_technologies(ext, compiled, technology_ids, day, sequence)


func _grant_technology(ext: Object, compiled: Dictionary, technology_id: String,
		day: int, sequence: int) -> void:
	_grant_technologies(ext, compiled, PackedStringArray([technology_id]), day, sequence)


func _grant_technologies(ext: Object, compiled: Dictionary,
		technology_ids: PackedStringArray, day: int, sequence: int) -> void:
	var country: Dictionary = ext.get_country_cell_summary(0)
	var technologies: PackedStringArray = compiled.technology_ids
	var requested := technology_ids.duplicate()
	var closure := PackedStringArray()
	var seen := {}
	for technology_id in technology_ids:
		_collect_technology_closure(compiled, technologies.find(technology_id), seen, closure)
	technology_ids = closure
	var pending_day := maxi(0, day - 1)
	var count := technology_ids.size()
	var opcodes := PackedInt32Array()
	var effective_days := PackedInt64Array()
	var sequences := PackedInt64Array()
	var target_handles := PackedInt64Array()
	var cell_indices := PackedInt32Array()
	var technology_indices := PackedInt32Array()
	var negative_i32 := PackedInt32Array()
	var zero_i32 := PackedInt32Array()
	var zero_i64 := PackedInt64Array()
	var empty_strings := PackedStringArray()
	for index in range(count):
		opcodes.append(4)
		effective_days.append(pending_day)
		sequences.append(sequence + index)
		target_handles.append(country.country_handle)
		cell_indices.append(-1)
		technology_indices.append(technologies.find(technology_ids[index]))
		negative_i32.append(-1)
		zero_i32.append(0)
		zero_i64.append(0)
		empty_strings.append("")
	var queued: Dictionary = ext.submit_country_commands({
		"opcodes": opcodes,
		"effective_days": effective_days,
		"sequences": sequences,
		"target_handles": target_handles,
		"cell_indices": cell_indices,
		"aux_i32": technology_indices,
		"domain_i32": negative_i32,
		"position_i32": negative_i32,
		"weight0_bp": zero_i32,
		"weight1_bp": zero_i32,
		"weight2_bp": zero_i32,
		"weight3_bp": zero_i32,
		"value_i64": zero_i64,
		"stable_ids": empty_strings,
		"display_names": empty_strings,
	})
	var label := ",".join(requested)
	_expect("technology grant queues: %s" % label, bool(queued.get("ok", false)))
	_expect("technology grant enters pending state: %s" % label,
		bool(ext.run_country_slice({"day_index": pending_day}).get("done", false)))
	if day > pending_day:
		_expect("technology grant activates next day: %s" % label,
			bool(ext.run_country_slice({"day_index": day}).get("done", false)))


func _collect_technology_closure(compiled: Dictionary, technology_index: int,
		seen: Dictionary, out: PackedStringArray) -> void:
	if technology_index < 0 or seen.has(technology_index):
		return
	seen[technology_index] = true
	var offsets: PackedInt32Array = compiled.technology_prerequisite_offsets
	var prerequisites: PackedInt32Array = compiled.technology_prerequisites
	for edge in range(offsets[technology_index], offsets[technology_index + 1]):
		_collect_technology_closure(compiled, int(prerequisites[edge]), seen, out)
	out.append(String((compiled.technology_ids as PackedStringArray)[technology_index]))


func _build_command(day: int, sequence: int, owner_handle: int, type_id: int) -> Dictionary:
	return {
		"opcodes": PackedInt32Array([10]),
		"effective_days": PackedInt64Array([day]),
		"sequences": PackedInt64Array([sequence]),
		"target_handles": PackedInt64Array([owner_handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([type_id]),
		"i64_0": PackedInt64Array([1]),
		"i64_1": PackedInt64Array([0]),
	}


func _handle_for_signature(snapshot: Dictionary, signature_id: int) -> int:
	var signatures: PackedInt32Array = snapshot.get("signature_ids", PackedInt32Array())
	var handles: PackedInt64Array = snapshot.get("handles", PackedInt64Array())
	var row := signatures.find(signature_id)
	return int(handles[row]) if row >= 0 and row < handles.size() else 0


func _building_count(snapshot: Dictionary, type_id: int) -> int:
	var counts: PackedInt64Array = snapshot.get("building_counts_by_type", PackedInt64Array())
	return int(counts[type_id]) if type_id >= 0 and type_id < counts.size() else 0


func _building_last_output(snapshot: Dictionary, type_id: int) -> int:
	var group_types: PackedInt32Array = snapshot.get("group_type_ids", PackedInt32Array())
	var outputs: PackedInt64Array = snapshot.get("last_output", PackedInt64Array())
	var group := group_types.find(type_id)
	return int(outputs[group]) if group >= 0 and group < outputs.size() else 0


func _tier_state(snapshot: Dictionary, type_id: int, highest_tier: int,
		constructible: bool) -> bool:
	var highest: PackedInt32Array = snapshot.get(
		"building_highest_available_tiers", PackedInt32Array())
	var available: PackedByteArray = snapshot.get(
		"building_construction_available", PackedByteArray())
	return type_id >= 0 and type_id < highest.size() and type_id < available.size() \
		and int(highest[type_id]) == highest_tier \
		and bool(available[type_id]) == constructible


func _unlocked_family_tier(compiled: Dictionary, unlocked_types: PackedInt32Array,
		type_id: int) -> int:
	var families: PackedInt32Array = compiled.building_upgrade_family_indices
	var tiers: PackedInt32Array = compiled.building_upgrade_tiers
	if type_id < 0 or type_id >= families.size() or int(families[type_id]) < 0:
		return 0
	var highest := 0
	for unlocked in unlocked_types:
		if int(families[unlocked]) == int(families[type_id]):
			highest = maxi(highest, int(tiers[unlocked]))
	return highest


func _max_family_tier(snapshot: Dictionary, family_id: String) -> int:
	var family_ids: PackedStringArray = snapshot.get(
		"building_upgrade_family_ids", PackedStringArray())
	var family_indices: PackedInt32Array = snapshot.get(
		"building_upgrade_family_indices", PackedInt32Array())
	var tiers: PackedInt32Array = snapshot.get("building_upgrade_tiers", PackedInt32Array())
	var family := family_ids.find(family_id)
	var maximum := 0
	for type_id in range(family_indices.size()):
		if family_indices[type_id] == family and type_id < tiers.size():
			maximum = maxi(maximum, int(tiers[type_id]))
	return maximum

## Technologies that carry a Modifier stay pending until the Modifier runtime
## applies them, so grant tests need it configured. Same setup as
## family_runtime_test: keep the legacy economy writer so build commands work.
func _configure_modifiers(ext: Object) -> void:
	var modifier_catalog: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	modifier_catalog.erase("ok")
	ext.configure_modifiers(modifier_catalog, 1)
	ext.start_runtime_worker({"simulation_thread_mode": "OFF", "economy_production_writer": "compact_slice"})


func _new_ext(catalog: Dictionary) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	var scalar := PackedFloat32Array([0.5])
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_temp_365d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(sid, 0, scalar)
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation", &"cell_is_water",
			&"cell_has_river", &"cell_weather_type", &"cell_cover"]:
		var sid: int = ext.register_component(slot_name, 2, 1, false)
		ext.write_u8_range(sid, 0, PackedByteArray([0]))
	var resources: PackedStringArray = catalog.building_resource_ids
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var extra_slots: PackedStringArray = catalog.building_resource_extra_slots
	for i in range(resources.size()):
		var reserve_sid: int = ext.register_component(StringName(reserve_slots[i]), 0, 1, false)
		var extra_sid: int = ext.register_component(StringName(extra_slots[i]), 0, 1, false)
		var reserve := 1000000.0
		ext.write_f32_range(reserve_sid, 0, PackedFloat32Array([reserve]))
		ext.write_f32_range(extra_sid, 0, PackedFloat32Array([0.0]))
	return ext

func _run_day(ext: Object, day: int) -> Dictionary:
	var report := {}
	for slice in range(512):
		report = ext.run_economy_slice({"day_index": day, "tick_index": day * 1000 + slice})
		if bool(report.get("done", false)): return report
	return report

func _good_value(snapshot: Dictionary, column: String, good_id: String) -> int:
	var index := (snapshot.good_ids as PackedStringArray).find(good_id)
	return int((snapshot[column] as PackedInt64Array)[index]) if index >= 0 else 0
