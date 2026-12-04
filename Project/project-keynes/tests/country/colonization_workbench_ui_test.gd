extends SceneTree

class DispatchStub extends RefCounted:
	signal colonization_quotes_ready()
	var count := 8
	var quote_calls := 0
	var preview_calls := 0
	var busy := false
	var expired := false
	var revision := 0
	var removed := false
	var modern_unlocked := false
	var single_source := false
	var expedition_count := 0
	var pending_target := -1
	var preview_pending := false

	func dispatch_cell_display_name(cell: int) -> String:
		return {3: "长安", 8: "洛阳", 22: "临海新城", 24: "北方谷地"}.get(cell, "目的地")

	func get_family_expeditions(_offset: int, _limit: int) -> Dictionary:
		return {"ok": true, "total": expedition_count, "busy": busy}

	func get_family_dispatch_candidates(source: int, offset: int, limit: int) -> Dictionary:
		var handles := PackedInt64Array()
		var people := PackedInt64Array()
		var names := PackedStringArray()
		var prestige := PackedInt32Array()
		var owned := PackedInt64Array()
		var claims := PackedInt64Array()
		for i in range(offset, mini(count, offset + limit)):
			if removed and i == 0:
				continue
			handles.append(11 + i)
			people.append(6 + i if source == 3 else 20 + i)
			names.append("%s%s氏" % [dispatch_cell_display_name(source), "王" if i == 0 else "李%02d" % i])
			prestige.append(i % 6)
			owned.append(1 + i % 4)
			claims.append(1000000 * (i + 1))
		return {"ok": true, "cell_idx": source, "total": count,
			"has_more": offset + limit < count, "family_handles": handles,
			"populations": people, "family_names": names, "prestige_levels": prestige,
			"owned_buildings": owned, "cash_claims": claims}

	func get_family_dispatch_preview(handle: int, source: int) -> Dictionary:
		preview_calls += 1
		var i := handle - 11
		var branch := {"populations": 6 + i if source == 3 else 20 + i,
			"cash_claims": 1000000 * (i + 1), "owned_buildings": 1 + i % 4, "prestige_levels": i % 6}
		if preview_pending:
			return {"ok": true, "branch": branch, "read_view_pending": true,
				"traits_pending": true, "effects_pending": true,
				"behavior_rows": [],
				"traits": {"ok": false, "read_view_pending": true, "busy": true, "reason": "economy_read_view_pending"},
				"effects": {"ok": false, "read_view_pending": true, "busy": true, "reason": "economy_read_view_pending"}}
		var behavior_rows: Array = [
			{"id": "0:gathering_ground", "axis": 0, "axis_name": "投资", "name": "采集营地",
				"factor_percent": 132.0, "delta_text": "+32%", "deviation": 32.0,
				"available": true, "availability_known": true, "availability_text": "已解锁"},
			{"id": "0:early_trading_post", "axis": 0, "axis_name": "投资", "name": "早期商栈",
				"factor_percent": 105.0, "delta_text": "+5%", "deviation": 5.0,
				"available": false, "availability_known": true, "availability_text": "未解锁"},
			{"id": "0:automated_farm", "axis": 0, "axis_name": "投资", "name": "自动化农场",
				"factor_percent": 145.0, "delta_text": "+45%", "deviation": 45.0,
				"available": modern_unlocked, "availability_known": true,
				"availability_text": "已解锁" if modern_unlocked else "未解锁"},
			{"id": "3:berries", "axis": 3, "axis_name": "商品消费", "name": "浆果",
				"factor_percent": 120.0, "delta_text": "+20%", "deviation": 20.0,
				"available": true, "availability_known": true, "availability_text": "已解锁"},
		]
		var effect_tiers := PackedStringArray([
			"威望Ⅰ：该家族分支所在的本地块会持续获得以下效果：人口增长率提高6%。",
			"威望Ⅱ：该家族分支所在的本地块会持续获得以下效果：人口增长率提高12%。"])
		var frontier_tiers := PackedStringArray([
			"威望Ⅰ：该家族分支所在的本地块会持续获得以下效果：初始人口增加20。",
			"威望Ⅱ：该家族分支所在的本地块会持续获得以下效果：初始人口增加30。"])
		return {"ok": true, "behavior_rows": behavior_rows,
			"branch": branch,
			"traits": {"display_names": PackedStringArray(["采集传统", "勤劳持家"]),
				"core": PackedByteArray([1, 1]),
				"descriptions": PackedStringArray(["更倾向投资采集建筑，并优先选择相关职业。", "更倾向积累生活储备。"]),
				"behavior_selector_display_names": PackedStringArray(["采集营地", "早期商栈", "自动化农场"]),
				"owned_effect_display_names": PackedStringArray(["多子多福", "边疆开拓"]),
				"owned_effect_prestige_descriptions": [effect_tiers, frontier_tiers]},
			"effects": {"ok": true, "prestige_level": 0,
				"effect_display_names": PackedStringArray(["多子多福"]),
				"effect_current_descriptions": PackedStringArray(["当前未达威望Ⅰ。"]),
				"effect_prestige_descriptions": [effect_tiers]} }

	func get_family_colonization_quotes(target: int, family: int, source: int,
			offset: int, limit: int) -> Dictionary:
		quote_calls += 1
		if target == pending_target:
			return {"ok": false, "pending": true, "busy": true, "code": "economy_busy_retry"}
		if target == 999 or target == source:
			return {"ok": false, "code": "colonization_target_invalid"}
		if target == 55:
			return {"ok": true, "total": 0}
		var handles := PackedInt64Array()
		var cells := PackedInt32Array()
		var maximums := PackedInt64Array()
		var tokens := PackedInt64Array()
		var source_names := PackedStringArray()
		var surnames := PackedStringArray()
		var all: Array = []
		var source_cells: Array = [source] if source >= 0 else ([3] if single_source else [3, 8])
		for cell in source_cells:
			for i in range(count):
				if (family > 0 and family != 11 + i) or (removed and i == 0):
					continue
				all.append([11 + i, cell, (6 + i if cell == 3 else 20 + i) - 1])
		for i in range(offset, mini(all.size(), offset + limit)):
			var row: Array = all[i]
			handles.append(row[0])
			cells.append(row[1])
			maximums.append(row[2])
			tokens.append(target * 100000 + row[1] * 1000 + row[0] + revision * 10000000)
			source_names.append(dispatch_cell_display_name(row[1]))
			surnames.append("王" if row[0] == 11 else "李")
		return {"ok": true, "kind": "relocate" if target == 22 else "colonize", "busy": busy,
			"total": all.size(), "has_more": offset + limit < all.size(), "family_handles": handles,
			"source_cells": cells, "maximum_populations": maximums, "quote_tokens": tokens,
			"source_settlement_names": source_names, "surnames": surnames}

	func get_family_colonization_quote_detail(_token: int, _people: int) -> Dictionary:
		if expired:
			return {"ok": false, "code": "colonization_quote_expired"}
		return {"ok": true, "travel_days": 4, "busy": busy, "kit_place_buildings": true,
			"kit_building_ids": PackedInt32Array([1]), "kit_building_counts": PackedInt64Array([1]),
			"kit_building_display_names": PackedStringArray(["采集营地"]), "kit_partial": false}

