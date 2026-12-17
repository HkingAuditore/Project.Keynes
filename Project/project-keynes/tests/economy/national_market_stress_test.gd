extends "res://tests/economy/economy_shared_market_test.gd"

## Same sovereignty, population, opening inventories and date of every boundary change.
## Output timing is diagnostic only. No simulation decision reads the clock.
func _run() -> void:
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	for scope in [WorldDifficulty.MarketScope.ADMIN_DISTRICT, WorldDifficulty.MarketScope.NATIONAL]:
		_stress(compiled, catalog, scope)


func _stress(compiled: Dictionary, catalog: Dictionary, scope: int) -> void:
	const N := 512
	const SETTLEMENTS := 128
	var days := 50
	var audit_hashes := "--daily-hashes" in OS.get_cmdline_user_args()
	if "--three-years" in OS.get_cmdline_user_args(): days = 1095
	elif "--one-year" in OS.get_cmdline_user_args(): days = 365
	var stage_ms := {"epoch_begin_vector_init_ms": 0.0, "price_ms": 0.0,
		"household_market_worker_ms": 0.0, "household_market_merge_ms": 0.0,
		"daily_trade_plan_ms": 0.0, "merchant_settle_ms": 0.0, "family_commit_form_ms": 0.0}
	var ext := _setup_line_world(compiled, catalog, N, true, 6701, range(N), [0], true, 10000000000, scope, true)
	var country := int(ext.get_country_cell_summary(0).country_handle)
	var goods: PackedStringArray = catalog.good_ids
	var food := goods.find("gathered_plants")
	var stock := PackedInt64Array()
	stock.resize(N * goods.size())
	var cells := PackedInt32Array()
	var merchants := PackedInt32Array()
	var people := PackedInt64Array()
	var funds := PackedInt64Array()
	var merchant := (catalog.signature_keys as PackedStringArray).find("merchant|default")
	for i in SETTLEMENTS:
		var cell := i * 4
		cells.append(cell)
		merchants.append(merchant)
		people.append(100 + i)
		funds.append(1000000000)
		stock[cell * goods.size() + food] = 100000000
	var boot: Dictionary = ext.bootstrap_economy({"cell_indices": cells, "signature_ids": merchants,
		"population": people, "funds": funds}, {"stock": stock})
	_expect("large territory boots", boot.get("ok", false))
	if not boot.get("ok", false): return
	var samples: Array[int] = []
	var district := -1
	var changes := 0
	var total_us := 0
	var orders := 0
	var peak_memory := 0
	var min_markets := N
	var offers_opened := 0
	var peaks := {"market_count": 0, "good_count": 0, "market_matrix_bytes": 0,
		"family_count": 0, "family_branch_count": 0, "family_effect_binding_count": 0,
		"family_offers_pending": 0}
	for day in range(1, days + 1):
		var start := Time.get_ticks_usec()
		if day % 5 == 0:
			var command := {"day": day, "sequence": day, "handle": country, "cell": 256,
				"opcode": CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT}
			if district > 0:
				command.opcode = CountryFacadeScript.Opcode.REMOVE_ADMIN_DISTRICT
				command.aux = district
			var queued: Dictionary = ext.submit_country_commands(_commands([command]))
			_expect("boundary change queues", queued.get("ok", false))
		var committed: Dictionary = ext.run_country_slice({"day_index": day})
		var report := _advance_day(ext, day)
		var elapsed := Time.get_ticks_usec() - start
		for key in stage_ms:
			if not report.has(key):
				_expect("economy reports timing for %s" % key, false)
				return
			stage_ms[key] += float(report[key])
		samples.append(elapsed)
		total_us += elapsed
		if not committed.get("ok", false) or not report.get("done", false) or report.get("fatal", false) \
				or report.get("population_error", -1) or report.get("goods_error", -1) or report.get("money_error", -1):
			_expect("day %d conserved and completed (%s)" % [day, report.get("reason", "")], false)
			return
		if audit_hashes:
			print("MARKET_HASH %d %d %s" % [scope, day, str(ext.get_economy_state_hash())])
		for key in peaks:
			if not report.has(key):
				_expect("economy reports %s" % key, false)
				return
			peaks[key] = maxi(peaks[key], int(report[key]))
		min_markets = mini(min_markets, int(report.market_count))
		offers_opened += int(report.family_offers_opened)
		# Stock, price, demand history and shortage comprise 8+4+8+2 bytes per lane.
		if report.market_matrix_bytes != report.market_count * goods.size() * 22:
			_expect("single goods matrix per market", false)
			return
		orders += int(report.get("trade_orders_dispatched", 0))
		peak_memory = maxi(peak_memory, int(report.get("memory_bytes", 0)))
		if day % 5 == 0:
			var seat: Dictionary = ext.get_market_cell_snapshot(256)
			var nearby: Dictionary = ext.get_market_cell_snapshot(257)
			var next := int(seat.district_id)
			_expect("administrative change applies", (next > 0) != (district > 0))
			_expect("members share only when allowed", (seat.market_id == nearby.market_id) == (next > 0 or scope == 0))
			district = next
			changes += 1
	if scope == 0:
		_expect("one national market throughout", min_markets == 1 and peaks.market_count == 1)
		_expect("no national self-trade", orders == 0)
		_expect("outlying settlement consumes shared food", ext.get_market_cell_snapshot(508).local_consumption[food] > 0)
	else:
		_expect("boundaries change regional market count", 1 < min_markets and min_markets < peaks.market_count)
	_expect("every planned boundary command applied", changes == days / 5)
	samples.sort()
	for key in stage_ms: stage_ms[key] /= float(days)
	print("[market-stress] ", JSON.stringify({"cells": N, "settlements": SETTLEMENTS, "scope": scope,
		"changes": changes, "orders": orders, "days": days, "mean_ms": total_us / float(days * 1000),
		"mean_reported_ms": stage_ms, "peaks": peaks, "min_markets": min_markets,
		"offers_opened": offers_opened,
		"p95_ms": samples[ceili(days * 0.95) - 1] / 1000.0, "max_ms": samples.back() / 1000.0, "peak_bytes": peak_memory}))
