extends SceneTree

## Manual cell assignment ("locked cells") for administrative districts, PKCN v18:
## - assigning one cell costs one boundary change (administrative spending, no transfer)
## - forced adjacency and governance range are enforced by the backend
## - the seat of a district can never be taken away
## - a seat move voids the locks of that district, a lost cell voids its lock
## - releasing a middle cell releases locks that only hung on it (free of charge)
## - preview is read only and judges with the same rules as the commands
## - save / restore round trip keeps locks, cash and the state hash

const CountryFacadeScript = preload("res://scripts/country/country_facade.gd")
const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")

const MONEY_SCALE := 10000
const CHANGE_COST := 10000 * MONEY_SCALE

var _checks := 0
var _failures := 0
var _catalog: Dictionary = {}
var _kingdom_idx := -1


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
	_expect("kingdom tech id resolves", _kingdom_idx >= 0)
	if _kingdom_idx < 0:
		return

	_case_assign_and_cost()
	_case_refusals()
	_case_seat_move_voids_locks()
	_case_cascade_release()
	_case_lost_cell_voids_lock()
	_case_preview()
	_case_save_roundtrip()
	_case_unaffordable()


## Line of ten cells 0-1-2-3-4-5-6-7-8-9. Alpha owns 0..7 and 9, Beta owns 8.
## PLAIN + shrubs costs 16 per step, radius 50 reaches three steps. Alpha's capital
## district sits on cell 0, a second district ("east") on cell 4 once created.
func _world(cash: int) -> Dictionary:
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


func _case_assign_and_cost() -> void:
	var w := _world(5 * CHANGE_COST)
	if w.is_empty():
		return
	var cap := int(w.cap_did)
	var east := int(w.east_did)
	_expect("cell 3 starts in east", _did(w, 3) == east)
	_expect("cell 2 starts in capital district", _did(w, 2) == cap)
	var hash_before := int(w.ext.get_country_state_hash())
	var cash_before := _cash(w)
	var res: Dictionary = _run_day(w, 2, [_assign(w, 2, 3, cap)])
	_expect("assign cell 3 to capital district commits", bool(res.get("ok", false)))
	_expect("cell 3 now belongs to capital district", _did(w, 3) == cap)
	_expect("locked cell is listed by the snapshot", _locked(w, cap).has(3))
	_expect("one boundary change is charged", _cash(w) == cash_before - CHANGE_COST)
	_expect("state hash covers the lock", int(w.ext.get_country_state_hash()) != hash_before)
	_expect("neighbour cell 4 (seat) untouched", _did(w, 4) == int(w.east_did))
	var overlay: Dictionary = w.ext.get_world_district_overlay_snapshot()
	_expect("overlay snapshot publishes locked cells",
		(overlay.get("locked_cells", PackedInt32Array()) as PackedInt32Array).has(3))
	# Releasing the lock gives the cell back to the nearest district, for a fee.
	var released: Dictionary = _run_day(w, 3, [_release(w, 3, 3)])
	_expect("release commits", bool(released.get("ok", false)))
	_expect("released cell returns to its natural district", _did(w, 3) == east)
	_expect("lock list is empty again", _locked(w, cap).is_empty())
	_expect("release is charged as well", _cash(w) == cash_before - 2 * CHANGE_COST)


