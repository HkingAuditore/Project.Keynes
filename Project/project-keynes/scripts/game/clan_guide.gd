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


func skipped_by(id: String) -> String:
	if skipped.has(id): return id
	# 旧档或先行开拓已有可查的新地，独立练习仍有目标。
	if id == "fieldwork" and new_cell >= 0: return ""
	if dawn:
		for prior in skipped:
			if Dawn.SKIP.has(prior) and id in Dawn.SKIP[prior].omit: return prior
	return ""


func _dawn_current() -> Dictionary:
	for steps in Dawn.STEPS:
		for id in steps:
			if completed.has(id) or not skipped_by(id).is_empty():
				continue
			if id in ["speed", "production", "harvest"] and built_cell < 0:
				continue
			if id == "harvest" and not completed.has("production"): continue
			if id == "expenses" and not completed.has("station"): continue
			if id in ["politics", "district", "ideology", "settlement", "station", "fieldwork"] and new_cell < 0:
				continue
			if id in ["station", "expenses"] and (not completed.has("recruit") or int(evidence.get("corps", 0)) <= 0):
				continue
			if id == "fieldwork" and completed.has("recap"): continue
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


func _founding_changed(offer: Dictionary) -> void:
	if dawn and offer.is_empty() and evidence.has("family"): completed.founding = true
	changed.emit()


func _access_changed(_sections: Array) -> void:
	changed.emit()


func _reconcile_access() -> void:
	# 教学局只有正式落户回执能证明开拓成功。其他途径开放政务不代表已建新聚落。
	if dawn: return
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


func _discard_skipped_waits() -> void:
	if not dawn: return
	if skipped.has("reinvest") or (skipped.has("build") and evidence.get("decision") != "build"):
		pending_build = -1
		evidence.erase("build_request")
	if skipped.has("dispatch") or skipped.has("land"):
		pending_dispatch = -1
		expeditions.clear()
	if skipped.has("tax") or skipped.has("review"):
		pending_tax.clear()
		previous_tax.clear()
	var waits := {"research_request":"technology", "research_requested":"technology", "rename":"district",
			"order":"station", "recruit_requested":"recruit", "lodge_requested":"lodge", "diplomacy_sequence":"peace"}
	for key in waits:
		if not skipped_by(waits[key]).is_empty(): evidence.erase(key)


func finish(id: String, skip := false) -> void:
	if dawn and not skipped_by(id).is_empty(): return
	if skip:
		skipped[id] = true
		_discard_skipped_waits()
	else:
		completed[id] = true
		skipped.erase(id)
	feedback.erase(id)
	changed.emit()


func admitted(command: StringName, result: Dictionary) -> void:
	if mode == "manual" or (dawn and mode != "active"):
		return
	if dawn and command == &"country.tax.set_default":
		# 成功请求由同一分发路径的 track_order 按税种登记。此信号不含税种。
		if not result.get("ok", false) and current().get("id") in ["tax", "review"]:
			_rejected(current().id, result)
		return
	var key := String({&"construction.build":"build", &"country.tax.set_default":"tax",
		&"family.colonization.start":"dispatch"}.get(command, ""))
	if dawn and key == "build" and current().get("id") == "reinvest":
		if not result.get("ok", false):
			_rejected("reinvest", result)
		elif pending_build < 0:
			pending_build = int(result.get("sequence", -1))
			feedback.erase("reinvest")
			changed.emit()
		return
	if key.is_empty() or completed.has(key) or (dawn and not skipped_by(key).is_empty()):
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
		if pending_build < 0 or pending_build != sequence:
			return
		pending_build = -1
		if result.get("ok", false):
			evidence.reinvestment = result.get("cash_paid")
			finish("reinvest")
		else:
			_rejected("reinvest", result)
		return
	if command == &"construction.build" and not completed.has("build") and not (dawn and skipped.has("build")):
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
		if dawn and not skipped_by("land").is_empty(): return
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


func can_restore_tax() -> bool:
	if not pending_tax.is_empty() or not evidence.has("after_tax") or not evidence.has("original_tax"): return false
	var original: Dictionary = evidence.original_tax
	var player = _player.get_ref()
	var policy: Dictionary = player._country_facade.tax_policy_snapshot(player.get_player_country_handle())
	var rates = policy.get("default_rates_basis_points", [])
	var modes = policy.get("default_assessment_modes", [])
	var lane := int(original.get("kind", -1))
	if lane < 0 or lane >= rates.size() or lane >= modes.size(): return false
	return rates[lane] != original.get("rate_basis_points") or modes[lane] != original.get("tax_assessment_mode")


