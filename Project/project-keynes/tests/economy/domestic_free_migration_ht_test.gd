extends SceneTree

## Behavioral regression tests for hierarchical Harris-Todaro domestic free migration:
## 1. Proportional allocation (no winner-take-all): two equidistant domestic vacancy
##    destinations both receive migrants rather than the first absorbing everything.
## 2. Tax-aware expected net income: between two otherwise identical domestic vacancy
##    destinations, the one with higher income tax (lower take-home net income) attracts
##    fewer migrants than the low-tax destination.
## 3. Hierarchical district routing: assigned districts aggregate and route surplus
##    unemployed across district centers using cached distances while uncovered scatter
##    cells remain active independent nodes.
## 4. Strict determinism: running two identical worlds with the same seed and commands
##    yields identical cell populations and state hashes.
## 5. Conservation & employment invariants hold with zero money/goods error.

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryCommandBatchScript = preload("res://scripts/country/country_command_batch.gd")
const DEFAULT_REGIME_CATALOG_PATH := "res://data/country/default_political_regime_catalog.tres"
const DEFAULT_MODIFIER_CATALOG_PATH := "res://data/modifiers/default_modifier_catalog.tres"

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	print("domestic free migration HT: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1


func _run() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		print("[SKIP] DCWorldExt unavailable")
		return
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")

	_test_proportional_split_and_tax_income_preference(compiled, catalog)
	_test_district_routing_with_scatter_node(compiled, catalog)
	_test_determinism_identical_runs(compiled, catalog)
	_test_population_decree_weighting(compiled, catalog)


func _compile_default_regimes() -> Dictionary:
	var regime_catalog: Resource = load(DEFAULT_REGIME_CATALOG_PATH)
	var modifier_catalog: Resource = load(DEFAULT_MODIFIER_CATALOG_PATH)
	if regime_catalog == null or modifier_catalog == null:
		return {"ok": false, "reason": "catalog_load_failed"}
	var compiled_mods: Dictionary = modifier_catalog.compile_native_catalog()
	return regime_catalog.compile_native_catalog({}, compiled_mods)


func _new_ext(catalog: Dictionary, cells: int) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(cells)
	var scalar := PackedFloat32Array()
	scalar.resize(cells)
	scalar.fill(0.5)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(sid, 0, scalar)
	var terrain := PackedByteArray()
	terrain.resize(cells)
	terrain.fill(2)
	var zero_bytes := PackedByteArray()
	zero_bytes.resize(cells)
	zero_bytes.fill(0)
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation",
			&"cell_is_water", &"cell_has_river", &"cell_weather_type", &"cell_cover"]:
		var sid: int = ext.register_component(slot_name, 2, 1, false)
		ext.write_u8_range(sid, 0, terrain if slot_name == &"cell_terrain" else zero_bytes)
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var extra_slots: PackedStringArray = catalog.building_resource_extra_slots
	var zeros := PackedFloat32Array()
	zeros.resize(cells)
	zeros.fill(0.0)
	for i in range(reserve_slots.size()):
		var reserve_sid: int = ext.register_component(StringName(reserve_slots[i]), 0, 1, false)
		var extra_sid: int = ext.register_component(StringName(extra_slots[i]), 0, 1, false)
		ext.write_f32_range(reserve_sid, 0, zeros)
		ext.write_f32_range(extra_sid, 0, zeros)
	return ext


func _capture_star_topology(ext: Object, n: int) -> void:
	# Cell 0 connected directly to all other cells (1..min(6,n-1)) for equidistant checks,
	# and chained beyond that.
	var neighbors := PackedInt32Array()
	neighbors.resize(n * 6)
	neighbors.fill(-1)
	var direct := mini(6, n - 1)
	for i in range(1, direct + 1):
		var edge := i - 1
		var opp := (edge + 3) % 6
		neighbors[0 * 6 + edge] = i
		neighbors[i * 6 + opp] = 0
	for i in range(direct + 1, n):
		neighbors[(i - 1) * 6 + 0] = i
		neighbors[i * 6 + 3] = i - 1
	var terrain := PackedByteArray()
	terrain.resize(n)
	terrain.fill(2)
	var passable := PackedByteArray()
	var costs := PackedInt32Array()
	passable.resize(256)
	costs.resize(256)
	passable[2] = 1
	costs[2] = 10
	ext.capture_economy_trade_topology(neighbors, terrain, passable, costs, 1)


