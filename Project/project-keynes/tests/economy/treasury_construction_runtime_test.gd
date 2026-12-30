extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const EconomyFacadeScript = preload("res://scripts/economy/economy_facade.gd")

var _failures := 0


func _init() -> void:
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("construction catalog compiles", bool(catalog.get("ok", false)))
	if bool(catalog.get("ok", false)):
		catalog.erase("ok")
		_test_catalog_hides_locked_buildings(catalog)
		var profile: Dictionary = load(
			"res://data/economy/default_economy.tres").to_native_profile()
		profile.market_runtime_mode = "ACTIVE"
		profile.market_cycle_days = 5
		_test_private_investment_by_regime(catalog, profile)
		_test_clan_suspended_building_demand_gating(catalog, profile)
		_test_market_funded_build(catalog, profile)
		_test_missing_local_resource_rejected(catalog, profile)
		_test_batch_construction(catalog, profile)
		_test_cash_failure_is_atomic(catalog, profile)
		if not OS.get_cmdline_user_args().has("--regime-only"):
			_test_gm_treasury_mint(catalog, profile)
			_test_grouped_material_planner(catalog, profile)
			_test_early_military_material_substitutes(catalog, profile)
	print("=== treasury construction runtime: %d failures ===" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_private_investment_by_regime(catalog: Dictionary, profile: Dictionary) -> void:
	for regime in [
		"subsidized_construction,mandatory_registration,investment_ban",
		"subsidized_construction,mandatory_registration,free_market",
		"non_intervention,mandatory_registration,free_market",
		"non_intervention,free_movement,free_market",
	]:
		var ext := _fixture(catalog, profile, 0, {}, PackedStringArray(), "", 0, regime)
		_expect("%s investment fixture bootstraps" % regime, ext != null)
		if ext == null:
			continue
		var reviews := 0
		var starts := 0
		for period in range(12):
			var report := _run_day(ext, period)
			if not report.get("done", false) or report.get("money_error", 1) != 0 or report.get("goods_error", 1) != 0:
				_expect("%s investment settlement conserves ledgers" % regime, false)
				return
			reviews += int(report.investment_review_cells)
			starts += int(report.building_investment_buildings_started)
		if regime.contains("investment_ban"):
			_expect("investment_ban skips all private investment reviews and starts", reviews == 0 and starts == 0)
			_test_investment_switch(ext)
		else:
			_expect("%s permits private investment" % regime, reviews > 0 and starts > 0)


func _test_clan_suspended_building_demand_gating(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.building_severe_loss_cycles = 3
	var building_ids: PackedStringArray = catalog.building_type_ids
	var goods: PackedStringArray = catalog.good_ids
	var signatures: PackedStringArray = catalog.signature_keys
	var merchant_sig := signatures.find("merchant|default")
	var kinds: PackedInt32Array = catalog.building_kinds
	var owner_profs: PackedInt32Array = catalog.building_owner_profession_ids
	var prof_ids: PackedStringArray = catalog.profession_ids
	var input_offsets: PackedInt32Array = catalog.building_input_offsets
	var input_required: PackedInt32Array = catalog.building_input_required_q16
	var cand_offsets: PackedInt32Array = catalog.building_input_candidate_offsets
	var cand_goods: PackedInt32Array = catalog.building_input_candidate_good_ids
	var output_offsets: PackedInt32Array = catalog.building_output_offsets
	var output_goods: PackedInt32Array = catalog.building_output_good_ids
	var loom_id := -1
	var cloth_good := -1
	var hard_input_good := -1
	var artisan_sig := -1
	for b in range(building_ids.size()):
		if int(kinds[b]) == 2 or int(kinds[b]) == 3:
			continue
		if int(output_offsets[b]) >= int(output_offsets[b + 1]):
			continue
		var found_hard := -1
		for edge in range(int(input_offsets[b]), int(input_offsets[b + 1])):
			if int(input_required[edge]) >= 65536 and int(cand_offsets[edge]) < int(cand_offsets[edge + 1]):
				found_hard = int(cand_goods[int(cand_offsets[edge])])
				break
		if found_hard < 0:
			continue
		var owner_prof := int(owner_profs[b])
		if owner_prof < 0 or owner_prof >= prof_ids.size():
			continue
		var sig := signatures.find("%s|default" % String(prof_ids[owner_prof]))
		if sig < 0:
			continue
		loom_id = b
		cloth_good = int(output_goods[int(output_offsets[b])])
		hard_input_good = found_hard
		artisan_sig = sig
		break
	if loom_id < 0 or cloth_good < 0 or hard_input_good < 0 or artisan_sig < 0 or merchant_sig < 0:
		_expect("clan suspended demand fixture catalog entries exist", false)
		return
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var max_prices: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	prices[cloth_good] = 1
	max_prices[cloth_good] = 1
	catalog.good_default_price = prices
	catalog.good_reference_max_price = max_prices
	var ext := _new_ext(catalog)
	var technology_indices := PackedInt32Array()
	for technology_id in range((catalog.technology_ids as PackedStringArray).size()):
		technology_indices.append(technology_id)
	var configured: Dictionary = ext.configure_country(catalog, {
		"country_runtime_mode": "ACTIVE",
	}, 1, 915)
	var country_boot: Dictionary = ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.player"]),
		"country_names": PackedStringArray(["Player"]),
		"regime_ids": PackedStringArray(["subsidized_construction,mandatory_registration,investment_ban"]),
		"country_cash": PackedInt64Array([100000000]),
		"territory_offsets": PackedInt32Array([0, 1]),
		"territory_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, technology_indices.size()]),
		"technology_indices": technology_indices,
		"treasury_offsets": PackedInt32Array([0, 0]),
		"treasury_good_indices": PackedInt32Array(),
		"treasury_quantities": PackedInt64Array(),
	}, PackedByteArray([0]))
	var econ_configured: Dictionary = ext.configure_economy(catalog, profile, 1, 915)
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000000)
	var econ_boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([artisan_sig, merchant_sig]),
		"population": PackedInt64Array([3, 1]),
		"funds": PackedInt64Array([1000000000000, 1000000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([loom_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan_sig]),
		"building_counts": PackedInt64Array([3]),
	})
	_expect("clan suspended demand fixture bootstraps",
		bool(configured.get("ok", false))
		and bool(country_boot.get("ok", false))
		and bool(econ_configured.get("ok", false))
		and bool(econ_boot.get("ok", false)))
	if not bool(econ_boot.get("ok", false)):
		return
	var suspended_period := -1
	var ema_at_suspension := -1
	for period in range(12):
		var report := _run_day(ext, period)
		if not bool(report.get("done", false)) or int(report.get("money_error", 1)) != 0 or int(report.get("goods_error", 1)) != 0:
			_expect("clan suspended demand fixture conserves ledgers before suspension", false)
			return
		var bsnap: Dictionary = ext.get_building_cell_snapshot(0)
		var g := (bsnap.group_type_ids as PackedInt32Array).find(loom_id)
		if g >= 0 and int((bsnap.operating_state as PackedByteArray)[g]) == 1:
			suspended_period = period
			var msnap: Dictionary = ext.get_market_cell_snapshot(0)
			ema_at_suspension = int((msnap.business_demand_ema as PackedInt64Array)[hard_input_good])
			break
	_expect("early_clan loss-making building reaches suspension", suspended_period >= 0)
	if suspended_period < 0:
		return
	var zero_desired_every_period := true
	var final_count := -1
	var final_state := -1
	var final_ema := -1
	var conserved := true
	for offset in range(1, 10):
		var report := _run_day(ext, suspended_period + offset)
		conserved = conserved and bool(report.get("done", false)) \
			and int(report.get("population_error", 1)) == 0 \
			and int(report.get("money_error", 1)) == 0 \
			and int(report.get("goods_error", 1)) == 0
		var bsnap: Dictionary = ext.get_building_cell_snapshot(0)
		var g := (bsnap.group_type_ids as PackedInt32Array).find(loom_id)
		final_count = int((bsnap.group_counts as PackedInt64Array)[g]) if g >= 0 else 0
		final_state = int((bsnap.operating_state as PackedByteArray)[g]) if g >= 0 else -1
		var msnap: Dictionary = ext.get_market_cell_snapshot(0)
		var desired := int((msnap.desired_business_demand as PackedInt64Array)[hard_input_good])
		final_ema = int((msnap.business_demand_ema as PackedInt64Array)[hard_input_good])
		if desired != 0:
			zero_desired_every_period = false
	_expect("early_clan retains unliquidated suspended buildings",
		final_count == 3 and final_state == 1)
	_expect("unviable suspended building under early_clan emits zero desired business demand",
		zero_desired_every_period)
	_expect("hard input business_demand_ema decays after unviable suspension",
		ema_at_suspension > 0 and final_ema < ema_at_suspension)
	_expect("clan suspended demand gating preserves ledger conservation", conserved)


