extends Node

const Routes = preload("res://scripts/ui/game_ui/clan_guide_routes.gd")
const Help = preload("res://scripts/ui/components/dawn_guidance.gd")
const Overlay = preload("res://scripts/ui/components/dawn_highlight_overlay.gd")
const PageSteps := ["home", "population", "resources", "market", "consumer", "treasury", "review", "settlement", "politics", "military", "expenses", "diplomacy"]

var book
var guide
var player: PlayerController
var ui: GameUIManager

# 视觉节点：纯悬浮气泡 + 全屏高对比高亮层 + 屏外方向按钮
var _overlay: Control
var bubble_panel: PanelContainer
var _bubble_box: VBoxContainer
var chapter_label: Label
var instruction: Label
var reason_label: Label
var data_label: Label
var cue_label: Label
var primary: Button
var answers: HBoxContainer
var _decision_row: HBoxContainer
var restore_tax_btn: Button
var _skip_btn: Button
var _close_btn: Button
var offscreen_btn: Button
var bubble: Label # 兼容引用，指向 instruction

var action := ""
var pressed_action := ""
var shown_question := {}
var pressed_question := {}
var misread := false
var candidate_info := {}
var requested := ""
var last_step := ""
var focus_pending := false
var refresh_until := 0
var saving := false
var dirty := true
var _sync_elapsed := 0.0
var _pulse_time := 0.0

var pins := {}
var _highlight_rect := Rect2()
var _has_highlight := false
var _last_cue_rect := Rect2()
var _last_layout_sig := ""
var _arrow_tip := Vector2.ZERO
var _arrow_dir := Vector2.ZERO
var _has_arrow := false
var _offscreen_cell := -1

var candidate_family := 0
var candidate_cells := {}
var quote_queue: Array[int] = []
var quote_attempts := 0


func setup(owner, controller: PlayerController) -> void:
	book = owner
	ui = book.ui
	guide = book.guide
	player = controller

	_overlay = Overlay.new()
	_overlay.coach = self
	book.add_child(_overlay)

	Overlay.build_bubble(self)
	Overlay.build_offscreen_button(self)

	guide.results_updated.connect(_published)
	ui.pause_toggled.connect(_clock_changed)
	ui.speed_selected.connect(_speed_changed)


func _on_skip_pressed() -> void:
	book._skip()


func _on_close_pressed() -> void:
	guide.collapsed = true
	book._update()


func _on_offscreen_pressed() -> void:
	if _offscreen_cell >= 0 and player != null:
		player.focus_cell(_offscreen_cell)


func _clock_changed(paused: bool) -> void:
	if guide.mode == "active" and paused and guide.current().get("id") == "clock":
		guide.finish("clock")


func _speed_changed(_speed: float) -> void:
	if guide.mode == "active" and guide.current().get("id") == "speed":
		guide.finish("speed")


func _published() -> void:
	dirty = true


func render() -> void:
	if not _is_active():
		_hide_all()
		return
	var step: Dictionary = book.lesson
	var id: String = step.id
	if last_step != id:
		last_step = id
		if id == "settlement" and guide.new_cell >= 0:
			if ui._colonization_panel.visible:
				ui._colonization_panel.close_panel.call_deferred()
			player.focus_map_cell.call_deferred(guide.new_cell)
		requested = ""
		refresh_until = Time.get_ticks_msec() + 1000
		if guide.checkpoint < step.chapter_id:
			_save_chapter.call_deferred(step.chapter_id)
	_skip_btn.visible = id not in ["founding", "recap"]
	_decision_row.visible = id == "decision"
	restore_tax_btn.visible = id == "review" and guide.can_restore_tax()
	dirty = true
	_refresh_bubble_and_highlight(step)


func _is_active() -> bool:
	if guide == null or book == null:
		return false
	if guide.mode != "active" or guide.collapsed or book.lesson.is_empty():
		return false
	if ui._pause_menu.visible or ui._loading_overlay.visible or ui._family_founding_dialog.visible:
		return false
	return true


func _hide_all() -> void:
	if is_instance_valid(bubble_panel):
		bubble_panel.hide()
	if is_instance_valid(offscreen_btn):
		offscreen_btn.hide()
	if is_instance_valid(book) and is_instance_valid(book.outline):
		book.outline.hide()
	_has_highlight = false
	_has_arrow = false
	_offscreen_cell = -1
	if not pins.is_empty():
		pins.clear()
	if is_instance_valid(_overlay):
		_overlay.queue_redraw()


func _act() -> void:
	if not is_instance_valid(primary) or book.lesson.is_empty():
		return
	_sync_action(book.lesson)
	if pressed_action != action:
		return
	match action:
		"next": _advance()
		"open": locate()
		"budget":
			await get_node("/root/GameSave").wait_for_pending_io()
			if not is_inside_tree() or guide.current().get("id") != "treasury" or not player.player_confirmation_reason().is_empty():
				return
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


