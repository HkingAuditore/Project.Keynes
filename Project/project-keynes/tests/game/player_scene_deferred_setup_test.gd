extends SceneTree

const PLAYER = preload("res://scenes/player_game.tscn")
var _failed := false


class FailureProbe extends WorldLoadingOverlay:
	var failures := 0

	func show_failure_detailed(_summary: String, _detail: String) -> void:
		failures += 1
		_failed = true


class MissingSave extends SaveRepository:
	var slots: Array[String] = []

	func load_slot(slot_id: String) -> Dictionary:
		slots.append(slot_id)
		return {"ok": false, "code": "save_missing", "message": "Missing test slot"}


func _initialize() -> void:
	_run.call_deferred()


func _expect(condition: bool, detail: String) -> void:
	if not condition:
		push_error(detail)
		_failed = true


func _run() -> void:
	var flow := root.get_node("GameFlow")
	var saves := MissingSave.new()
	root.get_node("GameSave")._repository = saves
	var request := {"kind": "load_game", "slot_id": "manual_1"}
	for scenario in ["exit_before_layers", "exit_before_material", "close_before_layers", "close_before_material", "retry"]:
		flow._pending_request = request.duplicate(true)
		var player := PLAYER.instantiate() as PlayerGame
		var renderer := player.get_node("%WorldRoot/HexRenderer") as HexRenderer
		renderer.defer_scene_setup = true
		var loading := player.get_node("UI/UIRoot/ModalLayer/WorldLoadingOverlay")
		loading.set_script(FailureProbe)
		root.add_child(player)
		var clock := player.get_node("WorldClock")
		var host := player.get_node("RuntimeHost") as WorldRuntimeHost
		_expect(flow.peek_request().is_empty() and player._session_request == request,
			"Consume the load request before yielding")
		_expect(loading.visible and loading._restoring and not loading._failed
			and loading._title_label.text == "正在重开旧图",
			"Present the restore screen before creating render layers")
		_expect(not clock.is_processing() and not renderer.is_processing() and renderer._world_quad == null,
			"The loading frame must precede scene setup and clock processing")
		_expect(not host.is_processing(), "Runtime polling must wait for a prepared session")
		if not scenario.ends_with("before_layers"):
			await process_frame
			_expect(not host.is_processing() and host._sched_proc_frames == 0,
				"Do not sample the layer loading frame as a simulation frame")
			_expect(renderer._world_quad != null and renderer._shader_mat == null and not clock.is_processing(),
				"Build the scene layers separately from the world material")
		if scenario.begins_with("close"):
			var closed := await host.close_world()
			_expect(closed.ok and host.is_session_closing(), "Close the pending session while still in the tree")
			await process_frame
		elif scenario.begins_with("exit"):
			root.remove_child(player)
		await process_frame
		if scenario != "retry":
			_expect(renderer._shader_mat == null and not loading._failed and saves.slots.is_empty(),
				"Canceled setup must not bind the material or read a save: " + scenario)
			if scenario.ends_with("before_layers"):
				_expect(renderer._world_quad == null, "Canceled setup must not create layers: " + scenario)
		else:
			_expect(host._sched_proc_frames == 0, "Loading a missing save must not poll a world")
			_expect(renderer._world_quad != null and renderer.is_processing() and clock.is_processing(),
				"Finish setup and restore the original clock mode on a failed load")
			_expect(loading._failed and loading.failures == 1 and player._session_request == request,
				"A missing save must offer retry with the original request")
			loading.retry_requested.emit()
			await process_frame
			_expect(loading._failed and loading.failures == 2 and player._session_request == request
				and saves.slots == ["manual_1", "manual_1"],
				"Retry must resolve the same missing save")
			await process_frame
		player.free()
	print("player scene deferred setup: ", "FAILED" if _failed else "PASS")
	quit(1 if _failed else 0)
