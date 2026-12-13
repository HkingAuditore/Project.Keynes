extends HBoxContainer

## Only the form is local. Never manufacture a live row from an admission.
var submit: Callable
signal deployment_requested(id: int)
signal army_requested(handle: int)
var _deployment: Button
var _can_deploy := false
var _batch := preload("res://scripts/ui/components/military/military_batch_selector.gd").new()
var _rail := MilitaryFramePanel.new()
var _heading := Label.new()
var _identity := HBoxContainer.new()
var _list := ItemList.new()
var _sheets := HBoxContainer.new()
var _form_open := true
var _summary_card: Control
var _form_card: MilitaryFramePanel
var _back: Button
var _adjust: Button
var _column := VBoxContainer.new()
var _selector := OptionButton.new()
var _title := LineEdit.new()
var _priority := OptionButton.new()
const FrontCommand := preload("res://scripts/ui/components/military/military_front_command.gd")
const FILL := {"full": "已满编", "empty": "尚未设置定额", "settling": "兵员交接待确认",
	"returning": "正在缩编返驻", "short": "尚缺合格兵员，满编日未定", "unplanned": "待确认会合路线"}
var _details := Label.new()
var _readiness := preload("res://scripts/ui/components/military/military_strength_chart.gd").new()
var _accounts := Label.new()
var _history := Label.new()
var _members := MemberList.new()
var _member_links := {}
var _empty_members := Label.new()
var _show_history: Button
var _show_members: Button
var _armies: Array = []
var _zones := {}
var _feedback := Label.new()
var _grid := GridContainer.new()
var _fields := {}
var _mode := OptionButton.new()
var _total := SpinBox.new()
var _weights := {}
var _previews := {}
var _meters := {}
var _copy_button: Button
var _options := HFlowContainer.new()
var _more: Button
var _hint := Label.new()
var _editing := false
var _invalid := false
var _template_save: Button
var _restricted := {}
var _rows := {}
var _selected := 0
var _owner := 0
var _catalog_key := []
var _save: Button
var _delete: Button
var _confirm := false


class MemberList extends VBoxContainer:
	var text: String:
		get:
			var lines := PackedStringArray()
			for line in get_children():
				if line.visible:
					lines.append(line.text)
			return "\n".join(lines)


