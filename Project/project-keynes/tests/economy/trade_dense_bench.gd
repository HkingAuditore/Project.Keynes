extends "res://tests/economy/trade_instant_transit_loss_test.gd"

const Checkpoint = preload("res://tests/economy/market_checkpoint.gd")
const N := 32

# Fixed dense trade fixture. Compare DAY rows across builds, timing separately.
# Pass a new absolute CSV path to capture summaries, or --cold to verify restore.
func _run() -> void:
	var data := EconomyCatalog.compile_native_catalog()
	var catalog := data.duplicate(true)
	catalog.erase("ok")
	var ext := _setup_line_world(data, catalog, N, 1, 7907)
	var goods: PackedStringArray = data.good_ids
	var signatures: PackedStringArray = data.signature_keys
	var prices := PackedInt32Array()
	var stock := PackedInt64Array()
	stock.resize(N * goods.size())
	var cells := PackedInt32Array()
	var jobs := PackedInt32Array()
	var pop := PackedInt64Array()
	var funds := PackedInt64Array()
	for m in range(N):
		prices.append_array(data.good_default_price)
		for g in range(goods.size()):
			var i := m * goods.size() + g
			if (m + g) % 3 == 0:
				stock[i] = 50000000
				prices[i] = maxi(1000, prices[i] / 4)
			else:
				prices[i] *= 8
		cells.append_array([m, m])
		jobs.append_array([signatures.find("merchant|default"), signatures.find("unemployed|default")])
		pop.append_array([200, 500])
		funds.append_array([800000000, 300000000])
	var boot: Dictionary = ext.bootstrap_economy({"cell_indices": cells, "signature_ids": jobs,
		"population": pop, "funds": funds}, {"stock": stock, "price": prices})
	if not boot.get("ok", false):
		_expect("dense market bootstrap %s" % boot, false)
		return
	var args := OS.get_cmdline_user_args()
	if args.has("--cold"):
		_check_cold_start(ext, data, catalog)
		return
	var record := not args.is_empty()
	if record:
		var path := args[0]
		if not path.is_absolute_path() or path.get_extension() != "csv" or FileAccess.file_exists(path):
			_expect("expected a new absolute CSV path", false)
			return
		var q := PackedInt32Array()
		var r := PackedInt32Array()
		var z := PackedInt32Array()
		r.resize(N)
		for i in range(N):
			q.append(i)
			z.append(-i)
		var started: Dictionary = ext.start_economy_csv_recording({
			"record_summary": true, "record_cohorts": false, "record_buildings": false,
			"record_resources": false, "record_market": false, "q_arr": q, "r_arr": r,
			"s_arr": z, "paths": {"summary": path},
		})
		if not started.get("ok", false):
			_expect("summary recording %s" % started, false)
			return
	var total := 0
	var times := PackedInt64Array()
	var quotes := 0
	var orders := 0
	for day in range(360):
		var start := Time.get_ticks_usec()
		var result := _advance_day(ext, day)
		var elapsed := Time.get_ticks_usec() - start
		total += elapsed
		times.append(elapsed)
		if not result.done or result.fatal or result.money_error != 0 or result.goods_error != 0 or result.population_error != 0:
			_expect("day %d failed %s" % [day, result], false)
			return
		var r: Dictionary = ext.get_economy_report()
		quotes += int(r.trade_lane_quotes)
		orders += int(r.trade_orders_dispatched)
		print("DAY ", day, " ", ext.get_economy_state_hash(), " ", r.trade_lane_quotes, " ", r.trade_orders_dispatched, " ", r.trade_candidates_accepted, " ", r.trade_known_routes)
	if record:
		ext.request_stop_economy_csv_recording()
		var status: Dictionary = ext.get_economy_csv_recording_status()
		var deadline := Time.get_ticks_msec() + 30000
		while status.state == "draining" and Time.get_ticks_msec() < deadline:
			OS.delay_msec(1)
			status = ext.get_economy_csv_recording_status()
		_expect("all 360 daily summaries written", status.state == "completed" and status.written_epochs == 360)
	times.sort()
	print("DAY_US p95=", times[341], " p99=", times[356], " max=", times[359])
	print("TIME_US ", total, " quotes ", quotes, " orders ", orders)
	_expect("active multi-market trade", orders > 0 and quotes > 0 and int(ext.get_economy_report().trade_known_routes) == N * (N - 1))


func _check_cold_start(ext: Object, data: Dictionary, catalog: Dictionary) -> void:
	for day in range(11):
		var result := _advance_day(ext, day)
		_expect("before save day %d" % day, result.done and not result.fatal)
	var routes := int(ext.get_economy_report().trade_known_routes)
	_expect("discovery is incomplete", routes > 0 and routes < N * (N - 1))
	var country := Checkpoint.save_country(ext)
	var economy := Checkpoint.save_economy(ext)
	var restored := _setup_line_world(data, catalog, N, 1, 7907)
	if not country.ok or not economy.ok or not Checkpoint.restore_country(restored, country.chunks):
		_expect("dense market checkpoint", false)
		return
	var loaded := Checkpoint.restore_economy(restored, economy.chunks)
	if not loaded.ok:
		_expect("restore economy %s" % loaded, false)
		return
	_capture_line_trade_topology(restored, N, 1)
	for day in range(11, 41):
		var a := _advance_day(ext, day)
		var b := _advance_day(restored, day)
		_expect("same trade continuation day %d" % day, a.done and b.done and not a.fatal and
			not b.fatal and b.money_error == 0 and b.goods_error == 0 and b.population_error == 0 and
			ext.get_economy_state_hash() == restored.get_economy_state_hash() and
			ext.get_economy_report().trade_known_routes == restored.get_economy_report().trade_known_routes)
	_expect("remaining routes discovered", int(restored.get_economy_report().trade_known_routes) == N * (N - 1))
