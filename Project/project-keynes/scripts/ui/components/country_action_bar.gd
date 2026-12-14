extends PanelContainer
class_name CountryActionBar


signal section_selected(section_id: String)

const BAR_HEIGHT := 86.0
const BUTTON_SIZE := Vector2(72.0, 66.0)
const COMPACT_BUTTON_WIDTH := 62.0
const ICON_SIZE := 42
const SECTIONS := [
	{"id": "technology", "label": "科技", "icon": &"hud.country.technology", "available": true},
	{"id": "politics", "label": "政务", "icon": &"hud.country.ideology", "available": true},
	{"id": "economy", "label": "经济", "icon": &"hud.country.economy", "available": true},
	{"id": "military", "label": "军事", "icon": &"hud.country.military", "available": true},
	{"id": "diplomacy", "label": "外交", "icon": &"hud.country.diplomacy", "available": true},
]

var _buttons: Dictionary = {}
var _active_section := ""


func _ready() -> void:
	if not _buttons.is_empty():
		return
	name = "CountryActionBar"
	custom_minimum_size = Vector2(0.0, BAR_HEIGHT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var row := $Sections as HBoxContainer
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 6)
	var scene_buttons := row.get_children()
	for index in range(SECTIONS.size()):
		var definition: Dictionary = SECTIONS[index]
		var section_id := String(definition.id)
		var available := bool(definition.available)
		var button := scene_buttons[index] as Button
		button.set_meta(&"ui_sound", &"fold")
		var tooltip := String(definition.label) \
			if available else "%s（尚未开放）" % String(definition.label)
		IconButton.configure(button, tooltip, true, false)
		button.text = ""
		button.focus_mode = Control.FOCUS_NONE
		button.disabled = not available
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND \
			if available else Control.CURSOR_ARROW
		var icon := button.get_node("Column/Icon") as TextureRect
		icon.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
		icon.texture = IconCatalog.texture_for_key(definition.icon)
		icon.modulate = Color.WHITE if available else Color(0.76, 0.72, 0.64, 0.42)
		var caption := button.get_node("Column/Caption") as Label
		caption.text = String(definition.label)
		caption.visible = true
		caption.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
		caption.add_theme_font_size_override("font_size", 12)
		caption.add_theme_color_override("font_color", UITokens.HUD_INK)
		if available:
			UIAnimation.bind_tactile_button(button)
			button.pressed.connect(func() -> void: section_selected.emit(section_id))
			button.mouse_entered.connect(_sync_button_visual.bind(section_id, true))
			button.mouse_exited.connect(_sync_button_visual.bind(section_id, false))
		_buttons[section_id] = button


func set_section_locks(locks: Dictionary) -> void:
	for definition in SECTIONS:
		var id := String(definition.id)
		var button := _buttons.get(id) as Button
		if button == null:
			continue
		button.disabled = locks.has(id) or not definition.available
		button.tooltip_text = "%s · %s" % [definition.label, locks[id]] if locks.has(id) else definition.label
		button.mouse_default_cursor_shape = Control.CURSOR_ARROW if button.disabled else Control.CURSOR_POINTING_HAND
		button.get_node("Column/Icon").modulate = Color(0.76, 0.72, 0.64, 0.42) if button.disabled else Color.WHITE
		button.get_node("Column/Caption").text = definition.label


func set_active(section_id: String) -> void:
	_active_section = section_id
	for id in _buttons:
		var button := _buttons[id] as Button
		if button != null and not button.disabled:
			var is_active := String(id) == section_id
			IconButton.set_active(button, is_active)
			_sync_button_visual(String(id), false)


## 极简状态角标（不挂汉字）：tone = "" 隐藏、"risk" 赭红、"warn" 琥珀、"action" 金色。
func set_badge(section_id: String, tone: String) -> void:
	var button := _buttons.get(section_id) as Button
	if button == null:
		return
	var badge := button.get_node_or_null("Badge") as ColorRect
	if badge == null:
		return
	var show_badge := not tone.is_empty()
	badge.visible = show_badge
	if not show_badge:
		return
	match tone:
		"risk":
			badge.color = UITokens.DOSSIER_OXBLOOD
		"warn":
			badge.color = UITokens.DOSSIER_BRASS
		_:
			badge.color = UITokens.ERA_BADGE_GOLD


func _sync_button_visual(section_id: String, hovered: bool) -> void:
	var button := _buttons.get(section_id) as Button
	if button == null or button.disabled:
		return
	var is_active := section_id == _active_section
	var icon := button.get_node_or_null("Column/Icon") as TextureRect
	if icon != null:
		icon.modulate = Color(1.08, 1.05, 0.98, 1.0) if (is_active or hovered) else Color.WHITE


func bar_height() -> float:
	return BAR_HEIGHT


## 触摸端命中区：66 设计像素本来就 ≥44dp，这里只保证不会被更小的主题覆盖回去。
## 由 GameUIManager 在移动端尺寸变化时调用；桌面/Web 不调用。
func apply_touch_metrics(min_height: float) -> void:
	for id in _buttons:
		var button := _buttons[id] as Button
		if button != null:
			button.custom_minimum_size.y = maxf(button.custom_minimum_size.y, min_height)


func set_compact(compact: bool) -> void:
	for id in _buttons:
		var button := _buttons[id] as Button
		if button != null:
			button.custom_minimum_size = Vector2(
				COMPACT_BUTTON_WIDTH if compact else BUTTON_SIZE.x,
				BUTTON_SIZE.y
			)
