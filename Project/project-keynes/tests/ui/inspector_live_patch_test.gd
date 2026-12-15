extends SceneTree


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var failures := PackedStringArray()
	var root := Control.new()
	root.size = Vector2(1280.0, 720.0)
	root.theme = load("res://assets/themes/player_ui_theme.tres") as Theme
	get_root().add_child(root)

	var top_bar := (load("res://scenes/ui/player_top_bar.tscn") as PackedScene).instantiate() as PlayerTopBar
	root.add_child(top_bar)
	top_bar.set_world_summary(60, 40, 2400, 123456)
	top_bar.update_time_state(9, 6, 18, false, 20.0)
	if top_bar._date_label.text != "10年6月18日":
		failures.append("top bar did not display the current year and calendar date")

	var panel := (load("res://scenes/ui/inspector_panel.tscn") as PackedScene).instantiate() as InspectorPanel
	root.add_child(panel)
	panel.visible = true
	await process_frame

	# 营造窗口：模型可以先于入树送达，入树后按查询身份画行；按钮可用性即能不能建。
	var deferred_workspace := (load(
		"res://scenes/ui/building_workspace.tscn") as PackedScene).instantiate() as BuildingWorkspace
	deferred_workspace.set_model(_building_workspace_model())
	root.add_child(deferred_workspace)
	await process_frame
	await process_frame
	if deferred_workspace._rows == null or deferred_workspace._rows.get_child_count() != 2:
		failures.append("building workspace lost a model supplied before entering the tree")
	else:
		var blocked_row := deferred_workspace._rows.get_child(1) as BuildingOptionRow
		if blocked_row == null or not blocked_row._build.disabled \
				or not blocked_row._meta.text.contains("缺建材"):
			failures.append("blocked construction row did not read as unbuildable")
	if deferred_workspace.get_combined_minimum_size().x > 400.0:
		failures.append("building workspace overflows the 400px detail column")
	deferred_workspace.queue_free()
	await process_frame

	var model := _make_model()
	panel.set_model_for_selection(model)
	await process_frame
	await process_frame
	var tab_spec: Array = model.get("tabs", [])
	panel.set_model_for_selection(model)
	if panel._chapter_nav.chapters.size() != tab_spec.size() \
			or panel._chapter_nav.current != "geography" \
			or not panel._chapter_nav.visible:
		failures.append("chapter index did not mirror the inspector tabs: %s" %
			[panel._chapter_nav.chapters])
	var closed_signals := [0]
	panel.detail_visibility_changed.connect(func(open: bool) -> void:
		if not open:
			closed_signals[0] += 1)
	panel.show_object_detail({
		"kind": "cohort", "name": "工人", "subtitle": "测试",
		"icon": "profession.worker", "row": {},
	})
	if panel._inspector_root.size_flags_horizontal == Control.SIZE_EXPAND_FILL:
		failures.append("open object detail still expands the dossier column")
	panel.close_detail(false)
	await process_frame
	await process_frame
	if closed_signals[0] == 0 or panel.detail_open():
		failures.append("closing object detail on cell change skipped the layout signal")
	if panel._inspector_root.size_flags_horizontal != Control.SIZE_EXPAND_FILL:
		failures.append("closed object detail did not let the dossier fill the panel")
	await process_frame
	if panel._chapter_nav.icon_only:
		failures.append("five chapter labels no longer fit the 424px dossier column")
	var kpi_specs: Array = model.get("kpis", [])
	var shown_kpis := 0
	for card_value in panel._kpi_cards:
		var kpi_card := card_value as DossierKpiCard
		if not kpi_card.visible:
			continue
		shown_kpis += 1
		if kpi_card.size.x < 90.0:
			failures.append("KPI cell is too narrow to read: %s" % kpi_card.size)
	if shown_kpis != kpi_specs.size():
		failures.append("KPI band shows %d cells for %d metrics" % [shown_kpis, kpi_specs.size()])
	if panel._kicker_label.text != "地块档案 · 区域 12, 8":
		failures.append("identity band dropped the kicker line")
	var kpi_signature := String(panel._kpi_values.get("kpi_0", ""))
	panel.apply_live_patch({"kpis": kpi_specs})
	if String(panel._kpi_values.get("kpi_0", "")) != kpi_signature:
		failures.append("unchanged KPI patch restarted the card animation")
	var live_kpis := [
		{"id": "kpi_population", "title": "人口", "kind": "count", "value": 1460.0, "caption": "4 个阶层", "icon": "summary.overview"},
		{"id": "kpi_gdp", "title": "GDP", "kind": "money", "value": 1000.0, "decimals": 0, "caption": "日均 5", "icon": &"metric.treasury"},
		{"id": "kpi_jobs", "title": "就业", "kind": "percent", "value": 0.85, "caption": "空缺 8 岗", "icon": "economy.building"},
		{"id": "kpi_satisfaction", "title": "需求满足", "kind": "percent", "value": 0.66, "caption": "勉强维持", "icon": "family.house"},
	]
	panel.apply_live_patch({"kpis": live_kpis})
	panel.apply_published_gdp({
		"id": "kpi_gdp", "title": "GDP", "kind": "money", "value": 2234.0,
		"decimals": 0, "caption": "日均 10", "icon": &"metric.treasury",
	})
	var pop_card := panel._kpi_cards[0] as DossierKpiCard
	var gdp_card := panel._kpi_cards[1] as DossierKpiCard
	if not is_equal_approx(pop_card._value, 1460.0):
		failures.append("apply_published_gdp overwrote live-patched population KPI: got %.1f" % pop_card._value)
	if not is_equal_approx(gdp_card._value, 2234.0):
		failures.append("apply_published_gdp did not update GDP KPI: got %.1f" % gdp_card._value)
	panel.apply_live_patch({"kpis": kpi_specs})
	var overview_count := panel.visible_node_count()
	var overview_patch := _make_patch("geography")
	var title_before_partial := panel._title_label.text
	panel.apply_live_patch({"tab_id": "geography"})
	if panel._title_label.text != title_before_partial:
		failures.append("live patch without header reset the dossier title")
	panel.apply_live_patch(overview_patch)
	await process_frame
	if panel.visible_node_count() != overview_count:
		failures.append("overview live patch changed inspector node count")
	if panel.current_tab() != "geography":
		failures.append("overview live patch changed current tab")
	var overview_chart := panel._chart_controls.get("overview_ecology_history") as SparklineChart
	if overview_chart == null or overview_chart.window_size != 32 \
			or not is_equal_approx(overview_chart.min_value, 0.0) \
			or not is_equal_approx(overview_chart.max_value, 1.0):
		failures.append("live patch did not preserve the chart's fixed plotting window")

	panel.select_tab("geography")
	await process_frame
	panel._scroll.scroll_vertical = 96
	var resource_scroll := panel._scroll.scroll_vertical
	var resource_count := panel.visible_node_count()
	for i in range(120):
		panel.apply_live_patch(_make_patch("geography", float(i)))
		if i % 20 == 0:
			await process_frame
	if panel.visible_node_count() != resource_count:
		failures.append("120 high-speed resource patches changed inspector node count")
	if panel.current_tab() != "geography":
		failures.append("resource live patch changed current tab")
	if panel._scroll.scroll_vertical != resource_scroll:
		failures.append("resource live patch changed scroll position")
	panel.set_model_for_selection(_make_model())
	await process_frame
	if panel.current_tab() != "geography":
		failures.append("selection refresh changed current tab")
	if panel._scroll.scroll_vertical != resource_scroll:
		failures.append("selection refresh changed scroll position")

	panel.select_tab("market")
	await process_frame
	if panel._scroll.scroll_vertical != 0:
		failures.append("tab switch did not reset scroll position")
	var market_list = panel._market_list
	var market_count := panel.visible_node_count()
	for i in range(120):
		panel.apply_live_patch(_make_patch("market", float(i)))
		if i % 20 == 0:
			await process_frame
	if panel.visible_node_count() != market_count:
		failures.append("120 market patches changed inspector node count")
	var market_refs: Dictionary = market_list._row_refs.get("market_0", {})
	if (market_refs.get("panel") as Node).has_node("Body/Details") \
			or (market_refs.get("panel") as Node).has_node("Body/Button/Header/Chevron"):
		failures.append("market row still contains nested expansion controls")
	if market_list.get_combined_minimum_size().x > panel._scroll.size.x + 0.5:
		failures.append("market list exceeds the inspector scroll width: list=%s scroll=%s" % [
			market_list.get_combined_minimum_size(), panel._scroll.size])

	panel.select_tab("population")
	await process_frame
	var cohort_list = panel._cohort_list
	var cohort_count := panel.visible_node_count()
	for i in range(120):
		panel.apply_live_patch(_make_patch("population", float(i)))
		if i % 20 == 0:
			await process_frame
	if panel.visible_node_count() != cohort_count:
		failures.append("120 population patches changed inspector node count")
	# 年度产值两格：逐次补丁只换数值，格数恒为 4，高度按两行算。
	var facts := panel._metric_controls.get("_root") as InspectorFactGrid
	if facts == null:
		failures.append("population block has no fact grid")
	else:
		if facts.fact_count() != 4:
			failures.append("population fact grid should carry 4 facts, got %d"
				% facts.fact_count())
		var gdp_fact: Dictionary = facts._facts[2]
		var per_capita_fact: Dictionary = facts._facts[3]
		if String(gdp_fact.get("id", "")) != "population_gdp" \
				or String(per_capita_fact.get("id", "")) != "population_gdp_per_capita":
			failures.append("annual output facts drifted out of the population grid")
		if String(gdp_fact.get("value", "")) != "%.2f万" % (1.24 + 119.0 * 0.01):
			failures.append("annual output fact did not track the latest patch: %s"
				% String(gdp_fact.get("value", "")))
		if absf(facts.custom_minimum_size.y - InspectorFactGrid.ROW_HEIGHT * 2.0) > 0.5:
			failures.append("4 facts should lay out as two rows, height=%s"
				% facts.custom_minimum_size.y)
		# 账本退化为未跟踪（metrics 少两格）时只换内容，不重建节点。
		# 必须提交完整 category —— 只给 metrics 会把 cohort_rows 一起抹掉，
		# 结构指纹一变就走整体重建，那不是本断言要考察的路径。
		panel.apply_live_patch({
			"tab_id": "population",
			"category": _population_category(1.0, false),
		})
		if facts.fact_count() != 2 or panel.visible_node_count() != cohort_count:
			failures.append("dropping the annual output facts rebuilt inspector nodes")
		panel.apply_live_patch(_make_patch("population", 2.0))
		if facts.fact_count() != 4 or panel.visible_node_count() != cohort_count:
			failures.append("restoring the annual output facts rebuilt inspector nodes")
	if cohort_list.get_combined_minimum_size().x > panel._scroll.size.x + 0.5:
		failures.append("population list exceeds the inspector scroll width: list=%s scroll=%s" % [
			cohort_list.get_combined_minimum_size(), panel._scroll.size])
	var cohort_refs: Dictionary = cohort_list._row_refs.get("cohort_1", {})
	if (cohort_refs.get("panel") as Node).has_node("Body/Details") \
			or (cohort_refs.get("panel") as Node).has_node("Body/Button/Header/Chevron"):
		failures.append("population row still contains nested expansion controls")
	if String((cohort_refs.get("name") as Label).text) != "工人" \
			or (cohort_refs.get("icon") as IconBadge).icon_key != "profession.worker" \
			or (cohort_refs.get("living_icon") as IconBadge).icon_key \
					!= "population.living.comfortable" \
			or cohort_refs.has("living_label"):
		failures.append("population header did not separate profession and living-standard icons")
	if cohort_refs.has("income") or cohort_refs.has("expense"):
		failures.append("population header still exposes income or expense")
	if String((cohort_refs.get("wealth") as Label).text).contains("人均") \
			or String((cohort_refs.get("net") as Label).text) != "+4":
		failures.append("population header does not present compact wealth and net values")
	var object_requests := []
	panel.object_details_requested.connect(
		func(request: Dictionary) -> void: object_requests.append(request))
	(cohort_refs.get("button") as Button).pressed.emit()
	if object_requests.size() != 1 \
			or String((object_requests[0] as Dictionary).get("kind", "")) != "cohort":
		failures.append("population row did not request the integrated object detail pane")
	else:
		var cohort_data: Dictionary = (cohort_list._row_data as Dictionary).get(
			"cohort_1", {})
		panel.show_object_detail({
			"kind": "cohort", "name": "工人", "subtitle": "阶层 · 区域 1, 1",
			"icon": "profession.worker", "accent": UITokens.ACCENT,
			"row": cohort_data,
		})
		await process_frame
		if not panel.detail_open() or not panel._detail_shell.visible \
				or panel._object_detail_dialog.title_text() != "工人":
			failures.append("cohort row did not open the embedded detail workspace")
		var detail_text := ""
		for node in panel._object_detail_dialog.find_children(
				"", "Label", true, false):
			detail_text += String((node as Label).text) + "\n"
		if not detail_text.contains("消费需求"):
			failures.append("embedded cohort detail did not include demand data")
		panel.refresh_object_detail({
			"kind": "cohort", "name": "工人", "subtitle": "阶层 · 区域 1, 1",
			"icon": "profession.worker", "accent": UITokens.ACCENT,
			"row": cohort_data.merged({"population": "99 人"}, true),
		})
		await process_frame
		var refreshed_text := ""
		for node in panel._object_detail_dialog.find_children(
				"", "Label", true, false):
			refreshed_text += String((node as Label).text) + "\n"
		for kpi_value in panel._object_detail_dialog._kpi_cards:
			if kpi_value is DossierKpiCard:
				refreshed_text += (kpi_value as DossierKpiCard).value_text() + "\n"
		if not refreshed_text.contains("99 人"):
			failures.append("object detail live refresh did not update visible facts")
		var detail_chapter_nav := panel._object_detail_dialog._chapter_nav as DossierChapterNav
		if detail_chapter_nav == null or not detail_chapter_nav.visible \
				or detail_chapter_nav.chapters.size() != 2:
			failures.append("cohort detail did not expose the two-tab DossierChapterNav")
		var detail_nav := panel._object_detail_dialog._section_nav as Control
		var operations_button := panel._object_detail_dialog._section_buttons.get(
			"operations") as Button
		if not detail_nav.visible or operations_button == null \
				or not operations_button.visible:
			failures.append("cohort detail section navigation is not interactive")
		else:
			var operations_target := panel._object_detail_dialog._section_targets.get(
				"operations") as Control
			operations_button.pressed.emit()
			await process_frame
			await process_frame
			var scroll := panel._object_detail_dialog._scroll
			var scroll_rect := scroll.get_global_rect() if scroll != null else Rect2()
			var target_rect := operations_target.get_global_rect() \
				if operations_target != null else Rect2()
			if operations_target == null or not scroll_rect.intersects(target_rect) \
					or panel._object_detail_dialog.current_chapter() != "operations":
				failures.append("cohort detail operations navigation did not reveal the section")
		# 验证物资详情卷宗双分页与实时补丁节点稳定性。
		var good_data: Dictionary = _market_category(0.0).market_rows[0]
		panel.show_object_detail({
			"kind": "good", "name": "熟制主食", "subtitle": "物资 · 区域 1, 1",
			"icon": "resource", "accent": UITokens.RESOURCE,
			"row": good_data,
		})
		await process_frame
		if panel._object_detail_dialog.title_text() != "熟制主食" \
				or panel._object_detail_dialog.current_chapter() != "overview":
			failures.append("good detail did not open on the overview chapter")
		var good_node_count := panel._object_detail_dialog.get_node("Center/Dialog/Body/Scroll/Content").get_child_count()
		for step_idx in range(30):
			panel.refresh_object_detail({
				"kind": "good", "name": "熟制主食", "subtitle": "物资 · 区域 1, 1",
				"icon": "resource", "accent": UITokens.RESOURCE,
				"row": good_data.merged({"price": "%.2f" % (1.2 + float(step_idx) * 0.05)}, true),
			})
		await process_frame
		if panel._object_detail_dialog.get_node("Center/Dialog/Body/Scroll/Content").get_child_count() != good_node_count:
			failures.append("good detail live patches rebuilt content nodes")
		# 逐单商路：表格初始化、翻页/定位信号、同 signature 补丁不重建节点。
		var trade_pages := [0]
		var trade_locates := [0]
		var trade_panel_pages := [0]
		var trade_panel_locates := [0]
		var trade_dialog := panel._object_detail_dialog
		trade_dialog.trade_orders_page_requested.connect(
			func(offset: int) -> void: trade_pages[0] = offset)
		trade_dialog.trade_order_locate_requested.connect(
			func(cell_idx: int) -> void: trade_locates[0] = cell_idx)
		panel.trade_orders_page_requested.connect(
			func(offset: int) -> void: trade_panel_pages[0] = offset)
		panel.trade_order_locate_requested.connect(
			func(cell_idx: int) -> void: trade_panel_locates[0] = cell_idx)
		var orders_model := _trade_orders_model()
		panel.show_object_detail({
			"kind": "good", "name": "熟制主食", "subtitle": "物资 · 区域 1, 1",
			"icon": "resource", "accent": UITokens.RESOURCE,
			"row": good_data, "trade_orders": orders_model,
		})
		await process_frame
		await process_frame
		if trade_dialog.trade_orders_row_count() != 2 \
				or not trade_dialog.trade_orders_hint_text().contains("最近到达") \
				or trade_dialog.trade_orders_page_text() != "1-12 / 25":
			failures.append("good detail did not render the trade order page")
		var orders_button := trade_dialog._section_buttons.get("operations") as Button
		if orders_button != null:
			orders_button.pressed.emit()
			await process_frame
			await process_frame
		var orders_table := trade_dialog._good_refs.get("orders_table") as DossierLedgerTable
		var orders_footer := trade_dialog._good_refs.get("orders_footer") as Control
		var orders_next := trade_dialog._good_refs.get("orders_next") as Button
		if orders_table == null or orders_footer == null or orders_next == null \
				or not orders_footer.visible or orders_next.disabled \
				or trade_dialog.current_chapter() != "operations":
			failures.append("trade order paging footer is not usable")
		if orders_next != null:
			orders_next.pressed.emit()
		if int(trade_pages[0]) != 12 or int(trade_panel_pages[0]) != 12:
			failures.append("trade order next page did not relay offset 12")
		if orders_table != null:
			orders_table.row_selected.emit("trade_order_101")
		if int(trade_locates[0]) != 5 or int(trade_panel_locates[0]) != 5:
			failures.append("trade order row did not relay counterpart locate")
		var orders_node_count := trade_dialog.get_node(
			"Center/Dialog/Body/Scroll/Content").get_child_count()
		for step_idx in range(30):
			panel.refresh_object_detail({
				"kind": "good", "name": "熟制主食", "subtitle": "物资 · 区域 1, 1",
				"icon": "resource", "accent": UITokens.RESOURCE,
				"row": good_data, "trade_orders": orders_model,
			})
		await process_frame
		if trade_dialog.get_node("Center/Dialog/Body/Scroll/Content").get_child_count() \
				!= orders_node_count \
				or trade_dialog.trade_orders_row_count() != 2:
			failures.append("trade order live patches rebuilt rows or nodes")
		var changed_orders := _trade_orders_model()
		changed_orders["signature"] = "sig-b"
		changed_orders["rows"] = (changed_orders["rows"] as Array).slice(0, 1)
		changed_orders["total"] = 1
		changed_orders["has_more"] = false
		changed_orders["page_label"] = "1-1 / 1"
		panel.refresh_object_detail({
			"kind": "good", "name": "熟制主食", "subtitle": "物资 · 区域 1, 1",
			"icon": "resource", "accent": UITokens.RESOURCE,
			"row": good_data, "trade_orders": changed_orders,
		})
		await process_frame
		if trade_dialog.trade_orders_row_count() != 1:
			failures.append("trade order live patch did not replace changed page rows")
		# 同身份整卷宗重建（refresh_details 回退路径）后必须重新填表。
		trade_dialog.show_details({
			"kind": "good", "name": "熟制主食", "subtitle": "物资 · 区域 1, 1",
			"icon": "resource", "accent": UITokens.RESOURCE,
			"row": good_data, "trade_orders": orders_model,
		})
		await process_frame
		if trade_dialog.trade_orders_row_count() != 2:
			failures.append("same-identity detail rebuild dropped trade order rows")
		# 验证建筑详情卷宗双分页与实时补丁节点稳定性。
		var building_data: Dictionary = _building_category(0.0).building_rows[0]
		building_data.building_type_id = "weaving"
		building_data.construction_cell = 7
		building_data.can_demolish = true
		building_data.demolition_owner = 3
		building_data.construction_option = {"building_id": "weaving", "eligible": true}
		var builds: Array[Dictionary] = []
		panel.construction_requested.connect(func(request: Dictionary): builds.append(request))
		panel.show_object_detail({
			"kind": "building", "name": "纺织工坊", "subtitle": "建筑 · 区域 1, 1",
			"icon": "building", "accent": UITokens.ACCENT,
			"row": building_data,
		})
		await process_frame
		if panel._object_detail_dialog.title_text() != "纺织工坊" \
				or panel._object_detail_dialog.current_chapter() != "overview":
			failures.append("building detail did not open on the overview chapter")
		var card: Control = panel._object_detail_dialog._building_refs.construction_card
		var build := card.get_node("Box/Header/Build") as Button
		build.pressed.emit()
		build.pressed.emit()
		if builds != [{"building_id": &"weaving", "cell_idx": 7}] or not build.disabled:
			failures.append("dossier build did not submit exactly one matching request")
		panel.set_construction_feedback("其他建筑的回执", false, "mine")
		if not build.disabled or card.get_node("Box/Feedback").visible:
			failures.append("dossier used feedback from a different building")
		panel.set_construction_feedback("已排队", true, "weaving")
		if card.get_node("Box/Feedback").visible or build.disabled or build.text != "建造" or card.get_node("Box/Header/Demolish").disabled:
			failures.append("queued construction must be silent and unlock dossier actions")
		build.pressed.emit()
		if builds.size() != 2 or builds[1] != builds[0] or not build.disabled:
			failures.append("next build must be accepted immediately after queue acknowledgement")
		panel.set_construction_feedback("建材不足", false, "weaving")
		if build.disabled or card.get_node("Box/Feedback").text != "建材不足":
			failures.append("dossier did not show rejection and release the pending button")
		building_data.construction_option = {"building_id": "weaving", "eligible": false, "reason_text": "建材不足"}
		var bld_node_count := panel._object_detail_dialog.get_node("Center/Dialog/Body/Scroll/Content").get_child_count()
		for step_idx in range(30):
			panel.refresh_object_detail({
				"kind": "building", "name": "纺织工坊", "subtitle": "建筑 · 区域 1, 1",
				"icon": "building", "accent": UITokens.ACCENT,
				"row": building_data.merged({"count": "%d 栋" % (2 + step_idx % 2)}, true),
			})
		await process_frame
		if panel._object_detail_dialog.get_node("Center/Dialog/Body/Scroll/Content").get_child_count() != bld_node_count:
			failures.append("building detail live patches rebuilt content nodes")
		build.pressed.emit()
		if not build.disabled or builds.size() != 2 or card.get_node("Box/Summary").text != "建材不足":
			failures.append("blocked quote allowed a dossier build")
		var demolish := card.get_node("Box/Header/Demolish") as Button
		if build.text != "建造" or demolish.text != "拆除":
			failures.append("unexpected dossier action labels after refresh")
		demolish.pressed.emit()
		if builds.size() != 2 or demolish.text != "确认拆除":
			failures.append("dossier demolition skipped confirmation")
		demolish.pressed.emit()
		demolish.pressed.emit()
		if builds.size() != 3 or builds[2] != {"op": "construction.demolish", "building_id": &"weaving",
				"cell_idx": 7, "owner_signature": 3}:
			failures.append("dossier did not submit a single demolition for the selected owner")
		panel.set_construction_feedback("", true, "weaving")
		card.set_row(building_data)
		demolish.pressed.emit()
		if builds.size() != 4 or builds[3] != builds[2]:
			failures.append("confirmed demolition cannot repeat immediately on the same owner")
		panel.set_construction_feedback("数量不足", false, "weaving")
		demolish.pressed.emit()
		if builds.size() != 4 or demolish.text != "确认拆除":
			failures.append("rejected demolition must require confirmation again")
		card.set_row(building_data.merged({"demolition_owner": 4}, true))
		demolish.pressed.emit()
		if builds.size() != 4:
			failures.append("demolition confirmation carried to another owner")
		card.set_row({"construction_requirements": [{"name": "原木", "text": "2 单位"}]})
		if build.visible or demolish.visible or not card.visible:
			failures.append("without permission the dossier must show materials only")
		panel._object_detail_dialog._on_chapter_selected("operations")
		await process_frame
		if panel._object_detail_dialog.current_chapter() != "operations":
			failures.append("building detail did not switch to the operations chapter")
		if not (cohort_refs.get("tax_editors", {}) as Dictionary).is_empty():
			failures.append("population row still owns tax editors after tax migration")
		panel.set_compact_detail_mode(true)
		if panel._inspector_root.visible:
			failures.append("compact detail mode did not replace the right overview")
		panel.close_detail()
		if panel.detail_open() or not panel._inspector_root.visible:
			failures.append("closing compact detail did not restore the overview")
		panel.set_compact_detail_mode(false)

	panel.select_tab("buildings")
	await process_frame
	# 建筑页签底部是营造入口纸笺：它只报目录规模，报价留给打开窗口的那次请求。
	var entry_hint := panel._construction_entry_hint
	if panel._construction_workspace == null or not is_instance_valid(entry_hint) \
			or entry_hint.text != "目录 12 项 · 按部门浏览，国库物资优先" \
			or panel._construction_workspace.visible \
			or panel.building_workspace_open():
		failures.append("inspector did not render the construction entry note")
	var construction_patch: Dictionary = _make_patch("buildings", 0.0)
	if (construction_patch.get("category", {}) as Dictionary).has("construction"):
		failures.append("building tab still quotes construction options on every tick")
	var building_list = panel._building_list
	var building_count := panel.visible_node_count()
	for i in range(40):
		panel.apply_live_patch(_make_patch("buildings", float(i)))
	await process_frame
	if panel.visible_node_count() != building_count:
		failures.append("building live patches changed inspector node count")
	if building_list.get_combined_minimum_size().x > panel._scroll.size.x + 0.5:
		failures.append("building list exceeds the inspector scroll width: list=%s scroll=%s" % [
			building_list.get_combined_minimum_size(), panel._scroll.size])
	var building_refs: Dictionary = building_list._row_refs.get("building_1", {})
	if (building_refs.get("panel") as Node).has_node("Body/Details") \
			or (building_refs.get("panel") as Node).has_node("Body/Button/Header/Chevron"):
		failures.append("building row still contains nested expansion controls")
	if String((building_refs.get("name") as Label).text) != "纺织工坊" \
			or not (building_refs.get("state_icon") as Control).visible:
		failures.append("building header did not keep a name-only title with an abnormal-state icon")

	var deferred_cohorts := (load("res://scenes/ui/cohort_list.tscn") as PackedScene).instantiate() as CohortList
	root.add_child(deferred_cohorts)
	deferred_cohorts.set_rows([])
	deferred_cohorts.update_rows(_population_category(0.0).get("cohort_rows", []))
	if deferred_cohorts._row_refs.size() != 2:
		failures.append("committed cohort rows were not created after an initially partial snapshot")
	var deferred_resources := (load("res://scenes/ui/resource_list.tscn") as PackedScene).instantiate() as ResourceList
	root.add_child(deferred_resources)
	deferred_resources.set_rows([])
	deferred_resources.update_rows(_resource_category(0.0).get("resource_rows", []))
	if deferred_resources._row_refs.size() != 18:
		failures.append("committed market rows were not created after an initially partial snapshot")

	if top_bar.get_combined_minimum_size().x > 1280.0:
		failures.append("top bar minimum width exceeds 1280px")
	if top_bar.get_combined_minimum_size().y > PlayerTopBar.BAR_HEIGHT:
		failures.append("top bar minimum height exceeds configured bar height")
	if panel.get_combined_minimum_size().x > 460.0:
		failures.append("inspector minimum width exceeds 460px: %s" % \
			panel.get_combined_minimum_size())

	var loading := (load("res://scenes/ui/world_loading_overlay.tscn") as PackedScene).instantiate() as WorldLoadingOverlay
	root.add_child(loading)
	await process_frame
	await process_frame
	if not loading.size.is_equal_approx(root.size):
		failures.append("loading overlay does not cover the full viewport")
	var loading_center := loading.get_global_rect().get_center()
	var card_center := loading._card.get_global_rect().get_center()
	if absf(loading_center.x - card_center.x) > 1.0 \
			or loading._card.get_global_rect().end.y > loading.get_global_rect().end.y - 16.0:
		failures.append("loading card is not horizontally centered inside its bottom safe area")
	loading.show_message("正在生成世界")
	loading.set_progress("physical", 0.65)
	var completed_progress := loading._progress.value
	loading.set_progress("terrain", 0.20)
	if not is_equal_approx(completed_progress, 62.0) \
			or not is_equal_approx(loading._progress.value, completed_progress):
		failures.append("loading progress regressed after an older stage update")
	if loading._stage_label.text != "生成地形和水文":
		failures.append("loading stage was not localized for players")
	loading.hide_completed()
	await create_timer(0.55).timeout
	if loading.visible:
		failures.append("loading completion animation did not release the map")

	if failures.is_empty():
		print("[inspector-live-patch] PASS")
		quit(0)
	else:
		for failure in failures:
			push_error("[inspector-live-patch] FAIL: %s" % failure)
		quit(1)


