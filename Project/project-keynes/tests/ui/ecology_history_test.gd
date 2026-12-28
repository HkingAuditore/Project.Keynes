extends SceneTree

const History = preload("res://scripts/ui/cell_inspector/ecology_history.gd")

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var map := MapData.new(2, 1)
	var cell := HexCell.new()
	cell.index = 0
	assert(map.ecology_history_for(cell).days.is_empty())
	for i in 9:
		var day := 1 + i * 30
		var sample := {"day": day, "vegetation": PackedByteArray([6 if i == 6 else 9, 2]),
			"vitality": PackedByteArray([i * 20, 255])}
		var frame := {"committed_day": day, "ecology_year": 105, "ecology_period": 30,
			"ecology_capacity": 8, "ecology_samples": [sample]}
		map.apply_ecology_display(frame)
		map.apply_ecology_display(frame)
		assert(map.ecology_history_for(cell).days.size() == mini(i + 1, 8))
	var history := map.ecology_history_for(cell)
	assert(history.days[0] == 32 and history.days[-1] == 242)
	var model := History.project(history, 0, 9, 0.5)
	assert(model.changes == 2 and model.segments.size() == 3)
	assert(model.segments[1].start == 182 and model.segments[1].end == 212)
	assert(model.delta == 19) # 同比等距取第 122 日，80/255。
	cell.terrain = TerrainType.TERRAIN.STEPPE
	cell.landform = LandformType.LF.PLAIN
	cell.vegetation = VegetationType.VEG.TEMPERATE_GRASSLAND
	map.vegetation_vitality_arr = PackedFloat32Array([0.5, 1.0])
	map.visible_arr = PackedByteArray([0, 0])
	map.explored_arr = PackedByteArray([0, 0])
	var view := CellInspectorViewModel.new()
	view.set_context(map, null, null, null, 0.42, 22.0)
	assert(view.build_tab_category(cell, "geography").is_empty())
	map.explored_arr[0] = 1
	for visible in [0, 1]:
		map.visible_arr[0] = visible
		var category := view.build_tab_category(cell, "geography")
		var ecology: Dictionary = category.sections.filter(func(s): return s.id == "vegetation_ecology")[0]
		assert(ecology.charts[0].days == history.days and ecology.charts[0].current == 0.5)
		assert(ecology.gauges[0].value == 0.5)
	var panel := preload("res://scenes/ui/inspector_panel.tscn").instantiate() as InspectorPanel
	root.add_child(panel)
	var host := VBoxContainer.new()
	host.size.x = 320
	root.add_child(host)
	panel._build_category_block(host, {"charts": [model]})
	var chart = panel._chart_controls.ecology_history
	await process_frame
	var left := InputEventKey.new()
	left.keycode = KEY_LEFT
	left.pressed = true
	chart._gui_input(left)
	assert(chart._selected_day == 242)
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(chart._x(182), chart._band.get_center().y)
	chart._gui_input(motion)
	assert(chart._selected_day == 182 and chart._tip.text.contains("转变为"))
	map.apply_ecology_display({"committed_day": 242})
	model = History.project(map.ecology_history_for(cell), 0, 9, 0.5)
	panel._apply_category_block_patch({"charts": [model]})
	assert(chart._selected_day == 182 and chart._model.today == 243)
	cell.index = 1
	model = History.project(map.ecology_history_for(cell), 1, 2, 1.0)
	assert(model.changes == 0 and model.delta == 0)
	panel._apply_category_block_patch({"charts": [model]})
	assert(panel._chart_controls.ecology_history == chart and chart._selected_day < 0)
	assert(not chart._tip.visible)
	panel.queue_free()
	host.queue_free()
	map.apply_ecology_display({"committed_day": 0})
	assert(map.ecology_history_for(cell).days.is_empty())
	print("PASS ecology history")
	quit()