func _test_investment_switch(ext: Object) -> void:
	var handle := int(ext.get_country_cell_summary(0).country_handle)
	var period := 12
	for regime in ["free_market", "investment_ban"]:
		var day := period * 5
		var batch := preload("res://scripts/country/country_command_batch.gd").pack([{
			"opcode": CountryFacade.Opcode.SET_POLITICAL_REGIME, "target_handle": handle,
			"stable_id": regime, "effective_day": day, "sequence": day,
		}], false, CountryFacade.TAX_MODE_PERCENT_BP)
		var commit_ok: bool = ext.submit_country_commands(batch).get("ok", false) \
			and ext.run_country_slice({"day_index": day}).get("ok", false)
		var active_keys: PackedStringArray = ext.get_country_political_regime_snapshot(handle).get(
			"active_regime_keys", PackedStringArray())
		_expect("switch to %s commits" % regime, commit_ok and active_keys.has(regime))
		var reviews := 0
		for step in range(12):
			var report := _run_day(ext, period)
			reviews += int(report.investment_review_cells)
			period += 1
		_expect("investment follows committed regime %s" % regime,
			reviews == 0 if regime == "investment_ban" else reviews > 0)


func _test_gm_treasury_mint(catalog: Dictionary, profile: Dictionary) -> void:
	var ext := _fixture(catalog, profile, 100000000)
	_expect("GM mint fixture bootstraps", ext != null)
	if ext == null:
		return
	_run_day(ext, 0)
	var country: Dictionary = ext.get_country_cell_summary(0)
	var handle := int(country.country_handle)
	var before := int(ext.get_country_treasury_snapshot(handle).get("cash", -1))
	var facade := EconomyFacadeScript.new()
	facade._world_ext = ext
	facade._configured = true
	facade._catalog = catalog
	var mint: Dictionary = facade.mint_to_treasury(handle, 0, 100000000, 1, 801)
	_expect("GM mint and transfer queue together", bool(mint.get("ok", false)))
	var report := _run_day(ext, 1)
	_expect("GM mint adds exactly 10000 currency to treasury",
		int(ext.get_country_treasury_snapshot(handle).get("cash", -1)) == before + 100000000)
	_expect("GM mint preserves native conservation",
		int(report.get("money_error", 1)) == 0
		and int(report.get("population_error", 1)) == 0
		and int(report.get("goods_error", 1)) == 0)