func _make_model() -> Dictionary:
	return {
		"header": {
			"kicker": "地块档案 · 区域 12, 8",
			"title": "低地 · 平原",
			"subtitle": "测试国 · 本国领土 · 临河",
		},
		"kpis": _kpis(0.0),
		"tabs": [
			{"id": "geography", "label": "地理", "icon": "geo"},
			{"id": "population", "label": "人口", "icon": "growth"},
			{"id": "families", "label": "家族", "icon": "family.house"},
			{"id": "market", "label": "市场", "icon": "resource"},
			{"id": "buildings", "label": "建筑", "icon": "building"},
		],
		"categories": {
			"geography": _geography_category(0.72),
			"population": _population_category(0.0),
			"families": {},
			"market": _market_category(0.0),
			"buildings": _building_category(0.0),
		},
	}


func _trade_orders_model() -> Dictionary:
	var rows := [
		{"id": "trade_order_101", "tooltip": "订单 #101 · 运入",
			"muted": false, "locate_cell": 5,
			"cells": {
				"dir": {"text": "运入", "color": UITokens.DOSSIER_VERDIGRIS},
				"counterpart": {"text": "洛阳", "sub": "区域 2, 1"},
				"quantity": {"text": "3 单位", "value": 3.0, "sort": 3000},
				"price": {"text": "1 → 1.5", "sort": 15000},
				"route": {"text": "剩 2 日", "value": 0.67, "sort": 2,
					"bar_color": UITokens.DOSSIER_BRASS},
				"status": {"text": "在途", "color": UITokens.DOSSIER_BRASS},
			}},
		{"id": "trade_order_102", "tooltip": "订单 #102 · 运出",
			"muted": true, "locate_cell": -1,
			"cells": {
				"dir": {"text": "运出", "color": UITokens.DOSSIER_OXBLOOD},
				"counterpart": {"text": "视野外", "sub": ""},
				"quantity": {"text": "4 单位", "value": 4.0, "sort": 4000},
				"price": {"text": "—", "sort": 0},
				"route": {"text": "今日到达", "value": 1.0, "sort": 0,
					"bar_color": UITokens.DOSSIER_VERDIGRIS},
				"status": {"text": "待收款", "color": UITokens.DOSSIER_INK_MUTED},
			}},
	]
	var rows_by_id := {}
	for row in rows:
		rows_by_id[String(row.id)] = row
	return {
		"ok": true, "pending": false,
		"rows": rows, "rows_by_id": rows_by_id,
		"total": 25, "offset": 0, "limit": 12, "has_more": true,
		"page_label": "1-12 / 25",
		"hint": "2 笔 · 7 单位 · 最近到达 第 12 天",
		"empty_text": "本地目前没有该物资的在途商队。",
		"signature": "sig-a", "sample_day": 10, "economy_generation": 7,
	}


