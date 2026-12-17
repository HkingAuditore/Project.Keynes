extends SceneTree

const Catalog = preload("res://scripts/economy/economy_catalog.gd")
const Country = preload("res://tests/country/country_test_helper.gd")

var checks := 0
var failures := 0


func _init() -> void:
	var catalog: Dictionary = Catalog.compile_native_catalog()
	_expect("catalog compiles", bool(catalog.get("ok", false)))
	catalog.erase("ok")
	# The default starting regime blocks private investment. Run the
	# comparison under the council, with the same catalog of recipes.
	catalog.political_regime_ids = PackedStringArray(["local_council"])
	catalog.political_regime_capability_bits = PackedInt32Array([0])
	catalog.political_regime_required_technology_ids = PackedStringArray([""])
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	_test_unit_cost_symmetry_and_in_kind_incumbent(catalog, profile)
	_test_npv_ranking_and_driver_dedup(catalog, profile)
	_test_small_upkeep_and_cash_burning_zombie_suspends(catalog, profile)
	_test_monetary_good_offered_supply_refused_for_goldsmith(catalog, profile)
	_test_merchant_post_retains_second_merchant_and_cold_loads(catalog, profile)
	_test_ownerless_employer_building_does_not_hire_or_accrue_wages(catalog, profile)
	print("industrial upgrade investment regression: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _test_unit_cost_symmetry_and_in_kind_incumbent(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	profile.family_runtime_mode = "OFF"
	profile.merchant_market_making_days_q16 = 1966080
	var ids: PackedStringArray = catalog.building_type_ids
	var hide_shelter := ids.find("hide_scraping_shelter")
	var tailor_shop := ids.find("tailor_shop")
	var deadwood := ids.find("deadwood_gathering_camp")
	var logging_camp := ids.find("timber_collector")
	var blocking_good := _blocking_good(catalog)
	_block_construction_except(catalog, PackedInt32Array([tailor_shop, logging_camp]), blocking_good)
	var ext := _configured(catalog, profile, 9301)
	_seed_all_reserves(ext, catalog, 1000000000.0)
	var sigs: PackedStringArray = catalog.signature_keys
	var apprentice := sigs.find("apprentice|default")
	var forager := sigs.find("forager|default")
	var artisan := sigs.find("artisan|default")
	var manager := sigs.find("manager|default")
	var merchant := sigs.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000000)
	stock[goods.find("clothing")] = 0
	stock[goods.find("logs")] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([apprentice, forager, artisan, manager, merchant]),
		"population": PackedInt64Array([160, 40, 32, 20, 4]),
		"funds": PackedInt64Array([50000000, 10000000, 5000000000, 10000000, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([hide_shelter, deadwood]),
		"building_owner_signature_ids": PackedInt32Array([artisan, forager]),
		"building_counts": PackedInt64Array([12, 10]),
	})
	_expect("symmetry fixture bootstraps (%s)" % str(boot), bool(boot.get("ok", false)))
	ext.set_economy_inspector_trace_cell(0)
	var report := {}
	for day in range(3):
		report = _run_day(ext, day)
	var snap: Dictionary = ext.get_building_cell_snapshot(0)
	var cand_types: PackedInt32Array = snap.get("investment_candidate_type_ids", PackedInt32Array())
	var ch_costs: PackedInt64Array = snap.get("investment_candidate_challenger_unit_cost", PackedInt64Array())
	var inc_costs: PackedInt64Array = snap.get("investment_candidate_incumbent_unit_cost", PackedInt64Array())
	var stealables: PackedInt64Array = snap.get("investment_candidate_stealable", PackedInt64Array())
	var tailor_row := cand_types.find(tailor_shop)
	var log_row := cand_types.find(logging_camp)
	_expect("tailor_shop challenger computes lower unit cost than self-employed hide_scraping_shelter",
		tailor_row >= 0 and ch_costs[tailor_row] > 0 and inc_costs[tailor_row] > ch_costs[tailor_row]
		and stealables[tailor_row] > 0)
	_expect("self-retaining deadwood_gathering_camp still registers positive incumbent unit cost",
		log_row >= 0 and inc_costs[log_row] > 0)
	_expect("symmetry fixture conserves ledgers",
		int(report.get("money_error", 1)) == 0 and int(report.get("goods_error", 1)) == 0)


