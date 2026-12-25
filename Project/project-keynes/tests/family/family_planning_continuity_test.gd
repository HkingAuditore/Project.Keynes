extends "res://tests/country/colonization_workbench_ui_test.gd"
## Exercise the real planner and map click router with the existing quote fixture.
## A visible row alone is insufficient: the submit token must follow both axes.

class DelayedList extends DispatchStub:
	var pending_list := false
	var pending_source := false
	var dispersed := false
	func get_family_dispatch_candidates(source: int, offset: int, limit: int) -> Dictionary:
		if pending_source: return {"ok":false,"read_view_pending":true,"busy":true,"reason":"economy_read_view_pending"}
		var page := super.get_family_dispatch_candidates(source, offset, limit)
		if dispersed:
			page.populations = PackedInt64Array([101, 75, 46, 200])
			page.local_populations = PackedInt64Array([5, 1, 8, 4])
			page.dispatchable_populations = PackedInt64Array([2, 1, 0])
		return page
	func get_family_colonization_quotes(target: int, family: int, source: int, offset: int, limit: int) -> Dictionary:
		if pending_list and family == 0:
			return {"ok":false, "busy":true, "read_view_pending":true, "code":"economy_busy_retry"}
		return super.get_family_colonization_quotes(target, family, source, offset, limit)

