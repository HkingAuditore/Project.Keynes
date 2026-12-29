extends SceneTree

const InspectorListSort = preload("res://scripts/ui/components/dossier/inspector_list_sort.gd")
const ColumnHeaderScene = preload("res://scenes/ui/inspector_column_header.tscn")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var failures := PackedStringArray()
	_test_cohort_sort(failures)
	_test_market_sort(failures)
	_test_building_sort(failures)
	_test_missing_values_go_last(failures)
	await _test_header_toggle_and_signals(failures)
	if not failures.is_empty():
		for msg in failures:
			push_error("inspector_list_sort_test: " + msg)
		quit(1)
		return
	print("inspector_list_sort_test: PASS")
	quit(0)


func _ids(rows: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for raw in rows:
		out.append(String((raw as Dictionary).get("id", "")))
	return out


func _test_cohort_sort(failures: PackedStringArray) -> void:
	var rows := [
		{"id": "a", "name": "商人", "population_raw": 10, "wealth_raw": 50.0, "satisfaction_float": 0.7},
		{"id": "b", "name": "农民", "population_raw": 100, "wealth_raw": 5.0, "satisfaction_float": 0.3},
		{"id": "c", "name": "工匠", "population_raw": 40, "wealth_raw": 20.0, "satisfaction_float": 0.9},
	]
	if _ids(InspectorListSort.sort_rows("cohort_rows", rows, "population", true)) != PackedStringArray(["b", "c", "a"]):
		failures.append("cohort population desc mismatch")
	if _ids(InspectorListSort.sort_rows("cohort_rows", rows, "population", false)) != PackedStringArray(["a", "c", "b"]):
		failures.append("cohort population asc mismatch")
	if _ids(InspectorListSort.sort_rows("cohort_rows", rows, "wealth", true)) != PackedStringArray(["a", "c", "b"]):
		failures.append("cohort wealth desc mismatch")
	if _ids(InspectorListSort.sort_rows("cohort_rows", rows, "satisfaction", true)) != PackedStringArray(["c", "a", "b"]):
		failures.append("cohort satisfaction desc mismatch")
	if _ids(InspectorListSort.sort_rows("cohort_rows", rows, "", true)) != PackedStringArray(["a", "b", "c"]):
		failures.append("empty sort column should preserve input order")


func _test_market_sort(failures: PackedStringArray) -> void:
	var rows := [
		{"id": "m1", "name": "木", "stock_units_float": 12.0, "price_float": 2.0},
		{"id": "m2", "name": "粮", "stock_units_float": 80.0, "price_float": 1.2},
		{"id": "m3", "name": "铜", "stock_units_float": 3.0, "price_float": 9.5},
	]
	if _ids(InspectorListSort.sort_rows("market_rows", rows, "stock", true)) != PackedStringArray(["m2", "m1", "m3"]):
		failures.append("market stock desc mismatch")
	if _ids(InspectorListSort.sort_rows("market_rows", rows, "price", true)) != PackedStringArray(["m3", "m1", "m2"]):
		failures.append("market price desc mismatch")
	if _ids(InspectorListSort.sort_rows("market_rows", rows, "price", false)) != PackedStringArray(["m2", "m1", "m3"]):
		failures.append("market price asc mismatch")


func _test_building_sort(failures: PackedStringArray) -> void:
	var rows := [
		{"id": "b1", "name": "商栈", "count_raw": 4, "profit_raw": 239900},
		{"id": "b2", "name": "狩猎营地", "count_raw": 24, "profit_raw": 454400},
		{"id": "b3", "name": "伐木场", "count_raw": 1, "profit_raw": 258300},
	]
	if _ids(InspectorListSort.sort_rows("building_rows", rows, "count", true)) != PackedStringArray(["b2", "b1", "b3"]):
		failures.append("building count desc mismatch")
	if _ids(InspectorListSort.sort_rows("building_rows", rows, "profit", true)) != PackedStringArray(["b2", "b3", "b1"]):
		failures.append("building profit desc mismatch")
	if _ids(InspectorListSort.sort_rows("building_rows", rows, "profit", false)) != PackedStringArray(["b1", "b3", "b2"]):
		failures.append("building profit asc mismatch")


func _test_missing_values_go_last(failures: PackedStringArray) -> void:
	var rows := [
		{"id": "missing", "name": "在建"},
		{"id": "low", "name": "低", "profit_raw": -10},
		{"id": "high", "name": "高", "profit_raw": 50},
		{"id": "nan_row", "name": "空", "profit_raw": NAN},
	]
	if _ids(InspectorListSort.sort_rows("building_rows", rows, "profit", true)) != PackedStringArray(["high", "low", "missing", "nan_row"]):
		failures.append("missing/NaN rows should be placed last on desc sort")
	if _ids(InspectorListSort.sort_rows("building_rows", rows, "profit", false)) != PackedStringArray(["low", "high", "missing", "nan_row"]):
		failures.append("missing/NaN rows should be placed last on asc sort")


func _test_header_toggle_and_signals(failures: PackedStringArray) -> void:
	var header := ColumnHeaderScene.instantiate() as InspectorColumnHeader
	header.size = Vector2(360.0, InspectorColumnHeader.HEIGHT)
	header.configure_lead_sort("name", false, "按名称")
	header.set_columns("建筑 · 状况 · 岗位", [
		{"id": "count", "text": "数量", "width": 44.0, "default_desc": true},
		{"id": "profit", "text": "利润", "width": 78.0, "default_desc": true},
	])
	root.add_child(header)
	await process_frame
	if header.mouse_filter != Control.MOUSE_FILTER_STOP:
		failures.append("sortable column header should accept mouse input")
	var events: Array = []
	header.sort_changed.connect(func(col: String, desc: bool) -> void:
		events.append([col, desc]))
	header._toggle_sort("profit")
	header._toggle_sort("profit")
	header._toggle_sort("name")
	if events.size() != 3:
		failures.append("expected 3 sort_changed signals, got %d" % events.size())
	else:
		if events[0] != ["profit", true]:
			failures.append("first profit click should sort desc, got %s" % [events[0]])
		if events[1] != ["profit", false]:
			failures.append("second profit click should flip to asc, got %s" % [events[1]])
		if events[2] != ["name", false]:
			failures.append("lead name click should default to asc, got %s" % [events[2]])
	header.queue_free()
