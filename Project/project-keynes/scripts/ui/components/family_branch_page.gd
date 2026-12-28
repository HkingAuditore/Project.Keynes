extends RefCounted

const PrestigeLadderScript = preload("res://scripts/ui/components/family_prestige_ladder.gd")
const PinAction = preload("res://scripts/ui/components/family_pin_action.gd")

## Master-detail branch hub: sortable multi-city ledger + focused branch detail card.


static func build_page(owner: FamilyWorkspace, page: VBoxContainer, rows: Array) -> void:
	if rows.is_empty():
		owner._add_empty_label(page, "尚无城市分支")
		return
	var toolbar_box := FamilyWorkspace.FamilyVBoxScene.instantiate() as VBoxContainer
	toolbar_box.name = "BranchToolbar"
	toolbar_box.add_theme_constant_override("separation", 6)
	page.add_child(toolbar_box)

	var summary_label := FamilyWorkspace.FamilyLabelScene.instantiate() as Label
	summary_label.name = "BranchSummaryLabel"
	summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary_label.theme_type_variation = &"PKDossierCaption"
	toolbar_box.add_child(summary_label)

	var controls_flow := FamilyWorkspace.FamilyFlowScene.instantiate() as HFlowContainer
	controls_flow.name = "BranchControlsFlow"
	toolbar_box.add_child(controls_flow)

	var filter_buttons := {}
	for spec in [["all", "全部"], ["domestic", "本国"], ["dispatchable", "可派遣"]]:
		var f_id := String(spec[0])
		var btn := _make_chip_button(String(spec[1]), true)
		btn.name = "Filter%s" % f_id.capitalize()
		btn.pressed.connect(func() -> void:
			owner._branch_filter = f_id
			refresh_page(owner, page, owner._page_rows("branches")))
		controls_flow.add_child(btn)
		filter_buttons[f_id] = btn

	var dist_btn := _make_chip_button("地图标出分布", true)
	dist_btn.name = "BranchMapDistributionBtn"
	dist_btn.icon = IconCatalog.texture_for_key(&"metric.territory")
	dist_btn.add_theme_constant_override("icon_max_width", 16)
	dist_btn.tooltip_text = "在地图上标出该家族全部可见据点（本 / 源 / 主 / 支）"
	dist_btn.toggled.connect(func(pressed: bool) -> void:
		owner.set_distribution_active(pressed))
	controls_flow.add_child(dist_btn)

	var registry_btn := _make_chip_button("全国族谱", false)
	registry_btn.name = "BranchOpenRegistryBtn"
	registry_btn.icon = IconCatalog.texture_for_key(&"action.history")
	registry_btn.add_theme_constant_override("icon_max_width", 16)
	registry_btn.tooltip_text = "打开全国族谱并按本家族筛选对比"
	registry_btn.pressed.connect(func() -> void:
		var fam_name := String(owner._model.get("header", {}).get("name", "")).strip_edges()
		owner.registry_requested.emit(fam_name))
	controls_flow.add_child(registry_btn)

	var ledger := DossierLedgerTable.new()
	ledger.name = "BranchPageLedger"
	ledger.row_height = 34.0
	ledger.empty_text = "当前筛选条件下无匹配分支"
	ledger.set_columns(_ledger_columns(), "prestige", true)
	page.add_child(ledger)

	var detail_card := owner._new_card()
	detail_card.name = "SelectedBranchCard"
	page.add_child(detail_card)
	var detail_refs := _build_detail_card_body(owner, detail_card)

	var state := {
		"summary": summary_label,
		"filters": filter_buttons,
		"dist_btn": dist_btn,
		"registry_btn": registry_btn,
		"ledger": ledger,
		"detail_card": detail_card,
		"detail": detail_refs,
		"rows_by_id": {},
	}
	page.set_meta("branch_state", state)

	ledger.row_selected.connect(func(row_id: Variant) -> void:
		var st: Dictionary = page.get_meta("branch_state", {})
		var by_id: Dictionary = st.get("rows_by_id", {})
		var chosen: Dictionary = by_id.get(String(row_id), {})
		if chosen.is_empty():
			return
		owner._selected_branch_cell = int(chosen.get("cell", -1))
		ledger.selected_id = row_id
		ledger.queue_redraw()
		_apply_detail_card(owner, detail_refs, chosen))

	var on_row_action := func(row_id: Variant, action_id: String) -> void:
		var st: Dictionary = page.get_meta("branch_state", {})
		var by_id: Dictionary = st.get("rows_by_id", {})
		var chosen: Dictionary = by_id.get(String(row_id), {})
		if chosen.is_empty():
			return
		var cell_idx := int(chosen.get("cell", -1))
		owner._selected_branch_cell = cell_idx
		ledger.selected_id = row_id
		ledger.queue_redraw()
		_apply_detail_card(owner, detail_refs, chosen)
		match action_id:
			"locate":
				if cell_idx >= 0 and not bool(chosen.get("unexplored", false)):
					owner.branch_locate_requested.emit(cell_idx)
			"pin":
				owner.request_branch_pin(chosen)
			"dispatch":
				if cell_idx >= 0 and _can_dispatch_branch(owner, chosen):
					owner.colonization_requested.emit(owner._family_handle, cell_idx)
	ledger.row_action.connect(on_row_action)

	refresh_page(owner, page, rows)


