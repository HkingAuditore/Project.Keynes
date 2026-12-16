extends SceneTree

const PlayerControllerScript = preload("res://scripts/game/player_controller.gd")
const PlayerCommandValidationScript = preload("res://scripts/game/player_command_validation.gd")

class ColonizationQuoteStub:
	var branches: Dictionary = {}

	func get_family_dispatch_candidates(cell: int, _offset: int, _limit: int) -> Dictionary:
		return branches.get(cell, {"ok": true})

	var quotes: Dictionary = {}
	var detail: Dictionary = {}
	var snapshot: Dictionary = {
		"ok": true,
		"population": 40,
		"surname": "王",
		"surname_disambiguator": 0,
		"family_name": "长安王氏",
	}
	var traits: Dictionary = {
		"ok": true,
		"display_names": PackedStringArray(["采集传统"]),
		"core": PackedByteArray([1]),
		"descriptions": PackedStringArray(["更倾向投资采集建筑，并随威望提高本城总体产出。"]),
		"behavior_selector_display_names": PackedStringArray(["采集营地"]),
	}

	func get_family_colonization_quotes(_target_cell: int = 0,
			_family_filter: int = 0, _source_filter: int = -1,
			_offset: int = 0, _limit: int = 64) -> Dictionary:
		return quotes

	func get_family_colonization_quote_detail(_token: int = 0,
			_population: int = -1) -> Dictionary:
		return detail

	func get_family_expeditions(_offset: int = 0, _limit: int = 64) -> Dictionary:
		return {
			"ok": true,
			"busy": bool(quotes.get("busy", false)),
			"expedition_handles": PackedInt64Array(),
			"family_handles": PackedInt64Array(),
			"source_cells": PackedInt32Array(),
			"target_cells": PackedInt32Array(),
			"populations": PackedInt64Array(),
			"departure_days": PackedInt64Array(),
			"due_days": PackedInt64Array(),
			"route_costs": PackedInt32Array(),
			"states": PackedInt32Array(),
			"total": 0,
		}

	func get_family_snapshot(_family_handle: int = 0) -> Dictionary:
		return snapshot

	func get_family_traits(_family_handle: int = 0) -> Dictionary:
		return traits

	func get_family_dispatch_preview(_family_handle: int, _source_cell: int) -> Dictionary:
		var rows: Array = []
		for name in traits.get("behavior_selector_display_names", PackedStringArray()):
			rows.append({"name": String(name)})
		return {"ok": true, "traits": traits, "behavior_rows": rows}


var _failures := 0


