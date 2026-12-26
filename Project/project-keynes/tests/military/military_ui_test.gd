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
	if _touch: _expect("touch profile is on", preload("res://scripts/ui/touch_ui.gd").is_touch())
	for size in sizes:
		_tag = str(size.x)
		await _open(size)
		await _war_page()
		await _open_front()
		await _corps_page()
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
	if not _touch: _expect("tabs sit in the shell header", _ws.header_bar().get_parent().name == "HeaderRow"
		and not _panel.get_node("%SectionTitle").is_visible_in_tree())
	_expect("an empty line opens first", _ws._situation.selected() == [7, 32] and _says("无人驻守", card))
	_expect("an unseen enemy has no numbers", _says("敌方 战力未知", card))
	await _shot("war_empty_front")
	await _click(_find("青阳线"), "front")
	_expect("click selects a front", _ws._situation.selected() == [7, 31])
	_expect("strength and outlook", _says("我方 战力 5250（4200 人）", card) and _says("敌方 战力至少 3900（3600 人）", card) and _says("我军正逼近青阳，进度 50%，约 18–26 天", card))
	_expect("reasons", _says("－ 口粮 82%", card) and _says("－ 敌方城防", card))
	_expect("main actions need no scrolling", _on_screen(card._confirm) and _on_screen(card._orders[2]) and card._orders.size() == 3)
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
	if not card._wide:
		await _click(card._toggle, "details")
		_expect("the report replaces the list, not the orders", _says("近 14 天", card) and _on_screen(card._orders[0]))
		await _shot("war_details")
		await _click(card._toggle, "back to corps")
	else:
		_expect("wide windows show the report beside it", _says("近 14 天", card) and _says("本线战果贡献", card) and _says("战争分 +27", _ws._situation))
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
	editor._rows.get_parent().ensure_control_visible(line)
	await _settle(2)
	await _click(line.get_meta("plus"), "plus")
	for row in editor._rows.get_children():
		if row.get_meta(editor.Kit.KEY) == editor.GEAR_KEY: line = row
	editor._rows.get_parent().ensure_control_visible(line)
	await _settle(2)
	await _click(line.get_meta("plus"), "issue weapons")
	_expect("steps are local and priced", _session.orders.size() == count and _says("满编 1600 人 (+100)", editor) and _says("需配：铁兵器", editor))
	await _shot("corps_edit")
	_ws.refresh_model(Fixture.advance(_session))
	await create_timer(0.25).timeout
	_expect("a new day keeps the draft", editor._quota == {0: 1500, 4: 100} and page.is_editing())
	await _click(editor._save, "save")
	_expect("save sends the whole establishment", _last()[0] == &"military.corps.edit" and _last()[1].other == 103
		and _last()[1].int_pairs == PackedInt32Array([0, 1500, 4, 100, 8, 1000]) and not page.is_editing())
	await _click(_find("＋ 新建军团"), "new corps")
	_expect("a new corps starts empty", editor.corps == 0 and editor._save.disabled)
	editor._name.text = "河谷"
	editor._total.value = 200
	await _settle(2)
	await _click(editor._save, "create")
	_expect("create sends a quota", _last()[0] == &"military.corps.create" and _last()[1].name == "河谷" and _last()[1].int_pairs.size() == 2)
	await _click(_find("第二军团", page._list), "second corps")
	await _click(page._edit, "edit second")
	await _click(editor._more, "more")
	count = _session.orders.size()
	await _click(editor._disband, "disband")
	_expect("disbanding asks first and says where people go", _session.orders.size() == count and _says("返驻", editor))
	await _click(editor._disband, "disband again")
	_expect("then sends", _last()[0] == &"military.corps.remove" and _last()[1].other == 102)


## Unit types the country can no longer train: keep or shrink, never grow,
## never copy. The slider keeps the mix and hands out odd men in a fixed order.
func _retired_units() -> void:
	var page = _ws._corps_page
	var next := Fixture.model(_session)
	next.military.snapshot.corps[1].int_pairs = PackedInt32Array([1, 10, 3, 8])
	next.military.snapshot.corps[1].target_heads = 18
	_ws.set_model(next)
	page.select(102)
	page.edit(102)
	var editor = page._editor
	editor._set_unit(3, 9)
	_expect("a retired line cannot grow", editor._quota[3] == 8)
	editor._set_unit(3, 4)
	_expect("it may shrink alone", editor._pairs() == PackedInt32Array([1, 10, 3, 4]) and _says("已淘汰", editor))
	_expect("a template cannot hold it", editor._keep.disabled)
	editor._copy.pressed.emit()
	_expect("a copy leaves it out", editor.corps == 0 and editor._pairs() == PackedInt32Array([1, 10]))
	editor._quota = {0: 6, 1: 3, 2: 1}
	editor._show()
	editor._total.value = 101
	_expect("largest remainders keep every man", editor._pairs() == PackedInt32Array([0, 61, 1, 30, 2, 10]))
	editor._total.value = 0
	_expect("an empty corps cannot be founded", editor._save.disabled)
	page.close_editor()


func _readiness_page() -> void:
	await _click(_ws._tabs.readiness, "readiness tab")
	var page = _ws._readiness
	_expect("supplies show daily need and fulfillment, lowest first, with a reason",
		_says("每日 0.9", page) and _says("满足 82%", page) and _says("市场缺货", page)
		and _says("每日 0.08", page) and _says("满足 100%", page)
		and not _says("最少的是", page)
		and page._goods.get_child_count() == 3
		and page._goods.get_child(0).get_meta(page.Kit.KEY) == 2
		and page._goods.get_child(1).get_meta(page.Kit.KEY) == 0
		and page._goods.get_child(2).get_meta(page.Kit.KEY) == 1)
	await _shot("readiness")
	var count := _session.orders.size()
	await _click(page._tier_buttons[1], "tier")
	_expect("a tier is a question first", _session.orders.size() == count and _says("征召", page) and _says("兵营、口粮不够", page))
	await _shot("readiness_pick")
	await _click(page._confirm, "mobilise")
	_expect("then an order", _last() == [&"military.set_mobilization", {"tier": 3}] and _says("战时动员 · 当前", page))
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
