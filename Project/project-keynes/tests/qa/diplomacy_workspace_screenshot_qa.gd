extends SceneTree

## 外交章的渲染验收。需要渲染（不要加 --headless）：
##   godot --path Project/project-keynes -s res://tests/qa/diplomacy_workspace_screenshot_qa.gd
##
## 挂进真实的 CountryPanel 外壳，逐状态出图，并检查：
##   1. 桌面档的宣战 / 议和按钮不滚动就能看到；
##   2. 任何可见文字都没有被裁成省略号；
##   3. 页面没有横向溢出。
## 输出目录默认 <repo>/tmp/diplomacy_ui，可用环境变量 PK_DIPLOMACY_SHOTS 改写。

const PANEL_SCENE := "res://scenes/ui/country_panel.tscn"
const THEME := "res://assets/themes/player_session_theme.tres"
const HARNESS := preload("res://tests/ui/diplomacy_workspace_test.gd")
const BACKDROP := Color("6b6455")

var _out := ""
var _failures := PackedStringArray()


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_out = OS.get_environment("PK_DIPLOMACY_SHOTS")
	if _out.is_empty():
		_out = ProjectSettings.globalize_path("res://").path_join("../..").simplify_path().path_join("tmp/diplomacy_ui")
	DirAccess.make_dir_recursive_absolute(_out)
	await _run_envoys(Vector2i(1280, 720))
	await _run_envoys(Vector2i(540, 960))
	for size in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(2100, 900), Vector2i(1024, 600), Vector2i(540, 960)]:
		await _run_size(size)
	print("diplomacy screenshot qa: %d failures" % _failures.size())
	for failure in _failures:
		print("  [FAIL] %s" % failure)
	quit(0 if _failures.is_empty() else 1)


func _states() -> Dictionary:
	var day: int = HARNESS.DAY
	var peace := HARNESS.fixture_model()
	var treaties: Dictionary = HARNESS.set_relation(HARNESS.fixture_model(), HARNESS.NEIGHBOUR_SLOT, 46, {
		"alliance": true, "open_borders": true, "non_aggression": true, "non_aggression_until": day + 2900,
		"war_reason": "war_allies", "tariff_default_bp": 5000, "ally_slots": [HARNESS.FAR_SLOT],
		"tariff_goods": {1: 20000, 2: 30000}})
	var cooling: Dictionary = HARNESS.set_relation(HARNESS.fixture_model(), HARNESS.NEIGHBOUR_SLOT, -48, {
		"nap_cooldown_until": day + 200, "embargo_by_us": true, "war_reason": "war_breach_cooldown",
		"war_blocked_until": day + 200, "accept_non_aggression": {"reason": "recent_breach"},
		"accept_open_borders": {"reason": "embargo_active"}, "accept_alliance": {"reason": "embargo_active"}})
	var dealing: Dictionary = HARNESS.set_relation(HARNESS.fixture_model(), HARNESS.NEIGHBOUR_SLOT, 12, {
		"treasury": 90000000, "envoys": 2, "gift_costs": [1200000, 3600000, 9600000], "gift_opinion": [4, 8, 18],
		"gift_reason": "", "history": [{"day": 400, "kind": 1, "detail": 1, "ours": false},
			{"day": 330, "kind": 7, "detail": 8, "ours": true, "value": 3600000}, {"day": 201, "kind": 2, "detail": 3, "ours": false}],
		"accept_alliance": {"accepted": false, "score": -13, "threshold": 0, "reason": "opinion_too_low",
			"negotiable": true, "cash_to_balance": 41600000, "factors": {"base_reluctance": -35, "opinion": 12, "open_borders": 10}}})
	return {"dealing": [dealing, HARNESS.NEIGHBOUR_HANDLE], "peace": [peace, HARNESS.NEIGHBOUR_HANDLE], "war": [peace, HARNESS.ENEMY_HANDLE],
		"treaties": [treaties, HARNESS.NEIGHBOUR_HANDLE], "cooldown": [cooling, HARNESS.NEIGHBOUR_HANDLE]}


## 来使事件用事件系统自己的面板；文案取正式文案表，占位符按后台的方式填。
func _run_envoys(size: Vector2i) -> void:
	DisplayServer.window_set_size(size)
	root.size = size
	for _index in range(4):
		await process_frame
	var backdrop := ColorRect.new()
	backdrop.color = BACKDROP
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)
	var dialog = load("res://scripts/ui/components/narrative_event_dialog.gd").new()
	backdrop.add_child(dialog)
	var wording: Dictionary = load("res://scripts/narrative/narrative_diplomacy_text.gd").EVENTS
	for id in ["alliance", "peace", "call_to_arms"]:
		var blanks := {"{from}": "河洛", "{enemy}": "赤原", "{goodwill}": "-25" if id == "call_to_arms" else "+15", "{penalty}": "40", "{days}": "180",
			"{years}": "10", "{amount}": "360", "{date}": "第3年 · 4月2日"}
		var fill := func(text: String) -> String:
			for key in blanks:
				text = text.replace(key, blanks[key])
			return text
		var options := []
		for key in ["accept", "refuse"]:
			options.append({"text": fill.call(wording[id][key].text), "eligible": true, "outcomes": [
				{"probability_percent": 100, "costly": wording[id][key].get("costly", false), "effect_summaries": wording[id][key].effects.map(fill)}]})
		dialog.present_offer({"offer_id": 1, "event_id": "evt.diplomacy." + id, "cell_idx": 3, "era_index": 2,
			"date_text": "第2年 · 1月9日", "title": fill.call(wording[id].title), "body_text": fill.call(wording[id].bodies[1]),
			"tags": ["diplomacy"], "options": options, "meta": {"kind": "diplomacy", "from_handle": HARNESS.NEIGHBOUR_HANDLE,
				"from_slot": HARNESS.NEIGHBOUR_SLOT, "from_name": "河洛", "opinion": 24}})
		await _capture("%d_envoy_%s" % [size.x, id])
		if not dialog._envoy_header.visible or not dialog._envoy_header.get_node("Open").is_visible_in_tree():
			_failures.append("%d envoy %s: header missing" % [size.x, id])
	backdrop.queue_free()
	await process_frame