const EconomyFacadeScript = preload("res://scripts/economy/economy_facade.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_expect("chinese origin family names use city plus surname plus suffix",
		EconomyFacadeScript.compose_family_display_name(
			"长安", "李", "CITY_SURNAME_SUFFIX", "-", "氏") == "长安李氏")
	_expect("separator culture groups use place hyphen surname",
		EconomyFacadeScript.compose_family_display_name(
			"Rome", "Smith", "CITY_SEPARATOR_SURNAME", "-", "") == "Rome-Smith")
	_expect("unnamed origin still keeps the chinese surname suffix",
		EconomyFacadeScript.compose_family_display_name(
			"", "王", "CITY_SURNAME_SUFFIX", "-", "氏") == "王氏")
	var controller = PlayerControllerScript.new()
	_expect("PlayerController has no frame polling", not controller.has_method("_process"))
	_expect("unknown player command is rejected", _code(controller.request_command(&"gm.teleport")) == "unsupported_command")
	_expect("known player command is session gated",
		_code(controller.request_command(PlayerControllerScript.COMMAND_RESEARCH_SET_WEIGHTS)) == "runtime_unavailable")
	_expect("construction command is session gated",
		_code(controller.request_command(PlayerControllerScript.COMMAND_CONSTRUCTION_BUILD, {
			"cell_idx": 0,
			"building_id": &"coal_mine",
			"ownership_policy": &"treasury_sponsored_private",
		})) == "runtime_unavailable")
	_expect("treasury-sponsored construction is a formal player command",
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"construction.build") and
		controller.has_signal(&"command_settled"))
	for count in [1, 10, 100, 1000, 0, 2, -1, 10.0, "10", true]:
		var expected := "ok" if count is int and count in [1, 10, 100, 1000] else "invalid_args"
		var civil := {"building_id": &"coal_mine", "cell_idx": 0, "count": count,
			"ownership_policy": &"treasury_sponsored_private"}
		var demolish := {"building_id": &"coal_mine", "cell_idx": 0, "owner_signature": 0, "count": count}
		var military := {"building": 0, "cell": 0, "count": count}
		_expect("civil and military batch size %s" % var_to_str(count),
			_code(PlayerCommandValidationScript._validate_command_args(null, null, Callable(),
				&"construction.build", civil)) == expected and
			_code(PlayerCommandValidationScript._validate_command_args(null, null, Callable(),
				&"construction.demolish", demolish)) == expected and
			_code(PlayerCommandValidationScript._validate_command_args(null, null, Callable(),
				&"military.state.build", military)) == expected)
	_expect("military demolition stays single", _code(PlayerCommandValidationScript._validate_command_args(
		null, null, Callable(), &"military.state.demolish", {"building": 0, "cell": 0, "count": 10})) == "invalid_args")
	_expect("civil demolition requires a session and a published owner signature",
		_code(controller.request_command(&"construction.demolish")) == "runtime_unavailable" and
		_code(PlayerCommandValidationScript._validate_command_args(null, null, Callable(),
			&"construction.demolish", {"cell_idx": 0, "building_id": &"gathering_ground",
			"owner_signature": -1})) == "demolish_target_invalid")
	_expect("family colonization start and cancel are formal player commands",
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"family.colonization.start")
		and PlayerControllerScript.SUPPORTED_COMMANDS.has(&"family.colonization.cancel")
		and _code(controller.request_command(&"family.colonization.start", {
			"family_handle": 1, "source_cell": 0, "target_cell": 1,
			"population": 1, "quote_token": 1,
		})) == "runtime_unavailable")
	# 军事 facade 由 MapGenerator 持有，宿主（WorldRuntimeHost）本身没有同名访问器。
	# 只问宿主会让每条玩家军事命令都判成 runtime_unavailable：面板读得到数据，
	# 按钮却毫无反应——这条断言把「必须经 generator() 取」钉死在契约里。
	_expect("military facade resolves through the host generator",
		_military_facade_from_host_generator() != null)
	_expect("national, per-cell, and administrative district tax commands are formal player commands",
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.tax.set_default") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.tax.set_override") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.tax.clear_override") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.tax.cell.set_default") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.tax.cell.clear_default") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.tax.cell.set_override") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.tax.cell.clear_override") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.tax.cell.clear_all") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.tax.cell.set_override_group") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.tax.cell.clear_override_group") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.tax.cells.apply_profile") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.tax.cells.clear_all") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.admin.district.add") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.admin.district.remove") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.admin.district.tax.set_default") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.admin.district.tax.set_override") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.admin.district.tax.clear_override") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.admin.district.tax.clear_policy") and
		PlayerControllerScript.SUPPORTED_COMMANDS.has(&"country.capital.move"))
	_expect("capital move is session gated before argument checks",
		_code(controller.request_command(&"country.capital.move", {})) == "runtime_unavailable")
	var capital_args: Dictionary = PlayerCommandValidationScript._validate_command_args(
		null, null, Callable(), &"country.capital.move", {}, null)
	_expect("capital move requires a cell",
		String(capital_args.get("code", "")) == "invalid_cell")
	controller.restore_view_state(null, {"next_command_sequence": 41})
	_expect("player view round-trips the next unified command sequence",
		int(controller.capture_view_state().get("next_command_sequence", 0)) == 41)
	var canal_rejected: Dictionary = controller.request_command(
		&"infrastructure.canal.build", {"quote_token": 7})
	_expect("canal command remains API-only and unsupported by PlayerController",
		_code(canal_rejected) == "unsupported_command"
		and canal_rejected.get("admitted") == false and not canal_rejected.has("effective_day")
		and int(canal_rejected.get("sequence", -2)) == -1
		and not PlayerControllerScript.SUPPORTED_COMMANDS.has(
			&"infrastructure.canal.build"))
	_expect("rejected canal command does not consume unified sequence",
		int(controller.capture_view_state().get("next_command_sequence", 0)) == 41)
	_check_military_routes(controller)
	_expect("player pause action is registered", InputMap.has_action(&"player_pause"))
	_check_spacebar_pause_only()
	_expect("player cancel action is registered", InputMap.has_action(&"player_cancel"))
	_expect("player fit action is registered", InputMap.has_action(&"player_fit_view"))
	_expect("player zoom actions are registered",
		InputMap.has_action(&"player_zoom_in") and InputMap.has_action(&"player_zoom_out"))
	var overlay_button_scene := load("res://scenes/ui/map_overlay_icon_button.tscn") as PackedScene
	var overlay_button := overlay_button_scene.instantiate() as Button \
		if overlay_button_scene != null else null
	_expect("overlay icon buttons do not steal GUI focus",
		overlay_button != null and overlay_button.focus_mode == Control.FOCUS_NONE)
	if overlay_button != null:
		overlay_button.free()
	var packed := load("res://scenes/player_game.tscn") as PackedScene
	var scene := packed.instantiate() if packed != null else null
	var player = scene if scene != null else null
	_expect("player scene mounts the unified controller",
		player != null and player.get_node_or_null("PlayerController") != null)
	_expect("legacy controller nodes are absent",
		player != null and player.get_node_or_null("Controllers") == null)
	_expect("player scene mounts one shared colonization planner and Node2D route layer",
		player != null
		and player.get_node_or_null("UI/UIRoot/ModalLayer/ColonizationPlannerPanel") != null
		and player.get_node_or_null("%WorldRoot/ColonizationRouteLayer") is Node2D)
	_run_colonization_planner_busy_display()
	_run_colonization_kit_error_copy()
	_run_colonization_planner_family_cards()
	_run_colonization_planner_effect_fallback()
	_run_colonization_planner_paused_display()
	_run_family_effect_display_rows()
	_expect("player scene mounts one full-screen era reward modal",
		player != null
		and player.get_node_or_null("UI/UIRoot/ModalLayer/EraRewardDialog") is EraRewardDialog)
	if scene != null:
		scene.free()
	controller.free()
	print("=== player controller contract: %d failures ===" % _failures)
	quit(0 if _failures == 0 else 1)


