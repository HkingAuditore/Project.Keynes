extends "res://tests/economy/economy_shared_market_test.gd"

# A shared stock lane must not mix owner costs between its member cells.
func _run() -> void:
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", compiled.get("ok", false))
	if not compiled.get("ok", false):
		return
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	const N := 4
	var scalar := _setup_line_world(compiled, catalog, N, false, 6723, range(N), [0], true,
		0, WorldDifficulty.MarketScope.NATIONAL, true)
	var worker := _setup_line_world(compiled, catalog, N, true, 6723, range(N), [0], true,
		0, WorldDifficulty.MarketScope.NATIONAL, true)
	var forager := (catalog.signature_keys as PackedStringArray).find("forager|default")
	var ground := (catalog.building_type_ids as PackedStringArray).find("gathering_ground")
	var cells := PackedInt32Array([0, 1, 2, 3])
	var owners := PackedInt32Array([forager, forager, forager, forager])
	var people := {"cell_indices": cells, "signature_ids": owners,
		"population": PackedInt64Array([12, 21, 34, 55]),
		"funds": PackedInt64Array([1200000, 2100000, 3400000, 5500000])}
	var buildings := {"building_cells": cells, "building_owner_signature_ids": owners,
		"building_type_ids": PackedInt32Array([ground, ground, ground, ground]),
		"building_counts": PackedInt64Array([2, 3, 4, 5]),
		"building_owner_fill": PackedInt64Array([2, 3, 4, 5])}
	for ext in [scalar, worker]:
		var boot: Dictionary = ext.bootstrap_economy(people, buildings)
		_expect("shared owner fixture boots", boot.get("ok", false))
		if not boot.get("ok", false):
			return
	var observed_margin := false
	for day in range(6):
		for ext in [scalar, worker]:
			var report := _advance_day(ext, day)
			_expect("day %d shared market settles" % day, report.get("done", false)
				and report.get("market_count", -1) == 1 and not report.get("fatal", true)
				and report.get("goods_error", -1) == 0 and report.get("money_error", -1) == 0
				and report.get("population_error", -1) == 0)
		_expect("day %d state matches" % day,
			scalar.get_economy_state_hash() == worker.get_economy_state_hash())
		for cell in cells:
			var a: Dictionary = scalar.get_building_cell_snapshot(cell)
			var b: Dictionary = worker.get_building_cell_snapshot(cell)
			var margins: PackedInt32Array = a.realized_profit_margin_q16
			_expect("day %d cell %d payments and margins match" % [day, cell],
				ground in a.group_type_ids and a.group_type_ids == b.group_type_ids
				and margins.size() == a.group_type_ids.size() and margins == b.realized_profit_margin_q16
				and a.last_in_kind_livelihood_value == b.last_in_kind_livelihood_value)
			for value in margins:
				observed_margin = observed_margin or value != 0
	_expect("fixture produced nonzero margins", observed_margin)