static func refresh_page(owner: FamilyWorkspace, page: Control, rows: Array) -> void:
	if page == null or not page.has_meta("branch_state"):
		return
	var state: Dictionary = page.get_meta("branch_state", {})
	var summary_label := state.get("summary") as Label
	if summary_label != null:
		summary_label.text = _summary_text(owner, rows)
	sync_toolbar(owner, page)

	var filtered := _filter_rows(owner, rows)
	var by_id := {}
	for raw in filtered:
		var b: Dictionary = raw
		by_id[_branch_row_id(b)] = b
	state["rows_by_id"] = by_id
	page.set_meta("branch_state", state)

	var selected := _resolve_selected_branch(owner, filtered, rows)
	var ledger := state.get("ledger") as DossierLedgerTable
	if ledger != null:
		ledger.selected_id = _branch_row_id(selected) if not selected.is_empty() else null
		ledger.set_rows(_ledger_rows(owner, filtered))
	var detail_card := state.get("detail_card") as Control
	var detail_refs: Dictionary = state.get("detail", {})
	if detail_card != null:
		detail_card.visible = not selected.is_empty()
		if detail_card.visible:
			_apply_detail_card(owner, detail_refs, selected)


static func sync_pins(owner: FamilyWorkspace, page: Control) -> void:
	if page == null or not page.has_meta("branch_state"):
		return
	refresh_page(owner, page, owner._page_rows("branches"))


static func sync_toolbar(owner: FamilyWorkspace, page: Control) -> void:
	if page == null or not page.has_meta("branch_state"):
		return
	var state: Dictionary = page.get_meta("branch_state", {})
	var rows := owner._page_rows("branches")
	var show_filters := rows.size() > 1
	var filters: Dictionary = state.get("filters", {})
	for f_id in filters:
		var btn := filters[f_id] as Button
		if btn != null:
			btn.visible = show_filters
			btn.set_pressed_no_signal(String(f_id) == owner._branch_filter)
	var dist_btn := state.get("dist_btn") as Button
	if dist_btn != null:
		dist_btn.set_pressed_no_signal(owner._distribution_active)
		dist_btn.disabled = owner._family_handle == 0


