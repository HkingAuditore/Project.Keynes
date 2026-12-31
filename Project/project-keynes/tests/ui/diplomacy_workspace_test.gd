extends SceneTree

## 外交章（DiplomacyWorkspace + DiplomacyViewModel）的 headless 契约测试。
##
## 用一份纯替身的会话模型（没有原生运行时）：领土镜像、探索/通视、国家快照、
## 军事快照都不读真世界，所以这里断言的是**接线与门控**，不是模拟数值。
##
##   godot --headless --path Project/project-keynes \
##     -s res://tests/ui/diplomacy_workspace_test.gd

const Q16 := 65536
const DAY := 412
const PLAYER_SLOT := 0
const ENEMY_SLOT := 3
const NEIGHBOUR_SLOT := 4
const FAR_SLOT := 5
const HIDDEN_SLOT := 6
const PLAYER_HANDLE := 0x100000000
const ENEMY_HANDLE := 0x300000001
const NEIGHBOUR_HANDLE := 0x400000001
const FAR_HANDLE := 0x500000001
const HIDDEN_HANDLE := 0x600000001
const WAR_ID := 7
const SCENE := "res://scenes/ui/diplomacy_workspace.tscn"
const THEME := "res://assets/themes/player_session_theme.tres"

## 5 行 × 8 列。row3 col6-7 是「已发现但隔着别人」的国家，row4 col4-7 是
## 「从未探索」的国家——两者是接壤/迷雾两种门控的正样本与反样本。
const OWNERS := [
	0, 0, 0, 0, 3, 3, 3, 3,
	0, 0, 0, 0, 3, 3, 3, 3,
	0, 0, 0, 0, 4, 4, 4, 4,
	0, 0, 0, 0, 4, 4, 5, 5,
	0, 0, 0, 0, 6, 6, 6, 6,
]
const CELLS := 40
const ROWS := 5
const WIDTH := 8

const NAMES := {0: "青川", 3: "赤原", 4: "河洛", 5: "沙州", 6: "幽都"}
const HANDLES := {0: PLAYER_HANDLE, 3: ENEMY_HANDLE, 4: NEIGHBOUR_HANDLE,
	5: FAR_HANDLE, 6: HIDDEN_HANDLE}

var _failures := PackedStringArray()
var _finished: Array = []


func _init() -> void:
	# 只有作为主循环启动时（`-s`）才运行断言和退出。
	if not _runs_as_main_loop():
		return
	call_deferred("_run")


func _runs_as_main_loop() -> bool:
	var loop := Engine.get_main_loop()
	return loop == null or loop == self


## 给渲染验收用的公开入口：同一份 fixture，避免两组截图口径漂移。
static func fixture_model(player_soldiers: int = 1200) -> Dictionary:
	return _fixture_model(player_soldiers)


## 后台发布的一国外交数据；默认是有好感、无条约的和平邻国。
static func relation(handle: int, opinion: int, extra: Dictionary = {}) -> Dictionary:
	var accept := func(score: int) -> Dictionary:
		return {"accepted": score >= 0, "score": score, "threshold": 0,
			"reason": "accepted" if score >= 0 else "opinion_too_low",
			"factors": {"base_reluctance": -10, "opinion": opinion, "deterrence": 10}}
	var out := {"handle": handle, "opinion": opinion, "our_opinion": opinion,
		"opinion_breakdown": {"base_affinity": 7, "border_friction": -10, "power_balance": -5,
			"common_enemies": 0, "treaty_bonus": 10, "trade_and_tariff": -5, "dynamic_events": opinion + 3},
		"open_borders": false, "non_aggression": false, "non_aggression_until": -1,
		"nap_cooldown_until": -1, "alliance": false, "alliance_cooldown_until": -1,
		"war_reason": "", "war_blocked_until": -1, "ally_slots": [],
		"embargo_by_us": false, "embargo_by_them": false,
		"tariff_default_bp": 10000, "their_tariff_default_bp": 20000, "tariff_goods": {},
		"accept_open_borders": accept.call(opinion - 10), "accept_non_aggression": accept.call(opinion + 5),
		"accept_alliance": accept.call(opinion - 25)}
	out.merge(extra, true)
	return out


static func set_relation(model: Dictionary, slot: int, opinion: int, extra: Dictionary = {}) -> Dictionary:
	model.military.snapshot.diplomacy[slot] = relation(int(HANDLES[slot]), opinion, extra)
	return model


func _run() -> void:
	root.content_scale_factor = 1.0
	root.size = Vector2i(1280, 720)
	_check_player_entry()
	_check_view_model()
	_check_war_barriers()
	_check_treaty_states()
	_check_trade()
	_check_text_covers_native_codes()
	await _check_workspace()
	await _check_commands()
	await _check_narrow()
	await _check_trade_portrait()
	_expect("every group ran to its end: %s" % [_finished], _finished == ["commands", "narrow", "trade_portrait"])
	print("diplomacy workspace: %d failures" % _failures.size())
	for failure in _failures:
		print("  [FAIL] %s" % failure)
	quit(0 if _failures.is_empty() else 1)


# ── 视图模型 ─────────────────────────────────────────────────────────────

func _view_model(model: Dictionary) -> DiplomacyViewModel:
	var vm := DiplomacyViewModel.new()
	vm.configure(model)
	return vm


## 登记了执行路线却没登记为可用的命令，玩家点击后只会得到 unsupported_command。
func _check_player_entry() -> void:
	var routes = load("res://scripts/game/player_controller/command_routes.gd")
	for id in routes.MILITARY_COMMANDS:
		_expect("player entry accepts %s" % id, routes.SUPPORTED_COMMANDS.has(id))


func _check_view_model() -> void:
	var vm := _view_model(_fixture_model())
	_expect("view model reports itself available", vm.available())
	var roster: Array = vm.roster()
	_expect("roster is ordered war, border, then others", roster.map(func(row): return int(row.id)) == [
		ENEMY_HANDLE, NEIGHBOUR_HANDLE, FAR_HANDLE])
	_expect("names come from Country", roster.map(func(row): return row.name) == ["赤原", "河洛", "沙州"])
	_expect("undiscovered and own countries stay out", vm.directory(HIDDEN_HANDLE).selected == ENEMY_HANDLE
		and not bool(vm.country_sheet(HIDDEN_HANDLE).ok) and not bool(vm.country_sheet(PLAYER_HANDLE).ok))
	_expect("roster colour matches the map", roster[1].color
		== preload("res://scripts/rendering/country_border_layer.gd").country_color(NEIGHBOUR_SLOT, PLAYER_SLOT, Color.WHITE))
	_expect("war is the first badge", String(roster[0].badges[0].icon) == "military.war.front")
	_expect("adjacency is not a relation badge", (roster[1].badges as Array).is_empty() and bool(roster[1].adjacent))
	var enemy: Dictionary = vm.country_sheet(ENEMY_HANDLE)
	_expect("belligerent offers peace, not war", int(enemy.peace_war_id) == WAR_ID and not bool(enemy.declare.enabled))
	for bar in vm.country_sheet(NEIGHBOUR_HANDLE).compare:
		_expect("comparison states a ratio, not a sum: %s" % bar.id, String(bar.total).begins_with("本国为其"))
	_expect("import rate is read from tax policy", int(enemy.import_bp) == 1000)
	_expect("no soldiers explains itself", String(_view_model(_fixture_model(0)).country_sheet(NEIGHBOUR_HANDLE)
		.declare.reason).contains("无兵可战"))
	var militia_model := _fixture_model(0)
	(militia_model.military.snapshot as Dictionary)["can_declare_force"] = true
	_expect("standby militia corps enables declare", bool(_view_model(militia_model)
		.country_sheet(NEIGHBOUR_HANDLE).declare.enabled))
	var blocked_model := _fixture_model(0)
	(blocked_model.military.snapshot as Dictionary)["can_declare_force"] = false
	_expect("disabled force blocks declare", String(_view_model(blocked_model)
		.country_sheet(NEIGHBOUR_HANDLE).declare.reason).contains("无兵可战"))


