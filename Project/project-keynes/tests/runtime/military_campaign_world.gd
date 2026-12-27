extends WorldRuntimeHost

## E2E-01 only. _corridor() chains neutral indices; nightly release removes
## empty borders. A long walk also need not leave the radius-3 purchase disk
## (military_core_supply_index.cpp counts water and wrapped neighbors).
## In the campaign test return CampaignWorld.new() from _create_host() and
## CampaignWorld.campaign_config(super._background_config()) from _background_config().
## At the opening boundary use host.opening() instead of rotating transfers.
## Submit supply_warehouse through the existing _build_order(..., true) at
## the capital; a paid receipt is not a completed depot. Sample evidence daily.

# Hands-off statistics: the player country is run by the military AI too.
var everyone_is_ai := false
var neutral_corridor := false

static func campaign_config(base_config: NewGameConfig) -> NewGameConfig:
	base_config.country.foreign_count = 2
	return base_config


# This hook runs synchronously after set_gameplay_start_config and before
# generate(). Keep the formal player selection, but don't prepare deposits for
# two distant AI capitals that would never be used. Only the generator's own
# copy is changed; the session config always describes three countries.
func _apply_runtime_climate_profile(generator_ref: MapGenerator) -> void:
	super._apply_runtime_climate_profile(generator_ref)
	var context := generator_ref._gameplay_start_context
	if context.is_empty() or generator_ref._save_restore_preparation_enabled:
		return
	var initializer := CampaignInitializer.new()
	initializer._generator = generator_ref
	initializer.everyone_is_ai = everyone_is_ai
	initializer.neutral_corridor = neutral_corridor
	initializer.requested = int(context.config.country.foreign_count)
	context.config.country.foreign_count = 0
	generator_ref._map_country_initializer = initializer


