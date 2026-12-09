extends PanelContainer

## 行政区划手动划界的确认条:地图下方居中的小浮条,显示本次划界的格数、费用、
## 现金与警告,提供「确认划界」与「取消」。只渲染后台预览给出的结果,
## 不读模拟状态做判断,按钮只把玩家请求转发给 `district_boundary_brush_routes.gd`。

signal confirm_pressed
signal cancel_pressed

var _title: Label
var _meta: Label
var _confirm: Button
var _cancel: Button


func _init() -> void:
	name = "DistrictBoundaryBar"
	mouse_filter = Control.MOUSE_FILTER_STOP
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	z_index = 40
	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	margin.add_child(row)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(texts)
	_title = Label.new()
	_title.theme_type_variation = &"PKDossierTitle"
	texts.add_child(_title)
	_meta = Label.new()
	_meta.theme_type_variation = &"PKDossierCaption"
	_meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_meta.custom_minimum_size.x = 360.0
	texts.add_child(_meta)
	_confirm = Button.new()
	_confirm.text = "确认划界"
	_confirm.theme_type_variation = &"PKPrimaryButton"
	_confirm.pressed.connect(func() -> void: confirm_pressed.emit())
	row.add_child(_confirm)
	_cancel = Button.new()
	_cancel.text = "退出"
	_cancel.theme_type_variation = &"PKTabButton"
	_cancel.pressed.connect(func() -> void: cancel_pressed.emit())
	row.add_child(_cancel)
	visible = false


## state: {title, meta, can_confirm, danger}
func show_state(state: Dictionary) -> void:
	_title.text = String(state.get("title", ""))
	_meta.text = String(state.get("meta", ""))
	_meta.theme_type_variation = &"PKDangerText" if bool(state.get("danger", false)) \
		else &"PKDossierCaption"
	_confirm.disabled = not bool(state.get("can_confirm", false))
	_confirm.text = String(state.get("confirm_text", "确认划界"))
	visible = true
	reset_size()


func dismiss() -> void:
	visible = false
