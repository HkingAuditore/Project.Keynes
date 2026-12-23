extends RefCounted

## Applies live family updates via explicit node refs and refreshes navigation and headings.


static func _refresh_page(owner: FamilyWorkspace, page_id: String) -> void:
	var rows := owner._page_rows(page_id)
	var signature := owner._shape_signature_for_page(page_id, rows)
	if String(owner._page_signatures.get(page_id, "")) != signature:
		owner._ensure_page(page_id)
		return
	var page := owner._page_cache.get(page_id) as Control
	if page == null:
		return
	if page_id == "overview":
		_refresh_overview_page(owner, page)
		return
	if page_id == "branches":
		FamilyWorkspace.BranchPage.refresh_page(owner, page, rows)
		return
	if page_id == "people":
		var people_ledger := page.find_child("PeoplePageLedger", true, false) as DossierLedgerTable
		if people_ledger != null:
			people_ledger.set_rows(FamilyWorkspace.OverviewPage._people_ledger_rows(owner, rows))
	var row_index := 0
	for card in owner._find_cards(page):
		if row_index >= rows.size():
			break
		_apply_card_live(owner, page_id, card, rows[row_index])
		row_index += 1


static func _apply_card_live(owner: FamilyWorkspace, page_id: String, card: PanelContainer, row_value: Variant) -> void:
	var row: Dictionary = row_value
	var refs: Dictionary = card.get_meta("refs", {})
	if refs.is_empty():
		return
	match page_id:
		"traits":
			var title := refs.get("title") as Label
			var kind := refs.get("kind") as Label
			var badges_host := refs.get("badges_host") as Control
			var detail_label := refs.get("detail") as Label
			var effect_label := refs.get("effect_summary") as Label
			if title != null:
				title.text = String(row.get("name", "特性"))
				title.tooltip_text = title.text
			if kind != null:
				kind.text = String(row.get("kind_label", row.get("value", "附加特性")))
			var detail := String(row.get("detail", "无"))
			if badges_host != null:
				var next_sig := _trait_badge_signature(row)
				if next_sig != String(refs.get("badges_sig", "")):
					refs["badges_sig"] = FamilyWorkspace.DossierPages._populate_trait_badges(badges_host, row)
					card.set_meta("refs", refs)
			if detail_label != null:
				detail_label.text = detail
			if effect_label != null:
				var effect_summary := String(row.get("effect_summary", ""))
				var show_summary := not effect_summary.strip_edges().is_empty() and \
					owner._family_display_key(effect_summary) != owner._family_display_key(detail)
				effect_label.text = effect_summary if show_summary else ""
				effect_label.visible = show_summary
		"preferences":
			var title := refs.get("title") as Label
			var value := refs.get("value") as Label
			var badge := refs.get("badge") as IconBadge
			var meter := refs.get("meter") as InspectorMeterList
			var factor_pct := float(row.get("factor_percent", 100.0))
			if title != null:
				title.text = String(row.get("name", "偏好"))
				title.tooltip_text = title.text
			if value != null:
				value.text = String(row.get("factor_text", row.get("value", "100%")))
				value.add_theme_color_override("font_color",
					UITokens.DOSSIER_VERDIGRIS if factor_pct >= 105.0 \
					else (UITokens.DOSSIER_OXBLOOD if factor_pct <= 95.0 else UITokens.DOSSIER_INK))
			if badge != null:
				var accent := UITokens.GOOD if factor_pct >= 105.0 \
					else (UITokens.RISK if factor_pct <= 95.0 else UITokens.WARN)
				badge.set_semantic(FamilyWorkspace.OverviewPage._preference_icon_key(owner, row), accent)
			if meter != null:
				meter.set_meters([FamilyWorkspace.DossierPages._preference_meter_dict(owner, row)])
		"effects":
			var title := refs.get("title") as Label
			var status := refs.get("status") as Label
			var detail_label := refs.get("detail") as Label
			if title != null:
				title.text = String(row.get("title", row.get("name", "效果")))
				title.tooltip_text = title.text
			if status != null:
				status.text = FamilyWorkspace.DossierPages._effect_status_text(row)
			if detail_label != null:
				var detail_text := String(row.get("detail", "")).strip_edges()
				detail_label.text = detail_text
				detail_label.visible = not detail_text.is_empty()
			var tier_refs: Array = refs.get("tier_refs", [])
			var tiers: Array = row.get("tier_statements", [])
			if not tier_refs.is_empty() and not tiers.is_empty():
				FamilyWorkspace.DossierPages.apply_tier_ladder(
					tier_refs, tiers, int(row.get("prestige_level", 0)))
			var trig_meter := refs.get("trigger_meter") as InspectorMeterList
			if trig_meter != null:
				trig_meter.set_meters([{
					"id": String(row.get("id", "trigger")),
					"label": "触发进度",
					"value": clampf(float(row.get("progress_ratio", 0.0)), 0.0, 1.0),
					"value_text": "%d / %d" % [int(row.get("progress", 0)), int(row.get("threshold", 1))],
					"status_label": "已触发 %d 次" % int(row.get("completed", 0)),
					"accent": UITokens.WARN,
				}])
		"people":
			var person_card := refs.get("card") as PanelContainer
			var top_rule := refs.get("top_rule") as Control
			var portrait := refs.get("portrait") as TextureRect
			var title := refs.get("title") as Label
			var role := refs.get("role") as Label
			var sub := refs.get("sub") as Label
			var facts := refs.get("facts") as InspectorFactGrid
			var cashflow := refs.get("cashflow") as DossierDivergingBar
			if title != null:
				title.text = String(row.get("name", "未命名人物"))
				title.tooltip_text = title.text
			FamilyWorkspace.DossierPages._apply_historical_person_card_style(
				person_card, top_rule, portrait, title, bool(row.get("is_historical_figure", false)))
			if role != null:
				role.text = String(row.get("role", "家族成员"))
			if sub != null:
				sub.text = FamilyWorkspace.DossierPages._person_subtitle_text(row)
			if facts != null:
				var fact_cells := FamilyWorkspace.DossierPages._person_fact_cells(owner, row)
				facts.visible = not fact_cells.is_empty()
				if facts.visible:
					facts.set_facts(fact_cells)
			if cashflow != null:
				FamilyWorkspace.DossierPages._update_person_cashflow_bar(owner, cashflow, row)