func _run_colonization_planner_busy_display() -> void:
	var stub := ColonizationQuoteStub.new()
	stub.quotes = {
		"ok": true, "busy": true, "committed": false, "nonbinding": true,
		"kind": "colonize", "total": 1,
		"family_handles": PackedInt64Array([11]),
		"source_cells": PackedInt32Array([0]),
		"maximum_populations": PackedInt64Array([9]),
		"route_costs": PackedInt32Array([4]),
		"travel_days": PackedInt32Array([4]),
		"quote_tokens": PackedInt64Array([77]),
		"surnames": PackedStringArray(["王"]),
		"surname_disambiguators": PackedInt32Array([0]),
	}
	stub.detail = {
		"ok": true, "busy": true, "route_cost": 4, "travel_days": 4,
		"profession_display_names": PackedStringArray(["采集"]),
		"profession_populations": PackedInt64Array([9]),
	}
	var panel := _make_planner_panel()
	panel.set_player_controller(stub)
	panel.open_target(1585)
	panel._on_source_city_selected(panel._source_city.get_item_index(0))
	_expect("busy colonization quotes still list a source branch",
		panel._has_quote_rows() and not panel._status.visible
		and not panel._start.text.contains("排队"))
	panel._select_quote({
		"family_handle": 11, "source_cell": 0, "target_cell": 1585,
		"maximum_population": 9, "route_cost": 4, "travel_days": 4,
		"quote_token": 77, "surname": "王",
	})
	_expect("confirm stays clickable after selecting a busy quote",
		not panel._start.disabled and panel._start.text.contains("派遣")
		and panel._start.text.find("9") >= 0)
	panel.set_command_result({"ok": true, "code": "colonization_queued",
		"message": "派遣已排队，将在经济结算完成后出发。"})
	_expect("pending dispatch stays on the quote list without a receipt",
		panel._has_quote_rows()
		and not panel._feedback.visible and panel._start.disabled and panel._start.text == "待出发")
	panel.queue_free()
	var wait_stub := ColonizationQuoteStub.new()
	wait_stub.quotes = {"ok": false, "code": "economy_busy_retry", "busy": true}
	var wait_panel := _make_planner_panel()
	wait_panel.set_player_controller(wait_stub)
	wait_panel.open_target(1)
	var waiting := false
	for child in wait_panel._list.get_children():
		if child is Label and String(child.text) == EconomyStatusCopy.BUSY:
			waiting = true
	_expect("busy quote failures keep a waiting explanation instead of a blank error",
		waiting and wait_panel._status.visible and wait_panel._start.disabled)
	wait_panel.queue_free()
	var empty_stub := ColonizationQuoteStub.new()
	empty_stub.quotes = {
		"ok": true, "busy": true, "committed": false, "nonbinding": true,
		"kind": "colonize", "total": 0,
		"family_handles": PackedInt64Array(),
		"source_cells": PackedInt32Array(),
		"maximum_populations": PackedInt64Array(),
		"route_costs": PackedInt32Array(),
		"travel_days": PackedInt32Array(),
		"quote_tokens": PackedInt64Array(),
		"surnames": PackedStringArray(),
		"surname_disambiguators": PackedInt32Array(),
	}
	var empty_panel := _make_planner_panel()
	empty_panel.set_player_controller(empty_stub)
	empty_panel.open_target(2)
	var empty_waiting := false
	var false_empty := false
	for child in empty_panel._list.get_children():
		if child is Label:
			var text := String(child.text)
			if text == EconomyStatusCopy.BUSY:
				empty_waiting = true
			if text.find("没有满足") >= 0:
				false_empty = true
	_expect("busy empty quotes stay a waiting state instead of a false no-branch error",
		empty_waiting and not false_empty and empty_panel._status.visible)
	empty_panel.queue_free()


