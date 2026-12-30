extends Control

const Copy = preload("res://scripts/ui/council/council_text.gd")
const Routes = preload("res://scripts/ui/council/council_routes.gd")
const INK = UITokens.DOSSIER_INK
const RED = UITokens.DOSSIER_OXBLOOD
const SOFT = UITokens.DOSSIER_INK_SOFT
const GREEN = UITokens.DOSSIER_VERDIGRIS
const TABS := ["可做的事", "跟进中", "施政史"]
var ui: GameUIManager
var player: PlayerController
var session
var entry: Button
var sheet: PanelContainer
var page: VBoxContainer
var scroll: ScrollContainer
var status: Label
var tabs: Array[Button] = []
var active := 0
var expanded := "land"
var offsets := [0, 0, 0]
var _rows := []
var _signature := []
var _bindings := {}
var _first_unread := 0
var _displayed := 0
var _limit := 30
var _history_year := -1
var _annual := false
var _map_labels := []
var _bar: Control
var _markers: Control
var _last_notice := ""
var _prior_notice := -1

func mount(manager: GameUIManager, controller: PlayerController) -> void:
	ui = manager
	player = controller
	session = player.panel_access.council
	name = "CouncilOverview"
	var hud := ui.get_node("UIRoot/HUDLayer")
	_bar = hud.get_node("CountryActionBar")
	_markers = hud.get_node("DecisionMarkerLayer")
	entry = _button(hud, "国事总览", open)
	entry.name = "CouncilEntry"
	entry.hide()
	entry.clip_text = true
	entry.focus_mode = Control.FOCUS_NONE
	for i in 4:
		var label := _text(hud, "", 15, RED)
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.add_theme_stylebox_override("normal", _paper(4, 1))
		label.hide()
		_map_labels.append(label)
	hide()
	ui.get_node("UIRoot/PanelLayer").add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	sheet = PanelContainer.new()
	add_child(sheet)
	sheet.add_theme_stylebox_override("panel", _paper(15, 2))
	var body := VBoxContainer.new()
	sheet.add_child(body)
	body.add_theme_constant_override("separation", 8)
	var head := HBoxContainer.new()
	body.add_child(head)
	_text(head, "国事总览", 26, RED).add_theme_font_override("font", UITokens.dossier_font("serif"))
	_button(head, "返回地图", close)
	var nav := HBoxContainer.new()
	body.add_child(nav)
	for i in TABS.size():
		var button := _button(nav, TABS[i], _tab.bind(i))
		button.toggle_mode = true
		button.custom_minimum_size.y = 48
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		tabs.append(button)
	status = _text(body, "", 15, SOFT)
	scroll = ScrollContainer.new()
	body.add_child(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	page = VBoxContainer.new()
	page.size_flags_horizontal = SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 9)
	scroll.add_child(page)
	resized.connect(_place)
	page.minimum_size_changed.connect(_place, CONNECT_DEFERRED)
	_place()
	session.published.connect(_publish)
	_publish(session.frame)

func _place() -> void:
	var margin := 8 if size.x < 640 or size.y < 600 else 22
	var portrait := size.y > size.x
	var usable := size - 2 * Vector2(margin, margin)
	var width := minf(usable.x, 780 if portrait else 556)
	var height := usable.y
	var top := float(margin)
	if portrait:
		var content := page.get_combined_minimum_size().y + maxf(144.0, scroll.position.y) + 42.0
		height = minf(size.y * 0.68, maxf(390, content))
		top = minf(82, maxf(margin, size.y - height - margin))
	sheet.position = Vector2((size.x - width) * 0.5 if portrait else margin, top)
	sheet.size = Vector2(width, height)

