extends RefCounted

## 教学只记录玩家看过的页面和正式回执，不发模拟命令。
const ArmyPopulation = preload("res://scripts/ui/local_army_population.gd")
const Lessons = preload("res://scripts/game/clan_lessons.gd")
const PRACTICE := ["founding", "build", "tax", "dispatch", "land"]
const Dawn = preload("res://scripts/game/dawn_chapters.gd")
signal changed
signal results_updated
var dawn := false
var evidence := {}
var checkpoint := -1
var war_bands := -1
var thinking := -1
var mode := "welcome"
var collapsed := false
var home := -1
var built_cell := -1
var built_type := ""
var new_cell := -1
var completed := {}
var skipped := {}
var pending_tax := {}
var previous_tax := PackedStringArray()
var tax_change := ""
var receipt_cursor := 0
var pending_build := -1
var pending_dispatch := -1
var expeditions := {}
var feedback := {}
var _player: WeakRef


func start_dawn() -> void:
	dawn = true
	mode = "active"
	collapsed = false


func chapter() -> int:
	return int(current().get("chapter_id", -1))


func _dawn_current() -> Dictionary:
	for steps in Dawn.STEPS:
		for id in steps:
			if completed.has(id) or skipped.has(id):
				continue
			if id in ["production", "harvest"] and built_cell < 0:
				continue
			if id in ["land", "settlement", "politics", "district", "ideology"] and skipped.has("dispatch") and new_cell < 0:
				continue
			if id == "settlement" and new_cell < 0:
				continue
			if id == "reinvest" and evidence.get("decision") != "build":
				continue
			if id == "review" and not completed.has("tax"):
				continue
			return Dawn.lesson(id)
	return {}


func bind(player, start_cell: int) -> void:
	_player = weakref(player)
	home = start_cell
	if dawn and player._country_facade != null:
		var ids: PackedStringArray = player._country_facade.native_catalog().get("technology_ids", PackedStringArray())
		war_bands = ids.find("tech.military.war_bands")
		thinking = ids.find("tech.early_knowledge_institution")
		if not evidence.has("initial"):
			evidence.initial = totals(player)
	if not player.command_completed.is_connected(admitted):
		player.command_completed.connect(admitted)
		player.command_settled.connect(settled)
		player.panel_access.changed.connect(_access_changed)
		player.family_founding_offer_changed.connect(_founding_changed)
	_reconcile_access()
	changed.emit()


func _founding_changed(_offer: Dictionary) -> void:
	changed.emit()


func _access_changed(_sections: Array) -> void:
	changed.emit()


func _reconcile_access() -> void:
	var player = _player.get_ref()
	if player != null and player.panel_access.lock_reason("politics").is_empty():
		completed.dispatch = true
		completed.land = true


func current() -> Dictionary:
	var player = _player.get_ref() if _player != null else null
	if player != null and player.family_founding_locked():
		return Dawn.lesson("founding") if dawn else Lessons.FOUNDING
	if dawn:
		return _dawn_current()
	for lesson in Lessons.MAIN:
		if lesson.id == "land" and skipped.has("dispatch") and not completed.has("dispatch"):
			continue
		if lesson.id == "settlement" and new_cell < 0:
			continue
		if not completed.has(lesson.id) and not skipped.has(lesson.id):
			return lesson
	return {}


func events() -> Array:
	var available := []
	if dawn or mode == "manual":
		return available
	var player = _player.get_ref() if _player != null else null
	if player != null:
		for lesson in Lessons.EVENTS:
			if not completed.has(lesson.id) and not skipped.has(lesson.id) \
					and player.panel_access.lock_reason(lesson.id).is_empty():
				available.append(lesson)
	return available


func has_pending_events() -> bool:
	for lesson in Lessons.EVENTS:
		if not completed.has(lesson.id) and not skipped.has(lesson.id):
			return true
	return false


func finish(id: String, skip := false) -> void:
	if skip:
		skipped[id] = true
	else:
		completed[id] = true
		skipped.erase(id)
	feedback.erase(id)
	changed.emit()


