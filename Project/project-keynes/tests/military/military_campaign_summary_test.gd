extends SceneTree

const Summary := preload("res://scripts/ui/components/military/military_campaign_summary.gd")
var failures := 0
var ready_frame := true
var frame := {"country": 42, "war_summaries": []}


func _initialize() -> void:
	_run.call_deferred()


func snapshot() -> Dictionary:
	return frame


func available() -> bool:
	return ready_frame


func country_name(_slot: int) -> String:
	return "东邻"


func cell_name(cell: int) -> String:
	return "格 %d" % cell


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("[FAIL] ", label)


func _run() -> void:
	var panel := Summary.new()
	root.add_child(panel)
	panel.refresh(self)
	check(not panel.visible, "empty history")
	var row := {"war_id": 4, "days": 33, "enemy_slot": 3, "end_day": 58, "losses": 7, "joined": 19,
		"spending": 8000, "consumed": 2500, "gained": 0, "lost": 0, "cash_in": 0, "cash_out": 0,
		"due_in": 100000, "due_out": 0, "goods_in": 0, "goods_out": 0, "aim": 1, "aim_value": 137,
		"pending": 2, "unconfirmed": false, "achieved": false}
	frame.war_summaries = [row]
	panel.refresh(self)
	check(panel.visible and not panel._older.visible and not panel._aim.visible and panel._aim.text.is_empty(), "pending hides internal settlement state")
	check(panel._terms.visible and panel._terms.text == "赔款实收 0 / 约定 10", "only outstanding promise")
	check(not panel._newer.visible, "single report needs no navigation")
	check("损失 7 人" in panel._people.text and "补员到队 19 人" in panel._people.text and "2.5" in panel._people.text, "costs")
	row.merge({"gained": 1, "achieved": true, "pending": 0, "cash_in": 37000}, true)
	frame.war_summaries.append(row.merged({"war_id": 1, "aim": 3, "achieved": false, "enemy_slot": -1}, true))
	panel.refresh(self)
	check("已达成" in panel._aim.text and "取得 1 格" in panel._terms.text, "confirmed")
	check(panel._terms.text == "领土取得 1 格　赔款实收 3.7 / 约定 10", "omit unchanged reverse directions")
	check("格 137" in panel._goal.text and panel._receipt.text.is_empty(), "land objective identifies the requested cell")
	row.achieved = false
	panel.refresh(self)
	check(panel._aim.text == "未达成", "unpaid money cannot explain a failed land objective")
	row.achieved = true
	panel.refresh(self)
	check(not panel._newer.visible and panel._older.visible, "newest boundary")
	row.merge({"installments_left": 3, "installment_due_day": 118, "installment_amount": 20000,
		"installment_arrears": 10000, "installment_paying": false, "installment_pending": 0}, true)
	panel.refresh(self)
	check("待收 3 期" in panel._terms.text and WorldClock.date_text_for_day(118) in panel._terms.text and "已逾期" in panel._terms.text,
		"show next payment separately from arrears")
	row.merge({"installment_paying": true, "installment_pending": 15000}, true)
	panel.refresh(self)
	check("待付 3 期" in panel._terms.text and "待确认" not in panel._terms.text and WorldClock.date_text_for_day(118) not in panel._terms.text,
		"pending amount is neither posted nor overdue")
	check("已逾期 1" in panel._terms.text, "pending and arrears coexist")
	panel._older.pressed.emit()
	check(panel._newer.visible and not panel._older.visible, "oldest boundary")
	check("本期待确认" not in panel._terms.text, "no previous schedule on other war")
	check("原交战国" in panel._title.text and "尚未足额到账" in panel._aim.text, "partial receipts")
	frame.war_summaries = [row.merged({"war_id": 6}, true)] + frame.war_summaries
	panel.refresh(self)
	check(panel._index == 2, "keep selected conflict")
	var quiet := row.merged({"war_id": 9, "losses": 0, "joined": 0, "spending": 0, "consumed": 0, "gained": 0,
		"cash_in": 0, "due_in": 0, "aim": 0, "installments_left": 0, "achieved": false, "unconfirmed": true}, true)
	frame.country = 44
	frame.war_summaries = [quiet, row, frame.war_summaries[2]]
	panel.refresh(self)
	check(panel._index == 0, "switch observer")
	check(panel.visible and not panel._aim.visible and panel._aim.text.is_empty(), "hide internal unconfirmed state")
	check(not panel._people.visible and panel._people.text.is_empty(), "no zero costs or stale personnel")
	check(not panel._terms.visible and panel._terms.text.is_empty(), "no stale terms or schedule after observer change")
	panel._older.pressed.emit()
	check(panel._people.visible and panel._terms.visible and "待付 3 期" in panel._terms.text, "restore populated report")
	check(panel._older.visible and panel._newer.visible, "middle report")
	panel._newer.pressed.emit()
	check(panel._terms.text.is_empty() and panel._people.text.is_empty(), "page back clears both lines")
	quiet.merge({"lost": 2, "cash_out": 10000, "goods_in": 500, "joined": 1, "pending": 1}, true)
	panel.refresh(self)
	check(panel._people.text == "补员到队 1 人" and panel._terms.text == "领土失去 2 格　赔款实付 1　实物赔偿收 0.5",
		"one-sided entries only")
	check(not panel._aim.visible and panel._aim.text.is_empty(), "pending hides internal settlement state")
	quiet.merge({"lost": 0, "cash_out": 0, "goods_in": 0, "goods_out": 1, "joined": 0, "spending": 1, "due_out": 20000}, true)
	panel.refresh(self)
	check(panel._people.text == "分摊实付 0.0001" and panel._terms.text == "赔款实付 0 / 约定 2　实物赔偿付 0.001",
		"retain smallest amounts and unpaid promise")
	quiet.merge({"cash_out": 20000, "goods_out": 0, "pending": 0, "unconfirmed": false}, true)
	panel.refresh(self)
	check(panel._terms.text == "赔款实付 2" and panel._aim.text == "未达成" and "保全本土" in panel._goal.text,
		"settled amount appears once and cleared warnings stay gone")
	ready_frame = false
	panel.refresh(self)
	panel._older.pressed.emit()
	check(not panel.visible and panel._title.text.is_empty() and panel._aim.text.is_empty(), "reject unavailable snapshot and stale paging")
	ready_frame = true
	frame.country = 0
	panel.refresh(self)
	check(not panel.visible and panel._rows.is_empty(), "reject history without observer")
	frame.country = 44
	panel.refresh(self)
	panel._older.pressed.emit()
	frame.war_summaries = []
	panel.refresh(self)
	check(not panel.visible, "retire stale history")
	check(panel._index == 0 and not panel._older.visible and not panel._newer.visible, "clear history navigation")
	check(panel._terms.text.is_empty() and panel._people.text.is_empty() and panel._aim.text.is_empty()
		and panel._title.text.is_empty(), "clear all history text")
	panel.queue_free()
	print("campaign summary: %d failures" % failures)
	quit(int(failures != 0))
