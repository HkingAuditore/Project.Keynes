extends BoxContainer

## Which armies do I have, what do they lack, and does the mix suit the job?
## Reading and editing are separate: the editor replaces the sheet, never adds.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")
const Editor := preload("res://scripts/ui/components/military/military_corps_editor.gd")
const Gear := preload("res://scripts/ui/military_gear_model.gd")
const Meter := preload("res://scripts/ui/components/military/military_strength_meter.gd")
const NEW_CORPS := -1

signal map_requested(id: int)
signal front_requested(id: int)
signal opening_requested(id: int)
var submit: Callable:
	set(value):
		submit = value
		_editor.submit = value
var _vm: MilitaryViewModel
var _selected := 0
var _newest := 0
var _await_new := -1
var _narrow := false
var _due := -1
var _side := Kit.vbox(4)
var _list := UIControlParts.box_container()
var _list_area: ScrollContainer
var _sheet := Kit.sheet()
var _split := Kit.hbox(30)
var _name := Kit.new_label("", Kit.TITLE, Kit.INK, "title")
var _where := Kit.new_label("", Kit.BODY, Kit.OURS, "strong")
var _map := Kit.button("定位")
var _front := Kit.button("派往战线")
var _open := Kit.button("开辟新战线")
var _edit := Kit.button("调整编制", true)
var _meter := Meter.new()
var _stats := Kit.flow(34)
var _fill := Kit.wrapped("", Kit.BODY, Kit.INK)
var _units := Kit.vbox(0)
var _units_area: ScrollContainer
var _fit := Kit.wrapped("", Kit.BODY, Kit.INK, "strong")
var _recent := Kit.vbox(6)
var _recent_rows := Kit.vbox(4)
var _empty := Kit.wrapped("", Kit.BODY, Kit.MUTED)
var _editor := Editor.new()


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_side)
	_side.add_child(Kit.new_label("军团", Kit.TITLE, Kit.INK, "title"))
	_side.add_child(Kit.Rule.new())
	_list.add_theme_constant_override("separation", 4)
	_list_area = Kit.scroll(_list)
	_side.add_child(_list_area)
	add_child(_sheet)
	add_child(_editor)
	_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_empty)
	_sheet.add_child(_split)
	var main := Kit.vbox(10)
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_split.add_child(main)
	var head := Kit.hbox(10)
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(_name)
	head.add_child(_where)
	main.add_child(head)
	main.add_child(_meter)
	main.add_child(_stats)
	main.add_child(_fill)
	main.add_child(Kit.Rule.new())
	_units_area = Kit.scroll(_units)
	main.add_child(_units_area)
	main.add_child(_fit)
	var foot := Kit.flow(10)
	for item in [_map, _front, _open, _edit]:
		foot.add_child(item)
	foot.alignment = FlowContainer.ALIGNMENT_END
	main.add_child(foot)
	_recent.custom_minimum_size.x = 340
	_recent.add_child(Kit.new_label("近 30 天", Kit.BODY, Kit.INK, "strong"))
	_recent.add_child(_recent_rows)
	_split.add_child(_recent)
	Kit.illustrate(_map, &"military.plan.target")
	Kit.illustrate(_front, &"military.war.front")
	_map.pressed.connect(func(): map_requested.emit(_selected))
	_front.pressed.connect(func(): front_requested.emit(_selected))
	_open.pressed.connect(func(): opening_requested.emit(_selected))
	_edit.pressed.connect(func(): edit(_selected))
	_editor.visible = false
	_editor.closed.connect(close_editor)
	_editor.saved.connect(_saved)
	resized.connect(_layout)
	_layout()


func set_narrow(narrow: bool) -> void:
	_narrow = narrow
	_layout()