func _restore_tax() -> void:
	if not guide.can_restore_tax():
		book.status = "先继续时间，等下一次税收结算。"
	else:
		var result := player.request_command(&"country.tax.set_default", guide.evidence.original_tax)
		book.status = "" if result.ok else result.get("message", "请核对税率。")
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
	if ui._right_panel.building_workspace_open():
		ui._right_panel.close_detail()
	var result := player.begin_corps_order(corps, "move")
	if result.get("ok", false) and guide.new_cell >= 0:
		player.focus_cell(guide.new_cell)
	else:
		book.status = result.get("message", "请先选择一支在役军团。")
		book._update()


func _graduate() -> void:
	guide.completed.recap = true
	book._set_mode("manual")


func _decide(target_id: String) -> void:
	guide.evidence.decision = target_id
	guide.finish("decision")
	if target_id == "treasury":
		Routes.locate(ui, guide, target_id)


func _to_market() -> void:
	if not player._world_clock.paused and player.player_confirmation_reason().is_empty():
		ui.pause_toggled.emit(true)
	if ui._right_panel.building_workspace_open():
		ui._right_panel.close_detail()
	guide.finish("harvest")


func _advance() -> void:
	if not _seen():
		return
	var id: String = book.lesson.id
	if id == "market":
		guide.evidence.market_note = "第 %d 天查看 · %s" % [player._world_clock.day_index(), Help.market_text(ui._right_panel, guide)]
	if id == "consumer":
		guide.evidence.consumer_note = "第 %d 天查看 · %s" % [player._world_clock.day_index(), Help.cohort_text(Help.selected_cohort(ui._right_panel))]
	if id in Help.Inspect:
		ui._right_panel.close_detail()
	guide.finish(id)


func locate() -> void:
	if book.lesson.is_empty():
		return
	var id: String = book.lesson.id
	var target_key: String = book.lesson.target
	if id == "military" and not player.panel_access.lock_reason("military").is_empty():
		target_key = "technology"
	elif id in ["diplomacy", "peace"] and not player.panel_access.lock_reason("diplomacy").is_empty():
		target_key = "military"
	requested = id
	focus_pending = true
	refresh_until = Time.get_ticks_msec() + 1000
	book.status = Routes.locate(ui, guide, target_key)
	if book.lesson.get("id") == id:
		book._update()


func _seen() -> bool:
	var step: Dictionary = book.lesson
	if step.id in Help.Inspect:
		return not ui._country_panel.is_panel_open() and not ui.military_dossier_open() and ui._right_panel._cell_index == Routes.cell_for(guide, step.target) and Help.inspected(ui._right_panel, guide, step.id)
	var target := Routes.target(ui, guide, step.target)
	if not is_instance_valid(target) or not target.is_visible_in_tree():
		return false
	if step.id == "politics":
		return not Help.district_pending(ui) and guide.new_cell in ui._country_panel._politics_workspace._districts._selected_district_cells()
	if step.id == "review":
		return guide.evidence.has("after_tax") and guide.pending_tax.is_empty()
	return true


func _process(delta: float) -> void:
	if not UIAnimation.reduced_motion():
		_pulse_time += delta
	if not _is_active():
		if bubble_panel.visible or _has_highlight or offscreen_btn.visible or not pins.is_empty():
			_hide_all()
		return
	_sync_elapsed += delta
	var step: Dictionary = book.lesson
	var cue_changed := false
	var live_sig := "%s|%s|%s|%s|%s" % [
		str(ui._right_panel.visible if is_instance_valid(ui._right_panel) else false),
		str(ui._right_panel._cell_index if is_instance_valid(ui._right_panel) else -1),
		str(ui._country_panel.is_panel_open() if is_instance_valid(ui._country_panel) else false),
		str(ui._colonization_panel.visible if is_instance_valid(ui._colonization_panel) else false),
		str(ui.military_dossier_open()),
	]
	if live_sig != _last_layout_sig:
		_last_layout_sig = live_sig
		cue_changed = true
	if _sync_elapsed < 0.1 and bubble_panel.visible and not cue_changed:
		var live_target := Routes.target(ui, guide, step.target)
		if is_instance_valid(live_target) and live_target.is_visible_in_tree():
			cue_changed = live_target.get_global_rect() != _last_cue_rect
		elif _has_highlight:
			cue_changed = true
	if _sync_elapsed >= 0.1 or not bubble_panel.visible or cue_changed:
		_sync_elapsed = 0.0
		_check_production_progress(step)
		if book.lesson.is_empty():
			return
		step = book.lesson
		if step.id == "technology" and ui._country_panel.is_panel_open() and ui._country_panel.current_section() == "technology":
			var tech = ui._country_panel._technology_workspace
			if tech._selected_technology == guide.thinking and player.get_country_facade().has_completed_technology(player.get_player_country_handle(), guide.thinking):
				tech._focus_technology(guide.war_bands)
		_refresh_bubble_and_highlight(step)
	if _has_highlight or not pins.is_empty() or _has_arrow:
		_overlay.queue_redraw()