func _compare_rates() -> void:
	var current_tax := _published_rates()
	var changes := PackedStringArray()
	for index in mini(previous_tax.size(), current_tax.size()):
		if dawn and index != evidence.get("original_tax", {}).get("kind", 0): continue
		if previous_tax[index] != current_tax[index]:
			changes.append("%s %s → %s" % [["所得税", "物资税", "营业税"][index], previous_tax[index], current_tax[index]])
	tax_change = "，".join(changes)
	previous_tax.clear()


func on_commit(country) -> void:
	if mode == "manual":
		return
	if dawn and mode == "active" and _player != null:
		_track_day(_player.get_ref(), country)
	if country == null: return
	while not pending_tax.is_empty() or evidence.has("research_request") or evidence.has("rename"):
		var page: Dictionary = country.poll_worker_command_receipts(receipt_cursor, 512)
		var next := int(page.get("last_publication_sequence", receipt_cursor))
		if next <= receipt_cursor:
			return
		receipt_cursor = next
		for row: Dictionary in page.get("receipts", []):
			var request := int(row.get("request_id", 0))
			var rejected: bool = row.get("status") == "RejectedAtExecution"
			if request == evidence.get("research_request", -1):
				if rejected or row.get("status") == "Committed": evidence.erase("research_request")
				if rejected:
					evidence.erase("research_requested")
					_rejected("technology", row)
			if rejected and request in evidence.get("rename", {}).get("requests", []):
				evidence.erase("rename")
				_rejected("district", row)
			if not pending_tax.has(request):
				continue
			match String(row.get("status", "")):
				"Committed":
					if dawn and completed.has("tax"):
						pending_tax.erase(request)
						feedback.review = "最新税率已生效。首次调整的收支对照仍保留。"
						changed.emit()
						continue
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
					_rejected("review" if completed.has("tax") else "tax", row)
		if page.get("receipts", []).size() < 512:
			return


func capture() -> Dictionary:
	return {"version": 3, "dawn": dawn, "scenario": 1, "evidence": evidence.duplicate(true),
		"checkpoint": checkpoint, "mode": mode, "home": home, "collapsed": collapsed, "completed": completed.duplicate(),
		"skipped": skipped.duplicate(), "built_cell": built_cell, "built_type": built_type,
		"previous_tax": previous_tax.duplicate(), "tax_change": tax_change,
		"new_cell": new_cell, "pending_tax": pending_tax.duplicate(), "pending_build": pending_build,
		"pending_dispatch": pending_dispatch, "expeditions": expeditions.keys()}


# 新版记录先完整校验，失败只关闭教学。旧版没有的字段仍由旧版路径补齐。
static func _valid_record(data: Variant) -> bool:
	if not data is Dictionary or not data.get("version") is int: return false
	if data.version in [1, 2]: return true
	if data.version != 3 or data.get("scenario") != 1 or not data.get("dawn") is bool: return false
	if data.get("mode") not in ["welcome", "active", "off", "finished", "manual"]: return false
	if not data.get("collapsed") is bool or not data.get("built_type") is String: return false
	if not data.get("previous_tax") is PackedStringArray or not data.get("tax_change") is String: return false
	for key in ["home", "new_cell", "built_cell", "pending_build", "pending_dispatch", "checkpoint"]:
		if not data.get(key) is int or data[key] < -1: return false
	if data.checkpoint >= Dawn.CHECKPOINTS.size() or not data.get("expeditions") is Array: return false
	for handle in data.expeditions:
		if not handle is int or handle < 0: return false
	for field in ["completed", "skipped", "pending_tax"]:
		if not data.get(field) is Dictionary: return false
		for key in data[field]:
			if not is_same(data[field][key], true): return false
			if field == "pending_tax":
				if not key is int or key <= 0: return false
			elif typeof(key) not in [TYPE_STRING, TYPE_STRING_NAME]: return false
	var proof = data.get("evidence")
	if not proof is Dictionary: return false
	for key in ["market_note", "consumer_note", "good", "decision", "family"]:
		if proof.has(key) and not proof[key] is String: return false
	for key in ["initial", "before_tax", "after_tax", "original_tax", "build_request", "before_build", "after_build", "rename", "order"]:
		if proof.has(key) and not proof[key] is Dictionary: return false
	if proof.has("rename"):
		if not proof.rename.get("id") is int or not proof.rename.get("name") is String: return false
		if typeof(proof.rename.get("requests")) not in [TYPE_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_INT32_ARRAY]: return false
	if proof.has("order"):
		for key in ["day", "cell", "corps"]:
			if not proof.order.get(key) is int: return false
	if proof.has("research_request") and (not proof.research_request is int or proof.research_request <= 0): return false
	return not proof.has("recruit_requested") or _valid_recruit_request(proof.recruit_requested)


