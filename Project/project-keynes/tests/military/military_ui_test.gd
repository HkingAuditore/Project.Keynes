extends SceneTree

## The military section inside the real country shell, driven by real mouse and
## keyboard events. Run without --headless and pass `shots` to save pictures to
## <repo>/tmp/military_v3/live.
const Fixture := preload("res://tests/military/military_ui_fixture.gd")
const PanelScene := preload("res://scenes/ui/country_panel.tscn")
const THEME := preload("res://assets/themes/player_session_theme.tres")

var _failures := 0
var _session: Fixture.Session
var _panel: Control
var _ws: MilitaryWorkspace
var _shots := ""
var _tag := ""
var _peace := 0
var _touch := false
var _cells := PackedInt32Array()


func _init() -> void:
	_run.call_deferred()


func _expect(label: String, ok: bool, note := "") -> void:
	if not ok:
		_failures += 1
		push_error("%s %s %s" % [_tag, label, note])


func _run() -> void:
	if "shots" in OS.get_cmdline_user_args():
		_shots = ProjectSettings.globalize_path("res://").path_join("../../tmp/military_v3/live").simplify_path()
		DirAccess.make_dir_recursive_absolute(_shots)
	# PK_UI_QA_PROFILE="profile=mobile,dpi=440" plus `touch`: the phone layout,
	# driven by touch events.
	_touch = "touch" in OS.get_cmdline_user_args()
	var sizes: Array = [Vector2i(1942, 873)] if _touch else [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]
	for size in sizes:
		_tag = str(size.x)
		await _open(size)
		if _touch: _expect("touch profile is on", preload("res://scripts/ui/touch_ui.gd").is_touch())
		await _war_page()
		await _open_front()
		await _corps_page()
		_field_strength_and_gear()
		_retired_units()
		await _readiness_page()
		await _sixty_days()
		await _peace_page()
		_panel.queue_free()
		await process_frame
	print("military ui: %d failures" % _failures)
	quit(1 if _failures else 0)


func _open(size: Vector2i) -> void:
	DisplayServer.window_set_size(size)
	root.size = size
	if not _touch: root.content_scale_size = size
	root.theme = THEME
	_session = Fixture.Session.new()
	_panel = PanelScene.instantiate()
	root.add_child(_panel)
	_panel.set_player_controller(_session)
	await process_frame
	_panel.show_section("military", Fixture.model(_session))
	_ws = _panel._military_workspace
	_ws.peace_negotiation_requested.connect(func(war): _peace = war)
	_ws.target_cells_requested.connect(func(cells): _cells = cells)
	await _settle()


func _settle(frames := 5) -> void:
	for _i in frames: await process_frame


func _shot(name: String) -> void:
	await _settle(8)
	_check_layout(name)
	if _shots.is_empty(): return
	await create_timer(0.35).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/%s_%s.png" % [_shots, name, _tag])


## Nothing may stick out of the page or be squeezed below its minimum size.
func _check_layout(name: String) -> void:
	var page := _ws.get_global_rect()
	for node in _ws.find_children("*", "Control", true, false):
		if not node.is_visible_in_tree(): continue
		var need: Vector2 = node.get_combined_minimum_size()
		if node.size.x + 0.5 < need.x or node.size.y + 0.5 < need.y:
			_expect("%s: %s is squeezed" % [name, node.get_path()], false, "%s < %s" % [node.size, need])
			return
		if _in_scroll(node): continue
		var rect: Rect2 = node.get_global_rect()
		if rect.size.x > 1.0 and rect.size.y > 1.0 and (rect.end.x > page.end.x + 1.0 or rect.end.y > page.end.y + 1.0):
			_expect("%s: %s sticks out" % [name, node.get_path()], false, "%s of %s" % [rect, page])
			return
		if node is Label and node.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING \
				and node.autowrap_mode == TextServer.AUTOWRAP_OFF and not node.text.is_empty():
			var parent: Rect2 = node.get_parent().get_global_rect()
			_expect("%s: '%s' is cut" % [name, node.text], rect.end.x <= parent.end.x + 1.0)