func _test_npv_ranking_and_driver_dedup(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	profile.family_runtime_mode = "OFF"
	profile.merchant_market_making_days_q16 = 1966080
	profile.investment_portfolio_max_types = 4
	profile.investment_review_days = 5
	var ids: PackedStringArray = catalog.building_type_ids
	var primitive_clay := ids.find("primitive_clay_pit")
	var clay_collector := ids.find("clay_collector")
	var hide_shelter := ids.find("hide_scraping_shelter")
	var tailor_shop := ids.find("tailor_shop")
	var blocking_good := _blocking_good(catalog)
	_block_construction_except(catalog, PackedInt32Array([
		primitive_clay, clay_collector, hide_shelter, tailor_shop]), blocking_good)
	var goods: PackedStringArray = catalog.good_ids
	var clay_good := goods.find("clay")
	var clothing_good := goods.find("clothing")
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	prices[clay_good] = int((catalog.good_reference_max_price as PackedInt32Array)[clay_good])
	prices[clothing_good] = int((catalog.good_reference_max_price as PackedInt32Array)[clothing_good])
	catalog.good_default_price = prices
	var ext := _configured(catalog, profile, 9302)
	_seed_all_reserves(ext, catalog, 1000000000.0)
	var sigs: PackedStringArray = catalog.signature_keys
	var industrialist := sigs.find("industrialist|default")
	var artisan := sigs.find("artisan|default")
	var forager := sigs.find("forager|default")
	var miner := sigs.find("miner|default")
	var apprentice := sigs.find("apprentice|default")
	var industrial_worker := sigs.find("industrial_worker|default")
	var manager := sigs.find("manager|default")
	var merchant := sigs.find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000000)
	stock[clay_good] = 0
	stock[clothing_good] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			industrialist, artisan, forager, miner, apprentice, industrial_worker, manager, merchant]),
		"population": PackedInt64Array([50, 50, 200, 1500, 1000, 1000, 200, 20]),
		"funds": PackedInt64Array([
			50000000000, 50000000000, 500000000, 500000000, 500000000, 500000000, 500000000, 20000000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array(),
		"building_type_ids": PackedInt32Array(),
		"building_owner_signature_ids": PackedInt32Array(),
		"building_counts": PackedInt64Array(),
	})
	_expect("npv fixture bootstraps (%s)" % str(boot), bool(boot.get("ok", false)))
	ext.set_economy_inspector_trace_cell(0)
	var report := {}
	var built_types: Array[int] = []
	for day in range(8):
		report = _run_day(ext, day)
		var snap: Dictionary = ext.get_building_cell_snapshot(0)
		for tid in snap.get("construction_type_ids", PackedInt32Array()) as PackedInt32Array:
			if not built_types.has(int(tid)):
				built_types.append(int(tid))
		for tid in snap.get("group_type_ids", PackedInt32Array()) as PackedInt32Array:
			if not built_types.has(int(tid)):
				built_types.append(int(tid))
	_expect("higher-NPV clay_collector beats low-capex primitive_clay_pit",
		built_types.has(clay_collector) and not built_types.has(primitive_clay))
	_expect("higher-NPV tailor_shop beats low-capex hide_scraping_shelter",
		built_types.has(tailor_shop) and not built_types.has(hide_shelter))
	_expect("npv fixture conserves ledgers",
		int(report.get("money_error", 1)) == 0 and int(report.get("goods_error", 1)) == 0)


