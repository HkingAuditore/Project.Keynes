extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryTestHelper = preload("res://tests/country/country_test_helper.gd")

var _failures := 0

func _init() -> void:
	_run()
	print("=== economy cadence runtime %s ===" % ("PASS" if _failures == 0 else "FAIL"))
	quit(0 if _failures == 0 else 1)

func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1

func _run() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		print("  [SKIP] DCWorldExt unavailable")
		return
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	_test_opening_daily(compiled)
	_test_timing_invariance(compiled)
	_test_injected_mid_and_wide(compiled)
	_test_mid_cycle_lock_holds(compiled)
	_test_no_missed_cells_on_n3(compiled)
	_test_sparse_live_workset(compiled)
	_test_demand_basis_worker_parity(compiled)
	_test_save_restore_keeps_buckets(compiled)
	_test_ecp2_owned_state_roundtrip(compiled)
	_test_food_access_between_settlements(compiled)
	_test_food_shortage_and_cadence_change(compiled)
	_test_food_production_between_settlements(compiled)

func _test_food_access_between_settlements(compiled: Dictionary) -> void:
	# Every cell can afford ample food. A cell outside today's market bucket
	# must keep its last completed observation, including across N changes.
	const CELLS := 10
	var stock := PackedInt64Array()
	stock.resize(CELLS * (compiled.good_ids as PackedStringArray).size())
	stock.fill(1000000000)
	var cadence_profile := _profile()
	var n_values := [int(cadence_profile.market_min_cycle_days),
		int(cadence_profile.market_max_cycle_days)]
	var middle_n := int(cadence_profile.market_min_cycle_days +
		(cadence_profile.market_max_cycle_days - cadence_profile.market_min_cycle_days) / 2)
	if not n_values.has(middle_n):
		n_values.insert(1, middle_n)
	for n in n_values:
		var options := {"economy_cadence_force_market_days": n,
			"starvation_death_rate_q32": 0}
		var scalar := _boot(compiled, CELLS, 0.01, 0.01, 811 + n,
			options.merged({"worker_enabled": false}), {"stock": stock})
		var worker := _boot(compiled, CELLS, 0.01, 0.01, 811 + n,
			options.merged({"worker_enabled": true, "worker_market_threshold": 1,
				"worker_tasks_hint": 4}), {"stock": stock})
		var minimum_access := 65536
		var snapshots_agree := true
		var conserved := true
		for day in range(n * 3):
			var report := _run_day(scalar, day)
			var worker_report := _run_day(worker, day)
			for result in [report, worker_report]:
				conserved = conserved and bool(result.get("done", false)) \
					and not bool(result.get("fatal", false)) \
					and int(result.get("locked_market_cycle_days", 0)) == n \
					and int(result.get("population_error", 1)) == 0 \
					and int(result.get("money_error", 1)) == 0 \
					and int(result.get("goods_error", 1)) == 0
			for cell in range(CELLS):
				var summary: Dictionary = scalar.get_population_cell_summary(cell)
				var snapshot: Dictionary = scalar.get_population_cell_snapshot(cell, false)
				var access := int(summary.get("food_access_q16", 0))
				snapshots_agree = snapshots_agree and access == int(
					snapshot.get("food_access_q16", -1))
				if day >= n:
					minimum_access = mini(minimum_access, access)
		_expect("N=%d funded food access persists between cell settlements (min=%d)" %
			[n, minimum_access], minimum_access > 0 and n >= int(cadence_profile.market_min_cycle_days)
			and n <= int(cadence_profile.market_max_cycle_days))
		_expect("N=%d summary/detail food access agree and ledgers conserve" % n,
			snapshots_agree and conserved)
		_expect("N=%d food snapshots preserve scalar/worker hash parity" % n,
			scalar.get_economy_state_hash() == worker.get_economy_state_hash())
		var captured: Dictionary = scalar.capture_economy_ecp2(0)
		var restored := _boot(compiled, CELLS, 0.01, 0.01, 811 + n,
			options.merged({"worker_enabled": false}), {"stock": stock})
		_run_day(restored, 0)
		var restored_result: Dictionary = restored.restore_economy_ecp2(
			captured.get("bytes", PackedByteArray()))
		if not bool(restored_result.get("ok", false)):
			print("  [info] food ECP2 restore failed: ", restored_result)
		_expect("N=%d food snapshots survive ECP2 roundtrip" % n,
			bool(captured.get("ok", false)) and bool(restored_result.get("ok", false))
			and restored.get_economy_state_hash() == scalar.get_economy_state_hash()
			and int(restored.get_population_cell_summary(0).get("food_access_q16", 0)) >= 62259)