class CampaignInitializer extends "res://scripts/country/map_country_initializer.gd":
	const Policy = preload("res://scripts/game/start_location_policy.gd")
	var neutral_corridor := false
	var requested := 0
	var everyone_is_ai := false
	var route: Array[int] = [] # capital, four player settlements, north capital
	var north_depth: Array[int] = []
	var south := -1
	var plans: Dictionary = {}
	var settlements: Array[Dictionary] = []

	func _arm_military_ai(player_handles: PackedInt64Array) -> Dictionary:
		if everyone_is_ai: return _generator._military_facade.arm_ai(PackedInt64Array())
		return super._arm_military_ai(player_handles)

	# Last point before the generator republishes the official opening deposits.
	func _gameplay_start_has_resource_topups(report: Dictionary) -> bool:
		var context: Dictionary = _generator._gameplay_start_context
		context.config.country.foreign_count = requested
		var map: MapData = _generator._sus_map
		var player: Dictionary = report.country_starts[0]
		if requested != 2 or not _choose_sites(map, int(player.cell)):
			report.merge({"ok": false, "code": "campaign_sites_unavailable",
				"message": "Need two foreign countries and a populated north route of five rings, northern depth and a southern neighbor."}, true)
			return false
		var pack = load(Policy.COUNTRY_NAME_PACK_PATH)
		var names: Dictionary = pack.select(int(context.config.base.initial_seed), 2,
			String(player.country_name).strip_edges())
		if not names.get("ok", false):
			report.merge({"ok": false, "code": "campaign_names_unavailable", "message": str(names)}, true)
			return false
		var capitals: Array[Dictionary] = [player]
		var foreign := PackedInt32Array([route[5], south])
		for i in 2:
			var start: Dictionary = plans[foreign[i]]
			start.merge({"country_id": "country.foreign.%03d" % (i + 1),
				"country_name": names.display_names[i], "name_id": names.name_ids[i],
				"regime_id": "subsidized_construction,mandatory_registration,investment_ban", "is_player": false,
				"selection_distance": 5 if i == 0 else 1}, true)
			capitals.append(start)
		settlements.assign(capitals)
		if not neutral_corridor:
			for i in range(1, 5):
				settlements.append(plans[route[i]])
		for cell in north_depth:
			settlements.append(plans[cell])
		# Same natural-deposit policy and production planner as a new game.
		# No direct population, inventory, treasury, technology or force writes.
		Policy._apply_start_resource_topups(map, settlements)
		report.merge({"country_starts": capitals, "foreign_count": 2, "minimum_country_distance": 1,
			"foreign_cells": foreign, "foreign_names": names.display_names,
			"foreign_name_ids": names.name_ids, "campaign_route": route,
			"campaign_south": south, "campaign_north_depth": north_depth}, true)
		context.merge(report, true)
		plans.clear()
		return super._gameplay_start_has_resource_topups({"country_starts": settlements})

	func _setup_economy_runtime(map: MapData, cfg: MapConfig, scheduler_profile) -> void:
		if not _generator._gameplay_start_report.get("ok", false):
			return
		await super._setup_economy_runtime(map, cfg, scheduler_profile)
		_generator._gameplay_start_context.country_starts = _generator._gameplay_start_report.get("country_starts", [])
		settlements.clear()

	func _build_gameplay_country_packet() -> Dictionary:
		# One treasury and tech set per sovereign. The first territory cell is
		# its capital (country_runtime.cpp). Only build_many needs every settlement row.
		var packet := super._build_gameplay_country_packet()
		if packet.is_empty() or packet.country_ids.size() != 3:
			return {}
		var cells := PackedInt32Array([route.front(), route.back()]) if neutral_corridor else PackedInt32Array(route)
		cells.append_array(PackedInt32Array(north_depth))
		var south_offset := cells.size()
		cells.append(south)
		packet.territory_cells = cells
		packet.territory_offsets = PackedInt32Array([0, 1 if neutral_corridor else route.size() - 1, south_offset, cells.size()])
		_generator._gameplay_start_context.country_starts = settlements
		return packet

	func _eligible(map: MapData, cell: int, neighbors: PackedInt32Array, catalog: Dictionary) -> bool:
		if plans.has(cell):
			return not plans[cell].is_empty()
		plans[cell] = {}
		var candidate := {"cell": cell}
		if not Policy._is_candidate(map, cell, neighbors) or not Policy._close_candidate_route(
				map, _generator._sus_world, neighbors, catalog, candidate):
			return false
		var start: Dictionary = candidate.starter_route
		start.cell = cell
		Policy._append_precious_route(start, String(start.get("precious_resource", "")))
		plans[cell] = start
		return true

	func _choose_sites(map: MapData, capital: int) -> bool:
		var catalog := Policy._starter_catalog()
		if not catalog.get("ok", false):
			return false
		var neighbors := map.neighbor_indices_packed()
		var row := map.cell_at(capital).r
		var rings := _rings(map, capital)
		for direction in 6:
			var cell := map.neighbor_index(capital, direction)
			if cell >= 0 and map.cell_at(cell).r > row and _eligible(map, cell, neighbors, catalog):
				south = cell
				break
		if south < 0:
			return false
		# Search every outward branch, not just the lowest numbered neighbor.
		var queue: Array[int] = [capital]
		var parent := {capital: -1}
		var head := 0
		while head < queue.size():
			var here := queue[head]
			head += 1
			for direction in [1, 2, 0, 3, 4, 5]:
				var cell := map.neighbor_index(here, direction)
				if cell < 0 or parent.has(cell) or rings[cell] != rings[here] + 1:
					continue
				if map.cell_at(cell).r > row or (rings[cell] >= 4 and map.cell_at(cell).r == row):
					continue
				if not _eligible(map, cell, neighbors, catalog):
					continue
				parent[cell] = here
				if rings[cell] == 5:
					while cell >= 0:
						route.push_front(cell)
						cell = parent[cell]
					_select_depth(map, neighbors, catalog)
					if not north_depth.is_empty():
						return true
					route.clear()
					continue
				queue.append(cell)
		return false

	# populated03 D261: taking the sole northern cell erased the front.
	# Ring five touches only the ring-four player tip. Each extra settlement
	# must touch the target, but none may create another opening contact.
	func _select_depth(map: MapData, neighbors: PackedInt32Array, catalog: Dictionary) -> void:
		var excluded := {south: true}
		for i in range(route.size() - 1):
			excluded[route[i]] = true
			for direction in 6:
				excluded[map.neighbor_index(route[i], direction)] = true
		for direction in [1, 2, 0, 3, 4, 5]:
			var cell := map.neighbor_index(route[5], direction)
			if cell < 0 or excluded.has(cell) or cell in north_depth:
				continue
			if _eligible(map, cell, neighbors, catalog):
				north_depth.append(cell)
				if north_depth.size() == 2:
					break

	static func _rings(map: MapData, capital: int) -> PackedInt32Array:
		var distance := PackedInt32Array()
		distance.resize(map.cell_count())
		distance.fill(-1)
		distance[capital] = 0
		var queue: Array[int] = [capital]
		var head := 0
		while head < queue.size():
			var here := queue[head]
			head += 1
			if distance[here] == 5:
				break
			for direction in 6:
				var next := map.neighbor_index(here, direction)
				if next >= 0 and distance[next] < 0:
					distance[next] = distance[here] + 1
					queue.append(next)
		return distance


