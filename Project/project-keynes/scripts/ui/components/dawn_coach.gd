extends Node

const Routes = preload("res://scripts/ui/game_ui/clan_guide_routes.gd")
const Scenes := {"home":1, "harvest":0, "settlement":10}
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
var moved_for_target := false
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
	if guide.mode == "active" and not paused and not guide.completed.has("clock"):
		guide.finish("clock")


func _speed_changed(_speed: float) -> void:
	if guide.mode == "active" and not guide.completed.has("speed"):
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
			player.focus_map_cell.call_deferred(guide.new_cell)
		requested = ""
		moved_for_target = false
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
	title.add_theme_font_size_override("font_size", 15)
	header.add_child(title)
	if Scenes.has(id):
		var art := TextureRect.new()
		art.texture = load("res://assets/ui/family_folio/scene_%02d.webp" % Scenes[id])
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.custom_minimum_size.y = 111
		book.page.add_child(art)
		UIAnimation.crossfade(art, UITokens.ANIM_FAST)
	book._line("长老   “%s”" % step.body)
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
	elif id not in ["recap", "decision", "harvest"]:
		book._line("▸ " + step.action, 14, true)
	book._line("", 14, true)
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
		book._line(step.hint, 14)
		if id == "review" and guide.evidence.has("original_tax"):
			book._button(book.page, "恢复调整前的税率", _restore_tax)
		book._button(book.page, "重新练习本章…", _confirm_retry.bind(step.chapter_id))
	var message: String = guide.feedback.get(id, book.status)
	if not message.is_empty():
		book._line(message.left(88), 14, true)
	var actions: HBoxContainer = book._row()
	match id:
		"recap": book._button(actions, "继续经营我的国家", _graduate)
		"decision":
			book._button(actions, "增加供应", _decide.bind("build"))
			book._button(actions, "改善购买力", _decide.bind("treasury"))
		"harvest": book._button(actions, "去集市", _to_market)
		"station":
			book._button(actions, "选择行军目标", _march)
			book._button(actions, "提示", book._toggle_hint)
		_:
			book._button(actions, "定位", locate)
			if id in PageSteps:
				book._button(actions, "继续", _advance)
			book._button(actions, "收起提示" if book.hint else "提示", book._toggle_hint)
	var tools: HBoxContainer = book._row()
	book._button(tools, "手册", book._browse)
	if id not in ["founding", "recap"]:
		book._button(tools, "跳过", book._skip)
	book._button(tools, "换边", book._switch_side)
	book._button(tools, "收起", book._collapse)


func _restore_tax() -> void:
	if not guide.evidence.has("after_tax"):
		book.status = "先继续时间，等下一次税收结算。"
	else:
		var result := player.request_command(&"country.tax.set_default", guide.evidence.original_tax)
		book.status = "已提交恢复请求，生效情况见财政页。" if result.ok else result.get("message", "请核对税率。")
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
	guide.finish("harvest")
	locate()


func _advance() -> void:
	if _seen():
		guide.finish(book.lesson.id)
	else:
		locate()


func locate() -> void:
	if book.lesson.is_empty():
		return
	var id: String = book.lesson.id
	var target: String = book.lesson.target
	if id == "military" and not player.panel_access.lock_reason("military").is_empty():
		target = "technology"
	elif id == "diplomacy" and not player.panel_access.lock_reason("diplomacy").is_empty():
		target = "military"
	requested = id
	focus_pending = true
	moved_for_target = false
	refresh_until = Time.get_ticks_msec() + 1000
	book.status = Routes.locate(ui, guide, target)
	if book.lesson.get("id") == id:
		book._update()


func _seen() -> bool:
	var step: Dictionary = book.lesson
	var target := Routes.target(ui, guide, step.target)
	if not is_instance_valid(target) or not target.is_visible_in_tree():
		return false
	if step.id == "review":
		return guide.evidence.has("after_tax")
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
	if dirty or (step.id in ["recap", "market", "production", "settlement", "build", "lodge"] and Time.get_ticks_msec() < refresh_until):
		dirty = false
		var text := _metrics(step.id)
		if book.lesson != step or not is_instance_valid(data_label):
			return
		data_label.text = text
		data_label.visible = not text.is_empty()
	if step.id == "clock" and not player._world_clock.paused:
		guide.finish("clock")
		return
	if step.id == "technology" and requested == "technology" and ui._country_panel.is_panel_open() and ui._country_panel.current_section() == "technology":
		var tech = ui._country_panel._technology_workspace
		if tech._selected_technology == guide.thinking and player.get_country_facade().has_completed_technology(player.get_player_country_handle(), guide.thinking):
			tech._focus_technology(guide.war_bands)
	if step.id not in ["recap", "decision", "harvest"] and (step.id != "reinvest" or requested == "reinvest"):
		_highlight(step)


