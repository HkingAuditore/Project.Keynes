extends DossierChart
class_name TechnologyQueueRow

## 研究队列中的一项：序号、名称、细进度线与预计完成。
## 行只在队列组成变化时创建；每日进度经 update_dynamic()/set_eta() 只重绘。

const DragPreviewScene := preload("res://scenes/ui/technology_drag_preview.tscn")
const TouchUI := preload("res://scripts/ui/touch_ui.gd")
const ROW_HEIGHT := 62.0
const REMOVE_SIZE := 28.0
const ACTION_GAP := 12.0
const TAP_DRAG_CANCEL_PX := 10.0

signal move_requested(technology: int, domain: int, position: int)
signal remove_requested(technology: int)
signal selected_requested(technology: int)

var technology_index := -1
var domain_index := -1
var queue_position := -1
var queue_length := 0
var display_name := ""

var _accent: Color = UITokens.DOSSIER_UMBER
var _state := 3
var _fraction := 0.0
var _eta := ""
var _hover := false
var _remove_hover := false
var _up_hover := false
var _down_hover := false
var _retired := false
var _press_active := false
var _press_pos := Vector2.ZERO
var _press_cancelled := false


func _init() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_PASS
	custom_minimum_size = Vector2(0.0, ROW_HEIGHT)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	if custom_minimum_size.y < ROW_HEIGHT:
		custom_minimum_size.y = ROW_HEIGHT


func setup(technology: int, domain: int, position: int, title: String,
		accent: Color, total_in_domain: int = 0) -> void:
	technology_index = technology
	domain_index = domain
	queue_position = position
	queue_length = total_in_domain
	display_name = title
	_accent = accent
	tooltip_text = "%s\n%s" % [title,
		"点击查看详情 · 使用按钮调整顺序或移出" if TouchUI.is_touch() else "点击查看详情 · 拖动调整队列顺序"]
	queue_redraw()


func set_queue_length(total_in_domain: int) -> void:
	if queue_length == total_in_domain:
		return
	queue_length = total_in_domain
	queue_redraw()


## Retired era tokens (old saves) stay visible but can only be removed:
## no drag-reorder and a fixed explanatory caption instead of an ETA.
func set_retired(retired: bool) -> void:
	if retired == _retired:
		return
	_retired = retired
	if retired:
		_eta = "已停用"
		tooltip_text = "%s\n已停用，只能移出" % display_name
	queue_redraw()


func is_retired() -> bool:
	return _retired


func update_dynamic(state: int, fraction: float) -> void:
	var clamped := clampf(fraction, 0.0, 1.0)
	if state == _state and is_equal_approx(clamped, _fraction):
		return
	_state = state
	_fraction = clamped
	queue_redraw()


func set_eta(text: String) -> void:
	if _retired or text == _eta:
		return
	_eta = text
	queue_redraw()


func eta_text() -> String:
	return _eta


func _can_move_up() -> bool:
	return TouchUI.is_touch() and not _retired and queue_position > 0


func _can_move_down() -> bool:
	return TouchUI.is_touch() and not _retired and queue_length > 1 and queue_position < queue_length - 1


func _remove_rect() -> Rect2:
	return Rect2(size.x - REMOVE_SIZE - 4.0, (ROW_HEIGHT - REMOVE_SIZE) * 0.5 - 2.0,
		REMOVE_SIZE, REMOVE_SIZE)


func _down_rect() -> Rect2:
	return Rect2(_remove_rect().position.x - REMOVE_SIZE - ACTION_GAP,
		(ROW_HEIGHT - REMOVE_SIZE) * 0.5 - 2.0, REMOVE_SIZE, REMOVE_SIZE)


func _up_rect() -> Rect2:
	var anchor_x := _down_rect().position.x if _can_move_down() else _remove_rect().position.x
	return Rect2(anchor_x - REMOVE_SIZE - ACTION_GAP,
		(ROW_HEIGHT - REMOVE_SIZE) * 0.5 - 2.0, REMOVE_SIZE, REMOVE_SIZE)


func _up_hit_rect() -> Rect2:
	return _up_rect().grow(4.0)


func _down_hit_rect() -> Rect2:
	return _down_rect().grow(4.0)


