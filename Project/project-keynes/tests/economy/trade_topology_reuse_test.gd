extends "res://tests/economy/trade_dense_bench.gd"


func _graph(ext: Object, links: int, changed_cost: int = 1) -> void:
	var neighbors := PackedInt32Array()
	neighbors.resize(24)
	neighbors.fill(-1)
	for i in range(3):
		if links & (1 << i):
			neighbors[i * 6] = i + 1
			neighbors[(i + 1) * 6 + 3] = i
	var passable := PackedByteArray()
	var costs := PackedInt32Array()
	passable.resize(256)
	costs.resize(256)
	passable[2] = 1
	passable[3] = 1
	costs[2] = 1
	costs[3] = changed_cost
	var graph: Dictionary = ext.capture_economy_trade_topology(neighbors, PackedByteArray([2, 2, 2, 3]), passable, costs, 1)
	_expect("bind topology %d cost %d" % [links, changed_cost], graph.ok)


func _run() -> void:
	var data := EconomyCatalog.compile_native_catalog()
	var catalog := data.duplicate(true)
	catalog.erase("ok")
	var ext := _setup_line_world(data, catalog, 4, 1, 7907)
	var prices := PackedInt32Array()
	var stock := PackedInt64Array()
	var jobs := PackedInt32Array()
	var cells := PackedInt32Array()
	var funds := PackedInt64Array()
	var pop := PackedInt64Array()
	for m in range(4):
		for g in range(data.good_ids.size()):
			var sell := (m + g) % 2 == 0
			stock.append(50000000 if sell else 0)
			prices.append(maxi(1000, data.good_default_price[g] / 4) if sell else data.good_default_price[g] * 8)
		jobs.append_array([data.signature_keys.find("merchant|default"), data.signature_keys.find("unemployed|default")])
		cells.append_array([m, m])
		funds.append_array([800000000, 300000000])
		pop.append_array([200, 500])
	_expect("bootstrap", ext.bootstrap_economy({"cell_indices": cells, "signature_ids": jobs,
		"population": pop, "funds": funds}, {"stock": stock, "price": prices}).ok)
	_graph(ext, 5)
	for day in range(12):
		_advance_day(ext, day)
	_expect("two disconnected pairs", ext.get_economy_report().trade_known_routes == 4)
	_graph(ext, 5, 4)
	_expect("unaffected pair survives cost change", ext.get_economy_report().trade_known_routes == 2)
	for day in range(12, 18):
		_advance_day(ext, day)
	_expect("changed pair rediscovered", ext.get_economy_report().trade_known_routes == 4)
	_graph(ext, 1, 4)
	_expect("severed pair removed, other pair retained", ext.get_economy_report().trade_known_routes == 2)
	for day in range(18, 24):
		_advance_day(ext, day)
	_expect("isolated markets stay isolated", ext.get_economy_report().trade_known_routes == 2)
	var cn := Checkpoint.save_country(ext)
	var ec := Checkpoint.save_economy(ext)
	var cold := _setup_line_world(data, catalog, 4, 1, 7907)
	_expect("country restored", cn.ok and Checkpoint.restore_country(cold, cn.chunks))
	_expect("economy restored", ec.ok and Checkpoint.restore_economy(cold, ec.chunks).ok)
	_graph(cold, 1, 4)
	for day in range(24, 36):
		if day == 27:
			_graph(ext, 7, 4)
			_graph(cold, 7, 4)
		for world in [ext, cold]:
			var result := _advance_day(world, day)
			_expect("settled day %d" % day, result.done and not result.fatal and result.money_error == 0 and result.goods_error == 0)
		_expect("cold parity day %d" % day, ext.get_economy_state_hash() == cold.get_economy_state_hash())
	_expect("reconnection invalidates negative results", ext.get_economy_report().trade_known_routes == 12)