func _test_food_shortage_and_cadence_change(compiled: Dictionary) -> void:
	var empty := _boot(compiled, 10, 0.01, 0.01, 821,
		{"economy_cadence_force_market_days": 5, "starvation_death_rate_q32": 0})
	var shortage_correct := true
	for day in range(10):
		_run_day(empty, day)
		for cell in range(10):
			var access := int(empty.get_population_cell_summary(cell).get("food_access_q16", -1))
			# An unobserved cell keeps the bootstrap default. Once observed,
			# genuine zero consumption must stay zero, even between settlements.
			shortage_correct = shortage_correct and access == (65536 if cell % 5 > day else 0)
	_expect("unsettled cells stay unobserved and real food shortage remains zero", shortage_correct)
	var stock := PackedInt64Array()
	stock.resize(10 * (compiled.good_ids as PackedStringArray).size())
	stock.fill(1000000000)
	var changing := _boot(compiled, 10, 1000000.0, 1000000.0, 822, {}, {"stock": stock})
	var stable := true
	var saw_daily := false
	var stayed_daily := true
	for day in range(15):
		if day == 4:
			changing.inject_economy_cadence_timing(0.01, 0.01)
		var report := _run_day(changing, day)
		var n := int(report.get("locked_market_cycle_days", 0))
		saw_daily = saw_daily or n == 1
		stayed_daily = stayed_daily and n == 1
		if day >= 5:
			for cell in range(10):
				stable = stable and int(changing.get_population_cell_summary(cell).get(
					"food_access_q16", 0)) >= 62259
	_expect("food access stays correct while timing changes and settlement stays daily",
		stable and saw_daily and stayed_daily)

func _test_food_production_between_settlements(compiled: Dictionary) -> void:
	# A workshop with ample inputs emits food so this test isolates snapshot
	# publication from natural-resource supply.
	var catalog := compiled.duplicate(true)
	var workshop := (catalog.building_type_ids as PackedStringArray).find("knapping_workshop")
	var signature := (catalog.signature_keys as PackedStringArray).find("artisan|default")
	var food := (catalog.good_ids as PackedStringArray).find("gathered_plants")
	var output_offsets: PackedInt32Array = catalog.building_output_offsets
	var goods: PackedInt32Array = catalog.building_output_good_ids
	var quantities: PackedInt64Array = catalog.building_output_quantities
	for i in range(output_offsets[workshop], output_offsets[workshop + 1]):
		goods[i] = food
		quantities[i] = 100000
	catalog.building_output_good_ids = goods
	catalog.building_output_quantities = quantities
	var stock := PackedInt64Array()
	stock.resize(5 * (catalog.good_ids as PackedStringArray).size())
	stock.fill(1000000000)
	var ext := _boot(catalog, 5, 0.01, 0.01, 823,
		{"economy_cadence_force_market_days": 5, "starvation_death_rate_q32": 0}, {
		"stock": stock, "building_cells": PackedInt32Array([0, 1, 2, 3, 4]),
		"building_type_ids": PackedInt32Array([workshop, workshop, workshop, workshop, workshop]),
		"building_owner_signature_ids": PackedInt32Array([signature, signature, signature, signature, signature]),
		"building_counts": PackedInt64Array([1, 1, 1, 1, 1])}, "artisan|default")
	var previous := {}
	var preserved := true
	for day in range(10):
		_run_day(ext, day)
		for cell in range(5):
			var summary: Dictionary = ext.get_population_cell_summary(cell)
			var output := int(summary.get("local_food_output_eq_per_day", 0))
			if cell == day % 5:
				preserved = preserved and output > 0
				previous[cell] = output
			elif previous.has(cell):
				preserved = preserved and output == int(previous[cell])
	_expect("local food production persists outside the settled bucket", preserved)


func _test_opening_daily(compiled: Dictionary) -> void:
	var ext := _boot(compiled, 1, 0.01, 0.01, 11)
	var report := _run_day(ext, 0)
	var plan_days := int(report.get("locked_plan_cycle_days", 0))
	var invest_days := int(report.get("locked_investment_cycle_days", 0))
	var profile := _profile()
	_expect("opening world uses daily settlement and configured fixed reviews",
		int(report.get("locked_market_cycle_days", 0)) == 1 and
		plan_days == int(profile.building_plan_days) and
		invest_days == int(profile.investment_review_days) and
		int(report.get("locked_slow_cycle_days", 0)) == plan_days and
		int(report.get("epoch_days", 0)) == 1)
	_expect("opening cell settles on sample day",
		bool(report.get("done", false)) and not bool(report.get("fatal", false)) and
		int(report.get("newest_state_day", -2)) == 0 and
		int(report.get("money_error", 1)) == 0 and int(report.get("goods_error", 1)) == 0)
	report = _run_day(ext, 1)
	_expect("second day still daily with injected fast timing",
		int(report.get("locked_market_cycle_days", 0)) == 1 and
		int(report.get("newest_state_day", -2)) == 1)
	var market_ms := float(report.get("cadence_market_ms_per_knife", 0.0))
	var last_market := float(report.get("last_completed_building_employment_ms", 0.0)) \
		+ float(report.get("last_completed_building_production_ms", 0.0)) \
		+ float(report.get("last_completed_household_market_prepare_ms", 0.0)) \
		+ float(report.get("last_completed_household_market_merge_ms", 0.0)) \
		+ float(report.get("last_completed_aggregate_publish_ms", 0.0))
	_expect("cadence knife ms stays on completed-COMMIT order of magnitude",
		market_ms <= 0.0 or last_market <= 0.0 or market_ms < maxf(8.0, last_market * 8.0))

