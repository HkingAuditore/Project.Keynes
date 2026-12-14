extends SceneTree

const CorpsPage := preload("res://scripts/ui/components/military/military_corps_page.gd")
const FIRST := 0x100000001
var _failures := 0
var _opened: Array[int] = []
var _commands := 0
var _frame := {"country": 42, "corps": [{"id": 8, "name": "西部军团", "target_heads": 18,
	"actual_heads": 12, "army_handles": PackedInt64Array([FIRST]), "scouting_heads": 0,
	"int_pairs": PackedInt32Array([0, 18])}]}


func _initialize() -> void:
	_run.call_deferred()


func snapshot() -> Dictionary:
	return _frame


func catalog() -> Dictionary:
	return {"units": [{}]}


func unit_name(_index: int) -> String:
	return "基础"


func unit_unlocked(_index: int) -> bool:
	return true


func _submit(_op: StringName, _args: Dictionary) -> Dictionary:
	_commands += 1
	return {"ok": false}


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failures += 1
		push_error(label)


func _run() -> void:
	var page := CorpsPage.new()
	page.submit = _submit
	page.command_requested.connect(func(id: int): _opened.append(id))
	root.add_child(page)
	page.refresh(self)
	page._select(8)
	var row: Dictionary = _frame.corps.front()
	_check(page._field.is_visible_in_tree() and not page._field.disabled, "a single command opens the corps")
	page._field.pressed.emit()
	row.scouting_heads = 12
	page.refresh(self)
	_check("整团侦查中" in page._readiness.text and page._readiness._counts[0] == 12,
		"scouting keeps the entire roster on the same card")
	page._field.pressed.emit()
	row.scouting_heads = 0
	row.army_handles = PackedInt64Array()
	row.actual_heads = 0
	page.refresh(self)
	_check(page._field.disabled and not "侦查中" in page._readiness.text, "no stale mission after loss")
	row.army_handles = PackedInt64Array([0x200000001])
	row.actual_heads = 6
	page.refresh(self)
	_check(not page._field.disabled and page._readiness._counts[0] == 6, "replacements restore command")
	page._field.pressed.emit()
	_check(_opened == [8, 8, 8], "clicks always carry corps identity, including after slot reuse")
	_check(_commands == 0 and page._selected == 8, "inspection neither commands nor changes corps")
	page.queue_free()
	await process_frame
	print("military corps member dossier: %d failures" % _failures)
	quit(1 if _failures else 0)
