extends PanelContainer

## Drag-and-tap handle for portrait bottom sheets. Emits drag deltas and snap requests
## without owning simulation or panel state.

signal drag_delta(dy: float)
signal drag_finished(total_dy: float)
signal detent_toggle_requested()

@onready var _hint_label: Label = %HintLabel
@onready var _detent_button: Button = %DetentButton

var _dragging := false
var _touch_index := -1
var _start_y := 0.0
var _last_y := 0.0


func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_VSIZE
	if _detent_button != null:
		_detent_button.pressed.connect(func() -> void: detent_toggle_requested.emit())


func set_detent_label(detent_id: StringName) -> void:
	if _detent_button != null:
		match detent_id:
			&"full":
				_detent_button.text = "半屏"
			&"peek":
				_detent_button.text = "半屏"
			_:
				_detent_button.text = "展开"
	if _hint_label != null:
		match detent_id:
			&"full":
				_hint_label.text = "下滑缩回半屏"
			&"peek":
				_hint_label.text = "上滑恢复档案"
			_:
				_hint_label.text = "上滑展开 · 下滑看图"


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and _touch_index == -1:
			_touch_index = st.index
			_dragging = true
			_start_y = st.position.y
			_last_y = st.position.y
			accept_event()
		elif not st.pressed and st.index == _touch_index:
			_touch_index = -1
			_finish_drag(st.position.y)
			accept_event()
		return
	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if _dragging and sd.index == _touch_index:
			_step_drag(sd.position.y)
			accept_event()
		return
	if _touch_index != -1:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_dragging = true
			_start_y = mb.global_position.y
			_last_y = mb.global_position.y
			accept_event()
		elif _dragging:
			_finish_drag(mb.global_position.y)
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		_step_drag(mm.global_position.y)
		accept_event()


func _step_drag(current_y: float) -> void:
	var dy := current_y - _last_y
	_last_y = current_y
	if absf(dy) > 0.01:
		drag_delta.emit(dy)


func _finish_drag(end_y: float) -> void:
	_dragging = false
	var total_dy := end_y - _start_y
	if absf(total_dy) < 10.0:
		detent_toggle_requested.emit()
	else:
		drag_finished.emit(total_dy)
