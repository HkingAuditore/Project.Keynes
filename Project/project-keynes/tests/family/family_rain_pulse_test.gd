extends "res://tests/family/family_synergy_and_multi_effect_test.gd"
## Two actual founder branches. Only the weather input is scripted; the native
## daily capture, prestige reviews, bindings and rain threshold are unchanged.

func _run_all() -> void:
	var pack := _focused_catalogs(["valley_farm", "shared_water"])
	var mods: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	mods.erase("ok")
	var ext := _setup_world(pack.catalog, pack.effect_ir, mods, 2, 740006, "AUTO", [0, 1], [0],
		14, false, PackedStringArray(["tech.gathering"]), 29)
	_bootstrap_multi_cell_founder(ext, pack.catalog, 2, 0, "gathering_ground", "gathering_ground", 220, 220, 80, true)
	var owners := PackedInt64Array()
	for cell in 2:
		var houses: Dictionary = ext.get_family_cell_snapshot(cell, 0, 8)
		_expect("one founder per floodplain", houses.get("total", 0) == 1)
		if _failures:
			quit(1)
			return
		owners.append(houses.family_handles[0])
	_expect("distinct houses", owners[0] != owners[1])
	var rain: int = ext.register_component(&"cell_weather_precip", 0, 1, false)
	for day in 101:
		# Rain events require a rising edge: a plateau is not another event.
		var pulse := day in [96, 99]
		ext.write_f32_range(rain, 0, PackedFloat32Array([0, 1 if pulse or day == 97 else 0]))
		var report := _step_day(ext, day)
		if not report.done or report.get("fatal", false) or report.population_error or report.money_error or report.goods_error:
			_expect("day %d must settle and conserve all ledgers" % day, false)
			break
		if day < 95: continue
		var valley: Dictionary = ext.get_family_branch_effects(owners[0], 0)
		var canal: Dictionary = ext.get_family_branch_effects(owners[1], 1)
		_expect("day %d active bindings" % day, valley.effect_definition_keys.has("family.effect.valley_farm")
			and canal.effect_definition_keys.has("family.effect.shared_water") and valley.build.rows.size() == 1)
		if _failures: break
		var row: Dictionary = valley.build.rows[0]
		_expect("day %d contribution and source" % day, row.floodplain and row.rule_id == "canals"
			and row.water_bp == (300 if pulse else 0) and row.provider == (owners[1] if pulse else 0)
			and row.provider_cell == (1 if pulse else -1))
	print("family rain pulse: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))
