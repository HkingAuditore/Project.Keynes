extends MilitaryFramePanel

## Edits one establishment. The draft is the page's own until it is saved, so a
## daily refresh never touches it. Every step shows men, money and time at once.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")
const HeadcountBar := preload("res://scripts/ui/components/military/military_headcount_bar.gd")

signal closed
signal saved(id: int, due: int)
var submit: Callable
var corps := 0
var _vm: MilitaryViewModel
var _quota := {}    # unit -> heads in the draft
var _before := {}   # unit -> heads already saved
var _ceiling := {}  # unit -> most a retired unit type may keep
var _confirm := &""
var _scaling := false
var _title := Kit.new_label("", Kit.TITLE, Kit.INK, "title")
var _name := UIControlParts.line_edit()
var _priority := Kit.select(100)
var _rows := Kit.vbox(0)
var _total := HeadcountBar.new()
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
	_name.max_length = 48
	_name.placeholder_text = "军团名称"
	_name.add_theme_font_size_override("font_size", Kit.BODY)
	head.add_child(_name)
	head.add_child(Kit.new_label("补员", Kit.BODY, Kit.MUTED))
	Kit.options(_priority, {0: "靠后", 1: "普通", 2: "优先"}, 1)
	head.add_child(_priority)
	main.add_child(head)
	main.add_child(Kit.Rule.new())
	main.add_child(Kit.scroll(_rows))
	main.add_child(Kit.Rule.new())
	var all := Kit.hbox(10)
	all.add_child(Kit.new_label("总人数", Kit.BODY, Kit.MUTED))
	all.add_child(_total)
	main.add_child(all)
	main.add_child(_facts)
	main.add_child(_gear)
	main.add_child(_note)
	main.add_child(_extra)
	_extra.visible = false
	_extra.add_child(_template)
	for item in [_drop_template, _copy, _keep, _disband]:
		_extra.add_child(item)
	_disband.add_theme_color_override("font_color", Kit.FOE)
	var foot := Kit.hbox(12)
	_more.toggle_mode = true
	foot.add_child(_more)
	foot.add_child(Kit.gap())
	foot.add_child(_cancel)
	foot.add_child(_save)
	main.add_child(foot)
	_more.toggled.connect(func(on):
		_extra.visible = on
		_confirm = &""
		_show())
	_total.value_changed.connect(_scale)
	_template.item_selected.connect(_load_template)
	_copy.pressed.connect(func():
		var name := _name.text
		begin(_vm, 0, _clean(false))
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
	_quota = quota.duplicate()
	_before.clear()
	_ceiling.clear()
	_confirm = &""
	_more.button_pressed = false
	_name.text = ""
	_priority.select(1)
	_note.text = ""
	for row in vm.snapshot().get("corps", []):
		if int(row.id) != id: continue
		_name.text = row.get("name", "")
		_priority.select(int(row.get("priority", 1)))
		var pairs: PackedInt32Array = row.get("int_pairs", PackedInt32Array())
		for i in range(0, pairs.size(), 2):
			_quota[pairs[i]] = pairs[i + 1]
			_before[pairs[i]] = pairs[i + 1]
			if not vm.unit_unlocked(pairs[i]): _ceiling[pairs[i]] = pairs[i + 1]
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
		if _vm.unit_unlocked(index) or _quota.get(index, 0) > 0 or _ceiling.has(index):
			units.append(index)
	# Strongest first inside each role; militia and retired kit at the end.
	units.sort_custom(func(a, b):
		var key := func(unit): return [int(not _vm.unit_unlocked(unit)), int(_vm.is_militia(unit)), _vm.class_of(unit),
			-float(_vm.unit_facts(unit).attack), unit]
		return key.call(a) < key.call(b))
	return units


func _sum() -> int:
	var total := 0
	for unit in _quota: total += int(_quota[unit])
	return total


func _show() -> void:
	Kit.rows(_rows, _units(), _make_unit, func(line: Control, unit: int):
		var heads := int(_quota.get(unit, 0))
		var most := int(_ceiling.get(unit, 2147483647))
		var field: LineEdit = line.get_meta("count")
		if not field.has_focus(): field.text = str(heads)
		(line.get_meta("minus") as Button).disabled = heads <= 0
		(line.get_meta("plus") as Button).disabled = heads >= most
		var delta := heads - int(_before.get(unit, 0))
		Kit.say(line.get_meta("delta"), "" if delta == 0 else "%+d" % delta, Kit.OURS if delta > 0 else Kit.WARN))
	var total := _sum()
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
	_scaling = true
	_total.value = total
	_total.set_context(actual, maxi(actual, soldiers - others) if soldiers > 0 else -1)
	_scaling = false
	var parts := PackedStringArray(["满编 %s 人" % Kit.heads(total) + (" (%+d)" % (total - was) if total != was and corps else "")])
	if cost > 0:
		parts.append("每日军费 %s" % MilitaryViewModel._money_text(total * cost) +
			(" (%s)" % Kit.signed(MilitaryViewModel.money((total - was) * cost), 1) if total != was and corps else ""))
	var days := 0
	var gear := {}
	for unit in _quota:
		var added := int(_quota[unit]) - int(_before.get(unit, 0))
		if added <= 0: continue
		var facts := _vm.unit_facts(unit)
		days = maxi(days, int(facts.training_days))
		for slot in facts.equipment:
			gear[slot.label] = float(gear.get(slot.label, 0.0)) + float(slot.per_100) * added / 100.0
	if days: parts.append("新兵约 %d 天练成" % days)
	_facts.text = " · ".join(parts)
	var need := PackedStringArray()
	for label in gear:
		if gear[label] >= 0.5: need.append("%s %s 件" % [label, UITokens.format_compact_number_cn(gear[label], 0)])
	_gear.visible = not need.is_empty() or total > 0
	Kit.say(_gear, "新增编制要配" + "、".join(need) + "，从市场采购" if not need.is_empty() else Read.speciality(_vm, _pairs()),
		Kit.WARN if not need.is_empty() else Kit.MUTED)
	_save.disabled = total <= 0 or (corps != 0 and not _changed())
	_keep.disabled = total <= 0 or not _ceiling.is_empty()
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
		Kit.say(_note, "解散后，%s 人返回驻地，转为补员。" % Kit.heads(actual), Kit.WARN)
	_note.visible = not _note.text.is_empty()


func _changed() -> bool:
	for row in _vm.snapshot().get("corps", []):
		if int(row.id) == corps:
			return row.int_pairs != _pairs() or row.name != _name.text.strip_edges() or int(row.priority) != _priority.selected
	return false


func _make_unit(unit: int) -> Control:
	var line := Kit.hbox(10)
	line.custom_minimum_size.y = 44
	line.add_child(MilitaryPaperStyle.sticker(String(_vm.unit_icon(unit)), 34))
	var name := Kit.column(Kit.new_label(_vm.unit_name(unit), Kit.BODY, Kit.INK, "strong"), 120)
	name.tooltip_text = name.text
	line.add_child(name)
	line.add_child(Kit.column(Kit.new_label("已淘汰" if not _vm.unit_unlocked(unit) else Read.ROLES[_vm.class_of(unit)], Kit.BODY, Kit.MUTED), 62))
	var minus := Kit.button("－")
	var plus := Kit.button("＋")
	var count := UIControlParts.line_edit()
	count.alignment = HORIZONTAL_ALIGNMENT_CENTER
	count.custom_minimum_size = Vector2(96, 38)
	count.add_theme_font_size_override("font_size", Kit.VALUE)
	count.add_theme_font_override("font", UITokens.UI_FONT_BOLD)
	count.text_submitted.connect(func(_text): count.release_focus())
	count.focus_exited.connect(func(): _set_unit(unit, count.text.to_int()))
	for step in [[minus, -1], [plus, 1]]:
		step[0].custom_minimum_size.x = maxf(42.0, Kit.TouchUI.units(40.0))
		step[0].pressed.connect(func(): _step(unit, step[1]))
	line.add_child(minus)
	line.add_child(count)
	line.add_child(plus)
	var delta := Kit.new_label("", Kit.BODY, Kit.OURS, "strong")
	line.add_child(delta)
	for part in {"minus": minus, "plus": plus, "count": count, "delta": delta}.keys():
		line.set_meta(part, {"minus": minus, "plus": plus, "count": count, "delta": delta}[part])
	return line


func _step(unit: int, way: int) -> void:
	var heads := int(_quota.get(unit, 0))
	var size := 10 if maxi(heads, _sum()) < 200 else (50 if maxi(heads, _sum()) < 1000 else 100)
	_set_unit(unit, heads + way * size * (5 if Input.is_key_pressed(KEY_SHIFT) else 1))


func _set_unit(unit: int, heads: int) -> void:
	heads = clampi(heads, 0, int(_ceiling.get(unit, 10000000)))
	if heads == int(_quota.get(unit, 0)):
		return
	if heads > 0: _quota[unit] = heads
	else: _quota.erase(unit)
	_confirm = &""
	_note.text = ""
	_show()


## The slider keeps the mix. Largest remainders decide the odd men, in unit
## order, so dragging back and forth cannot drift.
func _scale(value: float) -> void:
	if _scaling: return
	var wanted := int(value)
	var total := _sum()
	if total <= 0:
		var units := _units()
		if wanted > 0 and not units.is_empty(): _quota[units[0]] = wanted
	else:
		var units := _quota.keys()
		units.sort()
		var shares := []
		var given := 0
		for unit in units:
			var exact := float(_quota[unit]) * wanted / total
			var heads := mini(floori(exact), int(_ceiling.get(unit, 2147483647)))
			shares.append([exact - heads, unit, heads])
			given += heads
		shares.sort_custom(func(a, b): return a[0] > b[0] if not is_equal_approx(a[0], b[0]) else a[1] < b[1])
		for share in shares:
			var extra := 0
			if given < wanted and not _ceiling.has(share[1]):
				extra = 1
				given += 1
			_quota[share[1]] = share[2] + extra
	for unit in _quota.keys():
		if int(_quota[unit]) <= 0 and wanted > 0 and total > 0: _quota[unit] = 0
	_confirm = &""
	_show()


func _load_template(index: int) -> void:
	var id := int(_template.get_item_metadata(index))
	for row in _vm.snapshot().get("corps_templates", []):
		if int(row.id) != id: continue
		_quota.clear()
		for i in range(0, row.int_pairs.size(), 2):
			if _vm.unit_unlocked(row.int_pairs[i]): _quota[row.int_pairs[i]] = row.int_pairs[i + 1]
	_show()


func _clean(retired: bool) -> Dictionary:
	var out := {}
	for unit in _quota:
		if int(_quota[unit]) > 0 and (retired or not _ceiling.has(unit)): out[unit] = _quota[unit]
	return out


func _pairs() -> PackedInt32Array:
	var out := PackedInt32Array()
	var quota := _clean(true)
	var units := quota.keys()
	units.sort()
	for unit in units:
		out.append(unit)
		out.append(quota[unit])
	return out


func _twice(what: StringName, action: Callable) -> void:
	if _confirm == what:
		_confirm = &""
		action.call()
	else:
		_confirm = what
		_show()


func _write(op: StringName, id: int) -> void:
	var result: Dictionary = submit.call(op, {"other": id, "name": _name.text.strip_edges(), "priority": _priority.selected,
		"int_pairs": _pairs()})
	if not result.get("ok", false):
		rejected(String(result.get("message", "")))
		return
	var due := int(result.get("effective_day", _vm.published_day() + 1))
	if op == &"military.corps.template" or (op == &"military.corps.remove" and id != corps):
		Kit.say(_note, "已保存模板，次日可用" if op == &"military.corps.template" else "模板次日删除", Kit.MUTED)
		_note.visible = true
	else:
		saved.emit(corps, due)


func rejected(text: String) -> void:
	Kit.say(_note, "未执行：" + text if not text.is_empty() else "没能保存，请重试", Kit.FOE)
	_note.visible = true