func _run_colonization_kit_error_copy() -> void:
	_expect("kit requote uses a specific Chinese explanation",
		ColonizationPlannerPanel._reason_text(
			"colonization_kit_requote_required").find("开工包") >= 0
		and ColonizationPlannerPanel._reason_text(
			"colonization_kit_materials_short").find("库存") >= 0)
	_expect("player start maps kit errors instead of the generic fallback",
		PlayerController._colonization_command_message(
			"colonization_kit_requote_required").find("开工包") >= 0
		and PlayerController._colonization_command_message(
			"colonization_kit_materials_short").find("库存") >= 0
		and PlayerController._colonization_command_message(
			"colonization_kit_requote_required").find("当前无法执行开拓") < 0)


func _run_colonization_planner_family_cards() -> void:
	var stub := ColonizationQuoteStub.new()
	stub.branches[8] = {"ok": true, "family_handles": PackedInt64Array([11]),
		"family_names": PackedStringArray(["长安王氏"]), "local_populations": PackedInt64Array([13]),
		"dispatchable_populations": PackedInt64Array([12])}
	stub.quotes = {
		"ok": true, "busy": false, "kind": "colonize", "total": 2,
		"family_handles": PackedInt64Array([11, 11]),
		"source_cells": PackedInt32Array([3, 8]),
		"maximum_populations": PackedInt64Array([5, 12]),
		"route_costs": PackedInt32Array([9, 4]),
		"travel_days": PackedInt32Array([9, 4]),
		"quote_tokens": PackedInt64Array([71, 72]),
		"surnames": PackedStringArray(["王", "王"]),
		"surname_disambiguators": PackedInt32Array([0, 0]),
	}
	stub.detail = {
		"ok": true, "route_cost": 4, "travel_days": 4,
		"profession_display_names": PackedStringArray(["采集"]),
		"profession_populations": PackedInt64Array([12]),
		"kit_building_ids": PackedInt32Array([1, 2]),
		"kit_building_counts": PackedInt64Array([1, 1]),
		"kit_building_stable_ids": PackedStringArray(["gathering_ground",
			"early_merchant_post"]),
		"kit_partial": false,
		"kit_place_buildings": true,
	}
	var panel := _make_planner_panel()
	panel.set_player_controller(stub)
	panel.open_target(22)
	_expect("dispatch immediately lists separate branches under each city",
		panel._quote_row_refs.size() == 2 and panel._start.disabled
		and panel._source_headers.size() == 2)
	var rows := []
	for child in panel._list.get_children():
		if child.has_method("display_name") and not child.has_meta("source_header"):
			rows.append(child)
	var visible := _visible_text(panel._list)
	_expect("the same family has a selectable card for each city", rows.size() == 2)
	_expect("colonization planner provides a separate fixed preview",
		panel.get_node_or_null("%PreviewScroll") != null
		and panel.anchor_left == 0.0 and panel.offset_left == 16.0)
	_expect("dispatch summary shows canonical family name and local population",
		rows.size() == 2 and String(rows[0].display_name()) == "长安王氏"
		and panel._quote_row_refs["8:11"].get_node("Margin/Line/Population").text == "13"
		and visible.find("40 人") < 0
		and visible.find("采集传统") < 0)
	if rows.size() == 2:
		var row := panel._quote_row_refs["8:11"] as Control
		var effect := row.get_node("Margin/Line/Info/Effect") as Label
		var badges := row.get_node("Margin/Line/Info/Badges") as BadgeRow
		var population := row.get_node("Margin/Line/Population") as Label
		_expect("dispatch summaries stay compact and keep details out of the list",
			row.custom_minimum_size.y == 48.0 and not badges.visible
			and effect.max_lines_visible == 1)
		_expect("local population remains explicit and readable",
			population.text == "13" and row.get_node("Margin/Line/PopulationIcon") is IconBadge
			and population.get_theme_font_size("font_size") >= 14
			and population.get_theme_color("font_color") == UITokens.DOSSIER_OXBLOOD)
		(row as Button).pressed.emit()
	_expect("fixed preview shows traits and Chinese mechanism descriptions",
		panel._preview_traits.text.find("采集传统") >= 0
		and panel._preview_traits.text.find("更倾向投资采集建筑，并随威望提高本城总体产出。") >= 0
		and panel._preview_preferences.text.find("采集营地") >= 0)
	_expect("dispatch card hides source, cost, and travel debug fields",
		visible.find("源地") < 0 and visible.find("成本") < 0
		and visible.find("最多") < 0)
	panel._select_quote({
		"family_handle": 11, "source_cell": 8, "target_cell": 22,
		"quote_token": 72, "surname": "王",
	})
	_expect("missing maximum_population still selects a sendable default",
		int(panel._population.value) >= 1 and panel._selected_quote.get("family_handle", 0) == 11)
	panel._select_quote({
		"family_handle": 11, "source_cell": 8, "target_cell": 22,
		"maximum_population": 12, "route_cost": 4, "travel_days": 4,
		"quote_token": 72, "surname": "王",
	})
	_expect("dispatch defaults to the sendable maximum",
		int(panel._population.value) == 12 and not panel._start.disabled
		and panel._start.text.find("12") >= 0
		and panel._start.text.find("安家") >= 0)
	stub.detail["kit_partial"] = true
	stub.detail["kit_place_buildings"] = false
	stub.detail["kit_building_ids"] = PackedInt32Array()
	panel._select_quote({
		"family_handle": 11, "source_cell": 8, "target_cell": 22,
		"maximum_population": 12, "route_cost": 4, "travel_days": 4,
		"quote_token": 72, "surname": "王",
	})
	_expect("owned-cell partial kits keep a basic-supplies dispatch label",
		panel._start.text.find("12") >= 0
		and panel._start.text.find("安家") < 0
		and panel._start.text.find("筹备") < 0
		and (panel._start.tooltip_text.find("基础物资") >= 0
			or panel._feedback.text.find("基础物资") >= 0)
		and panel._start.tooltip_text.find("建材不足") < 0
		and panel._feedback.text.find("建材不足") < 0
		and not panel._start.disabled)
	stub.detail["kit_place_buildings"] = true
	panel._select_quote({
		"family_handle": 11, "source_cell": 8, "target_cell": 22,
		"maximum_population": 12, "route_cost": 4, "travel_days": 4,
		"quote_token": 72, "surname": "王",
	})
	_expect("incomplete greenfield kits offer preparation instead of locking",
		not panel._start.disabled
		and panel._start.text.find("筹备") >= 0
		and panel._start.text.find("12") >= 0)
	panel.set_command_result({
		"ok": false, "code": "colonization_kit_materials_short",
	})
	_expect("material-short failure no longer disables the confirm button",
		not panel._start.disabled
		and panel._start.text.find("等待材料") < 0)
	stub.detail["kit_partial"] = false
	stub.detail["kit_place_buildings"] = true
	stub.detail["kit_building_ids"] = PackedInt32Array([1, 2])
	var refreshed_tokens := PackedInt64Array([73, 74])
	stub.quotes["quote_tokens"] = refreshed_tokens
	panel.refresh_visible()
	_expect("a changed quote identity rechecks and re-enables dispatch",
		not panel._start.disabled and panel._start.text.find("安家") >= 0)
	panel.queue_free()