func _in_scroll(node: Node) -> bool:
	while node != null and node != _ws:
		if node is ScrollContainer: return true
		node = node.get_parent()
	return false


# ── input ────────────────────────────────────────────────────────────────

func _click(control: Control, label := "") -> void:
	_expect("clickable " + label, control.is_visible_in_tree() and (not control is BaseButton or not control.disabled))
	var area := control.get_parent()
	while area != null and not area is ScrollContainer: area = area.get_parent()
	if area != null and _ws.is_ancestor_of(area):
		area.ensure_control_visible(control)
		await _settle(2)
	var at := control.get_global_rect().get_center()
	if control is CheckBox: at.x = control.get_global_rect().position.x + 14.0
	_press(at)
	await _settle(3)


func _press(at: Vector2) -> void:
	if _touch:
		for down in [true, false]:
			var tap := InputEventScreenTouch.new()
			tap.pressed = down
			tap.position = root.get_final_transform() * at
			Input.parse_input_event(tap)
		Input.flush_buffered_events()
		return
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = at
		event.global_position = at
		root.push_input(event, true)


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		root.push_input(event, true)
	await _settle(2)


func _find(text: String, under: Node = null) -> Control:
	for node in (under if under != null else _ws).find_children("*", "Button", true, false):
		if node.is_visible_in_tree() and (node.text == text or (node.get("title") != null and node.title.text == text)):
			return node
	_expect("button '%s'" % text, false)
	return Button.new()


func _says(text: String, under: Node = null) -> bool:
	for node in (under if under != null else _ws).find_children("*", "Label", true, false):
		if node.is_visible_in_tree() and text in node.text: return true
	return false


func _last() -> Array:
	return _session.orders[-1] if not _session.orders.is_empty() else [&"", {}]


# ── pages ────────────────────────────────────────────────────────────────

