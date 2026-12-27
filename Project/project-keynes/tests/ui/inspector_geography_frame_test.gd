extends SceneTree

const Routes = preload("res://scripts/ui/game_ui/selected_cell_routes.gd")

class Host extends Node:
	const INSPECTOR_FULL_PATCH_INTERVAL_MSEC := 750
	var _cell_panel = preload("res://scripts/ui/game_ui/selected_cell.gd").new()
	var _selected_cell := HexCell.new(0, 0)
	var _map := MapData.new(1, 1)
	var _right_panel = self
	var _inspector_view_model = self
	var _selected_fog_state := VisionSolver.FOG_VISIBLE
	var _last_cached_panel_ms := -10000
	var _selection_context := "same"
	var tab := "geography"
	var observations := 0
	var builds := 0
	var applied := 0
	var header := 0
	var rebuilt := 0
	var detail := false
	func current_tab(): return tab
	func detail_open(): return detail
	func military_workspace_open(): return false
	func observe_temperature(_cell, _day): observations += 1
	var full_revisions := 0
	func live_patch_revision(_cell, _tab, include_hashes := true):
		if include_hashes:
			full_revisions += 1
		return {}
	func _revision_selection_context(_revision): return "same"
	func build_live_patch(_cell, _tab, _include, _override, _details):
		builds += 1
		return {"category": {"seq": builds}, "header": {"seq": builds}, "tab_id": tab}
	func apply_live_patch(patch):
		if patch.has("header"): header = patch.header.seq
		if patch.has("category"): applied = patch.category.seq
	func _refresh_object_detail(_force): pass
	func _report_inspector_daily_timing(_timing, _started): pass
	func _set_inspector_trace_cell(_idx): pass
	func refresh_selected_panel(): rebuilt += 1
	func due():
		_last_cached_panel_ms = -10000
		Routes.refresh_selected_daily_lines(self, false, 7)

func _initialize():
	_run.call_deferred()

func _run():
	var h := Host.new()
	root.add_child(h)
	h._selected_cell.index = 0
	h._map.visible_arr = PackedByteArray([1])
	h._map.explored_arr = PackedByteArray([1])
	h.due()
	Routes.refresh_selected_daily_lines(h, false, 8)
	var ok := h.full_revisions == 0 and h.observations == 2 and h.builds == 1 and h.applied == 0 and h.header == 1
	h.header = 99
	await process_frame
	ok = ok and h.applied == 1 and h.header == 99 and h.observations == 2
	h.due()
	Routes.refresh_selected_daily_lines(h, true, 9)
	ok = ok and h.applied == 3
	await process_frame
	ok = ok and h.applied == 3
	h.due()
	h.tab = "market"
	await process_frame
	ok = ok and h.applied == 3
	h.due()
	ok = ok and h.applied == 5
	h.tab = "geography"
	h.detail = true
	h.due()
	ok = ok and h.applied == 6
	h.detail = false
	h.due()
	h._selected_cell = HexCell.new(0, 0)
	h._selected_cell.index = 0
	await process_frame
	ok = ok and h.applied == 6
	h.due()
	h._map.visible_arr[0] = 0
	Routes.refresh_selected_daily_lines(h, false, 10)
	ok = ok and h.rebuilt == 1
	await process_frame
	ok = ok and h.applied == 6
	h._map.visible_arr[0] = 1
	h._selected_fog_state = VisionSolver.FOG_VISIBLE
	h.due()
	h.free()
	await process_frame
	print("[geography-frame] ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
