extends SceneTree

## Army personnel lane (Economy side) — admission contract test.
##   godot --headless --path . -s res://tests/military/army_personnel_lane_admission_test.gd
##
## Contract: docs/plans/army-personnel-implementation-contract.md §1.2 and
## docs/plans/army-personnel-contract-2.md §1.1.
## The four lane opcodes (30 ARMY_EMBARK / 31 ARMY_DISEMBARK /
## 32 ARMY_MERGE_LANES / 33 ARMY_SPLIT_LANES) must be let through POD admission
## on exactly the same terms as opcode 24 (military cohort convert): they name
## the army by Military handle and the cohort by (cell, signature), never by a
## slot id. Internal receipt opcodes and incomplete payroll orders must be refused.
##
## Wire shape of the split (33), the only lane opcode that takes two armies:
##   target_cohort = src army handle, payload0 = heads (<= 0 = whole lane),
##   payload1 = dst army handle, target_cell / target_country unused.
##
## Enforcement point: RuntimeEconomyPodAuthority::queue_command
## (gdext/src/runtime_economy_pod.cpp).
##
## Native command audit also checks per-request partial/zero moves, population,
## cash and owner inheritance without exposing live Economy stores to the UI.

## RuntimeEconomyCommandReceiptCode (gdext/src/runtime_economy_pod.h).
const RECEIPT_PARAMS := {"Accepted": 1, "RejectedAtAdmission": 4}

