extends "res://tests/economy/economy_sparse_workset_parity_test.gd"


func _profile() -> Dictionary:
	var profile := super._profile()
	profile.market_scope = WorldDifficulty.MarketScope.NATIONAL
	return profile


func _check_opening_cache(ext: Object, day: int) -> void:
	var cache: Dictionary = ext.get_economy_report().get("demand_basis_cache", {})
	var width := 2 * int(cache.get("variant_count", 0)) + 3 * int(cache.get("need_count", 0))
	_expect("two settlements share the national market anchor",
		ext.get_market_cell_snapshot(0).market_id == ext.get_market_cell_snapshot(6399).market_id)
	_expect("only the national market anchor needs a row on opening day",
		int(cache.get("sample_day", -1)) == day and int(cache.get("registered_cells", -1)) == 1
		and int(cache.get("valid_cells", -1)) == 1)
	_expect("a 6400-cell national market without buildings allocates one demand row",
		width > 0 and int(cache.get("allocated_slots", -1)) == 1
		and int(cache.get("values_bytes", -1)) == 8 * width)
