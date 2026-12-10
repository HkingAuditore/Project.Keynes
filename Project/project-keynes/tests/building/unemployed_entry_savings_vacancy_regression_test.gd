extends "res://tests/economy/economy_building_job_restore_test.gd"

# Regression test for unemployed entry-savings deadlock on basic craft/industrial
# vacancies (`economy_runtime_building_employment_vacancy_candidates.inc`).
#
# When an unemployed cohort's per-capita funds drop near zero (e.g. 0.2 coins),
# the 5-day `entry_savings_days` gate on `artisan` previously blocked every
# unemployed person from filling vacant profitable `staple_kitchen` owner seats,
# which in turn capped its `apprentice` employee seats and blocked investment via
# ACTIVE_OWNER_VACANCY.

const KITCHEN_LOTS := 10
const UNEMPLOYED_HEADS := 60


func _run() -> void:
	print("=== unemployed entry-savings vacancy regression ===")
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(catalog.get("ok", false)))
	if not bool(catalog.get("ok", false)):
		_finish()
		return
	var native_catalog: Dictionary = catalog.duplicate(true)
	native_catalog.erase("ok")
	var building_ids: PackedStringArray = native_catalog.building_type_ids
	var kitchen_id := building_ids.find("staple_kitchen")
	_expect("staple_kitchen exists", kitchen_id >= 0)
	if kitchen_id < 0:
		_finish()
		return

	var profile: Dictionary = load(
		"res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.market_runtime_mode = "ACTIVE"
	profile.startup_demand_runtime_mode = "OFF"
	profile.family_runtime_mode = "OFF"
	profile.economy_cadence_force_market_days = 1
	profile.economy_cadence_force_slow_days = 5
	profile.economy_cadence_force_investment_days = 10
	profile.investment_review_days = 10

	var ext: Object = _new_building_ext(native_catalog, 1, SOURCE_TEMPERATURE)
	_expect("country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, native_catalog, 1, SOURCE_SEED))
	_expect("economy configures",
		bool(ext.configure_economy(native_catalog, profile, 1, SOURCE_SEED).get("ok", false)))

	var keys: PackedStringArray = native_catalog.signature_keys
	var artisan_sig := keys.find("artisan|default")
	var unemployed_sig := keys.find("unemployed|default")
	var merchant_sig := keys.find("merchant|default")
	_expect("required signatures exist",
		artisan_sig >= 0 and unemployed_sig >= 0 and merchant_sig >= 0)
	if artisan_sig < 0 or unemployed_sig < 0 or merchant_sig < 0:
		_finish()
		return

	var goods: PackedStringArray = native_catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000000)
	var prepared_good := goods.find("prepared_staples")
	if prepared_good >= 0:
		stock[prepared_good] = 0

	# Bootstrap 1 wealthy artisan to sponsor 10 kitchens (leaving 9 owner seats
	# vacant) plus 60 cash-poor unemployed people (0 funds -> well below the
	# 5-day entry_savings_days threshold for artisan).
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([artisan_sig, unemployed_sig, merchant_sig]),
		"population": PackedInt64Array([1, UNEMPLOYED_HEADS, 10]),
		"funds": PackedInt64Array([1000000000000, 0, 1000000000000]),
	}, {"stock": stock})
	_expect("population and merchant bootstrap", bool(boot.get("ok", false)))

	var pop_snap: Dictionary = ext.get_population_cell_snapshot(0)
	var owner_row := (pop_snap.signature_ids as PackedInt32Array).find(artisan_sig)
	var owner_handle := int((pop_snap.handles as PackedInt64Array)[owner_row]) if owner_row >= 0 else 0
	_expect("artisan owner handle exists", owner_handle != 0)

	var submit: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([10]),
		"effective_days": PackedInt64Array([0]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([owner_handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([kitchen_id]),
		"i64_0": PackedInt64Array([KITCHEN_LOTS]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("build 10 staple_kitchen lots accepted", bool(submit.get("ok", false)))

	var max_owner_filled := 0
	var max_emp_filled := 0
	var conservation_ok := true
	for day in range(10):
		var report: Dictionary = _run_building_day(ext, day)
		if not bool(report.get("done", false)):
			_expect("day %d commits" % day, false)
			break
		if int(report.get("population_error", 0)) != 0 \
				or int(report.get("money_error", 0)) != 0 \
				or int(report.get("goods_error", 0)) != 0:
			conservation_ok = false
		var bsnap: Dictionary = ext.get_building_cell_snapshot(0)
		var tids: PackedInt32Array = bsnap.get("group_type_ids", PackedInt32Array())
		var gi := tids.find(kitchen_id)
		if gi < 0:
			continue
		var own_fill := int((bsnap.filled_owner as PackedInt64Array)[gi])
		var emp_offsets: PackedInt32Array = bsnap.get("employee_fill_offsets", PackedInt32Array())
		var role_fill: PackedInt64Array = bsnap.get("employee_filled", PackedInt64Array())
		var emp_fill := 0
		if gi + 1 < emp_offsets.size():
			for r in range(int(emp_offsets[gi]), int(emp_offsets[gi + 1])):
				emp_fill += int(role_fill[r])
		max_owner_filled = maxi(max_owner_filled, own_fill)
		max_emp_filled = maxi(max_emp_filled, emp_fill)
		print("  day=%2d kitchen own_fill=%d/%d emp_fill=%d" % [
			day, own_fill, KITCHEN_LOTS, emp_fill])

	_expect("all ledgers remain conserved", conservation_ok)
	_expect("cash-poor unemployed fill vacant artisan owner seats (>1)",
		max_owner_filled > 1)
	_expect("filled owners unlock apprentice employee hiring (>0)",
		max_emp_filled > 0)
	_finish()