## 宣战资格由后台给出；界面必须原样显示原因和日期。
func _check_war_barriers() -> void:
	var projection := func(code: String, until: int) -> Dictionary:
		return _view_model(set_relation(_fixture_model(), NEIGHBOUR_SLOT, 5,
			{"war_reason": code, "war_blocked_until": until})).country_sheet(NEIGHBOUR_HANDLE).declare
	for code in ["war_truce_active", "war_non_aggression_active", "war_breach_cooldown", "war_alliance_cooldown"]:
		var gate: Dictionary = projection.call(code, DAY + 100)
		_expect("%s blocks with its date" % code, not bool(gate.enabled)
			and String(gate.reason) == "%s，至 %s" % [DiplomacyText.reason(code), DiplomacyText.date(DAY + 100)])
	_expect("open-ended barrier has no date", String(projection.call("war_allies", -1).reason) == DiplomacyText.reason("war_allies"))
	_expect("no barrier allows war", bool(projection.call("", -1).enabled))


func _check_treaty_states() -> void:
	var state := func(id: String, extra: Dictionary, pending := {}, refused := {}) -> Dictionary:
		for row in DiplomacyProjection.treaties(relation(1, 5, extra), DAY, pending, refused):
			if row.id == id:
				return row
		return {}
	_expect("willing", state.call("non_aggression", {}).state == "willing" and state.call("non_aggression", {}).enabled)
	var short: Dictionary = state.call("alliance", {})
	_expect("unwilling says how far", short.state == "unwilling" and short.note.contains("还差 20 点") and short.action == "不可签署" and not short.enabled)
	_expect("pending cannot be sent twice", state.call("alliance", {}, {"alliance": true}).state == "pending")
	_expect("refusal is remembered", String(state.call("alliance", {}, {}, {"alliance": true}).note).begins_with("对方已拒绝"))
	var active: Dictionary = state.call("non_aggression", {"non_aggression": true, "non_aggression_until": DAY + 9})
	_expect("active pact shows its end", active.state == "active" and active.danger
		and String(active.note).contains(DiplomacyText.date(DAY + 9)))
	_expect("cooldown shows when to ask again", String(state.call("non_aggression", {"nap_cooldown_until": DAY + 7,
		"accept_non_aggression": {"reason": "recent_breach"}}).note).contains(DiplomacyText.date(DAY + 7)))
	_expect("hard blocks name the condition", state.call("alliance",
		{"accept_alliance": {"reason": "embargo_active"}}).note == "须先解除禁运")
	var renew: Dictionary = state.call("non_aggression", {"non_aggression": true, "non_aggression_until": DAY + 80, "accept_non_aggression": {"renew": true, "negotiable": true, "accepted": true}})
	_expect("a pact near its end offers renewal instead of a breach", renew.action == "续签" and not renew.danger and renew.renew)
	var priced := {"treasury": 500000, "accept_alliance": {"accepted": false, "score": -20, "threshold": 0,
		"reason": "opinion_too_low", "negotiable": true, "cash_to_balance": 420000, "factors": {}}}
	var deal: Dictionary = state.call("alliance", priced)
	_expect("money that closes the gap is quoted", deal.action == "谈判" and deal.enabled and int(deal.cash_to_balance) == 420000
		and String(deal.note).contains("建议补足") and String(deal.note).contains("42"))
	priced.treasury = 100000
	_expect("a poor treasury still allows other items", state.call("alliance", priced).enabled
		and state.call("alliance", priced).note.contains("其他筹码"))
	_expect("pending trade blocks duplicate treaty actions", not state.call("alliance", priced, {"trade_deal": true}).enabled)
	for kind in [1, 2, 3, 4, 6, 7, 8, 9, 10, 11, 12, 13]:
		for ours in [true, false]:
			var line := DiplomacyText.history({"kind": kind, "detail": 1, "ours": ours, "day": 3, "value": 70000})
			_expect("history kind %d reads as a sentence" % kind, line.length() > 8 and not line.contains("%s"))
	var ordered := DiplomacyProjection.attitude(relation(1, 5)).factors as Array
	_expect("largest cause first, zero causes hidden", ordered[0].code == "border_friction"
		and not ordered.any(func(row): return row.delta == 0))


func _check_trade() -> void:
	var trade := func(extra: Dictionary, rate := 1000) -> Dictionary: return DiplomacyProjection.trade(relation(1, 0, extra), rate)
	_expect("normal trade shows the real rate", trade.call({}).stance == "normal" and trade.call({}).effect == "进口税 10%")
	_expect("favour shows before and after", trade.call({"tariff_default_bp": 5000}).effect == "进口税 10% 调为 5%")
	_expect("zero tax says the lever does nothing", String(trade.call({"tariff_default_bp": 5000}, 0).effect).contains("无效"))
	_expect("old rates stay custom", trade.call({"tariff_default_bp": 12500}).stance == "custom")
	_expect("embargo wins", trade.call({"embargo_by_us": true}).stance == "embargo")
	_expect("their policy is shown", trade.call({}).theirs == "restrict")


## 原生新增一个原因代码而忘了写中文，这里会失败。
func _check_text_covers_native_codes() -> void:
	var repo := ProjectSettings.globalize_path("res://").path_join("../../gdext/src")
	if not DirAccess.dir_exists_absolute(repo):
		repo = "D:/Godot/ProjectKeynes/Project.Keynes/gdext/src"
	var types := FileAccess.get_file_as_string(repo.path_join("diplomacy_types.h"))
	var rules := FileAccess.get_file_as_string(repo.path_join("military_core_diplomacy.cpp"))
	var views := FileAccess.get_file_as_string(repo.path_join("world_ext_military_section_diplomacy_views.inc"))
	_expect("native sources are readable", not types.is_empty() and not rules.is_empty() and not views.is_empty())
	var check := func(source: String, pattern: String, labels: Dictionary, minimum: int) -> void:
		var found := RegEx.create_from_string(pattern).search_all(source)
		_expect("%d native codes found for %s" % [found.size(), pattern], found.size() >= minimum)
		for hit in found:
			_expect("text for %s" % hit.get_string(1), labels.has(hit.get_string(1)))
	var proposals := FileAccess.get_file_as_string(repo.path_join("military_core_diplomacy_proposals.cpp"))
	var orders := FileAccess.get_file_as_string(repo.path_join("military_core_diplomacy_commands.cpp"))
	check.call(proposals, 'return "([a-z_]+)"', DiplomacyText.REASON, 7)
	for source in [proposals, orders]:
		for hit in RegEx.create_from_string('"((?:gift|deal|diplomacy)_[a-z_]+)"').search_all(source):
			var code: String = hit.get_string(1)
			_expect("player message for %s" % code, load("res://scripts/game/player_controller/military.gd")
				.command_rejection_message(code) != "无法执行该军事指令。")
	check.call(types, 'return "(war_[a-z_]+)"', DiplomacyText.REASON.merged({"war_declaration_rejected": ""}), 7)
	check.call(rules, 'add\\("([a-z_]+)"', DiplomacyText.ACCEPTANCE, 6)
	check.call(views, 'breakdown\\["([a-z_]+)"\\]', DiplomacyText.OPINION, 9)


