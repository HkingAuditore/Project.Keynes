extends MilitaryFramePanel

## Send an idle corps to a stretch of enemy border. The player picks the corps
## and the stretch, in the list or on the map; the route is the executor's.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")
const WIDTHS := [170.0, 100.0, 90.0]
const NARROW_WIDTHS := [112.0, 68.0, 56.0]

signal map_requested(cells: PackedInt32Array)
signal departed
var submit: Callable
var _vm: MilitaryViewModel
var _narrow := false
var _corps := 0
var _segment := 0
var _war := 0
var _due := -1
var _options := {}
var _names := {}
var _who := Kit.select(250)
var _map := Kit.button("地图选点")
var _head := Kit.hbox(12)
var _rows := Kit.vbox(2)
var _note := Kit.wrapped("", Kit.BODY, Kit.MUTED)
var _confirm := Kit.button("确认出发", true)


class Offer extends Button:
	var cells: Array[Label] = []
	var supply := Kit.Gauge.new(64)

	func _init() -> void:
		custom_minimum_size.y = maxf(42.0, Kit.TouchUI.units(40.0))
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var line := UIControlParts.h_box_container()
		line.set_anchors_preset(Control.PRESET_FULL_RECT)
		line.offset_left = 12
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_theme_constant_override("separation", 12)
		add_child(line)
		for index in 4:
			var label := Kit.new_label("", Kit.BODY, Kit.INK, "strong" if index == 0 else "body")
			if index < 3: Kit.column(label, WIDTHS[index] - (12.0 if index == 0 else 0.0))
			line.add_child(label)
			cells.append(label)
		line.add_child(supply)

	func mark(on: bool) -> void:
		var style := Kit.paper(Color(Kit.INK, 0.09) if on else Color(Kit.INK, 0.0), 3)
		style.border_color = Kit.INK
		style.border_width_left = 4 if on else 0
		for state in ["normal", "pressed", "disabled", "hover", "hover_pressed"]:
			add_theme_stylebox_override(state, style)

	func apply_narrow(narrow: bool) -> void:
		var line := get_child(0) as HBoxContainer
		line.add_theme_constant_override("separation", 6 if narrow else 12)
		var widths := NARROW_WIDTHS if narrow else WIDTHS
		for index in 3:
			cells[index].custom_minimum_size.x = widths[index] - (12.0 if index == 0 else 0.0)
		cells[3].size_flags_horizontal = Control.SIZE_EXPAND_FILL if narrow else Control.SIZE_FILL
		cells[3].text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if narrow else TextServer.OVERRUN_NO_TRIMMING
		supply.visible = not narrow and not cells[2].text.is_empty()


func _init() -> void:
	super()
	content_margin = Vector4(22, 16, 22, 14)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var main := Kit.vbox(9)
	add_child(main)
	main.add_child(Kit.new_label("开辟新战线", Kit.TITLE, Kit.INK, "title"))
	var who := Kit.flow(10)
	who.add_child(Kit.new_label("派出", Kit.BODY, Kit.MUTED))
	who.add_child(_who)
	who.add_child(_map)
	_who.item_selected.connect(func(index):
		_corps = int(_who.get_item_metadata(index))
		_show())
	Kit.illustrate(_map, &"military.plan.target")
	Kit.illustrate(_confirm, &"military.war.front")
	_map.pressed.connect(func(): map_requested.emit(_all_cells()))
	main.add_child(who)
	main.add_child(Kit.Rule.new())
	for index in 4:
		var label := Kit.new_label(["边境段", "行程", "补给", "守军"][index], Kit.NOTE, Kit.MUTED, "strong")
		if index < 3: Kit.column(label, WIDTHS[index])
		_head.add_child(label)
	main.add_child(_head)
	main.add_child(Kit.scroll(_rows))
	var foot := Kit.hbox(12)
	foot.add_child(_note)
	foot.add_child(_confirm)
	_confirm.pressed.connect(_send)
	main.add_child(foot)
	resized.connect(_layout)
	_layout()


func set_narrow(narrow: bool) -> void:
	_narrow = narrow
	_layout()


func _is_narrow() -> bool:
	return _narrow or (size.x > 0.0 and size.x < 680.0)


func _layout() -> void:
	var narrow := _is_narrow()
	content_margin = Vector4(12, 12, 12, 10) if narrow else Vector4(22, 16, 22, 14)
	_who.custom_minimum_size.x = 170.0 if narrow else 250.0
	_head.add_theme_constant_override("separation", 6 if narrow else 12)
	var widths := NARROW_WIDTHS if narrow else WIDTHS
	for index in 3:
		(_head.get_child(index) as Control).custom_minimum_size.x = widths[index]
	for item in _rows.get_children():
		(item as Offer).apply_narrow(narrow)


func choose_corps(id: int) -> void:
	_corps = id