class InspectorStub extends InspectorPanel:
	func close_detail(_notify: bool = true) -> void:
		pass

class ManagerStub extends GameUIManager:
	func _ready() -> void:
		pass

class CountryStub extends RefCounted:
	func cell_summary(cell: int) -> Dictionary:
		return {"ok": true, "owned": true, "country_handle": 10 if cell == 3 else 20}

class EconomyStub extends RefCounted:
	var reads := 0
	var traits_reads := 0
	var effects_reads := 0
	var modern_unlocked := false
	var snapshot_unavailable := false
	var traits_pending := false
	var effects_pending := false
	var permanent_error := false
	func family_cell_snapshot(_cell: int, _offset: int, _limit: int) -> Dictionary:
		reads += 1
		return {"ok": true, "family_handles": PackedInt64Array([11]), "populations": PackedInt64Array([6])}
	func get_family_traits(_handle: int) -> Dictionary:
		traits_reads += 1
		if traits_pending:
			return {"ok": false, "read_view_pending": true, "busy": true, "reason": "economy_read_view_pending"}
		if permanent_error:
			return {"ok": false, "reason": "family_handle_invalid"}
		return {"ok": true, "behavior_axes": PackedInt32Array([0, 0, 3, 3]),
			"behavior_selector_stable_ids": PackedStringArray([
				"gathering_ground", "automated_farm", "berries", "computer"]),
			"behavior_selector_display_names": PackedStringArray([
				"采集营地", "自动化农场", "浆果", "计算机"])}
	func building_cell_snapshot(_cell: int) -> Dictionary:
		if snapshot_unavailable:
			return {"ok": false, "pending": true}
		return {"ok": true,
			"building_type_ids": PackedStringArray(["gathering_ground", "automated_farm"]),
			"building_technology_available": PackedByteArray([1, 1 if modern_unlocked else 0])}
	func market_cell_snapshot(_cell: int) -> Dictionary:
		if snapshot_unavailable:
			return {"ok": false, "pending": true}
		return {"ok": true, "good_ids": PackedStringArray(["berries", "computer"]),
			"good_technology_available": PackedByteArray([1, 0])}
	func get_family_branch_effects(_handle: int, _cell: int) -> Dictionary:
		effects_reads += 1
		if effects_pending:
			return {"ok": false, "read_view_pending": true, "busy": true, "reason": "economy_read_view_pending"}
		if permanent_error:
			return {"ok": false, "reason": "family_branch_missing"}
		return {"ok": true}

