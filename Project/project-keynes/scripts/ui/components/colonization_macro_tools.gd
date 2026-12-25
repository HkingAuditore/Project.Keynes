extends RefCounted

## 人口流动工作区的宏观协作模块（挂载到 ColonizationPlannerPanel，不持有模拟状态）：
## 1. 安全护栏自动预选（最快到达），不在开拓主界面堆叠冗余工具条；
## 2. 「境内调拨」二态工作区（调入此地 / 从此疏散）与确定性批量派单，全部控件复用档案主题。

const StrategySelector := preload("res://scripts/ui/components/colonization_strategy_selector.gd")


static func ensure_controls(owner: ColonizationPlannerPanel) -> void:
	if owner == null or owner.has_meta(&"_macro_tools_ready"):
		return
	var host := owner._list.get_parent() if owner._list != null else null
	if host == null:
		return
	var outer := host.get_parent() as VBoxContainer
	if outer == null:
		return

	var bar := VBoxContainer.new()
	bar.name = "MacroFlowToolbar"
	bar.visible = false
	bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bar.add_theme_constant_override("separation", 6)
	outer.add_child(bar)
	outer.move_child(bar, host.get_index())

	# 境内调拨行（仅在「境内调拨」标签页显示，复用档案芯片主题，不暴露英文术语）
	var transfer_row := HBoxContainer.new()
	transfer_row.name = "TransferRow"
	transfer_row.add_theme_constant_override("separation", 6)
	bar.add_child(transfer_row)

	var pull_btn := Button.new()
	pull_btn.text = "调入此地"
	pull_btn.tooltip_text = "从周边富余城市向当前锚点地块调入人口"
	pull_btn.toggle_mode = true
	pull_btn.button_pressed = true
	pull_btn.focus_mode = Control.FOCUS_ALL
	pull_btn.custom_minimum_size = Vector2(0.0, 30.0)
	pull_btn.theme_type_variation = &"PKDossierChip"
	pull_btn.pressed.connect(func() -> void:
		var st := _state(owner)
		st["transfer_mode"] = "pull"
		pull_btn.set_pressed_no_signal(true)
		(st["push_btn"] as Button).set_pressed_no_signal(false)
		refresh_transfer_view(owner))
	transfer_row.add_child(pull_btn)

	var push_btn := Button.new()
	push_btn.text = "从此疏散"
	push_btn.tooltip_text = "从当前锚点地块向周边有余量城市疏散人口"
	push_btn.toggle_mode = true
	push_btn.focus_mode = Control.FOCUS_ALL
	push_btn.custom_minimum_size = Vector2(0.0, 30.0)
	push_btn.theme_type_variation = &"PKDossierChip"
	push_btn.pressed.connect(func() -> void:
		var st := _state(owner)
		st["transfer_mode"] = "push"
		push_btn.set_pressed_no_signal(true)
		pull_btn.set_pressed_no_signal(false)
		refresh_transfer_view(owner))
	transfer_row.add_child(push_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	transfer_row.add_child(spacer)

	var batch_btn := Button.new()
	batch_btn.text = "批量调拨"
	batch_btn.tooltip_text = "向已勾选的城市按序提交境内调拨指令"
	batch_btn.focus_mode = Control.FOCUS_ALL
	batch_btn.custom_minimum_size = Vector2(0.0, 30.0)
	batch_btn.theme_type_variation = &"PKPrimaryButton"
	batch_btn.pressed.connect(func() -> void:
		submit_batch_transfer(owner))
	transfer_row.add_child(batch_btn)

	# 境内调拨候选列表区
	var macro_panel := PanelContainer.new()
	macro_panel.name = "MacroFlowListPanel"
	macro_panel.theme_type_variation = &"PKDossierNote"
	macro_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	macro_panel.custom_minimum_size = Vector2(0.0, 140.0)
	bar.add_child(macro_panel)

	var panel_margin := MarginContainer.new()
	panel_margin.add_theme_constant_override("margin_left", 8)
	panel_margin.add_theme_constant_override("margin_top", 6)
	panel_margin.add_theme_constant_override("margin_right", 8)
	panel_margin.add_theme_constant_override("margin_bottom", 6)
	macro_panel.add_child(panel_margin)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel_margin.add_child(scroll)

	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 4)
	scroll.add_child(rows)

	var st := _state(owner)
	st["strategy"] = StrategySelector.STRATEGY_FASTEST
	st["transfer_mode"] = "pull"
	st["bar"] = bar
	st["transfer_row"] = transfer_row
	st["pull_btn"] = pull_btn
	st["push_btn"] = push_btn
	st["macro_panel"] = macro_panel
	st["macro_rows"] = rows
	st["selected_transfer_cells"] = {}
	owner.set_meta(&"_macro_tools_ready", true)


static func on_tab_changed(owner: ColonizationPlannerPanel, tab_id: String) -> void:
	ensure_controls(owner)
	var st := _state(owner)
	var bar := st.get("bar") as Control
	var rows_scroll := owner.get_node_or_null("%RowsScroll") as Control
	if bar == null:
		return
	var is_transfer := tab_id == "transfer"
	bar.visible = is_transfer
	if rows_scroll != null:
		rows_scroll.visible = not is_transfer
	if is_transfer:
		owner._current_tab = "transfer"
		owner._update_start_enabled()
		refresh_transfer_view(owner)
	else:
		_hide_macro_list(owner)


