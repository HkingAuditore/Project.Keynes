extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryTestHelper = preload("res://tests/country/country_test_helper.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	_run()
	print("=== economy birth runtime %s: checks=%d failures=%d ===" % [
		"PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)

func _run() -> void:
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("birth catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)) or not ClassDB.class_exists("DCWorldExt"):
		return
	_expect("carrying catalog compiles its authored families",
		(compiled.carrying_family_ids as PackedStringArray).size() > 0 and
		String((compiled.carrying_family_ids as PackedStringArray)[0]) == "staple" and
		String((compiled.carrying_family_ids as PackedStringArray)[6]) == "hygiene" and
		String((compiled.carrying_family_ids as PackedStringArray)[17]) == "construction")
	_test_worker_scalar_birth_equivalence(compiled)
	_test_small_country_birth_bonus(compiled)
	_test_birth_waits_for_next_employment(compiled)
	_test_small_population_birth_residual_save_restore(compiled)
	_test_no_building_has_zero_food_capacity(compiled)
	_test_unlocked_families_are_neutral(compiled)
	_test_list_snapshot_omits_demand_preview(compiled)
	_test_class_weights_compile(compiled)
	_test_household_survives_merchant_death(compiled)
	_test_shared_market_carrying_capacity_and_births(compiled)

func _test_worker_scalar_birth_equivalence(compiled: Dictionary) -> void:
	const CELL_COUNT := 96
	var scalar := _configured_population_world(compiled, false, CELL_COUNT, 1000, 2301)
	var worker := _configured_population_world(compiled, true, CELL_COUNT, 1000, 2301)
	_run_cycle(scalar, 0)
	_run_cycle(worker, 0)
	var scalar_report := _run_cycle(scalar, 1)
	var worker_report := _run_cycle(worker, 1)
	print("  birth worker_tasks=%d last_completed_max=%d market_max=%d scalar_births=%d worker_births=%d scalar_deaths=%d worker_deaths=%d" % [
		int(worker_report.get("worker_tasks", -1)),
		int(worker_report.get("last_completed_market_worker_tasks_max", -1)),
		int(worker_report.get("market_worker_tasks_max", -1)),
		int(scalar_report.get("births", -1)),
		int(worker_report.get("births", -1)),
		int(scalar_report.get("deaths", -1)),
		int(worker_report.get("deaths", -1))])
	_expect("birth worker path dispatches multiple tasks",
		int(worker_report.get("worker_tasks", 1)) > 1
		or int(worker_report.get("last_completed_market_worker_tasks_max", 1)) > 1
		or int(worker_report.get("market_worker_tasks_max", 1)) > 1)
	var scalar_population := _world_population(scalar, CELL_COUNT)
	var worker_population := _world_population(worker, CELL_COUNT)
	_expect("birth worker and scalar counts match",
		scalar_population == worker_population and scalar_population > 0)
	_expect("birth worker and scalar state hashes match",
		scalar.get_economy_state_hash() == worker.get_economy_state_hash())
	_expect("birth worker and scalar conserve population",
		int(scalar_report.get("population_error", 1)) == 0 and
		int(worker_report.get("population_error", 1)) == 0)

func _test_two_and_ten_year_attractor(compiled: Dictionary) -> void:
	const OPENING_POPULATION := 15
	const TWO_YEAR_CYCLES := 146
	const TEN_YEAR_CYCLES := 730
	var runtime := _configured_population_world(
		compiled, false, 1, OPENING_POPULATION, 2302)
	var opening := int(runtime.get_population_cell_summary(0).population)
	var two_year_population := 0
	var max_cycle_ms := 0.0
	var cycle_times_ms: Array[float] = []
	var started := Time.get_ticks_usec()
	for cycle in range(TEN_YEAR_CYCLES):
		var cycle_started := Time.get_ticks_usec()
		var report := _run_cycle(runtime, cycle)
		var cycle_ms := float(Time.get_ticks_usec() - cycle_started) / 1000.0
		cycle_times_ms.append(cycle_ms)
		max_cycle_ms = maxf(max_cycle_ms, cycle_ms)
		if int(report.get("population_error", 1)) != 0:
			_expect("long-run birth cycle conserves population", false)
			return
		if cycle + 1 == TWO_YEAR_CYCLES:
			two_year_population = int(runtime.get_population_cell_summary(0).population)
	var ten_year_population := int(runtime.get_population_cell_summary(0).population)
	var two_year_growth := float(two_year_population - opening) / float(opening)
	var summary: Dictionary = runtime.get_population_cell_summary(0)
	var k_geo := int(summary.get("carrying_k_geo", 0))
	var k_eff := int(summary.get("carrying_k_eff", 0))
	_expect("small-population simulation grows over two years",
		two_year_population > opening and two_year_growth > 0.0)
	_expect("ten-year attractor remains positive and bounded by carrying capacity",
		ten_year_population >= two_year_population and k_geo > 0 and k_eff > 0
		and ten_year_population <= maxi(k_geo, k_eff) * 2)
	cycle_times_ms.sort()
	var average_cycle_ms := float(Time.get_ticks_usec() - started) / 1000.0 / TEN_YEAR_CYCLES
	var p95_cycle_ms := cycle_times_ms[int(floor(0.95 * (cycle_times_ms.size() - 1)))]
	print("  birth-attractor opening=%d two_year=%d growth=%.4f ten_year=%d k_geo=%d k_eff=%d avg_ms=%.3f p95_ms=%.3f max_ms=%.3f" % [
		opening, two_year_population, two_year_growth, ten_year_population,
		k_geo, k_eff, average_cycle_ms, p95_cycle_ms, max_cycle_ms])

func _test_small_country_birth_bonus(compiled: Dictionary) -> void:
	var forty := _small_country_birth_report(compiled, [40], 2313)
	var hundred := _small_country_birth_report(compiled, [50, 50], 2314)
	var two_hundred := _small_country_birth_report(compiled, [200], 2315)
	var per_person_40 := float(forty.get("births", 0)) / 40.0
	var per_person_100 := float(hundred.get("births", 0)) / 100.0
	var per_person_200 := float(two_hundred.get("births", 0)) / 200.0
	print("  small-country birth gradient 40=%.4f 100=%.4f 200=%.4f" % [
		per_person_40, per_person_100, per_person_200])
	_expect("small-country support raises per-capita births at the smallest population",
		per_person_40 >= 0.0 and per_person_40 > per_person_200)
	_expect("country-wide support remains above the largest population case",
		per_person_100 >= 0.0 and per_person_100 > per_person_200)
	for report in [forty, hundred, two_hundred]:
		_expect("small-country birth support preserves population ledger",
			int(report.get("population_error", 1)) == 0)

func _small_country_birth_report(compiled: Dictionary,
		cell_populations: Array[int], seed: int) -> Dictionary:
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var signature := (catalog.signature_keys as PackedStringArray).find("industrial_worker|default")
	var births: PackedInt64Array = catalog.signature_birth_rate_q32
	var deaths: PackedInt64Array = catalog.signature_death_rate_q32
	var weights: PackedInt64Array = catalog.signature_satisfaction_birth_weight_q16
	births.fill(0)
	deaths.fill(0)
	weights.fill(0)
	births[signature] = 858993459 # 20% per day, making the multiplier gradient measurable.
	catalog.signature_birth_rate_q32 = births
	catalog.signature_death_rate_q32 = deaths
	catalog.signature_satisfaction_birth_weight_q16 = weights
	var ext := _new_ext(cell_populations.size(), catalog)
	var profile := _logistic_profile(false)
	profile.economy_cadence_force_market_days = 1
	profile.carrying_k_habitat_ref = 2000000
	profile.carrying_k_floor = 2000000
	profile.carrying_soft_start_q16 = 65536
	_expect("small-country bonus test country configures",
		CountryTestHelper.configure_all_technologies(
			ext, catalog, cell_populations.size(), seed))
	_expect("small-country bonus test economy configures",
		bool(ext.configure_economy(catalog, profile,
			cell_populations.size(), seed).get("ok", false)))
	var cell_indices := PackedInt32Array()
	var signature_ids := PackedInt32Array()
	var populations := PackedInt64Array()
	var funds := PackedInt64Array()
	var goods_count := (catalog.good_ids as PackedStringArray).size()
	var stock := PackedInt64Array()
	stock.resize(cell_populations.size() * goods_count)
	stock.fill(1000000000000)
	var prices := PackedInt32Array()
	prices.resize(cell_populations.size() * goods_count)
	var default_prices: PackedInt32Array = catalog.good_default_price
	for cell in range(cell_populations.size()):
		for good in range(goods_count):
			prices[cell * goods_count + good] = default_prices[good]
		cell_indices.append(cell)
		signature_ids.append(signature)
		populations.append(cell_populations[cell])
		funds.append(1000000000000000)
	_expect("small-country bonus test population bootstraps",
		bool(ext.bootstrap_economy({
			"cell_indices": cell_indices,
			"signature_ids": signature_ids,
			"population": populations,
			"funds": funds,
		}, {"stock": stock, "price": prices}).get("ok", false)))
	return _run_cycle(ext, 0)

func _test_no_building_has_zero_food_capacity(compiled: Dictionary) -> void:
	var runtime := _configured_population_world(compiled, false, 1, 15, 2312)
	var before: Dictionary = runtime.get_population_cell_summary(0)
	_expect("resources without buildings do not create carrying capacity",
		int(before.get("carrying_k_geo", -1)) == 0 and
		int(before.get("carrying_k_eff", -1)) == 0)
	_run_cycle(runtime, 0)
	var after: Dictionary = runtime.get_population_cell_summary(0)
	_expect("first cycle without food flow remains unconstrained",
		int(after.get("carrying_schema_version", 0)) == 2 and
		int(after.get("local_food_capacity_persons", -1)) == 0 and
		int(after.get("effective_food_capacity_persons", -1)) == 0)

func _test_overcrowded_replacement(compiled: Dictionary) -> void:
	const OPENING_POPULATION := 200
	const CYCLES := 40
	var runtime := _configured_population_world(
		compiled, false, 1, OPENING_POPULATION, 2306)
	var opening := int(runtime.get_population_cell_summary(0).population)
	for cycle in range(CYCLES):
		var report := _run_cycle(runtime, cycle)
		if int(report.get("population_error", 1)) != 0:
			_expect("overcrowded birth cycle conserves population", false)
			return
	var later := int(runtime.get_population_cell_summary(0).population)
	var k_eff := int(runtime.get_population_cell_summary(0).get("carrying_k_eff", 0))
	_expect("overcrowded population stays near replacement instead of doubling",
		later >= opening - 12 and later <= opening + 12 and
		later > k_eff and k_eff >= 32 and k_eff <= 48)
	print("  overcrowded opening=%d later=%d k_eff=%d" % [opening, later, k_eff])

func _test_unlocked_families_are_neutral(compiled: Dictionary) -> void:
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var worker_signature := (catalog.signature_keys as PackedStringArray).find(
		"industrial_worker|default")
	var profile := _logistic_profile(false)
	var ext := _new_ext(1, catalog)
	_expect("unlocked-family country configures without technologies",
		_configure_starting_technologies(ext, catalog, 1, 2307, PackedStringArray()))
	_expect("unlocked-family economy configures",
		bool(ext.configure_economy(catalog, profile, 1, 2307).get("ok", false)))
	_expect("unlocked-family population bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]),
		"signature_ids": PackedInt32Array([worker_signature]),
		"population": PackedInt64Array([15]),
		"funds": PackedInt64Array([0]),
	}, {}).get("ok", false)))
	var report := _run_cycle(ext, 0)
	var snapshot: Dictionary = ext.get_population_cell_snapshot(0)
	_expect("unlocked-family snapshot uses real food-flow fields",
		int(report.get("population_error", 1)) == 0 and
		int(snapshot.get("carrying_schema_version", 0)) == 2 and
		int(snapshot.get("effective_food_capacity_persons", -1)) >= 0)
	print("  unlocked-family effective_capacity=%d" %
		int(snapshot.get("effective_food_capacity_persons", 0)))

func _test_list_snapshot_omits_demand_preview(compiled: Dictionary) -> void:
	var ext := _configured_population_world(compiled, false, 1, 15, 2311)
	_run_cycle(ext, 0)
	var full: Dictionary = ext.get_population_cell_snapshot(0, true)
	var listed: Dictionary = ext.get_population_cell_snapshot(0, false)
	var full_pops: PackedInt64Array = full.get("populations", PackedInt64Array())
	var list_pops: PackedInt64Array = listed.get("populations", PackedInt64Array())
	_expect("list snapshot keeps cohort populations",
		bool(listed.get("ok", false)) and
		bool(listed.get("demand_preview_included", true)) == false and
		bool(full.get("demand_preview_included", false)) == true and
		list_pops == full_pops and
		int(listed.get("population", -1)) == int(full.get("population", -2)))
	_expect("list snapshot omits demand preview CSR",
		not listed.has("demand_good_offsets") and
		not listed.has("demand_need_offsets") and
		(full.get("demand_good_offsets", PackedInt32Array()) as PackedInt32Array).size()
			== full_pops.size() + 1)
	print("  list-snapshot cohorts=%d demand_offsets=%d" % [
		full_pops.size(),
		(full.get("demand_good_offsets", PackedInt32Array()) as PackedInt32Array).size()])

func _test_class_weights_compile(compiled: Dictionary) -> void:
	var profile = load("res://data/economy/default_economy.tres")
	var farmer_idx: int = profile.carrying_class_ids.find("farmer")
	var technology_idx: int = profile.carrying_class_ids.find("technology")
	_expect("farmer class weight exceeds technology class weight",
		farmer_idx >= 0 and technology_idx >= 0 and
		int(profile.carrying_class_weight_q16[farmer_idx]) >
			int(profile.carrying_class_weight_q16[technology_idx]))
	var runtime := _configured_population_world(compiled, false, 1, 15, 2309)
	_run_cycle(runtime, 0)
	var schema := int(runtime.get_population_cell_summary(0).get("carrying_schema_version", 0))
	_expect("carrying query schema stays current", schema == 2)

func _test_household_survives_merchant_death(compiled: Dictionary) -> void:
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var signatures: PackedStringArray = catalog.signature_keys
	var worker_signature := signatures.find("industrial_worker|default")
	var merchant_signature := signatures.find("merchant|default")
	var death_rates: PackedInt64Array = catalog.signature_death_rate_q32.duplicate()
	death_rates.fill(0)
	death_rates[merchant_signature] = 4294967296
	catalog.signature_death_rate_q32 = death_rates
	var profile := _logistic_profile(false)
	var ext := _new_ext(1, catalog)
	_expect("dead-merchant household country configures",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 2310))
	_expect("dead-merchant household economy configures",
		bool(ext.configure_economy(catalog, profile, 1, 2310).get("ok", false)))
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(1000000000)
	_expect("dead-merchant household population bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([worker_signature, merchant_signature]),
		"population": PackedInt64Array([20, 1]),
		"funds": PackedInt64Array([1000000000000, 1000000000000]),
	}, {
		"stock": stock,
	}).get("ok", false)))
	for cycle in range(3):
		var report := _run_cycle(ext, cycle)
		var population: Dictionary = ext.get_population_cell_snapshot(0)
		_expect("household survives merchant death on cycle %d" % cycle,
			bool(report.get("done", false)) and
			not bool(report.get("fatal", false)) and
			String(report.get("fatal_reason", "")) == "" and
			int(report.get("money_error", 1)) == 0 and
			int(report.get("goods_error", 1)) == 0 and
			_sum_u8(population.get("merchant_flags", PackedByteArray()) as PackedByteArray) >= 1)
		print("  dead-merchant cycle=%d repairs=%d money_error=%d goods_error=%d living_merchants=%d" % [
			cycle,
			int(report.get("merchant_repairs", 0)),
			int(report.get("money_error", 0)),
			int(report.get("goods_error", 0)),
			_sum_u8(population.get("merchant_flags", PackedByteArray()) as PackedByteArray)])

