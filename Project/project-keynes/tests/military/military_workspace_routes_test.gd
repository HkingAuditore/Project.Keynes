extends SceneTree

const Fixture := preload("res://tests/military/military_workspace_screenshot.gd")
const Workspace := preload("res://scenes/ui/military_workspace.tscn")
var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		push_error(reason)


func _run() -> void:
	var model: Dictionary = Fixture.session_model(Fixture.FixtureSession.new())
	var snap: Dictionary = model.military.snapshot
	snap.corps[0].fill_status = "short"
	snap.corps[0].front_id = 0
	var workspace = Workspace.instantiate()
	root.add_child(workspace)
	workspace.set_model(model)
	var digest = workspace._digest
	_check(digest.visible and digest._lines.get_child_count() == 1, "one published exception")
	digest._lines.get_child(0).pressed.emit()
	_check(workspace.current_chapter() == "corps" and workspace._corps_page._selected == 101,
		"overview links to the affected corps")
	_check(not workspace._army_table.visible and workspace._army_caption.is_visible_in_tree(), "closed archive by default")
	workspace._army_caption.button_pressed = true
	_check(workspace._army_table.is_visible_in_tree() and workspace._army_table.row_count() == 3, "all three dossiers")
	workspace._corps_page._deployment.pressed.emit()
	var menu = workspace._front_command._destination_menu
	_check(workspace.current_chapter() == "corps" and is_instance_valid(menu) and menu.item_count == 2,
		"unassigned corps must choose rather than silently opening the first front")
	if is_instance_valid(menu): menu.hide()
	workspace.open_logistics(0)
	_check(not workspace._army_caption.is_visible_in_tree() and not workspace._army_table.is_visible_in_tree(),
		"no parallel roster in logistics")
	var toggle = workspace._reserve._inventory_toggle
	_check(not workspace._convoy_table.is_visible_in_tree() and "高风险车队 1 支" in toggle.text,
		"keep the risk visible without duplicating the convoy list")
	toggle.button_pressed = true
	_check(workspace._convoy_table.is_visible_in_tree() and workspace._convoy_table.row_count() == 3,
		"inventory disclosure includes all selectable convoy routes")
	var located := []
	workspace.locate_cell_requested.connect(func(cell): located.append(cell))
	workspace._convoy_table.row_selected.emit(502)
	_check(located == [1388], "route selection locates the current convoy cell")
	workspace.select_chapter("forces")
	_check(not workspace._training_table.visible and workspace._training_caption.visible, "training starts folded")
	workspace.select_chapter("overview")
	var notes = workspace._overview_insights
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	for i in notes._row_items.size():
		if notes._row_items[i].get("id") == "equipment":
			_check("科技" not in notes._rows[i].tooltip_text, "no technology tooltip on military insights")
			notes._rows[i].gui_input.emit(click)
			break
	_check(workspace.current_chapter() == "forces" and workspace._training_table.is_visible_in_tree()
		and workspace._training_table.row_count() == snap.training.size(), "equipment warning reveals the full queue")
	snap.training = []
	workspace.refresh_model(model)
	workspace._flush_pending_refresh()
	_check(not workspace._training_card.visible and not workspace._training_caption.button_pressed, "no stale empty drawer")
	await process_frame
	workspace.queue_free()
	await process_frame
	print("military workspace routes: %d failures" % failures)
	quit(int(failures != 0))
