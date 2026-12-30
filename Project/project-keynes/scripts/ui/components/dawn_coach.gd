extends Node

const Routes = preload("res://scripts/ui/game_ui/clan_guide_routes.gd")
const Scenes := {"home":1, "harvest":0}
const Help = preload("res://scripts/ui/components/dawn_guidance.gd")
var more := false
var instruction: Label
var primary: Button
var locator: Button
var answers: HBoxContainer
var shown_question := {}
var pressed_question := {}
var misread := false
var action := ""
var pressed_action := ""
var candidate_info := {}
const PageSteps := ["home", "population", "resources", "market", "consumer", "treasury", "review", "settlement", "politics", "military", "expenses", "diplomacy"]
var book
var guide
var player: PlayerController
var ui: GameUIManager
var bubble := Label.new()
var data_label: Label
var requested := ""
var last_step := ""
var focus_pending := false
var moved_for_target := 0
var refresh_until := 0
var saving := false
var dirty := true
var elapsed := 0.0
var pins := {}
var staffing: ProgressBar
var candidate_family := 0
var candidate_cells := {}
var quote_queue: Array[int] = []
var quote_attempts := 0


func setup(owner, controller: PlayerController) -> void:
	book = owner
	ui = book.ui
	guide = book.guide
	player = controller
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	bubble.add_theme_font_size_override("font_size", 15)
	bubble.add_theme_color_override("font_color", Color("fff1ca"))
	var style := StyleBoxFlat.new()
	style.bg_color = Color("382c20")
	style.set_corner_radius_all(5)
	style.set_content_margin_all(9)
	bubble.add_theme_stylebox_override("normal", style)
	bubble.hide()
	book.add_child(bubble)
	book.draw.connect(_draw_map)
	guide.results_updated.connect(_published)
	ui.pause_toggled.connect(_clock_changed)
	ui.speed_selected.connect(_speed_changed)
	if not UIAnimation.reduced_motion():
		var pulse := create_tween().set_loops()
		pulse.tween_property(book.outline, "modulate:a", 0.55, 0.8)
		pulse.tween_property(book.outline, "modulate:a", 1.0, 0.8)


func _clock_changed(paused: bool) -> void:
	if guide.mode == "active" and paused and guide.current().get("id") == "clock":
		guide.finish("clock")


func _speed_changed(_speed: float) -> void:
	if guide.mode == "active" and guide.current().get("id") == "speed":
		guide.finish("speed")


func _published() -> void:
	dirty = true


func render() -> void:
	if book.lesson.is_empty():
		book._set_mode("manual")
		return
	var step: Dictionary = book.lesson
	var id: String = step.id
	if last_step != id:
		last_step = id
		if id == "settlement" and guide.new_cell >= 0:
			if ui._colonization_panel.visible: ui._colonization_panel.close_panel.call_deferred()
			player.focus_map_cell.call_deferred(guide.new_cell)
		requested = ""
		moved_for_target = 0
		refresh_until = Time.get_ticks_msec() + 1000
		if guide.checkpoint < step.chapter_id:
			_save_chapter.call_deferred(step.chapter_id)
	var header: HBoxContainer = book._row()
	var portrait := TextureRect.new()
	var crop := AtlasTexture.new()
	crop.atlas = preload("res://assets/ui/family_folio/scene_01.webp")
	crop.region = Rect2(375, 179, 98, 98)
	portrait.texture = crop
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.custom_minimum_size = Vector2(50, 50)
	header.add_child(portrait)
	var title := Label.new()
	title.text = "%s   /   %s\n%s" % ["序章" if step.chapter_id == 0 else "第%d章" % step.chapter_id, step.chapter, step.title]
	title.add_theme_color_override("font_color", UITokens.CHRONICLE_RED)
	title.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	title.add_theme_font_size_override("font_size", 19)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	if Scenes.has(id):
		var art := TextureRect.new()
		art.texture = load("res://assets/ui/family_folio/scene_%02d.webp" % Scenes[id])
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.custom_minimum_size.y = 111
		book.page.add_child(art)
		UIAnimation.crossfade(art, UITokens.ANIM_FAST)
	book._line("长老   “%s”" % step.body, 17)
	if id == "market":
		var route: HBoxContainer = book._row()
		for text in ["产业", "→", "集市", "→", "族人"]:
			var stop := Label.new()
			stop.text = text
			stop.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
			stop.add_theme_font_size_override("font_size", 15)
			stop.add_theme_color_override("font_color", UITokens.CHRONICLE_RED)
			route.add_child(stop)
			if text == "→" and not UIAnimation.reduced_motion():
				var flow := stop.create_tween().set_loops()
				flow.tween_property(stop, "modulate:a", 0.3, 0.6)
				flow.tween_property(stop, "modulate:a", 1.0, 0.6)
	book._line("", 18, true)
	instruction = book.page.get_child(-1)
	book._line("", 17)
	data_label = book.page.get_child(-1)
	if id == "production":
		staffing = ProgressBar.new()
		staffing.show_percentage = false
		staffing.custom_minimum_size.y = 9
		staffing.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for part in ["background", "fill"]:
			var bar := StyleBoxFlat.new()
			bar.bg_color = Color("d6c29e") if part == "background" else Color("517760")
			bar.set_corner_radius_all(4)
			staffing.add_theme_stylebox_override(part, bar)
		book.page.add_child(staffing)
		staffing.hide()
	dirty = true
	if book.hint:
		book._line(step.hint, 16)
	if id == "review" and guide.can_restore_tax():
		book._button(book.page, "恢复调整前的税率", _restore_tax)
	var message: String = guide.feedback.get(id, book.status)
	if not message.is_empty():
		book._line(message.left(88), 14, true)
	_actions(id)
	_sync_action(step)


