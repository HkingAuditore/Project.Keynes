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