func _test_injected_mid_and_wide(compiled: Dictionary) -> void:
	var profile := _profile()
	for timing in [20.0, 1000000.0]:
		var ext := _boot(compiled, 64, timing, timing, 21, {
			"investment_cells_per_slice": 1, "building_plan_cells_per_slice": 1})
		var report := _run_day(ext, 1)
		_expect("timing %s does not change daily settlement or fixed review periods" % timing,
			int(report.get("locked_market_cycle_days", 0)) == 1 and
			int(report.get("epoch_days", 0)) == 1 and
			int(report.get("due_cells", 0)) == 64 and
			int(report.get("locked_plan_cycle_days", 0)) == int(profile.building_plan_days) and
			int(report.get("locked_investment_cycle_days", 0)) == int(profile.investment_review_days))

func _test_timing_invariance(compiled: Dictionary) -> void:
	# The old implementation must fail this: machine time selected different
	# settlement cells. Compare every day through both fixed review boundaries.
	var options := {"building_plan_days": 7, "investment_review_days": 23,
		"starvation_death_rate_q32": 0}
	var reference := _boot(compiled, 12, 0.01, 0.01, 24,
		options.merged({"worker_enabled": false}))
	var loaded := _boot(compiled, 12, 1000000.0, 1000000.0, 24,
		options.merged({"worker_enabled": true, "worker_market_threshold": 1,
			"worker_tasks_hint": 4, "building_plan_cells_per_slice": 1,
			"investment_cells_per_slice": 1}))
	for day in range(1, 34):
		var cost := 0.01 if day % 2 == 0 else 1000000.0
		loaded.inject_economy_cadence_timing(cost, cost, cost)
		var a := _run_day(reference, day)
		var b := _run_day(loaded, day)
		for report in [a, b]:
			_expect("day %d covers every live cell once under fixed rules" % day,
				bool(report.get("done", false)) and not bool(report.get("fatal", false)) and
				int(report.get("epoch_days", 0)) == 1 and int(report.get("due_cells", 0)) == 12 and
				int(report.get("locked_market_cycle_days", 0)) == 1 and
				int(report.get("locked_plan_cycle_days", 0)) == 7 and
				int(report.get("locked_investment_cycle_days", 0)) == 23 and
				int(report.get("population_error", 1)) == 0 and
				int(report.get("money_error", 1)) == 0 and int(report.get("goods_error", 1)) == 0)
		_expect("day %d state agrees across timing, worker and slice sizes" % day,
			reference.get_economy_state_hash() == loaded.get_economy_state_hash())


func _test_mid_cycle_lock_holds(compiled: Dictionary) -> void:
	var ext := _boot(compiled, 10, 1000000.0, 1000000.0, 31,
		{"economy_cadence_force_market_days": 5})
	_expect("forced five-day lock at bootstrap",
		int(ext.get_economy_report().get("locked_market_cycle_days", 0)) == 5)
	var before_plan := int(ext.get_economy_report().get("locked_plan_cycle_days", 0))
	var before_invest := int(ext.get_economy_report().get("locked_investment_cycle_days", 0))
	ext.inject_economy_cadence_timing(0.01, 0.01)
	var day1 := _run_day(ext, 1)
	_expect("timing inject does not change N/P/I inside the cycle",
		int(day1.get("locked_market_cycle_days", 0)) == 5 and
		int(day1.get("market_cycle_start_day", -1)) == 0 and
		int(day1.get("locked_plan_cycle_days", 0)) == before_plan and
		int(day1.get("locked_investment_cycle_days", 0)) == before_invest)

