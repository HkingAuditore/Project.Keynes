extends SceneTree

## Sticky ownership & free range-based cell assignment for administrative districts:
## 1. Adding a new district seat absorbs uncovered cells in reach without stealing existing districts
## 2. Manual boundary adjustment is free (0 cost) and allows any own land cell within the target
##    seat's governance reach (no land-adjacency requirement, supports unlocked water crossings)
## 3. Releasing a non-seat member turns it into an independent uncovered cell (-1) that stays -1
## 4. Moving a district seat preserves existing members (including old seat), pruning only cells
##    outside the new seat's governance reach or disconnected
## 5. Seats are protected; preview is read-only and uses the same rules; save/restore preserves state

const CountryFacadeScript = preload("res://scripts/country/country_facade.gd")
const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")

const MONEY_SCALE := 10000

var _checks := 0
var _failures := 0
var _catalog: Dictionary = {}
var _kingdom_idx := -1
var _coastal_idx := -1


func _init() -> void:
	_run()
	print("country district assignment: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _run() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		print("[SKIP] DCWorldExt unavailable")
		return
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	_catalog = compiled.duplicate(true)
	_catalog.erase("ok")
	var tech_ids: PackedStringArray = _catalog.get("technology_ids", PackedStringArray())
	_kingdom_idx = tech_ids.find("tech.kingdom_administration")
	_coastal_idx = tech_ids.find("tech.military.coastal_transport")
	_expect("kingdom & coastal tech ids resolve", _kingdom_idx >= 0 and _coastal_idx >= 0)
	if _kingdom_idx < 0:
		return

	_case_new_seat_and_free_assign_release()
	_case_refusals()
	_case_seat_move_preserves_and_prunes()
	_case_cross_water_assign_persists()
	_case_lost_cell_voids_membership()
	_case_new_claim_absorbs_into_nearest()
	_case_preview()
	_case_save_roundtrip()


## Line of ten cells 0-1-2-3-4-5-6-7-8-9. Alpha owns 0..7 and 9, Beta owns 8.
## PLAIN + shrubs costs 16 per step, radius 50 reaches three steps.
## Capital starts on cell 0 (claims 0..3). East seat added on cell 4 (claims 4..7, does not steal 3).
func _world(cash: int = 0) -> Dictionary:
	var n := 10
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(n)
	var profile := {"country_runtime_mode": "ACTIVE", "starting_technology_ids": PackedStringArray()}
	if not bool(ext.configure_country(_catalog, profile, n, 43).get("ok", false)):
		_expect("configure country", false)
		return {}
	var water := PackedByteArray()
	water.resize(n)
	var packet := {
		"country_ids": PackedStringArray(["country.alpha", "country.beta"]),
		"country_names": PackedStringArray(["Alpha", "Beta"]),
		"country_cash": PackedInt64Array([cash, 0]),
		"territory_offsets": PackedInt32Array([0, 9, 10]),
		"territory_cells": PackedInt32Array([0, 1, 2, 3, 4, 5, 6, 7, 9, 8]),
		"capital_cells": PackedInt32Array([0, 8]),
		"technology_offsets": PackedInt32Array([0, 1, 1]),
		"technology_indices": PackedInt32Array([_kingdom_idx]),
	}
	if not bool(ext.bootstrap_country(packet, water).get("ok", false)):
		_expect("bootstrap country", false)
		return {}
	var landforms := PackedByteArray()
	landforms.resize(n)
	landforms.fill(4)
	var vegs := PackedByteArray()
	vegs.resize(n)
	vegs.fill(6)
	var zeros := PackedByteArray()
	zeros.resize(n)
	if not bool(ext.capture_country_district_topology(_line_neighbors(n), landforms, vegs, zeros, zeros).get("ok", false)):
		_expect("capture district topology", false)
		return {}
	var alpha := int(ext.get_country_cell_summary(0).get("country_handle", 0))
	var beta := int(ext.get_country_cell_summary(8).get("country_handle", 0))
	var cap_did := int(ext.get_country_cell_district_info(0).get("district_id", -1))
	var queued: bool = bool(ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT,
		"day": 1, "sequence": 1, "handle": alpha, "cell": 4, "name": "East",
	}])).get("ok", false))
	var added: bool = queued and bool(ext.run_country_slice({"day_index": 1}).get("ok", false))
	_expect("east district created", added)
	var east_did := int(ext.get_country_cell_district_info(4).get("district_id", -1))
	return {"ext": ext, "alpha": alpha, "beta": beta, "cap_did": cap_did, "east_did": east_did}


