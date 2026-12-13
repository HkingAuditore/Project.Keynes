extends RefCounted

## AdminDistrictsWorkspace 的可复用纸片卡与列表行构建器（全部经 .tscn 实例化）。

const ListCardScene := preload("res://scenes/ui/admin_district_list_card.tscn")
const TaxSlotScene := preload("res://scenes/ui/admin_district_tax_slot.tscn")
const InfoRowScene := preload("res://scenes/ui/admin_district_info_row.tscn")
const MemberRowScene := preload("res://scenes/ui/admin_district_member_row.tscn")
const ViewModel := preload("res://scripts/ui/admin_district_view_model.gd")


static func setup_tax_slot(btn: Button) -> void:
	btn.text = ""
	var box := TaxSlotScene.instantiate()
	btn.add_child(box)


static func create_list_card(on_select: Callable, on_hover: Callable = Callable()) -> Button:
	var btn := ListCardScene.instantiate() as Button
	btn.pressed.connect(on_select)
	if on_hover.is_valid():
		btn.mouse_entered.connect(func() -> void: on_hover.call(true))
		btn.mouse_exited.connect(func() -> void: on_hover.call(false))
	UIAnimation.bind_tactile_button(btn)
	return btn


static func patch_list_card(btn: Button, title_text: String, badge_text: String, sub_text: String,
		swatch_color: Color, icon_key: StringName, selected: bool) -> void:
	btn.set_pressed_no_signal(selected)
	btn.theme_type_variation = &"PKPrimaryButton" if selected else &"PKTabButton"
	var row := btn.get_node("CardRow")
	(row.get_node("Swatch") as ColorRect).color = swatch_color
	var ink: Color = UITokens.ARCHIVE_PAPER_LIGHT if selected else swatch_color
	(row.get_node("Icon") as IconBadge).set_semantic(icon_key, ink)
	var col := row.get_node("TextCol")
	var title := col.get_node("TopRow/Title") as Label
	var badge := col.get_node("TopRow/Badge") as Label
	var sub := col.get_node("Sub") as Label
	title.text = title_text
	badge.text = badge_text
	badge.visible = not badge_text.is_empty()
	sub.text = sub_text
	for state_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		if selected:
			btn.add_theme_color_override(state_name, UITokens.ARCHIVE_PAPER_LIGHT)
		else:
			btn.remove_theme_color_override(state_name)
	if selected:
		title.add_theme_color_override("font_color", UITokens.ARCHIVE_PAPER_LIGHT)
		badge.add_theme_color_override("font_color", UITokens.ARCHIVE_PAPER_LIGHT)
		sub.add_theme_color_override("font_color", UITokens.ARCHIVE_PAPER_LIGHT.darkened(0.10))
	else:
		title.remove_theme_color_override("font_color")
		badge.remove_theme_color_override("font_color")
		sub.remove_theme_color_override("font_color")


static func create_resource_row() -> HBoxContainer:
	return InfoRowScene.instantiate() as HBoxContainer


static func create_industry_row() -> HBoxContainer:
	var row := InfoRowScene.instantiate() as HBoxContainer
	(row.get_node("Icon") as Control).visible = false
	return row


static func create_member_row(on_eco: Callable, on_locate: Callable) -> HBoxContainer:
	var row := MemberRowScene.instantiate() as HBoxContainer
	var btn_eco := row.get_node("BtnEco") as Button
	var btn_loc := row.get_node("BtnLoc") as Button
	btn_eco.pressed.connect(func() -> void:
		on_eco.call(int(btn_eco.get_meta("district_id", -1)), int(btn_eco.get_meta("cell", -1))))
	btn_loc.pressed.connect(func() -> void:
		var c := int(btn_loc.get_meta("cell", -1))
		if c >= 0:
			on_locate.call(c))
	return row