func _run_colonization_planner_paused_display() -> void:
	var stub := ColonizationQuoteStub.new()
	stub.quotes = {
		"ok": false, "busy": false, "fatal": true, "committed": false,
		"code": "economy_paused",
	}
	stub.detail = {
		"ok": false, "busy": false, "fatal": true, "code": "economy_paused",
	}
	var panel := _make_planner_panel()
	panel.set_player_controller(stub)
	panel.open_target(3)
	var paused := false
	for child in panel._list.get_children():
		if child is Label and String(child.text).find("暂停") >= 0:
			paused = true
	_expect("fatal economy quote failures show a paused explanation instead of stale cards",
		paused and not panel._has_quote_rows() and panel._start.disabled)
	panel._select_quote({"family_handle": 11, "quote_token": 9})
	_expect("selecting a quote without maximum_population does not keep confirm enabled after pause",
		panel._start.disabled or int(panel._population.value) >= 1)
	panel.queue_free()


func _run_colonization_planner_effect_fallback() -> void:
	var stub := ColonizationQuoteStub.new()
	stub.traits = {
		"ok": true,
		"display_names": PackedStringArray(["商路人脉"]),
		"core": PackedByteArray([1]),
		"descriptions": PackedStringArray(["随威望提高本城贸易产出；高威望时累计贸易活动可为本城增加公共人口。"]),
		"behavior_selector_display_names": PackedStringArray(),
		"effect_display_names": PackedStringArray(["贸易产出加成", "商路人口奖励"]),
	}
	stub.quotes = {
		"ok": true, "busy": false, "kind": "colonize", "total": 1,
		"family_handles": PackedInt64Array([11]),
		"source_cells": PackedInt32Array([8]),
		"maximum_populations": PackedInt64Array([12]),
		"route_costs": PackedInt32Array([4]),
		"travel_days": PackedInt32Array([4]),
		"quote_tokens": PackedInt64Array([72]),
		"surnames": PackedStringArray(["王"]),
		"surname_disambiguators": PackedInt32Array([0]),
	}
	var panel := _make_planner_panel()
	panel.set_player_controller(stub)
	panel.open_target(22)
	panel._on_source_city_selected(panel._source_city.get_item_index(8))
	var row: Button = panel._quote_row_refs.get("8:11")
	if row != null:
		row.pressed.emit()
	var visible := _visible_text(panel)
	_expect("fixed preview without preferences shows Chinese effect names",
		visible.find("商路人脉") >= 0 and visible.find("贸易产出加成") >= 0
		and visible.find("family.city.trade_output_boost") < 0)
	panel.queue_free()