func _check_production_progress(step: Dictionary) -> void:
	if step.id != "production":
		return
	var row := Routes.building_row(ui._right_panel, guide)
	if row.is_empty():
		return
	var actual: Dictionary = guide.industry_snapshot(guide.built_cell, guide.built_type)
	if actual.is_empty():
		return
	var before: Dictionary = guide.evidence.get("before_build", {})
	var settled: bool = actual.day > guide.evidence.get("build_day", -1) and actual.generation > before.get("generation", -1)
	if settled and actual.staff > before.get("staff", 0) and actual.output > 0 and actual.count > before.get("count", -1):
		var amount := UITokens.format_compact_number_cn(actual.output / 1000.0, 3)
		guide.evidence.after_build = actual
		guide.evidence.harvest = "%s · 到岗 %d/%d · 产出 %s" % [row.name, actual.staff, actual.jobs, amount]
		for item in row.production_rows:
			if String(item.id).begins_with("output_") and item.has("good_id"):
				guide.evidence.good = item.good_id
				break
		guide.finish("production")


func _refresh_bubble_and_highlight(step: Dictionary) -> void:
	pins.clear()
	_has_highlight = false
	_has_arrow = false
	_offscreen_cell = -1
	offscreen_btn.hide()
	book.outline.hide()

	var id: String = step.id
	_sync_action(step)
	_map_targets(id)

	var anchor_rect := Rect2()
	var anchor_is_point := false

	# 优先解析当前应高亮的 UI 控件或接力入口
	var cue := _resolve_visual_cue(step)
	if not cue.is_empty():
		var rect: Rect2 = cue.rect
		if rect.has_area():
			_highlight_rect = rect
			_last_cue_rect = rect
			_has_highlight = true
			anchor_rect = rect
			# 同步兼容 book.outline 的几何区域（但实际视觉由 _overlay 绘制）
			book.outline.global_position = rect.position
			book.outline.size = rect.size
		if not String(cue.get("text", "")).is_empty():
			_set_cue(Help.format_text(String(cue.text), player, guide))
		if not String(cue.get("stage_body", "")).is_empty():
			reason_label.text = Help.format_text(String(cue.stage_body), player, guide)
			reason_label.visible = true
	elif not pins.is_empty():
		var map_anchor := _resolve_map_anchor()
		if map_anchor.get("on_screen", false):
			var center: Vector2 = map_anchor.center
			anchor_rect = Rect2(center - Vector2(36, 36), Vector2(72, 72))
			anchor_is_point = true
		elif map_anchor.get("cell", -1) >= 0:
			_show_offscreen_arrow(int(map_anchor.cell), map_anchor.center)
			anchor_rect = offscreen_btn.get_global_rect()

	bubble_panel.visible = true
	bubble_panel.reset_size()
	_place_bubble(step, anchor_rect, anchor_is_point)
	_overlay.queue_redraw()


func _set_cue(text: String) -> void:
	var clean := text.strip_edges()
	if clean.is_empty():
		cue_label.text = ""
		cue_label.hide()
		return
	cue_label.text = clean if clean.begins_with("▸") else "▸ " + clean
	cue_label.show()


