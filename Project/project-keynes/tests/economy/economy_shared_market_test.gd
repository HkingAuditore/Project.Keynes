extends SceneTree

## Administrative Districts & Shared Markets — Economy + Cross-Market Trade integration test (Phase 2 & 3):
## 1. N:1 shared market from CountryRuntime admin districts: cells in one district share stock/price and never trade internally
## 2. Zero-error merge/split conservation when adding/removing an admin district (goods_error == 0, money_error == 0)
## 3. Multi-cell merchants inside a shared market share revenue/cost proportionally with exact cash conservation
## 4. Parallel worker vs scalar determinism under shared-market topology (identical state hash)
## 5. Cross-market water portal routing: inland district center ships goods via a coastal member cell across sea to another district
## 6. In-flight trade order settlement remains conserved across a mid-transit district split
## 7. PKEC v77 save/restore roundtrip preserves N:1 cell_to_market, market_district_ids & exact state hash

const Checkpoint = preload("res://tests/economy/market_checkpoint.gd")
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

	_test_national_market(compiled, catalog)
	_test_national_pickups(compiled, catalog)
	_test_empty_land_food_buffer(compiled, catalog)
	_test_shared_market_merge_split_and_roundtrip(compiled, catalog)
	_test_worker_scalar_determinism_shared_markets(compiled, catalog)
	_test_coastal_member_portal_water_trade_and_transit_split(compiled, catalog)
	_test_coastal_member_portal_water_trade_and_transit_split(compiled, catalog, true)
	_test_coastal_member_portal_water_trade_and_transit_split(compiled, catalog, true, true)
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

	# The uncovered cells are distinct sources even though both lack a district id.
	var preview: Dictionary = ext.preview_country_admin_district(alpha, 5, 0)
	var change: Dictionary = preview.get("impact", {})
	var covered_people := 0
	for member in preview.covered_cells:
		covered_people += int(ext.get_population_cell_snapshot(member).population)
	_expect("covered population is published with the district impact",
		covered_people > 0 and change.get("covered_population", -1) == covered_people)
	_expect("regional preview counts two standalone markets and the split capital district",
		change.get("market_count_before") == 3 and change.get("market_count_after") == 2
		and change.get("market_splits") == 1 and change.get("market_merges") == 1)
	_expect("add district at cell 5 queues", bool(ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT,
		"day": 2, "sequence": 1, "handle": alpha, "cell": 5,
	}])).get("ok", false)))
	_expect("country day 2 applies add district", bool(ext.run_country_slice({"day_index": 2}).get("ok", false)))
	var d5_id := int(ext.get_country_cell_district_info(5).get("district_id", -1))
	_expect("cell 4 and cell 5 now belong to new district",
		d5_id > 0 and int(ext.get_country_cell_district_info(4).get("district_id", -1)) == d5_id)

	ext.consume_building_visual_dirty_cells()
	var day2 := _advance_day(ext, 2)
	_expect("merge topology transition commits with zero conservation error",
		bool(day2.get("done", false)) and not bool(day2.get("fatal", false)) and
		int(day2.get("goods_error", 1)) == 0 and int(day2.get("money_error", 1)) == 0 and
		int(day2.get("population_error", 1)) == 0)
	var pair := PackedInt32Array([4, 5])
	_expect("merged market publishes center even when market index differs",
		ext.get_building_visual_snapshot(pair).get("market_anchor_cells") == PackedInt32Array([5, 5])
		and ext.consume_building_visual_dirty_cells().dirty_cells.has(4))
	var snap4_merged: Dictionary = ext.get_market_cell_snapshot(4)
	var snap5_merged: Dictionary = ext.get_market_cell_snapshot(5)
	_expect("cells 4 and 5 now share merged market stock",
		int((snap4_merged.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered]) ==
		int((snap5_merged.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered]) and
		int((snap4_merged.get("stock", PackedInt64Array()) as PackedInt64Array)[gathered]) > 0)

	# PKEC v77 save/restore roundtrip while N:1 shared markets are active.
	var country_saved := Checkpoint.save_country(ext)
	var econ_saved := Checkpoint.save_economy(ext)
	_expect("PKEC save schema is v77", bool(econ_saved.get("ok", false)) and int(econ_saved.get("schema", 0)) == 77)
	var hash_before_restore := int(ext.get_economy_state_hash())

	var restored := _new_ext(compiled, n)
	restored.configure_country(
		catalog, {"country_runtime_mode": "ACTIVE", "starting_technology_ids": PackedStringArray()},
		n, 6701)
	var landforms_r := PackedByteArray(); landforms_r.resize(n); landforms_r.fill(4)
	var vegs_r := PackedByteArray(); vegs_r.resize(n); vegs_r.fill(6)
	var zeros_r := PackedByteArray(); zeros_r.resize(n); zeros_r.fill(0)
	restored.capture_country_district_topology(_line_neighbors(n), landforms_r, vegs_r, zeros_r, zeros_r)
	_expect("PKCN restores cleanly with district topology", Checkpoint.restore_country(restored, country_saved.chunks))
	restored.configure_economy(catalog, _economy_profile(false), n, 6701)
	_expect("trade topology recaptures on restored", _capture_line_trade_topology(restored, n))
	var econ_restored := Checkpoint.restore_economy(restored, econ_saved.chunks)
	_expect("PKEC v77 restores cleanly with exact state hash",
		bool(econ_restored.get("ok", false)) and int(restored.get_economy_state_hash()) == hash_before_restore)
	_expect("market center survives cold restore",
		restored.get_building_visual_snapshot(pair).get("market_anchor_cells") == PackedInt32Array([5, 5]))
	for cell in n:
		var source: Dictionary = ext.get_market_cell_snapshot(cell)
		var loaded: Dictionary = restored.get_market_cell_snapshot(cell)
		_expect("first restored frame has the last settled local flows at %d" % cell,
			loaded.flow_days == source.flow_days and loaded.flow_days > 0 and loaded.local_output == source.local_output
			and loaded.local_consumption == source.local_consumption and loaded.local_net_supply == source.local_net_supply)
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
	_expect("split publishes separate local market centers",
		ext.get_building_visual_snapshot(pair).get("market_anchor_cells") == pair)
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