func _test_no_missed_cells_on_n3(compiled: Dictionary) -> void:
	var ext := _boot(compiled, 9, 20.0, 20.0, 41,
		{"economy_cadence_force_market_days": 3})
	var n := int(ext.get_economy_report().get("locked_market_cycle_days", 0))
	_expect("explicit legacy fixture uses a three-day lock", n == 3)
	var seen := {}
	for day in range(n):
		var report := _run_day(ext, day)
		_expect("day %d conserves" % day,
			int(report.get("money_error", 1)) == 0 and
			int(report.get("goods_error", 1)) == 0 and
			not bool(report.get("fatal", false)))
		seen[day] = int(report.get("due_cells", 0))
	var total := 0
	for day in seen.keys():
		total += int(seen[day])
	_expect("one cycle covers every populated cell once", total == 9)
	var hash_a: int = ext.get_economy_state_hash()
	var twin := _boot(compiled, 9, 20.0, 20.0, 41,
		{"economy_cadence_force_market_days": 3})
	for day in range(n):
		_run_day(twin, day)
	_expect("injected timing makes N/P/I sequence repeatable",
		hash_a == twin.get_economy_state_hash())


func _test_sparse_live_workset(compiled: Dictionary) -> void:
	var ext := _boot_sparse(compiled, 12, [0, 4, 8], 0.01, 0.01, 71)
	var live: PackedInt32Array = ext.get_economy_live_cells()
	_expect("sparse fixture exposes three live cells", live.size() == 3)
	var n := int(ext.get_economy_report().get("locked_market_cycle_days", 0))
	_expect("sparse fixture still locks a 1-5 market cycle", n >= 1 and n <= 5)
	var total := 0
	for day in range(n):
		var report := _run_day(ext, day)
		_expect("sparse day %d conserves" % day,
			int(report.get("money_error", 1)) == 0 and
			int(report.get("goods_error", 1)) == 0 and
			not bool(report.get("fatal", false)))
		total += int(report.get("due_cells", -1))
		_expect("sparse due_cells stay inside the live set",
			int(report.get("due_cells", -1)) <= 3 and
			int(report.get("economy_live_cells", 0)) == 3)
		var cache: Dictionary = ext.get_economy_report().get("demand_basis_cache", {})
		_expect("sparse day %d has fresh rows only for its due markets" % day,
			int(cache.get("sample_day", -1)) == day and
			int(cache.get("valid_cells", -2)) == int(report.get("due_cells", -1)))
	_expect("one market cycle due_cells sum equals live cells, not cell_count",
		total == 3)


func _test_demand_basis_worker_parity(compiled: Dictionary) -> void:
	# Two cells have wages, retention and household demand. The other markets
	# reach the cache for the first time only when households start to settle.
	const CELLS := 8
	const SEED := 853
	var workshop := (compiled.building_type_ids as PackedStringArray).find("knapping_workshop")
	var artisan := (compiled.signature_keys as PackedStringArray).find("artisan|default")
	_expect("demand cache fixture has its workshop and owner profession",
		workshop >= 0 and artisan >= 0)
	if workshop < 0 or artisan < 0:
		return
	var buildings := {
		"building_cells": PackedInt32Array([0, CELLS - 1]),
		"building_type_ids": PackedInt32Array([workshop, workshop]),
		"building_owner_signature_ids": PackedInt32Array([artisan, artisan]),
		"building_counts": PackedInt64Array([1, 1]),
	}
	var options := {"economy_cadence_force_market_days": 1, "starvation_death_rate_q32": 0}
	var scalar := _boot(compiled, CELLS, 0.01, 0.01, SEED,
		options.merged({"worker_enabled": false}), buildings, "artisan|default")
	var worker := _boot(compiled, CELLS, 0.01, 0.01, SEED,
		options.merged({"worker_enabled": true, "worker_tasks_hint": 4}), buildings,
		"artisan|default")
	var temperatures := PackedFloat32Array()
	temperatures.resize(CELLS)
	for day in range(3):
		temperatures.fill(0.25 + 0.25 * day)
		for ext in [scalar, worker]:
			ext.write_f32_range(ext.component_id(&"cell_temp"), 0, temperatures)
		var scalar_result := _run_day(scalar, day)
		var worker_result: Dictionary = worker.run_economy_stage_ops_day(day)
		_expect("demand cache day %d commits through Compact and StageOps" % day,
			bool(scalar_result.get("done", false)) and not bool(scalar_result.get("fatal", true))
			and bool(worker_result.get("ok", false)))
		for ext in [scalar, worker]:
			var report: Dictionary = ext.get_economy_report()
			var cache: Dictionary = report.get("demand_basis_cache", {})
			_expect("demand cache day %d covers the union of building and market cells" % day,
				int(cache.get("sample_day", -1)) == day and
				int(cache.get("registered_cells", -1)) == CELLS and
				int(cache.get("valid_cells", -1)) == CELLS)
			_expect("demand cache day %d conserves all three ledgers" % day,
				int(report.get("population_error", -1)) == 0 and
				int(report.get("money_error", -1)) == 0 and
				int(report.get("goods_error", -1)) == 0)
		var scalar_report: Dictionary = scalar.get_economy_report()
		var worker_report: Dictionary = worker.get_economy_report()
		_expect("demand cache day %d exercises serial and parallel household fills" % day,
			int(scalar_report.get("last_completed_market_worker_parallel_dispatches", -1)) == 0
			and int(worker_report.get("last_completed_market_worker_parallel_dispatches", 0)) > 0
			and int(worker_report.get("last_completed_market_worker_tasks_max", 0)) > 1)
		_expect("demand cache day %d has identical complete economy state" % day,
			scalar.get_economy_state_hash() == worker.get_economy_state_hash())
		if day == 0:
			var saved: Dictionary = scalar.capture_economy_ecp2(0)
			_expect("demand cache source saves on the committed day", bool(saved.get("ok", false)))
			if not bool(saved.get("ok", false)):
				return
			var restored: Dictionary = worker.restore_economy_ecp2(saved.bytes)
			var cache: Dictionary = worker.get_economy_report().get("demand_basis_cache", {})
			_expect("same-day restore releases the destination's existing demand rows",
				bool(restored.get("ok", false)) and int(cache.get("sample_day", -1)) == day
				and int(cache.get("registered_cells", -1)) == 0
				and int(cache.get("values_bytes", -1)) == 0
				and worker.get_economy_state_hash() == scalar.get_economy_state_hash())
		elif day == 1:
			_test_demand_cache_restore_rollback(worker)
	var merchant := (compiled.signature_keys as PackedStringArray).find("merchant|default")
	var reboot: Dictionary = worker.bootstrap_economy({
		"cell_indices": PackedInt32Array([CELLS - 1]),
		"signature_ids": PackedInt32Array([merchant]),
		"population": PackedInt64Array([20]),
		"funds": PackedInt64Array([100000000]),
	}, {})
	var reopened: Dictionary = worker.get_economy_report().get("demand_basis_cache", {})
	_expect("a new opening on the same configuration releases old demand storage",
		bool(reboot.get("ok", false)) and int(reopened.get("values_bytes", -1)) == 0
		and int(reopened.get("index_bytes", -1)) == 0)
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var reconfigured: Dictionary = scalar.configure_economy(catalog, _profile(), CELLS, SEED + 1)
	var empty: Dictionary = scalar.get_economy_report().get("demand_basis_cache", {})
	_expect("reconfiguring the runtime releases both demand rows and their cell index",
		bool(reconfigured.get("ok", false)) and int(empty.get("values_bytes", -1)) == 0
		and int(empty.get("index_bytes", -1)) == 0)