func _actions(id: String) -> void:
	if id == "decision":
		var choices = book._row()
		book._button(choices, "再投资一次", _decide.bind("build"))
		book._button(choices, "先查税负", _decide.bind("treasury"))
	else:
		primary = book._button(book.page, "", _act)
		primary.button_down.connect(func(): pressed_action = action)
		primary.custom_minimum_size.y = 48
		primary.theme_type_variation = &"PKSealPrimaryButton"
		for state in ["normal", "hover", "pressed", "disabled", "focus"]:
			primary.remove_theme_stylebox_override(state)
		for color in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			primary.add_theme_color_override(color, UITokens.PAPERCUT_SEAL_GOLD)
		primary.hide()
	if id == "fieldwork":
		answers = book._row()
		for label in ["需求多", "供给多", "一样多"]:
			var choice: Button = book._button(answers, label, _answer.bind(answers.get_child_count()))
			choice.button_down.connect(func(): pressed_question = shown_question)
		answers.hide()
	var tools: HBoxContainer = book._row()
	book._button(tools, "收起提示" if book.hint else "提示", book._toggle_hint)
	book._button(tools, "收起工具" if more else "更多", _toggle_more)
	book._button(tools, "收起", book._collapse)
	locator = null
	if more or book.hint:
		if id not in ["founding", "recap", "decision", "harvest", "clock", "speed", "station"]:
			locator = book._button(book.page, "带我去当前页面", locate)
	if more:
		var extra = book._row()
		book._button(extra, "手册", book._browse)
		book._button(extra, "换边", book._switch_side)
		if id not in ["founding", "recap"]: book._button(extra, "跳过", book._skip)
		if guide.Dawn.SKIP.has(id):
			book._line("跳过后" + guide.Dawn.SKIP[id].note, 15)
		book._button(book.page, "重新练习本章…", _confirm_retry.bind(book.lesson.chapter_id))


func _toggle_more() -> void:
	more = not more
	book._update()


func _act() -> void:
	# 按下和释放之间，发布结果可能已改变。旧按钮不能替玩家确认另一个动作。
	if not is_instance_valid(primary) or book.lesson.is_empty(): return
	_sync_action(book.lesson)
	if pressed_action != action: return
	match action:
		"next": _advance()
		"open": locate()
		"budget":
			await get_node("/root/GameSave").wait_for_pending_io()
			if not is_inside_tree() or guide.current().get("id") != "treasury" or not player.player_confirmation_reason().is_empty(): return
			ui.pause_toggled.emit(true)
			locate()
		"resume":
			if player.player_confirmation_reason().is_empty() and player._world_clock.paused:
				ui.pause_toggled.emit(false)
		"market": _to_market()
		"march": _march()
		"graduate": _graduate()
		"close": ui.close_country_panel()
		"list": ui._right_panel.close_detail()
		"close_army": ui.close_military_dossier()
		"town": player.select_cell(ui._map.cell_at(guide.new_cell))


