extends "res://tests/economy/economy_trade_runtime_test.gd"

func _run() -> void:
	var compiled := EconomyCatalogScript.compile_native_catalog()
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var fixture := _new_tariff_fixture(compiled, catalog, 33, 99, 0, 0, 4420)
	_expect("two-country fixture ready", fixture.ok)
	if not fixture.ok:
		return
	var ext: Object = fixture.ext
	var expected_days := PackedInt64Array()
	var total := 0
	var idle_days := 0
	for day in range(150):
		_advance_day(ext, day)
		var partners: Dictionary = ext.get_country_trade_snapshot(fixture.exporter_handle, "partners", 0, 64)
		var counts: PackedInt64Array = partners.get("cumulative_order_count", PackedInt64Array())
		var count := 0 if counts.is_empty() else int(counts[0])
		if total > 0 and count == total:
			idle_days += 1
		for order in range(total, count):
			# The departure date is the epoch sample day, published on a later slice.
			expected_days.insert(0, int(ext.get_economy_report().sample_day))
			if expected_days.size() > 20:
				expected_days.resize(20)
		total = count
		var sent: Dictionary = ext.get_country_trade_snapshot(fixture.exporter_handle, "partner_goods", 1, 64)
		if sent.get("recent_days", PackedInt64Array()) != expected_days:
			_expect("history matches dispatches through day %d" % day, false)
			return
	_expect("history evicts old entries and survives idle days", total > 20 and idle_days > 0)
	var sent: Dictionary = ext.get_country_trade_snapshot(fixture.exporter_handle, "partner_goods", 1, 64)
	var received: Dictionary = ext.get_country_trade_snapshot(fixture.importer_handle, "partner_goods", 0, 64)
	_expect("totals count each dispatch once", sent.get("export_orders") == PackedInt32Array([total])
		and received.get("import_orders") == PackedInt32Array([total]))
	_expect("both partners see the same dispatches", sent.recent_days == received.recent_days
		and sent.recent_base == received.recent_base and sent.recent_quantity == received.recent_quantity)
	var correct := true
	for i in range(expected_days.size()):
		var base := int(sent.recent_base[i])
		correct = correct and sent.recent_directions[i] == 1 and received.recent_directions[i] == -1 \
			and sent.recent_tariff[i] == base * 99 / 100 and received.recent_tariff[i] == base * 33 / 100
	_expect("direction and tariffs use the viewing country", correct)
	var unrelated: Dictionary = ext.get_country_trade_snapshot(fixture.exporter_handle, "partner_goods", 2, 64)
	_expect("other partners have no history", unrelated.get("recent_days", PackedInt64Array()).is_empty())
	# Per-(cell, good) recent settled trade orders (capped at 5, session-only, not saved).
	var traded_goods: PackedInt32Array = sent.get("goods", PackedInt32Array())
	var good_idx := -1 if traded_goods.is_empty() else int(traded_goods[0])
	var exp_orders: Dictionary = ext.get_trade_orders_for_cell(0, 0, 12, good_idx)
	var imp_orders: Dictionary = ext.get_trade_orders_for_cell(1, 0, 12, good_idx)
	var unfiltered_orders: Dictionary = ext.get_trade_orders_for_cell(0, 0, 12, -1)
	var exp_recent_ids: PackedInt64Array = exp_orders.get("recent_order_ids", PackedInt64Array())
	var imp_recent_ids: PackedInt64Array = imp_orders.get("recent_order_ids", PackedInt64Array())
	var exp_recent_dirs: PackedInt32Array = exp_orders.get("recent_directions", PackedInt32Array())
	var imp_recent_dirs: PackedInt32Array = imp_orders.get("recent_directions", PackedInt32Array())
	var exp_recent_days: PackedInt64Array = exp_orders.get("recent_days", PackedInt64Array())
	var newest_first := exp_recent_ids.size() == 5
	for i in range(1, exp_recent_ids.size()):
		if exp_recent_ids[i - 1] <= exp_recent_ids[i] or exp_recent_days[i - 1] < exp_recent_days[i]:
			newest_first = false
	_expect("recent cell trade orders capped at 5 newest-first without changing live total",
		good_idx >= 0 and int(exp_orders.get("total", -1)) == 0 and newest_first
		and imp_recent_ids == exp_recent_ids
		and exp_recent_dirs == PackedInt32Array([-1, -1, -1, -1, -1])
		and imp_recent_dirs == PackedInt32Array([1, 1, 1, 1, 1])
		and unfiltered_orders.get("recent_order_ids", PackedInt64Array()).is_empty())
	var saved := _save_economy(ext)
	var saved_hash := int(ext.get_economy_state_hash())
	var restore_result := _restore_economy(ext, saved.get("chunks", [])) if bool(saved.get("ok", false)) else {"ok": false}
	var restored_orders: Dictionary = ext.get_trade_orders_for_cell(0, 0, 12, good_idx) if bool(restore_result.get("ok", false)) else {}
	_expect("recent cell trade orders clear on restore and keep state hash unchanged",
		bool(saved.get("ok", false)) and bool(restore_result.get("ok", false))
		and int(ext.get_economy_state_hash()) == saved_hash
		and restored_orders.get("recent_order_ids", PackedInt64Array()).is_empty())
