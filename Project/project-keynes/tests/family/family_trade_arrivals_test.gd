extends "res://tests/economy/economy_trade_runtime_test.gd"
## Production order book, shipping, settlement and gameplay facts, not simulated clicks.

func _run() -> void:
	var source := preload("res://scripts/family/family_effect_catalog.gd").load_default()
	var focused := source.duplicate(true)
	for definition in focused.effects:
		if int(definition.source_kind) == 1 and String(definition.key) != "trade_sparks_industry":
			definition.source_kind = 2
			definition.random_pool_eligible = false
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog(focused)
	_expect("compile economy", catalog.get("ok", false))
	catalog.erase("ok")
	if failures: return
	var compiled := catalog
	var ext := _new_ext(compiled, 2)
	var mods: Dictionary = preload("res://scripts/modifier/modifier_catalog.gd").load_default().compile_native_catalog()
	mods.erase("ok")
	_expect("building and family modifier domain", ext.configure_modifiers(mods, 2).get("ok", false))
	var profile: Dictionary = load(
		"res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 2
	profile.market_scope = 1
	profile.notable_person_runtime_mode = "ACTIVE"
	profile.family_runtime_mode = "ACTIVE"
	profile.family_founding_choice_mode = "AUTO"
	profile.starvation_death_rate_q32 = 0
	profile.market_runtime_mode = "ACTIVE"
	profile.trade_runtime_mode = "ACTIVE"
	profile.trade_signal_pairs_per_slice = 1048576
	profile.trade_route_searches_per_slice = 64
	profile.trade_max_route_expansions = 1024
	profile.trade_capacity_per_merchant_q16 = 67108864
	profile.trade_min_margin_q16 = 0
	# The destination must belong to an actual district to found a family.
	_expect("country configures", ext.configure_country(catalog, {
		"country_runtime_mode": "ACTIVE", "starting_technology_ids": catalog.technology_ids,
	}, 2, 4410).get("ok", false))
	_expect("destination capital", ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.arrivals"]),
		"country_names": PackedStringArray(["商路"]), "country_cash": PackedInt64Array([1000000000]),
		"territory_offsets": PackedInt32Array([0, 2]), "territory_cells": PackedInt32Array([0, 1]),
		"capital_cells": PackedInt32Array([1]),
	}, PackedByteArray([0, 0])).get("ok", false))
	_expect("economy configures", bool(ext.configure_economy(
		catalog, profile, 2, 4410).get("ok", false)))
	_expect("independent trade topology captures", _capture_line_topology(ext, 2))

	var goods: PackedStringArray = compiled.good_ids
	var gathered := goods.find("gathered_plants")
	var cloth := goods.find("cloth")
	var stock := PackedInt64Array()
	var prices: PackedInt32Array = compiled.good_default_price.duplicate()
	stock.resize(goods.size() * 2)
	stock.fill(0)
	prices.resize(goods.size() * 2)
	for good in range(goods.size()):
		prices[good] = int((compiled.good_default_price as PackedInt32Array)[good])
		prices[goods.size() + good] = int((compiled.good_default_price as PackedInt32Array)[good])
	for good in [gathered, cloth]:
		stock[good] = 100000000
		prices[good] = maxi(1, int((compiled.good_default_price as PackedInt32Array)[good]) / 10)
	var building: int = compiled.building_type_ids.find("gathering_ground")
	var owner: int = compiled.signature_keys.find("forager|default")
	var boot: Dictionary = ext.bootstrap_economy({
		"forced_named_cells": PackedInt32Array([1]),
		"cell_indices": PackedInt32Array([0, 1, 1]),
		"signature_ids": PackedInt32Array([
			(compiled.signature_keys as PackedStringArray).find("merchant|default"),
			(compiled.signature_keys as PackedStringArray).find("merchant|default"), owner]),
		"population": PackedInt64Array([100, 100, 20]),
		"funds": PackedInt64Array([1000000000, 1000000000, 1000000000]),
	}, {"stock": stock, "price": prices,
		"building_cells": PackedInt32Array([1]), "building_type_ids": PackedInt32Array([building]),
		"building_counts": PackedInt64Array([20]), "building_owner_signature_ids": PackedInt32Array([owner]),
		"founder_family_cells": PackedInt32Array([1]), "founder_family_building_type_ids": PackedInt32Array([building]),
		"founder_family_owner_signature_ids": PackedInt32Array([owner])})
	_expect("two markets bootstrap: %s" % boot.get("reason", "ok"), boot.get("ok", false))

	if failures: return
	var families: Dictionary = ext.get_family_cell_snapshot(1, 0, 8)
	_expect("destination has a founder", families.get("total") == 1)
	if failures: return
	var house := int(families.family_handles[0])
	var initial: Array = ext.get_family_branch_effects(house, 1).build.rows
	_expect("trade flywheel at destination", initial.size() == 1 and initial[0].rule_id == "loom")
	if failures: return
	var arrivals := 0
	for day in 90:
		var report := _advance_day(ext, day, true)
		if report.get("fatal", false) or report.get("population_error", 0) or report.get("money_error", 0) or report.get("goods_error", 0):
			_expect("conserved trade day %d" % day, false)
			return
		var events: Dictionary = ext.poll_gameplay_events({"consumer_id":&"family_arrivals", "after_event_id":0, "max_events":512, "type":7})
		arrivals = events.get("cell_idx", PackedInt32Array()).count(1)
		var row: Dictionary = ext.get_family_branch_effects(house, 1).build.rows[0]
		if row.get("progress", 0) != arrivals % 15 or row.stacks != mini(5, arrivals / 15):
			print("day=", day, " arrivals=", arrivals, " row=", row)
			_expect("progress equals real destination facts", false)
			return
	print("delivered lines=", arrivals)
	_expect("real arrivals credit the destination without extra orders", arrivals >= 15)
