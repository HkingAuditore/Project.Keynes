extends SceneTree

## 验证「友方在编部队并入本地与全国人口口径」的守恒、拒绝门禁与跨视图一致性。

const EconomyDossierModels := preload("res://scripts/ui/cell_inspector/economy_dossier_models.gd")
const AdminDistrictVM := preload("res://scripts/ui/admin_district_view_model.gd")
const LocalArmyPopulation := preload("res://scripts/ui/local_army_population.gd")

var _failures: Array[String] = []


class FakeMilitaryFacade extends RefCounted:
	var configured := true
	var cell_owner_slots: Dictionary = {} # cell -> owner_slot
	var army_records: Array = [] # [{handle, owner_slot, country_handle, cell, headcount, lane_supported, lane_population, lane_funds, ration_ratio_q16}]
	var revision := 1

	func is_configured() -> bool:
		return configured

	func cell_snapshot(cell: int, _observer: int = 0) -> Dictionary:
		var owner_slot := int(cell_owner_slots.get(cell, -1))
		var here: Array = []
		for raw in army_records:
			var rec: Dictionary = raw
			if int(rec.get("cell", -1)) != cell:
				continue
			var a_slot := int(rec.get("owner_slot", -1))
			var explicit_foreign: bool = rec.has("foreign")
			var is_foreign := bool(rec.get("foreign", false)) if explicit_foreign else (a_slot != owner_slot)
			here.append({
				"handle": int(rec.get("handle", 0)),
				"owner_slot": a_slot,
				"headcount": int(rec.get("headcount", 0)),
				"foreign": is_foreign,
			})
		return {
			"ok": true,
			"cell": cell,
			"owner_slot": owner_slot,
			"revision": revision,
			"armies": here,
		}

	func armies(country_handle: int) -> Array:
		var out: Array = []
		for raw in army_records:
			var rec: Dictionary = raw
			if int(rec.get("country_handle", 0)) == country_handle:
				out.append({
					"handle": int(rec.get("handle", 0)),
					"owner_slot": int(rec.get("owner_slot", -1)),
					"cell": int(rec.get("cell", -1)),
					"headcount": int(rec.get("headcount", 0)),
					"ration_ratio_q16": int(rec.get("ration_ratio_q16", 65536)),
				})
		return out

	func army(army_handle: int) -> Dictionary:
		for raw in army_records:
			var rec: Dictionary = raw
			if int(rec.get("handle", 0)) == army_handle:
				return {
					"ok": true,
					"handle": army_handle,
					"owner_slot": int(rec.get("owner_slot", -1)),
					"cell": int(rec.get("cell", -1)),
					"headcount": int(rec.get("headcount", 0)),
					"lane_supported": bool(rec.get("lane_supported", true)),
					"lane_population": int(rec.get("lane_population", 0)),
					"lane_consumption": rec.get("lane_consumption", {}),
					"lane_funds": int(rec.get("lane_funds", 0)),
					"ration_ratio_q16": int(rec.get("ration_ratio_q16", 65536)),
				}
		return {"ok": false, "reason": "military_army_unknown"}


class FakeEconomyFacade extends RefCounted:
	var summaries_by_cell: Dictionary = {}
	var snapshots_by_cell: Dictionary = {}
	var markets_by_cell: Dictionary = {}
	var overview_pages: Dictionary = {} # "view|scope" -> Dictionary
	var prof_ids := PackedStringArray(["forager", "soldier", "merchant"])

	func profession_ids() -> PackedStringArray:
		return prof_ids

	func population_cell_summary(cell_idx: int) -> Dictionary:
		return summaries_by_cell.get(cell_idx, {"ok": true, "population": 0, "cell_idx": cell_idx})

	func population_cell_snapshot(cell_idx: int, _include_details: bool = true) -> Dictionary:
		return snapshots_by_cell.get(cell_idx, {"ok": true, "population": 0, "populations": PackedInt64Array(), "cell_idx": cell_idx, "read_view_day": 5})

	func market_cell_snapshot(cell_idx: int) -> Dictionary:
		return markets_by_cell.get(cell_idx, {"ok": true, "good_ids": PackedStringArray(), "read_view_day": 5})

	func cell_mobilization_snapshot(_cell_idx: int) -> Dictionary:
		return {"ok": true, "professions": PackedInt32Array(), "read_view_day": 5}

	func country_economy_overview(_handle: int, view: String = "summary", scope: int = -1,
			_filter_id: int = -1, _offset: int = 0, _limit: int = 0) -> Dictionary:
		var k := "%s|%d" % [view, scope]
		if overview_pages.has(k):
			return overview_pages[k]
		return overview_pages.get("%s|-1" % view, {"ok": false, "reason": "missing"})


class FakeCountryFacade extends RefCounted:
	var owner_by_cell: Dictionary = {}

	func cell_summary(cell_idx: int) -> Dictionary:
		return owner_by_cell.get(cell_idx, {"ok": true, "owned": false, "country_handle": 0})

	func snapshot(_handle: int) -> Dictionary:
		return {"ok": true, "country_name": "华夏", "technology_ids": PackedStringArray()}

	func districts_snapshot(_handle: int) -> Dictionary:
		return {
			"ok": true,
			"country_slot": 0,
			"district_count": 1,
			"district_limit": 2,
			"total_owned_land_cells": 2,
			"uncovered_cell_count": 0,
			"uncovered_cells": PackedInt32Array(),
			"districts": [{
				"district_id": 1,
				"name": "首都直辖区",
				"is_capital": true,
				"center_cell": 0,
				"cell_count": 2,
				"cells": PackedInt32Array([0, 1]),
			}],
		}