func _layout() -> void:
	var narrow := _narrow or (size.x > 0.0 and size.x < 760.0)
	vertical = narrow
	_list.vertical = not narrow
	_list_area.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if narrow else ScrollContainer.SCROLL_MODE_DISABLED
	_list_area.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if narrow else ScrollContainer.SCROLL_MODE_AUTO
	_list_area.size_flags_vertical = Control.SIZE_FILL if narrow else Control.SIZE_EXPAND_FILL
	_side.custom_minimum_size.x = 0.0 if narrow else (300.0 if size.x > 1400.0 else 226.0)
	add_theme_constant_override("separation", 10 if narrow else 18)
	for row in _list.get_children():
		row.custom_minimum_size.x = 210.0 if narrow else 0.0
	_sheet.content_margin = Vector4(12, 12, 12, 10) if narrow else Vector4(22, 16, 22, 14)
	_editor.set_narrow(narrow)
	for line in _units.get_children():
		_layout_unit_row(line, narrow)
	_recent.visible = not narrow and size.x > 1250.0
	fit_sheet.call_deferred()


func _layout_unit_row(line: HBoxContainer, narrow: bool) -> void:
	line.add_theme_constant_override("separation", 6 if narrow else 12)
	var name_lbl: Label = line.get_meta("name_lbl")
	name_lbl.custom_minimum_size.x = 76.0 if narrow else 140.0
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL if narrow else Control.SIZE_FILL
	var count_lbl: Label = line.get_meta("count")
	count_lbl.custom_minimum_size.x = 96.0 if narrow else 150.0
	var fill: Control = line.get_meta("fill")
	fill.custom_minimum_size.x = 36.0 if narrow else 60.0


func select(id: int) -> void:
	_selected = id
	_editor.visible = false
	if _vm != null: refresh(_vm)


func edit(id: int) -> void:
	_editor.begin(_vm, maxi(id, 0))
	_editor.visible = true
	refresh(_vm)
	_editor._name.grab_focus.call_deferred()


func close_editor() -> void:
	_editor.visible = false
	refresh(_vm)
	if _edit.is_visible_in_tree(): _edit.grab_focus()


func is_editing() -> bool:
	return _editor.visible


func _saved(id: int, due: int) -> void:
	_due = due
	if not id: _await_new = due
	_editor.visible = false
	refresh(_vm)


func refresh(vm: MilitaryViewModel) -> void:
	_vm = vm
	var snap := vm.snapshot()
	var rows := {}
	for row in snap.get("corps", []): rows[int(row.id)] = row
	if _due >= 0 and vm.published_day() >= _due: _due = -1
	# A new corps gets its number from the executor: show it when it arrives.
	var newest: int = rows.keys().max() if not rows.is_empty() else 0
	if _await_new >= 0 and vm.published_day() >= _await_new:
		if newest > _newest: _selected = newest
		_await_new = -1
	_newest = newest
	if not rows.has(_selected):
		_selected = rows.keys()[0] if not rows.is_empty() else 0
	var names := Read.corps_names(snap)
	var fronts := Read.front_names(vm)
	var creating: bool = _editor.visible and _editor.corps == 0
	var keys := rows.keys()
	keys.append(NEW_CORPS)
	Kit.rows(_list, keys, func(key: int):
			var item := Kit.row()
			item.pressed.connect(func(): edit(0) if key == NEW_CORPS else select(key))
			return item,
		func(item, key: int):
			if key == NEW_CORPS:
				item.show_row("＋ 新建军团", "", Kit.MUTED, creating)
				return
			var status := Read.corps_status(rows[key], fronts)
			var short := int(rows[key].get("unassigned_heads", 0))
			var is_standby := String(rows[key].get("fill_status", "")) == "standby"
			if not is_standby and short * 5 > int(rows[key].target_heads) and not rows[key].closing and status[1] != Kit.FOE:
				status = ["缺员 %s" % Kit.heads(short), Kit.WARN]
			var detail: String = status[0]
			if int(rows[key].get("power_full", 0)) > 0 and not rows[key].closing:
				detail = "战力 %s · %s" % [Kit.heads(rows[key].get("power", 0)), detail]
			item.show_row(names[key], detail, status[1], key == _selected and not creating))
	_layout()
	if _editor.visible: _editor.refresh(vm)
	_sheet.visible = _selected != 0 and not _editor.visible
	_empty.visible = _selected == 0 and not _editor.visible
	if _empty.visible:
		var militia := vm.militia_index()
		_empty.text = "" if _await_new >= 0 else ("先研究「%s」才能组建军团。" % vm.technology_name(vm.unit_unlock_tech(militia))
			if militia >= 0 and not vm.unit_unlocked(militia) and vm.unlocked_unit_count() == 0
			else "尚无军团")
	if _sheet.visible:
		_show_sheet(rows[_selected], names[_selected], fronts, snap)


