extends MilitaryFramePanel

## Edits one establishment. The draft is the page's own until it is saved, so a
## daily refresh never touches it. Every step shows men, money and time at once.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")
const HeadcountBar := preload("res://scripts/ui/components/military/military_headcount_bar.gd")
const Gear := preload("res://scripts/ui/military_gear_model.gd")
const SHARE_STEP := 1000
const GEAR_KEY := 1000
const HEAD_KEY := 2000  # + slot; the troop heading follows the three slots
const TROOP_HEAD := HEAD_KEY + 3
const HANDLING_TIPS := [
	"简单装备：操作门槛低，民兵也能发挥大部分战力",
	"复杂装备：需要一定训练才能充分发挥战力",
	"精密装备：需职业常备军才能发挥全部战力",
]


class ComplexityGauge extends Control:
	var level := 0:
		set(value):
			var clamped := clampi(value, 0, 2)
			if level == clamped: return
			level = clamped
			queue_redraw()

	func _init() -> void:
		custom_minimum_size = Vector2(20, 14)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _draw() -> void:
		var active := level + 1
		var fill := Kit.OURS if level == 0 else (Kit.WARN if level == 1 else Kit.FOE)
		var empty := Color(Kit.MUTED, 0.25)
		var heights := [5.0, 9.0, 13.0]
		var w := 4.0
		var gap := 2.5
		var base_y := size.y - 1.0
		for i in 3:
			var h: float = heights[i]
			var rect := Rect2(i * (w + gap), base_y - h, w, h)
			draw_rect(rect, fill if i < active else empty, true)

signal rally_requested

const RALLY_LOST := "集结地已失效，请重新选点或跟随首都。"
signal closed
signal saved(id: int, due: int)
var submit: Callable
var corps := 0
var _vm: MilitaryViewModel
var _heads := 0
var _quota: Dictionary:
	get:
		return {_service: _heads} if _service >= 0 and _heads > 0 else {}
var _before := {}   # unit -> heads already saved
var _ceiling := {}  # unit -> most a retired unit type may keep
var _mix := {}      # equipment -> share of the body in basis points
var _mix_before := {}
var _confirm := &""
var _services := ButtonGroup.new()
var _service := -1
var _title := Kit.new_label("", Kit.TITLE, Kit.INK, "title")
var _name := UIControlParts.line_edit()
var _priority := Kit.select(100)
var _rally := Kit.button("地图选点")
var _capital := Kit.button("跟随首都")
var _rally_cell := -1
var _rows := Kit.vbox(0)
var _total := HeadcountBar.new()
var _all_box := UIControlParts.box_container()
var _heads_row := Kit.hbox(8)
var _rally_row := Kit.hbox(8)
var _foot := Kit.hbox(12)
var _narrow := false
var _facts := Kit.wrapped("", Kit.BODY, Kit.INK, "strong")
var _gear := Kit.wrapped("", Kit.BODY, Kit.WARN)
var _note := Kit.wrapped("", Kit.BODY, Kit.FOE)
var _more := Kit.button("更多")
var _extra := Kit.flow(8)
var _template := Kit.select(180)
var _copy := Kit.button("复制成新军团")
var _keep := Kit.button("存为模板")
var _drop_template := Kit.button("删除模板")
var _disband := Kit.button("解散军团")
var _cancel := Kit.button("取消")
var _save := Kit.button("保存编制", true)