class ControllerGuard extends PlayerController:
	var country := CountryStub.new()
	func _resolve_player_country() -> Dictionary:
		_player_country_handle = 10
		_country_facade = country
		return {"ok": true, "facade": country}

var _failures := 0

func _init() -> void:
	_run.call_deferred()

func _expect(label: String, passed: bool) -> void:
	print("[%s] %s" % ["PASS" if passed else "FAIL", label])
	if not passed:
		_failures += 1

func _make_panel(stub) -> ColonizationPlannerPanel:
	var panel := load("res://scenes/ui/colonization_planner_panel.tscn").instantiate() as ColonizationPlannerPanel
	panel.theme = load("res://assets/themes/player_session_theme.tres")
	root.add_child(panel)
	panel.set_player_controller(stub)
	return panel

func _run() -> void:
	root.content_scale_factor = 1.0
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1280, 720)
	if DisplayServer.get_name() != "headless":
		root.mode = Window.MODE_WINDOWED
		root.position = Vector2i(-32000, -32000)
	var stub := DispatchStub.new()
	var panel := _make_panel(stub)
	panel.open_source(3, 11)
	_expect("source first opens with a real branch and no fabricated quote",
		panel.visible and panel.is_target_picking() and panel._source_filter == 3
		and panel._selected_quote.family_handle == 11 and panel._selected_quote.quote_token == 0
		and stub.quote_calls == 0 and panel._start.disabled)
	_expect("source branch details are available before choosing a destination",
		panel._preview_traits.text.contains("采集传统") and panel._preview_metrics.text.contains("当地族人 6"))
	var compact_row: ColonizationFamilyRow = panel._quote_row_refs["3:11"]
	var visible_rows_copy := _visible_text(panel)
	_expect("opening screen omits hover instructions and repeated people labels",
		not visible_rows_copy.contains("悬停")
		and not visible_rows_copy.contains("至少留")
		and not visible_rows_copy.contains("家族所有")
		and visible_rows_copy.contains("可派 ")
		and not visible_rows_copy.contains("威望 ")
		and not visible_rows_copy.contains("产业 ")
		and compact_row.get_node("Margin/Line/Population").text == "6"
		and compact_row.get_node("Margin/Line/PopulationIcon") is IconBadge)
	_expect("dispatch preferences hide locked targets and keep the strongest few",
		panel._preview_preferences.text.contains("采集营地")
		and panel._state.pref_rows.row_count() == 2
		and panel._state.pref_rows.row_titles()[0].contains("采集营地")
		and panel._state.pref_rows.row_titles()[0].contains("产业投资")
		and panel._state.pref_rows.row_titles()[1].contains("浆果")
		and (panel.find_child("PrefKicker", true, false) as Label).text.contains("2 项未解锁"))
	_expect("family traits and effects show their copy instead of a bare heading",
		panel._state.trait_rows.row_count() == 2
		and panel._state.trait_rows.row_details()[0].contains("更倾向投资采集建筑"))
	_expect("owned effects that are not active yet stay listed with their unlock tier",
		panel._state.effect_rows.row_count() == 2
		and panel._state.effect_rows.row_titles()[0] == "多子多福"
		and panel._state.effect_rows.row_values()[0] == "未达威望Ⅰ"
		and panel._state.effect_rows.row_details()[0].contains("人口增长率提高6%")
		and panel._state.effect_rows.row_titles()[1] == "边疆开拓"
		and panel._state.effect_rows.row_values()[1] == "当地未生效")
	panel._population.value = 2
	_expect("invalid map targets preserve the chosen origin and family",
		not panel.try_target_cell(999) and not panel.try_target_cell(55)
		and panel.is_target_picking() and panel._selected_quote.family_handle == 11 and panel._target_cell == -1)
	# 水域在拓扑里不是可走地块，缺航道科技时整片水都表现为「没有城市能到达」。
	# 反馈栏必须点出缺的是哪一档科技，否则玩家只会以为目标非法。
	_expect("a target cut off by water names the missing navigation technology",
		panel._feedback.text.contains("水域")
		and panel._feedback.tooltip_text.contains("河运")
		and panel._feedback.tooltip_text.contains("天文导航")
		and panel._feedback.tooltip_text.contains("远洋船舶设计"))
	_expect("a native route failure message is translated instead of leaking its code",
		not ColonizationPlannerPanel._diagnostic_message("colonization_requote_required",
			"colonization_route_unreachable").begins_with("colonization_")
		and ColonizationPlannerPanel._diagnostic_message(
			"colonization_requote_required",
			"colonization_route_unreachable").contains("水域"))
	_expect("valid target continues directly to dispatch with the chosen population",
		panel.try_target_cell(22) and not panel.is_target_picking() and not panel._start.disabled
		and panel._selected_quote.family_handle == 11 and panel._source_filter == 3
		and int(panel._population.value) == 2 and panel._title.text == "迁徙")
	var sent: Array = []
	panel.start_requested.connect(func(args: Dictionary) -> void: sent.append(args))
	var before := panel._selected_quote.duplicate(true)
	var row: Button = panel._quote_row_refs.get("3:12")
	panel._on_row_preview_entered(row)
	await create_timer(0.2).timeout
	_expect("delayed hover previews another family without changing the dispatch",
		panel._preview_family == 12 and panel._selected_quote == before and int(panel._population.value) == 2)
	var reads := stub.preview_calls
	panel._on_row_preview_exited(row)
	_expect("leaving hover restores the pinned family and reuses its cache",
		panel._preview_family == 11 and stub.preview_calls == reads)
	panel._submit_selected()
	_expect("confirmation submits the pinned branch rather than the hover branch",
		sent.size() == 1 and sent[0].source_cell == 3 and sent[0].family_handle == 11
		and sent[0].target_cell == 22 and sent[0].population == 2)
	panel.begin_target_selection()
	panel.cancel_target_selection()
	_expect("canceling map selection leaves the ready dispatch intact", panel._target_cell == 22 and not panel._start.disabled)
	panel.begin_target_selection()
	stub.pending_target = 24
	_expect("an unpublished route consumes the click without changing the selected destination",
		panel.try_target_cell(24) and panel._target_cell == 22 and panel._start.disabled)
	panel.cancel_target_selection()
	stub.pending_target = -1
	stub.colonization_quotes_ready.emit()
	_expect("a route published after cancellation cannot replace the selected destination",
		panel._target_cell == 22 and not panel._start.disabled)
	panel.begin_target_selection()
	stub.pending_target = 24
	panel.try_target_cell(24)
	stub.pending_target = -1
	stub.colonization_quotes_ready.emit()
	_expect("changing the destination preserves the branch and people and updates the quote",
		panel._target_cell == 24 and panel._title.text == "开拓"
		and panel._selected_quote.family_handle == 11 and int(panel._population.value) == 2
		and int(panel._selected_quote.quote_token) != int(before.quote_token))
	var row_id: int = panel._quote_row_refs["3:11"].get_instance_id()
	panel._search.text = "李"
	panel._search.text_changed.emit("李")
	_expect("search hides summaries without changing the pinned dispatch",
		not panel._quote_row_refs["3:11"].visible and panel._selected_quote.family_handle == 11)
	panel._search.clear()
	panel._search.text_changed.emit("")
	panel._sort.select(1)
	panel._display_order.clear()
	panel._apply_list_filter_sort()
	var order := panel._display_order.duplicate()
	stub.revision += 1
	panel.refresh_visible()
	_expect("daily quote refresh keeps the chosen branch, order and control instances",
		panel._selected_quote.family_handle == 11 and panel._quote_row_refs["3:11"].get_instance_id() == row_id
		and panel._display_order == order and int(panel._population.value) == 2)
	stub.modern_unlocked = true
	panel.refresh_visible()
	_expect("technology unlock promotes the newly unlocked preference",
		panel._preview_preferences.text.contains("自动化农场")
		and panel._state.pref_rows.row_count() == 3
		and panel._state.pref_rows.row_titles()[0].contains("自动化农场")
		and (panel.find_child("PrefKicker", true, false) as Label).text.contains("1 项未解锁"))
	stub.expired = true
	panel._refresh_selected_kit()
	_expect("expired quote detail disables dispatch", panel._start.disabled)
	stub.expired = false
	stub.busy = true
	panel.refresh_visible()
	panel._refresh_selected_kit()
	_expect("settlement keeps a real quote queueable", not panel._start.disabled and panel._start.text.contains("排队"))
	stub.removed = true
	stub.busy = false
	panel.refresh_visible()
	_expect("disappearing local branch clears the selection and route", panel._selected_quote.is_empty() and panel._start.disabled)
	var effect_tiers := PackedStringArray([
		"威望Ⅰ：该家族分支所在的本地块会持续获得以下效果：人口增长率提高6%。",
		"威望Ⅱ：该家族分支所在的本地块会持续获得以下效果：人口增长率提高12%。"])
	panel._paint_effect_card({"effect_display_names": PackedStringArray(["多子多福"]),
		"effect_prestige_descriptions": [effect_tiers],
		"branch_effect_names": PackedStringArray(["多子多福"]),
		"branch_read_ok": true, "branch_prestige_level": 2})
	_expect("an active effect reads its current prestige tier",
		panel._state.effect_rows.row_values()[0] == "已生效"
		and panel._state.effect_rows.row_details()[0].contains("人口增长率提高12%"))
	panel._paint_effect_card({"effect_display_names": PackedStringArray(["多子多福"]),
		"effect_prestige_descriptions": [effect_tiers],
		"branch_effect_names": PackedStringArray(["多子多福"]),
		"branch_read_ok": true, "branch_prestige_level": 0})
	_expect("an effect below its first prestige tier names the tier it needs",
		panel._state.effect_rows.row_values()[0] == "未达威望Ⅰ"
		and panel._state.effect_rows.row_details()[0].contains("威望Ⅰ")
		and panel._state.effect_rows.row_details()[0].contains("人口增长率提高6%"))
	panel.queue_free()
	await process_frame
	await _run_density_and_layout()
	await _run_manager_entrypoints()
	_run_roster_entrypoint()
	_run_controller_guard()
	await _run_pending_preview_retry()
	await _run_live_map_picking()
	print("=== colonization workbench: %d failures ===" % _failures)
	quit(0 if _failures == 0 else 1)

