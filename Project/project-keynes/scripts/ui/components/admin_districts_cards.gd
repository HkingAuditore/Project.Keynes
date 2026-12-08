extends RefCounted

## AdminDistrictsWorkspace 的可复用纸片卡与列表行构建器（全部经 .tscn 实例化）。

const ListCardScene := preload("res://scenes/ui/admin_district_list_card.tscn")
const TaxSlotScene := preload("res://scenes/ui/admin_district_tax_slot.tscn")
const InfoRowScene := preload("res://scenes/ui/admin_district_info_row.tscn")
const MemberRowScene := preload("res://scenes/ui/admin_district_member_row.tscn")


static func setup_tax_slot(btn: Button) -> void:
	btn.text = ""
	var box := TaxSlotScene.instantiate()
	btn.add_child(box)


static func create_list_card(on_select: Callable) -> Button:
	var btn := ListCardScene.instantiate() as Button
	btn.pressed.connect(on_select)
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
	if selected:
		title.add_theme_color_override("font_color", UITokens.ARCHIVE_PAPER_LIGHT)
		badge.add_theme_color_override("font_color", UITokens.ARCHIVE_PAPER_LIGHT)
		sub.add_theme_color_override("font_color", UITokens.ARCHIVE_PAPER_LIGHT.darkened(0.12))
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


static func patch_tax_slots(slots: Array[Button], kinds: Array) -> void:
	for i in range(mini(slots.size(), kinds.size())):
		var k: Dictionary = kinds[i]
		var slot_btn := slots[i]
		var is_custom := bool(k.get("is_custom_default", false))
		var k_ov := int(k.get("override_count", 0))
		var badge_txt := "特化" if is_custom else "继承"
		if k_ov > 0:
			badge_txt += "+%d" % k_ov
		var box := slot_btn.get_node("SlotBox")
		(box.get_node("TopRow/Icon") as IconBadge).set_semantic(
			k.get("icon", &"tax.section"), UITokens.ACCENT if is_custom else UITokens.ARCHIVE_INK_MUTED)
		(box.get_node("TopRow/Title") as Label).text = String(k.get("label", ""))
		(box.get_node("Rate") as Label).text = String(k.get("rate_text", "0%"))
		(box.get_node("State") as Label).text = badge_txt
		slot_btn.tooltip_text = "点击进入「经济 → 税收」调节本区%s" % String(k.get("label", ""))


static func render_resources(card: PanelContainer, count_lbl: Label, list: VBoxContainer,
		pool: Array[HBoxContainer], more_ref: Array, resources: Array, total_count: int) -> bool:
	var actual_total := maxi(total_count, resources.size())
	card.visible = actual_total > 0
	if actual_total <= 0:
		return false
	count_lbl.text = "%d 种" % actual_total
	for i in range(resources.size()):
		var r: Dictionary = resources[i]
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
		(row.get_node("Val") as Label).text = "%s · %d 格" % [
			UITokens.format_compact_number_cn(float(r.get("reserve", 0.0))), int(r.get("cell_hits", 0))]
		row.visible = true
	for i in range(resources.size(), pool.size()):
		pool[i].visible = false
	_sync_more_row(list, more_ref, actual_total - resources.size(), "另有 %d 种资源")
	return true


static func render_industries(card: PanelContainer, sector_bar: DossierStackedBar,
		shortage_lbl: Label, list: VBoxContainer, pool: Array[HBoxContainer],
		more_ref: Array, shortage_was_ref: Array, entry: Dictionary) -> bool:
	var sectors: Array = entry.get("sectors", [])
	var total_units := float(entry.get("total_building_units", 0.0))
	var top_buildings: Array = entry.get("top_buildings", [])
	var total_types := maxi(int(entry.get("total_building_type_count", 0)), top_buildings.size())
	var sh := float(entry.get("shortage_ratio", 0.0))
	var sgood := String(entry.get("shortage_good", ""))
	var has_shortage := sh >= 0.15 and not sgood.is_empty()
	var has_content := total_units > 0.0 or has_shortage
	card.visible = has_content
	if not has_content:
		shortage_was_ref[0] = false
		return false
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
	shortage_lbl.visible = has_shortage
	if has_shortage:
		shortage_lbl.text = "短缺预警：%s 缺口 %d%%" % [sgood, int(round(sh * 100.0))]
		if not bool(shortage_was_ref[0]):
			UIAnimation.pulse(shortage_lbl)
	shortage_was_ref[0] = has_shortage
	for i in range(top_buildings.size()):
		var b: Dictionary = top_buildings[i]
		var row: HBoxContainer
		if i < pool.size():
			row = pool[i]
		else:
			row = create_industry_row()
			list.add_child(row)
			pool.append(row)
		(row.get_node("Name") as Label).text = String(b.get("name", ""))
		(row.get_node("Val") as Label).text = "%d 座 · %d 处" % [
			int(round(float(b.get("units", 0.0)))), int(b.get("cells", 0))]
		row.visible = true
	for i in range(top_buildings.size(), pool.size()):
		pool[i].visible = false
	_sync_more_row(list, more_ref, total_types - top_buildings.size(), "另有 %d 类建筑")
	return true


static func _sync_more_row(list: VBoxContainer, more_ref: Array, hidden: int, fmt: String) -> void:
	var more_row: HBoxContainer = more_ref[0]
	if hidden > 0:
		if more_row == null:
			more_row = create_industry_row()
			(more_row.get_node("Name") as Label).theme_type_variation = &"PKDossierCaption"
			(more_row.get_node("Val") as Control).visible = false
			list.add_child(more_row)
			more_ref[0] = more_row
		(more_row.get_node("Name") as Label).text = fmt % hidden
		more_row.visible = true
		list.move_child(more_row, list.get_child_count() - 1)
	elif more_row != null:
		more_row.visible = false


static func render_members(card: PanelContainer, summary_lbl: Label, list: VBoxContainer,
		pool: Array[HBoxContainer], members: Array, settled_count: int, unsettled_count: int,
		district_id: int, on_eco: Callable, on_locate: Callable) -> void:
	card.visible = not members.is_empty()
	if members.is_empty():
		return
	summary_lbl.text = "%d 处聚落 · %d 格空地" % [settled_count, unsettled_count]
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
