extends RefCounted

## 地图「宏观建造镜头」路由协作者（由 GameUIManager 持有 UI 状态，零模拟状态所有权）。
##
## 职责：
## - 打开/关闭底部 MacroConstructionBar 浮条（移动端自动使用 MapWorkModePill 折叠提示）；
## - 调用 EconomyFacade.construction_map_quotes 获取单建筑全领土批量评估，高亮所有可建格；
## - 拦截地图左键点击：在可建格上直接通过现有建造命令通道提交，不关闭镜头；
## - 退出或切回目录时恢复地图高亮与面板。

const MacroConstructionBarScript := preload("res://scripts/ui/components/building/macro_construction_bar.gd")
const MacroConstructionHoverCardScript := preload("res://scripts/ui/components/building/macro_construction_hover_card.gd")
const MacroConstructionOverlayScript := preload("res://scripts/rendering/macro_construction_overlay_layer.gd")
const ViewportProfile := preload("res://scripts/ui/viewport_profile.gd")
const MapWorkModePillScene := preload("res://scenes/ui/mobile/map_work_mode_pill.tscn")
const ConstructionOverview := preload("res://scripts/ui/cell_inspector/overview.gd")
const EconomyFacadeDisplayScript := preload("res://scripts/economy/economy_facade_display.gd")
const UIAudioFeedback := preload("res://scripts/ui/ui_audio_feedback.gd")
const QUOTE_RETRY_INTERVAL_SEC := 0.06
const QUOTE_RETRY_MAX := 80


static func open_macro_construction(host, building_id: String, count: int = 1,
		district_filter: int = -1, building_name: String = "") -> void:
	if host._player_controller == null or building_id.is_empty():
		return
	var bar := _ensure_bar(host)
	if bar == null:
		return
	if host._country_panel != null and host._country_panel.is_panel_open():
		host.close_country_panel()
	if host._colonization_panel != null and host._colonization_panel.visible:
		host._colonization_panel.close_panel()
	if host._right_panel != null and host._right_panel.visible:
		host._right_panel.close_detail(false)
	host._suppress_ui_for_dispatch()

	var state := _state(host)
	state["active"] = true
	state["building_id"] = building_id
	state["building_name"] = building_name
	state["count"] = maxi(1, count)
	state["district_filter"] = district_filter
	state["eligible_by_cell"] = {}
	state["reason_by_cell"] = {}
	state["entry_by_cell"] = {}
	state["hover_cell"] = -1
	state["has_loaded"] = false
	state["retry_count"] = 0
	state["retry_queued"] = false
	state["query_token"] = int(state.get("query_token", 0)) + 1

	_ensure_hover_card(host)
	bar.call("open_for_building", building_id, building_name, int(state["count"]), district_filter)
	_layout_bar(host, bar)
	_sync_mobile_pill(host)
	refresh_macro_construction(host, true)


static func close_macro_construction(host, reopen_catalog: bool = false) -> void:
	var state := _state(host)
	if not bool(state.get("active", false)):
		return
	state["active"] = false
	state["eligible_by_cell"] = {}
	state["reason_by_cell"] = {}
	state["entry_by_cell"] = {}
	state["hover_cell"] = -1
	state["has_loaded"] = false
	state["retry_count"] = 0
	state["retry_queued"] = false
	state["query_token"] = int(state.get("query_token", 0)) + 1
	var bar := state.get("bar") as Control
	if is_instance_valid(bar):
		bar.call("close_bar")
	var hover_card := state.get("hover_card") as Control
	if is_instance_valid(hover_card):
		hover_card.call("hide_card")
	var overlay := state.get("overlay") as Node2D
	if is_instance_valid(overlay):
		overlay.call("clear_overlay")
	_set_cursor_shape(DisplayServer.CURSOR_ARROW)
	var pill := state.get("mobile_pill") as Control
	if is_instance_valid(pill):
		pill.call("dismiss", &"macro_construction")
	if host._player_controller != null and host._player_controller.has_method("clear_cell_highlights"):
		host._player_controller.clear_cell_highlights()
	host._on_dispatch_closed()
	if reopen_catalog and host._right_panel != null and host._right_panel.has_method("open_construction_for_building"):
		host._right_panel.open_construction_for_building("", "")
		if host._right_panel._construction_workspace != null \
				and host._right_panel._construction_workspace.has_method("set_macro_pick_mode"):
			host._right_panel._construction_workspace.set_macro_pick_mode(true)


static func is_macro_construction_open(host) -> bool:
	var state := _state(host)
	return bool(state.get("active", false))