func _init() -> void:
	super()
	content_margin = Vector4(22, 16, 22, 14)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var main := Kit.vbox(8)
	add_child(main)
	var head := Kit.flow(10)
	head.add_child(_title)
	_name.custom_minimum_size = Vector2(230, 38)
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.max_length = 48
	_name.placeholder_text = "军团名称"
	_name.add_theme_font_size_override("font_size", Kit.BODY)
	head.add_child(_name)
	head.add_child(Kit.new_label("补员", Kit.BODY, Kit.MUTED))
	Kit.options(_priority, {0: "靠后", 1: "普通", 2: "优先"}, 1)
	head.add_child(_priority)
	main.add_child(head)
	main.add_child(Kit.Rule.new())
	_all_box.add_theme_constant_override("separation", 10)
	_heads_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_heads_row.add_child(Kit.new_label("编制人数", Kit.BODY, Kit.MUTED))
	_heads_row.add_child(_total)
	_rally_row.add_child(Kit.new_label("集结地", Kit.BODY, Kit.MUTED))
	_rally.custom_minimum_size.x = 140
	_rally.clip_text = true
	_rally.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_rally.pressed.connect(rally_requested.emit)
	_capital.pressed.connect(func(): set_rally(-1))
	_rally_row.add_child(_rally)
	_rally_row.add_child(_capital)
	_all_box.add_child(_heads_row)
	_all_box.add_child(_rally_row)
	main.add_child(_all_box)
	main.add_child(Kit.scroll(_rows))
	main.add_child(Kit.Rule.new())
	main.add_child(_facts)
	main.add_child(_gear)
	main.add_child(_note)
	main.add_child(_extra)
	_extra.visible = false
	_extra.add_child(_template)
	for item in [_drop_template, _copy, _keep, _disband]:
		_extra.add_child(item)
	_disband.add_theme_color_override("font_color", Kit.FOE)
	_more.toggle_mode = true
	_foot.add_child(_more)
	_foot.add_child(Kit.gap())
	_foot.add_child(_cancel)
	_foot.add_child(_save)
	main.add_child(_foot)
	resized.connect(_layout)
	_layout()
	_more.toggled.connect(func(on):
		_extra.visible = on
		_confirm = &""
		_show())
	_total.value_changed.connect(_set_heads)
	_template.item_selected.connect(_load_template)
	_copy.pressed.connect(func():
		var name := _name.text
		var mix := _mix.duplicate()
		begin(_vm, 0, {} if _ceiling.has(_service) else _quota)
		for index in mix:
			if Gear.unlocked(_vm, index): _mix[index] = mix[index]
		_show()
		_name.text = name.left(46) + "·二" if not name.is_empty() else "")
	_keep.pressed.connect(func(): _write(&"military.corps.template", 0))
	_drop_template.pressed.connect(func(): _twice(&"template", func():
		_write(&"military.corps.remove", int(Kit.chosen(_template)))))
	_disband.pressed.connect(func(): _twice(&"disband", func(): _write(&"military.corps.remove", corps)))
	_cancel.pressed.connect(func(): closed.emit())
	_save.pressed.connect(func(): _write(&"military.corps.edit" if corps else &"military.corps.create", corps))


func begin(vm: MilitaryViewModel, id: int, quota := {}) -> void:
	_vm = vm
	corps = id
	_service = -1
	_heads = 0
	for unit in quota:
		_service = unit
		_heads = quota[unit]
	_before.clear()
	_ceiling.clear()
	_mix.clear()
	_mix_before.clear()
	_confirm = &""
	_more.button_pressed = false
	_name.text = ""
	_priority.select(1)
	_rally_cell = -1
	_note.text = ""
	for row in vm.snapshot().get("corps", []):
		if int(row.id) != id: continue
		_name.text = row.get("name", "")
		_priority.select(int(row.get("priority", 1)))
		_rally_cell = int(row.get("rally_cell", -1))
		var pairs: PackedInt32Array = row.get("int_pairs", PackedInt32Array())
		var units: int = vm.catalog().get("units", []).size()
		for i in range(0, pairs.size(), 2):
			if pairs[i] >= units:
				_mix[pairs[i] - units] = pairs[i + 1]
				_mix_before[pairs[i] - units] = pairs[i + 1]
				continue
			_service = pairs[i]
			_heads = pairs[i + 1]
			_before[pairs[i]] = pairs[i + 1]
			if not vm.unit_unlocked(pairs[i]): _ceiling[pairs[i]] = pairs[i + 1]
	_select_default_service()
	_title.text = "调整编制" if id else "新建军团"
	_save.text = "保存编制" if id else "建立军团"
	_disband.visible = id != 0
	_copy.visible = id != 0
	_show()


