extends MilitaryFramePanel

## Render one country publication. Selector metadata always stores the stable
## 64-bit identity, not the row number, the displayed name or a map edge.
const ORDERS := ["固守战线", "有限推进", "全面推进", "有序撤回"]
const FACTORS := {"supply": "军需保障", "ration": "口粮", "organization": "组织度", "morale": "士气"}
const ACTIVITY := ["待命", "前往战线", "固守中", "推进中", "暂停推进", "接触中断",
	"无可用路线", "撤回中", "等待规划路线", "交战中", "等待补员", "没有可用的本国驻地，无法撤回"]
var submit: Callable
const SUPPLY_CLASSES := ["口粮", "饲料", "弹药", "燃料", "维护品", "装备"]
const SHORTAGES := {
	"disconnected": "陆路不通", "carriers": "缺载运物资", "lift": "运力不足", "transit": "运往仓库途中",
	"ordered": "补仓待结算", "competition": "其他战线优先", "storage": "仓容不足", "funds": "采购资金不足",
	"market": "货源不足", "overload": "部署超过单日口粮运力",
}
const PRIORITIES := ["低", "普通", "高", "极高"]
var _objective := OptionButton.new()
var _landmarks := {}
var _supply := OptionButton.new()
var _front := OptionButton.new()
var _batch := preload("res://scripts/ui/components/military/military_batch_selector.gd").new()
var _corps := OptionButton.new()
var _report := preload("res://scripts/ui/components/military/military_front_report.gd").new()
var _summary := Label.new()
var _status := Label.new()
var _feedback := Label.new()
var _assign := Button.new()
var _recall := Button.new()
var _orders := OptionButton.new()
var _lines := {}
var _groups := {}
var _nation := 0


func _ready() -> void:
	content_margin = Vector4(14, 12, 14, 12)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	add_child(body)
	var top := HFlowContainer.new()
	body.add_child(top)
	var title := Label.new()
	title.theme_type_variation = &"PKDossierKicker"
	top.add_child(MilitaryPaperStyle.sticker("military.plan.target", 36))
	MilitaryPaperStyle.title(title)
	title.text = "战线指挥"
	top.add_child(title)
	top.add_child(_front)
	for priority in PRIORITIES:
		_supply.add_item("后勤：" + priority)
	_supply.tooltip_text = "保障基础需求后，优先调配剩余物资。不能突破库存和运输上限。"
	_supply.item_selected.connect(_set_priority)
	top.add_child(_supply)
	_objective.custom_minimum_size.x = 214
	_objective.fit_to_longest_item = false
	_objective.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_objective.tooltip_text = "全面推进优先向目标集结；有限推进只在当前接触处偏向目标。固守、撤回不会主动推进。"
	_objective.item_selected.connect(_set_objective)
	top.add_child(_objective)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_summary)
	for order in ORDERS: _orders.add_item("指令 · " + order)
	_orders.item_selected.connect(_order)
	_orders.allow_reselect = true
	top.add_child(_orders)
	var deployment := HFlowContainer.new()
	body.add_child(deployment)
	deployment.add_child(_corps)
	for choice in [_corps, _front]:
		choice.custom_minimum_size.x = 224
		choice.fit_to_longest_item = false
		choice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		choice.item_selected.connect(func(_index): _show_selection())
	_assign.theme_type_variation = &"PKSealPrimaryButton"
	_assign.text = "派往此线"
	_assign.pressed.connect(_deploy)
	_recall.text = "撤回军团"
	_recall.pressed.connect(_return_home)
	deployment.add_child(_assign)
	deployment.add_child(_recall)
	body.add_child(_status)
	body.add_child(_batch)
	body.add_child(_feedback)
	body.add_child(_report)
	for label in [_summary, _status, _feedback]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.theme_type_variation = &"PKDossierCaption"
	_feedback.visible = false


