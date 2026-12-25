extends PanelContainer
class_name RegimeCharterCard

## 单张法律纸卡：名称、机制简述、权能与数值加成芯片、阶层态度芯片。
## 切换为两步确认：首次点击展开底部撕纸便签（PKPaperPopup）列出净变化，点「确认」提交。

signal change_requested(regime_id: StringName)
signal armed(regime_id: StringName)

const IconBadgeScene := preload("res://scenes/ui/icon_badge.tscn")
const TouchInspectable = preload("res://scripts/ui/components/touch_inspectable.gd")
const PERSON_ICON := Vector2(22, 22)

var regime_id := ""
var _state := "available"
var _armed := false
var _switch_summary := ""
var _lock_reason := ""
var _signature := ""

@onready var _icon: IconBadge = $Margin/Column/Head/Icon
@onready var _name: Label = $Margin/Column/Head/Titles/Name
@onready var _status: Label = $Margin/Column/Head/Titles/Status
@onready var _conflict: Label = $Margin/Column/Head/Conflict
@onready var _action: Button = $Margin/Column/Head/Action
@onready var _detail: Label = $Margin/Column/Detail
@onready var _effects: HFlowContainer = $Margin/Column/Effects
@onready var _attitudes: HFlowContainer = $Margin/Column/Attitudes
@onready var _confirm_note: PanelContainer = $Margin/Column/ConfirmNote
@onready var _hint: Label = $Margin/Column/ConfirmNote/ConfirmRow/Hint
@onready var _cancel: Button = $Margin/Column/ConfirmNote/ConfirmRow/Cancel
@onready var _confirm: Button = $Margin/Column/ConfirmNote/ConfirmRow/Confirm


func _ready() -> void:
	_action.pressed.connect(_on_action_pressed)
	_cancel.pressed.connect(disarm)
	_confirm.pressed.connect(_on_confirm_pressed)
	for label in [_name, _status, _conflict]:
		(label as Label).autowrap_mode = TextServer.AUTOWRAP_OFF


func action_button() -> Button:
	return _action


func confirm_button() -> Button:
	return _confirm


## state: current（现行）/ pending（已选定待生效）/ available（可切换）/ incompatible（与他槽互斥）/ locked（同槽已有待生效切换）
func set_data(row: Dictionary, state: String, switch_summary: String) -> void:
	regime_id = String(row.get("id", ""))
	_state = state
	_switch_summary = switch_summary
	_lock_reason = String(row.get("lock_reason", ""))
	if state != "available":
		_armed = false
	_icon.set_semantic(StringName(row.get("icon_key", &"country.politics")),
		UITokens.DOSSIER_OXBLOOD if state == "current" else UITokens.DOSSIER_INK_SOFT)
	_name.text = String(row.get("display_name", regime_id))
	_detail.text = String(row.get("detail", ""))
	_detail.visible = not _detail.text.is_empty()
	var signature := str([row.get("powers", []), row.get("charter", []),
		row.get("supporters", []), row.get("opponents", [])])
	if signature != _signature:
		_signature = signature
		_fill_effects(row.get("powers", []), row.get("charter", []))
		_fill_attitudes(row.get("supporters", []), row.get("opponents", []))
	_effects.visible = _effects.get_child_count() > 0
	_attitudes.visible = _attitudes.get_child_count() > 0
	_apply_state()


func disarm() -> void:
	if not _armed:
		return
	_armed = false
	_apply_state()


func _apply_state() -> void:
	match _state:
		"current":
			_status.visible = true
			_status.text = "现行"
			_status.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
		"pending":
			_status.visible = true
			_status.text = "待生效"
			_status.add_theme_color_override("font_color", UITokens.DOSSIER_BRASS)
		_:
			_status.visible = false

	_conflict.visible = _state == "incompatible" and not _lock_reason.is_empty()
	_conflict.text = _lock_reason
	_conflict.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)

	_action.visible = _state != "current" and not _armed
	_action.disabled = _state != "available"
	_action.text = "待生效" if _state == "pending" else (
		"互斥" if _state == "incompatible" else "切换")
	_action.tooltip_text = _lock_reason if _state == "incompatible" else ""

	_confirm_note.visible = _armed and _state == "available"
	_hint.text = _switch_summary
	_hint.visible = not _switch_summary.is_empty()
	_hint.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)

	self_modulate = Color(1, 1, 1, 0.72) if (_state == "incompatible" or _state == "locked") \
		else Color(1, 1, 1, 1)


