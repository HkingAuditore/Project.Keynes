extends HBoxContainer

## Only the form is local. Never manufacture a live row from an admission.
var submit: Callable
signal deployment_requested(id: int)
signal command_requested(id: int)
var _deployment: Button
var _can_deploy := false
const RosterList := preload("res://scripts/ui/components/military/military_corps_roster_list.gd")
const HistoryChart := preload("res://scripts/ui/components/military/military_corps_history_chart.gd")
const StrengthChart := preload("res://scripts/ui/components/military/military_strength_chart.gd")
const ShareTrack := preload("res://scripts/ui/components/military/military_share_track.gd")
const HeadcountBar := preload("res://scripts/ui/components/military/military_headcount_bar.gd")
var _batch := preload("res://scripts/ui/components/military/military_batch_selector.gd").new()
var _rail := MilitaryFramePanel.new()
var _roster := RosterList.new()
var _new_corps: Button
var _heading := UIControlParts.label()
var _form_heading := UIControlParts.label()
var _identity := UIControlParts.h_box_container()
var _list := UIControlParts.item_list()
var _sheets := UIControlParts.v_box_container()
var _form_spacer := UIControlParts.control()
var _form_open := true
var _summary_card: Control
var _form_card: MilitaryFramePanel
var _back: Button
var _adjust: Button
var _column := UIControlParts.v_box_container()
var _selector := UIControlParts.option_button()
var _title := UIControlParts.line_edit()
var _priority := UIControlParts.option_button()
const FrontCommand := preload("res://scripts/ui/components/military/military_front_command.gd")
const FILL := {"full": "已满编", "empty": "尚未设置定额", "settling": "兵员交接待确认",
	"returning": "正在缩编返驻", "short": "缺员待补", "unplanned": "待确认会合路线"}
var _details := UIControlParts.label()
var _readiness := StrengthChart.new()
var _composition := DossierStackedBar.new()
var _accounts := UIControlParts.label()
var _history := HistoryChart.new()
var _show_history: Button
var _field: Button
var _zones := {}
var _unit_names := {}
var _feedback := UIControlParts.label()
var _grid := UIControlParts.grid_container()
var _counts := {}
var _fields := {}
var _total := HeadcountBar.new()
var _weights := {}
var _previews := {}
var _meters := {}
var _copy_button: Button
var _options := UIControlParts.h_flow_container()
var _more: Button
var _hint := UIControlParts.label()
var _gate_hint := ""
var _editing := false
var _dirty := false
var _invalid := false
var _template_save: Button
var _restricted := {}
var _rows := {}
var _selected := 0
var _owner := 0
var _soldiers_total := 0
var _soldiers_garrisoned := 0
var _catalog_key := []
var _save: Button
var _revert: Button
var _delete: Button
var _confirm := false


func _ready() -> void:
	name = "CorpsPage"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 12)
	_build_rail()
	_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_column.add_theme_constant_override("separation", 10)
	add_child(_column)
	_selector.custom_minimum_size.x = 210
	_selector.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_selector.fit_to_longest_item = false
	_selector.item_selected.connect(func(index): _select(int(_selector.get_item_metadata(index))))
	_column.add_child(_selector)
	_sheets.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sheets.add_theme_constant_override("separation", 10)
	_column.add_child(_sheets)
	_build_summary()
	_build_editor()
	_form_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_form_spacer.size_flags_stretch_ratio = 0.65
	_form_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheets.add_child(_form_spacer)
	resized.connect(_layout)
	_open_form()


func _build_rail() -> void:
	_rail.content_margin = Vector4(12, 10, 12, 10)
	_rail.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	add_child(_rail)
	var sidebar := UIControlParts.v_box_container()
	sidebar.custom_minimum_size.x = 232
	sidebar.add_theme_constant_override("separation", 8)
	_rail.add_child(sidebar)
	var head := UIControlParts.h_box_container()
	head.add_theme_constant_override("separation", 6)
	sidebar.add_child(head)
	var caption_list := UIControlParts.label()
	caption_list.text = "军团名册"
	caption_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	MilitaryPaperStyle.title(caption_list, 17)
	head.add_child(caption_list)
	_new_corps = _button(head, "+ 新建", func():
		_select(0)
		_open_form())
	_new_corps.theme_type_variation = &"PKSealPrimaryButton"
	_new_corps.custom_minimum_size = Vector2(72, 28)
	sidebar.add_child(MilitaryPaperRule.new())
	_roster.custom_minimum_size = Vector2(216, 48)
	_roster.corps_selected.connect(_select)
	sidebar.add_child(_roster)
	_list.visible = false
	_list.item_selected.connect(func(index): _select(int(_list.get_item_metadata(index))))
	sidebar.add_child(_list)