func _test_catalog_hides_locked_buildings(catalog: Dictionary) -> void:
	var facade = EconomyFacadeScript.new()
	facade._catalog = catalog
	var ids: PackedStringArray = catalog.get(
		"building_type_ids", PackedStringArray())
	var availability := PackedByteArray()
	availability.resize(ids.size())
	for type_id in range(ids.size()):
		availability[type_id] = 1 if type_id % 2 == 0 else 0
	var first_page: Dictionary = facade.construction_catalog(
		"", 0, 3, availability)
	var second_page: Dictionary = facade.construction_catalog(
		"", 3, 3, availability)
	var first_type_ids: PackedInt32Array = first_page.get(
		"type_ids", PackedInt32Array())
	var second_type_ids: PackedInt32Array = second_page.get(
		"type_ids", PackedInt32Array())
	var expected_total: int = int((ids.size() + 1) / 2)
	_expect("construction catalog excludes technology-locked buildings",
		int(first_page.get("total", -1)) == expected_total \
		and _all_even(first_type_ids) and _all_even(second_type_ids))
	_expect("technology-filtered construction catalog paginates unlocked rows",
		int(first_page.get("offset", -1)) == 0 \
		and first_type_ids.size() == mini(3, expected_total) \
		and int(second_page.get("offset", -1)) == mini(3, expected_total))


func _all_even(values: PackedInt32Array) -> bool:
	for value in values:
		if value % 2 != 0:
			return false
	return true


func _test_missing_local_resource_rejected(catalog: Dictionary, profile: Dictionary) -> void:
	var ext := _fixture(catalog, profile, 1000000000000, {}, PackedStringArray(),
		"", 0, "subsidized_construction,mandatory_registration,investment_ban", PackedStringArray(["coal", "arable_land"]))
	_expect("missing-resource fixture bootstraps", ext != null)
	if ext == null:
		return
	_expect("missing-resource fixture publishes day 0", bool(_run_day(ext, 0).get("done", false)))
	var handle := int(ext.get_country_cell_summary(0).country_handle)
	var building_ids: PackedStringArray = catalog.building_type_ids
	var coal_mine_id := building_ids.find("coal_mine")
	var bast_camp_id := building_ids.find("bast_fiber_camp")
	var bloomery_id := building_ids.find("bloomery")
	_expect("catalog defines coal_mine, bast_fiber_camp, and bloomery",
		coal_mine_id >= 0 and bast_camp_id >= 0 and bloomery_id >= 0)
	if coal_mine_id < 0 or bast_camp_id < 0 or bloomery_id < 0:
		return
	var snapshot: Dictionary = ext.get_building_cell_snapshot(0)
	var present: PackedByteArray = snapshot.get("building_local_resources_present", PackedByteArray())
	_expect("snapshot marks buildings with missing local extract/capacity resources as absent",
		present.size() == building_ids.size()
		and int(present[coal_mine_id]) == 0
		and int(present[bast_camp_id]) == 0
		and int(present[bloomery_id]) == 1)
	var quotes: Dictionary = ext.get_treasury_construction_quotes(
		handle, 0, PackedInt32Array([coal_mine_id, bast_camp_id, bloomery_id]))
	_expect("quotes refuse missing local extract and capacity resources",
		bool(quotes.get("ok", false))
		and int(quotes.eligible[0]) == 0
		and String(quotes.reason_codes[0]) == "construction_resource_unavailable"
		and int(quotes.eligible[1]) == 0
		and String(quotes.reason_codes[1]) == "construction_resource_unavailable"
		and int(quotes.eligible[2]) == 1)
	var cash_before := int(ext.get_country_treasury_snapshot(handle).cash)
	var before_coal := _type_total(snapshot, coal_mine_id)
	var submit := _submit(ext, handle, coal_mine_id, 703)
	_expect("missing-resource build queues for boundary revalidation", bool(submit.get("ok", false)))
	var report := _run_day(ext, 1)
	var receipts: Array = ext.get_construction_command_receipts(0, 8).get("receipts", [])
	var receipt: Dictionary = receipts[0] if not receipts.is_empty() else {}
	var after: Dictionary = ext.get_building_cell_snapshot(0)
	_expect("missing-resource build settles rejected with zero spend and zero buildings",
		bool(report.get("done", false))
		and not bool(receipt.get("ok", true))
		and String(receipt.get("code", "")) == "construction_resource_unavailable"
		and int(receipt.get("cash_paid", -1)) == 0
		and int(ext.get_country_treasury_snapshot(handle).cash) == cash_before
		and _type_total(after, coal_mine_id) == before_coal)