class FakeGenerator extends RefCounted:
	var economy := FakeEconomyFacade.new()
	var country := FakeCountryFacade.new()
	var military := FakeMilitaryFacade.new()

	func get_economy_facade():
		return economy

	func get_country_facade():
		return country

	func get_military_facade():
		return military

	func gameplay_start_report() -> Dictionary:
		return {"ok": true, "cell": 0}


func _initialize() -> void:
	_test_refused_gates()
	_test_cell_inspector_and_cohort_dossier()
	_test_zero_resident_soldier_and_multi_ethnicity()
	_test_hover_and_board_consistency()
	_test_national_dossier_history_gdp_and_movement()
	if _failures.is_empty():
		print("[local-army-population] PASS")
		quit(0)
	else:
		for msg in _failures:
			printerr("[local-army-population] FAIL: %s" % msg)
		quit(1)


func _expect(label: String, condition: bool) -> void:
	if not condition:
		_failures.append(label)


func _make_map(cell_count: int) -> MapData:
	var map := MapData.new(cell_count, 1)
	map.terrain_arr = PackedByteArray()
	map.landform_arr = PackedByteArray()
	map.is_water_arr = PackedByteArray()
	map.visible_arr = PackedByteArray()
	map.explored_arr = PackedByteArray()
	map.country_slot_arr = PackedInt32Array()
	for i in range(cell_count):
		var c := HexCell.new(i, 0)
		c.index = i
		c.terrain = TerrainType.TERRAIN.PLAIN
		c.landform = LandformType.LF.PLAIN
		c.passable_land = true
		map.set_cell(c)
		map.terrain_arr.append(TerrainType.TERRAIN.PLAIN)
		map.landform_arr.append(LandformType.LF.PLAIN)
		map.is_water_arr.append(0)
		map.visible_arr.append(1)
		map.explored_arr.append(1)
		map.country_slot_arr.append(0 if i < 2 else (1 if i == 2 else -1))
	map._build_indices()
	return map


func _test_refused_gates() -> void:
	var mil := FakeMilitaryFacade.new()
	mil.cell_owner_slots = {0: 0, 1: 0, 2: 1, 3: -1}
	mil.army_records = [
		# 合法友军（已落通道）
		{"handle": 101, "owner_slot": 0, "country_handle": 10, "cell": 0, "headcount": 3,
			"lane_supported": true, "lane_population": 3, "lane_funds": 9000000, "ration_ratio_q16": 64880},
		# 反例 1：敌方/他国部队停在 0 格（foreign = true）
		{"handle": 102, "owner_slot": 1, "country_handle": 20, "cell": 0, "headcount": 50,
			"lane_supported": true, "lane_population": 50, "lane_funds": 5000000, "foreign": true},
		# 反例 2：即使外军 foreign 标错为 false，owner_slot 不匹配也必须拒绝
		{"handle": 103, "owner_slot": 2, "country_handle": 30, "cell": 0, "headcount": 40,
			"lane_supported": true, "lane_population": 40, "lane_funds": 4000000, "foreign": false},
		# 反例 3：登船在途日（Day D：headcount=5，但 lane_population=0）绝不能重复计数
		{"handle": 104, "owner_slot": 0, "country_handle": 10, "cell": 0, "headcount": 5,
			"lane_supported": true, "lane_population": 0, "lane_funds": 0},
		# 反例 4：旧经济引擎（lane_supported=false，headcount=7）绝不能重复计数
		{"handle": 105, "owner_slot": 0, "country_handle": 10, "cell": 0, "headcount": 7,
			"lane_supported": false, "lane_population": -1, "lane_funds": -1},
		# 反例 5：无主荒野格（owner_slot=-1）上的部队绝不能计入该格人口
		{"handle": 106, "owner_slot": 0, "country_handle": 10, "cell": 3, "headcount": 4,
			"lane_supported": true, "lane_population": 4, "lane_funds": 1000000},
	]
	var c0 := LocalArmyPopulation.for_cell(mil, 0, 10)
	_expect("for_cell only counts confirmed friendly lane army (got %d)" % int(c0.population),
		int(c0.population) == 3 and int(c0.army_count) == 1 and int(c0.funds) == 9000000)
	var c3 := LocalArmyPopulation.for_cell(mil, 3, 10)
	_expect("for_cell refuses unowned cell (got %d)" % int(c3.population),
		int(c3.population) == 0 and int(c3.army_count) == 0)
	# 全国口径只计入 lane_supported && lane_population > 0 的本国部队（101=3 + 106=4 = 7，拒绝 104/105）
	var nat := LocalArmyPopulation.for_country(mil, 10)
	_expect("for_country refuses in-flight and unsupported lanes (got %d)" % int(nat.population),
		int(nat.population) == 7 and int(nat.army_count) == 2)
	# 未配置的门面必须安全返回 0
	mil.configured = false
	_expect("unconfigured military facade refused cleanly",
		int(LocalArmyPopulation.for_cell(mil, 0, 10).population) == 0 \
		and int(LocalArmyPopulation.for_country(mil, 10).population) == 0)
	# 反例 6：非法 lane_consumption（天数<=0、人数不匹配、负收入、负支出、空需求）必须被拒绝
	var bad_reports := [
		{"population": 3, "consumption": {"days": 0, "people": 3, "income": 1000, "needs": [{"id": "produce", "cost": 100}]}},
		{"population": 3, "consumption": {"days": 2, "people": 4, "income": 1000, "needs": [{"id": "produce", "cost": 100}]}},
		{"population": 3, "consumption": {"days": 2, "people": 3, "income": -1, "needs": [{"id": "produce", "cost": 100}]}},
		{"population": 3, "consumption": {"days": 2, "people": 3, "income": 1000, "needs": [{"id": "produce", "cost": -5}]}},
		{"population": 3, "consumption": {"days": 2, "people": 3, "income": 1000, "needs": []}},
		{"population": 3, "consumption": "bad"},
	]
	for bad in bad_reports:
		_expect("invalid lane_consumption refused cleanly",
			not bool(LocalArmyPopulation._lane_cashflow(bad).get("ok", false)))


