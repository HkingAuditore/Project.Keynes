extends SceneTree

## Administrative Districts & Shared Markets — Economy + Cross-Market Trade integration test (Phase 2 & 3):
## 1. N:1 shared market from CountryRuntime admin districts: cells in one district share stock/price and never trade internally
## 2. Zero-error merge/split conservation when adding/removing an admin district (goods_error == 0, money_error == 0)
## 3. Multi-cell merchants inside a shared market share revenue/cost proportionally with exact cash conservation
## 4. Parallel worker vs scalar determinism under shared-market topology (identical state hash)
## 5. Cross-market water portal routing: inland district center ships goods via a coastal member cell across sea to another district
## 6. In-flight trade order settlement remains conserved across a mid-transit district split
## 7. PKEC v74 save/restore roundtrip preserves N:1 cell_to_market, market_district_ids & exact state hash

const CountryFacadeScript = preload("res://scripts/country/country_facade.gd")
const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	print("economy shared market: %d checks, %d failures" % [_checks, _failures])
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
	_expect("catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")

	_test_shared_market_merge_split_and_roundtrip(compiled, catalog)
	_test_worker_scalar_determinism_shared_markets(compiled, catalog)
	_test_coastal_member_portal_water_trade_and_transit_split(compiled, catalog)
	_test_non_zero_anchor_district_household_consumption(compiled, catalog)
	_test_boundary_change_spend_is_conserved(compiled, catalog)