func _war_page() -> void:
	var card = _ws._situation._card
	_expect("war list heading names the opponent", _says("战局总览", _ws._situation._list) and _says("对赤原之战", _ws._situation._overview_bar))
	if not _touch: _expect("tabs sit in the shell header", _ws.header_bar().get_parent().name == "HeaderRow"
		and not _panel.get_node("%SectionTitle").is_visible_in_tree())
	_expect("war opens on the overview", _ws._situation.selected() == [7, -2] and _ws._situation._overview_card.visible)
	_expect("one score on the overview", _says("战争分 +27.0", _ws._situation._overview_card) and not _says("+27.0", _ws._situation._list))
	var overview = _ws._situation._overview_card
	_expect("goal and progress use the published war", _says("索赔 2000", overview) and _says("63.0%", overview))
	_expect("partial and unseen troops remain distinct", _says("≥3600", overview) and _says("未知", overview))
	await _shot("overview")
	_expect("war defaults to steady automatic dispatch", overview.command._choice.selected == 1)
	await _click(overview.command._all, "send idle corps to war")
	_expect("only free corps are sent together", _last() == [&"military.corps.assign_war",
		{"war_id": 7, "corps_ids": PackedInt64Array([102, 103])}])
	_expect("wait for publication before resending", overview.command._all.disabled)
	var frame: Dictionary = _ws.view_model().snapshot().duplicate(true)
	var names := {31: "青阳线", 32: "河口线"}
	var war := {"id": 7, "strategy": 1}
	frame.corps[0].assigned_war = 7
	frame.corps[0].manual_front = false
	overview.command.refresh(frame, war, {31: frame.fronts[0]}, names, _session.day + 1)
	await _click(_find("锁定战线", overview), "pin current line")
	_expect("pin only the current corps", _last() == [&"military.corps.assign_front", {"corps_id": 101, "front_id": 31}])
	frame.corps[0].manual_front = true
	overview.command.refresh(frame, war, {31: frame.fronts[0]}, names, _session.day + 2)
	await _click(_find("恢复自动", overview), "release manual lock")
	_expect("resuming names the war, not a destination", _last() == [&"military.corps.assign_war",
		{"war_id": 7, "corps_ids": PackedInt64Array([101])}])
	overview.command.refresh(frame, war, {31: frame.fronts[0]}, names, _session.day + 3)
	await _click(overview.command._pick, "open corps picker")
	await _click(overview.command._pool.get_child(1), "select one idle corps")
	await _click(overview.command._send, "deploy selection")
	_expect("only selected corps assigned", _last() == [&"military.corps.assign_war",
		{"war_id": 7, "corps_ids": PackedInt64Array([103])}])
	await _click(_find("会战", overview), "battle ledger")
	_expect("the last clash uses its own losses and push", overview._clashes.get_child(0).get_child(2).text == "120 人"
		and overview._clashes.get_child(0).get_child(4).text == "370 人"
		and overview._clashes.get_child(0).get_child(3).ours == 120 and overview._clashes.get_child(0).get_child(3).theirs == 370 and _says("+12.5 个百分点", overview))
	await _shot("battles")
	await _click(_find("战后档案", overview), "settlements while at war")
	_expect("past war has its own opponent and objective", _says("对白河之战", overview)
		and _says("取得青阳", overview) and _says("已达成", overview) and _says("约定 500", overview)
		and not _says("战争分 +27.0", overview))
	await _shot("archive")
	await _click(_find("战线", overview), "return to fronts")
	await _click(_find("河口线", overview), "open uncovered line from overview")
	_expect("the uncovered line opens", _ws._situation.selected() == [7, 32] and _says("无人驻守", card))
	_expect("an unseen enemy has no numbers", _says("敌方 未知", card) and card._bar.known == "none")
	await _shot("war_empty_front")
	await _click(_find("青阳线"), "front")
	_expect("click selects a front", _ws._situation.selected() == [7, 31])
	_expect("strength and outlook", _says("我方 5250", card) and _says("敌方 ≥3900", card) and _says("青阳 · 约 18–26 天", card)
		and card._bar.ours == 5250 and card._bar.theirs == 3900 and card._bar.known == "partial"
		and "4200 人" in card._own.tooltip_text and "3600 人" in card._enemy.tooltip_text)
	_expect("signed factors keep the affected side", _says("口粮 82%", card) and _says("敌城防 +25.0%", card) and _says("我状态 -12.0%", card))
	_expect("main actions need no scrolling", not card._confirm.visible and _on_screen(card._orders[2]) and card._orders.size() == 3)
	var real_view: Dictionary = card._line.assessment.duplicate(true)
	var fixture := real_view.duplicate(true)
	fixture.merge({"enemy_known":"full", "effective_power":282, "opposing_power":96,
		"deployed":64, "reserves":4136, "front_width":64, "contacts":1, "win_bp":9810, "daily_bp":250}, true)
	var original: Dictionary = card._line
	card._line = original.duplicate(true)
	card._line.assessment = fixture
	card._line.battle_meter_q16 = 55000
	card._line.daily_push_delta_q16 = 1638
	card._show_outlook({31:"青阳线"})
	card._details.refresh(_ws.view_model(), card._line)
	_expect("published contacts and latest battle remain separate", card._details._power.get_child_count() == 3
		and card._details._losses.ours == 120 and card._details._losses.theirs == 370)
	await process_frame
	_expect("effective strength, reserve and probability stay on the full view", _says("有效战力", card) and _says("我方 282", card) and card._bar.ours == 282
		and _says("敌方 96", card) and card._bar.theirs == 96 and card._deployment.text.contains("预备 4136")
		and is_equal_approx(card._odds.fraction, 0.981) and card._deployment.text.contains("98.1%") and _on_screen(card._orders[2]))
	await _shot("combat_estimate")
	card._line = original
	card._details.refresh(_ws.view_model(), original)
	card._show_outlook({31:"青阳线"})
	_expect("partial intelligence drops prior predictions", not card._deployment.visible and card._deployment.text.is_empty() and card._odds.fraction < 0)
	await _shot("war")
	await _click(card._orders[2], "order")
	_expect("order is sent once", _last() == [&"military.front.set_order", {"front_id": 31, "order": 2}])
	_expect("order does not show verbose next-day text", not _says("次日生效", card) and card._note.get_meta("waiting", false))
	var before := _session.orders.size()
	await _click(_box(card, 102), "tick corps")
	_expect("ticking only writes a draft", _session.orders.size() == before and card.draft_count() == 1)
	_expect("cost before sending", _says("增派 1 支 · 6 天到齐 · 每日口粮 +18", card))
	await _click(_box(card, 101), "untick corps")
	_expect("both ways in one summary", _says("调回 1 支", card))
	await _shot("war_draft")
	_expect("draft exposes confirm", _on_screen(card._confirm))
	await _click(card._confirm, "confirm")
	_expect("reinforce and recall go together", _session.orders.slice(-2) == [
		[&"military.corps.deploy_batch", {"corps_ids": PackedInt64Array([102]), "front_id": 31}],
		[&"military.corps.recall", {"corps_id": 101}]])
	_expect("nothing left to confirm", card._confirm.disabled)
	_session.refuse = "战线接触中断，可以撤回军团或等待重新接触。"
	await _click(_find("河口线"), "other front")
	await _click(_box(card, 103), "tick third corps")
	await _click(card._confirm, "confirm refused")
	_expect("a refusal keeps the draft and says why", card.draft_count() == 1 and _says("接触中断", card))
	_session.refuse = ""
	card._orders[0].grab_focus()
	await _key(KEY_RIGHT)
	_expect("arrow keys walk the orders", root.gui_get_focus_owner() == card._orders[1])
	await _key(KEY_ENTER)
	_expect("enter gives the order", _last()[0] == &"military.front.set_order" and _last()[1].order == 1)
	await _click(_find("青阳线"), "back to the first front")
	await _click(_find("河口线"), "resume draft")
	_expect("draft survives front changes", card._draft == {103: true})
	await _click(_find("青阳线"), "return to first front")
	if not card._wide:
		await _click(card._toggle, "details")
		_expect("the report replaces the list, not the orders", _says("近 14 天", card) and _on_screen(card._orders[0]))
		await _shot("war_details")
		await _click(card._toggle, "back to corps")
	else:
		_expect("wide windows show the report beside it", _says("近 14 天", card) and _says("当前战力", card) and not card._details._score.visible and _says("战争分 +27", _ws._situation))
	await _click(_find("议和"), "peace")
	_expect("peace opens the peace window", _peace == 7)


