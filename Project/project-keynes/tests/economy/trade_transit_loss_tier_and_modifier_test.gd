extends SceneTree

# Verification for per-good intrinsic transit loss factors, semantic-tag groups,
# and country / tag / good loss modifiers on same-day trade settlement.
#
# Uses a two-country line world and reads exact shipped/delivered counts from
# `get_country_trade_snapshot` (export_quantity vs import_quantity), avoiding
# any noise from local household consumption in the endpoint markets.

const EconomyCatalog = preload("res://scripts/economy/economy_catalog.gd")
const GoodProfileRegistry = preload("res://scripts/data/good_profile_registry.gd")
const TechnologyNetworkPresentation = preload("res://scripts/technology/technology_network_presentation.gd")

const Q16_ONE := 65536
const TEST_CELLS := 13
const TEST_STEP_COST := 10
const TEST_ROUTE_COST := (TEST_CELLS - 1) * TEST_STEP_COST # 120
const TEST_SPEED_COST_PER_DAY := 4
const TEST_HALF_LIFE := TEST_SPEED_COST_PER_DAY * 25 # 100

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	print("trade transit loss tier and modifier test: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(label: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if ok:
		print("  [PASS] %s" % label)
	else:
		_failures += 1
		if detail.is_empty():
			print("  [FAIL] %s" % label)
		else:
			print("  [FAIL] %s (%s)" % [label, detail])


func _expected_eta(loss_mult_q16: int) -> float:
	if loss_mult_q16 <= 0:
		return 1.0
	var effective_route_cost := int((TEST_ROUTE_COST * loss_mult_q16) / Q16_ONE)
	var eta_q16 := int((TEST_HALF_LIFE * Q16_ONE) / maxi(1, TEST_HALF_LIFE + effective_route_cost))
	return float(eta_q16) / float(Q16_ONE)


func _run() -> void:
	var compiled: Dictionary = EconomyCatalog.compile_native_catalog()
	_expect("economy catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")

	var goods: PackedStringArray = catalog.good_ids
	var meat := goods.find("meat")
	var fish := goods.find("fish")
	var vegetables := goods.find("vegetables")
	var grain := goods.find("grain")
	var rice_grain := goods.find("rice_grain")
	var potatoes := goods.find("potatoes")
	var iron_ore := goods.find("iron_ore")
	var coal := goods.find("coal")
	var steel := goods.find("steel")
	var pottery := goods.find("pottery")
	var salt := goods.find("salt")
	var beverages := goods.find("beverages")
	var cloth := goods.find("cloth")
	var clothing := goods.find("clothing")
	var tools := goods.find("tools")
	var pharmaceuticals := goods.find("pharmaceuticals")
	_expect("representative goods exist",
		meat >= 0 and fish >= 0 and vegetables >= 0 and
		grain >= 0 and rice_grain >= 0 and potatoes >= 0 and
		iron_ore >= 0 and coal >= 0 and steel >= 0 and
		pottery >= 0 and salt >= 0 and beverages >= 0 and
		cloth >= 0 and clothing >= 0 and tools >= 0 and pharmaceuticals >= 0)
	if meat < 0 or pottery < 0 or salt < 0 or iron_ore < 0 or grain < 0 or beverages < 0 or cloth < 0 or clothing < 0 or tools < 0 or pharmaceuticals < 0:
		return

	# Check authored catalog values & semantic tags.
	var loss_factors: PackedInt32Array = catalog.get("good_transit_loss_factor_q16", PackedInt32Array())
	_expect("catalog exports intrinsic good_transit_loss_factor_q16 tiers",
		loss_factors.size() == goods.size() and
		loss_factors[meat] == 98304 and loss_factors[fish] == 98304 and loss_factors[vegetables] == 98304 and
		loss_factors[pottery] == 81920 and loss_factors[beverages] == 81920 and
		loss_factors[grain] == Q16_ONE and loss_factors[rice_grain] == Q16_ONE and loss_factors[potatoes] == Q16_ONE and
		loss_factors[cloth] == Q16_ONE and
		loss_factors[salt] == 55706 and loss_factors[tools] == 49152 and
		loss_factors[iron_ore] == 32768 and loss_factors[coal] == 32768 and loss_factors[steel] == 32768,
		"meat=%d pottery=%d grain=%d salt=%d tools=%d iron=%d" % [
			loss_factors[meat], loss_factors[pottery], loss_factors[grain],
			loss_factors[salt], loss_factors[tools], loss_factors[iron_ore]])

	var tag_offsets: PackedInt32Array = catalog.get("good_semantic_tag_offsets", PackedInt32Array())
	var tag_values: PackedStringArray = catalog.get("good_semantic_tags", PackedStringArray())
	_expect("catalog exports semantic_tags for all seven tiers plus dual-tagged pharmaceuticals",
		_good_tags(tag_offsets, tag_values, meat) == PackedStringArray(["perishable"]) and
		_good_tags(tag_offsets, tag_values, grain) == PackedStringArray(["staple_bulk"]) and
		_good_tags(tag_offsets, tag_values, iron_ore) == PackedStringArray(["durable_bulk"]) and
		_good_tags(tag_offsets, tag_values, pottery) == PackedStringArray(["fragile"]) and
		_good_tags(tag_offsets, tag_values, beverages) == PackedStringArray(["liquid_volatile"]) and
		_good_tags(tag_offsets, tag_values, cloth) == PackedStringArray(["soft_goods"]) and
		_good_tags(tag_offsets, tag_values, tools) == PackedStringArray(["manufactured_durable"]) and
		_good_tags(tag_offsets, tag_values, pharmaceuticals) == PackedStringArray(["fragile", "perishable"]))

	var mod_ir := _build_test_modifier_catalog()
	_expect("modifier catalog with test loss definitions compiles", bool(mod_ir.get("ok", false)))
	if not bool(mod_ir.get("ok", false)):
		return
	mod_ir.erase("ok")

	# Case 1: Intrinsic base loss ordering matches exact formula on identical route cost.
	var meat_base := _run_loss_case(catalog, mod_ir, meat, [], [], 9101)
	var pottery_base := _run_loss_case(catalog, mod_ir, pottery, [], [], 9102)
	var clothing_base := _run_loss_case(catalog, mod_ir, clothing, [], [], 9103)

	# Build a durable-bulk variant of salt to verify < 1.0 base loss with active household demand.
	var durable_catalog := catalog.duplicate(true)
	var durable_losses: PackedInt32Array = durable_catalog.good_transit_loss_factor_q16
	durable_losses[salt] = 32768 # 0.5x
	durable_catalog.good_transit_loss_factor_q16 = durable_losses
	var durable_salt := _run_loss_case(durable_catalog, mod_ir, salt, [], [], 9104)

	_expect("baseline cases trade and conserve goods/money",
		_is_valid_conserved(meat_base) and _is_valid_conserved(pottery_base) and
		_is_valid_conserved(clothing_base) and _is_valid_conserved(durable_salt))
	_expect("intrinsic ordering: meat (1.5x) > pottery (1.25x) > clothing (1.0x) > durable (0.5x)",
		absf(float(meat_base.ratio) - _expected_eta(98304)) < 0.0001 and
		absf(float(pottery_base.ratio) - _expected_eta(81920)) < 0.0001 and
		absf(float(clothing_base.ratio) - _expected_eta(65536)) < 0.0001 and
		absf(float(durable_salt.ratio) - _expected_eta(32768)) < 0.0001,
		"meat=%.6f(exp %.6f) pottery=%.6f(exp %.6f) clothing=%.6f(exp %.6f) durable=%.6f(exp %.6f)" % [
			float(meat_base.ratio), _expected_eta(98304),
			float(pottery_base.ratio), _expected_eta(81920),
			float(clothing_base.ratio), _expected_eta(65536),
			float(durable_salt.ratio), _expected_eta(32768)])

	# Case 2: Single-sided country averaging, tag modifier, per-good modifier, and multiplicative stacking.
	var meat_one_side := _run_loss_case(catalog, mod_ir, meat, ["test.loss.global.half"], [], 9110)
	var meat_global := _run_loss_case(catalog, mod_ir, meat, ["test.loss.global.half"], ["test.loss.global.half"], 9111)
	var meat_tag := _run_loss_case(catalog, mod_ir, meat, ["test.loss.tag.perishable.half"], ["test.loss.tag.perishable.half"], 9112)
	var meat_good := _run_loss_case(catalog, mod_ir, meat, ["test.loss.good.meat.half"], ["test.loss.good.meat.half"], 9113)
	var meat_stacked := _run_loss_case(catalog, mod_ir, meat, [
		"test.loss.global.half", "test.loss.tag.perishable.half", "test.loss.good.meat.half"
	], [
		"test.loss.global.half", "test.loss.tag.perishable.half", "test.loss.good.meat.half"
	], 9114)
	var clothing_unaffected := _run_loss_case(catalog, mod_ir, clothing, ["test.loss.tag.perishable.half"], ["test.loss.tag.perishable.half"], 9115)

	_expect("one-sided global 0.5x averages with 1.0x to 0.75x on meat",
		_is_valid_conserved(meat_one_side) and
		absf(float(meat_one_side.ratio) - _expected_eta(73728)) < 0.0001,
		"actual=%.6f exp=%.6f" % [float(meat_one_side.ratio), _expected_eta(73728)])
	_expect("two-sided global 0.5x matches formula on meat",
		_is_valid_conserved(meat_global) and
		absf(float(meat_global.ratio) - _expected_eta(49152)) < 0.0001,
		"actual=%.6f exp=%.6f" % [float(meat_global.ratio), _expected_eta(49152)])
	_expect("perishable semantic-tag 0.5x matches formula on meat",
		_is_valid_conserved(meat_tag) and
		absf(float(meat_tag.ratio) - _expected_eta(49152)) < 0.0001,
		"actual=%.6f exp=%.6f" % [float(meat_tag.ratio), _expected_eta(49152)])
	_expect("per-good 0.5x matches formula on meat",
		_is_valid_conserved(meat_good) and
		absf(float(meat_good.ratio) - _expected_eta(49152)) < 0.0001,
		"actual=%.6f exp=%.6f" % [float(meat_good.ratio), _expected_eta(49152)])
	_expect("all three layers stack multiplicatively (0.5^3 = 0.125x)",
		_is_valid_conserved(meat_stacked) and
		absf(float(meat_stacked.ratio) - _expected_eta(12288)) < 0.0001,
		"actual=%.6f exp=%.6f" % [float(meat_stacked.ratio), _expected_eta(12288)])
	_expect("perishable tag modifier does not affect soft_goods clothing",
		_is_valid_conserved(clothing_unaffected) and
		absf(float(clothing_unaffected.ratio) - float(clothing_base.ratio)) < 0.0001,
		"base=%.4f with_perishable=%.4f" % [float(clothing_base.ratio), float(clothing_unaffected.ratio)])

	# Case 3: Zero loss multiplier yields exact 100% delivery without division-by-zero or conservation error.
	var meat_zero := _run_loss_case(catalog, mod_ir, meat, ["test.loss.global.zero"], ["test.loss.global.zero"], 9121)
	_expect("zero loss modifier achieves exact 100% delivery and conserves goods/money",
		_is_valid_conserved(meat_zero) and int(meat_zero.exported) == int(meat_zero.imported),
		"exported=%d imported=%d" % [int(meat_zero.exported), int(meat_zero.imported)])

	# Case 4: Validation gates refuse malformed tags, out-of-range loss factors,
	# and mismatched tag offsets; technology presentation labels all 3 layers cleanly.
	_expect("GoodProfileRegistry rejects malformed semantic tags",
		GoodProfileRegistry._is_valid_semantic_tag("perishable") and
		GoodProfileRegistry._is_valid_semantic_tag("tier_2_bulk") and
		not GoodProfileRegistry._is_valid_semantic_tag("") and
		not GoodProfileRegistry._is_valid_semantic_tag("bad.tag") and
		not GoodProfileRegistry._is_valid_semantic_tag("BadTag") and
		not GoodProfileRegistry._is_valid_semantic_tag("bad tag"))

	var bad_neg := catalog.duplicate(true)
	var neg_factors: PackedInt32Array = bad_neg.good_transit_loss_factor_q16.duplicate()
	neg_factors[meat] = -1
	bad_neg.good_transit_loss_factor_q16 = neg_factors
	var neg_res: Dictionary = _new_ext(bad_neg, 4).configure_economy(bad_neg, {}, 4, 9130)
	_expect("native compile_catalog refuses negative transit_loss_factor_q16",
		not bool(neg_res.get("ok", true)), str(neg_res))

	var bad_high := catalog.duplicate(true)
	var high_factors: PackedInt32Array = bad_high.good_transit_loss_factor_q16.duplicate()
	high_factors[meat] = 524289
	bad_high.good_transit_loss_factor_q16 = high_factors
	var high_res: Dictionary = _new_ext(bad_high, 4).configure_economy(bad_high, {}, 4, 9131)
	_expect("native compile_catalog refuses >8.0 transit_loss_factor_q16",
		not bool(high_res.get("ok", true)), str(high_res))

	var bad_tags := catalog.duplicate(true)
	bad_tags.good_semantic_tag_offsets = PackedInt32Array()
	bad_tags.good_semantic_tags = PackedStringArray(["perishable"])
	var tags_res: Dictionary = _new_ext(bad_tags, 4).configure_economy(bad_tags, {}, 4, 9132)
	_expect("native compile_catalog refuses non-empty tags with empty offsets",
		not bool(tags_res.get("ok", true)), str(tags_res))

	_expect("technology presentation formats all three trade loss layers",
		TechnologyNetworkPresentation.modifier_effect_subject({"stat": "country.trade.loss_factor"}) == "贸易运输损耗" and
		TechnologyNetworkPresentation.modifier_effect_subject({"stat": "country.trade.loss_tag.perishable_factor"}) == "生鲜易腐品运输损耗" and
		TechnologyNetworkPresentation.modifier_effect_subject({"stat": "country.trade.good.meat.loss_factor"}) == "商品「肉类」运输损耗",
		"global=%s tag=%s good=%s" % [
			TechnologyNetworkPresentation.modifier_effect_subject({"stat": "country.trade.loss_factor"}),
			TechnologyNetworkPresentation.modifier_effect_subject({"stat": "country.trade.loss_tag.perishable_factor"}),
			TechnologyNetworkPresentation.modifier_effect_subject({"stat": "country.trade.good.meat.loss_factor"}),
		])


func _good_tags(offsets: PackedInt32Array, values: PackedStringArray, good_idx: int) -> PackedStringArray:
	var out := PackedStringArray()
	if good_idx < 0 or good_idx + 1 >= offsets.size():
		return out
	for i in range(offsets[good_idx], offsets[good_idx + 1]):
		out.append(values[i])
	return out


func _is_valid_conserved(res: Dictionary) -> bool:
	return int(res.get("exported", 0)) > 0 and \
		int(res.get("imported", 0)) > 0 and \
		int(res.get("goods_error", 1)) == 0 and \
		int(res.get("money_error", 1)) == 0


func _build_test_modifier_catalog() -> Dictionary:
	var mod_catalog = load("res://data/modifiers/default_modifier_catalog.tres")
	if mod_catalog == null:
		return {"ok": false, "reason": "missing default_modifier_catalog.tres"}
	var compiled: Dictionary = mod_catalog.compile_native_catalog()
	if not bool(compiled.get("ok", false)):
		return compiled
	var ir := compiled.duplicate(true)
	var stat_keys: PackedStringArray = ir.stat_keys
	var def_keys: PackedStringArray = ir.definition_keys
	var def_versions: PackedInt32Array = ir.definition_versions
	var def_domains: PackedInt32Array = ir.definition_domains
	var def_policies: PackedInt32Array = ir.definition_policies
	var def_max_stacks: PackedInt32Array = ir.definition_max_stacks
	var def_durations: PackedInt32Array = ir.definition_default_duration
	var def_offsets: PackedInt32Array = ir.definition_term_offsets
	var term_stats: PackedInt32Array = ir.term_stat_ids
	var term_ops: PackedInt32Array = ir.term_operations
	var term_values: PackedFloat64Array = ir.term_values

	var defs := [
		["test.loss.global.half", "country.trade.loss_factor", 0.5],
		["test.loss.global.zero", "country.trade.loss_factor", 0.0],
		["test.loss.tag.perishable.half", "country.trade.loss_tag.perishable_factor", 0.5],
		["test.loss.good.meat.half", "country.trade.good.meat.loss_factor", 0.5],
	]
	for entry in defs:
		var stat_id := stat_keys.find(String(entry[1]))
		if stat_id < 0:
			return {"ok": false, "reason": "missing stat key: %s" % String(entry[1])}
		def_keys.append(String(entry[0]))
		def_versions.append(1)
		def_domains.append(1)
		def_policies.append(1)
		def_max_stacks.append(1)
		def_durations.append(-1)
		term_stats.append(stat_id)
		term_ops.append(2) # MULTIPLY
		term_values.append(float(entry[2]))
		def_offsets.append(term_values.size())

	ir.definition_keys = def_keys
	ir.definition_versions = def_versions
	ir.definition_domains = def_domains
	ir.definition_policies = def_policies
	ir.definition_max_stacks = def_max_stacks
	ir.definition_default_duration = def_durations
	ir.definition_term_offsets = def_offsets
	ir.term_stat_ids = term_stats
	ir.term_operations = term_ops
	ir.term_values = term_values
	return ir


func _apply_defs(ext: Object, country_handle: int, def_keys: Array, seq_base: int) -> void:
	for i in range(def_keys.size()):
		var submitted: Dictionary = ext.submit_modifier_commands({
			"protocol_version": 2,
			"opcodes": PackedInt32Array([1]),
			"producer_ids": PackedInt32Array([201]),
			"sequences": PackedInt64Array([seq_base + i]),
			"effective_days": PackedInt64Array([0]),
			"definition_keys": PackedStringArray([String(def_keys[i])]),
			"domains": PackedInt32Array([1]),
			"scopes": PackedInt32Array([2]),
			"entity_handles": PackedInt64Array([country_handle]),
			"group_handles": PackedInt64Array([0]),
			"source_types": PackedInt64Array([0x54455354]),
			"source_ids": PackedInt64Array([seq_base + i]),
			"duration_days": PackedInt32Array([-1]),
			"stacks": PackedInt32Array([1]),
			"magnitude_q16": PackedInt32Array([Q16_ONE]),
			"modifier_handles": PackedInt64Array([0]),
		})
		if not bool(submitted.get("ok", false)):
			push_error("submit_modifier_commands failed: %s" % str(submitted))


func _run_loss_case(
		catalog: Dictionary, mod_ir: Dictionary,
		good_idx: int, src_defs: Array, dst_defs: Array, seed: int) -> Dictionary:
	var ext := _new_ext(catalog, TEST_CELLS)
	var mod_ok: Dictionary = ext.configure_modifiers(mod_ir, TEST_CELLS)
	if not bool(mod_ok.get("ok", false)):
		push_error("configure_modifiers failed: %s" % str(mod_ok))
		return {}
	var tech_ids: PackedStringArray = catalog.get("technology_ids", PackedStringArray())
	ext.configure_country(
		catalog, {"country_runtime_mode": "ACTIVE", "starting_technology_ids": tech_ids},
		TEST_CELLS, seed)
	var water := PackedByteArray()
	water.resize(TEST_CELLS)
	water.fill(0)
	var alpha_cells := PackedInt32Array([0])
	var beta_cells := PackedInt32Array()
	for i in range(1, TEST_CELLS):
		beta_cells.append(i)
	var all_cells := PackedInt32Array()
	all_cells.append_array(alpha_cells)
	all_cells.append_array(beta_cells)
	ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.alpha", "country.beta"]),
		"country_names": PackedStringArray(["Alpha", "Beta"]),
		"country_cash": PackedInt64Array([500000000, 500000000]),
		"territory_offsets": PackedInt32Array([0, alpha_cells.size(), all_cells.size()]),
		"territory_cells": all_cells,
		"capital_cells": PackedInt32Array([0, TEST_CELLS - 1]),
	}, water)

	var alpha_handle := int(ext.get_country_cell_summary(0).get("country_handle", 0))
	var beta_handle := int(ext.get_country_cell_summary(TEST_CELLS - 1).get("country_handle", 0))
	_apply_defs(ext, alpha_handle, src_defs, 1)
	_apply_defs(ext, beta_handle, dst_defs, 100)
	ext.run_modifier_daily(0)

	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_scope = WorldDifficulty.MarketScope.ADMIN_DISTRICT
	profile.market_cycle_days = 2
	profile.market_runtime_mode = "ACTIVE"
	profile.building_runtime_mode = "ACTIVE"
	profile.trade_runtime_mode = "ACTIVE"
	profile.economy_cadence_force_market_days = 1
	profile.economy_cadence_force_slow_days = 2
	profile.economy_cadence_force_investment_days = 9999
	profile.investment_review_days = 9999
	profile.trade_signal_pairs_per_slice = 1048576
	profile.trade_route_searches_per_slice = 64
	profile.trade_max_route_expansions = 1024
	profile.trade_capacity_per_merchant_q16 = 67108864
	profile.trade_min_margin_q16 = 3277
	profile.trade_speed_cost_per_day = TEST_SPEED_COST_PER_DAY
	ext.configure_economy(catalog, profile, TEST_CELLS, seed)
	_capture_line_trade_topology(ext, TEST_CELLS, TEST_STEP_COST)

	var goods: PackedStringArray = catalog.good_ids
	var signatures: PackedStringArray = catalog.signature_keys
	var merchant := signatures.find("merchant|default")
	var worker := signatures.find("unemployed|default")
	var good_count := goods.size()
	var base_prices: PackedInt32Array = catalog.good_default_price
	var staples := goods.find("prepared_staples")
	var clothing := goods.find("clothing")

	var stock := PackedInt64Array()
	var prices := PackedInt32Array()
	stock.resize(TEST_CELLS * good_count)
	prices.resize(TEST_CELLS * good_count)
	for c in range(TEST_CELLS):
		for g in range(good_count):
			prices[c * good_count + g] = base_prices[g]
			stock[c * good_count + g] = 0
		if staples >= 0:
			stock[c * good_count + staples] = 5000000
		if clothing >= 0:
			stock[c * good_count + clothing] = 5000000

	var dst := TEST_CELLS - 1
	stock[0 * good_count + good_idx] = 50000000
	prices[0 * good_count + good_idx] = maxi(1000, int(base_prices[good_idx] / 4))
	stock[dst * good_count + good_idx] = 0
	prices[dst * good_count + good_idx] = int(base_prices[good_idx] * 25)

	ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, dst, dst]),
		"signature_ids": PackedInt32Array([merchant, merchant, worker]),
		"population": PackedInt64Array([200, 200, 500]),
		"funds": PackedInt64Array([500000000, 800000000, 300000000]),
	}, {"stock": stock, "price": prices})

	var last_report: Dictionary = {}
	for day in range(6):
		_advance_day(ext, day)
		last_report = ext.get_economy_report()

	var alpha_trade: Dictionary = ext.get_country_trade_snapshot(alpha_handle, "goods", 0, 128)
	var beta_trade: Dictionary = ext.get_country_trade_snapshot(beta_handle, "goods", 0, 128)
	var exported := _lookup_cumulative_qty(alpha_trade, "cumulative_export_quantity", good_idx)
	var imported := _lookup_cumulative_qty(beta_trade, "cumulative_import_quantity", good_idx)
	var ratio := float(imported) / float(exported) if exported > 0 else 0.0
	print("  [diag] good=%s src=%s dst=%s exported=%d imported=%d ratio=%.6f" % [
		String(goods[good_idx]), str(src_defs), str(dst_defs), exported, imported, ratio])
	return {
		"exported": exported,
		"imported": imported,
		"ratio": ratio,
		"goods_error": int(last_report.get("goods_error", 1)),
		"money_error": int(last_report.get("money_error", 1)),
	}


