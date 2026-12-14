extends SceneTree

## 复现「连续派遣第二支开拓队派不出去」（2026-11-21 玩家上报）。
##
## 走玩家真实可见的路径，不碰原生经济：派发面板 -> 确认 -> 宿主回填命令结果 ->
## 玩家在地图上再点一个新的目的地 -> 再确认。每一步只断言玩家能看到/点到的东西。

var _failures := 0


class DispatchStub extends RefCounted:
	## Mimics the real controller/facade surface the panel talks to.
	var quote_calls := 0
	var expeditions: Array = []          # [{handle, target, source, family, population, state}]
	var busy := false
	var revision := 0
	var allowance := 5
	var requested_people := 0
	var roster := [11, 12]
	var stale := false

	func get_family_snapshot(handle: int) -> Dictionary:
		return {"ok":true, "stable_id":handle + 100, "family_name":"孟氏"}

	func dispatch_cell_display_name(cell: int) -> String:
		var names := {3: "长安", 8: "洛阳", 22: "临海新城", 24: "北方谷地",
			26: "西陲谷地"}
		return String(names.get(cell, "目的地"))

	func get_family_expeditions(_offset: int, _limit: int) -> Dictionary:
		var handles := PackedInt64Array()
		var families := PackedInt64Array()
		var sources := PackedInt32Array()
		var targets := PackedInt32Array()
		var populations := PackedInt64Array()
		var states := PackedInt32Array()
		var due_days := PackedInt64Array()
		var departures := PackedInt64Array()
		var costs := PackedInt32Array()
		for row in expeditions:
			handles.append(int(row["handle"]))
			families.append(int(row["family"]))
			sources.append(int(row["source"]))
			targets.append(int(row["target"]))
			populations.append(int(row["population"]))
			states.append(int(row["state"]))
			due_days.append(100)
			departures.append(90)
			costs.append(4)
		return {"ok": true, "total": expeditions.size(), "busy": busy,
			"expedition_handles": handles, "family_handles": families,
			"source_cells": sources, "target_cells": targets,
			"populations": populations, "states": states, "due_days": due_days,
			"departure_days": departures, "route_costs": costs}

	func get_family_expedition_snapshot(handle: int) -> Dictionary:
		for row in expeditions:
			if int(row["handle"]) == handle:
				return {"ok": true, "expedition_handle": handle,
					"target_cell": int(row["target"]),
					"source_cell": int(row["source"]),
					"state": int(row["state"]),
					"population": int(row["population"]),
					"route_cells": PackedInt32Array([int(row["source"]),
						int(row["target"])]),
					"route_count": 2, "due_day": 100}
		return {"ok": false, "code": "colonization_expedition_invalid"}

	func get_family_dispatch_candidates(source: int, _offset: int,
			_limit: int) -> Dictionary:
		return {"ok": true, "cell_idx": source, "total": 2, "has_more": false,
			"family_handles": PackedInt64Array([11, 12]),
			"populations": PackedInt64Array([6, 5]),
			"local_populations": PackedInt64Array([6, 5]), "dispatchable_populations": PackedInt64Array([5, 4]),
			"family_names": PackedStringArray(["长安王氏", "长安李四"]),
			"prestige_levels": PackedInt32Array([1, 0]),
			"owned_buildings": PackedInt64Array([2, 1]),
			"cash_claims": PackedInt64Array([1000000, 500000])}

	func get_family_dispatch_preview(_handle: int, _source: int) -> Dictionary:
		return {"ok": true, "behavior_rows": [{"name": "采集营地"}],
			"branch": {"populations": 6, "cash_claims": 1000000,
				"owned_buildings": 2, "prestige_levels": 1},
			"traits": {"display_names": PackedStringArray(["采集传统"]),
				"core": PackedByteArray([1]),
				"descriptions": PackedStringArray(["更倾向投资采集建筑。"]),
				"behavior_selector_display_names": PackedStringArray(["采集营地"])},
			"effects": {"effect_display_names": PackedStringArray(["产出加成"]),
				"effect_current_descriptions": PackedStringArray(["提高2%。"])}}

	func get_family_colonization_quotes(target: int, family: int, source: int,
			offset: int, limit: int) -> Dictionary:
		quote_calls += 1
		if target == 999 or target == source:
			return {"ok": false, "code": "colonization_target_invalid"}
		var handles := PackedInt64Array()
		var cells := PackedInt32Array()
		var maximums := PackedInt64Array()
		var tokens := PackedInt64Array()
		var source_names := PackedStringArray()
		var surnames := PackedStringArray()
		var all: Array = []
		var source_cells: Array = [source] if source >= 0 else [3, 8]
		for cell in source_cells:
			for family_handle in roster:
				if family > 0 and family != family_handle:
					continue
				all.append([family_handle, cell, allowance if cell == 3 else 19])
		for i in range(offset, mini(all.size(), offset + limit)):
			var row: Array = all[i]
			handles.append(row[0])
			cells.append(row[1])
			maximums.append(row[2])
			tokens.append(target * 100000 + row[1] * 1000 + row[0]
				+ revision * 10000000)
			source_names.append(dispatch_cell_display_name(row[1]))
			surnames.append("王" if row[0] == 11 else "李")
		return {"ok": true, "kind": "colonize", "busy": busy,
			"total": all.size(), "has_more": false,
			"family_handles": handles, "source_cells": cells,
			"maximum_populations": maximums, "quote_tokens": tokens,
			"source_settlement_names": source_names, "surnames": surnames}

	func get_family_colonization_quote_detail(_token: int,
			_people: int) -> Dictionary:
		requested_people = _people
		var target := (_token % 10000000) / 100000
		return {"ok": true, "travel_days": 4, "busy": busy, "quote_token":_token,
			"target_cell":target, "family_handle":_token % 1000 + int(stale),
			"source_cell":(_token / 1000) % 100, "route_cells":PackedInt32Array([(_token / 1000) % 100, target]),
			"placement":{"day":7, "target_cell":target, "known":false, "stable_id":_token % 1000 + 100},
			"kit_place_buildings": true,
			"kit_building_ids": PackedInt32Array([1]),
			"kit_building_counts": PackedInt64Array([1]),
			"kit_building_display_names": PackedStringArray(["采集营地"]),
			"kit_partial": false}