func _build_fixture() -> Dictionary:
	var gen := FakeGenerator.new()
	var map := _make_map(4)
	var clock := WorldClock.new()
	clock.auto_start = false
	clock.current_day = 5.0
	gen.country.owner_by_cell = {
		0: {"ok": true, "owned": true, "country_name": "华夏", "country_handle": 10, "capital_cell": 0},
		1: {"ok": true, "owned": true, "country_name": "华夏", "country_handle": 10, "capital_cell": 0},
		2: {"ok": true, "owned": true, "country_name": "邻国", "country_handle": 20, "capital_cell": 2},
		3: {"ok": true, "owned": false, "country_handle": 0},
	}
	gen.military.cell_owner_slots = {0: 0, 1: 0, 2: 1, 3: -1}
	gen.military.army_records = [
		{"handle": 101, "owner_slot": 0, "country_handle": 10, "cell": 0, "headcount": 3,
			"lane_supported": true, "lane_population": 3, "lane_funds": 7931100, "ration_ratio_q16": 64880},
	]
	# 0 格：常住 203 人（201 采猎渔民 + 1 士兵 + 1 商人）
	gen.economy.summaries_by_cell[0] = {
		"ok": true, "cell_idx": 0, "population": 203, "cohort_count": 3,
		"funds": 607000000, "employed_population": 202, "unemployed_population": 1,
		"job_capacity": 220, "jobs_filled": 202, "job_openings": 18,
		"carrying_k_eff": 400, "satisfaction_q16": 32768, "food_access_q16": 65536,
		"settlement_name": "长安", "settlement_name_active": true, "prosperity_name": "村落",
		"state_day": 5, "settlement_generation": 7,
	}
	gen.economy.snapshots_by_cell[0] = {
		"ok": true, "cell_idx": 0, "sample_day": 5, "read_view_day": 5,
		"population": 203, "funds": 607000000, "carrying_k_eff": 400,
		"food_access_q16": 65536, "job_capacity": 220, "jobs_filled": 202, "job_openings": 18,
		"epoch_income": 10000, "epoch_expense": 5000,
		"demand_preview_included": false, "settlement_detail_available": true,
		"settlement_period_days": 1,
		"handles": PackedInt64Array([1, 2, 3]),
		"profession_ids": PackedInt32Array([0, 1, 2]),
		"ethnicity_ids": PackedInt32Array([0, 0, 0]),
		"profession_stable_ids": PackedStringArray(["forager", "soldier", "merchant"]),
		"profession_display_names": PackedStringArray(["采猎渔民", "士兵", "商人"]),
		"ethnicity_stable_ids": PackedStringArray(["han"]),
		"ethnicity_display_names": PackedStringArray(["汉族"]),
		"populations": PackedInt64Array([201, 1, 1]),
		"funds_by_cohort": PackedInt64Array([579060900, 2643700, 2855000]),
		"owner_employed_by_cohort": PackedInt64Array([0, 0, 1]),
		"employee_employed_by_cohort": PackedInt64Array([201, 0, 0]),
		"overall_satisfaction_by_cohort_q16": PackedInt32Array([27525, 34079, 6554]),
		"living_standard_level_by_cohort": PackedInt32Array([2, 2, 0]),
		"settlement_income_by_cohort": PackedInt64Array([2010000, 10000, 12000]),
		"settlement_expense_by_cohort": PackedInt64Array([2020000, 10000, 11999]),
	}
	# 1 格：常住 50 采猎渔民（无常驻士兵）
	gen.economy.summaries_by_cell[1] = {
		"ok": true, "cell_idx": 1, "population": 50, "cohort_count": 1,
		"funds": 100000000, "employed_population": 50, "unemployed_population": 0,
		"job_capacity": 60, "jobs_filled": 50, "job_openings": 10,
		"carrying_k_eff": 200, "satisfaction_q16": 45000, "food_access_q16": 65536,
		"settlement_name": "洛阳", "settlement_name_active": true, "prosperity_name": "村落",
		"state_day": 5, "settlement_generation": 3,
	}
	gen.economy.snapshots_by_cell[1] = {
		"ok": true, "cell_idx": 1, "sample_day": 5, "read_view_day": 5,
		"population": 50, "funds": 100000000, "carrying_k_eff": 200,
		"food_access_q16": 65536, "job_capacity": 60, "jobs_filled": 50, "job_openings": 10,
		"demand_preview_included": false, "settlement_detail_available": false,
		"handles": PackedInt64Array([11]),
		"profession_ids": PackedInt32Array([0]),
		"ethnicity_ids": PackedInt32Array([0]),
		"profession_stable_ids": PackedStringArray(["forager", "soldier", "merchant"]),
		"profession_display_names": PackedStringArray(["采猎渔民", "士兵", "商人"]),
		"ethnicity_stable_ids": PackedStringArray(["han"]),
		"ethnicity_display_names": PackedStringArray(["汉族"]),
		"populations": PackedInt64Array([50]),
		"funds_by_cohort": PackedInt64Array([100000000]),
		"owner_employed_by_cohort": PackedInt64Array([0]),
		"employee_employed_by_cohort": PackedInt64Array([50]),
		"overall_satisfaction_by_cohort_q16": PackedInt32Array([45000]),
		"living_standard_level_by_cohort": PackedInt32Array([3]),
	}
	# 2 格：邻国聚落（100 常住）
	gen.economy.summaries_by_cell[2] = {
		"ok": true, "cell_idx": 2, "population": 100, "cohort_count": 1, "carrying_k_eff": 200,
	}
	# 3 格：无主无人荒野
	gen.economy.summaries_by_cell[3] = {
		"ok": true, "cell_idx": 3, "population": 0, "cohort_count": 0, "carrying_k_eff": 100,
	}
	gen.economy.overview_pages["summary|-1"] = {
		"ok": true, "sample_day": 5, "population": 253, "populated_cell_count": 2,
		"owner_employed": 1, "employee_employed": 251, "unemployed": 0,
		"income_per_day": 2530000, "expense_per_day": 2500000, "funds": 707000000,
		"satisfaction_q16": 35000, "survival_satisfaction_q16": 50000,
		"job_capacity": 280, "job_openings": 28, "revenue_per_day": 3000000,
		"utilization_q16": 50000, "tax_per_day": 100000,
	}
	gen.economy.overview_pages["summary|0"] = {
		"ok": true, "sample_day": 5, "population": 203, "populated_cell_count": 1,
		"owner_employed": 1, "employee_employed": 201, "unemployed": 0,
		"income_per_day": 2030000, "expense_per_day": 2000000, "funds": 607000000,
		"satisfaction_q16": 32768, "survival_satisfaction_q16": 50000,
	}
	gen.economy.overview_pages["summary|1"] = {
		"ok": true, "sample_day": 5, "population": 50, "populated_cell_count": 1,
		"owner_employed": 0, "employee_employed": 50, "unemployed": 0,
		"income_per_day": 500000, "expense_per_day": 480000, "funds": 100000000,
		"satisfaction_q16": 45000, "survival_satisfaction_q16": 55000,
	}
	gen.economy.overview_pages["professions|-1"] = {
		"ok": true, "satisfaction_dimension_count": 8, "need_count": 0,
		"profession_indices": PackedInt32Array([0, 1, 2]),
		"profession_stable_ids": PackedStringArray(["forager", "soldier", "merchant"]),
		"profession_display_names": PackedStringArray(["采猎渔民", "士兵", "商人"]),
		"population": PackedInt64Array([251, 1, 1]),
		"cohort_count": PackedInt64Array([2, 1, 1]),
		"cell_count": PackedInt64Array([2, 1, 1]),
		"owner_employed": PackedInt64Array([0, 0, 1]),
		"employee_employed": PackedInt64Array([251, 0, 0]),
		"unemployed": PackedInt64Array([0, 0, 0]),
		"funds": PackedInt64Array([679060900, 2643700, 2855000]),
		"income_per_day": PackedInt64Array([2510000, 10000, 12000]),
		"expense_per_day": PackedInt64Array([2500000, 10000, 11999]),
		"tax_per_day": PackedInt64Array([0, 0, 0]),
		"subsidy_per_day": PackedInt64Array([0, 0, 0]),
		"in_kind_income_per_day": PackedInt64Array([0, 0, 0]),
		"satisfaction_q16": PackedInt32Array([32000, 34079, 6554]),
		"survival_satisfaction_q16": PackedInt32Array([50000, 50000, 20000]),
		"living_standard_level_q16": PackedInt32Array([131072, 131072, 0]),
		"satisfaction_dims_q16": PackedInt32Array([
			50000, 30000, -1, -1, 30000, 30000, 30000, 30000,
			50000, 34000, -1, -1, 34000, 34000, 34000, 34000,
			20000, 10000, -1, -1, 10000, 10000, 10000, 10000,
		]),
		"satisfaction_dims_population": PackedInt64Array([
			251, 251, 0, 0, 251, 251, 251, 251,
			1, 1, 0, 0, 1, 1, 1, 1,
			1, 1, 0, 0, 1, 1, 1, 1,
		]),
		"worst_need_population": PackedInt64Array(),
	}
	gen.economy.overview_pages["professions|1"] = {
		"ok": true, "satisfaction_dimension_count": 8, "need_count": 0,
		"profession_indices": PackedInt32Array([0]),
		"profession_stable_ids": PackedStringArray(["forager"]),
		"profession_display_names": PackedStringArray(["采猎渔民"]),
		"population": PackedInt64Array([50]),
		"cohort_count": PackedInt64Array([1]),
		"cell_count": PackedInt64Array([1]),
		"owner_employed": PackedInt64Array([0]),
		"employee_employed": PackedInt64Array([50]),
		"unemployed": PackedInt64Array([0]),
		"funds": PackedInt64Array([100000000]),
		"income_per_day": PackedInt64Array([500000]),
		"expense_per_day": PackedInt64Array([480000]),
		"tax_per_day": PackedInt64Array([0]),
		"subsidy_per_day": PackedInt64Array([0]),
		"in_kind_income_per_day": PackedInt64Array([0]),
		"satisfaction_q16": PackedInt32Array([45000]),
		"survival_satisfaction_q16": PackedInt32Array([55000]),
		"living_standard_level_q16": PackedInt32Array([196608]),
		"satisfaction_dims_q16": PackedInt32Array([55000, 45000, -1, -1, 45000, 45000, 45000, 45000]),
		"satisfaction_dims_population": PackedInt64Array([50, 50, 0, 0, 50, 50, 50, 50]),
		"worst_need_population": PackedInt64Array(),
	}
	gen.economy.overview_pages["settlements|-1"] = {
		"ok": true, "total": 2, "has_more": false,
		"cell_indices": PackedInt32Array([0, 1]),
		"settlement_names": PackedStringArray(["长安", "洛阳"]),
		"name_active": PackedByteArray([1, 1]),
		"prosperity_names": PackedStringArray(["村落", "村落"]),
		"good_ids": PackedStringArray(),
		"population": PackedInt64Array([203, 50]),
		"funds": PackedInt64Array([607000000, 100000000]),
		"satisfaction_q16": PackedInt32Array([32768, 45000]),
		"survival_satisfaction_q16": PackedInt32Array([50000, 55000]),
		"income_per_day": PackedInt64Array([2030000, 500000]),
		"profit_per_day": PackedInt64Array([100000, 20000]),
		"wages_paid_per_day": PackedInt64Array([1930000, 480000]),
		"jobs_required": PackedInt64Array([220, 60]),
		"jobs_filled": PackedInt64Array([202, 50]),
		"unemployed": PackedInt64Array([0, 0]),
		"building_units": PackedInt64Array([10, 4]),
		"building_suspended_units": PackedInt64Array([0, 0]),
		"worst_shortage_q16": PackedInt32Array([0, 0]),
		"worst_shortage_good": PackedInt32Array([-1, -1]),
		"state_day": PackedInt64Array([5, 5]),
		"profession_offsets": PackedInt32Array([0, 3, 4]),
		"profession_indices": PackedInt32Array([0, 1, 2, 0]),
		"profession_population": PackedInt64Array([201, 1, 1, 50]),
		"profession_satisfaction_q16": PackedInt32Array([27525, 34079, 6554, 45000]),
	}
	return {"gen": gen, "map": map, "clock": clock}