func _test_shared_market_merge_split_and_roundtrip(compiled: Dictionary, catalog: Dictionary) -> void:
	# Line of 6 land cells: [0, 1, 2, 3, 4, 5] all owned by country.alpha (kingdom era: limit=3, radius=30)
	# Capital at cell 0 covers {0, 1, 2, 3}; cells 4, 5 start uncovered (single-cell local markets).
	# Adding district center at cell 5 merges {4, 5} (and pulls cell 3/4 by nearest) into a second shared market.
	# Removing district at cell 5 splits them back with exact zero-error conservation.
	var n := 6
	var ext := _setup_line_world(compiled, catalog, n, false, 6701, [0, 1, 2, 3, 4, 5], [0], true)
	var alpha := int(ext.get_country_cell_summary(0).get("country_handle", 0))
	var goods: PackedStringArray = compiled.good_ids
	var gathered := goods.find("gathered_plants")
	var cloth := goods.find("cloth")
	var merchant := (compiled.signature_keys as PackedStringArray).find("merchant|default")

	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(0)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int((compiled.good_default_price as PackedInt32Array)[g])
	# Put abundant stock on cell 0 (capital district) and cell 5 (uncovered), none on cell 1/2/4.
	stock[0 * goods.size() + gathered] = 90000000
	stock[0 * goods.size() + cloth] = 45000000
	stock[5 * goods.size() + gathered] = 30000000

	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 1, 4, 5]),
		"signature_ids": PackedInt32Array([merchant, merchant, merchant, merchant]),
		"population": PackedInt64Array([100, 50, 40, 80]),
		"funds": PackedInt64Array([500000000, 250000000, 200000000, 400000000]),
	}, {"stock": stock, "price": prices})
	_expect("shared market world bootstraps", bool(boot.get("ok", false)))

	var rep0 := _advance_day(ext, 0)
	_expect("day 0 commits with exact conservation",
		bool(rep0.get("done", false)) and not bool(rep0.get("fatal", false)) and
		int(rep0.get("goods_error", 1)) == 0 and int(rep0.get("money_error", 1)) == 0 and
		int(rep0.get("population_error", 1)) == 0)

	# Cells 0 and 1 share the capital district market -> identical visible stock & no intra-district trade.
	var snap0: Dictionary = ext.get_market_cell_snapshot(0)
	var snap1: Dictionary = ext.get_market_cell_snapshot(1)
	var snap4: Dictionary = ext.get_market_cell_snapshot(4)
	_expect("cells 0 and 1 report same shared market stock",
		int((snap0.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered]) ==
		int((snap1.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered]) and
		int((snap0.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered]) > 0)
	_expect("cell 4 is initially outside capital district (separate local market)",
		int((snap4.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered]) !=
		int((snap0.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered]))

	# Country goods view must deduplicate market-level stock/demand/count across
	# member cells of one shared market instead of summing them N times.
	var goods_view: Dictionary = ext.get_country_economy_overview(alpha, "goods", -1, -1, 0, 0)
	_expect("country goods view returns ok", bool(goods_view.get("ok", false)))
	var gv_indices: PackedInt32Array = goods_view.get("good_indices", PackedInt32Array())
	var gv_cloth_row := gv_indices.find(cloth)
	var gv_gathered_row := gv_indices.find(gathered)
	var snap0_cloth_stock := int((snap0.get("stock", PackedInt64Array()) as PackedInt64Array)[cloth])
	var snap0_cloth_demand := int((snap0.get("demand_ema", PackedInt64Array()) as PackedInt64Array)[cloth])
	_expect("shared-market goods view deduplicates cloth stock and demand",
		gv_cloth_row >= 0 and
		int((goods_view.get("stock", PackedInt64Array()) as PackedInt64Array)[gv_cloth_row]) == snap0_cloth_stock and
		int((goods_view.get("demand_ema", PackedInt64Array()) as PackedInt64Array)[gv_cloth_row]) >= snap0_cloth_demand and
		int((goods_view.get("market_cell_count", PackedInt64Array()) as PackedInt64Array)[gv_cloth_row]) <= 3)
	var snap5: Dictionary = ext.get_market_cell_snapshot(5)
	var snap0_gathered_stock := int((snap0.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered])
	var snap4_gathered_stock := int((snap4.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered])
	var snap5_gathered_stock := int((snap5.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered])
	_expect("shared-market goods view deduplicates gathered_plants stock and counts <= 3 unique markets (not 4 cells)",
		gv_gathered_row >= 0 and
		int((goods_view.get("stock", PackedInt64Array()) as PackedInt64Array)[gv_gathered_row]) ==
		snap0_gathered_stock + snap4_gathered_stock + snap5_gathered_stock and
		int((goods_view.get("market_cell_count", PackedInt64Array()) as PackedInt64Array)[gv_gathered_row]) >= 2 and
		int((goods_view.get("market_cell_count", PackedInt64Array()) as PackedInt64Array)[gv_gathered_row]) <= 3)

	var day1 := _advance_day(ext, 1)
	_expect("day 1 shared market commits conserved",
		bool(day1.get("done", false)) and not bool(day1.get("fatal", false)) and
		int(day1.get("goods_error", 1)) == 0 and int(day1.get("money_error", 1)) == 0)

	# Both merchants inside the capital shared market (cell 0 and cell 1) remain solvent and active.
	var pop0_before: Dictionary = ext.get_population_cell_snapshot(0)
	var pop1_before: Dictionary = ext.get_population_cell_snapshot(1)
	_expect("both merchants in shared district retain positive funds",
		int(pop0_before.get("funds", 0)) > 0 and int(pop1_before.get("funds", 0)) > 0)

	# Add a second admin district at cell 5 -> merges {4, 5} (and reassigns boundary cell 3) into a shared market.
	_expect("add district at cell 5 queues", bool(ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT,
		"day": 2, "sequence": 1, "handle": alpha, "cell": 5,
	}])).get("ok", false)))
	_expect("country day 2 applies add district", bool(ext.run_country_slice({"day_index": 2}).get("ok", false)))
	var d5_id := int(ext.get_country_cell_district_info(5).get("district_id", -1))
	_expect("cell 4 and cell 5 now belong to new district",
		d5_id > 0 and int(ext.get_country_cell_district_info(4).get("district_id", -1)) == d5_id)

	var day2 := _advance_day(ext, 2)
	_expect("merge topology transition commits with zero conservation error",
		bool(day2.get("done", false)) and not bool(day2.get("fatal", false)) and
		int(day2.get("goods_error", 1)) == 0 and int(day2.get("money_error", 1)) == 0 and
		int(day2.get("population_error", 1)) == 0)
	var snap4_merged: Dictionary = ext.get_market_cell_snapshot(4)
	var snap5_merged: Dictionary = ext.get_market_cell_snapshot(5)
	_expect("cells 4 and 5 now share merged market stock",
		int((snap4_merged.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered]) ==
		int((snap5_merged.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered]) and
		int((snap4_merged.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered]) > 0)

	# PKEC v74 save/restore roundtrip while N:1 shared markets are active.
	var country_saved := _save_country(ext)
	var econ_saved := _save_economy(ext)
	_expect("PKEC save schema is v75", bool(econ_saved.get("ok", false)) and int(econ_saved.get("schema", 0)) == 75)
	var hash_before_restore := int(ext.get_economy_state_hash())

	var restored := _new_ext(compiled, n)
	restored.configure_country(
		catalog, {"country_runtime_mode": "ACTIVE", "starting_technology_ids": PackedStringArray()},
		n, 6701)
	_expect("PKCN v17 restores cleanly", _restore_country(restored, country_saved.chunks))
	var landforms_r := PackedByteArray(); landforms_r.resize(n); landforms_r.fill(4)
	var vegs_r := PackedByteArray(); vegs_r.resize(n); vegs_r.fill(6)
	var zeros_r := PackedByteArray(); zeros_r.resize(n); zeros_r.fill(0)
	restored.capture_country_district_topology(_line_neighbors(n), landforms_r, vegs_r, zeros_r, zeros_r)
	restored.configure_economy(catalog, _economy_profile(false), n, 6701)
	_expect("trade topology recaptures on restored", _capture_line_trade_topology(restored, n))
	var econ_restored := _restore_economy(restored, econ_saved.chunks)
	_expect("PKEC v74 restores cleanly with exact state hash",
		bool(econ_restored.get("ok", false)) and int(restored.get_economy_state_hash()) == hash_before_restore)
	var day3_orig := _advance_day(ext, 3)
	var day3_rest := _advance_day(restored, 3)
	_expect("post-restore day 3 hash matches live runtime",
		bool(day3_orig.get("done", false)) and bool(day3_rest.get("done", false)) and
		int(ext.get_economy_state_hash()) == int(restored.get_economy_state_hash()))

	# Remove district at cell 5 -> splits {4, 5} back into independent single-cell markets with zero error.
	_expect("remove district at cell 5 queues", bool(ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.REMOVE_ADMIN_DISTRICT,
		"day": 4, "sequence": 1, "handle": alpha, "aux": d5_id,
	}])).get("ok", false)))
	_expect("country day 4 applies remove district", bool(ext.run_country_slice({"day_index": 4}).get("ok", false)))
	var day4 := _advance_day(ext, 4)
	_expect("split topology transition commits with zero conservation error",
		bool(day4.get("done", false)) and not bool(day4.get("fatal", false)) and
		int(day4.get("goods_error", 1)) == 0 and int(day4.get("money_error", 1)) == 0 and
		int(day4.get("population_error", 1)) == 0)
	var snap4_split: Dictionary = ext.get_market_cell_snapshot(4)
	var snap5_split: Dictionary = ext.get_market_cell_snapshot(5)
	var stock4_after := int((snap4_split.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered])
	var stock5_after := int((snap5_split.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered])
	_expect("split distributes shared stock proportionally between populated cells 4 and 5",
		stock4_after > 0 and stock5_after > stock4_after)