func _paper(padding: int, border: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = UITokens.DOSSIER_PAPER
	box.set_border_width_all(border)
	box.border_color = UITokens.DOSSIER_BRASS
	box.set_content_margin_all(padding)
	box.shadow_size = border * 3
	box.shadow_color = Color(0.12, 0.06, 0.02, 0.26)
	return box

func _text(parent: Node, content: String, points := 16, color := INK) -> Label:
	var label := Label.new()
	label.text = content
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", UITokens.dossier_font("sans"))
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

func _button(parent: Node, caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 46
	button.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	button.add_theme_font_size_override("font_size", 16)
	for state in ["normal", "hover", "pressed", "focus"]:
		button.add_theme_stylebox_override(state, UITokens.chronicle_button_style(state))
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_focus_color", RED)
	button.add_theme_color_override("font_hover_color", RED)
	for key in ["font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(key, UITokens.DOSSIER_PAPER)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func _available() -> bool:
	return (is_instance_valid(player) and ui._map != null and _bar.is_visible_in_tree()
		and not ui._loading_overlay.visible and not player.clan_guide.dawn
		and not ui.is_player_workspace_open() and not Routes.editing_dispatch(ui) and not ui.is_narrative_event_modal_open()
		and not ui.is_era_ceremony_playing() and not ui.is_family_founding_modal_open()
		and not player.family_founding_locked() and player.player_confirmation_reason().is_empty())

func _process(_delta: float) -> void:
	var available := _available()
	if visible and not available: close()
	entry.visible = available and not visible
	if entry.visible:
		var width := minf(332 if not _last_notice.is_empty() else 156, _bar.size.x)
		entry.size = Vector2(width, 46)
		entry.position = _bar.position + Vector2((_bar.size.x - width) / 2, -entry.size.y - 4)
	if visible and active == 0 and expanded == "land": _mark_sites()

func _mark_sites() -> void:
	var sites: Array = session.frame.get("frontier", [])
	for i in _map_labels.size():
		var label: Label = _map_labels[i]
		label.hide()
		if i >= sites.size(): continue
		var site: Dictionary = sites[i]
		if not _markers._can_show(site.cell): continue
		var point: Vector2 = get_global_transform_with_canvas().affine_inverse() * _markers._screen_center(site.cell)
		label.text = "%d · %d天" % [site.cell, site.travel]
		label.reset_size()
		label.position = point - label.size * 0.5
		label.visible = Rect2(Vector2.ZERO, size).encloses(label.get_rect()) and not sheet.get_rect().intersects(label.get_rect())

func _gui_input(event: InputEvent) -> void:
	if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed:
		if not sheet.get_rect().has_point(event.position):
			accept_event()
			close()

func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()

func close() -> void:
	offsets[active] = scroll.scroll_vertical
	hide()
	for label in _map_labels: label.hide()
	_update_entry()

func open() -> void:
	if not _available(): return
	_first_unread = session.seen
	_rows = session.frame.get("records", []).duplicate()
	_rows.sort_custom(func(a, b): return a.serial > b.serial)
	if _displayed > session.seen: active = 0
	show()
	_refresh(true)
	scroll.set_deferred("scroll_vertical", 0 if _displayed > _first_unread else offsets[active])

func _tab(index: int) -> void:
	offsets[active] = scroll.scroll_vertical
	if index == 2:
		_annual = false
		_history_year = -1
	active = index
	_refresh(true)
	scroll.set_deferred("scroll_vertical", offsets[index])

func _expand(key: String) -> void:
	expanded = "" if expanded == key else key
	_refresh(true)
	if _bindings.has("go/" + key): scroll.ensure_control_visible.call_deferred(_bindings["go/" + key])

func _publish(frame: Dictionary) -> void:
	var serial := int(frame.get("serial", 0))
	var records: Array = frame.get("records", [])
	if visible or _displayed != serial or records.size() != _rows.size() or _prior_notice != session.seen:
		_rows = records.duplicate()
		_rows.sort_custom(func(a, b): return a.serial > b.serial)
	_displayed = serial
	_update_entry()
	if visible: _refresh(false)

func _update_entry() -> void:
	_prior_notice = session.seen
	_last_notice = ""
	if _displayed > session.seen and not _rows.is_empty(): _last_notice = Copy.headline(_rows[0])
	entry.text = "国事总览" if _last_notice.is_empty() else "国事总览  ·  " + _last_notice
	entry.tooltip_text = _last_notice

func _refresh(force: bool) -> void:
	var f: Dictionary = session.frame
	var waiting := _rows.filter(func(r): return r.open)
	var signature := [active, expanded, _displayed, _limit, _annual, _history_year, f.get("summaries", []),
		floori(float(f.get("day", 0)) / f.get("year_length", 365))]
	for g in f.get("goals", []):
		signature.append([g.key, g.reason, g.subject, g.cell, g.actions, g.get("sites", []), g.get("speaker", {}), g.get("other", {})])
		if g.key == expanded:
			var source: Dictionary = g.get("research_source", {})
			signature.append([source.get("type", -1), source.get("cell", -1)])
			signature.append([g.has("employment_plan"), g.get("options", PackedInt32Array()), g.get("studies", {}).keys()])
			for item in g.get("sectors", []): signature.append([item.type, item.speaker])
	status.text = "%s　%d 件跟进中　·　点击候选只定位，由你确认" % [WorldClock.date_text_for_day(f.get("day", 0), f.get("year_length", 365)), waiting.size()]
	if not force and signature == _signature:
		_update_figures(f)
		return
	_signature = signature
	for label in _map_labels: label.hide()
	for child in page.get_children():
		page.remove_child(child)
		child.queue_free()
	_bindings.clear()
	for i in tabs.size():
		tabs[i].set_pressed_no_signal(active == i)
		tabs[i].add_theme_color_override("font_focus_color", UITokens.DOSSIER_PAPER if active == i else RED)
	if active == 0:
		var news := _rows.filter(func(r): return r.serial > _first_unread)
		if not news.is_empty():
			_button(page, "新进展  ·  共 %d 件，查看记录" % news.size(), _tab.bind(2))
			for title in Copy.news_lines(news).slice(0, 2): _text(page, title, 16, RED)
			session.seen = _displayed
		if f.get("goals", []).is_empty(): _text(page, "等待首日结算。先在地图选择母城，可查看人口、资源和家族。")
		for goal in f.get("goals", []): _goal(goal, f)
		_update_figures(f)
	elif active == 1:
		_history(waiting, int(f.get("year_length", 365)))
	else:
		session.seen = _displayed
		var length := int(f.get("year_length", 365))
		if _annual:
			_button(page, "返回全部记录", _tab.bind(2))
			_text(page, "按结案年份统计。未结事项仍在跟进，已归档的明细只计一次。", 15, SOFT)
			for year in f.get("years", []): _summary(year, length)
			if f.get("years", []).is_empty(): _text(page, "暂无已结事项。")
		else:
			_button(page, "按年回看" if _history_year < 0 else "第 %d 年 · 返回年度汇总" % (_history_year + 1), _annual_index)
			var subset := _rows if _history_year < 0 else _rows.filter(func(row): return not row.open and floori(float(row.date) / length) == _history_year)
			_history(subset, length)

func _update_figures(f: Dictionary) -> void:
	for goal in f.get("goals", []):
		if _bindings.has(goal.key): _bindings[goal.key].text = Copy.advice(player, goal, f)
		if goal.has("research_source") and _bindings.has("supply"): _bindings.supply.text = Copy.research_supply(player, goal.research_source)
		if goal.key == "work" and _bindings.has("plans"): _bindings.plans.text = Copy.proposals(player, goal)
		for id in goal.get("studies", {}):
			var study := "study/" + str(id)
			if _bindings.has(study): _bindings[study].text = Copy.study_progress(goal.studies[id])
		for item in goal.get("sectors", []):
			var sector := "sector/" + str(item.type)
			if _bindings.has(sector):
				_bindings[sector].text = "到岗 %d 人，产出 %s，售出 %s" % [item.filled,
					String.num(item.output / 1000.0, 2), String.num(item.sold / 1000.0, 2)]
	for row in _rows:
		if _bindings.has(row.id): _bindings[row.id].text = Copy.details(player, row, f.get("year_length", 365))

func _actions() -> HFlowContainer:
	var flow := HFlowContainer.new()
	page.add_child(flow)
	return flow

func _link(flow: Control, action: String, cell := -1, subject := -1, caption := "") -> Button:
	var button := _button(flow, Copy.ACTIONS.get(action, action) if caption.is_empty() else caption, _locate.bind(action, cell, subject))
	button.set_meta("route", action)
	button.set_meta("subject", subject)
	return button

func _locate(action: String, cell: int, subject: int) -> void:
	if action == "site" and not session.frame.get("frontier", []).any(func(site): return site.cell == cell):
		status.text = "该地点的条件已变化，请重新比较。"
		return
	var reason := Routes.locate(ui, player, action, cell, subject)
	if not reason.is_empty(): status.text = reason
	else: close()

func _goal(goal: Dictionary, f: Dictionary) -> void:
	var selected: bool = expanded == goal.key
	var choice := _button(page, ("－  " if selected else "＋  ") + Copy.title(goal), _expand.bind(goal.key))
	choice.alignment = HORIZONTAL_ALIGNMENT_LEFT
	choice.custom_minimum_size.y = 48
	choice.add_theme_font_size_override("font_size", 18)
	if selected:
		choice.add_theme_color_override("font_color", RED)
		choice.add_theme_stylebox_override("normal", UITokens.chronicle_button_style("pressed", true))
	choice.set_meta("goal", goal.key)
	_bindings["go/" + goal.key] = choice
	if not selected: return
	_bindings[goal.key] = _text(page, Copy.advice(player, goal, f), 17)
	_text(page, Copy.adviser(player, goal.speaker), 15, SOFT)
	if goal.has("employment_plan"):
		_bindings.plans = _text(page, Copy.proposals(player, goal), 16, GREEN)
	elif goal.has("other") and not goal.other.is_empty():
		var byline := "兼任财政顾问" if goal.key == "work" else "兼任产业顾问"
		if not Copy.same_person(goal.speaker, goal.other): byline = Copy.adviser(player, goal.other)
		_text(page, byline + "　" + Copy.other_view(goal.key), 16, GREEN)
	if goal.key == "science":
		if goal.has("research_source"):
			var source: Dictionary = goal.research_source
			_bindings.supply = _text(page, Copy.research_supply(player, source), 16, GREEN)
			var supply := _actions()
			_link(supply, "producer", source.cell, source.type, "查看" + Copy.building(player, source.type))
			_link(supply, "market", source.cell)
		for id in goal.get("studies", {}):
			var study_row := _actions()
			_link(study_row, "technology", -1, id, Copy.tech(player, id))
			var progress := _text(study_row, Copy.study_progress(goal.studies[id]))
			progress.custom_minimum_size.x = 202
			progress.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			_bindings["study/" + str(id)] = progress
		if not goal.get("options", PackedInt32Array()).is_empty():
			_text(page, "符合研究条件的候选，点击可查看效果。", 15, SOFT)
			var compare := _actions()
			for id in goal.options: _link(compare, "technology", -1, id, Copy.tech(player, id))
	if not goal.get("sites", []).is_empty():
		var sites := _actions()
		for item in goal.sites:
			var b := _link(sites, "site", item.cell, -1, "%d 地块 · %d 天" % [item.cell, item.travel])
			b.tooltip_text = "从 %d 出发，首份报价最多可迁 %d 人。查看人选与物资。" % [item.source, item.maximum]
	for sector in goal.get("sectors", []):
		var line := _actions()
		var building := _link(line, "industry", goal.cell, sector.type, "查看" + Copy.building(player, sector.type))
		building.set_meta("industry_type", sector.type)
		var figures := _text(line, "")
		figures.custom_minimum_size.x = 230
		figures.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_bindings["sector/" + str(sector.type)] = figures
		var relation := Copy.interest(sector.speaker)
		if not sector.speaker.is_empty() and not Copy.same_person(goal.speaker, sector.speaker):
			relation = Copy.adviser(player, sector.speaker)
		if not relation.is_empty(): _text(page, relation, 15, RED)
	var actions := _actions()
	for action in goal.actions: _link(actions, action, goal.cell, goal.subject)

func _history(rows: Array, length: int) -> void:
	var current_year := floori(float(session.frame.get("day", 0)) / length)
	if rows.is_empty(): _text(page, "暂无跟进中的决定。" if active == 1 else "暂无施政记录。")
	for row in rows.slice(0, _limit):
		var year := floori(float(row.date) / length)
		var tag := "　永久保留" if row.major or row.pinned else ""
		_text(page, WorldClock.date_text_for_day(row.date, length) + tag, 15, SOFT)
		_bindings["entry/" + str(row.id)] = _text(page, Copy.headline(row), 18, RED)
		var detail := Copy.details(player, row, length)
		if not detail.is_empty() or row.open: _bindings[row.id] = _text(page, detail)
		var opinion := Copy.original_opinion(player, row)
		if not opinion.is_empty(): _text(page, "当时建议　" + opinion, 16, GREEN)
		if row.kind != "office": _text(page, Copy.adviser(player, row.speaker), 15, SOFT)
		if row.open and row.has("handler") and not Copy.same_person(row.speaker, row.handler):
			_text(page, "现由国事总览跟进" if row.handler.is_empty() else "接手跟进　" + Copy.adviser(player, row.handler), 15, RED)
		if row.has("employment_plan"):
			_text(page, Copy.proposals(player, row), 15, GREEN)
		else:
			var note := Copy.alternate_opinion(player, row)
			if not note.is_empty(): _text(page, note, 15, GREEN)
		if row.has("treasury") and not opinion.is_empty():
			_text(page, "当时国库 %s，母城待业 %d 人、空岗 %d 个。" % [Copy.money(row.treasury), row.unemployed, row.vacancies], 15, SOFT)
		var actions := _actions()
		if row.get("unlocked", false): _link(actions, "politics")
		if (row.status == "check_sales" or row.kind == "sales") and row.has("processor"):
			_link(actions, "industry", row.cell, row.processor, "查看" + Copy.building(player, row.processor))
		if row.kind == "sales":
			_link(actions, "market", row.cell)
			for earlier in _rows:
				if earlier.get("followup", -1) == row.id:
					_button(actions, "回看营造记录 %d" % earlier.id, _show_record.bind(earlier.id))
		elif row.has("followup") and _rows.any(func(next): return next.id == row.followup):
			_button(actions, "回看销路", _show_record.bind(row.followup))
		if row.kind == "expedition" and row.open: _link(actions, "progress")
		if row.kind == "expedition" and row.status == "available" and row.cell >= 0 and session.frame.get("frontier", []).any(func(s): return s.cell == row.cell):
			var revisit := _link(actions, "site", row.cell, -1, "核对当前报价")
			revisit.name = "QuotedSite%d" % row.id
			revisit.set_meta("target", row.cell)
		if row.status in ["CLAIMED", "RELOCATED"]: _link(actions, "geography", row.cell)
		if row.kind == "demolish" and row.cell >= 0: _link(actions, "buildings", row.cell)
		if row.kind == "family" and row.cell >= 0: _link(actions, "families", row.cell)
		if row.kind == "research_policy": _link(actions, "technology")
		if row.has("research_source"):
			_link(actions, "technology")
			_link(actions, "market", row.research_source.cell)
		if row.kind == "remove": _link(actions, "technology", -1, row.subject)
		if row.kind == "reward": _link(actions, "era")
		if row.kind in ["district", "capital", "regime", "law", "ideology"] and player.panel_access.lock_reason("politics").is_empty():
			_link(actions, {"district":"districts", "ideology":"ideology"}.get(row.kind, "politics"))
		if row.kind in ["tax", "research", "build", "diplomacy", "military", "budget", "era", "trade", "war", "peace"]:
			var key: String = {"tax":"tax", "research":"technology", "build":"market" if row.status == "check_sales" else "industry",
				"budget":"treasury", "trade":"diplomacy", "war":"diplomacy", "peace":"diplomacy"}.get(row.kind, row.kind)
			if player.panel_access.lock_reason(key).is_empty(): _link(actions, key, row.cell, row.subject)
		if not row.major and not row.pinned: _button(actions, "载入史册", _keep.bind(row.id))
		if active == 2 and year < current_year:
			_link(actions, "annual", -1, year)
		page.add_child(HSeparator.new())
	if rows.size() > _limit: _button(page, "查看更多", _more)

func _show_record(id: int) -> void:
	for i in _rows.size():
		if _rows[i].id != id: continue
		_limit = maxi(_limit, i + 1)
		active = 2
		_annual = false
		_history_year = -1
		_refresh(true)
		scroll.ensure_control_visible.call_deferred(_bindings["entry/" + str(id)])
		return
	status.text = "该记录已纳入年度汇总。"

func _annual_index() -> void:
	_annual = true
	_refresh(true)
	scroll.set_deferred("scroll_vertical", 0)

func _annual_details(year: int) -> void:
	_history_year = year
	_annual = false
	_refresh(true)
	scroll.set_deferred("scroll_vertical", 0)

func _summary(year: Dictionary, length: int) -> void:
	_text(page, "第 %d 年" % (year.year + 1), 18, RED)
	for line in Copy.year_lines(year): _text(page, line)
	var actions := _actions()
	if _rows.any(func(row): return not row.open and floori(float(row.date) / length) == year.year):
		_button(actions, "查看保留的明细", _annual_details.bind(year.year)).set_meta("history_year", year.year)
	if (year.year + 1) * length <= int(session.frame.day): _link(actions, "annual", -1, year.year)
	page.add_child(HSeparator.new())

func _more() -> void:
	_limit += 30
	_refresh(true)

func _keep(id: int) -> void:
	if session.keep(id): _refresh(true)
	else: status.text = "记录已变化，请重新查看。"
