extends PanelContainer
class_name MobileDrillStack

## 移动端与极窄窗的多级钻取页眉与层级栈（L1 总览 → L2 分类目录 → L3 对象详情）。
##
## 自带 44dp 命中区的「← 返回」键、省略号面包屑、可选右侧动作键（如「收起看图」「目录」）与关闭键。
## 拒绝空 id 入栈及越过根层级弹栈，并在切层时自动把绑定 ScrollContainer 滚回顶部。

signal back_requested(popped_entry: Dictionary, current_entry: Dictionary)
signal level_changed(current_entry: Dictionary, depth: int)
signal secondary_pressed()
signal close_pressed()

@onready var _back_button: Button = %BackButton
@onready var _breadcrumb: Label = %Breadcrumb
@onready var _secondary_button: Button = %SecondaryButton
@onready var _close_button: Button = %CloseButton

var _stack: Array[Dictionary] = []
var _root_back_text: String = ""
var _secondary_text: String = ""
var _show_close: bool = false


func _ready() -> void:
	if _back_button != null and not _back_button.pressed.is_connected(_on_back_pressed):
		_back_button.pressed.connect(_on_back_pressed)
	if _secondary_button != null and not _secondary_button.pressed.is_connected(_on_secondary_pressed):
		_secondary_button.pressed.connect(_on_secondary_pressed)
	if _close_button != null and not _close_button.pressed.is_connected(_on_close_pressed):
		_close_button.pressed.connect(_on_close_pressed)
	_sync_header()


func configure_actions(secondary_text: String = "", show_close: bool = false,
		root_back_text: String = "") -> void:
	_secondary_text = secondary_text
	_show_close = show_close
	_root_back_text = root_back_text
	_sync_header()


func set_root(id: StringName, title: String, meta: Dictionary = {}) -> bool:
	if id.is_empty():
		return false
	_stack.clear()
	_stack.append({
		"id": id,
		"title": title.strip_edges(),
		"meta": meta.duplicate(true),
	})
	_sync_header()
	level_changed.emit(current_level(), _stack.size())
	return true


func push_level(id: StringName, title: String, meta: Dictionary = {},
		scroll_to_reset: ScrollContainer = null) -> bool:
	if id.is_empty():
		return false
	var entry := {
		"id": id,
		"title": title.strip_edges(),
		"meta": meta.duplicate(true),
	}
	if not _stack.is_empty() and StringName(_stack[-1].get("id", &"")) == id:
		_stack[-1] = entry
	else:
		_stack.append(entry)
	if scroll_to_reset != null:
		scroll_to_reset.scroll_vertical = 0
		scroll_to_reset.scroll_horizontal = 0
	_sync_header()
	level_changed.emit(current_level(), _stack.size())
	return true


func pop_level(scroll_to_reset: ScrollContainer = null) -> bool:
	if _stack.size() <= 1:
		return false
	var popped: Dictionary = _stack.pop_back()
	if scroll_to_reset != null:
		scroll_to_reset.scroll_vertical = 0
		scroll_to_reset.scroll_horizontal = 0
	_sync_header()
	var current := current_level()
	back_requested.emit(popped, current)
	level_changed.emit(current, _stack.size())
	return true


func reset_to_root(scroll_to_reset: ScrollContainer = null) -> void:
	if _stack.size() <= 1:
		_sync_header()
		return
	var root_entry: Dictionary = _stack[0]
	_stack = [root_entry]
	if scroll_to_reset != null:
		scroll_to_reset.scroll_vertical = 0
		scroll_to_reset.scroll_horizontal = 0
	_sync_header()
	level_changed.emit(current_level(), _stack.size())


func update_current_title(title: String) -> void:
	if _stack.is_empty():
		return
	_stack[-1]["title"] = title.strip_edges()
	_sync_header()


func depth() -> int:
	return _stack.size()


func can_go_back() -> bool:
	return _stack.size() > 1


func current_level() -> Dictionary:
	if _stack.is_empty():
		return {}
	return (_stack[-1] as Dictionary).duplicate(true)


func breadcrumb_text() -> String:
	if _stack.is_empty():
		return ""
	var parts := PackedStringArray()
	var start_idx := maxi(0, _stack.size() - 2)
	for i in range(start_idx, _stack.size()):
		var t := String(_stack[i].get("title", "")).strip_edges()
		if not t.is_empty():
			parts.append(t)
	return " › ".join(parts)


func _sync_header() -> void:
	if _back_button != null:
		if _stack.size() > 1:
			_back_button.visible = true
			_back_button.text = "← 返回"
		elif not _root_back_text.is_empty():
			_back_button.visible = true
			_back_button.text = _root_back_text
		else:
			_back_button.visible = false
	if _breadcrumb != null:
		_breadcrumb.text = breadcrumb_text()
	if _secondary_button != null:
		_secondary_button.visible = not _secondary_text.is_empty()
		_secondary_button.text = _secondary_text
	if _close_button != null:
		_close_button.visible = _show_close


func _on_back_pressed() -> void:
	if _stack.size() > 1:
		pop_level()
	else:
		back_requested.emit({}, current_level())


func _on_secondary_pressed() -> void:
	secondary_pressed.emit()


func _on_close_pressed() -> void:
	close_pressed.emit()
