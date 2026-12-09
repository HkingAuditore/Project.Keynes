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
	for entry in _items:
		var row := RowScene.instantiate() as Button
		if row == null:
			continue
		var id := StringName(entry.get("id", &""))
		var label_text := String(entry.get("label", String(id)))
		var badge_text := String(entry.get("badge", ""))
		var icon_key := StringName(entry.get("icon_key", &""))
		var is_header := bool(entry.get("section_header", false))
		var is_disabled := bool(entry.get("disabled", false))
		var is_selected := (id == _active_id) or bool(entry.get("active", false))

		var icon := row.get_node_or_null("%Icon") as IconBadge
		var title_lbl := row.get_node_or_null("%Title") as Label
		var badge_lbl := row.get_node_or_null("%Badge") as Label

		if icon != null:
			icon.visible = not icon_key.is_empty()
			if icon.visible:
				icon.set_semantic(icon_key, UITokens.DOSSIER_INK if not is_disabled else UITokens.DOSSIER_INK_MUTED)
		if title_lbl != null:
			title_lbl.text = label_text
		if badge_lbl != null:
			badge_lbl.text = badge_text
			badge_lbl.visible = not badge_text.is_empty()

		row.button_pressed = is_selected
		row.disabled = is_disabled or is_header
		if is_header:
			row.custom_minimum_size.y = 32.0
			row.flat = true
			if title_lbl != null:
				title_lbl.add_theme_font_size_override("font_size", 14)
				title_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
		else:
			var captured := entry.duplicate(true)
			row.pressed.connect(func() -> void:
				_active_id = id
				close_drawer()
				item_selected.emit(id, captured))
		_items_box.add_child(row)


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
