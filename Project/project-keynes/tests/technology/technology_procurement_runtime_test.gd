extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryFacadeScript = preload("res://scripts/country/country_facade.gd")
const _ModifierCatalogScript = preload("res://scripts/modifier/modifier_catalog.gd")

var _failures := 0

func _init() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		print("[SKIP] DCWorldExt unavailable")
		quit()
		return
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(compiled.get("ok", false)))
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	_register_environment(ext)
	var modifier_catalog: Dictionary = _ModifierCatalogScript.load_default().compile_native_catalog()
	var country = CountryFacadeScript.new()
	_expect("country configures", bool(country.configure(ext, 1, 9042,
		load("res://data/country/default_country.tres"), compiled, null, modifier_catalog).get("ok", false)))
	var gathering := (compiled.technology_ids as PackedStringArray).find(
		"tech.gathering")
	var maize_identification := (compiled.technology_ids as PackedStringArray).find(
		"tech.maize_identification")
	var early_knowledge := (compiled.technology_ids as PackedStringArray).find(
		"tech.early_knowledge_institution")
	var country_packet := {
		"country_ids": PackedStringArray(["country.procurement"]),
		"country_names": PackedStringArray(["Procurement"]),
		"country_cash": PackedInt64Array([100000000]),
		"territory_offsets": PackedInt32Array([0, 1]),
		"territory_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, 3]),
		"technology_indices": PackedInt32Array([
			gathering, maize_identification, early_knowledge]),
	}
	_expect("country bootstraps", bool(country.bootstrap(
		PackedByteArray([0]), country_packet).get("ok", false)))
	var handle := int(country.cell_summary(0).country_handle)
	_expect("research evidence queues", bool(country.discover_research_signal(
		handle, &"bio.maize", 0, 1, 0, 1).get("ok", false)))
	_expect("research evidence commits", bool(ext.run_country_slice(
		{"day_index": 0}).get("done", false)))
	_expect("research demand and budget queue", bool(country.enqueue_research(
		handle, &"tech.wild_maize_collection", 0, -1, 1, 10).get("ok", false))
		and bool(country.set_research_auto_purchase(handle, true, 1, 11).get("ok", false)))
	_expect("policy commits before market settlement",
		bool(ext.run_country_slice({"day_index": 1}).get("done", false)))

	var native_catalog := compiled.duplicate(false)
	native_catalog.erase("ok")
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	# Keep the production default so research consumption is exercised while a
	# multi-day economy epoch is still frozen.
	profile.market_cycle_days = 5
	profile.market_runtime_mode = "ACTIVE"
	var economy_config: Dictionary = ext.configure_economy(native_catalog, profile, 1, 9042)
	if not bool(economy_config.get("ok", false)):
		print("  economy configure diagnostic=", economy_config)
	_expect("economy configures", bool(economy_config.get("ok", false)))
	_expect("inspector trace enables for research procurement",
		bool(ext.set_economy_inspector_trace_cell(0).get("ok", false)))
	var signatures: PackedStringArray = compiled.signature_keys
	var merchant := signatures.find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize((compiled.good_ids as PackedStringArray).size())
	stock.fill(0)
	var points_good := (compiled.good_ids as PackedStringArray).find("technology_points")
	stock[points_good] = 100000
	_expect("merchant market with technology stock bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]),
		"signature_ids": PackedInt32Array([merchant]),
		"population": PackedInt64Array([10]),
		"funds": PackedInt64Array([0]),
	}, {"stock": stock}).get("ok", false)))
	var before := country.research_snapshot(handle)
	var before_cash := int(country.snapshot(handle).cash)
	var merchant_income_before := _merchant_epoch_income(ext)
	var continuation_trace: Array[Dictionary] = []
	var trace_report := {}
	for slice in range(12):
		trace_report = ext.run_economy_slice({
			"day_index": 0, "tick_index": 5000 + slice,
			"slice_budget_ms": 8.0})
		var trace := {
			"stage": String(trace_report.get("stage", "")),
			"phase": int(trace_report.get(
				"country_research_procurement_continuation_phase", 0)),
			"active": bool(trace_report.get(
				"country_research_procurement_continuation_active", false)),
			"transaction_id": int(trace_report.get(
				"country_research_procurement_continuation_transaction_id", 0)),
			"country_cash": int(country.snapshot(handle).cash),
			"procured": int(trace_report.get(
				"government_research_procured_points", 0)),
		}
		continuation_trace.append(trace)
		if bool(trace_report.get("fatal", false)) or \
				int(trace_report.get("government_research_procured_points", 0)) > 0:
			break
	var trace_phases: Array[int] = []
	var trace_transaction_ids: Array[int] = []
	for trace in continuation_trace:
		if bool(trace.active):
			trace_phases.append(int(trace.phase))
			trace_transaction_ids.append(int(trace.transaction_id))
	_expect("research procurement persists its phase across Economy slices",
		trace_phases.size() >= 4
		and trace_phases[0] == 1
		and trace_phases[1] == 2
		and trace_phases[2] == 3
		and trace_phases[3] == 4)
	_expect("research procurement keeps one transaction identity while yielding",
		trace_transaction_ids.size() >= 2
		and trace_transaction_ids[0] == 0
		and trace_transaction_ids[1] > 0
		and trace_transaction_ids.slice(1).all(func(value: int) -> bool:
			return value == trace_transaction_ids[1]))
	var first_committed_cash := before_cash
	for trace in continuation_trace:
		if int(trace.phase) >= 4 and bool(trace.active):
			first_committed_cash = int(trace.country_cash)
			break
	_expect("Country assets remain reserved until commit phase",
		continuation_trace.size() >= 3
		and int(continuation_trace[0].country_cash) == before_cash
		and int(continuation_trace[1].country_cash) == before_cash
		and int(continuation_trace[2].country_cash) == before_cash
		and first_committed_cash < before_cash)
	# A newly bootstrapped economy begins at its own sample day zero even when
	# the country fixture used an earlier day to commit discovery evidence.
	var report := _run_until_procurement(ext, 0)
	var after_purchase := country.research_snapshot(handle)
	var after_cash := int(country.snapshot(handle).cash)
	var merchant_income_after := _merchant_epoch_income(ext)
	if int(report.get("government_research_procured_points", 0)) <= 0:
		print("  procurement diagnostic=", {
			"done": report.get("done"), "fatal": report.get("fatal"),
			"stage": report.get("stage"), "reason": report.get("reason"),
			"points": report.get("government_research_procured_points"),
			"orders": report.get("government_research_procurement_orders"),
			"cash": report.get("government_research_procurement_cash"),
			"before": before, "after": after_purchase})
	_expect("government buys remaining market technology points",
		not bool(report.get("fatal", false))
		and int(report.get("government_research_procured_points", 0)) > 0
		and int(after_purchase.technology_points_stock) > int(before.technology_points_stock)
		and after_cash < before_cash
		and int(report.get("market_cycle_days", 0)) == 1)
	var purchased := int(after_purchase.technology_points_stock)
	var research_day: Dictionary = ext.run_country_slice({"day_index": 2})
	var after_research: Dictionary = country.research_snapshot(handle)
	var consumed_day1 := int(after_research.consumed_total)
	# Idle empty-domain weights redirect into the live queue domain, so day-1
	# may consume more than equal-weight 1/4; unused points stay in treasury
	# stock rather than deferred_unallocated.
	_expect("purchased stock enters research on the next country day",
		bool(research_day.get("done", false))
		and consumed_day1 > 0
		and int(after_research.deferred_unallocated_points) == 0
		and int(after_research.technology_points_stock) == purchased - consumed_day1)
	var research_day2: Dictionary = ext.run_country_slice({"day_index": 3})
	var after_research2: Dictionary = country.research_snapshot(handle)
	_expect("empty-domain shares redirect instead of parking unallocated",
		bool(research_day2.get("done", false))
		and int(after_research2.deferred_unallocated_points) == 0
		and int(after_research2.consumed_total) >= consumed_day1
		and int(after_research2.technology_points_stock) ==
			purchased - int(after_research2.consumed_total))
	var in_flight: Dictionary = ext.run_economy_slice({"day_index": 2, "tick_index": 2000})
	_expect("research consumption is accepted during the frozen epoch",
		not bool(in_flight.get("fatal", false))
		and not bool(in_flight.get("done", false)))
	var closing := _run_day(ext, 4)
	var research_consumed_in_epoch := int(after_research2.consumed_total) - int(before.consumed_total)
	_expect("in-epoch research goods stay conserved",
		bool(closing.get("done", false))
		and not bool(closing.get("fatal", false))
		and int(closing.get("goods_error", 1)) == 0
		and int(closing.get("country_research_goods_consumed", 0)) == research_consumed_in_epoch)
	# 现金去向：科研采购把国库现金付给本地商人，一分不差地记在商人 epoch_income 上。
	var procurement_cash := int(report.get("government_research_procurement_cash", 0))
	_expect("research procurement cash leaves the treasury one-for-one",
		procurement_cash > 0 and before_cash - after_cash == procurement_cash)
	_expect("research procurement cash reaches local merchants",
		merchant_income_after - merchant_income_before >= procurement_cash)
	var merchant_pop: Dictionary = ext.get_population_cell_snapshot(0)
	var business_sales := _merchant_cashflow_income(merchant_pop, "merchant_business_sales")
	var other_income := _merchant_cashflow_income(merchant_pop, "other")
	_expect("research procurement cash is traced as merchant_business_sales not other",
		bool(merchant_pop.get("settlement_detail_available", false))
		and business_sales >= procurement_cash
		and other_income == 0)
	# 支出侧：发布出来的财政批次必须把这笔非税支出公布出来，否则国库现金在掉、
	# 国库收支的净额却还是零——这正是玩家看到的「买了科技值但支出是 0」。
	var fiscal: Dictionary = country.fiscal_snapshot(handle)
	var non_tax_values: PackedInt64Array = fiscal.get(
		"non_tax_outflow", PackedInt64Array())
	var non_tax_kinds: PackedStringArray = fiscal.get(
		"non_tax_outflow_kinds", PackedStringArray())
	var research_slot := non_tax_kinds.find("research_purchase")
	_expect("fiscal snapshot names the non-tax outflow kinds",
		non_tax_kinds.find("research_purchase") == 0
		and non_tax_kinds.find("expedition_procurement") == 1)
	_expect("fiscal batch books research procurement as a non-tax expense",
		bool(fiscal.get("ok", false))
		and research_slot >= 0
		and research_slot < non_tax_values.size()
		and int(non_tax_values[research_slot]) == procurement_cash)
	_test_dead_merchant_skips_procurement_without_fatal(compiled)
	_test_shared_market_non_zero_anchor_procurement(compiled)
	print("technology procurement runtime: %s" % ("PASS" if _failures == 0 else "FAIL"))
	quit(0 if _failures == 0 else 1)