func _make_patch(tab_id: String, step: float = 1.0) -> Dictionary:
	var category := _geography_category(step)
	match tab_id:
		"market": category = _market_category(step)
		"population": category = _population_category(step)
		"buildings": category = _building_category(step)
	return {
		"header": {
			"kicker": "地块档案 · 区域 12, 8",
			"title": "低地 · 平原",
			"subtitle": "测试国 · 本国领土 · 临河",
		},
		"kpis": _kpis(step),
		"tab_id": tab_id,
		"category": category,
	}


func _building_workspace_model() -> Dictionary:
	var rows := [
		{
			"building_id": "weaving", "type_id": 1, "name": "织造工坊",
			"icon": "economy.building.workshop", "eligible": true, "blocked": false,
			"reason_code": "ok", "reason_text": "",
			"materials_text": "木材 2.4 · 石料 1.2", "cash_required": 32000,
			"cash_text": "3.2", "market_used": 600,
			"tooltip": "织造工坊\n木材 · 需 2.4 / 国库 1.8 / 市购 0.6",
		},
		{
			"building_id": "forge", "type_id": 2, "name": "锻造工坊",
			"icon": "economy.building.workshop", "eligible": false, "blocked": true,
			"reason_code": "construction_materials_insufficient",
			"reason_text": "缺建材",
			"materials_text": "木材 2.4 · 石料 1.2", "cash_required": 0,
			"cash_text": "0", "market_used": 0,
			"tooltip": "锻造工坊\n不满足：缺建材",
		},
	]
	return {
		"available": true, "message": "", "data_pending": false,
		"cell": 12, "sector": "manufacturing", "search": "", "sort": "recommended",
		"offset": 0, "limit": 16,
		"total": rows.size(), "sector_total": rows.size(),
		"header": {"kicker": "建造目录", "title": "新建建筑",
			"subtitle": "低地 · 平原 · 国库出资，缺料市购"},
		"sectors": [
			{"id": "manufacturing", "label": "制造", "count": 2,
				"icon": "economy.building.factory", "question": "制造 · 2 项可建造",
				"selected": true},
		],
		"sorts": [
			{"id": "recommended", "label": "推荐", "selected": true,
				"tooltip": "可建优先，再按估算毛利/日从高到低"},
			{"id": "cost", "label": "造价", "selected": false,
				"tooltip": "可建优先，再按现金支出从低到高"},
			{"id": "newest", "label": "最新", "selected": false,
				"tooltip": "可建优先，再按生产成熟度从新到旧"},
		],
		"items": rows,
		"page_label": "1–2 / 2",
		"query": {"sector": "manufacturing", "search": "", "sort": "recommended",
			"offset": 0},
	}


