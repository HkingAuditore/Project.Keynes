extends "res://tests/runtime/fiscal_return_intent_test.gd"

# Exercise the real Country peer, not just a Military receipt fabricated by a test.
# The worlds occupy the same thread and use the same sequence numbers on purpose.
func _init() -> void:
	_run()
	print("military purchase isolation: %d failures" % failures)
	quit(0 if failures == 0 else 1)


func _run() -> void:
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_runtime_mode = "ACTIVE"
	profile.trade_runtime_mode = "OFF"
	profile.economy_cadence_force_market_days = 1
	profile.economy_cadence_force_plan_days = 5
	profile.economy_cadence_force_investment_days = 10
	var good := (compiled.good_ids as PackedStringArray).find("bows")
	var worlds := []
	for i in range(2):
		var ext := _new_runtime(compiled, catalog, profile, 104173, false)
		worlds.append(ext)
		var payer := int(ext.get_country_cell_summary(0).country_handle)
		_expect("disable other state buyer", _disable_research(ext, payer))
		var pop: Dictionary = ext.get_population_cell_snapshot(0)
		_expect("existing households fund treasury", _transfer_from_cohort(ext, pop.handles[0], 500000, 0, 1))
		_expect("fixture supplies the market", _queue(ext, 4, 0, 2, 0, good, 4000, 0))
		_finish_day(ext, 0)
		var cash := int(ext.get_country_treasury_snapshot(payer).cash)
		_expect("physical opening stock", ext.get_market_cell_snapshot(0).stock[good] == 4000)
		_expect("internal receipts cannot be submitted", not _queue(ext, 41, 1, 30, payer, good, 1, 1))
		var paid := 0
		var count := 0
		var cursor := 1
		for day in range(1, 6):
			if day == 5:
				var country_state := _save_country(ext)
				var economy_state := _save(ext)
				_expect("save after ACK", country_state.ok and economy_state.ok)
				var cold := _new_ext(compiled)
				_expect("fresh country for ACK history", CountryTestHelper.configure_all_technologies(cold, catalog, CELL_COUNT, 104173))
				_expect("restore treasury", _restore_country(cold, country_state.chunks))
				_expect("fresh economy for ACK history", cold.configure_economy(catalog, profile, CELL_COUNT, 104173).ok)
				_expect("restore settled identity", _restore(cold, economy_state.chunks).get("ok", false))
				ext = cold
				# Transaction diagnostics restart with a new Country session.
				cursor = int(ext.get_country_report().economy_asset_transactions.next_transaction_id)
			if day == 3:
				_expect("acknowledge first receipt", _queue(ext, 39, day, 32, 0, 0, 31, 0))
			else:
				_expect("submit same order", _queue(ext, 37, day, 31, payer, good, 1000, 50000))
			_finish_day(ext, day)
			var left := int(ext.get_market_cell_snapshot(0).stock[good])
			var debit := cash - int(ext.get_country_treasury_snapshot(payer).cash)
			print("PURCHASE world=", i, " day=", day, " stock=", left, " debit=", debit)
			_expect("one physical delivery per world before and after ACK", left == 3000)
			var transactions: Dictionary = ext.get_country_report().economy_asset_transactions
			for id in range(cursor, int(transactions.next_transaction_id)):
				var receipt: Dictionary = ext.get_country_economy_asset_transaction(id)
				if receipt.get("operation") != 9 or receipt.country_handle != payer: continue
				_expect("balanced final debit", receipt.status_name == "completed" and receipt.conservation_ok
					and receipt.country_cash_before - receipt.country_cash_after == receipt.committed_cash)
				paid += receipt.committed_cash
				count += 1
			cursor = int(transactions.next_transaction_id)
			_expect("one real transaction equals treasury movement", count == 1 and paid > 0 and debit == paid)


func _queue(ext: Object, opcode: int, day: int, sequence: int, payer: int, good: int, qty: int, cash: int) -> bool:
	return bool(ext.submit_economy_commands({
		"opcodes": PackedInt32Array([opcode]), "effective_days": PackedInt64Array([day]),
		"sequences": PackedInt64Array([sequence]), "target_handles": PackedInt64Array([payer]),
		"i32_0": PackedInt32Array([0]), "i32_1": PackedInt32Array([good]),
		"i64_0": PackedInt64Array([qty]), "i64_1": PackedInt64Array([cash]),
	}).get("ok", false))
