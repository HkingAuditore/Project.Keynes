extends "res://tests/technology/technology_eligibility_v2_test.gd"


func _init() -> void:
	_compiled = EconomyCatalogScript.compile_native_catalog()
	var definitions := TechnologyCatalog.public_definitions(_compiled)
	var parents := {}
	for node in definitions:
		parents[node.id] = node.prerequisite_ids
	for goal in ["tech.hand_spinning", "tech.fermentation", "tech.herd_management"]:
		_expect("%s has no indirect crop dependency" % goal, not _requires_crops(parents, goal))
	parents["tech.animal_husbandry"] = PackedStringArray(["tech.rainfed_field_system"])
	_expect("the check catches a shared prerequisite behind an intermediate node",
		_requires_crops(parents, "tech.herd_management"))
	var foundation := PackedStringArray(["tech.early_knowledge_institution",
		"tech.natural_observation", "tech.agrarian_society"])
	var trade := _fixture(foundation, PackedStringArray(["contact.flax"]))
	_expect("fiber contact alone cannot reveal seed breeding", _state(trade, "tech.crop_domestication") == 0)
	_discover(trade, PackedStringArray(["contact.wheat"]))
	_expect("grain contact opens breeding without local grain", _state(trade, "tech.crop_domestication") == 2)
	var textiles := _fixture(foundation + PackedStringArray(["tech.fiber_twisting",
		"tech.stone_knapping", "tech.timber_sawing", "tech.flax_retting"]), PackedStringArray(["bio.flax"]))
	_expect("flax processing opens spinning without fields", _state(textiles, "tech.hand_spinning") == 2)
	var herding := _fixture(foundation + PackedStringArray(["tech.animal_tracking"]), PackedStringArray(["bio.cattle"]))
	_expect("tracking cattle opens herding without crops", _state(herding, "tech.animal_husbandry") == 2)
	var brewing := _fixture(foundation + PackedStringArray(["tech.hearth_preservation",
		"tech.hand_pottery"]), PackedStringArray(["contact.rice"]))
	_expect("grain samples and pottery open fermentation without landholding", _state(brewing, "tech.fermentation") == 2)
	quit(1 if _failures else 0)


func _requires_crops(parents: Dictionary, goal: String) -> bool:
	var pending := [goal]
	var visited := {}
	while not pending.is_empty():
		var id: String = pending.pop_back()
		if id in ["tech.rainfed_field_system", "tech.crop_domestication"]:
			return true
		if visited.has(id):
			continue
		visited[id] = true
		for parent in parents[id]:
			pending.append(parent)
	return false
