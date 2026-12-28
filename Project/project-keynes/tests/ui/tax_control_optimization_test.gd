extends SceneTree

## 验证 P0/P1/P2 地块级与双端税收控制优化（含拒绝非法输入的反例校验）。

const CountryCellTaxBatch = preload("res://scripts/country/country_cell_tax_batch.gd")
const PlayerCommandValidation = preload("res://scripts/game/player_command_validation.gd")
const TaxOverlaySampler = preload("res://scripts/rendering/tax_overlay_sampler.gd")
const CivicOverlaySampler = preload("res://scripts/rendering/civic_overlay_sampler.gd")
const TaxProfileStoreScript = preload("res://scripts/ui/tax_profile_store.gd")
const TouchTaxSheetScene := preload("res://scenes/ui/touch_tax_sheet.tscn")
const TaxPaintBarScript = preload("res://scripts/ui/components/tax_paint_bar.gd")
const EconomyLocalTaxViewScript = preload("res://scripts/ui/components/economy_local_tax_view.gd")


class FakeFacade:
	extends RefCounted

	enum TaxKind { INCOME = 0, CONSUMPTION = 1, BUSINESS = 2, IMPORT = 3, EXPORT = 4 }
	enum Opcode {
		SET_CELL_TAX_DEFAULT = 15,
		CLEAR_CELL_TAX_DEFAULT = 16,
		SET_CELL_TAX_OVERRIDE = 17,
		CLEAR_CELL_TAX_OVERRIDE = 18,
		CLEAR_CELL_TAX_POLICY = 19,
	}
	const TAX_MODE_PERCENT_BP := 0
	const TAX_MODE_ABSOLUTE := 1

	var submitted_batches: Array = []
	var policies_by_cell: Dictionary = {}
	var valid_items := {
		0: ["farmer", "worker"],
		1: ["grain", "iron"],
		2: ["farm", "mine"],
		3: ["grain", "iron"],
		4: ["grain", "iron"],
	}

	func is_configured() -> bool:
		return true

	func _tax_value_valid(mode: int, rate: int) -> bool:
		if mode == TAX_MODE_ABSOLUTE:
			return rate >= -1000000000 and rate <= 1000000000
		return rate >= -100000 and rate <= 10000

	func _tax_item_index(kind: int, item_id: StringName) -> int:
		var list: Array = valid_items.get(kind, [])
		return list.find(String(item_id))

	func tax_item_exists(kind: int, item_id: StringName) -> bool:
		return _tax_item_index(kind, item_id) >= 0

	func native_catalog() -> Dictionary:
		return {
			"profession_ids": PackedStringArray(valid_items[0]),
			"good_ids": PackedStringArray(valid_items[1]),
			"building_type_ids": PackedStringArray(valid_items[2]),
		}

	func submit(commands: Array[Dictionary]) -> Dictionary:
		submitted_batches.append(commands.duplicate(true))
		return {"ok": true, "accepted": commands.size()}

	func cell_tax_policy_snapshot(cell: int) -> Dictionary:
		return policies_by_cell.get(cell, {"ok": false})


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	var failures: Array[String] = []
	_test_tax_profile_store(failures)
	_test_cell_tax_batch_validation_and_refusals(failures)
	_test_command_validation_refusals(failures)
	_test_tax_overlay_and_local_zones(failures)
	_test_civic_overlay_sampler(failures)
	await _test_touch_tax_sheet_subsidy_toggle(failures)
	_test_tax_paint_bar_and_local_view(failures)
	_test_admin_district_ui_and_validation(failures)
	if failures.is_empty():
		print("PASS tax_control_optimization_test")
		quit(0)
	else:
		for msg in failures:
			push_error("FAIL: %s" % msg)
		quit(1)


func _check(failures: Array[String], cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)