func _test_small_upkeep_and_cash_burning_zombie_suspends(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.building_severe_loss_cycles = 3
	profile.family_runtime_mode = "OFF"
	profile.investment_max_growth_share_q16 = 0
	var ids: PackedStringArray = catalog.building_type_ids
	var adobe_id := ids.find("adobe_yard")
	var goods: PackedStringArray = catalog.good_ids
	var adobe_good := goods.find("adobe_brick")
	_minimize_household_good_demand(catalog, adobe_good)
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var max_prices: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	prices[adobe_good] = 1
	max_prices[adobe_good] = 1
	catalog.good_default_price = prices
	catalog.good_reference_max_price = max_prices
	var ext := _configured(catalog, profile, 9303)
	_seed_all_reserves(ext, catalog, 1000000000.0)
	var sigs: PackedStringArray = catalog.signature_keys
	var artisan := sigs.find("artisan|default")
	var merchant := sigs.find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(100000000)
	stock[adobe_good] = 100000000000
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([artisan, merchant]),
		"population": PackedInt64Array([2, 1]),
		"funds": PackedInt64Array([100000000, 100000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([adobe_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("zombie fixture bootstraps", bool(boot.get("ok", false)))
	var suspended := false
	var report := {}
	for day in range(6):
		report = _run_day(ext, day)
		var snap: Dictionary = ext.get_building_cell_snapshot(0)
		var grp := (snap.group_type_ids as PackedInt32Array).find(adobe_id)
		if grp >= 0 and int((snap.operating_state as PackedByteArray)[grp]) == 1:
			suspended = true
			break
	_expect("cash-burning non-survival workshop with small upkeep suspends instead of staying zombie",
		suspended)
	_expect("zombie fixture conserves ledgers",
		int(report.get("money_error", 1)) == 0 and int(report.get("goods_error", 1)) == 0)


func _test_monetary_good_offered_supply_refused_for_goldsmith(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	profile.family_runtime_mode = "OFF"
	profile.merchant_market_making_days_q16 = 1966080
	var ids: PackedStringArray = catalog.building_type_ids
	var gold_mine := ids.find("gold_mine")
	var goldsmith := ids.find("goldsmith_workshop")
	_block_construction_except(catalog, PackedInt32Array([goldsmith]), _blocking_good(catalog))
	var ext := _configured(catalog, profile, 9304)
	_seed_all_reserves(ext, catalog, 1000000000.0)
	var sigs: PackedStringArray = catalog.signature_keys
	var miner := sigs.find("miner|default")
	var industrialist := sigs.find("industrialist|default")
	var artisan := sigs.find("artisan|default")
	var manager := sigs.find("manager|default")
	var merchant := sigs.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var gold_good := goods.find("gold")
	var jewelry_good := goods.find("jewelry")
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000000)
	stock[gold_good] = 0
	if jewelry_good >= 0:
		stock[jewelry_good] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([industrialist, miner, artisan, manager, merchant]),
		"population": PackedInt64Array([10, 80, 20, 10, 4]),
		"funds": PackedInt64Array([
			5000000000, 50000000, 5000000000, 50000000, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([gold_mine]),
		"building_owner_signature_ids": PackedInt32Array([industrialist]),
		"building_counts": PackedInt64Array([2]),
	})
	_expect("monetary-input fixture bootstraps", bool(boot.get("ok", false)))
	ext.set_economy_inspector_trace_cell(0)
	var report := {}
	for day in range(4):
		report = _run_day(ext, day)
	var snap: Dictionary = ext.get_building_cell_snapshot(0)
	var cand_types: PackedInt32Array = snap.get("investment_candidate_type_ids", PackedInt32Array())
	var cand_rejects: PackedInt32Array = snap.get("investment_candidate_rejection_reasons", PackedInt32Array())
	var pending: PackedInt32Array = snap.get("construction_type_ids", PackedInt32Array())
	var smith_row := cand_types.find(goldsmith)
	var cand_profits: PackedInt64Array = snap.get("investment_candidate_projected_profit_per_day", PackedInt64Array())
	_expect("goldsmith_workshop is refused when minted gold stock is zero despite gold_mine output",
		pending.find(goldsmith) < 0 and smith_row >= 0
		and int(cand_rejects[smith_row]) in [5, 8]
		and int(cand_profits[smith_row]) <= 0)
	_expect("monetary-input fixture conserves ledgers",
		int(report.get("money_error", 1)) == 0 and int(report.get("goods_error", 1)) == 0)


func _test_merchant_post_retains_second_merchant_and_cold_loads(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.family_runtime_mode = "OFF"
	profile.investment_max_growth_share_q16 = 0
	var ids: PackedStringArray = catalog.building_type_ids
	var post_id := ids.find("early_merchant_post")
	var gathering_id := ids.find("gathering_ground")
	var ext := _configured(catalog, profile, 9305)
	_seed_all_reserves(ext, catalog, 1000000000.0)
	var sigs: PackedStringArray = catalog.signature_keys
	var merchant := sigs.find("merchant|default")
	var forager := sigs.find("forager|default")
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(100000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([merchant, forager]),
		"population": PackedInt64Array([2, 200]),
		"funds": PackedInt64Array([1000000000, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([post_id, gathering_id]),
		"building_owner_signature_ids": PackedInt32Array([merchant, forager]),
		"building_counts": PackedInt64Array([2, 220]),
		"building_owner_fill": PackedInt64Array([2, 200]),
	})
	_expect("merchant-post fixture bootstraps", bool(boot.get("ok", false)))
	# Warm up demand_ema over 2 days, then capture checkpoint and compare hot vs cold.
	for day in range(2):
		_run_day(ext, day)
	var cap: Dictionary = ext.capture_economy_ecp2(0)
	_expect("merchant-post ECP2 captures", bool(cap.get("ok", false)))
	var country_chunks: Array[PackedByteArray] = []
	_expect("merchant-post PKCN save begins", bool(ext.begin_country_save(4096).get("ok", false)))
	while true:
		var chunk: PackedByteArray = ext.read_country_save_chunk(4096)
		if chunk.is_empty():
			break
		country_chunks.append(chunk)
	_expect("merchant-post PKCN save completes", bool(ext.end_country_save().get("ok", false)))
	var cold := _new_ext(catalog)
	_expect("cold country configures", Country.configure_all_technologies(cold, catalog, 1, 9305))
	_expect("cold PKCN restore begins", bool(cold.begin_country_restore().get("ok", false)))
	for chunk in country_chunks:
		_expect("cold PKCN chunk accepted", bool(cold.feed_country_restore_chunk(chunk).get("ok", false)))
	_expect("cold PKCN restore completes", bool(cold.end_country_restore().get("ok", false)))
	_expect("cold economy configures", bool(cold.configure_economy(catalog, profile, 1, 9305).get("ok", false)))
	_seed_all_reserves(cold, catalog, 1000000000.0)
	_expect("merchant-post ECP2 restores",
		bool(cold.restore_economy_ecp2(cap.bytes).get("ok", false)))
	var hot_rep := {}
	var cold_rep := {}
	for day in range(2, 6):
		hot_rep = _run_day(ext, day)
		cold_rep = _run_day(cold, day)
	var hot_snap: Dictionary = ext.get_building_cell_snapshot(0)
	var post_grp := (hot_snap.group_type_ids as PackedInt32Array).find(post_id)
	_expect("merchant_post retains both merchants across employment stages",
		post_grp >= 0 and int((hot_snap.filled_owner as PackedInt64Array)[post_grp]) == 2
		and int((hot_snap.group_counts as PackedInt64Array)[post_grp]) == 2)
	_expect("merchant-post fallback is byte-identical across hot and cold-loaded runs",
		int(ext.get_economy_state_hash()) == int(cold.get_economy_state_hash())
		and int(hot_rep.get("money_error", 1)) == 0 and int(hot_rep.get("goods_error", 1)) == 0)


func _test_ownerless_employer_building_does_not_hire_or_accrue_wages(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.family_runtime_mode = "OFF"
	profile.investment_max_growth_share_q16 = 0
	var ids: PackedStringArray = catalog.building_type_ids
	var mine := ids.find("coal_mine")
	var sigs: PackedStringArray = catalog.signature_keys
	var industrialist := sigs.find("industrialist|default")
	var miner := sigs.find("miner|default")
	var unemployed := sigs.find("unemployed|default")
	var merchant := sigs.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(100000000)
	stock[goods.find("coal")] = 0
	# 1) Refused/ownerless case: broke unemployed cannot become industrialist,
	#    but could become miner if employee demand ignored filled_owner.
	var ext_empty := _configured(catalog, profile, 9306)
	_seed_all_reserves(ext_empty, catalog, 1000000000.0)
	var boot_empty: Dictionary = ext_empty.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([unemployed, miner, merchant]),
		"population": PackedInt64Array([10, 4, 1]),
		"funds": PackedInt64Array([0, 0, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([mine]),
		"building_owner_signature_ids": PackedInt32Array([industrialist]),
		"building_counts": PackedInt64Array([1]),
		"building_owner_fill": PackedInt64Array([0]),
	})
	_expect("ownerless mine fixture bootstraps", bool(boot_empty.get("ok", false)))
	var rep_empty := {}
	for day in range(2):
		rep_empty = _run_day(ext_empty, day)
	var snap_empty: Dictionary = ext_empty.get_building_cell_snapshot(0)
	var grp_empty := (snap_empty.group_type_ids as PackedInt32Array).find(mine)
	var emp_empty := 0
	for filled in snap_empty.get("employee_filled", PackedInt64Array()) as PackedInt64Array:
		emp_empty += int(filled)
	_expect("ownerless mine hires zero employees and accrues zero unpaid wages",
		grp_empty >= 0
		and int((snap_empty.filled_owner as PackedInt64Array)[grp_empty]) == 0
		and emp_empty == 0
		and int((snap_empty.last_wages_due as PackedInt64Array)[grp_empty]) == 0
		and int((snap_empty.wage_suspended as PackedByteArray)[grp_empty]) == 0)
	_expect("ownerless mine conserves ledgers",
		int(rep_empty.get("money_error", 1)) == 0
		and int(rep_empty.get("goods_error", 1)) == 0
		and int(rep_empty.get("population_error", 1)) == 0)
	# 2) Paired positive case: once an industrialist is seated, employees hire and produce.
	var ext_staffed := _configured(catalog, profile, 9307)
	_seed_all_reserves(ext_staffed, catalog, 1000000000.0)
	var boot_staffed: Dictionary = ext_staffed.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([industrialist, unemployed, merchant]),
		"population": PackedInt64Array([1, 10, 1]),
		"funds": PackedInt64Array([100000000, 0, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([mine]),
		"building_owner_signature_ids": PackedInt32Array([industrialist]),
		"building_counts": PackedInt64Array([1]),
		"building_owner_fill": PackedInt64Array([1]),
	})
	_expect("staffed mine fixture bootstraps", bool(boot_staffed.get("ok", false)))
	var rep_staffed := {}
	for day in range(2):
		rep_staffed = _run_day(ext_staffed, day)
	var snap_staffed: Dictionary = ext_staffed.get_building_cell_snapshot(0)
	var grp_staffed := (snap_staffed.group_type_ids as PackedInt32Array).find(mine)
	var emp_staffed := 0
	for filled in snap_staffed.get("employee_filled", PackedInt64Array()) as PackedInt64Array:
		emp_staffed += int(filled)
	_expect("staffed mine hires employees and produces without wage suspension",
		grp_staffed >= 0
		and int((snap_staffed.filled_owner as PackedInt64Array)[grp_staffed]) == 1
		and emp_staffed > 0
		and int((snap_staffed.last_output as PackedInt64Array)[grp_staffed]) > 0
		and int((snap_staffed.wage_suspended as PackedByteArray)[grp_staffed]) == 0)
	_expect("staffed mine conserves ledgers",
		int(rep_staffed.get("money_error", 1)) == 0
		and int(rep_staffed.get("goods_error", 1)) == 0
		and int(rep_staffed.get("population_error", 1)) == 0)


func _configured(catalog: Dictionary, profile: Dictionary, seed: int) -> Object:
	var ext := _new_ext(catalog)
	_expect("country configures", Country.configure_all_technologies(ext, catalog, 1, seed))
	_expect("economy configures", bool(ext.configure_economy(catalog, profile, 1, seed).get("ok", false)))
	return ext


func _new_ext(catalog: Dictionary, cell_count: int = 1) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(cell_count)
	var scalar := PackedFloat32Array()
	scalar.resize(cell_count)
	scalar.fill(0.5)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(sid, 0, scalar)
	var zero_u8 := PackedByteArray()
	zero_u8.resize(cell_count)
	zero_u8.fill(0)
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation",
			&"cell_is_water", &"cell_has_river", &"cell_weather_type", &"cell_cover"]:
		var sid: int = ext.register_component(slot_name, 2, 1, false)
		ext.write_u8_range(sid, 0, zero_u8)
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var extra_slots: PackedStringArray = catalog.building_resource_extra_slots
	var resource_ids: PackedStringArray = catalog.building_resource_ids
	for i in range(resource_ids.size()):
		var reserve_sid: int = ext.register_component(StringName(reserve_slots[i]), 0, 1, false)
		var extra_sid: int = ext.register_component(StringName(extra_slots[i]), 0, 1, false)
		var reserve := PackedFloat32Array()
		reserve.resize(cell_count)
		reserve.fill(1000000000.0)
		var extra := PackedFloat32Array()
		extra.resize(cell_count)
		extra.fill(0.0)
		ext.write_f32_range(reserve_sid, 0, reserve)
		ext.write_f32_range(extra_sid, 0, extra)
	return ext


func _seed_all_reserves(ext: Object, catalog: Dictionary, amount: float) -> void:
	for slot_name in catalog.building_resource_reserve_slots as PackedStringArray:
		var sid := int(ext.component_id(StringName(slot_name)))
		if sid >= 0:
			ext.write_f32_range(sid, 0, PackedFloat32Array([amount]))


func _run_day(ext: Object, day: int) -> Dictionary:
	var report := {}
	var simulation_day := day * 5
	var slice := 0
	while true:
		report = ext.run_economy_slice({
			"day_index": simulation_day,
			"tick_index": simulation_day * 1000 + slice,
		})
		slice += 1
		if bool(report.get("fatal", false)) or bool(report.get("done", false)):
			return report
	return report


func _blocking_good(catalog: Dictionary) -> int:
	var goods: PackedStringArray = catalog.good_ids
	for name in ["automobiles", "telephones", "radios", "luxury_clothes", "fine_furniture"]:
		var idx := goods.find(name)
		if idx >= 0:
			return idx
	return goods.size() - 1


func _block_construction_except(catalog: Dictionary, allowed: PackedInt32Array,
		blocking_good: int) -> void:
	var count := (catalog.building_type_ids as PackedStringArray).size()
	var old_offsets: PackedInt32Array = catalog.building_construction_offsets
	var old_goods: PackedInt32Array = catalog.building_construction_good_ids
	var old_qtys: PackedInt64Array = catalog.building_construction_quantities
	var new_offsets := PackedInt32Array([0])
	var new_goods := PackedInt32Array()
	var new_qtys := PackedInt64Array()
	for t in range(count):
		if allowed.has(t):
			for e in range(old_offsets[t], old_offsets[t + 1]):
				new_goods.append(old_goods[e])
				new_qtys.append(old_qtys[e])
		else:
			new_goods.append(blocking_good)
			new_qtys.append(1000000000000)
		new_offsets.append(new_goods.size())
	catalog.building_construction_offsets = new_offsets
	catalog.building_construction_good_ids = new_goods
	catalog.building_construction_quantities = new_qtys
	var cand_offsets := PackedInt32Array([0])
	var cand_goods := PackedInt32Array()
	var cand_eff := PackedInt32Array()
	for i in range(new_goods.size()):
		cand_goods.append(new_goods[i])
		cand_eff.append(65536)
		cand_offsets.append(cand_goods.size())
	catalog.building_construction_candidate_offsets = cand_offsets
	catalog.building_construction_candidate_good_ids = cand_goods
	catalog.building_construction_candidate_efficiency_q16 = cand_eff


func _minimize_household_good_demand(catalog: Dictionary, good_id: int) -> void:
	var component_goods: PackedInt32Array = catalog.component_good_ids
	var component_quantities: PackedInt64Array = catalog.component_qty_per_need.duplicate()
	for i in range(component_goods.size()):
		if int(component_goods[i]) == good_id:
			component_quantities[i] = 1
	catalog.component_qty_per_need = component_quantities


func _expect(label: String, ok: bool) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("[FAIL] " + label)