func _find_by_id(items: Array, target_id: String) -> Dictionary:
	for raw in items:
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == target_id:
			return raw
	return {}


func _test_cell_inspector_and_cohort_dossier() -> void:
	var f := _build_fixture()
	var gen: FakeGenerator = f.gen
	var map: MapData = f.map
	var clock: WorldClock = f.clock
	var vm := CellInspectorViewModel.new()
	vm.set_context(map, gen, null, clock, 0.4, 22.0)

	var cell0 := map.cell_at(0)
	var model := vm.build(cell0)
	var kpi_pop := _find_by_id(model.get("kpis", []), "kpi_population")
	var kpi_jobs := _find_by_id(model.get("kpis", []), "kpi_jobs")
	_expect("header kpi_population folds local army (203+3=206)",
		int(round(float(kpi_pop.get("value", 0)))) == 206)
	_expect("header kpi_population caption shows army count",
		String(kpi_pop.get("caption", "")) == "含部队 3")
	_expect("header kpi_population tooltip explains resident + army",
		String(kpi_pop.get("tooltip", "")).contains("常住 203") \
		and String(kpi_pop.get("tooltip", "")).contains("在编部队 3"))
	_expect("header kpi_jobs keeps resident denominator (202/203)",
		absf(float(kpi_jobs.get("value", 0.0)) - (202.0 / 203.0)) < 0.0001 \
		and String(kpi_jobs.get("tooltip", "")).contains("常住人口 203"))

	var pop_cat := vm.build_tab_category(cell0, "population")
	var cohort_rows: Array = pop_cat.get("cohort_rows", [])
	var soldier_row: Dictionary = {}
	for r in cohort_rows:
		if String((r as Dictionary).get("profession_id", "")) == "soldier":
			soldier_row = r
			break
	_expect("population tab soldier row folded to 4 people",
		int(soldier_row.get("population_raw", 0)) == 4 \
		and String(soldier_row.get("population", "")) == "4 人")
	_expect("population tab soldier breakdown records 1 resident + 3 army",
		int(soldier_row.get("resident_population_raw", -1)) == 1 \
		and int(soldier_row.get("local_army_population_raw", -1)) == 3 \
		and String(soldier_row.get("status", "")).contains("驻防 1 · 在编部队 3"))
	_expect("soldier resident per-capita income not diluted by army",
		absf(float(soldier_row.get("income_pc_float", 0.0)) - 1.0) < 0.0001)
	var expected_wealth_pc := float((2643700 + 7931100) / 4) / 10000.0
	_expect("soldier wealth combines resident + army lane funds",
		absf(float(soldier_row.get("wealth_raw", 0.0)) - expected_wealth_pc) < 0.001)
	var funds_metric := _find_by_id(pop_cat.get("metrics", []), "population_funds")
	_expect("population_funds tooltip notes army funds",
		String(funds_metric.get("tooltip", "")).contains("含在编部队随身存款"))

	var dossier := EconomyDossierModels.cohort_dossier_model(soldier_row)
	var dossier_pop := _find_by_id(dossier.get("kpis", []), "cohort_population")
	_expect("cohort dossier shows 驻防 1 · 在编部队 3 caption",
		String(dossier_pop.get("caption", "")) == "驻防 1 · 在编部队 3")

	# 未定居格（无常驻人口）即便有我方部队途经也不能伪装成定居聚落
	gen.military.army_records.append({
		"handle": 202, "owner_slot": 0, "country_handle": 10, "cell": 3, "headcount": 2,
		"lane_supported": true, "lane_population": 2, "lane_funds": 0,
	})
	var cell3_model := vm.build(map.cell_at(3))
	_expect("unsettled cell does not get kpi_population from passing army",
		_find_by_id(cell3_model.get("kpis", []), "kpi_population").is_empty())

	clock.free()


