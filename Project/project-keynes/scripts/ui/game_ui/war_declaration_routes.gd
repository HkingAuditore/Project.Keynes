extends RefCounted

## 宣战横幅路由（被宣战演出 + 主动宣战 Plan A 确认落印台）。
## 所有数据来自已发布视图模型（CountryViewModel / DiplomacyViewModel），命令只经 PlayerController 提交。

const WarDeclarationBannerScript = preload("res://scripts/ui/components/war_declaration_banner.gd")
const DiplomacyViewModelScript = preload("res://scripts/ui/diplomacy_view_model.gd")
const DiplomacyTradePickRoutes = preload("res://scripts/ui/game_ui/diplomacy_trade_pick_routes.gd")
const PlayerControllerScript = preload("res://scripts/game/player_controller.gd")

## Tracks attacker declarations awaiting their executor effective_day so we only
## auto-pause AFTER the war, fronts and deployment quotes are published.
static var _pending_auto_pause := {}


static func bind_diplomacy_workspace(host) -> void:
	if host._country_panel == null:
		return
	var diplo = host._country_panel.get("_diplomacy_workspace")
	if diplo == null or not diplo.has_signal("war_declare_ceremony_requested"):
		return
	if not diplo.war_details_requested.has_connections():
		diplo.war_details_requested.connect(func(war_id: int) -> void: open_war(host, war_id))
		diplo.envoy_requested.connect(func() -> void: open_envoy(host))
	if diplo.has_signal("trade_map_pick_requested") and not diplo.trade_map_pick_requested.has_connections():
		diplo.trade_map_pick_requested.connect(func(payload: Dictionary) -> void: DiplomacyTradePickRoutes.begin(host, payload))
	if diplo.has_signal("trade_session_pause_changed") and not diplo.trade_session_pause_changed.has_connections():
		diplo.trade_session_pause_changed.connect(func(active: bool) -> void:
			if host.has_signal("modal_pause_changed"):
				host.modal_pause_changed.emit(&"diplomacy_trade", active))
	if diplo.has_method("mount_trade_table_in"):
		var modal_layer := host.get_node_or_null("UIRoot/ModalLayer") as Control
		if modal_layer != null:
			diplo.mount_trade_table_in(modal_layer, host._pause_menu)
	var cb := Callable(host, "open_war_declaration_ceremony")
	if not diplo.is_connected("war_declare_ceremony_requested", cb):
		diplo.connect("war_declare_ceremony_requested", cb)


## 来使等候：展开事件系统里的同一个事件，不另做弹窗。
static func open_envoy(host) -> void:
	var controller = host._player_controller
	if controller == null or not controller.has_method("narrative_flow"):
		return
	var offer: Dictionary = controller.narrative_service().active_offer()
	if String((offer.get("meta", {}) as Dictionary).get("kind", "")) == "diplomacy":
		controller.narrative_flow().open_from_marker(offer)
	elif host._country_panel != null:
		host._country_panel._diplomacy_workspace.flash("使者还在候见，先处理完眼前的事件。", false)


## 战争详情只在军事章维护一份。军事尚未开放时退回外交档案。
static func open_war(host, war_id: int = 0) -> void:
	var player = host._player_controller
	if player is PlayerController and not player.panel_access.lock_reason("military").is_empty():
		host.open_country_section("diplomacy")
		return
	if host._country_view_model != null:
		host._country_view_model.invalidate_cache(host.COUNTRY_DIRTY_MILITARY)
	host.open_country_section("military")
	if host._country_panel != null and host._country_panel._military_workspace != null:
		host._country_panel._military_workspace.open_peace_for(war_id)


static func build_attacker_payload(vm, sheet: Dictionary, handle: int) -> Dictionary:
	var player_name := String(vm.country_name(vm._player_slot)).strip_edges()
	return {
		"target_handle": handle,
		"target_slot": int(sheet.get("slot", -1)),
		"day": vm.day(),
		"attacker_name": player_name if not player_name.is_empty() else "本国",
		"attacker_color": UITokens.DOSSIER_BRASS,
		"defender_name": String(sheet.get("name", "敌国")),
		"defender_color": UITokens.DOSSIER_OXBLOOD,
		"border_note": String(sheet.get("note", "")),
		"allies": PackedStringArray((sheet.get("diplomacy", {}) as Dictionary).get("ally_names", PackedStringArray())),
		"compare": sheet.get("compare", []),
		"locate_cell": int(sheet.get("locate_cell", -1)),
	}


static func _banner_node(host) -> Control:
	return host.get_node_or_null("UIRoot/ModalLayer/WarDeclarationBanner") as Control


