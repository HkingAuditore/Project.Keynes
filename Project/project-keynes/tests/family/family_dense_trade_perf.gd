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
	const N := 64
	var ext := _new_ext(compiled, N)
	var mods: Dictionary = preload("res://scripts/modifier/modifier_catalog.gd").load_default().compile_native_catalog()
	mods.erase("ok")
	_expect("building and family modifier domain", ext.configure_modifiers(mods, N).get("ok", false))
	var profile: Dictionary = load(
		"res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 2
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
	_expect("country configures", CountryTestHelper.configure_all_technologies(
		ext, catalog, N, 4410))
	_expect("economy configures", bool(ext.configure_economy(
		catalog, profile, N, 4410).get("ok", false)))
	_expect("independent trade topology captures", _capture_line_topology(ext, N))

	var goods: PackedStringArray = compiled.good_ids
	var gathered := goods.find("gathered_plants")
	var cloth := goods.find("cloth")
	var stock := PackedInt64Array()
	var prices: PackedInt32Array = compiled.good_default_price.duplicate()
	stock.resize(goods.size() * N)
	stock.fill(0)
	prices.resize(goods.size() * N)
	var building: int = compiled.building_type_ids.find("gathering_ground")
	var owner: int = compiled.signature_keys.find("forager|default")
	var merchant: int = compiled.signature_keys.find("merchant|default")
	var cells := PackedInt32Array()
	var signatures := PackedInt32Array()
	var population := PackedInt64Array()
	var destinations := PackedInt32Array()
	var buildings := PackedInt32Array()
	var owners := PackedInt32Array()
	var counts := PackedInt64Array()
	for cell in N:
		var start := cell * goods.size()
		for good in goods.size(): prices[start + good] = compiled.good_default_price[good]
		cells.append(cell)
		signatures.append(merchant)
		population.append(100)
		if cell % 2 == 0:
			for good in [gathered, cloth]:
				stock[start + good] = 100000000
				prices[start + good] = maxi(1, prices[start + good] / 10)
		else:
			cells.append(cell)
			signatures.append(owner)
			population.append(20)
			destinations.append(cell)
			buildings.append(building)
			owners.append(owner)
			counts.append(20)
	var funds := PackedInt64Array()
	funds.resize(cells.size())
	funds.fill(1000000000)
	var boot: Dictionary = ext.bootstrap_economy({"forced_named_cells": destinations,
		"cell_indices": cells, "signature_ids": signatures, "population": population, "funds": funds},
		{"stock": stock, "price": prices, "building_cells": destinations,
		"building_type_ids": buildings, "building_counts": counts, "building_owner_signature_ids": owners,
		"founder_family_cells": destinations, "founder_family_building_type_ids": buildings,
		"founder_family_owner_signature_ids": owners})
	_expect("bootstrap: %s" % boot.get("reason", "ok"), boot.get("ok", false))
	if failures: return
	var houses := 0
	var cursor := 0
	var samples := PackedInt64Array()
	var deliveries := 0
	var peak := 0
	var active := 0
	for day in 375:
		var begin := Time.get_ticks_usec()
		var report := _advance_day(ext, day, true)
		var elapsed := Time.get_ticks_usec() - begin
		if not report.get("done", false) or report.get("current_day", -1) != day:
			print("[dense-trade] day=", day, " done=", report.get("done"), " current=", report.get("current_day"), " sample=", report.get("sample_day"))
			_expect("no partial day in benchmark", false)
			return
		if report.get("fatal", false) or report.get("population_error", 0) or report.get("money_error", 0) or report.get("goods_error", 0):
			_expect("conserved trade day %d" % day, false)
			return
		var events: Dictionary = ext.poll_gameplay_events({"consumer_id":&"dense_arrivals", "after_event_id":cursor, "max_events":512, "type":7})
		var ids: PackedInt64Array = events.get("event_id", PackedInt64Array())
		if ids.size() >= 512 or (ids.size() and ids[0] <= cursor):
			_expect("no truncated or duplicated facts", false)
			return
		if not ids.is_empty(): cursor = ids[-1]
		if day == 9:
			for cell in destinations: houses += int(ext.get_family_cell_snapshot(cell, 0, 8).get("total", 0))
			_expect("one founder per importing market: %d" % houses, houses == destinations.size())
			if failures: return
		if day < 10: continue
		samples.append(elapsed)
		deliveries += ids.size()
		if ids.size(): active += 1
		peak = maxi(peak, ids.size())
	samples.sort()
	print("[dense-trade] houses=", houses, " samples=", samples.size(), " lines=", deliveries, " peak=", peak, " days_with_arrivals=", active, " median_us=", samples[182], " p95_us=", samples[346])
	_expect("multi-market arrivals after warmup", deliveries >= 512 and peak >= 16)
