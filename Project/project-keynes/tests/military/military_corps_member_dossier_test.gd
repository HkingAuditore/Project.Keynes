extends SceneTree

const CorpsPage := preload("res://scripts/ui/components/military/military_corps_page.gd")
const FIRST := 0x100000001
const SECOND := 0x200000001
var _failures := 0
var _opened: Array[int] = []
var _commands := 0
var _frame := {"country": 42, "corps": [{"id": 8, "name": "西部军团", "target_heads": 18,
	"actual_heads": 12, "army_handles": PackedInt64Array([SECOND, FIRST]),
	"int_pairs": PackedInt32Array([0, 18])}], "armies": [
	{"handle": FIRST, "headcount": 5, "organization_q16": 32768, "supply_ratio_q16": 49152},
	{"handle": SECOND, "headcount": 7, "organization_q16": 65536, "supply_ratio_q16": 32768},
]}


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
	page.army_requested.connect(func(handle: int): _opened.append(handle))
	root.add_child(page)
	page.refresh(self)
	page._select(8)
	page._show_members.button_pressed = true
	page._show_members.pressed.emit()
	var list := page._members
	_check(list.is_visible_in_tree() and list.text == "第 1 队　7 人　组织度 100%　保障 50%\n第 2 队　5 人　组织度 50%　保障 75%",
		"member summaries follow the corps order without duplicate captions")
	var first := list.get_child(1) as Button
	var second := list.get_child(0) as Button
	_check(first != null and second != null, "the summaries themselves open dossiers")
	if first != null and second != null:
		second.pressed.emit()
		first.pressed.emit()
		_check(_opened == [SECOND, FIRST], "preserve full handles even with identical low bits")
		_frame.armies[0].headcount = 6
		page.refresh(self)
		_check(list.get_child(1) == first and "6 人" in first.text, "refresh reuses the published row")
		_frame.corps[0].army_handles = PackedInt64Array([FIRST, 0, 99, FIRST])
		page.refresh(self)
		_check(list.get_child(0) == first and list.text == "第 1 队　6 人　组织度 50%　保障 75%",
			"removed, missing and duplicate members cannot create extra links")
		second.pressed.emit()
		first.pressed.emit()
		_check(_opened == [SECOND, FIRST, FIRST], "detached rows are inert and refresh never doubles a click")
		_frame.armies = []
		page.refresh(self)
		_check(list.text == "暂无到队记录。" and not first.is_inside_tree(), "missing records leave only the empty note")
		_frame.corps[0].army_handles = PackedInt64Array()
		page.refresh(self)
		_check(not list.visible and not page._show_members.visible, "empty roster closes the drawer")
	_check(_commands == 0 and page._selected == 8, "inspection neither commands nor changes corps")
	page.queue_free()
	await process_frame
	print("military corps member dossier: %d failures" % _failures)
	quit(1 if _failures else 0)
