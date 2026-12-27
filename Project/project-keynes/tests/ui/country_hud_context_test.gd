extends SceneTree

class GeneratorProbe extends MapGenerator:
	var copies := 0
	func gameplay_start_report() -> Dictionary:
		copies += 1
		return super.gameplay_start_report()
	func get_country_facade():
		return self
	func cell_summary(cell: int) -> Dictionary:
		return {"ok": true, "owned": cell != 3, "country_handle": cell + 1, "country_name": str(cell)}
	func research_snapshot(handle: int) -> Dictionary:
		return {"technology_states": PackedInt32Array([handle])}
	func snapshot(handle: int) -> Dictionary:
		return {"ok": true, "technology_ids": PackedStringArray([str(handle)])}

func _init() -> void:
	var generator := GeneratorProbe.new()
	var model := CountryViewModel.new()
	model._generator = generator
	var failed := false
	for cell in [0, 7, 3, -1, 2]:
		generator._gameplay_start_report = {"ok": cell != 2, "cell": cell}
		var valid: bool = cell == 0 or cell == 7
		var expected := PackedInt32Array([cell + 1]) if valid else PackedInt32Array()
		var ids := PackedStringArray([str(cell + 1)]) if valid else PackedStringArray()
		if model.published_country_name() != (str(cell) if valid else "") \
				or model.player_research_states() != expected or model.player_completed_technology_ids() != ids:
			push_error("Wrong player context for cell %d" % cell)
			failed = true
	if generator.copies != 0:
		push_error("HUD copied the full gameplay report %d times" % generator.copies)
		failed = true
	print("Country HUD context failures: ", failed)
	quit(int(failed))
