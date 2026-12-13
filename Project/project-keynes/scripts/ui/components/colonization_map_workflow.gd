extends RefCounted

## Handles choosing source and target cells and getting their offers.
const ViewportProfile = preload("res://scripts/ui/viewport_profile.gd")
const MapWorkModePillScene := preload("res://scenes/ui/mobile/map_work_mode_pill.tscn")


static func sync_map_pick_pill(owner: ColonizationPlannerPanel) -> void:
	if owner == null or not owner.is_inside_tree():
		return
	var want_pill: bool = owner.visible and (owner._target_picking or owner._source_picking) \
		and ViewportProfile.is_mobile_hierarchical(owner)
	var margin := owner.get_node_or_null("Margin") as Control
	if not want_pill:
		if owner._state.map_pick_collapsed:
			owner._state.map_pick_collapsed = false
			owner.self_modulate = Color.WHITE
			owner.mouse_filter = Control.MOUSE_FILTER_STOP
			if margin != null:
				margin.visible = true
		if owner._state.map_pick_pill != null and is_instance_valid(owner._state.map_pick_pill):
			owner._state.map_pick_pill.call("dismiss", &"colonization_pick")
		return
	owner._state.map_pick_collapsed = true
	owner.self_modulate = Color(1.0, 1.0, 1.0, 0.0)
	owner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	owner.size = Vector2.ZERO
	if margin != null:
		margin.visible = false
	var pill: Control = owner._state.map_pick_pill
	if pill == null or not is_instance_valid(pill):
		var host: Node = ViewportProfile.modal_host_for(owner)
		if host == null:
			host = owner.get_parent()
		if host == null:
			return
		pill = MapWorkModePillScene.instantiate() as Control
		pill.name = "ColonizationMapPickPill"
		host.add_child(pill)
		owner._state.map_pick_pill = pill
	var prompt := "点击地图选择出发城市" if owner._source_picking else "点击地图选择开拓目的地"
	pill.call("present", {
		"id": &"colonization_pick",
		"icon_key": &"system.target",
		"prompt": prompt,
		"return_label": "回到派遣",
		"show_cancel": true,
		"on_return": func() -> void:
			if owner._source_picking:
				owner.cancel_source_selection()
			else:
				owner.cancel_target_selection(),
		"on_cancel": func() -> void:
			if owner._source_picking:
				owner.cancel_source_selection()
			else:
				owner.cancel_target_selection(),
	})


static func dismiss_map_pick_pill(owner: ColonizationPlannerPanel) -> void:
	if owner == null:
		return
	owner._state.map_pick_collapsed = false
	owner.self_modulate = Color.WHITE
	owner.mouse_filter = Control.MOUSE_FILTER_STOP
	var margin := owner.get_node_or_null("Margin") as Control
	if margin != null:
		margin.visible = true
	if owner._state.map_pick_pill != null and is_instance_valid(owner._state.map_pick_pill):
		owner._state.map_pick_pill.call("dismiss", &"colonization_pick")


static func open_source(owner: ColonizationPlannerPanel, source_cell: int, family_handle: int) -> void:
	owner.open_target(-1, 0, source_cell, family_handle)


static func _select_requested_branch(owner: ColonizationPlannerPanel) -> void:
	var source_cell := owner._source_filter
	var family_handle := owner._state.requested_house
	var target := owner._state.requested_target
	owner._state.reset_source_read()
	var row := owner._quote_row_refs.get(ColonizationPlannerPanel._quote_key({"source_cell": source_cell, "family_handle": family_handle})) as Button
	if row != null and not row.disabled:
		owner._on_reusable_quote_pressed(row)
		owner._scroll_to_pinned_family()
		owner.begin_target_selection()
		if target >= 0: owner.handle_map_cell(target)
	else:
		owner._feedback.text = "该城分支已无法派遣，请重新选择家族。"
		owner._feedback.visible = true



static func begin_target_selection(owner: ColonizationPlannerPanel) -> void:
	owner._source_picking = false
	owner._target_picking = true
	owner._update_start_enabled()
	owner._layout_left_panel()
	owner.target_selection_requested.emit()



