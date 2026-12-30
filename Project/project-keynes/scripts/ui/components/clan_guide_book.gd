extends Control

const Lessons = preload("res://scripts/game/clan_lessons.gd")
const Routes = preload("res://scripts/ui/game_ui/clan_guide_routes.gd")
const Paper = preload("res://assets/ui/archive_material_v1/archive_frame_v1.tres")
const PAGE_INSET := 52
const DAWN_INSET := 40

var ui: GameUIManager
var guide
@onready var card: PanelContainer = $Card
@onready var viewport_page: ScrollContainer = $Card/Scroll
@onready var page: VBoxContainer = $Card/Scroll/Page
@onready var bookmark: Button = $Bookmark
@onready var outline: Panel = $Outline
@onready var highlight_timer: Timer = $HighlightTimer
var lesson: Dictionary = {}
var browsing := false
var reading := ""
var index_chapter := -1
var confirming_end := false
var hint := false
var status := ""
var switched := false
var _revision := 0
var coach
const Coach = preload("res://scripts/ui/components/dawn_coach.gd")


func attach(manager: GameUIManager, player: PlayerController, start_cell: int) -> void:
	ui = manager
	guide = player.clan_guide
	var saves := manager.get_node_or_null("/root/GameSave")
	if saves != null and not saves.dawn_profile.is_empty():
		if not guide.dawn:
			guide.start_dawn()
	else:
		guide.mode = "manual"
		guide.collapsed = true
	guide.bind(player, start_cell)
	var layer := ui.get_node("UIRoot/ModalLayer")
	name = "ClanGuideBook"
	layer.add_child(self)
	layer.move_child(self, ui._colonization_panel.get_index() + 1)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var border := StyleBoxFlat.new()
	border.draw_center = false
	border.set_border_width_all(3)
	border.set_corner_radius_all(5)
	border.border_color = Color("e6ad3d")
	outline.add_theme_stylebox_override("panel", border)
	highlight_timer.timeout.connect(outline.hide)
	var paper := StyleBoxTexture.new()
	paper.texture = Paper
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		paper.set_texture_margin(side, 35)
		paper.set_content_margin(side, DAWN_INSET if guide.dawn else PAGE_INSET)
	card.add_theme_stylebox_override("panel", paper)
	page.minimum_size_changed.connect(_place)
	_style_button(bookmark)
	bookmark.pressed.connect(_expand)
	if guide.dawn:
		ui._family_founding_dialog.dawn_starter = true
		coach = Coach.new()
		add_child(coach)
		coach.setup(self, player)
	guide.changed.connect(_update)
	resized.connect(_place)
	ui._colonization_panel.visibility_changed.connect(_place)
	ui._country_panel.visibility_changed.connect(_place)
	ui._family_founding_dialog.visibility_changed.connect(_place)
	if guide.dawn and coach != null:
		ui._loading_overlay.visibility_changed.connect(coach.render)
		ui._pause_menu.visibility_changed.connect(coach.render)
		ui._family_founding_dialog.visibility_changed.connect(coach.render)
	_update()


func _style_button(button: Button) -> void:
	button.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	button.add_theme_font_size_override("font_size", 17 if guide.dawn else 14)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(state, UITokens.chronicle_button_style(state))
	for color in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(color, UITokens.ARCHIVE_INK)
	button.custom_minimum_size.y = 44 if guide.dawn else 32
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func _button(parent: Control, text: String, callback: Callable) -> Button:
	var button := preload("res://scenes/ui/clan_guide_action.tscn").instantiate() as Button
	button.text = text
	_style_button(button)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _line(text: String, font_size := 15, accent := false) -> void:
	var label := preload("res://scenes/ui/clan_guide_paragraph.tscn").instantiate() as Label
	label.text = text
	label.add_theme_color_override("font_color", UITokens.CHRONICLE_RED if accent else UITokens.ARCHIVE_INK)
	label.add_theme_font_override("font", UITokens.dossier_font("sans_strong" if accent else "sans"))
	label.add_theme_font_size_override("font_size", font_size)
	page.add_child(label)


func _row() -> HBoxContainer:
	var row := preload("res://scenes/ui/clan_guide_actions.tscn").instantiate() as HBoxContainer
	page.add_child(row)
	return row