func _sync_action(step: Dictionary) -> void:
	var id: String = step.id
	var target := Routes.target(ui, guide, step.target)
	var waiting := Help.waiting(guide, id, target)
	var paused: bool = player._world_clock.paused
	var chapter_id := int(step.get("chapter_id", 0))
	var chapter_prefix := "序章" if chapter_id == 0 else "第%d章" % chapter_id
	chapter_label.text = "%s · %s" % [chapter_prefix, String(step.get("chapter", ""))]
	var title: String = Help.format_text(step.title, player, guide)
	var reason: String = Help.format_text(step.body, player, guide)
	var cue_text: String = Help.format_text(step.action, player, guide)
	var label := ""
	action = ""
	answers.hide()
	_decision_row.visible = id == "decision"
	restore_tax_btn.visible = id == "review" and guide.can_restore_tax()
	data_label.hide()

	if id == "decision":
		instruction.text = title
		reason_label.text = reason
		reason_label.visible = not reason.is_empty()
		_set_cue("")
		var dec_data := Help.step_data_text(step, ui, guide, player)
		data_label.text = dec_data
		data_label.visible = not dec_data.is_empty()
		primary.hide()
		return
	if id == "recap":
		action = "graduate"
		label = "结束引导"
		cue_text = ""
	elif id == "harvest":
		action = "market"
		label = "查看市场供需" if paused else "暂停并查看市场"
		cue_text = ""
	elif not player.player_confirmation_reason().is_empty() and id != "founding":
		title = "先处理眼前的弹窗"
		reason = "处理完当前事项后，我们再继续下一步。"
		cue_text = ""
	elif id == "fieldwork" and not ui._country_panel.is_panel_open() and ui.military_dossier_open():
		var selecting: bool = not player.military_arm_order().get("mode", "").is_empty()
		if not selecting and ui._military_dossier_context.get("cell", -1) == guide.new_cell:
			action = "town"
			title = Help.format_text("切回{new_city}聚落", player, guide)
			reason = "刚才选到了驻军，我们需要回到城市页面查物资。"
			label = Help.format_text("查看{new_city}", player, guide)
			cue_text = ""
		else:
			action = "close_army"
			title = "先关闭军务窗口"
			reason = Help.format_text("关掉后就能回到地图，继续查看{new_city}的物资。", player, guide)
			label = "取消选点" if selecting else "关闭军务窗口"
			cue_text = ""
	elif waiting:
		cue_text = ""
		if id == "land":
			title = "等开拓队抵达新地"
			reason = "队伍备齐物资后会自动出发并建立新聚落。"
		elif id == "production":
			title = "等新建筑招满人并开工"
			reason = "可以适当加快时间，看看第一批产出。"
		elif id == "station":
			title = Help.format_text("等巡卫抵达{new_city}", player, guide)
			reason = "部队已经在路上了，推进时间就会到位。"
		elif id == "review":
			title = "等下一次税收结算"
			reason = "结算后就能对比调税前后的实际收入。"
		elif id == "recruit":
			title = "等新兵到岗训练"
			reason = "编制已经提交，让时间走一会儿就能成军。"
		else:
			title = "指令已提交，等待结算"
			reason = "让时间继续推进，结果很快就会生效。"
		if paused:
			action = "resume"
			label = "继续游戏时间"
			cue_text = "点击上方继续，或者按空格键恢复时间"
	elif id == "station":
		var draft: Dictionary = player.military_arm_order()
		if draft.get("mode") == "move" and draft.get("corps_id") == guide.evidence.get("corps"):
			reason = "第一次点击预览路线，再点同一格就能确认出发。"
			cue_text = Help.format_text("再点一次{new_city}确认出发" if draft.get("target") == guide.new_cell else "在地图上点击{new_city}预览路线", player, guide)
		else:
			action = "march"
			label = "选择行军目标"
			cue_text = ""
	elif id == "treasury" and guide.evidence.has("reinvestment") and not paused:
		title = "新投资已落成，先看看国库"
		reason = "为了看清还剩多少开拓预算，我们先把时间暂停。"
		action = "budget"
		label = "暂停并查看国库"
		cue_text = ""
	elif id == "military" and not player.panel_access.lock_reason("military").is_empty():
		var mil_reason: String = player.panel_access.lock_reason("military")
		title = "等待「战团组织」研究完成"
		reason = mil_reason if not mil_reason.is_empty() else "这项科技完成后，军事页面才会开放。"
		cue_text = ""
		if paused:
			action = "resume"
			label = "继续游戏时间"
	elif id in ["diplomacy", "peace"] and not player.panel_access.lock_reason("diplomacy").is_empty():
		title = "目前还没有发现邻国"
		reason = "可以先派队伍探索河谷之外，也可以先跳过这一步。"
		cue_text = ""
	elif id == "politics" and Help.district_pending(ui):
		title = "正在刷新行政区划…"
		reason = "稍等片刻，页面马上就会同步。"
		cue_text = ""
	elif id in PageSteps and _seen():
		action = "next"
		label = Help.format_text(Help.Next[id], player, guide)
		title = Help.format_text(Help.ObservedTitle.get(id, step.title), player, guide)
		reason = Help.format_text(Help.ObservedBody.get(id, ""), player, guide)
		cue_text = ""
		if id == "politics":
			var districts = ui._country_panel._politics_workspace._districts
			if districts.selected_district_id() == districts.UNCOVERED_ID:
				title = Help.format_text("{new_city}目前还是未归区的散地", player, guide)
				reason = "散地不能立新家族，后续需要规划归属。接下来我们为两地挑选一项国策。"
			else:
				title = Help.format_text("{new_city}已经归入行政区", player, guide)
				reason = "接下来我们为两座聚落挑选一项合适的国策。"
	elif id == "market" and not ui._right_panel._object_detail_dialog.displayed_row("good").is_empty():
		reason = "我们刚才建的新产业产出了商品，回清单去看看它的供需。"
		action = "list"
		label = "返回物资清单"
		cue_text = ""
	elif id == "clock":
		if paused:
			reason = "现在时间是暂停的。先让时间走起来，再试着暂停一次。"
			cue_text = "点右上角播放键，或按空格键"
		else:
			reason = "为了更好地查账和做决定，我们需要先把游戏时间暂停。"
			cue_text = "点右上角暂停键，或按空格键"
	elif id == "dispatch" and ui._colonization_panel.visible and ui._colonization_panel._target_picking:
		reason = "不同空白地块的路程和资源各不相同，挑一块适合建第二座聚落的。"
		cue_text = "点击地图上标出金圈的空白地块"
	elif id == "dispatch" and not ui._colonization_panel.visible:
		var panel_col_btn = ui._right_panel._colonization_button as Button if is_instance_valid(ui._right_panel) else null
		if ui._right_panel.visible and is_instance_valid(panel_col_btn) and panel_col_btn.is_visible_in_tree() and not panel_col_btn.disabled:
			reason = Help.format_text("从{home}派家族来这里开拓，记得给母城留够人手。", player, guide)
			cue_text = "点击右栏右上角「开拓」打开派遣面板"
		elif ui._right_panel.visible and ui._right_panel._cell_index == guide.home and ui._right_panel.current_tab() == "families":
			reason = "优先挑一户人手充裕的家族，再选开拓目的地。"
			cue_text = "点击家族旁的「派遣」"
		else:
			cue_text = "先点击地图上标出金圈的空白地块"
	elif is_instance_valid(target) and target.is_visible_in_tree():
		if id in Help.Inspect:
			reason = Help.format_text(Help.StageBody.get(id, step.body), player, guide)
			cue_text = Help.Instructions[id]
			if id == "market" and not guide.evidence.has("good"):
				cue_text = "任选一种食物，看看它的日供给和日需求"
		elif id in ["dispatch", "recruit", "technology", "politics", "peace", "ideology", "build", "reinvest", "knowledge", "lodge", "tax"]:
			if Help.StageBody.has(id):
				reason = Help.format_text(Help.StageBody[id], player, guide)
			cue_text = Help.lesson_caption(step, ui, guide, player, target)

	if id != "fieldwork":
		var live_data := Help.step_data_text(step, ui, guide, player)
		if id == "dispatch" and ui._colonization_panel.visible and ui._colonization_panel._target_picking and not candidate_info.is_empty():
			live_data = "\n".join(PackedStringArray(candidate_info.values()))
		data_label.text = live_data
		data_label.visible = not live_data.is_empty()

	primary.visible = not label.is_empty()
	primary.text = label
	instruction.text = title
	reason_label.text = reason
	reason_label.add_theme_color_override("font_color", Overlay.TEXT_REASON)
	reason_label.visible = not reason.is_empty()
	_set_cue(cue_text)
	if id == "fieldwork":
		_fieldwork()