func _ready() -> void:
	name = "CorpsPage"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	add_child(_rail)
	_rail.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var sidebar := VBoxContainer.new()
	_rail.add_child(sidebar)
	var caption_list := Label.new()
	caption_list.text = "军团名册"
	MilitaryPaperStyle.title(caption_list)
	sidebar.add_child(caption_list)
	sidebar.add_child(MilitaryPaperRule.new())
	_list.custom_minimum_size = Vector2(218, 180)
	var inset := StyleBoxEmpty.new()
	inset.content_margin_left = 12
	inset.content_margin_top = 8
	_list.add_theme_stylebox_override("panel", inset)
	_list.add_theme_color_override("font_color", Color("503920"))
	_list.add_theme_color_override("font_selected_color", Color("ffedbc"))
	_list.add_theme_constant_override("v_separation", 16)
	_list.add_theme_font_size_override("font_size", 17)
	var selection := MilitaryPaperStyle.leaf(Color("8b3026"), 12)
	for side in [SIDE_TOP, SIDE_BOTTOM, SIDE_LEFT, SIDE_RIGHT]:
		selection.set_expand_margin(side, 10 if side in [SIDE_TOP, SIDE_BOTTOM] else 8)
	for state in ["selected", "selected_focus", "hovered_selected", "hovered_selected_focus"]:
		_list.add_theme_stylebox_override(state, selection)
	_list.fixed_column_width = 198
	_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_list.item_selected.connect(func(index): _select(int(_list.get_item_metadata(index))))
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sidebar.add_child(_list)
	_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_column.add_theme_constant_override("separation", 10)
	add_child(_column)
	resized.connect(_layout)
	_layout()
	_column.add_child(_selector)
	_sheets.add_theme_constant_override("separation", 10)
	_column.add_child(_sheets)
	var roster := _card()
	_summary_card = roster.get_parent()
	_heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	roster.add_child(_identity)
	_identity.add_child(MilitaryPaperStyle.sticker("military.banner", 46))
	_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	MilitaryPaperStyle.title(_heading, 26)
	_identity.add_child(_heading)
	var bar := HFlowContainer.new()
	_selector.custom_minimum_size.x = 210
	_selector.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_selector.fit_to_longest_item = false
	_selector.item_selected.connect(func(index): _select(int(_selector.get_item_metadata(index))))
	_adjust = _button(bar, "调整编制", _open_form)
	_adjust.theme_type_variation = &"PKSealPrimaryButton"
	_deployment = _button(bar, "调配战线", func(): deployment_requested.emit(_selected))
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	roster.add_child(_details)
	for label in [_accounts, _history, _empty_members]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.theme_type_variation = &"PKDossierCaption"
	_accounts.tooltip_text = "实付军饷只计本军团人员的结算回执。全国共同采购和设施维护请查看国家军费。"
	roster.add_child(_readiness)
	roster.add_child(_accounts)
	roster.add_child(bar)
	var more := bar
	_show_history = _button(more, "军团纪要", _refresh_drawers)
	_show_members = _button(more, "下辖部队", _refresh_drawers)
	for button in [_show_history, _show_members]:
		button.toggle_mode = true
		MilitaryPaperStyle.ink_link(button)
	MilitaryPaperStyle.ink_link(_deployment)
	roster.add_child(_history)
	_empty_members.text = "暂无到队记录。"
	_members.add_child(_empty_members)
	roster.add_child(_members)
	roster.add_child(_batch)
	var editor := _card()
	_form_card = editor.get_parent()
	_form_card.edge = "cinnabar"
	_form_card.size_flags_stretch_ratio = 1.45
	editor.add_theme_constant_override("separation", 4)
	var header := HFlowContainer.new()
	editor.add_child(header)
	header.add_child(MilitaryPaperStyle.sticker("military.plan.share", 38))
	_title.placeholder_text = "军团或模板名称"
	_title.max_length = 48
	_title.text_changed.connect(func(value): _title.tooltip_text = value)
	_title.custom_minimum_size.x = 236
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	for priority in ["补员 · 低", "补员 · 普通", "补员 · 高"]:
		_priority.add_item(priority)
	_priority.tooltip_text = "补员优先级"
	_priority.select(1)
	header.add_child(_priority)
	var sizing := HFlowContainer.new()
	editor.add_child(sizing)
	_mode.add_item("调比例")
	_mode.add_item("填人数")
	_mode.add_item("填份数")
	_mode.tooltip_text = "拖动比例，或改用人数、份数精确输入。份数 6:3:1 对应 60%、30%、10%。"
	_mode.item_selected.connect(_change_mode)
	sizing.add_child(_mode)
	_total.prefix = "总计"
	_total.tooltip_text = "目标总人数。设为 0 可建立预备军团。"
	_total.suffix = "人"
	_total.max_value = 2147483647
	_total.custom_minimum_size.x = 202
	_total.value_changed.connect(func(_value): _allocate())
	sizing.add_child(_total)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.theme_type_variation = &"PKDossierCaption"
	_hint.custom_minimum_size.x = 170
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sizing.add_child(_hint)
	_grid.columns = 3
	_grid.add_theme_constant_override("h_separation", 9)
	editor.add_child(_grid)
	var actions := HFlowContainer.new()
	editor.add_child(actions)
	_save = _button(actions, "创建军团", _commit)
	_save.theme_type_variation = &"PKSealPrimaryButton"
	_back = _button(actions, "返回概况", _close_form)
	MilitaryPaperStyle.ink_link(_back)
	_more = _button(actions, "更多操作", _toggle_options)
	_more.toggle_mode = true
	MilitaryPaperStyle.ink_link(_more)
	editor.add_child(_options)
	_options.hide()
	_copy_button = _button(_options, "复制编制", _copy)
	_template_save = _button(_options, "另存为模板", func(): _write(&"military.corps.template", 0))
	_delete = _button(_options, "解散军团", _remove)
	_delete.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.visible = false
	editor.add_child(_feedback)
	_open_form()


