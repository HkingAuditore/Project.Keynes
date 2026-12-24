extends RefCounted

## 物资产业链画布的纸片节点卡片构造器。
## 独立成协作者以保持 GoodChainCanvas 聚焦布局与贝塞尔流线绘制。

const IconBadgeScene := preload("res://scenes/ui/icon_badge.tscn")
const TouchUI := preload("res://scripts/ui/touch_ui.gd")
const GROUP_PREVIEW_LIMIT := 8


static func make_icon_badge(semantic: StringName, icon_size: float, tint: Color) -> IconBadge:
	var badge := IconBadgeScene.instantiate() as IconBadge
	badge.custom_minimum_size = Vector2(icon_size, icon_size)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.set_semantic(semantic, tint)
	return badge


static func _apply_ink_button_colors(btn: Button) -> void:
	for token in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		btn.add_theme_color_override(token, UITokens.DOSSIER_INK)


static func make_note_card(text: String) -> PanelContainer:
	var card := UIControlParts.panel_container()
	card.theme_type_variation = &"PKPaperNote"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lbl := UIControlParts.label()
	lbl.theme_type_variation = &"PKDossierCaption"
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.text = text
	card.add_child(lbl)
	return card


static func build_input_card(host, inp: Dictionary) -> Control:
	var clickable := bool(inp.get("clickable", false))
	var card := UIControlParts.panel_container()
	card.theme_type_variation = &"PKPaperCard" if bool(inp.get("required", true)) else &"PKPaperNote"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var vb := UIControlParts.v_box_container()
	vb.add_theme_constant_override("separation", 4)
	card.add_child(vb)

	var top := UIControlParts.h_box_container()
	top.add_theme_constant_override("separation", 6)
	vb.add_child(top)

	var is_resource := String(inp.get("kind", "")) == "resource"
	var accent := UITokens.DOSSIER_VERDIGRIS if is_resource else UITokens.DOSSIER_INK
	top.add_child(make_icon_badge(StringName(inp.get("icon", &"metric.goods")), 20.0, accent))

	var name_text := String(inp.get("name", ""))
	if clickable:
		var btn := UIControlParts.button()
		btn.theme_type_variation = &"PKDossierRowButton"
		_apply_ink_button_colors(btn)
		btn.focus_mode = Control.FOCUS_ALL
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.clip_text = true
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.custom_minimum_size = Vector2(0.0, maxf(28.0, TouchUI.dense_units() * 0.8))
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.text = name_text
		btn.tooltip_text = "点击切换到「%s」的产业链" % name_text
		var gid := String(inp.get("good_id", ""))
		btn.pressed.connect(func() -> void: host.good_selected.emit(gid))
		UIAnimation.bind_tactile_button(btn)
		top.add_child(btn)
		host._register_focusable(btn)
	else:
		var lbl := UIControlParts.label()
		lbl.theme_type_variation = &"PKDossierRowText"
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.clip_text = true
		lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		lbl.text = name_text
		top.add_child(lbl)

	var qty_text := String(inp.get("qty_text", ""))
	if not qty_text.is_empty():
		var qty_lbl := UIControlParts.label()
		qty_lbl.theme_type_variation = &"PKDossierCaption"
		qty_lbl.text = qty_text
		top.add_child(qty_lbl)

	var tags := PackedStringArray()
	if is_resource:
		tags.append("自然采集源")
	elif not bool(inp.get("required", true)):
		var bonus_text := String(inp.get("bonus_text", ""))
		tags.append("增产辅料 %s" % bonus_text if not bonus_text.is_empty() else "增产辅料")
	var substitutes: Array = inp.get("substitutes", [])
	var sub_text := String(inp.get("substitution_text", ""))
	if substitutes.is_empty() and not sub_text.is_empty() and not is_resource:
		tags.append(sub_text)
	if bool(inp.get("cycle", false)):
		tags.append("循环依赖")

	if not tags.is_empty():
		var meta := UIControlParts.label()
		meta.theme_type_variation = &"PKDossierCaption"
		meta.autowrap_mode = TextServer.AUTOWRAP_OFF
		meta.text = " · ".join(tags)
		if is_resource:
			meta.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
		elif bool(inp.get("cycle", false)):
			meta.add_theme_color_override("font_color", UITokens.DOSSIER_BRASS)
		vb.add_child(meta)

	if not substitutes.is_empty() and not is_resource:
		var flow := UIControlParts.h_flow_container()
		flow.add_theme_constant_override("h_separation", 4)
		flow.add_theme_constant_override("v_separation", 4)
		flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.add_child(flow)
		var lead := UIControlParts.label()
		lead.theme_type_variation = &"PKDossierCaption"
		lead.autowrap_mode = TextServer.AUTOWRAP_OFF
		lead.text = "可替"
		lead.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		flow.add_child(lead)
		var chip_h := maxf(32.0, TouchUI.dense_units())
		for raw_sub in substitutes:
			if not (raw_sub is Dictionary):
				continue
			var sub: Dictionary = raw_sub
			var alt_id := String(sub.get("good_id", ""))
			var alt_name := String(sub.get("name", alt_id))
			if alt_id.is_empty() or alt_name.is_empty():
				continue
			var alt_btn := UIControlParts.button()
			alt_btn.theme_type_variation = &"PKDossierChip"
			alt_btn.focus_mode = Control.FOCUS_ALL
			alt_btn.clip_text = true
			alt_btn.custom_minimum_size = Vector2(0.0, chip_h)
			alt_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			alt_btn.text = alt_name
			alt_btn.tooltip_text = "点击查看「%s」的产业链" % alt_name
			alt_btn.pressed.connect((func(bound_id: String) -> void:
				host.good_selected.emit(bound_id)).bind(alt_id))
			UIAnimation.bind_tactile_button(alt_btn)
			flow.add_child(alt_btn)
			host._register_focusable(alt_btn)
	return card


