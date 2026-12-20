extends MilitaryFramePanel

## Render one country publication. Selector metadata always stores the stable
## 64-bit identity, not the row number, the displayed name or a map edge.
signal selection_changed(front_id: int)

const ORDERS := ["固守战线", "有限推进", "全面推进", "有序撤回"]
const ORDER_SHORT := ["固守", "有限推进", "全面推进", "撤回"]
const ORDER_ICONS := [
	&"military.army.defense",
	&"military.war.front",
	&"military.army.attack",
	&"military.banner",
]
const ORDER_TIPS := [
	"固守现有接触线，不主动发起进攻。",
	"稳健推进，在接触处偏向战略目标施压。",
	"集结兵力全力推进，优先指向战略目标。",
	"停止进攻并有序撤离当前战线。",
]
const FACTORS := {"supply": "军需保障", "ration": "口粮", "organization": "组织度", "morale": "士气"}
const ACTIVITY := ["待命", "前往战线", "固守中", "推进中", "暂停推进", "接触中断",
	"无可用路线", "撤回中", "等待规划路线", "交战中", "等待补员", "没有可用的本国驻地，无法撤回"]
var submit: Callable
const SUPPLY_CLASSES := ["口粮", "饲料", "弹药", "燃料", "维护品", "装备"]
const SHORTAGES := {
	"disconnected": "陆路不通", "carriers": "缺载运工具", "lift": "运力不足", "transit": "仓库在途",
	"ordered": "补仓采买中", "competition": "他线优先", "storage": "仓容不足", "funds": "军费不足",
	"market": "货源不足", "overload": "超出单日运力",
}
const PRIORITIES := ["低", "普通", "高", "极高"]
var _objective := UIControlParts.option_button()
var _landmarks := {}
var _supply := UIControlParts.option_button()
var _front := UIControlParts.option_button()
var _heading := UIControlParts.label()
const Batch := preload("res://scripts/ui/components/military/military_batch_selector.gd")
var _batch := Batch.new()
var _corps := UIControlParts.option_button()
var _report := preload("res://scripts/ui/components/military/military_front_report.gd").new()
var _summary := UIControlParts.label()
var _chart: DossierBarList
var _chart_ids: Array[int] = []
const SupplyPipeline := preload("res://scripts/ui/components/military/military_supply_pipeline.gd")
var _daily := SupplyPipeline.new()
var _status := UIControlParts.label()
var _estimate := UIControlParts.label()
var _columns := UIControlParts.grid_container()
var _deployment := UIControlParts.h_flow_container()
var _corps_list := UIControlParts.v_box_container()
var _feedback := UIControlParts.label()
var _feedback_key := []
var _assign := UIControlParts.button()
var _recall := UIControlParts.button()
var _orders := UIControlParts.option_button()
var _order_bar := UIControlParts.h_flow_container()
var _order_buttons: Array[Button] = []
var _lines := {}
var _places := {}
var _duplicate_zones := {}
var _groups := {}
var _nation := 0
var _destination_menu: PopupMenu
const TouchUI := preload("res://scripts/ui/touch_ui.gd")