func admitted(command: StringName, result: Dictionary) -> void:
	if mode == "manual" or (dawn and mode != "active"):
		return
	if dawn and command == &"country.tax.set_default" and pending_tax.is_empty() and not completed.has("tax"):
		evidence.before_tax = totals(_player.get_ref())
	var key := String({&"construction.build":"build", &"country.tax.set_default":"tax",
		&"family.colonization.start":"dispatch"}.get(command, ""))
	if key.is_empty() or completed.has(key):
		return
	if not result.get("ok", false):
		_rejected(key, result)
		return
	match key:
		"build": pending_build = int(result.get("sequence", -1))
		"dispatch": pending_dispatch = int(result.get("sequence", -1))
		"tax":
			if pending_tax.is_empty():
				previous_tax = _published_rates()
			for request in result.get("request_ids", []):
				if int(request) > 0:
					pending_tax[int(request)] = true
	feedback.erase(key)
	changed.emit()


func _rejected(key: String, result: Dictionary) -> void:
	var message := String(result.get("message", "")).strip_edges()
	feedback[key] = message if not message.is_empty() else "这次操作未生效，请检查条件后重新提交。"
	changed.emit()


func settled(command: StringName, result: Dictionary) -> void:
	var player = _player.get_ref() if _player != null else null
	if player == null or int(result.get("country_handle", player.get_player_country_handle())) != player.get_player_country_handle():
		return
	if mode == "manual" or (dawn and mode != "active"):
		return
	if dawn:
		_dawn_result(String(command), result)
	var sequence := int(result.get("sequence", -1))
	if dawn and command == &"construction.build" and current().get("id") == "reinvest":
		if result.get("ok", false):
			evidence.reinvestment = result.get("cash_paid")
			finish("reinvest")
		else:
			_rejected("reinvest", result)
		return
	if command == &"construction.build" and not completed.has("build"):
		if not result.get("ok", false):
			if sequence == pending_build:
				pending_build = -1
				_rejected("build", result)
			return
		if int(result.get("cell_idx", -1)) < 0 or String(result.get("building_id", "")).is_empty():
			return
		if dawn:
			evidence.build_day = result.get("settled_day", player._world_clock.day_index())
			var request: Dictionary = evidence.get("build_request", {})
			if request.get("sequence", -2) == sequence:
				evidence.before_build = request.before
				evidence.build_count = request.count
			evidence.erase("build_request")
			evidence.cost = result.get("cash_paid", -1)
		built_cell = int(result.cell_idx)
		built_type = String(result.building_id)
		pending_build = -1
		finish("build")
	elif command in [&"family.colonization.start", &"family.colonization.cancel"] and not completed.has("land"):
		if not result.get("ok", false):
			if sequence == pending_dispatch:
				pending_dispatch = -1
				_rejected("dispatch", result)
			return
		var expedition := int(result.get("expedition_handle", 0))
		match String(result.get("code", "")):
			"PREPARING", "STARTED":
				pending_dispatch = -1
				expeditions[expedition] = true
				if dawn:
					evidence.destination = result.get("target_cell", -1)
				finish("dispatch")
			"CLAIMED":
				expeditions.clear()
				new_cell = int(result.get("target_cell", -1))
				completed.dispatch = true
				skipped.erase("dispatch")
				finish("land")
			"RELOCATED", "RETURNED", "PREPARING_ABORTED", "PREPARING_UNBUILDABLE", \
					"CANCELLED", "CANCELLED_RETURNING", "TARGET_LOST_RETURNING":
				expeditions.erase(expedition)
				if not expeditions.is_empty() or not completed.has("dispatch"):
					return
				completed.erase("dispatch")
				feedback.dispatch = "本次没有建立新聚落。请重新派遣，选择已探索的无主地。"
				changed.emit()


func _published_rates() -> PackedStringArray:
	var values := PackedStringArray()
	var player = _player.get_ref()
	if player == null or player._country_facade == null:
		return values
	var policy: Dictionary = player._country_facade.tax_policy_snapshot(player.get_player_country_handle())
	var rates: PackedInt32Array = policy.get("default_rates_basis_points", PackedInt32Array())
	var modes: PackedInt32Array = policy.get("default_assessment_modes", PackedInt32Array())
	for index in mini(3, rates.size()):
		var mode := modes[index] if index < modes.size() else 0
		var prefix := "定额 " if mode == TaxLaneEditor.TAX_MODE_ABSOLUTE else ""
		values.append(prefix + TaxLaneEditor._format_value(rates[index], mode))
	return values


func _compare_rates() -> void:
	var current_tax := _published_rates()
	var changes := PackedStringArray()
	for index in mini(previous_tax.size(), current_tax.size()):
		if previous_tax[index] != current_tax[index]:
			changes.append("%s %s → %s" % [["所得税", "物资税", "营业税"][index], previous_tax[index], current_tax[index]])
	tax_change = "，".join(changes)
	previous_tax.clear()