func _box(card, corps: int) -> Control:
	for line in card._rows.get_children():
		if line.get_meta(card.Kit.KEY) == corps: return line.get_meta("box")
	return Button.new()


func _on_screen(control: Control) -> bool:
	return control.is_visible_in_tree() and _ws.get_global_rect().grow(1.0).encloses(control.get_global_rect())


func _open_front() -> void:
	var panel = _ws._situation._opening
	await _click(_find("＋ 开辟新战线"), "open front")
	_expect("offers for the first idle corps", panel.visible and _says("赤原东部海岸", panel) and _says("14 天", panel) and _says("无法到达", panel))
	_expect("no stretch, no departure", panel._confirm.disabled)
	await _click(panel._map, "map")
	_expect("the map gets every stretch", _cells == PackedInt32Array([1502, 1503, 1600]) or _cells == PackedInt32Array([1502, 1503]) or _cells.size() == 3)
	_expect("a map click picks a whole stretch", _ws.pick_map_cell(1503) and panel._segment == ((7 << 32) | 1502) and _cells == PackedInt32Array([1502, 1503]))
	_expect("a click elsewhere is not taken", not _ws.pick_map_cell(5))
	_expect("loss is told before leaving", _says("途中预计损失 11 人", panel) and not _says("自动转为稳步推进", panel))
	await _shot("open_front")
	await _click(panel._confirm, "depart")
	_expect("order names corps and stretch", _last() == [&"military.corps.open_front", {"corps_id": 102, "segment_id": (7 << 32) | 1502}])
	_expect("a second click cannot double the order", panel._confirm.disabled)
	_ws.command_settled(&"military.corps.open_front", {"ok": false, "message": "没有能走到这段边境的路线。"})
	_expect("a late refusal is shown here", _says("未执行：没有能走到这段边境的路线。", panel))
	_ws.set_model(Fixture.advance(_session))
	await _settle()