func _test_zero_resident_soldier_and_multi_ethnicity() -> void:
	var f := _build_fixture()
	var gen: FakeGenerator = f.gen
	var map: MapData = f.map
	var clock: WorldClock = f.clock
	var vm := CellInspectorViewModel.new()
	vm.set_context(map, gen, null, clock, 0.4, 22.0)

	# 1 格只有 50 采猎渔民（汉族）、0 常驻士兵；把 3 人部队移到 1 格
	gen.military.army_records[0]["cell"] = 1
	gen.military.army_records[0]["lane_consumption"] = {
		"people": 3, "days": 2, "income": 90000, "satisfaction_q16": 32768,
		"needs": [
			{"id": "staple_food", "target": 3000, "filled": 3000, "state": true, "cost": 0},
			{"id": "clothing", "target": 1000, "filled": 0, "state": false, "cost": 0},
			{"id": "produce", "target": 4000, "filled": 1000, "state": false, "cost": 30000},
		],
	}
	var pop_cat := vm.build_tab_category(map.cell_at(1), "population")
	var rows: Array = pop_cat.get("cohort_rows", [])
	_expect("synthesizes soldier row when 0 resident soldiers on settled cell",
		rows.size() == 2)
	var syn := _find_by_id(rows, "cohort_local_army_soldier")
	_expect("synthesized soldier row has 3 people and 随军补给",
		int(syn.get("population_raw", 0)) == 3 \
		and String(syn.get("living_standard", "")) == "随军补给")
	_expect("synthesized row does not falsely trigger mixed_identity column",
		not String(pop_cat.get("list_header", {}).get("lead", "")).contains("族群"))
	_expect("army shows unmet and supplied needs", syn.get("demand_rows", []).size() == 3)
	_expect("army satisfaction independent of ration", syn.get("satisfaction", "") == "50.0%")
	_expect("army daily net per person", is_equal_approx(float(syn.get("net_pc_float", 0)), 1.0))
	var syn_dossier := EconomyDossierModels.cohort_dossier_model(syn)
	_expect("army dossier separates state and self-paid needs", syn_dossier.demand_tier_bars.size() == 2)
	_expect("empty stock still has a demand bar", syn_dossier.active_demand_bars.size() == 3)
	_expect("no invented satisfaction dimensions", syn_dossier.radar_axes.is_empty())
	var pending_rows := []
	LocalArmyPopulation.apply_to_cohort_rows(pending_rows, {"population": 1},
		{"population": 3, "funds": 0, "armies": [{"population": 3}]}, func(v: int) -> String: return str(v))
	_expect("missing settlement is not full satisfaction", pending_rows[0].satisfaction == "待结算" and pending_rows[0].net == "—")
	var syn_pop_kpi := _find_by_id(syn_dossier.get("kpis", []), "cohort_population")
	_expect("synthesized soldier dossier renders 驻防 0 · 在编部队 3",
		String(syn_pop_kpi.get("caption", "")) == "驻防 0 · 在编部队 3")

	# 多族群常驻士兵（A=2, B=1）+ 在编部队 3 -> 只并入较大队列一次，合计 6（绝不重复为 9）
	gen.military.army_records[0]["cell"] = 0
	var multi_snap: Dictionary = (gen.economy.snapshots_by_cell[0] as Dictionary).duplicate(true)
	multi_snap["handles"] = PackedInt64Array([1, 2, 3, 4])
	multi_snap["profession_ids"] = PackedInt32Array([0, 1, 1, 2])
	multi_snap["ethnicity_ids"] = PackedInt32Array([0, 0, 1, 0])
	multi_snap["ethnicity_stable_ids"] = PackedStringArray(["han", "other"])
	multi_snap["ethnicity_display_names"] = PackedStringArray(["汉族", "他族"])
	multi_snap["populations"] = PackedInt64Array([200, 2, 1, 1])
	multi_snap["funds_by_cohort"] = PackedInt64Array([500000000, 2000000, 1000000, 2000000])
	multi_snap["owner_employed_by_cohort"] = PackedInt64Array([0, 0, 0, 1])
	multi_snap["employee_employed_by_cohort"] = PackedInt64Array([200, 0, 0, 0])
	multi_snap["overall_satisfaction_by_cohort_q16"] = PackedInt32Array([30000, 34000, 30000, 10000])
	multi_snap["living_standard_level_by_cohort"] = PackedInt32Array([2, 2, 2, 0])
	multi_snap["settlement_income_by_cohort"] = PackedInt64Array([2000000, 20000, 10000, 12000])
	multi_snap["settlement_expense_by_cohort"] = PackedInt64Array([2000000, 20000, 10000, 11000])
	gen.economy.snapshots_by_cell[0] = multi_snap
	var multi_cat := vm.build_tab_category(map.cell_at(0), "population")
	var army_needs := 0
	var soldier_sum := 0
	var soldier_rows := 0
	for raw in multi_cat.get("cohort_rows", []):
		var r: Dictionary = raw
		if String(r.get("profession_id", "")) == "soldier":
			soldier_sum += int(r.get("population_raw", 0))
			soldier_rows += 1
			for need in r.demand_rows:
				if need.has("army_source"):
					army_needs += 1
	_expect("mixed garrison includes each field need once", army_needs == 3)
	_expect("multi-ethnicity soldiers fold army once (2+3 + 1 = 6, never 9)",
		soldier_rows == 2 and soldier_sum == 6)

	clock.free()