func _sum_u8(values: PackedByteArray) -> int:
	var total := 0
	for value in values:
		total += int(value)
	return total

func _test_birth_waits_for_next_employment(compiled: Dictionary) -> void:
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var ext := _new_ext(1, catalog)
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_signature := signatures.find("artisan|default")
	var merchant_signature := signatures.find("merchant|default")
	var unemployed_signature := signatures.find("unemployed|default")
	var births: PackedInt64Array = catalog.signature_birth_rate_q32
	var deaths: PackedInt64Array = catalog.signature_death_rate_q32
	births.fill(0)
	deaths.fill(0)
	births[artisan_signature] = 4294967296 # one birth per artisan-day before the small-country bonus
	catalog.signature_birth_rate_q32 = births
	catalog.signature_death_rate_q32 = deaths
	var profile := _logistic_profile(false)
	# Isolate the hiring boundary from changes in the consumption basket.
	profile.market_cycle_days = 1
	profile.economy_cadence_force_market_days = 1
	profile.carrying_sat_floor_q16 = 65536
	profile.carrying_sat_cap_q16 = 65536
	_expect("birth employment country configures",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 2303))
	_expect("birth employment economy configures",
		bool(ext.configure_economy(catalog, profile, 1, 2303).get("ok", false)))
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(1000000000000)
	var knapping_type := (catalog.building_type_ids as PackedStringArray).find(
		"knapping_workshop")
	_expect("birth employment population bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([artisan_signature, merchant_signature]),
		"population": PackedInt64Array([1, 1]),
		"funds": PackedInt64Array([1000000000000, 1000000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([knapping_type]),
		"building_owner_signature_ids": PackedInt32Array([artisan_signature]),
		"building_counts": PackedInt64Array([2]),
	}).get("ok", false)))
	var report := _run_cycle(ext, 0)
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var unemployed_row := (population.signature_ids as PackedInt32Array).find(
		unemployed_signature)
	_expect("birth enters zero-fund unemployed cohort",
		int(report.get("births", 0)) == 1 and unemployed_row >= 0 and
		int((population.populations as PackedInt64Array)[unemployed_row]) == 1 and
		int((population.funds_by_cohort as PackedInt64Array)[unemployed_row]) == 0)
	_expect("birth does not recruit into an owner vacancy in the same cycle",
		_sum_i64(buildings.filled_owner as PackedInt64Array) == 1 and
		_sum_i64(buildings.owner_openings as PackedInt64Array) == 1 and
		int((population.owner_employed_by_cohort as PackedInt64Array)[unemployed_row]) == 0 and
		int(report.get("population_error", 1)) == 0)