func on_commit(country) -> void:
	if mode == "manual":
		return
	if dawn and mode == "active" and _player != null:
		_track_day(_player.get_ref(), country)
	if pending_tax.is_empty() or country == null:
		return
	while not pending_tax.is_empty():
		var page: Dictionary = country.poll_worker_command_receipts(receipt_cursor, 512)
		var next := int(page.get("last_publication_sequence", receipt_cursor))
		if next <= receipt_cursor:
			return
		receipt_cursor = next
		for row: Dictionary in page.get("receipts", []):
			var request := int(row.get("request_id", 0))
			if not pending_tax.has(request):
				continue
			match String(row.get("status", "")):
				"Committed":
					pending_tax.clear()
					var had_baseline := not previous_tax.is_empty()
					_compare_rates()
					if had_baseline and tax_change.is_empty():
						_rejected("tax", {"message":"本次默认税率没有变化。输入新值后按回车确认。"})
						return
					if dawn:
						evidence.tax_day = _player.get_ref()._world_clock.day_index()
					finish("tax")
					return
				"RejectedAtExecution":
					pending_tax.erase(request)
					_rejected("tax", row)
		if page.get("receipts", []).size() < 512:
			return


func capture() -> Dictionary:
	return {"version": 2, "dawn": dawn, "scenario": 1, "evidence": evidence.duplicate(true),
		"checkpoint": checkpoint, "mode": mode, "home": home, "collapsed": collapsed, "completed": completed.duplicate(),
		"skipped": skipped.duplicate(), "built_cell": built_cell, "built_type": built_type,
		"previous_tax": previous_tax.duplicate(), "tax_change": tax_change,
		"new_cell": new_cell, "pending_tax": pending_tax.duplicate(), "pending_build": pending_build,
		"pending_dispatch": pending_dispatch, "expeditions": expeditions.keys()}


func restore(data: Variant) -> void:
	dawn = false
	evidence.clear()
	checkpoint = -1
	if not data is Dictionary or data.get("version") not in [1, 2]:
		mode = "off"
		return
	if data.version == 2 and data.get("scenario") == 1 and data.get("evidence") is Dictionary:
		dawn = is_same(data.get("dawn"), true)
		evidence = data.evidence.duplicate(true)
		checkpoint = data.checkpoint if data.get("checkpoint") is int else -1
	mode = data.mode if data.get("mode") in ["welcome", "active", "off", "finished", "manual"] else "off"
	home = data.home if data.get("home") is int else -1
	collapsed = is_same(data.get("collapsed"), true)
	completed.clear()
	skipped.clear()
	var catalog := Lessons.MAIN + Lessons.EVENTS
	if dawn:
		for id in Dawn.CONTENT:
			catalog.append(Dawn.lesson(id))
	for lesson in catalog:
		if data.get("completed") is Dictionary and is_same(data.completed.get(lesson.id), true):
			completed[lesson.id] = true
		elif data.get("skipped") is Dictionary and is_same(data.skipped.get(lesson.id), true):
			skipped[lesson.id] = true
	built_cell = data.built_cell if data.get("built_cell") is int else -1
	built_type = data.built_type if data.get("built_type") is String else ""
	new_cell = data.new_cell if data.get("new_cell") is int else -1
	pending_build = data.pending_build if data.get("pending_build") is int else -1
	pending_dispatch = data.pending_dispatch if data.get("pending_dispatch") is int else -1
	expeditions.clear()
	if data.get("expeditions") is Array and completed.has("dispatch") and not completed.has("land"):
		for handle in data.expeditions:
			if handle is int:
				expeditions[handle] = true
	pending_tax.clear()
	previous_tax = data.previous_tax.duplicate() if data.get("previous_tax") is PackedStringArray else PackedStringArray()
	tax_change = data.tax_change if data.get("tax_change") is String else ""
	receipt_cursor = 0
	if data.get("pending_tax") is Dictionary:
		for request in data.pending_tax:
			if request is int and request > 0 and is_same(data.pending_tax[request], true):
				pending_tax[request] = true
	feedback.clear()
	changed.emit()