func _test_hover_and_board_consistency() -> void:
	var f := _build_fixture()
	var gen: FakeGenerator = f.gen
	var map: MapData = f.map
	var clock: WorldClock = f.clock
	var inspector := CellInspectorViewModel.new()
	inspector.set_context(map, gen, null, clock, 0.4, 22.0)

	var hover := CellHoverViewModel.new()
	hover.set_context(map, gen, inspector, clock)
	var h0 := hover.build(map.cell_at(0))
	_expect("cell hover includes local army (206)",
		bool(h0.get("settled", false)) and int(h0.get("population", 0)) == 206)

	var board := CellBoardViewModel.new()
	board.set_context(map, func() -> Object: return gen.economy, inspector, clock)
	var b0 := board.build(0)
	var mil_row := _find_by_id(b0.get("cohorts", {}).get("rows", []), "military")
	_expect("cell board total population == 206 and military group == 4",
		bool(b0.get("ok", false)) and int(b0.get("population", 0)) == 206 \
		and int(mil_row.get("population", 0)) == 4)

	# 部队移出 0 格 -> 悬停卡与展板缓存键立即刷新回 203 / 军役 1
	gen.military.army_records[0]["cell"] = 1
	var h0_after := hover.build(map.cell_at(0))
	var b0_after := board.build(0)
	var mil_after := _find_by_id(b0_after.get("cohorts", {}).get("rows", []), "military")
	_expect("hover and board drop back to 203 / military 1 when army leaves",
		int(h0_after.get("population", 0)) == 203 \
		and int(b0_after.get("population", 0)) == 203 \
		and int(mil_after.get("population", 0)) == 1)
	# 1 格原本无士兵，部队抵达后展板自动出现军役 3 人、总人口 53
	var b1 := board.build(1)
	var mil_b1 := _find_by_id(b1.get("cohorts", {}).get("rows", []), "military")
	_expect("destination board rises to 53 and shows military group == 3",
		int(b1.get("population", 0)) == 53 and int(mil_b1.get("population", 0)) == 3)

	# 3 格无人荒野即便有部队也不应显示已定居
	gen.military.army_records[0]["cell"] = 3
	var h3 := hover.build(map.cell_at(3))
	var b3 := board.build(3)
	_expect("uninhabited cell stays unsettled on hover and board",
		not bool(h3.get("settled", true)) and int(h3.get("population", -1)) == 0 \
		and not bool(b3.get("settled", true)) and int(b3.get("population", -1)) == 0)

	clock.free()