func _test_dead_merchant_skips_procurement_without_fatal(compiled: Dictionary) -> void:
	var catalog: Dictionary = compiled.duplicate(true)
	catalog.erase("ok")
	var signatures: PackedStringArray = catalog.signature_keys
	var worker := signatures.find("industrial_worker|default")
	var merchant := signatures.find("merchant|default")
	var death_rates: PackedInt64Array = catalog.signature_death_rate_q32.duplicate()
	death_rates.fill(0)
	death_rates[merchant] = 4294967296
	catalog.signature_death_rate_q32 = death_rates
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	_register_environment(ext)
	var modifier_catalog: Dictionary = _ModifierCatalogScript.load_default().compile_native_catalog()
	var country = CountryFacadeScript.new()
	_expect("dead-merchant country configures", bool(country.configure(ext, 1, 9043,
		load("res://data/country/default_country.tres"), catalog, null, modifier_catalog).get("ok", false)))
	var gathering := (catalog.technology_ids as PackedStringArray).find("tech.gathering")
	var maize_identification := (catalog.technology_ids as PackedStringArray).find(
		"tech.maize_identification")
	var early_knowledge := (catalog.technology_ids as PackedStringArray).find(
		"tech.early_knowledge_institution")
	_expect("dead-merchant country bootstraps", bool(country.bootstrap(
		PackedByteArray([0]), {
			"country_ids": PackedStringArray(["country.dead_merchant_procurement"]),
			"country_names": PackedStringArray(["DeadMerchantProcurement"]),
			"country_cash": PackedInt64Array([100000000]),
			"territory_offsets": PackedInt32Array([0, 1]),
			"territory_cells": PackedInt32Array([0]),
			"technology_offsets": PackedInt32Array([0, 3]),
			"technology_indices": PackedInt32Array([
				gathering, maize_identification, early_knowledge]),
		}).get("ok", false)))
	var handle := int(country.cell_summary(0).country_handle)
	_expect("dead-merchant research evidence queues", bool(country.discover_research_signal(
		handle, &"bio.maize", 0, 1, 0, 1).get("ok", false)))
	_expect("dead-merchant research evidence commits", bool(ext.run_country_slice(
		{"day_index": 0}).get("done", false)))
	_expect("dead-merchant research demand and budget queue", bool(country.enqueue_research(
		handle, &"tech.wild_maize_collection", 0, -1, 1, 10).get("ok", false))
		and bool(country.set_research_auto_purchase(handle, true, 1, 11).get("ok", false)))
	_expect("dead-merchant policy commits",
		bool(ext.run_country_slice({"day_index": 1}).get("done", false)))
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.market_runtime_mode = "ACTIVE"
	_expect("dead-merchant economy configures", bool(ext.configure_economy(
		catalog, profile, 1, 9043).get("ok", false)))
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(1000000000)
	_expect("dead-merchant market bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([worker, merchant]),
		"population": PackedInt64Array([20, 1]),
		"funds": PackedInt64Array([1000000000000, 1000000000000]),
	}, {"stock": stock}).get("ok", false)))
	var death_cycle := _run_day(ext, 0)
	if bool(death_cycle.get("fatal", false)) or int(death_cycle.get("money_error", 0)) != 0:
		print("  dead-merchant procurement diagnostic=", {
			"done": death_cycle.get("done"), "fatal": death_cycle.get("fatal"),
			"reason": death_cycle.get("fatal_reason"), "stage": death_cycle.get("stage"),
			"points": death_cycle.get("government_research_procured_points"),
			"repairs": death_cycle.get("merchant_repairs"),
			"money_error": death_cycle.get("money_error"),
			"goods_error": death_cycle.get("goods_error"),
			"population_error": death_cycle.get("population_error")})
	_expect("dead merchant does not fatal government research procurement",
		bool(death_cycle.get("done", false))
		and not bool(death_cycle.get("fatal", false))
		and String(death_cycle.get("fatal_reason", "")) == ""
		and int(death_cycle.get("money_error", 1)) == 0
		and int(death_cycle.get("goods_error", 1)) == 0
		and int(death_cycle.get("population_error", 1)) == 0)
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var living_merchants := 0
	for flag in population.get("merchant_flags", PackedByteArray()) as PackedByteArray:
		living_merchants += int(flag)
	_expect("structural repair restores a living merchant after skipped procurement",
		living_merchants >= 1
		and int(death_cycle.get("merchant_repairs", 0)) > 0)
	var repaired := _run_day(ext, 1)
	_expect("repeated merchant death still conserves after skipped procurement",
		bool(repaired.get("done", false))
		and not bool(repaired.get("fatal", false))
		and int(repaired.get("money_error", 1)) == 0
		and int(repaired.get("goods_error", 1)) == 0
		and int(repaired.get("population_error", 1)) == 0)

