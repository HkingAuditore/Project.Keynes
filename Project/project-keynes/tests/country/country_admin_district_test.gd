extends SceneTree

## Administrative Districts & Shared Market topology verification (Phase 1.1-1.2):
## - Capital auto-creates the initial protected district
## - Multi-source bounded Dijkstra ("nearest wins", tie-break by district_id asc)
## - Prohibits transiting foreign/neutral land
## - Unlocks water corridor traversal with water transport tech
## - Canal half-cost extends reach
## - Losing a district center dissolves the district and reassigns cells
## - Era/tech growth expands district limit & radius
## - District tax policy syncs to covered cells and clears when leaving district
## - PKCN v17 save/restore roundtrip preserves districts & cell assignments

const CountryFacadeScript = preload("res://scripts/country/country_facade.gd")
const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	print("country admin district: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _run() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		print("[SKIP] DCWorldExt unavailable")
		return
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")

	var tech_ids: PackedStringArray = catalog.get("technology_ids", PackedStringArray())
	var kingdom_idx := tech_ids.find("tech.kingdom_administration")
	var coastal_idx := tech_ids.find("tech.military.coastal_transport")
	_expect("kingdom & coastal tech ids resolve", kingdom_idx >= 0 and coastal_idx >= 0)

	# --- Case 1: Stone era baseline, capital protection & canal half-cost ---
	var n := 10
	var ext_stone := _new_ext(n)
	var profile := {
		"country_runtime_mode": "ACTIVE",
		"starting_technology_ids": PackedStringArray(),
	}
	_expect("configure stone country", bool(ext_stone.configure_country(catalog, profile, n, 42).get("ok", false)))
	var water := PackedByteArray()
	water.resize(n)
	var landforms := PackedByteArray()
	var vegs := PackedByteArray()
	var rivers := PackedByteArray()
	var canals := PackedByteArray()
	landforms.resize(n)
	vegs.resize(n)
	rivers.resize(n)
	canals.resize(n)
	for i in range(n):
		water[i] = 0
		landforms[i] = 4  # PLAIN -> static cost 10
		vegs[i] = 0
		rivers[i] = 0
		canals[i] = 0
	var packet := {
		"country_ids": PackedStringArray(["country.alpha", "country.beta"]),
		"country_names": PackedStringArray(["Alpha", "Beta"]),
		"country_cash": PackedInt64Array([0, 0]),
		"territory_offsets": PackedInt32Array([0, 9, 10]),
		"territory_cells": PackedInt32Array([0, 1, 2, 3, 4, 5, 6, 7, 9, 8]),
		"capital_cells": PackedInt32Array([0, 8]),
	}
	_expect("bootstrap stone country", bool(ext_stone.bootstrap_country(packet, water).get("ok", false)))
	var neighbors := _line_neighbors(n)
	_expect("capture district topology", bool(
		ext_stone.capture_country_district_topology(neighbors, landforms, vegs, rivers, canals).get("ok", false)))

	var alpha_stone := int(ext_stone.get_country_cell_summary(0).get("country_handle", 0))
	var snap_stone: Dictionary = ext_stone.get_country_districts_snapshot(alpha_stone)
	_expect("stone districts snapshot ok", bool(snap_stone.get("ok", false)))
	_expect("stone era limit is 1", int(snap_stone.get("district_limit", 0)) == 1)
	_expect("stone era radius is 25", int(snap_stone.get("district_radius_cost", 0)) == 25)
	_expect("capital district auto-created", int(snap_stone.get("district_count", 0)) == 1)
	var cap_info0: Dictionary = ext_stone.get_country_cell_district_info(0)
	var cap_info2: Dictionary = ext_stone.get_country_cell_district_info(2)
	var cap_info3: Dictionary = ext_stone.get_country_cell_district_info(3)
	var stone_cap_did := int(cap_info0.get("district_id", -1))
	_expect("cell 0 covered by capital district", stone_cap_did > 0 and bool(cap_info0.get("is_capital_district", false)))
	_expect("cell 2 within radius 25 covered by capital district", int(cap_info2.get("district_id", -1)) == stone_cap_did)
	_expect("cell 3 beyond radius 25 uncovered", int(cap_info3.get("district_id", -1)) == -1)

	# Cannot remove capital district
	_expect("remove capital queues", bool(ext_stone.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.REMOVE_ADMIN_DISTRICT,
		"day": 0, "sequence": 1, "handle": alpha_stone, "aux": stone_cap_did,
	}])).get("ok", false)))
	var remove_res: Dictionary = ext_stone.run_country_slice({"day_index": 0})
	_expect("remove capital rejected", not bool(remove_res.get("ok", true)) and
		String(remove_res.get("fatal_reason", "")).find("capital") >= 0)

	# Canal between cell 2 and 3 halves cost (10 -> 5): 0->2 (20) ->3 (25) fits within radius 25!
	# Sticky ownership does not auto-absorb cell 3 on canal refresh, but cell 3 is now
	# within capital reach and can be freely assigned.
	canals[2] = 1 << 0  # dir 0 = right (2 -> 3)
	canals[3] = 1 << 3  # dir 3 = left  (3 -> 2)
	_expect("refresh canals updates topology", bool(ext_stone.refresh_country_district_canals(canals).get("ok", false)))
	_expect("cell 3 stays independent until assigned",
		int(ext_stone.get_country_cell_district_info(3).get("district_id", -1)) == -1)
	_expect("assign cell 3 across reciprocal canal queues", bool(ext_stone.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.ASSIGN_CELL_TO_DISTRICT,
		"day": 1, "sequence": 1, "handle": alpha_stone, "cell": 3, "aux": stone_cap_did,
	}])).get("ok", false)))
	_expect("assign cell 3 across reciprocal canal commits", bool(ext_stone.run_country_slice({"day_index": 1}).get("ok", false)))
	_expect("cell 3 covered after reciprocal canal assignment",
		int(ext_stone.get_country_cell_district_info(3).get("district_id", -1)) == stone_cap_did)
	canals[2] = 0
	canals[3] = 0

	# --- Case 2: Kingdom era multi-source Dijkstra, foreign transit block, tax sync, PKCN v17, center loss ---
	var ext := _new_ext(n)
	_expect("configure kingdom country", bool(ext.configure_country(catalog, profile, n, 43).get("ok", false)))
	var kingdom_packet := packet.duplicate(true)
	kingdom_packet["technology_offsets"] = PackedInt32Array([0, 1, 1])
	kingdom_packet["technology_indices"] = PackedInt32Array([kingdom_idx])
	_expect("bootstrap kingdom country", bool(ext.bootstrap_country(kingdom_packet, water).get("ok", false)))
	# Use PLAIN + shrubs (static cost 16) so radius 50 covers 3 steps (cost 48) and leaves step 4 (cost 64) uncovered.
	var kingdom_landforms := PackedByteArray()
	kingdom_landforms.resize(n)
	kingdom_landforms.fill(4)
	var kingdom_vegs := PackedByteArray()
	kingdom_vegs.resize(n)
	kingdom_vegs.fill(6)
	_expect("capture kingdom topology", bool(
		ext.capture_country_district_topology(neighbors, kingdom_landforms, kingdom_vegs, rivers, canals).get("ok", false)))

	var alpha := int(ext.get_country_cell_summary(0).get("country_handle", 0))
	var beta := int(ext.get_country_cell_summary(8).get("country_handle", 0))
	var ksnap: Dictionary = ext.get_country_districts_snapshot(alpha)
	var cap_did := int(ext.get_country_cell_district_info(0).get("district_id", -1))
	_expect("kingdom era raises district limit >= 3", int(ksnap.get("district_limit", 0)) >= 3)
	_expect("kingdom era raises radius >= 50", int(ksnap.get("district_radius_cost", 0)) >= 50)
	# Radius 50 reaches cells 0,1,2,3 (costs 0,16,32,48) but not cell 4 (cost 64).
	_expect("cell 3 covered at radius 50", int(ext.get_country_cell_district_info(3).get("district_id", -1)) == cap_did)
	_expect("cell 4 uncovered at radius 50", int(ext.get_country_cell_district_info(4).get("district_id", -1)) == -1)

	# Preview adding a second center at cell 4:
	# - cell 0..3 already belong to cap_did -> MUST NOT be stolen!
	# - cells 4..7 are uncovered within reach -> newly covered by new district
	# - cell 9 is behind foreign cell 8 (Beta) -> MUST NOT be covered (foreign transit prohibited)
	var preview: Dictionary = ext.preview_country_admin_district(alpha, 4)
	_expect("preview ok and can_create", bool(preview.get("ok", false)) and bool(preview.get("can_create", false)))
	_expect("preview does not steal cell 3 from capital", not (preview.get("reassigned_cells", PackedInt32Array()) as PackedInt32Array).has(3))
	_expect("preview newly covers cell 7", (preview.get("newly_covered_cells", PackedInt32Array()) as PackedInt32Array).has(7))
	_expect("preview refuses foreign transit to cell 9", not (preview.get("covered_cells", PackedInt32Array()) as PackedInt32Array).has(9))

	# Add second district at cell 4
	_expect("add district at cell 4 queues", bool(ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT,
		"day": 1, "sequence": 1, "handle": alpha, "cell": 4, "name": "East Province",
	}])).get("ok", false)))
	_expect("add district at cell 4 commits", bool(ext.run_country_slice({"day_index": 1}).get("ok", false)))
	var east_did := int(ext.get_country_cell_district_info(4).get("district_id", -1))
	_expect("east district created with higher id", east_did > cap_did)
	_expect("capital district retains cell 2", int(ext.get_country_cell_district_info(2).get("district_id", -1)) == cap_did)
	_expect("new seat does not steal cell 3 from capital", int(ext.get_country_cell_district_info(3).get("district_id", -1)) == cap_did)
	_expect("cell 7 covered by east district", int(ext.get_country_cell_district_info(7).get("district_id", -1)) == east_did)
	_expect("cell 9 behind Beta remains uncovered", int(ext.get_country_cell_district_info(9).get("district_id", -1)) == -1)

	# Set district tax default on East Province -> syncs to cells 3..7, not cell 0..2
	_expect("set district tax queues", bool(ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.SET_DISTRICT_TAX_DEFAULT,
		"day": 2, "sequence": 1, "handle": alpha, "aux": east_did,
		"tax_kind": 0, "tax_rate": 1500, "tax_mode": 0,
	}, {
		"opcode": CountryFacadeScript.Opcode.SET_DISTRICT_TAX_DEFAULT,
		"day": 2, "sequence": 2, "handle": alpha, "aux": east_did,
		"tax_kind": 2, "tax_rate": 1800, "tax_mode": 0,
	}])).get("ok", false)))
	_expect("set district tax commits", bool(ext.run_country_slice({"day_index": 2}).get("ok", false)))
	var c5_tax: Dictionary = ext.get_country_cell_tax_policy_snapshot(5)
	var c1_tax: Dictionary = ext.get_country_cell_tax_policy_snapshot(1)
	_expect("east district cell 5 inherits 1500 bp income tax",
		int((c5_tax.get("local_default_rates_basis_points", PackedInt32Array([0])) as PackedInt32Array)[0]) == 1500)
	_expect("east district cell 5 inherits 1800 bp business tax",
		int((c5_tax.get("local_default_rates_basis_points", PackedInt32Array([0, 0, 0])) as PackedInt32Array)[2]) == 1800)
	_expect("capital district cell 1 keeps 0 bp default",
		int((c1_tax.get("default_rates_basis_points", PackedInt32Array([0])) as PackedInt32Array)[0]) == 0)

	# Single-kind tax default reset (CLEAR_DISTRICT_TAX_DEFAULT = 37) clears income tax while preserving business tax
	_expect("refuses invalid tax kind on CLEAR_DISTRICT_TAX_DEFAULT",
		not bool(ext.submit_country_commands(_commands([{
			"opcode": CountryFacadeScript.Opcode.CLEAR_DISTRICT_TAX_DEFAULT,
			"day": 3, "sequence": 1, "handle": alpha, "aux": east_did, "tax_kind": 99,
		}])).get("ok", true)))
	_expect("clear single district tax default queues", bool(ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.CLEAR_DISTRICT_TAX_DEFAULT,
		"day": 3, "sequence": 2, "handle": alpha, "aux": east_did, "tax_kind": 0,
	}])).get("ok", false)))
	_expect("clear single district tax default commits", bool(ext.run_country_slice({"day_index": 3}).get("ok", false)))
	var c5_after_clear: Dictionary = ext.get_country_cell_tax_policy_snapshot(5)
	_expect("income tax reverts to inherit after single-kind clear",
		int((c5_after_clear.get("has_local_default", PackedByteArray([1])) as PackedByteArray)[0]) == 0)
	_expect("business tax 1800 bp preserved after single-kind clear",
		int((c5_after_clear.get("local_default_rates_basis_points", PackedInt32Array([0, 0, 0])) as PackedInt32Array)[2]) == 1800)

	# Rename district (RENAME_ADMIN_DISTRICT = 36) & refuse oversized name (>= 192 UTF-8 bytes)
	var too_long_name := "A".repeat(200)
	_expect("refuses oversized name on RENAME_ADMIN_DISTRICT",
		not bool(ext.submit_country_commands(_commands([{
			"opcode": CountryFacadeScript.Opcode.RENAME_ADMIN_DISTRICT,
			"day": 4, "sequence": 1, "handle": alpha, "aux": east_did, "name": too_long_name,
		}])).get("ok", true)))
	_expect("rename district queues", bool(ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.RENAME_ADMIN_DISTRICT,
		"day": 4, "sequence": 2, "handle": alpha, "aux": east_did, "name": "江南行省",
	}])).get("ok", false)))
	_expect("rename district commits", bool(ext.run_country_slice({"day_index": 4}).get("ok", false)))
	_expect("cell_district_info reflects renamed district",
		String(ext.get_country_cell_district_info(4).get("name_override", "")) == "江南行省")

	# Relocate preview & atomic seat relocation (MOVE_ADMIN_DISTRICT = 35): move 4 -> 6 then 6 -> 4
	var move_preview: Dictionary = ext.preview_country_admin_district(alpha, 2, east_did)
	_expect("relocate preview ok and tracks moving_district_id + abandoned cells",
		bool(move_preview.get("ok", false))
		and int(move_preview.get("moving_district_id", 0)) == east_did
		and (move_preview.get("abandoned_cells", PackedInt32Array()) as PackedInt32Array).has(6)
		and (move_preview.get("abandoned_cells", PackedInt32Array()) as PackedInt32Array).has(7))
	_expect("move district 4 -> 6 queues", bool(ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.MOVE_ADMIN_DISTRICT,
		"day": 5, "sequence": 1, "handle": alpha, "aux": east_did, "cell": 6,
	}])).get("ok", false)))
	_expect("move district 4 -> 6 commits", bool(ext.run_country_slice({"day_index": 5}).get("ok", false)))
	var moved_info: Dictionary = ext.get_country_cell_district_info(6)
	_expect("moved district keeps district_id, center=6, name and custom tax",
		int(moved_info.get("district_id", 0)) == east_did and bool(moved_info.get("is_center", false))
		and String(moved_info.get("name_override", "")) == "江南行省"
		and bool(moved_info.get("has_custom_tax", false)))
	var world_overlay: Dictionary = ext.get_world_district_overlay_snapshot()
	_expect("world overlay snapshot exposes owners, capitals and name overrides",
		(world_overlay.get("cell_owner_slot", PackedInt32Array()) as PackedInt32Array).size() == n
		and (world_overlay.get("country_capital_cells", PackedInt32Array()) as PackedInt32Array).size() >= 2
		and (world_overlay.get("district_name_overrides", PackedStringArray()) as PackedStringArray).has("江南行省"))
	_expect("move district 6 -> 4 back queues and commits",
		bool(ext.submit_country_commands(_commands([{
			"opcode": CountryFacadeScript.Opcode.MOVE_ADMIN_DISTRICT,
			"day": 6, "sequence": 1, "handle": alpha, "aux": east_did, "cell": 4,
		}])).get("ok", false)) and bool(ext.run_country_slice({"day_index": 6}).get("ok", false)))

	# Separate instance verifies moving capital district is refused without corrupting ext
	var ext_cap_move := _new_ext(n)
	ext_cap_move.configure_country(catalog, profile, n, 43)
	ext_cap_move.bootstrap_country(kingdom_packet, water)
	ext_cap_move.capture_country_district_topology(neighbors, kingdom_landforms, kingdom_vegs, rivers, canals)
	_expect("refuses moving capital district",
		bool(ext_cap_move.submit_country_commands(_commands([{
			"opcode": CountryFacadeScript.Opcode.MOVE_ADMIN_DISTRICT,
			"day": 1, "sequence": 1, "handle": alpha, "aux": cap_did, "cell": 1,
		}])).get("ok", false)) and not bool(ext_cap_move.run_country_slice({"day_index": 1}).get("ok", true)))

	# PKCN v17 save & restore roundtrip
	var save_bytes := _save_country(ext)
	_expect("save bytes non-empty", not save_bytes.is_empty())
	var restored := _new_ext(n)
	restored.configure_country(catalog, profile, n, 43)
	restored.capture_country_district_topology(neighbors, kingdom_landforms, kingdom_vegs, rivers, canals)
	_expect("restore country v17 succeeds", _restore_country(restored, save_bytes))
	_expect("restored east district covers cell 5 and preserves custom name",
		int(restored.get_country_cell_district_info(5).get("district_id", -1)) == east_did
		and String(restored.get_country_cell_district_info(4).get("name_override", "")) == "江南行省")
	_expect("restored state hash matches",
		int(restored.get_country_state_hash()) == int(ext.get_country_state_hash()))

	# Losing district center cell 4 to Beta dissolves East Province; its members become independent
	# while Capital keeps its existing territory untouched.
	_expect("transfer center cell 4 to Beta queues", bool(ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.TRANSFER_TERRITORY,
		"day": 7, "sequence": 1, "handle": beta, "cell": 4,
	}])).get("ok", false)))
	_expect("transfer center cell 4 commits", bool(ext.run_country_slice({"day_index": 7}).get("ok", false)))
	_expect("east district dissolved on center loss",
		int((ext.get_country_districts_snapshot(alpha) as Dictionary).get("district_count", -1)) == 1)
	_expect("cell 3 stays in capital district",
		int(ext.get_country_cell_district_info(3).get("district_id", -1)) == cap_did)
	_expect("cell 5 falls back to uncovered single-cell market",
		int(ext.get_country_cell_district_info(5).get("district_id", -1)) == -1)

	# --- Case 3: Water corridor unlocked by coastal_transport ---
	var wext_locked := _new_ext(3)
	wext_locked.configure_country(catalog, profile, 3, 99)
	var wmask := PackedByteArray([0, 1, 0])
	var wpacket_locked := {
		"country_ids": PackedStringArray(["country.maritime"]),
		"country_names": PackedStringArray(["Maritime"]),
		"country_cash": PackedInt64Array([0]),
		"territory_offsets": PackedInt32Array([0, 2]),
		"territory_cells": PackedInt32Array([0, 2]),
		"capital_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, 1]),
		"technology_indices": PackedInt32Array([kingdom_idx]),
	}
	wext_locked.bootstrap_country(wpacket_locked, wmask)
	var wlf := PackedByteArray([4, 2, 4])  # PLAIN, COAST(shallow=2), PLAIN
	var wveg := PackedByteArray([0, 0, 0])
	var wriv := PackedByteArray([0, 0, 0])
	var wcan := PackedByteArray([0, 0, 0])
	wext_locked.capture_country_district_topology(_line_neighbors(3), wlf, wveg, wriv, wcan)
	_expect("island cell 2 uncovered without coastal tech",
		int(wext_locked.get_country_cell_district_info(2).get("district_id", -1)) == -1)

	var wext_unlocked := _new_ext(3)
	wext_unlocked.configure_country(catalog, profile, 3, 99)
	var wpacket_unlocked := wpacket_locked.duplicate(true)
	wpacket_unlocked["technology_offsets"] = PackedInt32Array([0, 2])
	wpacket_unlocked["technology_indices"] = PackedInt32Array([kingdom_idx, coastal_idx])
	wext_unlocked.bootstrap_country(wpacket_unlocked, wmask)
	wext_unlocked.capture_country_district_topology(_line_neighbors(3), wlf, wveg, wriv, wcan)
	_expect("island cell 2 covered across shallow sea with coastal tech",
		int(wext_unlocked.get_country_cell_district_info(2).get("district_id", -1)) ==
		int(wext_unlocked.get_country_cell_district_info(0).get("district_id", -2)))


func _line_neighbors(n: int) -> PackedInt32Array:
	var arr := PackedInt32Array()
	arr.resize(n * 6)
	for i in range(n * 6):
		arr[i] = -1
	for i in range(n):
		if i + 1 < n:
			arr[i * 6 + 0] = i + 1  # dir 0 = right
		if i - 1 >= 0:
			arr[i * 6 + 3] = i - 1  # dir 3 = left
	return arr


func _new_ext(cell_count: int) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(cell_count)
	return ext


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