func _expect(label: String, passed: bool) -> void:
	print("  [%s] %s" % ["PASS" if passed else "FAIL", label])
	if not passed:
		_failures += 1


func _make_panel(stub) -> Control:
	var panel := load(
		"res://scenes/ui/colonization_planner_panel.tscn").instantiate() as Control
	panel.theme = load("res://assets/themes/player_session_theme.tres")
	root.add_child(panel)
	panel.set_player_controller(stub)
	return panel


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	root.content_scale_factor = 1.0
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1280, 720)
	if DisplayServer.get_name() != "headless":
		root.mode = Window.MODE_WINDOWED
		root.position = Vector2i(-32000, -32000)
	await _route_identity_case()
	await _draft_intent_case()
	await _comparison_case()
	await _inline_mode_case()
	await _worker_mode_case()
	await _roster_mode_case()
	print("=== colonization multi dispatch ui: %d failures ===" % _failures)
	quit(0 if _failures == 0 else 1)


## 内联（经济在空闲边界立刻结算）时的玩家流程：
## 派第一支 -> 面板自动切到「派遣进展」-> 玩家去地图上点第二块空地。
func _inline_mode_case() -> void:
	var stub := DispatchStub.new()
	var panel := _make_panel(stub)
	var sent: Array = []
	panel.start_requested.connect(func(args: Dictionary) -> void: sent.append(args))
	panel.open_target(22)
	_expect("the destination entry lists families for the clicked target",
		panel.visible and panel._target_cell == 22 and panel._has_quote_rows()
		and panel._current_tab == "quotes")
	var row: Button = panel._quote_row_refs.get("3:11")
	_expect("the first family row is selectable", row != null)
	_expect("opening a destination lists cities and waits for a family",
		panel._selected_quote.is_empty() and panel._start.disabled and panel._source_headers.size() >= 2)
	if row == null:
		panel.queue_free()
		return
	panel._on_reusable_quote_pressed(row)
	panel._population.value = 2
	panel._submit_selected()
	_expect("the first dispatch is submitted", sent.size() == 1
		and int(sent[0].get("target_cell", -1)) == 22)
	# 宿主真实回填：命令成功，开拓队 900 去 22。
	stub.expeditions.append({"handle": 900, "target": 22, "source": 3,
		"family": 11, "population": 2, "state": 1})
	panel.set_command_result({"ok": true, "code": "colonization_started",
		"expedition_handle": 900, "message": "Family expedition started"})
	print("[multi-ui/inline] tab_after_start=", panel._current_tab,
		" target=", panel._target_cell)
	_expect("after a start the panel stays on quotes for continuous dispatch and offers expedition shortcut",
		panel._current_tab == "quotes" and panel._state.view_expeditions_button.visible)
	# 玩家要点第二块空地：地图左键必须先到派发界面（game_ui_manager 的约定）。
	var consumed: bool = panel.handle_map_cell(24)
	print("[multi-ui/inline] map_click_24 consumed=", consumed,
		" target=", panel._target_cell, " tab=", panel._current_tab,
		" feedback=", panel._feedback.text)
	_expect("a map click on a new destination retargets the planner",
		consumed and panel._target_cell == 24)
	_expect("after retargeting the planner is back on the dispatch list",
		panel._current_tab == "quotes")
	var second_row: Button = panel._quote_row_refs.get("3:11")
	_expect("the new target offers dispatchable families again",
		second_row != null and not panel._start.disabled)
	if second_row != null:
		panel._on_reusable_quote_pressed(second_row)
		panel._population.value = 2
		panel._submit_selected()
	_expect("the second dispatch towards another target is submitted",
		sent.size() == 2 and int(sent[1].get("target_cell", -1)) == 24)
	# 新目标的报价必须是新 token，不能拿第一支队伍的旧 token 去提交。
	_expect("the second dispatch carries a quote for the new target, not a stale one",
		sent.size() == 2
		and int(sent[1].get("quote_token", 0)) != int(sent[0].get("quote_token", 0))
		and int(sent[1].get("quote_token", 0)) > 0)
	print("[multi-ui/inline] quote_calls=", stub.quote_calls,
		" second=", sent[1] if sent.size() > 1 else {})
	panel.queue_free()
	await process_frame