func _setup_world(compiled: Dictionary, catalog: Dictionary, seed: int,
		n: int, cell_specs: Array, create_districts: bool = false,
		district_tax_high_cell: int = -1,
		district_decree_cell: int = -1,
		district_decree_value: int = 0) -> Object:
	var ext := _new_ext(catalog, n)
	var regime_native := _compile_default_regimes()
	var country_catalog := catalog.duplicate(true)
	for rkey in [
		"political_regime_ids",
		"political_regime_capability_bits",
		"political_regime_required_technology_ids",
		"political_regime_slot_ids",
		"political_regime_slot_default_indices",
		"political_regime_law_slot_indices",
		"political_regime_incompatible_offsets",
		"political_regime_incompatible_ids",
		"political_regime_catalog_hash",
	]:
		country_catalog[rkey] = regime_native[rkey]
	var start_techs: PackedStringArray = compiled.technology_ids
	var ccfg: Dictionary = ext.configure_country(
		country_catalog, {
			"country_runtime_mode": "ACTIVE",
			"starting_technology_ids": start_techs,
		}, n, seed)
	_expect("configure_country ok (seed %d)" % seed, bool(ccfg.get("ok", false)))
	var owned := PackedInt32Array()
	for i in range(n):
		owned.append(i)
	var water := PackedByteArray()
	water.resize(n)
	water.fill(0)
	var cboot: Dictionary = ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.a"]),
		"country_names": PackedStringArray(["自由国"]),
		"regime_ids": PackedStringArray(["subsidized_construction,free_movement,investment_ban,district_decrees"]),
		"territory_offsets": PackedInt32Array([0, n]),
		"territory_cells": owned,
	}, water)
	_expect("bootstrap_country ok (seed %d)" % seed, bool(cboot.get("ok", false)))

	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 2
	profile.market_runtime_mode = "ACTIVE"
	profile.trade_runtime_mode = "ACTIVE"
	profile.worker_enabled = false
	var ecfg: Dictionary = ext.configure_economy(catalog, profile, n, seed)
	_expect("configure_economy ok (seed %d)" % seed, bool(ecfg.get("ok", false)))
	_capture_star_topology(ext, n)

	var goods: PackedStringArray = compiled.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(30000000)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int((compiled.good_default_price as PackedInt32Array)[g])

	var signatures: PackedStringArray = compiled.signature_keys
	var merchant := signatures.find("merchant|default")
	var artisan := signatures.find("artisan|default")
	var unemployed := signatures.find("unemployed|default")
	var btypes: PackedStringArray = compiled.building_type_ids
	var workshop := btypes.find("iron_tool_workshop")

	var cells_arr := PackedInt32Array()
	var sigs_arr := PackedInt32Array()
	var pops_arr := PackedInt64Array()
	var funds_arr := PackedInt64Array()
	for spec in cell_specs:
		var c: int = int(spec["cell"])
		if int(spec.get("merchant", 10)) > 0:
			cells_arr.append(c)
			sigs_arr.append(merchant)
			pops_arr.append(int(spec.get("merchant", 10)))
			funds_arr.append(50000000)
		if int(spec.get("unemployed", 0)) > 0:
			cells_arr.append(c)
			sigs_arr.append(unemployed)
			pops_arr.append(int(spec["unemployed"]))
			funds_arr.append(30000000)
		if int(spec.get("artisan", 0)) > 0:
			cells_arr.append(c)
			sigs_arr.append(artisan)
			pops_arr.append(int(spec["artisan"]))
			funds_arr.append(50000000)

	var eboot: Dictionary = ext.bootstrap_economy({
		"cell_indices": cells_arr,
		"signature_ids": sigs_arr,
		"population": pops_arr,
		"funds": funds_arr,
	}, {"stock": stock, "price": prices})
	_expect("bootstrap_economy ok (seed %d)" % seed, bool(eboot.get("ok", false)))

	var opcodes := PackedInt32Array()
	var eff_days := PackedInt64Array()
	var seqs := PackedInt64Array()
	var handles := PackedInt64Array()
	var i32_0 := PackedInt32Array()
	var i32_1 := PackedInt32Array()
	var i64_0 := PackedInt64Array()
	var i64_1 := PackedInt64Array()
	var seq := 1
	for spec in cell_specs:
		var bcount := int(spec.get("workshops", 0))
		if bcount <= 0:
			continue
		var c := int(spec["cell"])
		var snap: Dictionary = ext.get_population_cell_snapshot(c)
		var owner := 0
		opcodes.append(46) # COMMAND_GM_ADJUST_BUILDING (immediate set)
		eff_days.append(0)
		seqs.append(seq)
		handles.append(0)
		i32_0.append(c)
		i32_1.append(workshop)
		i64_0.append(bcount)
		i64_1.append(1)
		seq += 1
	if not opcodes.is_empty():
		var build_res: Dictionary = ext.queue_gm_economy_commands({
			"opcodes": opcodes,
			"effective_days": eff_days,
			"sequences": seqs,
			"target_handles": handles,
			"i32_0": i32_0,
			"i32_1": i32_1,
			"i64_0": i64_0,
			"i64_1": i64_1,
		})
		_expect("workshop build commands accepted (seed %d)" % seed, bool(build_res.get("ok", false)))

	if create_districts or district_tax_high_cell >= 0 or district_decree_cell >= 0:
		var handle_a := int(ext.get_country_cell_summary(0).get("country_handle", 0))
		var cmds: Array[Dictionary] = []
		var cseq := 1
		if district_tax_high_cell >= 0:
			cmds.append({
				"opcode": 15,
				"effective_day": 0,
				"sequence": cseq,
				"target_handle": handle_a,
				"cell": district_tax_high_cell,
				"tax_kind": 0,
				"tax_rate_basis_points": 8000,
				"tax_assessment_mode": 0,
			})
			cseq += 1
		if create_districts:
			for c in range(1, mini(3, n)):
				cmds.append({"opcode": 29, "effective_day": 0, "sequence": cseq,
					"target_handle": handle_a, "cell": c})
				cseq += 1
		if not cmds.is_empty():
			var csub: Dictionary = ext.submit_country_commands(CountryCommandBatchScript.pack(cmds, true, 0))
			_expect("country setup commands accepted (seed %d)" % seed, bool(csub.get("ok", false)))
	return ext