# ── 工作区 ───────────────────────────────────────────────────────────────

func _mount(size := Vector2(1040, 500), model: Dictionary = {}) -> Dictionary:
	var host := _theme_host()
	host.size = size
	var workspace := (load(SCENE) as PackedScene).instantiate() as DiplomacyWorkspace
	host.add_child(workspace)
	var controller := FakeController.new()
	workspace.set_player_controller(controller)
	await process_frame
	workspace.set_model(model if not model.is_empty() else _fixture_model())
	await process_frame
	await process_frame
	return {"host": host, "ws": workspace, "controller": controller}


func _check_workspace() -> void:
	var mounted: Dictionary = await _mount()
	var ws: DiplomacyWorkspace = mounted.ws
	_expect("first country is selected and focused", ws.selected_country() == ENEMY_HANDLE
		and root.gui_get_focus_owner() == ws._rows_by_id[ENEMY_HANDLE])
	_expect("belligerent swaps treaties for peace", ws._peace_button.visible and not ws._declare_button.visible
		and not ws._treaty_rows.visible and ws._war_button.visible)
	ws.select_country(NEIGHBOUR_HANDLE)
	await process_frame
	await process_frame
	_expect("peaceful neighbour shows treaties and war", ws._treaty_rows.visible and ws._declare_button.visible
		and not ws._peace_button.visible and (ws.get_node("%SheetTitle") as Label).text == "河洛")
	var sheet_scroll := ws.get_node("%SheetScroll") as ScrollContainer
	var bottom: float = ws._declare_button.get_global_rect().end.y
	_expect("every main action is above the fold (%.0f <= %.0f)" % [bottom, sheet_scroll.get_global_rect().end.y],
		bottom <= sheet_scroll.get_global_rect().end.y + 0.5)

	var nodes := _count_nodes(ws)
	var focus: Control = ws._treaty_rows.get_child(1).action_button()
	focus.grab_focus()
	var refreshed := _fixture_model()
	ws.refresh_model(refreshed)
	await create_timer(0.30).timeout
	_expect("daily refresh keeps nodes, selection and focus", _count_nodes(ws) == nodes
		and ws.selected_country() == NEIGHBOUR_HANDLE and root.gui_get_focus_owner() == focus)

	ws.set_filter("hostile")
	_expect("hostile filter", ws.visible_country_ids() == [ENEMY_HANDLE])
	ws.set_filter("border")
	_expect("border filter", ws.visible_country_ids() == [ENEMY_HANDLE, NEIGHBOUR_HANDLE])
	ws.set_filter("treaty")
	_expect("empty filter explains itself", ws.visible_country_ids().is_empty() and (ws.get_node("%RosterEmpty") as Label).visible)
	ws.set_filter("all")

	# Header KPIs: era, GDP, population, soldiers, technology, cash.
	var kpi_strip := ws.get_node("%KpiStrip") as GridContainer
	_expect("header displays 6 KPIs including era, GDP and population", kpi_strip.get_child_count() == 6
		and (kpi_strip.get_child(0).get_node("Value") as Label).text == "王国"
		and (kpi_strip.get_child(1).get_node("Value") as Label).text != "—"
		and (kpi_strip.get_child(2).get_node("Value") as Label).text != "—")

	# Market prices tab: cheapest (import) vs priciest (export) vs player prices.
	ws.select_tab("market")
	await process_frame
	var intel: Dictionary = ws.view_model().market_intel(NEIGHBOUR_HANDLE)
	_expect("market intel compares against player prices", bool(intel.ok) and bool(intel.has_player_compare)
		and String((intel.cheapest as Array)[0].id) == "iron"
		and String((intel.priciest as Array)[0].id) == "silk")
	var pt: Dictionary = intel.get("partner_trade", {}) as Dictionary
	_expect("market intel includes bilateral partner trade volume", bool(pt.get("available", false))
		and int(pt.get("order_count", 0)) == 6 and int(pt.get("cumulative_order_count", 0)) == 42)
	var details_btn: Button = ws.get_node("%MarketPrices").bilateral_details_button()
	_expect("bilateral trade details button opens goods popup", details_btn != null)
	if details_btn != null:
		details_btn.pressed.emit()
		_expect("bilateral trade goods popup shows exports and imports", ws._bilateral_trade_popup.visible
			and ws._bilateral_trade_popup.export_row_count() == 1
			and ws._bilateral_trade_popup.import_row_count() == 1)
		var popup = ws._bilateral_trade_popup
		_expect("recent dispatches show both directions, newest first", popup._recent_pool.size() == 2
			and popup._recent_pool[0].name.text == "进口 · 铁矿"
			and popup._recent_pool[0].val.text == UITokens.format_compact_number_cn(48.0, 2)
			and popup._recent_pool[1].name.text == "出口 · 粮食")
		_expect("recent rows end at tariff and summaries retain order counts", popup._recent_pool[0].row.get_child(-1) == popup._recent_pool[0].tax
			and popup._export_pool[0].orders.visible and popup._import_pool[0].orders.visible)
		popup.refresh_details({"ok": false})
		_expect("unavailable snapshot keeps recent rows", popup._recent_pool.size() == 2
			and popup._recent_pool[0].row.visible)
		ws._refresh_now()
		_expect("repeat refresh keeps one copy of each dispatch", popup._recent_pool.size() == 2
			and popup._recent_pool[1].row.visible)
		refreshed.diplomacy.economy_facade.latest_day = 15
		refreshed.diplomacy.economy_facade.latest_value = 530000
		var first_row: Control = popup._recent_pool[0].row
		ws._refresh_now()
		_expect("new dispatch updates the existing row in place", popup._recent_pool[0].row == first_row
			and popup._recent_pool[0].val.text == UITokens.format_compact_number_cn(53.0, 2))
		_expect("back closes bilateral trade goods popup", ws.pop_mobile_subview() and not ws._bilateral_trade_popup.visible)
	var market_panel = ws.get_node("%MarketPrices")
	market_panel.set_sort("price")
	_expect("market table sorts by price descending", (market_panel.visible_good_ids() as Array)[0] == "silk")
	market_panel.set_sort("diff")

	# Power & history tab: GDP, population, territory, soldiers comparison bars.
	ws.select_tab("power")
	await process_frame
	_expect("power tab shows GDP and population bars", (ws.get_node("%GdpBar") as Control).visible
		and (ws.get_node("%PopulationBar") as Control).visible)
	ws.select_tab("diplomacy")

	# Roster sorts by GDP and population.
	ws.set_sort("gdp")
	_expect("roster sorts by GDP descending", ws.visible_country_ids()[0] == ENEMY_HANDLE)
	ws.set_sort("population")
	_expect("roster sorts by population descending", ws.visible_country_ids()[0] == ENEMY_HANDLE)
	ws.set_sort("relation")

	# Trade agreement icon resolves (not '?').
	_expect("trade agreement icon alias resolves", IconCatalog.resolve_semantic(&"diplomacy.trade_favour") != &"system.unknown")

	var got: Array = []
	ws.peace_negotiation_requested.connect(func(id: int) -> void: got.append(["peace", id]))
	ws.war_details_requested.connect(func(id: int) -> void: got.append(["war", id]))
	ws.locate_cell_requested.connect(func(cell: int) -> void: got.append(["cell", cell]))
	var pause_events: Array = []
	ws.trade_session_pause_changed.connect(func(active: bool) -> void: pause_events.append(active))
	var modal_layer := Control.new()
	modal_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mounted.host.add_child(modal_layer)
	ws.mount_trade_table_in(modal_layer)
	_expect("trade table mounts into full-screen modal layer", ws._trade_table.get_parent() == modal_layer)
	ws._locate_button.pressed.emit()
	ws._trade_table_button.pressed.emit()
	_expect("trade table opens for peaceful neighbour", ws._trade_table != null and ws._trade_table.visible)
	_expect("trade table has full-screen backdrop dimmer", ws._trade_table._backdrop != null and ws._trade_table._backdrop.color.a > 0.5)
	_expect("opening trade table requests auto-pause", pause_events == [true])
	ws._trade_table._request_map_pick()
	_expect("map pick hides trade table without releasing pause", not ws._trade_table.visible and pause_events == [true])
	ws.apply_trade_map_pick(1, [_first_cell(NEIGHBOUR_SLOT)])
	_expect("trade map pick adds selected cell to items", ws._trade_table.current_items().size() == 1 and pause_events == [true])
	ws.pop_mobile_subview()
	_expect("back closes trade table and resumes clock", not ws._trade_table.visible and pause_events == [true, false])
	details_btn.pressed.emit()
	ws.select_country(ENEMY_HANDLE)
	_expect("switching countries closes the previous history", not ws._bilateral_trade_popup.visible)
	ws._peace_button.pressed.emit()
	ws._war_button.pressed.emit()
	_expect("locate, peace and war details leave the page", got == [["cell", _first_cell(NEIGHBOUR_SLOT)], ["peace", WAR_ID], ["war", WAR_ID]])
	mounted.host.queue_free()
	await process_frame