func _run() -> void:
	root.content_scale_factor = 1.0
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(640, 360)
	var stub := DelayedList.new()
	stub.count = 10
	var panel := _make_panel(stub)
	var manager := ManagerStub.new()
	root.add_child(manager)
	manager._colonization_panel = panel
	stub.dispersed = true
	panel.open_source(3,11)
	var pill := panel._state.map_pick_pill as MapWorkModePill
	_expect("narrow window has one map prompt and one return action", pill != null and pill.is_active(&"colonization_pick")
		and pill._prompt_label.text == "选择目的地" and pill._return_button.visible and not pill._cancel_button.visible
		and not panel._state.target_button.is_visible_in_tree())
	if pill != null: pill._return_button.pressed.emit()
	_expect("return closes only map picking, not the selected branch", panel.visible and not panel.is_target_picking()
		and panel._selected_quote.get("family_handle") == 11)
	root.size = Vector2i(1280, 720)
	panel.begin_target_selection()
	var route_head := panel._state.route_block.get_parent().get_node("RouteHead") as Control
	_expect("the target step alone prompts for a destination", panel._state.target_button.is_visible_in_tree()
		and panel._state.target_button.text == "选择目的地" and not panel._subtitle.visible and not panel._start.visible and panel._start.disabled)
	_expect("a pending destination needs no empty kit section", not panel._state.route_block.visible and not route_head.visible)
	_expect("family detail heading appears once", panel._state.family_detail_toggle.text == "展开")
	panel._on_family_detail_toggled()
	_expect("fold action does not repeat the heading", panel._state.family_detail_toggle.text == "收起")
	panel._on_family_detail_toggled()
	_expect("source allowance is published, never total house minus one", panel._selected_quote.get("maximum_population") == 2 and panel._population.max_value == 2)
	_expect("source row carries the resident branch count", panel._selected_quote.get("population") == 5)
	_expect("one resident may be authorized to leave", not panel._quote_row_refs["3:12"].disabled)
	_expect("zero or missing permission cannot be inferred from household size", panel._quote_row_refs["3:13"].disabled and panel._quote_row_refs["3:14"].disabled)
	stub.dispersed = false
	stub.pending_source = true
	panel.open_source(3,11)
	_expect("cold source is pending, not a missing branch", not "无法派遣" in panel._feedback.text and panel._start.disabled)
	panel.open_source(8,15)
	stub.pending_source = false
	await create_timer(0.35).timeout
	_expect("only the latest branch is selected after publication while paused", panel._selected_quote.get("family_handle") == 15 and panel._source_filter == 8 and panel.is_target_picking())
	stub.pending_source = true
	panel.open_source(3,12)
	panel.close_panel()
	stub.pending_source = false
	await create_timer(0.35).timeout
	_expect("closed panel ignores late source publication", not panel.visible and panel._selected_quote.is_empty() and not panel.is_target_picking())
	stub.pending_source = true
	panel.open_source(3,14)
	panel.handle_map_cell(40)
	panel.handle_map_cell(41)
	_expect("pending source cannot dispatch to an unquoted target", panel._start.disabled and panel._target_cell < 0)
	stub.pending_source = false
	await create_timer(0.35).timeout
	_check_quote(panel,41,14)
	_expect("choosing a target restores the route and real command", panel._state.route_block.visible and route_head.visible
		and panel._start.visible and not panel._start.disabled)
	_expect("a confirmed destination ends the map prompt", not panel._subtitle.visible and panel._stage_hint().is_empty())
	_expect("no route disclaimer in search", not panel._search.tooltip_text.contains("不代表"))
	stub.removed = true
	panel.open_source(3,11)
	_expect("confirmed missing family cannot silently select another", panel._selected_quote.is_empty() and panel._start.disabled and "无法派遣" in panel._feedback.text)
	stub.removed = false
	panel.open_target(22)
	_test_unseen_branch(panel, stub)
	panel._on_source_city_selected(panel._source_city.get_item_index(3))
	for handle in range(11, 21):
		var row := panel._quote_row_refs.get("3:%d" % handle) as Button
		if row == null or not row.is_visible_in_tree() or row.disabled:
			_expect("available family %d in the original workbench" % handle, false)
			break
		row.pressed.emit()
		await process_frame
		_check_quote(panel, 22, handle)
	for target in range(30, 40):
		manager.show_cell_panel(_hex_cell(target))
		await process_frame
		_check_quote(panel, target, 20)
	# The quote can arrive before the same-day roster. Only the stable
	# identity is usable in that interval, never an older prestige or list.
	panel._selected_quote.placement = {"stable_id": 909, "target_cell": 39}
	panel._plans.preview_seal(panel._selected_quote)
	var seal = panel.get_node("%PreviewHouseCrest")
	_expect("signed quote keeps a single seal without the roster", seal.is_visible_in_tree()
		and not panel._state.preview_crest.visible and seal.prestige == 0)
	panel._plans.preview_seal({"source_cell":3, "family_handle":11})
	_expect("hover on another branch does not borrow a signed seal", not seal.visible)
	panel._plans.preview_seal(panel._selected_quote)
	var sent := []
	panel.start_requested.connect(func(args): sent.append(args))
	stub.pending_list = true
	manager.show_cell_panel(_hex_cell(40))
	_expect("accepted target invalidates the previous quote before the full list arrives",
		panel._target_cell == 40 and not panel._detail_valid and panel._start.disabled
		and panel._selected_quote.get("family_handle") == 20 and panel._selected_quote.get("quote_token", 0) == 0)
	_expect("loading identity does not claim an old or zero allowance", "等待报价" in panel._state.preview_origin.text)
	_expect("expired quote cannot supply identity", not seal.visible)
	panel._submit_selected()
	_expect("old target cannot be dispatched while the new target is loading", sent.is_empty())
	manager.show_cell_panel(_hex_cell(41))
	stub.pending_list = false
	stub.colonization_quotes_ready.emit()
	await process_frame
	_check_quote(panel, 41, 20)
	_test_comparison_frame(panel)
	_expect("identity repaints the new dispatch allowance", "可派 %d/" % panel._selected_quote.maximum_population in panel._state.preview_origin.text)
	panel._submit_selected()
	_expect("only the last target and its own token can be submitted",
		sent.size() == 1 and sent[0].target_cell == 41 and sent[0].quote_token == 4103020)
	panel.close_panel()
	manager.queue_free()
	panel.queue_free()
	await process_frame
	print("family planning continuity: %d failures" % _failures)
	quit(int(_failures != 0))