func _hex_cell(index: int) -> HexCell:
	var cell := HexCell.new()
	cell.index = index
	return cell


## 派发界面开着时，地图左键必须直接生效，不需要先按面板里的“选点”按钮。
func _run_live_map_picking() -> void:
	var stub := DispatchStub.new()
	var panel := _make_panel(stub)
	var manager := ManagerStub.new()
	root.add_child(manager)
	manager._colonization_panel = panel
	panel.open_target(22)
	_expect("destination entry starts on the origin step",
		panel.map_stage() == &"source" and panel._source_filter == -1 and not panel.is_source_picking())
	manager.show_cell_panel(_hex_cell(3))
	_expect("clicking a ringed city on the map sets the origin with no pick button",
		panel._source_filter == 3 and panel._target_cell == 22 and panel.map_stage() == &"target")
	var row := panel._quote_row_refs.get("3:11") as Button
	row.pressed.emit()
	_expect("origin click refreshes the local family list",
		panel._selected_quote.family_handle == 11 and not panel._start.disabled)
	manager.show_cell_panel(_hex_cell(24))
	_expect("clicking any tile after choosing a family moves the destination with no pick button",
		panel._target_cell == 24 and not panel.is_target_picking()
		and panel._selected_quote.family_handle == 11 and not panel._start.disabled)
	panel.close_panel()
	panel.queue_free()
	await process_frame

	# 还没定出发城时，点到非候选地块应改为“改目的地”，而不是静默失败。
	var retarget_panel := _make_panel(stub)
	var retarget_manager := ManagerStub.new()
	root.add_child(retarget_manager)
	retarget_manager._colonization_panel = retarget_panel
	retarget_panel.open_target(22)
	retarget_manager.show_cell_panel(_hex_cell(24))
	_expect("a non-city click before choosing an origin retargets instead of failing silently",
		retarget_panel._target_cell == 24 and retarget_panel._source_filter == -1)
	retarget_panel.close_panel()
	retarget_panel.queue_free()
	await process_frame

	# 唯一可派遣城市直接锁定，少一次点击。
	var single := DispatchStub.new()
	single.single_source = true
	var single_panel := _make_panel(single)
	single_panel.open_target(22)
	_expect("a single reachable city is locked without asking for a click",
		single_panel._source_filter == 3 and single_panel.map_stage() == &"target"
		and not single_panel._quote_row_refs.is_empty())
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	single_panel._unhandled_input(right)
	_expect("right click no longer closes the workbench because it is the map pan button",
		single_panel.visible)
	single_panel.close_panel()
	single_panel.queue_free()
	await process_frame

	# 从家族档案进来时，在途队伍不能把工作区顶到「在途」页签，否则被锁的家族根本不在列表里。
	var busy_stub := DispatchStub.new()
	busy_stub.expedition_count = 2
	var family_panel := _make_panel(busy_stub)
	var family_manager := ManagerStub.new()
	root.add_child(family_manager)
	family_manager._colonization_panel = family_panel
	family_panel.open_source(3, 11)
	_expect("family entry pins the family even while other expeditions are in flight",
		family_panel._current_tab == "quotes" and family_panel._selected_quote.family_handle == 11
		and family_panel.is_target_picking())
	family_manager.show_cell_panel(_hex_cell(22))
	_expect("family entry reaches a ready dispatch with one map click",
		family_panel._target_cell == 22 and family_panel._selected_quote.family_handle == 11
		and not family_panel._start.disabled)
	family_panel.close_panel()
	family_panel.queue_free()
	await process_frame
	manager.free()
	retarget_manager.free()
	family_manager.free()