func _check_commands() -> void:
	var model := set_relation(_fixture_model(), FAR_SLOT, 40, {"alliance": true, "open_borders": true,
		"war_reason": "war_allies", "ally_slots": [NEIGHBOUR_SLOT], "attacking_ally_slots": [ENEMY_SLOT],
		"treaty_partners": {NEIGHBOUR_SLOT: [4, 2, 1], PLAYER_SLOT: [3, 1], ENEMY_SLOT: [5]}})
	var mounted: Dictionary = await _mount(Vector2(1040, 500), model)
	var ws: DiplomacyWorkspace = mounted.ws
	var sent: Array = mounted.controller.commands
	var last := func() -> Dictionary: return sent.back() if not sent.is_empty() else {}
	ws.select_country(NEIGHBOUR_HANDLE)
	var nap = ws._treaty_rows.get_child(1)
	nap.action_button().pressed.emit()
	_expect("harmless proposal goes straight out", last.call().get("id") == "diplomacy.non_aggression"
		and last.call().args == {"target": NEIGHBOUR_HANDLE, "enabled": true})
	_expect("a sent proposal waits for its answer", nap.action_button().disabled)
	ws.apply_command_settled(&"diplomacy.non_aggression", {"ok": false, "sequence": 999, "message": "旁人的回执"})
	_expect("another order's receipt does not release it", nap.action_button().disabled)
	ws.apply_command_settled(&"diplomacy.non_aggression", {"ok": false, "sequence": sent.size(), "message": "对方不愿签约，好感不足。"})
	_expect("refusal is explained and releases the button", (ws.get_node("%StatusLabel") as Label).text.contains("好感不足")
		and not nap.action_button().disabled)

	ws._declare_button.pressed.emit()
	_expect("war asks first", ws.get_node("%Confirm").visible and last.call().id != "military.war.declare")
	_expect("escape path closes the question", ws.pop_mobile_subview() and not ws.get_node("%Confirm").visible)
	ws._declare_button.pressed.emit()
	(ws.get_node("%ConfirmAccept") as Button).pressed.emit()
	_expect("confirmed war is sent once and waits", last.call().id == "military.war.declare" and ws._declare_button.disabled
		and ws._war_note.text.is_empty())
	ws.apply_command_settled(&"military.war.declare", {"ok": false, "message": "停战尚未到期"})
	_expect("refused war releases the button", not ws._declare_button.disabled)

	ws.select_tab("market")
	ws._trade.slider(1).value = -50.0
	ws._trade.slider(1).drag_ended.emit(true)
	_expect("import slider supports negative subsidy", last.call().id == "diplomacy.tariff_default"
		and last.call().args == {"target": NEIGHBOUR_HANDLE, "direction": 1, "mult_bp": -5000})
	ws.apply_command_settled(&"diplomacy.tariff_default", {"ok": true, "sequence": sent.size()})
	ws._trade.slider(2).value = 200.0
	ws._trade.slider(2).drag_ended.emit(true)
	_expect("export slider sends diplomacy.tariff_default (export)", last.call().id == "diplomacy.tariff_default"
		and last.call().args == {"target": NEIGHBOUR_HANDLE, "direction": 2, "mult_bp": 20000})
	ws.select_country(FAR_HANDLE)
	ws.select_tab("market")
	var count := sent.size()
	ws._trade.button("embargo").pressed.emit()
	_expect("embargoing an ally warns about the alliance", sent.size() == count
		and (ws.get_node("%ConfirmBody") as Label).text.contains("同盟随之解除"))
	(ws.get_node("%ConfirmCancel") as Button).pressed.emit()
	ws.select_tab("diplomacy")
	ws._treaty_rows.get_child(2).action_button().pressed.emit()
	_expect("leaving an alliance states the price", (ws.get_node("%ConfirmBody") as Label).text.contains("180 日"))
	(ws.get_node("%ConfirmAccept") as Button).pressed.emit()
	_expect("leaving is sent as disable", last.call().id == "diplomacy.alliance" and last.call().args.enabled == false)
	var paid := set_relation(_fixture_model(), NEIGHBOUR_SLOT, 5, {"treasury": 900000, "envoys": 1,
		"gift_costs": [10000, 30000, 80000], "gift_opinion": [3, 8, 18], "gift_reason": "",
		"history": [{"day": 400, "kind": 7, "detail": 8, "ours": true, "value": 30000}],
		"accept_alliance": {"accepted": false, "score": -20, "threshold": 0, "reason": "opinion_too_low",
			"negotiable": true, "cash_to_balance": 420000, "factors": {}}})
	ws.set_model(paid)
	ws.select_country(NEIGHBOUR_HANDLE)
	ws._treaty_rows.get_child(2).action_button().pressed.emit()
	var draft := [{"kind": "treaty", "side": 0, "treaty": 3}, {"kind": "cash", "side": 0, "amount": 42}]
	_expect("negotiating opens the editable table with the exact quote", ws.is_trade_table_open()
		and ws._trade_table.current_items() == draft and not ws.get_node("%Confirm").visible)
	ws._trade_table._add_cash(0, 1)
	draft[1].amount = 43
	ws._trade_table._submit_button.pressed.emit()
	_expect("only the edited bundle is sent", last.call().id == "diplomacy.propose_trade"
		and last.call().args == {"target": NEIGHBOUR_HANDLE, "items": draft})
	ws.apply_command_settled(&"diplomacy.propose_trade", {"ok": true, "sequence": sent.size()})
	ws._trade_table_button.pressed.emit()
	_expect("general trade starts empty after negotiation", ws._trade_table.current_items().is_empty())
	ws.close_trade_table()
	var restricted := set_relation(_fixture_model(), NEIGHBOUR_SLOT, 5, {"embargo_by_us": true,
		"embargo_by_them": true, "treasury": 0, "accept_trade_agreement": {"negotiable": true,
			"accepted": false, "lift_embargo": true, "cash_to_balance": 420000}})
	ws.set_model(restricted)
	ws.select_country(NEIGHBOUR_HANDLE)
	ws._treaty_rows.get_child(4).action_button().pressed.emit()
	_expect("trade agreement includes both embargo lifts even without enough cash", ws.is_trade_table_open()
		and ws._trade_table.current_items() == [{"kind": "treaty", "side": 0, "treaty": 5},
			{"kind": "lift_embargo", "side": 0}, {"kind": "lift_embargo", "side": 1},
			{"kind": "cash", "side": 0, "amount": 42}])
	ws.close_trade_table()
	ws.set_model(paid)
	ws.select_country(NEIGHBOUR_HANDLE)
	ws._gift_button.pressed.emit()
	(ws.get_node("%ConfirmChoices").get_child(1) as Button).pressed.emit()
	_expect("a gift is chosen by size", last.call().id == "diplomacy.send_gift" and last.call().args.tier == 1)
	ws.apply_command_settled(&"diplomacy.send_gift", {"ok": true, "sequence": sent.size()})
	var capped_gift := set_relation(_fixture_model(), NEIGHBOUR_SLOT, 5, {"treasury": 1200000, "envoys": 1,
		"gift_costs": [500000, 1000000, 1000000], "gift_opinion": [27, 30, 30], "gift_reason": ""})
	ws.set_model(capped_gift)
	ws.select_country(NEIGHBOUR_HANDLE)
	ws._gift_button.pressed.emit()
	var gift_b0 := ws.get_node("%ConfirmChoices").get_child(0) as Button
	var gift_b1 := ws.get_node("%ConfirmChoices").get_child(1) as Button
	var gift_b2 := ws.get_node("%ConfirmChoices").get_child(2) as Button
	_expect("redundant higher gift tier is disabled with explanation",
		not gift_b0.disabled and not gift_b1.disabled and gift_b2.disabled
		and gift_b2.text.contains("无提升") and gift_b2.tooltip_text.contains("无需更高档位"))
	(ws.get_node("%ConfirmCancel") as Button).pressed.emit()
	var short_gift := set_relation(_fixture_model(), NEIGHBOUR_SLOT, 5, {"treasury": 50000, "envoys": 1,
		"gift_costs": [10000, 30000, 80000], "gift_opinion": [4, 8, 15], "gift_reason": ""})
	ws.set_model(short_gift)
	ws.select_country(NEIGHBOUR_HANDLE)
	ws._gift_button.pressed.emit()
	_expect("unaffordable distinct gift tier keeps treasury tooltip",
		not gift_b0.disabled and not gift_b1.disabled and gift_b2.disabled and gift_b2.tooltip_text == "国库不足")
	(ws.get_node("%ConfirmCancel") as Button).pressed.emit()
	ws.set_model(paid)
	ws.select_country(NEIGHBOUR_HANDLE)
	ws.select_tab("power")
	_expect("dealings can be read back on power tab", (ws.get_node("%HistoryLabel") as Label).is_visible_in_tree()
		and (ws.get_node("%HistoryLabel") as Label).text.contains("送出 3 金币"))
	ws.select_tab("market")
	var iron_row: Button = ws.get_node("%MarketPrices").good_row_button("iron")
	_expect("market row is clickable to open tariff popup", iron_row != null)
	if iron_row != null:
		iron_row.pressed.emit()
		_expect("clicking a good opens secondary tariff popup", ws._good_tariff_popup.visible)
		ws._good_tariff_popup.slider_for(1).value = 200.0
		ws._good_tariff_popup.slider_for(1).drag_ended.emit(true)
		_expect("popup sets per-good import tariff", last.call().id == "diplomacy.tariff_good"
			and last.call().args == {"target": NEIGHBOUR_HANDLE, "good": 1, "direction": 1, "mult_bp": 20000})
		ws._good_tariff_popup.slider_for(2).value = -100.0
		ws._good_tariff_popup.slider_for(2).drag_ended.emit(true)
		_expect("popup sets per-good export subsidy independently", last.call().id == "diplomacy.tariff_good"
			and last.call().args == {"target": NEIGHBOUR_HANDLE, "good": 1, "direction": 2, "mult_bp": -10000})
		ws._good_tariff_popup.reset_button_for(1).pressed.emit()
		_expect("choosing default clears per-good import tariff", last.call().id == "diplomacy.tariff_good"
			and last.call().args == {"target": NEIGHBOUR_HANDLE, "good": 1, "direction": 1, "mult_bp": -1})
		_expect("back closes good tariff popup", ws.pop_mobile_subview() and not ws._good_tariff_popup.visible)
	ws.select_tab("diplomacy")
	var asked := [0]
	ws.envoy_requested.connect(func() -> void: asked[0] += 1)
	ws._envoy_button.pressed.emit()
	_expect("a waiting envoy is announced and opens", ws._envoy_button.visible and asked[0] == 1)
	ws.set_model(model)
	ws.select_country(FAR_HANDLE)
	_expect("war note names the barrier", ws._war_note.text == DiplomacyText.reason("war_allies"))
	_expect("likely defenders are named", DiplomacyWorkspace.Commands.war_lines(ws.sheet())[1].contains("河洛"))
	_expect("five treaty groups list all signatories and count each country once",
		ws.get_node("%PartnerTitle").text == "条约国 · 3" and ws.get_node("%PartnerList").is_visible_in_tree()
		and ws.get_node("%PartnerList").text == "开放边境：青川（我国）、河洛\n互不侵犯：河洛\n同盟：青川（我国）\n防御协定：河洛\n互惠通商：赤原")
	var payload := preload("res://scripts/ui/game_ui/war_declaration_routes.gd").build_attacker_payload(
		ws.view_model(), ws.sheet(), FAR_HANDLE)
	_expect("ceremony names published partners by side", payload.support_lines == PackedStringArray([
		"可能为对方参战（1 国）：河洛", "可能为我方参战（1 国）：赤原"]))
	ws.select_country(NEIGHBOUR_HANDLE)
	_expect("switching dossiers clears partners when unpublished", not ws.get_node("%PartnerTitle").visible
		and ws.get_node("%PartnerList").text.is_empty())
	_finished.append("commands")
	mounted.host.queue_free()
	await process_frame