func _test_batch_construction(catalog: Dictionary, profile: Dictionary) -> void:
	var ext := _fixture(catalog, profile, 1000000000000)
	_run_day(ext, 0)
	var handle := int(ext.get_country_cell_summary(0).country_handle)
	var candidate := _eligible_candidate(ext, catalog, handle)
	var ids := PackedInt32Array([candidate])
	var before: Dictionary = ext.get_building_cell_snapshot(0)
	for invalid in [-1, 0, 2, 1001]:
		_expect("invalid batch rejected %d" % invalid,
			not ext.queue_treasury_sponsored_build(handle, 0, candidate, 5, 710, invalid).ok
			and not ext.get_treasury_construction_quotes(handle, 0, ids, invalid).ok)
	var walls := PackedInt32Array([catalog.building_type_ids.find("stone_walls")])
	var unique: Dictionary = ext.get_treasury_construction_quotes(handle, 0, walls, 10)
	_expect("fortification rejects stacked quantities", unique.eligible[0] == 0
		and unique.reason_codes[0] == "construction_single_only")
	var quote: Dictionary = ext.get_treasury_construction_quotes(handle, 0, ids, 10)
	_expect("ten buildings affordable", quote.eligible[0] == 1 and quote.cash_required[0] > 0)
	var cash := int(ext.get_country_treasury_snapshot(handle).cash)
	_expect("batch queues once", ext.queue_treasury_sponsored_build(handle, 0, candidate, 5, 711, 10).ok)
	var next: Dictionary = ext.get_treasury_construction_quotes(handle, 0, ids, 10)
	_expect("paused quote includes the whole order without spending",
		next.ordered_counts[0] == 10 and next.reserved_cash == quote.cash_required[0]
		and ext.get_country_treasury_snapshot(handle).cash == cash
		and _type_total(ext.get_building_cell_snapshot(0), candidate) == _type_total(before, candidate))
	var checkpoint: Dictionary = ext.capture_economy_ecp2(0)
	var restored := _fixture(catalog, profile, 1000000000000)
	var loaded: Dictionary = restored.restore_economy_ecp2(checkpoint.get("bytes", PackedByteArray()))
	_expect("paused order survives ECP2 capture and restore", checkpoint.ok and loaded.ok)
	if loaded.ok:
		var restored_quote: Dictionary = restored.get_treasury_construction_quotes(handle, 0, ids, 10)
		_expect("restored order reserves the same cash and quantity",
			restored_quote.ordered_counts == next.ordered_counts and restored_quote.reserved_cash == next.reserved_cash)
		_run_day(restored, 1)
		var settled: Dictionary = restored.get_treasury_construction_quotes(handle, 0, ids, 10)
		_expect("restored batch moves from ordered to pending or built exactly once",
			settled.ordered_counts[0] == 0 and settled.reserved_cash == 0
			and settled.existing_counts[0] + settled.pending_counts[0] == _type_total(before, candidate) + 10)
	var report := _run_day(ext, 1)
	var receipts: Array = ext.get_construction_command_receipts(0, 8).receipts
	_expect("ten sponsored units are accounted for by one delivery order", receipts.size() == 1
		and receipts[0].get("ordered_units", -1) == 10 and receipts[0].get("accepted_units", -1) == 10)
	_expect("batch settles exactly once at quoted cost", receipts.size() == 1 and receipts[0].ok
		and receipts[0].cash_paid == quote.cash_required[0]
		and _type_total(ext.get_building_cell_snapshot(0), candidate) == _type_total(before, candidate) + 10
		and ext.get_treasury_construction_quotes(handle, 0, ids, 10).ordered_counts[0] == 0)
	_expect("batch conserves cash and goods", report.money_error == 0 and report.goods_error == 0)
	var exact := _fixture(catalog, profile, quote.cash_required[0])
	_run_day(exact, 0)
	_expect("exact cash pays for a single batch", exact.get_treasury_construction_quotes(handle, 0, ids, 10).eligible[0] == 1
		and exact.queue_treasury_sponsored_build(handle, 0, candidate, 5, 712, 10).ok)
	var more: Dictionary = exact.get_treasury_construction_quotes(handle, 0, ids, 10)
	_expect("second batch cannot spend the same cash", more.eligible[0] == 0
		and more.reason_codes[0] == "construction_treasury_cash_insufficient")
	var tech := PackedStringArray(["tech.deadwood_collection", "tech.military.war_bands"])
	var lodge := PackedInt32Array([catalog.building_type_ids.find("warrior_lodge")])
	for count in [10, 100, 1000]:
		var materials := _fixture(catalog, profile, 1000000000000, {"logs": 0}, tech,
			"logs", count * 30000, "non_intervention,free_movement,free_market")
		_run_day(materials, 0)
		var military: Dictionary = materials.get_treasury_construction_quotes(handle, 0, lodge, count)
		_expect("military batch %d uses full treasury recipe under private construction" % count,
			military.eligible[0] == 1 and military.treasury_goods_used[0] == count * 30000)
	# Day zero also consumes logs. Leave enough for one mixed-source batch,
	# but less than the 450000 local units needed to cover both batches.
	var stock := _fixture(catalog, profile, 1000000000000, {"logs": 450000}, tech, "logs", 150000)
	_expect("mixed-source fixture commits day zero", bool(_run_day(stock, 0).get("done", false)))
	var local_logs := _market_good_stock(stock, "logs")
	_expect("local logs cover exactly one mixed-source batch", local_logs >= 150000 and local_logs < 450000)
	var combined: Dictionary = stock.get_treasury_construction_quotes(handle, 0, lodge, 10)
	_expect("lot uses treasury and local market", combined.eligible[0] == 1
		and combined.treasury_goods_used[0] == 150000 and combined.market_goods_used[0] == 150000
		and stock.queue_treasury_sponsored_build(handle, 0, lodge[0], 5, 713, 10).ok)
	var empty: Dictionary = stock.get_treasury_construction_quotes(handle, 0, lodge, 10)
	_expect("paused orders reserve both material sources", empty.eligible[0] == 0
		and empty.reason_codes[0] == "construction_materials_insufficient"
		and empty.treasury_goods_used[0] == 0 and empty.material_available[0] == _market_good_stock(stock, "logs") - 150000)


