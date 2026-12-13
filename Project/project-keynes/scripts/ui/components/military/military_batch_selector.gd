extends VBoxContainer

## Both pages issue one sealed command with stable identities. Quotes are
## already priced by the executor; this view only totals displayed rows.
var unit_names := {}
var _toggle := Button.new()
var _list := ItemList.new()
var _summary := Label.new()
var _confirm := Button.new()
var _feedback := Label.new()
var _submit: Callable
var _groups := {}
var _target := {}
var _identity := []
var _template := false
var _invalidated := false


func _ready() -> void:
	_toggle.toggle_mode = true
	_toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_toggle.toggled.connect(_expand)
	add_child(_toggle)
	_list.select_mode = ItemList.SELECT_TOGGLE
	_list.tooltip_text = "可多选，最多 256 个军团。"
	_list.custom_minimum_size.y = 146
	_list.multi_selected.connect(func(_index, _selected):
		_invalidated = false
		_feedback.text = ""
		_feedback.hide()
		_preview())
	add_child(_list)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_summary)
	_confirm.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_confirm.pressed.connect(_send)
	add_child(_confirm)
	_feedback.visible = false
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_feedback)
	_expand(false)
	visible = false


func _expand(open: bool) -> void:
	_list.visible = open
	_summary.visible = open
	_confirm.visible = open
	if open:
		_preview()


func bind_rows(owner: int, target: Dictionary, groups: Dictionary, template: bool, submit: Callable) -> void:
	_submit = submit
	_template = template
	var key := [owner, template, int(target.get("id" if template else "front_id", 0))]
	var reset := key != _identity
	var selected := PackedInt64Array() if reset else _ids()
	if reset:
		_identity = key
		_toggle.button_pressed = false
		_feedback.text = ""
		_feedback.hide()
		_invalidated = false
	elif template and _target.get("int_pairs") != target.get("int_pairs") and not selected.is_empty():
		_invalidated = true
	_target = target
	_groups = groups
	_toggle.text = "套用模板" if template else "批量派遣军团"
	var options := {}
	for group in groups.values():
		if group.get("template", false) or group.get("closing", false):
			continue
		var line := int(group.get("front_id", 0))
		if not template and line == key[2]:
			continue
		var status := "定额 %d 人" % group.target_heads if template else ("战线 #%d" % line if line else "待命")
		options[group.id] = "#%d  %s　·　%s" % [group.id, group.name if group.name else "未命名军团", status]
	# A single eligible corps already has a direct deployment action.
	visible = key[2] > 0 and (not options.is_empty() if template else options.size() > 1 and target.get("active", false))
	if not visible:
		_toggle.button_pressed = false
		_list.clear()
		return
	var rebuild := reset or _list.item_count != options.size()
	var index := 0
	for id in options:
		if rebuild or _list.get_item_metadata(index) != id or _list.get_item_text(index) != options[id]:
			rebuild = true
			break
		index += 1
	if rebuild:
		_list.clear()
		for id in options:
			var item := _list.add_item(options[id])
			_list.set_item_metadata(item, id)
			if selected.has(id):
				_list.select(item, false)
		if selected.size() != _list.get_selected_items().size():
			_invalidated = true
	if _toggle.button_pressed:
		_preview()


func _ids() -> PackedInt64Array:
	var ids := PackedInt64Array()
	for index in _list.get_selected_items():
		ids.append(_list.get_item_metadata(index))
	ids.sort()
	return ids


func _preview() -> void:
	var ids := _ids()
	_confirm.disabled = true
	_confirm.text = "确认套用" if _template else "确认派遣"
	_confirm.tooltip_text = "仅替换已保存的编制定额，保留名称、补员优先级和部署。人员逐日调整。" if _template else "整团调动，原战线不再保留这些军团。"
	if _invalidated:
		_summary.text = "模板或名单已改变，请重新勾选后确认。"
		return
	if ids.is_empty() or ids.size() > 256:
		_summary.text = "最多选择 256 个军团"
		return
	if not _template:
		_summary.text = "%d 个军团 → 战线 #%d　·　撤离原战线" % [ids.size(), _target.front_id]
		_confirm.disabled = false
		return
	if _target.get("template_locked", false):
		_summary.text = "此模板含未解锁兵种，不能批量套用。"
		return
	var composition := {}
	var old_heads := 0
	var new_heads := 0
	var old_cost := 0
	var new_cost := 0
	var priced := true
	for id in ids:
		var row: Dictionary = _groups[id]
		for side in 2:
			var pairs: PackedInt32Array = (row if side == 0 else _target).int_pairs
			for i in range(0, pairs.size(), 2):
				var totals: Array = composition.get(pairs[i], [0, 0])
				totals[side] += pairs[i + 1]
				composition[pairs[i]] = totals
		old_heads += int(row.target_heads)
		new_heads += int(_target.target_heads)
		var before := int(row.get("quota_daily_cost", -1))
		var after := int(_target.get("quota_daily_cost", -1))
		if before < 0 or after < 0 or before > 9223372036854775807 - old_cost or after > 9223372036854775807 - new_cost:
			priced = false
		elif priced:
			old_cost += before
			new_cost += after
	var price := "%s → %s" % [MilitaryViewModel._money_text(old_cost), MilitaryViewModel._money_text(new_cost)] if priced else "暂无可靠估价"
	_summary.text = "%d 个军团　·　总定额 %d → %d 人　·　满编日成本估计 %s" % [ids.size(), old_heads, new_heads, price]
	var changes := PackedStringArray()
	var units := composition.keys()
	units.sort()
	for unit in units:
		var values: Array = composition[unit]
		if values[0] != values[1]:
			changes.append("%s %d → %d" % [unit_names.get(unit, "#%d" % unit), values[0], values[1]])
	if not changes.is_empty():
		_summary.text += "\n" + "　·　".join(changes)
	_confirm.disabled = false


func _send() -> void:
	if not visible or not _toggle.button_pressed or _confirm.disabled or not _submit.is_valid():
		return
	var args := {"corps_ids": _ids()}
	if _template:
		args.template_id = _target.id
		args.int_pairs = _target.int_pairs
	else:
		args.front_id = _target.front_id
	var op := &"military.corps.apply_template" if _template else &"military.corps.deploy_batch"
	var result: Dictionary = _submit.call(op, args)
	_feedback.show()
	_feedback.text = result.get("message", "等待结算。" if result.get("ok", false) else "未受理。")
	if result.get("ok", false):
		_list.deselect_all()
		_toggle.button_pressed = false
