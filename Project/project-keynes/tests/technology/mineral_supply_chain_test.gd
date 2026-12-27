extends SceneTree

const EconomyCatalog = preload("res://scripts/economy/economy_catalog.gd")


func _init() -> void:
	var catalog: Dictionary = EconomyCatalog.compile_native_catalog()
	if not catalog.get("ok", false):
		printerr(catalog)
		quit(1)
		return
	var ok := true
	for row in [
		["iron_ore_collector", "tech.surface_iron_collection", "tech.iron_smelting"],
		["bauxite_collector", "tech.deep_geophysics", "tech.specialty_alloys"],
		["rare_earth_collector", "tech.deep_geophysics", "tech.specialty_alloys"],
		["method_bauxite_collector_r9", "tech.mineral_spectral_survey", "tech.specialty_alloys"],
	]:
		var index: int = catalog.building_type_ids.find(row[0])
		var expected := PackedStringArray([row[1], row[2]])
		expected.sort()
		var applications := 0
		for app in catalog.technology_application_intersections:
			if row[0] in app.building_ids:
				applications += 1
				var displayed := PackedStringArray(app.required_technology_ids)
				displayed.sort()
				if displayed != expected:
					printerr(row[0], " application differs from mining requirements: ", displayed)
					ok = false
		var branches: PackedInt32Array = catalog.building_dependency_branch_offsets
		var offsets: PackedInt32Array = catalog.building_dependency_branch_technology_offsets
		if index < 0 or applications != 1 or branches[index + 1] != branches[index] + 1:
			printerr("Missing mineral gate: ", row[0])
			ok = false
			continue
		var actual := PackedStringArray()
		for edge in range(offsets[branches[index]], offsets[branches[index + 1]]):
			actual.append(catalog.technology_ids[catalog.building_dependency_branch_technologies[edge]])
		actual.sort()
		if actual != expected:
			printerr(row[0], " permits mining without both technologies: ", actual)
			ok = false
	var copper: int = catalog.building_type_ids.find("natural_copper_workshop")
	var resources: PackedInt32Array = catalog.building_resource_offsets
	if copper < 0 or resources[copper] != resources[copper + 1]:
		printerr("Cold hammering must not extract local ore")
		ok = false
	for row in [
		["copper_ore_collector", "copper_ore", "natural_copper_workshop", "tech.natural_copper_working"],
		["iron_ore_collector", "iron_ore", "bloomery", "tech.iron_smelting"],
		["bauxite_collector", "bauxite", "aluminum_plant", "tech.specialty_alloys"],
		["rare_earth_collector", "rare_earth_ore", "rare_earth_metals_plant", "tech.specialty_alloys"],
		["rare_earth_metals_plant", "rare_earth_metals", "aluminum_plant", "tech.specialty_alloys"],
	]:
		if not _linked(catalog, row[0], row[1], row[2], row[3]):
			printerr("Invalid mineral input: ", row)
			ok = false
	if ok:
		print("[PASS] mineral supply chains")
	quit(0 if ok else 1)


func _linked(c: Dictionary, producer: String, good: String, consumer: String, tech: String) -> bool:
	var src: int = c.building_type_ids.find(producer)
	var dst: int = c.building_type_ids.find(consumer)
	var item: int = c.good_ids.find(good)
	if src < 0 or dst < 0 or item < 0:
		return false
	for i in [src, dst]:
		if not c.building_technology_tags.slice(c.building_technology_tag_offsets[i],
				c.building_technology_tag_offsets[i + 1]).has(tech):
			return false
	if not c.good_technology_tags.slice(c.good_technology_tag_offsets[item],
			c.good_technology_tag_offsets[item + 1]).has(tech):
		return false
	if not c.building_output_good_ids.slice(c.building_output_offsets[src],
			c.building_output_offsets[src + 1]).has(item):
		return false
	for edge in range(c.building_input_offsets[dst], c.building_input_offsets[dst + 1]):
		if c.building_input_good_ids[edge] != item or c.building_input_quantities[edge] <= 0:
			continue
		var required: int = c.building_input_required_q16[edge]
		if good == "rare_earth_metals":
			return required > 0 and required < 65536 and c.building_input_bonus_q16[edge] > 0
		return required == 65536
	return false
