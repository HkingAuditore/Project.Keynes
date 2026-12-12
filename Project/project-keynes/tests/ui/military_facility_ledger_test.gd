extends "res://tests/ui/military_cell_ledger_test.gd"


func _run() -> void:
	await _test_facilities()
	for failure in _failures:
		push_error(failure)
	print("[military-facility-ledger] failures: %d" % _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _test_facilities() -> void:
	var catalog := _catalog()
	var roles := ["supply_warehouse", "transport_hub", "supply_station"]
	for i in range(3):
		var facility: Dictionary = catalog.state_buildings[0].duplicate(true)
		facility.merge({"id": roles[i], "role": i + 3, "name": roles[i], "capacity": 10000,
			"tier": 0, "unlock_tech_id": "tech.warehouse"}, true)
		catalog.state_buildings.append(facility)
	var snapshot := _snapshot()
	snapshot.maintenance = [{"kind": 0, "cell": CELL, "object_id": 5, "units": 2}]
	var model: Dictionary = _view_model(PackedStringArray(["tech.warehouse"]), snapshot,
		true, false, catalog).military_cell
	var rows: Array = model.buildings
	if rows.size() != 6:
		_failures.append("three new facility roles must not replace existing roles")
		return
	for i in range(3):
		if rows[3+i].role != roles[i] or rows[3+i].target != 5+i or "训练" in rows[3+i].effect:
			_failures.append("wrong facility action or effect: %s" % str(rows[3+i]))
	if rows[3].count != 2 or rows[3].demolish_target != 5 or rows[3].action != "rebuild":
		_failures.append("warehouse stack must use the published maintenance group")
	var ledger = LEDGER_SCENE.instantiate()
	get_root().add_child(ledger)
	ledger.set_model(model)
	await process_frame
	var first: Array = ledger.building_rows().duplicate()
	ledger.set_model(model)
	if first.size() != 6 or first != ledger.building_rows():
		_failures.append("ledger must reuse all six rows")
	ledger.queue_free()
