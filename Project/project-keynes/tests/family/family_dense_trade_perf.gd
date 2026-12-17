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
	for scope in [WorldDifficulty.MarketScope.ADMIN_DISTRICT, WorldDifficulty.MarketScope.NATIONAL]:
		_run_scope(catalog, scope)


func _run_scope(catalog: Dictionary, scope: int) -> void:
	var compiled := catalog
	const ACTIVE_CELLS := 64
	var national := scope == WorldDifficulty.MarketScope.NATIONAL
	var cell_count := ACTIVE_CELLS * (2 if national else 1)
	var ext := _new_ext(compiled, cell_count)
	var mods: Dictionary = preload("res://scripts/modifier/modifier_catalog.gd").load_default().compile_native_catalog()
	mods.erase("ok")
	_expect("building and family modifier domain", ext.configure_modifiers(mods, cell_count).get("ok", false))
	var profile: Dictionary = load(
		"res://data/economy/default_economy.tres").to_native_profile()
	profile.market_scope = scope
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
	# Regional importers are capitals, adjacent exporters unincorporated. In
	# national mode the same trading towns each share a market with a satellite.
	var nations := PackedStringArray()
	var cash := PackedInt64Array()
	var capitals := PackedInt32Array()
	var offsets := PackedInt32Array([0])
	var territory := PackedInt32Array()
	for i in range(cell_count / 2):
		nations.append("country.bench_%d" % i)
		cash.append(1000000000)
		capitals.append(i if national else 2 * i + 1)
		territory.append(i if national else 2 * i)
		territory.append(i + ACTIVE_CELLS if national else 2 * i + 1)
		offsets.append(territory.size())
	var water := PackedByteArray()
	water.resize(cell_count)
	_expect("country configures", ext.configure_country(catalog, {"country_runtime_mode": "ACTIVE",
		"starting_technology_ids": catalog.technology_ids}, cell_count, 4410).get("ok", false))
	var country: Dictionary = ext.bootstrap_country({"country_ids": nations, "country_names": nations,
		"country_cash": cash, "territory_offsets": offsets, "territory_cells": territory,
		"capital_cells": capitals}, water)
	_expect("trading countries bootstrap %s" % country.get("reason", ""), country.get("ok", false))
	if failures: return
	_expect("economy configures", bool(ext.configure_economy(
		catalog, profile, cell_count, 4410).get("ok", false)))
	_expect("independent trade topology captures", _capture_line_topology(ext, cell_count))

	var goods: PackedStringArray = compiled.good_ids
	var gathered := goods.find("gathered_plants")
	var cloth := goods.find("cloth")
	var stock := PackedInt64Array()
	var prices: PackedInt32Array = compiled.good_default_price.duplicate()
	stock.resize(goods.size() * cell_count)
	stock.fill(0)
	prices.resize(goods.size() * cell_count)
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
	for cell in cell_count:
		var start := cell * goods.size()
		for good in goods.size(): prices[start + good] = compiled.good_default_price[good]
		if cell >= ACTIVE_CELLS: continue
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
	var total_us := 0
	var days := 1095 if "--three-years" in OS.get_cmdline_user_args() else 365
	var orders := 0
	var bindings := 0
	var branches := 0
	var peak_bytes := 0
	var trade_ms := 0.0
	var family_ms := 0.0
	for day in range(days + 10):
		var begin := Time.get_ticks_usec()
		# Reservation and settlement each yield once per sovereign. Consume the
		# actual continuations instead of exhausting a two-country slice budget.
		var report: Dictionary = ext.run_economy_slice({"day_index": day})
		var daily_planner_ms := float(report.trade_plan_ms)
		var tick := 0
		while not report.get("done", false) and not report.get("fatal", false):
			tick += 1
			if tick > 2 * nations.size() + 64: break
			report = ext.run_economy_slice({"day_index": day, "tick_index": tick})
			daily_planner_ms += float(report.trade_plan_ms)
		var elapsed := Time.get_ticks_usec() - begin
		if not report.get("done", false) or report.get("current_day", -1) != day:
			print("[dense-trade] day=", day, " done=", report.get("done"), " current=", report.get("current_day"), " sample=", report.get("sample_day"))
			_expect("no partial day in benchmark", false)
			return
		if report.get("fatal", false) or report.get("population_error", -1) or report.get("money_error", -1) or report.get("goods_error", -1):
			_expect("conserved trade day %d" % day, false)
			return
		var events: Dictionary = ext.poll_gameplay_events({"consumer_id":&"dense_arrivals", "after_event_id":cursor, "max_events":512, "type":7})
		var ids: PackedInt64Array = events.get("event_id", PackedInt64Array())
		if ids.size() >= 512 or (ids.size() and ids[0] <= cursor):
			_expect("no truncated or duplicated facts", false)
			return
		if not ids.is_empty(): cursor = ids[-1]
		if report.market_count != ACTIVE_CELLS:
			_expect("exactly 64 markets throughout", false)
			return
		orders += int(report.trade_orders_dispatched)
		bindings = maxi(bindings, int(report.family_effect_binding_count))
		branches = maxi(branches, int(report.family_branch_count))
		peak_bytes = maxi(peak_bytes, int(report.memory_bytes))
		if day == 9:
			_expect("import and export towns are separate markets", ext.get_market_cell_snapshot(0).market_id != ext.get_market_cell_snapshot(1).market_id)
			if national:
				_expect("satellite shares capital inventory", ext.get_market_cell_snapshot(1).market_id == ext.get_market_cell_snapshot(1 + ACTIVE_CELLS).market_id)
			for cell in destinations: houses += int(ext.get_family_cell_snapshot(cell, 0, 8).get("total", 0))
			_expect("one founder per importing market: %d" % houses, houses == destinations.size())
			if failures: return
		if day < 10: continue
		samples.append(elapsed)
		total_us += elapsed
		trade_ms += daily_planner_ms
		family_ms += float(report.family_commit_form_ms)
		deliveries += ids.size()
		if ids.size(): active += 1
		peak = maxi(peak, ids.size())
	samples.sort()
	print("[dense-trade] ", JSON.stringify({"scope": scope, "houses": houses, "samples": samples.size(), "countries": nations.size(),
		"cells": cell_count, "markets": ACTIVE_CELLS, "goods": goods.size(),
		"lines": deliveries, "peak": peak, "days_with_arrivals": active, "orders_with_warmup": orders,
		"branches": branches, "effect_bindings": bindings, "peak_bytes": peak_bytes,
		"trade_ms": trade_ms / days, "family_ms": family_ms / days,
		"mean_us": total_us / float(days),
		"median_us": samples[days / 2], "p95_us": samples[ceili(days * 0.95) - 1], "max_us": samples[-1]}))
	_expect("multi-market arrivals after warmup", deliveries >= 512 and peak >= 16)