func _assign(w: Dictionary, day: int, cell: int, did: int, sequence: int = 1) -> Dictionary:
	return {
		"opcode": CountryFacadeScript.Opcode.ASSIGN_CELL_TO_DISTRICT,
		"day": day, "sequence": sequence, "handle": int(w.alpha), "cell": cell, "aux": did,
	}


func _release(w: Dictionary, day: int, cell: int, sequence: int = 1) -> Dictionary:
	return {
		"opcode": CountryFacadeScript.Opcode.CLEAR_CELL_DISTRICT_ASSIGNMENT,
		"day": day, "sequence": sequence, "handle": int(w.alpha), "cell": cell,
	}


func _run_day(w: Dictionary, day: int, rows: Array) -> Dictionary:
	var ext: Object = w.ext
	if not rows.is_empty():
		var submitted: Dictionary = ext.submit_country_commands(_commands(rows))
		if not bool(submitted.get("ok", false)):
			return {"ok": false, "fatal_reason": String(submitted.get("code", "submit_failed"))}
	return ext.run_country_slice({"day_index": day})


func _cash(w: Dictionary) -> int:
	return int(w.ext.get_country_treasury_snapshot(int(w.alpha)).get("cash", -1))


func _did(w: Dictionary, cell: int) -> int:
	return int(w.ext.get_country_cell_district_info(cell).get("district_id", -1))


func _locked(w: Dictionary, did: int) -> PackedInt32Array:
	var snap: Dictionary = w.ext.get_country_districts_snapshot(int(w.alpha))
	for entry in snap.get("districts", []):
		if int(entry.get("district_id", 0)) == did:
			return entry.get("locked_cells", PackedInt32Array())
	return PackedInt32Array()


func _case_new_seat_and_free_assign_release() -> void:
	# Works even with zero treasury cash (free boundary adjustment).
	var w := _world(0)
	if w.is_empty():
		return
	var cap := int(w.cap_did)
	var east := int(w.east_did)
	# Rule 1: New east seat at cell 4 claims uncovered 4..7 and NEVER steals 1..3 from capital.
	_expect("cell 3 stays in capital after east seat creation", _did(w, 3) == cap)
	_expect("cell 2 stays in capital", _did(w, 2) == cap)
	_expect("cell 5 absorbed into east", _did(w, 5) == east)
	_expect("cell 7 absorbed into east", _did(w, 7) == east)

	# Rule 3: Free assignment within target seat's governance reach, even without adjacency!
	# Cell 1 is 3 steps (cost 48 <= 50) from east seat 4, not adjacent to east (cells 2,3 are capital).
	var hash_before := int(w.ext.get_country_state_hash())
	var res: Dictionary = _run_day(w, 2, [_assign(w, 2, 1, east)])
	_expect("free non-adjacent assignment within east reach commits", bool(res.get("ok", false)))
	_expect("cell 1 now belongs to east", _did(w, 1) == east)
	_expect("member cell 1 is listed in east snapshot", _locked(w, east).has(1))
	_expect("zero cash deducted on assign", _cash(w) == 0)
	_expect("state hash updates", int(w.ext.get_country_state_hash()) != hash_before)
	var overlay: Dictionary = w.ext.get_world_district_overlay_snapshot()
	_expect("overlay snapshot publishes member cells",
		(overlay.get("locked_cells", PackedInt32Array()) as PackedInt32Array).has(1))

	# Releasing cell 1 turns it into an independent cell (-1) for free, and later slices keep it -1.
	var released: Dictionary = _run_day(w, 3, [_release(w, 3, 1)])
	_expect("release commits for free", bool(released.get("ok", false)))
	_expect("released cell becomes independent (-1)", _did(w, 1) == -1)
	_expect("zero cash deducted on release", _cash(w) == 0)
	_expect("subsequent day keeps independent cell as -1",
		bool(_run_day(w, 4, []).get("ok", false)) and _did(w, 1) == -1)
	var overlay_after: Dictionary = w.ext.get_world_district_overlay_snapshot()
	_expect("overlay snapshot publishes manually independent cells",
		(overlay_after.get("manual_release_cells", PackedInt32Array()) as PackedInt32Array).has(1))
	var post_release_view: Dictionary = w.ext.preview_country_cell_assignment(
		int(w.alpha), east, PackedInt32Array(), PackedInt32Array())
	_expect("preview publishes persisted independent cells",
		(post_release_view.get("manual_release_cells", PackedInt32Array()) as PackedInt32Array).has(1))
	_expect("persisted independent cells are excluded from legal release candidates",
		not (post_release_view.get("legal_release_cells", PackedInt32Array()) as PackedInt32Array).has(1))


