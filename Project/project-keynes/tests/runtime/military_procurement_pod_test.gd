extends "res://tests/economy/economy_worker_restart_day_test.gd"

# A 16x12 world may have no settlement with the required natural flint.
func _fixture_shape() -> Vector3i:
	return Vector3i(60, 40, 20260727)


# Exercise opcode 36 through the actual whole-graph ACTIVE plan/apply lane.
func _run() -> int:
	_run_started_ms = Time.get_ticks_msec()
	var world := await _build_world("military-demand")
	if world.is_empty(): return 1
	var ext: Object = world.ext
	for index in range(MAX_PROMOTE_DAYS):
		_drive_day(world)
		if int(_probe(world).granted) == MASK_ALL: break
	if not _require("whole-graph ACTIVE authority is granted", int(_probe(world).granted) == MASK_ALL):
		return 1
	var cell := int(world.generator.gameplay_start_report().get("cell", -1))
	if not _require("capital exists", cell >= 0): return 1
	var country := int(ext.get_country_cell_summary(cell).get("country_handle", 0))
	var treasury: Dictionary = ext.get_country_treasury_snapshot(country)
	# ACTIVE resolves committed market queries asynchronously. Read the same
	# capital at the current boundary; never treat a pending view as no market.
	var opening: Dictionary = ext.get_market_cell_snapshot(cell)
	while opening.get("read_view_pending", false) and Time.get_ticks_msec() - _run_started_ms < GLOBAL_BUDGET_MS:
		await process_frame
		opening = ext.get_market_cell_snapshot(cell)
	if not _require("funded country has a live local market", int(treasury.get("cash", 0)) > 0
			and bool(opening.get("ok", false)), str([country, treasury.get("cash"), opening.get("reason")])): return 1
	var catalog: Dictionary = preload("res://scripts/economy/economy_catalog.gd").compile_native_catalog()
	var good := (catalog.good_ids as PackedStringArray).find("bows")
	var batch := {
		"request_ids": PackedInt64Array([810001, 810002]),
		"opcodes": PackedInt32Array([36, 36]),
		"target_cells": PackedInt32Array([-1, cell]),
		"target_cohorts": PackedInt64Array([0, country]),
		"target_countries": PackedInt64Array([-1, good]),
		"payload0s": PackedInt64Array([0, 1000]),
		"payload1s": PackedInt64Array([0, 10]),
	}
	var submitted: Dictionary = ext.submit_economy_pod_commands(batch)
	_expect("military demand POD batch admits", bool(submitted.get("ok", false)), str(submitted))
	var committed := false
	var rejected := false
	var saw_demand := false
	for index in range(6):
		_drive_day(world)
		# ACTIVE drains terminal ACKs after commit. Replaying the same identity
		# returns its cached outcome without applying the forecast a second time.
		ext.submit_economy_pod_commands(batch)
		var receipts: Dictionary = ext.poll_economy_pod_receipts(512)
		for row in receipts.get("receipts", []):
			if int(row.get("request_id", 0)) != 810002: continue
			committed = committed or int(row.get("code", 0)) == 3
			rejected = rejected or int(row.get("code", 0)) in [4, 5]
			print("MILITARY_DEMAND_POD_RECEIPT=", row)
		var market: Dictionary = ext.get_market_cell_snapshot(cell)
		var demand: PackedInt64Array = market.get("military_demand_daily", PackedInt64Array())
		saw_demand = saw_demand or (good >= 0 and good < demand.size() and int(demand[good]) > 0)
		if committed and saw_demand: break
	_expect("opcode 36 commits through production POD execution", committed and not rejected)
	_expect("POD forecast reaches frozen market demand", saw_demand)
	_expect("ACTIVE demand processing has no worker fault", String(_probe(world).fault).is_empty(), str(_probe(world)))
	return 0