func _sync_action(step: Dictionary) -> void:
	var id: String = step.id
	if id == "decision":
		instruction.text = "› " + step.action
		return
	if not is_instance_valid(primary): return
	var target := Routes.target(ui, guide, step.target)
	var waiting := Help.waiting(guide, id, target)
	var paused: bool = player._world_clock.paused
	var prompt: String = step.action
	var label := ""
	action = ""
	if id == "recap":
		action = "graduate"
		label = "继续经营我的国家"
	elif id == "harvest":
		action = "market"
		label = "自己去查市场" if paused else "暂停时间，自己查市场"
	elif not player.player_confirmation_reason().is_empty() and id != "founding":
		prompt = "请先处理当前待答事项。"
	elif id == "fieldwork" and not ui._country_panel.is_panel_open() and ui.military_dossier_open():
		var selecting: bool = not player.military_arm_order().get("mode", "").is_empty()
		if not selecting and ui._military_dossier_context.get("cell", -1) == guide.new_cell:
			action = "town"
			prompt = "你点到了驻军。点同格的空地也能查看聚落。"
			label = "查看驻军所在的聚落"
		else:
			action = "close_army"
			prompt = "先退出军团指挥，再查新聚落的物资。"
			label = "取消选点，回到地图" if selecting else "关闭军务档案"
	elif waiting:
		prompt = "请求已提交，等待结算。"
		if id == "land": prompt = "等待开拓队抵达，可查看物资筹备。"
		if id == "production": prompt = "等新岗位有人到岗，再看实际产出。"
		if id == "station": prompt = "行军已下达，等待巡卫抵达。"
		if id == "review": prompt = "税率已变更，等待首次结算。" if guide.pending_tax.is_empty() else "税率调整已提交，等待生效。"
		if id == "recruit": prompt = "编制已提交，等待训练与补员。"
		if paused:
			action = "resume"
			label = "继续时间，等待结果"
		elif id == "land" and not is_instance_valid(target):
			action = "open"
			label = Help.Open[id]
	elif id == "station":
		var draft: Dictionary = player.military_arm_order()
		if draft.get("mode") == "move" and draft.get("corps_id") == guide.evidence.get("corps"):
			prompt = "再点一次同一金圈，确认行军。" if draft.get("target") == guide.new_cell else "点新聚落的金圈，预览行军目标。"
		else:
			action = "march"
			label = "选择行军目标"
	elif id == "treasury" and guide.evidence.has("reinvestment") and not paused:
		prompt = "再投资已结算。停下时间，看看还剩多少钱。"
		action = "budget"
		label = "暂停时间，查国库"
	elif id == "military" and not player.panel_access.lock_reason("military").is_empty():
		prompt = "继续时间，等待战团组织研究完成。"
		action = "resume" if paused else "open"
		label = "继续时间，等待研究" if paused else "查看研究队列"
	elif id in ["diplomacy", "peace"] and not player.panel_access.lock_reason("diplomacy").is_empty():
		prompt = "还未发现邻国。派巡卫探索，或从更多中跳过。"
		if player.panel_access.lock_reason("military").is_empty():
			action = "open"
			label = "打开军团页"
	elif id == "politics" and Help.district_pending(ui):
		prompt = "正在核对新聚落的归属与市场，保持暂停即可。"
	elif id in PageSteps and _seen():
		action = "next"
		label = Help.Next[id]
		prompt = Help.Observed.get(id, step.action)
		if id == "politics":
			var districts = ui._country_panel._politics_workspace._districts
			prompt = "新地是独立散地，未归区前不能立族。" if districts.selected_district_id() == districts.UNCOVERED_ID else "新地已经归区，核对本区家族名额。"
	elif id in ["clock", "speed"] and ui._country_panel.is_panel_open():
		action = "close"
		label = "关闭国家面板，回到地图"
	elif id == "market" and not ui._right_panel._object_detail_dialog.displayed_row("good").is_empty():
		prompt = "请回到生产地，找刚才产出的商品。"
		action = "list"
		label = "返回物资清单"
	elif id == "clock":
		prompt = "点播放后，再亲手暂停一次。" if paused else step.action
	elif id in ["build", "reinvest", "market", "fieldwork", "resources", "population", "consumer", "lodge", "settlement", "speed", "production"] and ui._country_panel.is_panel_open():
		action = "close"
		label = "关闭国家面板，回到地图"
	elif id == "dispatch" and ui._colonization_panel.visible and ui._colonization_panel._target_picking:
		prompt = "对照地点和路程，点地图上的金圈。"
	elif not is_instance_valid(target) or not target.is_visible_in_tree():
		if id == "market" and not guide.evidence.has("good"): prompt = "母城 → 经济 → 物资，选一种食物。"
		if id not in ["reinvest", "market", "fieldwork", "build", "resources", "population", "clock", "speed"] or book.hint:
			action = "open"
			label = Help.Open.get(id, "带我去")
	elif id in Help.Inspect:
		prompt = Help.Instructions[id]
		if id == "market" and not guide.evidence.has("good"): prompt = "选一种食物，比较日供给与需求。"
	elif id in ["dispatch", "recruit", "technology", "district", "politics", "peace", "ideology", "build", "lodge", "tax"]:
		prompt = Help.lesson_caption(step, ui, guide, player, target)
	elif id == "review": prompt = "等待税收数据发布。"
	primary.visible = not label.is_empty()
	primary.text = label
	instruction.text = "› " + prompt
	instruction.visible = id not in ["harvest", "recap"]
	if id == "fieldwork": _fieldwork()
	if is_instance_valid(locator):
		locator.visible = action.is_empty() and not waiting and not (id == "fieldwork" and answers.visible)


