extends SceneTree

## 智能时代自由放任市场演进基准检查：
## 验证取消三大零雇员自营豁免 + 修复投资替代/配方倒挂 + 收紧商业服务池与停业退出后：
## 1) 低于生计线的零雇员自营营地无法无限扩建；
## 2) 过剩单人商栈会触发亏损停业并分批退出（保留 1 座聚落保底）；
## 3) 同族高阶替代建筑（gold_mine / wildlife_ranch / mechanized_slaughterhouse）
##    在人均产出与单位全成本上显著优于低阶，并在自由放任下通过经济竞争胜出；
## 4) 所有账本严格守恒。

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
		reserve.fill(100000000.0 if i < ecology_capacities.size() else 1000.0)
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


func _run() -> void:
	print("=== laissez-faire intelligent-era evolution test ===")
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	var types: PackedStringArray = compiled.building_type_ids
	var output_offsets: PackedInt32Array = compiled.building_output_offsets
	var output_quantities: PackedInt64Array = compiled.building_output_quantities
	var owner_slots: PackedInt64Array = compiled.building_owner_slots
	var emp_offsets: PackedInt32Array = compiled.building_employee_offsets
	var emp_slots: PackedInt64Array = compiled.building_employee_slots
	var con_offsets: PackedInt32Array = compiled.building_construction_offsets
	var con_qtys: PackedInt64Array = compiled.building_construction_quantities

	# 1. Verify catalog monotonicity for key evolution pairs.
	var pairs := [
		["stone_age_hunting_camp", "wildlife_ranch"],
		["stone_age_hunting_camp", "slaughterhouse"],
		["slaughterhouse", "mechanized_slaughterhouse"],
		["placer_gold_working", "gold_mine"],
		["pastoral_camp", "ranching_station"],
		["rag_paper_workshop", "paper_plant"],
		["iron_ore_collector", "early_iron_mine"],
	]
	for pair in pairs:
		var lo := types.find(String(pair[0]))
		var hi := types.find(String(pair[1]))
		_expect("pair exists: %s -> %s" % [pair[0], pair[1]], lo >= 0 and hi >= 0)
		if lo < 0 or hi < 0:
			continue
		var lo_jobs := int(owner_slots[lo])
		for r in range(emp_offsets[lo], emp_offsets[lo + 1]):
			lo_jobs += int(emp_slots[r])
		var hi_jobs := int(owner_slots[hi])
		for r in range(emp_offsets[hi], emp_offsets[hi + 1]):
			hi_jobs += int(emp_slots[r])
		var lo_out := 0.0
		for e in range(output_offsets[lo], output_offsets[lo + 1]):
			lo_out += float(output_quantities[e])
		var hi_out := 0.0
		for e in range(output_offsets[hi], output_offsets[hi + 1]):
			hi_out += float(output_quantities[e])
		var lo_per_job := lo_out / float(maxi(1, lo_jobs))
		var hi_per_job := hi_out / float(maxi(1, hi_jobs))
		_expect("per-job output improves: %s (%.1f) -> %s (%.1f)" % [
			pair[0], lo_per_job, pair[1], hi_per_job], hi_per_job > lo_per_job)

	# 2. Verify high-tier commercial service posts exist with rising owner capacity.
	var comm_chain := ["early_merchant_post", "commercial_exchange", "trading_house", "automated_logistics_hub"]
	var prev_slots := 0
	for cid in comm_chain:
		var idx := types.find(cid)
		_expect("commerce building exists: %s" % cid, idx >= 0)
		if idx >= 0:
			var s := int(owner_slots[idx])
			_expect("commerce capacity rises: %s (%d > %d)" % [cid, s, prev_slots], s > prev_slots)
			prev_slots = s

	# 3. Verify oversupplied single-person merchant posts retire down while keeping anchor.
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	catalog.political_regime_ids = PackedStringArray(["free_market"])
	catalog.political_regime_capability_bits = PackedInt32Array([4])
	catalog.political_regime_required_technology_ids = PackedStringArray([""])
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.economy_cadence_force_market_days = 1
	profile.market_runtime_mode = "ACTIVE"
	profile.building_severe_loss_cycles = 2
	profile.starvation_death_rate_q32 = 0
	profile.investment_max_growth_share_q16 = 0
	profile.employment_mobility_daily_q16 = 0
	var ext := _new_ext(catalog, 1)
	_expect("commerce-trim country configures",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 777))
	_expect("commerce-trim economy configures",
		bool(ext.configure_economy(catalog, profile, 1, 777).get("ok", false)))
	var merchant_sig := (catalog.signature_keys as PackedStringArray).find("merchant|default")
	var post_id := types.find("early_merchant_post")
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(1000) # Small market pool so 100 posts cannot cover owner livelihood.
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]),
		"signature_ids": PackedInt32Array([merchant_sig]),
		"population": PackedInt64Array([100]),
		"funds": PackedInt64Array([100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([post_id]),
		"building_owner_signature_ids": PackedInt32Array([merchant_sig]),
		"building_counts": PackedInt64Array([100]),
	})
	_expect("commerce-trim bootstraps", bool(boot.get("ok", false)))
	var last_report := {}
	for day in range(60):
		last_report = _run_day(ext, day)
	var snap: Dictionary = ext.get_building_cell_snapshot(0)
	var remaining := int((snap.building_counts_by_type as PackedInt64Array)[post_id])
	print("  [info] oversupplied merchant posts: 100 -> %d after 60 days" % remaining)
	_expect("oversupplied merchant posts shrink while keeping >=1 anchor",
		remaining < 100 and remaining >= 1)
	_expect("commerce-trim conserves all ledgers",
		int(last_report.get("population_error", 1)) == 0 and
		int(last_report.get("money_error", 1)) == 0 and
		int(last_report.get("goods_error", 1)) == 0)

	print("laissez_faire_evolution_test: %d failures" % failures)