func _test_tax_profile_store(failures: Array[String]) -> void:
	TaxProfileStoreScript.reset_for_test()
	var policy := {
		"ok": true,
		"country_handle": 1,
		"has_local_default": PackedByteArray([1, 0, 1, 0, 0]),
		"local_default_rates_basis_points": PackedInt32Array([-1500, 0, 500, 0, 0]),
		"local_default_assessment_modes": PackedInt32Array([0, 0, 0, 0, 0]),
		"income": {"item_ids": PackedStringArray(["farmer"]), "has_local_item": PackedByteArray([0])},
		"consumption": {
			"item_ids": PackedStringArray(["grain", "iron"]),
			"has_local_item": PackedByteArray([1, 0]),
			"local_item_rates_basis_points": PackedInt32Array([-2000, 0]),
			"local_item_assessment_modes": PackedInt32Array([0, 0]),
		},
		"business": {"item_ids": PackedStringArray(), "has_local_item": PackedByteArray()},
		"import": {"item_ids": PackedStringArray(), "has_local_item": PackedByteArray()},
		"export": {"item_ids": PackedStringArray(), "has_local_item": PackedByteArray()},
	}
	var extracted: Dictionary = TaxProfileStoreScript.extract_from_policy(policy, "农业特区")
	_check(failures, (extracted.get("defaults", []) as Array).size() == 2,
		"extract_from_policy should keep only overridden defaults")
	_check(failures, (extracted.get("overrides", []) as Array).size() == 1,
		"extract_from_policy should keep only overridden items")
	TaxProfileStoreScript.set_clipboard(extracted)
	_check(failures, TaxProfileStoreScript.has_clipboard(), "clipboard should be populated")
	var saved: Dictionary = TaxProfileStoreScript.save_profile(extracted, false)
	_check(failures, not saved.is_empty(), "save_profile should succeed")
	_check(failures, TaxProfileStoreScript.delete_profile(String(saved.get("id", "")), false),
		"delete_profile should remove saved profile")


func _test_cell_tax_batch_validation_and_refusals(failures: Array[String]) -> void:
	var facade := FakeFacade.new()
	# 必须拒绝的非法输入
	_check(failures, not bool(CountryCellTaxBatch.set_cell_tax_override_group_basis_points(
		facade, 1, -1, 1, PackedStringArray(["grain"]), 500, 1, 1).get("ok", false)),
		"must refuse negative cell index")
	_check(failures, not bool(CountryCellTaxBatch.set_cell_tax_override_group_basis_points(
		facade, 1, 3, 1, PackedStringArray(), 500, 1, 1).get("ok", false)),
		"must refuse empty item_ids")
	_check(failures, not bool(CountryCellTaxBatch.set_cell_tax_override_group_basis_points(
		facade, 1, 3, 1, PackedStringArray(["nonexistent_good"]), 500, 1, 1).get("ok", false)),
		"must refuse unknown item_id")
	_check(failures, not bool(CountryCellTaxBatch.set_cell_tax_override_group_basis_points(
		facade, 1, 3, 1, PackedStringArray(["grain"]), 20000, 1, 1, 0).get("ok", false)),
		"must refuse out-of-range percent rate")
	_check(failures, not bool(CountryCellTaxBatch.set_cell_tax_override_group_basis_points(
		facade, 1, 3, 1, PackedStringArray(["grain"]), 500, 1, 1, 9).get("ok", false)),
		"must refuse invalid assessment mode")
	_check(failures, not bool(CountryCellTaxBatch.apply_cells_tax_profile(
		facade, 1, PackedInt32Array(), {"clear_existing": true}, 1, 1).get("ok", false)),
		"must refuse empty cells batch")
	_check(failures, not bool(CountryCellTaxBatch.apply_cells_tax_profile(
		facade, 1, PackedInt32Array([2, -5]), {"clear_existing": true}, 1, 1).get("ok", false)),
		"must refuse negative cell inside batch")
	_check(failures, not bool(CountryCellTaxBatch.apply_cells_tax_profile(
		facade, 1, PackedInt32Array([2]), {"clear_existing": false, "defaults": [], "overrides": []}, 1, 1).get("ok", false)),
		"must refuse no-op profile")
	_check(failures, facade.submitted_batches.is_empty(),
		"refused batches must submit zero native commands")

	# 合法批量 + 去重
	var profile := {
		"clear_existing": true,
		"defaults": [{"kind": "consumption", "rate": -1000, "mode": 0}],
		"overrides": [{"kind": "business", "item_id": "farm", "rate": 0, "mode": 0}],
	}
	var ok_res := CountryCellTaxBatch.apply_cells_tax_profile(
		facade, 1, PackedInt32Array([10, 12, 10]), profile, 5, 99)
	_check(failures, bool(ok_res.get("ok", false)), "valid profile batch should succeed")
	_check(failures, int(ok_res.get("cell_count", 0)) == 2, "duplicate cells should be deduplicated")
	_check(failures, int(ok_res.get("group_size", 0)) == 6, "2 cells x (clear + default + override) = 6 commands")


