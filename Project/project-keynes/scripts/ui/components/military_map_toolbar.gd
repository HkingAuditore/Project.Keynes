extends Control
class_name MilitaryMapToolbar

## Compact map-reading palette for military layers.  It owns no simulation
## state: each toggle only changes presentation visibility on MilitaryMapLayers.

const BUTTON_SCENE := preload("res://scenes/ui/map_overlay_icon_button.tscn")
const BUTTON_SIZE := Vector2(48.0, 46.0)
const ITEMS := [
	{"id": &"armies", "icon": &"military.banner", "title": "军团与旗牌", "default": true},
	{"id": &"front", "icon": &"military.war.front", "title": "战线", "default": true},
	{"id": &"battle", "icon": &"military.war.battle", "title": "交战", "default": true},
	{"id": &"occupation", "icon": &"military.army.defense", "title": "占领区域", "default": true},
	{"id": &"area", "icon": &"military.plan.target", "title": "控制区域", "default": true},
	{"id": &"convoy", "icon": &"military.ledger.convoy", "title": "军需补给（默认仅显示所选军团）", "default": false},
	{"id": &"logistics", "icon": &"military.ledger.secure_convoy", "title": "后勤地图 · 虚线为设施归属，实线为在途供需关系（非路径）", "default": false},
	{"id": &"route", "icon": &"map.expedition", "title": "行军路线", "default": true},
]

signal layer_toggled(layer_id: StringName, enabled: bool)

var _buttons: Dictionary = {}
var _enabled := {&"hidden": false, &"detailed": false}
var _mode := 0
var _mode_button: MenuButton
const MODES := ["标准地图", "作战地图", "隐藏军事标记", "后勤地图"]


func _ready() -> void:
	visible = false
	$Panel.hide()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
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


func attach_mode_menu(column: VBoxContainer) -> void:
	if is_instance_valid(_mode_button):
		return
	_mode_button = MenuButton.new()
	_mode_button.name = "MilitaryMode"
	_mode_button.flat = false
	_mode_button.theme_type_variation = &"PKHUDButton"
	_mode_button.custom_minimum_size = Vector2(60, 60)
	_mode_button.focus_mode = Control.FOCUS_NONE
	_mode_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	column.add_child(_mode_button)
	var peer := column.get_node_or_null("Geography") as Button
	if peer != null:
		for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			_mode_button.add_theme_stylebox_override(state, peer.get_theme_stylebox(state))
	var popup := _mode_button.get_popup()
	for i in MODES.size():
		popup.add_radio_check_item(MODES[i], i)
	popup.id_pressed.connect(_choose_mode)
	_sync_mode()


func _choose_mode(index: int) -> void:
	if index < 0 or index >= MODES.size():
		return
	_mode = index
	var changes := {
		&"logistics": index == 3,
		&"convoy": index == 3,
		&"detailed": index == 1,
		&"hidden": index == 2,
	}
	if index != 2:
		changes[&"armies"] = true
	for key in changes:
		if _enabled[key] != changes[key]:
			set_layer_visibility(key, changes[key])
			layer_toggled.emit(key, changes[key])
	_sync_mode()


func _sync_mode() -> void:
	var index := 2 if _enabled.hidden else (1 if _enabled.detailed else (3 if _mode == 3 and _enabled.get(&"logistics", false) else 0))
	# 预设菜单已覆盖作战/后勤/标准/隐藏，不再弹出 8 按钮侧栏。
	$Panel.visible = false
	if not is_instance_valid(_mode_button):
		return
	_mode_button.visible = visible
	IconButton.apply(_mode_button, &"hud.overlay.military", MapOverlayToolbar.PRIMARY_ICON_SIZE, "军事视角 · %s" % MODES[index], true)
	_mode_button.modulate.a = 0.65 if index == 2 else 1.0
	for i in MODES.size():
		_mode_button.get_popup().set_item_checked(i, i == index)


func set_available(available: bool) -> void:
	visible = available
	_sync_mode()


func set_layer_visibility(layer_id: StringName, enabled: bool) -> void:
	if layer_id in [&"hidden", &"detailed"]:
		_enabled[layer_id] = enabled
		_sync_mode()
		return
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
