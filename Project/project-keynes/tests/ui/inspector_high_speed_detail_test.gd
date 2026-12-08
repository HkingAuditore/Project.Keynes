extends "res://tests/ui/inspector_live_patch_test.gd"

## 高倍速（>=4x）下 worker 贴图按 200ms 节流（world_runtime_adapters.gd），
## 真实窗口里已绘制帧的 day / vision_revision 会长期落后于 received_day /
## map.vision_revision，displayed_fields_current() 因此长时间为假。旧代码把
## 对象详情点击门控在这个条件上，延后时又没排重试，于是高倍速下点建筑、人口
## 等行进不了详情。headless 的 bind_map() 不挂 MapDrawnFrame，所以原有 50x
## 回归看不到这个门控；这里手动挂一张落后帧来复现真实窗口的状态。

class ReadyViewModel extends CellInspectorViewModel:
	var ready_categories: Dictionary = {}

	func _build_tab_category(_cell: HexCell, tab_id: String) -> Dictionary:
		return (ready_categories.get(tab_id, {}) as Dictionary).duplicate(true)


class TestUI extends GameUIManager:
	func _ready() -> void:
		pass


func _run() -> void:
	var failures := PackedStringArray()
	root.size = Vector2i(1280, 720)
	var stage := Control.new()
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.theme = load("res://assets/themes/player_session_theme.tres") as Theme
	root.add_child(stage)
	var panel := (load("res://scenes/ui/inspector_panel.tscn") as PackedScene).instantiate() as InspectorPanel
	stage.add_child(panel)

	var map := MapData.new(1, 1)
	map.visible_arr = PackedByteArray([1])
	map.explored_arr = PackedByteArray([1])
	map.vision_revision = 9
	var cell := HexCell.new(0, 0)
	cell.index = 0
	# 模拟 >=4x 的节流贴图：已绘制在第 12 日、revision 6，最新提交已到 24 日。
	var frame := MapDrawnFrame.new()
	frame.attach(map)
	frame.valid = true
	frame.day = 12
	frame.received_day = 24
	frame.vision_revision = 6
	frame.visible = PackedByteArray([1])
	frame.explored = PackedByteArray([1])
	# 复现条件：严格门控为假，但已发布的绘制帧仍可读。
	if VisionSolver.displayed_fields_current(map):
		failures.append("lagging high-speed drawn frame was treated as current")
	if not VisionSolver.displayed_fields_available(map):
		failures.append("valid published drawn frame was rejected for UI reads")

	var vm := ReadyViewModel.new()
	vm.set_context(map, null, null, null, 0.42, 22.0)
	vm.ready_categories = {
		"population": _population_category(0.0),
		"buildings": _building_category(0.0),
	}
	var model := _make_model()
	model["cell_index"] = 0
	var ui := TestUI.new()
	stage.add_child(ui)
	ui._map = map
	ui._right_panel = panel
	ui._selected_cell = cell
	ui._inspector_view_model = vm
	panel.set_model_for_selection(model)
	await process_frame

	for request in [
		{"kind": "cohort", "row_id": "cohort_1", "profession_id": "profession.worker"},
		{"kind": "building", "row_id": "building_1"},
	]:
		if request.kind == "cohort":
			panel.select_tab("population")
		else:
			panel.select_tab("buildings")
		await process_frame
		ui._on_object_details_requested(request)
		await process_frame
		if not ui._pending_object_request.is_empty():
			failures.append("%s click was deferred instead of answered at high speed" % request.kind)
		if not panel.detail_open():
			failures.append("%s detail did not open behind a lagging drawn frame" % request.kind)
		# 打开之后仍能按已发布状态刷新，不能因为贴图落后就停住或收起。
		ui._refresh_object_detail(true)
		if not panel.detail_open():
			failures.append("%s detail refresh stalled behind a lagging drawn frame" % request.kind)
		panel.close_detail(false)
		await process_frame

	frame.detach(map)
	ui.queue_free()
	stage.queue_free()
	for failure in failures:
		push_error("[inspector-high-speed-detail] FAIL: %s" % failure)
	print("[inspector-high-speed-detail] %s" % ("PASS" if failures.is_empty() else "FAIL"))
	quit(0 if failures.is_empty() else 1)