static func cancel_target_selection(owner: ColonizationPlannerPanel) -> void:
	owner._target_picking = false
	owner._clear_pending_quote_reads(&"target")
	owner._update_start_enabled()
	owner._layout_left_panel()



static func is_target_picking(owner: ColonizationPlannerPanel) -> bool:
	return owner.visible and owner._target_picking



static func begin_source_selection(owner: ColonizationPlannerPanel) -> void:
	if owner._source_first or owner._source_picking:
		return
	owner._target_picking = false
	owner._pending_quote_reads.erase(&"target")
	owner._source_picking = true
	owner._update_start_enabled()
	owner._layout_left_panel()
	owner.source_selection_requested.emit()



static func cancel_source_selection(owner: ColonizationPlannerPanel) -> void:
	owner._source_picking = false
	owner._update_start_enabled()
	owner._layout_left_panel()



static func is_source_picking(owner: ColonizationPlannerPanel) -> bool:
	return owner.visible and owner._source_picking


## 当前这次地图点按该落到哪一步。派发界面不再要求玩家先按“选点按钮”进入模式：
## 没定出发城就落到出发城，定了出发城就落到目的地。
static func map_stage(owner: ColonizationPlannerPanel) -> StringName:
	if owner._target_picking:
		return &"target"
	if owner._source_picking:
		return &"source"
	if owner._source_first:
		return &"target"
	return &"source" if owner._source_filter < 0 else &"target"


## 地图左键点选的唯一入口：面板可见时每一步都直接吃地图点击。
## 返回 true 表示这次点按已被派发界面消费（调用方不应再打开地块档案）。
static func handle_map_cell(owner: ColonizationPlannerPanel, cell: int) -> bool:
	if not owner.visible or cell < 0:
		return false
	if owner._state.requested_house != 0 and owner._current_tab == "quotes":
		owner._state.requested_target = cell
		return true
	if owner._current_tab != "quotes":
		if not owner._target_picking and not owner._source_picking:
			# Both the nationwide list and a branch's progress shortcut keep map
			# picking alive. Validate before discarding the running list.
			return owner.try_target_cell(cell, false, owner.handle_map_cell.bind(cell))
		owner._show_quotes()
	if owner.map_stage() == &"source":
		if owner._select_source_cell(cell):
			return true
		if owner.try_target_cell(cell, true, owner.handle_map_cell.bind(cell)):
			return true
		owner._set_feedback_line("点地图上的青绿环换出发城；点可见空地改目的地。", UITokens.RISK)
		return false
	if owner.try_target_cell(cell, false, owner.handle_map_cell.bind(cell)):
		return true
	if not owner._source_first and cell != owner._source_filter and owner._select_source_cell(cell):
		owner._set_feedback_line("已把出发城改为 %s。" % owner._cell_name(owner._source_filter),
			UITokens.ARCHIVE_INK_MUTED)
		return true
	return false



static func _select_source_cell(owner: ColonizationPlannerPanel, cell: int) -> bool:
	if owner._source_city == null or cell < 0:
		return false
	var index := owner._source_city.get_item_index(cell)
	if index <= 0:
		return false
	owner._source_picking = false
	owner._source_city.select(index)
	owner._on_source_city_selected(index)
	owner._update_start_enabled()
	owner._layout_left_panel()
	return true



