extends RefCounted

## Builds the notes, metrics, and layout of each inspector category.

const InspectorListWing = preload("res://scripts/ui/components/inspector_list_wing.gd")


static func _build_category_content(panel, data: Dictionary) -> void:
	panel._tax_context = data.get("tax_context", {})
	var split := InspectorListWing.split_category(panel._current_tab, data)
	panel._state.has_list_wing = bool(split.get("has_left", false))
	var use_wing: bool = panel._state.has_list_wing and panel._state.list_wing_enabled \
		and panel._list_content != null and not panel.building_workspace_open() \
		and not panel.military_workspace_open()
	var right_source: Dictionary = split.get("right", data) if use_wing else data
	var root_data := right_source.duplicate(false)
	root_data.erase("sections")
	root_data.erase("tax_context")
	panel._build_category_block(panel._content_box, root_data)
	for raw_section in right_source.get("sections", []):
		var section: Dictionary = raw_section
		var body: VBoxContainer = panel._add_collapsible_section(section, panel._content_box)
		panel._build_category_block(body, section)
	if use_wing:
		var left_source: Dictionary = split.get("left", {})
		var left_root := left_source.duplicate(false)
		left_root.erase("sections")
		panel._build_category_block(panel._list_content, left_root)
		for raw_section in left_source.get("sections", []):
			var section: Dictionary = raw_section
			var body: VBoxContainer = panel._add_collapsible_section(section, panel._list_content)
			panel._build_category_block(body, section)


## 一个块（页根或折叠节）的固定阅读顺序：
## 批注（警示）→ 事实表 → 指标条 → 趋势 → 物种徽记 → 建造入口 → 列头 + 名录 → 名录附注。
## 键存在就建控件（空则隐藏），这样补丁里内容由无到有时也只改可见性、不增删节点。
static func _build_category_block(panel, host: Control, data: Dictionary) -> void:
	var block_id := String(data.get("id", "_root"))
	if data.has("insights"):
		var notes := panel.NoteListScene.instantiate() as InspectorNoteList
		host.add_child(notes)
		var insights: Array = data.get("insights", [])
		notes.set_notes(insights)
		notes.visible = not insights.is_empty()
		panel._note_controls[block_id] = notes

	if data.has("metrics"):
		var facts := panel.FactGridScene.instantiate() as InspectorFactGrid
		host.add_child(facts)
		var metrics: Array = data.get("metrics", [])
		facts.set_facts(metrics)
		facts.visible = not metrics.is_empty()
		panel._metric_controls[block_id] = facts

	if data.has("gauges"):
		var meters := panel.MeterListScene.instantiate() as InspectorMeterList
		host.add_child(meters)
		var gauges: Array = data.get("gauges", [])
		meters.set_meters(gauges)
		meters.visible = not gauges.is_empty()
		panel._gauge_controls[block_id] = meters

	var charts: Array = data.get("charts", [])
	if not charts.is_empty():
		for raw in charts:
			var chart: Dictionary = raw
			if chart.get("id") == "ecology_history":
				var ecology := preload("res://scripts/ui/components/dossier/ecology_history_chart.gd").new()
				host.add_child(ecology)
				ecology.set_model(chart)
				panel._chart_controls[chart.id] = ecology
				continue
			var spark := ChartAdapter.make_sparkline(
				String(chart.get("title", "")),
				chart.get("values", []),
				chart.get("accent", UITokens.ACCENT),
				float(chart.get("min_value", NAN)),
				float(chart.get("max_value", NAN)),
				int(chart.get("window_size", 0)),
				String(chart.get("value_text", ""))
			)
			spark.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			host.add_child(spark)
			panel._chart_controls[String(chart.get("id", "chart_%d" % panel._chart_controls.size()))] = spark

	var badges: Array = data.get("badges", [])
	if not badges.is_empty():
		var row := panel.BadgeRowScene.instantiate() as BadgeRow
		host.add_child(row)
		row.set_badges(badges)
		panel._badge_row = row

	if data.has("construction_entry"):
		panel._build_construction_entry(host, data.get("construction_entry", {}))

	# 军事页签：一整张撕纸台账。驻军条 / 部队 / 训练 / 三行官营建筑都由它自绘，
	# 页面上不再有并排的大按钮，也没有解释性批注。
	if data.has("military_cell"):
		panel._build_military_ledger(host, data.get("military_cell", {}))

	if data.has("admin_district"):
		panel._build_admin_district_section(host, data.get("admin_district", {}))

	if data.has("economy_segments"):
		_build_economy_segments(panel, host, data)
	if data.has("overview_board"):
		_build_overview_board(panel, host, data.get("overview_board", {}))
	if data.has("output_ranks"):
		_build_rank_list(panel, host, "主要产出", data.get("output_ranks", []))
	if data.has("shortage_ranks"):
		_build_rank_list(panel, host, "主要短缺", data.get("shortage_ranks", []))

	for row_key in panel.ROW_LIST_KEYS:
		if data.has(row_key):
			panel._build_row_list(host, data, String(row_key), block_id)