func _kpis(step: float) -> Array:
	return [
		{"id": "kpi_population", "title": "人口", "kind": "count", "value": 1200.0 + step, "caption": "4 个阶层", "icon": "summary.overview"},
		{"id": "kpi_food", "title": "粮食保障", "kind": "percent", "value": 0.92, "caption": "承载 1500 人", "icon": "economy.crop"},
		{"id": "kpi_jobs", "title": "就业", "kind": "percent", "value": 0.8, "caption": "空缺 12 岗", "icon": "economy.building"},
		{"id": "kpi_satisfaction", "title": "需求满足", "kind": "percent", "value": 0.55, "caption": "生计困难", "tone": "risk", "icon": "family.house"},
	]


func _overview_category(value: float) -> Dictionary:
	return {
		"insights": [
			{"id": "overview_passage", "text": "陆路可通 · 移动成本 1", "accent": UITokens.GOOD, "icon": "target"},
			{"id": "overview_resource", "text": "主要资源 · 木材", "accent": UITokens.RESOURCE, "icon": "resource"},
		],
		"metrics": [
			{"id": "overview_surface", "title": "地表", "value": "低地", "subtitle": "平原", "accent": UITokens.GEO, "icon": "surface"},
			{"id": "overview_weather", "title": "天气", "value": "晴朗", "subtitle": "强度轻微", "accent": UITokens.WATER, "icon": "weather"},
		],
		"gauges": [
			{"id": "overview_test_gauge", "label": "环境指数", "value": value, "accent": UITokens.GOOD, "status_label": "稳定", "value_text": "%.2f" % value},
		],
		"charts": [
			{
				"id": "overview_ecology_history",
				"title": "近期生态轨迹",
				"values": [0.4, 0.5, value],
				"accent": UITokens.ECO,
				"min_value": 0.0,
				"max_value": 1.0,
				"window_size": 32,
				"value_text": "现值 %.2f" % value,
			},
		],
	}


