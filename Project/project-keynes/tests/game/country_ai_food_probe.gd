extends "res://tests/game/country_ai_branch.gd"

# Offline only. No country AI writes or extra simulated days. Scope each
# observation to the country due to decide on the *next* day.
var _food: Dictionary = {}
var _producers: Dictionary = {}

func _index_food(economy) -> bool:
	var catalog: Dictionary = economy.native_catalog()
	var needs: PackedStringArray = catalog.need_ids
	var services: PackedInt32Array = catalog.variant_service_q16
	var ids: PackedStringArray = economy.good_ids()
	var seen := {}
	for entry in catalog.need_stable_ids.size():
		var need := needs[catalog.need_stable_ids[entry]]
		if need not in ["staple_food", "protein", "produce"]:
			continue
		for v in range(catalog.need_variant_offsets[entry], catalog.need_variant_offsets[entry+1]):
			var i: int = catalog.variant_component_offsets[v]
			if catalog.variant_component_offsets[v+1] != i+1:
				return false
			var good: int = catalog.component_good_ids[i]
			var qty: int = catalog.component_qty_per_need[i]
			var service := 65536 if services.is_empty() else services[v]
			if qty <= 0 or service <= 0 or good < 0 or good >= ids.size() or qty > 140737488355327:
				return false
			@warning_ignore("integer_division")
			var adjusted := maxi(1, qty * 65536 / service)
			@warning_ignore("integer_division")
			var equivalent := clampi(1000 * 65536 / adjusted, 1, 262144)
			if _food.has(good) and _food[good].equivalent != equivalent:
				return false
			_food[good] = {"id":ids[good], "equivalent":equivalent}
			seen[need] = true
	var types: PackedStringArray = economy.building_type_ids()
	var offsets: PackedInt32Array = catalog.building_output_offsets
	for t in types.size():
		for i in range(offsets[t], offsets[t+1]):
			if _food.has(catalog.building_output_good_ids[i]):
				_producers[t] = types[t]
	return seen.size() == 3 and not _producers.is_empty()

func _wait_golden_read_boundary(host: WorldRuntimeHost, economy, day: int) -> bool:
	if not await super._wait_golden_read_boundary(host, economy, day):
		return false
	if OS.get_environment("PK_AI_SURVEY") != "1" or OS.has_environment("PK_AI_BRANCH_DAY"):
		return false
	var slot := posmod(-day-1,5)
	if slot < 1 or slot > 3 or day >= int(OS.get_environment("PK_AI_DAY")):
		return true
	var handles := OS.get_environment("PK_AI_BUILD_HANDLES").split(",",false)
	if handles.size() != 3 or (_food.is_empty() and not _index_food(economy)):
		return false
	var handle := int(handles[slot-1])
	var report: Dictionary = economy.world_ext().get_economy_report()
	if report.get("commit_day",-1) != day:
		return false
	var goods: Dictionary
	var buildings: Dictionary
	var published := false
	for _slice in MAX_SLICES_PER_DAY:
		goods = economy.country_economy_overview(handle,"goods")
		buildings = economy.country_economy_overview(handle,"buildings")
		published = true
		for view in [goods, buildings]:
			if view.get("read_view_pending",false):
				published = false
				continue
			if not view.get("ok",false) or not view.get("committed",false) or view.country_handle != handle:
				return false
			if view.read_view_day != day:
				published = false
		if published:
			break
		await process_frame
	if not published or goods.committed_generation != buildings.committed_generation \
			or goods.committed_generation != report.committed_generation or buildings.has_more \
			or goods.goods_scale != 1000 or goods.territory_cell_count != buildings.territory_cell_count:
		return false
	var markets := []
	for i in goods.good_indices.size():
		var good: int = goods.good_indices[i]
		if not _food.has(good):
			continue
		var row: Dictionary = _food[good].duplicate()
		if row.id != goods.good_stable_ids[i]:
			return false
		for field in ["stock","demand_ema","offered_supply_ema","realized_withdrawal_ema","price","shortage_q16","market_cell_count"]:
			row[field] = goods[field][i]
		markets.append(row)
	var farms := []
	for i in buildings.type_indices.size():
		var t: int = buildings.type_indices[i]
		if not _producers.has(t):
			continue
		var row := {"id":_producers[t]}
		if row.id != buildings.building_stable_ids[i]:
			return false
		for field in ["units","suspended_units","jobs_required","jobs_filled","utilization_q16","capacity_q16","producer_support_per_day"]:
			row[field] = buildings[field][i]
		farms.append(row)
	print("AI_FOOD=" + JSON.stringify({"day":day,"handle":handle,"generation":goods.committed_generation,
		"markets":markets,"farms":farms}))
	return true