func _lookup_cumulative_qty(snapshot: Dictionary, field: String, good_idx: int) -> int:
	var goods: PackedInt32Array = snapshot.get("goods", PackedInt32Array())
	var idx := goods.find(good_idx)
	if idx < 0:
		return 0
	var arr: PackedInt64Array = snapshot.get(field, PackedInt64Array())
	return int(arr[idx]) if idx < arr.size() else 0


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


func _capture_line_trade_topology(ext: Object, n: int, step_cost: int) -> void:
	var neighbors := PackedInt32Array()
	neighbors.resize(n * 6)
	neighbors.fill(-1)
	for i in range(n - 1):
		neighbors[i * 6 + 0] = i + 1
		neighbors[(i + 1) * 6 + 3] = i
	var terrain := PackedByteArray()
	terrain.resize(n)
	terrain.fill(2)
	var passable := PackedByteArray()
	var costs := PackedInt32Array()
	passable.resize(256)
	costs.resize(256)
	passable[2] = 1
	costs[2] = step_cost
	ext.capture_economy_trade_topology(neighbors, terrain, passable, costs, 1)


func _advance_day(ext: Object, day: int) -> Dictionary:
	var report: Dictionary = ext.run_economy_slice({"day_index": day})
	for continuation in range(64):
		if bool(report.get("done", false)):
			break
		report = ext.run_economy_slice({"day_index": day, "tick_index": continuation + 1})
	return report
