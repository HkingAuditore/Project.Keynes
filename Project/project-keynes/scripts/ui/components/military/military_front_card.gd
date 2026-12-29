extends MilitaryFramePanel

## The decision card of one front: how it stands and why, the order, and who
## holds it. Ticking corps only writes a draft; one button sends every change.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")
const RecallAll := preload("res://scripts/ui/components/military/military_recall_all.gd")
const Versus := preload("res://scripts/ui/components/military/military_force_versus.gd")
const PushAxis := preload("res://scripts/ui/components/military/military_front_push_axis.gd")
const Report := preload("res://scripts/ui/components/military/military_front_details.gd")

signal corps_requested(id: int)
var submit: Callable
var front := 0
var _drafts := {}
var _draft := {}   # corps id -> wanted on this line
var _sent := {}    # corps id -> [wanted, first day it can show]
var _order_sent := []  # [order, first day it can show]
var _goal_sent := []
var _line := {}
var _corps := {}
var _wide := false
var _narrow := false
var _vm: MilitaryViewModel
var _title := Kit.new_label("", Kit.TITLE, Kit.INK, "title")
var _verdict := Kit.new_label("", Kit.VALUE, Kit.MUTED, "strong")
var _own := Kit.new_label("", Kit.BODY, Kit.OURS, "strong")
var _enemy := Kit.new_label("", Kit.BODY, Kit.FOE, "strong")
var _push_axis := PushAxis.new()
var _bar := Versus.new()
var _kind := Kit.new_label("", Kit.NOTE, Kit.MUTED, "strong")
var _odds := Kit.Gauge.new(60)
var _why := Kit.flow(10)
var _estimate := Kit.hbox(8)
var _deployment := Kit.wrapped("", Kit.NOTE, Kit.MUTED)
var _outlook := Kit.new_label("", Kit.BODY, Kit.INK, "strong")
var _orders: Array[Button] = []
var _recall := RecallAll.new()
var _goal := Kit.select(150)
var _goal_box := Kit.hbox(8)
var _rows := Kit.vbox(0)
var _middle: ScrollContainer
var _summary := Kit.wrapped("", Kit.BODY, Kit.MUTED)
var _note := Kit.wrapped("", Kit.NOTE, Kit.MUTED)
var _confirm := Kit.button("确认调配", true)
var _toggle := Kit.button("战况详情")
var _split := Kit.hbox(30)
var _position_row := UIControlParts.box_container()
var _foot := Kit.hbox(12)
var _side: ScrollContainer
var _details := Report.new()


func _init() -> void:
	super()
	content_margin = Vector4(18, 6, 18, 6)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_split)
	var main := Kit.vbox(2)
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_split.add_child(main)
	var head := Kit.hbox(10)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(_title)
	head.add_child(_outlook)
	head.add_child(_verdict)
	main.add_child(head)
	_position_row.add_theme_constant_override("separation", 12)
	_position_row.add_child(_push_axis)
	_push_axis._battle_row.reparent(_position_row, false)
	main.add_child(_position_row)
	var sides := Kit.hbox(8)
	sides.add_child(MilitaryPaperStyle.sticker("military.war.battle", 24))
	sides.add_child(_kind)
	sides.add_child(_own)
	sides.add_child(_bar)
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sides.add_child(_enemy)
	main.add_child(sides)
	main.add_child(_why)
	_estimate.add_child(_deployment)
	_estimate.add_child(_odds)
	main.add_child(_estimate)
	_outlook.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_outlook.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_outlook.size_flags_stretch_ratio = 2.0
	_outlook.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main.add_child(Kit.Rule.new())
	var orders := Kit.flow(8)
	for index in Read.STANCES:
		var item := Kit.button(Read.ORDERS[index])
		Kit.illustrate(item, [&"military.army.defense", &"military.war.front", &"military.army.attack"][index])
		item.tooltip_text = Read.ORDER_TIPS[index]
		item.pressed.connect(_order.bind(index))
		orders.add_child(item)
		if not _orders.is_empty():
			var previous: Button = _orders.back()
			previous.focus_neighbor_right = previous.get_path_to(item)
			item.focus_neighbor_left = item.get_path_to(previous)
		_orders.append(item)
	_goal_box.add_child(MilitaryPaperStyle.sticker("military.plan.target", 26))
	_goal.item_selected.connect(_aim)
	_goal_box.add_child(_goal)
	orders.add_child(_goal_box)
	main.add_child(orders)
	main.add_child(Kit.Rule.new())
	_middle = Kit.scroll(_rows)
	_middle.custom_minimum_size.y = 36
	main.add_child(_middle)
	main.add_child(_note)
	_foot.add_child(_summary)
	_recall.confirmed.connect(_recall_all)
	_foot.add_child(_recall.button)
	_toggle.toggle_mode = true
	_toggle.toggled.connect(func(_on): _layout())
	_foot.add_child(_toggle)
	_confirm.pressed.connect(_send)
	_foot.add_child(_confirm)
	main.add_child(_foot)
	_side = Kit.scroll(_details)
	_side.custom_minimum_size.x = 360
	_side.size_flags_horizontal = Control.SIZE_FILL
	_split.add_child(_side)
	_layout()