func _restore_tax() -> void:
	if not guide.can_restore_tax():
		book.status = "先继续时间，等下一次税收结算。"
	else:
		var result := player.request_command(&"country.tax.set_default", guide.evidence.original_tax)
		book.status = "" if result.ok else result.get("message", "请核对税率。")
	book._update()


func _confirm_retry(chapter: int) -> void:
	var popup := ConfirmationDialog.new()
	popup.title = "重新练习本章"
	popup.dialog_text = "切换到预设局势并替换练习进度。连续战役会先自动存档。"
	popup.confirmed.connect(_retry.bind(chapter))
	popup.canceled.connect(popup.queue_free)
	popup.confirmed.connect(popup.queue_free)
	book.add_child(popup)
	popup.popup_centered()


func _retry(chapter: int) -> void:
	var saves := get_node("/root/GameSave")
	await saves.wait_for_pending_io()
	var profile: String = saves.dawn_profile
	if profile == "campaign":
		var saved: Dictionary = await saves.request_autosave("dawn_before_practice")
		if not saved.ok:
			book.status = saved.message
			book._update()
			return
	var key: String = guide.Dawn.CHECKPOINTS[chapter]
	if not saves.use_dawn_profile("practice", "" if chapter == 0 else key):
		return
	var flow := get_node("/root/GameFlow")
	var result: Dictionary = flow.begin_new_game(guide.Dawn.config()) if chapter == 0 else flow.begin_load_game("autosave")
	if not result.ok:
		saves.use_dawn_profile(profile)
		book.status = result.message
		book._update()


func _save_chapter(chapter: int) -> void:
	var saves := get_node("/root/GameSave")
	if saving or saves.dawn_profile != "campaign" or guide.checkpoint >= chapter:
		return
	saving = true
	await saves.wait_for_pending_io()
	if not is_inside_tree() or guide.chapter() != chapter:
		saving = false
		return
	var previous: int = guide.checkpoint
	guide.checkpoint = chapter
	var result: Dictionary = await saves.save_dawn_checkpoint(chapter)
	saving = false
	if not result.ok:
		guide.checkpoint = previous
		book.status = result.get("message", "章首存档未写入。")
	elif guide.chapter() > chapter:
		_save_chapter.call_deferred(guide.chapter())


func _march() -> void:
	var corps := int(guide.evidence.get("corps", 0))
	if corps <= 0:
		locate()
		return
	ui.close_country_panel()
	if ui._right_panel.building_workspace_open(): ui._right_panel.close_detail()
	var result := player.begin_corps_order(corps, "move")
	if result.get("ok", false) and guide.new_cell >= 0:
		player.focus_cell(guide.new_cell)
	else:
		book.status = result.get("message", "请先选择一支在役军团。")
		book._update()


func _graduate() -> void:
	guide.completed.recap = true
	book._set_mode("manual")


func _decide(target: String) -> void:
	guide.evidence.decision = target
	guide.finish("decision")
	if target == "treasury":
		Routes.locate(ui, guide, target)


func _to_market() -> void:
	if not player._world_clock.paused and player.player_confirmation_reason().is_empty(): ui.pause_toggled.emit(true)
	if ui._right_panel.building_workspace_open(): ui._right_panel.close_detail()
	guide.finish("harvest")


func _advance() -> void:
	if not _seen(): return
	var id: String = book.lesson.id
	if id == "market":
		guide.evidence.market_note = "第 %d 天查看 · %s" % [player._world_clock.day_index(), Help.market_text(ui._right_panel, guide)]
	if id == "consumer":
		guide.evidence.consumer_note = "第 %d 天查看 · %s" % [player._world_clock.day_index(), Help.cohort_text(Help.selected_cohort(ui._right_panel))]
	if id in Help.Inspect: ui._right_panel.close_detail()
	guide.finish(id)


func locate() -> void:
	if book.lesson.is_empty():
		return
	var id: String = book.lesson.id
	var target: String = book.lesson.target
	if id == "military" and not player.panel_access.lock_reason("military").is_empty():
		target = "technology"
	elif id in ["diplomacy", "peace"] and not player.panel_access.lock_reason("diplomacy").is_empty():
		target = "military"
	requested = id
	focus_pending = true
	moved_for_target = 0
	refresh_until = Time.get_ticks_msec() + 1000
	book.status = Routes.locate(ui, guide, target)
	if book.lesson.get("id") == id:
		book._update()


