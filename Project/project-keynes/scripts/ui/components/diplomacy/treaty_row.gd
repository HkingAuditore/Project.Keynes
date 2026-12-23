extends HBoxContainer

## 一种条约一行：图标、名称、说明、操作。各状态占位相同，切换时不跳动。

signal action_requested(treaty_id: String)
signal reasons_requested(treaty_id: String)

var treaty_id := ""
var _data := {}

@onready var _icon: IconBadge = $Icon
@onready var _name: Label = $Name
@onready var _note: Button = $Note
@onready var _action: Button = $Action


func _ready() -> void:
	_action.pressed.connect(func() -> void: action_requested.emit(treaty_id))
	_note.pressed.connect(func() -> void: reasons_requested.emit(treaty_id))
	UIAnimation.bind_tactile_button(_action)


func set_treaty(data: Dictionary) -> void:
	if data.hash() == _data.hash():
		return
	_data = data
	treaty_id = String(data.id)
	_icon.set_semantic(StringName(data.icon))
	_name.text = String(data.label)
	_note.text = String(data.note)
	_note.tooltip_text = "查看意愿构成" if not (data.factors as Array).is_empty() else ""
	_note.disabled = (data.factors as Array).is_empty()
	var ink: Color = {"active": UITokens.DOSSIER_VERDIGRIS, "willing": UITokens.DOSSIER_VERDIGRIS,
		"refused": UITokens.DOSSIER_OXBLOOD, "blocked": UITokens.DOSSIER_OXBLOOD,
		"cooldown": UITokens.DOSSIER_BRASS.darkened(0.25)}.get(String(data.state), UITokens.DOSSIER_INK_SOFT)
	for state in ["font_color", "font_disabled_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		_note.add_theme_color_override(state, ink)
	_action.text = String(data.action)
	_action.disabled = not bool(data.enabled)
	_action.tooltip_text = "" if bool(data.enabled) else String(data.note)
	if bool(data.danger):
		_action.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
	else:
		_action.remove_theme_color_override("font_color")


func action_button() -> Button:
	return _action