func _test_demand_cache_restore_rollback(ext: Object) -> void:
	var saved: Dictionary = ext.capture_economy_ecp2(0)
	_expect("rollback fixture captures current economy", bool(saved.get("ok", false)))
	if not bool(saved.get("ok", false)):
		return
	var candidate: PackedByteArray = saved.bytes
	# ECP2 ABI 4 puts a 128-byte typed envelope before the PKEC header chunk.
	const HEADER := 28 + 128
	var has_header := candidate.size() > HEADER + 6 and candidate.decode_u32(HEADER) == 0x43454b50
	_expect("rollback fixture has a typed envelope followed by PKEC", has_header)
	if not has_header:
		return
	# Preserve the outer envelope checksum so the candidate reaches install.
	candidate.encode_u16(HEADER + 4, 0)
	candidate.encode_s64(16, _fnv_checkpoint(candidate.slice(24)))
	var before: int = ext.get_economy_state_hash()
	var result: Dictionary = ext.restore_economy_ecp2(candidate)
	var cache: Dictionary = ext.get_economy_report().get("demand_basis_cache", {})
	_expect("a rejected install rolls back the economy and clears temporary demand rows",
		not bool(result.get("ok", true)) and String(result.get("reason", "")).ends_with(";rolled_back")
		and ext.get_economy_state_hash() == before and int(cache.get("values_bytes", -1)) == 0
		and int(cache.get("index_bytes", -1)) == 0)