## 后台经济（命令排队）时的玩家流程：命令返回 colonization_queued，
## 面板留在派遣列表上，玩家直接点第二块空地再派一次。
func _worker_mode_case() -> void:
	var stub := DispatchStub.new()
	var panel := _make_panel(stub)
	var sent: Array = []
	panel.start_requested.connect(func(args: Dictionary) -> void: sent.append(args))
	panel.open_target(22)
	var row: Button = panel._quote_row_refs.get("3:11")
	if row == null:
		_expect("worker mode fixture has a family row", false)
		panel.queue_free()
		return
	panel._on_reusable_quote_pressed(row)
	panel._population.value = 2
	panel._submit_selected()
	panel.set_command_result({"ok": true, "code": "colonization_queued",
		"message": "Family expedition queued until settlement"})
	_expect("a queued dispatch keeps the planner on the dispatch list",
		panel._current_tab == "quotes")
	# 命令真结算后主线程还会回填一次真实结果
	# （country_routes.gd 的 _on_player_command_settled -> set_command_result）。
	stub.expeditions.append({"handle": 902, "target": 22, "source": 3,
		"family": 11, "population": 2, "state": 1})
	panel.set_command_result({"ok": true, "code": "colonization_started",
		"expedition_handle": 902, "message": "Family expedition started"})
	_expect("the settled receipt keeps quotes open with a shortcut to running expeditions",
		panel._current_tab == "quotes" and panel._state.view_expeditions_button.visible)
	var consumed: bool = panel.handle_map_cell(24)
	print("[multi-ui/worker] map_click_24 consumed=", consumed,
		" target=", panel._target_cell, " feedback=", panel._feedback.text)
	_expect("a queued dispatch still allows retargeting by map click",
		consumed and panel._target_cell == 24)
	var second_row: Button = panel._quote_row_refs.get("3:11")
	_expect("the second target is dispatchable after queueing",
		second_row != null and not panel._start.disabled)
	if second_row != null:
		panel._on_reusable_quote_pressed(second_row)
		panel._population.value = 2
		panel._submit_selected()
	_expect("a second queued dispatch is submitted",
		sent.size() == 2 and int(sent[1].get("target_cell", -1)) == 24)
	panel.set_command_result({"ok": true, "code": "colonization_queued", "sequence": 410})
	panel._update_start_enabled()
	panel._submit_selected()
	_expect("the pending target cannot be submitted twice", sent.size() == 2 and panel._start.disabled)
	panel.handle_map_cell(25)
	panel.set_command_result({"ok": true, "code": "colonization_queued", "sequence": 411})
	panel.set_feedback("本地报价提示", false)
	panel.handle_map_cell(26)
	panel.set_command_result({"ok": false, "code": "colonization_population_insufficient",
		"sequence": 411, "target_cell": 25, "message": "派遣人口不足"})
	_expect("late refusal remains visible without resetting target", panel._feedback.text.contains("人口不足") and panel._target_cell == 26)
	panel.set_command_result({"ok": true, "code": "STARTED", "sequence": 410, "target_cell": 24})
	_expect("out-of-order receipt requotes the next destination", panel._target_cell == 26 and panel._detail_valid and not panel._start.disabled)
	print("[multi-ui/worker] sent=", sent)
	panel.queue_free()
	await process_frame