func _id(choice: OptionButton) -> int:
	return int(choice.get_item_metadata(choice.selected)) if choice.selected >= 0 else 0


func _options(choice: OptionButton, entries: Dictionary) -> void:
	var previous := _id(choice)
	choice.clear()
	for id in entries:
		choice.add_item(entries[id])
		choice.set_item_metadata(choice.item_count - 1, id)
		if id == previous:
			choice.select(choice.item_count - 1)
	choice.disabled = entries.is_empty()


func refresh(vm, war: int) -> void:
	var snap: Dictionary = vm.snapshot()
	_report.set_war(vm, war)
	if _nation != int(snap.get("country", 0)):
		_nation = int(snap.get("country", 0))
		_front.clear()
		_corps.clear()
		_feedback.visible = false
	_lines.clear()
	_landmarks.clear()
	_groups.clear()
	var names := {}
	var places := {}
	for row in vm.front_rows(war):
		places[row.front_id] = row.zone
	for line in snap.get("fronts", []):
		if line.war_id != war:
			continue
		_lines[line.front_id] = line
		var choices := {-1: "目标：自动选择"}
		for cell in line.get("objective_candidates", []):
			choices[cell] = "目标：%s · #%d" % [vm.cell_name(cell), cell]
		_landmarks[line.front_id] = choices
		names[line.front_id] = "#%d · %s" % [line.front_id, places.get(line.front_id, "接触中断")]
	_options(_front, names)
	visible = not _lines.is_empty()
	names.clear()
	for group in snap.get("corps", []):
		if group.closing:
			continue
		_groups[group.id] = group
		names[group.id] = "#%d · %s" % [group.id, group.name if group.name else "未命名军团"]
	_options(_corps, names)
	_show_selection()


func focus_corps(id: int) -> void:
	for index in _corps.item_count:
		if _corps.get_item_metadata(index) == id:
			_corps.select(index)
			_show_selection()
			return


func focus(id: int) -> void:
	for index in _front.item_count:
		if _front.get_item_metadata(index) == id:
			_front.select(index)
			_show_selection()
			return


func _show_selection() -> void:
	var line: Dictionary = _lines.get(_id(_front), {})
	_batch.bind_rows(_nation, line, _groups, false, submit)
	if line.is_empty():
		return
	_supply.select(line.get("supply_priority", 1))
	_supply.disabled = not line.active
	_options(_objective, _landmarks[line.front_id])
	_objective.select(_landmarks[line.front_id].keys().find(line.get("objective", -1)))
	_objective.disabled = not line.active or _objective.item_count <= 1
	var roster := PackedStringArray()
	var delays := PackedStringArray()
	for group in _groups.values():
		if group.front_id == line.front_id:
			var title: String = group.name if group.name else "军团 #%d" % group.id
			roster.append("%s（%d 人）" % [title, group.actual_heads])
			var factors := PackedStringArray()
			for item in group.get("order_blockers", []):
				factors.append("%s %d%%，需达 %d%%" % [FACTORS.get(item.reason, item.reason),
					floori(float(item.actual_q16) * 100.0 / 65536.0), ceili(float(item.required_q16) * 100.0 / 65536.0)])
			if not factors.is_empty():
				delays.append("%s 暂缓推进：%s。达标后自动继续。" % [title, "；".join(factors)])
	var coverage := "、".join(roster)
	if roster.is_empty(): coverage = "无人覆盖" if line.get("uncovered", false) else "未派遣"
	_summary.text = "%s　·　%s" % ["%d 处接触" % line.edges if line.active else "接触中断，暂停执行", coverage]
	if not delays.is_empty():
		_summary.text += "\n" + "\n".join(delays)
	_summary.text += supply_text(line)
	_summary.tooltip_text = "按今日各类需求单位计，净申请已扣除持有和已承诺的物资。实发不代表已抵达，就地订单以经济结算为准。其他战线优先仅统计与同优先级分配相比减少的份额。"
	match line.get("objective_notice", 0):
		1: _summary.text += "\n目标已控制，军团按原战略继续执行。"
		2: _summary.text += "\n原目标已不在本线，已恢复自动选择。"
	if line.get("merged_from", 0):
		_summary.text += "\n战线 #%d 已并入，沿用本线指令、目标和优先级。" % line.merged_from
	_orders.select(line.order)
	_orders.disabled = not line.active
	for index in ORDERS.size():
		_orders.set_item_disabled(index, not line.active or (index == line.order and not line.get("merged_from", 0)))
	var selected: Dictionary = _groups.get(_id(_corps), {})
	_report.show_line(line, selected)
	_assign.disabled = not line.active or selected.is_empty() or selected.front_id == line.front_id
	_recall.disabled = selected.is_empty() or not selected.front_id
	_assign.visible = not _assign.disabled
	_recall.visible = not _recall.disabled
	_corps.visible = not selected.is_empty()
	_objective.visible = _objective.item_count > 1 or line.get("objective", -1) >= 0
	if selected.is_empty():
		_status.text = "请先创建军团"
	else:
		var destination := "战线 #%d" % selected.front_id if selected.front_id else "未派遣"
		_status.text = "%s　·　实到 %d / %d 人" % [ACTIVITY[selected.activity], selected.actual_heads, selected.target_heads]
		if selected.front_id != line.front_id: _status.text = destination + "　·　" + _status.text
		if selected.incoming_heads: _status.text += "　在途 %d 人" % selected.incoming_heads


