extends MilitaryFramePanel

## The small card a front opens on the map: how it stands, the order and who can
## reinforce it. Everything shown is a published value; the card judges nothing.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")
const RecallAll := preload("res://scripts/ui/components/military/military_recall_all.gd")
const PushAxis := preload("res://scripts/ui/components/military/military_front_push_axis.gd")
const WIDTH := 400.0
const MARGIN := 12.0
const OFFERS := 3

signal details_requested(front_id: int)
signal logistics_requested(front_id: int)

var submit: Callable
var front := 0
var prefer := 0
var _anchor := Vector2.ZERO
var _vm: MilitaryViewModel
var _line := {}
var _order_sent := []  # [order, first day it can show]
var _sent := {}        # corps id -> first day it can show
var _title := Kit.new_label("", Kit.VALUE, Kit.INK, "title")
var _verdict := Kit.new_label("", Kit.BODY, Kit.MUTED, "strong")
var _axis := PushAxis.new()
var _sides := Kit.new_label("", Kit.BODY, Kit.INK, "strong")
var _outlook := Kit.wrapped("", Kit.BODY, Kit.INK, "strong")
var _why := Kit.flow(14)
var _short := Kit.button("")
var _orders: Array[Button] = []
var _recall := RecallAll.new()
var _offers := Kit.vbox(4)
var _note := Kit.wrapped("", Kit.NOTE, Kit.MUTED)


func _init() -> void:
	super()
	content_margin = Vector4(16, 12, 16, 12)
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size.x = WIDTH
	var body := Kit.vbox(5)
	add_child(body)
	var head := Kit.hbox(8)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(_title)
	head.add_child(_verdict)
	var close := Kit.button("×")
	close.tooltip_text = "关闭"
	close.pressed.connect(dismiss)
	close.name = "Close"
	head.add_child(close)
	body.add_child(head)
	body.add_child(_axis)
	body.add_child(_sides)
	body.add_child(_outlook)
	body.add_child(_why)
	_short.pressed.connect(func(): logistics_requested.emit(front))
	body.add_child(_short)
	var orders := Kit.flow(6)
	for index in Read.STANCES:
		var item := Kit.button(Read.ORDERS[index])
		item.name = "Order%d" % index
		item.tooltip_text = Read.ORDER_TIPS[index]
		item.pressed.connect(_order.bind(index))
		orders.add_child(item)
		_orders.append(item)
	body.add_child(orders)
	body.add_child(Kit.Rule.new())
	body.add_child(_offers)
	_recall.confirmed.connect(_recall_all)
	body.add_child(_recall.button)
	body.add_child(_note)
	var more := Kit.button("完整战况")
	more.name = "Details"
	more.pressed.connect(func(): details_requested.emit(front))
	body.add_child(more)
	visible = false


## False when the published frame has no live line of that identity.
func open(vm: MilitaryViewModel, front_id: int, anchor: Vector2, prefer_corps: int = 0) -> bool:
	if front_id != front:
		_order_sent.clear()
		_sent.clear()
		_recall.disarm()
		_note.text = ""
	front = front_id
	prefer = prefer_corps
	_anchor = anchor
	if not refresh(vm):
		return false
	visible = true
	_place()
	_orders[clampi(int(_line.get("order", 0)), 0, _orders.size() - 1)].grab_focus.call_deferred()
	return true


func dismiss() -> void:
	visible = false
	front = 0


func refresh(vm: MilitaryViewModel) -> bool:
	var line := live_line(vm, front)
	if line.is_empty():
		dismiss()
		return false
	_vm = vm
	_line = line
	var day := vm.published_day()
	if not _order_sent.is_empty() and day >= _order_sent[1]: _order_sent.clear()
	for id in _sent.keys():
		if day >= _sent[id]: _sent.erase(id)
	if _order_sent.is_empty() and _sent.is_empty() and _note.get_meta("waiting", false):
		_say("", Kit.MUTED)
	var view: Dictionary = line.get("assessment", {})
	_title.text = Read.front_names(vm).get(front, "战线")
	var head := Read.headline(line)
	Kit.say(_verdict, head[0], head[1])
	_axis.refresh(vm, line)
	Kit.say(_sides, "我方 %s 人 · 敌方 %s" % [Kit.heads(view.get("own_heads", 0)), Read.enemy_text(view)], Kit.INK)
	_outlook.text = Read.forecast(vm, line)
	_outlook.visible = not _outlook.text.is_empty()
	var why := Read.reasons(line)
	Kit.rows(_why, range(why.size()), func(_key): return Kit.new_label("", Kit.NOTE, Kit.INK),
		func(label: Label, index: int):
			Kit.say(label, ("＋ " if why[index][0] else "－ ") + why[index][1],
				Kit.OURS if why[index][0] else Kit.FOE))
	_why.visible = not why.is_empty()
	var short := Read.shortages(line)
	_short.visible = not short.is_empty()
	_short.text = "缺%s · 查看后勤" % "、".join(short.map(func(item): return item[0]))
	_short.tooltip_text = "\n".join(short.map(func(item): return "%s到货 %s %s" % [item[0], item[1], item[2]]))
	_short.clip_text = true
	_show_orders()
	_show_offers()
	_show_recall()
	_place.call_deferred()
	return true


