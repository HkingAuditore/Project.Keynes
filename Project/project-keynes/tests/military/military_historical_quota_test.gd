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
	page.free()
	print("historical quota UI: %d failures" % failures)
	quit(1 if failures else 0)