func _test_command_validation_refusals(failures: Array[String]) -> void:
	var facade := FakeFacade.new()
	var never_milestone := func(_id) -> bool: return false
	_check(failures, not bool(PlayerCommandValidation._validate_command_args(
		null, null, never_milestone, PlayerCommandValidation.COMMAND_CELLS_TAX_APPLY_PROFILE,
		{"cells": PackedInt32Array(), "profile": {"clear_existing": true}}, facade).get("ok", false)),
		"validator must refuse empty cells for apply_profile")
	_check(failures, not bool(PlayerCommandValidation._validate_command_args(
		null, null, never_milestone, PlayerCommandValidation.COMMAND_CELLS_TAX_CLEAR_ALL,
		{"cells": PackedInt32Array([-1])}, facade).get("ok", false)),
		"validator must refuse negative cell for cells.clear_all")
	_check(failures, not bool(PlayerCommandValidation._validate_command_args(
		null, null, never_milestone, PlayerCommandValidation.COMMAND_CELL_TAX_SET_OVERRIDE_GROUP,
		{"cell": -1, "kind": 1, "item_ids": PackedStringArray(["grain"]), "rate_basis_points": 500},
		facade).get("ok", false)),
		"validator must refuse negative cell for cell.set_override_group")


func _test_tax_overlay_and_local_zones(failures: Array[String]) -> void:
	var map := MapData.new(3, 1)
	for i in range(3):
		var c := HexCell.new(i, 0)
		map.set_cell(c)
	map.is_water_arr = PackedByteArray([0, 0, 0])
	var facade := FakeFacade.new()
	facade.policies_by_cell[0] = {
		"ok": true, "country_handle": 1,
		"has_local_default": PackedByteArray([0, 0, 0, 0, 0]),
		"country_default_rates_basis_points": PackedInt32Array([0, 0, 0, 0, 0]),
		"local_default_rates_basis_points": PackedInt32Array([0, 0, 0, 0, 0]),
	}
	facade.policies_by_cell[1] = {
		"ok": true, "country_handle": 1,
		"has_local_default": PackedByteArray([0, 1, 0, 0, 0]),
		"country_default_rates_basis_points": PackedInt32Array([0, 0, 0, 0, 0]),
		"local_default_rates_basis_points": PackedInt32Array([0, -2500, 0, 0, 0]),
	}
	facade.policies_by_cell[2] = {
		"ok": true, "country_handle": 1,
		"has_local_default": PackedByteArray([0, 1, 0, 0, 0]),
		"country_default_rates_basis_points": PackedInt32Array([0, 0, 0, 0, 0]),
		"local_default_rates_basis_points": PackedInt32Array([0, 3000, 0, 0, 0]),
		"consumption": {
			"item_ids": PackedStringArray(["grain"]),
			"has_local_item": PackedByteArray([1]),
			"local_item_rates_basis_points": PackedInt32Array([4000]),
			"local_item_assessment_modes": PackedInt32Array([0]),
		},
	}
	var ov := TaxOverlaySampler.sample_tax_overlay(map, facade, OverlayMode.MODE.TAX_OVERRIDE, "consumption", 1)
	_check(failures, bool(ov.get("ok", false)), "TAX_OVERRIDE sample should succeed")
	var tiers: PackedByteArray = ov.get("override_tiers", PackedByteArray())
	_check(failures, tiers[0] == 0 and tiers[1] == 1 and tiers[2] == 2,
		"override tiers should be [0, 1, 2], got %s" % str(tiers))
	var rate_ov := TaxOverlaySampler.sample_tax_overlay(map, facade, OverlayMode.MODE.TAX_RATE, "consumption", 1)
	var norms: PackedFloat32Array = rate_ov.get("rate_norms", PackedFloat32Array())
	_check(failures, is_equal_approx(norms[0], 0.5) and norms[1] < 0.5 and norms[2] > 0.5,
		"rate norms should map 0 -> 0.5, subsidy < 0.5, tax > 0.5")
	var zones := TaxOverlaySampler.collect_country_local_tax_zones(map, facade, 1)
	_check(failures, zones.size() == 2, "should collect exactly 2 overridden local tax zones")


