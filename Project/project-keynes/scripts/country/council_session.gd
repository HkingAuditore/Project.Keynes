extends RefCounted

## Lightweight advisor session. Consumes only the committed daily projection.
signal published(frame: Dictionary)

var frame: Dictionary = {}
var enabled := true
var muted := false
var dismissed: Dictionary = {}
var _country: CountryFacade
var _handle := 0
var _announced: Dictionary = {}


func bind(country, handle: int) -> void:
	if _country == country and handle == _handle:
		return
	_country = country as CountryFacade
	_handle = handle
	frame = {}
	_announced.clear()
	if _country != null and _country._world_ext != null and _country._world_ext.has_method("get_council_snapshot"):
		accept(_country._world_ext.get_council_snapshot())
	if frame.is_empty():
		published.emit(frame)


func accept(view: Dictionary) -> void:
	if view.is_empty() or int(view.get("country", 0)) != _handle or _handle <= 0:
		return
	if int(view.get("day", -1)) < int(frame.get("day", -1)):
		return
	frame = view
	# Prune dismissed/announced keys whose underlying condition has cleared.
	var live := {}
	for hint in frame.get("hints", []):
		if hint is Dictionary:
			live[String(hint.get("id", ""))] = true
	for key in dismissed.keys():
		if not live.has(key):
			dismissed.erase(key)
	for key in _announced.keys():
		if not live.has(key):
			_announced.erase(key)
	published.emit(frame)


func active_hints() -> Array:
	if not enabled:
		return []
	var result: Array = []
	for hint in frame.get("hints", []):
		if not hint is Dictionary:
			continue
		var id := String(hint.get("id", ""))
		if id.is_empty() or dismissed.has(id):
			continue
		result.append(hint)
		if result.size() >= 3:
			break
	return result


func pop_new_bubble_hint() -> Dictionary:
	if not enabled or muted:
		return {}
	for hint in active_hints():
		var id := String(hint.get("id", ""))
		if not _announced.has(id):
			_announced[id] = true
			return hint
	return {}


func dismiss(id: String) -> void:
	if id.is_empty():
		return
	dismissed[id] = true
	_announced[id] = true
	published.emit(frame)


func set_enabled(value: bool) -> void:
	if enabled == value:
		return
	enabled = value
	published.emit(frame)


func set_muted(value: bool) -> void:
	if muted == value:
		return
	muted = value
	published.emit(frame)


func technology_note(id: int) -> String:
	if not enabled:
		return ""
	var picks: Dictionary = frame.get("tech_picks", {})
	if picks.is_empty():
		return ""
	var war_tech := int(picks.get("war_tech", -1))
	var war_status := String(picks.get("war_status", ""))
	if id == war_tech and war_status in ["available", "queued", "activating"]:
		return "顾问推荐 · 掌握后开启军事"
	var recommended: PackedInt32Array = picks.get("recommended", PackedInt32Array())
	if recommended.has(id):
		return "顾问推荐 · 可优先研究"
	return ""


func industry_note(cell: int, id: int) -> String:
	if not enabled:
		return ""
	var picks: Dictionary = frame.get("industry_picks", {})
	if picks.is_empty() or int(picks.get("cell", -1)) != cell:
		return ""
	var tags := PackedStringArray()
	if int(picks.get("employment_type", -1)) == id:
		tags.append("增岗多")
	if int(picks.get("finance_type", -1)) == id:
		tags.append("花钱少")
	if tags.is_empty():
		return ""
	return "顾问推荐 · " + "、".join(tags)
