extends RefCounted

## Builds the detailed trait, preference, effect, and person pages with explicit node refs.


static func _build_trait_page(owner: FamilyWorkspace, page: VBoxContainer, rows: Array) -> void:
	if rows.is_empty():
		owner._add_empty_label(page, "暂无特性")
		return
	owner._add_section_label(page, "家风特性")
	for raw in rows:
		var row: Dictionary = raw
		var card := owner._new_card()
		page.add_child(card)
		var body := owner._card_body(card)
		var header_row := owner._add_title_value_row(body, String(row.get("name", "特性")),
			String(row.get("kind_label", row.get("value", "附加特性"))))
		var badges_flow := FamilyWorkspace.FamilyFlowScene.instantiate() as HFlowContainer
		badges_flow.name = "TraitBadges"
		body.add_child(badges_flow)
		var badges_sig := _populate_trait_badges(badges_flow, row)
		var detail := String(row.get("detail", "无"))
		var detail_label := owner._add_wrapped_label(body, detail, true)
		detail_label.name = "Detail"
		var effect_summary := String(row.get("effect_summary", ""))
		var show_summary := not effect_summary.strip_edges().is_empty() and \
			owner._family_display_key(effect_summary) != owner._family_display_key(detail)
		var effect_label := owner._add_wrapped_label(body, effect_summary if show_summary else "", false)
		effect_label.name = "EffectSummary"
		effect_label.visible = show_summary
		card.set_meta("refs", {
			"title": header_row.get_node("Title"),
			"kind": header_row.get_node("Value"),
			"badges_host": badges_flow,
			"badges_sig": badges_sig,
			"detail": detail_label,
			"effect_summary": effect_label,
		})


static func _populate_trait_badges(host: Control, item: Dictionary) -> String:
	for child in host.get_children():
		host.remove_child(child)
		child.queue_free()
	var badges: Array = item.get("badges", [])
	if badges.is_empty():
		badges = FamilyBuffCopy.extract_trait_badges(String(item.get("detail", "")))
	var sig_parts: Array[String] = []
	for i in range(mini(3, badges.size())):
		var badge_data: Dictionary = badges[i]
		var badge_text := String(badge_data.get("text", "")).strip_edges()
		if badge_text.is_empty():
			continue
		var positive := bool(badge_data.get("positive", true))
		sig_parts.append("%s:%s" % ["+" if positive else "-", badge_text])
		var pill := FamilyWorkspace.FamilyLabelScene.instantiate() as Label
		pill.text = badge_text
		pill.autowrap_mode = TextServer.AUTOWRAP_OFF
		pill.clip_text = false
		pill.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		pill.theme_type_variation = &"FamilyTraitBadgePos" if positive else &"FamilyTraitBadgeNeg"
		host.add_child(pill)
	if badges.size() > 3:
		var more := FamilyWorkspace.FamilyLabelScene.instantiate() as Label
		more.text = "+%d 项" % (badges.size() - 3)
		more.autowrap_mode = TextServer.AUTOWRAP_OFF
		more.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		more.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		var all_names := PackedStringArray()
		for badge_value in badges:
			all_names.append(String((badge_value as Dictionary).get("text", "")))
		more.tooltip_text = " · ".join(all_names)
		more.theme_type_variation = &"FamilyMutedLabel"
		host.add_child(more)
		sig_parts.append("more:%d" % (badges.size() - 3))
	host.visible = host.get_child_count() > 0
	return "|".join(sig_parts)


