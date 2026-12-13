extends VBoxContainer
class_name ResourceList

const ResourceRowScene := preload("res://scenes/ui/resource_row.tscn")

signal details_requested(request: Dictionary)

var _row_refs: Dictionary = {}
var _selected_row := ""


func set_rows(rows: Array) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_row_refs.clear()
	update_rows(rows)


func update_rows(rows: Array) -> void:
	var active_rows := {}
	for raw in rows:
		var data: Dictionary = raw
		var row_id := String(data.get("id", ""))
		if row_id.is_empty():
			continue
		active_rows[row_id] = true
		# Retain a stable button for each known resource across live updates.
		if not _row_refs.has(row_id):
			_row_refs[row_id] = _create_row(row_id)
		var refs: Dictionary = _row_refs[row_id]
		if bool(data.get("visible", true)):
			_apply_row(refs, data)
		else:
			refs.panel.hide()

	# 保持现存行可见，避免日更在按下和松开之间取消点击。
	for row_id in _row_refs.keys():
		if not active_rows.has(row_id):
			var row := (_row_refs[row_id] as Dictionary).get("panel") as Control
			row.visible = false


func _create_row(row_id: String) -> Dictionary:
	var panel := ResourceRowScene.instantiate() as PanelContainer
	add_child(panel)
	var button := panel.get_node("Button") as Button
	button.toggle_mode = true
	button.set_pressed_no_signal(row_id == _selected_row)
	button.pressed.connect(func() -> void: details_requested.emit(
		{"kind": "resource", "row_id": row_id}))
	var refs := {
		"panel": panel,
		"button": button,
		"icon": panel.get_node("Button/Margin/Line/Icon"),
		"name": panel.get_node("Button/Margin/Line/Name"),
		"density": panel.get_node("Button/Margin/Line/Density"),
		"value": panel.get_node("Button/Margin/Line/Value"),
		"delta": panel.get_node("Button/Margin/Line/Delta"),
	}
	return refs


func set_selected(row_id: String) -> void:
	_selected_row = row_id
	for key in _row_refs.keys():
		var refs: Dictionary = _row_refs[key]
		(refs.get("button") as Button).set_pressed_no_signal(String(key) == row_id)


func _apply_row(refs: Dictionary, data: Dictionary) -> void:
	var panel := refs.get("panel") as PanelContainer
	panel.show()
	var icon := refs.get("icon") as IconBadge
	icon.set_semantic(StringName(data.get("icon", &"economy.resource")),
		UITokens.DOSSIER_INK_SOFT)
	var name_label := refs.get("name") as Label
	name_label.text = String(data.get("name", "资源"))
	name_label.tooltip_text = "" if bool(data.get("extractable", true)) \
		else "当前科技尚不能开采"
	var density_label := refs.get("density") as Label
	density_label.text = String(data.get("density", ""))
	var value_label := refs.get("value") as Label
	value_label.text = String(data.get("value", ""))
	var delta_label := refs.get("delta") as Label
	delta_label.text = String(data.get("delta", ""))
	var delta_text := delta_label.text
	# 有日变化列时保留该列占位，即使某行当前没有可显示的变化值。
	# HBoxContainer 会在 visible=false 时移除该列，导致储量列在行间横向跳动。
	delta_label.visible = bool(data.get("show_delta_col", true))
	delta_label.add_theme_color_override(
		"font_color",
		UITokens.DOSSIER_VERDIGRIS if delta_text.begins_with("+") \
			else (UITokens.DOSSIER_OXBLOOD if delta_text.begins_with("-") \
				else UITokens.DOSSIER_INK_MUTED)
	)