func _ready() -> void:
	content_margin = Vector4(16, 14, 16, 14)
	var body := UIControlParts.v_box_container()
	body.add_theme_constant_override("separation", 10)
	add_child(body)
	var top := UIControlParts.h_flow_container()
	top.add_theme_constant_override("h_separation", 8)
	body.add_child(top)
	_heading.theme_type_variation = &"PKDossierKicker"
	top.add_child(MilitaryPaperStyle.sticker("military.plan.target", 34))
	MilitaryPaperStyle.title(_heading, 22)
	top.add_child(_heading)
	top.add_child(_front)
	for priority in PRIORITIES:
		_supply.add_item("后勤：" + priority)
	_supply.tooltip_text = "多条战线并行时，优先向高优先级战线调配剩余物资。"
	_supply.item_selected.connect(_set_priority)
	top.add_child(_supply)
	_objective.custom_minimum_size.x = 240
	_objective.fit_to_longest_item = false
	_objective.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_objective.tooltip_text = "选择军团推进时优先施压的敌方战略目标；固守或撤回时暂不生效。"
	_objective.item_selected.connect(_set_objective)
	top.add_child(_objective)
	# Hidden dropdown kept synced for scripted callers; visible UI uses graphical order buttons.
	for order in ORDERS:
		_orders.add_item("指令 · " + order)
	_orders.item_selected.connect(_order)
	_orders.allow_reselect = true
	_orders.visible = false
	top.add_child(_orders)
	_order_bar.add_theme_constant_override("h_separation", 6)
	_order_bar.add_theme_constant_override("v_separation", 6)
	body.add_child(_order_bar)
	for i in ORDER_SHORT.size():
		var btn := UIControlParts.button()
		btn.text = ORDER_SHORT[i]
		btn.tooltip_text = ORDER_TIPS[i]
		btn.custom_minimum_size = Vector2(92, 34)
		var tex := IconCatalog.spec_for(ORDER_ICONS[i]).get("texture") as Texture2D
		if tex != null:
			btn.icon = tex
			btn.add_theme_constant_override("icon_max_width", 18)
		btn.pressed.connect(_order.bind(i))
		_order_bar.add_child(btn)
		_order_buttons.append(btn)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Reflow in place: keep the picker, its popup and keyboard focus on the same nodes.
	_columns.add_theme_constant_override("h_separation", 24)
	_columns.add_theme_constant_override("v_separation", 10)
	_columns.resized.connect(_layout_columns)
	body.add_child(_columns)
	var posting := UIControlParts.v_box_container()
	posting.add_theme_constant_override("separation", 8)
	posting.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_report.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_columns.add_child(posting)
	posting.add_child(_daily)
	posting.add_child(_summary)
	_corps_list.add_theme_constant_override("separation", 4)
	posting.add_child(_corps_list)
	posting.add_child(_deployment)
	_deployment.add_theme_constant_override("h_separation", 8)
	_deployment.add_child(_corps)
	for choice in [_corps, _front]:
		choice.custom_minimum_size.x = 220
		choice.fit_to_longest_item = false
		choice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		choice.item_selected.connect(func(_index): _show_selection())
	_assign.theme_type_variation = &"PKSealPrimaryButton"
	_assign.text = "派往此线"
	_assign.pressed.connect(_deploy)
	_recall.text = "撤回军团"
	_recall.pressed.connect(_return_home)
	_deployment.add_child(_assign)
	_deployment.add_child(_recall)
	posting.add_child(_status)
	_estimate.theme_type_variation = &"PKDossierCaption"
	_estimate.tooltip_text = Batch.ESTIMATE_HINT
	_estimate.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	posting.add_child(_estimate)
	_batch._toggle.toggled.connect(_batch_mode)
	_batch.visible = false
	posting.add_child(_batch)
	posting.add_child(_feedback)
	_columns.add_child(_report)
	for label in [_summary, _status, _feedback]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.theme_type_variation = &"PKDossierCaption"
	_feedback.visible = false


func _layout_columns() -> void:
	# Allow the 220-unit picker and seal to sit together, including touch padding.
	var width := _corps.custom_minimum_size.x + maxf(_assign.get_combined_minimum_size().x,
		_recall.get_combined_minimum_size().x) + _deployment.get_theme_constant("h_separation")
	var split := 2.0 * maxf(400.0, width) + _columns.get_theme_constant("h_separation")
	var count := 2 if _columns.size.x >= split else 1
	if _columns.columns != count:
		_columns.columns = count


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
	if choice.selected < 0 and choice.item_count > 0 and (choice == _front or choice == _corps):
		choice.select(0)
	choice.disabled = entries.is_empty()


func bind_chart(chart: DossierBarList) -> void:
	_chart = chart
	_chart.gui_input.connect(_chart_key)


func _chart_key(event: InputEvent) -> void:
	if _front.visible or not visible or not event is InputEventKey or not event.pressed:
		return
	var step := int(event.is_action_pressed("ui_down")) - int(event.is_action_pressed("ui_up"))
	if step:
		var index := _chart_ids.find(_id(_front)) + step
		if index >= 0 and index < _chart_ids.size():
			_chart.accept_event()
			focus(_chart_ids[index])