static func try_target_cell(owner: ColonizationPlannerPanel, cell: int, quiet: bool = false, on_read: Callable = Callable()) -> bool:
	if owner._controller == null or cell < 0:
		return false
	var family := int(owner._selected_quote.get("family_handle", 0))
	var page: Dictionary = owner._controller.get_family_colonization_quotes(cell, family, owner._source_filter, 0, 256)
	var next := on_read if on_read.is_valid() else owner.try_target_cell.bind(cell, quiet)
	if owner._await_quote_read(&"target", page, next):
		if not quiet:
			owner._set_feedback_line(EconomyStatusCopy.BUSY, UITokens.ARCHIVE_INK_MUTED)
		owner._update_start_enabled()
		return true
	if not bool(page.get("ok", false)):
		owner._update_start_enabled()
		if not quiet:
			owner._set_feedback_line(ColonizationPlannerPanel._reason_text(String(page.get("code", "colonization_target_invalid"))),
				UITokens.RISK)
		return false
	if family > 0 and int(page.get("total", 0)) <= 0:
		owner._update_start_enabled()
		var probe: Dictionary = owner._controller.get_family_colonization_quotes(cell, 0, -1, 0, 1)
		if owner._await_quote_read(&"target", probe, next):
			owner._update_start_enabled()
			return true
		if bool(probe.get("ok", false)) and int(probe.get("total", 0)) > 0:
			# 非锁定单城家族模式时，如果原选家族到不了新地块，但本国有其他城市/家族可达，
			# 自动切过去并重选推荐方案，不再把玩家卡在红字报错上。
			if not owner._source_first:
				owner._plans.preview({})
				owner._target_cell = cell
				owner._target_picking = false
				owner._source_filter = -1
				owner._directory_mode = true
				owner._selected_quote.clear()
				owner._detail_valid = false
				owner._sources_loaded = false
				owner._quotes_identity = ""
				owner._show_quotes()
				owner._update_start_enabled()
				owner._layout_left_panel()
				if not quiet:
					owner._set_feedback_line("原选家族无法到达此地，已切换至可达方案。", UITokens.ARCHIVE_INK_MUTED)
				return true
			if not quiet:
				owner._set_feedback_line("该家族当前无法从此城前往此地，请选择其他目的地。",
					UITokens.RISK)
			return false
		if not quiet:
			if not bool(probe.get("ok", false)):
				owner._set_feedback_line("该家族当前无法从此城前往此地，请选择其他目的地。",
					UITokens.RISK)
			else:
				owner._set_feedback_line(ColonizationPlannerPanel.ROUTE_BLOCKED_SHORT, UITokens.RISK,
					ColonizationPlannerPanel._reason_text("colonization_route_unreachable"))
		return false
	# The single-family probe and the full directory arrive independently.
	# Keep the selection, never the previous destination's signed payload.
	owner._detail_valid = false
	owner._start.disabled = true
	owner._clear_pending_quote_reads()
	owner._quote_preview_cache.clear()
	owner._hover_timer.stop()
	owner._hover_family = ""
	if not owner._selected_quote.is_empty():
		var selected := {"family_handle":family, "source_cell":owner._source_filter,
			"target_cell":cell, "quote_token":0}
		for field in ["display_name", "population", "prestige_level", "owned_buildings"]:
			if owner._selected_quote.has(field): selected[field] = owner._selected_quote[field]
		owner._selected_quote = selected
	owner._plans.hover_cell(-1)
	owner._plans.preview({})
	owner.route_cleared.emit()
	owner._target_cell = cell
	owner._target_picking = false
	# 从顶栏（无源城、无目标）点地图进入目的地时，切入目录模式并展示所有可达城市与家族。
	if owner._source_first and owner._source_filter < 0:
		owner._source_first = false
		owner._directory_mode = true
	owner._sources_loaded = false
	owner._quotes_identity = ""
	owner._feedback.text = ""
	if owner._state.view_expeditions_button != null:
		owner._state.view_expeditions_button.visible = false
	owner._show_quotes()
	owner._update_start_enabled()
	owner._layout_left_panel()
	return true



static func _set_feedback_line(owner: ColonizationPlannerPanel, message: String, color: Color, tooltip: String = "") -> void:
	owner._feedback.text = message
	owner._feedback.visible = not message.is_empty()
	owner._feedback.tooltip_text = tooltip if not tooltip.is_empty() else message
	owner._feedback.add_theme_color_override("font_color", color)



static func _cell_name(owner: ColonizationPlannerPanel, cell: int) -> String:
	if cell < 0:
		return "待选目的地"
	if owner._controller != null and owner._controller.has_method("dispatch_cell_display_name"):
		return String(owner._controller.dispatch_cell_display_name(cell))
	return "地块 %d" % (cell + 1)