func _test_small_population_birth_residual_save_restore(compiled: Dictionary) -> void:
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var worker_signature := (catalog.signature_keys as PackedStringArray).find(
		"industrial_worker|default")
	var births: PackedInt64Array = catalog.signature_birth_rate_q32
	var deaths: PackedInt64Array = catalog.signature_death_rate_q32
	var weights: PackedInt64Array = catalog.signature_satisfaction_birth_weight_q16
	births.fill(429496730)
	deaths.fill(0)
	weights.fill(0)
	# With the small-country multiplier, one person accumulates less than one
	# birth in the first cycle and crosses Q32 on the second.
	catalog.signature_birth_rate_q32 = births
	catalog.signature_death_rate_q32 = deaths
	catalog.signature_satisfaction_birth_weight_q16 = weights
	var profile := _logistic_profile(false)
	profile.carrying_k_habitat_ref = 2000000
	profile.carrying_k_floor = 2000000
	profile.carrying_soft_start_q16 = 65536
	var source := _new_ext(1, catalog)
	_expect("small-population source country configures",
		CountryTestHelper.configure_all_technologies(source, catalog, 1, 2304))
	_expect("small-population source economy configures",
		bool(source.configure_economy(catalog, profile, 1, 2304).get("ok", false)))
	var goods_count := (catalog.good_ids as PackedStringArray).size()
	var stock := PackedInt64Array()
	stock.resize(goods_count)
	stock.fill(1000000000000)
	var prices := PackedInt32Array()
	prices.resize(goods_count)
	var default_prices: PackedInt32Array = catalog.good_default_price
	for good in range(goods_count):
		prices[good] = default_prices[good]
	_expect("small-population source bootstraps", bool(source.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]),
		"signature_ids": PackedInt32Array([worker_signature]),
		"population": PackedInt64Array([1]),
		"funds": PackedInt64Array([1000000000000000]),
	}, {"stock": stock, "price": prices}).get("ok", false)))
	var first_report := _run_cycle(source, 0)
	_expect("fractional birth remains pending after first cycle",
		int(first_report.get("births", -1)) == 0 and
		int(source.get_population_cell_summary(0).population) == 1)
	var saved := _save(source)
	_expect("current PKEC schema saves accumulated birth residual and support EMA",
		bool(saved.get("ok", false)) and int(saved.get("schema", 0)) > 0)
	var restored := _new_ext(1, catalog)
	_expect("small-population restored country configures",
		CountryTestHelper.configure_all_technologies(restored, catalog, 1, 2304))
	_expect("small-population restored economy configures",
		bool(restored.configure_economy(catalog, profile, 1, 2304).get("ok", false)))
	var restore_result := _restore(restored, saved.get("chunks", []))
	_expect("current PKEC schema restores accumulated birth residual",
		bool(restore_result.get("ok", false)) and
		source.get_economy_state_hash() == restored.get_economy_state_hash())
	var source_second: Dictionary = {}
	var restored_second: Dictionary = {}
	source_second = _run_cycle(source, 1)
	restored_second = _run_cycle(restored, 1)
	print("  small-pop residual source_births=%d restored_births=%d source_pop=%d restored_pop=%d" % [
		int(source_second.get("births", 0)), int(restored_second.get("births", 0)),
		int(source.get_population_cell_summary(0).population),
		int(restored.get_population_cell_summary(0).population)])
	_expect("small population deterministically births when residual crosses Q32",
		int(source_second.get("births", 0)) == 1 and
		int(restored_second.get("births", 0)) == 1 and
		int(source.get_population_cell_summary(0).population) == 2 and
		int(restored.get_population_cell_summary(0).population) == 2)

