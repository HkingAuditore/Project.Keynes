extends SceneTree

const Summary := preload("res://scripts/ui/components/military/military_campaign_summary.gd")
var failures := 0
var frame := {"country": 42, "war_summaries": []}


func _initialize() -> void:
	_run.call_deferred()


func snapshot() -> Dictionary:
	return frame


func available() -> bool:
	return true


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
	check(panel.visible and not panel._older.visible and "结算中" in panel._aim.text and "取得 0 格" in panel._terms.text, "pending")
	check("损失 7 人" in panel._people.text and "补员到队 19 人" in panel._people.text and "2.5" in panel._people.text, "costs")
	row.merge({"gained": 1, "achieved": true, "pending": 0, "cash_in": 37000}, true)
	frame.war_summaries.append(row.merged({"war_id": 1, "aim": 3, "achieved": false, "enemy_slot": -1}, true))
	panel.refresh(self)
	check("已达成" in panel._aim.text and "137" in panel._aim.text and "取得 1 格" in panel._terms.text, "confirmed")
	row.merge({"installments_left": 3, "installment_due_day": 118, "installment_amount": 20000,
		"installment_arrears": 10000, "installment_paying": false, "installment_pending": 0}, true)
	panel.refresh(self)
	check("待收 3 期" in panel._terms.text and "第 118 日" in panel._terms.text and "已逾期" in panel._terms.text,
		"show next payment separately from arrears")
	row.merge({"installment_paying": true, "installment_pending": 15000}, true)
	panel.refresh(self)
	check("待付 3 期" in panel._terms.text and "本期待确认" in panel._terms.text and "第 118 日" not in panel._terms.text,
		"pending amount is neither posted nor overdue")
	panel._older.pressed.emit()
	check("本期待确认" not in panel._terms.text, "no previous schedule on other war")
	check("原交战国" in panel._title.text and "尚未足额到账" in panel._aim.text, "partial receipts")
	frame.war_summaries = [row.merged({"war_id": 6}, true)] + frame.war_summaries
	panel.refresh(self)
	check(panel._index == 2, "keep selected conflict")
	frame.country = 44
	panel.refresh(self)
	check(panel._index == 0, "switch observer")
	frame.war_summaries = []
	panel.refresh(self)
	check(not panel.visible, "retire stale history")
	panel.queue_free()
	print("campaign summary: %d failures" % failures)
	quit(int(failures != 0))
