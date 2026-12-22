extends RefCounted

## 右侧栏军团整编控件：默认 50% 纸条拆分滑轨、同格合并、编制/部署快捷入口。
## 拆分与合并收在可展开的整编区，不占高频指挥热区。

class _SplitSlider extends HSlider:
	func _init() -> void:
		min_value = 1
		max_value = 1
		step = 1
		rounded = true
		scrollable = false
		custom_minimum_size = Vector2(96, 28)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for key in ["slider", "grabber_area", "grabber_area_highlight"]:
			add_theme_stylebox_override(key, StyleBoxEmpty.new())
		var blank := ImageTexture.create_from_image(Image.create_empty(16, 16, false, Image.FORMAT_RGBA8))
		for key in ["grabber", "grabber_highlight", "grabber_disabled"]:
			add_theme_icon_override(key, blank)

	func _draw() -> void:
		var start := Vector2(8, floorf(size.y * 0.5))
		var span := maxf(8.0, size.x - 16.0)
		var tip := Vector2(start.x + span * ratio, start.y)
		var track := Rect2(Vector2(start.x, start.y - 3.5), Vector2(span, 7.0))
		MilitaryPaperStyle.paper_bar(self, track, UITokens.DOSSIER_TRACK, 5, 3.5)
		if tip.x > start.x + 1.0:
			MilitaryPaperStyle.paper_bar(self, Rect2(track.position, Vector2(tip.x - start.x, 7.0)),
				UITokens.DOSSIER_VERDIGRIS, 11, 3.5)
		if editable:
			draw_circle(tip + Vector2(0, 1.5), 7.5, Color(0.2, 0.1, 0, 0.18), true, -1, true)
			draw_circle(tip, 7.0, Color("fff3d4"), true, -1, true)
			draw_arc(tip, 6.0, 0.0, TAU, 20, UITokens.DOSSIER_VERDIGRIS, 2.0, true)
			draw_circle(tip, 2.2, UITokens.DOSSIER_VERDIGRIS, true, -1, true)


var _field_controls := UIControlParts.v_box_container()
var _reorg_box := UIControlParts.v_box_container()
var heads: HSlider = _SplitSlider.new()
var _split_left := UIControlParts.label()
var _split_right := UIControlParts.label()
var _split := UIControlParts.button()
var _merge := UIControlParts.button()
var _targets := UIControlParts.option_button()
var _links: HFlowContainer
var _merge_choices := {}
var _merge_confirm := 0
var _deployment: Button
var _total_heads := 0
var _user_moved := false
var _last_corps := 0


func build(panel) -> void:
	_field_controls.add_theme_constant_override("separation", 6)
	panel._army_group.add_child(_field_controls)
	panel._army_group.move_child(_field_controls, 0)

	_reorg_box.visible = false
	_reorg_box.add_theme_constant_override("separation", 6)
	_field_controls.add_child(_reorg_box)

	var numbers := UIControlParts.h_box_container()
	numbers.add_theme_constant_override("separation", 6)
	_reorg_box.add_child(numbers)
	_split_left.theme_type_variation = &"PKDossierCaption"
	_split_left.custom_minimum_size.x = 34
	_split_left.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	numbers.add_child(_split_left)
	heads.value_changed.connect(func(_v: float):
		_user_moved = true
		_update_split_labels())
	numbers.add_child(heads)
	_split_right.theme_type_variation = &"PKDossierCaption"
	_split_right.custom_minimum_size.x = 34
	numbers.add_child(_split_right)
	_split.text = "拆分"
	_split.pressed.connect(panel._emit_action.bind(&"split", {}))
	numbers.add_child(_split)

	var merge_row := UIControlParts.h_box_container()
	merge_row.add_theme_constant_override("separation", 6)
	_reorg_box.add_child(merge_row)
	_targets.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_targets.fit_to_longest_item = false
	_targets.item_selected.connect(func(_index): _reset_merge())
	merge_row.add_child(_targets)
	_merge.text = "合并"
	_merge.pressed.connect(_confirm_merge.bind(panel))
	merge_row.add_child(_merge)

	_links = UIControlParts.h_flow_container()
	_links.add_theme_constant_override("h_separation", 6)
	_field_controls.add_child(_links)
	for action in [&"manage", &"deploy"]:
		var link := UIControlParts.button()
		link.text = "编制" if action == &"manage" else "选择进攻目标"
		link.tooltip_text = "打开战争与战线，选择军团驻守的战线和战略目标。" if action == &"deploy" \
			else "打开军团编制与纪要。"
		link.pressed.connect(panel._emit_action.bind(action, {}))
		if action == &"deploy":
			_deployment = link
		_links.add_child(link)
	for button in [_split, _merge] + _links.get_children():
		panel._apply_command_button_style(button, false)
		button.custom_minimum_size.y = 34
	_deployment.theme_type_variation = &"PKSealPrimaryButton"


func set_reorg_open(open: bool) -> void:
	_reorg_box.visible = open


func is_reorg_open() -> bool:
	return _reorg_box.visible


func _update_split_labels() -> void:
	var split_n := int(heads.value)
	var keep_n := maxi(0, _total_heads - split_n)
	_split_left.text = "%d" % keep_n
	_split_right.text = "%d" % split_n
	heads.queue_redraw()


func _reset_merge() -> void:
	_merge_confirm = 0
	_merge.text = "合并"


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
	panel._area_button.tooltip_text = "原地固守" if field else "点选控制中心"
	panel._move_button.tooltip_text = "点选目的地；战时点选不连续的敌方地块可开辟新战线"
	panel.get_node("%SameCellTag").text = "同格军团" if field else "同格部队"
	if not field:
		_links.visible = false
		return
	var cid := int(payload.get("corps_id", 0))
	if cid != _last_corps:
		_last_corps = cid
		_user_moved = false
		_reorg_box.visible = false
	_deployment.disabled = not payload.has_fronts
	_deployment.tooltip_text = "无活跃战线" if _deployment.disabled else "打开战争与战线，选择驻守战线和进攻目标"
	_links.visible = true
	_total_heads = int(payload.heads)
	heads.get_parent().visible = _total_heads > 1
	heads.max_value = maxi(1, _total_heads - 1)
	if not _user_moved:
		heads.set_value_no_signal(maxi(1, _total_heads / 2))
	elif heads.value > heads.max_value:
		heads.set_value_no_signal(heads.max_value)
	_update_split_labels()
	_split.disabled = not payload.split_error.is_empty()
	_split.tooltip_text = payload.split_error if _split.disabled else "拆出 %d 人" % int(heads.value)
	if _merge_choices != payload.targets:
		_reset_merge()
		_merge_choices = payload.targets
		_targets.clear()
		for id in _merge_choices:
			_targets.add_item(_merge_choices[id])
			_targets.set_item_metadata(_targets.item_count - 1, id)
	_targets.get_parent().visible = not _merge_choices.is_empty()
	_merge.disabled = bool(payload.get("merge_disabled", panel._move_button.disabled))


func reset() -> void:
	_user_moved = false
	_last_corps = 0
	_reorg_box.visible = false
	heads.set_value_no_signal(1)
	_reset_merge()