func _build_summary() -> void:
	var roster := _card()
	_summary_card = roster.get_parent()
	_identity.add_theme_constant_override("separation", 10)
	roster.add_child(_identity)
	_identity.add_child(MilitaryPaperStyle.sticker("military.banner", 42))
	var title_box := UIControlParts.v_box_container()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 2)
	_identity.add_child(title_box)
	_heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	MilitaryPaperStyle.title(_heading, 24)
	title_box.add_child(_heading)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.theme_type_variation = &"PKDossierCaption"
	title_box.add_child(_details)
	var head_actions := UIControlParts.h_flow_container()
	head_actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head_actions.add_theme_constant_override("separation", 8)
	_identity.add_child(head_actions)
	_field = _button(head_actions, "地图指挥", func(): command_requested.emit(_selected))
	_field.theme_type_variation = &"PKSealPrimaryButton"
	_adjust = _button(head_actions, "调整编制", _open_form)
	_adjust.visible = false
	_deployment = _button(head_actions, "调配战线", func(): deployment_requested.emit(_selected))
	MilitaryPaperStyle.ink_link(_deployment)
	roster.add_child(_readiness)
	_composition.custom_minimum_size = Vector2(180, 44)
	roster.add_child(_composition)
	_accounts.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_accounts.theme_type_variation = &"PKDossierCaption"
	_accounts.tooltip_text = "近 30 日实付军饷为本军团历史开销，满编日成本按当前定额估算。"
	roster.add_child(_accounts)
	var drawer_bar := UIControlParts.h_flow_container()
	drawer_bar.add_theme_constant_override("h_separation", 14)
	roster.add_child(drawer_bar)
	_show_history = _button(drawer_bar, "军团纪要", _refresh_drawers)
	_show_history.toggle_mode = true
	MilitaryPaperStyle.ink_link(_show_history)
	roster.add_child(_history)
	roster.add_child(_batch)


func _build_editor() -> void:
	var editor := _card()
	_form_card = editor.get_parent()
	_form_card.content_margin = Vector4(14, 10, 14, 10)
	_form_card.edge = "cinnabar"
	_form_card.size_flags_stretch_ratio = 1.65
	editor.add_theme_constant_override("separation", 5)
	var form_head := UIControlParts.h_box_container()
	form_head.add_theme_constant_override("separation", 8)
	editor.add_child(form_head)
	form_head.add_child(MilitaryPaperStyle.sticker("military.plan.share", 28))
	_form_heading.text = "新建军团"
	_form_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	MilitaryPaperStyle.title(_form_heading, 19)
	form_head.add_child(_form_heading)
	_back = _button(form_head, "返回概况", _close_form)
	_back.visible = false
	MilitaryPaperStyle.ink_link(_back)
	var header := UIControlParts.h_flow_container()
	header.add_theme_constant_override("h_separation", 8)
	editor.add_child(header)
	_title.placeholder_text = "军团名称"
	_title.max_length = 48
	_title.text_changed.connect(func(value):
		_title.tooltip_text = value
		_mark_dirty())
	_title.custom_minimum_size.x = 200
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	for priority in ["补员 · 低", "补员 · 普通", "补员 · 高"]:
		_priority.add_item(priority)
	_priority.tooltip_text = "补员优先级"
	_priority.select(1)
	_priority.item_selected.connect(func(_idx): _mark_dirty())
	header.add_child(_priority)
	var sizing := UIControlParts.v_box_container()
	sizing.add_theme_constant_override("separation", 4)
	editor.add_child(sizing)
	_total.value_changed.connect(func(_value):
		_mark_dirty()
		_allocate())
	sizing.add_child(_total)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.theme_type_variation = &"PKDossierCaption"
	_hint.visible = false
	sizing.add_child(_hint)
	_grid.columns = 3
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 2)
	editor.add_child(_grid)
	var actions := UIControlParts.h_flow_container()
	actions.add_theme_constant_override("h_separation", 10)
	editor.add_child(actions)
	_save = _button(actions, "创建军团", _commit)
	_save.theme_type_variation = &"PKSealPrimaryButton"
	_revert = _button(actions, "还原", func(): _select(_selected))
	_revert.visible = false
	MilitaryPaperStyle.ink_link(_revert)
	_more = _button(actions, "⋯", _toggle_options)
	_more.toggle_mode = true
	_more.tooltip_text = "复制、存模板或解散"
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
	_rail.visible = not ViewportProfile.is_portrait(self) and size.x >= 850
	_selector.visible = not _rail.visible
	if not _back: return
	var closing := bool(_rows.get(_selected, {}).get("closing", false))
	_summary_card.visible = _selected != 0
	_form_card.visible = not closing
	_form_spacer.visible = false
	_back.visible = false
	_adjust.visible = false
	_identity.visible = true