## 共同市场（N:1 行政区划）下 market_id 与锚点地块 cell_id 不再相等：
## cell 0..3 为无主地，国家只占领 cell 4、5（首都 cell 4）并合并成一个共同市场，
## 验证政府科技采购按市场锚点归属国家，而非把 market_id 误当 cell_id 跳过采购。
func _test_shared_market_non_zero_anchor_procurement(compiled: Dictionary) -> void:
	var n := 6
	var catalog: Dictionary = compiled.duplicate(true)
	catalog.erase("ok")
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(n)
	_register_environment(ext, n)
	var modifier_catalog: Dictionary = _ModifierCatalogScript.load_default().compile_native_catalog()
	var country = CountryFacadeScript.new()
	_expect("shared-market procurement country configures", bool(country.configure(
		ext, n, 9044, load("res://data/country/default_country.tres"), compiled, null, modifier_catalog).get("ok", false)))
	var gathering := (compiled.technology_ids as PackedStringArray).find("tech.gathering")
	var maize_identification := (compiled.technology_ids as PackedStringArray).find(
		"tech.maize_identification")
	var early_knowledge := (compiled.technology_ids as PackedStringArray).find(
		"tech.early_knowledge_institution")
	var water := PackedByteArray(); water.resize(n); water.fill(0)
	var landforms := PackedByteArray(); landforms.resize(n); landforms.fill(4)
	var zeros := PackedByteArray(); zeros.resize(n); zeros.fill(0)
	var neighbors := PackedInt32Array()
	neighbors.resize(n * 6)
	neighbors.fill(-1)
	for i in range(n):
		if i > 0:
			neighbors[i * 6 + 0] = i - 1
		if i + 1 < n:
			neighbors[i * 6 + 1] = i + 1
	_expect("shared-market procurement country bootstraps", bool(country.bootstrap(water, {
		"country_ids": PackedStringArray(["country.shared_procurement"]),
		"country_names": PackedStringArray(["SharedProcurement"]),
		"country_cash": PackedInt64Array([100000000]),
		"territory_offsets": PackedInt32Array([0, 2]),
		"territory_cells": PackedInt32Array([4, 5]),
		"capital_cells": PackedInt32Array([4]),
		"technology_offsets": PackedInt32Array([0, 3]),
		"technology_indices": PackedInt32Array([
			gathering, maize_identification, early_knowledge]),
	}).get("ok", false)))
	ext.capture_country_district_topology(neighbors, landforms, zeros, zeros, zeros)
	var handle := int(country.cell_summary(4).country_handle)
	_expect("shared-market research evidence queues", bool(country.discover_research_signal(
		handle, &"bio.maize", 4, 1, 0, 1).get("ok", false)))
	_expect("shared-market research evidence commits", bool(ext.run_country_slice(
		{"day_index": 0}).get("done", false)))
	_expect("shared-market research demand and budget queue", bool(country.enqueue_research(
		handle, &"tech.wild_maize_collection", 0, -1, 1, 10).get("ok", false))
		and bool(country.set_research_auto_purchase(handle, true, 1, 11).get("ok", false)))
	_expect("shared-market policy commits",
		bool(ext.run_country_slice({"day_index": 1}).get("done", false)))
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.market_runtime_mode = "ACTIVE"
	_expect("shared-market procurement economy configures", bool(ext.configure_economy(
		catalog, profile, n, 9044).get("ok", false)))
	_expect("shared-market inspector trace enables",
		bool(ext.set_economy_inspector_trace_cell(4).get("ok", false)))
	var signatures: PackedStringArray = compiled.signature_keys
	var merchant := signatures.find("merchant|default")
	var good_count := (compiled.good_ids as PackedStringArray).size()
	var points_good := (compiled.good_ids as PackedStringArray).find("technology_points")
	var stock := PackedInt64Array()
	stock.resize(good_count * n)
	stock.fill(0)
	var initial_points := 100000
	stock[4 * good_count + points_good] = initial_points
	_expect("shared-market procurement economy bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([4]),
		"signature_ids": PackedInt32Array([merchant]),
		"population": PackedInt64Array([10]),
		"funds": PackedInt64Array([0]),
	}, {"stock": stock}).get("ok", false)))
	var before_research := country.research_snapshot(handle)
	var before_cash := int(country.snapshot(handle).cash)
	var day0 := _run_day(ext, 0)
	var after_research := country.research_snapshot(handle)
	var after_cash := int(country.snapshot(handle).cash)
	var market4: Dictionary = ext.get_market_cell_snapshot(4)
	var stock4: PackedInt64Array = market4.get("stock", PackedInt64Array())
	var procured := int(day0.get("government_research_procured_points", 0))
	var procurement_cash := int(day0.get("government_research_procurement_cash", 0))
	var ok := (
		bool(day0.get("done", false))
		and not bool(day0.get("fatal", false))
		and procured > 0
		and procurement_cash > 0
		and int(after_research.technology_points_stock) > int(before_research.technology_points_stock)
		and int(after_research.technology_points_stock) - int(before_research.technology_points_stock) == procured
		and after_cash < before_cash
		and points_good < stock4.size()
		and int(stock4[points_good]) < initial_points
		and int(day0.get("goods_error", 1)) == 0
		and int(day0.get("money_error", 1)) == 0
		and int(day0.get("population_error", 1)) == 0
	)
	if not ok:
		print("  shared-market procurement diag=", {
			"done": day0.get("done"), "fatal": day0.get("fatal"),
			"fatal_reason": day0.get("fatal_reason"),
			"procured": procured, "procurement_cash": procurement_cash,
			"before_stock": before_research.technology_points_stock,
			"after_stock": after_research.technology_points_stock,
			"before_cash": before_cash, "after_cash": after_cash,
			"market_stock_after": int(stock4[points_good]) if points_good < stock4.size() else -1,
			"goods_error": day0.get("goods_error"),
			"money_error": day0.get("money_error"),
			"population_error": day0.get("population_error"),
		})
	_expect("non-zero anchor shared market executes research procurement", ok)
	var shared_pop: Dictionary = ext.get_population_cell_snapshot(4)
	var shared_business_sales := _merchant_cashflow_income(shared_pop, "merchant_business_sales")
	var shared_other_income := _merchant_cashflow_income(shared_pop, "other")
	_expect("shared-market research procurement cash is traced as merchant_business_sales not other",
		bool(shared_pop.get("settlement_detail_available", false))
		and shared_business_sales >= procurement_cash
		and shared_other_income == 0)