func _resolve_visual_cue(step: Dictionary) -> Dictionary:
	var id: String = step.id
	if id in ["recap", "decision", "harvest"]:
		return {}
	if id != "founding" and not player.player_confirmation_reason().is_empty():
		return {}
	if id == "dispatch" and ui._colonization_panel.visible and ui._colonization_panel._target_picking:
		return {}
	if id == "politics" and Help.district_pending(ui):
		return {}
	if id == "ideology" and ui._country_panel._politics_workspace._ideology._offer_layer.is_visible_in_tree():
		return {}
	if id == "station":
		return {}

	var target := Routes.target(ui, guide, step.target)
	var waiting := Help.waiting(guide, id, target)
	if waiting:
		if player._world_clock.paused:
			return _rect_for_control(ui._top_bar._pause_button, "点击右上角继续时间，或按空格键", "")
		return {}
	if action in ["list", "town", "close_army", "budget", "march"]:
		return {}
	if action == "resume":
		return _rect_for_control(ui._top_bar._pause_button, "点击右上角继续时间，或按空格键", "")

	# 目标已可见：直接高亮最终目标控件（观察完的 PageSteps 不再框整张表，聚焦气泡里的「下一步」）
	if is_instance_valid(target) and target.is_visible_in_tree():
		if id in Help.Inspect:
			if _seen():
				return {}
			var row_btn := Help.row_button(ui._right_panel, guide, id)
			if row_btn != null:
				return _rect_for_control(row_btn, Help.lesson_caption(step, ui, guide, player, row_btn), "")
			return {}
		if id in PageSteps and (id != "politics" or _seen()):
			return {}
		if target is BaseButton and target.disabled:
			return {}
		return _rect_for_control(target, Help.lesson_caption(step, ui, guide, player, target), "")

	# 目标尚未可见：逐级接力指路（始终高亮当下屏幕上立刻能点的下一步入口）
	var relay := Help.relay_step(ui, guide, player, step)
	if not relay.is_empty():
		var node: Control = relay.get("node")
		if is_instance_valid(node) and node.is_visible_in_tree():
			if node is BaseButton and node.disabled:
				return {}
			var custom_rect: Rect2 = relay.get("rect", node.get_global_rect())
			var clipped := _clip_control_rect(node, custom_rect)
			if clipped.has_area():
				return {"rect": clipped, "text": relay.get("text", ""), "stage_body": relay.get("stage_body", "")}
	return {}


func _rect_for_control(target: Control, text: String, reason: String) -> Dictionary:
	if not is_instance_valid(target) or not target.is_visible_in_tree():
		return {}
	var clipped := _clip_control_rect(target, target.get_global_rect())
	if not clipped.has_area():
		return {}
	return {"rect": clipped, "text": text, "reason": reason}


func _clip_control_rect(target: Control, area: Rect2) -> Rect2:
	var rect := area.intersection(book.get_global_rect())
	var parent := target.get_parent_control()
	while parent != null:
		if parent is ScrollContainer and focus_pending:
			parent.ensure_control_visible(target)
		if parent.clip_contents:
			rect = rect.intersection(parent.get_global_rect())
		parent = parent.get_parent_control()
	focus_pending = false
	return rect