func _corps_page() -> void:
	await _click(_ws._tabs.corps, "corps tab")
	var page = _ws._corps_page
	_expect("the sheet reads one corps", _says("4200 / 5000", page) and not _says("适合守线", page) and _says("800 人补员在途，6 天后满编", page))
	_expect("the corps leads with its strength", _says("当前战力", page) and _says("满编 7500（56%）", page) and _says("缺员 －1200", page))
	await _shot("corps")
	await _click(_find("青川河谷联合远征军预备第三军团", page._list), "long name")
	_expect("selecting shows that corps", page._selected == 103 and page._name.text.begins_with("青川河谷"))
	await _shot("corps_long_name")
	await _click(page._edit, "edit")
	_expect("the editor replaces the sheet", page.is_editing() and not page._sheet.visible)
	var editor = page._editor
	var count := _session.orders.size()
	var line: Control
	for row in editor._rows.get_children():
		if row.get_meta(editor.Kit.KEY) == 4: line = row
	var choice: CheckBox = line.get_meta("choice")
	await _click(choice, "change service")
	_expect("switching service keeps every soldier", choice.button_pressed and editor._total.value == 1500
		and editor._pairs() == PackedInt32Array([4, 1500]) and not editor._save.disabled)
	editor._total.value = 1600
	for row in editor._rows.get_children():
		if row.get_meta(editor.Kit.KEY) == editor.GEAR_KEY: line = row
	editor._rows.get_parent().ensure_control_visible(line)
	await _settle(2)
	await _click(line.get_meta("plus"), "issue weapons")
	_expect("steps are local and priced", _session.orders.size() == count and _says("满编 1600 人 (+100)", editor) and _says("需配：铁兵器", editor))
	await _shot("corps_edit")
	await _click(editor._rally, "choose rally on the map")
	_expect("map gets the complete rally set", _ws.rally_picking and _panel.is_docked() and not _panel._center.visible
		and _cells == PackedInt32Array([1460, 1466, 1452]) and _panel._mobile_shell._dock_pill.is_visible_in_tree())
	_expect("an invalid pick leaves the draft and picker intact", _ws.pick_map_cell(1) and _ws.rally_picking
		and editor._rally_cell == -1 and _session.orders.size() == count)
	_expect("map pick returns to the unsent establishment", _ws.pick_map_cell(1466) and not _panel.is_docked()
		and not _ws.rally_picking and editor._rally_cell == 1466 and editor._quota == {4: 1600} and _session.orders.size() == count)
	await create_timer(0.25).timeout
	await _shot("rally_selected")
	await _click(editor._rally, "reopen rally picker")
	_expect("current rally is the first focus", _cells[0] == 1466)
	var changed := Fixture.advance(_session)
	changed.military.snapshot.rally_cells = PackedInt32Array([1460, 1452])
	_ws.refresh_model(changed)
	_expect("no stale selection or fallback after losing a settlement", _ws.pick_map_cell(1466)
		and _ws.rally_picking and editor._save.disabled and editor._rally_cell == 1466)
	await _click(_panel._mobile_shell._dock_pill._return_button, "cancel map selection")
	await create_timer(0.25).timeout
	_expect("cancel keeps the draft", not _ws.rally_picking and editor._rally_cell == 1466 and page.is_editing())
	editor._write(&"military.corps.edit", 103)
	_expect("lost target cannot be submitted", _session.orders.size() == count)
	_ws.refresh_model(Fixture.advance(_session))
	await create_timer(0.25).timeout
	_expect("a new day keeps the draft", editor._quota == {4: 1600} and page.is_editing())
	var lost := Fixture.advance(_session)
	lost.military.snapshot.rally_cells = PackedInt32Array([1460])
	_ws._take(lost)
	editor._write(&"military.corps.edit", 103)
	_expect("publication pending at save rejects lost target", _session.orders.size() == count and editor._save.disabled)
	_ws.set_model(Fixture.advance(_session))
	_expect("recovered rally clears rejection", not editor._note.visible and editor._rally_cell == 1466)
	await _click(editor._save, "save")
	_expect("save sends the whole establishment", _last()[0] == &"military.corps.edit" and _last()[1].other == 103 and _last()[1].rally_cell == 1466
		and _last()[1].int_pairs == PackedInt32Array([4, 1600, 8, 1000]) and not page.is_editing(), str(_last()))
	await _click(_find("＋ 新建军团"), "new corps")
	_expect("a new corps starts empty", editor.corps == 0 and editor._save.disabled)
	editor._name.text = "河谷"
	var large := Fixture.advance(_session)
	large.military.snapshot.rally_cells = PackedInt32Array(range(940, 1453))
	_ws.set_model(large)
	await _click(editor._rally, "choose new corps rally")
	_expect("late-game picker includes all 513 settlements", _cells.size() == 513 and _cells[-1] == 1452)
	_expect("new corps target uses the new frame", _ws.pick_map_cell(1452) and editor._rally_cell == 1452)
	await create_timer(0.25).timeout
	await _click(editor._rally, "reopen new corps rally")
	var empty := Fixture.advance(_session)
	empty.military.snapshot.rally_cells = PackedInt32Array()
	_ws.set_model(empty)
	_expect("no eligible places exits map mode", not _ws.rally_picking and not _panel.is_docked() and editor._rally.disabled)
	await create_timer(0.25).timeout
	await _click(editor._capital, "use capital again")
	_expect("automatic rally reset", editor._rally_cell == -1 and editor._name.text == "河谷")
	await _click(choice, "choose service before entering a number")
	editor._total.value = 200
	await _settle(2)
	await _click(editor._save, "create")
	_expect("create sends a quota", _last()[0] == &"military.corps.create" and _last()[1].name == "河谷" and _last()[1].rally_cell == -1 and _last()[1].int_pairs == PackedInt32Array([4, 200]))
	await _click(_find("第二军团", page._list), "second corps")
	await _click(page._edit, "edit second")
	await _click(editor._more, "more")
	count = _session.orders.size()
	await _click(editor._disband, "disband")
	_expect("disbanding asks first and says where people go", _session.orders.size() == count and _says("返驻", editor))
	await _click(editor._disband, "disband again")
	_expect("then sends", _last()[0] == &"military.corps.remove" and _last()[1].other == 102)