func _test_worker_scalar_determinism_shared_markets(compiled: Dictionary, catalog: Dictionary) -> void:
	var n := 8
	var scalar_ext := _setup_line_world(compiled, catalog, n, false, 6702, [0, 1, 2, 3, 4, 5, 6, 7], [0], true)
	var worker_ext := _setup_line_world(compiled, catalog, n, true, 6702, [0, 1, 2, 3, 4, 5, 6, 7], [0], true)
	var goods: PackedStringArray = compiled.good_ids
	var gathered := goods.find("gathered_plants")
	var cloth := goods.find("cloth")
	var merchant := (compiled.signature_keys as PackedStringArray).find("merchant|default")
	var forager := (compiled.signature_keys as PackedStringArray).find("forager|default")

	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(0)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int((compiled.good_default_price as PackedInt32Array)[g])
	stock[0 * goods.size() + gathered] = 120000000
	stock[0 * goods.size() + cloth] = 60000000
	stock[6 * goods.size() + cloth] = 80000000

	var pop_packet := {
		"cell_indices": PackedInt32Array([0, 1, 2, 5, 6, 7]),
		"signature_ids": PackedInt32Array([merchant, forager, merchant, forager, merchant, forager]),
		"population": PackedInt64Array([100, 120, 80, 110, 90, 100]),
		"funds": PackedInt64Array([800000000, 50000000, 600000000, 50000000, 700000000, 50000000]),
	}
	var mkt_packet := {"stock": stock, "price": prices}
	_expect("scalar shared-market fixture bootstraps", bool(scalar_ext.bootstrap_economy(pop_packet, mkt_packet).get("ok", false)))
	_expect("worker shared-market fixture bootstraps", bool(worker_ext.bootstrap_economy(pop_packet, mkt_packet).get("ok", false)))

	for day in range(6):
		var sr := _advance_day(scalar_ext, day)
		var wr := _advance_day(worker_ext, day)
		if not bool(sr.get("done", false)) or not bool(wr.get("done", false)):
			_expect("worker/scalar day %d completed" % day, false)
			return
	_expect("parallel worker and scalar produce identical state hash on N:1 shared markets",
		int(scalar_ext.get_economy_state_hash()) == int(worker_ext.get_economy_state_hash()))