## The corps may vanish while its editor is open; nothing else may change here.
func refresh(vm: MilitaryViewModel) -> void:
	_vm = vm
	if corps and not vm.snapshot().get("corps", []).any(func(row): return int(row.id) == corps and not row.closing):
		closed.emit()
		return
	_show()


func _units() -> Array:
	var units := []
	for index in _vm.catalog().get("units", []).size():
		if _vm.unit_unlocked(index) or index == _service or _ceiling.has(index):
			units.append(index)
	# Militia first; what the country can no longer raise at the end.
	units.sort_custom(func(a, b):
		var key := func(unit): return [int(not _vm.unit_unlocked(unit)), int(not _vm.is_militia(unit)), unit]
		return key.call(a) < key.call(b))
	return units


## Show the military gate for known goods, including equipment still in use.
func _keys() -> Array:
	var keys: Array = [TROOP_HEAD]
	keys.append_array(_units())
	for slot in Gear.SLOTS.size():
		var pieces := []
		for index in Gear.rows(_vm).size():
			if int(Gear.row(_vm, index).slot) != slot: continue
			if Gear.unlocked(_vm, index) or _mix.has(index) or Gear.good_unlocked(_vm, index):
				pieces.append(GEAR_KEY + index)
		if not pieces.is_empty():
			keys.append(HEAD_KEY + slot)
			keys.append_array(pieces)
	return keys


func _used(slot: int) -> int:
	var total := 0
	for index in _mix:
		if int(Gear.row(_vm, index).get("slot", -1)) == slot: total += int(_mix[index])
	return total


func _show_head(line: Control, key: int) -> void:
	var title := "兵役体制"
	var note := "全团统一，影响占岗、组织度、军饷与装备熟练度"
	if key != TROOP_HEAD:
		var slot := key - HEAD_KEY
		title = Gear.SLOTS[slot]
		var free := 10000 - _used(slot)
		note = "%s %d%%" % [Gear.SLOT_REST[slot], free / 100]
		if slot == 2: note += " · 实际配备达到 90% 才能加速"
		if free == 0: note += " · 配比已满，先调低其他装备"
	(line.get_meta("title") as Label).text = title
	(line.get_meta("note") as Label).text = note


func _show_unit(line: Control, unit: int) -> void:
	var facts := _vm.unit_facts(unit)
	var row := _vm.unit_row(unit)
	var is_militia := bool(facts.militia)
	var is_conscript := (not is_militia) and bool(row.get("mobilized", false))
	var service_note := "平时 0% / 战时 100% · 组织度上限 60%" if is_militia else (
		"平时 50% / 战时 100% · 组织度上限 80%" if is_conscript else "常驻 100% · 组织度上限 100%")
	var training := "免训练" if is_militia or int(facts.training_days) <= 0 else "练成 %d 天" % int(facts.training_days)
	var first := "%s · %s · %d%% 军饷" % [service_note, training, roundi(float(row.get("wage_q16", Gear.Q16)) / Gear.Q16 * 100.0)]
	var choice: CheckBox = line.get_meta("choice")
	choice.button_pressed = unit == _service
	choice.disabled = not facts.unlocked and _heads > int(_ceiling.get(unit, 0))
	choice.tooltip_text = first
	var note := ("民兵" if is_militia else ("征召" if is_conscript else "常备")) if facts.unlocked else "已淘汰"
	var values := ["%d%%" % (60 if is_militia else (80 if is_conscript else 100)), "%d 天" % int(facts.training_days), "%d%%" % roundi(float(row.get("wage_q16", Gear.Q16)) / Gear.Q16 * 100.0)]
	for i in values.size(): line.get_meta("rates")[i].get_child(1).text = values[i]
	Kit.say(line.get_meta("stats"), note, Kit.INK if facts.unlocked else Kit.MUTED)