func _place() -> void:
	if not is_node_ready() or ui == null:
		return
	# 军团编辑器的兵种、人数和保存键都在右侧。进入本节就让出这整列。
	var left_for_editor: bool = guide.dawn and lesson.get("id") == "recruit"
	var right := (ui._colonization_panel.visible or (ui._country_panel.visible and not left_for_editor)) != switched
	var width := minf(412.0 if guide.dawn else 362.0, size.x - 12)
	var available := maxf(0, size.y - (DAWN_INSET if guide.dawn else PAGE_INSET) * 2 - 90)
	viewport_page.custom_minimum_size.y = minf(page.get_combined_minimum_size().y, available)
	card.custom_minimum_size.x = width
	card.size = Vector2(width, 0)
	var y := minf(126.0, maxf(0.0, size.y - card.size.y))
	var left := clampf(size.x - card.size.x - 858.0, 0.0, 76.0)
	if guide.dawn and ui._colonization_panel.visible:
		y = 75.0
	elif guide.dawn and lesson.get("id") == "settlement":
		y = maxf(0, size.y - card.size.y - 110)
	if ui._country_panel.visible:
		y = maxf(0, size.y - card.size.y - 68)
		left = 0
	card.position = Vector2(size.x - card.size.x if right else left, y)
	bookmark.reset_size()
	bookmark.position = Vector2(size.x - bookmark.size.x - 12 if right else left + 20, 132.0)


func _expand() -> void:
	guide.collapsed = false
	if guide.dawn:
		if guide.mode != "active":
			guide.mode = "active"
		browsing = false
		reading = ""
		_update()
		return
	if guide.mode == "manual":
		index_chapter = -1
		browsing = true
		reading = ""
	elif guide.mode == "off":
		guide.mode = "welcome"
	elif guide.mode == "finished":
		var unseen: Array = guide.events()
		browsing = unseen.is_empty()
		reading = "" if browsing else String(unseen[0].id)
	_update()


func _set_mode(mode: String) -> void:
	confirming_end = false
	guide.mode = mode
	guide.collapsed = mode in ["finished", "off", "manual"]
	browsing = false
	reading = ""
	_update()


func _update() -> void:
	_revision += 1
	outline.hide()
	var next: Dictionary = guide.current()
	if guide.mode == "manual" and reading.is_empty():
		browsing = true
	elif not reading.is_empty():
		next = guide.Dawn.lesson(reading) if guide.dawn else Lessons.find_lesson(reading)
	elif next.is_empty() and not guide.events().is_empty():
		next = guide.events()[0]
	if lesson != next:
		switched = false
		status = ""
		hint = false
	viewport_page.scroll_vertical = 0
	lesson = next
	# 河谷黎明（dawn）采用纯悬浮气泡引导，彻底隐藏固定羊皮纸大卡。
	if guide.dawn:
		card.visible = false
		var graduated: bool = guide.completed.has("recap") and guide.mode != "active"
		var active_bubble: bool = guide.mode == "active" and not guide.collapsed and not next.is_empty()
		bookmark.visible = not active_bubble and not graduated
		bookmark.text = "恢复引导"
		if coach != null:
			coach.render()
		_place.call_deferred()
		return
	# 教程结业后也使用手册模式，只有教程保留查阅入口。
	var off: bool = guide.mode == "off" or (guide.mode == "manual" and not guide.dawn)
	var finished_idle: bool = guide.mode == "finished" and guide.collapsed and guide.events().is_empty()
	card.visible = not off and not guide.collapsed
	bookmark.visible = not off and guide.collapsed and not finished_idle
	bookmark.text = "氏族纪事" if guide.events().is_empty() else "氏族纪事 · 新见闻"
	for child in page.get_children():
		page.remove_child(child)
		child.queue_free()
	if card.visible:
		if coach != null and guide.mode == "active" and not browsing and reading.is_empty():
			coach.render()
		elif guide.mode == "welcome":
			_line("氏族纪事", 21, true)
			_line("从一座聚落开始，亲手安排族人的生计、建造产业、调整税收，带领家族去新的土地安家。随时可以收起或跳过引导。")
			var start := _row()
			_button(start, "开始引导", _set_mode.bind("active"))
			_button(start, "自由经营", _set_mode.bind("off"))
		elif browsing:
			_index()
		elif lesson.is_empty():
			_line("自立之时", 21, true)
			if guide.has_pending_events():
				_line("接下来由你决定聚落的发展方向。新面板开放时，「氏族纪事」会提示对应见闻；如不再需要，也可彻底关闭。")
				_button(page, "继续经营", _set_mode.bind("finished"))
				_button(page, "回顾各章", _browse)
				_button(page, "不再显示", _set_mode.bind("off"))
			else:
				_line("全部章节与见闻均已看完，接下来由你决定聚落的发展方向。")
				_button(page, "继续经营", _set_mode.bind("finished"))
				_button(page, "回顾各章", _browse)
		else:
			_lesson_page()
	_place.call_deferred()