static func handle_macro_construction_hover(host, cell_idx: int) -> void:
	if not is_macro_construction_open(host):
		return
	var state := _state(host)
	state["hover_cell"] = cell_idx
	var overlay := state.get("overlay") as Node2D
	if is_instance_valid(overlay):
		overlay.call("set_hover_cell", cell_idx)
	var hover_card := _ensure_hover_card(host)
	var entry_by_cell: Dictionary = state.get("entry_by_cell", {})
	if cell_idx < 0 or not entry_by_cell.has(cell_idx):
		if is_instance_valid(hover_card):
			hover_card.call("hide_card")
		_set_cursor_shape(DisplayServer.CURSOR_ARROW)
		return
	var entry: Dictionary = entry_by_cell[cell_idx]
	var eligible := bool(entry.get("eligible", false))
	_set_cursor_shape(DisplayServer.CURSOR_POINTING_HAND if eligible else DisplayServer.CURSOR_ARROW)
	if is_instance_valid(hover_card):
		var reason_code := String(entry.get("reason_code", ""))
		var reason_text := String(ConstructionOverview.CONSTRUCTION_REASON_TEXT.get(
			reason_code, "该地块当前不可建造此建筑"))
		hover_card.call("show_for_entry", entry, int(state.get("count", 1)), reason_text)


static func handle_macro_construction_map_cell(host, cell_idx: int) -> bool:
	if not is_macro_construction_open(host):
		return false
	if cell_idx < 0:
		return true
	var state := _state(host)
	var bar := state.get("bar") as Control
	if not bool(state.get("has_loaded", false)):
		if is_instance_valid(bar):
			bar.call("set_status", "正在获取建造点位…", true)
		refresh_macro_construction(host, true)
		return true
	var eligible_by_cell: Dictionary = state.get("eligible_by_cell", {})
	if not bool(eligible_by_cell.get(cell_idx, false)):
		var reason_by_cell: Dictionary = state.get("reason_by_cell", {})
		var code := String(reason_by_cell.get(cell_idx, "construction_cell_not_owned"))
		var text := String(ConstructionOverview.CONSTRUCTION_REASON_TEXT.get(code, "该地块当前不可建造此建筑"))
		if is_instance_valid(bar):
			bar.call("set_status", "%s：%s" % [_cell_display_name(host, cell_idx), text], false)
		UIAudioFeedback.play_tile(host, &"close", 0.78, 1.0)
		return true
	_submit_build_for_cell(host, cell_idx)
	return true


