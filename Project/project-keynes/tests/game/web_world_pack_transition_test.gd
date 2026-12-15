extends SceneTree

const FlowScript = preload("res://scripts/game/game_flow_service.gd")


class DelayedPack extends "res://scripts/game/web_world_pack.gd":
	signal waiting
	var entered := false

	func begin() -> void:
		mounted = false

	func ensure(frames, still_current: Callable) -> bool:
		entered = true
		waiting.emit()
		await frames.next_frame()
		return not frames.canceled and still_current.call()


class TestFlow extends "res://scripts/game/game_flow_service.gd":
	var menu_returns := 0

	func _ready() -> void:
		_world_pack = DelayedPack.new()
		_world_pack.begin()

	func _finish_menu_transition(_id: int) -> void:
		menu_returns += 1


class Overlay extends WorldLoadingOverlay:
	var failed := false

	func _ready() -> void:
		pass

	func show_message(_message: String) -> void:
		pass

	func show_failure_detailed(_message: String, _detail: String = "") -> void:
		failed = true


class PendingPlayer extends Node:
	static var instances := 0

	func _init() -> void:
		instances += 1

	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE:
			instances -= 1


func _initialize() -> void:
	call_deferred("_check")


func _check() -> void:
	var flow := TestFlow.new()
	root.add_child(flow)
	var overlay := Overlay.new()
	flow.add_child(overlay)
	var frames = flow._transition_frames
	var pack := flow._world_pack as DelayedPack
	flow._finish_player_scene_transition(0, overlay, frames, null)
	# Catalog preparation overlaps the fetch and may take several frames.
	# Cancel only once the transition has reached the actual pack wait.
	await pack.waiting
	flow._transition_id += 1
	frames.cancel()
	var canceled := pack.entered and not overlay.failed and flow.session().is_empty()
	flow._world_pack = FlowScript.WorldPack.new()
	flow._world_pack.mounted = false
	flow._transition_active = true
	await flow._finish_player_scene_transition(1, overlay, FlowScript.TransitionFrames.new(), null)
	var rejected := overlay.failed and not flow.player_scene_transition_active() and flow.session().is_empty()
	var released := _check_pending_player(flow)
	print("world pack canceled=", canceled, " missing bridge rejected=", rejected, " pending player released=", released)
	flow.free()
	var modal := await _check_failure_input()
	quit(0 if canceled and rejected and released and modal else 1)


func _check_pending_player(flow: TestFlow) -> bool:
	var template := PendingPlayer.new()
	var scene := PackedScene.new()
	var packed := scene.pack(template)
	template.free()
	if packed != OK:
		return false
	var frames := FlowScript.TransitionFrames.new()
	var previous := current_scene
	flow._install_web_player(scene, frames)
	var waiting := PendingPlayer.instances == 1 and current_scene == previous
	frames.cancel()
	return waiting and PendingPlayer.instances == 0 and current_scene == previous


func _press(key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = pressed
		root.push_input(event)


func _press_gamepad_accept() -> void:
	# The built-in ui_accept bindings can be keyboard-only on headless hosts.
	var binding := InputEventJoypadButton.new()
	binding.button_index = JOY_BUTTON_A
	var add_binding := not InputMap.action_has_event("ui_accept", binding)
	if add_binding:
		InputMap.action_add_event("ui_accept", binding)
	for pressed in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = JOY_BUTTON_A
		event.pressed = pressed
		root.push_input(event)
	if add_binding:
		InputMap.action_erase_event("ui_accept", binding)


func _check_failure_input() -> bool:
	var flow := TestFlow.new()
	root.add_child(flow)
	flow._world_pack = FlowScript.WorldPack.new()
	flow._world_pack.mounted = false
	var start := Button.new()
	root.add_child(start)
	var clicks := []
	start.pressed.connect(func():
		clicks.append(true)
		flow.begin_load_game("manual_1"))
	start.grab_focus()
	_press(KEY_ENTER)
	if not flow.player_scene_transition_active():
		push_error("Start did not begin a transition")
		return false
	var first := flow._transition_layer
	var panel := first.get_child(0) as WorldLoadingOverlay
	await panel.ready
	_press(KEY_ENTER)
	_press_gamepad_accept()
	var blocked := clicks.size() == 1
	await flow.player_start_failed
	var retry := panel.get_node("Center/Card/Content/FailureActions/Retry") as Button
	var focused := retry.has_focus()
	_press(KEY_ENTER)
	var second := flow._transition_layer
	if second == first:
		push_error("Enter did not retry the failed transition")
		return false
	# queue_free leaves the previous panel alive until the end of the frame.
	panel.retry_requested.emit()
	panel.return_requested.emit()
	if flow._transition_layer != second or not flow.peek_request().has("slot_id"):
		push_error("A stale failure panel replaced the active transition")
		return false
	await flow.player_start_failed
	var retried: bool = clicks.size() == 1 and not is_instance_valid(first) \
		and flow.peek_request().get("slot_id") == "manual_1"
	start.grab_focus()
	_press_gamepad_accept()
	var third := flow._transition_layer
	if third == second:
		push_error("Controller accept did not retry the failed transition")
		return false
	await flow.player_start_failed
	var controller := clicks.size() == 1 and not is_instance_valid(second)
	_press(KEY_ESCAPE)
	await process_frame
	await process_frame
	var returned := flow.menu_returns == 1 and not is_instance_valid(third) and flow.peek_request().is_empty()
	print("world pack Retry focused=", focused, " keyboard retry=", retried,
		" controller retry=", controller, " loading blocked=", blocked,
		" underlying presses=", clicks.size(), " escape=", returned)
	start.free()
	flow.free()
	return blocked and focused and retried and controller and returned