func set_wide(wide: bool) -> void:
	if wide != _wide:
		_wide = wide
		_layout()


func set_narrow(narrow: bool) -> void:
	if narrow != _narrow:
		_narrow = narrow
		_layout()


func show_details(on: bool) -> void:
	_toggle.button_pressed = on


## Wide windows keep the report beside the decision. Narrow ones swap it with
## the corps list, so the order and the button never leave the screen.
func _layout() -> void:
	var open := _toggle.button_pressed
	content_margin = Vector4(10, 6, 10, 6) if _narrow else Vector4(18, 6, 18, 6)
	_position_row.vertical = _narrow
	_position_row.add_theme_constant_override("separation", 4 if _narrow else 12)
	_foot.add_theme_constant_override("separation", 6 if _narrow else 12)
	for btn in [_recall.button, _toggle, _confirm]:
		btn.custom_minimum_size.x = 74.0 if _narrow else 96.0
	for line in _rows.get_children():
		_layout_corps_row(line)
	_toggle.visible = not _wide
	_toggle.text = "返回派兵" if open else "战况详情"
	var home: Node = _side if _wide or not open else _middle.get_parent()
	if home == _side:
		if _side.get_parent() != _split:
			_side.reparent(_split, false)
		_side.custom_minimum_size = Vector2(360, 0)
		_side.size_flags_horizontal = Control.SIZE_FILL
		_side.visible = _wide
	else:
		if _side.get_parent() != home:
			_side.reparent(home, false)
			home.move_child(_side, _middle.get_index() + 1)
		_side.custom_minimum_size = Vector2(0, 24)
		_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_side.visible = true
	_middle.visible = _wide or not open
	_push_axis.get_parent().visible = _middle.visible


func _layout_corps_row(line: HBoxContainer) -> void:
	line.add_theme_constant_override("separation", 4 if _narrow else 8)
	(line.get_meta("box") as Control).custom_minimum_size.x = 104.0 if _narrow else 170.0
	(line.get_meta("fill") as Control).custom_minimum_size.x = 32.0 if _narrow else 56.0
	(line.get_meta("heads") as Control).custom_minimum_size.x = 84.0 if _narrow else 130.0
	(line.get_meta("change") as Control).custom_minimum_size.x = 36.0 if _narrow else 48.0


func prune_drafts(lines: Array) -> void:
	var live := {}
	for line in lines:
		live[int(line.front_id)] = true
	for id in _drafts.keys():
		if not live.has(id):
			_drafts.erase(id)
	if not live.has(front):
		front = 0
		_draft = {}


func draft_count() -> int:
	return _draft.size()


func refresh(vm: MilitaryViewModel, line: Dictionary, names: Dictionary, corps_names: Dictionary) -> void:
	_vm = vm
	if int(line.front_id) != front:
		front = int(line.front_id)
		_draft = _drafts.get_or_add(front, {})
		_sent.clear()
		_order_sent.clear()
		_goal_sent.clear()
		_recall.disarm()
		_middle.scroll_vertical = 0
		_side.scroll_vertical = 0
		say("", true)
	_line = line
	var day := vm.published_day()
	_corps.clear()
	for row in vm.snapshot().get("corps", []):
		if not row.get("closing", false):
			_corps[int(row.id)] = row
	for id in _sent.keys():
		if not _corps.has(id) or day >= _sent[id][1]:
			_sent.erase(id)
	for id in _draft.keys():
		if not _corps.has(id) or _draft[id] == (int(_corps[id].front_id) == front):
			_draft.erase(id)
	if not _order_sent.is_empty() and day >= _order_sent[1]: _order_sent.clear()
	if not _goal_sent.is_empty() and day >= _goal_sent[1]: _goal_sent.clear()
	if _sent.is_empty() and _order_sent.is_empty() and _goal_sent.is_empty() and _note.get_meta("waiting", false):
		say("", true)
	_show_outlook(names)
	_show_orders()
	_show_corps(names, corps_names)
	_details.refresh(vm, line)