func _field_strength_and_gear() -> void:
	var vm := MilitaryViewModel.new()
	var model := Fixture.model(_session)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/military/military_catalog.json"))
	var gear: Array = model.military.catalog.gear
	var index := gear.size()
	for id in ["bronze_weapons", "horses"]:
		var piece: Dictionary = data.gear.filter(func(item): return item.id == id)[0]
		var entry := Fixture.Base._gear(id, piece.name, piece.slot, piece.attack, piece.defense, piece.speed)
		entry.tech = piece.tech
		for step in piece.upgrades:
			entry.upgrades.append({"tech": step.tech, "attack_q16": roundi(step.attack * 65536),
				"defense_q16": roundi(step.defense * 65536)})
		if id == "horses": gear[1] = entry
		else: gear.append(entry)
	model.military.researched_tech_ids = PackedStringArray(["tech.military.war_bands"])
	vm.configure(model)
	var panel = preload("res://scenes/ui/military_dossier.tscn").instantiate()
	root.add_child(panel)
	panel.set_model(vm.MilitaryDossiers.corps_dossier(vm, 101, -1))
	_expect("field command shows published strength and gaps", panel._strength.visible
		and panel._strength._value.text == "4200" and _says("满编 7500（56%）", panel) and _says("缺员 －1200", panel))
	panel.set_model(vm.MilitaryDossiers.corps_dossier(vm, 103, -1))
	_expect("field strength follows selection", panel._strength._value.text == "900")
	root.remove_child(panel)
	panel.queue_free()
	var editor = _ws._corps_page._editor
	editor.begin(vm, 103)
	_expect("horses hidden before domestication", not editor._keys().has(editor.GEAR_KEY + 1))
	_expect("copper is gated before annealing", not editor._keys().has(editor.GEAR_KEY + index))
	model.military.researched_tech_ids = PackedStringArray(["tech.military.war_bands", "tech.copper_annealing"])
	vm.configure(model)
	editor.refresh(vm)
	_expect("annealing alone opens copper", editor._keys().has(editor.GEAR_KEY + index))
	editor._share(0, 10000)
	editor._share(index, 1000)
	_expect("full weapon shares block additions", not editor._mix.has(index))
	editor._share(0, -1000)
	editor._share(index, 1000)
	_expect("released shares can be assigned to copper", editor._mix.get(index) == 1000)
	var base: Vector2 = editor.Gear.stats(vm, index)
	model.military.researched_tech_ids.append("tech.bronze_casting")
	vm.configure(model)
	var improved: Vector2 = editor.Gear.stats(vm, index)
	_expect("casting upgrades the same weapon", improved.x > base.x and improved.y > base.y
		and improved.is_equal_approx(Vector2(1.6, 1.8)))


	# A good unlocked before its military use is visible, but cannot be issued.
	gear[1].good_techs = PackedStringArray(["tech.military.war_bands"])
	editor.refresh(vm)
	var horse_row: Control = editor._rows.get_child(editor._keys().find(editor.GEAR_KEY + 1))
	editor._share(1, 10000)
	_expect("locked mounts show the missing technology and reject increases", horse_row.get_meta("plus").disabled
		and "马匹驯化" in horse_row.get_meta("kind").text and not editor._mix.has(1))
	model.military.researched_tech_ids = PackedStringArray(["tech.horse_domestication"])
	vm.configure(model)
	editor.refresh(vm)
	editor._share(1, 10000)
	_expect("domestication opens transport without combat modifiers", editor._mix.get(1) == 10000
		and editor.Gear.stats(vm, 1) == Vector2.ZERO and editor.Gear.preview(vm, {0: 10}, {1: 10000}).speed == 2.0
		and editor.Gear.preview(vm, {0: 10}, {1: 8000}).speed == 1.0)
	for step in [["chariot_warfare", 0.25], ["mounted_warfare", 0.4], ["heavy_cavalry", 0.5]]:
		model.military.researched_tech_ids.append("tech.military." + step[0])
		vm.configure(model)
		var stats: Vector2 = editor.Gear.stats(vm, 1)
		_expect("horse combat upgrade " + step[0], stats.distance_to(Vector2(step[1], -0.3)) < 0.00002)