func restore(data: Variant) -> void:
	if not _valid_record(data): data = {"version":1, "mode":"off"}
	dawn = false
	evidence = {}
	checkpoint = -1
	if data.version >= 2 and data.get("scenario") == 1 and data.get("evidence") is Dictionary:
		dawn = is_same(data.get("dawn"), true)
		evidence = data.evidence.duplicate(true)
		for note in ["market_note", "consumer_note"]:
			if evidence.has(note) and not evidence[note] is String: evidence.erase(note)
		if evidence.has("recruit_requested"):
			if data.version == 2 and is_same(evidence.recruit_requested, true):
				# 旧档只知道曾下过命令，无法证明哪支军团属于本次练习。
				evidence.erase("recruit_requested")
			elif not _valid_recruit_request(evidence.recruit_requested):
				evidence.erase("recruit_requested")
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
	_discard_skipped_waits()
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


func _track_default_tax(args: Dictionary, result: Dictionary) -> void:
	var id: String = current().get("id", "")
	if id not in ["tax", "review"]: return
	var kind := int(args.get("kind", -1))
	var expected: int = evidence.get("original_tax", {}).get("kind", 0) if id == "review" else 0
	if kind != expected:
		_rejected(id, {"message":"已提交其他税种的调整。本课只核对全国默认所得税。"})
		return
	var requests = result.get("request_ids", [])
	if requests.is_empty(): return
	if id == "tax" and pending_tax.is_empty():
		var player = _player.get_ref()
		var policy: Dictionary = player._country_facade.tax_policy_snapshot(player.get_player_country_handle())
		var rates = policy.get("default_rates_basis_points", [])
		var modes = policy.get("default_assessment_modes", [])
		if kind >= rates.size() or kind >= modes.size(): return
		evidence.original_tax = {"kind":kind, "rate_basis_points":rates[kind], "tax_assessment_mode":modes[kind]}
		evidence.before_tax = totals(player)
		previous_tax = _published_rates()
	for request in requests:
		if int(request) > 0: pending_tax[int(request)] = true
	feedback.erase(id)
	changed.emit()


func track_order(command: StringName, args: Dictionary, result: Dictionary) -> void:
	if command == &"research.enqueue":
		if skipped.has("technology") or completed.has("technology"): return
		var tech := String(args.get("technology_id", ""))
		if tech not in ["tech.early_knowledge_institution", "tech.military.war_bands"]: return
		evidence.research_requested = tech
		var ids = result.get("request_ids", [])
		if ids.size() and ids[0] > 0: evidence.research_request = int(ids[0])
		feedback.erase("technology")
	elif command == &"research.remove" and evidence.get("research_requested") == args.get("technology_id"):
		evidence.erase("research_requested")
		evidence.erase("research_request")
	elif command == &"military.state.build" and current().get("id") == "lodge":
		evidence.lodge_requested = true
	elif command == &"country.tax.set_default":
		_track_default_tax(args, result)
	elif command == &"construction.build" and not completed.has("build") and not skipped.has("build"):
		var cell := int(args.get("cell_idx", -1))
		var building := String(args.get("building_id", ""))
		evidence.build_request = {"sequence":result.get("sequence", -1), "count":args.get("count", 1),
			"before":industry_snapshot(cell, building)}
	elif command == &"country.admin.district.rename" and current().get("id") == "district":
		var snapshot: Dictionary = _player.get_ref().get_country_districts_snapshot()
		var home_district := false
		for entry in snapshot.get("districts", []):
			if entry.get("district_id") == args.district_id and home in entry.get("cells", []):
				home_district = not args.display_name.is_empty() and args.display_name != entry.get("name_override", "")
		if not home_district:
			_rejected("district", {"message":"本课请选中母城所在的区，给它取一个新名字。"})
			return
		feedback.erase("district")
		evidence.rename = {"id":args.district_id, "name":args.display_name, "requests":result.get("request_ids", [])}
	elif command == &"family.founding.choose":
		var dialog = _player.get_ref()._ui_manager._family_founding_dialog
		var index := int(args.get("choice_index", -1))
		if index >= 0 and index < dialog._cards.size():
			var card = dialog._cards[index]
			evidence.family = card._title.text + " · " + card._effect_preview.get_parsed_text().strip_edges()
	elif command == &"military.corps.move" and current().get("id") == "station":
		if args.get("corps_id") != evidence.get("corps") or args.get("cell") != new_cell:
			_rejected("station", {"message":"请让本次组建的巡卫前往金圈标记的新聚落。"})
			return
		evidence.order = {"army":args.get("army", 0), "corps":args.get("corps_id", 0),
			"cell":args.get("cell", -1), "sequence":result.get("sequence", -1), "day":result.get("effective_day", -1)}
	elif command in [&"military.corps.create", &"military.corps.edit"]:
		if current().get("id") != "recruit":
			return
		var player = _player.get_ref()
		var military = player._military_facade()
		var previous := PackedInt64Array()
		for row in military.country_snapshot(player.get_player_country_handle()).get("corps", []):
			previous.append(row.id)
		var pairs = args.get("int_pairs", [])
		if pairs.size() < 2 or pairs[0] != military.unit_ids().find("conscript") or pairs[1] != 2:
			evidence.erase("recruit_requested")
			_rejected("recruit", {"message":"编制已提交，但练习需要 2 名征召兵。可编辑刚才的军团。"})
			return
		evidence.recruit_requested = {"previous":previous, "id":int(args.get("other", 0)),
			"day":int(result.effective_day), "sequence":int(result.sequence)}
		feedback.erase("recruit")
		changed.emit()
	elif command in [&"diplomacy.send_gift", &"diplomacy.non_aggression", &"diplomacy.open_borders", &"diplomacy.trade_agreement"]:
		if not skipped_by("peace").is_empty() or completed.has("peace"): return
		var workspace = _player.get_ref()._ui_manager._country_panel._diplomacy_workspace
		var sheet: Dictionary = workspace.sheet()
		if sheet.get("handle") == args.get("target"):
			evidence.before_opinion = sheet.get("diplomacy", {}).get("opinion")
		evidence.diplomacy_sequence = result.get("sequence", -1)
		evidence.neighbor = args.get("target_country", args.get("target", 0))


