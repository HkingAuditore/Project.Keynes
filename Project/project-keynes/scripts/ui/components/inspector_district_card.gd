class_name InspectorDistrictCard
extends RefCounted

static func build(panel: Control, host: Control, info: Dictionary) -> void:
	if info.is_empty():
		return
	var card := PanelContainer.new()
	card.theme_type_variation = &"PKPaperCard"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	card.add_child(vbox)

	var cell_id := int(info.get("cell", -1))
	var is_player_owned := bool(info.get("is_player_owned", false))
	var is_covered := bool(info.get("is_covered", false))
	var district_id := int(info.get("district_id", 0))
	var is_center := bool(info.get("is_center", false))
	var is_capital := bool(info.get("is_capital_district", false))
	var center_cell := int(info.get("center_cell", -1))
	var has_custom_tax := bool(info.get("has_custom_tax", false))
	var district_count := int(info.get("district_count", 0))
	var district_limit := int(info.get("district_limit", 1))
	var district_name := String(info.get("district_name", "")).strip_edges()
	if district_name.is_empty() and is_covered:
		district_name = "首都行政区" if is_capital else "行政区 #%d" % district_id

	var title := Label.new()
	title.text = "行政区划与共同市场"
	title.add_theme_font_size_override("font_size", 14)
	vbox.add_child(title)

	var desc := Label.new()
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if is_covered:
		var role_txt := "（当前为治所）" if is_center else "（治所 #%d）" % center_cell
		var tax_txt := "区划独立税率" if has_custom_tax else "沿用国家默认税率"
		desc.text = "所属区划：%s %s\n税制：%s" % [district_name, role_txt, tax_txt]
	else:
		desc.text = "所属区划：独立本地市场（未在任何治所辐射范围内）\n税制：沿用国家默认税率"
	vbox.add_child(desc)

	if is_player_owned and cell_id >= 0:
		var btn_row := HBoxContainer.new()
		btn_row.add_theme_constant_override("separation", 6)
		vbox.add_child(btn_row)

		if not is_center:
			var add_btn := Button.new()
			add_btn.text = "设为行政中心（%d/%d）" % [district_count, district_limit]
			add_btn.disabled = district_limit > 0 and district_count >= district_limit
			add_btn.tooltip_text = "悬停预览地图辐射范围；点击将该地块设为新的行政中心"
			add_btn.mouse_entered.connect(func() -> void:
				panel.emit_signal("admin_district_preview_requested", cell_id, true)
			)
			add_btn.mouse_exited.connect(func() -> void:
				panel.emit_signal("admin_district_preview_requested", cell_id, false)
			)
			add_btn.pressed.connect(func() -> void:
				panel.emit_signal("admin_district_preview_requested", cell_id, false)
				panel.emit_signal("admin_district_add_requested", cell_id)
			)
			btn_row.add_child(add_btn)
		elif not is_capital:
			var remove_btn := Button.new()
			remove_btn.text = "撤销行政中心"
			remove_btn.pressed.connect(func() -> void:
				panel.emit_signal("admin_district_remove_requested", district_id, cell_id)
			)
			btn_row.add_child(remove_btn)

		if is_covered and district_id > 0:
			var tax_btn := Button.new()
			tax_btn.text = "精细编辑区划税收"
			tax_btn.theme_type_variation = &"PKPrimaryButton"
			tax_btn.pressed.connect(func() -> void:
				panel.emit_signal("open_country_district_tax_requested", district_id)
			)
			btn_row.add_child(tax_btn)

	host.add_child(card)