static func _trait_badge_signature(row: Dictionary) -> String:
	var badges: Array = row.get("badges", [])
	if badges.is_empty():
		badges = FamilyBuffCopy.extract_trait_badges(String(row.get("detail", "")))
	var parts: Array[String] = []
	for i in range(mini(3, badges.size())):
		var b: Dictionary = badges[i]
		var txt := String(b.get("text", "")).strip_edges()
		if txt.is_empty():
			continue
		parts.append("%s:%s" % ["+" if bool(b.get("positive", true)) else "-", txt])
	if badges.size() > 3:
		parts.append("more:%d" % (badges.size() - 3))
	return "|".join(parts)


static func _refresh_overview_page(owner: FamilyWorkspace, page: Control) -> void:
	var overview: Dictionary = owner._model.get("pages", {}).get("overview", {})
	var branches: Array = overview.get("branches", [])
	var ladder := page.find_child("OverviewPrestigeLadder", true, false) as Control
	if ladder != null:
		FamilyWorkspace.OverviewPage._refresh_prestige_ladder(owner, ladder, branches)
	var pref_bars := page.find_child("OverviewPrefBars", true, false) as DossierBarList
	if pref_bars != null:
		pref_bars.set_rows(FamilyWorkspace.OverviewPage._build_preference_bar_rows(
			owner, overview.get("preferences", [])))
	var ring_grid := page.find_child("OverviewRingGrid", true, false) as Control
	if ring_grid != null:
		FamilyWorkspace.OverviewPage._refresh_overview_rings(owner, ring_grid, branches)
	var branch_meters := page.find_child("OverviewBranchMeters", true, false) as InspectorMeterList
	if branch_meters != null:
		branch_meters.set_meters(FamilyWorkspace.OverviewPage._build_overview_branch_meters(
			owner, branches))
	var branch_meta := page.find_child("BranchMetaLabel", true, false) as Label
	if branch_meta != null:
		branch_meta.text = FamilyWorkspace.OverviewPage._overview_branch_meta_text(owner, branches)
	for section_key in ["traits", "effects"]:
		var card := page.find_child("Overview%s" % section_key.capitalize(),
			true, false) as PanelContainer
		if card == null:
			continue
		var items: Array = overview.get(section_key, [])
		for item_index in range(items.size()):
			var item_root := card.find_child("Item%d" % item_index, true, false) as Control
			if item_root == null:
				continue
			var item: Dictionary = items[item_index]
			var name_label := item_root.find_child("Name", true, false) as Label
			var value_label := item_root.find_child("Value", true, false) as Label
			var detail_label := item_root.find_child("Detail", true, false) as Label
			if name_label != null:
				name_label.text = String(item.get("name", item.get("title", "记录")))
				name_label.tooltip_text = name_label.text
			if value_label != null:
				value_label.text = FamilyWorkspace.OverviewPage._overview_item_value_text(
					owner, section_key, item)
				value_label.tooltip_text = value_label.text
			if detail_label != null:
				detail_label.text = FamilyWorkspace.OverviewPage._overview_item_detail_text(
					owner, section_key, item)
				detail_label.tooltip_text = detail_label.text
			if section_key == "traits":
				var badges_host := item_root.find_child("TraitBadges", true, false) as Control
				if badges_host != null:
					var next_sig := _trait_badge_signature(item)
					if next_sig != String(badges_host.get_meta("badges_sig", "")):
						badges_host.set_meta("badges_sig",
							FamilyWorkspace.DossierPages._populate_trait_badges(badges_host, item))
	var people_card := page.find_child("OverviewPeople", true, false) as PanelContainer
	if people_card == null:
		return
	var people: Array = overview.get("people", [])
	for person_index in range(people.size()):
		var person_root := people_card.find_child("Person%d" % person_index,
			true, false) as Control
		if person_root == null:
			continue
		var person: Dictionary = people[person_index]
		var name_label := person_root.find_child("Name", true, false) as Label
		var role_label := person_root.find_child("Role", true, false) as Label
		var metrics_label := person_root.find_child("PersonMetrics", true, false) as Label
		if name_label != null:
			name_label.text = String(person.get("name", "未命名人物"))
		if role_label != null:
			role_label.text = String(person.get("value", person.get("role", "家族成员")))
		if metrics_label != null:
			metrics_label.text = FamilyWorkspace.OverviewPage._person_overview_metrics_text(
				owner, person)