func _test_coastal_member_portal_water_trade_and_transit_split(compiled: Dictionary, catalog: Dictionary, national := false, transfer := false) -> void:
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
	if national:
		profile.market_scope = WorldDifficulty.MarketScope.NATIONAL
		# Both capitals are inland. Only the coastal members can meet by sea.
		country_packet.country_ids = PackedStringArray(["country.alpha", "country.beta"])
		country_packet.country_names = PackedStringArray(["Alpha", "Beta"])
		country_packet.country_cash = PackedInt64Array([0, 0])
		country_packet.territory_offsets = PackedInt32Array([0, 2, 4])
		country_packet.capital_cells = PackedInt32Array([0, 5])
		country_packet.technology_offsets = PackedInt32Array([0, all_techs.size(), 2 * all_techs.size()])
		country_packet.technology_indices = all_techs + all_techs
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
	if not national:
		ext.submit_country_commands(_commands([{
			"opcode": CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT,
			"day": 0, "sequence": 1, "handle": alpha_w, "cell": 4,
		}]))
		ext.run_country_slice({"day_index": 0})
	var d4_w := int(ext.get_country_cell_district_info(4).get("district_id", -1))
	_expect("island district at cell 4 covers {4, 5}",
		d4_w > 0 and (national or d4_w != d0_w) and int(ext.get_country_cell_district_info(5).get("district_id", -1)) == d4_w)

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
	var changed := false
	var arrived := false
	var loaded: Object
	var days_checked := 0
	var first_order := -1
	var arrival_day := -1
	var checked_inflight_aggregation := false
	var saw_shared_import := false
	for day in range(32 if national else 12):
		if (not national or transfer) and saw_trade_order and not changed:
			var change := _commands([{
				"opcode": CountryFacadeScript.Opcode.TRANSFER_TERRITORY if transfer else CountryFacadeScript.Opcode.REMOVE_ADMIN_DISTRICT,
				"day": day, "sequence": 2, "handle": alpha_w, "cell": 4 if transfer else -1, "aux": 0 if transfer else d4_w,
			}])
			for world in [ext, loaded]:
				if world == null: continue
				_expect("mid-shipment change commits", world.submit_country_commands(change).get("ok", false)
					and world.run_country_slice({"day_index": day}).get("ok", false))
				if transfer:
					_expect("receiving port joins exporting country while cargo is in transit",
						world.get_country_cell_summary(4).country_handle == alpha_w and day <= arrival_day)
			changed = true
		var rep := _advance_day(ext, day)
		arrived = arrived or int(rep.get("trade_orders_arrived", 0)) > 0
		if int(rep.get("trade_orders_arrived", 0)) > 0:
			saw_shared_import = saw_shared_import or _has_positive_market_field(
				ext, n, "market_trade_import_ema")
		if not rep.get("done", false) or rep.get("fatal", true) or rep.get("goods_error") != 0 \
				or rep.get("money_error") != 0 or rep.get("population_error") != 0:
			saw_conserved = false
		if loaded != null and days_checked < 8:
			var replay := _advance_day(loaded, day)
			_expect("same cargo, treasury and market state after restore day %d transfer=%s" % [day, transfer],
				replay.get("done", false) and not replay.get("fatal", true) and replay.goods_error == 0
				and replay.money_error == 0 and replay.population_error == 0
				and replay.trade_orders_arrived == rep.trade_orders_arrived
				and replay.trade_orders_in_flight == rep.trade_orders_in_flight
				and loaded.get_economy_state_hash() == ext.get_economy_state_hash())
			days_checked += 1
		var pending_order: Dictionary = {}
		if not saw_trade_order and int(rep.get("trade_orders_in_flight", 0)) > 0:
			pending_order = _find_pending_trade_order(ext, n)
		if not pending_order.is_empty():
			saw_trade_order = true
			first_order = int(pending_order.order_id)
			arrival_day = int(pending_order.arrival_day)
			_expect("in-flight order visible at a trading settlement", first_order >= 0)
			if not checked_inflight_aggregation:
				_expect("shared market snapshots aggregate in-flight member flows",
					_market_aggregate_matches_members(ext, n, true)
					and (_has_positive_market_field(ext, n, "market_trade_inbound")
						or _has_positive_market_field(ext, n, "market_trade_outbound")))
				checked_inflight_aggregation = true
			var cn := Checkpoint.save_country(ext)
			var ec := Checkpoint.save_economy(ext)
			_expect("save both domains with in-flight cargo", cn.ok and ec.ok)
			if not (cn.ok and ec.ok): return
			if transfer:
				var found_plan := false
				var identity: int = ext.get_economy_state_hash()
				for i in ec.chunks.size():
					var chunk: PackedByteArray = ec.chunks[i]
					if chunk.decode_u16(6) != 39: continue
					found_plan = true
					print("SHIPPING_CONTINUATION_BYTES ", chunk.decode_u64(16))
					for action in ["drop", "duplicate", "flip"]:
						var broken: Array = ec.chunks.duplicate()
						if action == "drop": broken.remove_at(i)
						elif action == "duplicate": broken.insert(i, chunk)
						else:
							var corrupt := chunk.duplicate()
							corrupt[40] ^= 1
							broken[i] = corrupt
						var refused := Checkpoint.restore_economy(ext, broken)
						_expect("invalid shipping continuation %s leaves escrow unchanged %s" % [action, refused.get("reason")],
							refused.get("reason") in ["save_trade_plan_range_invalid", "save_trade_plan_incomplete"]
							and ext.get_economy_state_hash() == identity)
					break
				_expect("trade plan section present", found_plan)
			loaded = _new_ext(compiled, n)
			var country_rules := {"country_runtime_mode": "ACTIVE", "starting_technology_ids": PackedStringArray()}
			if not transfer: country_rules.country_water_mask = water
			loaded.configure_country(catalog, country_rules, n, 6703)
			_expect("cold restore shipping countries", Checkpoint.restore_country(loaded, cn.chunks))
			if transfer:
				var no_map: Dictionary = loaded.submit_country_commands(_commands([{
					"opcode": CountryFacadeScript.Opcode.TRANSFER_TERRITORY,
					"day": day + 1, "sequence": 2, "handle": alpha_w, "cell": 4,
				}]))
				_expect("territory change requires a water mask %s" % no_map.get("reason"),
					not no_map.get("ok", true) and no_map.get("reason") == "country_water_mask_required"
					and loaded.get_country_cell_summary(4).country_handle != alpha_w)
			loaded.capture_country_district_topology(neighbors, landforms, vegs, rivers, canals)
			loaded.configure_economy(catalog, profile, n, 6703)
			var result := Checkpoint.restore_economy(loaded, ec.chunks)
			_expect("cold restore trade in flight %s" % result.get("reason", ""), result.get("ok", false)
				and loaded.get_economy_state_hash() == ext.get_economy_state_hash())
			if not result.get("ok", false): return
			_expect("rebind geography after cold restore", loaded.capture_economy_trade_topology(neighbors, terrain, passable, costs, 1, landforms, rivers, vegs, cover).get("ok", false))
	_expect("eight daily comparisons with shipment in save", days_checked == 8)
	var pending: Dictionary = ext.get_trade_orders_for_cell(0, 0, 64)
	_expect("original shipment leaves escrow", first_order >= 0 and not pending.order_ids.has(first_order))
	if national:
		_expect("two national markets trade via non-capital coasts", saw_trade_order and arrived)
		_expect("international water shipments conserve goods, people and money", saw_conserved)
		if transfer:
			_expect("port now shares the new national market", changed and ext.get_market_cell_snapshot(4).market_id == ext.get_market_cell_snapshot(0).market_id)
		var snapshot_a: Dictionary = ext.get_market_cell_snapshot(4)
		var snapshot_b: Dictionary = ext.get_market_cell_snapshot(0 if transfer else 5)
		var shared_import: PackedInt64Array = snapshot_a.get("market_trade_import_ema", PackedInt64Array())
		var shared_supply: PackedInt64Array = snapshot_a.get("market_offered_supply_ema", PackedInt64Array())
		var shared_fields_match := true
		for field in ["market_trade_import_ema", "market_trade_export_ema",
				"market_trade_inbound", "market_trade_outbound",
				"market_trade_next_arrival_day"]:
			if not snapshot_a.has(field) or snapshot_a[field] != snapshot_b.get(field):
				shared_fields_match = false
				break
		_expect("shared market snapshots expose identical aggregated import and supply flows",
			shared_import == snapshot_b.get("market_trade_import_ema", PackedInt64Array())
				and shared_supply == snapshot_b.get("market_offered_supply_ema", PackedInt64Array())
				and shared_fields_match
				and _market_aggregate_matches_members(ext, n)
				and saw_shared_import)
		return
	_expect("inland district dispatches cross-sea trade via coastal member portal", saw_trade_order and changed)
	_expect("cross-sea district water trade + mid-transit split remains strictly conserved", saw_conserved)