func _obstacle_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	if is_instance_valid(ui._top_bar) and ui._top_bar.is_visible_in_tree():
		rects.append(ui._top_bar.get_global_rect().grow(4.0))
	if is_instance_valid(ui._country_action_bar) and ui._country_action_bar.is_visible_in_tree():
		rects.append(ui._country_action_bar.get_global_rect().grow(4.0))
	if is_instance_valid(ui._right_panel) and ui._right_panel.visible and not ui._country_panel.is_panel_open():
		var header := ui._right_panel.get_node_or_null("Margin/Split/InspectorRoot/Header") as Control
		if is_instance_valid(header) and header.is_visible_in_tree():
			rects.append(header.get_global_rect().grow(4.0))
		for btn in [ui._right_panel._colonization_button, ui._right_panel._build_button, ui._right_panel.get_node_or_null("%CloseButton")]:
			if is_instance_valid(btn) and btn is Control and btn.is_visible_in_tree():
				rects.append((btn as Control).get_global_rect().grow(6.0))
	return rects


func _overlap_area(rect: Rect2, obstacles: Array[Rect2]) -> float:
	var area := 0.0
	for ob in obstacles:
		var inter := rect.intersection(ob)
		if inter.has_area():
			area += inter.size.x * inter.size.y
	return area


func _place_bubble(step: Dictionary, anchor_rect: Rect2, anchor_is_point: bool) -> void:
	var view: Rect2 = book.get_global_rect()
	var margin := 14.0
	var gap := 20.0
	var bsize := bubble_panel.get_combined_minimum_size()
	var max_w := minf(348.0, view.size.x - margin * 2.0)
	if view.size.x <= 1360.0:
		max_w = minf(316.0, view.size.x - margin * 2.0)
	bsize.x = clampf(bsize.x, minf(232.0, max_w), max_w)
	bubble_panel.size = bsize
	var final_min := bubble_panel.get_combined_minimum_size()
	bsize = Vector2(maxf(bsize.x, final_min.x), maxf(bsize.y, final_min.y))
	bubble_panel.size = bsize
	var top_y := ui._top_bar.get_global_rect().end.y + 12.0 if is_instance_valid(ui._top_bar) else 92.0
	var obstacles := _obstacle_rects()
	var right_panel_rect := ui._right_panel.get_global_rect() if (is_instance_valid(ui._right_panel) and ui._right_panel.visible and not ui._country_panel.is_panel_open()) else Rect2()
	var col_panel_rect := ui._colonization_panel.get_global_rect() if (is_instance_valid(ui._colonization_panel) and ui._colonization_panel.visible) else Rect2()

	# 无具体锚点时（等待运行中 / 决策 / 结业 / 引导玩家先点地图）
	if not anchor_rect.has_area():
		_has_arrow = false
		var dock_pos := Vector2(maxf(margin, view.size.x - bsize.x - margin), top_y)
		if step.id in ["decision", "harvest", "recap"]:
			var center_x := (view.size.x - bsize.x) * 0.5
			if right_panel_rect.has_area() and center_x + bsize.x > right_panel_rect.position.x - margin:
				center_x = maxf(margin, right_panel_rect.position.x - bsize.x - gap)
			dock_pos = Vector2(center_x, maxf(96.0, top_y))
		elif right_panel_rect.has_area():
			dock_pos = Vector2(maxf(margin, right_panel_rect.position.x - bsize.x - gap), top_y)
			# If bubble is still wider than the space left of right_panel, anchor on the top-left side.
			if dock_pos.x + bsize.x > right_panel_rect.position.x - 4.0:
				dock_pos.x = margin
		elif col_panel_rect.has_area():
			dock_pos = Vector2(minf(view.size.x - bsize.x - margin, col_panel_rect.end.x + gap), top_y)
		bubble_panel.position = Vector2(
			clampf(dock_pos.x, margin, maxf(margin, view.size.x - bsize.x - margin)),
			clampf(dock_pos.y, margin, maxf(margin, view.size.y - bsize.y - margin))
		)
		return

	# 按优先级尝试 下方 → 上方 → 左侧 → 右侧，并追加面板外侧安全停靠位，选与关键 UI 重叠最小的位置
	var candidates := [
		{"pos": Vector2(anchor_rect.get_center().x - bsize.x * 0.5, anchor_rect.end.y + gap), "dir": Vector2.UP, "tip": Vector2(anchor_rect.get_center().x, anchor_rect.end.y + 4.0), "arrow": true},
		{"pos": Vector2(anchor_rect.get_center().x - bsize.x * 0.5, anchor_rect.position.y - bsize.y - gap), "dir": Vector2.DOWN, "tip": Vector2(anchor_rect.get_center().x, anchor_rect.position.y - 4.0), "arrow": true},
		{"pos": Vector2(anchor_rect.position.x - bsize.x - gap, anchor_rect.get_center().y - bsize.y * 0.5), "dir": Vector2.RIGHT, "tip": Vector2(anchor_rect.position.x - 4.0, anchor_rect.get_center().y), "arrow": true},
		{"pos": Vector2(anchor_rect.end.x + gap, anchor_rect.get_center().y - bsize.y * 0.5), "dir": Vector2.LEFT, "tip": Vector2(anchor_rect.end.x + 4.0, anchor_rect.get_center().y), "arrow": true},
	]
	if anchor_is_point:
		# 地图地块优先把气泡放在上方或侧边，避免遮挡地块下方城市名标签
		candidates = [candidates[1], candidates[2], candidates[3], candidates[0]]
	if right_panel_rect.has_area():
		candidates.append({"pos": Vector2(maxf(margin, right_panel_rect.position.x - bsize.x - gap), top_y), "dir": Vector2.RIGHT, "tip": Vector2.ZERO, "arrow": false})
		candidates.append({"pos": Vector2(maxf(margin, right_panel_rect.position.x - bsize.x - gap), maxf(top_y, anchor_rect.get_center().y - bsize.y * 0.5)), "dir": Vector2.RIGHT, "tip": Vector2.ZERO, "arrow": false})
		obstacles.append(right_panel_rect)
	if col_panel_rect.has_area():
		candidates.append({"pos": Vector2(minf(view.size.x - bsize.x - margin, col_panel_rect.end.x + gap), top_y), "dir": Vector2.LEFT, "tip": Vector2.ZERO, "arrow": false})

	var best: Dictionary = candidates[0]
	var best_score := INF
	var guard_anchor := anchor_rect.grow(4.0)
	for i in candidates.size():
		var cand: Dictionary = candidates[i]
		var clamped := Vector2(
			clampf(cand.pos.x, margin, maxf(margin, view.size.x - bsize.x - margin)),
			clampf(cand.pos.y, margin, maxf(margin, view.size.y - bsize.y - margin))
		)
		var rect := Rect2(clamped, bsize)
		var anchor_inter := rect.intersection(guard_anchor)
		var anchor_penalty := (anchor_inter.size.x * anchor_inter.size.y) * 100.0 if anchor_inter.has_area() else 0.0
		var score := anchor_penalty + _overlap_area(rect, obstacles) + float(i) * 1.0
		if score < best_score:
			best_score = score
			best = cand.duplicate()
			best.pos = clamped

	bubble_panel.position = best.pos
	_arrow_tip = best.tip
	_arrow_dir = best.dir
	_has_arrow = bool(best.get("arrow", false)) and not Rect2(best.pos, bsize).intersects(guard_anchor)