static func live_line(vm: MilitaryViewModel, front_id: int) -> Dictionary:
	if vm == null or front_id <= 0:
		return {}
	for line in vm.snapshot().get("fronts", []):
		if int(line.front_id) == front_id and line.get("active", false):
			return line
	return {}


## Corps that could be sent here, the preferred one first, then the soonest.
static func offers(vm: MilitaryViewModel, front_id: int, prefer_corps: int) -> Array:
	var out := []
	for row in vm.snapshot().get("corps", []):
		if row.get("closing", false) or int(row.get("front_id", 0)) == front_id:
			continue
		var quote: Dictionary = row.get("deployments", {}).get(front_id, {})
		out.append({"id": int(row.id), "ready": quote.get("status", "") == "ready",
			"text": quote_text(quote), "days": int(quote.get("days", 0))})
	out.sort_custom(func(a, b):
		if (a.id == prefer_corps) != (b.id == prefer_corps): return a.id == prefer_corps
		if a.ready != b.ready: return a.ready
		return a.id < b.id if a.days == b.days else a.days < b.days)
	return out


## One published deployment quote as the words of a preview.
static func quote_text(quote: Dictionary) -> String:
	var status := String(quote.get("status", ""))
	if status != "ready":
		var why := String(Read.UNAVAILABLE.get(status, ""))
		return why if not why.is_empty() else "路线还在计算"
	var text := "%d 天可到" % int(quote.days) if int(quote.get("days", 0)) > 0 else "已在当地"
	var food := int(quote.get("ration_delta", 0))
	return text + (" · 每日口粮 %s" % Kit.signed(food) if food != 0 else "")


func _show_orders() -> void:
	var current := int(_order_sent[0]) if not _order_sent.is_empty() else int(_line.get("order", 0))
	for index in _orders.size():
		Kit.choose(_orders[index], index == current)


func _show_offers() -> void:
	var rows := offers(_vm, front, prefer).slice(0, OFFERS)
	var names := Read.corps_names(_vm.snapshot())
	Kit.rows(_offers, rows.map(func(row): return row.id),
		func(id: int) -> Control:
			var item := Kit.button("")
			item.alignment = HORIZONTAL_ALIGNMENT_LEFT
			item.clip_text = true
			item.pressed.connect(_reinforce.bind(id))
			return item,
		func(item: Button, id: int):
			for row in rows:
				if row.id != id:
					continue
				item.text = "增派 %s\n%s" % [names.get(id, "军团"), "已下令" if _sent.has(id) else row.text]
				item.tooltip_text = item.text
				item.disabled = _sent.has(id) or not row.ready)
	_offers.visible = not rows.is_empty()


func _order(index: int) -> void:
	if index == int(_line.get("order", 0)) and _order_sent.is_empty():
		return
	var result := _send(&"military.front.set_order", {"front_id": front, "order": index})
	if result.get("ok", false):
		_order_sent = [index, int(result.get("effective_day", _vm.published_day() + 1))]
	_show_orders()


func _show_recall() -> void:
	var here := []
	for row in _vm.snapshot().get("corps", []):
		if not row.get("closing", false) and int(row.get("front_id", 0)) == front and not _sent.has(int(row.id)):
			here.append(int(row.id))
	_recall.offer(here)


func _recall_all(ids: Array) -> void:
	for id in ids:
		var result := _send(&"military.corps.recall", {"corps_id": id})
		if not result.get("ok", false):
			break
		_sent[id] = int(result.get("effective_day", _vm.published_day() + 1))
	_show_recall()


func _reinforce(id: int) -> void:
	var result := _send(&"military.corps.deploy_batch",
		{"corps_ids": PackedInt64Array([id]), "front_id": front})
	if result.get("ok", false):
		_sent[id] = int(result.get("effective_day", _vm.published_day() + 1))
	_show_offers()


func _send(command: StringName, args: Dictionary) -> Dictionary:
	if live_line(_vm, front).is_empty() or not submit.is_valid():
		_say("战线已变化，未下令", Kit.FOE)
		return {}
	var result: Dictionary = submit.call(command, args)
	if result.get("ok", false):
		_say("已下令，次日生效", Kit.MUTED)
		_note.set_meta("waiting", true)
	else:
		_say(String(result.get("message", "没能下达，请重试")), Kit.FOE)
	return result


func rejected(text: String) -> void:
	_order_sent.clear()
	_sent.clear()
	_say("未执行：" + text, Kit.FOE)
	if _vm != null and visible:
		_show_orders()
		_show_offers()
		_show_recall()


func _say(text: String, color: Color) -> void:
	_note.set_meta("waiting", false)
	Kit.say(_note, text, color)
	_note.visible = not text.is_empty()


func _place() -> void:
	if not is_inside_tree():
		return
	reset_size()
	var view := get_viewport_rect().size
	var room := get_parent_control().size if get_parent_control() != null else view
	var at := _anchor + Vector2(28, -size.y * 0.5)
	if at.x + size.x > room.x - MARGIN:
		at.x = _anchor.x - size.x - 28
	position = at.clamp(Vector2(MARGIN, MARGIN), (room - size - Vector2(MARGIN, MARGIN)).max(Vector2(MARGIN, MARGIN)))


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		dismiss()
		get_viewport().set_input_as_handled()