class FakeEconomyForOverlay:
	extends RefCounted

	func country_economy_overview(_handle: int, view: String, _a: int, _b: int,
			offset: int, _limit: int) -> Dictionary:
		if view != "settlements" or offset > 0:
			return {"ok": true, "cell_indices": PackedInt32Array(), "has_more": false}
		return {
			"ok": true,
			"has_more": false,
			"cell_indices": PackedInt32Array([0, 1, 2]),
			"population": PackedInt64Array([100, 1000, 10000]),
			"satisfaction_q16": PackedInt32Array([13107, 39322, 62259]),
			"profit_per_day": PackedInt64Array([50, 500, 5000]),
			"wages_paid_per_day": PackedInt64Array([50, 500, 5000]),
		}

	func display_catalog() -> Dictionary:
		return {
			"construction_type_columns": {
				"building_ids": PackedStringArray(["wheat_farm", "steel_mill", "coal_mine"]),
				"building_sectors": PackedInt32Array([0, 2, 1]),
			}
		}

	func building_cell_snapshot(cell: int) -> Dictionary:
		if cell == 0:
			return {
				"ok": true,
				"building_type_ids": PackedStringArray(["wheat_farm", "steel_mill"]),
				"group_type_ids": PackedInt32Array([0, 1]),
				"last_output": PackedInt64Array([800, 10]),
			}
		if cell == 1:
			return {
				"ok": true,
				"building_type_ids": PackedStringArray(["wheat_farm", "steel_mill", "coal_mine"]),
				"group_type_ids": PackedInt32Array([0, 1, 2]),
				"last_output": PackedInt64Array([50, 600, 400]),
			}
		return {"ok": false}


class FakeGeneratorForOverlay:
	extends RefCounted

	var eco := FakeEconomyForOverlay.new()

	func get_country_facade():
		return null

	func get_economy_facade():
		return eco


class FakeEconomyForCatalogColumns:
	extends RefCounted

	func country_economy_overview(_handle: int, view: String, _a: int, _b: int,
			offset: int, _limit: int) -> Dictionary:
		if view != "settlements" or offset > 0:
			return {"ok": true, "cell_indices": PackedInt32Array(), "has_more": false}
		return {
			"ok": true,
			"has_more": false,
			"cell_indices": PackedInt32Array([0, 1, 2]),
			"population": PackedInt64Array([10, 10, 10]),
			"satisfaction_q16": PackedInt32Array([0, 0, 0]),
			"profit_per_day": PackedInt64Array([0, 0, 0]),
			"wages_paid_per_day": PackedInt64Array([0, 0, 0]),
		}

	func construction_type_columns() -> Dictionary:
		return {
			"building_type_ids": PackedStringArray(["wheat_farm", "steel_mill"]),
			"building_economic_sectors": PackedInt32Array([0, 2]),
		}

	func building_cell_snapshot(cell: int) -> Dictionary:
		if cell == 0:
			return {
				"ok": true,
				"building_type_ids": PackedStringArray(["wheat_farm", "steel_mill"]),
				"group_type_ids": PackedInt32Array([0, 1]),
				"group_counts": PackedInt64Array([2, 1]),
				"last_output": PackedInt64Array([400, 20]),
			}
		if cell == 1:
			return {
				"ok": true,
				"building_type_ids": PackedStringArray(["wheat_farm", "steel_mill"]),
				"group_type_ids": PackedInt32Array([0]),
				"group_counts": PackedInt64Array([1]),
				"last_output": PackedInt64Array([40]),
			}
		return {
			"ok": true,
			"building_type_ids": PackedStringArray(["wheat_farm", "steel_mill"]),
			"group_type_ids": PackedInt32Array([1]),
			"group_counts": PackedInt64Array([3]),
			"last_output": PackedInt64Array([900]),
		}