func _run_density_and_layout() -> void:
	for count in [8, 40, 100]:
		var stub := DispatchStub.new()
		stub.count = count
		var panel := _make_panel(stub)
		panel.open_target(22)
		_expect("target-first entry requires a city and family for %d branches" % count,
			panel._selected_quote.is_empty() and panel._start.disabled and stub.preview_calls == 0)
		panel._on_source_city_selected(panel._source_city.get_item_index(3))
		_expect("summaries do not eagerly fetch %d branch dossiers" % count,
			panel._quote_row_refs.size() == count * 2 and stub.preview_calls == 0)
		var first := panel._quote_row_refs.get("3:11") as Button
		first.pressed.emit()
		var scroll := panel.get_node("%RowsScroll") as ScrollContainer
		await process_frame
		await process_frame
		var list := first.get_parent() as VBoxContainer
		var separation := list.get_theme_constant("separation")
		var row_height: float = first.size.y
		for child in list.get_children():
			if child is ColonizationFamilyRow and child.visible:
				row_height = maxf(row_height, child.size.y)
		var visible_rows := floori((scroll.size.y + separation) / (row_height + separation))
		var expected_rows := 6 if root.get_visible_rect().size.y >= 720 else 3
		_expect("source directory keeps %d complete summaries at this UI scale for %d branches" % [expected_rows, count],
			visible_rows >= expected_rows and not (panel.get_node("%Body") as BoxContainer).vertical)
		for resolution in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
			root.size = resolution
			for scale in [1.0, 1.25]:
				root.content_scale_factor = scale
				await process_frame
				await process_frame
				panel._layout_left_panel()
				await create_timer(0.2).timeout
				var rect := panel.get_global_rect()
				var start := panel._start.get_global_rect()
				var viewport := root.get_visible_rect().size
				var expected_width := roundf(viewport.x * 0.45)
				if viewport.x < UITokens.ARCHIVE_BREAKPOINT_COMPACT:
					expected_width = minf(maxf(expected_width, 560.0), viewport.x - 32.0)
				_expect("responsive workbench and footer fit %s at %s for %d families" % [resolution, scale, count],
					absf(rect.size.x - expected_width) < 1.0
					and rect.position.x == 16.0 and rect.end.y <= viewport.y - CountryActionBar.BAR_HEIGHT
					and rect.encloses(start))
				if count == 40 and OS.get_environment("PK_COLONIZATION_UI_CAPTURE") == "1" and DisplayServer.get_name() != "headless":
					var output := "res://tmp/dispatch_workbench_qa"
					DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
					await RenderingServer.frame_post_draw
					root.get_texture().get_image().save_png("%s/workbench_%dx%d_%d.png" % [output, resolution.x, resolution.y, int(scale * 100)])
		panel.queue_free()
		await process_frame
		root.content_scale_factor = 1.0
		root.size = Vector2i(1280, 720)