func _case_refusals() -> void:
	# Every refusal must reject the batch and leave cells and state hash untouched.
	var rows := [
		["beyond target seat range (even if in another district)", 5, "assignment_out_of_range", false],
		["district seat", 4, "assignment_center_protected", false],
		["behind foreign land", 9, "assignment_out_of_range", false],
		["foreign cell", 8, "assignment_cell_invalid", false],
		["unknown district", 3, "not_found", true],
	]
	for row in rows:
		var w := _world(0)
		if w.is_empty():
			return
		var cap := int(w.cap_did)
		var target := 999 if bool(row[3]) else cap
		var cell := int(row[1])
		var hash_before := int(w.ext.get_country_state_hash())
		var res: Dictionary = _run_day(w, 2, [_assign(w, 2, cell, target)])
		_expect("%s is refused" % String(row[0]), not bool(res.get("ok", true)))
		_expect("%s names the reason" % String(row[0]),
			String(res.get("fatal_reason", "")).find(String(row[2])) >= 0)
		_expect("%s leaves the world untouched" % String(row[0]),
			int(w.ext.get_country_state_hash()) == hash_before)
	# An unassigned own land cell can be explicitly marked independent once.
	# Repeating the request is a NOOP and leaves the state untouched.
	var w2 := _world(0)
	if not w2.is_empty():
		var hash_before_release := int(w2.ext.get_country_state_hash())
		var res2: Dictionary = _run_day(w2, 2, [_release(w2, 2, 9)])
		_expect("explicitly marking an independent cell commits", bool(res2.get("ok", false)))
		_expect("explicit independent cell stays independent", _did(w2, 9) == -1)
		_expect("explicit independent intent enters state hash",
			int(w2.ext.get_country_state_hash()) != hash_before_release)
		var hash_after_release := int(w2.ext.get_country_state_hash())
		var repeat: Dictionary = _run_day(w2, 3, [_release(w2, 3, 9)])
		_expect("repeating an independent intent is refused", not bool(repeat.get("ok", true)))
		_expect("repeat refusal names noop",
			String(repeat.get("fatal_reason", "")).find("assignment_noop") >= 0)
		_expect("repeat refusal leaves the world untouched",
			int(w2.ext.get_country_state_hash()) == hash_after_release)
	# Releasing a district seat is refused with CENTER_PROTECTED.
	var w_seat := _world(0)
	if not w_seat.is_empty():
		var res_seat: Dictionary = _run_day(w_seat, 2, [_release(w_seat, 2, 4)])
		_expect("release of a seat is refused", not bool(res_seat.get("ok", true)))
		_expect("seat release refusal names center_protected",
			String(res_seat.get("fatal_reason", "")).find("center_protected") >= 0)
	# Assigning a cell to the district it is already in.
	var w3 := _world(0)
	if not w3.is_empty():
		var res3: Dictionary = _run_day(w3, 2, [_assign(w3, 2, 1, int(w3.cap_did))])
		_expect("assigning to the current district is refused", not bool(res3.get("ok", true)))
	# Malformed command never reaches the queue.
	var w4 := _world(0)
	if not w4.is_empty():
		var bad: Dictionary = w4.ext.submit_country_commands(_commands([_assign(w4, 2, -1, int(w4.cap_did))]))
		_expect("negative cell is refused at admission", not bool(bad.get("ok", true)))
		var bad_district: Dictionary = w4.ext.submit_country_commands(_commands([_assign(w4, 2, 3, 0)]))
		_expect("district id 0 is refused at admission", not bool(bad_district.get("ok", true)))