static func _update_workflow(owner: ColonizationPlannerPanel) -> void:
	if owner._state.workflow == null:
		return
	var source := owner._source_city.text if owner._source_filter >= 0 else "待选城市"
	source = owner._plans.source_city(owner._selected_quote, source)
	var family := String(owner._selected_quote.get("display_name", "待选家族"))
	owner._state.workflow.text = "%s → %s → %s" % [source, family, owner._cell_name(owner._target_cell)]
	var waiting_for_family := owner._selected_quote.is_empty()
	if owner._current_tab == "quotes" and owner._subtitle != null and owner._target_cell >= 0:
		if owner._multi_city_directory() and owner._state.expanded_source_cell < 0:
			owner._subtitle.text = "选择出发城市"
		elif waiting_for_family:
			owner._subtitle.text = "选择要派遣的家族"
	if waiting_for_family and owner._multi_city_directory() and owner._state.expanded_source_cell < 0:
		owner._state.footer_selection.text = "点击城市查看可派遣家族"
	else:
		owner._state.footer_selection.text = "已选：%s" % family if not waiting_for_family else "点击家族确定派遣对象"
	owner._subtitle.text = owner._stage_hint()
	owner._subtitle.visible = not owner._subtitle.text.is_empty()
	# 目的地这一格显示真实地名：点地图能改，但玩家首先要能确认「现在打的是哪」。
	owner._state.target_button.text = "正在选点" if owner._target_picking else (
		owner._cell_name(owner._target_cell) if owner._target_cell >= 0 else "点地图选目的地")
	owner._state.target_button.tooltip_text = "正在选点：点地图上的任意地块，Esc 退出" \
		if owner._target_picking else "点地图上的任意地块即可改目的地"
	owner._refresh_route_stepper(source, family)
	owner._refresh_city_cards()
	owner.TargetProspect.paint(owner)
	owner._publish_planning_context()


## 地图当前在听哪一步，就用一句话说清楚，玩家不必猜“要不要先按按钮”。
static func _stage_hint(owner: ColonizationPlannerPanel) -> String:
	if owner._current_tab != "quotes":
		return ""
	if owner._source_picking:
		return "点青绿环换出发城 · Esc 退出"
	if owner._target_picking:
		return "点地图选目的地 · Esc 退出"
	if owner._source_first:
		return "点地图选目的地"
	if owner._directory_mode and owner._selected_quote.is_empty():
		return "从左侧选家族并设人数"
	if owner._source_filter < 0:
		return "点青绿环选出发城"
	if owner._selected_quote.is_empty():
		return "点地图改目的地或左侧选家族"
	return ""



static func _load_local_families(owner: ColonizationPlannerPanel, source_cell: int = -1) -> Dictionary:
	if source_cell < 0:
		source_cell = owner._source_filter
	if source_cell < 0 or owner._controller == null or not owner._controller.has_method("get_family_dispatch_candidates"):
		return {"ok": true}
	var rebuilt := {}
	var offset := 0
	while true:
		var page: Dictionary = owner._controller.get_family_dispatch_candidates(source_cell, offset, 256)
		if not bool(page.get("ok", false)):
			return page
		var handles: PackedInt64Array = page.get("family_handles", PackedInt64Array())
		for index in range(handles.size()):
			var data := {"family_handle": int(handles[index]), "source_cell": source_cell,
				"target_cell": owner._target_cell, "quote_token": 0}
			for pair in [["family_names", "display_name"], ["local_populations", "population"],
					["dispatchable_populations", "maximum_population"],
					["cash_claims", "cash_claim"], ["owned_buildings", "owned_buildings"], ["prestige_levels", "prestige_level"]]:
				var values: Variant = page.get(pair[0], [])
				if index < values.size():
					data[pair[1]] = values[index]
			# A branch may send its final resident or none at all. Only the
			# published local allowance can enable selection before a route quote.
			if not data.has("maximum_population"): data.maximum_population = 0
			rebuilt[ColonizationPlannerPanel._quote_key(data)] = data
		if not bool(page.get("has_more", false)) or handles.is_empty():
			break
		offset += handles.size()
	for key in owner._local_families.keys():
		if int(owner._local_families[key].get("source_cell", -1)) == source_cell:
			owner._local_families.erase(key)
	owner._local_families.merge(rebuilt, true)
	return {"ok": true}