func _run_manager_entrypoints() -> void:
	var panel := _make_panel(DispatchStub.new())
	var manager := ManagerStub.new()
	root.add_child(manager)
	var inspector := InspectorStub.new()
	var toolbar := MapOverlayToolbar.new()
	manager._right_panel = inspector
	manager._map_overlay_toolbar = toolbar
	manager._colonization_panel = panel
	panel.closed.connect(manager._on_dispatch_closed)
	manager._on_family_colonization_requested(11, 3)
	_expect("family entry opens the workbench and suppresses ordinary UI", panel.is_target_picking() and not inspector.visible and not toolbar.visible)
	_expect("camera safe area excludes the enlarged workbench", manager.map_safe_area().position.x > panel.get_global_rect().end.x)
	manager._cancel_colonization_targeting()
	_expect("canceling target mode keeps the workbench open", panel.visible and not panel.is_target_picking() and not inspector.visible)
	panel.close_panel()
	_expect("closing dispatch restores previous ordinary UI visibility", inspector.visible and toolbar.visible)
	manager._open_colonization_target(22)
	_expect("destination entry opens the same workbench without target picking", panel.visible and not panel.is_target_picking() and panel._target_cell == 22)
	var cell := HexCell.new()
	cell.index = 24
	panel.begin_target_selection()
	manager.show_cell_panel(cell)
	_expect("map selection updates the workbench rather than reopening the Inspector", panel._target_cell == 24 and not inspector.visible)
	panel.close_panel()
	manager.free()
	inspector.free()
	toolbar.free()
	panel.queue_free()
	await process_frame

