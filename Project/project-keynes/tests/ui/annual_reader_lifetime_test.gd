extends SceneTree

const Scene := preload("res://scenes/ui/annual_report_workspace.tscn")
const Fixture := preload("res://tests/ui/annual_report_test.gd")
const Model := preload("res://scripts/ui/annual_report_view_model.gd")
var failures := 0
var covers := 0
var closed_ids: Array[int] = []


func _initialize() -> void:
	call_deferred("_run")


func _expect(label: String, ok: bool) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", label)


func _run() -> void:
	var modal := Control.new()
	root.add_child(modal)
	modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var workspace := Scene.instantiate() as AnnualReportWorkspace
	modal.add_child(workspace)
	workspace.closed.connect(func(id: int) -> void: closed_ids.append(id))
	var reader := workspace.reader()
	var rail := reader.get("_rail") as AnnualProgressRail
	reader.body().child_entered_tree.connect(func(node: Node) -> void:
		if node is AnnualCoverView:
			covers += 1)
	var model := Model.build(Fixture.fixture())
	var before := workspace.find_children("*", "", true, false).size()
	var start := Time.get_ticks_usec()
	workspace.present(model, true)
	print("present_us=", Time.get_ticks_usec() - start, " covers=", covers)
	_expect("one cover per presentation", covers == 1)
	var initial := reader.sections().size()
	_expect("initial chapters limited to two", initial == 2)
	modal.hide()
	for i in 4:
		await process_frame
	_expect("ancestor hide suspends all three frame callbacks",
		not workspace.is_processing() and not reader.is_processing() and not rail.is_processing())
	_expect("no hidden chapter construction", reader.sections().size() == initial)
	modal.show()
	await process_frame
	await process_frame
	_expect("idle cover resumes without building offscreen chapters",
		reader.sections().size() == initial and reader.is_processing())
	reader.scroll().scroll_vertical = int(reader.scroll().get_v_scroll_bar().max_value)
	await process_frame
	await process_frame
	_expect("reading near the end preloads the next chapter", reader.sections().size() > initial)
	reader.scroll_to_cover(false)
	var built := reader.sections().size()
	reader.scroll_to_chapter(reader.total_chapters() - 1, false)
	_expect("jump does not build the entire book synchronously", reader.sections().size() == built)
	for i in reader.total_chapters() + 3:
		var previous := reader.sections().size()
		await process_frame
		_expect("at most one chapter per frame", reader.sections().size() <= previous + 1)
	_expect("jump reaches final chapter", reader.current_chapter() == reader.total_chapters() - 1)
	reader.scroll_to_chapter(3, true)
	workspace._close()
	for i in 10:
		await process_frame
	var after := workspace.find_children("*", "", true, false).size()
	print("nodes before=", before, " after close=", after, " sections=", reader.sections().size())
	_expect("closed report releases content", reader.body().get_child_count() == 0
		and reader.sections().is_empty() and reader.cover() == null and reader.total_chapters() == 0)
	_expect("confirmation preserves report id", closed_ids == [int(model.id)])
	var count := covers
	workspace._update_layout()
	_expect("resize after close leaves reader empty", covers == count)
	workspace.present(model, false)
	_expect("reopening builds once and starts on the cover", covers == count + 1
		and reader.current_chapter() == -1 and reader.scroll().scroll_vertical == 0)
	workspace._close()
	await process_frame
	await process_frame
	_expect("a quick dismissal leaves no queued chapters", reader.sections().is_empty())
	_expect("caller model survives reuse", model.chapters.size() > 3 and closed_ids.size() == 2)
	modal.queue_free()
	await process_frame
	print("annual reader lifetime failures=", failures)
	quit(1 if failures else 0)