func _card() -> VBoxContainer:
	var card := MilitaryFramePanel.new()
	card.content_margin = Vector4(16, 14, 16, 14)
	_sheets.add_child(card)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var body := UIControlParts.v_box_container()
	body.add_theme_constant_override("separation", 10)
	card.add_child(body)
	return body


func _button(parent: Control, text: String, action: Callable) -> Button:
	var button := UIControlParts.button()
	button.text = text
	button.custom_minimum_size.y = 32
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func refresh(vm) -> void:
	var snap: Dictionary = vm.snapshot()
	_soldiers_total = int(snap.get("soldiers_total", 0))
	_soldiers_garrisoned = int(snap.get("soldiers_garrisoned", 0))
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
	var militia_idx: int = vm.militia_index() if vm.has_method("militia_index") else -1
	_gate_hint = "请先研究「%s」以解锁民兵与军团编组。" % vm.technology_name(vm.unit_unlock_tech(militia_idx)) \
		if militia_idx >= 0 and not bool(vm.unit_unlocked(militia_idx)) else ""
	var reset := owner != _owner or _selector.item_count == 0
	_owner = owner
	var changed := units != _catalog_key or reset
	var shares := {}
	var target := _total.value
	var old_restricted := _restricted.keys()
	if changed and not reset:
		for unit in _weights:
			shares[unit] = _weights[unit]
	if changed:
		var draft := _pairs()
		_catalog_key = units
		_unit_names.clear()
		_batch.unit_names.clear()
		for unit in units:
			_unit_names[unit[0]] = unit[1]
			_batch.unit_names[unit[0]] = unit[1]
		for child in _grid.get_children():
			_grid.remove_child(child)
			child.queue_free()
		_counts.clear()
		_fields.clear()
		_weights.clear()
		_previews.clear()
		_meters.clear()
		_restricted.clear()
		for unit in units:
			var unit_id := int(unit[0])
			var line := UIControlParts.h_box_container()
			line.custom_minimum_size.x = 130
			_grid.add_child(line)
			var key := String(vm.unit_icon(unit_id)) if vm.has_method("unit_icon") else "military.unit.line"
			line.add_child(MilitaryPaperStyle.sticker(key, 28))
			var label := UIControlParts.label()
			label.text = unit[1]
			label.custom_minimum_size.x = 76
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			line.add_child(label)
			var meter := ShareTrack.new()
			meter.setup(unit_id)
			_grid.add_child(meter)
			meter.value_changed.connect(_move_share.bind(unit_id))
			_meters[unit_id] = meter
			var column := UIControlParts.v_box_container()
			column.custom_minimum_size.x = 136
			column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			_grid.add_child(column)
			_counts[unit_id] = 0
			if unit[2]:
				var preview := UIControlParts.label()
				preview.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				preview.theme_type_variation = &"PKDossierCaption"
				column.add_child(preview)
				_previews[unit_id] = preview
				_weights[unit_id] = 0
			else:
				label.text += " · 不可补充"
				var heads := UIControlParts.spin_box()
				heads.min_value = 0
				heads.max_value = 0
				heads.custom_minimum_size.x = 136
				heads.suffix = "人"
				heads.tooltip_text = "历史兵种不可补充，只可保留或缩减。"
				heads.value_changed.connect(_change_restricted.bind(unit_id))
				column.add_child(heads)
				_fields[unit_id] = heads
				_restricted[unit_id] = line
		_set_pairs(draft)
	var next := {}
	for key in ["corps", "corps_templates"]:
		for row in snap.get(key, []):
			var item: Dictionary = row.duplicate()
			item.template = key == "corps_templates"
			next[int(row.id)] = item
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
	else:
		_roster.set_rows(_rows, _zones, _selected)
	if reset or (_selected != 0 and not _rows.has(_selected)):
		_select(0)
	elif not _dirty and old_pairs != _rows.get(_selected, {}).get("int_pairs", PackedInt32Array()):
		_select(_selected)
	else:
		_sync_summary()
		if changed:
			_from_counts()
			if not shares.is_empty() and old_restricted == _restricted.keys():
				_total.set_value_no_signal(maxi(_restricted_total(), int(target)))
				for unit in _weights:
					_weights[unit] = int(shares.get(unit, 0))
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
	for index in _selector.item_count:
		_list.add_item("  " + _selector.get_item_text(index))
		_list.set_item_metadata(index, _selector.get_item_metadata(index))
	_roster.set_rows(_rows, _zones, _selected)