class FakeGeneratorForCatalogColumns:
	extends RefCounted

	var eco := FakeEconomyForCatalogColumns.new()

	func get_country_facade():
		return null

	func get_economy_facade():
		return eco


func _test_civic_overlay_sampler(failures: Array[String]) -> void:
	var map := MapData.new(3, 1)
	for i in range(3):
		map.set_cell(HexCell.new(i, 0))
	map.is_water_arr = PackedByteArray([0, 0, 0])
	var gen := FakeGeneratorForOverlay.new()

	# 1. GDP 单调递增
	var gdp := CivicOverlaySampler.sample(map, gen, OverlayMode.MODE.CELL_GDP, 1)
	_check(failures, bool(gdp.get("ok", false)), "CELL_GDP sample should succeed")
	var gdp_v: PackedFloat32Array = gdp.get("values", PackedFloat32Array())
	_check(failures, gdp_v[0] < gdp_v[1] and gdp_v[1] < gdp_v[2] and is_equal_approx(gdp_v[2], 1.0),
		"CELL_GDP values should strictly increase with log normalization")

	# 2. 人口密度（单色深浅表示人口量）单调递增
	var pop := CivicOverlaySampler.sample(map, gen, OverlayMode.MODE.POPULATION_DENSITY, 1)
	_check(failures, bool(pop.get("ok", false)), "POPULATION_DENSITY sample should succeed")
	var pop_v: PackedFloat32Array = pop.get("values", PackedFloat32Array())
	_check(failures, pop_v[0] < pop_v[1] and pop_v[1] < pop_v[2] and is_equal_approx(pop_v[2], 1.0),
		"POPULATION_DENSITY values should strictly increase with population")

	# 3. 满意度绝对比例 0..1
	var sat := CivicOverlaySampler.sample(map, gen, OverlayMode.MODE.SATISFACTION, 1)
	_check(failures, bool(sat.get("ok", false)), "SATISFACTION sample should succeed")
	var sat_v: PackedFloat32Array = sat.get("values", PackedFloat32Array())
	_check(failures, sat_v[0] < 0.25 and sat_v[1] > 0.55 and sat_v[1] < 0.65 and sat_v[2] > 0.90,
		"SATISFACTION should map q16 to absolute 0..1 range")

	# 4. 农业产量（cell 0 > cell 1）与工业产量（cell 1 > cell 0）
	var agri := CivicOverlaySampler.sample(map, gen, OverlayMode.MODE.AGRICULTURE_OUTPUT, 1)
	_check(failures, bool(agri.get("ok", false)), "AGRICULTURE_OUTPUT sample should succeed")
	var agri_v: PackedFloat32Array = agri.get("values", PackedFloat32Array())
	_check(failures, agri_v[0] > agri_v[1] and is_equal_approx(agri_v[0], 1.0),
		"AGRICULTURE_OUTPUT should rank farm-heavy cell 0 above cell 1")

	var ind := CivicOverlaySampler.sample(map, gen, OverlayMode.MODE.INDUSTRY_OUTPUT, 1)
	_check(failures, bool(ind.get("ok", false)), "INDUSTRY_OUTPUT sample should succeed")
	var ind_v: PackedFloat32Array = ind.get("values", PackedFloat32Array())
	_check(failures, ind_v[1] > ind_v[0] and is_equal_approx(ind_v[1], 1.0),
		"INDUSTRY_OUTPUT should rank industry-heavy cell 1 above cell 0")

	# 正式门面只暴露 construction_type_columns 的 building_type_ids / building_economic_sectors。
	var catalog_gen := FakeGeneratorForCatalogColumns.new()
	var catalog_agri := CivicOverlaySampler.sample(
		map, catalog_gen, OverlayMode.MODE.AGRICULTURE_OUTPUT, 1)
	_check(failures, bool(catalog_agri.get("ok", false)),
		"AGRICULTURE_OUTPUT should read construction_type_columns")
	var catalog_agri_v: PackedFloat32Array = catalog_agri.get("values", PackedFloat32Array())
	var catalog_valid: PackedByteArray = catalog_agri.get("valid", PackedByteArray())
	_check(failures, catalog_agri_v[0] > catalog_agri_v[1] and int(catalog_valid[0]) == 1 \
			and int(catalog_valid[2]) == 0,
		"construction_type_columns sectors should color farms and skip cells without them")

	# 5. 无效输入拒绝
	_check(failures, not bool(CivicOverlaySampler.sample(null, gen, OverlayMode.MODE.CELL_GDP, 1).get("ok", false)),
		"CivicOverlaySampler must refuse null map")


