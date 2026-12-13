extends SceneTree

const Digest := preload("res://scripts/ui/components/military/military_corps_digest.gd")
const BIG := 0x100000005
var _failures := 0
var _opened: Array[int] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		push_error(message)


func _run() -> void:
	var sheet := Digest.new()
	root.add_child(sheet)
	sheet.corps_requested.connect(func(id: int): _opened.append(id))
	var normal := [{"id": 1, "activity": 2, "fill_status": "full"},
		{"id": 2, "actual_heads": 20, "target_heads": 40, "incoming_heads": 20, "fill_status": "marching"},
		{"id": 3, "activity": 8, "fill_status": "settling"}, {"id": 4, "fill_status": "empty"},
		{"id": 5, "closing": true, "activity": 11}, {"id": 6, "country": 8, "activity": 6},
		{"id": 0, "activity": 5}]
	sheet.refresh({"country": 7, "corps": normal, "corps_templates": [{"id": 99, "activity": 6}]})
	_check(not sheet.visible, "no empty sheet, inaccessible groups, or inferred deficit from soldiers in transit")
	var shortage := {"id": 9, "name": "北军", "fill_status": "short", "unassigned_heads": 12}
	var paused := {"id": 7, "name": "西军", "activity": 4, "order_blockers": [
		{"reason": "ration", "actual_q16": 32768, "required_q16": 49152}]}
	var road := {"id": BIG, "name": "青川河谷联合远征军".repeat(12), "activity": 6,
		"fill_status": "short", "unassigned_heads": 18}
	var frame := {"country": 7, "corps": [shortage, paused, road, {"id": 8, "activity": 5}]}
	var unchanged := frame.duplicate(true)
	sheet.refresh(frame)
	await process_frame
	var rows := sheet.find_children("*", "Button", true, false)
	_check(sheet.visible and rows.size() == 3, "at most three whole-row links")
	if rows.size() != 3:
		quit(1)
		return
	var first := rows[0] as Button
	var second := rows[1] as Button
	var third := rows[2] as Button
	_check(first.flat and first.clip_text and first.text.contains("无可用路线") and
		first.tooltip_text.contains(road.name), "long name retains a readable reason and full tooltip")
	_check(sheet.get_combined_minimum_size().x <= 320, "a long corps name cannot widen the overview")
	_check(second.text.contains("接触中断") and second.text.contains("#8"), "unnamed corps uses stable number")
	_check(third.text.contains("口粮") and third.tooltip_text.contains("50%") and
		third.tooltip_text.contains("75%"), "use published order blocker and threshold")
	_check(frame == unchanged, "ranking cannot reorder the publication")
	first.pressed.emit()
	third.pressed.emit()
	_check(_opened == [BIG, 7], "route by full 64-bit identity, not list offset")
	sheet.refresh({"country": 7, "corps": [shortage, shortage]})
	rows = sheet.find_children("*", "Button", true, false)
	_check(rows.size() == 1 and (rows[0] as Button).text.contains("待补 12 人"), "one issue per corps")
	first.pressed.emit()
	_check(_opened == [BIG, 7], "a detached row cannot navigate to a replacement")
	if rows.size() != 1:
		quit(1)
		return
	var kept := rows[0] as Button
	shortage.unassigned_heads = 0
	sheet.refresh({"country": 7, "corps": [shortage]})
	rows = sheet.find_children("*", "Button", true, false)
	_check(rows.size() == 1 and not (rows[0] as Button).text.contains("0 人") and
		(rows[0] as Button).text.contains("合格兵员"), "unit mix can be short with zero aggregate gap")
	_check(rows.size() == 1 and rows[0] == kept, "unchanged identity updates its existing line")
	sheet.refresh({"country": 8, "corps": [{"id": 9, "activity": 11}]})
	kept.pressed.emit()
	_check(_opened == [BIG, 7], "a new observer cannot reuse the old country link")
	rows = sheet.find_children("*", "Button", true, false)
	_check(rows.size() == 1 and (rows[0] as Button).text.contains("驻地"), "withdrawal has no destination")
	sheet.refresh({"country": 8, "corps": [{"id": 9, "fill_status": "unplanned"}]})
	rows = sheet.find_children("*", "Button", true, false)
	_check(rows.size() == 1 and (rows[0] as Button).text.contains("会合路线"), "unconfirmed route is not zero days")
	sheet.refresh({})
	_check(not sheet.visible and sheet.find_children("*", "Button", true, false).is_empty(), "empty frame clears links")
	sheet.queue_free()
	print("military_corps_digest failures=", _failures)
	quit(1 if _failures else 0)
