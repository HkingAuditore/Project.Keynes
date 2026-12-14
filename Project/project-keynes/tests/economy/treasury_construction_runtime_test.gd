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
		_test_market_funded_build(catalog, profile)
		_test_cash_failure_is_atomic(catalog, profile)
		if not OS.get_cmdline_user_args().has("--regime-only"):
			_test_gm_treasury_mint(catalog, profile)
			_test_grouped_material_planner(catalog, profile)
			_test_early_military_material_substitutes(catalog, profile)
	print("=== treasury construction runtime: %d failures ===" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_private_investment_by_regime(catalog: Dictionary, profile: Dictionary) -> void:
	for regime in ["early_clan", "local_council", "classical_liberalism"]:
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
		if regime == "early_clan":
			_expect("early clan skips all private investment reviews and starts", reviews == 0 and starts == 0)
			_test_investment_switch(ext)
		else:
			_expect("%s permits private investment" % regime, reviews > 0 and starts > 0)


func _test_investment_switch(ext: Object) -> void:
	var handle := int(ext.get_country_cell_summary(0).country_handle)
	var period := 12
	for regime in ["local_council", "early_clan"]:
		var day := period * 5
		var batch := preload("res://scripts/country/country_command_batch.gd").pack([{
			"opcode": CountryFacade.Opcode.SET_POLITICAL_REGIME, "target_handle": handle,
			"stable_id": regime, "effective_day": day, "sequence": day,
		}], false, CountryFacade.TAX_MODE_PERCENT_BP)
		_expect("switch to %s commits" % regime, ext.submit_country_commands(batch).get("ok", false)
			and ext.run_country_slice({"day_index": day}).get("ok", false)
			and ext.get_country_political_regime_snapshot(handle).regime_key == regime)
		var reviews := 0
		for step in range(12):
			var report := _run_day(ext, period)
			reviews += int(report.investment_review_cells)
			period += 1
		_expect("investment follows committed regime %s" % regime,
			reviews == 0 if regime == "early_clan" else reviews > 0)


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
		treasury_good: String = "", treasury_quantity: int = 0, regime: String = "early_clan") -> Object:
	var ext := _new_ext(catalog)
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


func _new_ext(catalog: Dictionary) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	var scalar := PackedFloat32Array([0.5])
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var slot_id: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(slot_id, 0, scalar)
	var zero := PackedByteArray([0])
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation",
			&"cell_is_water", &"cell_has_river", &"cell_weather_type", &"cell_cover"]:
		var slot_id: int = ext.register_component(slot_name, 2, 1, false)
		ext.write_u8_range(slot_id, 0, zero)
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var extra_slots: PackedStringArray = catalog.building_resource_extra_slots
	for resource_id in range(
			(catalog.building_resource_ids as PackedStringArray).size()):
		var reserve_slot: int = ext.register_component(
			StringName(reserve_slots[resource_id]), 0, 1, false)
		var extra_slot: int = ext.register_component(
			StringName(extra_slots[resource_id]), 0, 1, false)
		ext.write_f32_range(reserve_slot, 0, PackedFloat32Array([1000000000.0]))
		ext.write_f32_range(extra_slot, 0, PackedFloat32Array([0.0]))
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
