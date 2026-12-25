extends RefCounted

## "Call every corps off this line". It leaves the line undefended, so the first
## press only says so and the second one sends.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const IDLE := "全部调回"
const ARMED := "确认调回？此线将无人防守"

signal confirmed(ids: Array)
var button := Kit.button(IDLE)
var _ids := []


func _init() -> void:
	button.name = "RecallAll"
	button.tooltip_text = "所有军团离开这条战线，此线将无人防守"
	button.pressed.connect(_press)
	button.visible = false


## The corps now on the line. A changed roster asks again.
func offer(ids: Array) -> void:
	ids.sort()
	if ids != _ids:
		_ids = ids
		disarm()
	button.visible = not ids.is_empty()


func disarm() -> void:
	button.text = IDLE


func _press() -> void:
	if button.text == IDLE:
		button.text = ARMED
		return
	disarm()
	confirmed.emit(_ids.duplicate())