static func refresh_macro_construction(host, force: bool = false, from_retry: bool = false) -> void:
	if not is_macro_construction_open(host):
		return
	var state := _state(host)
	if not from_retry:
		state["retry_count"] = 0
	var bar := state.get("bar") as Control
	if not is_instance_valid(bar):
		return
	var economy = _economy_facade(host)
	if economy == null or not economy.has_method("construction_map_quotes"):
		return
	var player_handle := _player_country_handle(host)
	if player_handle <= 0:
		return
	var building_id := String(state.get("building_id", ""))
	var count := int(state.get("count", 1))
	var quotes: Dictionary = economy.construction_map_quotes(player_handle, StringName(building_id), count)
	if not bool(quotes.get("ok", false)):
		var reason := String(quotes.get("reason", quotes.get("code", "")))
		var transient := bool(quotes.get("read_view_pending", false)) \
			or bool(quotes.get("busy", false)) \
			or reason == "read_view_pending" \
			or reason == "economy_busy_retry"
		if transient:
			if force and not bool(state.get("has_loaded", false)):
				bar.call("set_status", "加载建造点位…", true)
			_schedule_quote_retry(host)
		elif force:
			bar.call("set_status", "建造评估暂不可用", false)
		return

	state["retry_count"] = 0
	var first_load := not bool(state.get("has_loaded", false))
	state["has_loaded"] = true

	var cells: PackedInt32Array = quotes.get("cells", PackedInt32Array())
	var district_ids: PackedInt32Array = quotes.get("district_ids", PackedInt32Array())
	var eligible: PackedByteArray = quotes.get("eligible", PackedByteArray())
	var status: PackedByteArray = quotes.get("status", PackedByteArray())
	var reasons: PackedStringArray = quotes.get("reason_codes", PackedStringArray())
	var cash_req: PackedInt64Array = quotes.get("cash_required", PackedInt64Array())
	var existing: PackedInt64Array = quotes.get("existing_counts", PackedInt64Array())
	var free_labor: PackedInt64Array = quotes.get("free_labor", PackedInt64Array())
	var reserves: PackedInt64Array = quotes.get("resource_reserves", PackedInt64Array())
	var scores: PackedInt32Array = quotes.get("score_q16", PackedInt32Array())

	var district_names := _district_name_lookup(host)
	var settlement_names := _settlement_name_lookup(economy)
	var eligible_cells := PackedInt32Array()
	var eligible_by_cell := {}
	var status_by_cell := {}
	var reason_by_cell := {}
	var entry_by_cell := {}
	var entries: Array[Dictionary] = []
	var first_block_reason := ""

	for i in range(cells.size()):
		var c := int(cells[i])
		var ok := i < eligible.size() and eligible[i] != 0
		var did := int(district_ids[i]) if i < district_ids.size() else -1
		var st := int(status[i]) if i < status.size() else 0
		var rcode := String(reasons[i]) if i < reasons.size() else ""
		eligible_by_cell[c] = ok
		status_by_cell[c] = st
		reason_by_cell[c] = rcode
		if ok:
			eligible_cells.append(c)
		elif first_block_reason.is_empty() and not rcode.is_empty():
			first_block_reason = rcode
		var entry := {
			"cell": c,
			"cell_name": _format_cell_name(c, settlement_names),
			"district_id": did,
			"district_name": String(district_names.get(did, "")) if did > 0 else "",
			"eligible": ok,
			"status": st,
			"reason_code": rcode,
			"cash_required": int(cash_req[i]) if i < cash_req.size() else 0,
			"existing_count": int(existing[i]) if i < existing.size() else 0,
			"free_labor": int(free_labor[i]) if i < free_labor.size() else 0,
			"resource_reserve": int(reserves[i]) if i < reserves.size() else 0,
			"score_q16": int(scores[i]) if i < scores.size() else 0,
		}
		entry_by_cell[c] = entry
		entries.append(entry)

	state["eligible_by_cell"] = eligible_by_cell
	state["reason_by_cell"] = reason_by_cell
	state["entry_by_cell"] = entry_by_cell
	var resolved_name := String(quotes.get("building_name", state.get("building_name", building_id)))
	state["building_name"] = resolved_name
	bar.call("apply_quotes", {
		"building_id": building_id,
		"building_name": resolved_name,
		"available_cash": int(quotes.get("available_cash", 0)),
		"entries": entries,
		"clear_pending": true,
	})
	if eligible_cells.is_empty():
		var why := String(ConstructionOverview.CONSTRUCTION_REASON_TEXT.get(
			first_block_reason, "当前无可建造地块"))
		state["showing_empty_reason"] = true
		bar.call("set_status", "当前无可建地块：%s" % why, false, false)
	elif first_load or bool(state.get("showing_empty_reason", false)):
		state["showing_empty_reason"] = false
		bar.call("clear_status")
	_layout_bar(host, bar)
	_sync_map_overlay(host, cells, eligible_by_cell, status_by_cell, eligible_cells)
	var hover_cell := int(state.get("hover_cell", -1))
	if hover_cell >= 0:
		handle_macro_construction_hover(host, hover_cell)


static func _sync_map_overlay(host, cells: PackedInt32Array, eligible_by_cell: Dictionary,
		status_by_cell: Dictionary, eligible_cells: PackedInt32Array) -> void:
	var overlay := _ensure_overlay_layer(host)
	var controller = host._player_controller
	if is_instance_valid(overlay) and controller != null:
		var runtime_host = controller.get("_runtime_host")
		if runtime_host != null and runtime_host.has_method("cell_display_centers"):
			var camera = controller.get("_camera")
			var ref_x: float = camera.position.x if camera != null else 0.0
			var centers: PackedVector2Array = runtime_host.cell_display_centers(cells, ref_x)
			var hex_size: float = float(runtime_host.hex_size)
			var wrap_x: float = float(runtime_host.map_wrap_period_x()) if runtime_host.has_method("map_wrap_period_x") else 0.0
			overlay.call("set_quotes_visual", cells, centers, eligible_by_cell, status_by_cell, hex_size, wrap_x)
			if controller.has_method("clear_cell_highlights"):
				controller.clear_cell_highlights()
			return
	if controller != null and controller.has_method("highlight_cells"):
		controller.highlight_cells(eligible_cells, false)


static func _ensure_overlay_layer(host) -> Node2D:
	var state := _state(host)
	var existing := state.get("overlay") as Node2D
	if is_instance_valid(existing):
		return existing
	if host._player_controller == null:
		return null
	var highlight_set := host._player_controller.get("_cell_highlight_set") as Node
	if highlight_set == null or highlight_set.get_parent() == null:
		return null
	var layer: Node2D = MacroConstructionOverlayScript.new()
	layer.name = "MacroConstructionOverlayLayer"
	highlight_set.get_parent().add_child(layer)
	state["overlay"] = layer
	return layer