static func _build_detail_card_body(owner: FamilyWorkspace, card: PanelContainer) -> Dictionary:
	var body := owner._card_body(card)
	var branch_kicker := FamilyWorkspace.FamilyLabelScene.instantiate() as Label
	branch_kicker.name = "BranchKicker"
	branch_kicker.text = "当前分支"
	branch_kicker.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	branch_kicker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	branch_kicker.theme_type_variation = &"PKDossierKicker"
	body.add_child(branch_kicker)
	var header_row := owner._add_title_value_row(body, "", "")
	var tags_flow := FamilyWorkspace.FamilyFlowScene.instantiate() as HFlowContainer
	tags_flow.name = "BranchTagsFlow"
	body.add_child(tags_flow)

	var actions_flow := FamilyWorkspace.FamilyFlowScene.instantiate() as HFlowContainer
	actions_flow.name = "BranchActionFlow"
	body.add_child(actions_flow)

	var locate_btn := _make_chip_button("定位地图", false)
	locate_btn.name = "LocateBranchBtn"
	locate_btn.icon = IconCatalog.texture_for_key(&"action.fit")
	locate_btn.add_theme_constant_override("icon_max_width", 15)
	actions_flow.add_child(locate_btn)

	var inspect_btn := _make_chip_button("切换至此城", false)
	inspect_btn.name = "InspectBranchBtn"
	inspect_btn.icon = IconCatalog.texture_for_key(&"action.chevron_right")
	inspect_btn.add_theme_constant_override("icon_max_width", 15)
	actions_flow.add_child(inspect_btn)

	var pin_btn := _make_chip_button("钉选此支", false)
	pin_btn.name = "PinBranchBtn"
	pin_btn.icon = IconCatalog.texture_for_key(&"action.pin")
	pin_btn.add_theme_constant_override("icon_max_width", 15)
	actions_flow.add_child(pin_btn)

	var dispatch_btn := FamilyWorkspace.FamilyButtonScene.instantiate() as Button
	dispatch_btn.name = "DispatchBranchBtn"
	dispatch_btn.text = "从此城派遣家族"
	dispatch_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	dispatch_btn.theme_type_variation = &"FamilyActionButton"
	actions_flow.add_child(dispatch_btn)

	var ladder := PrestigeLadderScript.new()
	ladder.name = "BranchPrestigeLadder"
	body.add_child(ladder)

	var meters := FamilyWorkspace.MeterListScene.instantiate() as InspectorMeterList
	meters.name = "BranchMeters"
	body.add_child(meters)

	var effects_box := FamilyWorkspace.FamilyVBoxScene.instantiate() as VBoxContainer
	effects_box.name = "BranchEffectsBox"
	effects_box.add_theme_constant_override("separation", 3)
	body.add_child(effects_box)
	owner._add_section_label(effects_box, "当前效果")
	var effects_list := FamilyWorkspace.FamilyVBoxScene.instantiate() as VBoxContainer
	effects_list.name = "EffectsList"
	effects_list.add_theme_constant_override("separation", 2)
	effects_box.add_child(effects_list)

	var buildings_box := FamilyWorkspace.FamilyVBoxScene.instantiate() as VBoxContainer
	buildings_box.name = "BranchBuildingsBox"
	buildings_box.add_theme_constant_override("separation", 4)
	body.add_child(buildings_box)
	var buildings_kicker := FamilyWorkspace.FamilyLabelScene.instantiate() as Label
	buildings_kicker.theme_type_variation = &"PKDossierKicker"
	buildings_box.add_child(buildings_kicker)
	var buildings_flow := FamilyWorkspace.FamilyFlowScene.instantiate() as HFlowContainer
	buildings_flow.name = "BuildingsFlow"
	buildings_box.add_child(buildings_flow)

	var people_box := FamilyWorkspace.FamilyVBoxScene.instantiate() as VBoxContainer
	people_box.name = "BranchPeopleBox"
	people_box.add_theme_constant_override("separation", 3)
	body.add_child(people_box)
	var people_header := FamilyWorkspace.FamilyHBoxScene.instantiate() as HBoxContainer
	people_box.add_child(people_header)
	var people_kicker := FamilyWorkspace.FamilyLabelScene.instantiate() as Label
	people_kicker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	people_kicker.theme_type_variation = &"PKDossierKicker"
	people_header.add_child(people_kicker)
	var people_link := FamilyWorkspace.FamilyButtonScene.instantiate() as Button
	people_link.flat = true
	people_link.text = "查看人物页"
	people_link.theme_type_variation = &"PKDossierLink"
	people_link.pressed.connect(func() -> void: owner._select_page("people", true))
	people_header.add_child(people_link)
	var people_label := owner._add_wrapped_label(people_box, "", true)
	people_label.name = "PeopleSummary"

	var refs := {
		"branch": {},
		"branch_kicker": branch_kicker,
		"title": header_row.get_node("Title"),
		"value": header_row.get_node("Value"),
		"tags_flow": tags_flow,
		"tags_sig": "",
		"locate_btn": locate_btn,
		"inspect_btn": inspect_btn,
		"pin_btn": pin_btn,
		"dispatch_btn": dispatch_btn,
		"ladder": ladder,
		"meters": meters,
		"effects_box": effects_box,
		"effects_list": effects_list,
		"effects_sig": "",
		"buildings_box": buildings_box,
		"buildings_kicker": buildings_kicker,
		"buildings_flow": buildings_flow,
		"buildings_sig": "",
		"people_box": people_box,
		"people_kicker": people_kicker,
		"people_label": people_label,
	}

	locate_btn.pressed.connect(func() -> void:
		var b: Dictionary = refs.get("branch", {})
		var cell_idx := int(b.get("cell", -1))
		if cell_idx >= 0 and not bool(b.get("unexplored", false)):
			owner.branch_locate_requested.emit(cell_idx))
	inspect_btn.pressed.connect(func() -> void:
		var b: Dictionary = refs.get("branch", {})
		var cell_idx := int(b.get("cell", -1))
		if cell_idx >= 0 and bool(b.get("is_visible", true)):
			owner.branch_inspect_requested.emit(owner._family_handle, cell_idx))
	pin_btn.pressed.connect(func() -> void:
		var b: Dictionary = refs.get("branch", {})
		if not b.is_empty():
			owner.request_branch_pin(b))
	dispatch_btn.pressed.connect(func() -> void:
		var b: Dictionary = refs.get("branch", {})
		var cell_idx := int(b.get("cell", -1))
		if cell_idx >= 0 and _can_dispatch_branch(owner, b):
			owner.colonization_requested.emit(owner._family_handle, cell_idx))
	return refs


