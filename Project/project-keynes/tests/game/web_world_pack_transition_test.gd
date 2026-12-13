extends SceneTree

const FlowScript = preload("res://scripts/game/game_flow_service.gd")


class DelayedPack extends "res://scripts/game/web_world_pack.gd":
	var entered := false

	func begin() -> void:
		mounted = false

	func ensure(frames, still_current: Callable) -> bool:
		entered = true
		await frames.next_frame()
		return not frames.canceled and still_current.call()


class TestFlow extends "res://scripts/game/game_flow_service.gd":
	func _ready() -> void:
		_world_pack = DelayedPack.new()
		_world_pack.begin()


class Overlay extends WorldLoadingOverlay:
	var failed := false

	func _ready() -> void:
		pass

	func show_message(_message: String) -> void:
		pass

	func show_failure_detailed(_message: String, _detail: String = "") -> void:
		failed = true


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
	await process_frame
	flow._transition_id += 1
	frames.cancel()
	var canceled := pack.entered and not overlay.failed and flow.session().is_empty()
	flow._world_pack = FlowScript.WorldPack.new()
	flow._world_pack.mounted = false
	flow._transition_active = true
	await flow._finish_player_scene_transition(1, overlay, FlowScript.TransitionFrames.new(), null)
	var rejected := overlay.failed and not flow.player_scene_transition_active() and flow.session().is_empty()
	print("world pack canceled=", canceled, " missing bridge rejected=", rejected)
	flow.free()
	quit(0 if canceled and rejected else 1)