func _test_coastal_member_portal_water_trade_and_transit_split(compiled: Dictionary, catalog: Dictionary) -> void:
	# 6-cell line:
	#   0 (inland capital of Alpha, surplus) -- 1 (coastal member of Alpha capital district)
	#   -- 2 (shallow sea) -- 3 (shallow sea)
	#   -- 4 (coastal capital of Beta, shortage) -- 5 (inland member of Beta)
	# Land path between Alpha and Beta does NOT exist (sea separates them).
	# Alpha's district center (cell 0) is INLAND, yet cell 1 is a coastal member of Alpha's district!
	# With coastal transport tech, Alpha's shared market must route water trade via portal cell 1 -> sea 2,3 -> Beta cell 4.
	var n := 6
	var ext := _new_ext(compiled, n)
	var tech_ids: PackedStringArray = catalog.get("technology_ids", PackedStringArray())
	var kingdom_idx := tech_ids.find("tech.kingdom_administration")
	var coastal_idx := tech_ids.find("tech.military.coastal_transport")
	var profile := _economy_profile(false)
	profile.trade_min_margin_q16 = 0
	profile.trade_capacity_per_merchant_q16 = 67108864
	_expect("water-portal country configures", bool(ext.configure_country(
		catalog, {"country_runtime_mode": "ACTIVE", "starting_technology_ids": PackedStringArray()},
		n, 6703).get("ok", false)))

	var water := PackedByteArray([0, 0, 1, 1, 0, 0])
	var landforms := PackedByteArray([4, 4, 0, 0, 4, 4])  # 4 = PLAIN, 0 = WATER
	var vegs := PackedByteArray([0, 0, 0, 0, 0, 0])
	var rivers := PackedByteArray([0, 0, 0, 0, 0, 0])
	var canals := PackedByteArray([0, 0, 0, 0, 0, 0])
	var all_techs := PackedInt32Array()
	for ti in range(tech_ids.size()):
		all_techs.append(ti)
	var country_packet := {
		"country_ids": PackedStringArray(["country.alpha"]),
		"country_names": PackedStringArray(["Alpha"]),
		"country_cash": PackedInt64Array([0]),
		"territory_offsets": PackedInt32Array([0, 4]),
		"territory_cells": PackedInt32Array([0, 1, 4, 5]),
		"capital_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, all_techs.size()]),
		"technology_indices": all_techs,
	}
	_expect("water-portal country bootstraps", bool(ext.bootstrap_country(country_packet, water).get("ok", false)))
	var neighbors := _line_neighbors(n)
	# Use a long sea gap (3 water cells won't fit? 2 water cells = cost 14, so land 0->1 (10) ->2 (17) ->3 (24) ->4 (34) > radius 30!)
	# Therefore cells {0, 1} belong to capital district (0), while cells {4, 5} lie beyond radius 30!
	# Then we add a second admin district at cell 4 covering {4, 5} so both are separate shared markets separated by sea.
	_expect("water-portal district topology captures", bool(
		ext.capture_country_district_topology(neighbors, landforms, vegs, rivers, canals).get("ok", false)))
	var alpha_w := int(ext.get_country_cell_summary(0).get("country_handle", 0))
	var d0_w := int(ext.get_country_cell_district_info(0).get("district_id", -1))
	_expect("inland cell 0 and coastal cell 1 share Alpha capital district",
		d0_w > 0 and int(ext.get_country_cell_district_info(1).get("district_id", -1)) == d0_w)
	ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT,
		"day": 0, "sequence": 1, "handle": alpha_w, "cell": 4,
	}]))
	ext.run_country_slice({"day_index": 0})
	var d4_w := int(ext.get_country_cell_district_info(4).get("district_id", -1))
	_expect("island district at cell 4 covers {4, 5}",
		d4_w > 0 and d4_w != d0_w and int(ext.get_country_cell_district_info(5).get("district_id", -1)) == d4_w)

	_expect("water-portal economy configures", bool(ext.configure_economy(catalog, profile, n, 6703).get("ok", false)))

	# Trade topology: cells 2, 3 are water (terrain 0 -> passable=0 on land, landform=0 -> SHALLOW_SEA).
	var terrain := PackedByteArray([2, 2, 0, 0, 2, 2])
	var passable := PackedByteArray()
	var costs := PackedInt32Array()
	passable.resize(256)
	costs.resize(256)
	passable[2] = 1
	costs[2] = 10
	var cover := PackedByteArray([0, 0, 0, 0, 0, 0])
	_expect("water-portal trade topology captures", bool(ext.capture_economy_trade_topology(
		neighbors, terrain, passable, costs, 1, landforms, rivers, vegs, cover).get("ok", false)))

	var goods: PackedStringArray = compiled.good_ids
	var gathered := goods.find("gathered_plants")
	var cloth := goods.find("cloth")
	var merchant := (compiled.signature_keys as PackedStringArray).find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(0)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int((compiled.good_default_price as PackedInt32Array)[g])
	# Put all surplus on Alpha's mainland district (inland center 0 + coastal member 1), cheap price;
	# Island district (4, 5) has zero stock and higher price so it generates demand & shortage signals.
	stock[0 * goods.size() + gathered] = 100000000
	stock[0 * goods.size() + cloth] = 100000000
	prices[0 * goods.size() + gathered] = maxi(1, int((compiled.good_default_price as PackedInt32Array)[gathered]) / 8)
	prices[0 * goods.size() + cloth] = maxi(1, int((compiled.good_default_price as PackedInt32Array)[cloth]) / 8)
	prices[1 * goods.size() + gathered] = prices[0 * goods.size() + gathered]
	prices[1 * goods.size() + cloth] = prices[0 * goods.size() + cloth]

	_expect("water-portal economy bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 4]),
		"signature_ids": PackedInt32Array([merchant, merchant]),
		"population": PackedInt64Array([100, 100]),
		"funds": PackedInt64Array([1000000000, 1000000000]),
	}, {"stock": stock, "price": prices}).get("ok", false)))

	# Advance several days so trade plans, dispatches via coastal member portal cell 1,
	# and split the island district while orders are in-flight to verify rebinding conservation.
	var saw_trade_order := false
	var saw_conserved := true
	var split_triggered := false
	for day in range(12):
		if saw_trade_order and not split_triggered:
			split_triggered = true
			ext.submit_country_commands(_commands([{
				"opcode": CountryFacadeScript.Opcode.REMOVE_ADMIN_DISTRICT,
				"day": day, "sequence": 2, "handle": alpha_w, "aux": d4_w,
			}]))
			ext.run_country_slice({"day_index": day})
		var rep := _advance_day(ext, day)
		if not bool(rep.get("done", false)) or bool(rep.get("fatal", false)) or \
				int(rep.get("goods_error", 1)) != 0 or int(rep.get("money_error", 1)) != 0:
			saw_conserved = false
		if int(rep.get("trade_orders_dispatched", 0)) > 0 or int(rep.get("trade_orders_in_flight", 0)) > 0:
			saw_trade_order = true
	_expect("inland district dispatches cross-sea trade via coastal member portal", saw_trade_order)
	_expect("cross-sea district water trade + mid-transit split remains strictly conserved", saw_conserved)