func _has_positive_market_field(ext: Object, cell_count: int, field: String) -> bool:
	for cell in range(cell_count):
		var snapshot: Dictionary = ext.get_market_cell_snapshot(cell)
		if not bool(snapshot.get("ok", false)):
			continue
		var values: PackedInt64Array = snapshot.get(field, PackedInt64Array())
		for value in values:
			if int(value) > 0:
				return true
	return false


func _find_pending_trade_order(ext: Object, cell_count: int) -> Dictionary:
	for cell in range(cell_count):
		var orders: Dictionary = ext.get_trade_orders_for_cell(cell, 0, 64)
		if not bool(orders.get("ok", false)):
			continue
		var delivered: PackedByteArray = orders.get("cargo_delivered", PackedByteArray())
		var order_ids: PackedInt64Array = orders.get("order_ids", PackedInt64Array())
		var arrival_days: PackedInt64Array = orders.get("arrival_days", PackedInt64Array())
		for index in range(delivered.size()):
			if delivered[index] == 0 and index < order_ids.size() and index < arrival_days.size():
				return {
					"order_id": int(order_ids[index]),
					"arrival_day": int(arrival_days[index]),
					"cell": cell,
				}
	return {}


func _market_aggregate_matches_members(
		ext: Object, cell_count: int, include_pending: bool = false) -> bool:
	var markets := {}
	for cell in range(cell_count):
		var snapshot: Dictionary = ext.get_market_cell_snapshot(cell)
		if not bool(snapshot.get("ok", false)):
			continue
		var market_id := int(snapshot.get("market_id", -1))
		if market_id < 0:
			continue
		if not markets.has(market_id):
			markets[market_id] = []
		(markets[market_id] as Array).append(snapshot)
	for snapshots in markets.values():
		var members: Array = snapshots
		if members.is_empty():
			continue
		var goods_count: int = (members[0].get("good_ids", PackedStringArray()) as PackedStringArray).size()
		var fields := ["offered_supply_ema", "trade_import_ema", "trade_export_ema"]
		if include_pending:
			fields.append_array(["trade_inbound", "trade_outbound"])
		for field in fields:
			var expected := PackedInt64Array()
			expected.resize(goods_count)
			expected.fill(0)
			for member in members:
				var values: PackedInt64Array = member.get(field, PackedInt64Array())
				if values.size() != goods_count:
					return false
				for good in range(goods_count):
					expected[good] += values[good]
			for member in members:
				var aggregated: PackedInt64Array = member.get("market_" + field, PackedInt64Array())
				if aggregated != expected:
					return false
	return true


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
		country_cash: int = 0, scope: int = 1, gathering: bool = false) -> Object:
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
		var unlocked := PackedInt32Array([kingdom_idx])
		if gathering or scope == 0:
			unlocked.append(tech_ids.find("tech.gathering"))
		packet["technology_offsets"] = PackedInt32Array([0, unlocked.size()])
		packet["technology_indices"] = unlocked
	ext.bootstrap_country(packet, water)
	ext.capture_country_district_topology(_line_neighbors(n), landforms, vegs, rivers, canals)
	var rules := _economy_profile(worker)
	rules.market_scope = scope
	ext.configure_economy(catalog, rules, n, seed)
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
	profile.market_scope = 1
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
	# Planner timing resets at each slice, even when the epoch is still open.
	var daily_trade_ms := float(report.trade_plan_ms)
	for continuation in range(64):
		if bool(report.get("done", false)):
			break
		report = ext.run_economy_slice({"day_index": day, "tick_index": continuation + 1})
		daily_trade_ms += float(report.trade_plan_ms)
	report.daily_trade_plan_ms = daily_trade_ms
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