func _lesson_page() -> void:
	var id := String(lesson.id)
	if guide.dawn:
		_line(lesson.chapter + " · " + lesson.title, 18, true)
		var source: String = guide.skipped_by(id)
		if source != "" and source != id and not guide.completed.has(id):
			_line("已跳过「%s」，本节只供查阅。" % guide.Dawn.lesson(source).title, 16)
		_line(lesson.body, 17)
		_line(lesson.action, 17, true)
		_line(lesson.hint, 17)
		_button(page, "返回目录", _browse)
		if guide.mode == "active": _button(page, "回到当前任务", _read.bind(""))
		return
	var number := Lessons.MAIN.find(lesson) + 1
	var progress := "%d / %d" % [number, Lessons.MAIN.size()] if number > 0 else "新见闻"
	if id == "founding":
		progress = "待抉择"
	_line("氏族纪事   ·   %s      %s" % [lesson.chapter, progress], 13, true)
	_line(lesson.title, 19, true)
	var text := String(lesson.hint if hint else lesson.body)
	if id == "market" and not hint:
		var economy = ui._player_controller.get_economy_facade()
		var market: Dictionary = economy.market_cell_snapshot(guide.home) if economy != null else {}
		match int(market.get("market_scope", -1)):
			WorldDifficulty.MarketScope.NATIONAL:
				text = "各聚落共享全国市场，未划区的矿镇也能买到外地粮食。挑一种食物，对照全国库存、价格与本地生产和消耗。国库物资另计。"
			WorldDifficulty.MarketScope.ADMIN_DISTRICT:
				text = "每个行政区共享一个市场，未划区地块各自独立。挑一种食物，看看区内库存和价格。跨市场供货要靠贸易运输，国库物资另计。"
	_line(text)
	var message := String(guide.feedback.get(id, status))
	if id == "review" and not guide.tax_change.is_empty():
		message = guide.tax_change
	if not message.is_empty():
		_line(message.left(100), 14, true)
	var actions := _row()
	_button(actions, lesson.action, _locate)
	if guide.mode == "manual" or guide.dawn:
		_button(actions, "返回目录", _browse)
	elif id not in guide.PRACTICE:
		_button(actions, "已看懂", _acknowledge)
	elif not reading.is_empty():
		_button(actions, "返回目录", _browse)
	var tools := _row()
	_button(tools, "正文" if hint else "提示", _toggle_hint)
	_button(tools, "目录" if guide.events().is_empty() else "见闻", _browse)
	var unread_event: bool = guide.mode == "finished" and Lessons.EVENTS.has(lesson) \
			and not guide.completed.has(id) and not guide.skipped.has(id)
	if guide.mode != "manual" and (reading.is_empty() or unread_event) and id != "founding":
		_button(tools, "跳过", _skip)
	_button(tools, "换边", _switch_side)
	_button(tools, "收起", _collapse)
	for button: Button in tools.get_children():
		button.flat = true
		for state in ["normal", "hover", "pressed", "focus"]:
			var style := StyleBoxFlat.new()
			style.bg_color = Color.TRANSPARENT if state == "normal" else Color("e4cda6")
			style.set_corner_radius_all(4)
			button.add_theme_stylebox_override(state, style)


func _show_chapter(chapter: int) -> void:
	index_chapter = chapter
	_update()


func _ask_to_end() -> void:
	confirming_end = true
	_update()


func _dawn_index() -> void:
	if confirming_end:
		_line("要结束本局引导吗？", 19, true)
		_line("暂时收起会保留任务，可从书签继续。结束后仍能查手册，本局将停止记录教学进度。", 17)
		_button(page, "回到进度", _read.bind(""))
		_button(page, "暂时收起", _collapse)
		_button(page, "结束本局引导", _set_mode.bind("manual"))
		return
	var current: String = guide.current().get("id", "") if guide.mode == "active" else ""
	if index_chapter < 0:
		_line("氏族纪事  /  全部章节", 19, true)
		for chapter in guide.Dawn.STEPS.size():
			var prefix := "序章" if chapter == 0 else "第%d章" % chapter
			var mark := "  ·  当前" if current != "" and guide.chapter() == chapter else ""
			_button(page, "%s    %s%s" % [prefix, guide.Dawn.TITLES[chapter], mark], _show_chapter.bind(chapter))
	else:
		var prefix := "序章" if index_chapter == 0 else "第%d章" % index_chapter
		_line("%s  /  %s" % [prefix, guide.Dawn.TITLES[index_chapter]], 19, true)
		var ids: Array = guide.Dawn.STEPS[index_chapter].duplicate()
		if index_chapter == 0: ids.push_front("founding")
		for id in ids:
			var mark := "查阅"
			if id == current: mark = "当前"
			elif guide.completed.has(id): mark = "已做"
			elif not guide.skipped_by(id).is_empty(): mark = "略过"
			var row := _button(page, "%s  ·  %s" % [mark, guide.Dawn.lesson(id).title], _read.bind(id))
			if id == current:
				row.add_theme_color_override("font_color", UITokens.CHRONICLE_RED)
		_button(page, "全部章节", _show_chapter.bind(-1))
	var controls := _row()
	if guide.mode == "active":
		_button(controls, "回到进度", _read.bind(""))
		_button(controls, "结束引导…", _ask_to_end)
	else:
		_button(controls, "收起目录", _collapse)