func _show_sheet(row: Dictionary, name: String, fronts: Dictionary, snap: Dictionary) -> void:
	var closing: bool = row.closing
	_name.text = name
	_name.tooltip_text = name
	var where := Read.corps_status(row, fronts)
	var rally := int(row.get("effective_rally_cell", -1))
	var place := "集结地待定" if rally < 0 else "集结地 %s" % _vm.cell_name(rally)
	Kit.say(_where, "%s · %s" % [where[0], place] if rally >= 0 else where[0], where[1])
	_meter.display(row)
	var stats := [["人数", "%s / %s" % [Kit.heads(row.actual_heads), Kit.heads(row.target_heads)], Kit.INK]]
	for part in [["组织度", "organization_q16"], ["士气", "morale_q16"], ["口粮", "ration_q16"], ["军饷", "pay_ratio_q16"]]:
		var value := int(row.get(part[1], -1))
		# The meter says how much they cost; only the ones that are low are named.
		if value >= 0 and value < 58982 and int(row.actual_heads) > 0:
			stats.append([part[0], Kit.percent(value), Kit.FOE if value < 32768 else Kit.WARN])
	if int(row.get("quota_daily_cost", -1)) >= 0:
		stats.append(["满编日军费", MilitaryViewModel._money_text(row.quota_daily_cost), Kit.INK])
	var icons := {"人数":"military.unit.legionary", "组织度":"military.army.organization", "士气":"military.army.morale", "口粮":"military.supply.ration", "军饷":"military.army.pay", "满编日军费":"military.ledger.wage"}
	Kit.rows(_stats, range(stats.size()), func(_key): return Kit.metric("military.unit.legionary", ""),
		func(block, index: int):
			var caption: String = stats[index][0]
			block.tooltip_text = caption
			block.get_child(0).set_icon(icons[caption])
			Kit.say(block.get_child(1), stats[index][1], stats[index][2]))
	var progress := PackedStringArray()
	for part in [["training_heads", "训练中"], ["ready_heads", "完训待入伍"], ["frozen_heads", "敌占暂停"], ["unscheduled_heads", "未安排"]]:
		var seats := int(row.get(part[0], 0))
		if seats > 0:
			progress.append("%s %s" % [part[1], Kit.heads(seats)])
	Kit.say(_fill, "" if _due >= 0 else ("解散中，%s 人正在返回集结地" % Kit.heads(int(row.actual_heads) + int(row.incoming_heads))
		if closing else (Read.fill_text(row) if progress.is_empty() else " · ".join(progress))), Kit.INK)
	_fill.visible = not _fill.text.is_empty()
	var quota := {}
	var held := {}
	var pairs: PackedInt32Array = row.get("int_pairs", PackedInt32Array())
	var troop_types: int = _vm.catalog().get("units", []).size()
	var mix := {}
	for i in range(0, pairs.size(), 2):
		if pairs[i] >= troop_types: mix[pairs[i] - troop_types] = pairs[i + 1]
		else: quota[pairs[i]] = pairs[i + 1]
	var actual = row.get("actual_pairs", PackedInt64Array())
	for i in range(0, actual.size(), 2): held[int(actual[i])] = int(actual[i + 1])
	var units := quota.keys()
	for unit in held:
		if not quota.has(unit): units.append(unit)
	units.sort()
	var is_standby := String(row.get("fill_status", "")) == "standby"
	Kit.rows(_units, units, _make_unit, func(line: Control, unit: int):
		var have := int(held.get(unit, 0))
		var want := int(quota.get(unit, 0))
		line.get_meta("fill").display(float(have) / maxi(1, want), Kit.OURS if have else Kit.FOE)
		Kit.say(line.get_meta("count"), "%s / %s 人" % [Kit.heads(have), Kit.heads(want)],
			Kit.MUTED if is_standby else (Kit.FOE if have == 0 and want > 0 else Kit.INK)))
	_fit.text = _equipment_text(mix, row.get("gear_held", PackedInt32Array()))
	_fit.visible = not _fit.text.is_empty()
	var recent := [["补员到达", "%s 人" % Kit.heads(row.get("arrived_30", 0)), Kit.INK],
		["战损", "%s 人" % Kit.heads(row.get("losses_30", 0)), Kit.FOE if int(row.get("losses_30", 0)) else Kit.INK],
		["实付军饷", MilitaryViewModel._money_text(row.get("paid_payroll_30", 0)), Kit.INK]]
	Kit.rows(_recent_rows, range(recent.size()), func(_key): return Kit.pair(),
		func(pair, index: int): pair.show_pair(recent[index][0], recent[index][1], recent[index][2]))
	var war: bool = not snap.get("wars", []).is_empty()
	var idle: bool = _selected in Read.idle_corps(snap)
	_map.disabled = row.get("army_handles", []).is_empty()
	_map.tooltip_text = "还没有兵员到位" if _map.disabled else ""
	_front.visible = war and not closing and snap.get("fronts", []).any(func(line): return line.active)
	_front.text = "调整战线" if int(row.get("front_id", 0)) else "派往战线"
	_open.visible = war and idle and Read.open_front_block(snap).is_empty()
	_edit.visible = not closing
	fit_sheet.call_deferred()