func _run_roster_entrypoint() -> void:
	var list := load("res://scenes/ui/family_list.tscn").instantiate() as FamilyList
	var dispatched: Array = []
	var details: Array = []
	list.dispatch_requested.connect(func(family: int, source: int) -> void: dispatched.append([family, source]))
	list.details_requested.connect(func(request: Dictionary) -> void: details.append(request))
	list.set_rows([{"id": "family_11", "family_handle": 11, "source_cell": 3,
		"name": "长安王氏", "can_dispatch": true}])
	var button := list._row_refs["family_11"].dispatch as Button
	button.pressed.emit()
	_expect("city roster dispatch supplies the family and actual local source without opening details",
		dispatched == [[11, 3]] and details.is_empty())
	list.update_rows([{"id": "family_11", "family_handle": 11, "source_cell": 8,
		"name": "长安王氏", "can_dispatch": false}])
	_expect("roster update disables an unavailable source on the same action button", button.disabled)
	list.free()


func _run_controller_guard() -> void:
	var controller := ControllerGuard.new()
	var economy := EconomyStub.new()
	controller._economy_facade = economy
	_expect("dispatch readers reject foreign sources before accessing family state",
		not controller.get_family_dispatch_candidates(8).get("ok", false) and economy.reads == 0)
	var preview := controller.get_family_dispatch_preview(11, 3)
	_expect("local dispatch preview keeps every family ability and reports source technology",
		preview.get("ok", false) and preview.behavior_rows.size() == 4
		and preview.behavior_rows[0].name == "采集营地"
		and preview.behavior_rows[1].name == "自动化农场"
		and not bool(preview.behavior_rows[1].available)
		and preview.behavior_rows[2].name == "浆果"
		and preview.traits.behavior_selector_display_names.size() == 4)
	economy.modern_unlocked = true
	preview = controller.get_family_dispatch_preview(11, 3)
	_expect("completed building technology updates the complete ability catalog",
		preview.behavior_rows.size() == 4 and bool(preview.behavior_rows[1].available)
		and not bool(preview.behavior_rows[3].available))
	economy.snapshot_unavailable = true
	preview = controller.get_family_dispatch_preview(11, 3)
	_expect("paused or pending snapshots still expose every family ability",
		preview.get("ok", false) and preview.behavior_rows.size() == 4
		and preview.behavior_rows[0].availability_text == "状态待确认")
	economy.snapshot_unavailable = false
	economy.traits_pending = true
	economy.effects_pending = true
	economy.traits_reads = 0
	economy.effects_reads = 0
	preview = controller.get_family_dispatch_preview(11, 3)
	_expect("pending traits and effects mark read_view_pending while subscribing both queries",
		bool(preview.get("ok", false)) and bool(preview.get("read_view_pending", false))
		and bool(preview.get("traits_pending", false)) and bool(preview.get("effects_pending", false))
		and economy.traits_reads == 1 and economy.effects_reads == 1)
	economy.traits_pending = false
	economy.effects_pending = false
	economy.permanent_error = true
	preview = controller.get_family_dispatch_preview(11, 3)
	_expect("permanent trait and effect errors do not trigger read_view_pending retry loops",
		bool(preview.get("ok", false)) and not bool(preview.get("read_view_pending", false)))
	economy.permanent_error = false
	_expect("missing family and foreign source cannot be used as dispatch origins",
		not controller.can_family_colonize_from(99, 3) and not controller.can_family_colonize_from(11, 8))
	controller.free()