static func _section_title(text: String) -> Label:
	var title := UIControlParts.label()
	title.text = text
	title.theme_type_variation = &"PKSectionTitle"
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	return title


static func _build_economy_segments(panel, host: Control, data: Dictionary) -> void:
	var segments: Array = data.get("economy_segments", [])
	if segments.is_empty():
		return
	var row := UIControlParts.h_box_container()
	row.add_theme_constant_override("separation", 6)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var current := String(data.get("economy_segment", ""))
	for raw in segments:
		var spec: Dictionary = raw
		var button := UIControlParts.button()
		var segment_id := String(spec.get("id", ""))
		button.name = "EconomySegment_" + segment_id
		button.text = String(spec.get("label", ""))
		button.theme_type_variation = &"PKPrimaryButton" if segment_id == current else &"PKTabButton"
		button.custom_minimum_size = Vector2(0, 44)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.focus_mode = Control.FOCUS_ALL
		button.pressed.connect(func() -> void:
			panel.select_economy_segment(segment_id))
		row.add_child(button)
	host.add_child(row)


static func _build_overview_board(panel, host: Control, board: Dictionary) -> void:
	if board.is_empty():
		return
	var chart := CellOverviewBoard.new()
	chart.set_model(board)
	chart.boundary_edit_requested.connect(func(district_id: int) -> void:
		if panel != null and panel.has_signal("open_country_district_boundary_requested"):
			panel.emit_signal("open_country_district_boundary_requested", district_id))
	chart.capital_move_requested.connect(func(cell: int) -> void:
		var ctrl = panel.get("_player_controller") if panel != null else null
		if ctrl != null and ctrl.has_method("request_command"):
			var res: Dictionary = ctrl.request_command(&"country.capital.move", {"cell": cell})
			chart.note_capital_move(bool(res.get("ok", false)))
		else:
			chart.note_capital_move(false))
	host.add_child(chart)


static func _build_rank_list(panel, host: Control, title: String, rows: Array) -> void:
	if rows.is_empty():
		return
	host.add_child(_section_title(title))
	var list := DossierBarList.new()
	list.selectable = true
	list.label_width = 88.0
	list.value_width = 72.0
	list.set_rows(rows)
	list.row_selected.connect(func(row_id: Variant) -> void:
		panel.focus_economy_rank(String(row_id)))
	host.add_child(list)


static func _set_list_caption(panel, caption: InspectorNoteList, text: String) -> void:
	caption.visible = not text.is_empty()
	caption.set_notes([] if text.is_empty() else [{"id": "list_caption", "text": text,
		"accent": UITokens.TEXT_MUTED}])


static func _apply_category_patch(panel, data: Dictionary) -> void:
	if data.has("tax_context"):
		panel._tax_context = data.get("tax_context", {})
		panel._state.tax_page_cell = int(panel._tax_context.get("cell", panel._state.tax_page_cell))
		panel._resolve_tax_pending(panel._tax_context, data)
	var root_data := data.duplicate(false)
	root_data.erase("sections")
	panel._apply_category_block_patch(root_data)
	for raw_section in data.get("sections", []):
		panel._apply_category_block_patch(raw_section as Dictionary)



