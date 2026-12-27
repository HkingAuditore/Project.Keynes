extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")

var _failures := 0


func _init() -> void:
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("construction catalog compiles (%s)" % String(catalog.get("reason", "ok")), bool(catalog.get("ok", false)))
	if bool(catalog.get("ok", false)):
		catalog.erase("ok")
		var profile: Dictionary = load(
			"res://data/economy/default_economy.tres").to_native_profile()
		profile.market_runtime_mode = "ACTIVE"
		profile.market_cycle_days = 5
		_test_parity_with_single_cell_quotes(catalog, profile)
		_test_rejects_invalid_and_non_intervention(catalog, profile)
	print("=== macro construction quotes: %d failures ===" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_parity_with_single_cell_quotes(catalog: Dictionary, profile: Dictionary) -> void:
	var ext := _fixture(catalog, profile, 100000000000,
		"subsidized_construction,mandatory_registration,investment_ban")
	_expect("parity fixture bootstraps", ext != null)
	if ext == null:
		return
	var country_handle := int(ext.get_country_cell_summary(0).country_handle)
	var type_ids := PackedInt32Array()
	for i in range((catalog.building_type_ids as PackedStringArray).size()):
		type_ids.append(i)
	var single0: Dictionary = ext.get_treasury_construction_quotes(country_handle, 0, type_ids, 1)
	_expect("single cell quote ok", bool(single0.get("ok", false)))
	var chosen_type := -1
	var single_eligible: PackedByteArray = single0.get("eligible", PackedByteArray())
	var single_cash: PackedInt64Array = single0.get("cash_required", PackedInt64Array())
	for i in range(single_eligible.size()):
		if single_eligible[i] != 0 and single_cash[i] > 0:
			chosen_type = int(type_ids[i])
			break
	_expect("found eligible building type", chosen_type >= 0)
	if chosen_type < 0:
		return

	var map_quote: Dictionary = ext.get_treasury_construction_map_quotes(
		country_handle, chosen_type, 1)
	_expect("map quote ok", bool(map_quote.get("ok", false)))
	var cells: PackedInt32Array = map_quote.get("cells", PackedInt32Array())
	_expect("map quote covers only player owned cells (2 of 3)", cells.size() == 2 and cells[0] == 0 and cells[1] == 1)

	var map_eligible: PackedByteArray = map_quote.get("eligible", PackedByteArray())
	var map_status: PackedByteArray = map_quote.get("status", PackedByteArray())
	var map_reasons: PackedStringArray = map_quote.get("reason_codes", PackedStringArray())
	var map_cash: PackedInt64Array = map_quote.get("cash_required", PackedInt64Array())
	var map_labor: PackedInt64Array = map_quote.get("free_labor", PackedInt64Array())

	for idx in range(cells.size()):
		var c := int(cells[idx])
		var s: Dictionary = ext.get_treasury_construction_quotes(
			country_handle, c, PackedInt32Array([chosen_type]), 1)
		_expect("cell %d single quote ok" % c, bool(s.get("ok", false)))
		var se: PackedByteArray = s.get("eligible", PackedByteArray())
		var sr: PackedStringArray = s.get("reason_codes", PackedStringArray())
		var sc: PackedInt64Array = s.get("cash_required", PackedInt64Array())
		_expect("cell %d eligible matches single quote" % c, int(map_eligible[idx]) == int(se[0]))
		_expect("cell %d reason matches single quote" % c, String(map_reasons[idx]) == String(sr[0]))
		_expect("cell %d cash matches single quote" % c, int(map_cash[idx]) == int(sc[0]))

	# Cell 1 has unemployed labor, Cell 0 has only merchants -> Cell 1 should be status 2 (recommended), Cell 0 status 1.
	_expect("cell 0 has no unemployed labor -> status 1", int(map_labor[0]) == 0 and int(map_status[0]) == 1)
	_expect("cell 1 has unemployed labor -> status 2", int(map_labor[1]) > 0 and int(map_status[1]) == 2)


func _test_rejects_invalid_and_non_intervention(catalog: Dictionary, profile: Dictionary) -> void:
	var ext := _fixture(catalog, profile, 100000000000,
		"non_intervention,mandatory_registration,free_market")
	_expect("non_intervention fixture bootstraps", ext != null)
	if ext == null:
		return
	var country_handle := int(ext.get_country_cell_summary(0).country_handle)
	var bad_type: Dictionary = ext.get_treasury_construction_map_quotes(country_handle, -1, 1)
	_expect("invalid type_id rejected", not bool(bad_type.get("ok", true)))
	var bad_count: Dictionary = ext.get_treasury_construction_map_quotes(country_handle, 0, 7)
	_expect("invalid count rejected", not bool(bad_count.get("ok", true)))
	var bad_country: Dictionary = ext.get_treasury_construction_map_quotes(9999999, 0, 1)
	_expect("invalid country rejected", not bool(bad_country.get("ok", true)))

	var map_quote: Dictionary = ext.get_treasury_construction_map_quotes(country_handle, 0, 1)
	_expect("non_intervention map quote succeeds as read view", bool(map_quote.get("ok", false)))
	var map_eligible: PackedByteArray = map_quote.get("eligible", PackedByteArray())
	var map_reasons: PackedStringArray = map_quote.get("reason_codes", PackedStringArray())
	for i in range(map_eligible.size()):
		_expect("non_intervention blocks civil construction on cell %d" % i,
			int(map_eligible[i]) == 0 and String(map_reasons[i]) == "political_regime_lacks_treasury_construction")


func _fixture(catalog: Dictionary, profile: Dictionary, country_cash: int, regime: String) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	if ext == null:
		return null
	var n_cells := 3
	var resource_ids: PackedStringArray = catalog.resource_ids
	var reserves := PackedInt64Array()
	reserves.resize(n_cells * resource_ids.size())
	reserves.fill(100000)
	var land_mask := PackedByteArray([1, 1, 1])
	var world_inputs := {
		"cell_count": n_cells,
		"land_mask": land_mask,
		"terrain_tags": PackedInt32Array([0, 0, 0]),
		"climate_tags": PackedInt32Array([0, 0, 0]),
		"elevation_m": PackedFloat32Array([100.0, 100.0, 100.0]),
		"latitude_deg": PackedFloat32Array([35.0, 35.0, 35.0]),
		"fertility_q16": PackedInt32Array([65536, 65536, 65536]),
		"water_access_mask": PackedByteArray([1, 1, 1]),
		"resource_reserves": reserves,
	}
	if ext.has_method("set_economy_world_inputs"):
		ext.set_economy_world_inputs(world_inputs)
	var tech_ids: PackedStringArray = catalog.technology_ids
	var tech_indices := PackedInt32Array()
	for i in range(tech_ids.size()):
		tech_indices.append(i)
	if not bool(ext.configure_country(catalog, {"country_runtime_mode": "ACTIVE"}, n_cells, 915).get("ok", false)):
		return null
	var country_boot: Dictionary = ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.player", "country.other"]),
		"country_names": PackedStringArray(["Player", "Other"]),
		"regime_ids": PackedStringArray([regime, regime]),
		"country_cash": PackedInt64Array([country_cash, country_cash]),
		"territory_offsets": PackedInt32Array([0, 2, 3]),
		"territory_cells": PackedInt32Array([0, 1, 2]),
		"technology_offsets": PackedInt32Array([0, tech_indices.size(), tech_indices.size()]),
		"technology_indices": tech_indices,
		"treasury_offsets": PackedInt32Array([0, 0, 0]),
		"treasury_good_indices": PackedInt32Array(),
		"treasury_quantities": PackedInt64Array(),
	}, PackedByteArray([0, 0, 0]))
	if not bool(country_boot.get("ok", false)):
		return null
	if not bool(ext.configure_economy(catalog, profile, n_cells, 915).get("ok", false)):
		return null
	var sigs: PackedStringArray = catalog.signature_keys
	var merchant_sig := sigs.find("merchant|default")
	var unemployed_sig := sigs.find("unemployed|default")
	var good_ids: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(n_cells * good_ids.size())
	stock.fill(1000000000)
	var econ_boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 1, 1, 2]),
		"signature_ids": PackedInt32Array([merchant_sig, merchant_sig, unemployed_sig, merchant_sig]),
		"population": PackedInt64Array([10, 10, 500, 10]),
		"funds": PackedInt64Array([100000000, 100000000, 10000000, 100000000]),
	}, {"stock": stock})
	return ext if bool(econ_boot.get("ok", false)) else null


func _expect(label: String, condition: bool) -> void:
	if not condition:
		_failures += 1
		push_error("FAIL: %s" % label)
	else:
		print("PASS: %s" % label)