func _resolve_map_anchor() -> Dictionary:
	var markers = ui.get_node_or_null("UIRoot/HUDLayer/DecisionMarkerLayer")
	if markers == null:
		return {}
	var local: Transform2D = book.get_global_transform_with_canvas().affine_inverse()
	var view := Rect2(Vector2.ZERO, book.size).grow(-24.0)
	for cell in pins:
		if cell < 0 or cell >= ui._map.explored_arr.size() or not ui._map.explored_arr[cell]:
			continue
		var center: Vector2 = local * markers._screen_center(cell)
		if view.has_point(center):
			return {"cell": cell, "center": center, "on_screen": true}
		return {"cell": cell, "center": center, "on_screen": false}
	return {}


func _show_offscreen_arrow(cell: int, target_pos: Vector2) -> void:
	_offscreen_cell = cell
	var view: Vector2 = book.size
	var mid: Vector2 = view * 0.5
	var delta: Vector2 = target_pos - mid
	if delta.length_squared() < 1.0:
		return
	var dir: Vector2 = delta.normalized()
	var pad_x := 88.0
	var pad_y := 110.0
	var max_x := maxf(20.0, mid.x - pad_x)
	var max_y := maxf(20.0, mid.y - pad_y)
	var scale_t := minf(
		max_x / maxf(absf(dir.x), 0.001),
		max_y / maxf(absf(dir.y), 0.001)
	)
	var edge: Vector2 = mid + dir * scale_t
	var arrow_glyph := "▶"
	if absf(dir.x) > absf(dir.y):
		arrow_glyph = "▶" if dir.x > 0 else "◀"
	else:
		arrow_glyph = "▼" if dir.y > 0 else "▲"
	var cname: String = pins.get(cell, Help.city_name(player, cell, "目标城市"))
	offscreen_btn.text = "%s 前往 %s" % [arrow_glyph, cname]
	offscreen_btn.reset_size()
	var bsize := offscreen_btn.size
	offscreen_btn.position = Vector2(
		clampf(edge.x - bsize.x * 0.5, 16.0, maxf(16.0, view.x - bsize.x - 16.0)),
		clampf(edge.y - bsize.y * 0.5, 92.0, maxf(92.0, view.y - bsize.y - 92.0))
	)
	offscreen_btn.show()


