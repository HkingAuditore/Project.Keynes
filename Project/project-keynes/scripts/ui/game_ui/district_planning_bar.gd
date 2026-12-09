extends PanelContainer

## 行政区划新设治所与迁治的地图底部二次确认浮条：
## - 悬停阶段：在地图下方就近显示当前悬停地块的预计覆盖格数与人口，视线无需移回侧栏；
## - 单击锁定候选格后：持续固定三色覆盖预览，提供可选区名输入（仅新设）、
##   「确认设立 / 确认迁治」、「重选」与「退出」按钮。
## 只渲染前台整理后的预览摘要，不直接读模拟状态或写命令。

signal confirm_pressed(display_name: String)
signal reselect_pressed
signal cancel_pressed

var _title: Label
var _meta: Label
var _name_row: HBoxContainer
var _name_input: LineEdit
var _confirm: Button
var _reselect: Button
var _cancel: Button


func _init() -> void:
	name = "DistrictPlanningBar"
	theme_type_variation = &"PKPaperPopup"
	mouse_filter = Control.MOUSE_FILTER_STOP
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	z_index = 40

	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 12)
	col.add_child(top_row)

	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_theme_constant_override("separation", 2)
	top_row.add_child(texts)

	_title = Label.new()
	_title.theme_type_variation = &"PKDossierTitle"
	texts.add_child(_title)

	_meta = Label.new()
	_meta.theme_type_variation = &"PKDossierCaption"
	_meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_meta.custom_minimum_size.x = 340.0
	texts.add_child(_meta)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_row.add_child(actions)

	_confirm = Button.new()
	_confirm.name = "BtnConfirmDistrictPlan"
	_confirm.text = "确认设立"
	_confirm.custom_minimum_size = Vector2(104.0, 44.0)
	_confirm.theme_type_variation = &"PKPrimaryButton"
	_confirm.pressed.connect(_emit_confirm)
	UIAnimation.bind_tactile_button(_confirm)
	actions.add_child(_confirm)

	_reselect = Button.new()
	_reselect.name = "BtnReselectDistrictPlan"
	_reselect.text = "重选"
	_reselect.custom_minimum_size = Vector2(68.0, 44.0)
	_reselect.theme_type_variation = &"PKTabButton"
	_reselect.visible = false
	_reselect.pressed.connect(func() -> void: reselect_pressed.emit())
	UIAnimation.bind_tactile_button(_reselect)
	actions.add_child(_reselect)

	_cancel = Button.new()
	_cancel.name = "BtnCancelDistrictPlan"
	_cancel.text = "退出"
	_cancel.custom_minimum_size = Vector2(68.0, 44.0)
	_cancel.theme_type_variation = &"PKTabButton"
	_cancel.pressed.connect(func() -> void: cancel_pressed.emit())
	UIAnimation.bind_tactile_button(_cancel)
	actions.add_child(_cancel)

	_name_row = HBoxContainer.new()
	_name_row.add_theme_constant_override("separation", 8)
	_name_row.visible = false
	col.add_child(_name_row)

	var name_lbl := Label.new()
	name_lbl.text = "区划命名"
	name_lbl.theme_type_variation = &"PKDossierCaption"
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	_name_row.add_child(name_lbl)

	_name_input = LineEdit.new()
	_name_input.name = "DistrictNameInput"
	_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_input.custom_minimum_size = Vector2(220.0, 36.0)
	_name_input.placeholder_text = "可选，留空沿用默认区名"
	_name_input.max_length = 24
	_name_input.text_submitted.connect(func(_t: String) -> void: _emit_confirm())
	_name_row.add_child(_name_input)

	visible = false


func _emit_confirm() -> void:
	if _confirm.disabled:
		return
	var custom_name := _name_input.text.strip_edges() if _name_row.visible else ""
	confirm_pressed.emit(custom_name)


func clear_name_input() -> void:
	if _name_input != null:
		_name_input.text = ""


## state: {title, meta, can_confirm, locked, allow_name, danger, confirm_text}
func show_state(state: Dictionary) -> void:
	_title.text = String(state.get("title", ""))
	_meta.text = String(state.get("meta", ""))
	_meta.theme_type_variation = &"PKDangerText" if bool(state.get("danger", false)) \
		else &"PKDossierCaption"
	var locked := bool(state.get("locked", false))
	var can_confirm := bool(state.get("can_confirm", false))
	_confirm.disabled = not can_confirm
	_confirm.text = String(state.get("confirm_text", "确认设立"))
	_reselect.visible = locked
	_name_row.visible = locked and can_confirm and bool(state.get("allow_name", false))
	visible = true
	move_to_front()
	_reanchor_bottom()
	call_deferred("_reanchor_bottom")


func _reanchor_bottom() -> void:
	if not is_inside_tree():
		return
	reset_size()
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 36)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN


func dismiss() -> void:
	clear_name_input()
	visible = false
