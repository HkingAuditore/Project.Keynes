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
	owner.open_target(-1, 0, source_cell)
	var row := owner._quote_row_refs.get(ColonizationPlannerPanel._quote_key({"source_cell": source_cell, "family_handle": family_handle})) as Button
	if row != null and not row.disabled:
		owner._on_reusable_quote_pressed(row)
		owner._scroll_to_pinned_family()
		owner.begin_target_selection()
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
	if owner._current_tab != "quotes":
		if not owner._target_picking and not owner._source_picking:
			return false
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
	var family := String(owner._selected_quote.get("display_name", "待选家族"))
	owner._state.workflow.text = "%s → %s → %s" % [source, family, owner._cell_name(owner._target_cell)]
	owner._state.footer_selection.text = "已选：%s" % family if not owner._selected_quote.is_empty() else "点击家族确定派遣对象"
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
			for pair in [["family_names", "display_name"], ["populations", "population"],
					["cash_claims", "cash_claim"], ["owned_buildings", "owned_buildings"], ["prestige_levels", "prestige_level"]]:
				var values: Variant = page.get(pair[0], [])
				if index < values.size():
					data[pair[1]] = values[index]
			data["maximum_population"] = maxi(0, int(data.get("population", 0)) - 1)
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
	if not bool(page.get("ok", false)):
		owner._selected_quote.clear()
		owner._clear_list()
		owner._add_note(String(page.get("message", "当地家族暂不可用。")), UITokens.RISK)
	else:
		var restored := owner._sync_quote_rows(owner._local_families.values(), int(owner._population.value))
		if not restored:
			owner._selected_quote.clear()
			owner._show_family_preview({})
	owner._update_start_enabled()



static func _quote_key(quote: Dictionary) -> String:
	return "%d:%d" % [int(quote.get("source_cell", -1)), int(quote.get("family_handle", 0))]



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
		var sort_mode := owner._sort.selected
		if sort_mode == 0:
			var left_days := int(left.get("travel_days", 9999))
			var right_days := int(right.get("travel_days", 9999))
			if left_days != right_days:
				return left_days < right_days
			if int(left.get("maximum_population", 0)) != int(right.get("maximum_population", 0)):
				return int(left.get("maximum_population", 0)) > int(right.get("maximum_population", 0))
		elif sort_mode == 1 or sort_mode == 2:
			var field := "prestige_level" if sort_mode == 2 else "maximum_population"
			if int(left.get(field, 0)) != int(right.get(field, 0)):
				return int(left.get(field, 0)) > int(right.get(field, 0))
		return String(left.get("display_name", "")) < String(right.get("display_name", "")))
	owner._display_order.append_array(added)
	var query := owner._search.text.strip_edges().to_lower()
	var sources: Array = []
	for key in owner._display_order:
		if owner._quote_row_refs.has(key):
			var quote: Dictionary = owner._quote_row_refs[key].get_meta("quote", {})
			var source := int(quote.get("source_cell", -1))
			if not sources.has(source):
				sources.append(source)
	sources.sort_custom(func(a, b) -> bool:
		var da := int(owner._state.source_travel_days.get(int(a), 999999))
		var db := int(owner._state.source_travel_days.get(int(b), 999999))
		if da != db:
			return da < db
		return int(a) < int(b))
	if owner._state.source_filter_cell >= 0 and not sources.has(owner._state.source_filter_cell):
		owner._state.source_filter_cell = -1
	_refresh_source_filter_bar(owner, sources)
	var active_source_filter := owner._state.source_filter_cell
	var child_index := 0
	for header in owner._source_headers.values():
		header.visible = false
	for source in sources:
		var source_allowed := active_source_filter < 0 or int(source) == active_source_filter
		var source_index := owner._source_city.get_item_index(source)
		var city := owner._source_city.get_item_text(source_index) if source_index >= 0 else owner._cell_name(source)
		var header := owner._source_headers.get(source) as Label
		if header == null:
			header = Label.new()
			header.set_meta("source_header", true)
			header.theme_type_variation = &"PKDossierSectionTitle"
			header.autowrap_mode = TextServer.AUTOWRAP_OFF
			header.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			owner._list.add_child(header)
			owner._source_headers[source] = header
		var source_days := int(owner._state.source_travel_days.get(int(source), 0))
		header.text = "%s · %d 日" % [city, source_days] if source_days > 0 else city
		owner._list.move_child(header, child_index)
		child_index += 1
		for key in owner._display_order:
			if not owner._quote_row_refs.has(key):
				continue
			var row := owner._quote_row_refs[key] as Button
			var quote: Dictionary = row.get_meta("quote", {})
			if int(quote.get("source_cell", -1)) != source:
				continue
			row.visible = source_allowed and (query.is_empty() or (city + String(quote.get("display_name", ""))).to_lower().contains(query))
			header.visible = header.visible or row.visible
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


static func _refresh_source_filter_bar(owner: ColonizationPlannerPanel, sources: Array) -> void:
	var bar := owner._state.source_filter_bar
	if bar == null:
		return
	var show_bar := owner._current_tab == "quotes" and owner._directory_mode and sources.size() > 1
	if owner._state.source_filter_scroll != null:
		owner._state.source_filter_scroll.visible = show_bar
	bar.visible = show_bar
	if not show_bar:
		return
	var id_parts := PackedStringArray()
	for source in sources:
		id_parts.append("%d:%d" % [int(source), int(owner._state.source_travel_days.get(int(source), 0))])
	var identity := "|".join(id_parts)
	if identity != owner._state.source_filter_identity:
		owner._state.source_filter_identity = identity
		for child in bar.get_children():
			bar.remove_child(child)
			child.queue_free()
		_add_source_filter_chip(owner, bar, "全部", -1)
		for source in sources:
			var src_cell := int(source)
			var src_index := owner._source_city.get_item_index(src_cell)
			var city := owner._source_city.get_item_text(src_index) if src_index >= 0 else owner._cell_name(src_cell)
			var days := int(owner._state.source_travel_days.get(src_cell, 0))
			var label := "%s %d日" % [city, days] if days > 0 else city
			_add_source_filter_chip(owner, bar, label, src_cell)
	for child in bar.get_children():
		if child is Button:
			(child as Button).set_pressed_no_signal(int(child.get_meta("source_cell", -1)) == owner._state.source_filter_cell)


static func _add_source_filter_chip(owner: ColonizationPlannerPanel, bar: BoxContainer,
		label: String, source_cell: int) -> void:
	var chip := UIControlParts.button()
	chip.toggle_mode = true
	chip.focus_mode = Control.FOCUS_ALL
	chip.custom_minimum_size = Vector2(0.0, 24.0)
	chip.theme_type_variation = &"PKDossierChip"
	chip.text = label
	chip.set_meta("source_cell", source_cell)
	chip.pressed.connect(owner._on_source_filter_chip_pressed.bind(source_cell))
	bar.add_child(chip)