## 顶栏「派遣」入口永远先落在全国在途列表上：那里也必须能点地图换目的地，
## 否则这个入口本身就派不出第二支队伍。
func _roster_mode_case() -> void:
	var stub := DispatchStub.new()
	stub.expeditions.append({"handle": 901, "target": 22, "source": 3,
		"family": 11, "population": 2, "state": 1})
	var panel := _make_panel(stub)
	var sent: Array = []
	panel.start_requested.connect(func(args: Dictionary) -> void: sent.append(args))
	panel.open_expeditions()
	_expect("the roster entry opens the nationwide running list",
		panel._current_tab == "expeditions" and panel._target_cell == -1)
	var consumed: bool = panel.handle_map_cell(26)
	print("[multi-ui/roster] map_click_26 consumed=", consumed,
		" target=", panel._target_cell, " tab=", panel._current_tab)
	_expect("a map click from the roster picks a destination",
		consumed and panel._target_cell == 26 and panel._current_tab == "quotes")
	_expect("the roster flow enters the city directory without preselecting a family",
		panel._directory_mode and panel._selected_quote.is_empty() and panel._start.disabled
		and panel._source_headers.size() >= 2)
	panel._select_source_cell(3)
	var row: Button = panel._quote_row_refs.get("3:11")
	_expect("picking the source city lists its dispatchable families", row != null)
	if row != null:
		panel._on_reusable_quote_pressed(row)
		_expect("the roster flow reaches a ready dispatch",
			not panel._start.disabled and panel._target_cell == 26)
		panel._population.value = 2
		panel._submit_selected()
	_expect("a dispatch from the roster entry is submitted",
		sent.size() == 1 and int(sent[0].get("target_cell", -1)) == 26)
	panel.queue_free()
	await process_frame


