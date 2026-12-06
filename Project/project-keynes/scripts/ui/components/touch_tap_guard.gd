extends RefCounted
class_name TouchTapGuard

## 滚屏安全的轻点 / 滑块轴向消歧守卫。
##
## 解决全部「按下即触发 / accept_event 锁死 ScrollContainer」问题：
##   - 轻点模式：按下记录起点，移动超阈值自动取消，抬手未超阈值才返回 true；
##   - 滑块轴向模式：纵向位移先超阈值判为 VERTICAL（让给父级 ScrollContainer），
##     横向位移先超阈值判为 HORIZONTAL（锁定滑块拖动）。

const AXIS_UNDECIDED := 0
const AXIS_NONE := 0
const AXIS_HORIZONTAL := 1
const AXIS_VERTICAL := -1
const AXIS_LOCK_PX := 8.0
const AXIS_HORIZONTAL_BIAS := 1.25

var drag_threshold: float = 12.0
var axis_ratio: float = 1.25


static func drag_threshold_px() -> float:
	return 12.0

var _active := false
var _cancelled := false
var _pointer_id := -1
var _start_pos := Vector2.ZERO
var _axis := AXIS_UNDECIDED


func _init(threshold: float = 12.0, ratio: float = 1.25) -> void:
	drag_threshold = maxf(threshold, 1.0)
	axis_ratio = maxf(ratio, 1.0)


func is_active() -> bool:
	return _active


func is_cancelled() -> bool:
	return _cancelled


func current_axis() -> int:
	return _axis


func axis_state() -> int:
	return _axis


func begin(pos: Vector2, pointer_id: int = -1) -> void:
	_active = true
	_cancelled = false
	_pointer_id = pointer_id
	_start_pos = pos
	_axis = AXIS_UNDECIDED


func move(pos: Vector2, pointer_id: int = -1) -> int:
	if not _active or (pointer_id != _pointer_id and _pointer_id != -1):
		return AXIS_UNDECIDED
	var delta := pos - _start_pos
	if delta.length() > drag_threshold:
		_cancelled = true
	if _axis == AXIS_UNDECIDED:
		var ax := absf(delta.x)
		var ay := absf(delta.y)
		if ay >= drag_threshold and ay >= ax * axis_ratio:
			_axis = AXIS_VERTICAL
		elif ax >= drag_threshold and ax >= ay * axis_ratio:
			_axis = AXIS_HORIZONTAL
	return _axis


## 抬手判定：仅在同指针按下、未因拖拽取消且终点距起点 <= 阈值时返回 true。
func end_tap(pos: Vector2, pointer_id: int = -1) -> bool:
	if not _active:
		return false
	if _pointer_id != -1 and pointer_id != _pointer_id:
		return false
	var ok := not _cancelled and pos.distance_to(_start_pos) <= drag_threshold
	cancel()
	return ok


func cancel() -> void:
	_active = false
	_cancelled = false
	_pointer_id = -1
	_axis = AXIS_UNDECIDED


func process_tap(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if mb.pressed:
			begin(mb.position, -1)
			return false
		return end_tap(mb.position, -1)
	if event is InputEventMouseMotion:
		if _active:
			move((event as InputEventMouseMotion).position, -1)
		return false
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			begin(touch.position, touch.index)
			return false
		return end_tap(touch.position, touch.index)
	if event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if _active:
			move(drag.position, drag.index)
		return false
	return false


func process_axis_slider(event: InputEvent) -> int:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return _axis
		if mb.pressed:
			begin(mb.position, -1)
			return AXIS_UNDECIDED
		var prev := _axis
		cancel()
		return prev
	if event is InputEventMouseMotion:
		return move((event as InputEventMouseMotion).position, -1)
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			begin(touch.position, touch.index)
			return AXIS_UNDECIDED
		if _pointer_id == -1 or touch.index == _pointer_id:
			var prev := _axis
			cancel()
			return prev
		return _axis
	if event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		return move(drag.position, drag.index)
	return _axis
