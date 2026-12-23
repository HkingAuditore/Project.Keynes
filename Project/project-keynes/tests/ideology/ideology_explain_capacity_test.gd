extends SceneTree

## Regression test: explain_ideologies must evaluate equip_allowed against the
## country's dynamic technology-unlocked ideology_capacity rather than the
## catalog's static base capacity.

const CountryTestHelper = preload("res://tests/country/country_test_helper.gd")
const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const EffectDomainCatalogScript = preload("res://scripts/effect/effect_domain_catalog.gd")
const IdeologyCatalogScript = preload("res://scripts/ideology/ideology_catalog.gd")
const ModifierFacadeScript = preload("res://scripts/modifier/modifier_facade.gd")

var _checks := 0
var _failures := 0
var _sequence := 1


func _init() -> void:
	_run()
	print("ideology explain capacity: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(label: String, condition: bool, detail: String = "") -> void:
	_checks += 1
	if condition:
		print("  [OK] %s" % label)
		return
	_failures += 1
	printerr("  [FAIL] %s%s" % [label, "" if detail.is_empty() else " -- " + detail])


func _run() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		print("[SKIP] DCWorldExt unavailable")
		return
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	var native_economy := compiled.duplicate(true)
	native_economy.erase("ok")

	var ext := _new_ext(native_economy)
	_expect("country configures with all technologies",
		CountryTestHelper.configure_all_technologies(ext, native_economy, 1, 20260818))
	var modifier := ModifierFacadeScript.new()
	_expect("modifier configures", bool(modifier.configure(ext, 1).get("ok", false)))

	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_runtime_mode = "ACTIVE"
	profile.market_cycle_days = 1
	profile.worker_enabled = false
	_expect("economy configures", bool(ext.configure_economy(
		native_economy, profile, 1, 20260818).get("ok", false)))

	var signatures: PackedStringArray = compiled.signature_keys
	var subsistence_sig := signatures.find("subsistence_farmer|default")
	var tenant_sig := signatures.find("tenant_farmer|default")
	var worker_sig := signatures.find("industrial_worker|default")
	var scholar_sig := signatures.find("scholar|default")
	_expect("population signatures exist",
		subsistence_sig >= 0 and tenant_sig >= 0 and worker_sig >= 0 and scholar_sig >= 0)
	if subsistence_sig < 0 or tenant_sig < 0 or worker_sig < 0 or scholar_sig < 0:
		return
	_expect("population bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([subsistence_sig, tenant_sig, worker_sig, scholar_sig]),
		"population": PackedInt64Array([100, 100, 100, 100]),
		"funds": PackedInt64Array([0, 0, 0, 0]),
	}, {}).get("ok", false)))
	_expect("economy COMMIT publishes opinion", bool(_run_economy(ext, 0).get("done", false)))

	var effect_catalog: Resource = EffectDomainCatalogScript.build()
	_expect("effect runtime configures", effect_catalog != null and bool(
		ext.configure_effects(effect_catalog.compile_native_catalog()).get("ok", false)))

	var ideology_catalog: Resource = IdeologyCatalogScript.load_default()
	var ideology_ir: Dictionary = ideology_catalog.compile_native_catalog(
		native_economy, native_economy)
	_expect("ideology catalog compiles", bool(ideology_ir.get("ok", false)))
	if not bool(ideology_ir.get("ok", false)):
		return
	var runtime_ir := ideology_ir.duplicate(true)
	runtime_ir.erase("ok")
	_expect("ideology runtime configures", bool(ext.configure_ideologies(runtime_ir).get("ok", false)))

	var handle := int(ext.get_country_cell_summary(0).country_handle)
	var base_capacity := int(runtime_ir.get("ideology_capacity", 0))
	var snap: Dictionary = ext.get_ideology_snapshot(handle)
	var unlocked_capacity := int(snap.get("ideology_slots_capacity", 0))
	_expect("technology unlocks extra ideology slots past base capacity",
		unlocked_capacity > base_capacity,
		"base=%d unlocked=%d" % [base_capacity, unlocked_capacity])

	var ideology_ids: PackedStringArray = ideology_ir.ideology_ids
	var discover_cmds: Array[Dictionary] = []
	for index in ideology_ids.size():
		discover_cmds.append({"opcode": 1, "idea": index})
	_submit(ext, 1, discover_cmds)
	_drain_ideology(ext, 1)

	# Fill up to base_capacity and verify explain_ideologies still allows equipping.
	var day := 2
	for _step in range(base_capacity):
		var pick := _first_allowed_equip(ext, handle)
		if pick < 0:
			break
		_submit(ext, day, [{"opcode": 5, "idea": pick}])
		_drain_ideology(ext, day)
		_commit_effect(ext, day)
		_drain_ideology(ext, day + 1)
		day += 2

	snap = ext.get_ideology_snapshot(handle)
	var used_at_base := int(snap.get("ideology_slots_used", 0))
	var next_past_base := _first_allowed_equip(ext, handle)
	_expect("reached base capacity with unlocked slots remaining",
		used_at_base >= base_capacity and used_at_base < unlocked_capacity,
		"used=%d base=%d unlocked=%d" % [used_at_base, base_capacity, unlocked_capacity])
	_expect("explain_ideologies keeps equip_allowed true past base capacity",
		next_past_base >= 0,
		"used=%d base=%d unlocked=%d" % [used_at_base, base_capacity, unlocked_capacity])

	# Fill remaining unlocked slots and verify equip_allowed flips to false once full.
	for _step in range(unlocked_capacity):
		snap = ext.get_ideology_snapshot(handle)
		if int(snap.get("ideology_slots_used", 0)) >= unlocked_capacity:
			break
		var pick := _first_allowed_equip(ext, handle)
		if pick < 0:
			break
		_submit(ext, day, [{"opcode": 5, "idea": pick}])
		_drain_ideology(ext, day)
		_commit_effect(ext, day)
		_drain_ideology(ext, day + 1)
		day += 2

	snap = ext.get_ideology_snapshot(handle)
	var used_at_cap := int(snap.get("ideology_slots_used", 0))
	_expect("filled all unlocked slots via equip_allowed",
		used_at_cap == unlocked_capacity,
		"used=%d unlocked=%d" % [used_at_cap, unlocked_capacity])
	_expect("explain_ideologies blocks equip once unlocked capacity is full",
		_first_allowed_equip(ext, handle) < 0)


