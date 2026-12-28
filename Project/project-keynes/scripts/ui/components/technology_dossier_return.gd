extends RefCounted

# Keep the original reader alive while the market, chain dialog and industry
# chapter replace each other. Never retain an economy or simulation snapshot.
var back: Button
var _origin := {}
var _dossier: EconomyDossier
var _rail: Button


func bind_panel(panel) -> void:
	_dossier = panel._economy_dossier
	_rail = panel.get_node_or_null("%RailClose")
	back = Button.new()
	back.text = "返回科技详情"
	back.visible = false
	back.custom_minimum_size.y = 36
	var area: Control = panel._section_host.get_parent()
	area.add_child(back)
	area.move_child(back, panel._section_host.get_index())
	back.pressed.connect(panel._request_section.bind("technology"))
	panel._technology_workspace.subject_requested.connect(_inspect.bind(panel))


func _inspect(kind: String, id: String, source: Button, panel) -> void:
	if panel.current_section() != "technology" or id.is_empty() or kind not in ["good", "building"]:
		return
	if panel.section_locks.has("economy"):
		source.tooltip_text = "经济卷宗尚未开放"
		source.grab_focus()
		return
	var workspace = panel._technology_workspace
	var scroll: ScrollContainer = workspace._detail._scroll
	_origin = {"index": workspace._selected_technology, "source": weakref(source),
		"offset": source.global_position.y - scroll.global_position.y,
		"subject_id": id, "kind": kind,
		"scroll": scroll.scroll_vertical, "list": workspace._available.scroll_vertical,
		"pan": workspace._tree._offset, "zoom": workspace._tree._pinch.zoom}
	panel._request_section("economy")
	if panel.current_section() != "economy":
		clear()
		return
	panel._economy_dossier.focus_technology_subject(kind, id)


func clear() -> void:
	if not _origin.is_empty() and is_instance_valid(_dossier):
		_dossier.clear_technology_focus()
	_origin = {}
	if back != null:
		back.hide()
	if _rail != null:
		_rail.tooltip_text = "返回地图"


func section_changed(section: String) -> void:
	back.visible = section == "economy" and not _origin.is_empty()
	if back.visible and _rail != null:
		_rail.tooltip_text = "返回科技详情"
	if section not in ["technology", "economy"]:
		clear()


func restore_if_needed(workspace) -> void:
	if _origin.is_empty():
		return
	var origin := _origin
	clear()
	workspace._set_detail_open(true)
	var tree: SceneTree = workspace.get_tree()
	await tree.process_frame
	await tree.process_frame
	if not is_instance_valid(workspace) or not workspace.is_visible_in_tree() or workspace._selected_technology != origin.index:
		return
	workspace._available.scroll_vertical = origin.list
	workspace._tree._pinch.zoom = origin.zoom
	workspace._tree._offset = origin.pan
	workspace._tree._clamp_offset()
	workspace._tree.queue_redraw()
	var scroll: ScrollContainer = workspace._detail._scroll
	var source := origin.source.get_ref() as Button
	if source == null:
		for candidate in workspace._detail._conditions.find_children("*", "Button", true, false):
			if candidate.is_visible_in_tree() and candidate.get_meta("subject_id", "") == origin.subject_id and candidate.get_meta("subject_kind", "") == origin.kind:
				source = candidate
				break
	if source != null and source.is_visible_in_tree():
		source.grab_focus()
		var anchor := source.global_position.y - scroll.global_position.y
		scroll.scroll_vertical = roundi(anchor - float(origin.offset) + scroll.scroll_vertical)
	else:
		scroll.scroll_vertical = origin.scroll
		workspace._detail._condition_title.grab_focus()
