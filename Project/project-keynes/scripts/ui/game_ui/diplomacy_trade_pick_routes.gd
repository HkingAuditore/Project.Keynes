extends RefCounted
class_name DiplomacyTradePickRoutes

## 外交交易桌的「地图直选模式」：临时收起国家卷宗，在地图上高亮可选地块，
## 点击即可增删，确认后回到交易桌并同步所选地块列表。

const BAR_SCENE := preload("res://scenes/ui/diplomacy_trade_pick_bar.tscn")
const MAX_CELLS := 16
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
	elif allowed.find(cell_index) >= 0 and selected.size() < MAX_CELLS:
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
	var bar := BAR_SCENE.instantiate() as PanelContainer
	host.add_child(bar)
	host.set_meta(META_BAR, bar)
	var session: Dictionary = host.get_meta(META_SESSION)
	var target := String(session.get("target_name", "")).strip_edges()
	if target.is_empty():
		target = "对方"
	var direction := bar.get_node("%Direction") as Label
	direction.text = ("向%s转让地块" if int(session.side) == 0 else "向%s求购地块") % target
	direction.tooltip_text = direction.text
	bar.get_node("%Pin").set_semantic(&"action.pin", UITokens.DOSSIER_OXBLOOD)
	bar.get_node("%Cancel").pressed.connect(finish.bind(host, false))
	bar.get_node("%Confirm").pressed.connect(finish.bind(host, true))
	var resized := bar.get_viewport().size_changed
	var layout := func() -> void: _layout_bar(bar)
	resized.connect(layout)
	bar.tree_exiting.connect(func() -> void: resized.disconnect(layout), CONNECT_ONE_SHOT)
	_layout_bar(bar)
	_update_bar_text(host)


static func _layout_bar(bar: PanelContainer) -> void:
	var width := minf(664.0, bar.get_viewport_rect().size.x - 24.0)
	var layout := bar.get_node("%Layout") as GridContainer
	layout.columns = 1 if width < 600.0 else 2
	bar.offset_left = -width * 0.5
	bar.offset_right = width * 0.5
	bar.offset_top = bar.offset_bottom - 74.0


static func _update_bar_text(host) -> void:
	var bar := host.get_meta(META_BAR) as PanelContainer
	var session: Dictionary = host.get_meta(META_SESSION)
	var selected: PackedInt32Array = session.selected
	bar.get_node("%PickStatus").text = "已选 %d / %d 格" % [selected.size(), MAX_CELLS]
	bar.get_node("%Hint").text = ("已达上限，再点已选地块可移除" if selected.size() >= MAX_CELLS
		else "点选高亮地块，再点取消选择")


static func _hide_bar(host) -> void:
	if host.has_meta(META_BAR):
		var bar = host.get_meta(META_BAR)
		if bar != null and is_instance_valid(bar):
			bar.hide()
			bar.queue_free()
		host.remove_meta(META_BAR)
