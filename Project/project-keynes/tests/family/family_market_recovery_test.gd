extends "res://tests/family/family_synergy_and_multi_effect_test.gd"
## Day 120: the suspended clothing producer on cell 2 is in a two-market
## economy. Recovery must rank it using the market lane, not cell * 49 + 41.
func _run_all() -> void:
	var pack := _focused_catalogs(["trade_sparks_industry", "crossroads_emporium"])
	var mods: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	mods.erase("ok")
	var ext := _setup_world(pack.catalog, pack.effect_ir, mods, 3, 4410, "AUTO", [0, 1, 2], [1],
		14, false, PackedStringArray(), 2, trade_profile(), 1)
	bootstrap_markets(ext, pack.catalog)
	if not _failures:
		for day in 190:
			var report := _step_day(ext, day)
			if not report.done or report.get("fatal", false) or report.population_error or report.money_error or report.goods_error:
				_expect("shared-market trade and recovery conserve day %d" % day, false)
				break
	print("family market recovery: %d failures" % _failures)
	quit(int(_failures > 0))


func trade_profile() -> Dictionary:
	return {"family_min_founder_people":1, "market_scope":1, "market_runtime_mode":"ACTIVE", "trade_runtime_mode":"ACTIVE",
		"trade_signal_pairs_per_slice":1048576, "trade_route_searches_per_slice":64,
		"trade_max_route_expansions":1024, "trade_capacity_per_merchant_q16":67108864, "trade_min_margin_q16":0}


func bootstrap_markets(ext: Object, c: Dictionary, supply_weavers := false,
		center_workers := 500, center_camps := 80, founder_cell := 1, center_workshop := false) -> void:
	var m := int(c.signature_keys.find("merchant|default"))
	var a := int(c.building_type_ids.find("gathering_ground"))
	var b := int(c.building_type_ids.find("hide_scraping_shelter"))
	var owner := _owner_sig_for_building(c,a)
	var other := _owner_sig_for_building(c,b)
	var stock := PackedInt64Array()
	var prices := PackedInt32Array()
	stock.resize(c.good_ids.size()*3)
	for i in 3: prices.append_array(c.good_default_price)
	for good in [c.good_ids.find("gathered_plants"),c.good_ids.find("cloth")]:
		stock[good] = 100000000
		prices[good] = maxi(1,prices[good]/10)
	if supply_weavers:
		for good in [c.good_ids.find("flax_fiber"), c.good_ids.find("tools")]:
			stock[2 * c.good_ids.size() + good] = 100000000
	var boot: Dictionary = ext.bootstrap_economy({
		"forced_named_cells":PackedInt32Array([founder_cell]), "cell_indices":PackedInt32Array([0,0,1,1,2,2]),
		"signature_ids":PackedInt32Array([m,owner,m,owner,m,other]),
		"population":PackedInt64Array([100,100,100,center_workers,100,100]),
		"funds":PackedInt64Array([1000000000,1000000000,1000000000,1000000000,1000000000,1000000000])},
		{"stock":stock,"price":prices,"building_cells":PackedInt32Array([0,1,1,2] if center_workshop else [0,1,2]),
		"building_type_ids":PackedInt32Array([a,a,b,b] if center_workshop else [a,a,b]),
		"building_counts":PackedInt64Array([40,center_camps,1,40] if center_workshop else [40,center_camps,40]),
		"building_owner_signature_ids":PackedInt32Array([owner,owner,other,other] if center_workshop else [owner,owner,other]),
		"founder_family_cells":PackedInt32Array([founder_cell]),"founder_family_building_type_ids":PackedInt32Array([a]),
		"founder_family_owner_signature_ids":PackedInt32Array([owner])})
	_expect("three settlements with distinct neighbor products", boot.get("ok", false))


func boot_diaspora(catalog: Dictionary, effects: Dictionary, mods: Dictionary,
		seed_id: int, profile: Dictionary, choice_mode: String) -> Object:
	var ext := _setup_world(catalog, effects, mods, 3, seed_id, choice_mode, [0], [0], 14, false,
		PackedStringArray(["tech.gathering"]), 2, profile, 2)
	var map: Object = _map_stubs.back()
	map.explored_arr = PackedByteArray([1, 1, 1])
	map.visible_arr = PackedByteArray([1, 1, 1])
	var owner := int(catalog.signature_keys.find("forager|default"))
	var merchant := int(catalog.signature_keys.find("merchant|default"))
	var camp := int(catalog.building_type_ids.find("gathering_ground"))
	var stock := PackedInt64Array()
	stock.resize(3 * catalog.good_ids.size())
	stock.fill(100000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices":PackedInt32Array([0, 0]), "signature_ids":PackedInt32Array([owner, merchant]),
		"population":PackedInt64Array([500, 100]), "funds":PackedInt64Array([1000000000000000, 1000000000000000]),
		"forced_named_cells":PackedInt32Array([0])}, {
		"stock":stock, "building_cells":PackedInt32Array([0]), "building_type_ids":PackedInt32Array([camp]),
		"building_owner_signature_ids":PackedInt32Array([owner]), "building_counts":PackedInt64Array([400]),
		"founder_family_cells":PackedInt32Array([0]), "founder_family_building_type_ids":PackedInt32Array([camp]),
		"founder_family_owner_signature_ids":PackedInt32Array([owner])})
	_expect("one origin and two open cells", boot.get("ok", false))
	return ext


func _claim_step(ext: Object, day: int) -> void:
	ext.dispatch_effect_native_economy()
	ext.dispatch_effect_native_country()
	ext.run_country_slice({"day_index":day})
	ext.ack_effect_native_country()
	ext.dispatch_effect_native_economy()
	ext.ack_effect_native_economy()
