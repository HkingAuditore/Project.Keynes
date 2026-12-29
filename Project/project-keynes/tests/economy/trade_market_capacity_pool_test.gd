extends "res://tests/economy/trade_instant_transit_loss_test.gd"


func _run_three_market_case(m0_merchants: int, m1_merchants: int, m2_merchants: int) -> Dictionary:
	var data := EconomyCatalog.compile_native_catalog()
	var catalog := data.duplicate(true)
	catalog.erase("ok")
	var ext := _setup_line_world(data, catalog, 3, 1, 7919)
	var goods: PackedStringArray = data.good_ids
	var signatures: PackedStringArray = data.signature_keys
	var merchant := signatures.find("merchant|default")
	var worker := signatures.find("unemployed|default")
	var prices := PackedInt32Array()
	for _c in range(3):
		prices.append_array(data.good_default_price)
	var stock := PackedInt64Array()
	stock.resize(prices.size())
	var salt := goods.find("salt")
	stock[0 * goods.size() + salt] = 50000000
	prices[0 * goods.size() + salt] = maxi(1000, prices[salt] / 4)
	prices[1 * goods.size() + salt] *= 25
	var cells := PackedInt32Array([0, 1, 0, 1])
	var sigs := PackedInt32Array([merchant, merchant, worker, worker])
	var pops := PackedInt64Array([m0_merchants, m1_merchants, 500, 500])
	var funds := PackedInt64Array([800000000, 800000000, 300000000, 300000000])
	if m2_merchants > 0:
		cells.append(2)
		sigs.append(merchant)
		pops.append(m2_merchants)
		funds.append(0)
	ext.bootstrap_economy({
		"cell_indices": cells,
		"signature_ids": sigs,
		"population": pops,
		"funds": funds,
	}, {"stock": stock, "price": prices})
	var first_used := 0
	var first_avail := 0
	var first_dispatched := 0
	for day in range(4):
		var res := _advance_day(ext, day)
		_expect("conservation day %d" % day, res.done and not res.fatal and
			int(res.money_error) == 0 and int(res.goods_error) == 0)
		var r: Dictionary = ext.get_economy_report()
		if int(r.trade_orders_dispatched) > 0 and first_dispatched == 0:
			first_dispatched = int(r.trade_orders_dispatched)
			first_used = int(r.trade_capacity_used)
			first_avail = int(r.trade_capacity_available)
			break
	return {
		"dispatched": first_dispatched,
		"used": first_used,
		"avail": first_avail,
	}


func _run() -> void:
	var base := _run_three_market_case(1, 1, 0)
	var with_third := _run_three_market_case(1, 1, 500)
	var elastic := _run_three_market_case(1, 20, 0)
	_expect("base dispatches order", int(base.dispatched) > 0 and int(base.used) > 0)
	_expect("third market adds national available pool",
		int(with_third.avail) > int(base.avail))
	_expect("route between m0 and m1 cannot borrow unrelated m2 capacity (base=%d with_third=%d base_avail=%d third_avail=%d)" % [
		int(base.used), int(with_third.used), int(base.avail), int(with_third.avail)],
		int(with_third.dispatched) == int(base.dispatched) and
		int(with_third.used) == int(base.used) and int(with_third.used) <= int(base.avail))
	_expect("elastic endpoint sharing lets m1 cover more than half when m0 is small",
		int(elastic.used) > int(base.used))