static func ensure_banner(host) -> Control:
	var existing := _banner_node(host)
	if existing != null and is_instance_valid(existing):
		return existing
	var modal_layer := host.get_node_or_null("UIRoot/ModalLayer") as Control
	if modal_layer == null:
		return null
	if WarDeclarationBannerScript == null:
		push_error("[war_declaration] WarDeclarationBannerScript failed to load")
		return null
	var banner := WarDeclarationBannerScript.new() as Control
	if banner == null:
		push_error("[war_declaration] Failed to instantiate WarDeclarationBanner")
		return null
	banner.name = "WarDeclarationBanner"
	modal_layer.add_child(banner)
	banner.defender_acknowledged.connect(
		func(offer_id: int, offer_gen: int, _locate_cell: int, _war_id: int) -> void:
			host.narrative_event_option_selected.emit(offer_id, offer_gen, 0)
	)
	banner.attacker_confirm_requested.connect(
		func(target_handle: int, payload: Dictionary) -> void:
			_submit_attacker_declare(host, target_handle, payload)
	)
	banner.locate_cell_requested.connect(
		func(cell: int) -> void:
			_locate_cell(host, cell)
	)
	banner.open_wars_requested.connect(
		func(_war_id: int) -> void:
			if host.has_method("open_country_section"):
				open_war(host, _war_id)
	)
	if host._pause_menu != null and host._pause_menu.get_parent() == modal_layer:
		modal_layer.move_child(host._pause_menu, modal_layer.get_child_count() - 1)
	return banner


static func open_defender_offer(host, offer: Dictionary) -> void:
	_pause_game_for_war(host)
	if host != null and host._country_view_model != null:
		host._country_view_model.invalidate_cache(host.COUNTRY_DIRTY_MILITARY | host.COUNTRY_DIRTY_DIPLOMACY)
	if host != null and host.has_method("_mark_country_panel_dirty"):
		host._mark_country_panel_dirty(host.COUNTRY_DIRTY_MILITARY | host.COUNTRY_DIRTY_DIPLOMACY, "war_declared")
	var banner = ensure_banner(host)
	if banner == null:
		return
	var payload := _build_defender_payload(host, offer)
	banner.move_to_front()
	if host._pause_menu != null and host._pause_menu.get_parent() == banner.get_parent():
		banner.get_parent().move_child(host._pause_menu, banner.get_parent().get_child_count() - 1)
	banner.open_defender(payload)


static func _pause_game_for_war(host) -> void:
	if host != null and host._player_controller != null \
			and host._player_controller.has_method("_on_pause_toggled"):
		host._player_controller._on_pause_toggled(true)


static func on_declare_settled(host, result: Dictionary) -> void:
	if host == null or bool(result.get("ok", false)):
		return
	_pending_auto_pause.erase(host.get_instance_id())


static func on_committed_day(host, committed_day: int) -> void:
	if host == null:
		return
	if host._country_view_model != null:
		var active := String(host._country_panel.current_section()) \
			if host._country_panel != null and host._country_panel.is_panel_open() else ""
		var stale_mask := 0
		if active != "military":
			stale_mask |= host.COUNTRY_DIRTY_MILITARY
		if active != "diplomacy":
			stale_mask |= host.COUNTRY_DIRTY_DIPLOMACY
		if stale_mask != 0:
			host._country_view_model.invalidate_cache(stale_mask)
	var key: int = host.get_instance_id()
	if not _pending_auto_pause.has(key):
		return
	var pending: Dictionary = _pending_auto_pause[key]
	if committed_day < int(pending.get("effective_day", 0)):
		return
	var target_slot := int(pending.get("target_slot", -1))
	var found := target_slot < 0
	if host._country_view_model != null:
		host._country_view_model.invalidate_cache(host.COUNTRY_DIRTY_MILITARY | host.COUNTRY_DIRTY_DIPLOMACY)
		if target_slot >= 0:
			var model: Dictionary = host._country_view_model.build("military")
			var mil: Dictionary = model.get("military", {}) if model.get("military", null) is Dictionary else {}
			var snap: Dictionary = mil.get("snapshot", {}) if mil.get("snapshot", null) is Dictionary else {}
			for row in snap.get("wars", []):
				if row is Dictionary and (int(row.get("defender_slot", -1)) == target_slot
						or int(row.get("attacker_slot", -1)) == target_slot):
					found = true
					break
	if not found and committed_day < int(pending.get("effective_day", 0)) + 2:
		return
	_pending_auto_pause.erase(key)
	if not found:
		return
	_pause_game_for_war(host)
	if host.has_method("_mark_country_panel_dirty"):
		host._mark_country_panel_dirty(host.COUNTRY_DIRTY_MILITARY | host.COUNTRY_DIRTY_DIPLOMACY, "war_started")


static func open_attacker_ceremony(host, payload: Dictionary) -> void:
	var banner = ensure_banner(host)
	if banner == null:
		return
	banner.move_to_front()
	if host._pause_menu != null and host._pause_menu.get_parent() == banner.get_parent():
		banner.get_parent().move_child(host._pause_menu, banner.get_parent().get_child_count() - 1)
	banner.open_attacker(payload)


static func close_banner(host) -> void:
	var banner := _banner_node(host)
	if banner != null and is_instance_valid(banner):
		banner.close_banner()


static func is_banner_open(host) -> bool:
	var banner := _banner_node(host)
	return banner != null and is_instance_valid(banner) and bool(banner.is_banner_open())


