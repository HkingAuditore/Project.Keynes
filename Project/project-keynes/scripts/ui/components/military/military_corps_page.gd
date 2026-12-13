extends VBoxContainer

## Only the form is local. Never manufacture a live row from an admission.
var submit: Callable
signal deployment_requested(id: int)
var _deployment: Button
var _can_deploy := false
var _batch := preload("res://scripts/ui/components/military/military_batch_selector.gd").new()
var _selector := OptionButton.new()
var _title := LineEdit.new()
var _priority := OptionButton.new()
var _details := Label.new()
var _feedback := Label.new()
var _grid := GridContainer.new()
var _fields := {}
var _restricted := {}
var _rows := {}
var _selected := 0
var _owner := 0
var _catalog_key := []
var _save: Button
var _delete: Button
var _confirm := false


func _ready() -> void:
	name = "CorpsPage"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	var roster := _card()
	var bar := HFlowContainer.new()
	roster.add_child(bar)
	_selector.custom_minimum_size.x = 210
	_selector.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_selector.fit_to_longest_item = false
	_selector.item_selected.connect(func(index): _select(int(_selector.get_item_metadata(index))))
	bar.add_child(_selector)
	_button(bar, "新建军团", func(): _select(0))
	_button(bar, "复制编制", _copy)
	_deployment = _button(bar, "调配战线", func(): deployment_requested.emit(_selected))
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	roster.add_child(_details)
	roster.add_child(_batch)
	var editor := _card()
	var head := HFlowContainer.new()
	editor.add_child(head)
	_title.placeholder_text = "军团或模板名称"
	_title.max_length = 48
	_title.custom_minimum_size.x = 210
	head.add_child(_title)
	for priority in ["补员优先级 · 低", "补员优先级 · 普通", "补员优先级 · 高"]:
		_priority.add_item(priority)
	_priority.select(1)
	head.add_child(_priority)
	var caption := Label.new()
	caption.text = "编制定额（人）　·　留空可先建立预备军团"
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption.theme_type_variation = &"PKDossierCaption"
	editor.add_child(caption)
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 14)
	editor.add_child(_grid)
	var actions := HFlowContainer.new()
	editor.add_child(actions)
	_save = _button(actions, "创建军团", _commit)
	_button(actions, "另存为模板", func(): _write(&"military.corps.template", 0))
	_delete = _button(actions, "解散军团", _remove)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	editor.add_child(_feedback)


func _card() -> VBoxContainer:
	var card := MilitaryFramePanel.new()
	card.content_margin = Vector4(14, 12, 14, 12)
	add_child(card)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	card.add_child(body)
	return body