## 本 epoch 内商人累计的现金收入：科研采购的国库付款按商人人口等比记在这里，
## 所以用它确认「钱确实到了商人手里」而不是凭空消失。
func _merchant_cashflow_income(snapshot: Dictionary, target_source_id: String) -> int:
	if not bool(snapshot.get("settlement_detail_available", false)):
		return -1
	var flags: PackedByteArray = snapshot.get("merchant_flags", PackedByteArray())
	var offsets: PackedInt32Array = snapshot.get("settlement_cashflow_offsets", PackedInt32Array())
	var source_indices: PackedInt32Array = snapshot.get("settlement_cashflow_source_indices", PackedInt32Array())
	var source_ids: PackedStringArray = snapshot.get("settlement_cashflow_source_stable_ids", PackedStringArray())
	var incomes: PackedInt64Array = snapshot.get("settlement_cashflow_income", PackedInt64Array())
	var total := 0
	for i in range(flags.size()):
		if int(flags[i]) == 0 or i + 1 >= offsets.size():
			continue
		for flow in range(int(offsets[i]), int(offsets[i + 1])):
			var src_idx := int(source_indices[flow])
			if src_idx >= 0 and src_idx < source_ids.size() and String(source_ids[src_idx]) == target_source_id:
				total += int(incomes[flow])
	return total