static func _get_source_quotes(owner: ColonizationPlannerPanel) -> Dictionary:
	var source := -1 if owner._directory_mode else owner._source_filter
	var page: Dictionary = owner._controller.get_family_colonization_quotes(
		owner._target_cell, owner._family_filter, source, 0, 256)
	var offset := (page.get("family_handles", PackedInt64Array()) as PackedInt64Array).size()
	while bool(page.get("ok", false)) and bool(page.get("has_more", false)) and offset > 0:
		var next: Dictionary = owner._controller.get_family_colonization_quotes(
			owner._target_cell, owner._family_filter, source, offset, 256)
		if not bool(next.get("ok", false)):
			return next
		var handles: PackedInt64Array = next.get("family_handles", PackedInt64Array())
		if handles.is_empty():
			break
		for key in ["family_handles", "source_cells", "maximum_populations", "route_costs",
				"travel_days", "quote_tokens", "surnames", "surname_disambiguators",
				"caravan_populations", "source_settlement_names"]:
			if page.has(key) and next.has(key):
				var values: Variant = page[key]
				values.append_array(next[key])
				page[key] = values
		offset += handles.size()
		page["has_more"] = bool(next.get("has_more", false))
	return page



static func _show_source_families(owner: ColonizationPlannerPanel) -> void:
	owner._title.text = "家族派遣"
	if owner._source_filter < 0:
		# 顶栏入口在尚未选定目的地和出发城时切到「可派遣」，不伪造 -1 出发城，
		# 直接引导玩家点地图选目的地（左键直接消费，无需再点按钮）。
		owner._selected_quote.clear()
		owner._clear_list()
		owner._show_family_preview({})
		owner._add_note("点击地图可见陆地选择目的地", UITokens.ARCHIVE_INK_MUTED)
		owner._update_start_enabled()
		return
	if owner._source_city.item_count == 1:
		owner._source_city.add_item(owner._cell_name(owner._source_filter), owner._source_filter)
		owner._source_city.select(1)
	owner._source_city.disabled = true
	var page := owner._load_local_families()
	if not page.get("ok", false) and not page.get("fatal", false) and (page.get("read_view_pending", false) or owner._transient_query_failure(str(page.get("code", "")), page)):
		# FAMILY_CELL_SNAPSHOT is a committed read, not a colonization quote:
		# it publishes even while paused and has no quotes-ready signal.
		if owner._state.source_read == null:
			owner._set_feedback_line("正在读取出发地家族…", UITokens.ARCHIVE_INK_MUTED)
			var request := owner.get_tree().create_timer(0.12)
			owner._state.source_read = request
			request.timeout.connect(func():
				if not is_instance_valid(owner) or owner._state.source_read != request: return
				if owner.visible and owner._current_tab == "quotes" and owner._target_cell < 0:
					owner._state.source_read = null
					owner._feedback.text = ""
					owner._show_source_families(), CONNECT_ONE_SHOT)
		owner._start.disabled = true
		return
	if owner._state.source_read != null:
		owner._feedback.text = ""
		owner._state.source_read = null
	if not bool(page.get("ok", false)):
		owner._state.reset_source_read()
		owner._feedback.text = ""
		owner._selected_quote.clear()
		owner._clear_list()
		owner._add_note(String(page.get("message", "当地家族暂不可用。")), UITokens.RISK)
	else:
		var restored := owner._sync_quote_rows(owner._local_families.values(), int(owner._population.value))
		if owner._state.requested_house != 0:
			_select_requested_branch(owner)
			owner._update_start_enabled()
			return
		if not restored:
			owner._selected_quote.clear()
			owner._show_family_preview({})
	owner._update_start_enabled()