## Unit types the country can no longer train: keep or shrink, never grow,
## never copy. Changing the total must preserve the selected service.
func _retired_units() -> void:
	var page = _ws._corps_page
	var next := Fixture.model(_session)
	next.military.snapshot.corps[1].int_pairs = PackedInt32Array([3, 8])
	next.military.snapshot.corps[1].target_heads = 8
	_ws.set_model(next)
	page.select(102)
	page.edit(102)
	var editor = page._editor
	editor._total.value = 9
	_expect("a retired line cannot grow", editor._quota[3] == 8)
	editor._total.value = 4
	_expect("it may shrink alone", editor._pairs() == PackedInt32Array([3, 4]) and _says("已淘汰", editor))
	_expect("a template cannot hold it", editor._keep.disabled)
	editor._copy.pressed.emit()
	_expect("a copy leaves it out", editor.corps == 0 and editor._pairs().is_empty())
	editor._set_unit(1, 101)
	editor._total.value = 0
	_expect("an empty corps cannot be founded", editor._save.disabled)
	editor._total.value = 103
	_expect("zero keeps the chosen service", editor._pairs() == PackedInt32Array([1, 103]))
	page.close_editor()


func _readiness_page() -> void:
	await _click(_ws._tabs.readiness, "readiness tab")
	var page = _ws._readiness
	_expect("supplies show daily need and fulfillment, lowest first, with a reason",
		_says("每日 0.9", page) and _says("82%", page) and is_equal_approx(page._goods.get_child(1).get_child(3).fraction, 740.0 / 900.0) and _says("市场缺货", page)
		and _says("每日 0.08", page) and _says("100%", page) and page._goods.get_child(2).get_child(3).fraction == 1.0
		and not _says("最少的是", page)
		and page._goods.get_child_count() == 3
		and page._goods.get_child(0).get_meta(page.Kit.KEY) == 2
		and page._goods.get_child(1).get_meta(page.Kit.KEY) == 0
		and page._goods.get_child(2).get_meta(page.Kit.KEY) == 1)
	await _shot("readiness")
	_expect("wartime manpower follows corps establishments automatically",
		_says("战时体制", page) and _says("按编制", page) and page._manning.fraction > 0
		and not page._tiers.is_visible_in_tree() and not page._confirm.is_visible_in_tree())
	await _click(page._show_rules, "rules")
	await _shot("readiness_rules")
	await _click(page._rules.auto_discharge, "discharge")
	_expect("switch order", _last() == [&"military.force.set_auto_discharge", {"enabled": true}])
	await _click(page._show_barracks, "barracks")
	await _shot("readiness_barracks")
	await _click(_find("暂停招募", page._barracks), "pause")
	_expect("barracks order", _last()[0] == &"military.barracks.pause" and _last()[1].paused)