static func _apply_detail_card(owner: FamilyWorkspace, refs: Dictionary, row: Dictionary) -> void:
	refs["branch"] = row
	var cell_idx := int(row.get("cell", -1))
	var unexplored := bool(row.get("unexplored", false))
	var city_name := _branch_city_name(row)
	var family_name := String(owner._model.get("header", {}).get("name", "家族")).strip_edges()
	var branch_kicker := refs.get("branch_kicker") as Label
	if branch_kicker != null:
		branch_kicker.text = "%s · %s" % [family_name, city_name]
		branch_kicker.tooltip_text = "家族身份 · 当前经营分支"
	var title := refs.title as Label
	var value := refs.value as Label
	title.text = city_name
	title.tooltip_text = "%s（地块 %d）" % [city_name, cell_idx] if cell_idx >= 0 and not unexplored else city_name
	value.text = "未探明" if unexplored else "威望 %s · %s" % [
		String(row.get("prestige_label", "0")), String(row.get("prestige_text", "0%"))]

	var tags := _branch_tags(owner, row)
	var tags_sig := "|".join(tags)
	if tags_sig != String(refs.get("tags_sig", "")):
		refs["tags_sig"] = tags_sig
		_fill_chips(refs.tags_flow as Control, tags, false)

	var locate_btn := refs.locate_btn as Button
	locate_btn.disabled = cell_idx < 0 or unexplored
	locate_btn.tooltip_text = "将镜头聚焦至此分支所在城市（保持家族档案打开）" \
		if not locate_btn.disabled else "未探索区域无法定位"

	var inspect_btn := refs.inspect_btn as Button
	var is_current := cell_idx >= 0 and cell_idx == owner._current_branch_cell
	var can_inspect := cell_idx >= 0 and not is_current and bool(row.get("is_visible", true)) and not unexplored
	inspect_btn.visible = can_inspect
	inspect_btn.tooltip_text = "切换到 %s 的地块视图并继续浏览本家族" % city_name

	var pin_btn := refs.pin_btn as Button
	var stable_id := int(owner._model.get("actions", {}).get("stable_id", 0))
	var player_owned := bool(row.get("is_player_owned", true))
	pin_btn.visible = stable_id != 0 and cell_idx >= 0 and player_owned and not unexplored
	if pin_btn.visible:
		PinAction.describe(pin_btn, owner._pinned_cells, stable_id, cell_idx, true)

	var dispatch_btn := refs.dispatch_btn as Button
	var can_dispatch := _can_dispatch_branch(owner, row)
	var disp_pop := int(row.get("dispatchable_population", -1))
	dispatch_btn.disabled = not can_dispatch
	dispatch_btn.text = "从此城派遣（可派 %d 人）" % disp_pop \
		if can_dispatch and disp_pop > 0 else "从此城派遣家族"
	var blocked_reason := String(row.get("dispatch_blocked_reason", "")).strip_edges()
	dispatch_btn.tooltip_text = "保留此城与家族，打开派遣工作区选择目的地" if can_dispatch \
		else (blocked_reason if not blocked_reason.is_empty() \
			else "当前城池不满足外派条件（需本国城市且当地家族至少两人）")

	var ladder := refs.ladder as Control
	ladder.visible = not unexplored
	if ladder.visible and ladder.has_method("set_progress"):
		var p_level := _parse_prestige_level(row, "prestige_level", "prestige_label")
		var t_level := _parse_prestige_level(row, "target_level", "target_label")
		var score_pct := float(row.get("prestige_percent",
			float(int(row.get("prestige_score_q16", 0))) * 100.0 / 65536.0))
		ladder.call("set_progress", p_level, score_pct, t_level,
			int(row.get("review_streak", 0)), int(row.get("review_required", 2)))

	var meters := refs.meters as InspectorMeterList
	meters.visible = not unexplored
	if meters.visible:
		meters.set_meters(branch_meter_dicts(owner, row))

	var eff_lines: Array[String] = []
	var effect_seen := {}
	if not unexplored:
		for raw_l in row.get("active_effect_lines", []):
			var text := String(raw_l).strip_edges()
			if not text.is_empty() and not effect_seen.has(text):
				eff_lines.append(text)
				effect_seen[text] = true
		for raw_s in row.get("synergy_lines", []):
			var text := String(raw_s).strip_edges()
			if not text.is_empty() and not effect_seen.has(text):
				eff_lines.append(text)
				effect_seen[text] = true
	var effects_box := refs.effects_box as Control
	effects_box.visible = not eff_lines.is_empty()
	var eff_sig := "\n".join(eff_lines)
	if eff_sig != String(refs.get("effects_sig", "")):
		refs["effects_sig"] = eff_sig
		var eff_list := refs.effects_list as Control
		for child in eff_list.get_children():
			eff_list.remove_child(child)
			child.queue_free()
		for line_text in eff_lines:
			var lbl := owner._add_wrapped_label(eff_list, line_text, not line_text.begins_with("已生效"))
			if line_text.begins_with("已生效") or line_text.begins_with("◆"):
				lbl.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)

	var bld_summaries: Array = row.get("building_summaries", [])
	var buildings_box := refs.buildings_box as Control
	buildings_box.visible = not unexplored and not bld_summaries.is_empty()
	if buildings_box.visible:
		var total_b := int(row.get("owned_building_count", bld_summaries.size()))
		(refs.buildings_kicker as Label).text = "本支控股产业（%d 栋）" % total_b
		var b_strs: Array[String] = []
		for item in bld_summaries:
			b_strs.append(String(item))
		var b_sig := "|".join(b_strs)
		if b_sig != String(refs.get("buildings_sig", "")):
			refs["buildings_sig"] = b_sig
			_fill_chips(refs.buildings_flow as Control, b_strs, true)

	var branch_people: Array = row.get("notable_people", [])
	var people_box := refs.people_box as Control
	people_box.visible = not unexplored and not branch_people.is_empty()
	if people_box.visible:
		(refs.people_kicker as Label).text = "驻留名人（%d 人）" % branch_people.size()
		var p_parts := PackedStringArray()
		for raw_p in branch_people:
			var p: Dictionary = raw_p
			var desc := String(p.get("name", "成员"))
			var role := String(p.get("profession", p.get("role", ""))).strip_edges()
			var bld := String(p.get("building", "")).strip_edges()
			if not role.is_empty() and not bld.is_empty():
				desc += "（%s · %s）" % [role, bld]
			elif not role.is_empty():
				desc += "（%s）" % role
			p_parts.append(desc)
		(refs.people_label as Label).text = "、".join(p_parts)