func _run_pending_preview_retry() -> void:
	var stub := DispatchStub.new()
	stub.preview_pending = true
	var panel := _make_panel(stub)
	panel.open_source(3, 11)
	_expect("pending family preview is not cached and shows loading instead of none",
		panel._preview_cache.is_empty()
		and panel._pending_quote_reads.has(&"preview")
		and panel._state.preview_trait_summary.get_parsed_text().contains("读取中")
		and panel._state.preview_effect_summary.get_parsed_text().contains("读取中")
		and not panel._state.preview_trait_summary.get_parsed_text().contains("家风：无")
		and not panel._state.preview_effect_summary.get_parsed_text().contains("效果：无"))
	stub.preview_pending = false
	await create_timer(0.22).timeout
	_expect("published read view retries automatically, populates traits and effects, and caches the complete preview",
		not panel._preview_cache.is_empty()
		and not panel._pending_quote_reads.has(&"preview")
		and panel._state.preview_trait_summary.get_parsed_text().contains("采集传统")
		and panel._state.preview_effect_summary.get_parsed_text().contains("多子多福"))
	panel.queue_free()
	await process_frame


func _visible_text(node: Node) -> String:
	var parts := PackedStringArray()
	if node is Label:
		parts.append((node as Label).text)
	elif node is RichTextLabel:
		parts.append((node as RichTextLabel).get_parsed_text())
	for child in node.get_children():
		if child is CanvasItem and not (child as CanvasItem).visible:
			continue
		parts.append(_visible_text(child))
	return "\n".join(parts)
