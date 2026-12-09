extends RefCounted

## 行政区划工作区的「调整边界」入口:按钮在代码里挂到「迁治」旁,
## 点击后以 `moving_district_id = -目标行政区编号` 请求进入地图划界模式,
## 其余(停靠、叠加层、点击、确认)由 district_boundary_brush_routes.gd 处理。

const META_KEY := &"boundary_button"


static func install(ws) -> void:
	var relocate: Button = ws._btn_relocate
	if relocate == null or relocate.get_parent() == null or ws.has_meta(META_KEY):
		return
	var button := Button.new()
	button.name = "BtnBoundary"
	button.text = "调整边界"
	button.theme_type_variation = &"PKTabButton"
	button.tooltip_text = "在地图上点击相邻地块，把它划入该行政区。每划入或解除一格收取一次行政支出。"
	button.pressed.connect(_on_pressed.bind(ws))
	var parent := relocate.get_parent()
	parent.add_child(button)
	parent.move_child(button, relocate.get_index() + 1)
	ws.set_meta(META_KEY, button)
	UIAnimation.bind_tactile_button(button)


static func sync(ws) -> void:
	if not ws.has_meta(META_KEY):
		return
	var button: Button = ws.get_meta(META_KEY)
	var editing: bool = ws._planning_active and ws._planning_moving_id < 0 \
		and ws._planning_moving_id == -ws._selected_id and ws._selected_id > 0
	button.text = "退出调整边界" if editing else "调整边界"
	button.theme_type_variation = &"PKPrimaryButton" if editing else &"PKTabButton"
	button.visible = ws._selected_id > 0
	button.disabled = ws._selected_id <= 0


static func _on_pressed(ws) -> void:
	var did := int(ws._selected_id)
	if did <= 0:
		return
	if ws._planning_active and ws._planning_moving_id == -did:
		ws.set_planning_mode(false, true)
	else:
		ws.set_planning_mode(true, true, -did)