static func patch_tax_slots(slots: Array[Button], kinds: Array,
		active_kind_id: int = -1, pending_by_kind: Dictionary = {}) -> void:
	for i in range(mini(slots.size(), kinds.size())):
		var k: Dictionary = kinds[i]
		var kind_id := int(k.get("id", i))
		var slot_btn := slots[i]
		var is_active := kind_id == active_kind_id
		slot_btn.set_pressed_no_signal(is_active)
		slot_btn.theme_type_variation = &"PKPrimaryButton" if is_active else &"PKTabButton"

		var has_pending := pending_by_kind.has(kind_id)
		var pend_bp := int(pending_by_kind.get(kind_id, -999999))
		var is_pend_inherit := pend_bp == -888888
		var is_custom := false if is_pend_inherit else (true if has_pending else bool(k.get("is_custom_default", false)))
		var k_ov := int(k.get("override_count", 0))
		var delta_txt := String(k.get("delta_text", ""))
		var badge_txt := "待生效" if has_pending else (
			("特化 " + delta_txt).strip_edges() if is_custom else "继承全国")
		if k_ov > 0:
			badge_txt += " · %d细项" % k_ov

		var rate_txt := String(k.get("national_rate_text", "0%")) if is_pend_inherit else (
			ViewModel.format_tax_rate(pend_bp, 0) if has_pending else String(k.get("rate_text", "0%")))

		var box := slot_btn.get_node("SlotBox")
		var icon_col := UITokens.ARCHIVE_PAPER_LIGHT if is_active \
			else (UITokens.ACCENT if is_custom else UITokens.ARCHIVE_INK_MUTED)
		(box.get_node("TopRow/Icon") as IconBadge).set_semantic(
			k.get("icon", &"tax.section"), icon_col)
		var title_lbl := box.get_node("TopRow/Title") as Label
		var rate_lbl := box.get_node("Rate") as Label
		var state_lbl := box.get_node("State") as Label
		title_lbl.text = String(k.get("label", ""))
		rate_lbl.text = rate_txt
		state_lbl.text = badge_txt
		if is_active:
			title_lbl.add_theme_color_override("font_color", UITokens.ARCHIVE_PAPER_LIGHT)
			rate_lbl.add_theme_color_override("font_color", UITokens.ARCHIVE_PAPER_LIGHT)
			state_lbl.add_theme_color_override("font_color", UITokens.ARCHIVE_PAPER_LIGHT.darkened(0.08))
		else:
			title_lbl.remove_theme_color_override("font_color")
			rate_lbl.remove_theme_color_override("font_color")
			state_lbl.remove_theme_color_override("font_color")
		slot_btn.tooltip_text = "点击展开「%s」就地粗调滑条，或跳转经济面板细调单项" % String(k.get("label", ""))


static func render_resources(card: PanelContainer, count_lbl: Label, toggle_btn: Button,
		list: VBoxContainer, pool: Array[HBoxContainer], resources: Array,
		all_resources: Array, total_count: int, max_score: float, expanded: bool) -> bool:
	var source := all_resources if (expanded and not all_resources.is_empty()) else resources
	var actual_total := maxi(total_count, maxi(all_resources.size(), resources.size()))
	card.visible = actual_total > 0
	if actual_total <= 0:
		return false
	count_lbl.text = "%d 种" % actual_total
	if toggle_btn != null:
		toggle_btn.visible = actual_total > resources.size()
		toggle_btn.text = "收起" if expanded else ("展开全部 %d 种" % actual_total)
	var denom := maxf(max_score, 0.01)
	for i in range(source.size()):
		var r: Dictionary = source[i]
		var row: HBoxContainer
		if i < pool.size():
			row = pool[i]
		else:
			row = create_resource_row()
			list.add_child(row)
			pool.append(row)
		(row.get_node("Icon") as IconBadge).set_semantic(
			StringName(r.get("icon", &"hud.overlay.resources")), UITokens.RESOURCE)
		(row.get_node("Name") as Label).text = String(r.get("name", ""))
		var track := row.get_node_or_null("BarTrack") as ColorRect
		if track != null:
			track.visible = true
			var fill := track.get_node("BarFill") as ColorRect
			var ratio := clampf(float(r.get("score", 0.0)) / denom, 0.08, 1.0)
			fill.offset_right = round(track.custom_minimum_size.x * ratio)
		(row.get_node("Val") as Label).text = "%s · %d 格" % [
			UITokens.format_compact_number_cn(float(r.get("reserve", 0.0))), int(r.get("cell_hits", 0))]
		row.visible = true
	for i in range(source.size(), pool.size()):
		pool[i].visible = false
	return true


