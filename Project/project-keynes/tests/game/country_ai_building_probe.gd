extends "res://tests/game/country_ai_branch.gd"

# Headless survey only. Audit post-commit buildings, never feed same-day
# observations into a policy or request a simulation step to refresh a view.
var _producers: Dictionary = {}

func _wait_golden_read_boundary(host: WorldRuntimeHost, economy, day: int) -> bool:
	if not await super._wait_golden_read_boundary(host, economy, day):
		return false
	if OS.get_environment("PK_AI_SURVEY") != "1" or OS.has_environment("PK_AI_BRANCH_DAY"):
		return false
	if day < int(OS.get_environment("PK_AI_BUILD_FROM")):
		return true
	if _producers.is_empty():
		var catalog: Dictionary = economy.native_catalog()
		var points: int = economy.good_ids().find("technology_points")
		var offsets: PackedInt32Array = catalog.building_output_offsets
		var goods: PackedInt32Array = catalog.building_output_good_ids
		var ids: PackedStringArray = economy.building_type_ids()
		if points < 0 or offsets.size() != ids.size() + 1 or offsets[-1] != goods.size():
			return false
		for t in ids.size():
			for i in range(offsets[t], offsets[t + 1]):
				if goods[i] == points:
					_producers[t] = ids[t]
		if _producers.is_empty():
			return false
	var handles := OS.get_environment("PK_AI_BUILD_HANDLES").split(",", false)
	if handles.is_empty():
		return false
	var report: Dictionary = economy.world_ext().get_economy_report()
	if report.get("commit_day", -1) != day or report.get("locked_investment_cycle_days", 0) <= 0:
		return false
	for token in handles:
		var handle := int(token)
		# The first query subscribes; only consume the pair once the executor
		# publishes this exact commit. A rejected query is terminal.
		var country: Dictionary = host.get_generator().get_country_facade().snapshot(handle)
		if not country.get("ok", false) or country.country_handle != handle:
			return false
		var projects: Dictionary
		var buildings: Dictionary
		var published := false
		for _slice in MAX_SLICES_PER_DAY:
			projects = economy.country_economy_overview(handle, "investment")
			buildings = economy.country_economy_overview(handle, "buildings")
			published = true
			for view in [projects, buildings]:
				if view.get("read_view_pending", false):
					published = false
					continue
				if not view.get("ok", false) or not view.get("committed", false) or view.get("country_handle") != handle:
					push_error("Unavailable committed producer view: %s" % str(view).left(250))
					return false
				if view.get("read_view_day", -1) != day:
					published = false
			if published:
				break
			await process_frame
		if not published or projects.current_day != day:
			push_error("Missing producer publication for %d at %d" % [handle,day])
			return false
		if projects.committed_generation != buildings.committed_generation or buildings.has_more \
				or projects.committed_generation != report.committed_generation \
				or projects.territory_cell_count != country.territory_cells.size():
			return false
		var pending := {}
		for i in projects.pending_type_indices.size():
			var t: int = projects.pending_type_indices[i]
			if _producers.has(t):
				pending[t] = projects.pending_first_ready_day[i]
		var rows := []
		for i in buildings.type_indices.size():
			var t: int = buildings.type_indices[i]
			if not _producers.has(t):
				continue
			if buildings.building_stable_ids[i] != _producers[t] or (buildings.pending_units[i] > 0) != pending.has(t):
				return false
			var row := {"id": _producers[t], "ready": pending.get(t)}
			for key in ["units", "suspended_units", "pending_units", "jobs_filled", "jobs_required", "output_per_day"]:
				row[key] = buildings[key][i]
			rows.append(row)
			pending.erase(t)
		if not pending.is_empty():
			return false
		print("AI_BUILD=" + JSON.stringify({"day":day, "handle":handle, "generation":projects.committed_generation,
			"economy_day":projects.current_day, "rows":rows, "cells":Array(country.territory_cells),
			"investment_start":report.investment_cycle_start_day, "period":report.locked_investment_cycle_days}))
	return true