static func _quote_key(quote: Dictionary) -> String:
	return "%d:%d" % [int(quote.get("source_cell", -1)), int(quote.get("family_handle", 0))]



static func _multi_city_directory(owner: ColonizationPlannerPanel) -> bool:
	if owner == null or not owner._directory_mode:
		return false
	var seen := {}
	for row_value in owner._quote_row_refs.values():
		var row := row_value as Button
		if row == null or not is_instance_valid(row):
			continue
		var quote: Dictionary = row.get_meta("quote", {})
		if quote.is_empty():
			continue
		seen[int(quote.get("source_cell", -1))] = true
	return seen.size() > 1


static func _apply_list_filter_sort(owner: ColonizationPlannerPanel) -> void:
	if owner._current_tab != "quotes":
		return
	var added: Array = []
	for key in owner._quote_row_refs:
		if not owner._display_order.has(key):
			added.append(key)
	added.sort_custom(func(a, b) -> bool:
		var left: Dictionary = owner._quote_row_refs[a].get_meta("quote", {})
		var right: Dictionary = owner._quote_row_refs[b].get_meta("quote", {})
		return _family_before(left, right, owner._sort.selected))
	owner._display_order.append_array(added)
	var query := owner._search.text.strip_edges().to_lower()
	var sources: Array = []
	for key in owner._display_order:
		if owner._quote_row_refs.has(key):
			var quote: Dictionary = owner._quote_row_refs[key].get_meta("quote", {})
			var source := int(quote.get("source_cell", -1))
			if not sources.has(source):
				sources.append(source)
	var directory_multi := owner._directory_mode and sources.size() > 1
	var rollup := _city_rollups(owner, sources)
	sources.sort_custom(func(a, b) -> bool:
		return _city_before(owner, int(a), int(b), rollup))
	if owner._state.expanded_source_cell >= 0 and not sources.has(owner._state.expanded_source_cell):
		owner._state.expanded_source_cell = -1
	var roster := owner._plans.source_rows()
	var matches := {}
	var cities := {}
	if not query.is_empty():
		var terms := query.split(" ", false)
		for key in owner._quote_row_refs:
			var quote: Dictionary = owner._quote_row_refs[key].get_meta("quote", {})
			var source := int(quote.get("source_cell", -1))
			var words := " ".join([_city_label(owner, source), quote.get("display_name", ""), owner._plans.source_terms(key, roster)]).to_lower()
			var hit := true
			for term in terms:
				if not words.contains(term):
					hit = false
					break
			if hit:
				matches[key] = true
				cities[source] = true
		if directory_multi and cities.size() == 1:
			owner._state.expanded_source_cell = cities.keys()[0]
	_refresh_city_sort_bar(owner, directory_multi)
	_sync_family_sort_visibility(owner, directory_multi)
	if owner._search != null:
		owner._search.placeholder_text = "搜城市、家族、效果" if directory_multi else "搜家族、效果、家风"
	var child_index := 0
	for header in owner._source_headers.values():
		header.visible = false
	for source in sources:
		var source_index := owner._source_city.get_item_index(source)
		var city := owner._source_city.get_item_text(source_index) if source_index >= 0 else owner._cell_name(source)
		var city_hit := query.is_empty() or cities.has(source)
		if directory_multi:
			var header := _ensure_city_row(owner, int(source))
			_paint_city_row(owner, header, int(source), city, rollup)
			header.visible = city_hit
			if header.visible:
				owner._list.move_child(header, child_index)
				child_index += 1
		var show_families := not directory_multi or int(source) == owner._state.expanded_source_cell
		for key in owner._display_order:
			if not owner._quote_row_refs.has(key):
				continue
			var row := owner._quote_row_refs[key] as Button
			var quote: Dictionary = row.get_meta("quote", {})
			if int(quote.get("source_cell", -1)) != int(source):
				continue
			(row as ColonizationFamilyRow).show_source_branch(roster.get(key, {}))
			var family_hit := query.is_empty() or matches.has(key)
			row.visible = show_families and city_hit and family_hit
			owner._list.move_child(row, child_index)
			child_index += 1
	var focus_rows: Array[Button] = []
	for child in owner._list.get_children():
		if child is Button and child.visible and not child.disabled:
			focus_rows.append(child)
	owner._wire_row_focus(focus_rows)
	if not owner._hover_family.is_empty():
		var hovered := owner._quote_row_refs.get(owner._hover_family) as Control
		if hovered == null or not hovered.visible:
			owner._hover_family = ""
			owner._hover_timer.stop()
			owner._show_family_preview(owner._selected_quote)