func _merchant_epoch_income(ext: Object) -> int:
	var snapshot: Dictionary = ext.get_population_cell_snapshot(0)
	var flags: PackedByteArray = snapshot.get("merchant_flags", PackedByteArray())
	var incomes: PackedInt64Array = snapshot.get(
		"epoch_income_by_cohort", PackedInt64Array())
	var total := 0
	for index in range(mini(flags.size(), incomes.size())):
		if int(flags[index]) != 0:
			total += int(incomes[index])
	return total


func _run_day(ext: Object, day: int) -> Dictionary:
	var report := {}
	for slice in range(512):
		report = ext.run_economy_slice({"day_index": day, "tick_index": day * 1000 + slice})
		if bool(report.get("done", false)):
			return report
	return report

func _run_until_procurement(ext: Object, day: int) -> Dictionary:
	var report := {}
	for slice in range(512):
		report = ext.run_economy_slice({"day_index": day, "tick_index": day * 1000 + slice})
		if bool(report.get("fatal", false)) or \
				int(report.get("government_research_procured_points", 0)) > 0:
			return report
	return report

func _register_environment(ext: Object, cell_count := 1) -> void:
	# Economy 的 environment snapshot 要求 X13a 之后的完整槽位：年度温度、天气类型与
	# 地表覆盖也在必需清单里，缺一个就 fatal(required_environment_slot_missing)。
	var f32_values := PackedFloat32Array()
	f32_values.resize(cell_count)
	f32_values.fill(0.5)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var sid := int(ext.register_component(slot_name, 0, 1, false))
		ext.write_f32_range(sid, 0, f32_values)
	var u8_values := PackedByteArray()
	u8_values.resize(cell_count)
	u8_values.fill(0)
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation",
			&"cell_is_water", &"cell_has_river", &"cell_weather_type",
			&"cell_cover"]:
		var sid := int(ext.register_component(slot_name, 2, 1, false))
		ext.write_u8_range(sid, 0, u8_values)

func _expect(label: String, condition: bool) -> void:
	if condition:
		print("  [PASS] %s" % label)
	else:
		_failures += 1
		push_error("[FAIL] %s" % label)