func _test_non_zero_anchor_district_household_consumption(compiled: Dictionary, catalog: Dictionary) -> void:
	# Regression: when an admin district's anchor cell != market_id (e.g. cell 0 is
	# unowned while country.alpha owns {4, 5} with capital at cell 4 -> market 0),
	# process_market_cell must resolve country/tech/environment/signals from the
	# market's anchor/member cells, not from cell == market (cell 0).
	var n := 6
	var ext := _new_ext(compiled, n)
	var tech_ids: PackedStringArray = catalog.get("technology_ids", PackedStringArray())
	var gather_idx := tech_ids.find("tech.gathering")
	var hunt_idx := tech_ids.find("tech.hunting")
	var unlocked := PackedInt32Array()
	if gather_idx >= 0:
		unlocked.append(gather_idx)
	if hunt_idx >= 0:
		unlocked.append(hunt_idx)
	ext.configure_country(
		catalog, {"country_runtime_mode": "ACTIVE", "starting_technology_ids": PackedStringArray()},
		n, 6704)
	var water := PackedByteArray(); water.resize(n); water.fill(0)
	var landforms := PackedByteArray(); landforms.resize(n); landforms.fill(4)
	var vegs := PackedByteArray(); vegs.resize(n); vegs.fill(0)
	var rivers := PackedByteArray(); rivers.resize(n); rivers.fill(0)
	var canals := PackedByteArray(); canals.resize(n); canals.fill(0)
	ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.alpha"]),
		"country_names": PackedStringArray(["Alpha"]),
		"country_cash": PackedInt64Array([0]),
		"territory_offsets": PackedInt32Array([0, 2]),
		"territory_cells": PackedInt32Array([4, 5]),
		"capital_cells": PackedInt32Array([4]),
		"technology_offsets": PackedInt32Array([0, unlocked.size()]),
		"technology_indices": unlocked,
	}, water)
	ext.capture_country_district_topology(_line_neighbors(n), landforms, vegs, rivers, canals)
	ext.configure_economy(catalog, _economy_profile(false), n, 6704)
	_capture_line_trade_topology(ext, n)

	var goods: PackedStringArray = compiled.good_ids
	var gathered := goods.find("gathered_plants")
	var game_meat := goods.find("game_meat")
	var merchant := (compiled.signature_keys as PackedStringArray).find("merchant|default")
	var forager := (compiled.signature_keys as PackedStringArray).find("forager|default")
	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(0)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int((compiled.good_default_price as PackedInt32Array)[g])
	var initial_gathered := 5000000
	var initial_meat := 5000000
	stock[4 * goods.size() + gathered] = initial_gathered
	stock[4 * goods.size() + game_meat] = initial_meat

	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([4, 4, 5]),
		"signature_ids": PackedInt32Array([merchant, forager, forager]),
		"population": PackedInt64Array([20, 40, 30]),
		"funds": PackedInt64Array([200000000, 400000000, 300000000]),
	}, {"stock": stock, "price": prices})
	_expect("non-zero anchor district bootstraps", bool(boot.get("ok", false)))

	var total_deaths := 0
	for day in range(6):
		var rep := _advance_day(ext, day)
		if not bool(rep.get("done", false)) or bool(rep.get("fatal", false)):
			_expect("non-zero anchor district day %d commits" % day, false)
			return
		_expect("non-zero anchor district day %d conserved" % day,
			int(rep.get("goods_error", 1)) == 0 and int(rep.get("money_error", 1)) == 0 and
			int(rep.get("population_error", 1)) == 0)
		total_deaths += int(rep.get("deaths", 0))

	var snap4: Dictionary = ext.get_market_cell_snapshot(4)
	var stocks4: PackedInt64Array = snap4.get("stock", PackedInt64Array())
	var dem4: PackedInt64Array = snap4.get("demand_ema", PackedInt64Array())
	_expect("non-zero anchor district households consume stocked food",
		int(stocks4[gathered]) < initial_gathered or int(stocks4[game_meat]) < initial_meat)
	_expect("non-zero anchor district records positive food demand_ema",
		int(dem4[gathered]) > 0 or int(dem4[game_meat]) > 0)

	var pop4: Dictionary = ext.get_population_cell_snapshot(4)
	var pop5: Dictionary = ext.get_population_cell_snapshot(5)
	var sat4: PackedInt32Array = pop4.get("satisfaction_by_cohort_q16", PackedInt32Array())
	var sat5: PackedInt32Array = pop5.get("satisfaction_by_cohort_q16", PackedInt32Array())
	var min_sat4 := 65536 if not sat4.is_empty() else 0
	for v in sat4:
		min_sat4 = mini(min_sat4, int(v))
	var min_sat5 := 65536 if not sat5.is_empty() else 0
	for v in sat5:
		min_sat5 = mini(min_sat5, int(v))
	_expect("non-zero anchor district cell 4 maintains positive satisfaction",
		not sat4.is_empty() and min_sat4 >= 40000)
	_expect("non-zero anchor district cell 5 maintains positive satisfaction",
		not sat5.is_empty() and min_sat5 >= 40000)
	_expect("non-zero anchor district suffers no starvation wave", total_deaths <= 1)