static func _build_preference_page(owner: FamilyWorkspace, page: VBoxContainer, rows: Array) -> void:
	if rows.is_empty():
		owner._add_empty_label(page, "暂无显著偏好")
		return
	var current_axis := ""
	for raw in rows:
		var row: Dictionary = raw
		var axis_name := String(row.get("axis_name", "行为"))
		if axis_name != current_axis:
			current_axis = axis_name
			owner._add_section_label(page, "%s偏好 · 竖线为 100%% 常规基准" % axis_name)
		var card := owner._new_card()
		page.add_child(card)
		var body := owner._card_body(card)
		var top_row := FamilyWorkspace.FamilyHBoxScene.instantiate() as HBoxContainer
		top_row.add_theme_constant_override("separation", 8)
		body.add_child(top_row)
		var badge := FamilyWorkspace.IconBadgeScene.instantiate() as IconBadge
		badge.custom_minimum_size = Vector2(22.0, 22.0)
		var factor_pct := float(row.get("factor_percent", 100.0))
		var accent := UITokens.GOOD if factor_pct >= 105.0 \
			else (UITokens.RISK if factor_pct <= 95.0 else UITokens.WARN)
		badge.set_semantic(FamilyWorkspace.OverviewPage._preference_icon_key(owner, row), accent)
		top_row.add_child(badge)
		var title_label := FamilyWorkspace.FamilyLabelScene.instantiate() as Label
		title_label.name = "Title"
		title_label.text = String(row.get("name", "偏好"))
		title_label.tooltip_text = title_label.text
		title_label.clip_text = true
		title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_label.theme_type_variation = &"FamilyStrongLabel"
		title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		top_row.add_child(title_label)
		var value_label := FamilyWorkspace.FamilyLabelScene.instantiate() as Label
		value_label.name = "Value"
		value_label.text = String(row.get("factor_text", row.get("value", "100%")))
		value_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		value_label.clip_text = true
		value_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value_label.size_flags_stretch_ratio = 0.65
		value_label.theme_type_variation = &"PKDossierValue"
		value_label.add_theme_color_override("font_color",
			UITokens.DOSSIER_VERDIGRIS if factor_pct >= 105.0 \
			else (UITokens.DOSSIER_OXBLOOD if factor_pct <= 95.0 else UITokens.DOSSIER_INK))
		top_row.add_child(value_label)
		var meter := FamilyWorkspace.MeterListScene.instantiate() as InspectorMeterList
		meter.name = "PrefMeter"
		meter.set_meters([_preference_meter_dict(owner, row)])
		body.add_child(meter)
		card.set_meta("refs", {
			"title": title_label,
			"value": value_label,
			"badge": badge,
			"meter": meter,
		})


static func _preference_meter_dict(_owner: FamilyWorkspace, row: Dictionary) -> Dictionary:
	var factor_pct := float(row.get("factor_percent", 100.0))
	var signed_delta := factor_pct - 100.0
	var delta_text := "%s%.0f%%" % [
		"+" if signed_delta >= 0.0 else "−", absf(signed_delta)]
	var accent := UITokens.GOOD if factor_pct >= 105.0 \
		else (UITokens.RISK if factor_pct <= 95.0 else UITokens.WARN)
	var stance := "偏爱" if factor_pct >= 105.0 \
		else ("抑制" if factor_pct <= 95.0 else "常规")
	return {
		"id": String(row.get("id", row.get("name", "pref"))),
		"label": String(row.get("axis_name", "权重")),
		"value": clampf(factor_pct / 200.0, 0.0, 1.0),
		"marker": 0.5,
		"value_text": delta_text,
		"status_label": stance,
		"accent": accent,
	}


static func _effect_status_text(row: Dictionary) -> String:
	if String(row.get("kind", "")) == "effect":
		var p_level := int(row.get("prestige_level", 0))
		var base_caption := String(row.get("base_caption", "")).strip_edges()
		if p_level <= 0 and not base_caption.is_empty():
			return "稀有效果 · %s" % base_caption
		if p_level <= 0:
			return "威望 Ⅰ 解锁"
		return "稀有效果 · 威望 %s" % CellInspectorViewModel._prestige_text(p_level)
	return String(row.get("value", ""))


static func _build_effect_page(owner: FamilyWorkspace, page: VBoxContainer, rows: Array) -> void:
	if rows.is_empty():
		owner._add_empty_label(page, "暂无独特效果")
		return
	var current_cell := -999999
	for raw in rows:
		var row: Dictionary = raw
		var cell := int(row.get("cell", -1))
		if cell != current_cell:
			current_cell = cell
			var settlement := String(row.get("settlement_name", "")).strip_edges()
			var section_title := settlement if not settlement.is_empty() \
				else ("地块 %d" % cell if cell >= 0 else "家族整体")
			owner._add_section_label(page, section_title)
		var card := owner._new_card()
		page.add_child(card)
		var body := owner._card_body(card)
		var p_level := int(row.get("prestige_level", 0))
		var header_row := owner._add_title_value_row(body,
			String(row.get("title", row.get("name", "效果"))), _effect_status_text(row))
		var detail_text := String(row.get("detail", "")).strip_edges()
		var detail_label := owner._add_wrapped_label(body, detail_text, true)
		detail_label.name = "Detail"
		detail_label.visible = not detail_text.is_empty()
		var tier_refs: Array = []
		var tiers: Array = row.get("tier_statements", [])
		if not tiers.is_empty():
			var ladder := FamilyWorkspace.FamilyVBoxScene.instantiate() as VBoxContainer
			ladder.name = "TierLadder"
			ladder.add_theme_constant_override("separation", 4)
			body.add_child(ladder)
			for tier_idx in range(tiers.size()):
				var tier_panel := FamilyWorkspace.FamilyCardScene.instantiate() as PanelContainer
				ladder.add_child(tier_panel)
				var tier_body := owner._card_body(tier_panel)
				var tier_label := FamilyWorkspace.FamilyLabelScene.instantiate() as Label
				tier_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				tier_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				tier_body.add_child(tier_label)
				tier_refs.append({"panel": tier_panel, "label": tier_label, "tier": tier_idx + 1})
			apply_tier_ladder(tier_refs, tiers, p_level)
		var trigger_meter: InspectorMeterList = null
		if String(row.get("kind", "")) == "trigger":
			trigger_meter = FamilyWorkspace.MeterListScene.instantiate() as InspectorMeterList
			trigger_meter.name = "TriggerMeter"
			trigger_meter.set_meters([{
				"id": String(row.get("id", "trigger")),
				"label": "触发进度",
				"value": clampf(float(row.get("progress_ratio", 0.0)), 0.0, 1.0),
				"value_text": "%d / %d" % [int(row.get("progress", 0)), int(row.get("threshold", 1))],
				"status_label": "已触发 %d 次" % int(row.get("completed", 0)),
				"accent": UITokens.WARN,
			}])
			body.add_child(trigger_meter)
		card.set_meta("refs", {
			"title": header_row.get_node("Title"),
			"status": header_row.get_node("Value"),
			"detail": detail_label,
			"tier_refs": tier_refs,
			"trigger_meter": trigger_meter,
		})


