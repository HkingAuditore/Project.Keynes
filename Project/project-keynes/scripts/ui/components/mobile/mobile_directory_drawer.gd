extends Control
class_name MobileDirectoryDrawer

## 移动端与极窄窗的全高纸面侧滑目录抽屉。
##
## 替代 132px 窄竖轨与挤爆屏幕的顶部按钮排：点击「≡ 目录」「图层」等入口后从左/右侧滑出，
## 每项提供大触控行（图标 + 名称 + 状态徽章），选择或点遮罩/返回键即刻收起。

signal item_selected(item_id: StringName, item: Dictionary)
signal drawer_closed()

const RowScene := preload("res://scenes/ui/mobile/mobile_directory_row.tscn")
const ViewportProfileScript := preload("res://scripts/ui/viewport_profile.gd")
const UIScreenStackScript := preload("res://scripts/ui/ui_screen_stack.gd")

@onready var _scrim: ColorRect = %Scrim
@onready var _drawer: PanelContainer = %Drawer
@onready var _title: Label = %Title
@onready var _close_button: Button = %CloseButton
@onready var _list_scroll: ScrollContainer = %ListScroll
@onready var _items_box: VBoxContainer = %Items

var _side: String = "left"
var _items: Array[Dictionary] = []
var _active_id: StringName = &""


func _ready() -> void:
	visible = false
	if _scrim != null and not _scrim.gui_input.is_connected(_on_scrim_input):
		_scrim.gui_input.connect(_on_scrim_input)
	if _close_button != null and not _close_button.pressed.is_connected(close_drawer):
		_close_button.pressed.connect(close_drawer)
	resized.connect(_layout_drawer)


func open_items(title: String, items: Array, active_id: StringName = &"",
		side: String = "left") -> bool:
	var valid: Array[Dictionary] = []
	for raw in items:
		if not (raw is Dictionary):
			continue
		var entry := raw as Dictionary
		var id := StringName(entry.get("id", &""))
		if id.is_empty():
			continue
		valid.append(entry.duplicate(true))
	if valid.is_empty():
		return false
	_items = valid
	_active_id = active_id
	_side = "right" if side == "right" else "left"
	if _title != null:
		_title.text = title
	_rebuild_rows()
	visible = true
	move_to_front()
	_layout_drawer()
	if _list_scroll != null:
		_list_scroll.scroll_vertical = 0
	if _drawer != null and is_inside_tree():
		var slide := Vector2(-24.0, 0.0) if _side == "left" else Vector2(24.0, 0.0)
		UIAnimation.refresh_rest_position(_drawer)
		UIAnimation.fade_slide_in(_drawer, slide, UITokens.ANIM_FAST)
	return true


func close_drawer() -> void:
	if not visible:
		return
	visible = false
	drawer_closed.emit()


func is_open() -> bool:
	return visible


func _rebuild_rows() -> void:
	if _items_box == null:
		return
	for child in _items_box.get_children():
		child.queue_free()
	var action_count := 0
	for entry in _items:
		if not bool(entry.get("section_header", false)):
			action_count += 1
	var use_two_cols := action_count >= 8
	_items_box.add_theme_constant_override(&"separation", 4 if use_two_cols else 6)
	var current_grid: GridContainer = null
	for entry in _items:
		var is_header := bool(entry.get("section_header", false))
		var row := _build_row_button(entry, is_header, use_two_cols)
		if row == null:
			continue
		if is_header or not use_two_cols:
			current_grid = null
			_items_box.add_child(row)
		else:
			if current_grid == null:
				current_grid = UIControlParts.grid_container()
				current_grid.columns = 2
				current_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				current_grid.add_theme_constant_override(&"h_separation", 4)
				current_grid.add_theme_constant_override(&"v_separation", 4)
				_items_box.add_child(current_grid)
			current_grid.add_child(row)


func _build_row_button(entry: Dictionary, is_header: bool, compact_grid: bool) -> Button:
	var row := RowScene.instantiate() as Button
	if row == null:
		return null
	var id := StringName(entry.get("id", &""))
	var label_text := String(entry.get("label", String(id)))
	var badge_text := String(entry.get("badge", ""))
	var icon_key := StringName(entry.get("icon_key", &""))
	var is_disabled := bool(entry.get("disabled", false))
	var is_selected := (id == _active_id) or bool(entry.get("active", false))

	var icon := row.get_node_or_null("%Icon") as IconBadge
	var title_lbl := row.get_node_or_null("%Title") as Label
	var badge_lbl := row.get_node_or_null("%Badge") as Label

	if icon != null:
		icon.visible = not icon_key.is_empty()
		if icon.visible:
			if compact_grid:
				icon.custom_minimum_size = Vector2(18.0, 18.0)
			icon.set_semantic(icon_key, UITokens.DOSSIER_INK if not is_disabled else UITokens.DOSSIER_INK_MUTED)
	if title_lbl != null:
		title_lbl.text = label_text
		if compact_grid and not is_header:
			title_lbl.add_theme_font_size_override(&"font_size", 14)
	if badge_lbl != null:
		badge_lbl.text = badge_text
		badge_lbl.visible = not badge_text.is_empty() and (not compact_grid or is_selected)

	row.button_pressed = is_selected
	row.disabled = is_disabled or is_header
	if is_header:
		row.custom_minimum_size.y = 26.0
		row.flat = true
		if title_lbl != null:
			title_lbl.add_theme_font_size_override("font_size", 13)
			title_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
	else:
		row.custom_minimum_size.y = 38.0 if compact_grid else 42.0
		if compact_grid:
			var margin := row.get_node_or_null("Margin") as MarginContainer
			if margin != null:
				margin.add_theme_constant_override(&"margin_left", 8)
				margin.add_theme_constant_override(&"margin_right", 8)
				margin.add_theme_constant_override(&"margin_top", 4)
				margin.add_theme_constant_override(&"margin_bottom", 4)
			var hbox := row.get_node_or_null("Margin/Row") as HBoxContainer
			if hbox != null:
				hbox.add_theme_constant_override(&"separation", 6)
		var captured := entry.duplicate(true)
		row.pressed.connect(func() -> void:
			_active_id = id
			close_drawer()
			item_selected.emit(id, captured))
	return row


func _layout_drawer() -> void:
	if _drawer == null:
		return
	var safe := ViewportProfileScript.safe_size_for(self)
	var drawer_w := clampf(safe.x * 0.80, 240.0, minf(340.0, maxf(240.0, safe.x - 20.0)))
	if _side == "right":
		_drawer.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
		_drawer.offset_left = -drawer_w - 10.0
		_drawer.offset_right = -10.0
	else:
		_drawer.set_anchors_preset(Control.PRESET_LEFT_WIDE)
		_drawer.offset_left = 10.0
		_drawer.offset_right = 10.0 + drawer_w
	_drawer.offset_top = 10.0
	_drawer.offset_bottom = -10.0


func _on_scrim_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		close_drawer()
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") \
			or (InputMap.has_action(&"player_cancel") \
				and event.is_action_pressed(&"player_cancel")):
		close_drawer()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and visible:
		if UIScreenStackScript.consume_go_back():
			close_drawer()