func _case_seat_move_preserves_and_prunes() -> void:
	# Rule 4: Moving east seat from 4 -> 6 preserves reachable members (4,5,6,7)
	# including old seat 4, and prunes out-of-reach member 2 (dist 64 > 50 from cell 6) to -1.
	var w := _world(0)
	if w.is_empty():
		return
	var east := int(w.east_did)
	var assign_res: Dictionary = _run_day(w, 2, [_assign(w, 2, 2, east, 1), _assign(w, 2, 3, east, 2)])
	_expect("assign cells 2 and 3 to east commits", bool(assign_res.get("ok", false)))
	_expect("cells 2 and 3 belong to east", _did(w, 2) == east and _did(w, 3) == east)

	var moved: Dictionary = _run_day(w, 3, [{
		"opcode": CountryFacadeScript.Opcode.MOVE_ADMIN_DISTRICT,
		"day": 3, "sequence": 1, "handle": int(w.alpha), "aux": east, "cell": 6,
	}])
	_expect("seat move 4 -> 6 commits", bool(moved.get("ok", false)))
	_expect("old seat 4 stays in east", _did(w, 4) == east)
	_expect("reachable member 3 (cost 48 <= 50) stays in east", _did(w, 3) == east)
	_expect("reachable member 5 stays in east", _did(w, 5) == east)
	_expect("reachable member 7 stays in east", _did(w, 7) == east)
	_expect("out-of-reach member 2 (cost 64 > 50) pruned to independent (-1)", _did(w, 2) == -1)


func _case_cross_water_assign_persists() -> void:
	# Line: 0 (capital land) - 1 (shallow water) - 2 (island land) - 3 (island land)
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(4)
	var profile := {"country_runtime_mode": "ACTIVE", "starting_technology_ids": PackedStringArray()}
	ext.configure_country(_catalog, profile, 4, 77)
	var wmask := PackedByteArray([0, 1, 0, 0])
	ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.island"]),
		"country_names": PackedStringArray(["Island"]),
		"country_cash": PackedInt64Array([0]),
		"territory_offsets": PackedInt32Array([0, 3]),
		"territory_cells": PackedInt32Array([0, 2, 3]),
		"capital_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, 2]),
		"technology_indices": PackedInt32Array([_kingdom_idx, _coastal_idx]),
	}, wmask)
	var lf := PackedByteArray([4, 2, 4, 4])
	var veg := PackedByteArray([0, 0, 0, 0])
	var zeros := PackedByteArray([0, 0, 0, 0])
	ext.capture_country_district_topology(_line_neighbors(4), lf, veg, zeros, zeros)
	var handle := int(ext.get_country_cell_summary(0).get("country_handle", 0))
	var cap_did := int(ext.get_country_cell_district_info(0).get("district_id", -1))
	# Release island cell 3, then re-assign it across shallow sea: must persist across slices!
	var rel: Dictionary = ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.CLEAR_CELL_DISTRICT_ASSIGNMENT,
		"day": 1, "sequence": 1, "handle": handle, "cell": 3,
	}]))
	_expect("cross-water release commits",
		bool(rel.get("ok", false)) and bool(ext.run_country_slice({"day_index": 1}).get("ok", false)))
	_expect("island cell 3 became independent", int(ext.get_country_cell_district_info(3).get("district_id", -1)) == -1)
	var asgn: Dictionary = ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.ASSIGN_CELL_TO_DISTRICT,
		"day": 2, "sequence": 1, "handle": handle, "cell": 3, "aux": cap_did,
	}]))
	_expect("cross-water re-assign commits",
		bool(asgn.get("ok", false)) and bool(ext.run_country_slice({"day_index": 2}).get("ok", false)))
	_expect("island cell 3 stays assigned across shallow sea",
		int(ext.get_country_cell_district_info(3).get("district_id", -1)) == cap_did)


func _case_lost_cell_voids_membership() -> void:
	var w := _world(0)
	if w.is_empty():
		return
	var cap := int(w.cap_did)
	_expect("cell 3 starts in capital", _did(w, 3) == cap)
	var lost: Dictionary = _run_day(w, 2, [{
		"opcode": CountryFacadeScript.Opcode.TRANSFER_TERRITORY,
		"day": 2, "sequence": 1, "handle": int(w.beta), "cell": 3,
	}])
	_expect("territory transfer commits", bool(lost.get("ok", false)))
	_expect("lost cell removed from capital members", not _locked(w, cap).has(3))