func _on_action_pressed() -> void:
	if _state != "available":
		return
	_armed = true
	_apply_state()
	armed.emit(StringName(regime_id))
	if _confirm.visible:
		_confirm.grab_focus()


func _on_confirm_pressed() -> void:
	if _state != "available" or not _armed:
		return
	_armed = false
	_apply_state()
	UIAnimation.stamp_confirm(self)
	preload("res://scripts/ui/ui_audio_feedback.gd").play_for(self, &"confirm")
	change_requested.emit(StringName(regime_id))


func _fill_effects(powers: Array, charter: Array) -> void:
	_clear(_effects)
	for raw in powers:
		var power: Dictionary = raw
		if not bool(power.get("granted", false)):
			continue
		var chip := UIControlParts.label()
		chip.theme_type_variation = &"PKDossierChip"
		chip.text = String(power.get("label", ""))
		chip.autowrap_mode = TextServer.AUTOWRAP_OFF
		chip.mouse_filter = Control.MOUSE_FILTER_PASS
		var tip := String(power.get("tooltip", ""))
		chip.tooltip_text = tip
		if not tip.is_empty():
			TouchInspectable.bind_tooltip(chip, chip.text, tip)
		chip.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
		_effects.add_child(chip)
	for raw in charter:
		var entry: Dictionary = raw
		var chip := UIControlParts.label()
		chip.theme_type_variation = &"PKDossierChip"
		chip.text = "%s %s" % [String(entry.get("label", "")),
			String(entry.get("value_text", ""))]
		chip.autowrap_mode = TextServer.AUTOWRAP_OFF
		chip.mouse_filter = Control.MOUSE_FILTER_PASS
		var tip := String(entry.get("tooltip", ""))
		chip.tooltip_text = tip
		if not tip.is_empty():
			TouchInspectable.bind_tooltip(chip, chip.text, tip)
		chip.add_theme_color_override("font_color",
			UITokens.DOSSIER_VERDIGRIS if bool(entry.get("beneficial", true))
			else UITokens.DOSSIER_OXBLOOD)
		_effects.add_child(chip)


func _fill_attitudes(supporters: Array, opponents: Array) -> void:
	_clear(_attitudes)
	_append_people(supporters, UITokens.DOSSIER_VERDIGRIS)
	_append_people(opponents, UITokens.DOSSIER_OXBLOOD)


func _append_people(people: Array, ink: Color) -> void:
	for raw in people:
		var person: Dictionary = raw
		var item := UIControlParts.h_box_container()
		item.add_theme_constant_override("separation", 3)
		item.mouse_filter = Control.MOUSE_FILTER_PASS
		var tip := String(person.get("tooltip", ""))
		item.tooltip_text = tip
		if not tip.is_empty():
			var person_title := "%s %s" % [String(person.get("name", "")),
				String(person.get("value_text", ""))]
			TouchInspectable.bind_tooltip(item, person_title.strip_edges(), tip)
		var icon := IconBadgeScene.instantiate() as IconBadge
		icon.custom_minimum_size = PERSON_ICON
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		item.add_child(icon)
		icon.set_semantic(StringName(person.get("icon", &"population.crowd")),
			UITokens.DOSSIER_INK_SOFT)
		var name_label := UIControlParts.label()
		name_label.theme_type_variation = &"PKDossierRowText"
		name_label.text = String(person.get("name", ""))
		name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		item.add_child(name_label)
		var value := UIControlParts.label()
		value.theme_type_variation = &"PKDossierValue"
		value.text = String(person.get("value_text", ""))
		value.autowrap_mode = TextServer.AUTOWRAP_OFF
		value.add_theme_color_override("font_color", ink)
		item.add_child(value)
		_attitudes.add_child(item)


func _clear(host: Node) -> void:
	for child in host.get_children():
		host.remove_child(child)
		child.queue_free()