func _attach_drawn_map(panel: Control) -> MapData:
	var map := MapData.new(8, 8)
	var frame := MapDrawnFrame.new()
	frame.attach(map)
	frame.valid = true
	frame.day = 7
	frame.visible.resize(64)
	frame.visible.fill(1)
	frame.explored = frame.visible.duplicate()
	panel.set_prospect_context(map, null)
	return map

func _route_identity_case() -> void:
	var stub := DispatchStub.new()
	var panel := _make_panel(stub)
	var map := _attach_drawn_map(panel)
	var layer := ColonizationRouteLayer.new()
	root.add_child(layer)
	panel.planning_context_changed.connect(func(ctx: Dictionary):
		if ctx.is_empty():
			layer.clear_planning_context()
			return
		layer.set_family_overlay(ctx)
		layer.set_planning_context(ctx.sources, ctx.selected_source, ctx.target_cell))
	panel.route_requested.connect(layer.show_quote)
	panel.route_cleared.connect(layer.clear_route)
	panel.open_target(22, 11, 3)
	var first: Dictionary = panel._selected_quote.duplicate(true)
	_expect("first signed route reaches map", layer._route == PackedInt32Array([3,22]) and layer._placement.get("stable_id") == 111)
	panel._plans.activate(100003)
	_expect("changing layer alone preserves the signed projection", layer._placement.get("stable_id") == 111)
	stub.stale = true
	panel.open_target(22, 11, 8)
	_expect("same house and target with a different source drops former route before detail", not panel._detail_valid and layer._placement.is_empty() and layer._route.is_empty())
	stub.stale = false
	panel._refresh_selected_kit()
	layer.show_quote(first)
	_expect("old source response cannot overwrite a newer route", layer._route == PackedInt32Array([8,22]))
	var prior: Dictionary = panel._selected_quote.duplicate(true)
	stub.revision += 1
	panel._show_quotes()
	prior.placement.stable_id = 909
	layer.show_quote(prior)
	_expect("same-route stale token cannot overwrite renewed detail", layer._placement.get("stable_id") == 111 and panel._selected_quote.quote_token != prior.quote_token)
	var fresh: Dictionary = panel._selected_quote.duplicate(true)
	_expect("target comparison is visible on the quote page", panel._plans.placement.visible)
	panel._on_tab_selected("expeditions")
	_expect("progress hides the previous target comparison", not panel._plans.placement.visible)
	panel.set_command_result({"ok":false, "code":"unknown_rejection"})
	_expect("an unmapped rejection still warns the player", panel._feedback.visible and "无法执行" in panel._feedback.text)
	var receipt_text = preload("res://scripts/economy/economy_command_result_text.gd")
	panel.set_command_result({"ok":true, "code":"PREPARING", "message":receipt_text._colonization_result_message("PREPARING")})
	_expect("the progress row is its own acknowledgement", not panel._feedback.visible)
	panel._plans.preview(fresh)
	_expect("late comparison stays off the progress page", not panel._plans.placement.visible)
	layer.show_expedition({"route_cells":PackedInt32Array([3,24]), "route_cost":1, "due_day":3})
	layer.show_quote(fresh)
	_expect("a late valid quote cannot replace the expedition on the progress tab", layer._route == PackedInt32Array([3,24]) and layer._placement.is_empty())
	panel._on_tab_selected("quotes")
	_expect("returning restores target comparison", panel._plans.placement.visible)
	_expect("returning to planning restores the signed route", layer._route == PackedInt32Array([8,22]) and layer._placement.get("stable_id") == 111)
	stub.stale = true
	panel._refresh_selected_kit()
	_expect("loss of valid detail clears both the path and collaboration", layer._route.is_empty() and layer._placement.is_empty())
	panel.close_panel()
	layer.show_quote(first)
	_expect("late quote cannot resurrect a closed map overlay", not layer.visible and layer._route.is_empty())
	panel.queue_free()
	MapDrawnFrame.for_map(map).detach(map)
	layer.queue_free()
	await process_frame