func _setup_line_world(compiled: Dictionary, catalog: Dictionary, n: int, worker: bool,
		seed: int, territory: Array, capitals: Array, with_kingdom_tech: bool,
		country_cash: int = 0) -> Object:
	var ext := _new_ext(compiled, n)
	ext.configure_country(
		catalog, {"country_runtime_mode": "ACTIVE", "starting_technology_ids": PackedStringArray()},
		n, seed)
	var water := PackedByteArray()
	var landforms := PackedByteArray()
	var vegs := PackedByteArray()
	var rivers := PackedByteArray()
	var canals := PackedByteArray()
	water.resize(n)
	landforms.resize(n)
	vegs.resize(n)
	rivers.resize(n)
	canals.resize(n)
	for i in range(n):
		water[i] = 0
		landforms[i] = 4  # PLAIN + shrubs -> static cost 16 (radius 50 covers 3 steps, leaves step 4 uncovered)
		vegs[i] = 6
		rivers[i] = 0
		canals[i] = 0
	var terr_cells := PackedInt32Array()
	for c in territory:
		terr_cells.append(int(c))
	var cap_cells := PackedInt32Array()
	for c in capitals:
		cap_cells.append(int(c))
	var packet := {
		"country_ids": PackedStringArray(["country.alpha"]),
		"country_names": PackedStringArray(["Alpha"]),
		"country_cash": PackedInt64Array([country_cash]),
		"territory_offsets": PackedInt32Array([0, terr_cells.size()]),
		"territory_cells": terr_cells,
		"capital_cells": cap_cells,
	}
	if with_kingdom_tech:
		var tech_ids: PackedStringArray = catalog.get("technology_ids", PackedStringArray())
		var kingdom_idx := tech_ids.find("tech.kingdom_administration")
		packet["technology_offsets"] = PackedInt32Array([0, 1])
		packet["technology_indices"] = PackedInt32Array([kingdom_idx])
	ext.bootstrap_country(packet, water)
	ext.capture_country_district_topology(_line_neighbors(n), landforms, vegs, rivers, canals)
	ext.configure_economy(catalog, _economy_profile(worker), n, seed)
	_capture_line_trade_topology(ext, n)
	return ext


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


