extends PanelContainer
class_name MapWorkModePill

## 统一的地图交互工作态胶囊（派遣选点、议和割地、军事指派、望族看图、叙事定位、地块收起看图）。
##
## 进入地图交互时收起全屏/侧栏遮罩，仅在顶栏下方留一条浮空纸签，
## 把 90% 以上地图画布还给玩家点选与拖拽，并提供明确的「回到面板」与「取消」按键。

signal return_requested(mode_id: StringName)
signal cancel_requested(mode_id: StringName)

const ViewportProfileScript := preload("res://scripts/ui/viewport_profile.gd")

@onready var _icon: IconBadge = %Icon
@onready var _prompt_label: Label = %PromptLabel
@onready var _return_button: Button = %ReturnButton
@onready var _cancel_button: Button = %CancelButton

var _mode_id: StringName = &""
var _on_return: Callable = Callable()
var _on_cancel: Callable = Callable()


func _ready() -> void:
	visible = false
	if _return_button != null and not _return_button.pressed.is_connected(_on_return_pressed):
		_return_button.pressed.connect(_on_return_pressed)
	if _cancel_button != null and not _cancel_button.pressed.is_connected(_on_cancel_pressed):
		_cancel_button.pressed.connect(_on_cancel_pressed)


func present(config: Dictionary) -> bool:
	var id := StringName(config.get("id", &""))
	var prompt := String(config.get("prompt", "")).strip_edges()
	if id.is_empty() or prompt.is_empty():
		return false
	_mode_id = id
	_on_return = config.get("on_return", Callable())
	_on_cancel = config.get("on_cancel", Callable())

	var icon_key := StringName(config.get("icon_key", &""))
	if _icon != null:
		_icon.visible = not icon_key.is_empty()
		if _icon.visible:
			_icon.set_semantic(icon_key, UITokens.DOSSIER_INK)
	if _prompt_label != null:
		_prompt_label.text = prompt
	if _return_button != null:
		var return_label := String(config.get("return_label", "回到面板")).strip_edges()
		_return_button.text = return_label
		_return_button.visible = not return_label.is_empty()
	if _cancel_button != null:
		_cancel_button.visible = bool(config.get("show_cancel", true))

	visible = true
	move_to_front()
	layout_in_host(ViewportProfileScript.safe_size_for(self), float(config.get("top_offset", 68.0)))
	return true


func update_prompt(prompt: String) -> void:
	if _prompt_label != null and not prompt.strip_edges().is_empty():
		_prompt_label.text = prompt.strip_edges()


func dismiss(id: StringName = &"") -> void:
	if not id.is_empty() and id != _mode_id:
		return
	_mode_id = &""
	_on_return = Callable()
	_on_cancel = Callable()
	visible = false


func is_active(id: StringName = &"") -> bool:
	if not visible or _mode_id.is_empty():
		return false
	if id.is_empty():
		return true
	return _mode_id == id


func active_mode_id() -> StringName:
	return _mode_id if visible else &""


func layout_in_host(host_size: Vector2, top_offset: float = 68.0) -> void:
	if host_size.x <= 1.0:
		return
	var pill_w := clampf(host_size.x - 24.0, 240.0, 520.0)
	var pill_h := 48.0
	var x := maxf(12.0, (host_size.x - pill_w) * 0.5)
	var y := clampf(top_offset, 8.0, maxf(8.0, host_size.y - pill_h - 12.0))
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	offset_left = x
	offset_right = x + pill_w
	offset_top = y
	offset_bottom = y + pill_h


func _on_return_pressed() -> void:
	var id := _mode_id
	var cb := _on_return
	dismiss()
	if cb.is_valid():
		cb.call()
	return_requested.emit(id)


func _on_cancel_pressed() -> void:
	var id := _mode_id
	var cb := _on_cancel
	dismiss()
	if cb.is_valid():
		cb.call()
	cancel_requested.emit(id)