func _test_market_funded_build(catalog: Dictionary, profile: Dictionary) -> void:
	var ext := _fixture(catalog, profile, 1000000000000)
	_expect("funded fixture bootstraps", ext != null)
	if ext == null:
		return
	_expect("funded fixture publishes its initial resource snapshot",
		bool(_run_day(ext, 0).get("done", false)))
	var country: Dictionary = ext.get_country_cell_summary(0)
	var candidate := _eligible_candidate(ext, catalog, int(country.country_handle))
	_expect("at least one quoted building is eligible", candidate >= 0)
	if candidate < 0:
		return
	var submit := _submit(ext, int(country.country_handle), candidate, 701)
	_expect("treasury-sponsored build queues", bool(submit.get("ok", false)))
	var buildings_before: Dictionary = ext.get_building_cell_snapshot(0)
	var report := _run_day(ext, 1)
	var receipts: Array = ext.get_construction_command_receipts(0, 8).get(
		"receipts", [])
	var receipt: Dictionary = receipts[0] if not receipts.is_empty() else {}
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	_expect("funded command settles successfully",
		bool(report.get("done", false)) and bool(receipt.get("ok", false)) and
		int(receipt.get("sequence", 0)) == 701 and
		int(receipt.get("cash_paid", 0)) > 0 and
		int(receipt.get("market_goods_used", 0)) > 0)
	# The fixture also settles its own starter buildings during the first day, so
	# the contract is the quoted type's delta: exactly one more pending-or-built
	# group of that building after the formal command settles.
	_expect("successful command adds one pending or completed quoted building",
		int(receipt.get("type_id", -1)) == candidate and
		_type_total(buildings, candidate) ==
			_type_total(buildings_before, candidate) + 1)
	_expect("funded construction preserves economy conservation",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)
	var asset_report: Dictionary = ext.get_country_report().get(
		"economy_asset_transactions", {})
	_expect("treasury construction uses the Country asset bridge",
		int(asset_report.get("completed", 0)) >= 1
		and int(asset_report.get("prepared", 0)) >= 1
		and int(asset_report.get("commit_decisions", 0)) >= 1
		and int(asset_report.get("ledger_failures", -1)) == 0)