func _ratio(value: int) -> String:
	return "—" if value < 0 else ("100%" if value >= 65536 else "%d%%" % mini(99, roundi(value * 100.0 / 65536)))


func _refresh_drawers() -> void:
	var row: Dictionary = _rows.get(_selected, {})
	var live: bool = not row.is_empty() and not row.get("template", false) and not row.get("closing", false)
	_field.visible = live
	_field.disabled = not live or row.army_handles.is_empty()
	_field.tooltip_text = "等待兵员到位" if _field.disabled else "在地图上行军、驻防、侦查或整编"
	for item in [_readiness, _accounts, _show_history]:
		item.visible = live
	_history.visible = live and _show_history.button_pressed
	StrengthChart.apply_composition(_composition, row, _unit_names)
	if not live: return
	if _history.visible: _history.set_history(row)
	var front := int(row.get("front_id", 0))
	var place := "预备队" if not front else (
		"%s 战线" % str(_zones[front]) if _zones.has(front) else "战线 #%d" % front)
	var fill_key := String(row.get("fill_status", ""))
	var fill: String = "预计 %d 日后满编" % row.fill_days if fill_key == "marching" else FILL.get(fill_key, "满编日未定")
	var activity_text: String = FrontCommand.ACTIVITY[int(row.get("activity", 0))]
	if row.get("scouting_heads", 0) > 0:
		activity_text = "整团侦查中"
	elif not front and row.get("marching_heads", 0) > 0:
		activity_text = "行军中"
	var pills := StrengthChart.build_pills(row, place, activity_text, fill)
	_readiness.display(row, "%s　·　%s　·　%s" % [place, activity_text, fill], _ratio, pills)
	_accounts.visible = row.has("paid_payroll_30")
	if _accounts.visible:
		_accounts.text = "近 30 日　归队 %d 人　战损 %d 人　实付军饷 %s" % [row.arrived_30, row.losses_30,
			MilitaryViewModel._money_text(row.paid_payroll_30)]
		if row.get("quota_daily_cost", -1) >= 0:
			_accounts.text += "　·　满编日成本估计 %s" % MilitaryViewModel._money_text(row.quota_daily_cost)


