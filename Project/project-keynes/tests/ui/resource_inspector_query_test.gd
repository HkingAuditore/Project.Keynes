extends SceneTree

class PublishedBuildings extends RefCounted:
	var available := 1
	var requests := 0
	func get_building_cell_snapshot(cell: int) -> Dictionary:
		requests += 1
		if cell != 3:
			return {"ok": false, "read_view_pending": true}
		return {"ok": true, "building_type_ids": PackedStringArray(["mine", "factory"]),
			"building_technology_available": PackedByteArray([available, 1])}

var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	for entry in DCComponentSchema.entries():
		check(is_same(DCComponentSchema.find_by_name(entry.name), entry), str(entry.name))
	check(DCComponentSchema.find_by_name(&"unknown.field").is_empty(), "unknown component")
	var started := Time.get_ticks_usec()
	for i in 100:
		for profile in ResourceProfileRegistry.ordered():
			ResourceProfileRegistry.reserve_map_field(profile)
	print("[reserve-field-us] ", Time.get_ticks_usec() - started)
	var facade := EconomyFacade.new()
	var ext := PublishedBuildings.new()
	facade._world_ext = ext
	facade._catalog = {
		"building_kinds": PackedInt32Array([0, 1]),
		"building_resource_offsets": PackedInt32Array([0, 1, 2]),
		"building_production_resource_ids": PackedInt32Array([0, 1]),
		"building_resource_ids": PackedStringArray(["iron", "coal"]),
	}
	if not facade.has_method("building_extraction_snapshot"):
		check(false, "missing extraction query")
	else:
		check(facade.call("building_extraction_snapshot", 3).is_empty(), "unconfigured")
		check(ext.requests == 0, "unconfigured read")
		facade._configured = true
		var geography = preload("res://scripts/ui/cell_inspector/geography.gd").new()
		for flag in [1, 0, 1]:
			ext.available = flag
			var before := ext.requests
			var lean: Dictionary = facade.call("building_extraction_snapshot", 3)
			check(ext.requests == before + 1, "one published snapshot")
			check(not lean.has("building_type_display_names") and not lean.has("profession_display_names"), "unneeded labels")
			var full := facade.building_cell_snapshot(3)
			var actual: Dictionary = geography._extractable_resource_ids(null, lean)
			check(actual == geography._extractable_resource_ids(null, full), "extraction parity")
			check(actual.ok and actual.ids.has(&"iron") == (flag == 1) and not actual.ids.has(&"coal"), "technology change")
		var pending: Dictionary = facade.call("building_extraction_snapshot", 4)
		check(pending == facade.building_cell_snapshot(4) and pending.read_view_pending, "pending")
	print("[resource-inspector] ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