func _waiting(id: String, target: Control) -> bool:
	match id:
		"land": return true
		"production": return target != null
		"station": return guide.evidence.has("order")
		"review": return not guide.evidence.has("after_tax")
		"recruit": return guide.evidence.has("recruit_requested")
		"lodge": return guide.evidence.has("lodge_requested")
		"peace": return guide.evidence.has("diplomacy_sequence")
		"district": return guide.evidence.has("rename")
		"tax": return not guide.pending_tax.is_empty()
		"build": return guide.pending_build >= 0
		"dispatch": return guide.pending_dispatch >= 0
		"technology": return guide.evidence.has("research_requested")
	return false


func _highlight(step: Dictionary) -> void:
	var target := Routes.target(ui, guide, step.target)
	var caption: String = step.action
	if step.id == "technology" and ui._country_panel.is_panel_open():
		var research = ui._country_panel._technology_workspace
		if research._selected_technology == guide.thinking:
			caption = "先把前置科技「思考」加入队列"
	elif step.id == "dispatch" and ui._colonization_panel.visible:
		var planner := ui._colonization_panel
		if planner._selected_quote.is_empty():
			caption = "选择一户有余力的家族"
		elif planner._target_picking:
			caption = "在地图上点选一处金圈"
		elif planner._target_cell >= 0:
			caption = "核对物资与预算，先派一人"
	elif step.id == "ideology" and player.ideology_draw_phase() == "presenting":
		caption = "比较三张理念，选择并确认"
	var waiting: bool = _waiting(step.id, target)
	if player._world_clock.paused and waiting:
		target = ui._top_bar._pause_button
		caption = "继续时间，等待结算"
	if not is_instance_valid(target) or not target.is_visible_in_tree():
		if requested == step.id:
			return
		target = book.page.get_child(-2).get_child(0)
	var rect := target.get_global_rect().intersection(book.get_global_rect())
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
	if not moved_for_target and not book.card.is_ancestor_of(target) and rect.size.x < book.size.x * 0.55 and rect.intersects(book.card.get_global_rect().grow(-16)):
		book._switch_side()
		moved_for_target = true
	book.outline.global_position = rect.position
	book.outline.size = rect.size
	book.outline.show()
	bubble.text = caption
	bubble.reset_size()
	var y := rect.position.y - bubble.size.y - 6
	if y < 0:
		y = rect.end.y + 6
	bubble.global_position = Vector2(clampf(rect.get_center().x - bubble.size.x / 2, 0, maxf(0, book.size.x - bubble.size.x)), clampf(y, 0, maxf(0, book.size.y - bubble.size.y)))
	bubble.visible = not bubble.get_global_rect().intersects(book.card.get_global_rect().grow(-36))


