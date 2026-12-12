extends "res://tests/family/family_synergy_and_multi_effect_test.gd"
## Seed only the input fixture. All later checkpoints are produced by the real writer.

func _run_all() -> void:
	var mods: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	mods.erase("ok")
	for spec in [["trade_sparks_industry", 0, 5, 12], ["colonial_tribute", 3, 3, 0]]:
		check_case(spec, mods)
	print("Family build continuation: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))

func world(pack: Dictionary, mods: Dictionary) -> Object:
	return _setup_world(pack.catalog, pack.effect_ir, mods, 1, 740101, "AUTO", [0], [0], 14, false,
		PackedStringArray(["tech.gathering"]))

func load_world(pack: Dictionary, mods: Dictionary, source: Object, chunks: Array) -> Object:
	var target := world(pack, mods)
	var eff: Dictionary = target.restore_effect_state(source.capture_effect_state())
	var mod: Dictionary = target.restore_modifier_domain(2, source.capture_modifier_domain(2))
	var result := _restore_economy_chunks(target, chunks)
	_expect("atomic restore: %s" % result.get("reason", "ok"), eff.get("ok", false) and mod.get("ok", false) and result.get("ok", false))
	return target if result.get("ok", false) else null

func check_case(spec: Array, mods: Dictionary) -> void:
	var pack := _single_effect_catalogs(spec[0])
	var original := world(pack, mods)
	_bootstrap_multi_cell_founder(original, pack.catalog, 1, 0, "gathering_ground", "gathering_ground", 220, 120, 40)
	_step_day(original, 0)
	var day := _promote_branch_prestige(original, 0, 1)
	_step_day(original, day)
	var handle := int(original.get_family_cell_snapshot(0, 0, 8).family_handles[0])
	var fx: Dictionary = original.get_family_branch_effects(handle, 0)
	var eid: int = pack.catalog.family_effect_keys.find("family.effect." + spec[0])
	var expiry := day + 3
	var fixture := _replace_founding_chunk(_save_economy_chunks(original).chunks,
		[[fx.build.stable_id, eid]], [[fx.branch_stable_id, spec[1], spec[2], spec[3], expiry]])
	var live := load_world(pack, mods, original, fixture)
	if live == null: return
	var checkpoint := _save_economy_chunks(live)
	var cold := load_world(pack, mods, live, checkpoint.chunks)
	if cold == null: return
	for today in range(day, expiry + 2):
		if today > day:
			for ext in [live, cold]:
				var report := _step_day(ext, today)
				_expect("balanced day %d" % today, report.done and report.population_error == 0 and report.money_error == 0 and report.goods_error == 0)
		var a: Dictionary = live.get_family_branch_effects(handle, 0).build
		var b: Dictionary = cold.get_family_branch_effects(handle, 0).build
		_expect("%s hash and view day %d" % [spec[0], today], a == b and live.get_economy_state_hash() == cold.get_economy_state_hash())
		_expect("%s stacks at expiry offset %d" % [spec[0], today - expiry], a.rows.size() == 1 and a.rows[0].stacks == (spec[2] if today < expiry else 0))
		if today < expiry:
			_expect("saved partial progress and shared expiry", a.rows.size() == 1 and a.rows[0].get("progress") == spec[3] and a.rows[0].get("expiry_day") == expiry)
