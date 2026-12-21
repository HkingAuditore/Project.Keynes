extends VBoxContainer
class_name BuildingList

const BuildingRowScene := preload("res://scenes/ui/building_row.tscn")
const ROW_MIN_HEIGHT := 52.0
const HEADER_INSET := 4.0
const STAFFING_BOTTOM_INSET := 2.0

signal details_requested(request: Dictionary)

var _row_refs: Dictionary = {}
var _selected_row := ""


func set_rows(rows: Array) -> void:
	for child in get_children():
		child.queue_free()
	_row_refs.clear()
	for raw in rows:
		var data: Dictionary = raw
		var row_id := String(data.get("id", "building_%d" % _row_refs.size()))
		_row_refs[row_id] = _create_row(row_id, data)
	update_rows(rows)


func update_rows(rows: Array) -> void:
	var active_rows := {}
	for raw in rows:
		var data: Dictionary = raw
		var row_id := String(data.get("id", ""))
		if row_id.is_empty():
			continue
		active_rows[row_id] = true
		if not _row_refs.has(row_id):
			_row_refs[row_id] = _create_row(row_id, data)
		_apply_row(row_id, _row_refs[row_id], data)

	# 保持现存行可见，避免日更在按下和松开之间取消点击。
	for row_id in _row_refs.keys():
		if not active_rows.has(row_id):
			var row := (_row_refs[row_id] as Dictionary).get("panel") as Control
			row.visible = false


func _create_row(row_id: String, data: Dictionary) -> Dictionary:
	var panel := BuildingRowScene.instantiate() as PanelContainer
	add_child(panel)
	var button := panel.get_node("Body/Button") as Button
	button.toggle_mode = true
	button.pressed.connect(func() -> void:
		details_requested.emit({"kind": "building", "row_id": row_id}))
	var refs := {
		"panel": panel, "button": button,
		"icon": panel.get_node("Body/Button/Header/Icon"),
		"name": panel.get_node("Body/Button/Header/Identity/NameRow/Name"),
		"state_icon": panel.get_node("Body/Button/Header/Identity/NameRow/StateIcon"),
		"owner": panel.get_node("Body/Button/Header/Identity/Owner"),
		"count": panel.get_node("Body/Button/Header/Count"),
		"profit_label": panel.get_node("Body/Button/Header/ProfitBox/Label"),
		"profit": panel.get_node("Body/Button/Header/ProfitBox/Value"),
		"header": panel.get_node("Body/Button/Header"),
		"staffing": panel.get_node("Body/Button/StaffingStrip"),
	}
	_apply_row(row_id, refs, data)
	return refs


func set_selected(row_id: String) -> void:
	_selected_row = row_id
	for key in _row_refs.keys():
		var refs: Dictionary = _row_refs[key]
		(refs.get("button") as Button).set_pressed_no_signal(String(key) == row_id)


func _apply_row(_row_id: String, refs: Dictionary, data: Dictionary) -> void:
	var accent: Color = data.get("accent", UITokens.ACCENT)
	(refs.panel as Control).visible = bool(data.get("visible", true))
	(refs.icon as IconBadge).set_semantic(
		StringName(data.get("icon", &"economy.building")), UITokens.DOSSIER_INK_SOFT)
	(refs.name as Label).text = String(data.get("name", "建筑"))
	var owner_text := String(data.get("owner", ""))
	var status_text := String(data.get("status", ""))
	var job_rows: Array = data.get("job_rows", [])
	var state: Dictionary = data.get("state_summary", {})
	var state_accent: Color = InspectorNoteList.tick_color(state.get("accent", UITokens.WARN))
	var subtitle_label := refs.owner as Label
	if job_rows.is_empty():
		subtitle_label.text = owner_text if status_text.is_empty() \
			else "%s · %s" % [owner_text.trim_prefix("业主 · "), status_text]
		subtitle_label.remove_theme_color_override("font_color")
	else:
		var summary_status := _strip_staffing_status(status_text)
		subtitle_label.text = summary_status if not summary_status.is_empty() else owner_text
		if not state.is_empty():
			subtitle_label.add_theme_color_override("font_color", state_accent)
		else:
			subtitle_label.remove_theme_color_override("font_color")
	subtitle_label.tooltip_text = subtitle_label.text
	(refs.count as Label).text = String(data.get("count", ""))
	# 列头已标“利润”，常规行不再重复；机会收益、停产等例外状态仍写明。
	var profit_label := String(data.get("profit_label", "利润"))
	(refs.profit_label as Label).text = profit_label
	(refs.profit_label as Label).visible = profit_label != "净额"
	(refs.profit as Label).text = String(data.get("profit", ""))
	(refs.profit as Label).add_theme_color_override("font_color",
		InspectorFactGrid.tone_color(accent))
	(refs.state_icon as IconBadge).set_semantic(StringName(state.get("icon", &"")), state_accent)
	(refs.state_icon as Control).tooltip_text = String(state.get("label", ""))
	var staffing_strip := refs.get("staffing") as BuildingStaffingStrip
	if staffing_strip != null:
		staffing_strip.set_jobs(job_rows)
		var extra := staffing_strip.total_height() if staffing_strip.visible else 0.0
		var button := refs.get("button") as Button
		button.custom_minimum_size.y = ROW_MIN_HEIGHT + extra
		(refs.header as Control).offset_bottom = -HEADER_INSET - extra
		staffing_strip.offset_bottom = -STAFFING_BOTTOM_INSET
		staffing_strip.offset_top = -STAFFING_BOTTOM_INSET - extra
		button.tooltip_text = _jobs_tooltip(job_rows)


static func _strip_staffing_status(status_text: String) -> String:
	if status_text.is_empty():
		return ""
	var kept := PackedStringArray()
	for part in status_text.split(" · "):
		var trimmed := part.strip_edges()
		if trimmed.is_empty() or trimmed.begins_with("到岗 ") or trimmed.begins_with("缺业主 "):
			continue
		kept.append(trimmed)
	return " · ".join(kept)


static func _jobs_tooltip(job_rows: Array) -> String:
	var lines := PackedStringArray()
	for raw in job_rows:
		if not (raw is Dictionary):
			continue
		var job: Dictionary = raw
		var name := String(job.get("name", "")).strip_edges()
		var value := String(job.get("value", "")).strip_edges()
		if name.is_empty() and value.is_empty():
			continue
		lines.append("%s：%s" % [name, value])
	return "\n".join(lines)