var _checks := 0
var _failures := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		_fail("DCWorldExt unavailable")
		_finish()
		return
	var ext := DCWorldExt.new()
	_expect("native POD and personnel settlement and conservation", ext.runtime_economy_pod_self_test())

	var started: Dictionary = ext.start_runtime_worker({
		"simulation_thread_mode": "SHADOW",
		"graph_coverage_complete": false,
		"day": 0,
		"speed_days_per_second": 0.0,
		"paused": true,
	})
	_expect("SHADOW worker starts for lane admission", bool(started.get("ok", false)))
	if not bool(started.get("ok", false)):
		_finish()
		return

	# Army lane opcodes admit. Row layout:
	#   [opcode, target_cell, target_cohort(army), target_country(signature),
	#    payload0, payload1]
	# 33 is the split: src army in target_cohort, dst army in payload1, heads in
	# payload0 — the case this test was extended for (batch 2 §1.1).
	var src_army := 4294967296 + 3 # gen=1 slot=3 (an army handle, never a slot id)
	var dst_army := 4294967296 + 4 # gen=1 slot=4
	var lane_rows := [
		[30, 7, src_army, 11, 4, 0],   # embark: cell + signature + heads
		[31, 7, src_army, 11, 4, 0],   # disembark: cell + signature + heads
		[32, -1, src_army, 0, 0, dst_army], # merge: src -> dst, no cell
		[33, -1, src_army, 0, 4, dst_army], # split: heads -> dst, no cell
	]
	var ids := PackedInt64Array()
	var ops := PackedInt32Array()
	var sessions := PackedInt64Array()
	var cells := PackedInt32Array()
	var cohorts := PackedInt64Array()
	var countries := PackedInt64Array()
	var payload0s := PackedInt64Array()
	var payload1s := PackedInt64Array()
	for row in lane_rows:
		ids.append(9300 + int(row[0]))
		ops.append(int(row[0]))
		sessions.append(0)
		cells.append(int(row[1]))
		cohorts.append(int(row[2]))
		countries.append(int(row[3]))
		payload0s.append(int(row[4]))
		payload1s.append(int(row[5]))
	var batch := {
		"request_ids": ids,
		"opcodes": ops,
		"session_epochs": sessions,
		"target_cells": cells,
		"target_cohorts": cohorts,
		"target_countries": countries,
		"payload0s": payload0s,
		"payload1s": payload1s,
	}
	var submitted: Dictionary = ext.submit_economy_pod_commands(batch)
	_expect("lane opcode batch submits", bool(submitted.get("ok", false)))
	var polled: Dictionary = ext.poll_economy_pod_receipts(64)
	_expect("lane opcode receipts poll", bool(polled.get("ok", false)))
	var accepted := {}
	var rejected := {}
	for row in polled.get("receipts", []):
		var op := int(row.get("opcode", 0))
		if op < 30 or op > 33:
			continue
		if int(row.get("code", 0)) == RECEIPT_PARAMS["Accepted"]:
			accepted[op] = int(accepted.get(op, 0)) + 1
		elif int(row.get("code", 0)) == RECEIPT_PARAMS["RejectedAtAdmission"]:
			rejected[op] = int(rejected.get(op, 0)) + 1
	_expect("30/31/32/33 admit (4 Accepted receipts, got %d)" % accepted.size(),
		accepted.size() == 4)
	_expect("33 ARMY_SPLIT_LANES admits", int(accepted.get(33, 0)) == 1)
	_expect("30/31/32/33 are not rejected at admission", rejected.is_empty())

	# 40 is a garrison payroll order, invalid without a holder, payer and amount.
	# 41 is internal, not a player-submittable personnel receipt.
	var reject_ids := PackedInt64Array([9400, 9401, 9402])
	var reject_ops := PackedInt32Array([29, 40, 41])
	var reject_batch := {
		"request_ids": reject_ids,
		"opcodes": reject_ops,
		"session_epochs": PackedInt64Array([0, 0, 0]),
	}
	_expect("29/40/41 submit returns ok (admission receipt)",
		bool(ext.submit_economy_pod_commands(reject_batch).get("ok", false)))
	var reject_poll: Dictionary = ext.poll_economy_pod_receipts(16)
	var saw_29 := false
	var saw_40 := false
	var saw_41 := false
	for row in reject_poll.get("receipts", []):
		if int(row.get("code", 0)) != RECEIPT_PARAMS["RejectedAtAdmission"]:
			continue
		if int(row.get("opcode", 0)) == 29:
			saw_29 = true
		elif int(row.get("opcode", 0)) == 40:
			saw_40 = true
		elif int(row.get("opcode", 0)) == 41:
			saw_41 = true
	_expect("opcode 29 still RejectedAtAdmission", saw_29)
	_expect("opcode 40 still RejectedAtAdmission", saw_40)

	_expect("internal personnel receipt rejected", saw_41)

	var casualty_batch := {
		"request_ids": PackedInt64Array([9501, 9502, 9503, 9504]),
		"opcodes": PackedInt32Array([31, 31, 31, 31]),
		"session_epochs": PackedInt64Array([0, 0, 0, 0]),
		"target_cells": PackedInt32Array([7, 7, 7, 7]),
		"target_cohorts": PackedInt64Array([src_army, src_army, src_army, src_army]),
		"target_countries": PackedInt64Array([-1, 11, -1, -1]),
		"payload0s": PackedInt64Array([2, 2, 2, 2]),
		"payload1s": PackedInt64Array([1, 1, 2, 1]),
		"payload2s": PackedInt64Array([41, 41, 41, 0]),
	}
	_expect("lane loss batch submits", ext.submit_economy_pod_commands(casualty_batch).get("ok", false))
	var decisions := {}
	for row in ext.poll_economy_pod_receipts(16).get("receipts", []):
		if row.opcode == 31:
			decisions[row.request_id] = row.code
	_expect("lane death must not name local soldiers, use an unknown mode or omit its receipt",
		decisions == {9501: 1, 9502: 4, 9503: 4, 9504: 4})

	ext.request_runtime_stop()
	_finish()


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if condition:
		print("ok   ", label)
	else:
		_fail(label)


func _fail(label: String) -> void:
	_failures += 1
	printerr("FAIL ", label)


func _finish() -> void:
	print("army personnel lane admission: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