static func build_producer_card(host, prod: Dictionary) -> Control:
	var unlocked := bool(prod.get("unlocked", true))
	var card := UIControlParts.panel_container()
	card.theme_type_variation = &"PKPaperCard" if unlocked else &"PKPaperNote"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not unlocked:
		card.modulate = Color(1.0, 1.0, 1.0, 0.84)

	var vb := UIControlParts.v_box_container()
	vb.add_theme_constant_override("separation", 5)
	card.add_child(vb)

	var top := UIControlParts.h_box_container()
	top.add_theme_constant_override("separation", 6)
	vb.add_child(top)
	top.add_child(make_icon_badge(
		StringName(prod.get("icon", &"economy.building")),
		24.0,
		UITokens.DOSSIER_BRASS if unlocked else UITokens.DOSSIER_INK_MUTED))

	var title := UIControlParts.label()
	title.theme_type_variation = &"PKDossierSectionTitle"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.text = String(prod.get("name", ""))
	top.add_child(title)

	var out_qty := String(prod.get("output_qty_text", ""))
	if not out_qty.is_empty():
		var qty := UIControlParts.label()
		qty.theme_type_variation = &"PKDossierValue"
		qty.text = out_qty
		if unlocked:
			qty.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
		top.add_child(qty)

	var status_row := UIControlParts.h_box_container()
	status_row.add_theme_constant_override("separation", 6)
	vb.add_child(status_row)
	if not unlocked:
		status_row.add_child(make_icon_badge(&"technology.state.locked", 14.0, UITokens.DOSSIER_INK_MUTED))
		var tech_lbl := UIControlParts.label()
		tech_lbl.theme_type_variation = &"PKDossierCaption"
		tech_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tech_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tech_lbl.text = String(prod.get("tech_label", "待科技解锁"))
		status_row.add_child(tech_lbl)
	else:
		var built_count := int(prod.get("built_count", 0))
		var parts := PackedStringArray()
		parts.append("国内已有 %d 座" % built_count if built_count > 0 else "已解锁")
		var maturity := String(prod.get("maturity", ""))
		if not maturity.is_empty():
			parts.append(maturity)
		var st_lbl := UIControlParts.label()
		st_lbl.theme_type_variation = &"PKDossierCaption"
		st_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		st_lbl.text = " · ".join(parts)
		if built_count > 0:
			st_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
		status_row.add_child(st_lbl)

	var type_id := int(prod.get("type_id", -1))
	var stable_id := String(prod.get("stable_id", ""))
	var sector_id := String(prod.get("sector_id", ""))
	var b_name := String(prod.get("name", ""))
	var btn_h := maxf(32.0, TouchUI.dense_units())

	if bool(prod.get("can_jump_industry", false)):
		var actions := UIControlParts.h_box_container()
		actions.add_theme_constant_override("separation", 6)
		vb.add_child(actions)
		var ind_btn := UIControlParts.button()
		ind_btn.theme_type_variation = &"PKDossierChip"
		ind_btn.focus_mode = Control.FOCUS_ALL
		ind_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ind_btn.custom_minimum_size = Vector2(0.0, btn_h)
		ind_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		ind_btn.text = "查看产业"
		ind_btn.tooltip_text = "跳转到经济卷宗产业页查看「%s」" % b_name
		ind_btn.pressed.connect(func() -> void:
			host.building_jump_requested.emit("industry", type_id, stable_id, sector_id, b_name))
		UIAnimation.bind_tactile_button(ind_btn)
		actions.add_child(ind_btn)
		host._register_focusable(ind_btn)
	return card