# Only explicit actions can move the viewport. Publications must never steal scroll.
func _reveal(control: Control) -> void:
	var parent := get_parent()
	while parent and not parent is ScrollContainer: parent = parent.get_parent()
	if not parent: return
	await get_tree().process_frame
	if is_instance_valid(parent) and control.is_visible_in_tree():
		parent.ensure_control_visible(control)


func _toggle_options() -> void:
	_options.visible = _more.button_pressed
	if _options.visible: _reveal(_options)
	if not _options.visible and _confirm:
		_confirm = false
		_sync_summary()


func _open_form() -> void:
	_form_open = true
	_layout()


func _close_form() -> void:
	_more.button_pressed = false
	_options.hide()
	_confirm = false
	_sync_summary()
	_form_open = false
	_layout()


func _layout() -> void:
	_rail.visible = size.x >= 850
	_selector.visible = not _rail.visible
	if not _back: return
	var closing := bool(_rows.get(_selected, {}).get("closing", false))
	var spread := size.x >= 1400 and _selected != 0 and not closing
	_summary_card.visible = _selected != 0 and (spread or closing or not _form_open)
	_form_card.visible = not closing and (spread or _form_open)
	_back.visible = not spread and _selected != 0
	_adjust.visible = not spread and not closing
	_identity.visible = _rail.visible and not spread


func _card() -> VBoxContainer:
	var card := MilitaryFramePanel.new()
	card.content_margin = Vector4(14, 12, 14, 12)
	_sheets.add_child(card)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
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
	var shares := {}
	var target := _total.value
	if changed and not reset and _mode.selected != 1:
		for unit in _weights:
			if not _restricted.has(unit): shares[unit] = _weights[unit].value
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
		_weights.clear()
		_previews.clear()
		_meters.clear()
		_restricted.clear()
		for unit in units:
			var line := HBoxContainer.new()
			line.custom_minimum_size.x = 130
			_grid.add_child(line)
			var key := String(vm.unit_icon(unit[0])) if vm.has_method("unit_icon") else "military.unit.line"
			line.add_child(MilitaryPaperStyle.sticker(key, 36))
			var label := Label.new()
			label.text = unit[1]
			label.custom_minimum_size.x = 76
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			line.add_child(label)
			var meter := preload("res://scripts/ui/components/military/military_share_track.gd").new()
			meter.setup(unit[0])
			_grid.add_child(meter)
			meter.value_changed.connect(_move_share.bind(int(unit[0])))
			_meters[unit[0]] = meter
			var heads := SpinBox.new()
			heads.min_value = 0
			heads.max_value = 2147483647
			heads.custom_minimum_size.x = 150
			heads.suffix = "人"
			var input := HBoxContainer.new()
			_grid.add_child(input)
			input.add_child(heads)
			heads.value_changed.connect(func(_value):
				if not _editing: _from_heads())
			var weight := SpinBox.new()
			weight.max_value = 2147483647
			weight.custom_minimum_size.x = 90
			weight.suffix = "份"
			weight.get_line_edit().add_theme_stylebox_override("normal", StyleBoxEmpty.new())
			weight.get_line_edit().draw.connect(func():
				var field := weight.get_line_edit()
				var y := field.size.y - 3
				MilitaryPaperStyle.wobble_line(field, Vector2(0, y), Vector2(field.size.x, y), UITokens.DOSSIER_RULE, 1.3, 7))
			weight.value_changed.connect(func(_value): _allocate())
			input.add_child(weight)
			_weights[unit[0]] = weight
			var preview := Label.new()
			preview.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			preview.theme_type_variation = &"PKDossierCaption"
			var column := VBoxContainer.new()
			column.custom_minimum_size.x = 136
			column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			_grid.add_child(column)
			column.add_child(preview)
			_previews[unit[0]] = preview
			_fields[unit[0]] = heads
			if not unit[2]:
				label.text += " · 不可补充"
				_restricted[unit[0]] = line
		_set_pairs(draft)
	var next := {}
	for key in ["corps", "corps_templates"]:
		for row in snap.get(key, []):
			var item: Dictionary = row.duplicate()
			item.template = key == "corps_templates"
			next[int(row.id)] = item
	_armies = vm.armies() if vm.has_method("armies") else snap.get("armies", [])
	_zones.clear()
	if _can_deploy and vm.has_method("front_rows"):
		for line in vm.front_rows():
			_zones[line.front_id] = line.zone
	if not changed and next == _rows and previous == _can_deploy:
		_refresh_drawers()
		return
	var rebuild := reset or next.keys() != _rows.keys()
	if not rebuild:
		for id in next:
			if next[id].name != _rows[id].name or next[id].template != _rows[id].template:
				rebuild = true
				break
	var old_pairs: PackedInt32Array = _rows.get(_selected, {}).get("int_pairs", PackedInt32Array())
	_rows = next
	if rebuild:
		_rebuild_selector()
	if reset or (_selected != 0 and not _rows.has(_selected)):
		_select(0)
	elif old_pairs != _rows.get(_selected, {}).get("int_pairs", PackedInt32Array()):
		_select(_selected)
	else:
		_sync_summary()
		if changed:
			_from_heads()
			if not shares.is_empty() and _mode.selected != 1:
				_total.set_value_no_signal(target)
				for unit in _weights: _weights[unit].set_value_no_signal(shares.get(unit, 0))
				_allocate()