func _test_cash_failure_is_atomic(catalog: Dictionary, profile: Dictionary) -> void:
	var ext := _fixture(catalog, profile, 0)
	_expect("cashless fixture bootstraps", ext != null)
	if ext == null:
		return
	_expect("cashless fixture publishes its initial resource snapshot",
		bool(_run_day(ext, 0).get("done", false)))
	var country: Dictionary = ext.get_country_cell_summary(0)
	var candidate := _cash_blocked_candidate(ext, catalog, int(country.country_handle))
	_expect("quote exposes treasury cash insufficiency", candidate >= 0)
	if candidate < 0:
		return
	var treasury_before: Dictionary = ext.get_country_treasury_snapshot(
		int(country.country_handle))
	var submit := _submit(ext, int(country.country_handle), candidate, 702)
	_expect("cashless command still queues for boundary revalidation",
		bool(submit.get("ok", false)))
	var report := _run_day(ext, 1)
	var receipts: Array = ext.get_construction_command_receipts(0, 8).get(
		"receipts", [])
	var receipt: Dictionary = receipts[0] if not receipts.is_empty() else {}
	var treasury_after: Dictionary = ext.get_country_treasury_snapshot(
		int(country.country_handle))
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var goods_before: PackedInt64Array = treasury_before.get(
		"quantities", PackedInt64Array())
	var goods_after: PackedInt64Array = treasury_after.get(
		"quantities", PackedInt64Array())
	_expect("cashless command settles with stable failure code and zero spend",
		not bool(receipt.get("ok", true)) and
		String(receipt.get("code", "")) ==
			"construction_treasury_cash_insufficient" and
		int(receipt.get("cash_paid", -1)) == 0 and
		int(receipt.get("treasury_goods_used", -1)) == 0 and
		int(receipt.get("market_goods_used", -1)) == 0)
	_expect("failed command does not change treasury or start construction",
		int(treasury_after.get("cash", -1)) == int(treasury_before.get("cash", -2)) and
		goods_after == goods_before and
		_sum_i64(buildings.get("construction_counts", PackedInt64Array())) == 0)
	var asset_report: Dictionary = ext.get_country_report().get(
		"economy_asset_transactions", {})
	_expect("rejected treasury path does not report a ledger failure",
		int(asset_report.get("ledger_failures", -1)) == 0)
	_expect("failed construction preserves economy conservation",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_grouped_material_planner(source_catalog: Dictionary,
		profile: Dictionary) -> void:
	# Design 8⑤: each construction group picks and meters its own material,
	# physical = ceil(quantity * Q16 / efficiency) per group. Halve raw_stone
	# in the first group only; a pooled bill would charge both groups at the
	# better efficiency and come out short of this total. The bill is kept
	# small so the fixture market's own agents never draw on that stock.
	var stone_id := (source_catalog.good_ids as PackedStringArray).find("raw_stone")
	var building_id := (source_catalog.building_type_ids as PackedStringArray).find(
		"pottery_kiln")
	_expect("grouped-material fixture IDs exist", stone_id >= 0 and building_id >= 0)
	if stone_id < 0 or building_id < 0:
		return
	var catalog := source_catalog.duplicate(true)
	var offsets: PackedInt32Array = catalog.building_construction_offsets
	var quantities: PackedInt64Array = catalog.building_construction_quantities
	var candidate_offsets: PackedInt32Array = catalog.building_construction_candidate_offsets
	var candidate_goods: PackedInt32Array = catalog.building_construction_candidate_good_ids
	var efficiencies: PackedInt32Array = catalog.building_construction_candidate_efficiency_q16
	var bill := 0
	var stone_groups := 0
	for group in range(offsets[building_id], offsets[building_id + 1]):
		quantities[group] = 20
		for candidate in range(candidate_offsets[group], candidate_offsets[group + 1]):
			if candidate_goods[candidate] != stone_id:
				continue
			if group == offsets[building_id]:
				efficiencies[candidate] = 32768
			var efficiency := int(efficiencies[candidate])
			bill += (int(quantities[group]) * 65536 + efficiency - 1) / efficiency
			stone_groups += 1
	catalog.building_construction_quantities = quantities
	catalog.building_construction_candidate_efficiency_q16 = efficiencies
	_expect("grouped-material fixture has two groups that both admit raw_stone",
		offsets[building_id + 1] - offsets[building_id] == 2 and stone_groups == 2)
	_test_two_sites_one_lot(catalog, profile, building_id, stone_id, bill)
	var funded := _fixture(catalog, profile, 1000000000000,
		{"raw_stone": bill})
	_expect("grouped-material funded fixture bootstraps", funded != null)
	if funded == null:
		return
	_run_day(funded, 0)
	var country: Dictionary = funded.get_country_cell_summary(0)
	var quote: Dictionary = funded.get_treasury_construction_quotes(
		int(country.country_handle), 0, PackedInt32Array([building_id]))
	var material_offsets: PackedInt32Array = quote.get(
		"material_offsets", PackedInt32Array())
	var material_goods: PackedInt32Array = quote.get(
		"material_good_ids", PackedInt32Array())
	var material_required: PackedInt64Array = quote.get(
		"material_required", PackedInt64Array())
	_expect("each group picks raw_stone and the quote sums both groups' bills",
		bool(quote.get("ok", false)) and
		(quote.get("eligible", PackedByteArray()) as PackedByteArray) ==
			PackedByteArray([1]) and
		material_offsets == PackedInt32Array([0, 1]) and
		material_goods == PackedInt32Array([stone_id]) and
		material_required == PackedInt64Array([bill]))
	var before := _market_good_stock(funded, "raw_stone")
	_expect("grouped-material command queues", bool(_submit(funded,
		int(country.country_handle), building_id, 703).get("ok", false)))
	var funded_report := _run_day(funded, 1)
	var funded_receipts: Array = funded.get_construction_command_receipts(
		0, 8).get("receipts", [])
	var funded_receipt: Dictionary = funded_receipts[0] \
		if not funded_receipts.is_empty() else {}
	_expect("half-efficiency group costs double and the build deducts exactly the bill",
		bool(funded_receipt.get("ok", false)) and before == bill and
		_market_good_stock(funded, "raw_stone") == 0 and
		int(funded_receipt.get("market_goods_used", -1)) == bill)
	_expect("grouped-material success preserves economy conservation",
		int(funded_report.get("population_error", 1)) == 0 and
		int(funded_report.get("money_error", 1)) == 0 and
		int(funded_report.get("goods_error", 1)) == 0)

	var blocked := _fixture(catalog, profile, 1000000000000,
		{"raw_stone": bill - 1})
	_expect("grouped-material blocked fixture bootstraps", blocked != null)
	if blocked == null:
		return
	_run_day(blocked, 0)
	var blocked_country: Dictionary = blocked.get_country_cell_summary(0)
	var blocked_cash_before := int(blocked.get_country_treasury_snapshot(
		int(blocked_country.country_handle)).get("cash", -1))
	var blocked_stock_before := _market_good_stock(blocked, "raw_stone")
	_expect("insufficient second group command queues for boundary revalidation",
		bool(_submit(blocked, int(blocked_country.country_handle), building_id,
			704).get("ok", false)))
	var blocked_report := _run_day(blocked, 1)
	var blocked_receipts: Array = blocked.get_construction_command_receipts(
		0, 8).get("receipts", [])
	var blocked_receipt: Dictionary = blocked_receipts[0] \
		if not blocked_receipts.is_empty() else {}
	var blocked_buildings: Dictionary = blocked.get_building_cell_snapshot(0)
	_expect("a rejected order has no accepted units", blocked_receipt.get("ordered_units", -1) == 1
		and blocked_receipt.get("accepted_units", -1) == 0)
	_expect("one missing material group rejects atomically without stock or cash mutation",
		not bool(blocked_receipt.get("ok", true)) and
		String(blocked_receipt.get("code", "")) ==
			"construction_materials_insufficient" and
		_market_good_stock(blocked, "raw_stone") == blocked_stock_before and
		int(blocked.get_country_treasury_snapshot(
			int(blocked_country.country_handle)).get("cash", -2)) ==
			blocked_cash_before and
		_sum_i64(blocked_buildings.get("construction_counts",
			PackedInt64Array())) == 0)
	_expect("grouped-material failure preserves economy conservation",
		int(blocked_report.get("population_error", 1)) == 0 and
		int(blocked_report.get("money_error", 1)) == 0 and
		int(blocked_report.get("goods_error", 1)) == 0)


func _test_two_sites_one_lot(catalog: Dictionary, base: Dictionary, kiln: int, stone: int, bill: int) -> void:
	# Both unconnected sites can quote the same lot. Only the first command may consume it.
	var ext := _new_ext(catalog, PackedStringArray(), 2)
	var profile := base.duplicate(true)
	profile.market_scope = WorldDifficulty.MarketScope.NATIONAL
	var tech := PackedInt32Array(range(catalog.technology_ids.size()))
	var configured: Dictionary = ext.configure_country(catalog, {"country_runtime_mode": "ACTIVE"}, 2, 714)
	var country: Dictionary = ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.player"]), "country_names": PackedStringArray(["Player"]),
		"country_cash": PackedInt64Array([1000000000000]), "regime_ids": PackedStringArray(["subsidized_construction,mandatory_registration,investment_ban"]),
		"capital_cells": PackedInt32Array([0]), "territory_offsets": PackedInt32Array([0, 2]),
		"territory_cells": PackedInt32Array([0, 1]), "technology_offsets": PackedInt32Array([0, tech.size()]),
		"technology_indices": tech}, PackedByteArray([0, 0]))
	var rules: Dictionary = ext.configure_economy(catalog, profile, 2, 714)
	var stock := PackedInt64Array()
	stock.resize(2 * catalog.good_ids.size())
	stock[stone] = bill
	var merchant: int = catalog.signature_keys.find("merchant|default")
	var boot: Dictionary = ext.bootstrap_economy({"cell_indices": PackedInt32Array([0, 1]),
		"signature_ids": PackedInt32Array([merchant, merchant]), "population": PackedInt64Array([10, 10]),
		"funds": PackedInt64Array([100000000, 100000000])}, {"stock": stock})
	_expect("two construction sites bootstrap", configured.ok and country.ok and rules.ok and boot.ok)
	if not boot.ok: return
	_run_day(ext, 0)
	var handle: int = ext.get_country_cell_summary(0).country_handle
	for site in [0, 1]:
		var quote: Dictionary = ext.get_treasury_construction_quotes(handle, site, PackedInt32Array([kiln]))
		_expect("site %d quotes the same shared lot" % site, quote.get("eligible") == PackedByteArray([1])
			and quote.get("material_required") == PackedInt64Array([bill]))
	for site in [1, 0]:
		_expect("submit construction at %d" % site, ext.queue_treasury_sponsored_build(handle, site, kiln, 5, 806 + site).get("ok", false))
	var report := _run_day(ext, 1)
	var receipts: Array = ext.get_construction_command_receipts(0, 8).get("receipts", [])
	var spent := 0
	var rejected := 0
	for row in receipts:
		if row.get("ok", false): spent += int(row.market_goods_used)
		elif row.get("code") == "construction_materials_insufficient": rejected += 1
	_expect("one lot settles exactly once %s" % [receipts], receipts.size() == 2 and spent == bill and rejected == 1
		and ext.get_market_cell_snapshot(0).stock[stone] == 0 and ext.get_market_cell_snapshot(1).stock[stone] == 0)
	_expect("lower sequence wins across sites", _type_total(ext.get_building_cell_snapshot(0), kiln) == 1
		and _type_total(ext.get_building_cell_snapshot(1), kiln) == 0)
	_expect("shared construction conserves all ledgers", report.done and not report.fatal
		and report.population_error == 0 and report.money_error == 0 and report.goods_error == 0)