func _remove_hit_rect() -> Rect2:
	return _remove_rect().grow(4.0) if TouchUI.is_touch() else _remove_rect()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var position := (event as InputEventMouseMotion).position
		if _press_active and position.distance_to(_press_pos) > TAP_DRAG_CANCEL_PX:
			_press_cancelled = true
		if TouchUI.is_touch():
			return
		var remove_hover := _remove_hit_rect().has_point(position)
		var up_hover := _can_move_up() and _up_hit_rect().has_point(position)
		var down_hover := _can_move_down() and _down_hit_rect().has_point(position)
		if not _hover or remove_hover != _remove_hover or up_hover != _up_hover or down_hover != _down_hover:
			_hover = true
			_remove_hover = remove_hover
			_up_hover = up_hover
			_down_hover = down_hover
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			queue_redraw()
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return
		if button.pressed:
			_press_active = true
			_press_pos = button.position
			_press_cancelled = false
			return
		var should_fire := _press_active and not _press_cancelled \
			and button.position.distance_to(_press_pos) <= TAP_DRAG_CANCEL_PX
		_press_active = false
		_press_cancelled = false
		if TouchUI.is_touch() and (_hover or _remove_hover or _up_hover or _down_hover):
			_hover = false
			_remove_hover = false
			_up_hover = false
			_down_hover = false
			queue_redraw()
		if not should_fire:
			return
		if _can_move_up() and _up_hit_rect().has_point(button.position):
			move_requested.emit(technology_index, domain_index, queue_position - 1)
		elif _can_move_down() and _down_hit_rect().has_point(button.position):
			move_requested.emit(technology_index, domain_index, queue_position + 1)
		elif _remove_hit_rect().has_point(button.position):
			remove_requested.emit(technology_index)
		else:
			selected_requested.emit(technology_index)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and (_hover or _remove_hover or _up_hover or _down_hover):
		_hover = false
		_remove_hover = false
		_up_hover = false
		_down_hover = false
		queue_redraw()


func _get_drag_data(_at_position: Vector2) -> Variant:
	if TouchUI.is_touch() or technology_index < 0 or _retired:
		return null
	var preview := DragPreviewScene.instantiate() as Label
	preview.text = display_name
	preview.custom_minimum_size = Vector2(160.0, 24.0)
	set_drag_preview(preview)
	return {
		"type": "technology_queue_item",
		"technology": technology_index,
	}


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	return not _retired and data is Dictionary and String(data.get("type", "")) == "technology_queue_item"


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	move_requested.emit(int(data.get("technology", -1)), domain_index, queue_position)


func _draw() -> void:
	var w := size.x
	var head := queue_position == 0
	if _hover:
		draw_rect(Rect2(Vector2.ZERO, size), UITokens.DOSSIER_HOVER)
	if head:
		draw_rect(Rect2(0.0, 3.0, 2.0, ROW_HEIGHT - 8.0), _accent.lerp(UITokens.DOSSIER_INK, 0.2))
	_text(Vector2(6.0, 25.0), "%d" % (queue_position + 1), 17,
		UITokens.DOSSIER_INK_MUTED, "numeral")
	var action_count := 1 + (1 if _can_move_up() else 0) + (1 if _can_move_down() else 0)
	var right_reserve := action_count * REMOVE_SIZE + float(action_count) * ACTION_GAP + 4.0
	var name_right := w - right_reserve
	_text(Vector2(30.0, 25.0), _fit_text(display_name, 18, name_right - 30.0,
		"sans_strong" if head else "sans"), 18, UITokens.DOSSIER_INK,
		"sans_strong" if head else "sans")
	if not _eta.is_empty():
		_text(Vector2(30.0, 46.0), _fit_text(_eta, 15, name_right - 30.0), 15,
			UITokens.DOSSIER_OXBLOOD if head else UITokens.DOSSIER_INK_MUTED)
	var track := Rect2(22.0, ROW_HEIGHT - 8.0, maxf(8.0, w - right_reserve - 22.0), 3.0)
	_rounded_bar(track, UITokens.DOSSIER_TRACK, 1.5)
	if _fraction > 0.0:
		_rounded_bar(Rect2(track.position, Vector2(track.size.x * _fraction, track.size.y)),
			_accent.lerp(UITokens.DOSSIER_INK, 0.2), 1.5)
	if _can_move_up():
		var up := _up_rect()
		if _up_hover:
			draw_rect(up, UITokens.DOSSIER_SELECTED)
		_text(Vector2(up.position.x + 8.0, up.position.y + 20.0), "↑", 18,
			UITokens.DOSSIER_OXBLOOD if _up_hover else UITokens.DOSSIER_INK, "sans_strong")
	if _can_move_down():
		var down := _down_rect()
		if _down_hover:
			draw_rect(down, UITokens.DOSSIER_SELECTED)
		_text(Vector2(down.position.x + 8.0, down.position.y + 20.0), "↓", 18,
			UITokens.DOSSIER_OXBLOOD if _down_hover else UITokens.DOSSIER_INK, "sans_strong")
	var remove := _remove_rect()
	if _remove_hover:
		draw_rect(remove, UITokens.DOSSIER_SELECTED)
	_icon(&"action.close", remove.grow(-2.0),
		UITokens.DOSSIER_OXBLOOD if _remove_hover \
			else Color(UITokens.DOSSIER_INK_MUTED, 1.0 if _hover else 0.75))
	draw_line(Vector2(0.0, ROW_HEIGHT - 0.5), Vector2(w, ROW_HEIGHT - 0.5),
		UITokens.DOSSIER_RULE, 1.0)