static func branch_meter_dicts(_owner: FamilyWorkspace, row: Dictionary) -> Array:
	var cell := int(row.get("cell", -1))
	var pop_pct := float(int(row.get("population_share_q16", 0))) * 100.0 / 65536.0
	var cash_pct := float(int(row.get("cash_share_q16", 0))) * 100.0 / 65536.0
	var bld_pct := float(int(row.get("building_share_q16", 0))) * 100.0 / 65536.0
	var pop_count_short := String(row.get("population_count_text", "")).replace(" 人", "").strip_edges()
	var meters: Array = [
		{"id": "br_%d_pop" % cell, "label": "人口份额",
			"value": clampf(pop_pct / 100.0, 0.0, 1.0),
			"value_text": String(row.get("population_share_text", "%.1f%%" % pop_pct)),
			"status_label": pop_count_short,
			"accent": UITokens.ECO},
		{"id": "br_%d_cash" % cell, "label": "资金份额",
			"value": clampf(cash_pct / 100.0, 0.0, 1.0),
			"value_text": String(row.get("cash_share_text", "%.1f%%" % cash_pct)),
			"status_label": String(row.get("cash_amount_text", "")),
			"accent": UITokens.RESOURCE},
		{"id": "br_%d_bld" % cell, "label": "产业份额",
			"value": clampf(bld_pct / 100.0, 0.0, 1.0),
			"value_text": String(row.get("building_share_text", "%.1f%%" % bld_pct)),
			"status_label": String(row.get("building_asset_text", "")),
			"accent": UITokens.WATER},
	]
	if row.has("satisfaction_percent"):
		var sat_pct := float(row.get("satisfaction_percent", 0.0))
		meters.append({
			"id": "br_%d_sat" % cell, "label": "分支生计",
			"value": clampf(sat_pct / 100.0, 0.0, 1.0),
			"value_text": String(row.get("satisfaction_text", "%.1f%%" % sat_pct)),
			"status_label": "",
			"accent": UITokens.GOOD if sat_pct >= 65.0 else (UITokens.WARN if sat_pct >= 40.0 else UITokens.RISK),
		})
	return meters