func _test_national_dossier_history_gdp_and_movement() -> void:
	var f := _build_fixture()
	var gen: FakeGenerator = f.gen
	var map: MapData = f.map
	var clock: WorldClock = f.clock
	var inspector := CellInspectorViewModel.new()
	inspector.set_context(map, gen, null, clock, 0.4, 22.0)

	# 初始状态：3 人部队在首都 0 格
	for tab in ["geography", "market", "economy"]:
		var full := inspector.live_patch_revision(map.cell_at(0), tab)
		var lean: Dictionary = inspector.live_patch_revision(map.cell_at(0), tab, false)
		_expect("selection-only revision keeps context and tabs for " + tab,
			not lean.has("common_hash") and full.has("common_hash")
			and lean.get("selection_context") == full.selection_context
			and lean.get("tabs_signature") == full.tabs_signature
			and lean.get("population_summary") == full.population_summary)
	var rev_before := inspector.live_patch_revision(map.cell_at(0), "population")

	var dossier := EconomyDossierViewModel.new()
	var shell := {
		"available": true,
		"country_handle": 10,
		"economy_facade": gen.economy,
		"country_facade": gen.country,
		"generator": gen,
		"cash": 1000000,
		"districts": gen.country.districts_snapshot(10),
	}
	dossier.configure(shell)
	var kpis := dossier.kpis()
	var pop_kpi := _find_by_id(kpis, "population")
	var emp_kpi := _find_by_id(kpis, "employment_rate")
	_expect("national dossier population KPI == 256 (253+3) with breakdown tooltip",
		int(round(float(pop_kpi.get("value", 0)))) == 256 \
		and String(pop_kpi.get("tooltip", "")).contains("含常住 253 · 在编部队 3"))
	_expect("national dossier employment rate keeps resident denominator (252/253)",
		absf(float(emp_kpi.get("value", 0.0)) - (252.0 / 253.0)) < 0.0001)

	var strata := dossier.strata_model(-1, "profession", "soldier")
	var selected_soldier: Dictionary = strata.get("selected", {})
	var soldier_cities: Array = selected_soldier.get("cities", [])
	_expect("national dossier profession soldier == 4 and capital distribution == 4",
		int(round(float(selected_soldier.get("population", 0)))) == 4 \
		and soldier_cities.size() == 1 \
		and int(soldier_cities[0].get("cell", -1)) == 0 \
		and int(round(float(soldier_cities[0].get("population", 0)))) == 4)

	var cities := dossier.cities_model()
	var cap_row := _find_by_id(cities.get("rows", []), "0")
	var town_row: Dictionary = {}
	for raw in cities.get("rows", []):
		var r: Dictionary = raw
		if int(r.get("cell", -1)) == 0:
			cap_row = r
		elif int(r.get("cell", -1)) == 1:
			town_row = r
	_expect("cities_model capital == 206, town == 50",
		int(round(float(cap_row.get("population", 0)))) == 206 \
		and int(round(float(town_row.get("population", 0)))) == 50)

	# 顶栏悬浮卡（HudStatusViewModel）与全国口径一致
	var army_info := LocalArmyPopulation.for_country(gen, 10)
	var hud_prof := LocalArmyPopulation.apply_to_country_professions(
		gen.economy.country_economy_overview(10, "professions"), army_info)
	var hud_sum := LocalArmyPopulation.apply_to_country_summary(
		gen.economy.country_economy_overview(10, "summary"), army_info)
	var hud_card := HudStatusViewModel.build_population(hud_prof, hud_sum)
	var hud_soldier := _find_by_id(hud_card.get("rows", []), "soldier")
	_expect("HUD status card shows total 256 and soldier == 4",
		bool(hud_card.get("ok", false)) \
		and String(hud_card.get("value", "")) == "256" \
		and int(round(float(hud_soldier.get("population", 0)))) == 4)

	# 趋势缓冲采样
	var hist := EconomyHistoryBuffer.new()
	var sampled := hist.sample(gen.economy, 10, 1000000, SocialStrataTable.load_default(), gen.military)
	_expect("economy history samples 256 total and 4 soldiers",
		sampled and int(round(float(hist.series("population")[0]))) == 256 \
		and int(round(float(hist.profession_series("soldier", "population")[0]))) == 4)

	# GDP 账本与政务行政区划
	var ledger := EconomyGdpLedger.new()
	ledger.configure(gen, clock, map)
	_expect("GDP ledger tracks capital 206, town 50, national 256",
		ledger.sample(5) \
		and ledger.cell_population(0) == 206 \
		and ledger.cell_population(1) == 50 \
		and ledger.national_population() == 256)

	var admin := AdminDistrictVM.build(10, gen.country, gen.economy, map,
		gen.country.districts_snapshot(10), {}, {}, PackedStringArray(), gen.military)
	_expect("admin district view folds local army (district pop == 256)",
		bool(admin.get("ok", false)) \
		and int(round(float((admin.get("districts", [])[0] as Dictionary).get("population", 0)))) == 256)

	# 部队行军至 1 格（洛阳）：0 格 live_patch_revision 变化，洛阳升至 53 且出现士兵 3，全国守恒 256
	gen.military.army_records[0]["cell"] = 1
	var rev_after := inspector.live_patch_revision(map.cell_at(0), "population")
	_expect("live_patch_revision common_hash changes when army leaves cell 0",
		int(rev_after.get("common_hash", 0)) != int(rev_before.get("common_hash", 0)))
	dossier.begin_refresh()
	dossier.scope_cell = 1
	var town_strata := dossier.strata_model(-1, "profession", "soldier")
	_expect("single-cell economy dossier scope for town 1 synthesizes soldier == 3",
		int(round(float(town_strata.get("selected", {}).get("population", 0)))) == 3)
	dossier.scope_cell = -1
	dossier.begin_refresh()
	var cities_moved := dossier.cities_model()
	var cap_moved := 0
	var town_moved := 0
	for raw in cities_moved.get("rows", []):
		var r: Dictionary = raw
		if int(r.get("cell", -1)) == 0:
			cap_moved = int(round(float(r.get("population", 0))))
		elif int(r.get("cell", -1)) == 1:
			town_moved = int(round(float(r.get("population", 0))))
	_expect("after march to town 1: capital=203, town=53",
		cap_moved == 203 and town_moved == 53)

	# 部队越境进入他国 2 格：本国 0/1 格回落至 203/50，他国 2 格不含我军，但本国全国口径仍守恒 256 / 士兵 4
	gen.military.army_records[0]["cell"] = 2
	var foreign_cell_army := LocalArmyPopulation.for_cell(gen.military, 2, 10)
	dossier.begin_refresh()
	var nat_abroad := _find_by_id(dossier.kpis(), "population")
	var abroad_soldier: Dictionary = dossier.strata_model(-1, "profession", "soldier").get("selected", {})
	var ledger2 := EconomyGdpLedger.new()
	ledger2.configure(gen, clock, map)
	ledger2.sample(6)
	_expect("army marching abroad: excluded from foreign cell, conserved in national total (256 / 4)",
		int(foreign_cell_army.get("population", -1)) == 0 \
		and int(round(float(nat_abroad.get("value", 0)))) == 256 \
		and int(round(float(abroad_soldier.get("population", 0)))) == 4 \
		and ledger2.cell_population(0) == 203 \
		and ledger2.cell_population(1) == 50 \
		and ledger2.national_population() == 256)

	# 随军收支汇总：纯随军（合成士兵行）与混合驻防（已有士兵行）均应正确并入 income_per_day / expense_per_day
	gen.military.army_records[0]["cell"] = 1
	gen.military.army_records[0]["lane_consumption"] = {
		"people": 3, "days": 2, "income": 120000, "satisfaction_q16": 40000,
		"needs": [
			{"id": "staple_food", "target": 3000, "filled": 3000, "state": true, "cost": 0},
			{"id": "clothing", "target": 1000, "filled": 500, "state": false, "cost": 30000},
			{"id": "produce", "target": 4000, "filled": 2000, "state": false, "cost": 18000},
		],
	}
	dossier.begin_refresh()
	dossier.scope_cell = 1
	var syn_cf: Dictionary = dossier.strata_model(-1, "profession", "soldier").get("selected", {})
	_expect("synthesized soldier row carries daily army income (2.0/person) and expense (0.8/person)",
		absf(float(syn_cf.get("income_per_capita", 0.0)) - 2.0) < 0.0001 \
		and absf(float(syn_cf.get("expense_per_capita", 0.0)) - 0.8) < 0.0001)
	dossier.scope_cell = -1
	dossier.begin_refresh()
	var mixed_cf: Dictionary = dossier.strata_model(-1, "profession", "soldier").get("selected", {})
	# 常驻 1 人（1.0/1.0）+ 随军 3 人（日收 6.0 / 日支 2.4）=> 总日收 7.0 / 总日支 3.4 => 人均 1.75 / 0.85
	_expect("mixed soldier row folds army daily income (1.75/person) and expense (0.85/person)",
		absf(float(mixed_cf.get("income_per_capita", 0.0)) - 1.75) < 0.0001 \
		and absf(float(mixed_cf.get("expense_per_capita", 0.0)) - 0.85) < 0.0001)
	var cf_army := LocalArmyPopulation.for_country(gen.military, 10)
	var cf_summary := LocalArmyPopulation.apply_to_country_summary(
		gen.economy.country_economy_overview(10, "summary"), cf_army)
	_expect("country summary folds army daily income (+60000) and expense (+24000)",
		int(cf_summary.get("income_per_day", 0)) == 2590000 \
		and int(cf_summary.get("expense_per_day", 0)) == 2524000)

	# 拒绝场景：缺少消费结算的部队不污染既有驻防收入，且合成行保持 0
	gen.military.army_records[0].erase("lane_consumption")
	dossier.begin_refresh()
	var no_cf_mixed: Dictionary = dossier.strata_model(-1, "profession", "soldier").get("selected", {})
	_expect("army without consumption keeps resident totals unchanged",
		absf(float(no_cf_mixed.get("income_per_capita", 0.0)) - 0.25) < 0.0001 \
		and absf(float(no_cf_mixed.get("expense_per_capita", 0.0)) - 0.25) < 0.0001)

	clock.free()
