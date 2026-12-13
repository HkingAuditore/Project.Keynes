extends "res://tests/family/family_synergy_and_multi_effect_test.gd"
## Exercise actual day-zero dispatch, not only a synthetic tier multiplier.
const Display = preload("res://scripts/economy/economy_facade_display.gd")
const Copy = preload("res://scripts/family/family_build_copy.gd")
const Calibrated = preload("res://tests/family/family_modifier_calibration_test.gd")

func _run_all() -> void:
	var facade := EconomyFacade.new()
	facade._load_family_effect_displays()
	var mods: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	mods.erase("ok")
	for key in ["birth_plenty", "birth_decline", "production_boost", "hedonism"]:
		var pack := _single_effect_catalogs(key)
		var ext := _setup_world(pack.catalog, pack.effect_ir, mods, 2, 720102, "AUTO", [0, 1], [0],
			14, false, PackedStringArray(["tech.gathering"]), 29)
		_bootstrap_multi_cell_founder(ext, pack.catalog, 2, 0, "gathering_ground", "gathering_ground", 220, 220, 80)
		var h: int = ext.get_family_cell_snapshot(0, 0, 8).family_handles[0]
		var report := _step_day(ext, 0)
		_expect(key + " initial settlement", report.done and not report.get("fatal", false)
			and not report.population_error and not report.money_error and not report.goods_error)
		var fx: Dictionary = ext.get_family_branch_effects(h, 0)
		var keys := PackedStringArray(["family.effect." + key])
		_expect(key + " bound before first promotion", fx.prestige_level == 0 and fx.effect_definition_keys.has(keys[0]))
		var country := int(ext.get_country_cell_summary(0).get("country_handle", 0))
		var registry: Dictionary = ext.get_country_family_registry(country)
		var observed := false
		for branch: Dictionary in registry.get("branches", []):
			if branch.cell == 0 and branch.family_handle == h:
				observed = branch.build.get("applied_keys", []).has(keys[0])
		_expect(key + " acknowledged in registry and branch before promotion", observed
			and fx.build.get("applied_keys", []).has(keys[0]))
		for row: Array in Calibrated.EXPECTED[key]:
			var stat: Dictionary = ext.explain_modifier_stat(2, 0, 0, row[1], 1.0)
			var bp := (float(stat.get("effective_value", 1.0)) - 1.0) * 10000.0
			_expect("%s day-zero %s: %.3f bp" % [key, row[1], bp], absf(bp - row[2][0]) < 0.25)
		var current := Display.mapped_effect_current_descriptions(facade, keys, 0)
		var first := Display.mapped_effect_current_descriptions(facade, keys, 1)
		var line := Copy.branch_lines(PackedStringArray([key]), current, first, 0)[0]
		_expect(key + " effective city modifier is not a locked reward", current[0].begins_with("基础档")
			and line.contains("基础档") and not line.contains("解锁") and not line.contains("未达"))
	var conditional := PackedStringArray(["family.effect.valley_farm"])
	var rule := Display.mapped_effect_current_descriptions(facade, conditional, 0)[0]
	_expect("conditional rule is not a guaranteed yield", rule.contains("预览") and rule.contains("洪泛平原") and not rule.contains("基础档"))
	print("family branch base rules: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))
