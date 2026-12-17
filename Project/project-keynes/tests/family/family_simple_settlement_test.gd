extends "res://tests/family/family_market_recovery_test.gd"
## Exercise the shipped effect and command. Only the control term is neutralized.

func _run_all() -> void:
	var mods: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	_expect("official modifier catalog compiles", mods.get("ok", false))
	mods.erase("ok")
	for key in ["good_grain_output", "inputs", "extract_coal", "household_clothing",
			"satisfaction_merchant", "trade"]:
		var pack := _single_effect_catalogs("simple_" + key)
		var control := mods.duplicate(true)
		var index: int = control.definition_keys.find("family.city.simple_" + key)
		if _failures: break
		if index < 0:
			_expect("missing definition " + key, false)
			break
		var term: int = control.definition_term_offsets[index]
		control.term_values[term] = 0.0 if control.term_operations[term] == 0 else 1.0
		var before := _measure(pack, control, key)
		var after := _measure(pack, mods, key, key == "inputs")
		print(key, " neutral=", before, " active=", after)
		if before.is_empty() or after.is_empty():
			_expect("settled and bound " + key, false)
			continue
		match key:
			"good_grain_output":
				_expect("grain harvest", before.output > 0 and after.output > before.output)
			"inputs":
				_expect("less input for same output", before.output > 0 and before.output == after.output
					and after.input > 0 and after.input < before.input)
			"extract_coal":
				_expect("less reserve depleted for same output", before.output > 0 and before.output == after.output
					and after.depleted > 0 and after.depleted < before.depleted)
			"household_clothing":
				_expect("fewer physical clothes purchased", after.stock > before.stock)
			"satisfaction_merchant":
				_expect("local merchant bias only", after.bias - before.bias == 400 * 65536 / 10000
					and after.other == before.other)
			"trade":
				_expect("export share binds and freight moves", before.peak > 0 and after.peak > before.peak)
	print("family simple settlement: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures != 0))


func _measure(pack: Dictionary, mods: Dictionary, key: String, check_restore := false) -> Dictionary:
	var cat: Dictionary = pack.catalog
	var ext: Object
	var trade := key == "trade"
	if trade:
		var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
		profile.family_founding_choice_mode = "AUTO"
		# Separate markets, with the exporter in its own capital district.
		profile.market_scope = 1
		profile.trade_max_stock_share_q16 = 16
		var techs := PackedStringArray(["tech.early_trade", "tech.gathering", "tech.wild_flax_collection",
			"tech.fiber_twisting", "tech.stone_tools"])
		ext = _setup_world(cat, pack.effect_ir, mods, 3, 91, "AUTO", [0,1,2], [0], 14, false, techs, 2, profile, 1)
		bootstrap_markets(ext, cat, true, 2500, 300, 0)
	else:
		var building: String = {"extract_coal":"coal_mine", "inputs":"brewery",
			"good_grain_output":"rainfed_wheat_plot"}.get(key, "gathering_ground")
		if cat.building_type_ids.find(building) < 0: return {}
		ext = _setup_world(cat, pack.effect_ir, mods, 2, 720102, "AUTO", [0,1], [0], 14, false, PackedStringArray(), 29)
		_bootstrap_multi_cell_founder(ext, cat, 2, 0, building, building, 220, 220, 80)
	var peak := 0
	for day in (32 if trade else 2):
		var report := _step_day(ext, day)
		if not report.done or report.get("fatal", false) or report.money_error or report.goods_error or report.population_error:
			return {}
		var houses: PackedInt64Array = ext.get_family_cell_snapshot(0, 0, 8).family_handles
		if houses.is_empty(): return {}
		var branch: Dictionary = ext.get_family_branch_effects(houses[0], 0)
		if not branch.build.applied_keys.has("family.effect.simple_" + key): return {}
		if trade:
			for quantity in ext.get_market_cell_snapshot(0).trade_outbound: peak = maxi(peak, quantity)
	if trade: return {"peak":peak}
	if key == "satisfaction_merchant":
		var pop: Dictionary = ext.get_population_cell_snapshot(0)
		var merchant: int = cat.signature_keys.find("merchant|default")
		var result := {}
		for i in pop.handles.size():
			var info: Dictionary = ext.explain_cohort_satisfaction(pop.handles[i])
			result["bias" if pop.signature_ids[i] == merchant else "other"] = info.bias_q16
		return result if result.size() == 2 else {}
	var b: Dictionary = ext.get_building_cell_snapshot(0)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	var g: int = market.good_ids.find("clothing")
	if g < 0 or b.last_output.is_empty(): return {}
	if check_restore: _check_input_restore(ext, pack, mods)
	return {"input":b.last_input[0], "output":b.last_output[0], "depleted":b.last_resource[0], "stock":market.stock[g]}


# Recreate the modifier buckets before the next input estimate on a fresh world.
func _check_input_restore(warm: Object, pack: Dictionary, mods: Dictionary) -> void:
	var saved := _save_economy_chunks(warm)
	var cold := _setup_world(pack.catalog, pack.effect_ir, mods, 2, 720102, "AUTO", [0,1], [0], 14, false, PackedStringArray(), 29)
	_expect("restore input effect", cold.restore_effect_state(warm.capture_effect_state()).get("ok", false)
		and cold.restore_modifier_domain(2, warm.capture_modifier_domain(2)).get("ok", false)
		and saved.get("ok", false) and _restore_economy_chunks(cold, saved.chunks).get("ok", false))
	if _failures: return
	# As in MapRuntimeBridge, reload the map-owned topology after PKEC.
	_capture_family_trade_map(cold, _map_stubs.back().neighbors, PackedByteArray([29, 29]), 29, 10)
	for day in [2, 3]:
		var a := _step_day(warm, day)
		var b := _step_day(cold, day)
		if not a.done or not b.done or a.get("fatal", false) or b.get("fatal", false):
			_expect("settled restored day", false)
			return
		var original: Dictionary = warm.get_building_cell_snapshot(0)
		var loaded: Dictionary = cold.get_building_cell_snapshot(0)
		_expect("restored brewery settles the same on day %d" % day, original.last_input[0] > 0
			and original.last_input == loaded.last_input and original.last_output == loaded.last_output
			and warm.get_economy_state_hash() == cold.get_economy_state_hash()
			and warm.capture_effect_state() == cold.capture_effect_state())