static func build_downstream_item_card(host, item: Dictionary) -> Control:
	var clickable := bool(item.get("clickable", false))
	var card := UIControlParts.panel_container()
	card.theme_type_variation = &"PKPaperCard" if bool(item.get("unlocked", true)) else &"PKPaperNote"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var vb := UIControlParts.v_box_container()
	vb.add_theme_constant_override("separation", 3)
	card.add_child(vb)

	var top := UIControlParts.h_box_container()
	top.add_theme_constant_override("separation", 6)
	vb.add_child(top)
	top.add_child(make_icon_badge(StringName(item.get("output_icon", &"metric.goods")), 18.0, UITokens.DOSSIER_SLATE))

	var b_lbl := UIControlParts.label()
	b_lbl.theme_type_variation = &"PKDossierRowText"
	b_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_lbl.clip_text = true
	b_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b_lbl.text = String(item.get("building_name", ""))
	top.add_child(b_lbl)

	var out_name := String(item.get("output_good_name", ""))
	if clickable and not out_name.is_empty():
		var out_btn := UIControlParts.button()
		out_btn.theme_type_variation = &"PKDossierRowButton"
		_apply_ink_button_colors(out_btn)
		out_btn.focus_mode = Control.FOCUS_ALL
		out_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		out_btn.clip_text = true
		out_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		out_btn.custom_minimum_size = Vector2(0.0, maxf(26.0, TouchUI.dense_units() * 0.78))
		out_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		out_btn.text = "产出：%s" % out_name
		out_btn.tooltip_text = "点击查看「%s」的产业链" % out_name
		var next_id := String(item.get("output_good_id", ""))
		out_btn.pressed.connect(func() -> void: host.good_selected.emit(next_id))
		UIAnimation.bind_tactile_button(out_btn)
		vb.add_child(out_btn)
		host._register_focusable(out_btn)
	return card