func _sync_summary() -> void:
	_refresh_drawers()
	_roster.set_selected(_selected)
	for index in _selector.item_count:
		if _selector.get_item_metadata(index) == _selected:
			_selector.select(index)
			if not _list.is_selected(index):
				_list.select(index)
			break
	var row: Dictionary = _rows.get(_selected, {})
	_heading.text = row.get("name", "")
	if _heading.text.is_empty():
		_heading.text = "新建军团" if not _selected else "第 %d 号编制" % _selected
	_form_heading.text = "新建军团" if not _selected else ("编辑模板" if row.get("template", false) else "调整编制")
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
	_deployment.tooltip_text = "前往战线指挥，部署或撤回该军团。" if _can_deploy else "当前没有战线。"
	_save.disabled = closing or _invalid
	_delete.visible = _selected != 0 and not closing
	if closing: _confirm = false
	if not _confirm: _delete.text = "删除模板" if row.get("template", false) else "解散军团"
	_save.text = "保存编制" if _selected else "创建军团"
	if not _selected: _details.text = ""
	elif closing: _details.text = "解散中　·　尚有 %d 人等待返回驻地。" % (row.actual_heads + row.incoming_heads)
	elif row.template: _details.text = "模板定额 %d 人" % row.target_heads
	else:
		_details.text = "实到 %d / %d 人" % [row.actual_heads, row.target_heads]
		if row.get("incoming_heads", 0): _details.text += "　·　在途 %d 人" % row.incoming_heads
		if row.get("unassigned_heads", 0): _details.text += "　·　待补 %d 人" % row.unassigned_heads
		if row.get("returning_heads", 0) > 0: _details.text += "　·　缩编返驻 %d 人" % row.returning_heads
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
		_counts[unit] = mini(int(_counts.get(unit, 0)), cap)
		field.set_value_no_signal(_counts[unit])
		var shown := cap > 0
		field.visible = shown
		field.get_parent().visible = shown
		_meters[unit].visible = shown
		_restricted[unit].visible = shown
		historical = historical or shown
	if historical:
		_details.text += "　·　历史兵种不可补充，复制时略过。"
	_sync_headcount_context(row)


func _sync_headcount_context(row: Dictionary) -> void:
	var actual := int(row.get("actual_heads", 0))
	var cap := -1
	if _soldiers_total > 0:
		var other_targets := 0
		for id in _rows:
			if id == _selected:
				continue
			var r: Dictionary = _rows[id]
			if not r.get("template", false) and not r.get("closing", false):
				other_targets += int(r.get("target_heads", 0))
		cap = maxi(actual, maxi(_soldiers_garrisoned + actual, _soldiers_total - other_targets))
	var unit_cost := -1.0
	var q_cost := int(row.get("quota_daily_cost", -1))
	var t_heads := int(row.get("target_heads", 0))
	if q_cost >= 0 and t_heads > 0:
		unit_cost = MilitaryViewModel.money(q_cost) / float(t_heads)
	_total.set_context(actual, cap, unit_cost)


func _mark_dirty() -> void:
	if _editing:
		return
	_dirty = true
	if _revert != null:
		_revert.visible = _selected != 0 and _dirty


func _select(id: int) -> void:
	_more.button_pressed = false
	_options.hide()
	_confirm = false
	_dirty = false
	if _revert != null:
		_revert.visible = false
	_show_history.button_pressed = false
	_selected = id
	var row: Dictionary = _rows.get(id, {})
	_editing = true
	_title.text = row.get("name", "")
	_title.tooltip_text = _title.text
	_priority.select(row.get("priority", 1))
	_editing = false
	_feedback.text = ""
	_feedback.hide()
	_sync_summary()
	_set_pairs(row.get("int_pairs", PackedInt32Array()))
	_form_open = true
	_layout()


func _set_pairs(pairs: PackedInt32Array) -> void:
	_editing = true
	for unit in _counts:
		_counts[unit] = 0
	for i in range(0, pairs.size(), 2):
		if _counts.has(pairs[i]):
			_counts[pairs[i]] = pairs[i + 1]
	for unit in _fields:
		_fields[unit].set_value_no_signal(_counts.get(unit, 0))
	_editing = false
	_from_counts()


func _pairs(new_record := false) -> PackedInt32Array:
	var pairs := PackedInt32Array()
	for unit in _counts:
		if new_record and _restricted.has(unit): continue
		var count := int(_counts[unit])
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
	_selected = 0
	_title.text = ""
	_title.tooltip_text = ""
	_sync_summary()
	_from_counts()
	_open_form()
	_feedback.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
	_feedback.visible = true
	_feedback.text = "已复制可补充兵种，确认后创建独立军团。"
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
	if result.get("ok", false):
		_feedback.text = ""
		_feedback.hide()
		_dirty = false
		if _revert != null:
			_revert.visible = false
	else:
		_feedback.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
		var msg := String(result.get("message", ""))
		_feedback.text = msg if not msg.is_empty() else "未能执行该操作。"
		_feedback.show()
		_reveal(_feedback)