# ── 页头、DossierKpiCard 摘要条与导航状态同步 ───────────────────────────
static func _update_header(owner: FamilyWorkspace) -> void:
	var header: Dictionary = owner._model.get("header", {})
	owner._title.text = String(header.get("name", "家族"))
	owner._title.tooltip_text = owner._title.text
	owner._subtitle.text = String(header.get("subtitle", ""))
	owner._subtitle.tooltip_text = owner._subtitle.text
	owner._prestige_value.text = String(header.get("prestige_progress_text", "0%"))
	owner._prestige_caption.text = "威望 %s" % String(header.get("prestige_label", "0"))
	var prestige_tip := "当前分支威望 %s · 综合得分 %s" % [
		String(header.get("prestige_label", "0")),
		String(header.get("prestige_progress_text", "0%"))]
	if owner._prestige_plate != null:
		owner._prestige_plate.tooltip_text = prestige_tip
	if owner._prestige_badge != null:
		owner._prestige_badge.tooltip_text = prestige_tip


static func _update_summary(owner: FamilyWorkspace, live_patch: bool = false) -> void:
	var items: Array = owner._model.get("summary", [])
	var header: Dictionary = owner._model.get("header", {})
	var icon_map := {
		0: &"family.house",
		1: &"metric.treasury",
		2: &"economy.building",
		3: &"technology.milestone",
	}
	for index in range(owner._kpi_cards.size()):
		var card := owner._kpi_cards[index]
		var item: Dictionary = items[index] if index < items.size() else {}
		var title_str := String(item.get("label", ""))
		var value_str := String(item.get("value", "—"))
		var caption_str := String(item.get("caption", ""))
		var is_money := bool(item.get("money", index == 1))
		var tone_str := ""
		if index == 3:
			var origin_name := String(header.get("origin_settlement_name", "")).strip_edges()
			if caption_str.is_empty() and not origin_name.is_empty():
				caption_str = "起源 · %s" % origin_name
		var sig := "%s|%s|%s|%s|%s" % [title_str, value_str, caption_str, tone_str, str(is_money)]
		var slot := "kpi_%d" % index
		if live_patch and String(owner._kpi_signatures.get(slot, "")) == sig:
			continue
		owner._kpi_signatures[slot] = sig
		card.set_metric({
			"id": String(item.get("id", slot)),
			"title": title_str,
			"kind": "text",
			"money": is_money,
			"text": value_str,
			"value": CellInspectorViewModel._parse_leading_float(value_str, 0.0),
			"caption": caption_str,
			"tone": tone_str,
			"icon": icon_map.get(index, &"summary.overview"),
		})


static func _update_nav_state(owner: FamilyWorkspace) -> void:
	for page_id in FamilyWorkspace.PAGE_ORDER:
		var active := page_id == owner._current_page
		if owner._nav_buttons.has(page_id):
			(owner._nav_buttons[page_id] as Button).set_pressed_no_signal(active)
		if owner._nav_labels.has(page_id):
			var nav_label := owner._nav_labels[page_id] as Label
			nav_label.add_theme_color_override("font_color",
				Color("#fff0c8") if active else Color("#3a2414"))
			nav_label.add_theme_color_override("font_outline_color",
				Color(0.18, 0.06, 0.03, 0.55) if active \
				else Color(1.0, 0.93, 0.76, 0.0))
			nav_label.add_theme_constant_override("outline_size", 2 if active else 1)
		if owner._nav_icons.has(page_id):
			var nav_icon := owner._nav_icons[page_id] as TextureRect
			nav_icon.modulate = Color(1.08, 1.05, 0.98, 1.0) if active else Color.WHITE
		if owner._mobile_buttons.has(page_id):
			(owner._mobile_buttons[page_id] as Button).set_pressed_no_signal(active)