func _draft_intent_case() -> void:
	var stub := DispatchStub.new()
	var panel := _make_panel(stub)
	var plans = panel._plans
	var sent := []
	panel.start_requested.connect(func(args: Dictionary): sent.append(args))
	panel.open_target(22, 11, 3)
	panel._population.value = 3
	plans.activate(0)
	panel.handle_map_cell(24)
	panel._population.value = 2
	plans.activate(0)
	stub.revision += 1
	plans.activate(1)
	_expect("draft restores its own population before requesting detail", panel._population.value == 3 and stub.requested_people == 3 and sent.is_empty())
	plans.rebuild()
	var popup: PopupMenu = plans.get_popup()
	_expect("one current remove action replaces duplicate add", popup.get_item_text(0) == "移除此项" and popup.get_item_id(0) != 0)
	_expect("draft list distinguishes desired counts", "3人" in popup.get_item_text(1) and "2人" in popup.get_item_text(2))
	stub.allowance = 1
	stub.revision += 1
	plans.activate(1)
	panel._submit_selected()
	plans.rebuild()
	_expect("a smaller allowance never silently downsizes a plan", sent.is_empty() and panel._start.disabled and panel._population.value == 3 and "等待人口" in popup.get_item_text(1))
	_expect("the allowance is not widened to hold an oversized plan", panel._population.max_value == 1 and panel._state.population_slider.max_value == 1)
	panel._on_max_population_pressed()
	_expect("manual downsize gets a fresh usable quote", stub.requested_people == 1 and panel._detail_valid and not panel._start.disabled)
	panel._submit_selected()
	_expect("only the explicitly edited party was sent", sent.size() == 1 and sent[0].population == 1)
	panel.set_command_result({"ok":true,"code":"colonization_queued", "sequence":912})
	plans.rebuild()
	_expect("pending is not a completed dispatch", not panel._feedback.visible and panel._start.disabled and "待出发" in popup.get_item_text(1))
	panel._on_tab_selected("expeditions")
	plans.rebuild()
	_expect("queue remains in drafts, not under another expedition", not panel._feedback.visible
		and plans.pending_here() and "待出发" in popup.get_item_text(1))
	panel._on_tab_selected("quotes")
	panel.set_command_result({"ok":false,"code":"colonization_population_insufficient", "sequence":912})
	_expect("a rejected order unlocks valid editing without losing either note", not plans.pending_here() and plans.plans.size() == 2)
	plans.rebuild()
	plans.activate(popup.get_item_id(0))
	_expect("remove only this draft without changing selection", plans.plans.size() == 1 and plans.plans[0].target == 24 and panel._target_cell == 22)
	plans.rebuild()
	_expect("a non-current plan remains selectable", popup.get_item_id(1) == 1 and "2人" in popup.get_item_text(1))
	plans.activate(99999)
	_expect("unknown menu action cannot clear notes", plans.plans.size() == 1)
	stub.allowance = 5
	plans.activate(1)
	_expect("the other draft still restores two people", panel._population.value == 2 and panel._target_cell == 24)
	stub.allowance = 1
	stub.revision += 1
	panel._show_quotes()
	_expect("a refreshed list preserves the party and blocks over-limit submission", panel._population.value == 2 and panel._start.disabled and not panel._detail_valid)
	stub.allowance = 5
	stub.revision += 1
	panel._show_quotes()
	_expect("population recovery requotes without sending", panel._population.value == 2 and panel._detail_valid and not panel._start.disabled and sent.size() == 1)
	panel.set_command_result({"ok":true,"code":"colonization_queued"})
	panel.set_command_result({"ok":true,"code":"colonization_preparing"})
	_expect("preparation clears the legacy pending target without a tutorial", not plans.pending_here() and "点地图" not in panel._feedback.text)
	panel.open_target(35, 11, 3)
	plans.activate(0)
	panel.open_target(36, 11, 3)
	plans.activate(0)
	plans.rebuild()
	_expect("matching terrain labels still identify different drafts", popup.get_item_text(2) != popup.get_item_text(3) and "36" in popup.get_item_text(2) and "37" in popup.get_item_text(3))
	stub.roster = []
	plans.activate(2)
	plans.rebuild()
	_expect("unavailable draft is removable without a quote", panel._start.disabled and popup.get_item_text(0) == "移除此项")
	plans.activate(popup.get_item_id(0))
	_expect("removing a missing branch preserves the other notes", plans.plans.size() == 2 and plans.plans[0].target == 24 and plans.plans[1].target == 36)
	panel.clear_family_drafts()
	_expect("reset also drops stale menu entries", popup.item_count == 0 and plans.plans.is_empty())
	panel.queue_free()
	await process_frame


