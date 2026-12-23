extends RefCounted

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
		if action == &"deploy":
			_deploy_corps_inline(host, corps, payload.get("anchor"))
			return
		host.close_military_dossier()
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


## 在右侧档案原地直接派遣军团到战线（单战线一步直达，多战线原地弹菜单），不再跨面板跳转。
static func _deploy_corps_inline(host, corps_id: int, anchor: Variant) -> void:
	var pc = host._player_controller
	if pc == null or not pc.has_method("_military_facade"):
		return
	var facade = pc._military_facade()
	if facade == null or not facade.has_method("country_snapshot"):
		return
	var snap: Dictionary = facade.country_snapshot(pc._player_country_handle)
	var active_fronts: Array[Dictionary] = []
	for line in snap.get("fronts", []):
		if int(line.get("front_id", 0)) > 0 and bool(line.get("active", false)):
			active_fronts.append(line)
	if active_fronts.is_empty():
		_show_result(host, {"ok": false, "message": "无活跃战线"})
		return
	if active_fronts.size() == 1:
		var res: Dictionary = pc.request_command(&"military.corps.assign_front",
			{"front_id": int(active_fronts[0].front_id), "corps_id": corps_id})
		_show_result(host, res)
		return
	var menu := PopupMenu.new()
	var host_ctrl: Control = anchor as Control if anchor is Control else host._right_panel as Control
	if host_ctrl == null:
		return
	host_ctrl.add_child(menu)
	menu.popup_hide.connect(menu.queue_free)
	for line in active_fronts:
		var fid := int(line.front_id)
		menu.add_item("战线 #%d" % fid)
		menu.set_item_metadata(menu.item_count - 1, fid)
	menu.index_pressed.connect(func(index: int) -> void:
		var fid := int(menu.get_item_metadata(index))
		var res: Dictionary = pc.request_command(&"military.corps.assign_front",
			{"front_id": fid, "corps_id": corps_id})
		_show_result(host, res))
	var placement := host_ctrl.get_global_transform_with_canvas() if menu.is_embedded() else host_ctrl.get_screen_transform()
	var pos := placement * Vector2(0, host_ctrl.size.y)
	menu.popup(Rect2i(Vector2i(pos), Vector2i.ZERO))


static func apply_military_command_settled(host, id: StringName, result: Dictionary) -> void:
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
		elif not ok and id == &"military.train":
			panel.set_military_army_feedback(message, false)
			panel.set_military_ledger_feedback(message, false)
		elif not ok and (String(id).begins_with("military.corps.") or id in [&"military.army.stop", &"military.army.station",
				&"military.army.explore"]):
			panel.set_military_dossier_feedback(message, false)
	if id == &"military.war.declare" and not bool(result.get("ok", false)) and host._country_panel != null:
		host._country_panel._diplomacy_workspace.apply_command_settled(id, result)
	host._mark_country_panel_dirty(host.COUNTRY_DIRTY_MILITARY, "military_commit")
	# 宣战/议和在军事运行时里落地，外交页的战事与关系必须在同一天跟上。
	host._mark_country_panel_dirty(host.COUNTRY_DIRTY_DIPLOMACY, "military_commit")
	host._refresh_peace_window()