func _test_touch_tax_sheet_subsidy_toggle(failures: Array[String]) -> void:
	var sheet := TouchTaxSheetScene.instantiate()
	root.add_child(sheet)
	await process_frame
	var committed := {"text": "", "mode": -1}
	sheet.call("open_for_card", "测试税卡", [{
		"kind": "consumption",
		"label": "交易税",
		"value_text": "10",
		"mode": 0,
		"hint": "国家默认 0%",
		"can_reset": false,
		"commit": func(text: String, mode: int) -> void:
			committed["text"] = text
			committed["mode"] = mode,
	}], 0)
	sheet.call("_on_sign_toggled")
	sheet.call("_on_confirm_pressed")
	_check(failures, String(committed.text) == "-10" and int(committed.mode) == 0,
		"sign toggle should flip +10%% to -10%% subsidy, got %s" % str(committed))
	sheet.queue_free()


func _test_tax_paint_bar_and_local_view(failures: Array[String]) -> void:
	var bar := TaxPaintBarScript.new()
	root.add_child(bar)
	bar.open_with_profile()
	_check(failures, bar.is_open(), "TaxPaintBar should open")
	bar.set_selected_count(3)
	bar.call("_on_stroke_toggled")
	_check(failures, bar.is_continuous_stroke(), "stroke toggle should switch to continuous mode")
	bar.call("_set_brush_mode", TaxPaintBarScript.BRUSH_ERASER)
	_check(failures, String(bar.current_brush().get("mode", "")) == TaxPaintBarScript.BRUSH_ERASER,
		"brush mode should switch to eraser")
	bar.queue_free()

	var view := EconomyLocalTaxViewScript.new()
	root.add_child(view)
	view.set_zones([{"cell": 5, "coord": "区域 2, 3", "total_count": 2, "summary": "交易税 -10%"}], "区域")
	view.queue_free()