func _test_national_market(compiled: Dictionary, catalog: Dictionary) -> void:
	var n := 6
	var ext := _setup_line_world(compiled, catalog, n, false, 6701, [0, 1, 2, 3, 4, 5], [0], true, 0, 0)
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
	var left: Dictionary = ext.get_market_cell_snapshot(0)
	var right: Dictionary = ext.get_market_cell_snapshot(5)
	_expect("uncovered territory joins national market", left.market_id == right.market_id
		and left.stock[gathered] == 120000000 and left.stock == right.stock)
	_expect("uncovered cannot found", right.get("family_founding_reason", "") == "no_district")
	_expect("capital district has four free places", left.get("family_remaining", -1) == 4)
	var impact: Dictionary = ext.preview_country_admin_district(alpha, 5, 0).get("impact", {})
	_expect("new district previews residents but changes no national market", impact.get("ok", false)
		and int(impact.market_cells_changed) == 0 and int(impact.population) >= 80
		and impact.get("market_count_before") == 0 and impact.get("market_count_after") == 0
		and impact.get("market_splits") == 0 and impact.get("market_merges") == 0
		and not impact.districts.is_empty())
	var day := _advance_day(ext, 1)
	_expect("national ledger closes", day.get("done", false) and day.get("goods_error", -1) == 0)
	_expect("add district at cell 5 queues", bool(ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT,
		"day": 2, "sequence": 1, "handle": alpha, "cell": 5,
	}])).get("ok", false)))
	_expect("country day 2 applies add district", bool(ext.run_country_slice({"day_index": 2}).get("ok", false)))
	day = _advance_day(ext, 2)
	left = ext.get_market_cell_snapshot(0)
	right = ext.get_market_cell_snapshot(5)
	_expect("two districts still trade in the same market", right.get("district_id", 0) > 0
		and right.get("district_id") != left.get("district_id") and left.market_id == right.market_id
		and left.stock == right.stock and day.get("money_error", -1) == 0)
	_expect("roads retain district centers", ext.get_building_visual_snapshot(PackedInt32Array([0,5])).get("market_anchor_cells") == PackedInt32Array([0,5]))

	_expect("local goods flows are published per settlement", left.get("flow_days", 0) > 0
		and left.get("local_net_supply", []).size() == goods.size()
		and left.local_consumption[gathered] > right.local_consumption[gathered]
		and right.local_consumption[gathered] > 0 and right.local_net_supply[gathered] == -right.local_consumption[gathered])
	var saved := Checkpoint.save_economy(ext)
	var reloaded := Checkpoint.restore_economy(ext, saved.chunks)
	var sample_now: Dictionary = ext.get_market_cell_snapshot(5)
	_expect("national first frame restores actual local consumption", reloaded.get("ok", false)
		and sample_now.flow_days == right.flow_days and sample_now.local_consumption == right.local_consumption
		and sample_now.local_net_supply == right.local_net_supply and sample_now.local_consumption[gathered] > 0)
	for index in saved.chunks.size():
		var frame: PackedByteArray = saved.chunks[index]
		if frame.decode_u16(6) != 38 or frame.decode_u32(8) == 0: continue
		var malformed: Array = saved.chunks.duplicate()
		var payload := frame.duplicate()
		payload.encode_s64(36, -1)
		malformed[index] = payload
		var bad_flow := Checkpoint.restore_economy(ext, malformed)
		_expect("reject negative production without losing local flow", bad_flow.get("reason") == "save_local_flow_row_invalid"
			and ext.get_market_cell_snapshot(5).local_consumption == right.local_consumption)
		break
	var alt := _setup_line_world(compiled, catalog, n, false, 6701, [0, 1, 2, 3, 4, 5], [5], true, 0, 0)
	var alt_boot: Dictionary = alt.bootstrap_economy({
		"cell_indices": PackedInt32Array([5]), "signature_ids": PackedInt32Array([merchant]),
		"population": PackedInt64Array([42]), "funds": PackedInt64Array([10000000])}, {"stock":stock, "price":prices})
	_expect("alternate capital bootstrapped", alt_boot.get("ok", false))
	var before := int(alt.get_economy_state_hash())
	var old_market: Dictionary = alt.get_market_cell_snapshot(5)
	var bad_geo := Checkpoint.restore_economy(alt, saved.chunks)
	_expect("a valid stream with the wrong sovereign anchor is rejected", not bad_geo.get("ok", true)
		and bad_geo.get("reason", "") == "economy_country_restore_order_or_hash_mismatch")
	var post: Dictionary = alt.get_market_cell_snapshot(5)
	_expect("anchor refusal leaves active world intact", alt.get_economy_state_hash() == before and post.get("ok", false)
		and post.stock == old_market.stock and post.price == old_market.price)
	var original := Checkpoint.save_economy(alt)
	_expect("begin replacement on live world", alt.begin_economy_restore().get("ok", false))
	_expect("valid replacement header stays private", alt.feed_economy_restore_chunk(original.chunks[0]).get("ok", false)
		and alt.get_economy_state_hash() == before)
	var broken: PackedByteArray = original.chunks[1].duplicate()
	broken.resize(broken.size() - 1)
	var refused: Dictionary = alt.feed_economy_restore_chunk(broken)
	_expect("short record frame rejected without mutating published state", refused.get("reason", "") == "save_chunk_header_invalid"
		and alt.get_economy_state_hash() == before)
	var incomplete := Checkpoint.restore_economy(alt, original.chunks.slice(0, -1))
	_expect("missing END releases session without altering market", incomplete.get("reason", "") == "restore_end_missing"
		and alt.get_economy_state_hash() == before)
	var missing: Array = original.chunks.duplicate()
	missing.remove_at(1)
	var partial := Checkpoint.restore_economy(alt, missing)
	_expect("incomplete record stream leaves existing world intact %s" % partial, not partial.get("ok", true)
		and partial.get("first_incomplete") == "pages" and not str(partial.get("reason")).contains("rollback_")
		and alt.get_economy_state_hash() == before and alt.get_market_cell_snapshot(5).get("stock") == old_market.stock)
	var replacement := Checkpoint.restore_economy(alt, original.chunks)
	_expect("successful replacement after invalid inputs %s" % replacement, replacement.get("ok", false)
		and alt.get_economy_state_hash() == before)
	if alt.get_economy_state_hash() == before:
		var continued := _advance_day(alt, 1)
		_expect("rejected load leaves world playable", continued.get("done", false) and not continued.get("fatal", true))
		var committed := Checkpoint.save_economy(alt)
		var committed_hash := int(alt.get_economy_state_hash())
		var checked_costs := false
		for index in committed.chunks.size():
			var frame: PackedByteArray = committed.chunks[index]
			if frame.decode_u16(6) != 3 or frame.decode_u32(8) == 0: continue
			var stride := int((frame.size() - 16) / frame.decode_u32(8))
			# Last fields of a cell are the cost, CPI and nine climate bytes.
			for field in ["cost", "cpi_low", "cpi_high"]:
				var damaged: Array = committed.chunks.duplicate()
				var data := frame.duplicate()
				if field == "cost": data.encode_s64(16 + stride - 21, -1)
				else: data.encode_s32(16 + stride - 13, 4095 if field == "cpi_low" else 4194305)
				damaged[index] = data
				var invalid_cost := Checkpoint.restore_economy(alt, damaged)
				_expect("reject %s and preserve committed day %s" % [field, invalid_cost],
					invalid_cost.get("reason") == "save_cell_cost_index_invalid"
					and alt.get_economy_state_hash() == committed_hash)
			checked_costs = true
			break
		_expect("validated cell cost record", checked_costs)
		var found_flow := false
		for i in committed.chunks.size():
			var sample: PackedByteArray = committed.chunks[i]
			if sample.decode_u16(6) != 38: continue
			found_flow = true
			var malformed: Array = committed.chunks.duplicate()
			var payload := sample.duplicate()
			payload.encode_s32(16, -1)
			malformed[i] = payload
			var bad_days := Checkpoint.restore_economy(alt, malformed)
			_expect("invalid local flow period is atomic", bad_days.get("reason") == "save_local_flow_range_invalid"
				and alt.get_economy_state_hash() == committed_hash)
			malformed.remove_at(i)
			var absent := Checkpoint.restore_economy(alt, malformed)
			_expect("missing local flow record is atomic", absent.get("reason") == "save_local_flow_missing"
				and alt.get_economy_state_hash() == committed_hash)
			break
		_expect("validated local flow block", found_flow)
		missing = committed.chunks.duplicate()
		missing.remove_at(1)
		partial = Checkpoint.restore_economy(alt, missing)
		_expect("rollback committed market after missing record %s" % partial, not partial.get("ok", true)
			and partial.get("first_incomplete") == "pages" and not str(partial.get("reason")).contains("rollback_")
			and alt.get_economy_state_hash() == committed_hash)
		continued = _advance_day(alt, 2)
		_expect("next committed day after failed replacement", continued.get("done", false) and not continued.get("fatal", true))
		replacement = Checkpoint.restore_economy(alt, committed.chunks)
		_expect("hot load earlier day %s" % replacement, replacement.get("ok", false) and alt.get_economy_state_hash() == committed_hash)
	var other := _setup_line_world(compiled, catalog, n, false, 6701, [0, 1, 2, 3, 4, 5], [0], true, 0, 1)
	var rejected := Checkpoint.restore_economy(other, saved.chunks)
	_expect("regional rules cannot install a national save", not bool(rejected.get("ok", true)))
	for invalid in [{"market_scope": 2}, {"market_scope": 0.2}, {"world_difficulty": "4"}, {"world_difficulty": 5}, {"world_difficulty": 4, "market_scope": 0},
			{"world_difficulty": 0, "market_scope": 1},
			{"world_difficulty": 2, "market_scope": 0},
			{"world_difficulty": 3, "market_scope": 0},
			{"world_difficulty": 1, "market_scope": 0, "preset_need_scale_q16": WorldDifficulty.need_scale_q16(1)},
			{"world_difficulty": 1, "market_scope": 0, "need_scale_by_tier_q16": WorldDifficulty.need_scale_q16(1),
				"preset_need_scale_q16": WorldDifficulty.need_scale_q16(1),
				"survival_scale_q16": WorldDifficulty.survival_scale_q16(1),
				"preset_survival_scale_q16": WorldDifficulty.survival_scale_q16(1),
				"elasticity_curve_q16": WorldDifficulty.elasticity_curve_q16(0),
				"preset_elasticity_curve_q16": WorldDifficulty.elasticity_curve_q16(1)},
			{"world_difficulty": 2, "market_scope": 1, "need_scale_by_tier_q16": WorldDifficulty.need_scale_q16(2),
				"preset_need_scale_q16": WorldDifficulty.need_scale_q16(2),
				"survival_scale_q16": WorldDifficulty.survival_scale_q16(0),
				"preset_survival_scale_q16": WorldDifficulty.survival_scale_q16(2),
				"elasticity_curve_q16": WorldDifficulty.elasticity_curve_q16(2),
				"preset_elasticity_curve_q16": WorldDifficulty.elasticity_curve_q16(2)},
			{"family_max_per_district": 5}]:
		var rules := _economy_profile(false)
		rules.merge(invalid, true)
		var bad := _new_ext(compiled, n)
		var result: Dictionary = bad.configure_economy(catalog, rules, n, 6701)
		_expect("reject malformed world rules %s" % invalid, not result.get("ok", true)
			and result.get("reason", "") == "economy_world_rules_invalid")
	_test_disconnected_countries(compiled, catalog, merchant, gathered)