static func _ledger_columns() -> Array:
	return [
		{"id": "city", "label": "据点", "min_width": 112.0, "expand": true, "kind": "text", "sortable": true},
		{"id": "prestige", "label": "威望", "width": 104.0, "kind": "bar", "sortable": true},
		{"id": "pop", "label": "族人", "width": 72.0, "kind": "number", "align": "right", "sortable": true},
		{"id": "buildings", "label": "产业", "width": 64.0, "kind": "number", "align": "right", "optional": true, "sortable": true},
		{"id": "effects", "label": "生效与联动", "short_label": "效果", "width": 108.0, "kind": "text", "optional": true, "sortable": true},
		{"id": "actions", "label": "", "width": 84.0, "kind": "actions", "sortable": false},
	]


static func _ledger_rows(owner: FamilyWorkspace, rows: Array) -> Array:
	var out: Array = []
	var stable_id := int(owner._model.get("actions", {}).get("stable_id", 0))
	for raw in rows:
		var b: Dictionary = raw
		var cell := int(b.get("cell", -1))
		var unexplored := bool(b.get("unexplored", false))
		var city := _branch_city_name(b)
		var sub_tag := _short_branch_badge(owner, b)
		var p_level := _parse_prestige_level(b, "prestige_level", "prestige_label")
		var score_pct := float(b.get("prestige_percent",
			float(int(b.get("prestige_score_q16", 0))) * 100.0 / 65536.0))
		var p_label := String(b.get("prestige_label", "0"))
		var pop_count := int(b.get("population_count", 0))
		var disp_pop := int(b.get("dispatchable_population", -1))
		var pop_text := "未知" if unexplored else (
			UITokens.format_compact_number_cn(float(pop_count), 1) if pop_count > 0 \
			else String(b.get("population_share_text", "0")))
		var bld_count := int(b.get("owned_building_count", 0))
		var bld_text := "未知" if unexplored else (
			"%d 栋" % bld_count if b.has("owned_building_count") or bld_count > 0 \
			else String(b.get("building_share_text", "0")))
		var eff_summary := _compact_effect_cell(b)
		var row_actions: Array = []
		if cell >= 0 and not unexplored:
			row_actions.append({"id": "locate", "icon": &"action.fit", "tooltip": "在地图定位此分支"})
			if stable_id != 0 and bool(b.get("is_player_owned", true)):
				var is_pinned := int(owner._pinned_cells.get(stable_id, -1)) == cell
				row_actions.append({"id": "pin", "icon": &"action.pin",
					"tooltip": "取消钉选此分支" if is_pinned else "钉选或改钉此分支"})
			if _can_dispatch_branch(owner, b):
				row_actions.append({"id": "dispatch", "icon": &"map.expedition",
					"tooltip": "从此城派遣家族" + ("（可派 %d 人）" % disp_pop if disp_pop > 0 else "")})
		var tip_parts := PackedStringArray([city])
		if not unexplored:
			tip_parts.append("威望 %s（%.1f%%）· 人口份额 %s" % [
				p_label, score_pct, String(b.get("population_share_text", "0%"))])
			if disp_pop >= 0:
				tip_parts.append("可外派族人：%d" % disp_pop)
			if not eff_summary.is_empty():
				tip_parts.append(eff_summary)
		out.append({
			"id": _branch_row_id(b),
			"muted": unexplored or not bool(b.get("is_player_owned", true)),
			"tooltip": "\n".join(tip_parts),
			"actions": row_actions,
			"cells": {
				"city": {"text": city, "sub": sub_tag,
					"strong": cell >= 0 and cell == owner._current_branch_cell},
				"prestige": {"text": "未探" if unexplored else p_label,
					"value": 0.0 if unexplored else clampf(score_pct / 100.0, 0.0, 1.0),
					"sort": -1.0 if unexplored else float(p_level) * 1000.0 + score_pct,
					"bar_color": UITokens.DOSSIER_OXBLOOD if p_level >= 3 else UITokens.DOSSIER_BRASS},
				"pop": {"text": pop_text, "sort": -1 if unexplored else pop_count,
					"color": UITokens.DOSSIER_VERDIGRIS if disp_pop > 0 else UITokens.DOSSIER_INK},
				"buildings": {"text": bld_text, "sort": -1 if unexplored else bld_count},
				"effects": {"text": eff_summary, "sort": 1 if bool(b.get("has_active_effect", false)) else 0,
					"color": UITokens.DOSSIER_VERDIGRIS if bool(b.get("has_active_effect", false)) else UITokens.DOSSIER_INK_MUTED},
			},
		})
	return out


