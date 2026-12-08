class_name InspectorDistrictCard
extends RefCounted

const AdminDistrictViewModelScript = preload("res://scripts/ui/admin_district_view_model.gd")
const CardScene := preload("res://scenes/ui/inspector_district_card.tscn")


static func build(panel: Control, host: Control, info: Dictionary) -> void:
	if info.is_empty():
		return
	var card := CardScene.instantiate() as PanelContainer
	var cell_id := int(info.get("cell", -1))
	var is_player_owned := bool(info.get("is_player_owned", false))
	var is_covered := bool(info.get("is_covered", false))
	var district_id := int(info.get("district_id", 0))
	var is_center := bool(info.get("is_center", false))
	var is_capital := bool(info.get("is_capital_district", false))
	var has_custom_tax := bool(info.get("has_custom_tax", false))
	var district_count := int(info.get("district_count", 0))
	var district_limit := int(info.get("district_limit", 1))
	var district_name := String(info.get("district_name", "")).strip_edges()
	if district_name.is_empty() and is_covered:
		district_name = "首都直辖区" if is_capital else "第 %d 行政区" % district_id

	var swatches: Array[Color] = AdminDistrictViewModelScript.DISTRICT_SWATCHES
	var swatch_col := swatches[(maxi(0, district_id - 1) * 5) % swatches.size()] \
		if is_covered and district_id > 0 else UITokens.ARCHIVE_INK_MUTED

	(card.get_node("Body/Header/Swatch") as ColorRect).color = swatch_col
	(card.get_node("Body/Header/Icon") as IconBadge).set_semantic(
		&"action.pin" if is_center else (&"metric.territory" if is_covered else &"summary.overview"),
		swatch_col)
	(card.get_node("Body/Header/Title") as Label).text = district_name if is_covered else "独立本地市场"
	(card.get_node("Body/Header/Role") as Label).text = \
		"首都治所" if (is_center and is_capital) else ("行政治所" if is_center else ("区划辖地" if is_covered else "未归区"))

	var desc := card.get_node("Body/Desc") as Label
	if is_covered:
		var tax_txt := "特化区划税制" if has_custom_tax else "沿用全国默认税制"
		desc.text = "共同市场内零运费流通 · %s" % tax_txt
	else:
		desc.text = "未在任何治所辐射范围内 · 沿用全国默认税制"

	var btn_row := card.get_node("Body/BtnRow") as Control
	var add_btn := card.get_node("Body/BtnRow/AddBtn") as Button
	var remove_btn := card.get_node("Body/BtnRow/RemoveBtn") as Button
	var tax_btn := card.get_node("Body/BtnRow/TaxBtn") as Button

	if is_player_owned and cell_id >= 0:
		btn_row.visible = true
		if not is_center:
			add_btn.visible = true
			var at_limit := district_limit > 0 and district_count >= district_limit
			add_btn.disabled = at_limit
			var add_label := "名额已满 (%d/%d)" % [district_count, district_limit] if at_limit \
				else "设为行政中心 (%d/%d)" % [district_count, district_limit]
			var add_tip := "推进时代或研究行政科技可提升区划名额上限" if at_limit \
				else "悬停预览地图辐射范围；点击将该地块设为新的行政中心"
			IconButton.apply_with_text(add_btn, &"action.pin", add_label, IconButton.SMALL, add_tip)
			add_btn.mouse_entered.connect(func() -> void:
				if not add_btn.disabled:
					panel.emit_signal("admin_district_preview_requested", cell_id, true)
			)
			add_btn.mouse_exited.connect(func() -> void:
				panel.emit_signal("admin_district_preview_requested", cell_id, false)
			)
			add_btn.pressed.connect(func() -> void:
				panel.emit_signal("admin_district_preview_requested", cell_id, false)
				panel.emit_signal("admin_district_add_requested", cell_id)
			)
			UIAnimation.bind_tactile_button(add_btn)
		elif not is_capital:
			remove_btn.visible = true
			remove_btn.tooltip_text = "再次点击确认撤销此治所，原辖区地块将就近并入其他区划或退回独立散地"
			var armed := [false]
			remove_btn.pressed.connect(func() -> void:
				if not armed[0]:
					armed[0] = true
					remove_btn.text = "确认撤销？"
					remove_btn.theme_type_variation = &"PKPrimaryButton"
					return
				armed[0] = false
				remove_btn.text = "撤销行政中心"
				remove_btn.theme_type_variation = &"PKTabButton"
				panel.emit_signal("admin_district_remove_requested", district_id, cell_id)
			)
			UIAnimation.bind_tactile_button(remove_btn)

		if is_covered and district_id > 0:
			tax_btn.visible = true
			IconButton.apply_with_text(tax_btn, &"tax.section", "调整区划税率", IconButton.SMALL,
				"跳转至「经济 → 税收」并锁定本行政区")
			tax_btn.pressed.connect(func() -> void:
				panel.emit_signal("open_country_district_tax_requested", district_id)
			)
			UIAnimation.bind_tactile_button(tax_btn)

	host.add_child(card)