func _check_narrow() -> void:
	var model := set_relation(_fixture_model(), NEIGHBOUR_SLOT, 5, {"treaty_partners": {}})
	var mounted: Dictionary = await _mount(Vector2(560, 900), model)
	var ws: DiplomacyWorkspace = mounted.ws
	var shade := ws.get_node("%Shade") as Control
	_expect("diplomacy shade stays below later event modals", shade.z_index == 0 and shade.is_greater_than(ws.get_node("Root")))
	for popup: Control in [ws.get_node("%Confirm"), ws._good_tariff_popup, ws._bilateral_trade_popup, ws._trade_table]:
		_expect("%s draws above its shade without outranking later event modals" % popup.name,
			popup.z_index == shade.z_index and popup.is_greater_than(shade))
	_expect("narrow starts on the roster", ws.get_node("%RosterCard").visible and not ws.get_node("%SheetCard").visible)
	(ws._rows_by_id[NEIGHBOUR_HANDLE] as Button).pressed.emit()
	await process_frame
	_expect("tapping a country opens its file", ws.has_mobile_subview() and ws.get_node("%SheetCard").visible
		and not ws.get_node("%RosterCard").visible and ws.selected_country() == NEIGHBOUR_HANDLE)
	_expect("trade tariff grid folds to one column on narrow", (ws.get_node("%TariffGrid") as GridContainer).columns == 1)
	_expect("published empty list is explicit on narrow screens", ws.get_node("%PartnerTitle").text == "暂无条约国"
		and ws.get_node("%PartnerTitle").is_visible_in_tree() and not ws.get_node("%PartnerList").visible)
	_expect("back returns to the roster", ws.pop_mobile_subview() and ws.get_node("%RosterCard").visible)
	_finished.append("narrow")
	mounted.host.queue_free()
	await process_frame