func _economy_profile(worker: bool) -> Dictionary:
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 2
	profile.market_runtime_mode = "ACTIVE"
	profile.trade_runtime_mode = "ACTIVE"
	profile.worker_enabled = worker
	profile.trade_signal_pairs_per_slice = 1048576
	profile.trade_route_searches_per_slice = 64
	profile.trade_max_route_expansions = 1024
	return profile


func _line_neighbors(n: int) -> PackedInt32Array:
	var neighbors := PackedInt32Array()
	neighbors.resize(n * 6)
	neighbors.fill(-1)
	for i in range(n - 1):
		neighbors[i * 6 + 0] = i + 1
		neighbors[(i + 1) * 6 + 3] = i
	return neighbors


func _capture_line_trade_topology(ext: Object, n: int) -> bool:
	var neighbors := _line_neighbors(n)
	var terrain := PackedByteArray()
	terrain.resize(n)
	terrain.fill(2)
	var passable := PackedByteArray()
	var costs := PackedInt32Array()
	passable.resize(256)
	costs.resize(256)
	passable[2] = 1
	costs[2] = 10
	return bool(ext.capture_economy_trade_topology(neighbors, terrain, passable, costs, 1).get("ok", false))


func _advance_day(ext: Object, day: int) -> Dictionary:
	var report: Dictionary = ext.run_economy_slice({"day_index": day})
	for continuation in range(64):
		if bool(report.get("done", false)):
			break
		report = ext.run_economy_slice({"day_index": day, "tick_index": continuation + 1})
	return report


func _commands(items: Array) -> Dictionary:
	var out := {
		"opcodes": PackedInt32Array(),
		"effective_days": PackedInt64Array(),
		"sequences": PackedInt64Array(),
		"target_handles": PackedInt64Array(),
		"cell_indices": PackedInt32Array(),
		"aux_i32": PackedInt32Array(),
		"domain_i32": PackedInt32Array(),
		"position_i32": PackedInt32Array(),
		"weight0_bp": PackedInt32Array(),
		"weight1_bp": PackedInt32Array(),
		"weight2_bp": PackedInt32Array(),
		"weight3_bp": PackedInt32Array(),
		"value_i64": PackedInt64Array(),
		"tax_kinds": PackedInt32Array(),
		"tax_item_indices": PackedInt32Array(),
		"tax_rate_basis_points": PackedInt32Array(),
		"tax_assessment_modes": PackedInt32Array(),
		"tax_rate_percent": PackedInt32Array(),
		"stable_ids": PackedStringArray(),
		"display_names": PackedStringArray(),
	}
	for raw in items:
		var d: Dictionary = raw
		out.opcodes.append(int(d.get("opcode", 0)))
		out.effective_days.append(int(d.get("day", 0)))
		out.sequences.append(int(d.get("sequence", 0)))
		out.target_handles.append(int(d.get("handle", 0)))
		out.cell_indices.append(int(d.get("cell", -1)))
		out.aux_i32.append(int(d.get("aux", -1)))
		out.domain_i32.append(int(d.get("domain", -1)))
		out.position_i32.append(int(d.get("position", -1)))
		out.weight0_bp.append(2500)
		out.weight1_bp.append(2500)
		out.weight2_bp.append(2500)
		out.weight3_bp.append(2500)
		out.value_i64.append(int(d.get("value", 0)))
		out.tax_kinds.append(int(d.get("tax_kind", -1)))
		out.tax_item_indices.append(int(d.get("tax_item", -1)))
		out.tax_rate_basis_points.append(int(d.get("tax_rate", 0)))
		out.tax_assessment_modes.append(int(d.get("tax_mode", 0)))
		out.tax_rate_percent.append(0)
		out.stable_ids.append(String(d.get("stable_id", "")))
		out.display_names.append(String(d.get("name", "")))
	return out


func _save_country(ext: Object) -> Dictionary:
	var begin: Dictionary = ext.begin_country_save(65536)
	if not bool(begin.get("ok", false)):
		return begin
	var chunks: Array[PackedByteArray] = []
	while true:
		var chunk: PackedByteArray = ext.read_country_save_chunk(65536)
		if chunk.is_empty():
			break
		chunks.append(chunk)
	var ended: Dictionary = ext.end_country_save()
	return {"ok": bool(ended.get("ok", false)), "chunks": chunks}


func _restore_country(ext: Object, chunks: Array) -> bool:
	if not bool(ext.begin_country_restore().get("ok", false)):
		return false
	for chunk in chunks:
		if not bool(ext.feed_country_restore_chunk(chunk).get("ok", false)):
			return false
	return bool(ext.end_country_restore().get("ok", false))