func _show_gear(line: Control, index: int) -> void:
	var gear := Gear.row(_vm, index)
	var slot := int(gear.slot)
	var share := int(_mix.get(index, 0))
	var locked := not Gear.unlocked(_vm, index)
	var handling := clampi(int(gear.get("complexity", 0)), 0, HANDLING_TIPS.size() - 1)
	var qty := Gear.need_count(_heads, share, gear)
	var need := "需 %s 件" % UITokens.format_compact_number_cn(qty, 0)
	(line.get_meta("stats") as Label).text = Gear.describe(_vm, index)
	if locked:
		Kit.say(line.get_meta("kind"), "配发需要：" + _vm.technology_name(gear.tech), Kit.WARN)
	else:
		Kit.say(line.get_meta("kind"), need, Kit.INK if qty > 0 else Kit.MUTED)
	var gauge: ComplexityGauge = line.get_meta("gauge")
	gauge.level = handling
	gauge.tooltip_text = HANDLING_TIPS[handling]
	(line.get_meta("count") as Label).text = "%d%%" % (share / 100)
	(line.get_meta("minus") as Button).disabled = share <= 0
	(line.get_meta("plus") as Button).disabled = locked or _used(slot) >= 10000
	var delta := (share - int(_mix_before.get(index, 0))) / 100
	Kit.say(line.get_meta("delta"), "" if delta == 0 else "%+d%%" % delta, Kit.OURS if delta > 0 else Kit.WARN)


func rally_cells() -> PackedInt32Array:
	return _vm.snapshot().get("rally_cells", PackedInt32Array())


func rally_focus() -> int:
	if _rally_cell >= 0:
		return _rally_cell if rally_valid() else -1
	for row in _vm.snapshot().get("corps", []):
		if int(row.id) == corps and int(row.get("rally_cell", -1)) < 0:
			return int(row.get("effective_rally_cell", -1))
	return -1


func set_rally(cell: int) -> void:
	_rally_cell = cell
	_confirm = &""
	_note.text = ""
	_show()


func rally_valid() -> bool:
	return _rally_cell == -1 or _rally_cell in rally_cells()


func _show() -> void:
	Kit.rows(_rows, _keys(), _make_row, func(line: Control, key: int):
		if key >= HEAD_KEY: _show_head(line, key)
		elif key >= GEAR_KEY: _show_gear(line, key - GEAR_KEY)
		else: _show_unit(line, key))
	var total := _heads
	var was := 0
	for unit in _before: was += int(_before[unit])
	var snap := _vm.snapshot()
	var row := {}
	var others := 0
	for item in snap.get("corps", []):
		if int(item.id) == corps: row = item
		elif not item.closing: others += int(item.target_heads)
	var actual := int(row.get("actual_heads", 0))
	var soldiers := int(snap.get("soldiers_total", 0))
	var cost := int(snap.get("per_soldier_cost", 0))
	_total.set_value_no_signal(total)
	_total.set_context(actual, maxi(actual, soldiers - others) if soldiers > 0 else -1)
	var parts := PackedStringArray(["满编 %s 人" % Kit.heads(total) + (" (%+d)" % (total - was) if total != was and corps else "")])
	if cost > 0:
		parts.append("每日军费 %s" % MilitaryViewModel._money_text(total * cost) +
			(" (%s)" % Kit.signed(MilitaryViewModel.money((total - was) * cost), 1) if total != was and corps else ""))
	if total > int(_before.get(_service, 0)):
		var facts := _vm.unit_facts(_service)
		if not facts.militia and int(facts.training_days) > 0:
			parts.append("新兵约 %d 天练成" % int(facts.training_days))
	_facts.text = " · ".join(parts)
	var preview := Gear.preview(_vm, _quota, _mix)
	var lines := PackedStringArray()
	if preview.short_of_transport: lines.append("火器缺少装甲战车运载，行军减慢三成")
	var need := PackedStringArray()
	for index in preview.need:
		need.append("%s %s" % [Gear.title(_vm, index), UITokens.format_compact_number_cn(preview.need[index], 0)])
	if not need.is_empty(): lines.append("需配：" + "、".join(need))
	_gear.visible = total > 0 and not lines.is_empty()
	Kit.say(_gear, "\n".join(lines), Kit.WARN if preview.short_of_transport else Kit.INK)
	var automatic := _rally_cell == -1
	var place := "跟随首都" if automatic else _vm.cell_name(_rally_cell)
	_rally.disabled = rally_cells().is_empty()
	_rally.text = "地图选点" if automatic else ("改选 · " + place if rally_valid() else "集结地已失效")
	_rally.tooltip_text = ("暂无可选聚落" if _rally.disabled else "在地图上选择集结地") + "\n当前：" + place + "\n用于新建、重建和复员，不移动现役军团。"
	Kit.choose(_capital, automatic)
	_capital.disabled = automatic
	_save.disabled = not rally_valid() or total <= 0 or (corps != 0 and not _changed())
	_keep.disabled = total <= 0 or _ceiling.has(_service)
	var stored := {}
	for item in snap.get("corps_templates", []):
		stored[int(item.id)] = "模板 · " + (item.name if not String(item.name).is_empty() else "第 %d 号" % item.id)
	_template.visible = not stored.is_empty()
	_drop_template.visible = _template.visible and _template.selected >= 0
	Kit.options(_template, stored, Kit.chosen(_template))
	if _template.selected < 0: _template.text = "套用模板"
	_disband.text = "确认解散" if _confirm == &"disband" else "解散军团"
	_drop_template.text = "确认删除" if _confirm == &"template" else "删除模板"
	if _confirm == &"disband":
		Kit.say(_note, "解散后 %s 人返驻" % Kit.heads(actual), Kit.WARN)
	_note.visible = not _note.text.is_empty()
	_layout()