func _check_trade_portrait() -> void:
	var model := set_relation(_fixture_model(), NEIGHBOUR_SLOT, 5, {
		"treasury": 90000000, "envoys": 1, "embargo_by_us": true, "embargo_by_them": true,
		"tariff_default_bp": 15000, "their_tariff_default_bp": 15000,
		"gift_costs": [1200000, 3600000, 9600000], "gift_opinion": [4, 8, 18], "gift_reason": "",
		"accept_alliance": {"accepted": false, "score": -20, "threshold": 0, "reason": "opinion_too_low",
			"negotiable": true, "cash_to_balance": 4200000, "factors": {}},
	})
	var sizes := [
		Vector2(360, 780), Vector2(480, 800), Vector2(540, 960),
		Vector2(720, 1600), Vector2(800, 1600), Vector2(960, 1600),
		Vector2(844, 390), Vector2(1280, 720),
	]
	for vp_v in sizes:
		var vp: Vector2 = vp_v
		root.size = Vector2i(int(vp.x), int(vp.y))
		var mounted: Dictionary = await _mount(vp, model)
		var ws: DiplomacyWorkspace = mounted.ws
		var host: Control = mounted.host
		var modal_layer := Control.new()
		modal_layer.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		modal_layer.size = vp
		host.add_child(modal_layer)
		ws.mount_trade_table_in(modal_layer)
		ws.select_country(NEIGHBOUR_HANDLE)
		await process_frame
		await process_frame
		var tag := "%dx%d" % [int(vp.x), int(vp.y)]

		# 1. 双边交易桌（全部四个页签 + 双方筹码 + 补足配平按钮）
		ws._open_trade_table([
			{"kind": "treaty", "side": 0, "treaty": 3},
			{"kind": "cell", "side": 1, "cell": _first_cell(NEIGHBOUR_SLOT)},
		], 4200000)
		var table = ws._trade_table
		table._our_cells = [{"cell": 0, "name": "青川北境重镇", "district": "首都直辖区", "buyer_value": 120}]
		table._their_cells = [{"cell": 16, "name": "河洛东岸良港", "district": "东海行省", "owner_value": 140}]
		table._last_eval = {"valid": true, "accepted": false, "give_value": 100, "want_value": 240,
			"required_ratio_bp": 11500, "net_score": -176, "reason": "opinion_too_low",
			"cash_to_balance": 4200000, "items": [{"value": 100}, {"value": 140}]}
		for tab_id in ["cash", "cells", "treaties", "policy"]:
			table._select_tab(tab_id)
			table._refresh_trade()
			await process_frame
			await process_frame
			var cr: Rect2 = table._card.get_global_rect()
			_expect("trade table(%s/%s) fits viewport %s (table=%s)" % [tag, tab_id, cr, table.size],
				cr.position.x >= -1.5 and cr.end.x <= vp.x + 1.5
				and cr.position.y >= -1.5 and cr.end.y <= vp.y + 1.5)
			var overflow_btn := ""
			for node in table._card.find_children("*", "Button", true, false):
				var b := node as Button
				if b.is_visible_in_tree() and b.get_global_rect().end.x > cr.end.x + 1.5:
					overflow_btn = b.text
					break
			_expect("trade table(%s/%s) buttons fit inside card (%s)" % [tag, tab_id, overflow_btn],
				overflow_btn.is_empty())
		var expect_compact := vp.x <= 720.0
		_expect("trade table(%s) responsive stack mode=%s (got c=%s o=%s f=%s p=%s sz=%s)" % [
			tag, str(expect_compact), str(table._compact_layout), str(table._offer_columns.vertical),
			str(table._footer_box.vertical), str(table._palette_bar.vertical), str(table.size)],
			table._compact_layout == expect_compact
			and table._offer_columns.vertical == expect_compact
			and table._footer_box.vertical == expect_compact
			and table._palette_bar.vertical == expect_compact)
		table.close()

		# 2. 市场与物价工具栏、双边往来明细弹窗、单品关税弹窗
		if vp.x <= 720.0 or vp.x == 1280.0 or vp.y < 540.0:
			ws.select_tab("market")
			ws._detail_open = true
			ws._apply_layout()
			await process_frame
			await process_frame
			var mp = ws.get_node("%MarketPrices")
			var mr: Rect2 = mp.get_global_rect()
			var mp_overflow := ""
			for node in mp._toolbar.find_children("*", "Control", true, false):
				var c := node as Control
				if c is Button and c.is_visible_in_tree() and c.get_global_rect().end.x > mr.end.x + 2.0:
					mp_overflow = (c as Button).text
					break
			_expect("market toolbar(%s) fits inside panel (%s)" % [tag, mp_overflow], mp_overflow.is_empty())

			var details_btn: Button = mp.bilateral_details_button()
			if details_btn != null:
				details_btn.pressed.emit()
				await process_frame
				await process_frame
				var br: Rect2 = ws._bilateral_trade_popup.get_global_rect()
				_expect("bilateral popup(%s) fits viewport %s (host=%s)" % [tag, br, ws.size],
					br.position.x >= -1.5 and br.end.x <= vp.x + 1.5
					and br.position.y >= -1.5 and br.end.y <= vp.y + 1.5)
				ws._bilateral_trade_popup.close()

			var iron_btn: Button = mp.good_row_button("iron")
			if iron_btn != null:
				iron_btn.pressed.emit()
				await process_frame
				await process_frame
				var gr: Rect2 = ws._good_tariff_popup.get_global_rect()
				_expect("good tariff popup(%s) fits viewport %s (host=%s)" % [tag, gr, ws.size],
					gr.position.x >= -1.5 and gr.end.x <= vp.x + 1.5
					and gr.position.y >= -1.5 and gr.end.y <= vp.y + 1.5)
				ws._good_tariff_popup.close()

		# 3. 确认弹窗（先测首次打开的多行换行 ask，防止 autowrap 宽度为 1px 时纵向暴涨）
		if vp == Vector2(1280, 720):
			ws._confirm.ask("与远国缔结防御协定？", PackedStringArray([
				"任一方遭到宣战时，另一方会被请求防守参战。",
				"主动出征不触发求援。",
				"拒绝防守求援或毁约将损及外交信誉。"]),
				"提议", false, ws._gift_button, Callable())
			await process_frame
			await process_frame
			var ar: Rect2 = ws._confirm.get_global_rect()
			var tr: Rect2 = (ws.get_node("%ConfirmTitle") as Control).get_global_rect()
			var br_btn: Rect2 = (ws.get_node("%ConfirmAccept") as Control).get_global_rect()
			_expect("confirm ask popup(%s) stays compact inside viewport %s (title=%s accept=%s)" % [tag, ar, tr, br_btn],
				ar.position.x >= -1.5 and ar.end.x <= vp.x + 1.5
				and ar.position.y >= -1.5 and ar.end.y <= vp.y + 1.5
				and ar.size.y <= 360.0
				and tr.position.y >= -1.5 and br_btn.end.y <= vp.y + 1.5)
			ws._confirm.close()

		# 4. 送礼弹窗
		if vp.x <= 540.0:
			ws._gift_button.pressed.emit()
			await process_frame
			await process_frame
			var cf: Rect2 = ws._confirm.get_global_rect()
			_expect("confirm gift popup(%s) fits viewport %s (host=%s)" % [tag, cf, ws.size],
				cf.position.x >= -1.5 and cf.end.x <= vp.x + 1.5
				and cf.position.y >= -1.5 and cf.end.y <= vp.y + 1.5)
			ws._confirm.close()

		mounted.host.queue_free()
		await process_frame
	root.size = Vector2i(1280, 720)
	_finished.append("trade_portrait")


