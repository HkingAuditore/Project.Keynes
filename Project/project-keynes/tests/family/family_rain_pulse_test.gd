extends "res://tests/family/family_synergy_and_multi_effect_test.gd"
const Skill = preload("res://tests/family/family_skill_fixture.gd")
## Two actual founder branches. Script rain and one optional trait command; native
## daily capture, prestige reviews, bindings and rain threshold are unchanged.

const Calibration = preload("res://tests/family/family_modifier_calibration_test.gd")
const Terrain = preload("res://scripts/geography/terrain_type.gd").TERRAIN
const Form = preload("res://scripts/geography/landform_type.gd").LF

func _agriculture_bp(ext: Object, cell: int) -> float:
	var stat: Dictionary = ext.explain_modifier_stat(2, 0, cell, "economy.city.building.agriculture_output_factor", 1.0)
	return (float(stat.effective_value) - 1.0) * 10000.0

func _check_geography() -> void:
	var mods: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	mods.erase("ok")
	for key in ["valley_farm", "shared_water"]:
		var pack := _single_effect_catalogs(key)
		for site in [[Terrain.FLOODPLAIN, Form.PLAIN, false], [Terrain.PLAIN, Form.DELTA, false], [Terrain.PLAIN, Form.PLAIN, true]]:
			var ext := _setup_world(pack.catalog, pack.effect_ir, mods, 2, 720102, "AUTO", [0, 1], [0],
				site[1], false, PackedStringArray(["tech.gathering"]), site[0], {}, 10,
				PackedByteArray([int(site[2]), 0]), 0.0)
			_bootstrap_multi_cell_founder(ext, pack.catalog, 2, 0, "gathering_ground", "gathering_ground", 220, 1, 80)
			var h: int = ext.get_family_cell_snapshot(0, 0, 8).family_handles[0]
			var rain: int = ext.register_component(&"cell_weather_precip", 0, 1, false)
			var report := _step_day(ext, 0)
			var fx: Dictionary = ext.get_family_branch_effects(h, 0)
			_expect(key + " bound on test site", report.done and fx.effect_definition_keys.has("family.effect." + key))
			var valley: bool = key == "valley_farm"
			var dry := _agriculture_bp(ext, 0)
			var expected := 1000 if valley and site[0] == Terrain.FLOODPLAIN else 0
			_expect("dry %s %s measured %.3f" % [key, site, dry], absf(dry - expected) < 0.25)
			ext.write_f32_range(rain, 0, PackedFloat32Array([1, 0]))
			report = _step_day(ext, 1)
			if not valley and (site[0] == Terrain.FLOODPLAIN or site[2]): expected = 700
			_expect("no second house", ext.get_family_cell_snapshot(1, 0, 8).total == 0)
			var wet := _agriculture_bp(ext, 0)
			var neighbor := _agriculture_bp(ext, 1)
			_expect("wet %s %s measured %.3f neighbor %.3f" % [key, site, wet, neighbor],
				report.done and absf(wet - expected) < 0.25 and absf(neighbor - (0 if valley else expected)) < 0.25)
			if not valley:
				report = _step_day(ext, 2)
				_expect("base water expires on plateau", report.done and absf(_agriculture_bp(ext, 0)) < 0.25
					and absf(_agriculture_bp(ext, 1)) < 0.25)

func _run_all() -> void:
	_check_geography()
	var pack := _focused_catalogs(["valley_farm", "shared_water"])
	var mods: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	mods.erase("ok")
	for skilled in [false, true]:
		check_canal(pack, mods, skilled)
	print("family rain pulse: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))

func check_canal(pack: Dictionary, mods: Dictionary, skilled: bool) -> void:
	var ext := _setup_world(pack.catalog, pack.effect_ir, mods, 2, 740006, "AUTO", [0, 1], [0],
		14, false, PackedStringArray(["tech.gathering", "tech.kingdom_administration"]), 29)
	_bootstrap_multi_cell_founder(ext, pack.catalog, 2, 0, "gathering_ground", "gathering_ground", 220, 220, 80, true)
	var owners := PackedInt64Array()
	for cell in 2:
		var houses: Dictionary = ext.get_family_cell_snapshot(cell, 0, 8)
		_expect("one founder per floodplain", houses.get("total", 0) == 1)
		if houses.get("total", 0) != 1:
			quit(1)
			return
		owners.append(houses.family_handles[0])
	_expect("distinct houses", owners[0] != owners[1])
	var rain: int = ext.register_component(&"cell_weather_precip", 0, 1, false)
	var source_dry := 0.0
	for day in 102:
		# Rain events require a rising edge: a plateau is not another event.
		if skilled and day == 93:
			_expect("valley farming trait command", Skill.grant(ext, pack.catalog, owners[0], "i030_floodplain", day))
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
		if valley.build.rows.is_empty(): break
		var row: Dictionary = valley.build.rows[0]
		var bp := _agriculture_bp(ext, 0)
		var expected: int = Calibration.EXPECTED.valley_farm[0][2][maxi(1, valley.prestige_level) - 1]
		if day == 95: source_dry = _agriculture_bp(ext, 1)
		_expect("water listeners remain live %d" % day, canal.effect_present.count(1) == 2)
		_expect("day %d local valley application" % day, valley.build.get("applied_keys", []).has("family.effect.valley_farm"))
		var water: int = Calibration.EXPECTED.shared_water[0][2][canal.prestige_level - 1]
		var active := day in [96, 97, 99, 100]
		_expect("day %d water ACK is not binding presence or a historical fire" % day,
			canal.build.has("applied_keys") and canal.build.applied_keys.count("family.effect.shared_water") == int(active))
		var factor := 1.0 + (water / 10000.0 if active else 0.0)
		# The two ordinary city modifiers multiply. The separate sector bonus
		# is event-only, even when tier IV water lasts through the next day.
		_expect("day %d valley and water measured %.3f bp" % [day, bp], canal.prestige_level == 4
			and absf(bp - ((10000.0 + expected) * factor - 10000.0)) < 0.3)
		_expect("day %d source water duration" % day,
			absf(_agriculture_bp(ext, 1) - ((10000.0 + source_dry) * factor - 10000.0)) < 0.25)
		_expect("day %d contribution and source" % day, row.floodplain and row.rule_id == "canals"
			and row.water_bp == (300 if pulse else 0) and row.provider == (owners[1] if pulse else 0)
			and row.provider_cell == (1 if pulse else -1))
		var skill := 200 if skilled else 0
		_expect("day %d cultivation %d bp separate from rain" % [day, skill],
			row.skill_bp == skill and row.bonus_bp == skill + (300 if pulse else 0))
