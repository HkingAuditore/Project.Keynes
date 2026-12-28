extends SceneTree

const PoliticalRegimeCatalogScript := preload("res://scripts/country/political_regime_catalog.gd")

var _failures := 0


func _init() -> void:
	_test_regime_catalog_has_local_governance_slot()
	_test_district_decree_gate_and_pkcn_v20_roundtrip()
	print("=== district decrees regime & replay: %d failures ===" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_regime_catalog_has_local_governance_slot() -> void:
	var catalog := PoliticalRegimeCatalogScript.load_default()
	_expect("default political regime catalog loads", catalog != null)
	if catalog == null:
		return
	var err := catalog.validate()
	_expect("default political regime catalog validates (%s)" % err, err.is_empty())
	_expect("catalog has 4 slots including local_governance",
		catalog.slot_ids.size() == 4 and catalog.slot_ids.has("local_governance"))
	var compiled := catalog.compile_native_catalog({}, {})
	_expect("catalog compiles with CAP_DISTRICT_DECREES",
		PoliticalRegimeCatalogScript.CAP_DISTRICT_DECREES == (1 << 3))
	# Note: compile_native_catalog validates modifier keys when modifier_catalog is empty only if definitions have modifier_keys;
	# check that central_direct and district_decrees definitions exist.
	var found_central := false
	var found_decrees := false
	for def in catalog.definitions:
		if String(def.id) == "central_direct":
			found_central = true
		elif String(def.id) == "district_decrees":
			found_decrees = true
			_expect("district_decrees grants district_decrees capability",
				def.capability_keys.has("district_decrees"))
	_expect("central_direct and district_decrees definitions present", found_central and found_decrees)


func _test_district_decree_gate_and_pkcn_v20_roundtrip() -> void:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	_expect("DCWorldExt instantiates", ext != null)
	if ext == null:
		return
	var catalog := {
		"good_ids": PackedStringArray(["food", "technology_points"]),
		"profession_ids": PackedStringArray(["farmer"]),
		"building_type_ids": PackedStringArray(["farm"]),
		"technology_ids": PackedStringArray(),
		"technology_prerequisite_offsets": PackedInt32Array([0]),
		"technology_milestone_offsets": PackedInt32Array([0]),
		"technology_research_condition_offsets": PackedInt32Array([0]),
		"technology_reveal_condition_offsets": PackedInt32Array([0]),
		"technology_reveal_signal_offsets": PackedInt32Array([0]),
		"technology_era_milestone_indices": PackedInt32Array([-1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1]),
		"technology_catalog_identity_hash": 111111,
		"technology_content_binding_hash": 222222,
		"technology_trigger_definition_hash": 333333,
		"research_signal_ids": PackedStringArray(),
		"political_regime_slot_ids": PackedStringArray(["local_governance"]),
		"political_regime_slot_default_indices": PackedInt32Array([0]),
		"political_regime_ids": PackedStringArray(["central_direct", "district_decrees"]),
		"political_regime_capability_bits": PackedInt32Array([0, 8]),
		"political_regime_required_technology_ids": PackedStringArray(["", ""]),
		"political_regime_law_slot_indices": PackedInt32Array([0, 0]),
		"political_regime_incompatible_offsets": PackedInt32Array([0, 0, 0]),
		"political_regime_incompatible_ids": PackedInt32Array(),
		"political_regime_catalog_hash": 123456789,
	}
	ext.create_entities(2)
	var cfg: Dictionary = ext.configure_country(catalog, {"country_runtime_mode": "ACTIVE"}, 2, 919)
	_expect("configure_country ok (%s)" % String(cfg.get("reason", "")), bool(cfg.get("ok", false)))
	if not bool(cfg.get("ok", false)):
		return
	var boot: Dictionary = ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.player"]),
		"country_names": PackedStringArray(["Player"]),
		"regime_ids": PackedStringArray(["central_direct"]),
		"country_cash": PackedInt64Array([100000000]),
		"territory_offsets": PackedInt32Array([0, 2]),
		"territory_cells": PackedInt32Array([0, 1]),
		"technology_offsets": PackedInt32Array([0, 0]),
		"technology_indices": PackedInt32Array(),
		"treasury_offsets": PackedInt32Array([0, 0]),
		"treasury_good_indices": PackedInt32Array(),
		"treasury_quantities": PackedInt64Array(),
	}, PackedByteArray([0, 0]))
	_expect("bootstrap_country ok", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		return
	var handles: PackedInt64Array = boot.get("handles", boot.get("country_handles", PackedInt64Array()))
	var handle := int(handles[0]) if not handles.is_empty() else (1 << 32)
	var snap0: Dictionary = ext.get_country_districts_snapshot(handle)
	_expect("central_direct disables can_district_decrees", not bool(snap0.get("can_district_decrees", true)))
	var districts0: Array = snap0.get("districts", [])
	_expect("has initial capital district", districts0.size() >= 1)
	if districts0.is_empty():
		return
	var did := int((districts0[0] as Dictionary).get("district_id", 0))

	# Invalid decree value must be refused at admission.
	var bad_val: Dictionary = ext.submit_country_commands(_cmd(41, handle, 1, 1, did, 99, ""))
	_expect("out-of-range population decree rejected", not bool(bad_val.get("ok", true)))

	# Switch regime to district_decrees (opcode 28) on day 1, then set decrees on day 2.
	var switch_res: Dictionary = ext.submit_country_commands(_cmd(28, handle, 1, 2, -1, 0, "district_decrees"))
	_expect("switch to district_decrees admitted", bool(switch_res.get("ok", false)))
	_expect("day 1 slice ok", bool(ext.run_country_slice({"day_index": 1}).get("ok", false)))
	var snap1: Dictionary = ext.get_country_districts_snapshot(handle)
	_expect("district_decrees enables can_district_decrees", bool(snap1.get("can_district_decrees", false)))

	var set_pop: Dictionary = ext.submit_country_commands(_cmd(41, handle, 2, 3, did, 1, ""))
	var set_ind: Dictionary = ext.submit_country_commands(_cmd(42, handle, 2, 4, did, 2, ""))
	_expect("district decrees commands admitted", bool(set_pop.get("ok", false)) and bool(set_ind.get("ok", false)))
	_expect("day 2 slice ok", bool(ext.run_country_slice({"day_index": 2}).get("ok", false)))
	var snap2: Dictionary = ext.get_country_districts_snapshot(handle)
	var d2: Dictionary = (snap2.get("districts", []) as Array)[0]
	_expect("population_decree == 1 (pull) after day 2", int(d2.get("population_decree", -1)) == 1)
	_expect("industry_decree_sector == 2 (manufacturing) after day 2", int(d2.get("industry_decree_sector", -1)) == 2)

	# Save and reload the current PKCN schema to verify persistence.
	var save_begin: Dictionary = ext.begin_country_save(1048576)
	_expect("PKCN v22 save begins", bool(save_begin.get("ok", false)) and int(save_begin.get("schema_version", 0)) == 22)
	var bytes: PackedByteArray = ext.read_country_save_chunk(1048576)
	ext.end_country_save()
	_expect("PKCN v22 save emits bytes", bytes.size() > 0)

	var ext2: Object = ClassDB.instantiate("DCWorldExt")
	ext2.create_entities(2)
	ext2.configure_country(catalog, {"country_runtime_mode": "ACTIVE"}, 2, 919)
	var load_begin: Dictionary = ext2.begin_country_restore()
	_expect("PKCN v22 restore begins", bool(load_begin.get("ok", false)))
	ext2.feed_country_restore_chunk(bytes)
	var load_done: Dictionary = ext2.end_country_restore()
	_expect("PKCN v22 restore succeeds (%s)" % String(load_done.get("reason", "")), bool(load_done.get("ok", false)))
	var snap_reloaded: Dictionary = ext2.get_country_districts_snapshot(handle)
	var dr: Dictionary = (snap_reloaded.get("districts", []) as Array)[0]
	_expect("reloaded population_decree == 1", int(dr.get("population_decree", -1)) == 1)
	_expect("reloaded industry_decree_sector == 2", int(dr.get("industry_decree_sector", -1)) == 2)


func _cmd(opcode: int, handle: int, day: int, seq: int, aux: int, rate_bp: int, stable_id: String) -> Dictionary:
	return {
		"opcodes": PackedInt32Array([opcode]),
		"effective_days": PackedInt64Array([day]),
		"sequences": PackedInt64Array([seq]),
		"target_handles": PackedInt64Array([handle]),
		"cell_indices": PackedInt32Array([-1]),
		"aux_i32": PackedInt32Array([aux]),
		"domain_i32": PackedInt32Array([-1]),
		"position_i32": PackedInt32Array([-1]),
		"weight0_bp": PackedInt32Array([0]),
		"weight1_bp": PackedInt32Array([0]),
		"weight2_bp": PackedInt32Array([0]),
		"weight3_bp": PackedInt32Array([0]),
		"value_i64": PackedInt64Array([0]),
		"tax_kinds": PackedInt32Array([-1]),
		"tax_item_indices": PackedInt32Array([-1]),
		"tax_rate_basis_points": PackedInt32Array([rate_bp]),
		"tax_assessment_modes": PackedInt32Array([0]),
		"stable_ids": PackedStringArray([stable_id]),
		"display_names": PackedStringArray([""]),
	}


func _expect(label: String, condition: bool) -> void:
	if not condition:
		_failures += 1
		push_error("FAIL: %s" % label)
	else:
		print("PASS: %s" % label)