func _case_new_claim_absorbs_into_nearest() -> void:
	# Alpha owns 0,1,2 and 4..9; cells 3 and 9 start without a district.
	# Seats 0 and 4 can both reach newly claimed cell 3, but seat 4 is closer.
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(10)
	var profile := {"country_runtime_mode": "ACTIVE", "starting_technology_ids": PackedStringArray()}
	_expect("claim-test country configures",
		bool(ext.configure_country(_catalog, profile, 10, 79).get("ok", false)))
	var water := PackedByteArray()
	water.resize(10)
	_expect("claim-test country bootstraps", bool(ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.claim_test"]),
		"country_names": PackedStringArray(["ClaimTest"]),
		"country_cash": PackedInt64Array([0]),
		"territory_offsets": PackedInt32Array([0, 9]),
		"territory_cells": PackedInt32Array([0, 1, 2, 4, 5, 6, 7, 8, 9]),
		"capital_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, 1]),
		"technology_indices": PackedInt32Array([_kingdom_idx]),
	}, water).get("ok", false)))
	var landforms := PackedByteArray()
	landforms.resize(10)
	landforms.fill(4)
	var vegs := PackedByteArray()
	vegs.resize(10)
	vegs.fill(6)
	var zeros := PackedByteArray()
	zeros.resize(10)
	_expect("claim-test district topology captures", bool(ext.capture_country_district_topology(
		_line_neighbors(10), landforms, vegs, zeros, zeros).get("ok", false)))
	var alpha := int(ext.get_country_cell_summary(0).get("country_handle", 0))
	var cap_did := int(ext.get_country_cell_district_info(0).get("district_id", -1))
	var w := {"ext": ext, "alpha": alpha, "cap_did": cap_did, "east_did": -1}
	_expect("claim-test east seat is added", bool(_run_day(w, 1, [{
		"opcode": CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT,
		"day": 1, "sequence": 1, "handle": alpha, "cell": 4,
	}]).get("ok", false)))
	var east_did := int(ext.get_country_cell_district_info(4).get("district_id", -1))
	w["east_did"] = east_did
	_expect("claim-test has two distinct districts", cap_did > 0 and east_did > 0 and east_did != cap_did)

	var claimed: Dictionary = _run_day(w, 2, [{
		"opcode": CountryFacadeScript.Opcode.CLAIM_UNOWNED_TERRITORY,
		"day": 2, "sequence": 1, "handle": alpha, "cell": 3,
	}])
	_expect("new territory claim commits", bool(claimed.get("ok", false)))
	_expect("newly claimed cell joins the nearer eligible district",
		int(ext.get_country_cell_district_info(3).get("district_id", -1)) == east_did and east_did != cap_did)
	_expect("unrelated independent cell remains independent",
		int(ext.get_country_cell_district_info(9).get("district_id", -1)) == -1)