func _configured_population_world(compiled: Dictionary, workers: bool,
		cells: int, population_per_cell: int, seed: int) -> Object:
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var ext := _new_ext(cells, catalog)
	# Weight zero isolates the calibrated full-satisfaction attractor from goods supply.
	var weights: PackedInt64Array = catalog.signature_satisfaction_birth_weight_q16
	weights.fill(0)
	catalog.signature_satisfaction_birth_weight_q16 = weights
	var profile := _logistic_profile(workers)
	_expect("birth test country configures",
		CountryTestHelper.configure_all_technologies(ext, catalog, cells, seed))
	_expect("birth test economy configures",
		bool(ext.configure_economy(catalog, profile, cells, seed).get("ok", false)))
	var worker_signature := (catalog.signature_keys as PackedStringArray).find("industrial_worker|default")
	var cell_indices := PackedInt32Array()
	var signature_ids := PackedInt32Array()
	var populations := PackedInt64Array()
	var funds := PackedInt64Array()
	for cell in range(cells):
		cell_indices.append(cell)
		signature_ids.append(worker_signature)
		populations.append(population_per_cell)
		funds.append(0)
	_expect("birth test population bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": cell_indices,
		"signature_ids": signature_ids,
		"population": populations,
		"funds": funds,
	}, {}).get("ok", false)))
	return ext