func _step_days(ext: Object, days: int, start_day: int = 0) -> Dictionary:
	var last_report: Dictionary = {}
	for offset in range(days):
		var day := start_day + offset
		ext.run_country_slice({"day_index": day})
		last_report = ext.run_economy_slice({"day_index": day})
		for _continuation in range(64):
			if bool(last_report.get("done", false)):
				break
			last_report = ext.run_economy_slice({"day_index": day})
	return last_report


func _cell_pop(ext: Object, cell: int) -> int:
	return int(ext.get_population_cell_snapshot(cell).get("population", 0))


func _test_proportional_split_and_tax_income_preference(
		compiled: Dictionary, catalog: Dictionary) -> void:
	# Cell 0: 400 unemployed surplus.
	# Cell 1 & Cell 2: equidistant (1 hop), identical 4 workshops each.
	# Expect BOTH to receive migrants (no winner-take-all).
	var ext := _setup_world(compiled, catalog, 9101, 3, [
		{"cell": 0, "merchant": 10, "unemployed": 400},
		{"cell": 1, "merchant": 10, "artisan": 5, "workshops": 4},
		{"cell": 2, "merchant": 10, "artisan": 5, "workshops": 4},
	])
	var p0_before := _cell_pop(ext, 0)
	var p1_before := _cell_pop(ext, 1)
	var p2_before := _cell_pop(ext, 2)
	var rep := _step_days(ext, 6)
	_expect("proportional split commits with exact conservation",
		bool(rep.get("done", false)) and not bool(rep.get("fatal", false))
		and int(rep.get("goods_error", 1)) == 0 and int(rep.get("money_error", 1)) == 0)
	var p0_after := _cell_pop(ext, 0)
	var p1_after := _cell_pop(ext, 1)
	var p2_after := _cell_pop(ext, 2)
	var g1 := p1_after - p1_before
	var g2 := p2_after - p2_before
	_expect("source lost population (%d -> %d)" % [p0_before, p0_after], p0_after < p0_before)
	_expect("BOTH equidistant destinations gained migrants (d1=+%d, d2=+%d)" % [g1, g2],
		g1 > 0 and g2 > 0)
	_expect("proportional split stays balanced for identical targets (d1=+%d, d2=+%d)" % [g1, g2],
		absi(g1 - g2) <= 2)

	# Tax-aware expected net income: cell 2 gets 80% income tax, cell 1 stays untaxed.
	var taxed := _setup_world(compiled, catalog, 9105, 3, [
		{"cell": 0, "merchant": 10, "unemployed": 400},
		{"cell": 1, "merchant": 10, "artisan": 5, "workshops": 10},
		{"cell": 2, "merchant": 10, "artisan": 5, "workshops": 10},
	], false, 2)
	var tp1_b := _cell_pop(taxed, 1)
	var tp2_b := _cell_pop(taxed, 2)
	var trep := _step_days(taxed, 16)
	_expect("tax-aware world commits with exact conservation",
		bool(trep.get("done", false)) and not bool(trep.get("fatal", false))
		and int(trep.get("goods_error", 1)) == 0 and int(trep.get("money_error", 1)) == 0)
	var tg1 := _cell_pop(taxed, 1) - tp1_b
	var tg2 := _cell_pop(taxed, 2) - tp2_b
	_expect("low-tax higher-net-income cell attracts more than 80%% income-tax cell (low=+%d, high=+%d)" % [tg1, tg2],
		tg1 > tg2 and tg2 >= 0)