# ── fixture ──────────────────────────────────────────────────────────────

static func _fixture_model(player_soldiers: int = 1200) -> Dictionary:
	var map := FakeMap.new()
	var country := FakeCountryFacade.new()
	var military := FakeMilitaryFacade.new()
	var economy := FakeEconomyFacade.new()
	var generator := FakeGenerator.new(map, economy)
	var snapshot := {
		"ok": true,
		"country_slot": PLAYER_SLOT,
		"country_handle": PLAYER_HANDLE,
		"soldiers_total": player_soldiers,
		"soldiers_militia": 200,
		"soldiers_trained": maxi(0, player_soldiers - 200),
		"soldiers_in_armies": 900,
		"post_count": 2,
		"barracks": [],
		"diplomacy": {ENEMY_SLOT: relation(ENEMY_HANDLE, -85, {"war_reason": "war_already_active"}),
			NEIGHBOUR_SLOT: relation(NEIGHBOUR_HANDLE, 5), FAR_SLOT: relation(FAR_HANDLE, -12)},
		"wars_active": 1,
		"wars": [{
			"war_id": WAR_ID,
			"attacker_slot": PLAYER_SLOT,
			"defender_slot": ENEMY_SLOT,
			"start_day": 351,
			"score_q16": 27 * Q16,  # Native war_score is signed points in Q16, not a percentage.
			"attacker_losses": 2140,
			"defender_losses": 3980,
			"fully_occupied": false,
		}],
		"front_edge_keys": PackedInt32Array([4 * 6, 4 * 6 + 1]),
		"front_edge_progress": PackedByteArray([200, 255]),
	}
	return {
		"available": true,
		"country_handle": PLAYER_HANDLE,
		"country_name": "青川",
		"territory_count": 20,
		"current_day": DAY,
		"generator": generator,
		"country_facade": country,
		"good_ids": PackedStringArray(),
		"military": {
			"available": true,
			"facade": military,
			"country_handle": PLAYER_HANDLE,
			"country_handles": {ENEMY_SLOT: ENEMY_HANDLE, NEIGHBOUR_SLOT: NEIGHBOUR_HANDLE,
				FAR_SLOT: FAR_HANDLE, HIDDEN_SLOT: HIDDEN_HANDLE},
			"snapshot": snapshot,
			"armies": [],
			"catalog": {"ok": true, "units": [], "categories": []},
			"researched_tech_ids": PackedStringArray(),
			"tech_gate_known": false,
			"generator": generator,
		},
		"diplomacy": {
			"available": true,
			"reason": "",
			"generator": generator,
			"country_facade": country,
			"military_facade": military,
			"economy_facade": economy,
			"country_handle": PLAYER_HANDLE,
			"day": DAY,
			"military_available": true,
			"military_reason": "",
		},
	}


class FakeMap:
	var country_slot_arr := PackedInt32Array(OWNERS)
	var visible_arr := PackedByteArray()
	var explored_arr := PackedByteArray()
	var fog_solved := true
	var vision_revision := 3

	func _init() -> void:
		visible_arr.resize(CELLS)
		explored_arr.resize(CELLS)
		for cell in range(CELLS):
			visible_arr[cell] = 1 if cell < 16 else 0
			explored_arr[cell] = 0 if cell >= 36 else 1

	## 5 行 × 8 列 odd-r 偏移。fixture 不做东西向环绕：接壤判定才是可读的
	## 「隔着谁」而不是「刚好在接缝上」。
	func neighbor_indices_packed() -> PackedInt32Array:
		var out := PackedInt32Array()
		out.resize(CELLS * 6)
		for cell in range(CELLS):
			var row := cell / WIDTH
			var column := cell % WIDTH
			var odd := 1 if (row & 1) == 1 else 0
			var offsets := [Vector2i(1, 0), Vector2i(odd, -1), Vector2i(odd - 1, -1),
				Vector2i(odd - 1, 0), Vector2i(-1, 1), Vector2i(0, 1)]
			for direction in range(6):
				var delta: Vector2i = offsets[direction]
				var next_row := row + delta.y
				var next_col := column + delta.x
				if next_row < 0 or next_row >= ROWS or next_col < 0 or next_col >= WIDTH:
					out[cell * 6 + direction] = -1
					continue
				out[cell * 6 + direction] = next_row * WIDTH + next_col
		return out


class FakeGenerator:
	var _map
	var _economy

	func _init(map, economy = null) -> void:
		_map = map
		_economy = economy

	func current_map():
		return _map

	func get_country_facade():
		return FakeCountryFacade.new()

	func get_military_facade():
		return null

	func get_economy_facade():
		return _economy

	func region_name_for_cell(_cell: int) -> String:
		return "青阳"