func _configured_resource_world(compiled: Dictionary, arable: float, seed: int) -> Object:
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var ext := _new_ext(1, catalog)
	_set_resource(ext, catalog, "arable_land", arable)
	_set_resource(ext, catalog, "fertile_soil", arable)
	var profile := _logistic_profile(false)
	CountryTestHelper.configure_all_technologies(ext, catalog, 1, seed)
	ext.configure_economy(catalog, profile, 1, seed)
	var worker_signature := (catalog.signature_keys as PackedStringArray).find("industrial_worker|default")
	ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]),
		"signature_ids": PackedInt32Array([worker_signature]),
		"population": PackedInt64Array([15]),
		"funds": PackedInt64Array([0]),
	}, {})
	return ext

func _logistic_profile(workers: bool) -> Dictionary:
	var profile = load("res://data/economy/default_economy.tres").to_native_profile()
	# Worker-parity cases require multiple market partitions.
	profile.market_scope = WorldDifficulty.MarketScope.ADMIN_DISTRICT
	profile.market_runtime_mode = "ACTIVE"
	profile.market_cycle_days = 5
	# Birth-rate fixtures model one complete five-day market cycle.
	profile.economy_cadence_force_market_days = 5
	profile.starvation_death_rate_q32 = 0
	profile.worker_enabled = workers
	profile.worker_market_threshold = 1
	profile.worker_tasks_hint = 4 if workers else 0
	profile.carrying_surplus_elasticity_q16 = 0
	profile.carrying_sat_elasticity_q16 = 0
	return profile