static func _apply_category_block_patch(panel, data: Dictionary) -> void:
	panel.InspectorCategoryPatch._apply_category_block_patch(
		{
			"_note_controls": panel._note_controls,
			"_metric_controls": panel._metric_controls,
			"_gauge_controls": panel._gauge_controls,
			"_list_caption_controls": panel._list_caption_controls,
			"_section_refs": panel._section_refs,
			"_badge_row": panel._badge_row,
			"_military_ledger": panel._military_ledger,
			"_cohort_list": panel._cohort_list,
			"_family_list": panel._family_list,
			"_resource_list": panel._resource_list,
			"_building_list": panel._building_list,
			"_construction_workspace": panel._construction_workspace,
			"_construction_entry_hint": panel._construction_entry_hint,
			"_market_list": panel._market_list,
			"_chart_controls": panel._chart_controls,
			"_list_sort_by_key": panel._state.list_sort_by_key,
			"_list_last_rows": panel._state.list_last_rows,
		},
		panel._set_list_caption,
		panel._apply_section_texts,
		data)


## 建筑页签里的「建造新建筑」纸笺。页签每日重建时只刷新这句话，报价留给
## 真正打开建造窗口的那一次请求。无国库建造权体制下切为民间自主建造引导卡。
static func _build_construction_entry(panel, host: Control, entry_data: Dictionary) -> void:
	if entry_data.has("visible") and not bool(entry_data.get("visible", true)):
		return
	var entry := panel.ConstructionEntryScene.instantiate() as PanelContainer
	var mode := String(entry_data.get("mode", "build"))
	var icon := entry.get_node("%Icon") as IconBadge
	icon.set_semantic(
		&"country.politics" if mode == "regime_private" else &"economy.building",
		UITokens.DOSSIER_BRASS)
	var title := entry.get_node("%Title") as Label
	title.text = String(entry_data.get("title", "建造新建筑"))
	var hint := entry.get_node_or_null("%Hint") as Label
	if hint != null:
		var hint_text := String(entry_data.get("hint", ""))
		hint.text = hint_text
		hint.visible = not hint_text.is_empty()
		panel._construction_entry_hint = hint
	var open_button := entry.get_node("%OpenButton") as Button
	var action_row := entry.get_node_or_null("%ActionRow") as Control
	var tax_button := entry.get_node_or_null("%TaxButton") as Button
	var secondary_button := entry.get_node_or_null("%SecondaryButton") as Button
	if mode == "regime_private":
		open_button.visible = false
		if action_row != null:
			action_row.visible = true
		var district_id := int(entry_data.get("district_id", 0))
		if tax_button != null:
			tax_button.text = "调营业税"
			tax_button.disabled = false
			tax_button.tooltip_text = "打开经济卷宗调整营业税与补贴，引导民间建造"
			tax_button.pressed.connect(func() -> void:
				panel.open_country_business_tax_requested.emit(district_id))
		if secondary_button != null:
			secondary_button.visible = true
			secondary_button.text = "查看体制"
			secondary_button.tooltip_text = "查看或切换国家体制"
			secondary_button.pressed.connect(func() -> void:
				panel.open_country_regime_requested.emit())
	else:
		var available := bool(entry_data.get("available", false))
		open_button.visible = true
		open_button.text = "选择项目"
		open_button.disabled = not available
		open_button.tooltip_text = "" if available \
			else String(entry_data.get("message", "只能在玩家领土内建造。"))
		open_button.pressed.connect(panel._open_building_workspace)
		if action_row != null:
			action_row.visible = false
	host.add_child(entry)


static func set_construction_model(panel, model: Dictionary) -> void:
	panel._state.construction_model = model
	if not model.is_empty():
		var sec := String(model.get("sector", ""))
		if not sec.is_empty():
			panel._state.last_construction_sector = sec
		var srt := String(model.get("sort", ""))
		if not srt.is_empty():
			panel._state.last_construction_sort = srt
		if model.has("search"):
			panel._state.last_construction_search = String(model.get("search", ""))
	if panel._construction_workspace != null:
		panel._construction_workspace.set_model(panel._state.construction_model)