static func _family_before(left: Dictionary, right: Dictionary, sort_mode: int) -> bool:
	if sort_mode <= 0:
		if int(left.get("maximum_population", 0)) != int(right.get("maximum_population", 0)):
			return int(left.get("maximum_population", 0)) > int(right.get("maximum_population", 0))
	elif sort_mode == 1:
		if int(left.get("prestige_level", 0)) != int(right.get("prestige_level", 0)):
			return int(left.get("prestige_level", 0)) > int(right.get("prestige_level", 0))
	return String(left.get("display_name", "")) < String(right.get("display_name", ""))


static func _city_before(owner: ColonizationPlannerPanel, left: int, right: int, rollup: Dictionary) -> bool:
	var mode := owner._state.city_sort_mode
	if mode == 1:
		var left_pop := int(rollup["population"].get(left, -1))
		var right_pop := int(rollup["population"].get(right, -1))
		if left_pop != right_pop:
			return left_pop > right_pop
	elif mode == 2:
		var left_people := int(rollup["dispatchable"].get(left, 0))
		var right_people := int(rollup["dispatchable"].get(right, 0))
		if left_people != right_people:
			return left_people > right_people
	var left_days := _sort_travel_days(owner, left)
	var right_days := _sort_travel_days(owner, right)
	if left_days != right_days:
		return left_days < right_days
	return left < right


static func _sort_travel_days(owner: ColonizationPlannerPanel, cell: int) -> int:
	var days := int(owner._state.source_travel_days.get(cell, 0))
	return days if days > 0 else 999999


static func _city_rollups(owner: ColonizationPlannerPanel, sources: Array) -> Dictionary:
	var dispatchable := {}
	var families := {}
	var population := {}
	var max_population := 0
	var max_dispatchable := 0
	var any_population := false
	for source in sources:
		var cell := int(source)
		var people := 0
		var count := 0
		for row_value in owner._quote_row_refs.values():
			var row := row_value as Button
			if row == null:
				continue
			var quote: Dictionary = row.get_meta("quote", {})
			if int(quote.get("source_cell", -1)) != cell:
				continue
			count += 1
			people += maxi(0, int(quote.get("maximum_population", 0)))
		dispatchable[cell] = people
		families[cell] = count
		max_dispatchable = maxi(max_dispatchable, people)
		var pop := _read_city_population(owner, cell)
		population[cell] = pop
		if pop >= 0:
			any_population = true
			max_population = maxi(max_population, pop)
	return {
		"dispatchable": dispatchable,
		"families": families,
		"population": population,
		"max_population": max_population,
		"max_dispatchable": max_dispatchable,
		"any_population": any_population,
	}


static func _read_city_population(owner: ColonizationPlannerPanel, cell: int) -> int:
	var inspector = owner._state.prospect_inspector
	if inspector == null or not inspector.has_method("population_summary"):
		return -1
	var summary: Dictionary = inspector.population_summary(cell)
	if not bool(summary.get("ok", false)) or not summary.has("population"):
		return -1
	return int(summary.get("population", -1))


static func _city_label(owner: ColonizationPlannerPanel, source: int) -> String:
	var source_index := owner._source_city.get_item_index(source)
	if source_index >= 0:
		return owner._source_city.get_item_text(source_index)
	return owner._cell_name(source)