func _seen() -> bool:
	var step: Dictionary = book.lesson
	if step.id in Help.Inspect:
		# 详情打开后会收起原列表，按当前地块和详情对象验收。
		return not ui._country_panel.is_panel_open() and not ui.military_dossier_open() and ui._right_panel._cell_index == Routes.cell_for(guide, step.target) and Help.inspected(ui._right_panel, guide, step.id)
	var target := Routes.target(ui, guide, step.target)
	if not is_instance_valid(target) or not target.is_visible_in_tree():
		return false
	if step.id == "politics": return not Help.district_pending(ui) and guide.new_cell in ui._country_panel._politics_workspace._districts._selected_district_cells()
	if step.id == "review":
		return guide.evidence.has("after_tax") and guide.pending_tax.is_empty()
	return true


func _process(delta: float) -> void:
	elapsed += delta
	if elapsed < 0.12:
		return
	elapsed = 0.0
	bubble.hide()
	book.outline.hide()
	if not pins.is_empty():
		pins.clear()
		book.queue_redraw()
	if guide.mode != "active" or not book.card.visible or book.browsing or not book.reading.is_empty() or book.lesson.is_empty():
		return
	if ui._pause_menu.visible or ui._loading_overlay.visible or ui._family_founding_dialog.visible:
		return
	var step: Dictionary = book.lesson
	_map_targets(step.id)
	if dirty or step.id in ["market", "consumer", "dispatch", "ideology", "build", "lodge", "reinvest"] or (step.id in ["recap", "production", "settlement"] and Time.get_ticks_msec() < refresh_until):
		dirty = false
		var text := _metrics(step.id)
		if book.lesson != step or not is_instance_valid(data_label):
			return
		data_label.text = text
		data_label.visible = not text.is_empty()
	_sync_action(step)
	if step.id == "technology" and requested == "technology" and ui._country_panel.is_panel_open() and ui._country_panel.current_section() == "technology":
		var tech = ui._country_panel._technology_workspace
		if tech._selected_technology == guide.thinking and player.get_country_facade().has_completed_technology(player.get_player_country_handle(), guide.thinking):
			tech._focus_technology(guide.war_bands)
	if step.id not in ["recap", "decision", "harvest"] and (step.id != "reinvest" or requested == "reinvest"):
		_highlight(step)


func _highlight(step: Dictionary) -> void:
	var target := Routes.target(ui, guide, step.target)
	if Help.waiting(guide, step.id, target) or action in ["close", "list", "resume", "town", "close_army"] or step.id == "station": return
	if step.id != "founding" and not player.player_confirmation_reason().is_empty(): return
	if step.id == "dispatch" and ui._colonization_panel._target_picking: return
	if step.id == "politics" and Help.district_pending(ui): return
	if step.id in ["market", "reinvest", "fieldwork"] and requested != step.id and not book.hint: return
	if step.id == "ideology" and ui._country_panel._politics_workspace._ideology._offer_layer.is_visible_in_tree(): return
	var area := Rect2()
	var caption: String = step.action
	var on_path := not is_instance_valid(target) or not target.is_visible_in_tree()
	if on_path:
		var panel = ui._right_panel
		if ui._country_panel.visible or ui._colonization_panel.visible or panel._cell_index != Routes.cell_for(guide, step.target): return
		var entry := Help.path(panel, step.id)
		target = entry.get("node")
		if not is_instance_valid(target) or not target.is_visible_in_tree(): return
		caption = entry.text
		area = entry.get("rect", target.get_global_rect())
	else:
		if step.id in Help.Inspect:
			if _seen(): return
			target = Help.row_button(ui._right_panel, guide, step.id)
			if target == null: return
		elif step.id in PageSteps and (step.id != "politics" or _seen()):
			# 阅读完后的动作在长老卡上，不把标题或整张表框成按钮。
			return
		caption = Help.lesson_caption(step, ui, guide, player, target)
		area = target.get_global_rect()
	if target is BaseButton and target.disabled: return
	var rect := area.intersection(book.get_global_rect())
	var parent := target.get_parent_control()
	while parent != null:
		if parent is ScrollContainer and focus_pending:
			parent.ensure_control_visible(target)
		if parent.clip_contents:
			rect = rect.intersection(parent.get_global_rect())
		parent = parent.get_parent_control()
	focus_pending = false
	if not rect.has_area():
		return
	if moved_for_target != target.get_instance_id() and not book.card.is_ancestor_of(target) and rect.size.x < book.size.x * 0.55 and rect.intersects(book.card.get_global_rect().grow(-16)):
		book._switch_side()
		moved_for_target = target.get_instance_id()
	if rect.intersects(book.card.get_global_rect().grow(-8)): return
	book.outline.global_position = rect.position
	book.outline.size = rect.size
	book.outline.show()
	bubble.text = caption
	bubble.reset_size()
	var y := rect.position.y - bubble.size.y - 6
	if y < 0 or step.id in ["build", "reinvest", "lodge"]:
		y = rect.end.y + 6
	var x := rect.get_center().x - bubble.size.x / 2
	if not on_path and step.id in Help.Inspect and rect.position.x > bubble.size.x + 12:
		x = rect.position.x - bubble.size.x - 10
		y = rect.get_center().y - bubble.size.y / 2
	bubble.global_position = Vector2(clampf(x, 0, maxf(0, book.size.x - bubble.size.x)), clampf(y, 0, maxf(0, book.size.y - bubble.size.y)))
	bubble.visible = not bubble.get_global_rect().intersects(book.card.get_global_rect().grow(-36))