func _configure_starting_technologies(ext: Object, catalog: Dictionary,
		cell_count: int, seed: int, technology_ids: PackedStringArray) -> bool:
	var water := PackedByteArray()
	water.resize(cell_count)
	water.fill(0)
	var country_profile := {
		"country_runtime_mode": "ACTIVE",
		"starting_technology_ids": technology_ids,
	}
	var configured: Dictionary = ext.configure_country(
		catalog, country_profile, cell_count, seed)
	if not bool(configured.get("ok", false)):
		return false
	return bool(ext.bootstrap_country({}, water).get("ok", false))

func _new_ext(cells: int, catalog: Dictionary = {}) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(cells)
	var climate := PackedFloat32Array()
	climate.resize(cells)
	climate.fill(0.5)
	var zero_f := PackedFloat32Array()
	zero_f.resize(cells)
	zero_f.fill(0.0)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip"]:
		var slot: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(slot, 0, climate)
	for slot_name in [&"cell_snow_cover", &"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var slot: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(slot, 0, zero_f)
	var terrain := PackedByteArray()
	terrain.resize(cells)
	terrain.fill(2)
	var landform := PackedByteArray()
	landform.resize(cells)
	landform.fill(LandformType.LF.PLAIN)
	var vegetation := PackedByteArray()
	vegetation.resize(cells)
	vegetation.fill(VegetationType.VEG.TEMPERATE_GRASSLAND)
	var zeros_u8 := PackedByteArray()
	zeros_u8.resize(cells)
	zeros_u8.fill(0)
	var terrain_sid: int = ext.register_component(&"cell_terrain", 2, 1, false)
	ext.write_u8_range(terrain_sid, 0, terrain)
	var landform_sid: int = ext.register_component(&"cell_landform", 2, 1, false)
	ext.write_u8_range(landform_sid, 0, landform)
	var vegetation_sid: int = ext.register_component(&"cell_vegetation", 2, 1, false)
	ext.write_u8_range(vegetation_sid, 0, vegetation)
	var water_sid: int = ext.register_component(&"cell_is_water", 2, 1, false)
	ext.write_u8_range(water_sid, 0, zeros_u8)
	var river_sid: int = ext.register_component(&"cell_has_river", 2, 1, false)
	ext.write_u8_range(river_sid, 0, zeros_u8)
	var weather_type_sid: int = ext.register_component(&"cell_weather_type", 2, 1, false)
	ext.write_u8_range(weather_type_sid, 0, zeros_u8)
	var cover_sid: int = ext.register_component(&"cell_cover", 2, 1, false)
	ext.write_u8_range(cover_sid, 0, zeros_u8)
	if not catalog.is_empty():
		var reserve_slots: PackedStringArray = catalog.get(
			"building_resource_reserve_slots", PackedStringArray())
		var extra_slots: PackedStringArray = catalog.get(
			"building_resource_extra_slots", PackedStringArray())
		for i in range(reserve_slots.size()):
			var reserve_sid: int = ext.register_component(
				StringName(reserve_slots[i]), 0, 1, false)
			var extra_sid: int = ext.register_component(
				StringName(extra_slots[i]), 0, 1, false)
			ext.write_f32_range(reserve_sid, 0, zero_f)
			ext.write_f32_range(extra_sid, 0, zero_f)
	return ext

func _set_resource(ext: Object, catalog: Dictionary, resource_id: String, reserve: float) -> void:
	var idx := (catalog.building_resource_ids as PackedStringArray).find(resource_id)
	if idx < 0:
		return
	var reserve_sid: int = ext.component_id(
		StringName(catalog.building_resource_reserve_slots[idx]))
	var extra_sid: int = ext.component_id(
		StringName(catalog.building_resource_extra_slots[idx]))
	var reserves: PackedFloat32Array = ext.snapshot_f32(reserve_sid)
	var changes: PackedFloat32Array = ext.snapshot_f32(extra_sid)
	reserves[0] = reserve
	changes[0] = 0.0
	ext.write_f32_range(reserve_sid, 0, reserves)
	ext.write_f32_range(extra_sid, 0, changes)

func _run_cycle(ext: Object, cycle: int) -> Dictionary:
	var report: Dictionary = {}
	for slice in range(256):
		report = ext.run_economy_slice({
			"day_index": cycle * 5,
			"tick_index": slice,
		})
		if bool(report.get("done", false)):
			return report
	return report

func _test_shared_market_carrying_capacity_and_births(compiled: Dictionary) -> void:
	# 3 cells mapped into 2 markets: cells 0 & 1 share market 0, cell 2 owns market 1.
	# Cell 2 has cell_idx (2) >= market_count (2), so using `market = cell` reads
	# zero stock and clamps load_q16 >= 1.0 (replacement_q16 = 0 when death_rate = 0).
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var worker_signature := (catalog.signature_keys as PackedStringArray).find(
		"industrial_worker|default")
	var births: PackedInt64Array = catalog.signature_birth_rate_q32
	var deaths: PackedInt64Array = catalog.signature_death_rate_q32
	var weights: PackedInt64Array = catalog.signature_satisfaction_birth_weight_q16
	births.fill(214748365) # ~0.05/day
	deaths.fill(0)
	weights.fill(0)
	catalog.signature_birth_rate_q32 = births
	catalog.signature_death_rate_q32 = deaths
	catalog.signature_satisfaction_birth_weight_q16 = weights
	var profile := _logistic_profile(false)
	var ext := _new_ext(3, catalog)
	_expect("shared-market carrying country configures",
		CountryTestHelper.configure_all_technologies(ext, catalog, 3, 2399))
	_expect("shared-market carrying economy configures",
		bool(ext.configure_economy(catalog, profile, 3, 2399).get("ok", false)))
	var goods_count := (catalog.good_ids as PackedStringArray).size()
	var stock := PackedInt64Array()
	stock.resize(2 * goods_count)
	stock.fill(1000000000)
	var prices := PackedInt32Array()
	prices.resize(2 * goods_count)
	var default_prices: PackedInt32Array = catalog.good_default_price
	for m in range(2):
		for g in range(goods_count):
			prices[m * goods_count + g] = default_prices[g]
	_expect("shared-market carrying bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 1, 2]),
		"signature_ids": PackedInt32Array([worker_signature, worker_signature, worker_signature]),
		"population": PackedInt64Array([20, 20, 40]),
		"funds": PackedInt64Array([1000000000000, 1000000000000, 1000000000000]),
	}, {
		"market_count": 2,
		"cell_to_market": PackedInt32Array([0, 0, 1]),
		"stock": stock,
		"price": prices,
	}).get("ok", false)))
	var total_births := 0
	var pop_err := 0
	for day in range(14):
		var rep: Dictionary = {}
		for slice in range(256):
			rep = ext.run_economy_slice({"day_index": day, "tick_index": slice})
			if bool(rep.get("done", false)):
				break
		total_births += int(rep.get("births", 0))
		pop_err += abs(int(rep.get("population_error", 0)))
	var sum0: Dictionary = ext.get_population_cell_summary(0)
	var sum1: Dictionary = ext.get_population_cell_summary(1)
	var sum2: Dictionary = ext.get_population_cell_summary(2)
	print("  shared-market carrying 14d_births=%d pops=(%d,%d,%d) k_eff=(%d,%d,%d) food_stock_eq=(%d,%d,%d)" % [
		total_births,
		int(sum0.get("population", 0)), int(sum1.get("population", 0)), int(sum2.get("population", 0)),
		int(sum0.get("carrying_k_eff", 0)), int(sum1.get("carrying_k_eff", 0)),
		int(sum2.get("carrying_k_eff", 0)), int(sum0.get("food_stock_eq", 0)),
		int(sum1.get("food_stock_eq", 0)), int(sum2.get("food_stock_eq", 0))])
	_expect("shared-market cell >= market_count reads true market food stock and k_eff",
		int(sum2.get("food_stock_eq", 0)) > 0 and int(sum2.get("carrying_k_eff", 0)) > 40)
	_expect("shared-market member cells split market food stock and report positive k_eff",
		int(sum0.get("carrying_k_eff", 0)) > 20 and int(sum1.get("carrying_k_eff", 0)) > 20)
	_expect("shared-market births continue after food_flow_valid activates",
		total_births > 0 and
		int(sum0.get("population", 0)) > 20 and
		int(sum1.get("population", 0)) > 20 and
		int(sum2.get("population", 0)) > 40 and
		pop_err == 0)