func _run_family_effect_display_rows() -> void:
	var view_model := CellInspectorViewModel.new()
	var family_effect_rows: Array = view_model._family_bound_effect_rows({
		"cell_idx": 12,
		"effect_definition_keys": PackedStringArray(["family.effect.rain_prayer"]),
		"effect_display_names": PackedStringArray(["求雨"]),
		"effect_current_descriptions": PackedStringArray([
			"威望Ⅰ：该家族分支所在的本地块会持续获得以下效果：降雨触发下限降低2%。"]),
		"effect_descriptions": PackedStringArray([
			"威望Ⅰ：该家族分支所在的本地块会持续获得以下效果：降雨触发下限降低2%。\n威望Ⅴ：该家族分支所在的本地块会持续获得以下效果：降雨触发下限降低10%。"]),
	})
	_expect("family bound-effect rows use Chinese names and descriptions",
		family_effect_rows.size() == 1
		and String(family_effect_rows[0].get("name", "")).find("求雨") >= 0
		and String(family_effect_rows[0].get("name", "")).find("rain_prayer") < 0
		and String(family_effect_rows[0].get("value", "")).find("降雨触发下限降低2%") >= 0
		and String(family_effect_rows[0].get("detail", "")).find("降雨触发下限降低2%") >= 0
		and String(family_effect_rows[0].get("detail", "")).find("威望Ⅴ") < 0)
	var modifier_rows: Array = view_model._family_modifier_rows({
		"cell_idx": 12,
		"modifier_definition_keys": PackedStringArray([
			"family.city.extractive_output_boost"]),
		"modifier_display_names": PackedStringArray(["采掘产出加成"]),
		"modifier_descriptions": PackedStringArray(["提高本城采掘部门产出。"]),
		"modifier_magnitude_q16": PackedInt32Array([65536]),
	})
	var trigger_rows: Array = view_model._family_trigger_rows({
		"cell_idx": 12,
		"trigger_definition_keys": PackedStringArray(["family.trade_population_bonus"]),
		"trigger_display_names": PackedStringArray(["商路人口奖励"]),
		"trigger_descriptions": PackedStringArray(["累计足够贸易活动后，为本城公共人口提供奖励。"]),
		"trigger_progress": PackedInt64Array([0]),
		"trigger_thresholds": PackedInt64Array([20]),
		"trigger_completed": PackedInt32Array([0]),
		"trigger_reward_targets": PackedInt32Array([1]),
	})
	_expect("family modifier rows use Chinese display names instead of raw keys",
		modifier_rows.size() == 1
		and String(modifier_rows[0].get("name", "")).find("采掘产出加成") >= 0
		and String(modifier_rows[0].get("name", "")).find("extractive_output_boost") < 0
		and String(modifier_rows[0].get("detail", "")).find("采掘部门产出") >= 0)
	_expect("family trigger rows use Chinese display names instead of raw keys",
		trigger_rows.size() == 1
		and String(trigger_rows[0].get("name", "")).find("商路人口奖励") >= 0
		and String(trigger_rows[0].get("name", "")).find("trade_population_bonus") < 0
		and String(trigger_rows[0].get("detail", "")).find("公共人口") >= 0)


