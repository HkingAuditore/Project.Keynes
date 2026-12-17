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

	var content := preload("res://scenes/ui/district_action_content.tscn").instantiate() as MarginContainer
	add_child(content)
	_top_row = content.get_node("Column/Row")
	_title = _top_row.get_node("Summary/Title")
	_meta = _top_row.get_node("Summary/Meta")
	_confirm = _top_row.get_node("Actions/BtnConfirmDistrictPlan")
	_cancel = _top_row.get_node("Actions/BtnCancelDistrictPlan")
	_cancel.pressed.connect(func() -> void: cancel_pressed.emit())
	_reselect = _top_row.get_node("Actions/BtnReselectDistrictPlan")
	_name_row = content.get_node("Column/NameRow")
	_name_input = _name_row.get_node("DistrictNameInput")
	_confirm.pressed.connect(_emit_confirm)
	_reselect.pressed.connect(func() -> void: reselect_pressed.emit())
	_name_input.text_submitted.connect(func(_t: String) -> void: _emit_confirm())
	for button in [_confirm, _reselect, _cancel]:
		UIAnimation.bind_tactile_button(button)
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
	_name_row.visible = locked and bool(state.get("allow_name", false))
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
		_meta.custom_minimum_size.x = 0.0 if narrow else clampf(host.x - 280.0, 340.0, 500.0)
	if _name_input != null:
		_name_input.custom_minimum_size.x = 140.0 if narrow else 220.0
	# Leave the bottom navigation accessible on desktop.
	var bottom_gap := 20 if narrow else (104 if host.y >= 600.0 else 36)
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
		offset_bottom = -bottom_gap
		offset_top = offset_bottom - maxf(68.0, get_combined_minimum_size().y)
		grow_horizontal = Control.GROW_DIRECTION_END
		grow_vertical = Control.GROW_DIRECTION_BEGIN
		return
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, bottom_gap)
	grow_horizontal = Control.GROW_DIRECTION_END
	grow_vertical = Control.GROW_DIRECTION_BEGIN


func dismiss() -> void:
	clear_name_input()
	visible = false