func _test_admin_district_ui_and_validation(failures: Array[String]) -> void:
	# 1. Admin district overlay mode is registered
	_check(failures, OverlayMode.MODE.ADMIN_DISTRICTS == 25,
		"OverlayMode.MODE.ADMIN_DISTRICTS should be registered as 25")

	# 2. Admin district command validation refuses invalid inputs
	var facade := FakeFacade.new()
	var never_milestone := func(_id) -> bool: return false
	_check(failures, not bool(PlayerCommandValidation._validate_command_args(
		null, null, never_milestone, PlayerCommandValidation.COMMAND_ADMIN_DISTRICT_ADD,
		{"cell": -1}, facade).get("ok", false)),
		"validator must refuse negative cell for admin.district.add")
	_check(failures, not bool(PlayerCommandValidation._validate_command_args(
		null, null, never_milestone, PlayerCommandValidation.COMMAND_ADMIN_DISTRICT_REMOVE,
		{"district_id": 0}, facade).get("ok", false)),
		"validator must refuse non-positive district_id for admin.district.remove")
	_check(failures, not bool(PlayerCommandValidation._validate_command_args(
		null, null, never_milestone, PlayerCommandValidation.COMMAND_ADMIN_DISTRICT_TAX_SET_DEFAULT,
		{"district_id": 1, "kind": 1, "rate_basis_points": 999999, "assessment_mode": 0},
		facade).get("ok", false)),
		"validator must refuse out-of-range tax rate for admin.district.tax.set_default")
	_check(failures, not bool(PlayerCommandValidation._validate_command_args(
		null, null, never_milestone, PlayerCommandValidation.COMMAND_ADMIN_DISTRICT_TAX_SET_DEFAULT,
		{"district_id": 1, "kind": 0, "rate_basis_points": 50000, "tax_assessment_mode": 0},
		facade).get("ok", false)),
		"validator must refuse >100% percent tax via tax_assessment_mode for admin.district.tax.set_default")
	_check(failures, bool(PlayerCommandValidation._validate_command_args(
		null, null, never_milestone, PlayerCommandValidation.COMMAND_ADMIN_DISTRICT_TAX_SET_DEFAULT,
		{"district_id": 1, "kind": 0, "rate_basis_points": 50000, "tax_assessment_mode": 1},
		facade).get("ok", false)),
		"validator must accept 5-coin absolute tax via tax_assessment_mode for admin.district.tax.set_default")
	_check(failures, not bool(PlayerCommandValidation._validate_command_args(
		null, null, never_milestone, PlayerCommandValidation.COMMAND_ADMIN_DISTRICT_TAX_SET_DEFAULT,
		{"district_id": 1, "kind": 0, "rate_basis_points": 1000000001, "tax_assessment_mode": 1},
		facade).get("ok", false)),
		"validator must refuse out-of-range absolute tax via tax_assessment_mode for admin.district.tax.set_default")
	_check(failures, not bool(PlayerCommandValidation._validate_command_args(
		null, null, never_milestone, PlayerCommandValidation.COMMAND_ADMIN_DISTRICT_TAX_SET_DEFAULT,
		{"district_id": 1, "kind": 0, "rate_basis_points": 0, "tax_assessment_mode": 2},
		facade).get("ok", false)),
		"validator must refuse unknown tax_assessment_mode for admin.district.tax.set_default")
	_check(failures, bool(PlayerCommandValidation._validate_command_args(
		null, null, never_milestone, PlayerCommandValidation.COMMAND_ADMIN_DISTRICT_TAX_SET_OVERRIDE,
		{"district_id": 1, "kind": 0, "item_id": &"farmer", "rate_basis_points": 500000, "tax_assessment_mode": 1},
		facade).get("ok", false)),
		"validator must accept 50-coin absolute tax via tax_assessment_mode for admin.district.tax.set_override")
	_check(failures, not bool(PlayerCommandValidation._validate_command_args(
		null, null, never_milestone, PlayerCommandValidation.COMMAND_ADMIN_DISTRICT_TAX_CLEAR_POLICY,
		{"district_id": -2}, facade).get("ok", false)),
		"validator must refuse negative district_id for admin.district.tax.clear_policy")

	# 3. EconomyLocalTaxView displays district tax overview and emits edit/clear signals
	var view := EconomyLocalTaxViewScript.new()
	root.add_child(view)
	var emitted := {"edit": -1, "clear": -1}
	view.edit_district_tax_requested.connect(func(did: int) -> void: emitted["edit"] = did)
	view.clear_district_tax_requested.connect(func(did: int) -> void: emitted["clear"] = did)
	view.set_districts({
		"ok": true,
		"districts": [
			{"district_id": 1, "name": "首都行政区", "center_cell": 0, "is_capital": true, "cell_count": 4, "has_custom_tax": false},
			{"district_id": 2, "name": "沿海特区", "center_cell": 8, "is_capital": false, "cell_count": 3, "has_custom_tax": true},
		],
	}, "")
	view.edit_district_tax_requested.emit(2)
	view.clear_district_tax_requested.emit(2)
	_check(failures, int(emitted.edit) == 2 and int(emitted.clear) == 2,
		"EconomyLocalTaxView district signals should fire cleanly")
	view.queue_free()

	# 4. EconomyDossierViewModel chapter label & districts_model hierarchy
	var has_district_chapter := false
	for ch in EconomyDossierViewModel.CHAPTERS:
		if String(ch.get("id", "")) == "cities" and String(ch.get("label", "")) == "行政区划":
			has_district_chapter = true
	_check(failures, has_district_chapter,
		"EconomyDossierViewModel cities chapter should be labeled '行政区划'")

	# 5. MapOverlayToolbar '国家与经济' (Tax) button matches Geography button style
	var toolbar_scene := load("res://scenes/ui/map_overlay_toolbar.tscn") as PackedScene
	var toolbar := toolbar_scene.instantiate() as Control
	root.add_child(toolbar)
	var geo_btn := toolbar.get_node_or_null("PrimaryPanel/Margin/PrimaryBox/Geography") as Button
	var tax_btn := toolbar.get_node_or_null("PrimaryPanel/Margin/PrimaryBox/Tax") as Button
	_check(failures, geo_btn != null and tax_btn != null,
		"MapOverlayToolbar should have both Geography and Tax buttons in PrimaryBox")
	if geo_btn != null and tax_btn != null:
		_check(failures, tax_btn.theme_type_variation == geo_btn.theme_type_variation,
			"Tax button theme_type_variation (%s) should match Geography (%s)" % [
				String(tax_btn.theme_type_variation), String(geo_btn.theme_type_variation)])
		_check(failures, tax_btn.toggle_mode == geo_btn.toggle_mode,
			"Tax button toggle_mode should match Geography")
		_check(failures, tax_btn.custom_minimum_size == geo_btn.custom_minimum_size,
			"Tax button custom_minimum_size should match Geography")
	toolbar.queue_free()

	# 6. Admin districts overlay sampler works when snapshot omits cell_owner_slot
	#    (falls back to map.country_slot_arr), graph-colors adjacent districts,
	#    and builds Paradox-style internal borders + capital stars.
	var CivicSampler = preload("res://scripts/rendering/civic_overlay_sampler.gd")
	var DistrictBorders = preload("res://scripts/rendering/data_overlay_district_borders.gd")
	var dmap := MapData.new(3, 1)
	var c0 := HexCell.new(0, 0)
	var c1 := HexCell.new(1, 0)
	var c2 := HexCell.new(2, 0)
	dmap.set_cell(c0)
	dmap.set_cell(c1)
	dmap.set_cell(c2)
	dmap._build_indices()
	dmap.is_water_arr = PackedByteArray([0, 0, 0])
	dmap.country_slot_arr = PackedInt32Array([0, 0, 0])
	var district_facade := FakeDistrictOverlayFacade.new()
	var sampled: Dictionary = CivicSampler.sample_admin_districts(dmap, district_facade)
	_check(failures, bool(sampled.get("ok", false)),
		"sample_admin_districts should succeed when snapshot omits cell_owner_slot")
	var d_valid: PackedByteArray = sampled.get("district_valid", PackedByteArray())
	var d_buckets: PackedByteArray = sampled.get("district_buckets", PackedByteArray())
	var d_centers: PackedByteArray = sampled.get("district_is_center", PackedByteArray())
	_check(failures, d_valid.size() == 3 and d_valid[0] == 1 and d_valid[1] == 1 and d_valid[2] == 1,
		"all 3 owned land cells should be marked valid in admin district overlay")
	_check(failures, d_buckets[0] > 0 and d_buckets[1] > 0 and d_buckets[0] != d_buckets[1],
		"adjacent districts 1 and 2 must receive distinct non-zero palette buckets")
	_check(failures, d_buckets[2] == 0,
		"uncovered owned cell should receive bucket 0")
	_check(failures, d_centers[0] == 1 and d_centers[1] == 1 and d_centers[2] == 0,
		"district centers should be flagged")
	dmap.visible_arr = PackedByteArray([0, 1, 0])
	dmap.explored_arr = PackedByteArray([0, 1, 0])
	var hidden: Dictionary = CivicSampler.sample_admin_districts(dmap, district_facade)
	var hidden_valid: PackedByteArray = hidden.get("district_valid", PackedByteArray())
	_check(failures, hidden_valid.size() == 3 and hidden_valid[0] == 0 \
			and hidden_valid[1] == 1 and hidden_valid[2] == 0,
		"admin district overlay should leave fog-covered cells transparent")
	var borders := DistrictBorders.new()
	root.add_child(borders)
	var bstats: Dictionary = borders.rebuild(dmap, sampled, 22.0)
	_check(failures, int(bstats.get("edges", 0)) > 0,
		"DataOverlayDistrictBorders should build internal provincial border edges")
	_check(failures, int(bstats.get("stars", 0)) == 2,
		"DataOverlayDistrictBorders should build 2 capital star markers")
	borders.queue_free()


class FakeDistrictOverlayFacade extends RefCounted:
	func world_district_overlay_snapshot() -> Dictionary:
		return {
			"ok": true,
			"cell_district_id": PackedInt32Array([1, 2, -1]),
			"district_ids": PackedInt32Array([1, 2]),
			"district_center_cells": PackedInt32Array([0, 1]),
			"district_country_slots": PackedInt32Array([0, 0]),
		}