func totals(player) -> Dictionary:
	var country = player._country_facade
	var handle: int = player.get_player_country_handle()
	var state: Dictionary = country.snapshot(handle)
	var fiscal: Dictionary = country.fiscal_snapshot(handle)
	var summary: Dictionary = player.get_economy_facade().country_economy_overview(handle)
	summary = ArmyPopulation.apply_to_country_summary(summary,
		ArmyPopulation.for_country(player._ui_manager._country_view_model, handle))
	var population = summary.get("population")
	if population != null:
		population += maxi(0, int(summary.get("transit_population", 0)))
	var values := {"国库":state.get("cash", null), "领土":state.get("territory_count", null),
		"人口":population, "产业":summary.get("building_units", null),
		"科技":state.get("technology_count", null), "结算日":fiscal.get("sample_day", -1)}
	if fiscal.get("ok", false) and fiscal.get("has_settlement", true):
		values["实收"] = 0
		for amount in fiscal.get("collected", []):
			values["实收"] += amount
	return values


func track_order(command: StringName, args: Dictionary, result: Dictionary) -> void:
	if command == &"research.enqueue":
		evidence.research_requested = args.get("technology_id", "")
	elif command == &"military.state.build":
		evidence.lodge_requested = true
	elif command == &"country.tax.set_default" and not completed.has("tax"):
		var player = _player.get_ref()
		var policy: Dictionary = player._country_facade.tax_policy_snapshot(player.get_player_country_handle())
		var rates = policy.get("default_rates_basis_points", [])
		var modes = policy.get("default_assessment_modes", [])
		var kind := int(args.get("kind", -1))
		if kind >= 0 and kind < rates.size() and kind < modes.size():
			evidence.original_tax = {"kind":kind, "rate_basis_points":rates[kind], "tax_assessment_mode":modes[kind]}
	elif command == &"construction.build" and not completed.has("production"):
		var cell := int(args.get("cell_idx", -1))
		var building := String(args.get("building_id", ""))
		evidence.build_request = {"sequence":result.get("sequence", -1), "count":args.get("count", 1),
			"before":industry_snapshot(cell, building)}
	elif command == &"country.admin.district.rename":
		evidence.rename = {"id":args.district_id, "name":args.display_name, "requests":result.get("request_ids", [])}
	elif command == &"family.founding.choose":
		var dialog = _player.get_ref()._ui_manager._family_founding_dialog
		var index := int(args.get("choice_index", -1))
		if index >= 0 and index < dialog._cards.size():
			var card = dialog._cards[index]
			evidence.family = card._title.text + " · " + card._trait_summary.text.left(24)
	elif command in [&"military.corps.move", &"military.corps.hold", &"military.corps.explore", &"military.army.explore", &"military.army.station"]:
		evidence.order = {"army":args.get("army", 0), "corps":args.get("corps_id", 0),
			"cell":args.get("cell", -1), "sequence":result.get("sequence", -1), "day":result.get("effective_day", -1)}
	elif command in [&"military.corps.create", &"military.corps.edit"]:
		evidence.recruit_requested = true
	elif command in [&"diplomacy.send_gift", &"diplomacy.non_aggression", &"diplomacy.open_borders", &"diplomacy.trade_agreement"]:
		var workspace = _player.get_ref()._ui_manager._country_panel._diplomacy_workspace
		var sheet: Dictionary = workspace.sheet()
		if sheet.get("handle") == args.get("target"):
			evidence.before_opinion = sheet.get("diplomacy", {}).get("opinion")
		evidence.diplomacy_sequence = result.get("sequence", -1)
		evidence.neighbor = args.get("target_country", args.get("target", 0))


func _dawn_result(command: String, result: Dictionary) -> void:
	var step := ""
	match command:
		"military.state.build":
			evidence.erase("lodge_requested")
			if result.get("building_id") != "warrior_lodge" and result.get("ok", false):
				return
			step = "lodge"
		"country.admin.district.assign_cells", "country.admin.district.assign_cell", "country.admin.district.rename", "country.admin.district.add", "country.admin.district.move":
			step = "district"
		"ideology.choose", "ideology.equip":
			step = "ideology"
		"military.army.station", "military.army.explore", "military.corps.move", "military.corps.hold", "military.corps.explore":
			step = "station"
		"diplomacy.send_gift", "diplomacy.non_aggression", "diplomacy.open_borders", "diplomacy.trade_agreement":
			step = "peace"
	if step.is_empty() or completed.has(step):
		return
	if step == "peace" and result.get("sequence", -1) != evidence.get("diplomacy_sequence", -2):
		return
	if step == "peace":
		evidence.erase("diplomacy_sequence")
		var refusal: String = result.get("code", "")
		if refusal in ["opinion_too_low", "offer_value_too_low"]:
			evidence.peace = "对方拒绝了提议 · " + ("好感不足" if refusal == "opinion_too_low" else "报价不足")
			finish(step)
			return
		if result.get("ok", false):
			evidence.peace = "赠礼已送达" if command == "diplomacy.send_gift" else "和平提议已生效"
			finish(step)
			return
	if step == "station":
		if result.get("sequence", -1) != evidence.get("order", {}).get("sequence", -2):
			return
		if not result.get("ok", false):
			evidence.erase("order")
			_rejected(step, result)
		return
	if not result.get("ok", false):
		_rejected(step, result)
		return
	evidence[step] = result.get("message", result.get("code", ""))
	finish(step)