func _metrics(id: String) -> String:
	var economy = player.get_economy_facade()
	var evidence: Dictionary = guide.evidence
	match id:
		"home", "population", "consumer", "settlement":
			var summary: Dictionary = economy.population_cell_summary(guide.new_cell if id == "settlement" else guide.home)
			if summary.get("ok", false):
				if id == "consumer":
					return "全城生存满足 %.0f%%\n%s" % [100.0 * int(summary.get("satisfaction_q16", 0)) / 65536.0, Help.cohort_text(Help.selected_cohort(ui._right_panel))]
				if id == "settlement":
					var home: Dictionary = economy.population_cell_summary(guide.home)
					return "母城 %s 人 · 新聚落 %d 人\n%s · 政务已开放" % [home.get("population", "—"), summary.population, _land_label(guide.new_cell)]
				if id == "home":
					return "%s\n人口 %d   国库 %s" % [evidence.get("family", "河谷氏族"), summary.population, Help.cash(evidence.get("initial", {}).get("国库"))]
				return "第 %d 天 · %d 人\n就业 %d 人 · 待业 %d 人" % [player._world_clock.day_index(), summary.population, summary.employed_population, summary.unemployed_population]
		"dispatch":
			var planner = ui._colonization_panel
			if not planner.visible: return ""
			if planner._target_picking: return "\n".join(candidate_info.values())
			if planner._selected_quote.is_empty(): return ""
			return "目前选中 %d 人 · 教学建议 1 人" % int(planner._population.value)
		"decision":
			return "%s\n%s" % [evidence.get("market_note", "先核对库存和需求"), evidence.get("consumer_note", "再看居民收支")]
		"politics": return "本局全国共享库存。普通局按行政区分市场，跨市场供货需要运输。"
		"build", "lodge", "reinvest":
			if guide.pending_build >= 0 or evidence.has("lodge_requested"):
				return "建造已提交，等待回执"
			var target := Routes.target(ui, guide, "build" if id == "reinvest" else id)
			if target is Button:
				for option in ui._right_panel._construction_workspace._rows_by_id.values():
					if option is BuildingOptionRow and option._build == target:
						return Help.quote_text(option._row_data)
			return "先看本地可用的原料和劳力" if id != "lodge" else "核对营地建材和预算"
		"production":
			var row := Routes.building_row(ui._right_panel, guide)
			if row.is_empty():
				return "已建造，定位后查看产业经营状况"
			var actual: Dictionary = guide.industry_snapshot(guide.built_cell, guide.built_type)
			if actual.is_empty():
				return "等待产业数据发布"
			staffing.visible = actual.jobs > 0
			staffing.max_value = maxi(1, actual.jobs)
			staffing.value = actual.staff
			var before: Dictionary = evidence.get("before_build", {})
			var settled: bool = actual.day > evidence.get("build_day", -1) and actual.generation > before.get("generation", -1)
			var amount := UITokens.format_compact_number_cn(actual.output / 1000.0, 3) if settled else "待结算"
			var result := "%s · 到岗 %d/%d · 产出 %s" % [row.name, actual.staff, actual.jobs, amount]
			if settled and actual.staff > before.get("staff", 0) and actual.output > 0 and actual.count > before.get("count", -1):
				evidence.after_build = actual
				evidence.harvest = result
				for item in row.production_rows:
					if String(item.id).begins_with("output_") and item.has("good_id"):
						evidence.good = item.good_id
						break
				guide.finish("production")
			if settled and actual.staff <= before.get("staff", 0): return result + "\n尚未增员。查人口页的空岗和待业职业。"
			if settled and actual.output <= 0: return result + "\n尚无产出。点产业，核对缺料和开工率。"
			return result + "\n" + String(row.status)
		"harvest":
			var staff_before = evidence.get("before_build", {}).get("staff", "—")
			var after: Dictionary = evidence.get("after_build", {})
			return "支出 %s · 结算日 %s\n同类岗位 %s → %s · 到岗 %s → %s\n同类总产出 %.3f" % [Help.cash(evidence.get("cost")), after.get("day", "—"), evidence.get("before_build", {}).get("jobs", "—"), after.get("jobs", "—"), staff_before, after.get("staff", "—"), after.get("output", 0) / 1000.0]
		"market":
			var sold = evidence.get("after_build", {}).get("sold")
			var sale := "同类产业售出 %.3f\n" % (sold / 1000.0) if sold != null else ""
			if guide.evidence.has("good") and not ui._right_panel._object_detail_dialog.displayed_row("good").is_empty() and not _seen():
				return "目标商品 · " + player.good_display_name(economy.good_ids().find(guide.evidence.good))
			return sale + Help.market_text(ui._right_panel, guide)
		"expenses", "treasury", "review", "recap":
			var values: Dictionary = guide.totals(player)
			if id == "expenses":
				return "军团近30日实发军饷 %s · 国库 %s" % [Help.cash(evidence.get("payroll")), Help.cash(values.get("国库"))]
			if id == "review":
				var before: Dictionary = evidence.get("before_tax", {})
				if not evidence.has("after_tax"):
					return guide.tax_change + " · 等待下次结算"
				return "%s\n结算日 %s → %s\n%s\n最新实收 %s（结算日 %s）" % [guide.tax_change, before.get("结算日", "—"), evidence.after_tax.get("结算日", "—"), Help.comparison(before, evidence.after_tax, ["实收", "国库"]), Help.cash(values.get("实收")), values.get("结算日", "—")]
			if id == "recap":
				var response: String = evidence.get("peace", "")
				var sheet: Dictionary = ui._country_panel._diplomacy_workspace.sheet()
				if sheet.get("handle") == evidence.get("neighbor") and evidence.get("before_opinion") != null:
					response += " · 好感 %s → %s" % [evidence.before_opinion, sheet.get("diplomacy", {}).get("opinion", "—")]
				return response + "\n" + Help.comparison(evidence.get("initial", {}), values, ["人口", "领土", "产业", "国库", "科技"]) + "\n已发现国家  %d" % ui._country_panel._diplomacy_workspace.visible_country_ids().size()
			return "国库 %s · 昨日实收 %s\n上次建造支出 %s" % [Help.cash(values.get("国库")), Help.cash(values.get("实收")), Help.cash(evidence.get("reinvestment", evidence.get("cost")))]
		"technology":
			var country = player.get_country_facade()
			var handle := player.get_player_country_handle()
			var first: bool = country.has_completed_technology(handle, guide.thinking)
			var state: Dictionary = country.research_snapshot(handle)
			if guide.thinking in state.get("queue_technology_indices", []):
				return "思考已入列 · 继续时间等待完成"
			return "思考已掌握 · 研究战团组织" if first else "前置研究 · 思考  →  战团组织"
		"ideology": return Help.idea_status(ui, guide, player)
		"land":
			var page := player.get_family_expeditions()
			var handles = page.get("expedition_handles", [])
			for i in handles.size():
				if guide.expeditions.has(handles[i]) and i < page.get("states", []).size() and i < page.get("due_days", []).size():
					if i < page.get("target_cells", []).size():
						evidence.destination = page.target_cells[i]
					return ui._colonization_panel._expedition_row_tooltip(handles[i], page.states[i], page.due_days[i]).left(60)
			return "在途或筹备中的队伍   %d" % guide.expeditions.size()
		"military": return player.panel_access.lock_reason("military")
		"diplomacy": return player.panel_access.lock_reason("diplomacy")
		"station": return "实际到岗 %d 人" % evidence.get("heads", 0)
		"recruit":
			if evidence.has("recruit_requested"):
				return "已提交编制 · 继续时间等待训练和补员"
			return "可点人数直接输入，按回车确认。"
	return ""