static func _valid_recruit_request(request: Variant) -> bool:
	return request is Dictionary and request.get("previous") is PackedInt64Array \
		and request.get("id") is int and request.id >= 0 and request.get("day") is int and request.day >= 0 \
		and request.get("sequence") is int and request.sequence >= 0


static func _matches_recruit(row: Dictionary, request: Dictionary, day: int) -> bool:
	if not _valid_recruit_request(request) or day < request.day:
		return false
	if row.get("target_heads") != 2 or row.get("service_type") != 1 or int(row.get("actual_heads", 0)) <= 0:
		return false
	return row.id == request.id if request.id > 0 else row.id not in request.previous


func _dawn_result(command: String, result: Dictionary) -> void:
	var step := ""
	match command:
		"military.corps.create", "military.corps.edit":
			var request: Dictionary = evidence.get("recruit_requested", {})
			if request.get("sequence", -2) == result.get("sequence", -1) and not result.get("ok", false):
				evidence.erase("recruit_requested")
				_rejected("recruit", result)
			return
		"military.state.build":
			evidence.erase("lodge_requested")
			if result.get("building_id") != "warrior_lodge" and result.get("ok", false):
				return
			step = "lodge"
		"ideology.choose", "ideology.equip":
			step = "ideology"
		"military.army.station", "military.army.explore", "military.corps.move", "military.corps.hold", "military.corps.explore":
			step = "station"
		"diplomacy.send_gift", "diplomacy.non_aggression", "diplomacy.open_borders", "diplomacy.trade_agreement":
			step = "peace"
	if step.is_empty() or completed.has(step) or not skipped_by(step).is_empty():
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
			changed.emit()
	if not completed.has("technology") and war_bands >= 0 and current().get("id") == "technology":
		var research: Dictionary = country.research_snapshot(player.get_player_country_handle())
		if evidence.get("research_requested") == "tech.early_knowledge_institution" and country.has_completed_technology(player.get_player_country_handle(), thinking):
			evidence.erase("research_requested")
		if war_bands in research.get("queue_technology_indices", []) or player.panel_access.lock_reason("military").is_empty():
			evidence.erase("research_requested")
			evidence.erase("research_request")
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
		if not completed.has("recruit"):
			if not _matches_recruit(row, evidence.get("recruit_requested", {}), snapshot.get("published_day", -1)):
				continue
			evidence.corps = row.id
			evidence.heads = row.actual_heads
			evidence.erase("recruit_requested")
			finish("recruit")
		if row.id != evidence.get("corps") or order.get("cell", -1) != new_cell:
			continue
		evidence.payroll = row.get("paid_payroll_30")
		# 命令受理不能证明到达。以发布日期、军团编号、现驻地和行军人数核实。
		if order.get("corps") == row.id and row.get("anchor_cell", -1) == order.get("cell") and row.get("marching_heads", 0) == 0 and snapshot.get("published_day", -1) >= order.day:
			evidence.station_cell = row.anchor_cell
			finish("station")
			return
	if new_cell >= 0 and order.get("cell") == new_cell and order.get("army", 0) > 0 and snapshot.get("published_day", -1) >= order.day:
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