static func _submit_attacker_declare(host, target_handle: int, payload: Dictionary) -> void:
	var banner := _banner_node(host)
	if banner == null or not is_instance_valid(banner):
		return
	if host._player_controller == null or not host._player_controller.has_method("request_command"):
		banner.apply_attacker_command_result({"ok": false, "message": "暂时无法递交宣战。"})
		return
	var result: Dictionary = host._player_controller.request_command(
		PlayerControllerScript.COMMAND_MILITARY_WAR_DECLARE,
		{"target": target_handle}
	)
	var decorated := result.duplicate(false)
	if bool(result.get("ok", false)):
		var current_day := int(host._world_clock.day_index()) if host._world_clock != null else int(payload.get("day", -1))
		var effective_day := int(result.get("effective_day", current_day + 1))
		var was_paused := host._world_clock != null and bool(host._world_clock.paused)
		var target_slot := int(payload.get("target_slot", -1))
		_pending_auto_pause[host.get_instance_id()] = {
			"effective_day": effective_day,
			"target_slot": target_slot,
		}
		decorated["pending_effective_day"] = effective_day
		decorated["was_paused"] = was_paused
		if host._country_panel != null:
			var diplo = host._country_panel.get("_diplomacy_workspace")
			if diplo != null and diplo.has_method("mark_war_declaration_submitted"):
				diplo.mark_war_declaration_submitted(target_slot)
	banner.apply_attacker_command_result(decorated)


static func _locate_cell(host, cell: int) -> void:
	if cell < 0:
		return
	if host._country_panel != null and host._country_panel.has_method("is_panel_open") \
			and host._country_panel.is_panel_open():
		host.close_country_panel()
	if host._player_controller != null and host._player_controller.has_method("focus_map_cell"):
		host._player_controller.call("focus_map_cell", cell)


static func _build_defender_payload(host, offer: Dictionary) -> Dictionary:
	var meta: Dictionary = offer.get("meta", {}) if offer.get("meta", null) is Dictionary else {}
	var war_id := int(meta.get("war_id", 0))
	var attacker_slot := int(meta.get("attacker_slot", -1))
	var payload := {
		"offer_id": int(offer.get("offer_id", 0)),
		"offer_generation": int(offer.get("offer_generation", offer.get("generation", 1))),
		"war_id": war_id,
		"day": int(offer.get("day", -1)),
		"date_text": String(offer.get("date_text", "")),
		"attacker_name": "敌国",
		"attacker_color": UITokens.DOSSIER_OXBLOOD,
		"defender_name": "本国",
		"defender_color": UITokens.DOSSIER_BRASS,
		"war_aim_text": "",
		"border_note": "",
		"compare": [],
		"locate_cell": int(offer.get("cell_idx", -1)),
	}
	if host._country_view_model == null:
		return payload

	payload["defender_name"] = host._country_view_model.published_country_name()
	host._country_view_model.invalidate_cache(host.COUNTRY_DIRTY_MILITARY)
	var model: Dictionary = host._country_view_model.build("diplomacy")
	if model.is_empty():
		return payload

	var vm = DiplomacyViewModelScript.new()
	vm.set_player_controller(host._player_controller)
	vm.configure(model)
	if not vm.available():
		return payload

	# 优先通过已发布战争档案获取战线与定位格
	var war_sheet: Dictionary = vm.war_sheet(war_id) if war_id > 0 else {}
	if bool(war_sheet.get("ok", false)):
		var enemy_name := String(war_sheet.get("enemy_name", "")).strip_edges()
		if not enemy_name.is_empty():
			payload["attacker_name"] = enemy_name
		var front_count := (war_sheet.get("fronts", []) as Array).size()
		if front_count > 0:
			payload["border_note"] = "接壤战线 %d 处" % front_count
		var w_loc := int(war_sheet.get("locate_cell", -1))
		if w_loc >= 0:
			payload["locate_cell"] = w_loc

	# 从外交国家名录取宣战方名称与领土/兵力对比（严格遵循迷雾口径）
	if attacker_slot >= 0:
		var resolved_name := String(vm.country_name(attacker_slot)).strip_edges()
		if not resolved_name.is_empty() and String(payload["attacker_name"]) == "敌国":
			payload["attacker_name"] = resolved_name
		for row in vm.roster():
			if not (row is Dictionary):
				continue
			if int(row.get("slot", -1)) != attacker_slot:
				continue
			var sheet: Dictionary = vm.country_sheet(int(row.get("id", 0)))
			if bool(sheet.get("ok", false)):
				var s_name := String(sheet.get("name", "")).strip_edges()
				if not s_name.is_empty():
					payload["attacker_name"] = s_name
				payload["compare"] = sheet.get("compare", [])
				if String(payload["border_note"]).is_empty():
					if bool(row.get("adjacent", false)):
						payload["border_note"] = "接壤 · 边域 %d 面" % int(row.get("border_edges", 0))
					else:
						payload["border_note"] = "远洋接敌"
				if int(payload["locate_cell"]) < 0:
					payload["locate_cell"] = int(sheet.get("locate_cell", -1))
			break
	return payload