func _fieldwork() -> void:
	var question := Help.flow_question(ui._right_panel._object_detail_dialog.displayed_row("good")) if _seen() else {}
	if question != shown_question:
		shown_question = question
		misread = false
	answers.visible = not question.is_empty() and player.player_confirmation_reason().is_empty()
	data_label.text = question.get("text", guide.evidence.get("peace", ""))
	data_label.visible = not data_label.text.is_empty()
	if answers.visible:
		action = ""
		primary.hide()
		instruction.text = "› 再看总需求和市场供给，比较每天的量。" if misread else "› 按这两个数，每天哪边更多？"
	elif action.is_empty() and player.player_confirmation_reason().is_empty():
		instruction.text = "› " + Help.fieldwork_prompt(ui._right_panel, guide)


func _answer(index: int) -> void:
	if book.lesson.get("id") != "fieldwork" or not answers.visible: return
	_fieldwork()
	if not answers.visible or pressed_question != shown_question: return
	if index != shown_question.answer:
		misread = true
		_fieldwork()
		return
	var good := String(ui._right_panel._object_detail_dialog.displayed_row("good").name)
	guide.feedback.recap = good + ["需求更多。先查库存能撑几天，再考虑增产。", "供给更多。先看积压和售价，再考虑扩建。", "两项读数相同。继续观察库存和价格变化。"][index]
	ui._right_panel.close_detail()
	guide.finish("fieldwork")