static func apply_tier_ladder(tier_refs: Array, tiers: Array, prestige_level: int) -> void:
	for idx in range(mini(tier_refs.size(), tiers.size())):
		var ref: Dictionary = tier_refs[idx]
		var tier_num := int(ref.get("tier", idx + 1))
		var is_active := tier_num == prestige_level
		var panel := ref.panel as PanelContainer
		var label := ref.label as Label
		panel.theme_type_variation = &"FamilyTierActive" if is_active else &"FamilyTierLocked"
		var prefix := "【当前生效】" if is_active \
			else ("【已达成】" if tier_num < prestige_level else "【待解锁】")
		label.text = "%s %s" % [prefix, String(tiers[idx])]
		label.theme_type_variation = &"FamilyStrongLabel" if is_active else &"FamilyMutedLabel"


static func _person_subtitle_text(row: Dictionary) -> String:
	var prof := String(row.get("profession", "")).strip_edges()
	var building := String(row.get("building", "")).strip_edges()
	var city := String(row.get("settlement_name", "")).strip_edges()
	var sub_parts := PackedStringArray()
	if not prof.is_empty():
		sub_parts.append(prof)
	if not building.is_empty():
		sub_parts.append("执掌 %s" % building)
	if not city.is_empty():
		sub_parts.append(city)
	if bool(row.get("is_historical_figure", false)):
		sub_parts.append("家族分支威望 +10%")
	return " · ".join(sub_parts) if not sub_parts.is_empty() else "家族本宅"


static func _build_people_page(owner: FamilyWorkspace, page: VBoxContainer, rows: Array) -> void:
	if rows.is_empty():
		owner._add_empty_label(page, "尚无记名人物")
		return
	var table := DossierLedgerTable.new()
	table.name = "PeoplePageLedger"
	table.row_height = 28.0
	table.set_columns(FamilyWorkspace.OverviewPage._people_ledger_columns(owner), "worth", true)
	table.set_rows(FamilyWorkspace.OverviewPage._people_ledger_rows(owner, rows))
	page.add_child(table)
	var grid := FamilyWorkspace.FamilyGridScene.instantiate() as GridContainer
	grid.name = "PeoplePageGrid"
	grid.columns = 1
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 12)
	page.add_child(grid)
	var cards_by_id := {}
	for raw in rows:
		var row: Dictionary = raw
		var person_id := String(row.get("id", row.get("name", "person")))
		var card := owner._new_card()
		grid.add_child(card)
		cards_by_id[person_id] = card
		var card_body := owner._card_body(card)
		var is_historical := bool(row.get("is_historical_figure", false))
		var top_rule := ColorRect.new()
		top_rule.name = "HistoricalTopRule"
		top_rule.custom_minimum_size = Vector2(0.0, 3.0)
		top_rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_rule.color = UITokens.ERA_BADGE_GOLD
		top_rule.visible = is_historical
		card_body.add_child(top_rule)
		var horizontal := FamilyWorkspace.FamilyHBoxScene.instantiate() as HBoxContainer
		horizontal.add_theme_constant_override("separation", 10)
		card_body.add_child(horizontal)
		var portrait := FamilyWorkspace.FamilyTextureScene.instantiate() as TextureRect
		portrait.name = "Portrait"
		portrait.custom_minimum_size = Vector2(44.0, 52.0)
		portrait.texture = IconCatalog.texture_for_key(&"family.workspace.person")
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		horizontal.add_child(portrait)
		var text_box := FamilyWorkspace.FamilyVBoxScene.instantiate() as VBoxContainer
		text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_box.add_theme_constant_override("separation", 2)
		horizontal.add_child(text_box)
		var header_row := owner._add_title_value_row(text_box,
			String(row.get("name", "未命名人物")), String(row.get("role", "家族成员")))
		var title_node := header_row.get_node("Title") as Label
		_apply_historical_person_card_style(card, top_rule, portrait, title_node, is_historical)
		var sub_label := owner._add_wrapped_label(text_box, _person_subtitle_text(row), true)
		sub_label.name = "Subtitle"
		var fact_cells := _person_fact_cells(owner, row)
		var facts := FamilyWorkspace.FactGridScene.instantiate() as InspectorFactGrid
		facts.name = "PersonFacts"
		facts.visible = not fact_cells.is_empty()
		if facts.visible:
			facts.set_facts(fact_cells)
		card_body.add_child(facts)
		var cashflow_bar := DossierDivergingBar.new()
		cashflow_bar.name = "PersonCashflowBar"
		_update_person_cashflow_bar(owner, cashflow_bar, row)
		card_body.add_child(cashflow_bar)
		card.set_meta("refs", {
			"person_id": person_id,
			"card": card,
			"top_rule": top_rule,
			"portrait": portrait,
			"title": title_node,
			"role": header_row.get_node("Value"),
			"sub": sub_label,
			"facts": facts,
			"cashflow": cashflow_bar,
		})
	table.row_selected.connect(func(row_id: Variant) -> void:
		table.selected_id = row_id
		table.queue_redraw()
		var target := cards_by_id.get(String(row_id)) as Control
		if target != null and owner._page_scroll != null:
			owner._page_scroll.ensure_control_visible(target))


