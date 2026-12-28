extends DossierChart

## 军事页的「当地部队」名录：按军团和任务显示本格兵力，点击整行指挥。
## 只画本格在场的野战部队；本地驻防的兵员由上方驻军条承担，不重复列一遍。

signal army_selected(handle: int)

const TouchUI := preload("res://scripts/ui/touch_ui.gd")
const TouchTapGuard := preload("res://scripts/ui/components/touch_tap_guard.gd")
const ROW_HEIGHT := 36.0
const NAME_SIZE := 14
const HEADS_SIZE := 14
const TAG_SIZE := 11

var _rows: Array = []
var _hover := -1
var _press_index := -1
var _press_pos := Vector2.ZERO
var _press_moved := false


func _init() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_PASS
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func set_rows(rows: Array) -> void:
	_rows = rows
	_hover = -1
	var row_height := _row_height()
	custom_minimum_size = Vector2(0.0, row_height * float(_rows.size()))
	visible = not _rows.is_empty()
	_start_animation()


func row_count() -> int:
	return _rows.size()


## 行高跟着触摸档抬：桌面上 36px，触摸档取 TouchUI 的密集目标。
func _row_height() -> float:
	return maxf(ROW_HEIGHT, TouchUI.dense_units())


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and _hover >= 0:
		_hover = -1
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseMotion) and not (event is InputEventMouseButton):
		return
	var point: Vector2 = (event as InputEventMouseMotion).position \
		if event is InputEventMouseMotion else (event as InputEventMouseButton).position
	var index := int(floor(point.y / _row_height()))
	if index < 0 or index >= _rows.size():
		index = -1
	if event is InputEventMouseMotion:
		if _press_index >= 0 and point.distance_to(_press_pos) > TouchTapGuard.drag_threshold_px():
			_press_moved = true
		if index != _hover:
			_hover = index
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if index >= 0 \
				else Control.CURSOR_ARROW
			if index >= 0:
				preload("res://scripts/ui/ui_audio_feedback.gd").play_hover(self, &"click", StringName("r_%d" % index))
			queue_redraw()
		return
	var button := event as InputEventMouseButton
	if button.button_index != MOUSE_BUTTON_LEFT:
		return
	if TouchUI.is_touch():
		if button.pressed:
			_press_index = index
			_press_pos = point
			_press_moved = false
			return
		var hit := _press_index
		var moved := _press_moved
		_press_index = -1
		_press_moved = false
		if moved or hit < 0 or hit >= _rows.size():
			return
		accept_event()
		var touch_handle := int((_rows[hit] as Dictionary).get("handle", 0))
		if touch_handle != 0:
			army_selected.emit(touch_handle)
		return
	if not button.pressed or index < 0:
		return
	accept_event()
	var handle := int((_rows[index] as Dictionary).get("handle", 0))
	if handle != 0:
		army_selected.emit(handle)


func _draw() -> void:
	var w := size.x
	var row_height := _row_height()
	for index in range(_rows.size()):
		var row: Dictionary = _rows[index]
		var top := row_height * float(index)
		var baseline := top + row_height * 0.5 + 5.0
		if index == _hover:
			MilitaryPaperStyle.paper_bar(self, Rect2(Vector2(0.0, top + 1.0),
				Vector2(w, row_height - 2.0)), UITokens.DOSSIER_HOVER, 1.0)
		var name := String(row.get("name", ""))
		var command := bool(row.get("command", false))
		var muted := bool(row.get("foreign", false)) and not command
		var fitted := _fit_text(name, NAME_SIZE, w * 0.5, "sans_strong")
		_text(Vector2(0.0, baseline), fitted, NAME_SIZE,
			UITokens.DOSSIER_INK_MUTED if muted else UITokens.DOSSIER_INK, "sans_strong")
		if muted:
			# 「外」= 不是本格所属国的军队，紧跟番号；国名留在军务档案页里。
			_text(Vector2(_text_width(fitted, NAME_SIZE, "sans_strong") + 7.0,
				baseline - 1.0), "外", TAG_SIZE, UITokens.DOSSIER_OXBLOOD, "sans_strong")
		var heads := UITokens.format_compact_number_cn(float(row.get("heads", 0)), 1)
		if command:
			MilitaryPaperStyle.paper_bar(self, Rect2(w - 58, top + 4, 58, row_height - 8), UITokens.DOSSIER_OXBLOOD, 1.0)
			_text(Vector2(w - 58, baseline), "指挥", NAME_SIZE, Color.WHITE, "sans_strong", HORIZONTAL_ALIGNMENT_CENTER, 58.0)
		_text(Vector2(w - (144.0 if command else 74.0), baseline), heads + " 人", HEADS_SIZE, UITokens.DOSSIER_INK,
			"numeral", HORIZONTAL_ALIGNMENT_RIGHT, 74.0)
		MilitaryPaperStyle.wobble_line(self, Vector2(0.0, top + row_height - 1.0),
			Vector2(w, top + row_height - 1.0), Color(UITokens.DOSSIER_RULE, 0.22),
			1.0, 41 + index, 0.4, 3)