func _geography_category(value: float) -> Dictionary:
	var category := _overview_category(value)
	var resource_section := _resource_category(value)
	resource_section["id"] = "natural_resources"
	resource_section["title"] = "自然资源"
	resource_section["icon"] = "eco"
	resource_section["accent"] = UITokens.RESOURCE
	category["sections"] = [resource_section]
	return category


func _resource_category(step: float) -> Dictionary:
	var rows := []
	for i in range(18):
		rows.append({
			"id": "resource_%d" % i,
			"name": "资源样本 %02d" % (i + 1),
			"value": "储量 %s" % UITokens.format_compact_number_cn(12000.0 + i * 100.0 + step, 2),
			"density": "富集",
			"delta": "+1",
			"accent": UITokens.RESOURCE,
			"icon": "resource",
			"visible": i != 17 or step <= 0.0,
		})
	return {
		"insights": [
			{"id": "resource_notable", "text": "木材 · 富集 · +1", "accent": UITokens.RESOURCE, "icon": "resource"},
		],
		"resource_rows": rows,
	}


func _market_category(step: float) -> Dictionary:
	var rows := []
	for i in range(18):
		rows.append({
			"id": "market_%d" % i,
			"name": "商品 %02d" % (i + 1),
			"stock": "%s 单位" % UITokens.format_compact_number_cn(12000.0 + i * 100.0, 2),
			"price": "%.2f" % (1.0 + i * 0.1),
			"delta": "%+.0f" % step,
			"risk": "短缺" if i == 0 else "",
			"accent": UITokens.RESOURCE,
			"icon": "resource",
			"visible": true,
			"detail_rows": [
				{"id": "household", "name": "居民需求", "value": "10"},
				{"id": "business", "name": "产业需求", "value": "5"},
				{"id": "supply", "name": "供给", "value": "12"},
			],
		})
	return {"market_rows": rows}