func _zone_label(front_id: int) -> String:
	var zone := String(_places.get(front_id, ""))
	if zone.is_empty():
		return "战线 #%d" % front_id
	if _duplicate_zones.has(zone):
		return "%s #%d" % [zone, front_id]
	return zone


func refresh(vm, war: int, chart_rows: Variant = null) -> void:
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
	_places.clear()
	_duplicate_zones.clear()
	var names := {}
	_chart_ids.clear()
	for row in vm.front_rows(war) if chart_rows == null else chart_rows:
		if chart_rows != null:
			_chart_ids.append(row.front_id)
		_places[row.front_id] = row.zone
	var zone_counts := {}
	for line in snap.get("fronts", []):
		if line.war_id != war:
			continue
		var z := String(_places.get(line.front_id, ""))
		if not z.is_empty():
			zone_counts[z] = int(zone_counts.get(z, 0)) + 1
	for z in zone_counts:
		if int(zone_counts[z]) > 1:
			_duplicate_zones[z] = true
	for line in snap.get("fronts", []):
		if line.war_id != war:
			continue
		_lines[line.front_id] = line
		var choices := {-1: "进攻目标：自动选择"}
		for cell in line.get("objective_candidates", []):
			choices[cell] = "进攻目标：%s" % vm.cell_name(cell)
		_landmarks[line.front_id] = choices
		names[line.front_id] = _zone_label(line.front_id) if _places.has(line.front_id) else "接触中断 #%d" % line.front_id
	_options(_front, names)
	visible = war > 0
	if not visible:
		_heading.text = "战线指挥"
		_heading.tooltip_text = ""
		_summary.text = "当前战争没有可部署的接触战线。请等待边境接触建立后再派遣军团。"
		_summary.visible = true
	# A disconnected front can still recall its corps but has no edge bar.
	_front.visible = _chart == null or not visible or _chart_ids.size() != _lines.size() or not _lines.keys().all(_chart_ids.has)
	if _chart != null:
		_chart.focus_mode = Control.FOCUS_NONE if _front.visible else Control.FOCUS_ALL
		if not visible:
			_chart.selected_id = null
			_chart.queue_redraw()
	names.clear()
	var corps_name_counts := {}
	for group in snap.get("corps", []):
		if group.closing:
			continue
		var cname := String(group.name) if not String(group.name).is_empty() else "未命名军团"
		corps_name_counts[cname] = int(corps_name_counts.get(cname, 0)) + 1
	for group in snap.get("corps", []):
		if group.closing:
			continue
		_groups[group.id] = group
		var cname := String(group.name) if not String(group.name).is_empty() else "未命名军团"
		names[group.id] = "%s #%d" % [cname, group.id] if int(corps_name_counts.get(cname, 0)) > 1 else cname
	_options(_corps, names)
	_show_selection()


## Called from the corps page, while this chapter is still hidden. A posting is
## an explicit destination (including a broken contact that can still recall).
## Only an unassigned corps needs to choose among active lines across wars.
func begin_deployment(vm: MilitaryViewModel, corps_id: int, page, open_front: Callable) -> bool:
	if is_instance_valid(_destination_menu):
		_destination_menu.hide()
		_destination_menu = null
	if not vm.available() or corps_id <= 0 or page._selected != corps_id or not open_front.is_valid():
		return false
	var snap := vm.snapshot()
	if not snap.get("country", 0):
		return false
	var posting := _posting(snap, corps_id)
	if posting < 0:
		return false
	var choices: Array[Dictionary] = []
	for line in snap.get("fronts", []):
		if line.war_id <= 0 or line.front_id <= 0:
			continue
		if posting == line.front_id or (not posting and line.active):
			choices.append({"war_id": line.war_id, "front_id": line.front_id})
	if choices.is_empty():
		return false
	if choices.size() == 1:
		return _open_destination(choices[0], corps_id, open_front)
	var anchor: Button = page._deployment
	if not anchor.is_visible_in_tree():
		return false
	var menu := PopupMenu.new()
	_destination_menu = menu
	anchor.add_child(menu)
	menu.popup_hide.connect(menu.queue_free)
	menu.index_pressed.connect(_choose_destination.bind(menu, vm, snap.country, corps_id, page, open_front))
	var paper := MilitaryPaperStyle.leaf()
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		paper.set_content_margin(side, 12)
	menu.add_theme_stylebox_override("panel", paper)
	menu.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
	if TouchUI.is_touch():
		TouchUI.raise_popup_items(menu, TouchUI.units(44.0))
	var opponents := {}
	for war in vm.war_cards():
		opponents[war.id] = war.enemy_name
	for choice in choices:
		var enemy: String = opponents.get(choice.war_id, "战事")
		var zone: String = page._zones.get(choice.front_id, "战线")
		menu.add_item("%s　·　%s 战线" % [enemy, zone])
		menu.set_item_metadata(menu.item_count - 1, choice)
	var below := Vector2(0, anchor.size.y)
	var placement := anchor.get_global_transform_with_canvas() if menu.is_embedded() else anchor.get_screen_transform()
	var pos := placement * below
	menu.popup(Rect2i(Vector2i(pos), Vector2i.ZERO))
	return true