static func _person_fact_cells(_owner: FamilyWorkspace, row: Dictionary) -> Array:
	var person_id := String(row.get("id", row.get("name", "person")))
	var net_worth := String(row.get("net_worth_text", ""))
	if net_worth.is_empty():
		return []
	var cash := String(row.get("cash_claim_text", ""))
	var equity := String(row.get("equity_share_text", "—"))
	var attr_asset := String(row.get("attributed_asset_text", ""))
	var net_flow := String(row.get("net_cashflow_text", "—"))
	var sat := String(row.get("satisfaction_text", "—"))
	return [
		{"id": "%s_worth" % person_id, "title": "个人净资产", "money": true, "value": net_worth,
			"subtitle": "现金 %s" % cash if not cash.is_empty() else "",
			"icon": "metric.treasury", "accent": UITokens.RESOURCE},
		{"id": "%s_equity" % person_id, "title": "家族股权占比", "value": equity,
			"subtitle": "权益 %s" % attr_asset if not attr_asset.is_empty() else "",
			"icon": "economy.building", "accent": UITokens.WARN},
		{"id": "%s_flow" % person_id, "title": "周期净收支", "money": true, "value": net_flow,
			"icon": "country.economy",
			"accent": UITokens.RISK if net_flow.begins_with("−") else UITokens.GOOD},
		{"id": "%s_sat" % person_id, "title": "生存满足", "value": sat,
			"icon": "population.heart", "accent": UITokens.ECO},
	]


static func _update_person_cashflow_bar(_owner: FamilyWorkspace, bar: DossierDivergingBar, row: Dictionary) -> void:
	var has_flow := row.has("income_val") or row.has("expense_val")
	bar.visible = has_flow
	if not has_flow:
		return
	var exp_val := float(row.get("expense_val", 0.0))
	var inc_val := float(row.get("income_val", 0.0))
	var exp_text := String(row.get("expense_text", "0"))
	var inc_text := String(row.get("income_text", "0"))
	bar.set_values("周期消费与税负", exp_val, exp_text, "周期薪资与分红", inc_val, inc_text)


static func _apply_historical_person_card_style(card: PanelContainer, top_rule: Control,
		portrait: TextureRect, title_label: Label, is_historical: bool) -> void:
	if top_rule != null:
		top_rule.visible = is_historical
	if title_label != null:
		if is_historical:
			title_label.add_theme_color_override("font_color", UITokens.ERA_BADGE_GOLD.darkened(0.24))
		else:
			title_label.remove_theme_color_override("font_color")
	if portrait != null:
		portrait.self_modulate = Color(1.0, 0.94, 0.78, 1.0) if is_historical else Color.WHITE
	if card != null:
		if is_historical:
			var box := StyleBoxFlat.new()
			box.bg_color = Color(0.985, 0.96, 0.89, 1.0)
			box.border_color = UITokens.ERA_BADGE_GOLD
			box.set_border_width_all(1)
			box.border_width_top = 2
			box.set_corner_radius_all(4)
			box.set_content_margin_all(10)
			card.add_theme_stylebox_override("panel", box)
		else:
			card.remove_theme_stylebox_override("panel")