func _test_early_military_material_substitutes(catalog: Dictionary,
		profile: Dictionary) -> void:
	var type_ids: PackedStringArray = catalog.building_type_ids
	for spec in [["warrior_lodge", 30000, ["tech.deadwood_collection",
				"tech.military.war_bands"], "logs"],
			["legion_fort", 140000, ["tech.stone_knapping", "tech.military.legion_logistics"], "raw_stone"],
			["stone_walls", 180000, ["tech.stone_knapping", "tech.masonry"], "raw_stone"]]:
		var material: String = spec[3]
		var material_id := (catalog.good_ids as PackedStringArray).find(material)
		var building_id := type_ids.find(spec[0])
		var bill: int = spec[1]
		var ext := _fixture(catalog, profile, 1000000000000, {material: 0},
			PackedStringArray(spec[2]), material, bill)
		_expect("%s single-material fixture bootstraps" % spec[0],
			ext != null and building_id >= 0 and material_id >= 0)
		if ext == null or building_id < 0 or material_id < 0:
			continue
		_run_day(ext, 0)
		var handle := int(ext.get_country_cell_summary(0).country_handle)
		var quote: Dictionary = ext.get_treasury_construction_quotes(
			handle, 0, PackedInt32Array([building_id]))
		if quote.get("eligible") != PackedByteArray([1]):
			print("  ", spec[0], " quote reasons=", quote.get("reason_codes"))
		_expect("%s can quote both material groups using a single substitute" % spec[0],
			quote.get("eligible") == PackedByteArray([1])
			and quote.get("material_good_ids") == PackedInt32Array([material_id])
			and quote.get("material_required") == PackedInt64Array([bill]))
		_expect("%s construction queues" % spec[0],
			bool(_submit(ext, handle, building_id, 705).get("ok", false)))
		var report := _run_day(ext, 1)
		var receipts: Array = ext.get_construction_command_receipts(0, 8).get(
			"receipts", [])
		var receipt: Dictionary = receipts[0] if not receipts.is_empty() else {}
		if not bool(receipt.get("ok", false)):
			print("  ", spec[0], " receipt=", receipt)
		_expect("%s starts and consumes the quoted substitute exactly" % spec[0],
			bool(receipt.get("ok", false))
			and int(receipt.get("treasury_goods_used", -1)) == bill
			and int(receipt.get("market_goods_used", -1)) == 0
			and _type_total(ext.get_building_cell_snapshot(0), building_id) == 1)
		_expect("%s construction preserves economy conservation" % spec[0],
			int(report.get("population_error", 1)) == 0
			and int(report.get("money_error", 1)) == 0
			and int(report.get("goods_error", 1)) == 0)


func _fixture(catalog: Dictionary, profile: Dictionary, country_cash: int,
		market_stock_by_good: Dictionary = {},
		technologies: PackedStringArray = PackedStringArray(),
		treasury_good: String = "", treasury_quantity: int = 0, regime: String = "subsidized_construction,mandatory_registration,investment_ban",
		zero_resources: PackedStringArray = PackedStringArray()) -> Object:
	var ext := _new_ext(catalog, zero_resources)
	var good_ids: PackedStringArray = catalog.good_ids
	var technology_ids: PackedStringArray = catalog.technology_ids
	var technology_indices := PackedInt32Array()
	for technology_id in range(technology_ids.size()):
		if technologies.is_empty() or technologies.has(technology_ids[technology_id]):
			technology_indices.append(technology_id)
	var configured: Dictionary = ext.configure_country(catalog, {
		"country_runtime_mode": "ACTIVE",
	}, 1, 914)
	if not bool(configured.get("ok", false)):
		return null
	var treasury_goods := PackedInt32Array()
	var treasury_quantities := PackedInt64Array()
	if not treasury_good.is_empty():
		treasury_goods.append(good_ids.find(treasury_good))
		treasury_quantities.append(treasury_quantity)
	var country_boot: Dictionary = ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.player"]),
		"country_names": PackedStringArray(["Player"]),
		"regime_ids": PackedStringArray([regime]),
		"country_cash": PackedInt64Array([country_cash]),
		"territory_offsets": PackedInt32Array([0, 1]),
		"territory_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, technology_indices.size()]),
		"technology_indices": technology_indices,
		"treasury_offsets": PackedInt32Array([0, treasury_goods.size()]),
		"treasury_good_indices": treasury_goods,
		"treasury_quantities": treasury_quantities,
	}, PackedByteArray([0]))
	if not bool(country_boot.get("ok", false)):
		return null
	if not bool(ext.configure_economy(catalog, profile, 1, 914).get("ok", false)):
		return null
	var merchant_signature := (catalog.signature_keys as PackedStringArray).find(
		"merchant|default")
	var stock := PackedInt64Array()
	stock.resize(good_ids.size())
	stock.fill(1000000000 if market_stock_by_good.is_empty() else 0)
	for good_id in market_stock_by_good:
		var good_index := good_ids.find(String(good_id))
		if good_index >= 0:
			stock[good_index] = int(market_stock_by_good[good_id])
	var economy_boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]),
		"signature_ids": PackedInt32Array([merchant_signature]),
		"population": PackedInt64Array([10]),
		"funds": PackedInt64Array([100000000]),
	}, {"stock": stock})
	return ext if bool(economy_boot.get("ok", false)) else null