static func _ensure_hover_card(host) -> Control:
	var state := _state(host)
	var existing := state.get("hover_card") as Control
	if is_instance_valid(existing):
		return existing
	var hud := host.get_node_or_null("UIRoot/HUDLayer") as Control
	if hud == null:
		hud = host.get_node_or_null("UIRoot/ModalLayer") as Control
	if hud == null:
		return null
	var card: Control = MacroConstructionHoverCardScript.new()
	card.name = "MacroConstructionHoverCard"
	hud.add_child(card)
	state["hover_card"] = card
	return card


static func _set_cursor_shape(shape: DisplayServer.CursorShape) -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.cursor_set_shape(shape)


static func _schedule_quote_retry(host) -> void:
	if host == null or not host.is_inside_tree():
		return
	var state := _state(host)
	if not bool(state.get("active", false)) or bool(state.get("retry_queued", false)):
		return
	var retry_count := int(state.get("retry_count", 0))
	if retry_count >= QUOTE_RETRY_MAX:
		var bar := state.get("bar") as Control
		if is_instance_valid(bar) and not bool(state.get("has_loaded", false)):
			bar.call("set_status", "建造点位读取超时，请重试", false)
		return
	state["retry_queued"] = true
	state["retry_count"] = retry_count + 1
	var token := int(state.get("query_token", 0))
	host.get_tree().create_timer(QUOTE_RETRY_INTERVAL_SEC).timeout.connect(
		_on_quote_retry_timeout.bind(weakref(host), token), CONNECT_ONE_SHOT)


static func _on_quote_retry_timeout(target: WeakRef, token: int) -> void:
	var host = target.get_ref()
	if host == null:
		return
	var state := _state(host)
	state["retry_queued"] = false
	if not bool(state.get("active", false)) or int(state.get("query_token", 0)) != token:
		return
	if host.is_inside_tree():
		refresh_macro_construction(host, false, true)


static func _submit_build_for_cell(host, cell_idx: int) -> void:
	var state := _state(host)
	var bar := state.get("bar") as Control
	var building_id := String(state.get("building_id", ""))
	var building_name := String(state.get("building_name", building_id))
	var count := int(state.get("count", 1))
	if building_id.is_empty() or host._player_controller == null:
		return
	var result: Dictionary = host._player_controller.request_command(
		PlayerController.COMMAND_CONSTRUCTION_BUILD,
		{
			"cell_idx": cell_idx,
			"building_id": StringName(building_id),
			"count": count,
			"ownership_policy": &"treasury_sponsored_private",
		})
	var ok := bool(result.get("ok", false))
	var msg := String(result.get("message", result.get("reason", "已加入建造队列（次日生效）" if ok else "建造请求被拒绝")))
	if is_instance_valid(bar):
		if ok:
			bar.call("mark_cell_pending", cell_idx)
		bar.call("set_status", "%s · %s" % [_cell_display_name(host, cell_idx), msg], ok, ok)
	if ok:
		UIAudioFeedback.play_tile(host, &"confirm", 0.92, 1.0)
		var overlay := state.get("overlay") as Node2D
		if is_instance_valid(overlay):
			overlay.call("play_build_pulse", cell_idx, "+%d %s" % [count, building_name])
		refresh_macro_construction(host, false)
	else:
		UIAudioFeedback.play_tile(host, &"close", 0.78, 1.0)


static func _ensure_bar(host) -> Control:
	var state := _state(host)
	var existing := state.get("bar") as Control
	if is_instance_valid(existing):
		return existing
	var modal_layer := host.get_node_or_null("UIRoot/ModalLayer") as Control
	if modal_layer == null:
		return null
	var bar: Control = MacroConstructionBarScript.new()
	bar.name = "MacroConstructionBar"
	modal_layer.add_child(bar)
	bar.count_changed.connect(func(new_count: int) -> void:
		state["count"] = new_count
		state["query_token"] = int(state.get("query_token", 0)) + 1
		state["retry_queued"] = false
		refresh_macro_construction(host, true))
	bar.build_cell_requested.connect(func(cell_idx: int) -> void:
		_submit_build_for_cell(host, cell_idx))
	bar.locate_cell_requested.connect(func(cell_idx: int) -> void:
		if host._player_controller != null:
			if host._player_controller.has_method("focus_map_cell"):
				host._player_controller.focus_map_cell(cell_idx)
			elif host._player_controller.has_method("focus_cell"):
				host._player_controller.focus_cell(cell_idx))
	bar.return_to_catalog_requested.connect(func() -> void:
		close_macro_construction(host, true))
	bar.close_requested.connect(func() -> void:
		close_macro_construction(host, false))
	if bar.has_signal("layout_changed"):
		bar.layout_changed.connect(func() -> void:
			if is_instance_valid(bar) and bar.visible:
				_layout_bar(host, bar))
	modal_layer.resized.connect(func() -> void:
		if is_instance_valid(bar) and bar.visible:
			_layout_bar(host, bar))
	state["bar"] = bar
	return bar


