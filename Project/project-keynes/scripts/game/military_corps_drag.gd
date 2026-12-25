extends RefCounted

## Dragging one of the player's corps flags onto a front. Mouse drags at once;
## a finger has to rest on the flag first, so a swipe still pans the map.
const Routes := preload("res://scripts/ui/game_ui/military_front_routes.gd")
const HOLD_MSEC := 350
const SLOP := 10.0

var _press: InputEventMouseButton
var _pressed_at := 0
var _corps := 0
var _dragging := false


func active() -> bool:
	return _dragging


## True when the event belongs to the flag and must not reach the camera.
func handle(owner, event: InputEvent) -> bool:
	if _press != null:
		if (event is InputEventScreenTouch and event.pressed and event.index > 0) \
				or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT) \
				or event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"player_cancel"):
			var was_dragging := _dragging
			_end(owner)
			return was_dragging
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			return _begin(owner, event)
		return _release(owner, event)
	if event is InputEventMouseMotion and _press != null:
		return _move(owner, event)
	return false


func _begin(owner, event: InputEventMouseButton) -> bool:
	_end(owner)
	if owner._ui_manager == null or owner._camera == null:
		return false
	var pick := _pick(owner, event.position)
	if pick.get("kind", "") != "corps" or int(pick.get("id", 0)) <= 0:
		return false
	_press = event.duplicate()
	_pressed_at = Time.get_ticks_msec()
	_corps = int(pick.id)
	return true


func _move(owner, event: InputEventMouseMotion) -> bool:
	if not _dragging:
		if event.position.distance_to(_press.position) < SLOP:
			return true
		var finger := _press.device == InputEvent.DEVICE_ID_EMULATION
		if finger and Time.get_ticks_msec() - _pressed_at < HOLD_MSEC:
			# A swipe: give the camera the press it never saw and step aside.
			owner._camera.handle_player_input(_press)
			_press = null
			return false
		_dragging = true
	if not Routes.drag_preview(owner._ui_manager, _corps, _sector(owner, event.position),
			_press.position, event.position):
		_end(owner)
	return true


func _release(owner, event: InputEventMouseButton) -> bool:
	if _press == null:
		return false
	if _dragging:
		Routes.drag_drop(owner._ui_manager, _corps, _sector(owner, event.position))
	else:
		owner._on_tile_tapped(owner._camera.safe_screen_to_world(event.position))
	_press = null
	_dragging = false
	return true


func _end(owner) -> void:
	if _dragging and owner._ui_manager != null:
		Routes.drag_cancel(owner._ui_manager)
	_press = null
	_dragging = false


func _pick(owner, screen: Vector2) -> Dictionary:
	var layers = owner._military_layers()
	if layers == null or not layers.has_method("pick_at_world"):
		return {}
	return layers.pick_at_world(owner._camera.safe_screen_to_world(screen))


func _sector(owner, screen: Vector2) -> Dictionary:
	var pick := _pick(owner, screen)
	if not pick.get("kind", "") in ["front", "supply_front"]:
		return {}
	var sector: Dictionary = owner.military_front_sector(int(pick.get("edge", -1)))
	sector["focus_edge"] = int(pick.get("edge", -1))
	return sector