func _test_disconnected_countries(compiled: Dictionary, catalog: Dictionary, merchant: int, food: int) -> void:
	var n := 7
	for level in range(WorldDifficulty.COUNT):
		var ext := _new_ext(compiled, n)
		ext.configure_country(catalog, {"country_runtime_mode": "ACTIVE",
			"starting_technology_ids": PackedStringArray()}, n, 1997)
		var zeros := PackedByteArray()
		zeros.resize(n)
		var land := zeros.duplicate()
		land.fill(4)
		ext.bootstrap_country({"country_ids": PackedStringArray(["a", "b"]),
			"country_names": PackedStringArray(["Alpha", "Beta"]),
			"country_cash": PackedInt64Array([0, 0]), "capital_cells": PackedInt32Array([0, 4]),
			"territory_offsets": PackedInt32Array([0, 3, 5]), "territory_cells": PackedInt32Array([0, 1, 6, 3, 4])}, zeros)
		ext.capture_country_district_topology(_line_neighbors(n), land, zeros, zeros, zeros)
		var profile := _economy_profile(false)
		profile.world_difficulty = level
		profile.market_scope = WorldDifficulty.preset(level).market_scope
		profile.need_scale_by_tier_q16 = WorldDifficulty.need_scale_q16(level)
		profile.preset_need_scale_q16 = WorldDifficulty.need_scale_q16(level)
		profile.survival_scale_q16 = WorldDifficulty.survival_scale_q16(level)
		profile.preset_survival_scale_q16 = WorldDifficulty.survival_scale_q16(level)
		profile.elasticity_curve_q16 = WorldDifficulty.elasticity_curve_q16(level)
		profile.preset_elasticity_curve_q16 = WorldDifficulty.elasticity_curve_q16(level)
		ext.configure_economy(catalog, profile, n, 1997)
		_capture_line_trade_topology(ext, n)
		var stock := PackedInt64Array()
		stock.resize(n * compiled.good_ids.size())
		stock[food] = 9000000
		stock[4 * compiled.good_ids.size() + food] = 7000000
		var boot: Dictionary = ext.bootstrap_economy({"cell_indices": PackedInt32Array([0, 4, 6]),
			"signature_ids": PackedInt32Array([merchant, merchant, merchant]),
			"population": PackedInt64Array([90, 80, 60]), "funds": PackedInt64Array([900000, 800000, 600000])}, {"stock": stock})
		_expect("level %d boots" % level, boot.get("ok", false))
		if not bool(boot.get("ok", false)):
			continue
		var home: Dictionary = ext.get_market_cell_snapshot(0)
		var foreign: Dictionary = ext.get_market_cell_snapshot(4)
		var remote: Dictionary = ext.get_market_cell_snapshot(6)
		_expect("level %d separates sovereign inventories" % level, home.market_id != foreign.market_id
			and home.stock[food] == 9000000 and foreign.stock[food] == 7000000)
		_expect("level %d keeps unowned cells separate" % level,
			ext.get_market_cell_snapshot(2).market_id != ext.get_market_cell_snapshot(5).market_id)
		var district_markets := int(WorldDifficulty.preset(level).market_scope) == WorldDifficulty.MarketScope.ADMIN_DISTRICT
		_expect("level %d enclave scope and family exclusion" % level, remote.family_founding_reason == "no_district"
			and remote.world_difficulty == level and (remote.market_id == home.market_id) == (not district_markets)
			and remote.stock[food] == (0 if district_markets else 9000000))