func _rebuild_selector() -> void:
	_list.clear()
	_selector.clear()
	_selector.add_item("新建军团")
	_selector.set_item_metadata(0, 0)
	for id in _rows:
		var row: Dictionary = _rows[id]
		var title := String(row.name) if not String(row.name).is_empty() else "第 %d 号" % id
		_selector.add_item(("模板 · " if row.template else "") + title)
		_selector.set_item_metadata(_selector.item_count - 1, id)
	_list.custom_minimum_size.y = clampi(_selector.item_count, 3, 10) * 36
	for index in _selector.item_count:
		var text := _selector.get_item_text(index)
		_list.add_item("  " + text)
		_list.set_item_metadata(index, _selector.get_item_metadata(index))
		_list.set_item_tooltip(index, text)


func _ratio(value: int) -> String:
	return "—" if value < 0 else ("100%" if value >= 65536 else "%d%%" % mini(99, roundi(value * 100.0 / 65536)))


func _refresh_drawers() -> void:
	var row: Dictionary = _rows.get(_selected, {})
	var live: bool = not row.is_empty() and not row.get("template", false) and not row.get("closing", false)
	for item in [_readiness, _accounts, _show_history, _show_members]:
		item.visible = live
	_history.visible = live and _show_history.button_pressed
	if not live or row.army_handles.is_empty():
		_show_members.button_pressed = false
	_members.visible = live and _show_members.button_pressed
	if not live:
		return
	var lines := PackedStringArray()
	if _history.visible:
		for event in row.get("history", []):
			lines.append("第 %d 日　归队 %d 人　损失 %d 人　实付军饷 %s" % [event.day, event.arrived,
				event.lost, MilitaryViewModel._money_text(event.payroll)])
		_history.text = "近 30 日暂无记录。" if lines.is_empty() else "\n".join(lines)
	_show_members.disabled = row.army_handles.is_empty()
	_show_members.visible = not _show_members.disabled
	_show_members.text = "下辖 %d 队" % row.army_handles.size()
	if _members.visible:
		_sync_members(row.army_handles)
	var front := int(row.get("front_id", 0))
	var place := "预备队" if not front else "战线 #%d" % front
	if front and _zones.has(front):
		place += " · " + str(_zones[front])
	var fill: String = FILL.get(row.get("fill_status", ""), "满编日未定")
	if row.get("fill_status") == "marching":
		fill = "预计 %d 日后满编" % row.fill_days
	_readiness.display(row, "%s　·　%s　·　%s" % [place, FrontCommand.ACTIVITY[row.get("activity", 0)], fill], _ratio)
	_accounts.visible = row.has("paid_payroll_30")
	if _accounts.visible:
		_accounts.text = "近 30 日　归队 %d 人　损失 %d 人　实付军饷 %s" % [row.arrived_30, row.losses_30,
			MilitaryViewModel._money_text(row.paid_payroll_30)]
		if row.get("quota_daily_cost", -1) >= 0:
			_accounts.text += "\n满编日成本估计 %s" % MilitaryViewModel._money_text(row.quota_daily_cost)