static func _ensure_city_row(owner: ColonizationPlannerPanel, source: int) -> Button:
	var header := owner._source_headers.get(source) as Button
	if header != null and is_instance_valid(header):
		return header
	header = owner.FamilyRowScene.instantiate() as Button
	header.set_meta("source_header", true)
	header.set_meta("source_cell", source)
	header.pressed.connect(owner._on_source_filter_chip_pressed.bind(source))
	owner._list.add_child(header)
	owner._source_headers[source] = header
	return header


static func _paint_city_row(owner: ColonizationPlannerPanel, header: Button, source: int,
		city: String, rollup: Dictionary) -> void:
	var pop := int(rollup["population"].get(source, -1))
	var dispatchable := int(rollup["dispatchable"].get(source, 0))
	var family_count := int(rollup["families"].get(source, 0))
	var days := int(owner._state.source_travel_days.get(source, 0))
	var parts := PackedStringArray()
	parts.append("可派 %s 人" % UITokens.format_compact_number_cn(float(dispatchable), 0))
	if days > 0:
		parts.append("%d 日" % days)
	parts.append("%d 家" % family_count)
	var population_text := ""
	var bar := 0.0
	if pop >= 0 and int(rollup["max_population"]) > 0:
		population_text = UITokens.format_compact_number_cn(float(pop), 0)
		bar = float(pop) / float(int(rollup["max_population"]))
	elif not bool(rollup["any_population"]) and int(rollup["max_dispatchable"]) > 0:
		bar = float(dispatchable) / float(int(rollup["max_dispatchable"]))
	var expanded := owner._state.expanded_source_cell == source
	header.call("set_compact_summary", {
		"name": city,
		"population_text": population_text,
		"effect": " · ".join(parts),
		"icon": "metric.territory",
		"accent": UITokens.DOSSIER_OXBLOOD if expanded else UITokens.DOSSIER_BRASS,
		"bar_ratio": bar,
		"bar_color": UITokens.DOSSIER_VERDIGRIS,
	})
	header.custom_minimum_size.y = 44.0
	header.call("set_selected_state", expanded)


static func _sync_family_sort_visibility(owner: ColonizationPlannerPanel, directory_multi: bool) -> void:
	var show_family_sort := not directory_multi or owner._state.expanded_source_cell >= 0
	if owner._sort != null:
		owner._sort.visible = show_family_sort
	var sort_icon := owner.get_node_or_null("Margin/Root/Tools/SortIcon") as CanvasItem
	if sort_icon != null:
		sort_icon.visible = show_family_sort


static func _refresh_city_sort_bar(owner: ColonizationPlannerPanel, show_bar: bool) -> void:
	var bar := owner._state.source_filter_bar
	if bar == null:
		return
	if owner._state.source_filter_scroll != null:
		owner._state.source_filter_scroll.visible = show_bar
	bar.visible = show_bar
	if not show_bar:
		return
	if owner._state.city_sort_identity != "city-sort":
		owner._state.city_sort_identity = "city-sort"
		for child in bar.get_children():
			bar.remove_child(child)
			child.queue_free()
		_add_city_sort_chip(owner, bar, "人口", 1)
		_add_city_sort_chip(owner, bar, "路程", 0)
		_add_city_sort_chip(owner, bar, "可派", 2)
	for child in bar.get_children():
		if child is Button:
			(child as Button).set_pressed_no_signal(int(child.get_meta("city_sort", -1)) == owner._state.city_sort_mode)


static func _add_city_sort_chip(owner: ColonizationPlannerPanel, bar: BoxContainer,
		label: String, mode: int) -> void:
	var chip := UIControlParts.button()
	chip.toggle_mode = true
	chip.focus_mode = Control.FOCUS_ALL
	chip.custom_minimum_size = Vector2(0.0, 32.0)
	chip.theme_type_variation = &"PKDossierChip"
	chip.text = label
	chip.autowrap_mode = TextServer.AUTOWRAP_OFF
	chip.set_meta("city_sort", mode)
	chip.pressed.connect(owner._on_city_sort_pressed.bind(mode))
	bar.add_child(chip)