func _map_targets(id: String) -> void:
	if ui._country_panel.visible or ui._map == null:
		return
	match id:
		"home", "resources":
			pins[guide.home] = "母城" if id == "home" else _land_label(guide.home)
		"settlement", "station", "fieldwork":
			if id == "fieldwork" and requested != id and not book.hint: return
			if guide.new_cell >= 0 and player.is_player_owned_cell(guide.new_cell):
				pins[guide.new_cell] = "新聚落"
		"dispatch":
			var panel := ui._colonization_panel
			if panel.visible and panel._target_picking:
				_candidates(int(panel._selected_quote.get("family_handle", 0)))
				pins.assign(candidate_cells)
		"land":
			var target := int(guide.evidence.get("destination", -1))
			if target >= 0:
				pins[guide.home] = "出发地"
				pins[target] = "开拓目标"
	if not pins.is_empty():
		if id == "dispatch" and not book.switched:
			var markers = ui.get_node("UIRoot/HUDLayer/DecisionMarkerLayer")
			var overlap := false
			for cell in pins:
				if book.card.get_global_rect().grow(36).has_point(markers._screen_center(cell)): overlap = true
			if overlap: book.card.position.y = maxf(0, book.size.y - book.card.size.y - 72)
		book.queue_redraw()


func _land_label(cell: int) -> String:
	var hex: HexCell = ui._map.cell_at(cell)
	return TerrainType.terrain_name_cn(hex.terrain) + " · " + VegetationType.name_cn(hex.vegetation)


# Only ask about explored neighbors, one asynchronous quote at a time.
func _candidates(family: int) -> void:
	if candidate_family != family:
		candidate_family = family
		quote_queue.clear()
		candidate_cells.clear()
		candidate_info.clear()
		quote_attempts = 0
		for direction in 6:
			var cell: int = ui._map.neighbor_index(guide.home, direction)
			if cell >= 0 and ui._map.explored_arr[cell] and not player.is_player_owned_cell(cell):
				quote_queue.append(cell)
	if family == 0 or quote_queue.is_empty() or candidate_cells.size() >= 2 or quote_attempts >= 48:
		return
	var next: int = quote_queue.front()
	var result := player.get_family_colonization_quotes(next, family, guide.home, 0, 1)
	quote_attempts += 1
	if result.get("pending", false) or result.get("read_view_pending", false):
		return
	quote_queue.pop_front()
	if result.get("ok", false) and result.get("total", 0) > 0:
		var label := "甲" if candidate_cells.is_empty() else "乙"
		candidate_cells[next] = label
		candidate_info[next] = label + " · " + Help.candidate(ui._colonization_panel, player, next, result)
		dirty = true


func _draw_map() -> void:
	if pins.is_empty() or not book.card.visible or book.browsing:
		return
	var markers = ui.get_node("UIRoot/HUDLayer/DecisionMarkerLayer")
	var local: Transform2D = book.get_global_transform_with_canvas().affine_inverse()
	var font := UITokens.dossier_font("sans_strong")
	var previous := Vector2.INF
	for cell in pins:
		if cell < 0 or cell >= ui._map.explored_arr.size() or not ui._map.explored_arr[cell]:
			continue
		var center: Vector2 = local * markers._screen_center(cell)
		if not Rect2(Vector2.ZERO, book.size).has_point(center):
			continue
		if previous.is_finite() and last_step == "land":
			for direction in 6:
				if ui._map.neighbor_index(guide.home, direction) == cell:
					book.draw_dashed_line(previous, center, Color("ffe499"), 3, 8)
		previous = center
		book.draw_arc(center, 34, 0, TAU, 48, Color("58330c"), 5, true)
		book.draw_arc(center, 34, 0, TAU, 48, Color("ffdc74"), 3, true)
		var label: String = pins[cell]
		var width: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		var pos := center + Vector2(-width / 2, 52)
		book.draw_rect(Rect2(pos - Vector2(6, 16), Vector2(width + 12, 23)), Color("382c20"))
		book.draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("fff1ca"))