func _sync_members(handles) -> void:
	var by_handle := {}
	for army in _armies:
		by_handle[army.handle] = army
	var current := {}
	for handle in handles:
		if handle <= 0 or current.has(handle) or not by_handle.has(handle):
			continue
		var army: Dictionary = by_handle[handle]
		var link := _member_links.get(handle) as Button
		if link == null:
			link = _button(_members, "", _request_member.bind(handle))
			link.alignment = HORIZONTAL_ALIGNMENT_LEFT
			link.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			link.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			link.tooltip_text = "查看部队档案"
			MilitaryPaperStyle.ink_link(link)
		if link.get_index() != current.size():
			_members.move_child(link, current.size())
		current[handle] = link
		link.text = "第 %d 队　%d 人　组织度 %s　保障 %s" % [current.size(), army.headcount,
			_ratio(army.organization_q16), _ratio(army.supply_ratio_q16)]
	for handle in _member_links:
		if not current.has(handle):
			var stale: Button = _member_links[handle]
			_members.remove_child(stale)
			stale.queue_free()
	_member_links = current
	_empty_members.visible = current.is_empty()


func _request_member(handle: int) -> void:
	if _members.is_visible_in_tree() and _member_links.has(handle):
		army_requested.emit(handle)


func _sync_summary() -> void:
	_refresh_drawers()
	for index in _selector.item_count:
		if _selector.get_item_metadata(index) == _selected:
			_selector.select(index)
			if not _list.is_selected(index):
				_list.select(index)
				_list.ensure_current_is_visible()
			break
	var row: Dictionary = _rows.get(_selected, {})
	_heading.text = row.get("name", "")
	if _heading.text.is_empty():
		_heading.text = "新建军团" if not _selected else "第 %d 号编制" % _selected
	_layout()
	_copy_button.visible = _selected != 0

	_details.visible = _selected != 0
	var closing := bool(row.get("closing", false))
	if row.get("template", false) and not closing:
		_batch.bind_rows(_owner, row, _rows, true, submit)
	elif _batch.visible:
		_batch.bind_rows(_owner, {}, {}, true, submit)
	_deployment.visible = _can_deploy and _selected != 0 and not closing and not row.get("template", false)
	_deployment.disabled = not _can_deploy
	_deployment.tooltip_text = "前往战线指挥，选择部署或撤回。" if _can_deploy else "当前没有战线。"
	_save.disabled = closing or _invalid
	_delete.visible = _selected != 0 and not closing
	if closing:
		_confirm = false
	if not _confirm:
		_delete.text = "删除模板" if row.get("template", false) else "解散军团"
	_save.text = "保存编制" if _selected else "创建军团"
	if not _selected:
		_details.text = ""
	elif closing:
		_details.text = "解散中　·　尚有 %d 人等待返回驻地，结算后撤销名册。" % (row.actual_heads + row.incoming_heads)
	elif row.template:
		_details.text = "模板定额 %d 人" % row.target_heads
	else:
		_details.text = "实到 %d / %d 人" % [row.actual_heads, row.target_heads]
		if row.get("incoming_heads", 0): _details.text += "　·　在途 %d 人" % row.incoming_heads
		if row.get("unassigned_heads", 0): _details.text += "　·　待补 %d 人" % row.unassigned_heads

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
		field.set_block_signals(true)
		field.max_value = cap
		field.set_block_signals(false)
		field.get_parent().visible = cap > 0 and _mode.selected != 0
		field.visible = cap > 0
		_restricted[unit].visible = field.visible
		historical = historical or cap > 0
	if historical:
		_details.text += "　·　历史兵种不可补充，复制时略过。"