func _test_empty_land_food_buffer(compiled: Dictionary, catalog: Dictionary) -> void:
	var baseline := PackedInt64Array()
	for cells in [2, 258]:
		var ext := _setup_line_world(compiled, catalog, cells, false, 6718, range(cells), [0], true, 0, 0)
		var merchant := (catalog.signature_keys as PackedStringArray).find("merchant|default")
		var stock := PackedInt64Array()
		stock.resize(cells * catalog.good_ids.size())
		stock[catalog.good_ids.find("gathered_plants")] = 90000007
		var boot: Dictionary = ext.bootstrap_economy({"cell_indices": PackedInt32Array([0, 1]),
			"signature_ids": PackedInt32Array([merchant, merchant]), "population": PackedInt64Array([40, 120]),
			"funds": PackedInt64Array([1000000000, 3000000000])}, {"stock": stock})
		_expect("food weights bootstrap %d cells" % cells, boot.get("ok", false))
		var report := _advance_day(ext, 1)
		_expect("food weights conserve all ledgers", report.get("done", false) and report.goods_error == 0
			and report.money_error == 0 and report.population_error == 0)
		var first: Dictionary = ext.get_population_cell_summary(0)
		var second: Dictionary = ext.get_population_cell_summary(1)
		var shares := PackedInt64Array([first.food_stock_eq, second.food_stock_eq])
		_expect("food buffer follows resident demand including exact remainder %s" % str(shares),
			shares[0] > 0 and shares[0] == (shares[0] + shares[1]) * first.population / (first.population + second.population))
		if baseline.is_empty():
			baseline = shares
		else:
			_expect("256 empty national cells neither dilute nor receive buffers", shares == baseline
				and ext.get_population_cell_summary(257).food_stock_eq == 0)