static func _posting(snap: Dictionary, corps_id: int) -> int:
	for group in snap.get("corps", []):
		if group.id == corps_id and not group.closing:
			return group.front_id
	return -1


func _choose_destination(index: int, menu: PopupMenu, vm: MilitaryViewModel, country: int,
		corps_id: int, page, open_front: Callable) -> void:
	if menu != _destination_menu or index < 0 or index >= menu.item_count:
		return
	_destination_menu = null
	var choice: Dictionary = menu.get_item_metadata(index)
	menu.hide()
	if not vm.available() or not page._deployment.is_visible_in_tree() or page._selected != corps_id or not open_front.is_valid():
		return
	var snap := vm.snapshot()
	if snap.get("country") != country or _posting(snap, corps_id) != 0:
		return
	for line in snap.get("fronts", []):
		if line.war_id == choice.war_id and line.front_id == choice.front_id and line.active:
			_open_destination(choice, corps_id, open_front)
			return


func _open_destination(choice: Dictionary, corps_id: int, open_front: Callable) -> bool:
	if not open_front.call(choice.war_id, choice.front_id) or not _groups.has(corps_id):
		return false
	focus_corps(corps_id)
	return true


func focus_corps(id: int) -> void:
	for index in _corps.item_count:
		if _corps.get_item_metadata(index) == id:
			_batch._toggle.button_pressed = false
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
	if _front.visible or line.is_empty():
		_heading.text = "战线指挥"
		_heading.tooltip_text = ""
	else:
		var zlabel := _zone_label(line.front_id)
		var caption := "%s 战线" % zlabel
		_heading.text = caption if caption.length() <= 18 else caption.left(17) + "…"
		_heading.tooltip_text = caption
	var key := [_nation, _id(_front), _id(_corps)]
	if key != _feedback_key:
		_feedback.visible = false
		_feedback_key = key
	selection_changed.emit(_id(_front))
	var batch_line := line.duplicate() if not line.is_empty() else {}
	if not batch_line.is_empty() and _places.has(line.front_id):
		batch_line["zone"] = _places[line.front_id]
	_batch.bind_rows(_nation, batch_line, _groups, false, submit)
	_batch.visible = false
	_rebuild_corps_checklist(line)
	if line.is_empty():
		return
	if _chart != null and _chart.selected_id != str(line.front_id):
		_chart.selected_id = str(line.front_id)
		_chart.queue_redraw()
	_supply.visible = _lines.size() > 1
	_supply.select(line.get("supply_priority", 1))
	_supply.disabled = not line.active
	_options(_objective, _landmarks[line.front_id])
	_objective.select(_landmarks[line.front_id].keys().find(line.get("objective", -1)))
	_objective.disabled = not line.active or _objective.item_count <= 1
	var selected: Dictionary = _groups.get(_id(_corps), {})
	var roster := PackedStringArray()
	var delays := PackedStringArray()
	for group in _groups.values():
		if group.front_id == line.front_id:
			var title: String = group.name if group.name else "未命名军团"
			if group.id != selected.get("id", 0):
				roster.append("%s（%d 人）" % [title, group.actual_heads])
			var factors := PackedStringArray()
			for item in group.get("order_blockers", []):
				factors.append("%s %d%%（需 %d%%）" % [FACTORS.get(item.reason, item.reason),
					floori(float(item.actual_q16) * 100.0 / 65536.0), ceili(float(item.required_q16) * 100.0 / 65536.0)])
			if not factors.is_empty():
				delays.append("%s 暂缓推进：%s" % [title, "、".join(factors)])
	var sections := PackedStringArray()
	if not line.active:
		sections.append("接触中断，行动暂停")
	elif _front.visible:
		sections.append("%d 处接触" % line.edges)
	if not roster.is_empty():
		sections.append("已驻：" + "、".join(roster))
	elif selected.get("front_id", 0) != line.front_id:
		sections.append("无人驻守" if line.get("uncovered", false) else "尚未派驻军团")
	var objective := int(line.get("objective", -1))
	var objective_labels: Dictionary = _landmarks.get(line.front_id, {})
	sections.append(String(objective_labels.get(objective, "进攻目标：自动选择")))
	_summary.text = "　·　".join(sections)
	if not delays.is_empty():
		_summary.text += "\n" + "\n".join(delays)
	_daily.set_flows(line.get("supply_flow", []), false)
	_summary.tooltip_text = ""
	match line.get("objective_notice", 0):
		1: _summary.text += "\n战略目标已控制，军团按当前指令继续推进。"
		2: _summary.text += "\n原目标已不在本线，已恢复自动选择。"
	if line.get("merged_from", 0):
		_summary.text += "\n相邻战线已并入本线，沿用当前指令与目标。"
	_summary.text = _summary.text.strip_edges()
	_summary.visible = not _summary.text.is_empty()
	_orders.select(line.order)
	_orders.disabled = not line.active
	for index in ORDERS.size():
		var blocked: bool = not line.active or (index == line.order and not line.get("merged_from", 0))
		_orders.set_item_disabled(index, blocked)
		if index < _order_buttons.size():
			var btn := _order_buttons[index]
			var active_order: bool = index == line.order
			btn.theme_type_variation = &"PKSealPrimaryButton" if active_order else &""
			btn.disabled = not line.active
	_report.show_line(line, selected)
	_assign.disabled = not line.active or selected.is_empty() or selected.front_id == line.front_id
	_recall.disabled = selected.get("front_id", 0) != line.front_id
	_assign.visible = not _assign.disabled
	_estimate.text = Batch.deployment_text([selected], line.front_id) if _assign.visible else ""
	_estimate.visible = not _estimate.text.is_empty() and not _batch._toggle.button_pressed
	_recall.visible = not _recall.disabled
	_corps.visible = not selected.is_empty()
	_objective.visible = _objective.item_count > 1 or line.get("objective", -1) >= 0
	if selected.is_empty():
		_status.text = "请先创建军团"
	else:
		var origin := _zone_label(selected.front_id) if selected.front_id else "预备队"
		var route := "%s → %s" % [origin, _zone_label(line.front_id)] if _assign.visible else origin
		_status.text = "%s　·　实到 %d / %d 人" % [ACTIVITY[selected.activity], selected.actual_heads, selected.target_heads]
		if selected.front_id != line.front_id:
			_status.text = route + "　·　" + _status.text
		if selected.incoming_heads:
			_status.text += "　在途 %d 人" % selected.incoming_heads