func _case_refusals() -> void:
	# Every refusal must reject the batch and leave cells, locks and cash untouched.
	var rows := [
		["not adjacent", 5, "assignment_not_adjacent", false],
		["district seat", 4, "assignment_center_protected", false],
		["outside governance range", 9, "assignment_out_of_range", false],
		["foreign cell", 8, "assignment_cell_invalid", false],
		["unknown district", 3, "not_found", true],
	]
	for row in rows:
		var w := _world(5 * CHANGE_COST)
		if w.is_empty():
			return
		var cap := int(w.cap_did)
		var target := 999 if bool(row[3]) else cap
		# Cell 4 is the east seat: it is refused for the capital district.
		var cell := int(row[1])
		var cash_before := _cash(w)
		var hash_before := int(w.ext.get_country_state_hash())
		var res: Dictionary = _run_day(w, 2, [_assign(w, 2, cell, target)])
		_expect("%s is refused" % String(row[0]), not bool(res.get("ok", true)))
		_expect("%s names the reason" % String(row[0]),
			String(res.get("fatal_reason", "")).find(String(row[2])) >= 0)
		_expect("%s leaves the world untouched" % String(row[0]),
			_cash(w) == cash_before and int(w.ext.get_country_state_hash()) == hash_before)
	# Releasing a cell that is not locked.
	var w2 := _world(5 * CHANGE_COST)
	if not w2.is_empty():
		var res2: Dictionary = _run_day(w2, 2, [_release(w2, 2, 1)])
		_expect("release of an unlocked cell is refused", not bool(res2.get("ok", true)))
		_expect("release refusal names the reason",
			String(res2.get("fatal_reason", "")).find("assignment_noop") >= 0)
	# Assigning a cell to the district it is already in.
	var w3 := _world(5 * CHANGE_COST)
	if not w3.is_empty():
		var res3: Dictionary = _run_day(w3, 2, [_assign(w3, 2, 1, int(w3.cap_did))])
		_expect("assigning to the current district is refused", not bool(res3.get("ok", true)))
	# A malformed command never reaches the queue.
	var w4 := _world(5 * CHANGE_COST)
	if not w4.is_empty():
		var bad: Dictionary = w4.ext.submit_country_commands(_commands([_assign(w4, 2, -1, int(w4.cap_did))]))
		_expect("negative cell is refused at admission", not bool(bad.get("ok", true)))
		var bad_district: Dictionary = w4.ext.submit_country_commands(_commands([_assign(w4, 2, 3, 0)]))
		_expect("district id 0 is refused at admission", not bool(bad_district.get("ok", true)))
	# The treasury has to cover the fee.
	var poor := _world(CHANGE_COST - 1)
	if not poor.is_empty():
		var res5: Dictionary = _run_day(poor, 2, [_assign(poor, 2, 3, int(poor.cap_did))])
		_expect("an unaffordable change is refused", not bool(res5.get("ok", true)))
		_expect("the refusal names the treasury",
			String(res5.get("fatal_reason", "")).find("cash_insufficient") >= 0)
		_expect("nothing was charged", _cash(poor) == CHANGE_COST - 1)


func _case_seat_move_voids_locks() -> void:
	var w := _world(5 * CHANGE_COST)
	if w.is_empty():
		return
	var cap := int(w.cap_did)
	var east := int(w.east_did)
	# Cell 2 is next to cell 3 (east): lock it to east.
	var res: Dictionary = _run_day(w, 2, [_assign(w, 2, 2, east)])
	_expect("assign cell 2 to east commits", bool(res.get("ok", false)))
	_expect("cell 2 belongs to east", _did(w, 2) == east)
	var moved: Dictionary = _run_day(w, 3, [{
		"opcode": CountryFacadeScript.Opcode.MOVE_ADMIN_DISTRICT,
		"day": 3, "sequence": 1, "handle": int(w.alpha), "aux": east, "cell": 6,
	}])
	_expect("seat move commits", bool(moved.get("ok", false)))
	_expect("moving the seat voids the locks of that district", _locked(w, east).is_empty())
	_expect("cell 2 falls back to the capital district", _did(w, 2) == cap)


func _case_cascade_release() -> void:
	var w := _world(8 * CHANGE_COST)
	if w.is_empty():
		return
	var cap := int(w.cap_did)
	var east := int(w.east_did)
	var chain: Dictionary = _run_day(w, 2, [_assign(w, 2, 2, east, 1), _assign(w, 2, 1, east, 2)])
	_expect("a chain of two locks commits", bool(chain.get("ok", false)))
	_expect("both chained cells belong to east", _did(w, 2) == east and _did(w, 1) == east)
	var cash_before := _cash(w)
	var cut: Dictionary = _run_day(w, 3, [_release(w, 3, 2)])
	_expect("releasing the middle cell commits", bool(cut.get("ok", false)))
	_expect("the dependent lock fell away with it", _locked(w, east).is_empty())
	_expect("both cells are back in the capital district", _did(w, 2) == cap and _did(w, 1) == cap)
	_expect("only the explicit release is charged", _cash(w) == cash_before - CHANGE_COST)


func _case_lost_cell_voids_lock() -> void:
	var w := _world(5 * CHANGE_COST)
	if w.is_empty():
		return
	var cap := int(w.cap_did)
	_expect("lock cell 3", bool(_run_day(w, 2, [_assign(w, 2, 3, cap)]).get("ok", false)))
	var lost: Dictionary = _run_day(w, 3, [{
		"opcode": CountryFacadeScript.Opcode.TRANSFER_TERRITORY,
		"day": 3, "sequence": 1, "handle": int(w.beta), "cell": 3,
	}])
	_expect("territory transfer commits", bool(lost.get("ok", false)))
	_expect("the lock of a lost cell is gone", _locked(w, cap).is_empty())


