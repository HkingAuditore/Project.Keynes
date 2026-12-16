extends PanelContainer

## 行政区划新设治所与迁治的地图底部二次确认浮条：
## - 悬停阶段：在地图下方就近显示当前悬停地块的预计覆盖格数与人口，视线无需移回侧栏；
## - 单击锁定候选格后：持续固定三色覆盖预览，提供可选区名输入（仅新设）、
##   「确认设立 / 确认迁治」、「重选」与「退出」按钮。
## 只渲染前台整理后的预览摘要，不直接读模拟状态或写命令。

signal confirm_pressed(display_name: String)
signal reselect_pressed
signal cancel_pressed

var _top_row: BoxContainer
var _title: Label
var _meta: Label
var _name_row: Container
var _name_input: LineEdit
var _confirm: Button
var _reselect: Button
var _cancel: Button


func _init() -> void:
	name = "DistrictPlanningBar"
	theme_type_variation = &"PKPaperPopup"
	mouse_filter = Control.MOUSE_FILTER_STOP
	grow_horizontal = Control.GROW_DIRECTION_END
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

	_top_row = BoxContainer.new()
	_top_row.add_theme_constant_override("separation", 10)
	col.add_child(_top_row)

	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_theme_constant_override("separation", 2)
	_top_row.add_child(texts)

	_title = Label.new()
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.theme_type_variation = &"PKDossierTitle"
	texts.add_child(_title)

	_meta = Label.new()
	_meta.theme_type_variation = &"PKDossierCaption"
	_meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_meta.custom_minimum_size.x = 340.0
	texts.add_child(_meta)

	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 8)
	actions.add_theme_constant_override("v_separation", 6)
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_top_row.add_child(actions)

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

	_name_row = HFlowContainer.new()
	_name_row.add_theme_constant_override("h_separation", 8)
	_name_row.add_theme_constant_override("v_separation", 4)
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


func _ready() -> void:
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_reanchor_bottom):
		vp.size_changed.connect(_reanchor_bottom)


func _reanchor_bottom() -> void:
	if not is_inside_tree():
		return
	var host := ViewportProfile.safe_size_for(self)
	var narrow := ViewportProfile.is_portrait_size(host) or host.x < 700.0
	if _top_row != null:
		_top_row.vertical = narrow
	if _meta != null:
		_meta.custom_minimum_size.x = 0.0 if narrow else 340.0
	if _name_input != null:
		_name_input.custom_minimum_size.x = 140.0 if narrow else 220.0
	var max_w := maxf(240.0, host.x - 16.0)
	custom_minimum_size.x = minf(max_w, 560.0) if narrow else 0.0
	reset_size()
	if narrow or size.x > max_w:
		var target_w := minf(max_w, maxf(size.x, minf(max_w, 520.0))) if narrow else max_w
		anchor_left = 0.5
		anchor_right = 0.5
		anchor_top = 1.0
		anchor_bottom = 1.0
		offset_left = -target_w * 0.5
		offset_right = target_w * 0.5
		offset_bottom = -20.0 if narrow else -36.0
		offset_top = offset_bottom - maxf(68.0, get_combined_minimum_size().y)
		grow_horizontal = Control.GROW_DIRECTION_END
		grow_vertical = Control.GROW_DIRECTION_BEGIN
		return
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 36)
	grow_horizontal = Control.GROW_DIRECTION_END
	grow_vertical = Control.GROW_DIRECTION_BEGIN


func dismiss() -> void:
	clear_name_input()
	visible = false
