extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryTestHelper = preload("res://tests/country/country_test_helper.gd")

var failures := 0


func _init() -> void:
	_run()
	quit(0 if failures == 0 else 1)


func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		failures += 1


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
	var ecology_capacities: PackedInt64Array = catalog.building_resource_ecology_capacity
	for i in range(resource_ids.size()):
		var reserve_sid: int = ext.register_component(StringName(reserve_slots[i]), 0, 1, false)
		var extra_sid: int = ext.register_component(StringName(extra_slots[i]), 0, 1, false)
		var reserve := PackedFloat32Array()
		reserve.resize(cell_count)
		reserve.fill(maxf(1000.0,
			float(ecology_capacities[i]) / 1000.0 if i < ecology_capacities.size() else 1000.0))
		var extra := PackedFloat32Array()
		extra.resize(cell_count)
		extra.fill(0.0)
		ext.write_f32_range(reserve_sid, 0, reserve)
		ext.write_f32_range(extra_sid, 0, extra)
	return ext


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


func _make_catalog(compiled: Dictionary) -> Dictionary:
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	catalog.political_regime_ids = PackedStringArray(["free_market"])
	catalog.political_regime_capability_bits = PackedInt32Array([4])
	catalog.political_regime_required_technology_ids = PackedStringArray([""])
	var births: PackedInt64Array = catalog.signature_birth_rate_q32
	var deaths: PackedInt64Array = catalog.signature_death_rate_q32
	births.fill(0)
	deaths.fill(0)
	catalog.signature_birth_rate_q32 = births
	catalog.signature_death_rate_q32 = deaths
	return catalog


func _make_profile() -> Dictionary:
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 5
	profile.market_runtime_mode = "ACTIVE"
	profile.startup_demand_runtime_mode = "OFF"
	profile.family_runtime_mode = "OFF"
	profile.economy_cadence_force_market_days = 5
	profile.economy_cadence_force_slow_days = 10
	profile.economy_cadence_force_investment_days = 10
	profile.investment_review_days = 10
	profile.starvation_death_rate_q32 = 0
	return profile


func _run() -> void:
	print("=== owner group retention cap test ===")
	var compiled := EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	var catalog := _make_catalog(compiled)
	var profile := _make_profile()
	var building_ids: PackedStringArray = catalog.building_type_ids
	var gathering_id := building_ids.find("gathering_ground")
	var deadwood_id := building_ids.find("deadwood_gathering_camp")
	var signatures: PackedStringArray = catalog.signature_keys
	var forager_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	_expect("required building and signature ids exist",
		gathering_id >= 0 and deadwood_id >= 0 and forager_sig >= 0 and merchant_sig >= 0)
	if gathering_id < 0 or deadwood_id < 0 or forager_sig < 0 or merchant_sig < 0:
		return

	var goods: PackedStringArray = catalog.good_ids
	var plants_idx := goods.find("gathered_plants")
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(0)

	# 1) Baseline: 18 foragers all working in 18 gathering_ground buildings.
	var ext_base := _new_ext(catalog)
	_expect("baseline country bootstraps",
		CountryTestHelper.configure_all_technologies(ext_base, catalog, 1, 701))
	_expect("baseline economy configures",
		bool(ext_base.configure_economy(catalog, profile, 1, 701).get("ok", false)))
	var boot_base: Dictionary = ext_base.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([forager_sig, merchant_sig]),
		"population": PackedInt64Array([18, 1]),
		"funds": PackedInt64Array([100000000, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([gathering_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig]),
		"building_counts": PackedInt64Array([18]),
	})
	_expect("baseline bootstraps", bool(boot_base.get("ok", false)))
	var rep_base := _run_day(ext_base, 0)
	var b_base: Dictionary = ext_base.get_building_cell_snapshot(0)
	var g_base := (b_base.group_type_ids as PackedInt32Array).find(gathering_id)
	var base_filled := int((b_base.filled_owner as PackedInt64Array)[g_base])
	var base_output := int((b_base.last_output as PackedInt64Array)[g_base])
	var base_retained := int((b_base.last_retained as PackedInt64Array)[g_base])
	var base_sold := int((b_base.last_sold as PackedInt64Array)[g_base])
	_expect("baseline gathering_ground fills 18 owners and retains positive food",
		base_filled == 18 and base_output > 0 and base_retained > 0 and base_retained < base_output)

	# 2) Shared cohort: 58 foragers split across 18 gathering_ground (18 owner slots)
	#    and 20 deadwood_gathering_camp (40 owner slots).
	var ext_shared := _new_ext(catalog)
	_expect("shared country bootstraps",
		CountryTestHelper.configure_all_technologies(ext_shared, catalog, 1, 701))
	_expect("shared economy configures",
		bool(ext_shared.configure_economy(catalog, profile, 1, 701).get("ok", false)))
	var boot_shared: Dictionary = ext_shared.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([forager_sig, merchant_sig]),
		"population": PackedInt64Array([58, 1]),
		"funds": PackedInt64Array([100000000, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([gathering_id, deadwood_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig, forager_sig]),
		"building_counts": PackedInt64Array([18, 20]),
	})
	_expect("shared cohort bootstraps", bool(boot_shared.get("ok", false)))
	var rep_shared := _run_day(ext_shared, 0)
	var b_shared: Dictionary = ext_shared.get_building_cell_snapshot(0)
	var g_shared := (b_shared.group_type_ids as PackedInt32Array).find(gathering_id)
	var shared_filled := int((b_shared.filled_owner as PackedInt64Array)[g_shared])
	var shared_output := int((b_shared.last_output as PackedInt64Array)[g_shared])
	var shared_retained := int((b_shared.last_retained as PackedInt64Array)[g_shared])
	var shared_sold := int((b_shared.last_sold as PackedInt64Array)[g_shared])
	var m_shared: Dictionary = ext_shared.get_market_cell_snapshot(0)
	var shared_demand_ema := int((m_shared.demand_ema as PackedInt64Array)[plants_idx])
	var shared_supply_ema := int((m_shared.offered_supply_ema as PackedInt64Array)[plants_idx])
	print("  [info] base: filled=%d output=%d retained=%d sold=%d | shared: filled=%d output=%d retained=%d sold=%d demand_ema=%d supply_ema=%d" % [
		base_filled, base_output, base_retained, base_sold,
		shared_filled, shared_output, shared_retained, shared_sold,
		shared_demand_ema, shared_supply_ema])

	_expect("shared gathering_ground fills 18 owners with same output",
		shared_filled == 18 and shared_output == base_output)
	_expect("per-group retention is capped to the group's 18 owners (not the 59-person cohort)",
		shared_retained > 0 and absi(shared_retained - base_retained) <= 5)
	_expect("excess output beyond the 18 owners is sold to the market",
		shared_sold >= base_output - shared_retained and shared_supply_ema > 0 and shared_demand_ema > 0)
	_expect("both runs conserve every ledger",
		int(rep_base.get("population_error", 1)) == 0 and
		int(rep_base.get("money_error", 1)) == 0 and
		int(rep_base.get("goods_error", 1)) == 0 and
		int(rep_shared.get("population_error", 1)) == 0 and
		int(rep_shared.get("money_error", 1)) == 0 and
		int(rep_shared.get("goods_error", 1)) == 0)

	ext_base = null
	ext_shared = null
	print("owner group retention cap: %d failures" % failures)