func _fieldwork() -> void:
	var question := Help.flow_question(ui._right_panel._object_detail_dialog.displayed_row("good")) if _seen() else {}
	var same_prompt: bool = question.get("good", "") == shown_question.get("good", "") and int(question.get("answer", -1)) == int(shown_question.get("answer", -2))
	if question != shown_question:
		shown_question = question
		if not same_prompt:
			misread = false
	answers.visible = not question.is_empty() and player.player_confirmation_reason().is_empty()
	if answers.visible:
		action = ""
		primary.hide()
		instruction.text = "对比每天的总需求与市场供给"
		reason_label.text = "不对，直接比较下方「总需求」和「市场供给」两个数字，看看哪边更大。" if misread else "对照下面两个数字，判断每天是哪边更多。"
		reason_label.add_theme_color_override("font_color", Color("ff9f7f") if misread else Overlay.TEXT_REASON)
		reason_label.show()
		_set_cue("")
		data_label.text = question.get("text", "")
		data_label.visible = not data_label.text.is_empty()
	elif action.is_empty() and player.player_confirmation_reason().is_empty():
		reason_label.add_theme_color_override("font_color", Overlay.TEXT_REASON)
		data_label.hide()
		var prompt_text := Help.fieldwork_prompt(ui._right_panel, guide)
		_set_cue(Help.format_text(prompt_text.replace("新聚落", "{new_city}"), player, guide))


func _answer(index: int) -> void:
	if book.lesson.get("id") != "fieldwork" or not answers.visible:
		return
	_fieldwork()
	var same_choice: bool = pressed_question.get("good", "") == shown_question.get("good", "") \
		and int(pressed_question.get("answer", -1)) == int(shown_question.get("answer", -2))
	if not answers.visible or not same_choice:
		return
	if index != int(shown_question.answer):
		misread = true
		_fieldwork()
		return
	reason_label.add_theme_color_override("font_color", Overlay.TEXT_REASON)
	var good := String(ui._right_panel._object_detail_dialog.displayed_row("good").name)
	guide.feedback.recap = good + ["需求更多，可关注库存与增产。", "供给更多，先看积压和售价。", "两项相同，继续观察库存与价格。"][index]
	ui._right_panel.close_detail()
	guide.finish("fieldwork")


func _map_targets(id: String) -> void:
	if ui._country_panel.visible or ui._map == null:
		return
	var home_name := Help.city_name(player, guide.home, "首都")
	var new_name := Help.city_name(player, guide.new_cell, "新聚落")
	match id:
		"home", "population", "resources", "build", "reinvest", "production", "market", "consumer", "knowledge", "lodge":
			var want_cell := Routes.cell_for(guide, book.lesson.target)
			if not ui._right_panel.visible or ui._right_panel._cell_index != want_cell:
				pins[want_cell] = Help.city_name(player, want_cell, home_name)
		"settlement", "station", "fieldwork":
			if guide.new_cell >= 0 and player.is_player_owned_cell(guide.new_cell):
				if id == "station" or not ui._right_panel.visible or ui._right_panel._cell_index != guide.new_cell:
					pins[guide.new_cell] = new_name
		"dispatch":
			var panel := ui._colonization_panel
			if panel.visible and panel._target_picking:
				_candidates(int(panel._selected_quote.get("family_handle", 0)))
				pins.assign(candidate_cells)
			elif not panel.visible:
				var col_btn = ui._right_panel._colonization_button as Button if is_instance_valid(ui._right_panel) else null
				var showing_col_action: bool = ui._right_panel.visible and is_instance_valid(col_btn) and col_btn.is_visible_in_tree() and not col_btn.disabled
				if not showing_col_action:
					var shown := 0
					for direction in 6:
						var cell: int = ui._map.neighbor_index(guide.home, direction)
						if cell >= 0 and cell < ui._map.explored_arr.size() and ui._map.explored_arr[cell] and not player.is_player_owned_cell(cell):
							var hex: HexCell = ui._map.cell_at(cell)
							if hex != null:
								var lf_v := int(ui._map.landform_arr[cell]) if cell < ui._map.landform_arr.size() else int(hex.landform)
								if LandformType.is_passable(lf_v):
									pins[cell] = "可开拓" if shown == 0 else "候选地"
									shown += 1
									if shown >= 2:
										break
		"land":
			var dest := int(guide.evidence.get("destination", -1))
			if dest >= 0:
				pins[guide.home] = home_name
				pins[dest] = "开拓目标"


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
		var label := "候选甲" if candidate_cells.is_empty() else "候选乙"
		candidate_cells[next] = label
		candidate_info[next] = label + " · " + Help.candidate(ui._colonization_panel, player, next, result)
		dirty = true


# 保留精简指标接口供测试校验数据一致性
func _metrics(id: String) -> String:
	match id:
		"home": return String(guide.evidence.get("family", ""))
		"consumer": return Help.cohort_text(Help.selected_cohort(ui._right_panel))
		"ideology": return Help.idea_status(ui, guide, player)
	return ""