func _run_size(size: Vector2i) -> void:
	DisplayServer.window_set_size(size)
	root.size = size
	for _index in range(4):
		await process_frame
	var backdrop := ColorRect.new()
	backdrop.color = BACKDROP
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.theme = load(THEME) as Theme
	root.add_child(backdrop)
	var panel := (load(PANEL_SCENE) as PackedScene).instantiate()
	backdrop.add_child(panel)
	await process_frame
	var states := _states()
	for id in states:
		panel.call("show_section", "diplomacy", states[id][0])
		await process_frame
		var ws := panel.get("_diplomacy_workspace") as DiplomacyWorkspace
		ws.set_player_controller(HARNESS.FakeController.new())
		if id == "peace" and ws._drill:
			await _capture("%d_roster" % size.x)
		ws.focus_country(states[id][1])
		await _capture("%d_%s" % [size.x, id])
		_check(ws, "%dx%d %s" % [size.x, size.y, id], size)
		if id == "peace":
			ws._attitude.toggle()
			ws.select_tab("market")
			await process_frame
			await _capture("%d_market" % size.x)
			var iron_btn: Button = ws.get_node("%MarketPrices").good_row_button("iron")
			if iron_btn != null:
				iron_btn.pressed.emit()
				await process_frame
				await process_frame
				await _capture("%d_good_popup" % size.x)
				var pr: Rect2 = ws._good_tariff_popup.get_global_rect()
				if pr.position.y < -1.0 or pr.end.y > size.y + 1.0 or pr.size.y > 520.0:
					_failures.append("%dx%d good_popup out of bounds: %s" % [size.x, size.y, pr])
				ws.pop_mobile_subview()
			var details_btn: Button = ws.get_node("%MarketPrices").bilateral_details_button()
			if details_btn != null and details_btn.is_visible_in_tree():
				details_btn.pressed.emit()
				await process_frame
				await process_frame
				await _capture("%d_trade_popup" % size.x)
				var tr: Rect2 = ws._bilateral_trade_popup.get_global_rect()
				if tr.position.y < -1.0 or tr.end.y > size.y + 1.0 or tr.size.y > 560.0:
					_failures.append("%dx%d trade_popup out of bounds: %s" % [size.x, size.y, tr])
				ws.pop_mobile_subview()
			ws.select_tab("power")
			await process_frame
			await _capture("%d_power" % size.x)
			ws.select_tab("diplomacy")
			ws._attitude.toggle()
		if id == "dealing":
			ws.select_tab("power")
			await _capture("%d_history" % size.x)
			ws.select_tab("diplomacy")
			ws._gift_button.pressed.emit()
			await _capture("%d_gift" % size.x)
			ws.pop_mobile_subview()
		if id == "treaties":
			ws._treaty_rows.get_child(2).action_button().pressed.emit()
			await _capture("%d_confirm" % size.x)
			ws.pop_mobile_subview()
		ws.pop_mobile_subview()
	backdrop.queue_free()
	await process_frame


func _check(ws: DiplomacyWorkspace, tag: String, size: Vector2i) -> void:
	var frame := (ws.get_node("%SheetScroll") as Control).get_global_rect()
	for button in [ws._declare_button, ws._peace_button]:
		if button.is_visible_in_tree() and size.x >= 1280 and button.get_global_rect().end.y > frame.end.y + 0.5:
			_failures.append("%s: %s is below the fold by %.0f" % [tag, button.text, button.get_global_rect().end.y - frame.end.y])
	for node in ws.find_children("*", "Label", true, false):
		var label := node as Label
		if not label.is_visible_in_tree() or label.text.is_empty() or label.autowrap_mode != TextServer.AUTOWRAP_OFF:
			continue
		var width := label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
		if width > label.size.x + 1.0:
			_failures.append("%s: '%s' is clipped (%.0f > %.0f)" % [tag, label.text, width, label.size.x])
	for node in ws.find_children("*", "Button", true, false):
		var button := node as Button
		if button.is_visible_in_tree() and button.get_global_rect().end.x > ws.get_global_rect().end.x + 1.0:
			_failures.append("%s: button '%s' overflows" % [tag, button.text])


func _capture(name: String) -> void:
	await create_timer(UITokens.ANIM_MED + 0.1).timeout
	await RenderingServer.frame_post_draw
	if root.get_texture().get_image().save_png(_out.path_join("%s.png" % name)) != OK:
		_failures.append("%s: capture failed" % name)