func fit(room: float) -> void:
	var main := Kit.hidden_height(_middle if _middle.visible else _side)
	if _wide:
		# Two columns: the taller one decides.
		var column: Control = _middle.get_parent()
		main = maxf(main, _details.get_combined_minimum_size().y - column.get_combined_minimum_size().y)
	Kit.hug(self, room, main)


func _show_outlook(names: Dictionary) -> void:
	var view: Dictionary = _line.get("assessment", {})
	_title.text = names.get(front, "战线")
	_title.tooltip_text = _title.text
	var head := Read.headline(_line)
	Kit.say(_verdict, head[0], head[1])
	_push_axis.refresh(_vm, _line)
	# The dated battle is shown in the report, separate from the current forecast.
	_push_axis._replay_lbl.visible = false
	_push_axis._mid_lbl.visible = false
	_push_axis._top.tooltip_text = _push_axis._mid_lbl.text
	_push_axis._top.mouse_filter = Control.MOUSE_FILTER_PASS
	var own := int(view.get("effective_power", view.get("own_power", view.get("own_heads", 0))))
	var sight := String(view.get("enemy_known", "none"))
	var full := sight == "full"
	var their := int(view.get("opposing_power", view.get("enemy_power_min", view.get("enemy_heads_min", 0))))
	var kind := "有效战力" if full and view.has("effective_power") else ("战力" if view.has("own_power") else "兵力")
	Kit.say(_own, "我方 %s" % Kit.heads(own), Kit.OURS)
	Kit.say(_enemy, "敌方 " + (("≥" if sight == "partial" else "") + Kit.heads(their) if sight in ["full", "partial"] else "未知"), Kit.FOE)
	_own.tooltip_text = Read.own_text(view)
	_enemy.tooltip_text = Read.enemy_text(view)
	for label in [_own, _enemy]: label.mouse_filter = Control.MOUSE_FILTER_PASS
	_bar.display(own, their, sight)
	_kind.text = kind
	var metrics := []
	var food := Read.ration_share(_line)
	if food >= 0.0 and food < 0.995:
		metrics.append(["military.supply.ration", "口粮 %d%%" % roundi(food * 100), "口粮满足率", Kit.WARN])
	metrics.append_array(Report.modifiers(view))
	_why.visible = not metrics.is_empty()
	Kit.rows(_why, range(metrics.size()), func(_key): return Kit.metric("military.war.battle", ""),
		func(box, index: int):
			var info: Array = metrics[index]
			box.get_child(0).set_icon(info[0])
			box.tooltip_text = info[2]
			Kit.say(box.get_child(1), info[1], info[3]))
	var chance := int(view.get("win_bp", -1))
	_deployment.visible = full and chance >= 0
	_estimate.visible = _deployment.visible
	_odds.display(chance / 10000.0 if _deployment.visible else -1.0, Kit.OURS if chance >= 5000 else Kit.FOE)
	_deployment.text = "展开 %s　预备 %s　日推进 %+.1f%%　预计胜率 %.1f%%" % [Kit.heads(view.get("deployed", 0)), Kit.heads(view.get("reserves", 0)), int(view.get("daily_bp", 0)) / 100.0, chance / 100.0] if _deployment.visible else ""
	var forecast := Read.forecast(_vm, _line, true)
	_outlook.tooltip_text = forecast
	_outlook.mouse_filter = Control.MOUSE_FILTER_PASS
	_outlook.text = forecast if forecast != head[0] else ""