func set_narrow(narrow: bool) -> void:
	_narrow = narrow
	_layout()


func _is_narrow() -> bool:
	return _narrow or (size.x > 0.0 and size.x < 700.0)


func _layout() -> void:
	var narrow := _is_narrow()
	content_margin = Vector4(12, 12, 12, 10) if narrow else Vector4(22, 16, 22, 14)
	_name.custom_minimum_size.x = 150.0 if narrow else 230.0
	_all_box.vertical = narrow
	_all_box.add_theme_constant_override("separation", 6 if narrow else 10)
	_rally.custom_minimum_size.x = 110.0 if narrow else 140.0
	_capital.custom_minimum_size.x = 84.0 if narrow else 96.0
	_foot.add_theme_constant_override("separation", 8 if narrow else 12)
	for btn in [_more, _cancel, _save]:
		btn.custom_minimum_size.x = 76.0 if narrow else 96.0
	for line in _rows.get_children():
		_layout_row(line, narrow)


func _layout_row(line: Control, narrow: bool) -> void:
	if line.has_meta("rates"):
		(line as BoxContainer).vertical = narrow
		(line as BoxContainer).add_theme_constant_override("separation", 4 if narrow else 10)
		var rates_box: HBoxContainer = line.get_meta("rates_box")
		rates_box.add_theme_constant_override("separation", 8 if narrow else 10)
		for metric in line.get_meta("rates"):
			metric.custom_minimum_size.x = 0.0 if narrow else 88.0
	elif line.has_meta("controls"):
		(line as BoxContainer).vertical = narrow
		(line as BoxContainer).add_theme_constant_override("separation", 4 if narrow else 10)
		var name_lbl: Label = line.get_meta("name_lbl")
		name_lbl.custom_minimum_size.x = 72.0 if narrow else 100.0
		var facts: VBoxContainer = line.get_meta("facts_box")
		facts.custom_minimum_size.x = 0.0 if narrow else 220.0
		facts.size_flags_horizontal = Control.SIZE_EXPAND_FILL if narrow else Control.SIZE_FILL
		var count_lbl: Label = line.get_meta("count")
		count_lbl.custom_minimum_size.x = 64.0 if narrow else 96.0
		var controls: HBoxContainer = line.get_meta("controls")
		controls.alignment = BoxContainer.ALIGNMENT_END if narrow else BoxContainer.ALIGNMENT_BEGIN


func _changed() -> bool:
	for row in _vm.snapshot().get("corps", []):
		if int(row.id) == corps:
			return row.get("rally_cell", -1) != _rally_cell or row.int_pairs != _pairs() or row.name != _name.text.strip_edges() or int(row.priority) != _priority.selected
	return false