func _send(op: StringName, payload: Dictionary) -> void:
	var result: Dictionary = submit.call(op, payload)
	_feedback.text = result.get("message", "命令未受理。")
	_feedback.visible = true


func _deploy() -> void:
	_send(&"military.corps.assign_front", {"front_id": _id(_front), "corps_id": _id(_corps)})


func _return_home() -> void:
	_send(&"military.corps.recall", {"corps_id": _id(_corps)})


func _set_objective(index: int) -> void:
	var front_id := _id(_front)
	var cell := int(_objective.get_item_metadata(index))
	_objective.select(_landmarks[front_id].keys().find(_lines[front_id].get("objective", -1)))
	_send(&"military.front.set_objective", {"front_id": front_id, "objective": cell})


func _set_priority(index: int) -> void:
	var front_id := _id(_front)
	_supply.select(_lines.get(front_id, {}).get("supply_priority", 1))
	_send(&"military.front.set_supply_priority", {"front_id": front_id, "priority": index})


func _order(index: int) -> void:
	var line: Dictionary = _lines.get(_id(_front), {})
	if line.is_empty(): return
	_orders.select(line.order)
	if index < 0 or index >= ORDERS.size() or _orders.is_item_disabled(index): return
	_send(&"military.front.set_order", {"front_id": _id(_front), "order": index})


static func supply_text(line: Dictionary) -> String:
	var text := ""
	for flow in line.get("supply_flow", []):
		text += "\n%s　净申请 %d" % [SUPPLY_CLASSES[flow.class_id], flow.requested]
		if flow.dispatched: text += "　仓库实发 %d" % flow.dispatched
		if flow.local_orders: text += "　就地订单 %d" % flow.local_orders
		if flow.remaining: text += "　尚缺 %d" % flow.remaining
		if flow.get("daily_need", 0) > 0:
			text += "\n　今日实际满足 %d/%d（%d%%）" % [flow.fulfilled, flow.daily_need, flow.fulfilled * 100 / flow.daily_need]
		var details := PackedStringArray()
		var reasons: Dictionary = flow.get("reasons", {})
		for code in SHORTAGES:
			if reasons.get(code, 0) > 0:
				details.append("%s %d" % [SHORTAGES[code], reasons[code]])
		if not details.is_empty():
			text += "\n　缺口去向：" + "，".join(details)
	return text
