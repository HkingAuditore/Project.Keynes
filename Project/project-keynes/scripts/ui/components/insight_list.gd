extends VBoxContainer
class_name InsightList

signal item_activated(item: Dictionary)

const InsightRowScene := preload("res://scenes/ui/insight_row.tscn")
const ROW_CAPACITY := 4

var _rows: Array[HBoxContainer] = []
var _icons: Array[IconBadge] = []
var _labels: Array[Label] = []
var _row_items: Array[Dictionary] = []
var _items_applied := false


func _ready() -> void:
	add_theme_constant_override("separation", UITokens.SPACE_SM)
	if _rows.is_empty():
		_index_existing_rows()
		if _rows.is_empty():
			_ensure_capacity(ROW_CAPACITY)
	if not _items_applied:
		for row in _rows:
			row.visible = false


func set_items(items: Array) -> void:
	if _rows.is_empty():
		_index_existing_rows()
	_ensure_capacity(maxi(items.size(), ROW_CAPACITY))
	update_items(items)
	_items_applied = true


func update_items(items: Array) -> void:
	_row_items.resize(_rows.size())
	for i in range(_rows.size()):
		var visible_row := i < items.size()
		_rows[i].visible = visible_row
		if not visible_row:
			_row_items[i] = {}
			continue
		var data: Dictionary = items[i]
		_row_items[i] = data
		var accent: Color = data.get("accent", UITokens.ACCENT)
		var clickable := int(data.get("target_index", -1)) >= 0 or data.has("action")
		_icons[i].set_semantic(
			StringName(data.get("icon", &"summary.overview")), accent)
		_labels[i].text = String(data.get("text", ""))
		_labels[i].add_theme_color_override("font_color",
			accent if data.has("action") else (UITokens.DOSSIER_OXBLOOD if clickable and not bool(data.get("met", false)) else UITokens.ARCHIVE_INK))
		var tooltip := String(data.get("tooltip", "")).strip_edges()
		var has_tooltip := not tooltip.is_empty()
		_rows[i].mouse_filter = (Control.MOUSE_FILTER_STOP if clickable
			else (Control.MOUSE_FILTER_PASS if has_tooltip else Control.MOUSE_FILTER_IGNORE))
		_rows[i].mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if clickable else Control.CURSOR_ARROW
		_rows[i].tooltip_text = (String(data.get("action", "点击跳转查看该前置科技的条件"))
			if clickable else tooltip)


func _index_existing_rows() -> void:
	_rows.clear()
	_icons.clear()
	_labels.clear()
	_row_items.clear()
	for child in get_children():
		var row := child as HBoxContainer
		if row == null:
			continue
		var icon := row.get_node_or_null("Icon") as IconBadge
		var label := row.get_node_or_null("Label") as Label
		if icon == null or label == null:
			continue
		_bind_row_input(row, _rows.size())
		_rows.append(row)
		_icons.append(icon)
		_labels.append(label)
		_row_items.append({})


func _ensure_capacity(count: int) -> void:
	while _rows.size() < count:
		var row := InsightRowScene.instantiate() as HBoxContainer
		var icon := row.get_node("Icon") as IconBadge
		var label := row.get_node("Label") as Label
		add_child(row)
		_bind_row_input(row, _rows.size())
		_rows.append(row)
		_icons.append(icon)
		_labels.append(label)
		_row_items.append({})


func _bind_row_input(row: HBoxContainer, row_index: int) -> void:
	var handler := _on_row_gui_input.bind(row_index)
	if not row.gui_input.is_connected(handler):
		row.gui_input.connect(handler)


func _on_row_gui_input(event: InputEvent, row_index: int) -> void:
	if not (event is InputEventMouseButton):
		return
	var button := event as InputEventMouseButton
	if not button.pressed or button.button_index != MOUSE_BUTTON_LEFT:
		return
	if row_index < 0 or row_index >= _row_items.size():
		return
	var data: Dictionary = _row_items[row_index]
	if int(data.get("target_index", -1)) < 0 and not data.has("action"):
		return
	item_activated.emit(data)