func _case_preview() -> void:
	var w := _world(0)
	if w.is_empty():
		return
	var cap := int(w.cap_did)
	var east := int(w.east_did)
	var ext: Object = w.ext
	var hash_before := int(ext.get_country_state_hash())
	var view: Dictionary = ext.preview_country_cell_assignment(int(w.alpha), east, PackedInt32Array(), PackedInt32Array())
	_expect("preview ok", bool(view.get("ok", false)))
	var governed: PackedInt32Array = view.get("governed_cells", PackedInt32Array())
	# East seat at 4 reaches 1..7 (cost <= 48 <= 50), not 0 (cost 64) or 9 (behind Beta).
	_expect("governed cells reflect target east seat reach (1..7)",
		governed.has(1) and governed.has(7) and not governed.has(0) and not governed.has(9))
	var frontier: PackedInt32Array = view.get("legal_frontier", PackedInt32Array())
	_expect("non-adjacent cell 1 in east reach is a legal pick", frontier.has(1))
	_expect("cell 3 in east reach is a legal pick", frontier.has(3))
	_expect("seats are never offered", not frontier.has(4) and not frontier.has(0))
	var legal_release: PackedInt32Array = view.get("legal_release_cells", PackedInt32Array())
	_expect("legal release candidates include unassigned or assigned own non-seat land",
		legal_release.has(1) and legal_release.has(7) and legal_release.has(9))
	_expect("legal release candidates exclude seats and foreign land",
		not legal_release.has(0) and not legal_release.has(4) and not legal_release.has(8))
	_expect("preview starts without persisted independent cells",
		(view.get("manual_release_cells", PackedInt32Array()) as PackedInt32Array).is_empty())
	var pending := PackedInt32Array([1, 0, 9, 8])
	var plan: Dictionary = ext.preview_country_cell_assignment(int(w.alpha), east, pending, PackedInt32Array())
	_expect("preview accepts cell 1 within east reach",
		(plan.get("accepted_assign_cells", PackedInt32Array()) as PackedInt32Array).has(1))
	var reasons := {}
	for row in plan.get("rejected", []):
		reasons[int(row.get("cell", -1))] = String(row.get("reason", ""))
	_expect("preview refuses capital seat 0", String(reasons.get(0, "")).find("center_protected") >= 0)
	_expect("preview rejects out-of-range cell 9", String(reasons.get(9, "")).find("out_of_range") >= 0)
	_expect("preview rejects foreign land 8", String(reasons.get(8, "")).find("cell_invalid") >= 0)
	_expect("preview reports zero cost and affordable even with zero cash",
		int(plan.get("total_cost", -1)) == 0 and bool(plan.get("affordable", false)))
	_expect("preview never changes state", int(ext.get_country_state_hash()) == hash_before)
	var release_plan: Dictionary = ext.preview_country_cell_assignment(
		int(w.alpha), east, PackedInt32Array(), PackedInt32Array([9, 9]))
	_expect("preview accepts marking an unassigned own cell independent",
		(release_plan.get("accepted_release_cells", PackedInt32Array()) as PackedInt32Array) == PackedInt32Array([9]))
	_expect("preview publishes the proposed independent cell",
		(release_plan.get("manual_release_cells", PackedInt32Array()) as PackedInt32Array).has(9))
	_expect("newly independent cells leave the legal release candidate set",
		not (release_plan.get("legal_release_cells", PackedInt32Array()) as PackedInt32Array).has(9))
	var release_reasons := {}
	for row in release_plan.get("rejected", []):
		release_reasons[int(row.get("cell", -1))] = String(row.get("reason", ""))
	_expect("preview refuses a repeated independent intent",
		String(release_reasons.get(9, "")).find("assignment_noop") >= 0)
	_expect("release preview never changes state", int(ext.get_country_state_hash()) == hash_before)
	# Also verify capital preview refuses east cell 5 (out of capital reach).
	var cap_plan: Dictionary = ext.preview_country_cell_assignment(int(w.alpha), cap, PackedInt32Array([5]), PackedInt32Array())
	var cap_reasons := {}
	for row in cap_plan.get("rejected", []):
		cap_reasons[int(row.get("cell", -1))] = String(row.get("reason", ""))
	_expect("capital preview rejects east cell 5 as out_of_range",
		String(cap_reasons.get(5, "")).find("out_of_range") >= 0)


func _case_save_roundtrip() -> void:
	var w := _world(0)
	if w.is_empty():
		return
	var east := int(w.east_did)
	var ext: Object = w.ext
	_expect("assign cell 1 to east and release cell 7",
		bool(_run_day(w, 2, [_assign(w, 2, 1, east, 1), _release(w, 2, 7, 2)]).get("ok", false)))
	var bytes := _save_country(ext)
	_expect("save bytes non-empty", not bytes.is_empty())
	var restored: Object = ClassDB.instantiate("DCWorldExt")
	restored.create_entities(10)
	var profile := {"country_runtime_mode": "ACTIVE", "starting_technology_ids": PackedStringArray()}
	restored.configure_country(_catalog, profile, 10, 43)
	var zeros := PackedByteArray()
	zeros.resize(10)
	var landforms := PackedByteArray()
	landforms.resize(10)
	landforms.fill(4)
	var vegs := PackedByteArray()
	vegs.resize(10)
	vegs.fill(6)
	restored.capture_country_district_topology(_line_neighbors(10), landforms, vegs, zeros, zeros)
	_expect("restore succeeds", _restore_country(restored, bytes))
	_expect("restored assignment is in force", int(restored.get_country_cell_district_info(1).get("district_id", -1)) == east)
	_expect("restored independent cell stays -1", int(restored.get_country_cell_district_info(7).get("district_id", -1)) == -1)
	_expect("restored state hash matches", int(restored.get_country_state_hash()) == int(ext.get_country_state_hash()))
	# A corrupted lock section must be refused as a whole.
	var corrupt := bytes.duplicate()
	var broken: Object = ClassDB.instantiate("DCWorldExt")
	broken.create_entities(10)
	broken.configure_country(_catalog, profile, 10, 43)
	broken.capture_country_district_topology(_line_neighbors(10), landforms, vegs, zeros, zeros)
	corrupt.resize(corrupt.size() - 8)
	_expect("a truncated save is refused", not _restore_country(broken, corrupt))