func _check_quote(panel: ColonizationPlannerPanel, target: int, handle: int) -> void:
	var quote := panel._selected_quote
	_expect("target %d family %d retains the matching preview and quote" % [target, handle],
		panel.is_visible_in_tree() and not panel.is_target_picking() and not panel._start.disabled
		and panel._target_cell == target and panel._preview_family == handle
		and quote.get("family_handle") == handle and quote.get("source_cell") == 3
		and quote.get("quote_token") == target * 100000 + 3000 + handle)


func _test_unseen_branch(panel: ColonizationPlannerPanel, stub: DispatchStub) -> void:
	var branch := {"family_handle":20, "prestige":2, "stable_id":99, "cell":3, "name":"长安邓氏", "city":"长安",
		"effect_keys":["family.effect.trade_sparks_industry"], "names":["以贸促工"],
		"trait_names":["制造世家"], "dispatchable":5, "build":{"rows":[{"combo":"商路织造", "provider":42}]}}
	var view := {"ok":true, "country_handle":7, "day":3, "read_view_serial":13, "branches":[branch]}
	var initial_calls := stub.preview_calls
	var key := "3:20"
	panel._search.text = "以贸促工"
	panel._apply_list_filter_sort()
	_expect("pending roster does not invent a match", not panel._quote_row_refs[key].visible)
	panel._plans.publish_registry(view)
	_expect("a late roster finds a never-previewed family without another keystroke",
		panel._quote_row_refs[key].visible and not panel._quote_row_refs["8:20"].visible)
	panel._search.text = "长安 工业 制造世家 商路织造 有协作来源 可派遣"
	panel._apply_list_filter_sort()
	_expect("source search combines city, direction, trait, cooperation and available people",
		panel._quote_row_refs[key].visible and not panel._quote_row_refs["3:11"].visible
		and panel._source_headers[3].visible and not panel._source_headers[8].visible)
	_expect("search never fetches individual dossiers or alters selection",
		stub.preview_calls == initial_calls and panel._selected_quote.is_empty() and panel._target_cell == 22)
	var match_row := panel._quote_row_refs[key] as ColonizationFamilyRow
	var crest := match_row.get_node_or_null("Margin/Line/Crest") as Control
	_expect("a never-opened branch shows its charter and crest beside the dispatch amount",
		match_row._effect.text.contains("以贸促工") and match_row._population.text.contains("可派 14")
		and crest != null and crest.visible and not match_row._icon.visible)
	var map := MapData.new(4, 4)
	var frame := MapDrawnFrame.new()
	frame.attach(map)
	frame.valid = true
	frame.day = 2
	panel.set_prospect_context(map, null)
	panel._apply_list_filter_sort()
	_expect("a newer roster cannot contaminate a previous map day", not match_row.visible)
	frame.day = 3
	panel._plans._process(0.0)
	_expect("match returns on map presentation without typing again", match_row.visible)
	var retired := view.duplicate(true)
	retired.read_view_serial = 14
	retired.branches = []
	panel._plans.publish_registry(retired)
	panel._plans.publish_registry(view)
	_expect("late same-day observation cannot restore retired crest or search result",
		not match_row.visible and match_row._icon.visible and not match_row._effect.text.contains("以贸促工"))
	frame.detach(map)
	panel.set_prospect_context(null, null)
	panel._plans.publish_registry({})
	panel._plans.publish_registry(view)
	_expect("new session may reuse earlier revisions", match_row.visible)
	panel._plans.publish_registry({})
	_expect("clearing the world removes search results", not match_row.visible)
	panel._search.clear()
	panel._apply_list_filter_sort()