func _make_planner_panel() -> ColonizationPlannerPanel:
	var packed := load("res://scenes/ui/colonization_planner_panel.tscn") as PackedScene
	var panel := packed.instantiate() as ColonizationPlannerPanel
	root.add_child(panel)
	return panel


func _visible_text(node: Node) -> String:
	var parts := PackedStringArray()
	if node is Label:
		parts.append(String((node as Label).text))
	elif node is Button:
		parts.append(String((node as Button).text))
	for child in node.get_children():
		parts.append(_visible_text(child))
	return " ".join(parts)


func _badge_tooltips(row: Node) -> PackedStringArray:
	var tooltips := PackedStringArray()
	var badges := row.get_node_or_null("Margin/Line/Info/Badges")
	if badges == null:
		return tooltips
	for child in badges.get_children():
		if child is Label:
			tooltips.append(String((child as Label).tooltip_text))
	return tooltips


func _code(result: Dictionary) -> String:
	return String(result.get("code", ""))


func _check_military_routes(controller: PlayerController) -> void:
	var retired := {
		&"military.scout.create": {"cell": 2},
		&"military.army.move": {"army": 1, "cell": 2},
		&"military.army.area_control": {"army": 1, "cell": 2, "radius": 1},
		&"military.army.stance": {"army": 1, "stance": 1},
		&"military.army.disband": {"army": 1},
	}
	var before := int(controller.capture_view_state().next_command_sequence)
	for id in retired:
		var denied := controller.request_command(id, retired[id])
		_expect("retired order rejected before session lookup: %s" % id,
			not PlayerControllerScript.SUPPORTED_COMMANDS.has(id)
			and not PlayerControllerScript.MILITARY_COMMANDS.has(id)
			and _code(denied) == "unsupported_command" and denied.get("ok") == false
			and denied.get("admitted") == false and denied.get("sequence") == -1
			and not denied.has("effective_day"))
	_expect("retired orders consume no sequence",
		int(controller.capture_view_state().next_command_sequence) == before)
	for op in ["army.explore", "army.stop", "army.station"]:
		var scout_id := StringName("military." + op)
		_expect("scout route remains bound: %s" % op,
			PlayerControllerScript.SUPPORTED_COMMANDS.has(scout_id)
			and PlayerControllerScript.MILITARY_COMMANDS.get(scout_id) == op)