static func render_industries(card: PanelContainer, sector_bar: DossierStackedBar,
		toggle_btn: Button, market_balance_box: VBoxContainer, list: VBoxContainer,
		pool: Array[HBoxContainer], market_pools: Dictionary, entry: Dictionary,
		expanded: bool) -> bool:
	var sectors: Array = entry.get("sectors", [])
	var total_units := float(entry.get("total_building_units", 0.0))
	var top_buildings: Array = entry.get("top_buildings", [])
	var all_buildings: Array = entry.get("all_buildings", top_buildings)
	var source := all_buildings if (expanded and not all_buildings.is_empty()) else top_buildings
	var total_types := maxi(int(entry.get("total_building_type_count", 0)), all_buildings.size())
	var top_shortages: Array = entry.get("top_shortages", [])
	var top_surpluses: Array = entry.get("top_surpluses", [])
	if top_shortages.is_empty():
		var sh := float(entry.get("shortage_ratio", 0.0))
		var sgood := String(entry.get("shortage_good", ""))
		if sh >= 0.15 and not sgood.is_empty():
			top_shortages = [{"id": sgood, "name": sgood, "shortage_ratio": sh,
				"demand": 0.0, "supply": 0.0, "deficit": 0.0, "net_import": 0.0, "score": sh}]
	var has_market := not top_shortages.is_empty() or not top_surpluses.is_empty()
	var has_content := total_units > 0.0 or has_market
	card.visible = has_content
	if not has_content:
		if market_balance_box != null:
			market_balance_box.visible = false
		return false
	if toggle_btn != null:
		toggle_btn.visible = total_types > top_buildings.size()
		toggle_btn.text = "收起" if expanded else ("展开 %d 类" % total_types)
	var segments: Array = []
	for raw in sectors:
		var s: Dictionary = raw
		var u := float(s.get("units", 0.0))
		if u > 0.0:
			segments.append({"id": str(int(s.get("id", 0))), "label": String(s.get("name", "")),
				"value": u, "color": s.get("color", UITokens.ACCENT)})
	sector_bar.visible = not segments.is_empty()
	if sector_bar.visible:
		sector_bar.set_segments("产业构成", segments, "%d 座" % int(round(total_units)))
	_render_market_balance(market_balance_box, market_pools, top_shortages, top_surpluses)
	var max_units := maxf(1.0, float((source[0] as Dictionary).get("units", 1.0)) if not source.is_empty() else 1.0)
	for i in range(source.size()):
		var b: Dictionary = source[i]
		var row: HBoxContainer
		if i < pool.size():
			row = pool[i]
		else:
			row = create_industry_row()
			list.add_child(row)
			pool.append(row)
		(row.get_node("Name") as Label).text = String(b.get("name", ""))
		var track := row.get_node_or_null("BarTrack") as ColorRect
		if track != null:
			track.visible = true
			var fill := track.get_node("BarFill") as ColorRect
			fill.color = Color(0.58, 0.42, 0.26, 0.78)
			fill.offset_right = round(track.custom_minimum_size.x * clampf(float(b.get("units", 0.0)) / max_units, 0.08, 1.0))
		(row.get_node("Val") as Label).text = "%d 座 · %d 处" % [
			int(round(float(b.get("units", 0.0)))), int(b.get("cells", 0))]
		row.visible = true
	for i in range(source.size(), pool.size()):
		pool[i].visible = false
	return true


static func _render_market_balance(box: VBoxContainer, pools: Dictionary,
		top_shortages: Array, top_surpluses: Array) -> void:
	if box == null:
		return
	var has_any := not top_shortages.is_empty() or not top_surpluses.is_empty()
	box.visible = has_any
	if not has_any:
		return
	if not pools.has("shortages"):
		pools["shortages"] = []
	if not pools.has("surpluses"):
		pools["surpluses"] = []
	var sh_list := box.get_node_or_null("ShortageSection/ShortageList") as VBoxContainer
	var sh_empty := box.get_node_or_null("ShortageSection/ShortageEmpty") as Label
	var su_list := box.get_node_or_null("SurplusSection/SurplusList") as VBoxContainer
	var su_empty := box.get_node_or_null("SurplusSection/SurplusEmpty") as Label
	_patch_market_balance_rows(sh_list, sh_empty, pools["shortages"], top_shortages, true)
	_patch_market_balance_rows(su_list, su_empty, pools["surpluses"], top_surpluses, false)


