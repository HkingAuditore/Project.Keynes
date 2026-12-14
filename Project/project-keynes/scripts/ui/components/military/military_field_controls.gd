extends RefCounted

var _field_controls := VBoxContainer.new()
var heads := SpinBox.new()
var _split := Button.new()
var _merge := Button.new()
var _targets := OptionButton.new()
var _merge_choices := {}
var _merge_confirm := 0
var _deployment: Button


func build(panel) -> void:
	panel._army_group.add_child(_field_controls)
	panel._army_group.move_child(_field_controls, 0)
	var numbers := HBoxContainer.new()
	_field_controls.add_child(numbers)
	var caption := Label.new()
	caption.text = "拆分人数"
	caption.theme_type_variation = &"PKDossierCaption"
	numbers.add_child(caption)
	heads.min_value = 1
	heads.rounded = true
	heads.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	numbers.add_child(heads)
	_split.text = "拆分军团"
	_split.pressed.connect(panel._emit_action.bind(&"split", {}))
	numbers.add_child(_split)
	var merge_row := HBoxContainer.new()
	_field_controls.add_child(merge_row)
	_targets.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_targets.fit_to_longest_item = false
	_targets.item_selected.connect(func(_index): _reset_merge())
	merge_row.add_child(_targets)
	_merge.text = "合并军团"
	_merge.pressed.connect(_confirm_merge.bind(panel))
	merge_row.add_child(_merge)
	var links := HFlowContainer.new()
	_field_controls.add_child(links)
	for action in [&"manage", &"deploy"]:
		var link := Button.new()
		link.text = "编制与纪要" if action == &"manage" else "部署战线"
		link.pressed.connect(panel._emit_action.bind(action, {}))
		if action == &"deploy":
			_deployment = link
		links.add_child(link)
	for button in [_split, _merge] + links.get_children():
		panel._apply_command_button_style(button, false)
		button.custom_minimum_size.y = 34


func _reset_merge() -> void:
	_merge_confirm = 0
	_merge.text = "合并军团"


func _confirm_merge(panel) -> void:
	if _targets.selected < 0:
		return
	var source := int(_targets.get_selected_metadata())
	if source != _merge_confirm:
		_merge_confirm = source
		_merge.text = "确认并入"
		return
	_reset_merge()
	panel._emit_action(&"merge", {"count": source})


func refresh(panel, payload: Dictionary) -> void:
	var field := payload.has("corps_id")
	_field_controls.visible = field
	panel._explore_button.text = "侦查" if field else "探路"
	panel._area_button.toggle_mode = not field
	panel._area_button.text = "驻防" if field else "控区"
	panel._area_button.tooltip_text = "停止任务并在当前位置固守" if field else "在地图上点选控制中心"
	panel._move_button.tooltip_text = "在地图上选择军团目的地"
	panel.get_node("%SameCellTag").text = "同格军团" if field else "同格部队"
	if not field:
		return
	_deployment.disabled = not payload.has_fronts
	_deployment.tooltip_text = "当前没有战线。" if _deployment.disabled else "选择战线并调配军团"
	heads.get_parent().visible = payload.heads > 1
	heads.max_value = maxi(1, payload.heads - 1)
	_split.disabled = not payload.split_error.is_empty()
	_split.tooltip_text = payload.split_error if _split.disabled else "将指定人数及对应兵种编制转到新军团"
	if _merge_choices != payload.targets:
		_reset_merge()
		_merge_choices = payload.targets
		_targets.clear()
		for id in _merge_choices:
			_targets.add_item(_merge_choices[id])
			_targets.set_item_metadata(_targets.item_count - 1, id)
	_targets.get_parent().visible = not _merge_choices.is_empty()
	_merge.disabled = panel._move_button.disabled


func reset() -> void:
	heads.value = 1
	_reset_merge()