class FakeEconomyFacade:
	var latest_day := 12
	var latest_value := 480000

	func country_economy_overview(handle: int, view: String = "summary",
			_scope_cell: int = -1, _filter_id: int = -1, _offset: int = 0, _limit: int = 0) -> Dictionary:
		if view == "summary":
			var pop := 18000 if handle == PLAYER_HANDLE else (32000 if handle == ENEMY_HANDLE else (12000 if handle == NEIGHBOUR_HANDLE else 6000))
			var rev := 140000 if handle == PLAYER_HANDLE else (260000 if handle == ENEMY_HANDLE else (95000 if handle == NEIGHBOUR_HANDLE else 42000))
			return {
				"ok": true,
				"population": pop,
				"revenue_per_day": rev,
				"input_cost_per_day": int(rev * 0.35),
				"maintenance_per_day": int(rev * 0.1),
				"consumer_price_index_valid": true,
				"consumer_price_index_q16": int(1.06 * Q16),
				"producer_price_index_valid": true,
				"producer_price_index_q16": int(0.96 * Q16),
			}
		if view == "goods":
			var is_player := handle == PLAYER_HANDLE
			return {
				"ok": true,
				"goods_scale": 10000,
				"good_indices": PackedInt32Array([0, 1, 2]),
				"good_stable_ids": PackedStringArray(["grain", "iron", "silk"]),
				"good_display_names": PackedStringArray(["粮食", "铁矿", "丝绸"]),
				"price": PackedInt32Array([20000, 50000, 80000] if is_player else [21000, 30000, 128000]),
				"cost_anchor_price": PackedInt32Array([20000, 45000, 75000]),
				"shortage_q16": PackedInt32Array([0, 0, int(0.45 * Q16)]),
				"stock": PackedInt64Array([500000, 900000, 12000]),
				"local_net_supply": PackedInt64Array([10000, 40000, -15000]),
				"demand_ema": PackedInt64Array([80000, 50000, 60000]),
				"offered_supply_ema": PackedInt64Array([90000, 90000, 45000]),
			}
		return {"ok": false}

	func country_trade_snapshot(_handle: int, view: String = "summary",
			_offset: int = 0, _limit: int = 32) -> Dictionary:
		if view == "partners":
			return {
				"ok": true,
				"has_more": false,
				"partners": PackedInt32Array([NEIGHBOUR_SLOT]),
				"partner_handles": PackedInt64Array([NEIGHBOUR_HANDLE]),
				"import_base": PackedInt64Array([480000]),
				"export_base": PackedInt64Array([820000]),
				"order_count": PackedInt64Array([6]),
				"cumulative_import_base": PackedInt64Array([3100000]),
				"cumulative_export_base": PackedInt64Array([5400000]),
				"cumulative_order_count": PackedInt64Array([42]),
			}
		if view == "partner_goods":
			return {
				"ok": true,
				"goods_scale": 10000,
				"goods": PackedInt32Array([0, 1]),
				"good_stable_ids": PackedStringArray(["grain", "iron"]),
				"good_display_names": PackedStringArray(["粮食", "铁矿"]),
				"recent_good_stable_ids": PackedStringArray(["iron", "grain"]),
				"recent_good_display_names": PackedStringArray(["铁矿", "粮食"]),
				"recent_days": PackedInt64Array([latest_day, 10]),
				"recent_directions": PackedInt32Array([-1, 1]),
				"recent_quantity": PackedInt64Array([150000, 240000]),
				"recent_base": PackedInt64Array([latest_value, 820000]),
				"recent_tariff": PackedInt64Array([48000, -41000]),
				"export_quantity": PackedInt64Array([240000, 0]),
				"import_quantity": PackedInt64Array([0, 150000]),
				"export_base": PackedInt64Array([820000, 0]),
				"import_base": PackedInt64Array([0, 480000]),
				"export_tariff": PackedInt64Array([-41000, 0]),
				"import_tariff": PackedInt64Array([0, 48000]),
				"export_orders": PackedInt32Array([4, 0]),
				"import_orders": PackedInt32Array([0, 2]),
			}
		return {"ok": false}


class FakeCountryFacade:
	func report() -> Dictionary:
		return {"generation": 5, "last_committed_day": DAY}

	func cell_summary(cell: int) -> Dictionary:
		if cell < 0 or cell >= CELLS:
			return {}
		var slot := int(OWNERS[cell])
		return {
			"ok": true,
			"owned": slot >= 0,
			"cell": cell,
			"country_slot": slot,
			"country_handle": int(HANDLES.get(slot, 0)),
			"country_name": String(NAMES.get(slot, "无主之地")),
			"territory_count": _cells_of(slot),
			"technology_count": 9,
			"cash": 12340000,
		}

	func current_era_index(_handle: int) -> int:
		return 2

	func tax_policy_snapshot(_handle: int) -> Dictionary:
		return {"default_rates_basis_points": PackedInt32Array([500, 500, 500, 1000, 0]),
			"default_assessment_modes": PackedInt32Array([0, 0, 0, 0, 0])}

	func snapshot(handle: int) -> Dictionary:
		return {"ok": true, "country_handle": handle, "country_name": _name_for(handle)}

	func _cells_of(slot: int) -> int:
		var total := 0
		for value in OWNERS:
			if int(value) == slot:
				total += 1
		return total

	func _name_for(handle: int) -> String:
		for slot in HANDLES:
			if int(HANDLES[slot]) == handle:
				return String(NAMES.get(slot, ""))
		return ""


class FakeMilitaryFacade:
	func evaluate_diplomacy_trade(_from: int, _to: int, items: Array) -> Dictionary:
		return {"ok": true, "valid": not items.is_empty(), "accepted": true, "items": []}

	func country_snapshot(handle: int) -> Dictionary:
		var enemy := handle == ENEMY_HANDLE
		return {
			"ok": true,
			"country_handle": handle,
			"soldiers_total": 4200 if enemy else 900,
			"post_count": 3 if enemy else 1,
			"barracks": [{"cell": 4}, {"cell": 5}, {"cell": 12}] if enemy else [{"cell": 5}],
			"wars_active": 1 if enemy else 0,
		}

	func armies(handle: int) -> Array:
		return [{}, {}] if handle == ENEMY_HANDLE else []

	func control_snapshot() -> Dictionary:
		return {"ok": true, "cells": PackedInt32Array([4, 5]),
			"controller_slots": PackedInt32Array([PLAYER_SLOT, PLAYER_SLOT])}


class FakeController:
	var commands: Array = []

	func request_command(id: StringName, args: Dictionary) -> Dictionary:
		commands.append({"id": String(id), "args": args})
		return {"ok": true, "code": "queued", "sequence": commands.size()}

	func get_country_facade():
		return null


# ── helpers ──────────────────────────────────────────────────────────────

func _first_cell(slot: int) -> int:
	for index in range(CELLS):
		if int(OWNERS[index]) == slot:
			return index
	return -1


## 工作区必须挂在一个带正式主题的宿主下：章节页签与纸框都靠主题变体解析，
## 直接挂到 SceneTree 根上会退化成未主题化的裸控件（与真实对局不符）。
func _theme_host() -> Control:
	var host := Control.new()
	host.theme = load(THEME) as Theme
	host.size = Vector2(1280, 720)
	root.add_child(host)
	return host


func _count_nodes(node: Node) -> int:
	var total := 1
	for child in node.get_children():
		total += _count_nodes(child)
	return total


func _expect(label: String, condition: bool) -> void:
	if condition:
		print("  [PASS] %s" % label)
	else:
		print("  [FAIL] %s" % label)
		_failures.append(label)