func _test_comparison_frame(panel: ColonizationPlannerPanel) -> void:
	var map := MapData.new(8, 8)
	var frame := MapDrawnFrame.new()
	frame.attach(map)
	frame.day = 6
	frame.valid = true
	frame.vision_revision = 1
	map.landform_arr.resize(64)
	map.terrain_arr.resize(64)
	frame.explored.resize(64)
	frame.explored.fill(1)
	frame.visible = frame.explored.duplicate()
	panel.set_prospect_context(map, null)
	var menu = panel._plans
	var captions: Array[String] = []
	var read := func(_id, _source, _family, caption): captions.append(caption)
	menu.comparison.connect(read)
	var quote := panel._selected_quote.duplicate(true)
	var canal := {"rule_id":"canals", "combo":"联渠共耕", "provider":77, "provider_cell":42,
		"provider_cells":PackedInt32Array([42]), "provider_surname":"赵", "floodplain":true}
	quote.placement = {"stable_id":99, "target_cell":41, "day":7, "known":true,
		"manufacturing_groups":17, "potential":{"rows":[canal]}}
	var untouched := quote.duplicate(true)
	menu.preview(quote)
	_expect("future industry and provider cannot reach either comparison", not menu.placement.visible and captions.back() == "")
	frame.day = 7
	menu._process(0)
	_expect("fixed comparison follows presentation even without a fresh quote", menu.placement.visible
		and "17" in menu.placement.text and "赵氏" in captions.back())
	frame.visible[42] = 0
	frame.vision_revision += 1
	menu._process(0)
	_expect("hidden neighbor is unknown, not absent or named", "17" in menu.placement.text and "未知" in menu.placement.text
		and not "赵氏" in captions.back() and not "赵氏" in menu.placement.text and not "缺少" in menu.placement.text)
	var extra := quote.duplicate(true)
	extra.placement.potential.rows[0].provider_cells = PackedInt32Array([42, 43])
	menu.preview(extra)
	_expect("visible secondary canal preserves coverage without naming the hidden primary",
		"同区水利可覆盖" in menu.placement.text and not "赵氏" in menu.placement.text and not "赵氏" in captions.back())
	menu.preview(quote)
	frame.visible[41] = 0
	frame.vision_revision += 1
	menu._process(0)
	_expect("exploration alone reveals no current target economy", "未知" in menu.placement.text
		and not "17" in menu.placement.text and not "赵氏" in captions.back())
	_expect("the destination strip also removes live badges and stale habitat values",
		panel._state.prospect_card.visible and not panel._state.prospect_resource_badges.visible
		and not panel._state.prospect_resource_note.visible and not "适宜" in panel._state.prospect_title.text)
	var claim := quote.duplicate(true)
	claim.placement.departure = {"provider":3, "provider_cell":3, "provider_surname":"孙", "duration_days":285}
	menu.preview(claim)
	_expect("the visible departure still applies to an explored destination", "孙氏" in captions.back() and not "17" in menu.placement.text)
	frame.visible[3] = 0
	frame.vision_revision += 1
	menu._process(0)
	_expect("a hidden departure cannot contribute names or durations", not "285" in menu.placement.text and not "孙氏" in captions.back())
	menu.preview(quote)
	frame.explored[41] = 0
	frame.vision_revision += 1
	menu._process(0)
	_expect("unexplored target hides the destination strip", not panel._state.prospect_card.visible)
	_expect("unexplored target clears both captions", not menu.placement.visible and captions.back() == "")
	frame.visible.fill(1)
	frame.explored.fill(1)
	frame.vision_revision += 1
	menu._process(0)
	_expect("reacquired visibility restores only the same-day projection", menu.placement.visible and "赵氏" in captions.back())
	frame.valid = false
	menu._process(0)
	_expect("unavailable map frame clears both captions", not menu.placement.visible and captions.back() == "")
	frame.valid = true
	menu._process(0)
	_expect("visible destination recovers its details", panel._state.prospect_card.visible and "适宜" in panel._state.prospect_title.text)
	_expect("same frame restored after a display gap", menu.placement.visible and "赵氏" in captions.back())
	frame.day += 1
	menu._process(0)
	_expect("old fixed projection expires without changing the signed quote", not menu.placement.visible and captions.back() == ""
		and quote == untouched and panel._selected_quote.quote_token == 4103020)
	menu.preview({})
	menu.comparison.disconnect(read)
	frame.detach(map)
	panel.set_prospect_context(null, null)