func _test_save_restore_keeps_buckets(compiled: Dictionary) -> void:
	var ext := _boot(compiled, 10, 1000000.0, 1000000.0, 51)
	_run_day(ext, 0)
	_run_day(ext, 1)
	var before_n := int(ext.get_economy_report().get("locked_market_cycle_days", 0))
	var before_start := int(ext.get_economy_report().get("market_cycle_start_day", -1))
	var before_plan := int(ext.get_economy_report().get("locked_plan_cycle_days", 0))
	var before_plan_start := int(ext.get_economy_report().get("plan_cycle_start_day", -1))
	var before_invest := int(ext.get_economy_report().get("locked_investment_cycle_days", 0))
	var before_invest_start := int(ext.get_economy_report().get("investment_cycle_start_day", -1))
	var country_begin: Dictionary = ext.begin_country_save(4096)
	_expect("PKCN save begins", bool(country_begin.get("ok", false)))
	var country_chunks: Array[PackedByteArray] = []
	while true:
		var country_chunk: PackedByteArray = ext.read_country_save_chunk(4096)
		if country_chunk.is_empty():
			break
		country_chunks.append(country_chunk)
	_expect("PKCN save completes", bool(ext.end_country_save().get("ok", false)))
	var before_hash: int = ext.get_economy_state_hash()
	var begin: Dictionary = ext.begin_economy_save(65536)
	_expect("current economy save begins", bool(begin.get("ok", false)) and
		int(begin.get("schema_version", 0)) >= 51)
	var chunks: Array[PackedByteArray] = []
	while true:
		var chunk: PackedByteArray = ext.read_economy_save_chunk(65536)
		if chunk.is_empty():
			break
		chunks.append(chunk)
	_expect("current economy save completes", bool(ext.end_economy_save().get("ok", false)))
	var restored := _new_ext(10)
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	CountryTestHelper.configure_all_technologies(restored, catalog, 10, 51)
	_expect("PKCN restore matches", _restore_country(restored, country_chunks))
	var changed_profile := _profile()
	changed_profile.building_plan_days = before_plan + 10
	changed_profile.investment_review_days = before_invest + 10
	restored.configure_economy(catalog, changed_profile, 10, 51)
	restored.begin_economy_restore()
	for chunk in chunks:
		restored.feed_economy_restore_chunk(chunk)
	var end: Dictionary = restored.end_economy_restore()
	_expect("restore keeps locked cadence",
		bool(end.get("ok", false)) and
		int(restored.get_economy_report().get("locked_market_cycle_days", 0)) == before_n and
		int(restored.get_economy_report().get("market_cycle_start_day", -2)) == before_start and
		int(restored.get_economy_report().get("locked_plan_cycle_days", 0)) == before_plan and
		int(restored.get_economy_report().get("plan_cycle_start_day", -2)) == before_plan_start and
		int(restored.get_economy_report().get("locked_investment_cycle_days", 0)) == before_invest and
		int(restored.get_economy_report().get("investment_cycle_start_day", -2)) == before_invest_start and
		restored.get_economy_state_hash() == before_hash)