static func build_downstream_group_card(host, grp: Dictionary, expanded: bool) -> Control:
	var sid := String(grp.get("sector_id", ""))
	var card := UIControlParts.panel_container()
	card.theme_type_variation = &"PKPaperCard"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var vb := UIControlParts.v_box_container()
	vb.add_theme_constant_override("separation", 5)
	card.add_child(vb)

	var hdr := UIControlParts.button()
	hdr.theme_type_variation = &"PKDossierRowButton"
	_apply_ink_button_colors(hdr)
	hdr.focus_mode = Control.FOCUS_ALL
	hdr.alignment = HORIZONTAL_ALIGNMENT_LEFT
	hdr.custom_minimum_size = Vector2(0.0, maxf(36.0, TouchUI.dense_units()))
	hdr.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	IconButton.apply_with_text(
		hdr,
		&"action.chevron_down" if expanded else &"action.chevron_right",
		"%s（%d 种建筑）" % [String(grp.get("sector_label", "")), int(grp.get("count", 0))],
		IconButton.SMALL,
		"点击展开或收起该行业的下游建筑"
	)
	hdr.pressed.connect(func() -> void: host._toggle_sector_group(sid))
	UIAnimation.bind_tactile_button(hdr)
	vb.add_child(hdr)
	host._register_focusable(hdr)

	if expanded:
		var items: Array = grp.get("items", [])
		var shown := items.slice(0, GROUP_PREVIEW_LIMIT)
		for raw_item in shown:
			var item: Dictionary = raw_item
			var row_btn := UIControlParts.button()
			row_btn.theme_type_variation = &"PKDossierRowButton"
			_apply_ink_button_colors(row_btn)
			row_btn.focus_mode = Control.FOCUS_ALL
			row_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			row_btn.clip_text = true
			row_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row_btn.custom_minimum_size = Vector2(0.0, 26.0)
			row_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			var out_name := String(item.get("output_good_name", ""))
			row_btn.text = "%s（产 %s）" % [String(item.get("building_name", "")), out_name] \
				if not out_name.is_empty() else String(item.get("building_name", ""))
			var out_id := String(item.get("output_good_id", ""))
			if not out_id.is_empty():
				row_btn.pressed.connect(func() -> void: host.good_selected.emit(out_id))
			else:
				row_btn.disabled = true
			vb.add_child(row_btn)
		var remaining := items.size() - shown.size()
		if remaining > 0:
			var more := UIControlParts.label()
			more.theme_type_variation = &"PKDossierCaption"
			more.text = "另有 %d 种同行业建筑使用该物资" % remaining
			vb.add_child(more)
	return card


static func build_consumer_needs_card(needs: Array) -> Control:
	var card := UIControlParts.panel_container()
	card.theme_type_variation = &"PKPaperNote"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var vb := UIControlParts.v_box_container()
	vb.add_theme_constant_override("separation", 4)
	card.add_child(vb)
	var top := UIControlParts.h_box_container()
	top.add_theme_constant_override("separation", 6)
	vb.add_child(top)
	top.add_child(make_icon_badge(&"population.crowd", 18.0, UITokens.DOSSIER_VERDIGRIS))
	var title := UIControlParts.label()
	title.theme_type_variation = &"PKDossierRowText"
	title.text = "居民终端消费"
	top.add_child(title)
	var names := PackedStringArray()
	for raw_n in needs.slice(0, 4):
		names.append(String((raw_n as Dictionary).get("name", "")))
	var suffix := " 等 %d 类需求" % needs.size() if needs.size() > names.size() else ""
	var body := UIControlParts.label()
	body.theme_type_variation = &"PKDossierCaption"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.text = "满足：%s%s" % ["、".join(names), suffix]
	vb.add_child(body)
	return card


static func build_infra_usage_card(con_count: int, samples: PackedStringArray, maint_count: int) -> Control:
	var card := UIControlParts.panel_container()
	card.theme_type_variation = &"PKPaperNote"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var vb := UIControlParts.v_box_container()
	vb.add_theme_constant_override("separation", 3)
	card.add_child(vb)
	var top := UIControlParts.h_box_container()
	top.add_theme_constant_override("separation", 6)
	vb.add_child(top)
	top.add_child(make_icon_badge(&"map.construction", 18.0, UITokens.DOSSIER_BRASS))
	var title := UIControlParts.label()
	title.theme_type_variation = &"PKDossierRowText"
	title.text = "基建与维护消耗"
	top.add_child(title)
	var lines := PackedStringArray()
	if con_count > 0:
		var sample_txt := "（如 %s）" % "、".join(samples) if not samples.is_empty() else ""
		lines.append("用于 %d 种建筑建造%s" % [con_count, sample_txt])
	if maint_count > 0:
		lines.append("用于 %d 种建筑日常维护" % maint_count)
	var body := UIControlParts.label()
	body.theme_type_variation = &"PKDossierCaption"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.text = "\n".join(lines)
	vb.add_child(body)
	return card
