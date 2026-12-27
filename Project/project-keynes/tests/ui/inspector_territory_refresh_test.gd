extends SceneTree

const Routes = preload("res://scripts/ui/game_ui/selected_cell_routes.gd")
const Daily = preload("res://scripts/game/world_runtime_daily_adapter_part2.gd")

class MapProbe:
	var country_slot_arr := PackedInt32Array([0, 1, 2, 1])
	func cell_count() -> int:
		return 4

class Host:
	const NATIVE_DIRTY_COUNTRY_STATE := 1
	const NATIVE_DIRTY_COUNTRY_TERRITORY := 2
	const NATIVE_DIRTY_COUNTRY_VISUAL_ERA := 4
	const COUNTRY_DIRTY_DIPLOMACY := 8
	const COUNTRY_DIRTY_ECONOMY := 16
	const COUNTRY_DIRTY_TECHNOLOGY := 32
	const COUNTRY_DIRTY_POLITICS := 64
	var _map := MapProbe.new()
	var _current_map = _map
	var _selected_cell := {"index": 0}
	var _runtime_ready_for_ticks := true
	var _generator = self
	var _country_worker_read_generation := 0
	var _country_worker_read_last_day := -1
	var _country_worker_read_full_snapshot_count := 0
	var _country_worker_read_patch_count := 0
	var _country_read_last_full_snapshot := false
	var _country_read_last_applied_cells := 0
	var _country_read_last_territory_changed_cells := 0
	var _country_worker_read_last_result := {}
	var _top_bar = null
	var _country_panel = null
	var _next_research_toast_poll_ms := 9223372036854775807
	var view := {}
	var rebuilds := 0
	var already_rebuilt := false
	var forced := 0
	var dirty := 0
	func _runtime_control_state() -> Dictionary:
		return {"authoritative_domain_mask": 4}
	func get_country_worker_read_view(_generation: int) -> Dictionary:
		return view
	func get_country_facade():
		return self
	func dispatch_worker_committed_view(report: Dictionary) -> void:
		Routes.apply_country_commit(self, report)
	func _queue_era_indicator_refresh() -> void:
		pass
	func refresh_selected_daily_lines(force: bool) -> Dictionary:
		forced += int(force)
		return {"rebuilt": already_rebuilt}
	func refresh_selected_panel() -> void:
		rebuilds += 1
	func _mark_country_panel_dirty(mask: int, _why: String) -> void:
		dirty = mask

func _init() -> void:
	var host := Host.new()
	var daily := Daily.new()
	var failed := false
	for full in [false, true]:
		for cell in [1, 3, 0]:
			host._map.country_slot_arr = PackedInt32Array([0, 1, 2, 1])
			var target := 0 if cell == 3 else 2
			host.view = {"ok": true, "available": true, "generation": host._country_worker_read_generation + 1,
				"full_snapshot_required": full, "changed_cells": PackedInt32Array([cell]),
				"changed_owners": PackedInt32Array([target])}
			var plane: PackedInt32Array = host._map.country_slot_arr.duplicate()
			plane[cell] = target
			host.view.full_cell_owners = plane
			host.rebuilds = 0
			host.forced = 0
			daily._consume_country_worker_read_view_if_authoritative(host)
			if host.rebuilds != int(cell != 1) or host.forced != 1 or host.dirty & Host.COUNTRY_DIRTY_DIPLOMACY == 0:
				push_error("Wrong territory refresh full=%s cell=%d rebuilds=%d" % [full, cell, host.rebuilds])
				failed = true
	host.rebuilds = 0
	Routes.apply_country_commit(host, {"changed_cells": 1})
	if host.rebuilds != 1:
		failed = true
	host.rebuilds = 0
	host.already_rebuilt = true
	Routes.apply_country_commit(host, {"changed_cells": 1})
	if host.rebuilds != 0:
		push_error("Repeated an inspector rebuild after a selection context change")
		failed = true
	host.already_rebuilt = false
	host._selected_cell.index = 9
	Routes.apply_country_commit(host, {"changed_cells": 1, "territory_affected_slots": {1: true}})
	if host.rebuilds != 1:
		push_error("Missing ownership must force a refresh")
		failed = true
	host._generator = null
	print("Inspector territory refresh failures: ", failed)
	quit(int(failed))
