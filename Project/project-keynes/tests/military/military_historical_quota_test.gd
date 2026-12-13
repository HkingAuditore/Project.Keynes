extends SceneTree

const CorpsPage := preload("res://scripts/ui/components/military/military_corps_page.gd")
var failures := 0
var frame := {"country": 42, "corps": [{"id": 8, "name": "西部军团", "target_heads": 18,
	"actual_heads": 5, "army_handles": [], "int_pairs": PackedInt32Array([0, 10, 2, 8])}]}
var sent: Dictionary
var locked := true


func _initialize() -> void:
	_run.call_deferred()


func snapshot() -> Dictionary:
	return frame


func catalog() -> Dictionary:
	return {"units": [{}, {}, {}]}


func unit_name(index: int) -> String:
	return ["基础", "预备", "历史兵种"][index]


func unit_unlocked(index: int) -> bool:
	return not locked or index == 0


func _submit(op: StringName, payload: Dictionary) -> Dictionary:
	sent = payload.duplicate(true)
	sent.op = op
	return {"ok": true}


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("[FAIL] ", label)


func _run() -> void:
	var page := CorpsPage.new()
	page.submit = _submit
	root.add_child(page)
	page.refresh(self)
	page._select(8)
	page._fields[0].value = 12
	page._commit()
	check(sent.int_pairs == PackedInt32Array([0, 12, 2, 8]), "unrelated edit preserves historical line")
	check(page._details.text.contains("不可补充"), "unavailable reinforcement is explicit")
	if page._fields.has(2):
		page._fields[2].value = 9
		check(page._fields[2].value == 8, "locked quota cannot grow")
		page._fields[2].value = 4
		page._commit()
		check(sent.int_pairs == PackedInt32Array([0, 12, 2, 4]), "historical entry may shrink")
	else:
		check(false, "historical entry remains editable downward")
	page._write(&"military.corps.template", 0)
	check(sent.int_pairs == PackedInt32Array([0, 12]), "template does not create a locked quota")
	page._copy()
	page._commit()
	check(sent.int_pairs == PackedInt32Array([0, 12]), "new corps may only copy unlocked lines")
	page._select(8)
	locked = false
	page.refresh(self)
	check(page._fields.has(2) and page._fields[2].value == 8 and page._fields[2].max_value > 8,
		"restoring eligibility removes the cap without erasing the quota")
	check(not page._details.text.contains("不可补充"), "eligibility updates even without a roster change")
	var row: Dictionary = frame.corps[0]
	row.merge({"fill_status": "marching", "fill_days": 6, "activity": 1, "front_id": 2,
		"organization_q16": 32768, "morale_q16": 65536, "supply_q16": 49152, "ration_q16": 0,
		"pay_ratio_q16": 65535, "arrived_30": 4, "losses_30": 1, "paid_payroll_30": 34000,
		"quota_daily_cost": 12000, "army_handles": [1001],
		"history": [{"day": 35, "arrived": 4, "lost": 1, "payroll": 34000}]}, true)
	frame.armies = [{"handle": 1001, "headcount": 5, "organization_q16": 32768, "supply_ratio_q16": 49152}]
	page._fields[0].value = 14
	page.refresh(self)
	check("战线 #2" in page._readiness.text and "预计 6 日后满编" in page._readiness.text
		and "组织度 50%" in page._readiness.text and "军饷满足 99%" in page._readiness.text,
		"assignment, readiness and conditional rendezvous are visible")
	check("实付军饷" in page._accounts.text and "满编日成本估计" in page._accounts.text,
		"actual payroll and estimates have distinct labels")
	page._show_members.button_pressed = true
	page._show_history.button_pressed = true
	page._refresh_drawers()
	check(page._history.visible and "第 35 日" in page._history.text and page._members.visible
		and "5 人" in page._members.text, "history and read-only members expand independently")
	page._remove()
	row.fill_status = "settling"
	row.fill_days = -1
	page.refresh(self)
	check("交接待确认" in page._readiness.text and not "日后满编" in page._readiness.text
		and page._fields[0].value == 14, "a new frame invalidates the date without losing edits")
	check(page._confirm and page._delete.text == "再次点击确认", "a daily update preserves confirmation")
	row.army_handles = []
	page.refresh(self)
	check(not page._members.visible and page._show_members.disabled, "empty roster closes member drawer")
	page._list.item_selected.emit(0)
	check(not page._confirm and page._selected == 0, "switching rows cancels confirmation")
	check(not page._history.visible and not page._members.visible and not page._accounts.visible,
		"a new draft does not inherit another corps history")
	page.free()
	print("historical quota UI: %d failures" % failures)
	quit(1 if failures else 0)
