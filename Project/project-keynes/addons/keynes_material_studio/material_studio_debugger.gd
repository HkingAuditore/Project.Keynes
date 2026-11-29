@tool
extends EditorDebuggerPlugin

var _active_sessions: Array[int] = []


func _has_capture(capture: String) -> bool:
	return capture == "keynes_material"


func _setup_session(session_id: int) -> void:
	var session := get_session(session_id)
	if session == null:
		return
	session.started.connect(func() -> void:
		if not _active_sessions.has(session_id):
			_active_sessions.append(session_id)
	)
	session.stopped.connect(func() -> void:
		_active_sessions.erase(session_id)
	)


func push_param_to_running_game(material_id: StringName, param_name: StringName, value: Variant) -> void:
	for session in get_sessions():
		if session != null and session.is_active():
			session.send_message("keynes_material:set_param", [String(material_id), String(param_name), value])