func _test_ecp2_owned_state_roundtrip(compiled: Dictionary) -> void:
	var source := _boot(compiled, 4, 20.0, 20.0, 611)
	var source_report := _run_day(source, 0)
	_expect("ECP2 source reaches a committed boundary",
		bool(source_report.get("done", false)) and
		not bool(source_report.get("fatal", false)))
	_expect("ECP2 capture/restore API is exported",
		source.has_method("capture_economy_ecp2") and
		source.has_method("restore_economy_ecp2"))
	var captured: Dictionary = source.capture_economy_ecp2(0)
	var owned_bit := 1 << 17
	_expect("ECP2 capture contains independent OwnedState SoA domain",
		bool(captured.get("ok", false)) and
		(int(captured.get("authority_domain_mask", 0)) & owned_bit) != 0 and
		int(captured.get("byte_count", 0)) > 0)
	if not bool(captured.get("ok", false)):
		return
	var twin := _boot(compiled, 4, 20.0, 20.0, 611)
	_run_day(twin, 0)
	var restored: Dictionary = twin.restore_economy_ecp2(
		captured.get("bytes", PackedByteArray()))
	if not bool(restored.get("ok", false)):
		print("  [info] ECP2 restore reason=", restored.get("reason", ""))
	else:
		print("  [info] ECP2 hashes source=", source.get_economy_state_hash(),
			" twin=", twin.get_economy_state_hash())
	_expect("ECP2 typed OwnedState restores atomically",
		bool(restored.get("ok", false)) and
		int(twin.get_economy_state_hash()) == int(source.get_economy_state_hash()))
	var valid_wire := PackedByteArray(captured.bytes)
	var restored_wire: Dictionary = twin.capture_economy_ecp2(0)
	_expect("rain observations and their frozen thresholds survive restore exactly",
		_owned_block(valid_wire, 13) == _owned_block(restored_wire.get("bytes", PackedByteArray()), 13)
		and not _owned_block(valid_wire, 13).is_empty())
	var before_rejections: int = twin.get_economy_state_hash()
	for mutation in ["old_version", "unknown_block", "invalid_rain", "invalid_shape", "trailing_bytes"]:
		var bad := _invalid_rain_checkpoint(valid_wire, mutation)
		var refusal: Dictionary = twin.restore_economy_ecp2(bad)
		_expect("self-consistent but invalid climate checkpoint is rejected: " + mutation,
			not refusal.get("ok", true) and twin.get_economy_state_hash() == before_rejections)
		var after_refusal: Dictionary = twin.capture_economy_ecp2(0)
		_expect("invalid climate payload leaves the previous continuation untouched",
			_owned_block(after_refusal.get("bytes", PackedByteArray()), 13) == _owned_block(valid_wire, 13))

	var damaged: PackedByteArray = (captured.get("bytes", PackedByteArray()) as PackedByteArray).duplicate()
	if damaged.size() > 0:
		damaged[damaged.size() - 1] = damaged[damaged.size() - 1] ^ 1
	var rejected: Dictionary = twin.restore_economy_ecp2(damaged)
	_expect("ECP2 tampered OwnedState is rejected before mutation",
		not bool(rejected.get("ok", true)) and
		String(rejected.get("reason", "")).find("hash") >= 0)
	var options := {"building_plan_cells_per_slice": 1,
		"economy_cadence_force_market_days": 1}
	var mid := _boot(compiled, 4, 0.01, 0.01, 612, options)
	var reference := _boot(compiled, 4, 0.01, 0.01, 612, options)
	for day in range(2):
		var partial: Dictionary = {}
		while true:
			partial = mid.run_economy_slice({"day_index": day})
			if (bool(partial.get("epoch_active", false)) and
				not bool(partial.get("fiscal_reservation_continuation_active", false))):
				break
			if bool(partial.get("done", false)) or bool(partial.get("fatal", false)):
				break
		_expect("ECP2 rejection fixture is actually mid-epoch on day %d" % day,
			bool(partial.get("epoch_active", false)) and not bool(partial.get("done", false)))
		var before: int = mid.get_economy_state_hash()
		for flags in [0, 1, 3]:
			var refused: Dictionary = mid.capture_economy_ecp2(flags)
			_expect("ECP2 refuses incomplete mid-epoch export day=%d flags=%d" % [day, flags],
				not bool(refused.get("ok", true)) and
				String(refused.get("reason", "")) == "save_requires_committed_boundary" and
				mid.get_economy_state_hash() == before)
		var refused_restore: Dictionary = mid.restore_economy_ecp2(
			captured.get("bytes", PackedByteArray()))
		if String(refused_restore.get("reason", "")) != "restore_requires_committed_boundary":
			print("[active-restore] ", refused_restore)
		_expect("ECP2 refuses replacement of an active epoch without mutation",
			not bool(refused_restore.get("ok", true)) and
			String(refused_restore.get("reason", "")) == "restore_requires_committed_boundary" and
			mid.get_economy_state_hash() == before)
		var continued := _run_day(mid, day)
		var reference_report := _run_day(reference, day)
		_expect("ECP2 rejected save leaves the original calculation intact",
			bool(continued.get("done", false)) and not bool(continued.get("fatal", false)) and
			bool(reference_report.get("done", false)) and
			mid.get_economy_state_hash() == reference.get_economy_state_hash())
	var completed: Dictionary = mid.capture_economy_ecp2(0)
	var completed_restore: Dictionary = reference.restore_economy_ecp2(
		completed.get("bytes", PackedByteArray()))
	_expect("ECP2 saves and restores after the pending calculation commits",
		bool(completed.get("ok", false)) and bool(completed_restore.get("ok", false)) and
		mid.get_economy_state_hash() == reference.get_economy_state_hash())

func _restore_country(ext: Object, chunks: Array) -> bool:
	if not bool(ext.begin_country_restore().get("ok", false)):
		return false
	for value in chunks:
		if not bool(ext.feed_country_restore_chunk(
				value as PackedByteArray).get("ok", false)):
			return false
	return bool(ext.end_country_restore().get("ok", false))

func _boot(compiled: Dictionary, cells: int, market_ms: float, slow_ms: float,
		seed: int, extra: Dictionary = {}, market_data: Dictionary = {},
		signature_key: String = "merchant|default") -> Object:
	var ext := _new_ext(cells)
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var profile := _profile()
	for key in extra.keys():
		profile[key] = extra[key]
	_expect("cadence fixture country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, cells, seed))
	var configured: Dictionary = ext.configure_economy(catalog, profile, cells, seed)
	if not bool(configured.get("ok", false)):
		print("  [info] cadence configuration failed: ", configured)
	_expect("cadence fixture configures", bool(configured.get("ok", false)))
	ext.inject_economy_cadence_timing(market_ms, slow_ms)
	var signature: int = (compiled.signature_keys as PackedStringArray).find(
		signature_key)
	var cell_indices := PackedInt32Array()
	var signatures := PackedInt32Array()
	var populations := PackedInt64Array()
	var funds := PackedInt64Array()
	for cell in range(cells):
		cell_indices.append(cell)
		signatures.append(signature)
		populations.append(20)
		funds.append(100000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": cell_indices,
		"signature_ids": signatures,
		"population": populations,
		"funds": funds,
	}, market_data)
	_expect("cadence fixture bootstraps", bool(boot.get("ok", false)))
	return ext