func _batch_mode(open: bool) -> void:
	_deployment.visible = not open
	_status.visible = not open
	_estimate.visible = not open and not _estimate.text.is_empty()


## 军团驻守直切列表：点一下即在「驻守本线 ↔ 撤回预备队」间切换，替代单/批两套繁琐控件。
func _rebuild_corps_checklist(line: Dictionary) -> void:
	for child in _corps_list.get_children():
		_corps_list.remove_child(child)
		child.queue_free()
	if line.is_empty() or _groups.is_empty():
		_corps_list.visible = false
		return
	var fid := int(line.front_id)
	var line_active := bool(line.get("active", false))
	var ordered: Array[Dictionary] = []
	for group in _groups.values():
		ordered.append(group)
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_here := int(a.get("front_id", 0)) == fid
		var b_here := int(b.get("front_id", 0)) == fid
		if a_here != b_here:
			return a_here
		return int(a.get("id", 0)) < int(b.get("id", 0)))
	for group in ordered:
		var cid := int(group.get("id", 0))
		var on_line := int(group.get("front_id", 0)) == fid
		var btn := UIControlParts.check_box()
		btn.button_pressed = on_line
		btn.disabled = not on_line and not line_active
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size.y = 32
		var cname := String(group.get("name", ""))
		if cname.is_empty():
			cname = "第 %d 军团" % cid
		var tag := ""
		if not on_line and int(group.get("front_id", 0)) > 0:
			tag = " · %s" % _zone_label(int(group.get("front_id", 0)))
		btn.text = "%s   %d/%d 人%s" % [cname, int(group.get("actual_heads", 0)),
			int(group.get("target_heads", 0)), tag]
		btn.toggled.connect(func(pressed: bool) -> void:
			focus_corps(cid)
			if pressed:
				_send(&"military.corps.assign_front", {"front_id": fid, "corps_id": cid})
			else:
				_send(&"military.corps.recall", {"corps_id": cid}))
		_corps_list.add_child(btn)
	_corps_list.visible = true