## The corps' mix, with how much of each piece is actually in hand.
func _equipment_text(mix: Dictionary, held: PackedInt32Array) -> String:
	var ready := {}
	for i in range(0, held.size(), 2): ready[held[i]] = held[i + 1]
	var parts := PackedStringArray()
	for index in mix:
		var text := "%s %d%%" % [Gear.title(_vm, index), int(mix[index]) / 100]
		if ready.has(index) and int(ready[index]) < 65536:
			text += "（到位 %d%%）" % floori(int(ready[index]) * 100.0 / 65536.0)
		parts.append(text)
	# Entries outside the ordered mix are old pieces still serving.
	for index in ready:
		if not mix.has(index):
			parts.append("旧%s顶替 %d%%" % [Gear.title(_vm, index), floori(int(ready[index]) * 100.0 / 65536.0)])
	return "装备：" + " · ".join(parts) if not parts.is_empty() else ""


## Wrapped text only knows its height once it has a width.
func fit_sheet() -> void:
	if _sheet.is_visible_in_tree() and not vertical:
		Kit.hug(_sheet, size.y, Kit.hidden_height(_units_area))
	else:
		_sheet.custom_minimum_size.y = 0.0
		_sheet.size_flags_vertical = Control.SIZE_EXPAND_FILL


func _make_unit(unit: int) -> Control:
	var line := Kit.hbox(12)
	line.custom_minimum_size.y = 38
	line.add_child(MilitaryPaperStyle.sticker(String(_vm.unit_icon(unit)), 34))
	var name_lbl := Kit.column(Kit.new_label(_vm.unit_name(unit), Kit.BODY, Kit.INK, "strong"), 140)
	line.add_child(name_lbl)
	line.set_meta("name_lbl", name_lbl)
	var count := Kit.column(Kit.new_label("", Kit.BODY, Kit.INK), 150)
	line.add_child(count)
	line.set_meta("count", count)
	var fill := Kit.Gauge.new()
	line.add_child(fill)
	line.set_meta("fill", fill)
	line.add_child(Kit.new_label(Read.ROLES[_vm.class_of(unit)], Kit.BODY, Kit.MUTED))
	_layout_unit_row(line, _narrow or (size.x > 0.0 and size.x < 760.0))
	return line


func rejected(text: String) -> void:
	_due = -1
	_await_new = -1
	Kit.say(_fill, "未执行：" + text, Kit.FOE)
	_fill.visible = true


func back() -> bool:
	if not _editor.visible:
		return false
	close_editor()
	return true
