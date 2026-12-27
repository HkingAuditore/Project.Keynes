extends "res://tests/economy/economy_building_job_restore_test.gd"

# Regression test for multi-building per-building-day employee wage normalization
# in `economy_runtime_building_plan_body_operating_quote.inc`.
#
# Previously, `employee_wages` accumulated the entire group's payroll
# (`filled * wage`, or `group.count * slots * wage` in recovery) while
# `revenue`, `input_cost`, `maintenance_cost`, and `owner_living_cost` were all
# per-building-day. Any profitable group with `count > 1` and employee roles
# subtracted `count` buildings' payroll from 1 building's revenue, collapsing
# `planned_utilization_q16` to the 3.1% probe floor and shedding its staff in a
# hire/layoff ping-pong loop.

const REGRESSION_LOT_COUNT := 10
const REGRESSION_Q16_ONE := 65536


func _run() -> void:
	print("=== multi-building wage quote regression ===")
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(catalog.get("ok", false)))
	if not bool(catalog.get("ok", false)):
		_finish()
		return
	var native_catalog: Dictionary = catalog.duplicate(true)
	native_catalog.erase("ok")
	var building_ids: PackedStringArray = native_catalog.building_type_ids
	var mine_id := building_ids.find("coal_mine")
	_expect("coal_mine exists", mine_id >= 0)
	if mine_id < 0:
		_finish()
		return

	# Keep the original payroll regression's 14 miners and 2 managers per
	# industrialist-owned lot. The current landlord mine has only 10 jobs.
	var professions: PackedStringArray = native_catalog.profession_ids
	var offsets: PackedInt32Array = native_catalog.building_employee_offsets
	var role := offsets[mine_id]
	if offsets[mine_id + 1] != role + 1:
		_expect("payroll fixture expects a single source role", false)
		_finish()
		return
	var owners: PackedInt32Array = native_catalog.building_owner_profession_ids
	var employees: PackedInt32Array = native_catalog.building_employee_profession_ids
	var slots: PackedInt64Array = native_catalog.building_employee_slots
	var policies: PackedInt32Array = native_catalog.building_employee_wage_policies
	owners[mine_id] = professions.find("industrialist")
	employees[role] = professions.find("miner")
	slots[role] = 14
	employees.insert(role + 1, professions.find("manager"))
	slots.insert(role + 1, 2)
	policies.insert(role + 1, policies[role])
	for index in range(mine_id + 1, offsets.size()):
		offsets[index] += 1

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
	var signatures := PackedInt32Array()
	for key in ["industrialist|default", "miner|default", "manager|default", "merchant|default"]:
		var sig := keys.find(key)
		_expect("signature %s exists" % key, sig >= 0)
		if sig < 0:
			_finish()
			return
		signatures.append(sig)

	var goods: PackedStringArray = native_catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000000)
	var coal_good := goods.find("coal")
	_expect("coal good exists", coal_good >= 0)
	if coal_good >= 0:
		stock[coal_good] = 0

	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": signatures,
		"population": PackedInt64Array([REGRESSION_LOT_COUNT, 140, 20, 50]),
		"funds": PackedInt64Array([
			1000000000000,
			100000000,
			100000000,
			1000000000000,
		]),
	}, {"stock": stock})
	_expect("population and merchant bootstrap", bool(boot.get("ok", false)))

	var resource_ids: PackedStringArray = native_catalog.building_resource_ids
	var coal_resource := resource_ids.find("coal")
	if coal_resource >= 0:
		var coal_slot: int = ext.component_id(StringName(
			(native_catalog.building_resource_reserve_slots as PackedStringArray)[coal_resource]))
		if coal_slot >= 0:
			ext.write_f32_range(coal_slot, 0, PackedFloat32Array([1000000000000.0]))

	var pop_snap: Dictionary = ext.get_population_cell_snapshot(0)
	var owner_sig := keys.find("industrialist|default")
	var owner_row := (pop_snap.signature_ids as PackedInt32Array).find(owner_sig)
	var owner_handle := int((pop_snap.handles as PackedInt64Array)[owner_row]) if owner_row >= 0 else 0
	_expect("owner handle exists", owner_handle != 0)

	var submit: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([10]),
		"effective_days": PackedInt64Array([0]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([owner_handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([mine_id]),
		"i64_0": PackedInt64Array([REGRESSION_LOT_COUNT]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("build 10 coal mines accepted", bool(submit.get("ok", false)))

	var saw_full_employment := false
	var utilization_collapsed_after_full := false
	var required_collapsed_after_full := false
	var conservation_ok := true

	for day in range(15):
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
		var gi := tids.find(mine_id)
		if gi < 0:
			_expect("day %d coal mine exists (%s)" % [day,
				report.get("last_building_rejection_reason", "")], false)
			break
		var cnt := int((bsnap.group_counts as PackedInt64Array)[gi])
		var pu := int((bsnap.get("planned_utilization_q16", PackedInt32Array()) as PackedInt32Array)[gi])
		var emp_offsets: PackedInt32Array = bsnap.get("employee_fill_offsets", PackedInt32Array())
		var role_req: PackedInt64Array = bsnap.get("employee_required", PackedInt64Array())
		var role_fill: PackedInt64Array = bsnap.get("employee_filled", PackedInt64Array())
		var emp_req := 0
		var emp_fill := 0
		if gi + 1 < emp_offsets.size():
			for r in range(int(emp_offsets[gi]), int(emp_offsets[gi + 1])):
				emp_req += int(role_req[r])
				emp_fill += int(role_fill[r])
		var op_states: PackedInt32Array = bsnap.get("group_operating_states", PackedInt32Array())
		var op_state := int(op_states[gi]) if gi < op_states.size() else 0
		print("  day=%2d cnt=%d state=%d pu=%d emp=%d/%d" % [
			day, cnt, op_state, pu, emp_fill, emp_req])
		if emp_fill >= 100:
			saw_full_employment = true
		if saw_full_employment:
			if pu < REGRESSION_Q16_ONE:
				utilization_collapsed_after_full = true
			if emp_req < 160 or emp_fill < 50:
				required_collapsed_after_full = true

	_expect("all ledgers remain conserved across 15 days", conservation_ok)
	_expect("10-lot coal_mine reaches substantial employment", saw_full_employment)
	_expect("10-lot coal_mine does not collapse planned utilization after staffing",
		not utilization_collapsed_after_full)
	_expect("10-lot coal_mine keeps full employee demand without layoff ping-pong",
		not required_collapsed_after_full)
	_finish()