func _case_preview() -> void:
	var w := _world(5 * CHANGE_COST)
	if w.is_empty():
		return
	var cap := int(w.cap_did)
	var ext: Object = w.ext
	var hash_before := int(ext.get_country_state_hash())
	var view: Dictionary = ext.preview_country_cell_assignment(int(w.alpha), cap, PackedInt32Array(), PackedInt32Array())
	_expect("preview ok", bool(view.get("ok", false)))
	var governed: PackedInt32Array = view.get("governed_cells", PackedInt32Array())
	_expect("governed cells cover the reachable land", governed.has(0) and governed.has(7))
	_expect("cells beyond the foreign land are not governed", not governed.has(9))
	var frontier: PackedInt32Array = view.get("legal_frontier", PackedInt32Array())
	_expect("cell 3 is a legal pick next to the capital district", frontier.has(3))
	_expect("cell 5 is not adjacent yet", not frontier.has(5))
	_expect("seats are never offered", not frontier.has(4) and not frontier.has(0))
	var pending := PackedInt32Array([3, 5, 9, 8])
	var plan: Dictionary = ext.preview_country_cell_assignment(int(w.alpha), cap, pending, PackedInt32Array())
	_expect("preview accepts the legal pick", (plan.get("accepted_assign_cells", PackedInt32Array()) as PackedInt32Array).has(3))
	var reasons := {}
	for row in plan.get("rejected", []):
		reasons[int(row.get("cell", -1))] = String(row.get("reason", ""))
	_expect("preview rejects the cell that is still not adjacent",
		String(reasons.get(9, "")).find("out_of_range") >= 0)
	_expect("preview rejects foreign land", String(reasons.get(8, "")).find("cell_invalid") >= 0)
	_expect("preview charges only accepted picks",
		int(plan.get("total_cost", -1)) == CHANGE_COST * (plan.get("accepted_assign_cells", PackedInt32Array()) as PackedInt32Array).size())
	_expect("preview reports affordability", bool(plan.get("affordable", false)))
	var chain: Dictionary = ext.preview_country_cell_assignment(int(w.alpha), cap, PackedInt32Array([3, 4, 5]), PackedInt32Array())
	var chain_rejected := {}
	for row in chain.get("rejected", []):
		chain_rejected[int(row.get("cell", -1))] = String(row.get("reason", ""))
	_expect("click order matters: a pick next to an earlier pick is legal",
		(chain.get("accepted_assign_cells", PackedInt32Array()) as PackedInt32Array).has(3))
	_expect("preview refuses the seat in a chain", String(chain_rejected.get(4, "")).find("center_protected") >= 0)
	_expect("preview never changes state", int(ext.get_country_state_hash()) == hash_before)


func _case_save_roundtrip() -> void:
	var w := _world(5 * CHANGE_COST)
	if w.is_empty():
		return
	var cap := int(w.cap_did)
	var ext: Object = w.ext
	_expect("lock cell 3", bool(_run_day(w, 2, [_assign(w, 2, 3, cap)]).get("ok", false)))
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
	_expect("restored lock is in force", int(restored.get_country_cell_district_info(3).get("district_id", -1)) == cap)
	_expect("restored state hash matches", int(restored.get_country_state_hash()) == int(ext.get_country_state_hash()))
	var cash_restored := int(restored.get_country_treasury_snapshot(int(w.alpha)).get("cash", -1))
	_expect("restored cash matches", cash_restored == _cash(w))
	# A corrupted lock section must be refused as a whole.
	var corrupt := bytes.duplicate()
	var broken: Object = ClassDB.instantiate("DCWorldExt")
	broken.create_entities(10)
	broken.configure_country(_catalog, profile, 10, 43)
	broken.capture_country_district_topology(_line_neighbors(10), landforms, vegs, zeros, zeros)
	corrupt.resize(corrupt.size() - 8)
	_expect("a truncated save is refused", not _restore_country(broken, corrupt))


func _case_unaffordable() -> void:
	var w := _world(CHANGE_COST)
	if w.is_empty():
		return
	var cap := int(w.cap_did)
	_expect("the last affordable change goes through",
		bool(_run_day(w, 2, [_assign(w, 2, 3, cap)]).get("ok", false)))
	_expect("the treasury is empty afterwards", _cash(w) == 0)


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