func _population_category(step: float, with_gdp: bool = true) -> Dictionary:
	return {
		"metrics": _population_metrics(step, with_gdp),
		"cohort_rows": [
			{"id": "cohort_1", "name": "工人", "cohort_identity": "本地人口", "living_standard": "小康", "satisfaction": "82.0%", "worst_dimension": "储蓄", "satisfaction_rows": _satisfaction_rows(step), "population": "1000 人", "wealth": "人均 40", "income": "+12", "expense": "−8", "net": "+4", "status": "本地人口 · 满意度 82.0%", "accent": UITokens.ACCENT, "icon": "profession.worker", "living_icon": "living_comfortable", "living_accent": UITokens.GOOD, "visible": true, "income_rows": [{"id": "income_wages", "name": "工资", "value": "+12/人"}], "expense_rows": [{"id": "expense_goods", "name": "生活消费", "value": "−8/人"}], "demand_rows": _demand_rows(step), "demand_groups": _demand_groups(step), "demand_summary": {"value": "1 项用途 · 2 种商品", "subtitle": "主要：谷物、布料", "total_quantity": "0.840", "total_daily_cost": "1.1"}},
			{"id": "cohort_2", "name": "商人", "cohort_identity": "本地人口", "living_standard": "富裕", "satisfaction": "90.0%", "worst_dimension": "税负", "satisfaction_rows": _satisfaction_rows(step), "population": "10 人", "wealth": "人均 200", "income": "+30", "expense": "−10", "net": "+20", "status": "本地人口 · 满意度 90.0%", "accent": UITokens.RESOURCE, "icon": "profession.merchant", "living_icon": "living_affluent", "living_accent": UITokens.RESOURCE, "visible": true, "income_rows": [{"id": "income_sales", "name": "居民销售", "value": "+30/人"}], "expense_rows": [{"id": "expense_goods", "name": "生活消费", "value": "−10/人"}], "demand_rows": _demand_rows(step), "demand_groups": _demand_groups(step), "demand_summary": {"value": "1 项用途 · 2 种商品", "subtitle": "主要：谷物、布料", "total_quantity": "0.840", "total_daily_cost": "1.1"}},
		],
	}