func _restricted_total() -> int:
	var fixed := 0
	for unit in _restricted:
		if _restricted[unit].visible: fixed += int(_counts.get(unit, 0))
	return fixed


func _change_restricted(value: float, unit: int) -> void:
	if _editing: return
	var previous := int(_counts.get(unit, 0))
	var next := int(value)
	if next == previous: return
	_counts[unit] = next
	var fixed := _restricted_total()
	_editing = true
	_total.min_value = fixed
	_total.value = maxi(fixed, int(_total.value) + (next - previous))
	_editing = false
	_allocate()


# These are form units, not recruitment decisions. The executor receives the
# same sorted integer quotas as before and still validates every command.
func _from_counts() -> void:
	if _editing: return
	_editing = true
	var total := 0
	var fixed := 0
	var divisor := 0
	for unit in _counts:
		var n := int(_counts[unit])
		total += n
		if _restricted.has(unit):
			fixed += n
			continue
		while n > 0:
			var rest := divisor % n
			divisor = n
			n = rest
	_total.min_value = fixed
	_total.value = total
	var first := true
	for unit in _weights:
		@warning_ignore("integer_division")
		_weights[unit] = int(_counts[unit]) / divisor if divisor else int(first)
		first = false
	_editing = false
	_show_allocation()


func _allocate() -> void:
	if _editing: return
	var parts := 0
	for w in _weights.values(): parts += int(w)
	var remaining := maxi(0, int(_total.value) - _restricted_total())
	if parts == 0 and remaining > 0:
		_show_allocation(true)
		return
	_editing = true
	ShareTrack.allocate_heads(remaining, _weights, _counts, parts)
	_editing = false
	_show_allocation()


func _show_allocation(invalid := false) -> void:
	var fixed := _restricted_total()
	var locked_empty := _weights.is_empty() and fixed == 0 and not _gate_hint.is_empty()
	_invalid = invalid or locked_empty
	_save.disabled = _invalid or bool(_rows.get(_selected, {}).get("closing", false))
	_template_save.disabled = _invalid
	_copy_button.disabled = _invalid
	var total := 0
	for n in _counts.values(): total += int(n)
	var parts := 0
	for w in _weights.values(): parts += int(w)
	var unlocked_count := _weights.size()
	var single_unlocked := unlocked_count <= 1 and fixed == 0
	for unit in _counts:
		var n := int(_counts[unit])
		var restricted := _restricted.has(unit)
		var meter: HSlider = _meters[unit]
		meter.visible = _restricted[unit].visible if restricted else not single_unlocked
		meter.editable = not restricted and unlocked_count > 1
		var portion := float(n) / maxi(1, total) if restricted else float(_weights[unit]) / maxi(1, parts)
		meter.set_value_no_signal(roundi(portion * 100))
		meter.queue_redraw()
		if restricted: continue
		var share := ("%.1f" % (100.0 * n / total)).trim_suffix(".0") + "%" if total else (
			("%.1f" % (100.0 * portion)).trim_suffix(".0") + "%" if parts else "—")
		_previews[unit].text = "—" if invalid else (
			"%d 人" % n if single_unlocked else (
				"%s · %d 人" % [share, n] if n else ("%s · 0 人" % share if total == 0 and parts > 0 and _weights[unit] > 0 else "0 人")))
	_hint.visible = _invalid or fixed > 0
	_hint.text = (_gate_hint if locked_empty else ("请分配兵种比例" if not _weights.is_empty() else "暂无可补充兵种")) if _invalid else (
		"含历史兵种 %d 人（仅可缩减）" % fixed if fixed > 0 else "")


func _move_share(value: float, unit: int) -> void:
	if _editing or _restricted.has(unit) or not _weights.has(unit): return
	_mark_dirty()
	if ShareTrack.rebalance(roundi(value), unit, _weights, _meters[unit]):
		_allocate()
	else:
		_show_allocation()
