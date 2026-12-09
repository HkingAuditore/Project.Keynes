extends SceneTree

## Verifies household need efficiency (variant_service_q16), quality grade
## (variant_satisfaction_grade_q16), and cross-need spillover (variant_bonus_*):
## 1. All 12 authored consumption plans compile cleanly and keep identical
##    (qty, service, grade, bonus) per (need_id, component goods) tuple.
## 2. Native catalog rejects invalid bonus targets (self-loop or survival need).
## 3. Higher service yield consumes proportionally fewer physical goods with
##    exact money/goods conservation.
## 4. Quality grade preserves monotonicity:
##      full mature > full primitive > half mature.
## 5. Fine clothing in `clothing` spills over into `luxury` capped at 60% while
##    keeping conservation errors strictly zero and reporting model version 3.

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryTestHelper = preload("res://tests/country/country_test_helper.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		quit(1)
		return

	_test_12_plans_consistency()
	_test_invalid_bonus_need_rejected(compiled)
	_test_service_yield_and_quality_monotonicity(compiled)
	_test_fine_clothing_luxury_spillover(compiled)

	print("[need-variant-yield-quality] checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _test_12_plans_consistency() -> void:
	var dir := DirAccess.open("res://data/economy/consumption_plans")
	_expect("consumption_plans dir opens", dir != null)
	if dir == null:
		return
	var plan_files: Array[String] = []
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if fname.ends_with(".tres"):
			plan_files.append("res://data/economy/consumption_plans/" + fname)
		fname = dir.get_next()
	dir.list_dir_end()
	plan_files.sort()
	_expect("found 12 consumption plans", plan_files.size() == 12)

	var seen := {}
	var all_match := true
	var fine_clothing_in_clothing := 0
	var work_equipment_plans := 0
	var copper_tools_in_work_equipment := 0
	var stone_tools_service := 0
	var stone_tools_grade := 0
	var copper_tools_service := 0
	var copper_tools_grade := 0
	var bronze_tools_service := 0
	var bronze_tools_grade := 0
	var reed_effective_qty := 0
	var component_effective_qty := 0
	var bare_radio_service := 0
	var battery_radio_service := 0

	for path in plan_files:
		var plan = load(path)
		if plan == null:
			all_match = false
			continue
		var need_count: int = plan.need_ids.size()
		var v_count: int = plan.variant_ids.size()
		if plan.variant_service_q16.size() != v_count \
				or plan.variant_satisfaction_grade_q16.size() != v_count \
				or plan.variant_bonus_need_ids.size() != v_count \
				or plan.variant_bonus_ratio_q16.size() != v_count \
				or plan.variant_bonus_grade_q16.size() != v_count:
			all_match = false
			continue
		for n in range(need_count):
			var need_id := String(plan.need_ids[n])
			if need_id == "work_equipment":
				work_equipment_plans += 1
			var vb := int(plan.need_variant_offsets[n])
			var ve := int(plan.need_variant_offsets[n + 1])
			for v in range(vb, ve):
				var cb := int(plan.variant_component_offsets[v])
				var ce := int(plan.variant_component_offsets[v + 1])
				var goods_key := PackedStringArray()
				var qtys := PackedInt64Array()
				for c in range(cb, ce):
					goods_key.append(String(plan.component_good_ids[c]))
					qtys.append(int(plan.component_qty_per_need[c]))
				var key := "%s|%s" % [need_id, ",".join(goods_key)]
				var service := int(plan.variant_service_q16[v])
				var grade := int(plan.variant_satisfaction_grade_q16[v])
				var bonus_need := String(plan.variant_bonus_need_ids[v])
				var bonus_ratio := int(plan.variant_bonus_ratio_q16[v])
				var bonus_grade := int(plan.variant_bonus_grade_q16[v])
				var sig := "%s|%d|%d|%s|%d|%d" % [
					str(qtys), service, grade, bonus_need, bonus_ratio, bonus_grade]
				if seen.has(key):
					if seen[key] != sig:
						all_match = false
				else:
					seen[key] = sig
				if key == "clothing|fine_clothing":
					fine_clothing_in_clothing += 1
				if key == "work_equipment|chipped_stone_tools":
					stone_tools_service = service
					stone_tools_grade = grade
				if key == "work_equipment|copper_tools":
					copper_tools_in_work_equipment += 1
					copper_tools_service = service
					copper_tools_grade = grade
				if key == "work_equipment|bronze_tools":
					bronze_tools_service = service
					bronze_tools_grade = grade
				if key == "housing|reed_bundle,bast_fiber":
					reed_effective_qty = (qtys[0] + qtys[1]) * 65536 / service
				if key == "housing|construction_components":
					component_effective_qty = qtys[0] * 65536 / service
				if key == "communication|radio_equipment":
					bare_radio_service = service
				if key == "communication|radio_equipment,batteries":
					battery_radio_service = service

	_expect("all 12 plans agree on (qty, service, grade, bonus) per need-variant", all_match)
	_expect("fine_clothing variant present in clothing across all 12 plans",
		fine_clothing_in_clothing == 12)
	_expect("copper_tools variant present in every plan with work_equipment",
		work_equipment_plans > 0 and copper_tools_in_work_equipment == work_equipment_plans)
	_expect("copper_tools service and grade sit strictly between chipped_stone_tools and bronze_tools",
		stone_tools_service > 0 and stone_tools_service < copper_tools_service
		and copper_tools_service < bronze_tools_service
		and stone_tools_grade < copper_tools_grade and copper_tools_grade < bronze_tools_grade)
	_expect("construction_components effective material qty <= 2x reed basket",
		reed_effective_qty > 0 and component_effective_qty > 0
		and component_effective_qty <= reed_effective_qty * 2)
	_expect("battery radio basket has higher service than bare radio",
		battery_radio_service > bare_radio_service and bare_radio_service > 0)


func _test_invalid_bonus_need_rejected(source_catalog: Dictionary) -> void:
	var need_ids: PackedStringArray = source_catalog.need_ids
	var staple_id := need_ids.find("staple_food")
	_expect("staple_food need id resolved", staple_id >= 0)

	var bad_catalog := source_catalog.duplicate(true)
	var bonus_needs: PackedInt32Array = bad_catalog.variant_bonus_need_stable_ids.duplicate()
	var bonus_ratios: PackedInt32Array = bad_catalog.variant_bonus_ratio_q16.duplicate()
	var bonus_grades: PackedInt32Array = bad_catalog.variant_bonus_grade_q16.duplicate()
	bonus_needs[0] = staple_id
	bonus_ratios[0] = 32768
	bonus_grades[0] = 32768
	bad_catalog["variant_bonus_need_stable_ids"] = bonus_needs
	bad_catalog["variant_bonus_ratio_q16"] = bonus_ratios
	bad_catalog["variant_bonus_grade_q16"] = bonus_grades

	var world_ext := _new_ext(bad_catalog)
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	var res: Dictionary = world_ext.configure_economy(bad_catalog, profile, 1, 7001)
	_expect("native catalog rejects bonus targeting survival/self need", not bool(res.get("ok", true)))


func _new_ext(catalog: Dictionary) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_temp_365d"]:
		var values := PackedFloat32Array([0.55 if slot_name == &"cell_temp" else 0.5])
		ext.write_f32_range(ext.register_component(slot_name, 0, 1, false), 0, values)
	var zeros := PackedByteArray([0])
	ext.write_u8_range(ext.register_component(&"cell_weather_type", 2, 1, false), 0, zeros)
	ext.write_u8_range(ext.register_component(&"cell_cover", 2, 1, false), 0, zeros)
	for slot_name in catalog.building_resource_reserve_slots as PackedStringArray:
		ext.write_f32_range(ext.register_component(StringName(slot_name), 0, 1, false), 0, PackedFloat32Array([1000.0]))
	for slot_name in catalog.building_resource_extra_slots as PackedStringArray:
		ext.write_f32_range(ext.register_component(StringName(slot_name), 0, 1, false), 0, PackedFloat32Array([0.0]))
	return ext


func _run_day(ext: Object, day: int) -> Dictionary:
	var report := {}
	for s in range(256):
		report = ext.run_economy_slice({"day_index": day, "tick_index": s})
		if bool(report.get("done", false)):
			return report
	return report


func _run_clothing_scenario(source_catalog: Dictionary, stock_good: String,
		stock_qty: int, seed: int, include_luxury_plan: bool) -> Dictionary:
	var catalog := source_catalog.duplicate(true)
	var goods: PackedStringArray = catalog.good_ids
	var need_ids: PackedStringArray = catalog.need_ids
	var prof_ids: PackedStringArray = catalog.profession_ids
	var eth_ids: PackedStringArray = catalog.ethnicity_ids

	var clothing_good_id := goods.find(stock_good)
	var food_good_id := goods.find("gathered_plants")
	var target_prof_name := "industrialist" if include_luxury_plan else "subsistence_farmer"
	var prof_idx := prof_ids.find(target_prof_name)
	var eth_idx := 0
	var sig_key := "%s|%s" % [prof_ids[prof_idx], eth_ids[eth_idx]]
	var sig_id := (catalog.signature_keys as PackedStringArray).find(sig_key)
	var merchant_prof := prof_ids.find("merchant")
	var merchant_sig := (catalog.signature_keys as PackedStringArray).find(
		"%s|%s" % [prof_ids[merchant_prof], eth_ids[eth_idx]])

	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_runtime_mode = "ACTIVE"
	profile.market_cycle_days = 1
	profile.worker_enabled = false
	profile.economy_accuracy_preset = "EXACT"
	profile.starvation_death_rate_q32 = 0
	profile.employment_mobility_daily_q16 = 0
	profile.investment_max_growth_share_q16 = 0

	var world_ext := _new_ext(catalog)
	var country_ok: bool = CountryTestHelper.configure_all_technologies(
		world_ext, catalog, 1, seed)
	if not country_ok:
		return {"ok": false, "reason": "country_setup_failed"}
	var cfg: Dictionary = world_ext.configure_economy(catalog, profile, 1, seed)
	if not bool(cfg.get("ok", false)):
		return {"ok": false, "reason": "economy_cfg_failed:" + str(cfg.get("reason", ""))}

	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(0)
	stock[food_good_id] = 5000000
	if clothing_good_id >= 0 and stock_qty > 0:
		stock[clothing_good_id] = stock_qty

	world_ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([sig_id, merchant_sig]),
		"population": PackedInt64Array([100, 20]),
		"funds": PackedInt64Array([5000000000, 50000000]),
	}, {
		"stock": stock,
	})
	world_ext.set_economy_inspector_trace_cell(0)

	var report := _run_day(world_ext, 0)
	var pop_snap: Dictionary = world_ext.get_population_cell_snapshot(0, true)
	var market_snap: Dictionary = world_ext.get_market_cell_snapshot(0)

	var target_handle := -1
	var handles: PackedInt64Array = pop_snap.get("handles", PackedInt64Array())
	var prof_indices: PackedInt32Array = pop_snap.get("profession_ids", PackedInt32Array())
	var welfare_offsets: PackedInt32Array = pop_snap.get("welfare_need_offsets", PackedInt32Array())
	var welfare_ids: PackedInt32Array = pop_snap.get("welfare_need_ids", PackedInt32Array())
	var welfare_sat: PackedInt32Array = pop_snap.get("welfare_need_satisfaction_q16", PackedInt32Array())
	var welfare_cov: PackedInt32Array = pop_snap.get("welfare_need_coverage_q16", PackedInt32Array())
	var welfare_grade: PackedInt32Array = pop_snap.get("welfare_need_quality_grade_q16", PackedInt32Array())
	var welfare_bonus: PackedInt32Array = pop_snap.get("welfare_need_bonus_ratio_q16", PackedInt32Array())

	var clothing_need_id := need_ids.find("clothing")
	var luxury_need_id := need_ids.find("luxury")
	var clothing_sat := -1
	var clothing_cov := -1
	var clothing_grade := -1
	var luxury_sat := -1
	var luxury_cov := -1
	var luxury_bonus := -1

	for i in range(handles.size()):
		if int(prof_indices[i]) == prof_idx:
			target_handle = int(handles[i])
			if welfare_offsets.size() == handles.size() + 1:
				for k in range(int(welfare_offsets[i]), int(welfare_offsets[i + 1])):
					var nid := int(welfare_ids[k])
					if nid == clothing_need_id:
						clothing_sat = int(welfare_sat[k])
						clothing_cov = int(welfare_cov[k])
						clothing_grade = int(welfare_grade[k])
					elif nid == luxury_need_id:
						luxury_sat = int(welfare_sat[k])
						luxury_cov = int(welfare_cov[k])
						luxury_bonus = int(welfare_bonus[k])
			break

	var explain: Dictionary = world_ext.explain_cohort_satisfaction(target_handle) \
		if target_handle >= 0 else {}
	var remaining_stock := 0
	var stocks: PackedInt64Array = market_snap.get("stock", PackedInt64Array())
	if clothing_good_id >= 0 and clothing_good_id < stocks.size():
		remaining_stock = int(stocks[clothing_good_id])

	return {
		"ok": bool(report.get("done", false)),
		"consumed": stock_qty - remaining_stock,
		"clothing_sat": clothing_sat,
		"clothing_cov": clothing_cov,
		"clothing_grade": clothing_grade,
		"luxury_sat": luxury_sat,
		"luxury_cov": luxury_cov,
		"luxury_bonus": luxury_bonus,
		"explain": explain,
		"money_error": int(report.get("money_error", -1)),
		"goods_error": int(report.get("goods_error", -1)),
		"pop_error": int(report.get("population_error", -1)),
	}


