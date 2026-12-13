extends "res://tests/country/colonization_workbench_ui_test.gd"
## Exercise the real planner and map click router with the existing quote fixture.
## A visible row alone is insufficient: the submit token must follow both axes.

func _run() -> void:
	var stub := DispatchStub.new()
	stub.count = 10
	var panel := _make_panel(stub)
	var manager := ManagerStub.new()
	root.add_child(manager)
	manager._colonization_panel = panel
	panel.open_target(22)
	panel._on_source_city_selected(panel._source_city.get_item_index(3))
	for handle in range(11, 21):
		var row := panel._quote_row_refs.get("3:%d" % handle) as Button
		if row == null or not row.is_visible_in_tree() or row.disabled:
			_expect("available family %d in the original workbench" % handle, false)
			break
		row.pressed.emit()
		await process_frame
		_check_quote(panel, 22, handle)
	for target in range(30, 40):
		manager.show_cell_panel(_hex_cell(target))
		await process_frame
		_check_quote(panel, target, 20)
	panel.close_panel()
	manager.queue_free()
	panel.queue_free()
	await process_frame
	print("family planning continuity: %d failures" % _failures)
	quit(int(_failures != 0))


func _check_quote(panel: ColonizationPlannerPanel, target: int, handle: int) -> void:
	var quote := panel._selected_quote
	_expect("target %d family %d retains the matching preview and quote" % [target, handle],
		panel.is_visible_in_tree() and not panel.is_target_picking() and not panel._start.disabled
		and panel._target_cell == target and panel._preview_family == handle
		and quote.get("family_handle") == handle and quote.get("source_cell") == 3
		and quote.get("quote_token") == target * 100000 + 3000 + handle)
