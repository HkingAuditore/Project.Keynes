extends Control
class_name MilitaryMapToolbar

## Compact map-reading palette for military layers.  It owns no simulation
## state: each toggle only changes presentation visibility on MilitaryMapLayers.

const BUTTON_SCENE := preload("res://scenes/ui/map_overlay_icon_button.tscn")
const BUTTON_SIZE := Vector2(48.0, 46.0)
const ITEMS := [
	{"id": &"armies", "icon": &"military.banner", "title": "部队与旗牌", "default": true},
	{"id": &"front", "icon": &"military.war.front", "title": "战线", "default": true},
	{"id": &"battle", "icon": &"military.war.battle", "title": "交战", "default": true},
	{"id": &"occupation", "icon": &"military.army.defense", "title": "占领区域", "default": true},
	{"id": &"area", "icon": &"military.plan.target", "title": "控制区域", "default": true},
	{"id": &"convoy", "icon": &"military.ledger.convoy", "title": "军需补给（默认仅显示所选部队）", "default": false},
	{"id": &"logistics", "icon": &"military.ledger.secure_convoy", "title": "后勤地图 · 虚线为设施归属，实线为在途供需关系（非路径）", "default": false},
	{"id": &"route", "icon": &"map.expedition", "title": "行军路线", "default": true},
]

signal layer_toggled(layer_id: StringName, enabled: bool)

var _buttons: Dictionary = {}
var _enabled := {}


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_PASS
	for item in ITEMS:
		var button := BUTTON_SCENE.instantiate() as Button
		button.name = String(item.id).capitalize()
		button.custom_minimum_size = BUTTON_SIZE
		button.focus_mode = Control.FOCUS_NONE # map gesture overlay boundary
		button.tooltip_text = String(item.title)
		var default_on := bool(item.get("default", true))
		IconButton.apply(button, item.icon, 32, button.tooltip_text, true, default_on)
		button.pressed.connect(_on_pressed.bind(StringName(item.id), button))
		$Panel/Margin/Column.add_child(button)
		_buttons[item.id] = button
		_enabled[item.id] = default_on


func set_available(available: bool) -> void:
	visible = available


func set_layer_visibility(layer_id: StringName, enabled: bool) -> void:
	if not _buttons.has(layer_id):
		return
	_enabled[layer_id] = enabled
	(_buttons[layer_id] as Button).set_pressed_no_signal(enabled)


func layer_visibility() -> Dictionary:
	return _enabled.duplicate()


func _on_pressed(layer_id: StringName, button: Button) -> void:
	var enabled := button.button_pressed
	_enabled[layer_id] = enabled
	layer_toggled.emit(layer_id, enabled)
