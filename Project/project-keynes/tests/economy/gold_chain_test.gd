extends "res://tests/economy/economy_trade_runtime_test.gd"

func _run() -> void:
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(catalog.get("ok", false)))
	if failures: return
	_scenario(catalog.duplicate(true), 0, "goldsmith_workshop")
	_scenario(catalog.duplicate(true), 1, "goldsmith_workshop")
	_scenario(catalog.duplicate(true), 0, "jewelry_plant")
	_scenario(catalog.duplicate(true), 0, "")
	var gold := (catalog.good_ids as PackedStringArray).find("gold")
	catalog.good_merchant_buy_factor_q16[gold] = 0
	_scenario(catalog, 0, "goldsmith_workshop", true)

func _scenario(catalog: Dictionary, dest: int, buyer: String, blocked := false) -> void:
	print("gold chain buyer=%s destination=%d blocked=%s" % [buyer, dest, blocked])
	var cells := dest + 1
	var ext := _new_ext(catalog, cells)
	var ore := (catalog.building_resource_ids as PackedStringArray).find("gold_ore")
	var slot := int(ext.component_id(StringName(catalog.building_resource_reserve_slots[ore])))
	ext.write_f32_range(slot, 0, PackedFloat32Array([1000000.0]))
	catalog.erase("ok")
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.market_scope = WorldDifficulty.MarketScope.ADMIN_DISTRICT
	profile.trade_runtime_mode = "ACTIVE"
	profile.market_runtime_mode = "ACTIVE"
	_expect("gold chain configures", CountryTestHelper.configure_all_technologies(ext, catalog, cells, 2200)
		and bool(ext.configure_economy(catalog, profile, cells, 2200).get("ok", false)))
	_expect("trade topology", _capture_line_topology(ext, cells))
	var types: PackedStringArray = catalog.building_type_ids
	var goods: PackedStringArray = catalog.good_ids
	var sig: PackedStringArray = catalog.signature_keys
	var mine := types.find("placer_gold_working")
	var workshop := types.find(buyer)
	if mine < 0 or (not buyer.is_empty() and workshop < 0):
		_expect("gold chain building types exist", false)
		return
	var merchant := sig.find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize(goods.size() * cells)
	for good in ["tools", "industrial_machinery"]:
		stock[goods.size() * dest + goods.find(good)] = 100000
	var plant := buyer == "jewelry_plant"
	var owner := sig.find("industrialist|default" if plant else "artisan|default")
	var market := {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([mine]),
		"building_owner_signature_ids": PackedInt32Array([merchant]),
		"building_counts": PackedInt64Array([8]),
	}
	if workshop >= 0:
		market.building_cells.append(dest)
		market.building_type_ids.append(workshop)
		market.building_owner_signature_ids.append(owner)
		market.building_counts.append(1)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, dest, 0, dest, dest, dest, dest]),
		"signature_ids": PackedInt32Array([merchant, owner, sig.find("miner|default"),
			sig.find("industrial_worker|default" if plant else "apprentice|default"), merchant,
			sig.find("engineer|default"), sig.find("manager|default")]),
		"population": PackedInt64Array([16, 4, 16, 40 if plant else 12, 8, 4, 3]),
		"funds": PackedInt64Array([100000000, 100000000, 10000000, 10000000, 100000000,
			10000000, 10000000]),
	}, market)
	_expect("gold chain bootstraps", bool(boot.get("ok", false)))
	if not boot.get("ok", false): return
	var split := false
	var mined := false
	var purchased := false
	var gold := goods.find("gold")
	var face := int(catalog.good_monetary_issue_values[gold])
	var cold: Object
	var first_output := -1
	for day in range(20):
		var report := _advance_day(ext, day, true)
		if cold != null:
			var replay := _advance_day(cold, day, true)
			if (not replay.get("done", false) or replay.get("fatal", false) or
					cold.get_economy_state_hash() != ext.get_economy_state_hash()):
				_expect("gold chain cold replay on day %d" % day, false)
				return
		var buildings: Dictionary = ext.get_building_cell_snapshot(0)
		var group := (buildings.group_type_ids as PackedInt32Array).find(mine)
		var minted := int(report.get("gold_accepted", -1))
		var issued := int(report.get("gold_money_issued", -1))
		if (report.get("fatal", false) or not report.get("done", false) or group < 0 or
			int(report.get("goods_error", 1)) != 0 or int(report.get("money_error", 1)) != 0 or
			issued != minted * face / 1000 or int(report.get("bullion_stock_consumed", -1)) != minted):
			_expect("gold chain conserves goods and money on day %d" % day, false)
			return
		var sold := int(buildings.last_output[group]) - minted
		var shop: Dictionary = ext.get_building_cell_snapshot(dest)
		var workshop_group := (shop.group_type_ids as PackedInt32Array).find(workshop)
		var receipt := int(buildings.last_market_receipt[group])
		mined = mined or minted > 0
		purchased = purchased or sold > 0
		if (sold < 0 or receipt < sold * face / 1000 or (sold == 0 and receipt != 0)
				or int(buildings.last_bullion_mint_receipt[group]) != issued
				or int(buildings.last_producer_support_receipt[group]) != issued):
			_expect("gold receipts match physical disposition on day %d" % day, false)
			return
		var output := int(shop.last_output[workshop_group]) if workshop_group >= 0 else 0
		if blocked or buyer.is_empty():
			var snapshot: Dictionary = ext.get_market_cell_snapshot(0)
			if int(snapshot.price[gold]) != face or int(snapshot.stock[gold]) != 0:
				_expect("inactive bullion has no inventory or premium on day %d" % day, false)
				return
		if dest == 1 and cold == null and sold > 0:
			var country := _save_country(ext)
			var saved := _save_economy(ext)
			cold = _new_ext(catalog, cells)
			cold.write_f32_range(slot, 0, PackedFloat32Array([ext.read_f32(slot, 0)]))
			_expect("restore after first export purchase", saved.get("ok", false)
				and CountryTestHelper.configure_all_technologies(cold, catalog, cells, 2200)
				and country.get("ok", false) and _restore_country(cold, country.chunks)
				and cold.configure_economy(catalog, profile, cells, 2200).get("ok", false)
				and _restore_economy(cold, saved.chunks).get("ok", false)
				and _capture_line_topology(cold, cells)
				and cold.get_economy_state_hash() == ext.get_economy_state_hash())
			if failures: return
		if output > 0 and first_output < 0:
			first_output = day
			print("first jewelry output day_index=%d quantity=%d" % [day, output])
		split = split or (sold > 0 and minted > 0)
	if blocked or buyer.is_empty():
		_expect("no demand or no bid leaves all gold for minting", mined and not purchased and first_output < 0)
		return
	if dest == 1:
		_expect("cold replay matches each day through the final settlement", cold != null)
	_expect("merchants purchase physical gold", purchased)
	if not plant:
		_expect("gold chain splits market sales and minting at or above face value", split)
	_expect("workshop produces jewelry from zero starting gold", first_output >= 0)