func _first_allowed_equip(ext: Object, handle: int) -> int:
	var explain: Dictionary = ext.explain_ideologies(handle, PackedInt32Array())
	var ids: PackedInt32Array = explain.get("ideology_ids", PackedInt32Array())
	var flags: PackedByteArray = explain.get("equip_allowed", PackedByteArray())
	for row in ids.size():
		if row < flags.size() and flags[row] != 0:
			return ids[row]
	return -1


func _new_ext(catalog: Dictionary) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var slot: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(slot, 0, PackedFloat32Array([0.5]))
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation",
			&"cell_is_water", &"cell_has_river", &"cell_weather_type", &"cell_cover"]:
		var slot: int = ext.register_component(slot_name, 2, 1, false)
		ext.write_u8_range(slot, 0, PackedByteArray([0]))
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var extra_slots: PackedStringArray = catalog.building_resource_extra_slots
	for index in reserve_slots.size():
		var reserve: int = ext.register_component(
			StringName(reserve_slots[index]), 0, 1, false)
		var extra: int = ext.register_component(
			StringName(extra_slots[index]), 0, 1, false)
		ext.write_f32_range(reserve, 0, PackedFloat32Array([1000000.0]))
		ext.write_f32_range(extra, 0, PackedFloat32Array([0.0]))
	return ext


func _submit(ext: Object, day: int, rows: Array[Dictionary]) -> bool:
	var handle := int(ext.get_country_cell_summary(0).country_handle)
	var batch := {
		"opcodes": PackedInt32Array(), "effective_days": PackedInt64Array(),
		"producer_ids": PackedInt32Array(), "source_priorities": PackedInt32Array(),
		"sequences": PackedInt64Array(), "country_handles": PackedInt64Array(),
		"ideology_ids": PackedInt32Array(), "values_q16": PackedInt64Array(),
		"offer_generations": PackedInt64Array(), "choice_indices": PackedInt32Array(),
		"gate_ids": PackedInt32Array(),
	}
	for row in rows:
		batch.opcodes.append(int(row.opcode))
		batch.effective_days.append(day)
		batch.producer_ids.append(1)
		batch.source_priorities.append(0)
		batch.sequences.append(_sequence)
		_sequence += 1
		batch.country_handles.append(handle)
		batch.ideology_ids.append(int(row.get("idea", -1)))
		batch.values_q16.append(int(row.get("value", 0)))
		batch.offer_generations.append(int(row.get("generation", 0)))
		batch.choice_indices.append(int(row.get("choice", -1)))
		batch.gate_ids.append(-1)
	return bool(ext.submit_ideology_commands(batch).get("ok", false))


func _drain_ideology(ext: Object, day: int) -> bool:
	for _slice in 128:
		var report: Dictionary = ext.run_ideology_daily(day)
		if not bool(report.get("ok", false)):
			return false
		if bool(report.get("done", false)):
			return true
	return false


func _commit_effect(ext: Object, day: int) -> bool:
	for _slice in 128:
		var report: Dictionary = ext.run_effect_daily(day)
		if not bool(report.get("ok", false)):
			return false
		if bool(report.get("done", false)):
			break
	var dispatch: Dictionary = ext.dispatch_effect_native_modifier()
	if not bool(dispatch.get("ok", false)):
		return false
	if not bool(ext.run_modifier_daily(day).get("ok", false)):
		return false
	return bool(ext.ack_effect_native_modifier().get("ok", false))


func _run_economy(ext: Object, day: int) -> Dictionary:
	var report: Dictionary = {}
	for slice in 512:
		report = ext.run_economy_slice({"day_index": day, "tick_index": day * 1000 + slice})
		if bool(report.get("done", false)):
			return report
	return report