func _test_service_yield_and_quality_monotonicity(compiled: Dictionary) -> void:
	var full_fur := _run_clothing_scenario(compiled, "fur", 500000, 7101, false)
	var full_clothing := _run_clothing_scenario(compiled, "clothing", 500000, 7102, false)
	_expect("full fur scenario succeeds and conserves ledgers",
		bool(full_fur.get("ok", false))
		and int(full_fur.money_error) == 0 and int(full_fur.goods_error) == 0)
	_expect("full clothing scenario succeeds and conserves ledgers",
		bool(full_clothing.get("ok", false))
		and int(full_clothing.money_error) == 0 and int(full_clothing.goods_error) == 0)

	# Living target for 100 subsistence_farmers on clothing (base_qty=6) with
	# clothing service 1.54x is ~600 need units (~390 good units). Supplying
	# 180 good units covers strictly < 50% of living_target_units.
	var half_clothing := _run_clothing_scenario(compiled, "clothing", 180, 7103, false)
	_expect("half clothing scenario succeeds", bool(half_clothing.get("ok", false)))

	print("  clothing efficiency: fur_consumed=%d clothing_consumed=%d" % [
		int(full_fur.consumed), int(full_clothing.consumed)])
	print("  clothing quality sat: full_fur=%d full_clothing=%d half_clothing=%d" % [
		int(full_fur.clothing_sat), int(full_clothing.clothing_sat),
		int(half_clothing.clothing_sat)])

	_expect("clothing (1.54x service) consumes strictly fewer units than fur (1.00x)",
		int(full_clothing.consumed) > 0 and int(full_fur.consumed) > int(full_clothing.consumed))
	_expect("full clothing living sat > full fur living sat",
		int(full_clothing.clothing_sat) > int(full_fur.clothing_sat))
	_expect("full fur living sat > half clothing living sat (monotonicity)",
		int(full_fur.clothing_sat) > int(half_clothing.clothing_sat))
	var explain: Dictionary = full_clothing.get("explain", {})
	_expect("explain_cohort_satisfaction reports model version 3",
		int(explain.get("satisfaction_model_version", 0)) == 3)


func _test_fine_clothing_luxury_spillover(compiled: Dictionary) -> void:
	var fine_run := _run_clothing_scenario(compiled, "fine_clothing", 500000, 7201, true)
	_expect("fine clothing spillover scenario succeeds and conserves ledgers",
		bool(fine_run.get("ok", false))
		and int(fine_run.money_error) == 0
		and int(fine_run.goods_error) == 0
		and int(fine_run.pop_error) == 0)
	print("  fine_clothing spillover: clothing_sat=%d luxury_sat=%d luxury_cov=%d luxury_bonus=%d" % [
		int(fine_run.clothing_sat), int(fine_run.luxury_sat),
		int(fine_run.luxury_cov), int(fine_run.luxury_bonus)])
	_expect("fine clothing provides positive luxury spillover without luxury stock",
		int(fine_run.luxury_bonus) > 0 and int(fine_run.luxury_sat) > 0)
	_expect("luxury spillover is capped at <= 60% (39322)",
		int(fine_run.luxury_bonus) <= 39322)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("[FAIL] " + label)