## 人口页事实表：两格存量指标 + 两格本年度产值。产值两格由账本提供，
## 逐次补丁只改数值，必须走同 id 原地更新，不能增减节点。
func _population_metrics(step: float, with_gdp: bool = true) -> Array:
	var metrics := [
		{"id": "population_funds", "title": "居民存款",
			"value": "%d" % int(2400 + step), "subtitle": "本期结余 0",
			"accent": UITokens.ACCENT, "icon": "resource"},
		{"id": "population_food", "title": "本地口粮", "value": "够 128 人",
			"subtitle": "", "accent": UITokens.GOOD, "icon": "economy.crop"},
	]
	if not with_gdp:
		return metrics
	metrics.append({
		"id": "population_gdp", "title": "本地年度产值",
		"value": "%.2f万" % (1.24 + step * 0.01),
		"subtitle": "已计 %d/365 天" % mini(365, 132 + int(step)),
		"accent": UITokens.ECO, "icon": "metric.treasury",
		"tooltip": "收入法：营收 − 中间投入 − 维护。",
	})
	metrics.append({
		"id": "population_gdp_per_capita", "title": "人均年度产值",
		"value": "%d" % int(615 + step),
		"subtitle": "全国 480（+28%）", "accent": UITokens.ACCENT,
		"icon": "family.metric.wealth",
	})
	return metrics


