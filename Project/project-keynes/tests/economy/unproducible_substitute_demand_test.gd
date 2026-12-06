extends SceneTree

## Focused regression for household substitute demand pruning (A),
## fallback-substituted demand/shortage deduction (B), and housing variant
## substitution elasticity (C).

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryTestHelper = preload("res://tests/country/country_test_helper.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	print("=== unproducible substitute demand test ===")
	if not ClassDB.class_exists("DCWorldExt"):
		print("  [SKIP] DCWorldExt unavailable")
		quit(1)
		return
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		quit(1)
		return
	var stable := _without_demography(compiled)
	_test_housing_elasticity_c(stable)
	_test_unproducible_bast_fiber_pruned_a(stable)
	_test_cold_start_without_in_stock_substitute_keeps_demand(stable)
	_test_fallback_substituted_demand_deducted_b(stable)
	_test_locked_producer_blocks_good_even_with_generic_techs(stable)
	_test_locked_bast_fiber_construction_and_maintenance_uses_substitute(stable)
	_test_locked_bast_fiber_empty_stock_signals_unlocked_substitute(stable)
	_test_unlocked_bast_fiber_respects_stocked_substitute(stable)
	print("checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _test_housing_elasticity_c(compiled: Dictionary) -> void:
	var plan = load("res://data/economy/consumption_plans/survival_household.tres")
	_expect("survival_household plan loads", plan != null)
	if plan == null:
		return
	var vids: PackedStringArray = plan.variant_ids
	var elas: PackedInt32Array = plan.variant_price_elasticity_q16
	var housing_count := 0
	var all_raised := true
	for i in range(vids.size()):
		if String(vids[i]).begins_with("housing_"):
			housing_count += 1
			if int(elas[i]) < 98304:
				all_raised = false
	_expect("housing variants have raised substitution elasticity (>= 1.5)",
		housing_count == 8 and all_raised)


func _test_unproducible_bast_fiber_pruned_a(compiled: Dictionary) -> void:
	var goods: PackedStringArray = compiled.good_ids
	# Zero fertile_soil (and all natural resources) => bast_fiber is locally
	# unproducible. Abundant turf_block + lumber provides an in-stock housing
	# substitute, while reed_bundle is also stocked and bast_fiber is 0.
	var ext: Object = _configured_world(compiled, 3101, true, 0.0)
	var stock := {
		"gathered_plants": 5000000,
		"game_meat": 5000000,
		"cloth": 2000000,
		"fur": 2000000,
		"logs": 2000000,
		"reed_bundle": 5000000,
		"turf_block": 5000000,
		"lumber": 5000000,
		"bast_fiber": 0,
	}
	ext.submit_economy_commands(_stock_commands(0, goods, stock, 0))
	var report: Dictionary = {}
	for day in range(15):
		report = _run_day(ext, day)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	var pop: Dictionary = ext.get_population_cell_snapshot(0)
	var bast_demand_ema := _good_value(market, "demand_ema", "bast_fiber")
	var bast_shortage := _good_value(market, "shortage_q16", "bast_fiber")
	var bast_pop_demand := _pop_demand_total(pop, "bast_fiber")
	var turf_demand_ema := _good_value(market, "demand_ema", "turf_block")
	print("  [A] bast_ema=%d bast_short=%d bast_pop=%d turf_ema=%d" % [
		bast_demand_ema, bast_shortage, bast_pop_demand, turf_demand_ema])
	_expect("A conserves ledgers",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)
	_expect("A prunes unproducible bast_fiber from population demand UI",
		bast_pop_demand == 0)
	_expect("A eliminates unproducible bast_fiber market demand_ema and shortage",
		bast_demand_ema == 0 and bast_shortage == 0)
	_expect("A shifts housing demand onto stocked turf_block substitute",
		turf_demand_ema > 0)


func _test_cold_start_without_in_stock_substitute_keeps_demand(compiled: Dictionary) -> void:
	var goods: PackedStringArray = compiled.good_ids
	# Zero fertile_soil AND zero stock for all housing substitutes => no
	# in-stock substitute exists, so cold-start demand signal must stay active.
	var ext: Object = _configured_world(compiled, 3102, true, 0.0)
	var stock := {
		"gathered_plants": 5000000,
		"game_meat": 5000000,
		"cloth": 2000000,
		"fur": 2000000,
		"logs": 2000000,
	}
	ext.submit_economy_commands(_stock_commands(0, goods, stock, 0))
	for day in range(15):
		_run_day(ext, day)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	var bast_demand_ema := _good_value(market, "demand_ema", "bast_fiber")
	var turf_demand_ema := _good_value(market, "demand_ema", "turf_block")
	print("  [ColdStart] bast_ema=%d turf_ema=%d" % [bast_demand_ema, turf_demand_ema])
	_expect("cold start without any stocked housing substitute keeps demand signals",
		bast_demand_ema > 0 and turf_demand_ema > 0)


func _test_fallback_substituted_demand_deducted_b(compiled: Dictionary) -> void:
	var goods: PackedStringArray = compiled.good_ids
	# Abundant fertile_soil => bast_fiber IS locally producible, so A does not
	# prune it at 1x price; primary orders request housing_22, fail on empty
	# bast_fiber shelf, and fallback satisfies the unmet housing with stocked
	# turf_block + lumber. B must deduct the fallback-satisfied demand/shortage.
	var ext: Object = _configured_world(compiled, 3103, true, 100000.0)
	var stock := {
		"gathered_plants": 5000000,
		"game_meat": 5000000,
		"cloth": 2000000,
		"fur": 2000000,
		"logs": 2000000,
		"reed_bundle": 5000000,
		"turf_block": 5000000,
		"lumber": 5000000,
		"bast_fiber": 0,
	}
	ext.submit_economy_commands(_stock_commands(0, goods, stock, 0))
	var report: Dictionary = {}
	for day in range(15):
		report = _run_day(ext, day)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	var bast_demand_ema := _good_value(market, "demand_ema", "bast_fiber")
	var bast_shortage := _good_value(market, "shortage_q16", "bast_fiber")
	var turf_demand_ema := _good_value(market, "demand_ema", "turf_block")
	print("  [B] bast_ema=%d bast_short=%d turf_ema=%d" % [
		bast_demand_ema, bast_shortage, turf_demand_ema])
	_expect("B conserves ledgers",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)
	_expect("B deducts fallback-satisfied bast_fiber demand_ema and shortage to zero",
		bast_demand_ema == 0 and bast_shortage == 0)
	_expect("B preserves substitute turf_block demand",
		turf_demand_ema > 0)


func _test_locked_producer_blocks_good_even_with_generic_techs(compiled: Dictionary) -> void:
	var goods: PackedStringArray = compiled.good_ids
	# Exclude flax-specific techs while keeping ALL generic techs (including
	# tech.rainfed_field_system, tech.indentured_contracts, tech.textile_machinery,
	# tech.autonomous_labor_coordination). Even with zero housing stock and
	# abundant fertile_soil, bast_fiber must stay locked with 0 demand/shortage.
	var excluded := PackedStringArray([
		"tech.flax_identification",
		"tech.wild_flax_collection",
		"tech.flax_retting",
	])
	var ext: Object = _configured_world(compiled, 3104, true, 100000.0, excluded)
	var stock := {
		"gathered_plants": 5000000,
		"game_meat": 5000000,
		"cloth": 2000000,
		"fur": 2000000,
		"logs": 2000000,
	}
	ext.submit_economy_commands(_stock_commands(0, goods, stock, 0))
	for day in range(15):
		_run_day(ext, day)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	var pop: Dictionary = ext.get_population_cell_snapshot(0)
	var bast_demand_ema := _good_value(market, "demand_ema", "bast_fiber")
	var bast_shortage := _good_value(market, "shortage_q16", "bast_fiber")
	var bast_pop_demand := _pop_demand_total(pop, "bast_fiber")
	var turf_demand_ema := _good_value(market, "demand_ema", "turf_block")
	print("  [TechGate] bast_ema=%d bast_short=%d bast_pop=%d turf_ema=%d" % [
		bast_demand_ema, bast_shortage, bast_pop_demand, turf_demand_ema])
	_expect("locked flax producers block bast_fiber demand even with generic techs unlocked",
		bast_demand_ema == 0 and bast_shortage == 0 and bast_pop_demand == 0)
	_expect("other unlocked housing goods still register demand",
		turf_demand_ema > 0)


func _test_locked_bast_fiber_construction_and_maintenance_uses_substitute(
		compiled: Dictionary) -> void:
	var goods: PackedStringArray = compiled.good_ids
	var building_ids: PackedStringArray = compiled.building_type_ids
	var tuber_id := building_ids.find("wild_tuber_patch")
	var bast_idx := goods.find("bast_fiber")
	var raw_hide_idx := goods.find("raw_hide")
	_expect("construction substitute test IDs exist",
		tuber_id >= 0 and bast_idx >= 0 and raw_hide_idx >= 0)
	if tuber_id < 0 or bast_idx < 0 or raw_hide_idx < 0:
		return
	var excluded := PackedStringArray([
		"tech.flax_identification",
		"tech.wild_flax_collection",
		"tech.flax_retting",
		"tech.reed_harvesting",
	])
	var ext: Object = _configured_building_world(
		compiled, 3105, 100000.0, excluded, tuber_id, "forager|default")
	var stock := {
		"gathered_plants": 5000000,
		"game_meat": 5000000,
		"cloth": 2000000,
		"fur": 2000000,
		"logs": 5000000,
		"raw_hide": 5000000,
		"turf_block": 5000000,
		"lumber": 5000000,
		"bast_fiber": 0,
		"reed_bundle": 0,
	}
	ext.submit_economy_commands(_stock_commands(0, goods, stock, 0))
	var report: Dictionary = {}
	for day in range(15):
		report = _run_day(ext, day)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var situation: Dictionary = ext.get_cell_situation_snapshot(PackedInt32Array([0]))
	var bast_const_res := _good_value(market, "construction_material_reserve", "bast_fiber")
	var bast_input_res := _good_value(market, "production_input_reserve", "bast_fiber")
	var bast_biz_ema := _good_value(market, "business_demand_ema", "bast_fiber")
	var hide_const_res := _good_value(market, "construction_material_reserve", "raw_hide")
	var industrial_flag := (int((situation.get("flags", PackedByteArray()) as PackedByteArray)[0]) & (1 << 1)) != 0
	var industrial_cause := int((situation.get("cause_good_ids", PackedInt32Array()) as PackedInt32Array)[1])
	var maint_cost := 0
	var group_types: PackedInt32Array = buildings.get("group_type_ids", PackedInt32Array())
	var group_maint: PackedInt64Array = buildings.get("last_maintenance_cost", PackedInt64Array())
	for g in range(mini(group_types.size(), group_maint.size())):
		if group_types[g] == tuber_id:
			maint_cost += int(group_maint[g])
	print("  [ConstSubStocked] bast_const=%d bast_in=%d bast_biz=%d hide_const=%d ind_flag=%s ind_cause=%d maint=%d" % [
		bast_const_res, bast_input_res, bast_biz_ema, hide_const_res,
		str(industrial_flag), industrial_cause, maint_cost])
	_expect("locked bast_fiber construction fixture conserves ledgers",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)
	_expect("locked bast_fiber has zero industrial reserve and business demand",
		bast_const_res == 0 and bast_input_res == 0 and bast_biz_ema == 0)
	_expect("stocked raw_hide absorbs primitive_lashing reserve and pays maintenance",
		hide_const_res > 0 and maint_cost > 0)
	_expect("cell situation reports no false industrial shortage on locked bast_fiber",
		not industrial_flag and industrial_cause != bast_idx)


func _test_locked_bast_fiber_empty_stock_signals_unlocked_substitute(
		compiled: Dictionary) -> void:
	var goods: PackedStringArray = compiled.good_ids
	var building_ids: PackedStringArray = compiled.building_type_ids
	var tuber_id := building_ids.find("wild_tuber_patch")
	var bast_idx := goods.find("bast_fiber")
	var raw_hide_idx := goods.find("raw_hide")
	if tuber_id < 0 or bast_idx < 0 or raw_hide_idx < 0:
		return
	var excluded := PackedStringArray([
		"tech.flax_identification",
		"tech.wild_flax_collection",
		"tech.flax_retting",
		"tech.reed_harvesting",
	])
	var ext: Object = _configured_building_world(
		compiled, 3106, 100000.0, excluded, tuber_id, "forager|default")
	var stock := {
		"gathered_plants": 5000000,
		"game_meat": 5000000,
		"cloth": 2000000,
		"fur": 2000000,
		"logs": 5000000,
		"turf_block": 5000000,
		"lumber": 5000000,
		"raw_hide": 0,
		"bast_fiber": 0,
		"reed_bundle": 0,
	}
	ext.submit_economy_commands(_stock_commands(0, goods, stock, 0))
	var pop: Dictionary = ext.get_population_cell_snapshot(0)
	var handles: PackedInt64Array = pop.get("handles", PackedInt64Array())
	var sigs: PackedInt32Array = pop.get("signature_ids", PackedInt32Array())
	var forager_sig: int = (compiled.signature_keys as PackedStringArray).find("forager|default")
	var forager_handle := 0
	for i in range(mini(handles.size(), sigs.size())):
		if sigs[i] == forager_sig:
			forager_handle = int(handles[i])
			break
	if forager_handle != 0:
		ext.submit_economy_commands({
			"opcodes": PackedInt32Array([1]),
			"effective_days": PackedInt64Array([5]),
			"sequences": PackedInt64Array([9001]),
			"target_handles": PackedInt64Array([forager_handle]),
			"i32_0": PackedInt32Array([0]),
			"i32_1": PackedInt32Array([tuber_id]),
			"i64_0": PackedInt64Array([1]),
			"i64_1": PackedInt64Array([0]),
		})
	var report: Dictionary = {}
	for day in range(15):
		report = _run_day(ext, day)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	var situation: Dictionary = ext.get_cell_situation_snapshot(PackedInt32Array([0]))
	var bast_const_res := _good_value(market, "construction_material_reserve", "bast_fiber")
	var bast_biz_ema := _good_value(market, "business_demand_ema", "bast_fiber")
	var hide_const_res := _good_value(market, "construction_material_reserve", "raw_hide")
	var industrial_cause := int((situation.get("cause_good_ids", PackedInt32Array()) as PackedInt32Array)[1])
	print("  [ConstSubEmpty] bast_const=%d bast_biz=%d hide_const=%d ind_cause=%d" % [
		bast_const_res, bast_biz_ema, hide_const_res, industrial_cause])
	_expect("empty-stock locked bast_fiber fixture conserves ledgers",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)
	_expect("empty-stock build failure and reserves never leak onto locked bast_fiber",
		bast_const_res == 0 and bast_biz_ema == 0 and industrial_cause != bast_idx)
	_expect("empty-stock primitive_lashing shortage attributes to unlocked raw_hide",
		hide_const_res > 0 and industrial_cause == raw_hide_idx)


func _test_unlocked_bast_fiber_respects_stocked_substitute(
		compiled: Dictionary) -> void:
	var goods: PackedStringArray = compiled.good_ids
	var building_ids: PackedStringArray = compiled.building_type_ids
	var tuber_id := building_ids.find("wild_tuber_patch")
	var bast_idx := goods.find("bast_fiber")
	if tuber_id < 0 or bast_idx < 0:
		return
	var excluded := PackedStringArray(["tech.reed_harvesting"])
	var ext: Object = _configured_building_world(
		compiled, 3107, 100000.0, excluded, tuber_id, "forager|default")
	var stock_hide_only := {
		"gathered_plants": 5000000,
		"game_meat": 5000000,
		"cloth": 2000000,
		"fur": 2000000,
		"logs": 5000000,
		"raw_hide": 5000000,
		"turf_block": 5000000,
		"lumber": 5000000,
		"bast_fiber": 0,
		"reed_bundle": 0,
	}
	ext.submit_economy_commands(_stock_commands(0, goods, stock_hide_only, 0))
	for day in range(10):
		_run_day(ext, day)
	var market_before: Dictionary = ext.get_market_cell_snapshot(0)
	var situation_before: Dictionary = ext.get_cell_situation_snapshot(PackedInt32Array([0]))
	var bast_before := _good_value(market_before, "construction_material_reserve", "bast_fiber")
	var hide_before := _good_value(market_before, "construction_material_reserve", "raw_hide")
	var flag_before := (int((situation_before.get("flags", PackedByteArray()) as PackedByteArray)[0]) & (1 << 1)) != 0
	ext.submit_economy_commands(_stock_commands(0, goods, {"bast_fiber": 5000000}, 10))
	for day in range(10, 20):
		_run_day(ext, day)
	var market_after: Dictionary = ext.get_market_cell_snapshot(0)
	var bast_after := _good_value(market_after, "construction_material_reserve", "bast_fiber")
	print("  [UnlockedSub] bast_before=%d hide_before=%d flag_before=%s bast_after=%d" % [
		bast_before, hide_before, str(flag_before), bast_after])
	_expect("unlocked bast_fiber with zero stock defers to stocked raw_hide without false shortage",
		bast_before == 0 and hide_before > 0 and not flag_before)
	_expect("once bast_fiber is stocked, preferred bast_fiber takes over reserve",
		bast_after > 0)


func _configured_building_world(compiled: Dictionary, seed: int,
		fertile_soil_amount: float, excluded_techs: PackedStringArray,
		building_type_id: int, owner_sig_key: String) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	var climate := PackedFloat32Array([0.5])
	var zero_f := PackedFloat32Array([0.0])
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture", &"cell_plant_available_water"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(sid, 0, climate)
	for slot_name in [&"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(sid, 0, zero_f)
	var sid_t: int = ext.register_component(&"cell_terrain", 2, 1, false)
	ext.write_u8_range(sid_t, 0, PackedByteArray([2]))
	for slot_name in [&"cell_weather_type", &"cell_cover"]:
		var sid: int = ext.register_component(slot_name, 2, 1, false)
		ext.write_u8_range(sid, 0, PackedByteArray([0]))
	ResourceProfileRegistry.ensure_loaded()
	var natural_knobs: Dictionary = ResourceProfileRegistry.build_pass_knobs()
	var r_ids: PackedStringArray = natural_knobs.get("resource_ids", PackedStringArray())
	var r_slots: PackedStringArray = natural_knobs.get("reserve_slots", PackedStringArray())
	var c_slots: PackedStringArray = natural_knobs.get("extra_change_slots", PackedStringArray())
	for i in range(mini(r_ids.size(), mini(r_slots.size(), c_slots.size()))):
		var rid := String(r_ids[i])
		var amount := fertile_soil_amount if rid == "fertile_soil" else 0.0
		var rsid: int = ext.register_component(StringName(r_slots[i]), 0, 1, false)
		ext.write_f32_range(rsid, 0, PackedFloat32Array([amount]))
		var csid: int = ext.register_component(StringName(c_slots[i]), 0, 1, false)
		ext.write_f32_range(csid, 0, PackedFloat32Array([0.0]))
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	_expect("building country configures",
		CountryTestHelper.configure_all_technologies(
			ext, catalog, 1, seed, PackedByteArray(), excluded_techs))
	var profile = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.worker_enabled = false
	profile.worker_market_threshold = 1
	profile.starvation_death_rate_q32 = 0
	profile.market_runtime_mode = "ACTIVE"
	profile.market_cycle_days = 5
	profile.market_min_cycle_days = 5
	profile.market_max_cycle_days = 5
	profile.investment_max_growth_share_q16 = 0
	_expect("building economy configures",
		bool(ext.configure_economy(catalog, profile, 1, seed).get("ok", false)))
	ext.configure_economy_natural_resources(natural_knobs)
	ext.inject_economy_cadence_timing(1000000.0, 1000000.0)
	var sig_keys: PackedStringArray = compiled.signature_keys
	var owner_sig := sig_keys.find(owner_sig_key)
	var merchant_sig := sig_keys.find("merchant|default")
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([owner_sig, merchant_sig]),
		"population": PackedInt64Array([10, 2]),
		"funds": PackedInt64Array([100000000, 100000000]),
	}, {
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([building_type_id]),
		"building_owner_signature_ids": PackedInt32Array([owner_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("building fixture bootstraps", bool(boot.get("ok", false)))
	return ext


func _without_demography(compiled: Dictionary) -> Dictionary:
	var stable := compiled.duplicate(true)
	var births: PackedInt64Array = stable.signature_birth_rate_q32
	var deaths: PackedInt64Array = stable.signature_death_rate_q32
	for i in range(births.size()):
		births[i] = 0
		deaths[i] = 0
	stable.signature_birth_rate_q32 = births
	stable.signature_death_rate_q32 = deaths
	return stable


func _configured_world(compiled: Dictionary, seed: int,
		init_resources: bool, fertile_soil_amount: float,
		excluded_techs: PackedStringArray = PackedStringArray()) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	var climate := PackedFloat32Array([0.5])
	var zero_f := PackedFloat32Array([0.0])
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture", &"cell_plant_available_water"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(sid, 0, climate)
	for slot_name in [&"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(sid, 0, zero_f)
	var sid_t: int = ext.register_component(&"cell_terrain", 2, 1, false)
	ext.write_u8_range(sid_t, 0, PackedByteArray([2]))
	for slot_name in [&"cell_weather_type", &"cell_cover"]:
		var sid: int = ext.register_component(slot_name, 2, 1, false)
		ext.write_u8_range(sid, 0, PackedByteArray([0]))
	var natural_knobs: Dictionary = {}
	if init_resources:
		ResourceProfileRegistry.ensure_loaded()
		natural_knobs = ResourceProfileRegistry.build_pass_knobs()
		var r_ids: PackedStringArray = natural_knobs.get("resource_ids", PackedStringArray())
		var r_slots: PackedStringArray = natural_knobs.get("reserve_slots", PackedStringArray())
		var c_slots: PackedStringArray = natural_knobs.get("extra_change_slots", PackedStringArray())
		for i in range(mini(r_ids.size(), mini(r_slots.size(), c_slots.size()))):
			var rid := String(r_ids[i])
			var amount := 0.0
			if rid == "coal":
				amount = 100000.0
			elif rid == "fertile_soil":
				amount = fertile_soil_amount
			var rsid: int = ext.register_component(StringName(r_slots[i]), 0, 1, false)
			ext.write_f32_range(rsid, 0, PackedFloat32Array([amount]))
			var csid: int = ext.register_component(StringName(c_slots[i]), 0, 1, false)
			ext.write_f32_range(csid, 0, PackedFloat32Array([0.0]))
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	_expect("country configures",
		CountryTestHelper.configure_all_technologies(
			ext, catalog, 1, seed, PackedByteArray(), excluded_techs))
	var profile = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.worker_enabled = false
	profile.worker_market_threshold = 1
	profile.starvation_death_rate_q32 = 0
	profile.market_runtime_mode = "ACTIVE"
	profile.market_cycle_days = 5
	profile.market_min_cycle_days = 5
	profile.market_max_cycle_days = 5
	profile.investment_max_growth_share_q16 = 0
	_expect("economy configures",
		bool(ext.configure_economy(catalog, profile, 1, seed).get("ok", false)))
	if init_resources:
		ext.configure_economy_natural_resources(natural_knobs)
	ext.inject_economy_cadence_timing(1000000.0, 1000000.0)
	var signature: int = (compiled.signature_keys as PackedStringArray).find("worker|default")
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]),
		"signature_ids": PackedInt32Array([signature]),
		"population": PackedInt64Array([100]),
		"funds": PackedInt64Array([100000000]),
	}, {})
	_expect("population bootstraps", bool(boot.get("ok", false)))
	return ext


func _stock_commands(cell: int, goods: PackedStringArray, amounts: Dictionary,
		effective_day: int) -> Dictionary:
	var batch := {
		"opcodes": PackedInt32Array(), "effective_days": PackedInt64Array(),
		"sequences": PackedInt64Array(), "target_handles": PackedInt64Array(),
		"i32_0": PackedInt32Array(), "i32_1": PackedInt32Array(),
		"i64_0": PackedInt64Array(), "i64_1": PackedInt64Array(),
	}
	var keys := amounts.keys()
	keys.sort()
	for i in range(keys.size()):
		var good_id := String(keys[i])
		var idx := goods.find(good_id)
		if idx < 0:
			continue
		batch.opcodes.append(4)
		batch.effective_days.append(effective_day)
		batch.sequences.append(i)
		batch.target_handles.append(0)
		batch.i32_0.append(cell)
		batch.i32_1.append(idx)
		batch.i64_0.append(int(amounts[good_id]))
		batch.i64_1.append(0)
	return batch


func _run_day(ext: Object, day: int) -> Dictionary:
	var report: Dictionary = {}
	for slice in range(64):
		report = ext.run_economy_slice({"day_index": day, "tick_index": slice})
		if bool(report.get("done", false)):
			return report
	return report


func _good_value(snapshot: Dictionary, column: String, good_id: String) -> int:
	var ids: PackedStringArray = snapshot.get("good_ids", PackedStringArray())
	var idx := ids.find(good_id)
	var values = snapshot.get(column, [])
	return int(values[idx]) if idx >= 0 and idx < values.size() else -1


func _pop_demand_total(snapshot: Dictionary, good_id: String) -> int:
	var ids: PackedStringArray = snapshot.get("demand_good_stable_ids", PackedStringArray())
	var target := ids.find(good_id)
	if target < 0:
		return 0
	var offsets: PackedInt32Array = snapshot.get("demand_good_offsets", PackedInt32Array())
	var indices: PackedInt32Array = snapshot.get("demand_good_indices", PackedInt32Array())
	var quantities: PackedInt64Array = snapshot.get("demand_per_capita_daily", PackedInt64Array())
	var populations: PackedInt64Array = snapshot.get("populations", PackedInt64Array())
	var total := 0
	for cohort in range(populations.size()):
		if cohort + 1 >= offsets.size():
			break
		for cursor in range(int(offsets[cohort]), int(offsets[cohort + 1])):
			if cursor < indices.size() and cursor < quantities.size() and indices[cursor] == target:
				total += int(quantities[cursor]) * int(populations[cohort])
	return total


func _expect(label: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("  [FAIL] %s" % label)
	else:
		print("  [PASS] %s" % label)