# committed_read subscribes on first access; pending is not an empty cell.
# As in background_daily_military_scenario.ready(), the opening economy is
# stamped -1 until D1. The paused worker services subscriptions independently
# of simulation ticks. Keep opening() synchronous for the boundary sampler.
func _population_at_boundary(economy: EconomyFacade, cells: PackedInt32Array) -> Dictionary:
	var day := received_worker_day()
	var expected := -1 if day <= 0 else day
	var started := Time.get_ticks_usec()
	var counts := PackedInt64Array()
	counts.resize(cells.size())
	while true:
		var waiting := {}
		for i in cells.size():
			var cell := cells[i]
			var row := economy.population_cell_summary(cell)
			if row.get("read_view_pending", false) or (row.get("ok", false) and row.has("read_view_day") and int(row.read_view_day) < expected):
				waiting[cell] = row.get("read_view_day", "pending")
				continue
			if not row.get("ok", false) or row.get("read_view_day") != expected \
					or row.get("cell_idx") != cell or not row.has("population"):
				return {"ok": false, "code": "campaign_population_view_invalid",
					"cell": cell, "expected_day": expected, "summary": row}
			counts[i] = int(row.population)
		if waiting.is_empty():
			return {"ok": true, "population": counts, "read_view_day": expected}
		# Watchdog only: never advance the clock or substitute starter counts.
		if Time.get_ticks_usec() - started >= 5_000_000:
			return {"ok": false, "code": "campaign_population_view_timeout",
				"expected_day": expected, "waiting": waiting}
		OS.delay_usec(1000)
	return {}


func opening() -> Dictionary:
	if not is_runtime_ready_for_ticks():
		return {"ok": false, "code": "world_not_ready"}
	var generator := get_generator()
	var report := generator.gameplay_start_report()
	var path: Array = report.get("campaign_route", [])
	var depth: Array = report.get("campaign_north_depth", [])
	if path.size() != 6 or report.get("country_count") != 3 or depth.size() not in [1, 2]:
		return {"ok": false, "code": "campaign_bootstrap_missing"}
	var cells := PackedInt32Array(path)
	# Preserve the original population ordering: route, south, then northern depth.
	cells.append(report.campaign_south)
	cells.append_array(PackedInt32Array(depth))
	if report.get("settlement_count") != cells.size():
		return {"ok": false, "code": "campaign_settlement_count_mismatch",
			"expected": cells.size(), "actual": report.get("settlement_count")}
	var handles: Array[int] = []
	var sample := _population_at_boundary(generator.get_economy_facade(), cells)
	if not sample.ok:
		return sample
	var people: PackedInt64Array = sample.population
	for i in cells.size():
		var cell := cells[i]
		var owner: Dictionary = generator.get_country_facade().cell_summary(cell)
		var handle := int(owner.get("country_handle", 0))
		var count := people[i]
		var slot := 0 if i < 5 else (2 if i == 6 else 1)
		if handle <= 0 or count <= 0 or int(owner.get("country_slot", -1)) != slot:
			return {"ok": false, "code": "campaign_settlement_invalid", "cell": cell,
				"owner": owner, "population": count}
		if slot == handles.size():
			if handles.has(handle):
				return {"ok": false, "code": "campaign_duplicate_country"}
			handles.append(handle)
		elif handle != handles[slot]:
			return {"ok": false, "code": "campaign_route_broken", "cell": cell}
	return {"ok": true, "player": handles[0], "enemies": handles.slice(1),
		"capital": cells[0], "warehouse_cell": cells[0], "north_edge": cells[4],
		"north": cells[5], "south": cells[6], "route": path, "north_depth": depth,
		"settlement_count": cells.size(), "population": people, "read_view_day": sample.read_view_day}