func _eligible_candidate(ext: Object, catalog: Dictionary, country_handle: int) -> int:
	var type_ids := PackedInt32Array()
	for type_id in range((catalog.building_type_ids as PackedStringArray).size()):
		type_ids.append(type_id)
	var quote: Dictionary = ext.get_treasury_construction_quotes(
		country_handle, 0, type_ids)
	var eligible: PackedByteArray = quote.get("eligible", PackedByteArray())
	var cash: PackedInt64Array = quote.get("cash_required", PackedInt64Array())
	for row in range(eligible.size()):
		if eligible[row] != 0 and cash[row] > 0:
			return int(type_ids[row])
	return -1


func _cash_blocked_candidate(ext: Object, catalog: Dictionary,
		country_handle: int) -> int:
	var type_ids := PackedInt32Array()
	for type_id in range((catalog.building_type_ids as PackedStringArray).size()):
		type_ids.append(type_id)
	var quote: Dictionary = ext.get_treasury_construction_quotes(
		country_handle, 0, type_ids)
	var reasons: PackedStringArray = quote.get("reason_codes", PackedStringArray())
	for row in range(reasons.size()):
		if reasons[row] == "construction_treasury_cash_insufficient":
			return int(type_ids[row])
	return -1


## Production ingress: the legacy batch (`submit_economy_commands`) is
## fail-closed while StageOps owns production, so a formal build request must
## ride the dedicated boundary that queues it on the next epoch.
func _submit(ext: Object, country_handle: int, type_id: int,
		sequence: int) -> Dictionary:
	return ext.queue_treasury_sponsored_build(
		country_handle, 0, type_id, 5, sequence)


func _run_day(ext: Object, day: int) -> Dictionary:
	var report := {}
	var simulation_day := day * 5
	for slice in range(256):
		report = ext.run_economy_slice({
			"day_index": simulation_day,
			"tick_index": simulation_day * 1000 + slice,
		})
		if bool(report.get("done", false)):
			return report
	return report


func _new_ext(catalog: Dictionary, zero_resources: PackedStringArray = PackedStringArray(), cells := 1) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(cells)
	var scalar := PackedFloat32Array()
	scalar.resize(cells)
	scalar.fill(0.5)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var slot_id: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(slot_id, 0, scalar)
	var zero := PackedByteArray()
	zero.resize(cells)
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation",
			&"cell_is_water", &"cell_has_river", &"cell_weather_type", &"cell_cover"]:
		var slot_id: int = ext.register_component(slot_name, 2, 1, false)
		ext.write_u8_range(slot_id, 0, zero)
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var extra_slots: PackedStringArray = catalog.building_resource_extra_slots
	var resource_ids: PackedStringArray = catalog.building_resource_ids
	for resource_id in range(resource_ids.size()):
		var reserve_slot: int = ext.register_component(
			StringName(reserve_slots[resource_id]), 0, 1, false)
		var extra_slot: int = ext.register_component(
			StringName(extra_slots[resource_id]), 0, 1, false)
		var amount := 0.0 if zero_resources.has(resource_ids[resource_id]) else 1000000000.0
		scalar.fill(amount)
		ext.write_f32_range(reserve_slot, 0, scalar)
		scalar.fill(0.0)
		ext.write_f32_range(extra_slot, 0, scalar)
	return ext


func _sum_i64(values: PackedInt64Array) -> int:
	var total := 0
	for value in values:
		total += int(value)
	return total


## Pending construction and committed groups are both indexed by building type,
## so one quoted type can be counted without touching any other starter group.
func _type_total(snapshot: Dictionary, type_id: int) -> int:
	if type_id < 0:
		return 0
	var total := 0
	var pending_types: PackedInt32Array = snapshot.get(
		"construction_type_ids", PackedInt32Array())
	var pending: PackedInt64Array = snapshot.get(
		"construction_counts", PackedInt64Array())
	for row in range(pending_types.size()):
		if pending_types[row] == type_id:
			total += pending[row]
	var built: PackedInt64Array = snapshot.get(
		"building_counts_by_type", PackedInt64Array())
	if type_id < built.size():
		total += int(built[type_id])
	return total


func _market_good_stock(ext: Object, good_id: String) -> int:
	var snapshot: Dictionary = ext.get_market_cell_snapshot(0)
	var ids: PackedStringArray = snapshot.get("good_ids", PackedStringArray())
	var row := ids.find(good_id)
	var stock: PackedInt64Array = snapshot.get("stock", PackedInt64Array())
	return int(stock[row]) if row >= 0 and row < stock.size() else -1


func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1
