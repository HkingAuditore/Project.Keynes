class_name NarrativeEventService
extends RefCounted

## Reads the executor's committed story frame and forwards player choices.
signal offer_ready(offer: Dictionary)
signal offer_changed(offer: Dictionary)
signal chronicle_updated()

var _notice_history: Array = []
signal choice_resolved(record: Dictionary)
signal ai_generation_requested(request_spec: Dictionary)

const CatalogPacket = preload("res://scripts/narrative/narrative_catalog_packet.gd")

var _bus = null
var _country: int = 0
var _view: Dictionary = {}
var _dispatched_ai_requests: Dictionary = {}
var _pending_ai_replies: Dictionary = {}
var _executor_started := false
var _last_record: int = 0
var _session_generation := 0
var _catalog: NarrativeEventCatalog


func bind_world(generator, clock: WorldClock, country: int, seed: int,
		enable_ai: bool, pause_mask: int = 255) -> Dictionary:
	_country = country
	_bus = generator.get_gameplay_event_bus()
	_session_generation += 1
	_dispatched_ai_requests.clear()
	_pending_ai_replies.clear()
	_executor_started = false
	var packet := CatalogPacket.build(catalog(), generator, clock, country, seed, enable_ai, pause_mask)
	if _bus == null or not _bus.configure_story(packet):
		return {"ok": false, "code": "narrative_executor_configure_failed"}
	_refresh_view()
	var records: Array = _view.get("chronicle", [])
	_last_record = 0 if records.is_empty() else int(records[0].get("record_id", 0))
	_dispatch_ai_requests()
	return {"ok": true}


func release_world() -> Dictionary:
	_bus = null
	_country = 0
	_view = {}
	_session_generation += 1
	_dispatched_ai_requests.clear()
	_pending_ai_replies.clear()
	_executor_started = false
	_last_record = 0
	_notice_history.clear()
	return {"ok": true}


func catalog() -> NarrativeEventCatalog:
	if _catalog == null:
		_catalog = NarrativeEventCatalog.build_default_catalog()
	return _catalog


func executor_started() -> void:
	_executor_started = true
	for sequence: int in _pending_ai_replies.keys():
		_forward_ai_reply(sequence)
	consume_committed()


func consume_committed() -> void:
	_refresh_view()
	_dispatch_ai_requests()
	var records: Array = _view.get("chronicle", [])
	var fresh: Array[Dictionary] = []
	for row: Dictionary in records:
		var id := int(row.get("record_id", 0))
		if id <= _last_record:
			break
		fresh.push_front(row.duplicate(true))
	for row in fresh:
		_last_record = int(row.record_id)
		# 阶层变动直接写入史册，没有玩家选择，也不能触发结果页。
		if row.has("offer_id") or not row.get("notice_only", false):
			choice_resolved.emit(row)
	if not fresh.is_empty():
		chronicle_updated.emit()


func _dispatch_ai_requests() -> void:
	for request: Dictionary in _view.get("ai_requests", []):
		var sequence := int(request.get("ai_request_seq", 0))
		if sequence > 0 and not _dispatched_ai_requests.has(sequence):
			_dispatched_ai_requests[sequence] = true
			ai_generation_requested.emit(request.duplicate(true))


func event_pause_mask() -> int:
	return int(_view.get("event_pause_mask", 255))


func update_event_pause_mask(mask: int) -> Dictionary:
	var result := _request(&"pause_policy", {"mask": mask})
	if bool(result.get("ok", false)):
		_refresh_view()
	return result


func active_offer() -> Dictionary:
	return (_view.get("active_offer", {}) as Dictionary).duplicate(true)


func refresh_offer() -> void:
	_refresh_view()


func has_active_offer() -> bool:
	return not (_view.get("active_offer", {}) as Dictionary).is_empty()


func ready_queue() -> Array:
	return (_view.get("ready_queue", []) as Array).duplicate(true)


func ready_queue_size() -> int:
	return (_view.get("ready_queue", []) as Array).size()


func unrest_fact_cursor() -> int:
	return int(_view.get("unrest_fact_cursor", -1))


func choose_option(args: Dictionary, sequence: int) -> Dictionary:
	var command := args.duplicate()
	command["country"] = _country
	command["sequence"] = sequence
	var result := _request(&"choose", command)
	if bool(result.get("ok", false)) or result.get("code") == "narrative_offer_mismatch":
		_refresh_view()
	return result


func set_ai_enabled(enabled: bool) -> void:
	if _bus != null:
		_request(&"ai_enabled", {"enabled": enabled})
		_refresh_view()


func ai_reply_handler(request: Dictionary) -> Callable:
	return _submit_ai_reply.bind(_session_generation,
		int(request.get("ai_request_seq", 0)), int(request.get("effective_day", -1)))


func _submit_ai_reply(result: Dictionary, session_generation: int, sequence: int, day: int) -> void:
	if session_generation != _session_generation or _bus == null:
		return
	var definition = result.get("definition")
	var accepted := bool(result.get("ok", false)) and definition != null
	var payload := {"ai_request_seq": sequence, "effective_day": day, "ok": accepted}
	if accepted:
		payload["definition"] = CatalogPacket.encode_event(definition)
	else:
		payload["code"] = result.get("code", "ai_generation_failed")
	_pending_ai_replies[sequence] = payload
	# The transport can complete synchronously while a restored session is still
	# binding. world_ready delivers the buffered reply after the executor starts.
	if _executor_started:
		_forward_ai_reply(sequence)


func _forward_ai_reply(sequence: int) -> void:
	var receipt := _request(&"ai_result", _pending_ai_replies[sequence])
	if bool(receipt.get("admitted", false)):
		_pending_ai_replies.erase(sequence)
	else:
		push_warning("AI story reply %d was not admitted (%s)" % [sequence, receipt.get("code", "")])


func apply_notice_history(history: Array) -> void:
	_notice_history = history


func capture_notice_history() -> Array:
	return _notice_history.duplicate(true)


func restore_notice_history(rows: Array) -> void:
	_notice_history = rows.duplicate(true)


func chronicle_for_display(filter_cell: int) -> Array[Dictionary]:
	var records := get_chronicle(0, 256, filter_cell)
	for row in _notice_history:
		if filter_cell < 0 or int(row.cell_idx) == filter_cell:
			records.append(row.duplicate(true))
	records.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("resolved_day", a.get("day", -1))) > int(b.get("resolved_day", b.get("day", -1))))
	return records.slice(0, 128)


func get_chronicle(offset: int = 0, limit: int = 64, filter_cell: int = -1) -> Array[Dictionary]:
	var filtered: Array[Dictionary] = []
	for row: Dictionary in _view.get("chronicle", []):
		if filter_cell < 0 or int(row.get("cell_idx", -1)) == filter_cell:
			filtered.append(row.duplicate(true))
	var first := clampi(offset, 0, filtered.size())
	return filtered.slice(first, mini(first + maxi(1, limit), filtered.size()))


func chronicle_total_count(filter_cell: int = -1) -> int:
	return get_chronicle(0, 256, filter_cell).size()


func _request(kind: StringName, args: Dictionary) -> Dictionary:
	if _bus == null:
		return {"ok": false, "code": "narrative_runtime_unavailable"}
	return _bus.submit_story_request(kind, args)


func _refresh_view() -> void:
	if _bus == null:
		return
	var previous := int(_view.get("active_offer", {}).get("offer_id", 0))
	_view = _bus.story_view()
	var offer := active_offer()
	if not offer.is_empty() and int(offer.offer_id) != previous:
		offer_ready.emit(offer)
	elif offer.is_empty() and previous != 0:
		offer_changed.emit(offer)