static func apply_recommended_quote(owner: ColonizationPlannerPanel, quotes: Array = []) -> void:
	ensure_controls(owner)
	var st := _state(owner)
	var pool: Array = quotes
	if pool.is_empty():
		for row in owner._quote_row_refs.values():
			var btn := row as Button
			if btn != null and btn.has_meta(&"quote"):
				pool.append(btn.get_meta(&"quote"))
	if pool.is_empty():
		return
	var requested_pop := int(owner._population.value) if owner._population != null else 1
	var strategy := String(st.get("strategy", StrategySelector.STRATEGY_FASTEST))
	var pick := StrategySelector.pick_recommended(pool, strategy, requested_pop)
	if bool(pick.get("found", false)):
		var best: Dictionary = pick.get("quote", {})
		var key := ColonizationPlannerPanel._quote_key(best)
		var row := owner._quote_row_refs.get(key) as Button
		if row != null and not row.disabled:
			owner._on_reusable_quote_pressed(row)


static func refresh_transfer_view(owner: ColonizationPlannerPanel) -> void:
	var st := _state(owner)
	var panel := st.get("macro_panel") as Control
	var rows := st.get("macro_rows") as VBoxContainer
	if panel == null or rows == null or owner._controller == null:
		return
	panel.visible = true
	_clear_children(rows)
	var anchor := owner._target_cell if owner._target_cell >= 0 else owner._source_filter
	if anchor < 0:
		_add_hint(rows, "请先在地图上选择一个己方城市，再执行调入或疏散。")
		return
	var economy = owner._controller.get_economy_facade() if owner._controller.has_method("get_economy_facade") else null
	if economy == null or not economy.has_method("domestic_migration_candidates"):
		_add_hint(rows, "当前版本暂不支持境内批量调拨。")
		return
	var handle := int(owner._controller.player_country_handle()) if owner._controller.has_method("player_country_handle") else 0
	var is_pull := String(st.get("transfer_mode", "pull")) == "pull"
	var res: Dictionary = economy.domestic_migration_candidates(handle, anchor, is_pull)
	if not bool(res.get("ok", false)):
		_add_hint(rows, "暂无可调拨的周边城市。")
		return
	var cells: PackedInt32Array = res.get("cells", PackedInt32Array())
	var surplus: PackedInt64Array = res.get("safe_surplus", PackedInt64Array())
	var headroom: PackedInt64Array = res.get("carrying_headroom", PackedInt64Array())
	var selected_map: Dictionary = st.get("selected_transfer_cells", {})
	var highlight := PackedInt32Array()
	for i in range(mini(cells.size(), 30)):
		var c := int(cells[i])
		highlight.append(c)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var amount := int(surplus[i]) if is_pull else int(headroom[i])
		var chk := CheckBox.new()
		chk.button_pressed = selected_map.has(c)
		chk.text = owner._cell_name(c)
		chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chk.clip_text = true
		chk.toggled.connect(func(on: bool) -> void:
			if on:
				selected_map[c] = amount
			else:
				selected_map.erase(c))
		row.add_child(chk)
		var metric := Label.new()
		metric.text = ("%s 可调" if is_pull else "+%s 余量") % UITokens.format_compact_number_cn(float(amount), 0)
		metric.theme_type_variation = &"PKDossierCaption"
		metric.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
		row.add_child(metric)
		var loc := Button.new()
		loc.custom_minimum_size = Vector2(28.0, 28.0)
		loc.focus_mode = Control.FOCUS_ALL
		loc.theme_type_variation = &"PKIconButton"
		IconButton.apply(loc, &"system.target", IconButton.SMALL, "定位到此城")
		loc.pressed.connect(func() -> void: owner.locate_cell_requested.emit(c))
		row.add_child(loc)
		rows.add_child(row)
	if cells.is_empty():
		_add_hint(rows, "周边暂无满足安全余量的己方城市。")
	if owner._controller.has_method("highlight_cells"):
		owner._controller.highlight_cells(highlight, false)


static func submit_batch_transfer(owner: ColonizationPlannerPanel) -> void:
	var st := _state(owner)
	var selected_map: Dictionary = st.get("selected_transfer_cells", {})
	if selected_map.is_empty():
		owner._feedback.text = "请先勾选至少一座城市再批量调拨。"
		owner._feedback.visible = true
		return
	var anchor := owner._target_cell if owner._target_cell >= 0 else owner._source_filter
	if anchor < 0:
		return
	var is_pull := String(st.get("transfer_mode", "pull")) == "pull"
	var cells: Array = selected_map.keys()
	cells.sort()
	var count := 0
	for raw_cell in cells:
		var c := int(raw_cell)
		var src := c if is_pull else anchor
		var dst := anchor if is_pull else c
		var pop := maxi(1, mini(int(owner._population.value), int(selected_map[c])))
		owner.start_requested.emit({
			"source_cell": src,
			"target_cell": dst,
			"family_handle": int(owner._selected_quote.get("family_handle", 0)),
			"population": pop,
		})
		count += 1
	selected_map.clear()
	owner._feedback.text = "已提交 %d 笔境内调拨指令。" % count
	owner._feedback.visible = true


static func _hide_macro_list(owner: ColonizationPlannerPanel) -> void:
	var st := _state(owner)
	var panel := st.get("macro_panel") as Control
	if panel != null:
		panel.visible = false


static func _clear_children(node: Node) -> void:
	for child in node.get_children():
		child.queue_free()


static func _add_hint(rows: VBoxContainer, text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.theme_type_variation = &"PKMutedLabel"
	rows.add_child(lbl)


static func _state(owner: Node) -> Dictionary:
	if not owner.has_meta(&"_macro_flow_state"):
		owner.set_meta(&"_macro_flow_state", {})
	return owner.get_meta(&"_macro_flow_state") as Dictionary
