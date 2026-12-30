extends RefCounted

## Only the published council projection travels to the HUD. Decisions stay native.
signal published(frame: Dictionary)
var frame: Dictionary = {}
var seen := 0
var _country: CountryFacade
var _handle := 0
var _pending_pins := {}

func technology_note(id: int) -> String:
	for goal in frame.get("goals", []):
		if goal.key != "science": continue
		if id == goal.subject and goal.reason in ["available", "queued", "activating"]: return "国事总览 · 掌握后开放军事"
		if goal.get("studies", {}).has(id): return "国事总览 · 正在跟进这项研究"
		if id == goal.subject or goal.get("options", PackedInt32Array()).has(id): return "国事总览 · 可比较的研究方向"
	return ""

func industry_note(cell: int, id: int) -> String:
	for goal in frame.get("goals", []):
		if goal.key != "work" or goal.cell != cell: continue
		for option in goal.get("sectors", []):
			if option.type != id: continue
			var points := PackedStringArray()
			if goal.get("employment_plan", {}).get("type", -1) == id: points.append("可增岗位较多")
			if goal.get("finance_plan", {}).get("type", -1) == id: points.append("现金支出较低")
			if points.is_empty(): points.append({"staff":"先核对劳力", "match":"先核对现有空岗", "jobs":"先核对销路"}.get(goal.reason, "核对扩建条件"))
			return "国事总览 · " + "、".join(points)
	return ""

func bind(country, handle: int) -> void:
	if _country == country and handle == _handle:
		return
	_country = country as CountryFacade
	_handle = handle
	seen = 0
	_pending_pins.clear()
	frame = {}
	if _country != null and _country._world_ext != null and _country._world_ext.has_method("get_council_snapshot"):
		accept(_country._world_ext.get_council_snapshot())
	if frame.is_empty():
		published.emit(frame)

func accept(view: Dictionary) -> void:
	if view.is_empty() or int(view.get("country", 0)) != _handle or _handle <= 0:
		return
	if int(view.day) < int(frame.get("day", -1)):
		return
	# A queued display batch may predate a successful keep request.
	if not _pending_pins.is_empty():
		for row in view.get("records", []):
			if not _pending_pins.has(row.id): continue
			if row.pinned: _pending_pins.erase(row.id)
			else: row.pinned = true
	frame = view
	published.emit(frame)

func keep(id: int) -> bool:
	if id <= 0 or _country == null or _country._world_ext == null:
		return false
	if not _country._world_ext.keep_council_record(id):
		return false
	# This flag describes the player's own acknowledgement. Don't pull a future frame.
	_pending_pins[id] = true
	for row in frame.get("records", []):
		if int(row.id) == id:
			row.pinned = true
	published.emit(frame)
	return true

static func capture(country) -> Dictionary:
	if country == null or country._world_ext == null or not country._world_ext.has_method("capture_council_state"):
		return {}
	return country._world_ext.capture_council_state()

static func restore(country, state: Dictionary) -> bool:
	return (country != null and country._world_ext != null
		and country._world_ext.has_method("restore_council_state")
		and country._world_ext.restore_council_state(state))
