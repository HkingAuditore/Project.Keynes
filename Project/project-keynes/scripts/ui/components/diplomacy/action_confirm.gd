extends PanelContainer

## 有代价的操作统一在这里确认：写清后果，再由玩家落印。

signal confirmed

@onready var _title: Label = %ConfirmTitle
@onready var _body: Label = %ConfirmBody
@onready var _accept: Button = %ConfirmAccept
@onready var _cancel: Button = %ConfirmCancel
@onready var _choices: VBoxContainer = %ConfirmChoices

var _return_focus: Control
var _action := Callable()


func _ready() -> void:
	visible = false
	_accept.pressed.connect(func() -> void:
		var action := _action
		close()
		confirmed.emit()
		if action.is_valid():
			action.call())
	_cancel.pressed.connect(close)
	for index in _choices.get_child_count():
		var button := _choices.get_child(index) as Button
		UIAnimation.bind_tactile_button(button)
		button.pressed.connect(func() -> void:
			var action := _action
			close()
			confirmed.emit()
			if action.is_valid():
				action.call(index))
	UIAnimation.bind_tactile_button(_accept)


func ask(title: String, lines: PackedStringArray, accept: String, danger: bool, source: Control, action: Callable) -> void:
	_title.text = title
	_body.text = "\n".join(lines)
	_body.visible = not lines.is_empty()
	_choices.visible = false
	_accept.visible = true
	_accept.text = accept
	_accept.theme_type_variation = &"PKSealPrimaryButton" if danger else &"PKPrimaryButton"
	_open(source, action)


## 每项一行：标签在前，代价和收益在后；付不起的不能选。
func choose(title: String, rows: Array, source: Control, action: Callable) -> void:
	_title.text = title
	_body.visible = false
	_accept.visible = false
	_choices.visible = true
	for index in _choices.get_child_count():
		var button := _choices.get_child(index) as Button
		button.visible = index < rows.size()
		if button.visible:
			button.text = "%s　%s" % [rows[index].label, rows[index].note]
			button.disabled = not bool(rows[index].enabled)
			button.tooltip_text = "国库不足" if button.disabled else ""
	_open(source, action)


func _open(source: Control, action: Callable) -> void:
	_action = action
	_return_focus = source
	visible = true
	%Shade.visible = true
	reset_size()
	set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	UIAnimation.crossfade(self)
	_cancel.grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	%Shade.visible = false
	_action = Callable()
	if _return_focus != null and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()
