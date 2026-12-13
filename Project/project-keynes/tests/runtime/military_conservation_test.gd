# M4-A05 evidence: economy_runtime.cpp COMMAND_MILITARY_PURCHASE records the
# explicit stock delta as a scalar. An equal debit from the wrong market lane
# could balance goods_error. Exercise D+1 with unequal fills, a zero terminal,
# and duplicate identities before and after ACK across an actual PKEC reload.
# arrival02: D1 charged exactly [6724, 7315] but closing stock already differed;
# D3 charged 1542 instead of 6960. The empty-building stage loop runs HOUSEHOLD_MARKET
# after LEDGER_APPLY. merchant_household.tres:29 lists raw_stone, bricks AND lumber.
# A closing balance for those goods is not a military-only debit. Keep households
# active; isolate three catalog goods absent from household consumption plans.
extends "res://tests/runtime/fiscal_return_intent_test.gd"

const ADD_STOCK := 4
const PURCHASE := 37
const ACK := 39
const SPEND := 9
const SEED_ID := 104172


func _init() -> void:
	_run()
	print("=== military conservation: %d failures ===" % failures)
	quit(0 if failures == 0 else 1)


func _command(ext: Object, op: int, day: int, seq: int, handle: int, cell: int,
		good: int, amount: int, ceiling: int) -> void:
	var result: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([op]), "effective_days": PackedInt64Array([day]),
		"sequences": PackedInt64Array([seq]), "target_handles": PackedInt64Array([handle]),
		"i32_0": PackedInt32Array([cell]), "i32_1": PackedInt32Array([good]),
		"i64_0": PackedInt64Array([amount]), "i64_1": PackedInt64Array([ceiling])})
	_expect("D%d admit %d/%d" % [day, op, seq], result.get("ok", false) and result.get("accepted") == 1)


func _cursor(ext: Object) -> int:
	return int(ext.get_country_report().economy_asset_transactions.next_transaction_id)


func _check_spend(ext: Object, first: int, expected: Array) -> void:
	var actual := []
	for id in range(first, _cursor(ext)):
		var tx: Dictionary = ext.get_country_economy_asset_transaction(id)
		_expect("transaction %d readable" % id, tx.get("ok", false))
		if tx.get("operation") != SPEND: continue
		_expect("cash committed once, no treasury goods %d" % id,
			tx.status_name == "completed" and tx.conservation_ok and tx.committed_goods_total == 0
			and tx.country_cash_before - tx.country_cash_after == tx.committed_cash)
		actual.append(tx.committed_cash)
	_expect("exact spend %s vs %s" % [actual, expected], actual == expected)


func _run() -> void:
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog", compiled.get("ok", false))
	if not compiled.get("ok", false): return
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_runtime_mode = "ACTIVE"
	profile.trade_runtime_mode = "OFF"
	profile.economy_cadence_force_market_days = 1
	profile.economy_cadence_force_plan_days = 10
	profile.economy_cadence_force_investment_days = 10
	var ext: Object = _new_runtime(compiled, catalog, profile, SEED_ID, true)
	var owner := int(ext.get_country_cell_summary(0).country_handle)
	_expect("disable research", _disable_research(ext, owner))
	_expect("fund from existing merchant", _transfer_from_cohort(ext,
		ext.get_population_cell_snapshot(0).handles[0], 500000, 0, 910001))
	_finish_day(ext, 0)
	var ids: PackedStringArray = compiled.good_ids
	var a := ids.find("bows")
	var b := ids.find("stone_spears")
	var guard := ids.find("raw_hide")
	_expect("three distinct non-household SKUs", mini(a, mini(b, guard)) >= 0 and a != b and a != guard and b != guard)
	if mini(a, mini(b, guard)) < 0: return
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	var m := int(market.market_id)
	_expect("no existing fixture stock", market.stock[a] == 0 and market.stock[b] == 0 and market.stock[guard] == 0)
	# ADD_STOCK addresses a market ID; PURCHASE resolves a cell. Seed only the
	# fixture's opening balances, not a second supply source during settlement.
	_command(ext, ADD_STOCK, 1, 100, 0, m, a, 2000, 0)
	_command(ext, ADD_STOCK, 1, 101, 0, m, b, 317, 0)
	_command(ext, ADD_STOCK, 1, 102, 0, m, guard, 777, 0)
	var first := _cursor(ext)
	_command(ext, PURCHASE, 1, 201, owner, 0, a, 641, 100000)
	_command(ext, PURCHASE, 1, 201, owner, 0, a, 641, 100000)
	_command(ext, PURCHASE, 1, 202, owner, 0, b, 1000, 100000)
	_command(ext, PURCHASE, 1, 203, owner, 0, guard, 777, 0)
	_finish_day(ext, 1)
	_check_spend(ext, first, [ceili(641.0 * market.price[a] / 1000.0), ceili(317.0 * market.price[b] / 1000.0)])
	var stock: PackedInt64Array = ext.get_market_cell_snapshot(0).stock
	_expect("full 641, partial 317, zero and duplicate leave other lanes intact: %s" % [[stock[a], stock[b], stock[guard]]],
		stock[a] == 1359 and stock[b] == 0 and stock[guard] == 777)
	first = _cursor(ext)
	for seq in [201, 202, 203]:
		_command(ext, ACK, 2, 1000 + seq, 0, 0, 0, seq, 0)
	_finish_day(ext, 2)
	_check_spend(ext, first, [])
	var country := _save_country(ext)
	var economy := _save(ext)
	_expect("ACK checkpoint", country.ok and economy.ok)
	if not country.ok or not economy.ok: return
	var cold: Object = _new_ext(compiled)
	_expect("configure cold country", CountryTestHelper.configure_all_technologies(cold, catalog, CELL_COUNT, SEED_ID))
	_expect("restore country", _restore_country(cold, country.chunks))
	_expect("configure cold economy", cold.configure_economy(catalog, profile, CELL_COUNT, SEED_ID).get("ok", false))
	var loaded := _restore(cold, economy.chunks)
	_expect("restore ACK markers", loaded.get("ok", false))
	if not loaded.get("ok", false): return
	_expect("cold logical state", cold.get_economy_state_hash() == ext.get_economy_state_hash())
	first = _cursor(cold)
	_command(cold, PURCHASE, 3, 201, owner, 0, a, 641, 100000)
	_command(cold, PURCHASE, 3, 203, owner, 0, guard, 777, 100000)
	# A distinct ID still buys the same SKU: rejecting all orders cannot pass.
	_command(cold, PURCHASE, 3, 204, owner, 0, a, 641, 100000)
	market = cold.get_market_cell_snapshot(0)
	_expect("D3 opening after ACK and restore: %s" % [[market.stock[a], market.stock[b], market.stock[guard]]],
		market.stock[a] == 1359 and market.stock[b] == 0 and market.stock[guard] == 777)
	_finish_day(cold, 3)
	_check_spend(cold, first, [ceili(641.0 * market.price[a] / 1000.0)])
	stock = cold.get_market_cell_snapshot(0).stock
	_expect("only fresh identity debits stock after load: %s" % [[stock[a], stock[b], stock[guard]]],
		stock[a] == 718 and stock[b] == 0 and stock[guard] == 777)