func _boot_sparse(compiled: Dictionary, cells: int, live_cells: Array, market_ms: float,
		slow_ms: float, seed: int) -> Object:
	var ext := _new_ext(cells)
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var profile := _profile()
	_expect("sparse cadence fixture country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, cells, seed))
	_expect("sparse cadence fixture configures",
		bool(ext.configure_economy(catalog, profile, cells, seed).get("ok", false)))
	ext.inject_economy_cadence_timing(market_ms, slow_ms)
	var signature: int = (compiled.signature_keys as PackedStringArray).find(
		"merchant|default")
	var cell_indices := PackedInt32Array()
	var signatures := PackedInt32Array()
	var populations := PackedInt64Array()
	var funds := PackedInt64Array()
	for cell in live_cells:
		cell_indices.append(int(cell))
		signatures.append(signature)
		populations.append(20)
		funds.append(100000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": cell_indices,
		"signature_ids": signatures,
		"population": populations,
		"funds": funds,
	}, {})
	_expect("sparse cadence fixture bootstraps", bool(boot.get("ok", false)))
	return ext


func _profile() -> Dictionary:
	var profile: Dictionary = load(
		"res://data/economy/default_economy.tres").to_native_profile()
	profile.market_scope = WorldDifficulty.MarketScope.ADMIN_DISTRICT
	profile.market_runtime_mode = "ACTIVE"
	profile.market_cycle_days = 5
	profile.market_min_cycle_days = 1
	profile.market_max_cycle_days = 5
	profile.economy_cadence_target_ms = 8.0
	return profile

func _new_ext(cells: int) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(cells)
	var climate := PackedFloat32Array()
	climate.resize(cells)
	climate.fill(0.5)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(sid, 0, climate)
	var zeros := PackedByteArray()
	zeros.resize(cells)
	zeros.fill(0)
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation",
			&"cell_is_water", &"cell_has_river", &"cell_weather_type", &"cell_cover"]:
		var sid: int = ext.register_component(slot_name, 2, 1, false)
		ext.write_u8_range(sid, 0, zeros)
	return ext

func _run_day(ext: Object, day: int) -> Dictionary:
	var report := {}
	while true:
		report = ext.run_economy_slice({"day_index": day})
		if bool(report.get("done", false)) or bool(report.get("fatal", false)):
			return report
	return report


func _owned_offset(wire: PackedByteArray) -> int:
	var cursor := 28 + wire.decode_u32(24)
	while cursor < wire.size():
		if wire.decode_u32(cursor) == 1 << 17: return cursor
		cursor += 8 + wire.decode_u32(cursor + 4)
	return -1

func _block_offset(wire: PackedByteArray, owned: int, block: int) -> int:
	var cursor := owned + 8 + 40
	var end := owned + 8 + wire.decode_u32(owned + 4)
	while cursor < end:
		if wire.decode_u32(cursor) == block: return cursor
		cursor += 8 + wire.decode_u32(cursor + 4)
	return -1

func _owned_block(wire: PackedByteArray, block: int) -> PackedByteArray:
	if wire.is_empty(): return PackedByteArray()
	var owner := _owned_offset(wire)
	if owner < 0: return PackedByteArray()
	var offset := _block_offset(wire, owner, block)
	if offset < 0: return PackedByteArray()
	return wire.slice(offset + 8, offset + 8 + wire.decode_u32(offset + 4))

func _fnv_checkpoint(bytes: PackedByteArray) -> int:
	var hash := 1469598103934665603
	for byte in bytes: hash = (hash ^ byte) * 1099511628211
	return hash

func _invalid_rain_checkpoint(wire: PackedByteArray, mutation: String) -> PackedByteArray:
	var out := wire.duplicate()
	var owner := _owned_offset(out)
	var block := _block_offset(out, owner, 13)
	_expect("malformed fixture starts with an explicit versioned rain block", owner >= 0 and block >= 0)
	if owner < 0 or block < 0: return PackedByteArray()
	match mutation:
		"old_version": out.encode_u32(owner + 12, 3)
		"unknown_block": out.encode_u32(block, 14)
		"invalid_rain": out.encode_s32(block + 12, 2)
		"invalid_shape": out.encode_u32(block + 8, 0)
		"trailing_bytes":
			# The threshold lane is legitimately empty without family effects.
			# A false nonempty count must fail shape/truncation validation.
			var count := out.decode_u32(block + 8)
			out.encode_u32(block + 12 + 4 * count, 1)
	# Recompute checksums to exercise semantic rejection, not checksum rejection.
	out.encode_s64(owner + 40, _fnv_checkpoint(out.slice(owner + 48,
		owner + 8 + out.decode_u32(owner + 4))))
	out.encode_s64(16, _fnv_checkpoint(out.slice(24)))
	return out