func _select(id: int) -> void:
	_more.button_pressed = false
	_options.hide()
	_confirm = false
	_mode.select(0)
	_show_history.button_pressed = false
	_show_members.button_pressed = false
	_selected = id
	var row: Dictionary = _rows.get(id, {})
	_title.text = row.get("name", "")
	_title.tooltip_text = _title.text
	_priority.select(row.get("priority", 1))
	_feedback.text = ""
	_feedback.hide()
	_sync_summary()
	_set_pairs(row.get("int_pairs", PackedInt32Array()))
	_form_open = id == 0
	_layout()


func _set_pairs(pairs: PackedInt32Array) -> void:
	_editing = true
	for field in _fields.values():
		field.value = 0
	for i in range(0, pairs.size(), 2):
		if _fields.has(pairs[i]):
			_fields[pairs[i]].value = pairs[i + 1]
	_editing = false
	_from_heads()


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
	if _invalid: return
	_more.button_pressed = false
	_options.hide()
	_confirm = false
	_show_history.button_pressed = false
	_mode.select(0)
	_selected = 0
	_title.text = ""
	_title.tooltip_text = ""
	_sync_summary()
	_from_heads()
	_open_form()
	_feedback.visible = true
	_feedback.text = "已复制可补充的兵种，确认后创建独立军团。"
	_reveal(_feedback)


func _commit() -> void:
	_write(&"military.corps.edit" if _selected else &"military.corps.create", _selected)


func _remove() -> void:
	if not _confirm:
		_confirm = true
		_delete.text = "再次点击确认"
		return
	_confirm = false
	_sync_summary()
	_write(&"military.corps.remove", _selected)


func _write(op: StringName, id: int) -> void:
	if _invalid and op != &"military.corps.remove": return
	var args := {"other": id, "name": _title.text.strip_edges(), "priority": _priority.selected,
		"int_pairs": _pairs(id == 0)}
	var result: Dictionary = submit.call(op, args)
	_feedback.show()
	_feedback.text = result.get("message", "已提交，等待结算。" if result.get("ok", false) else "未能提交。")
	_reveal(_feedback)


# These are form units, not recruitment decisions. The executor receives the
# same sorted integer quotas as before and still validates every command.
func _change_mode(index: int) -> void:
	if _mode.is_item_disabled(index): return
	_mode.select(index)
	if index == 1:
		if _invalid:
			for field in _fields.values(): field.set_value_no_signal(0)
			_from_heads()
		else:
			_show_allocation()
	else:
		_allocate()


func _from_heads() -> void:
	if _editing: return
	_editing = true
	var total := 0
	var divisor := 0
	var historical := false
	for unit in _fields:
		var n := int(_fields[unit].value)
		total += n
		historical = historical or (_restricted.has(unit) and _restricted[unit].visible)
		while n > 0:
			var rest := divisor % n
			divisor = n
			n = rest
	for index in [0, 2]: _mode.set_item_disabled(index, historical or total > 2147483647)
	if _mode.is_item_disabled(0): _mode.select(1)
	_total.value = total
	var first := true
	for unit in _weights:
		if _restricted.has(unit): continue
		@warning_ignore("integer_division")
		_weights[unit].value = int(_fields[unit].value) / divisor if divisor else int(first)
		first = false
	_editing = false
	_show_allocation()