func _index() -> void:
	if guide.dawn:
		_dawn_index()
		return
	_line("氏族纪事  ·  目录", 19, true)
	var scroll := preload("res://scenes/ui/clan_guide_index.tscn").instantiate() as ScrollContainer
	var rows := clampi(floori(size.y * 0.4 / 36), 3, 7)
	scroll.custom_minimum_size.y = rows * 36 - 4
	page.add_child(scroll)
	var items := scroll.get_node("Items") as VBoxContainer
	for entry in Lessons.EVENTS + Lessons.MAIN:
		var id := String(entry.id)
		var reason: String = ui._player_controller.panel_access.lock_reason(id)
		var mark: String = "已学" if guide.completed.has(id) else ("略过" if guide.skipped.has(id) else entry.chapter)
		var button := _button(items, "%s · %s" % [mark, entry.title], _read.bind(id))
		button.tooltip_text = reason
		button.disabled = not reason.is_empty()
	var controls := _row()
	if guide.mode == "manual":
		_button(controls, "收起目录", _collapse)
	elif guide.mode == "finished":
		if not guide.events().is_empty():
			_button(controls, "新见闻", _expand)
		_button(controls, "收起目录", _collapse)
		_button(controls, "不再显示", _set_mode.bind("off"))
	else:
		_button(controls, "回到进度", _read.bind(""))
		_button(controls, "结束引导", _set_mode.bind("off"))


func _read(id: String) -> void:
	confirming_end = false
	browsing = false
	reading = id
	_update()


func _browse() -> void:
	if guide.dawn and reading.is_empty(): index_chapter = guide.chapter()
	reading = ""
	browsing = true
	_update()


func _collapse() -> void:
	if guide.dawn:
		confirming_end = false
		browsing = false
		reading = ""
	guide.collapsed = true
	_update()


func _toggle_hint() -> void:
	hint = not hint
	_update()


func _switch_side() -> void:
	switched = not switched
	_place()


func _skip() -> void:
	var id := String(lesson.id)
	reading = ""
	if guide.mode == "finished" and Lessons.EVENTS.has(lesson):
		var remaining: Array = guide.events()
		remaining.erase(lesson)
		if remaining.is_empty():
			guide.collapsed = true
		else:
			reading = remaining[0].id
	if guide.completed.has(id):
		_update()
	else:
		guide.finish(id, true)


func _acknowledge() -> void:
	var id := String(lesson.id)
	var target := Routes.target(ui, guide, id)
	if target == null or not target.is_visible_in_tree():
		status = "先打开对应页面，看看本局的实际情况。"
		_update()
		return
	if id == "production" and guide.built_cell >= 0:
		var row := Routes.building_row(ui._right_panel, guide)
		if int(row.get("count_raw", 0)) < 1:
			status = "等建造完成后再回访。若已拆除，可跳过本节。"
			_update()
			return
	reading = ""
	if guide.mode == "finished" and not Lessons.EVENTS.has(lesson):
		browsing = true
	elif guide.mode == "finished":
		var remaining: Array = guide.events()
		remaining.erase(lesson)
		if remaining.is_empty():
			guide.collapsed = true
		else:
			reading = remaining[0].id
	guide.finish(id)


func _locate() -> void:
	if coach != null and reading.is_empty() and guide.mode == "active":
		coach.locate()
		await get_tree().process_frame
		return
	var id := String(lesson.id)
	status = Routes.locate(ui, guide, id)
	_update()
	var revision := _revision
	await get_tree().process_frame
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if revision != _revision or not card.visible:
		return
	var control := Routes.target(ui, guide, id)
	if control == null or not control.is_visible_in_tree():
		return
	if id == "production":
		var row := Routes.building_row(ui._right_panel, guide)
		if not row.is_empty():
			status = "%s · %s" % [row.name, row.status]
			_update()
	var rect := control.get_global_rect().intersection(get_global_rect())
	var parent := control.get_parent_control()
	while parent != null:
		if parent.clip_contents:
			rect = rect.intersection(parent.get_global_rect())
		parent = parent.get_parent_control()
	if rect.has_area():
		outline.global_position = rect.position
		outline.size = rect.size
		outline.show()
		highlight_timer.start(2.5)