static func _summary_text(owner: FamilyWorkspace, rows: Array) -> String:
	var domestic := 0
	var dispatchable_branches := 0
	var dispatchable_people := 0
	var has_disp_counts := false
	for raw in rows:
		var b: Dictionary = raw
		if bool(b.get("is_player_owned", true)) and not bool(b.get("unexplored", false)):
			domestic += 1
		if _can_dispatch_branch(owner, b):
			dispatchable_branches += 1
		var dp := int(b.get("dispatchable_population", -1))
		if dp >= 0:
			has_disp_counts = true
			dispatchable_people += dp
	var parts := PackedStringArray(["分支 %d 处" % rows.size()])
	if domestic != rows.size():
		parts.append("本国 %d 处" % domestic)
	if has_disp_counts:
		parts.append("合计可派 %d 人（%d 城）" % [dispatchable_people, dispatchable_branches])
	elif dispatchable_branches > 0:
		parts.append("%d 城可派遣" % dispatchable_branches)
	var transit := int(owner._model.get("header", {}).get("transit_population", 0))
	if transit > 0:
		parts.append("另 %s 人开拓在途" % UITokens.format_compact_number_cn(float(transit), 1))
	return " · ".join(parts)


static func _filter_rows(owner: FamilyWorkspace, rows: Array) -> Array:
	if owner._branch_filter == "all":
		return rows
	var out: Array = []
	for raw in rows:
		var b: Dictionary = raw
		if owner._branch_filter == "domestic":
			if bool(b.get("is_player_owned", true)) and not bool(b.get("unexplored", false)):
				out.append(b)
		elif owner._branch_filter == "dispatchable":
			if _can_dispatch_branch(owner, b):
				out.append(b)
	return out


static func _resolve_selected_branch(owner: FamilyWorkspace, filtered: Array, _all_rows: Array) -> Dictionary:
	if filtered.is_empty():
		return {}
	for raw in filtered:
		var b: Dictionary = raw
		if int(b.get("cell", -1)) == owner._selected_branch_cell:
			return b
	for raw in filtered:
		var b: Dictionary = raw
		if int(b.get("cell", -1)) == owner._current_branch_cell:
			owner._selected_branch_cell = owner._current_branch_cell
			return b
	var first: Dictionary = filtered[0]
	owner._selected_branch_cell = int(first.get("cell", -1))
	return first


static func _can_dispatch_branch(owner: FamilyWorkspace, row: Dictionary) -> bool:
	if row.has("can_dispatch"):
		return bool(row.get("can_dispatch", false))
	return owner._colonization_available(int(row.get("cell", -1)))


static func _branch_row_id(row: Dictionary) -> String:
	return String(row.get("id", "branch:%d" % int(row.get("cell", -1))))


static func _branch_city_name(row: Dictionary) -> String:
	if bool(row.get("unexplored", false)):
		return "未探索区域"
	var settlement := String(row.get("settlement_name", "")).strip_edges()
	if not settlement.is_empty():
		return settlement
	var loc := String(row.get("location_label", "")).strip_edges()
	if not loc.is_empty():
		return loc
	return "地块 %d" % int(row.get("cell", -1))


