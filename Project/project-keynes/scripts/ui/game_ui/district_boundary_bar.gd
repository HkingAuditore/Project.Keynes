extends PanelContainer

## 行政区划手动划界的确认条:地图下方居中的小浮条,显示本次划界的格数、费用、
## 现金与警告,提供「确认划界」与「取消」。只渲染后台预览给出的结果,
## 不读模拟状态做判断,按钮只把玩家请求转发给 `district_boundary_brush_routes.gd`。

signal confirm_pressed
signal cancel_pressed

var _row: BoxContainer
var _title: Label
var _meta: Label
var _confirm: Button
var _cancel: Button


func _init() -> void:
	name = "DistrictBoundaryBar"
	mouse_filter = Control.MOUSE_FILTER_STOP
	grow_horizontal = Control.GROW_DIRECTION_END
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	z_index = 40
	var content := preload("res://scenes/ui/district_action_content.tscn").instantiate() as MarginContainer
	add_child(content)
	_row = content.get_node("Column/Row")
	_title = _row.get_node("Summary/Title")
	_meta = _row.get_node("Summary/Meta")
	_confirm = _row.get_node("Actions/BtnConfirmDistrictPlan")
	_cancel = _row.get_node("Actions/BtnCancelDistrictPlan")
	_cancel.pressed.connect(func() -> void: cancel_pressed.emit())
	for side in ["left", "right"]:
		content.add_theme_constant_override("margin_" + side, 14)
	for side in ["top", "bottom"]:
		content.add_theme_constant_override("margin_" + side, 8)
	_meta.custom_minimum_size.x = 360.0
	_confirm.text = "确认划界"
	_confirm.custom_minimum_size = Vector2.ZERO
	_cancel.custom_minimum_size = Vector2.ZERO
	_confirm.pressed.connect(func() -> void: confirm_pressed.emit())
	visible = false


func _ready() -> void:
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_reanchor_bottom):
		vp.size_changed.connect(_reanchor_bottom)


## state: {title, meta, can_confirm, danger}
func show_state(state: Dictionary) -> void:
	_title.text = String(state.get("title", ""))
	_meta.text = String(state.get("meta", ""))
	_meta.theme_type_variation = &"PKDangerText" if bool(state.get("danger", false)) \
		else &"PKDossierCaption"
	_confirm.disabled = not bool(state.get("can_confirm", false))
	_confirm.text = String(state.get("confirm_text", "确认划界"))
	visible = true
	_reanchor_bottom()
	call_deferred("_reanchor_bottom")


func _reanchor_bottom() -> void:
	if not is_inside_tree():
		return
	var host := ViewportProfile.safe_size_for(self)
	var narrow := ViewportProfile.is_portrait_size(host) or host.x < 700.0
	if _row != null:
		_row.vertical = narrow
	if _meta != null:
		_meta.custom_minimum_size.x = 0.0 if narrow else clampf(host.x - 280.0, 340.0, 500.0)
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
		offset_top = offset_bottom - maxf(64.0, get_combined_minimum_size().y)
		grow_horizontal = Control.GROW_DIRECTION_END
		grow_vertical = Control.GROW_DIRECTION_BEGIN
		return
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, bottom_gap)
	grow_horizontal = Control.GROW_DIRECTION_END
	grow_vertical = Control.GROW_DIRECTION_BEGIN


func dismiss() -> void:
	visible = false