func _send(op: StringName, payload: Dictionary) -> void:
	var result: Dictionary = submit.call(op, payload)
	if result.get("ok", false):
		_feedback.text = ""
		_feedback.visible = false
	else:
		_feedback.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
		var msg := String(result.get("message", ""))
		_feedback.text = msg if not msg.is_empty() else "未能执行该指令。"
		_feedback.visible = true


func _deploy() -> void:
	if _assign.disabled or not _lines.has(_id(_front)) or not _groups.has(_id(_corps)):
		return
	_send(&"military.corps.assign_front", {"front_id": _id(_front), "corps_id": _id(_corps)})


func _return_home() -> void:
	var front := _id(_front)
	var group: Dictionary = _groups.get(_id(_corps), {})
	if not _lines.has(front) or group.get("front_id", 0) != front:
		return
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


static func supply_text(line: Dictionary, include_daily := true) -> String:
	var text := ""
	for flow in line.get("supply_flow", []):
		var order: bool = flow.requested or flow.dispatched or flow.local_orders or flow.remaining
		var reasons: Dictionary = flow.get("reasons", {})
		var details := PackedStringArray()
		var attributed := 0
		for code in SHORTAGES:
			if reasons.get(code, 0) > 0:
				attributed += reasons[code]
				details.append("%s %s" % [SHORTAGES[code], MilitaryPaperStyle.format_goods(reasons[code])])
		if not include_daily:
			if not flow.remaining and details.is_empty():
				continue
			text += "\n" + SUPPLY_CLASSES[flow.class_id]
		elif order:
			text += "\n%s　申请 %s" % [SUPPLY_CLASSES[flow.class_id], MilitaryPaperStyle.format_goods(flow.requested)]
		if include_daily or details.size() > 1:
			if flow.dispatched:
				text += "　仓发 %s" % MilitaryPaperStyle.format_goods(flow.dispatched)
			if flow.local_orders:
				text += "　就地 %s" % MilitaryPaperStyle.format_goods(flow.local_orders)
		if details.size() == 1 and attributed == flow.remaining:
			text += "　瓶颈：" + details[0]
		else:
			if flow.remaining:
				text += "　尚缺 %s" % MilitaryPaperStyle.format_goods(flow.remaining)
			if not details.is_empty():
				text += "\n　瓶颈：" + "，".join(details)
		if include_daily and flow.get("daily_need", 0) > 0:
			var title: String = SUPPLY_CLASSES[flow.class_id] if not order else ""
			text += "\n" + title + "　今日实供 %s/%s（%d%%）" % [
				MilitaryPaperStyle.format_goods(flow.fulfilled),
				MilitaryPaperStyle.format_goods(flow.daily_need),
				flow.fulfilled * 100 / flow.daily_need]
	return text