func _make_row(key: int) -> Control:
	if key >= HEAD_KEY: return _make_head()
	return _make_gear(key - GEAR_KEY) if key >= GEAR_KEY else _make_unit(key)


func _make_head() -> Control:
	var line := Kit.hbox(10)
	line.custom_minimum_size.y = 32
	var title := Kit.new_label("", Kit.BODY, Kit.INK, "title")
	var note := Kit.wrapped("", Kit.NOTE, Kit.MUTED)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(title)
	line.add_child(note)
	line.set_meta("title", title)
	line.set_meta("note", note)
	return line


## Equipment icon, name and two lines of numbers.
func _make_line(icon: StringName, title: String) -> BoxContainer:
	var line := UIControlParts.box_container()
	line.add_theme_constant_override("separation", 10)
	line.custom_minimum_size.y = 52
	var info := Kit.hbox(8)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sticker := MilitaryPaperStyle.sticker(String(icon), 34)
	info.add_child(sticker)
	var name := Kit.column(Kit.new_label(title, Kit.BODY, Kit.INK, "strong"), 100)
	name.tooltip_text = name.text
	info.add_child(name)
	var stats := Kit.wrapped("", Kit.NOTE, Kit.INK)
	var sub := Kit.hbox(8)
	var kind := Kit.new_label("", Kit.NOTE, Kit.MUTED)
	sub.add_child(kind)
	var facts := Kit.vbox(0)
	facts.alignment = BoxContainer.ALIGNMENT_CENTER
	facts.add_child(stats)
	facts.add_child(sub)
	facts.custom_minimum_size.x = 220
	info.add_child(facts)
	line.add_child(info)
	line.set_meta("name_lbl", name)
	line.set_meta("facts_box", facts)
	line.set_meta("stats", stats)
	line.set_meta("sub", sub)
	line.set_meta("kind", kind)
	return line


func _make_gear(index: int) -> Control:
	var line := _make_line(Gear.icon(_vm, index), Gear.title(_vm, index))
	var gauge := ComplexityGauge.new()
	(line.get_meta("sub") as HBoxContainer).add_child(gauge)
	line.set_meta("gauge", gauge)
	var controls := Kit.hbox(6)
	var minus := Kit.button("－")
	var plus := Kit.button("＋")
	var count := Kit.new_label("", Kit.VALUE, Kit.INK, "strong")
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count.custom_minimum_size.x = 96
	for step in [[minus, -1], [plus, 1]]:
		step[0].custom_minimum_size.x = maxf(42.0, Kit.TouchUI.units(40.0))
		step[0].pressed.connect(func(): _share(index, step[1] * SHARE_STEP *
			(5 if Input.is_key_pressed(KEY_SHIFT) else 1)))
	controls.add_child(minus)
	controls.add_child(count)
	controls.add_child(plus)
	var delta := Kit.new_label("", Kit.BODY, Kit.OURS, "strong")
	controls.add_child(delta)
	line.add_child(controls)
	line.set_meta("controls", controls)
	for part in {"minus": minus, "plus": plus, "count": count, "delta": delta}.keys():
		line.set_meta(part, {"minus": minus, "plus": plus, "count": count, "delta": delta}[part])
	_layout_row(line, _is_narrow())
	return line


func _share(index: int, change: int) -> void:
	var share := int(_mix.get(index, 0))
	var free := 10000 - _used(int(Gear.row(_vm, index).slot))
	var next := clampi(share + change, 0, share + free)
	if next > share and not Gear.unlocked(_vm, index): return
	if next > 0: _mix[index] = next
	else: _mix.erase(index)
	_confirm = &""
	_note.text = ""
	_show()