func _track_day(player, country) -> void:
	if player == null or country == null:
		return
	if evidence.has("rename") and not completed.has("district"):
		var districts: Dictionary = player.get_country_districts_snapshot()
		for district in districts.get("districts", []):
			if district.district_id == evidence.rename.id and district.get("name_override", "") == evidence.rename.name:
				evidence.district = district.name_override
				evidence.erase("rename")
				finish("district")
				break
	if completed.has("tax") and not evidence.has("after_tax"):
		var values := totals(player)
		if values.has("实收") and values["结算日"] > evidence.get("tax_day", -1):
			evidence.after_tax = values
	if not completed.has("technology") and war_bands >= 0 and current().get("id") == "technology":
		var research: Dictionary = country.research_snapshot(player.get_player_country_handle())
		if country.has_completed_technology(player.get_player_country_handle(), thinking):
			evidence.erase("research_requested")
		if war_bands in research.get("queue_technology_indices", []) or player.panel_access.lock_reason("military").is_empty():
			finish("technology")
	if not completed.has("station") and (evidence.has("order") or evidence.has("recruit_requested")):
		_track_corps(player)
	results_updated.emit()


func _track_corps(player) -> void:
	var military = player._military_facade()
	if military == null:
		return
	var snapshot: Dictionary = military.country_snapshot(player.get_player_country_handle())
	var order: Dictionary = evidence.get("order", {})
	for row in snapshot.get("corps", []):
		if row.get("closing", false) or row.get("actual_heads", 0) <= 0:
			continue
		evidence.corps = row.id
		evidence.heads = row.actual_heads
		evidence.payroll = row.get("paid_payroll_30")
		if not completed.has("recruit"):
			finish("recruit")
		# 命令受理不能证明到达。以发布日期、军团编号、现驻地和行军人数核实。
		if order.get("corps") == row.id and row.get("anchor_cell", -1) == order.get("cell") and row.get("marching_heads", 0) == 0 and snapshot.get("published_day", -1) >= order.day:
			evidence.station_cell = row.anchor_cell
			finish("station")
			return
	if order.get("army", 0) > 0 and snapshot.get("published_day", -1) >= order.day:
		for army in snapshot.get("armies", []):
			if army.handle == order.army and army.cell == order.cell:
				finish("station")
				return


# 按地块和产业汇总多个经营组，保留正式结算日，避免把扩建前的产出当成新收获。
func industry_snapshot(cell: int, building: String) -> Dictionary:
	if cell < 0 or building.is_empty() or _player == null or _player.get_ref() == null:
		return {}
	var snapshot: Dictionary = _player.get_ref().get_economy_facade().building_cell_snapshot(cell)
	if not snapshot.get("ok", false):
		return {}
	var type: int = snapshot.get("building_type_ids", []).find(building)
	if type < 0:
		return {}
	var totals := {"day":snapshot.get("state_day", -1), "generation":snapshot.get("settlement_generation", -1),
		"count":0, "staff":0, "jobs":0, "output":0, "sold":0}
	var groups = snapshot.get("group_type_ids", [])
	var offsets = snapshot.get("employee_fill_offsets", [])
	for i in groups.size():
		if groups[i] != type or snapshot.group_counts[i] <= 0:
			continue
		totals.count += snapshot.group_counts[i]
		totals.staff += snapshot.filled_owner[i]
		totals.jobs += snapshot.owner_required[i]
		totals.output += snapshot.last_output[i]
		totals.sold += snapshot.last_sold[i]
		if offsets.size() == groups.size() + 1:
			for role in range(offsets[i], offsets[i + 1]):
				totals.staff += snapshot.employee_filled[role]
				totals.jobs += snapshot.employee_required[role]
	return totals
