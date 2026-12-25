extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		print("[SKIP] DCWorldExt unavailable")
		quit(0)
		return
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(catalog.get("ok", false)))
	if not bool(catalog.get("ok", false)):
		quit(1)
		return
	catalog = catalog.duplicate(true)
	catalog.erase("ok")
	# Multi-slot law catalog with one cross-slot incompatibility:
	# law_state_a (slot 0) <-> law_private_b (slot 1)
	catalog["political_regime_ids"] = PackedStringArray([
		"law_private_a", "law_private_b", "law_state_a", "law_state_b"
	])
	catalog["political_regime_capability_bits"] = PackedInt32Array([0, 4, 1, 0])
	catalog["political_regime_slot_ids"] = PackedStringArray(["state_investment", "private_investment"])
	catalog["political_regime_slot_default_indices"] = PackedInt32Array([2, 0])
	catalog["political_regime_law_slot_indices"] = PackedInt32Array([1, 1, 0, 0])
	# Symmetric CSR: 1 (law_private_b) <-> 2 (law_state_a)
	catalog["political_regime_incompatible_offsets"] = PackedInt32Array([0, 0, 1, 2, 2])
	catalog["political_regime_incompatible_ids"] = PackedInt32Array([2, 1])
	catalog["political_regime_catalog_hash"] = 99177
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(2)
	var profile := {"country_runtime_mode": "ACTIVE"}
	_expect("country configures with multi-slot law catalog",
		bool(ext.configure_country(catalog, profile, 2, 41).get("ok", false)))
	var packet := {
		"country_ids": PackedStringArray(["country.regime"]),
		"country_names": PackedStringArray(["法律测试国"]),
		"territory_offsets": PackedInt32Array([0, 1]),
		"territory_cells": PackedInt32Array([0]),
	}
	_expect("bootstrap accepts default multi-slot laws",
		bool(ext.bootstrap_country(packet, PackedByteArray([0, 0])).get("ok", false)))
	var handle := int(ext.get_country_cell_summary(0).get("country_handle", 0))
	var initial: Dictionary = ext.get_country_political_regime_snapshot(handle)
	var initial_slots: PackedStringArray = initial.get("slot_regime_keys", PackedStringArray())
	_expect("initial defaults install both slots and combine capability bits",
		initial_slots.size() == 2
		and initial_slots[0] == "law_state_a"
		and initial_slots[1] == "law_private_a"
		and int(initial.get("capability_bits", 0)) == 1
		and bool(initial.get("can_treasury_construction", false))
		and not bool(initial.get("can_private_investment", true)))
	var incompat_keys: PackedStringArray = initial.get("incompatible_regime_keys", PackedStringArray())
	_expect("snapshot reports cross-slot incompatible law",
		incompat_keys.has("law_private_b"))
	# Attempting to enact law_private_b while law_state_a is active must be rejected.
	var blocked_cmd := _command(28, handle, 1, "law_private_b")
	_expect("incompatible law queues", bool(ext.submit_country_commands(blocked_cmd).get("ok", false)))
	var blocked_res: Dictionary = ext.run_country_slice({"day_index": 1})
	_expect("incompatible law rejected at country boundary",
		int(blocked_res.get("rejected_commands", 0)) == 1
		or not bool(blocked_res.get("ok", true)))
	var after_blocked: Dictionary = ext.get_country_political_regime_snapshot(handle)
	_expect("rejected incompatible law leaves slot unchanged",
		(after_blocked.get("slot_regime_keys", PackedStringArray()) as PackedStringArray)[1] == "law_private_a")
	# Switch slot 0 to law_state_b first -> removes conflict.
	var switch_state := _command(28, handle, 2, "law_state_b")
	_expect("state slot switch queues", bool(ext.submit_country_commands(switch_state).get("ok", false)))
	_expect("state slot switch commits", bool(ext.run_country_slice({"day_index": 2}).get("ok", false)))
	var after_state: Dictionary = ext.get_country_political_regime_snapshot(handle)
	_expect("state slot updated independently and conflict cleared",
		(after_state.get("slot_regime_keys", PackedStringArray()) as PackedStringArray)[0] == "law_state_b"
		and (after_state.get("slot_regime_keys", PackedStringArray()) as PackedStringArray)[1] == "law_private_a"
		and int(after_state.get("capability_bits", -1)) == 0
		and not (after_state.get("incompatible_regime_keys", PackedStringArray()) as PackedStringArray).has("law_private_b"))
	# Now enacting law_private_b succeeds and enables CAP_PRIVATE_INVESTMENT (4).
	var switch_private := _command(28, handle, 3, "law_private_b")
	_expect("private slot switch queues", bool(ext.submit_country_commands(switch_private).get("ok", false)))
	_expect("private slot switch commits", bool(ext.run_country_slice({"day_index": 3}).get("ok", false)))
	var after_private: Dictionary = ext.get_country_political_regime_snapshot(handle)
	_expect("private slot enacted and capability updated",
		(after_private.get("slot_regime_keys", PackedStringArray()) as PackedStringArray)[1] == "law_private_b"
		and int(after_private.get("capability_bits", 0)) == 4
		and bool(after_private.get("can_private_investment", false)))
	var invalid := _command(28, handle, 4, "unknown_regime")
	_expect("unknown regime is rejected", not bool(ext.submit_country_commands(invalid).get("ok", false)))
	print("country regime: %d failures" % _failures)
	quit(0 if _failures == 0 else 1)

func _command(opcode: int, handle: int, day: int, stable_id: String) -> Dictionary:
	return {
		"opcodes": PackedInt32Array([opcode]),
		"effective_days": PackedInt64Array([day]),
		"sequences": PackedInt64Array([day]),
		"target_handles": PackedInt64Array([handle]),
		"cell_indices": PackedInt32Array([-1]),
		"aux_i32": PackedInt32Array([-1]),
		"domain_i32": PackedInt32Array([-1]),
		"position_i32": PackedInt32Array([-1]),
		"weight0_bp": PackedInt32Array([0]), "weight1_bp": PackedInt32Array([0]),
		"weight2_bp": PackedInt32Array([0]), "weight3_bp": PackedInt32Array([0]),
		"value_i64": PackedInt64Array([0]),
		"tax_kinds": PackedInt32Array([-1]), "tax_item_indices": PackedInt32Array([-1]),
		"tax_rate_basis_points": PackedInt32Array([0]),
		"tax_assessment_modes": PackedInt32Array([0]),
		"stable_ids": PackedStringArray([stable_id]),
		"display_names": PackedStringArray([""]),
	}

func _expect(label: String, condition: bool) -> void:
	if not condition:
		_failures += 1
		push_error("[FAIL] %s" % label)