func _make_unit(unit: int) -> Control:
	var line := UIControlParts.box_container()
	line.add_theme_constant_override("separation", 10)
	var top := Kit.hbox(8)
	top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var choice := UIControlParts.check_box()
	choice.button_group = _services
	choice.text = _vm.unit_name(unit)
	choice.custom_minimum_size = Vector2(122, maxf(42, Kit.TouchUI.units(40)))
	choice.add_theme_font_size_override("font_size", Kit.BODY)
	choice.add_theme_font_override("font", UITokens.UI_FONT_BOLD)
	choice.pressed.connect(func(): _set_unit(unit, _heads))
	var stats := Kit.wrapped("", Kit.NOTE, Kit.INK)
	stats.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(MilitaryPaperStyle.sticker(String(_vm.unit_icon(unit)), 34))
	top.add_child(choice)
	top.add_child(stats)
	line.add_child(top)
	var rates_box := Kit.hbox(10)
	var rates := []
	for spec in [["military.army.organization", "组织度上限"], ["military.plan.training", "训练时间"], ["military.army.pay", "军饷"]]:
		var metric := Kit.metric(spec[0], spec[1], 88)
		rates_box.add_child(metric)
		rates.append(metric)
	line.add_child(rates_box)
	line.set_meta("rates_box", rates_box)
	line.set_meta("rates", rates)
	line.set_meta("unit", unit)
	line.set_meta("choice", choice)
	line.set_meta("stats", stats)
	_layout_row(line, _is_narrow())
	return line


func _select_default_service() -> void:
	if _service >= 0: return
	for unit in _units():
		if _vm.unit_unlocked(unit):
			_service = unit
			break


func _set_heads(value: float) -> void:
	_set_unit(_service, int(value))


func _set_unit(unit: int, heads: int) -> void:
	if unit < 0:
		_total.set_value_no_signal(0)
		return
	_service = unit
	_heads = clampi(heads, 0, int(_ceiling.get(unit, 2147483647)))
	_confirm = &""
	_note.text = ""
	_show()


func _load_template(index: int) -> void:
	var id := int(_template.get_item_metadata(index))
	var units: int = _vm.catalog().get("units", []).size()
	for row in _vm.snapshot().get("corps_templates", []):
		if int(row.id) != id: continue
		_service = -1
		_heads = 0
		_mix.clear()
		for i in range(0, row.int_pairs.size(), 2):
			var code := int(row.int_pairs[i])
			if code >= units:
				if Gear.unlocked(_vm, code - units): _mix[code - units] = row.int_pairs[i + 1]
			elif _vm.unit_unlocked(code):
				_service = code
				_heads = row.int_pairs[i + 1]
		_select_default_service()
	_show()


func _pairs() -> PackedInt32Array:
	var out := PackedInt32Array()
	if _service >= 0 and _heads > 0:
		out.append(_service)
		out.append(_heads)
	var pieces := _mix.keys()
	pieces.sort()
	for index in pieces:
		out.append(_vm.catalog().get("units", []).size() + index)
		out.append(_mix[index])
	return out


func _twice(what: StringName, action: Callable) -> void:
	if _confirm == what:
		_confirm = &""
		action.call()
	else:
		_confirm = what
		_show()


func _write(op: StringName, id: int) -> void:
	if op in [&"military.corps.create", &"military.corps.edit"] and not rally_valid():
		rejected(RALLY_LOST)
		return
	var result: Dictionary = submit.call(op, {"other": id, "name": _name.text.strip_edges(), "priority": _priority.selected,
		"rally_cell": _rally_cell if op in [&"military.corps.create", &"military.corps.edit"] else -1,
		"int_pairs": _pairs()})
	if not result.get("ok", false):
		rejected(String(result.get("message", "")))
		return
	var due := int(result.get("effective_day", _vm.published_day() + 1))
	if op == &"military.corps.template" or (op == &"military.corps.remove" and id != corps):
		Kit.say(_note, "", Kit.MUTED)
		_note.visible = false
	else:
		saved.emit(corps, due)


func rejected(text: String) -> void:
	# The rally button itself shows the error and clears it on recovery.
	if text == RALLY_LOST and not rally_valid():
		return
	Kit.say(_note, "未执行：" + text if not text.is_empty() else "没能保存，请重试", Kit.FOE)
	_note.visible = true
