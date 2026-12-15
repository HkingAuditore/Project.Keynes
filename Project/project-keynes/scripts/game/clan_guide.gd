extends RefCounted

## 教学只记录玩家看过的页面和正式回执，不发模拟命令。
const Lessons = preload("res://scripts/game/clan_lessons.gd")
const PRACTICE := ["founding", "build", "tax", "dispatch", "land"]
signal changed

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


func bind(player, start_cell: int) -> void:
	_player = weakref(player)
	home = start_cell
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
		return Lessons.FOUNDING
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
	feedback[key] = "请求已受理。请让时间继续，等待生效。"
	changed.emit()


func _rejected(key: String, result: Dictionary) -> void:
	var message := String(result.get("message", "")).strip_edges()
	feedback[key] = message if not message.is_empty() else "这次操作未生效，请检查条件后重新提交。"
	changed.emit()


func settled(command: StringName, result: Dictionary) -> void:
	var player = _player.get_ref() if _player != null else null
	if player == null or int(result.get("country_handle", player.get_player_country_handle())) != player.get_player_country_handle():
		return
	var sequence := int(result.get("sequence", -1))
	if command == &"construction.build" and not completed.has("build"):
		if not result.get("ok", false):
			if sequence == pending_build:
				pending_build = -1
				_rejected("build", result)
			return
		if int(result.get("cell_idx", -1)) < 0 or String(result.get("building_id", "")).is_empty():
			return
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
					finish("tax")
					return
				"RejectedAtExecution":
					pending_tax.erase(request)
					_rejected("tax", row)
		if page.get("receipts", []).size() < 512:
			return


func capture() -> Dictionary:
	return {"version": 1, "mode": mode, "home": home, "collapsed": collapsed, "completed": completed.duplicate(),
		"skipped": skipped.duplicate(), "built_cell": built_cell, "built_type": built_type,
		"previous_tax": previous_tax.duplicate(), "tax_change": tax_change,
		"new_cell": new_cell, "pending_tax": pending_tax.duplicate(), "pending_build": pending_build,
		"pending_dispatch": pending_dispatch, "expeditions": expeditions.keys()}


func restore(data: Variant) -> void:
	if not data is Dictionary or data.get("version") != 1:
		mode = "off"
		return
	mode = data.mode if data.get("mode") in ["welcome", "active", "off", "finished"] else "off"
	home = data.home if data.get("home") is int else -1
	collapsed = is_same(data.get("collapsed"), true)
	completed.clear()
	skipped.clear()
	for lesson in Lessons.MAIN + Lessons.EVENTS:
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
	if not pending_tax.is_empty():
		feedback.tax = "税率已提交。请让时间继续，等待生效。"
	if pending_build >= 0:
		feedback.build = "营造已提交。请让时间继续，等待生效。"
	if pending_dispatch >= 0:
		feedback.dispatch = "派遣已提交。请让时间继续，等待生效。"
	changed.emit()