func _button(parent: Control, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 32
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func refresh(vm) -> void:
	var snap: Dictionary = vm.snapshot()
	var previous := _can_deploy
	_can_deploy = not snap.get("fronts", []).is_empty()
	var owner := int(snap.get("country", 0))
	var units := []
	var historical := {}
	for key in ["corps", "corps_templates"]:
		for row in snap.get(key, []):
			var pairs: PackedInt32Array = row.get("int_pairs", PackedInt32Array())
			for i in range(0, pairs.size(), 2):
				historical[pairs[i]] = true
	for index in vm.catalog().get("units", []).size():
		var available := bool(vm.unit_unlocked(index))
		if available or historical.has(index):
			units.append([index, vm.unit_name(index), available])
	var reset := owner != _owner or _selector.item_count == 0
	_owner = owner
	var changed := units != _catalog_key or reset
	if changed:
		var draft := _pairs()
		_catalog_key = units
		_batch.unit_names.clear()
		for unit in units:
			_batch.unit_names[unit[0]] = unit[1]
		for child in _grid.get_children():
			_grid.remove_child(child)
			child.queue_free()
		_fields.clear()
		_restricted.clear()
		for unit in units:
			var label := Label.new()
			label.text = unit[1]
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_grid.add_child(label)
			var heads := SpinBox.new()
			heads.min_value = 0
			heads.max_value = 2147483647
			heads.custom_minimum_size.x = 150
			heads.suffix = "人"
			_grid.add_child(heads)
			_fields[unit[0]] = heads
			if not unit[2]:
				label.text += " · 不可补充"
				_restricted[unit[0]] = label
		_set_pairs(draft)
	var next := {}
	for key in ["corps", "corps_templates"]:
		for row in snap.get(key, []):
			var item: Dictionary = row.duplicate()
			item.template = key == "corps_templates"
			next[int(row.id)] = item
	if not changed and next == _rows and previous == _can_deploy:
		return
	var old_pairs: PackedInt32Array = _rows.get(_selected, {}).get("int_pairs", PackedInt32Array())
	_rows = next
	_selector.clear()
	_selector.add_item("新编制")
	_selector.set_item_metadata(0, 0)
	for id in _rows:
		var row: Dictionary = _rows[id]
		var title := String(row.name) if not String(row.name).is_empty() else "第 %d 号" % id
		_selector.add_item(("模板 · " if row.template else "军团 · ") + title)
		_selector.set_item_metadata(_selector.item_count - 1, id)
	if reset or (_selected != 0 and not _rows.has(_selected)):
		_select(0)
	elif old_pairs != _rows.get(_selected, {}).get("int_pairs", PackedInt32Array()):
		_select(_selected)
	else:
		_sync_summary()


func _sync_summary() -> void:
	for index in _selector.item_count:
		if _selector.get_item_metadata(index) == _selected:
			_selector.select(index)
	var row: Dictionary = _rows.get(_selected, {})
	var closing := bool(row.get("closing", false))
	_batch.bind_rows(_owner, row if row.get("template", false) and not closing else {}, _rows, true, submit)
	_deployment.visible = _selected != 0 and not closing and not row.get("template", false)
	_deployment.disabled = not _can_deploy
	_deployment.tooltip_text = "前往战线指挥，选择部署或撤回。" if _can_deploy else "当前没有战线。"
	_save.disabled = closing
	_delete.visible = _selected != 0 and not closing
	_delete.text = "删除模板" if row.get("template", false) else "解散军团"
	_confirm = false
	_save.text = "保存编制" if _selected else "创建军团"
	if not _selected:
		_details.text = "从空白编制开始，或选择现有军团、模板后复制编制。"
	elif closing:
		_details.text = "解散中　·　尚有 %d 人等待返回驻地，结算后撤销名册。" % (row.actual_heads + row.incoming_heads)
	elif row.template:
		_details.text = "模板定额 %d 人　·　修改不会影响已建军团" % row.target_heads
	else:
		_details.text = "实到 %d / %d 人　·　在途 %d 人　·　待补 %d 人　·　下辖 %d 支部队" % [
			row.actual_heads, row.target_heads, row.get("incoming_heads", 0),
			row.get("unassigned_heads", 0), row.army_handles.size()]

		if row.get("returning_heads", 0) > 0:
			_details.text += "　·　缩编返驻 %d 人" % row.returning_heads

	var historical := false
	var bounds := {}
	var quotas: PackedInt32Array = row.get("int_pairs", PackedInt32Array())
	for i in range(0, quotas.size(), 2):
		bounds[quotas[i]] = quotas[i + 1]
	for unit in _restricted:
		var cap := int(bounds.get(unit, 0))
		var field: SpinBox = _fields[unit]
		field.max_value = cap
		field.visible = cap > 0
		_restricted[unit].visible = field.visible
		historical = historical or cap > 0
	if historical:
		_details.text += "　·　历史兵种不可补充，只能保留或缩减；复制时将略过。"


func _select(id: int) -> void:
	_selected = id
	var row: Dictionary = _rows.get(id, {})
	_title.text = row.get("name", "")
	_priority.select(row.get("priority", 1))
	_feedback.text = ""
	_sync_summary()
	_set_pairs(row.get("int_pairs", PackedInt32Array()))


func _set_pairs(pairs: PackedInt32Array) -> void:
	for field in _fields.values():
		field.value = 0
	for i in range(0, pairs.size(), 2):
		if _fields.has(pairs[i]):
			_fields[pairs[i]].value = pairs[i + 1]


func _pairs(new_record := false) -> PackedInt32Array:
	var pairs := PackedInt32Array()
	for unit in _fields:
		if new_record and _restricted.has(unit): continue
		var count := int(_fields[unit].value)
		if count > 0:
			pairs.append(unit)
			pairs.append(count)
	return pairs


func _copy() -> void:
	_selected = 0
	_title.text = ""
	_sync_summary()
	_feedback.text = "已复制可补充的兵种，确认后创建独立军团。"


func _commit() -> void:
	_write(&"military.corps.edit" if _selected else &"military.corps.create", _selected)


func _remove() -> void:
	if not _confirm:
		_confirm = true
		_delete.text = "再次点击确认"
		return
	_sync_summary()
	_write(&"military.corps.remove", _selected)


func _write(op: StringName, id: int) -> void:
	var args := {"other": id, "name": _title.text.strip_edges(), "priority": _priority.selected,
		"int_pairs": _pairs(id == 0)}
	var result: Dictionary = submit.call(op, args)
	_feedback.text = result.get("message", "已提交，等待结算。" if result.get("ok", false) else "未能提交。")