func _save(ext: Object) -> Dictionary:
	var begin: Dictionary = ext.begin_economy_save(65536)
	if not bool(begin.get("ok", false)):
		return begin
	var chunks: Array[PackedByteArray] = []
	while true:
		var chunk: PackedByteArray = ext.read_economy_save_chunk(65536)
		if chunk.is_empty():
			break
		chunks.append(chunk)
	var ended: Dictionary = ext.end_economy_save()
	return {"ok": bool(ended.get("ok", false)),
		"schema": int(begin.get("schema_version", 0)), "chunks": chunks}

func _restore(ext: Object, chunks: Array) -> Dictionary:
	var begin: Dictionary = ext.begin_economy_restore()
	if not bool(begin.get("ok", false)):
		return begin
	for value in chunks:
		var fed: Dictionary = ext.feed_economy_restore_chunk(value as PackedByteArray)
		if not bool(fed.get("ok", false)):
			return fed
	return ext.end_economy_restore()

func _world_population(ext: Object, cells: int) -> int:
	var total := 0
	for cell in range(cells):
		total += int(ext.get_population_cell_summary(cell).get("population", 0))
	return total

func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1

func _sum_i64(values: PackedInt64Array) -> int:
	var total := 0
	for value in values:
		total += int(value)
	return total