func refresh(vm: MilitaryViewModel, war: int, corps_names: Dictionary) -> void:
	_vm = vm
	var snap := vm.snapshot()
	if war != _war:
		_war = war
		_segment = 0
	_options.clear()
	for row in snap.get("open_front_options", []):
		if int(row.war_id) == war:
			_options[int(row.segment_id)] = row
	_names = Read.segment_names(vm)
	var idle := Read.idle_corps(snap)
	var entries := {}
	for row in snap.get("corps", []):
		if int(row.id) in idle:
			entries[int(row.id)] = "%s · %s 人" % [corps_names[int(row.id)], Kit.heads(row.actual_heads)]
	if not entries.has(_corps):
		_corps = entries.keys()[0] if not entries.is_empty() else 0
	Kit.options(_who, entries, _corps)
	if _due >= 0 and vm.published_day() >= _due:
		_due = -1
		if _note.get_meta("waiting", false):
			_note.set_meta("waiting", false)
			departed.emit()
	if not _options.has(_segment):
		_segment = 0
	_show()


func _offer(id: int) -> Dictionary:
	for offer in _options.get(id, {}).get("corps", []):
		if int(offer.corps_id) == _corps:
			return offer
	return {}


func _show() -> void:
	var ids := _options.keys()
	var rank := {"ready": 0, "planning": 1, "route": 2}
	ids.sort_custom(func(a, b):
		var x := _offer(a)
		var y := _offer(b)
		var left := [rank.get(x.get("status", "planning"), 1), int(x.get("days", 0)), a]
		var right := [rank.get(y.get("status", "planning"), 1), int(y.get("days", 0)), b]
		return left < right)
	Kit.rows(_rows, ids, func(id: int):
			var item := Offer.new()
			item.pressed.connect(choose.bind(id))
			return item,
		func(item: Offer, id: int):
			var offer := _offer(id)
			var status := String(offer.get("status", "planning"))
			item.disabled = status == "route"
			item.mark(id == _segment)
			var days := "%d 天" % int(offer.get("days", 0)) if status == "ready" else ("无法到达" if status == "route" else "测算中")
			var supply := "%d%%" % roundi(float(offer.supply_bp) / 100.0) if status == "ready" and int(offer.supply_bp) >= 0 else ""
			item.supply.visible = not supply.is_empty()
			if item.supply.visible:
				item.supply.display(float(offer.supply_bp) / 10000.0, Kit.OURS if offer.supply_bp >= 9000 else Kit.WARN)
			var texts := [_names.get(id, "边境"), days, supply, Read.enemy_text(_options[id])]
			for index in 4:
				Kit.say(item.cells[index], texts[index], Kit.MUTED if status == "route" else Kit.INK)
			item.apply_narrow(_is_narrow()))
	_map.disabled = _options.is_empty()
	var picked := _offer(_segment)
	_confirm.disabled = _corps == 0 or _due >= 0 or picked.get("status", "") != "ready"
	if _due >= 0 or _note.get_meta("refused", false):
		return
	if _corps == 0:
		Kit.say(_note, "无空闲军团", Kit.MUTED)
	elif picked.is_empty():
		Kit.say(_note, "", Kit.MUTED)
	elif picked.status == "planning":
		Kit.say(_note, "路线测算中", Kit.MUTED)
	elif picked.status == "route":
		Kit.say(_note, "无可达路线", Kit.MUTED)
	elif picked.status == "ready":
		var men := 0
		for row in _vm.snapshot().get("corps", []):
			if int(row.id) == _corps: men = int(row.actual_heads)
		var lost := roundi(men * float(picked.loss_bp) / 10000.0)
		Kit.say(_note, "途中预计损失 %s 人" % Kit.heads(lost) if lost > 0 else "", Kit.INK)
	else:
		Kit.say(_note, "", Kit.MUTED)


func _all_cells() -> PackedInt32Array:
	var cells := PackedInt32Array()
	for id in ([_segment] if _segment else _options.keys()):
		cells.append_array(_options[id].cells)
	return cells


func choose(id: int) -> void:
	_segment = id
	_note.set_meta("refused", false)
	_show()


## A click on the map picks the whole stretch, never a single cell.
func pick_cell(cell: int) -> bool:
	for id in _options:
		if cell in _options[id].cells and _offer(id).get("status", "") != "route":
			choose(id)
			map_requested.emit(_options[id].cells)
			return true
	return false


func _send() -> void:
	if _confirm.disabled:
		return
	var result: Dictionary = submit.call(&"military.corps.open_front", {"corps_id": _corps, "segment_id": _segment})
	if result.get("ok", false):
		_due = int(result.get("effective_day", _vm.published_day() + 1))
		_note.set_meta("waiting", true)
		Kit.say(_note, "", Kit.MUTED)
		_confirm.disabled = true
	else:
		refused(String(result.get("message", "")))


func rejected(text: String) -> void:
	_due = -1
	refused("未执行：" + text)


func refused(text: String) -> void:
	_note.set_meta("waiting", false)
	_note.set_meta("refused", true)
	Kit.say(_note, text if not text.is_empty() else "没能下达，请重试", Kit.FOE)