static func _short_branch_badge(owner: FamilyWorkspace, row: Dictionary) -> String:
	if bool(row.get("unexplored", false)):
		return "未探"
	var cell := int(row.get("cell", -1))
	var tags := PackedStringArray()
	if cell >= 0 and cell == owner._current_branch_cell:
		tags.append("当前")
	if bool(row.get("is_home", false)) and bool(row.get("is_origin", false)):
		tags.append("本宅")
	elif bool(row.get("is_home", false)):
		tags.append("主支")
	elif bool(row.get("is_origin", false)):
		tags.append("起源")
	if not bool(row.get("is_player_owned", true)):
		tags.append("域外")
	elif bool(row.get("fog_hidden", false)):
		tags.append("迷雾")
	return "·".join(tags)


static func _branch_tags(owner: FamilyWorkspace, row: Dictionary) -> Array[String]:
	var tags: Array[String] = []
	var cell := int(row.get("cell", -1))
	if cell >= 0 and cell == owner._current_branch_cell:
		tags.append("当前查看")
	if bool(row.get("is_home", false)) and bool(row.get("is_origin", false)):
		tags.append("家族本宅")
	else:
		if bool(row.get("is_home", false)):
			tags.append("主支")
		if bool(row.get("is_origin", false)):
			tags.append("起源地")
	var country := String(row.get("country_name", "")).strip_edges()
	if bool(row.get("unexplored", false)):
		tags.append("未探索")
	elif not bool(row.get("is_player_owned", true)):
		tags.append("域外 · %s" % country if not country.is_empty() else "域外领土")
	elif not country.is_empty():
		tags.append("本国 · %s" % country)
	if bool(row.get("fog_hidden", false)) and not bool(row.get("unexplored", false)):
		tags.append("迷雾中")
	var stable_id := int(owner._model.get("actions", {}).get("stable_id", 0))
	if stable_id != 0 and int(owner._pinned_cells.get(stable_id, -1)) == cell:
		tags.append("已钉选")
	return tags


static func _compact_effect_cell(row: Dictionary) -> String:
	if bool(row.get("unexplored", false)):
		return "未知"
	var syn: Array = row.get("synergy_lines", [])
	for line in syn:
		var text := String(line).strip_edges()
		if text.begins_with("◆"):
			return text
	var active: Array = row.get("active_effect_lines", [])
	for line in active:
		var text := String(line).strip_edges()
		if text.begins_with("已生效"):
			return text.get_slice("  ", 0)
	if not active.is_empty():
		return String(active[0]).get_slice("  ", 0)
	if not syn.is_empty():
		return String(syn[0])
	return ""


static func _parse_prestige_level(row: Dictionary, int_key: String, str_key: String) -> int:
	var lvl := int(row.get(int_key, 0))
	if lvl > 0:
		return lvl
	var s := String(row.get(str_key, ""))
	var idx := ["0", "I", "II", "III", "IV", "V"].find(s)
	if idx <= 0:
		idx = ["0", "Ⅰ", "Ⅱ", "Ⅲ", "Ⅳ", "Ⅴ"].find(s)
	return maxi(0, idx)


static func _make_chip_button(label_text: String, toggle: bool) -> Button:
	var btn := FamilyWorkspace.FamilyButtonScene.instantiate() as Button
	btn.text = label_text
	btn.toggle_mode = toggle
	btn.focus_mode = Control.FOCUS_ALL
	btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	btn.custom_minimum_size = Vector2(0.0, 32.0)
	btn.theme_type_variation = &"PKDossierChip"
	return btn


static func _fill_chips(host: Control, items: Array[String], positive: bool) -> void:
	for child in host.get_children():
		host.remove_child(child)
		child.queue_free()
	for text in items:
		var clean := text.strip_edges()
		if clean.is_empty():
			continue
		var chip := FamilyWorkspace.FamilyLabelScene.instantiate() as Label
		chip.text = clean
		chip.autowrap_mode = TextServer.AUTOWRAP_OFF
		chip.clip_text = false
		chip.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		var is_warn := clean.begins_with("域外") or clean.begins_with("迷雾") or clean.begins_with("未探索")
		chip.theme_type_variation = &"FamilyTraitBadgeNeg" if is_warn \
			else (&"FamilyTraitBadgePos" if positive or clean == "当前查看" or clean == "已钉选" else &"PKBadgeLabel")
		host.add_child(chip)
	host.visible = host.get_child_count() > 0
