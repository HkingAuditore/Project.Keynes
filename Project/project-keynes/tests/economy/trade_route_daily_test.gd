extends "res://tests/economy/trade_instant_transit_loss_test.gd"


const Checkpoint = preload("res://tests/economy/market_checkpoint.gd")


func _run() -> void:
	var data := EconomyCatalog.compile_native_catalog()
	var catalog := data.duplicate(true)
	catalog.erase("ok")
	var ext := _setup_line_world(data, catalog, 2, 1, 7907)
	var goods: PackedStringArray = data.good_ids
	var signatures: PackedStringArray = data.signature_keys
	var merchant := signatures.find("merchant|default")
	var worker := signatures.find("unemployed|default")
	var prices: PackedInt32Array = data.good_default_price.duplicate()
	prices.append_array(data.good_default_price)
	var stock := PackedInt64Array()
	stock.resize(prices.size())
	for name in ["salt", "clothing", "prepared_staples"]:
		var g := goods.find(name)
		var src := 1 if name == "prepared_staples" else 0
		stock[src * goods.size() + g] = 50000000
		prices[src * goods.size() + g] = maxi(1000, prices[g] / 4)
		prices[(1 - src) * goods.size() + g] *= 25
	ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 1, 0, 1]),
		"signature_ids": PackedInt32Array([merchant, merchant, worker, worker]),
		"population": PackedInt64Array([200, 200, 500, 500]),
		"funds": PackedInt64Array([800000000, 800000000, 300000000, 300000000]),
	}, {"stock": stock, "price": prices})
	var opening := Checkpoint.save_economy(ext)
	var country := Checkpoint.save_country(ext)
	var consecutive := false
	var yesterday := false
	var lines := 0
	var restored: Object
	var inactive := false
	var reactivated := false
	var merged := false
	var expansions := -1
	for day in range(10):
		var result := _advance_day(ext, day)
		_expect("conservation day %d" % day, result.done and not result.fatal and
			int(result.money_error) == 0 and int(result.goods_error) == 0)
		if restored != null:
			_advance_day(restored, day)
			_expect("identical after cold load day %d" % day,
				ext.get_economy_state_hash() == restored.get_economy_state_hash())
		var r: Dictionary = ext.get_economy_report()
		var orders := int(r.trade_orders_dispatched)
		merged = merged or (orders > 0 and int(r.trade_candidates_accepted) - lines > orders)
		lines = r.trade_candidates_accepted
		if orders > 0:
			consecutive = consecutive or yesterday
			if expansions < 0:
				_expect("two directions with three goods on first dispatch", orders == 2 and
					int(r.trade_multi_good_orders) == 1 and int(r.trade_candidates_accepted) == 3)
				expansions = r.trade_route_expansions
		yesterday = orders > 0
		if expansions >= 0:
			_expect("all directions checked on day %d" % day, int(r.trade_routes_checked) == 2)
			if orders == 0:
				inactive = true
			elif inactive:
				reactivated = true
		if day == 3:
			var cn := Checkpoint.save_country(ext)
			var ec := Checkpoint.save_economy(ext)
			restored = _setup_line_world(data, catalog, 2, 1, 7907)
			_expect("restore country", cn.ok and Checkpoint.restore_country(restored, cn.chunks))
			var loaded := Checkpoint.restore_economy(restored, ec.chunks)
			_expect("restore routes %s" % loaded.get("reason", ""), ec.ok and loaded.ok and
				int(restored.get_economy_report().trade_known_routes) == 2)
			_capture_line_trade_topology(restored, 2, 1)
	_expect("idle route resumes without discovery", reactivated)
	_expect("repeat trade on consecutive days", consecutive)
	_expect("multiple goods share an order", merged)
	_expect("both directions known", int(ext.get_economy_report().get("trade_known_routes", 0)) == 2)
	_expect("known routes evaluated every day", int(ext.get_economy_report().get("trade_routes_checked", 0)) == 2)
	_expect("no repeated search", expansions > 0 and expansions == int(ext.get_economy_report().trade_route_expansions))
	var paused := _setup_line_world(data, catalog, 2, 1, 7907)
	_expect("fresh opening country", Checkpoint.restore_country(paused, country.chunks))
	_expect("fresh opening economy", Checkpoint.restore_economy(paused, opening.chunks).ok)
	_capture_line_trade_topology(paused, 2, 1)
	for day in range(3):
		_advance_day(paused, day)
	var before: Dictionary = paused.get_economy_report()
	_expect("trading before suspension", before.trade_orders_dispatched == 2)
	var hidden := PackedByteArray([1, 0])
	_expect("suspend route", paused.capture_economy_trade_visibility(hidden, true, hidden).ok)
	var idle_ok := true
	for day in range(3, 33):
		_advance_day(paused, day)
		var idle: Dictionary = paused.get_economy_report()
		idle_ok = idle_ok and idle.trade_orders_dispatched == 0 and idle.trade_known_routes == 2
	_expect("30 days suspended without losing routes", idle_ok)
	var visible := PackedByteArray([1, 1])
	_expect("reopen route", paused.capture_economy_trade_visibility(visible, true, visible).ok)
	_advance_day(paused, 33)
	var resumed: Dictionary = paused.get_economy_report()
	_expect("first eligible day trades without new search", resumed.trade_orders_dispatched > 0 and
		resumed.trade_route_expansions == before.trade_route_expansions)