func _comparison_case() -> void:
	var stub := DispatchStub.new()
	stub.roster = range(11, 21)
	var panel := _make_panel(stub)
	var sent: Array = []
	panel.start_requested.connect(func(args: Dictionary): sent.append(args))
	panel.open_target(22)
	for family in stub.roster:
		var row: Button = panel._quote_row_refs.get("3:%d" % family)
		if row != null: panel._on_reusable_quote_pressed(row)
		_expect("same destination, family %d" % family, row != null and panel._target_cell == 22 and panel._selected_quote.get("family_handle") == family)
	for dest in range(30, 40):
		_expect("same family, destination %d" % dest, panel.handle_map_cell(dest) and panel._target_cell == dest and panel._selected_quote.get("family_handle") == 20)
	panel._plans.activate(0)
	panel._plans.activate(0)
	_expect("one unreserved note, never a quote", panel._plans.plans.size() == 1 and not panel._plans.plans[0].has("quote_token"))
	var recycled: Dictionary = panel._selected_quote.duplicate(true)
	recycled.placement.stable_id += 1
	_expect("reused handle cannot validate a different house", not panel._plans.matches_draft(recycled, panel._selected_quote))
	recycled.erase("placement")
	_expect("a restored draft requires published identity", not panel._plans.matches_draft(recycled, panel._selected_quote))
	var contexts: Array = []
	panel.planning_context_changed.connect(func(ctx: Dictionary): contexts.append(ctx))
	panel._plans.rebuild()
	for index in [1, 2, 3, 0]:
		panel._plans.activate(100000 + index)
		_expect("layer %d retains target and house" % index, not contexts.is_empty() and contexts.back().target_cell == 39 and contexts.back().family == 20 and contexts.back().layer == index)
	var token: int = panel._selected_quote.get("quote_token", 0)
	stub.revision += 1
	panel._plans.activate(1)
	_expect("restoring a note requotes without dispatch", sent.is_empty() and panel._selected_quote.get("quote_token", 0) > token)
	var map := _attach_drawn_map(panel)
	var projected: Dictionary = panel._selected_quote.duplicate(true)
	projected.placement.departure = {"provider":12, "provider_surname":"王", "duration_days":285}
	panel._plans.preview(projected)
	_expect("known departure and unknown destination are distinct", panel._plans.placement.text.contains("王氏") and panel._plans.placement.text.contains("285") and panel._plans.placement.text.contains("未知"))
	projected.placement.erase("departure")
	panel._plans.preview(projected)
	_expect("relocation never retains the claim bonus", not panel._plans.placement.text.contains("285"))
	stub.stale = true
	panel._refresh_selected_kit()
	_expect("wrong family detail cannot replace selection", panel._start.disabled and panel._selected_quote.get("family_handle") == 20 and not panel._plans.placement.visible)
	MapDrawnFrame.for_map(map).detach(map)
	panel.queue_free()
	await process_frame