func _show_orders() -> void:
	var active: bool = _line.get("active", false)
	var current := int(_order_sent[0]) if not _order_sent.is_empty() else int(_line.get("order", 0))
	for index in _orders.size():
		_orders[index].disabled = not active
		Kit.choose(_orders[index], index == current)
	var goals := {-1: "自动选择"}
	for cell in _line.get("objective_candidates", []):
		goals[int(cell)] = _vm.cell_name(int(cell))
	_goal_box.visible = active and goals.size() > 1 and current in [1, 2]
	Kit.options(_goal, goals, int(_goal_sent[0]) if not _goal_sent.is_empty() else int(_line.get("objective", -1)))


func _wanted(id: int) -> bool:
	return bool(_draft.get(id, _sent[id][0] if _sent.has(id) else int(_corps[id].front_id) == front))


func _show_corps(names: Dictionary, corps_names: Dictionary) -> void:
	var ids := _corps.keys()
	ids.sort_custom(func(a, b):
		var here := [int(_corps[a].front_id) == front, int(_corps[b].front_id) == front]
		if here[0] != here[1]: return here[0]
		var free := [int(_corps[a].front_id) == 0, int(_corps[b].front_id) == 0]
		return free[0] if free[0] != free[1] else a < b)
	Kit.rows(_rows, ids, _make_corps, func(line: Control, id: int):
		var row: Dictionary = _corps[id]
		var here := int(row.front_id) == front
		var quote: Dictionary = row.get("deployments", {}).get(front, {})
		var box: CheckBox = line.get_meta("box")
		box.text = corps_names[id]
		line.get_meta("fill").display(float(row.actual_heads) / maxi(1, int(row.target_heads)))
		box.tooltip_text = corps_names[id]
		box.set_pressed_no_signal(_wanted(id))
		box.disabled = _sent.has(id) or (not here and not _line.get("active", false))
		(line.get_meta("heads") as Label).text = "%s / %s 人" % [Kit.heads(row.actual_heads), Kit.heads(row.target_heads)]
		var status: Label = line.get_meta("status")
		if here:
			var stuck := PackedStringArray()
			for item in row.get("order_blockers", []):
				stuck.append("%s %s" % [Read.PAUSED[item.reason], Kit.percent(item.actual_q16)])
			Kit.say(status, "暂缓进攻：" + "、".join(stuck) if not stuck.is_empty() else Read.ACTIVITY[int(row.activity)],
				Kit.WARN if not stuck.is_empty() else Kit.MUTED)
		else:
			var from: String = "在" + names.get(int(row.front_id), "别处") if int(row.front_id) else (
				"去开辟新战线" if row.get("opening", false) else "空闲")
			var arrival: String = "%d 天可到" % int(quote.days) if quote.get("status", "") == "ready" and int(quote.days) > 0 \
				else ("已在当地" if quote.get("status", "") == "ready" else Read.UNAVAILABLE.get(quote.get("status", ""), ""))
			var detail := "%s · %s" % [from, arrival] if not arrival.is_empty() else from
			if quote.get("status") == "route": detail = "无可达路线"
			elif from == "空闲" and not arrival.is_empty(): detail = arrival
			Kit.say(status, detail, Kit.MUTED)
		status.tooltip_text = status.text
		status.mouse_filter = Control.MOUSE_FILTER_PASS
		var change: Label = line.get_meta("change")
		var moving: bool = _draft.has(id) or _sent.has(id)
		Kit.say(change, "" if not moving else ("增派" if _wanted(id) else "调回"), Kit.OURS if _wanted(id) else Kit.WARN))
	_recall.offer(_corps.keys().filter(func(id): return int(_corps[id].front_id) == front and not _sent.has(id)))
	_show_summary()


func _make_corps(id: int) -> Control:
	var line := Kit.hbox(8)
	line.custom_minimum_size.y = maxf(30, Kit.TouchUI.units(36))
	var box := Kit.check("")
	box.custom_minimum_size.x = 170
	box.toggled.connect(_tick.bind(id))
	line.add_child(box)
	line.set_meta("box", box)
	var fill := Kit.Gauge.new(56)
	line.add_child(fill)
	line.set_meta("fill", fill)
	for part in [["heads", 130.0, Kit.INK], ["status", 0.0, Kit.MUTED], ["change", 48.0, Kit.OURS]]:
		var label := Kit.new_label("", Kit.BODY, part[2], "strong" if part[0] == "change" else "body")
		if part[1] > 0.0:
			label.custom_minimum_size.x = part[1]
		else:
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.add_child(label)
		line.set_meta(part[0], label)
	_layout_corps_row(line)
	return line