static func _patch_market_balance_rows(list: VBoxContainer, empty_lbl: Label,
		pool: Array, items: Array, is_shortage: bool) -> void:
	if list == null:
		return
	if empty_lbl != null:
		empty_lbl.visible = items.is_empty()
	var max_score := 0.01
	for raw in items:
		max_score = maxf(max_score, float((raw as Dictionary).get("score", 0.0)))
	var bar_color := Color(0.76, 0.28, 0.22, 0.82) if is_shortage else Color(0.32, 0.56, 0.40, 0.82)
	for i in range(items.size()):
		var item: Dictionary = items[i]
		var row: HBoxContainer
		if i < pool.size():
			row = pool[i] as HBoxContainer
		else:
			row = create_industry_row()
			list.add_child(row)
			pool.append(row)
		(row.get_node("Name") as Label).text = String(item.get("name", ""))
		var track := row.get_node_or_null("BarTrack") as ColorRect
		if track != null:
			track.visible = true
			var fill := track.get_node("BarFill") as ColorRect
			fill.color = bar_color
			var ratio := clampf(float(item.get("score", 0.0)) / max_score, 0.12, 1.0)
			fill.offset_right = round(track.custom_minimum_size.x * ratio)
		var val_lbl := row.get_node("Val") as Label
		if is_shortage:
			var sh := float(item.get("shortage_ratio", 0.0))
			var net_im := float(item.get("net_import", 0.0))
			var deficit := float(item.get("deficit", 0.0))
			if sh >= 0.05 and net_im >= 0.05:
				val_lbl.text = "缺口 %d%% · 进口 %s/日" % [
					int(round(sh * 100.0)), UITokens.format_compact_number_cn(net_im, 1)]
			elif sh >= 0.05:
				val_lbl.text = "缺口 %d%%" % int(round(sh * 100.0))
			elif net_im >= 0.05:
				val_lbl.text = "净进口 %s/日" % UITokens.format_compact_number_cn(net_im, 1)
			else:
				val_lbl.text = "缺口 %s/日" % UITokens.format_compact_number_cn(deficit, 1)
			if sh >= 0.15:
				val_lbl.add_theme_color_override("font_color", UITokens.RISK)
			else:
				val_lbl.remove_theme_color_override("font_color")
			row.tooltip_text = "需求 %s/日 · 本地供给 %s/日 · 净进口 %s/日 · 缺口 %d%%" % [
				UITokens.format_compact_number_cn(float(item.get("demand", 0.0)), 1),
				UITokens.format_compact_number_cn(float(item.get("supply", 0.0)), 1),
				UITokens.format_compact_number_cn(net_im, 1),
				int(round(sh * 100.0))]
		else:
			var net_ex := float(item.get("net_export", 0.0))
			var surplus := float(item.get("surplus", 0.0))
			if net_ex >= 0.05 and surplus >= 0.05:
				val_lbl.text = "盈余 +%s · 出口 %s/日" % [
					UITokens.format_compact_number_cn(surplus, 1),
					UITokens.format_compact_number_cn(net_ex, 1)]
			elif net_ex >= 0.05:
				val_lbl.text = "净出口 %s/日" % UITokens.format_compact_number_cn(net_ex, 1)
			else:
				val_lbl.text = "盈余 +%s/日" % UITokens.format_compact_number_cn(surplus, 1)
			val_lbl.remove_theme_color_override("font_color")
			row.tooltip_text = "本地供给 %s/日 · 需求 %s/日 · 净出口 %s/日" % [
				UITokens.format_compact_number_cn(float(item.get("supply", 0.0)), 1),
				UITokens.format_compact_number_cn(float(item.get("demand", 0.0)), 1),
				UITokens.format_compact_number_cn(net_ex, 1)]
		row.visible = true
	for i in range(items.size(), pool.size()):
		(pool[i] as HBoxContainer).visible = false


static func render_members(card: PanelContainer, summary_lbl: Label, list: VBoxContainer,
		pool: Array[HBoxContainer], members: Array, settled_count: int, unsettled_count: int,
		district_id: int, on_eco: Callable, on_locate: Callable) -> void:
	card.visible = not members.is_empty()
	if members.is_empty():
		return
	summary_lbl.text = "%d 处聚落 · %d 格荒野" % [settled_count, unsettled_count]
	for i in range(members.size()):
		var m: Dictionary = members[i]
		var cell := int(m.get("cell", -1))
		var is_center := bool(m.get("is_center", false))
		var row: HBoxContainer
		if i < pool.size():
			row = pool[i]
		else:
			row = create_member_row(on_eco, on_locate)
			list.add_child(row)
			pool.append(row)
		(row.get_node("Icon") as IconBadge).set_semantic(
			&"action.pin" if is_center else &"family.workspace.people",
			UITokens.ACCENT if is_center else UITokens.ARCHIVE_INK_MUTED)
		var tier := String(m.get("prosperity", ""))
		var tags := PackedStringArray()
		if is_center:
			tags.append("治所")
		if not tier.is_empty():
			tags.append(tier)
		var suffix := (" · " + " · ".join(tags)) if not tags.is_empty() else ""
		(row.get_node("Title") as Label).text = "%s%s" % [String(m.get("name", "聚落")), suffix]
		var sh := float(m.get("shortage_ratio", 0.0))
		var sh_txt := " · 缺%s" % String(m.get("shortage_good", "")) \
			if sh >= 0.20 and not String(m.get("shortage_good", "")).is_empty() else ""
		(row.get_node("Metrics") as Label).text = "人口 %s · 满意 %d%% · %d 座%s" % [
			UITokens.format_compact_number_cn(float(m.get("population", 0.0))),
			int(round(float(m.get("satisfaction", 0.0)) * 100.0)),
			int(round(float(m.get("building_count", 0.0)))),
			sh_txt]
		var btn_eco := row.get_node("BtnEco") as Button
		var btn_loc := row.get_node("BtnLoc") as Button
		btn_eco.set_meta("cell", cell)
		btn_eco.set_meta("district_id", district_id if (is_center and district_id > 0) else -1)
		btn_loc.set_meta("cell", cell)
		row.visible = true
	for i in range(members.size(), pool.size()):
		pool[i].visible = false
