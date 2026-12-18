extends SceneTree

const PauseMenuScene := preload("res://scenes/ui/pause_menu.tscn")

var _checks := 0
var _failures := 0


class MockGameSave:
	extends Node
	var slots: Array = []
	var save_result: Dictionary = {"ok": true}
	var saved_slot_id: String = ""

	func list_slots() -> Array:
		return slots.duplicate(true)

	func list_slots_verified() -> Array:
		return slots.duplicate(true)

	func request_manual_save(slot_id: String) -> Dictionary:
		saved_slot_id = slot_id
		if not save_result.ok:
			return save_result
		for i in range(slots.size()):
			if String(slots[i].get("slot_id", "")) == slot_id:
				slots[i] = {
					"slot_id": slot_id,
					"exists": true,
					"loadable": true,
					"integrity_checked": true,
					"country_name": "新国家",
					"day": 100,
					"saved_at": "2026-12-01T14:00:00",
					"reason": "",
				}
		return save_result


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_format_slot_label()

	var mock_save := MockGameSave.new()
	mock_save.name = "GameSave"
	mock_save.slots = [
		{
			"slot_id": "manual_1",
			"exists": true,
			"loadable": true,
			"integrity_checked": true,
			"country_name": "法兰西",
			"day": 365,
			"saved_at": "2026-12-01T10:00:00",
			"reason": "",
		},
		{
			"slot_id": "manual_2",
			"exists": false,
			"loadable": false,
			"country_name": "",
			"day": 0,
			"saved_at": "",
			"reason": "没有存档",
		},
		{
			"slot_id": "manual_3",
			"exists": true,
			"loadable": false,
			"country_name": "",
			"day": 0,
			"saved_at": "",
			"reason": "存档已损坏",
		},
		{
			"slot_id": "autosave",
			"exists": true,
			"loadable": true,
			"integrity_checked": false,
			"country_name": "大明",
			"day": 0,
			"saved_at": "2026-12-01T12:00:00",
			"reason": "",
		},
	]
	var real_save := root.get_node_or_null("GameSave")
	if real_save != null:
		real_save.name = "GameSaveReal"
	root.add_child(mock_save)

	var menu := PauseMenuScene.instantiate() as PauseMenu
	root.add_child(menu)
	menu.visible = true

	menu._show_save()
	_expect("save page shows country and date for occupied manual_1",
		_find_button(menu, "手动存档 1 · 法兰西 · %s" % WorldClock.date_text_for_day(365)) != null)
	_expect("save page shows empty label for manual_2",
		_find_button(menu, "手动存档 2 · 空槽位") != null)
	_expect("save page shows unavailable label for unreadable manual_3",
		_find_button(menu, "手动存档 3 · 存档不可用") != null)

	await menu._save_slot("manual_2")
	_expect("save slot refreshes label after saving",
		_find_button(menu, "手动存档 2 · 新国家 · %s" % WorldClock.date_text_for_day(100)) != null)

	mock_save.save_result = {"ok": false, "code": "save_backup_failed", "message": "无法备份旧存档。"}
	_find_button(menu, "手动存档 1 · 法兰西 · %s" % WorldClock.date_text_for_day(365)).pressed.emit()
	_expect("occupied slot waits for confirmation", mock_save.saved_slot_id == "manual_2")
	_find_button(menu, "确认覆盖").pressed.emit()
	_expect("overwrite reports the reason for the selected slot",
		mock_save.saved_slot_id == "manual_1" and menu._status.visible
		and menu._status.text.contains("无法备份旧存档。"))
	menu.show_save_failure("exit", mock_save.save_result)
	_expect("autosave reports the failure reason", menu._status.text.contains("无法备份旧存档。"))

	menu._show_load()
	await process_frame
	var auto_btn := _find_button(menu, "自动存档 · 大明 · %s" % WorldClock.date_text_for_day(0))
	_expect("load page shows country and date for autosave", auto_btn != null)
	_expect("load page enables loadable autosave after verification", auto_btn != null and not auto_btn.disabled)
	var corrupt_btn := _find_button(menu, "手动存档 3 · 存档不可用")
	_expect("load page keeps unreadable slot disabled", corrupt_btn != null and corrupt_btn.disabled)

	menu.free()
	mock_save.free()
	if real_save != null:
		real_save.name = "GameSave"
	print("pause menu save/load: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _test_format_slot_label() -> void:
	for difficulty in WorldDifficulty.COUNT:
		var slot := {"slot_id": "manual_3", "exists": true, "loadable": true,
			"country_name": "河谷", "day": 16, "difficulty": difficulty, "integrity_checked": true}
		var expected := "手动存档 3 · %s · 河谷 · %s" % [WorldDifficulty.label_of(difficulty), WorldClock.date_text_for_day(16)]
		_expect("pause menu shows the saved difficulty %d" % difficulty, PauseMenu.format_slot_label(slot) == expected)
		_expect("load tooltip includes the market rule", WorldDifficulty.hint_of(difficulty) in PauseMenu._load_slot_tooltip(slot))
	_expect("legacy autosave is marked incompatible", PauseMenu.format_slot_label({
		"slot_id": "autosave", "exists": true, "incompatible": true}) == "自动存档 · 存档不兼容")
	_expect("empty manual slot format",
		PauseMenu.format_slot_label({"slot_id": "manual_1", "exists": false}) == "手动存档 1 · 空槽位")
	_expect("empty autosave slot format",
		PauseMenu.format_slot_label({"slot_id": "autosave", "exists": false}) == "自动存档 · 空槽位")
	_expect("occupied slot with empty country falls back to 未知国家",
		PauseMenu.format_slot_label({
			"slot_id": "manual_1",
			"exists": true,
			"loadable": true,
			"country_name": "",
			"day": 10,
			"saved_at": "2026-12-01T10:00:00",
		}) == "手动存档 1 · 未知国家 · %s" % WorldClock.date_text_for_day(10))


func _find_button(node: Node, text_value: String) -> Button:
	if node is Button:
		var button := node as Button
		if button.text == text_value:
			return button
		var label := button.get_node_or_null("Row/Label") as Label
		if label != null and label.text == text_value:
			return button
	for child in node.get_children():
		var found := _find_button(child, text_value)
		if found != null:
			return found
	return null


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("[FAIL] %s" % label)