func _save_economy(ext: Object) -> Dictionary:
	var begin: Dictionary = ext.begin_economy_save(65536)
	if not bool(begin.get("ok", false)):
		return begin
	var chunks: Array[PackedByteArray] = []
	while true:
		var chunk: PackedByteArray = ext.read_economy_save_chunk(65536)
		if chunk.is_empty():
			break
		chunks.append(chunk)
	var ended: Dictionary = ext.end_economy_save()
	return {"ok": bool(ended.get("ok", false)), "schema": int(begin.get("schema_version", 0)), "chunks": chunks}


func _restore_economy(ext: Object, chunks: Array) -> Dictionary:
	var begin: Dictionary = ext.begin_economy_restore()
	if not bool(begin.get("ok", false)):
		return begin
	for chunk in chunks:
		var fed: Dictionary = ext.feed_economy_restore_chunk(chunk)
		if not bool(fed.get("ok", false)):
			return fed
	return ext.end_economy_restore()

## A boundary change is administrative spending: the treasury pays and nobody is
## credited. Economy's money audit has to add the booked spend back, otherwise the
## payment shows up as a money_error the day it is made.
func _test_boundary_change_spend_is_conserved(compiled: Dictionary, catalog: Dictionary) -> void:
	const MONEY_SCALE := 10000
	const CHANGE_COST := 10000 * MONEY_SCALE
	var n := 6
	var ext := _setup_line_world(compiled, catalog, n, false, 6711, [0, 1, 2, 3, 4, 5], [0], true,
		3 * CHANGE_COST)
	var alpha := int(ext.get_country_cell_summary(0).get("country_handle", 0))
	var goods: PackedStringArray = compiled.good_ids
	var merchant := (compiled.signature_keys as PackedStringArray).find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int((compiled.good_default_price as PackedInt32Array)[g])
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 1, 4, 5]),
		"signature_ids": PackedInt32Array([merchant, merchant, merchant, merchant]),
		"population": PackedInt64Array([100, 50, 40, 80]),
		"funds": PackedInt64Array([500000000, 250000000, 200000000, 400000000]),
	}, {"stock": stock, "price": prices})
	_expect("spend world bootstraps", bool(boot.get("ok", false)))
	var day0 := _advance_day(ext, 0)
	_expect("spend world day 0 is conserved",
		int(day0.get("goods_error", 1)) == 0 and int(day0.get("money_error", 1)) == 0)
	_expect("east district is added",
		bool(ext.submit_country_commands(_commands([{
			"opcode": CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT,
			"day": 1, "sequence": 1, "handle": alpha, "cell": 5,
		}])).get("ok", false)) and bool(ext.run_country_slice({"day_index": 1}).get("ok", false)))
	var day1 := _advance_day(ext, 1)
	_expect("district split is conserved",
		int(day1.get("goods_error", 1)) == 0 and int(day1.get("money_error", 1)) == 0)
	var cap_did := int(ext.get_country_cell_district_info(0).get("district_id", -1))
	_expect("cell 3 starts in the east district",
		int(ext.get_country_cell_district_info(3).get("district_id", -1)) !=cap_did)
	var cash_before := int(ext.get_country_treasury_snapshot(alpha).get("cash", -1))
	_expect("lock cell 3 into the capital district", bool(ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.ASSIGN_CELL_TO_DISTRICT,
		"day": 2, "sequence": 1, "handle": alpha, "cell": 3, "aux": cap_did,
	}])).get("ok", false)) and bool(ext.run_country_slice({"day_index": 2}).get("ok", false)))
	_expect("the lock is in force",
		int(ext.get_country_cell_district_info(3).get("district_id", -1)) == cap_did)
	_expect("the treasury paid one boundary change",
		int(ext.get_country_treasury_snapshot(alpha).get("cash", -1)) == cash_before - CHANGE_COST)
	var day2 := _advance_day(ext, 2)
	_expect("the day of the payment commits",
		bool(day2.get("done", false)) and not bool(day2.get("fatal", false)))
	_expect("administrative spending is not a money error",
		int(day2.get("money_error", 1)) == 0 and int(day2.get("goods_error", 1)) == 0 and
		int(day2.get("population_error", 1)) == 0)
	var day3 := _advance_day(ext, 3)
	_expect("the days after the payment stay conserved",
		int(day3.get("money_error", 1)) == 0 and int(day3.get("goods_error", 1)) == 0)
	# Releasing the lock pays again and merges the cell back into the east market.
	_expect("release the lock", bool(ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.CLEAR_CELL_DISTRICT_ASSIGNMENT,
		"day": 4, "sequence": 1, "handle": alpha, "cell": 3,
	}])).get("ok", false)) and bool(ext.run_country_slice({"day_index": 4}).get("ok", false)))
	var day4 := _advance_day(ext, 4)
	_expect("market topology change after the release is conserved",
		int(day4.get("money_error", 1)) == 0 and int(day4.get("goods_error", 1)) == 0 and
		int(day4.get("population_error", 1)) == 0)