func _line_neighbors(n: int) -> PackedInt32Array:
	var arr := PackedInt32Array()
	arr.resize(n * 6)
	for i in range(n * 6):
		arr[i] = -1
	for i in range(n):
		if i + 1 < n:
			arr[i * 6 + 0] = i + 1
		if i - 1 >= 0:
			arr[i * 6 + 3] = i - 1
	return arr


func _commands(rows: Array) -> Dictionary:
	var out := {
		"opcodes": PackedInt32Array(),
		"effective_days": PackedInt64Array(),
		"sequences": PackedInt64Array(),
		"target_handles": PackedInt64Array(),
		"cell_indices": PackedInt32Array(),
		"aux_i32": PackedInt32Array(),
		"domain_i32": PackedInt32Array(),
		"position_i32": PackedInt32Array(),
		"weight0_bp": PackedInt32Array(),
		"weight1_bp": PackedInt32Array(),
		"weight2_bp": PackedInt32Array(),
		"weight3_bp": PackedInt32Array(),
		"value_i64": PackedInt64Array(),
		"tax_kinds": PackedInt32Array(),
		"tax_item_indices": PackedInt32Array(),
		"tax_rate_basis_points": PackedInt32Array(),
		"tax_assessment_modes": PackedInt32Array(),
		"tax_rate_percent": PackedInt32Array(),
		"stable_ids": PackedStringArray(),
		"display_names": PackedStringArray(),
	}
	for r in rows:
		var d: Dictionary = r
		out.opcodes.append(int(d.get("opcode", 0)))
		out.effective_days.append(int(d.get("day", 0)))
		out.sequences.append(int(d.get("sequence", 0)))
		out.target_handles.append(int(d.get("handle", 0)))
		out.cell_indices.append(int(d.get("cell", -1)))
		out.aux_i32.append(int(d.get("aux", -1)))
		out.domain_i32.append(int(d.get("domain", -1)))
		out.position_i32.append(int(d.get("position", -1)))
		out.weight0_bp.append(2500)
		out.weight1_bp.append(2500)
		out.weight2_bp.append(2500)
		out.weight3_bp.append(2500)
		out.value_i64.append(int(d.get("value", 0)))
		out.tax_kinds.append(int(d.get("tax_kind", -1)))
		out.tax_item_indices.append(int(d.get("tax_item", -1)))
		out.tax_rate_basis_points.append(int(d.get("tax_rate", 0)))
		out.tax_assessment_modes.append(int(d.get("tax_mode", 0)))
		out.tax_rate_percent.append(0)
		out.stable_ids.append(String(d.get("stable_id", "")))
		out.display_names.append(String(d.get("name", "")))
	return out


func _save_country(ext: Object) -> PackedByteArray:
	if not bool(ext.begin_country_save(65536).get("ok", false)):
		return PackedByteArray()
	var out := PackedByteArray()
	while true:
		var chunk: PackedByteArray = ext.read_country_save_chunk(65536)
		if chunk.is_empty():
			break
		out.append_array(chunk)
	ext.end_country_save()
	return out


func _restore_country(ext: Object, bytes: PackedByteArray) -> bool:
	if not bool(ext.begin_country_restore().get("ok", false)):
		return false
	if not bool(ext.feed_country_restore_chunk(bytes).get("ok", false)):
		return false
	return bool(ext.end_country_restore().get("ok", false))


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("[FAIL] %s" % label)