static func _layout_bar(host, bar: Control) -> void:
	var modal_layer := host.get_node_or_null("UIRoot/ModalLayer") as Control
	if modal_layer == null or bar == null:
		return
	var area: Vector2 = modal_layer.size
	var expanded := bool(bar.call("is_list_expanded")) if bar.has_method("is_list_expanded") else false
	var width := clampf(area.x - 48.0, 440.0, 720.0 if expanded else 560.0)
	var min_h := bar.get_combined_minimum_size().y
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_left = (area.x - width) * 0.5
	bar.offset_right = -(area.x - width) * 0.5
	bar.offset_bottom = -16.0
	bar.offset_top = -min_h - 16.0


static func _sync_mobile_pill(host) -> void:
	var state := _state(host)
	var bar := state.get("bar") as Control
	if not is_instance_valid(bar) or not ViewportProfile.is_mobile_hierarchical(bar):
		return
	var pill := state.get("mobile_pill") as Control
	if not is_instance_valid(pill):
		var modal_layer := host.get_node_or_null("UIRoot/ModalLayer") as Control
		if modal_layer == null:
			return
		pill = MapWorkModePillScene.instantiate() as Control
		pill.name = "MacroConstructionPill"
		modal_layer.add_child(pill)
		state["mobile_pill"] = pill
	pill.call("present", {
		"id": &"macro_construction",
		"icon_key": &"economy.building",
		"prompt": "点选高亮格建造：%s" % String(state.get("building_name", "")),
		"return_label": "退出批建",
		"show_cancel": false,
		"on_return": func() -> void: close_macro_construction(host, false),
	})


static func _player_country_handle(host) -> int:
	if host._player_controller != null:
		if host._player_controller.has_method("get_player_country_handle"):
			return int(host._player_controller.get_player_country_handle())
		if host._player_controller.has_method("player_country_handle"):
			return int(host._player_controller.player_country_handle())
	return 0


static func _district_name_lookup(host) -> Dictionary:
	var out := {}
	var country = _country_facade(host)
	if country == null or not country.has_method("country_admin_districts"):
		return out
	var snap: Dictionary = country.country_admin_districts(_player_country_handle(host))
	for raw in snap.get("districts", []):
		if raw is Dictionary:
			out[int(raw.get("district_id", -1))] = String(raw.get("name", ""))
	return out


## GameUIManager 没有 _generator。世界绑定时门面已经落在运行时字段上，
## 未绑定时再向玩家会话要同一对门面。
static func _economy_facade(host):
	if host == null:
		return null
	var bound = host.get("_economy_runtime_facade")
	if bound != null:
		return bound
	var controller = host.get("_player_controller")
	if controller != null and controller.has_method("get_economy_facade"):
		return controller.get_economy_facade()
	return null


static func _country_facade(host):
	if host == null:
		return null
	var bound = host.get("_country_runtime_facade")
	if bound != null:
		return bound
	var controller = host.get("_player_controller")
	if controller != null and controller.has_method("get_country_facade"):
		return controller.get_country_facade()
	return null


static func _settlement_name_lookup(economy) -> Dictionary:
	if economy == null or not economy.has_method("named_settlement_snapshot"):
		return {}
	return EconomyFacadeDisplayScript.settlement_page_lookup(economy.named_settlement_snapshot())


static func _format_cell_name(cell_idx: int, settlement_names: Dictionary) -> String:
	var sname := String(settlement_names.get(cell_idx, "")).strip_edges()
	if not sname.is_empty():
		return sname
	return "地块 #%d" % cell_idx


static func _cell_display_name(host, cell_idx: int) -> String:
	return _format_cell_name(cell_idx, _settlement_name_lookup(_economy_facade(host)))


static func _state(host) -> Dictionary:
	if not host.has_meta(&"_macro_construction_state"):
		host.set_meta(&"_macro_construction_state", {})
	return host.get_meta(&"_macro_construction_state") as Dictionary
