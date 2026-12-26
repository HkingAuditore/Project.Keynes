extends RefCounted

const MilitaryFrontRoutes = preload("res://scripts/ui/game_ui/military_front_routes.gd")

static func _on_military_state_building_requested(host, request: Dictionary) -> void:
	if host._player_controller == null:
		return
	if request.get("op", "") != "state.demolish":
		return
	var command_id: StringName = host.PlayerControllerScript.COMMAND_MILITARY_STATE_DEMOLISH
	var result: Dictionary = host._player_controller.request_command(command_id, {
		"cell": int(request.get("cell", -1)),
		"building": int(request.get("building", -1)),
	})
	var ok := bool(result.get("ok", false))
	var message := String(result.get("message", ""))
	# 被拒时立刻解锁动作键，不然要等到下一次日推进才恢复——玩家会以为按钮坏了。
	if not ok and host._right_panel != null \
			and host._right_panel.has_method("release_military_ledger_busy"):
		host._right_panel.release_military_ledger_busy()
	if host._right_panel != null and host._right_panel.has_method("set_military_ledger_feedback"):
		host._right_panel.set_military_ledger_feedback(message, ok)


static func _on_military_corps_roster_requested(host, _request: Dictionary) -> void:
	host.open_country_section("military")
	if host._country_panel != null:
		host._country_panel._military_workspace.select_chapter("corps")


static func _on_military_dossier_action_requested(host, action: StringName, payload: Dictionary) -> void:
	if host._player_controller == null:
		return
	if action == &"locate" or action == &"locate_cell":
		var cell := int(payload.get("cell", -1))
		if cell < 0:
			cell = int(payload.get("focus_cell", -1))
		if cell >= 0 and host._player_controller.has_method("focus_cell"):
			host._player_controller.call("focus_cell", cell)
		return
	var handle := int(payload.get("handle", 0))
	if handle <= 0:
		return
	var result: Dictionary = {}
	var corps := int(payload.get("corps_id", 0))
	if corps > 0 and action in [&"manage", &"deploy", &"switch"]:
		if action == &"switch":
			host.open_military_dossier("field", payload.other)
			return
		host.close_military_dossier()
		if action == &"deploy":
			host.open_country_section("military")
			host._country_panel._military_workspace.open_deployment(corps)
			return
		host.open_military_dossier("corps", corps)
		return
	if corps > 0 and action in [&"move", &"explore"]:
		result = host._player_controller.begin_corps_order(corps, String(action))
	elif corps > 0 and action in [&"area", &"stop", &"split", &"merge"]:
		host._player_controller.cancel_military_arm_order()
		var verb := "hold" if action == &"area" else String(action)
		var args := {"corps_id": corps}
		if payload.has("count"):
			args.count = payload.count
		result = host._player_controller.request_command(StringName("military.corps." + verb), args)
	else:
		result = _order_action(host, action, payload, handle)
		if result.is_empty():
			return
	_show_result(host, result)


static func _order_action(host, action: StringName, payload: Dictionary, handle: int) -> Dictionary:
	var result: Dictionary
	match action:
		&"explore":
			var default_radius := int(payload.get("radius", 2))
			result = host._player_controller.begin_military_arm_order(handle, String(action), default_radius)
		&"cancel_order":
			host._player_controller.cancel_military_arm_order()
			return {}
		&"confirm_order":
			result = host._player_controller.confirm_military_arm_order()
		&"radius":
			host._player_controller.set_military_arm_order_radius(int(payload.get("radius", 1)))
			return {}
		&"stop", &"station":
			host._player_controller.cancel_military_arm_order()
			var command := &"military.army.stop" if action == &"stop" else &"military.army.station"
			result = host._player_controller.request_command(command, {"army": handle})
		_:
			return {}
	return result


static func _show_result(host, result: Dictionary) -> void:
	var accepted := bool(result.get("ok", false))
	var msg := String(result.get("message", "")).strip_edges()
	if not accepted:
		host._right_panel.set_military_dossier_feedback(
			msg if not msg.is_empty() else "暂时无法执行，请重试。", false)
	elif result.has("mode"):
		host._right_panel.set_military_dossier_feedback(msg, true)
	else:
		host._right_panel.set_military_dossier_feedback("", true)


static func apply_military_command_settled(host, id: StringName, result: Dictionary) -> void:
	MilitaryFrontRoutes.command_settled(host, id, result)
	var panel = host._right_panel
	if panel != null:
		var ok := bool(result.get("ok", false))
		var message := String(result.get("message", ""))
		if id == &"military.state.build":
			if host._selected_cell != null and int(host._selected_cell.index) == int(result.get("cell_idx", -1)):
				panel.set_construction_feedback(message, ok)
		elif id == &"military.state.demolish":
			panel.release_military_ledger_busy()
			panel.set_military_ledger_feedback(message, ok)
			if host._selected_cell != null and int(host._selected_cell.index) == int(result.get("cell_idx", -1)):
				panel.set_construction_feedback(message, ok)
				if host.is_inside_tree():
					var frame: Signal = host.get_tree().process_frame
					var refresh: Callable = host._refresh_building_workspace.bind(true)
					if not frame.is_connected(refresh):
						frame.connect(refresh, CONNECT_ONE_SHOT)
		elif not ok and id == &"military.train":
			panel.set_military_army_feedback(message, false)
			panel.set_military_ledger_feedback(message, false)
		elif not ok and (String(id).begins_with("military.corps.") or id in [&"military.army.stop", &"military.army.station",
				&"military.army.explore"]):
			panel.set_military_dossier_feedback(message, false)
	if host._country_panel != null:
		host._country_panel._military_workspace.command_settled(id, result)
	if id == &"military.war.declare":
		preload("res://scripts/ui/game_ui/war_declaration_routes.gd").on_declare_settled(host, result)
	if id == &"military.war.declare" and not bool(result.get("ok", false)) and host._country_panel != null:
		host._country_panel._diplomacy_workspace.apply_command_settled(id, result)
	host._mark_country_panel_dirty(host.COUNTRY_DIRTY_MILITARY, "military_commit")
	# 宣战/议和在军事运行时里落地，外交页的战事与关系必须在同一天跟上。
	host._mark_country_panel_dirty(host.COUNTRY_DIRTY_DIPLOMACY, "military_commit")
	host._refresh_peace_window()