func _tick(on: bool, id: int) -> void:
	if not _corps.has(id):
		return
	if on == (int(_corps[id].front_id) == front):
		_draft.erase(id)
	else:
		_draft[id] = on
	for line in _rows.get_children():
		if line.get_meta(Kit.KEY) == id:
			Kit.say(line.get_meta("change"), "" if not _draft.has(id) else ("增派" if on else "调回"), Kit.OURS if on else Kit.WARN)
	say("", true)
	_show_summary()


func _show_summary() -> void:
	var coming := []
	var leaving := 0
	for id in _draft:
		if _draft[id]: coming.append(_corps[id])
		else: leaving += 1
	_confirm.disabled = _draft.is_empty()
	_confirm.visible = not _draft.is_empty()
	if _draft.is_empty():
		Kit.say(_summary, "尚无军团" if _corps.is_empty() else "", Kit.MUTED)
		return
	var parts := PackedStringArray()
	if not coming.is_empty():
		var cost := Read.deployment(coming, front)
		parts.append("增派 %d 支" % coming.size())
		if not cost.missing.is_empty():
			parts.append(cost.missing)
		else:
			parts.append("%d 天到齐" % cost.days if cost.days > 0 else "已在当地")
			if cost.food:
				parts.append("每日口粮 %s" % Kit.signed(cost.food))
	if leaving:
		parts.append("调回 %d 支" % leaving)
	Kit.say(_summary, " · ".join(parts), Kit.INK)


func _send() -> void:
	var coming := PackedInt64Array()
	var orders := []
	for id in _draft:
		if _draft[id]: coming.append(id)
		else: orders.append([&"military.corps.recall", {"corps_id": id}, [id]])
	coming.sort()
	if not coming.is_empty():
		orders.push_front([&"military.corps.deploy_batch", {"corps_ids": coming, "front_id": front}, Array(coming)])
	for order in orders:
		var result: Dictionary = submit.call(order[0], order[1])
		if not result.get("ok", false):
			say(String(result.get("message", "")), false)
			return
		for id in order[2]:
			_sent[id] = [_draft[id], int(result.get("effective_day", _vm.published_day() + 1))]
			_draft.erase(id)
	_wait()


func _recall_all(ids: Array) -> void:
	for id in ids:
		var result: Dictionary = submit.call(&"military.corps.recall", {"corps_id": id})
		if not result.get("ok", false):
			say(String(result.get("message", "")), false)
			return
		_sent[id] = [false, int(result.get("effective_day", _vm.published_day() + 1))]
		_draft.erase(id)
	_wait()


func _order(index: int) -> void:
	if index == int(_line.get("order", 0)) and _line.get("manual_order", false) and _order_sent.is_empty():
		return
	var result: Dictionary = submit.call(&"military.front.set_order", {"front_id": front, "order": index})
	if result.get("ok", false):
		_order_sent = [index, int(result.get("effective_day", _vm.published_day() + 1))]
		_wait()
	else:
		say(String(result.get("message", "")), false)
	_show_orders()


func _aim(index: int) -> void:
	var cell := int(_goal.get_item_metadata(index))
	var result: Dictionary = submit.call(&"military.front.set_objective", {"front_id": front, "objective": cell})
	if result.get("ok", false):
		_goal_sent = [cell, int(result.get("effective_day", _vm.published_day() + 1))]
		_wait()
	else:
		say(String(result.get("message", "")), false)
	_show_orders()


func _wait() -> void:
	say("", true)
	_note.set_meta("waiting", true)
	if _vm != null and _vm.available():
		var row := _line
		_show_corps(Read.front_names(_vm), Read.corps_names(_vm.snapshot()))
		_line = row


func rejected(text: String) -> void:
	_sent.clear()
	_order_sent.clear()
	_goal_sent.clear()
	say("未执行：" + text, false)


func say(text: String, fine: bool) -> void:
	_note.set_meta("waiting", false)
	Kit.say(_note, text if fine or not text.is_empty() else "没能下达，请重试", Kit.MUTED if fine else Kit.FOE)
	_note.visible = not _note.text.is_empty()