## Sixty daily publications: same nodes, same choice, same draft and focus.
func _sixty_days() -> void:
	await _click(_ws._tabs.situation, "situation tab")
	await _click(_find("青阳线"), "front")
	var card = _ws._situation._card
	await _click(_box(card, 102), "draft")
	var box := _box(card, 102)
	box.grab_focus()
	var nodes := _ids()
	for _i in 60:
		_ws.refresh_model(Fixture.advance(_session))
		_ws._refresh_now()
		if _i % 10 == 0: await process_frame
	_expect("no node is rebuilt", nodes == _ids())
	_expect("selection, draft and focus survive", _ws._situation.selected() == [7, 31] and card._draft == {102: true}
		and root.gui_get_focus_owner() == box)


func _ids() -> Array:
	var out := []
	for node in _ws._situation._at_war.find_children("*", "", true, false): out.append(node.get_instance_id())
	return out


func _peace_page() -> void:
	_ws.set_model(Fixture.model(_session, false))
	await _settle()
	var page = _ws._situation._neighbors
	_expect("neighbours with sightings and judgement", page.visible and _says("至少 1200 人", page) and _says("可以一战", page)
		and _says("兵力未知", page) and _says("情报不明", page) and _says("停战至", page))
	await _shot("peace")
	var count := _session.orders.size()
	await _click(_find("查看宣战", page), "look")
	_expect("terms before the declaration", _session.orders.size() == count and _says("对赤原宣战", page) and _says("可派军团", page)
		and not _says("议和时按战争分提条件", page))
	await _shot("peace_declare")
	await _click(page._confirm, "declare")
	_expect("declaration", _last()[0] == &"military.war.declare" and _last()[1].target == Fixture.ENEMY)