func _metrics(id: String) -> String:
	var economy = player.get_economy_facade()
	var evidence: Dictionary = guide.evidence
	match id:
		"home", "population", "consumer", "settlement":
			var summary: Dictionary = economy.population_cell_summary(guide.new_cell if id == "settlement" else guide.home)
			if summary.get("ok", false):
				if id == "consumer":
					return "收入 %s   积蓄 %s   满足 %.0f%%" % [_cash(summary.get("epoch_income")), _cash(summary.get("funds")), 100.0 * int(summary.get("satisfaction_q16", 0)) / 65536.0]
				if id == "settlement":
					var home: Dictionary = economy.population_cell_summary(guide.home)
					return "母城 %s 人 → 新聚落 %d 人\n%s · 政务已开放" % [home.get("population", "—"), summary.population, _land_label(guide.new_cell)]
				if id == "home":
					return "%s\n人口 %d   国库 %s" % [evidence.get("family", "河谷氏族"), summary.population, _cash(evidence.get("initial", {}).get("国库"))]
				return "人口 %d   就业 %d   待业 %d" % [summary.population, summary.employed_population, summary.unemployed_population]
		"build", "lodge":
			if guide.pending_build >= 0 or evidence.has("lodge_requested"):
				return "营造已提交，等待回执"
			var target := Routes.target(ui, guide, id)
			if target is Button:
				for option in ui._right_panel._construction_workspace._rows_by_id.values():
					if option is BuildingOptionRow and option._build == target:
						return _quote_text(option._row_data)
			return "先看本地可用的原料和劳力" if id == "build" else "核对营地建材和预算"
		"production":
			var row := Routes.building_row(ui._right_panel, guide)
			if row.is_empty():
				return "已营造，定位后查看产业经营状况"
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
			if settled and actual.staff > 0 and actual.output > 0 and actual.count > before.get("count", -1):
				evidence.after_build = actual
				evidence.harvest = result
				for item in row.production_rows:
					if String(item.id).begins_with("output_") and item.has("good_id"):
						evidence.good = item.good_id
						break
				guide.finish("production")
			return result + "\n" + String(row.status)
		"harvest":
			var staff_before = evidence.get("before_build", {}).get("staff", "—")
			return "支出 %s · 原到岗 %s 人\n当地同类合计 · %s" % [_cash(evidence.get("cost")), staff_before, evidence.get("harvest", "尚未核实产出")]
		"market":
			var rows: Array = ui._right_panel._model.get("categories", {}).get("economy", {}).get("market_rows", [])
			for row in rows:
				if row.good_id == evidence.get("good"):
					var scope := "全国市场" if row.market_scope == WorldDifficulty.MarketScope.NATIONAL else ("行政区市场" if row.get("district_id", -1) > 0 else "独立市场")
					var sold = evidence.get("after_build", {}).get("sold")
					var sales := "—" if sold == null else UITokens.format_compact_number_cn(sold / 1000.0, 3)
					return "产业售出 %s · %s\n%s · 库存 %s · 价格 %s" % [sales, scope, row.name, row.stock_plain, row.price]
			return "生产者 → 市场 → 族人"
		"expenses", "treasury", "review", "recap":
			var values: Dictionary = guide.totals(player)
			if id == "expenses":
				return "军团近30日实发军饷 %s · 国库 %s" % [_cash(evidence.get("payroll")), _cash(values.get("国库"))]
			if id == "review":
				var before: Dictionary = evidence.get("before_tax", {})
				if not evidence.has("after_tax"):
					return guide.tax_change + " · 等待下次结算"
				return guide.tax_change + "\n" + _comparison(before, evidence.after_tax, ["实收", "国库"])
			if id == "recap":
				var response: String = evidence.get("peace", "")
				var sheet: Dictionary = ui._country_panel._diplomacy_workspace.sheet()
				if sheet.get("handle") == evidence.get("neighbor") and evidence.get("before_opinion") != null:
					response += " · 好感 %s → %s" % [evidence.before_opinion, sheet.get("diplomacy", {}).get("opinion", "—")]
				return response + "\n" + _comparison(evidence.get("initial", {}), values, ["人口", "领土", "产业", "国库", "科技"]) + "\n已发现国家  %d" % ui._country_panel._diplomacy_workspace.visible_country_ids().size()
			return "国库 %s · 昨日实收 %s\n上次营造支出 %s" % [_cash(values.get("国库")), _cash(values.get("实收")), _cash(evidence.get("reinvestment", evidence.get("cost")))]
		"technology":
			var country = player.get_country_facade()
			var handle := player.get_player_country_handle()
			var first: bool = country.has_completed_technology(handle, guide.thinking)
			var state: Dictionary = country.research_snapshot(handle)
			if guide.thinking in state.get("queue_technology_indices", []):
				return "思考已入列 · 继续时间等待完成"
			return "思考已掌握 · 研究战团组织" if first else "前置研究 · 思考  →  战团组织"
		"ideology":
			var eligible := player.ideology_offer_eligibility()
			var district := String(evidence.get("district", ""))
			var prefix := "行政区 · " + district + "\n" if not district.is_empty() else ""
			if player.ideology_draw_phase() == "presenting":
				return prefix + "比较作用范围，选择一项理念"
			return prefix + ("可以抽取理念" if eligible.get("can_draw", false) else "暂不可抽取，可先经营或稍后再学")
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
		"station": return "等待部队抵达" if evidence.has("order") else "已到岗 %d 人 · 选择行军目标" % evidence.get("heads", 0)
		"recruit":
			if evidence.has("recruit_requested"):
				return "已提交编制 · 继续时间等待训练和补员"
			return "战士营地提供训练名额 · 选择征召兵"
	return ""


func _quote_text(row: Dictionary) -> String:
	if row.get("blocked", false):
		return row.get("reason_text", "请检查建材与国库")
	var jobs := PackedStringArray()
	for job in row.get("preview", {}).get("jobs", []):
		jobs.append(String(job.name) + String(job.text))
	var parts := PackedStringArray(["%s · 费用 %s" % [row.name, row.get("cash_text", "—")]])
	if not jobs.is_empty():
		parts.append("每座 · " + "、".join(jobs))
	var materials: String = row.get("materials_text", "")
	if not materials.is_empty():
		parts.append(materials.left(42))
	return "\n".join(parts)


func _comparison(before: Dictionary, after: Dictionary, keys: Array) -> String:
	var lines := PackedStringArray()
	for key in keys:
		var start = before.get(key)
		var end = after.get(key)
		if key in ["国库", "实收"]:
			start = _cash(start)
			end = _cash(end)
		lines.append("%s     %s  →  %s" % [key, start if start != null else "—", end if end != null else "—"])
	return "\n".join(lines)


func _cash(value) -> String:
	return "—" if value == null else UITokens.format_compact_number_cn(float(value) / 10000.0, 2)


func _map_targets(id: String) -> void:
	if ui._country_panel.is_panel_open() or ui._map == null:
		return
	match id:
		"home", "resources":
			pins[guide.home] = "母城" if id == "home" else _land_label(guide.home)
		"settlement", "station":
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
		candidate_cells[next] = _land_label(next)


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