## 一个只有 `generator()` 的宿主 + 一个只有 `get_military_facade()` 的生成器：
## 正是 WorldRuntimeHost / MapGenerator 的真实形状。控制器必须从生成器拿到 facade。
class _MilitaryFacadeStub:
	func submit(_batch: Array) -> Dictionary:
		return {"ok": true, "accepted": 1, "rejected": []}


class _GeneratorStub:
	var facade = _MilitaryFacadeStub.new()

	func get_military_facade():
		return facade


class _RuntimeHostStub:
	var generated = _GeneratorStub.new()

	func generator():
		return generated


func _military_facade_from_host_generator():
	var controller = PlayerControllerScript.new()
	var host := _RuntimeHostStub.new()
	controller.set("_runtime_host", host)
	var resolved = controller.call("_military_facade")
	controller.free()
	return resolved if resolved == host.generated.facade else null


class _PauseClockStub:
	var paused := false
	var toggle_count := 0

	func toggle_pause() -> void:
		paused = not paused
		toggle_count += 1

	func pause(state: bool) -> void:
		paused = state


func _check_spacebar_pause_only() -> void:
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.physical_keycode = KEY_SPACE
	space.pressed = true
	_expect("space matches player_pause", space.is_action_pressed(&"player_pause"))
	_expect("space does not match ui_accept", not space.is_action_pressed(&"ui_accept"))
	_expect("space does not match ui_select", not space.is_action_pressed(&"ui_select"))

	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	_expect("enter still matches ui_accept", enter.is_action_pressed(&"ui_accept"))

	var host := Control.new()
	var button := Button.new()
	button.focus_mode = Control.FOCUS_ALL
	var button_presses := [0]
	button.pressed.connect(func() -> void: button_presses[0] += 1)
	var line_edit := LineEdit.new()
	var controller := PlayerControllerScript.new()
	var clock := _PauseClockStub.new()
	controller.set("_world_clock", clock)
	host.add_child(button)
	host.add_child(line_edit)
	host.add_child(controller)
	root.add_child(host)

	button.grab_focus()
	root.push_input(space)
	_expect("focused button ignores space and lets player_pause toggle clock",
		button_presses[0] == 0 and clock.paused and clock.toggle_count == 1)

	line_edit.grab_focus()
	root.push_input(space)
	_expect("focused text editor blocks space from toggling pause",
		clock.paused and clock.toggle_count == 1)

	root.remove_child(host)
	host.free()


func _expect(label: String, condition: bool) -> void:
	if condition:
		print("  [PASS] %s" % label)
	else:
		_failures += 1
		push_error("  [FAIL] %s" % label)