func _allocate() -> void:
	if _editing or _mode.selected == 1: return
	var parts := 0
	for unit in _weights:
		if not _restricted.has(unit): parts += int(_weights[unit].value)
	var remaining := int(_total.value)
	if parts == 0 and remaining > 0:
		_show_allocation(true)
		return
	_editing = true
	var order := []
	for unit in _fields:
		if _restricted.has(unit): continue
		var product := int(_total.value) * int(_weights[unit].value)
		@warning_ignore("integer_division")
		var heads := product / maxi(1, parts)
		_fields[unit].value = heads
		remaining -= heads
		if product > 0: order.append([product % parts, unit])
	# Largest remainders first, then catalog index. No float rounding, no
	# progressive drift when changing the total back and forth.
	order.sort_custom(func(a, b): return a[0] > b[0] if a[0] != b[0] else a[1] < b[1])
	for i in remaining:
		_fields[order[i][1]].value += 1
	_editing = false
	_show_allocation()


func _show_allocation(invalid := false) -> void:
	_invalid = invalid
	_save.disabled = invalid or bool(_rows.get(_selected, {}).get("closing", false))
	_template_save.disabled = invalid
	_copy_button.disabled = invalid
	var ratio := _mode.selected != 1
	_grid.columns = 3 if _mode.selected == 0 else 4
	_total.visible = ratio
	var total := 0
	for field in _fields.values(): total += int(field.value)
	var parts := 0
	for unit in _weights:
		if not _restricted.has(unit): parts += int(_weights[unit].value)
	for unit in _fields:
		var n := int(_fields[unit].value)
		_fields[unit].visible = not ratio
		_weights[unit].visible = _mode.selected == 2 and not _restricted.has(unit)
		var preview: Label = _previews[unit]
		preview.get_parent().visible = not _restricted.has(unit) or _restricted[unit].visible
		var meter: HSlider = _meters[unit]
		_fields[unit].get_parent().visible = _mode.selected != 0 and preview.get_parent().visible
		meter.visible = preview.get_parent().visible
		meter.editable = _mode.selected == 0 and not _restricted.has(unit)
		var portion := float(_weights[unit].value) / maxi(1, parts) if ratio else float(n) / maxi(1, total)
		meter.set_value_no_signal(roundi(portion * 100))
		meter.queue_redraw()
		var share := ("%.1f" % (100.0 * n / total)).trim_suffix(".0") + "%" if total else "—"
		if invalid:
			preview.text = "—"
		elif ratio:
			preview.text = "%s · %d 人" % [share, n] if n else "0 人"
		else:
			preview.text = share
	_hint.visible = invalid or not ratio
	if invalid:
		_hint.text = "请分配兵种比例" if not _weights.is_empty() else "暂无可补充兵种"
	elif ratio:
		_hint.text = ""
	else:
		_hint.text = "编制合计 %d 人" % total
		if _mode.is_item_disabled(0): _hint.text += " · 仅限人数"


# Hold the other weights fixed throughout a drag, even across the 100% endpoint.
func _move_share(value: float, unit: int) -> void:
	if _editing or _mode.selected != 0 or _restricted.has(unit): return
	var track = _meters[unit]
	var others := {}
	var parts := 0
	for key in _weights:
		if key == unit or _restricted.has(key): continue
		others[key] = int(_weights[key].value)
		parts += others[key]
	if others.is_empty():
		_weights[unit].value = 1
		_show_allocation()
		return
	if track.has_meta("basis"):
		others = track.get_meta("basis")
		parts = track.get_meta("parts")
	elif track.in_drag:
		track.set_meta("basis", others)
		track.set_meta("parts", parts)
	if not parts:
		for key in others: others[key] = 1
		parts = others.size()
	# Round cumulative boundaries, not individual shares: exactly 100 parts.
	var cumulative := 0
	var assigned := 0
	_weights[unit].set_value_no_signal(value)
	for key in others:
		cumulative += int(others[key])
		var boundary := roundi((100 - value) * cumulative / parts)
		_weights[key].set_value_no_signal(boundary - assigned)
		assigned = boundary
	_allocate()
