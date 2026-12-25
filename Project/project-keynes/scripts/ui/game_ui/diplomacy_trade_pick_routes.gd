extends RefCounted
class_name DiplomacyTradePickRoutes

## 外交交易桌的「地图直选模式」：临时收起国家卷宗，在地图上高亮可选地块，
## 点击即可增删，确认后回到交易桌并同步所选地块列表。

const META_SESSION := &"_diplomacy_trade_pick_session"
const META_BAR := &"_diplomacy_trade_pick_bar"


static func is_active(host) -> bool:
	return host != null and host.has_meta(META_SESSION) and not (host.get_meta(META_SESSION) as Dictionary).is_empty()


static func begin(host, payload: Dictionary) -> void:
	if host == null:
		return
	var allowed := PackedInt32Array(payload.get("allowed_cells", PackedInt32Array()))
	var selected := PackedInt32Array(payload.get("selected_cells", PackedInt32Array()))
	host.set_meta(META_SESSION, {
		"side": int(payload.get("side", 0)),
		"target_name": String(payload.get("target_name", "")),
		"allowed": allowed,
		"selected": selected,
	})
	if host._country_panel != null:
		host._country_panel.visible = false
	_show_bar(host)
	_render_overlay(host)


static func handle_map_cell(host, cell_index: int) -> bool:
	if not is_active(host):
		return false
	if cell_index < 0:
		return true
	var session: Dictionary = host.get_meta(META_SESSION)
	var allowed: PackedInt32Array = session.get("allowed", PackedInt32Array())
	var selected: PackedInt32Array = session.get("selected", PackedInt32Array())
	var idx := selected.find(cell_index)
	if idx >= 0:
		selected.remove_at(idx)
	elif allowed.find(cell_index) >= 0 and selected.size() < 16:
		selected.append(cell_index)
	session["selected"] = selected
	host.set_meta(META_SESSION, session)
	_update_bar_text(host)
	_render_overlay(host)
	return true


static func finish(host, apply: bool) -> void:
	if not is_active(host):
		return
	var session: Dictionary = host.get_meta(META_SESSION)
	var side := int(session.get("side", 0))
	var selected: Array = Array(session.get("selected", PackedInt32Array()))
	host.set_meta(META_SESSION, {})
	_hide_bar(host)
	if host._district_hover_layer != null and host._district_hover_layer.has_method("set_planning_preview"):
		host._district_hover_layer.set_planning_preview({})
	if host._country_panel != null:
		host._country_panel.visible = true
		var diplo = host._country_panel.get("_diplomacy_workspace")
		if diplo != null and diplo.has_method("apply_trade_map_pick"):
			if apply:
				diplo.apply_trade_map_pick(side, selected)
			elif diplo._trade_table != null and diplo._trade_table.has_method("resume_from_map_pick"):
				diplo._trade_table.resume_from_map_pick()
			elif diplo._trade_table != null:
				diplo._trade_table.visible = true


static func _render_overlay(host) -> void:
	if host._district_hover_layer == null or not host._district_hover_layer.has_method("set_planning_preview"):
		return
	var session: Dictionary = host.get_meta(META_SESSION)
	host._district_hover_layer.set_planning_preview({
		"candidates": session.get("allowed", PackedInt32Array()),
		"selected": session.get("selected", PackedInt32Array()),
	})


static func _show_bar(host) -> void:
	_hide_bar(host)
	var bar := PanelContainer.new()
	bar.name = "DiplomacyTradePickBar"
	bar.theme_type_variation = &"PKPaperPopup"
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_left = 220
	bar.offset_right = -220
	bar.offset_top = -78
	bar.offset_bottom = -18
	bar.z_index = 20

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	bar.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	margin.add_child(row)

	var lbl := Label.new()
	lbl.name = "PickStatus"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.theme_type_variation = &"PKDossierBody"
	row.add_child(lbl)

	var cancel_btn := Button.new()
	cancel_btn.text = "取消"
	cancel_btn.custom_minimum_size = Vector2(76, 36)
	cancel_btn.theme_type_variation = &"PKSlipButton"
	cancel_btn.pressed.connect(func() -> void: finish(host, false))
	row.add_child(cancel_btn)

	var ok_btn := Button.new()
	ok_btn.text = "确认返回交易桌"
	ok_btn.custom_minimum_size = Vector2(132, 36)
	ok_btn.theme_type_variation = &"PKSealPrimaryButton"
	ok_btn.pressed.connect(func() -> void: finish(host, true))
	row.add_child(ok_btn)

	host.add_child(bar)
	host.set_meta(META_BAR, bar)
	_update_bar_text(host)


static func _update_bar_text(host) -> void:
	if not host.has_meta(META_BAR):
		return
	var bar = host.get_meta(META_BAR)
	if bar == null or not is_instance_valid(bar):
		return
	var lbl: Label = bar.find_child("PickStatus", true, false)
	if lbl == null:
		return
	var session: Dictionary = host.get_meta(META_SESSION)
	var side_name := "我方转让地块" if int(session.get("side", 0)) == 0 else "对方求购地块"
	var sel: PackedInt32Array = session.get("selected", PackedInt32Array())
	lbl.text = "交易选地（%s · %s）：已选 %d 块，点击地图高亮格增删" % [
		String(session.get("target_name", "")), side_name, sel.size()]


static func _hide_bar(host) -> void:
	if host.has_meta(META_BAR):
		var bar = host.get_meta(META_BAR)
		if bar != null and is_instance_valid(bar):
			bar.queue_free()
		host.remove_meta(META_BAR)