func _satisfaction_rows(step: float) -> Array:
	return [
		{"id": "satisfaction_dim_0", "name": "温饱",
			"value": "%.1f%%" % (70.0 + step), "accent": UITokens.GOOD,
			"worst": false, "visible": true},
		{"id": "satisfaction_dim_5", "name": "储蓄",
			"value": "%.1f%%" % (12.0 + step), "accent": UITokens.RISK,
			"worst": true, "visible": true},
	]


func _demand_rows(step: float) -> Array:
	return [
		{"id": "demand_grain", "name": "谷物", "quantity": "%.3f" % (0.8 + step * 0.0001), "price": "1.25", "daily_cost": "1", "attribution_available": true, "wealth_delta_raw": 20, "price_delta_raw": -5, "visible": true},
		{"id": "demand_cloth", "name": "布料", "quantity": "0.040", "price": "2.5", "daily_cost": "0.1", "attribution_available": true, "wealth_delta_raw": 0, "price_delta_raw": 0, "visible": true},
	]


func _demand_groups(step: float) -> Array:
	return [{"id": "demand_usage_basic", "name": "基本生活", "satisfaction": "满足 82%", "rows": _demand_rows(step)}]


func _building_category(step: float) -> Dictionary:
	return {
		"construction_entry": {
			"available": true,
			"message": "",
			"title": "建造新建筑",
			"hint": "目录 12 项 · 按部门浏览，国库物资优先",
			"count": 12,
		},
		"building_rows": [{
			"id": "building_1", "name": "纺织工坊", "count": "2 栋",
			"owner": "业主 · 地主", "status": "亏损停产",
			"profit_label": "状态", "profit": "停产",
			"accent": UITokens.RISK, "icon": "building", "visible": true,
			"state_summary": {"label": "亏损停产", "detail": "建筑仍保留，岗位已释放。",
				"meta": "上一经营期利润率 -50.0% · 连续亏损 3 期",
				"accent": UITokens.RISK, "icon": "warning"},
			"job_rows": [
				{"id": "owner_job", "name": "业主 · 地主", "value": "2 / 2", "ratio": 1.0},
				{"id": "worker_job", "name": "雇员 · 工人", "value": "30 / 40", "ratio": 0.75},
			],
			"production_rows": [
				{"id": "input", "name": "原材料 · 谷物", "value": "1.500 单位/栋/日", "icon": "resource"},
				{"id": "output", "name": "产品 · 玉米", "value": "0.802 单位/栋/日 · 资源充足", "icon": "resource"},
			],
			"finance": {"revenue": "90", "cost": "50", "profit": "+%.1f" % (40.0 + step), "profit_positive": true, "breakdown": "原料 20 · 工资 30", "warning": ""},
		}],
	}