func _test_district_routing_with_scatter_node(
		compiled: Dictionary, catalog: Dictionary) -> void:
	# Cell 0: surplus source (400 unemployed)
	# Cell 1 & 2: assigned district centers with workshops
	# Cell 3: uncovered scatter cell with workshops (1 hop from 0)
	var ext := _setup_world(compiled, catalog, 9102, 4, [
		{"cell": 0, "merchant": 10, "unemployed": 400},
		{"cell": 1, "merchant": 10, "artisan": 5, "workshops": 4},
		{"cell": 2, "merchant": 10, "artisan": 5, "workshops": 4},
		{"cell": 3, "merchant": 10, "artisan": 5, "workshops": 4},
	], true)
	var p1_b := _cell_pop(ext, 1)
	var p2_b := _cell_pop(ext, 2)
	var p3_b := _cell_pop(ext, 3)
	var rep := _step_days(ext, 6)
	_expect("district+scatter world commits with exact conservation",
		bool(rep.get("done", false)) and not bool(rep.get("fatal", false))
		and int(rep.get("goods_error", 1)) == 0 and int(rep.get("money_error", 1)) == 0)
	var g1 := _cell_pop(ext, 1) - p1_b
	var g2 := _cell_pop(ext, 2) - p2_b
	var g3 := _cell_pop(ext, 3) - p3_b
	_expect("district and scatter destinations all attract migrants (d1=+%d, d2=+%d, d3=+%d)" % [g1, g2, g3],
		g1 > 0 and g2 > 0 and g3 > 0)


func _test_determinism_identical_runs(
		compiled: Dictionary, catalog: Dictionary) -> void:
	var specs := [
		{"cell": 0, "merchant": 10, "unemployed": 300},
		{"cell": 1, "merchant": 10, "artisan": 5, "workshops": 3},
		{"cell": 2, "merchant": 10, "artisan": 5, "workshops": 5},
	]
	var a := _setup_world(compiled, catalog, 9103, 3, specs)
	var b := _setup_world(compiled, catalog, 9103, 3, specs)
	var ra := _step_days(a, 8)
	var rb := _step_days(b, 8)
	_expect("determinism run A commits cleanly", bool(ra.get("done", false)) and not bool(ra.get("fatal", false)))
	_expect("determinism run B commits cleanly", bool(rb.get("done", false)) and not bool(rb.get("fatal", false)))
	var same_pops := (_cell_pop(a, 0) == _cell_pop(b, 0)
		and _cell_pop(a, 1) == _cell_pop(b, 1)
		and _cell_pop(a, 2) == _cell_pop(b, 2))
	_expect("identical inputs yield identical cell populations", same_pops)
	_expect("identical inputs yield identical economy state hash",
		int(a.get_economy_state_hash()) == int(b.get_economy_state_hash()))


func _test_population_decree_weighting(
		compiled: Dictionary, catalog: Dictionary) -> void:
	# Verify higher-income-opportunity (more workshops/deficit) still receives >= smaller target
	# under identical distance and tax conditions.
	var ext := _setup_world(compiled, catalog, 9104, 3, [
		{"cell": 0, "merchant": 10, "unemployed": 400},
		{"cell": 1, "merchant": 10, "artisan": 5, "workshops": 1},
		{"cell": 2, "merchant": 10, "artisan": 5, "workshops": 6},
	])
	var p1_b := _cell_pop(ext, 1)
	var p2_b := _cell_pop(ext, 2)
	var rep := _step_days(ext, 6)
	_expect("capacity weighting commits cleanly",
		bool(rep.get("done", false)) and not bool(rep.get("fatal", false))
		and int(rep.get("goods_error", 1)) == 0 and int(rep.get("money_error", 1)) == 0)
	var g1 := _cell_pop(ext, 1) - p1_b
	var g2 := _cell_pop(ext, 2) - p2_b
	_expect("larger vacancy destination absorbs more than smaller (small=+%d, large=+%d)" % [g1, g2],
		g2 > g1 and g1 >= 0)