func _test_national_pickups(compiled: Dictionary, catalog: Dictionary) -> void:
	var ext := _setup_line_world(compiled, catalog, 3, false, 6720, [0, 1, 2], [0], true, 10000000, 0)
	var country := int(ext.get_country_cell_summary(0).country_handle)
	var merchant := int(compiled.signature_keys.find("merchant|default"))
	var good := int(compiled.good_ids.find("raw_hide"))
	var stock := PackedInt64Array()
	stock.resize(compiled.good_ids.size() * 3)
	stock[good] = 1000
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 1]), "signature_ids": PackedInt32Array([merchant, merchant]),
		"population": PackedInt64Array([20, 20]), "funds": PackedInt64Array([1000000, 1000000]),
	}, {"stock": stock})
	_expect("two merchants and one empty pickup cell", boot.get("ok", false))
	if not boot.get("ok", false): return
	var price := int(ext.get_market_cell_snapshot(0).price[good])
	var first := int(ext.get_country_report().economy_asset_transactions.next_transaction_id)
	# Empty site requests first. The two live sites then compete for the same lot.
	var ticket: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([37, 37, 37]), "effective_days": PackedInt64Array([1, 1, 1]),
		"sequences": PackedInt64Array([701, 702, 703]), "target_handles": PackedInt64Array([country, country, country]),
		"i32_0": PackedInt32Array([2, 1, 0]), "i32_1": PackedInt32Array([good, good, good]),
		"i64_0": PackedInt64Array([97, 751, 601]), "i64_1": PackedInt64Array([100000, 100000, 100000])})
	_expect("all three purchase intents admitted", ticket.get("accepted") == 3)
	var result := _advance_day(ext, 1)
	var paid := []
	for id in range(first, ext.get_country_report().economy_asset_transactions.next_transaction_id):
		var tx: Dictionary = ext.get_country_economy_asset_transaction(id)
		if tx.get("operation") == 9:
			_expect("national payment balanced", tx.conservation_ok and tx.country_cash_before - tx.country_cash_after == tx.committed_cash)
			paid.append(tx.committed_cash)
	_expect("only live merchants settle in sequence, no shared-stock overdraft %s" % [paid],
		paid == [ceili(751.0 * price / 1000), ceili(249.0 * price / 1000)])
	_expect("two pickups withdraw the single lot only once", result.get("done", false) and result.goods_error == 0
		and result.money_error == 0 and ext.get_market_cell_snapshot(0).stock[good] == 0
		and ext.get_market_cell_snapshot(1).stock[good] == 0)
