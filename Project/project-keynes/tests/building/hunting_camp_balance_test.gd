extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const TechnologyCatalogScript = preload("res://scripts/economy/technology_catalog.gd")
const ModifierCatalogScript = preload("res://scripts/modifier/modifier_catalog.gd")

var failures := 0


func _init() -> void:
	_run()
	quit(0 if failures == 0 else 1)


func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		failures += 1


func _run() -> void:
	print("=== hunting camp balance test ===")
	var hunting_profile = ResourceLoader.load(
		"res://data/economy/buildings/stone_age_hunting_camp.tres")
	var shelter_profile = ResourceLoader.load(
		"res://data/economy/buildings/hide_scraping_shelter.tres")
	var meat_profile = ResourceLoader.load("res://data/goods/meat.tres")
	var raw_hide_profile = ResourceLoader.load("res://data/goods/raw_hide.tres")
	var fur_profile = ResourceLoader.load("res://data/goods/fur.tres")
	var livestock_products_profile = ResourceLoader.load(
		"res://data/goods/livestock_products.tres")
	var prepared_staples_profile = ResourceLoader.load(
		"res://data/goods/prepared_staples.tres")
	_expect("hunting camp and hide shelter profiles are named clearly",
		hunting_profile != null and shelter_profile != null
		and String(hunting_profile.display_name) == "狩猎营地"
		and String(shelter_profile.display_name) == "原始制衣棚")
	_expect("hunting and food substitute goods use player-facing names",
		meat_profile != null and raw_hide_profile != null and fur_profile != null
		and livestock_products_profile != null and prepared_staples_profile != null
		and String(meat_profile.display_name) == "肉类"
		and String(raw_hide_profile.display_name) == "生皮"
		and String(fur_profile.display_name) == "毛皮"
		and String(livestock_products_profile.display_name) == "畜牧产品"
		and String(prepared_staples_profile.display_name) == "熟制主食")
	if hunting_profile == null or shelter_profile == null:
		return

	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(catalog.get("ok", false)))
	if not bool(catalog.get("ok", false)):
		return
	var building_ids: PackedStringArray = catalog.building_type_ids
	var hunting_camp := building_ids.find("stone_age_hunting_camp")
	var shelter := building_ids.find("hide_scraping_shelter")
	_expect("hunting camp and hide shelter exist without a second trapline building",
		hunting_camp >= 0 and shelter >= 0
		and building_ids.find("small_game_trapline") < 0
		and not ResourceLoader.exists(
			"res://data/economy/buildings/small_game_trapline.tres"))
	if hunting_camp < 0 or shelter < 0:
		return

	var agriculture_sector := EconomyCatalogScript.BUILDING_SECTOR_IDS.find("agriculture")
	var sectors: PackedInt32Array = catalog.building_economic_sectors
	var chains: PackedStringArray = catalog.building_industry_chain_ids
	var roles: PackedStringArray = catalog.building_progression_roles
	var families: PackedInt32Array = catalog.building_upgrade_family_indices
	_expect("hunting camp remains the agriculture hunting entry",
		int(sectors[hunting_camp]) == agriculture_sector
		and String(chains[hunting_camp]) == "production.meat"
		and String(roles[hunting_camp]) == "entry"
		and int(families[hunting_camp]) >= 0)
	var hunting_tags := _building_tags(catalog,
		"building_semantic_tag_offsets", "building_semantic_tags", hunting_camp)
	_expect("hunting camp carries hunting and food semantic tags",
		hunting_tags.has("activity.hunting") and hunting_tags.has("industry.food"))
	var direct_tech := _building_tags(catalog,
		"building_technology_tag_offsets", "building_technology_tags", hunting_camp)
	_expect("hunting camp stays unlocked by the stone-age hunting technology",
		hunting_profile.technology_tags == PackedStringArray(["tech.hunting"])
		and direct_tech == PackedStringArray(["tech.hunting"])
		and hunting_profile.required_technology_tags.is_empty())

	var construction := _construction_quantities(catalog, hunting_camp)
	_expect("hunting camp keeps its self-sufficient logs construction recipe",
		construction == {"logs": 26783})
	var inputs := _input_rows(catalog, hunting_camp)
	var outputs := _output_quantities(catalog, hunting_camp)
	_expect("hunting camp consumes its soft tools and early weapon inputs",
		inputs.size() == 2
		and _metric_equals(inputs.get("tools", {}), "quantity", 94)
		and _metric_equals(inputs.get("tools", {}), "required_q16", 32768)
		and _metric_equals(inputs.get("stone_spears", {}), "quantity", 60)
		and _metric_equals(inputs.get("stone_spears", {}), "required_q16", 16384))
	_expect("hunting camp absorbs the former trapline yields",
		int(outputs.get("meat", 0)) == 2250
		and int(outputs.get("raw_hide", 0)) == 400
		and int(outputs.get("fur", 0)) == 750)
	var resources := _production_resources(catalog, hunting_camp)
	_expect("hunting camp extracts wild game locally at the merged scale",
		resources.size() == 1
		and _metric_equals(resources.get("wild_game", {}), "quantity", 250)
		and _metric_equals(resources.get("wild_game", {}), "mode", 0)
		and hunting_profile.resource_access_modes == PackedStringArray(["local"]))

	var shelter_inputs := _input_rows(catalog, shelter)
	var shelter_hide_required := 1722
	var hunting_hide := int(outputs.get("raw_hide", 0))
	var hunting_shelters := _minimum_building_count(shelter_hide_required, hunting_hide)
	_expect("five hunting camps close one hide scraping shelter",
		_metric_equals(shelter_inputs.get("raw_hide", {}), "quantity", 1722)
		and _metric_equals(shelter_inputs.get("raw_hide", {}), "required_q16", 65536)
		and hunting_shelters == 5
		and (hunting_shelters - 1) * hunting_hide < shelter_hide_required
		and hunting_shelters * hunting_hide >= shelter_hide_required)

	var network_path := "res://data/technology/technology_network.json"
	var network_text := FileAccess.get_file_as_string(network_path)
	_expect("technology network no longer contains the retired trapline",
		not network_text.is_empty()
		and not network_text.contains("small_game_trapline")
		and not network_text.contains("小型陷阱"))
	var technology: Dictionary = TechnologyCatalogScript.compile_native_catalog()
	_expect("technology catalog compiles", bool(technology.get("ok", false)))
	if not bool(technology.get("ok", false)):
		return
	var definitions := TechnologyCatalogScript.public_definitions(technology)
	var hunting_def := _definition_by_id(definitions, "tech.hunting")
	var tracking_def := _definition_by_id(definitions, "tech.animal_tracking")
	var herd_def := _definition_by_id(definitions, "tech.herd_management")
	var hunting_camp_effect := _content_effect(hunting_def, 2, "stone_age_hunting_camp")
	_expect("hunting technology directly binds the merged hunting camp",
		_has_binding(hunting_def, 2, "stone_age_hunting_camp")
		and String(hunting_camp_effect.get("display_name", "")) == "狩猎营地")
	_expect("animal tracking keeps only wild game and its hunting-family bonus",
		tracking_def.get("expected_bindings", []).size() == 1
		and _has_binding(tracking_def, 3, "wild_game"))
	_expect("herd management no longer unlocks or boosts the retired trapline",
		not _has_binding(herd_def, 2, "small_game_trapline")
		and _content_effect(herd_def, 2, "small_game_trapline").is_empty()
		and not _support_building_ids(herd_def).has("small_game_trapline"))

	var technology_ids: PackedStringArray = technology.technology_ids
	var tracking_index := technology_ids.find("tech.animal_tracking")
	var herd_index := technology_ids.find("tech.herd_management")
	var tracking_terms := _compiled_modifier_values(
		technology, tracking_index, "country.output.family.hunting_factor")
	var tracking_trapline_terms := _compiled_modifier_values(
		technology, tracking_index, "country.output.building.small_game_trapline_factor")
	var herd_trapline_terms := _compiled_modifier_values(
		technology, herd_index, "country.output.building.small_game_trapline_factor")
	_expect("animal tracking keeps exactly one +14% hunting-family bonus",
		tracking_terms.size() == 1 and is_equal_approx(float(tracking_terms[0]), 0.14))
	_expect("retired trapline modifiers are absent from both technologies",
		tracking_trapline_terms.is_empty() and herd_trapline_terms.is_empty())

	var modifier_catalog: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	var modifier_stats: PackedStringArray = modifier_catalog.get(
		"stat_keys", PackedStringArray())
	_expect("hunting modifier stays compiled while the retired stat disappears",
		modifier_stats.has("country.output.family.hunting_factor")
		and not modifier_stats.has("country.output.building.small_game_trapline_factor"))
	print("=== hunting camp balance %s ===" % (
		"PASS" if failures == 0 else "FAIL"))


func _building_tags(catalog: Dictionary, offsets_key: String, tags_key: String,
		building: int) -> PackedStringArray:
	var offsets: PackedInt32Array = catalog.get(offsets_key, PackedInt32Array())
	var tags: PackedStringArray = catalog.get(tags_key, PackedStringArray())
	if building < 0 or building + 1 >= offsets.size():
		return PackedStringArray()
	return tags.slice(int(offsets[building]), int(offsets[building + 1]))


func _construction_quantities(catalog: Dictionary, building: int) -> Dictionary:
	var good_ids: PackedStringArray = catalog.good_ids
	var offsets: PackedInt32Array = catalog.building_construction_offsets
	var goods: PackedInt32Array = catalog.building_construction_good_ids
	var quantities: PackedInt64Array = catalog.building_construction_quantities
	var result := {}
	for edge in range(int(offsets[building]), int(offsets[building + 1])):
		result[String(good_ids[int(goods[edge])])] = int(quantities[edge])
	return result


func _input_rows(catalog: Dictionary, building: int) -> Dictionary:
	var good_ids: PackedStringArray = catalog.good_ids
	var offsets: PackedInt32Array = catalog.building_input_offsets
	var goods: PackedInt32Array = catalog.building_input_good_ids
	var quantities: PackedInt64Array = catalog.building_input_quantities
	var required: PackedInt32Array = catalog.building_input_required_q16
	var result := {}
	for edge in range(int(offsets[building]), int(offsets[building + 1])):
		result[String(good_ids[int(goods[edge])])] = {
			"quantity": int(quantities[edge]),
			"required_q16": int(required[edge]),
		}
	return result


func _output_quantities(catalog: Dictionary, building: int) -> Dictionary:
	var good_ids: PackedStringArray = catalog.good_ids
	var offsets: PackedInt32Array = catalog.building_output_offsets
	var goods: PackedInt32Array = catalog.building_output_good_ids
	var quantities: PackedInt64Array = catalog.building_output_quantities
	var result := {}
	for edge in range(int(offsets[building]), int(offsets[building + 1])):
		result[String(good_ids[int(goods[edge])])] = int(quantities[edge])
	return result


func _production_resources(catalog: Dictionary, building: int) -> Dictionary:
	var offsets: PackedInt32Array = catalog.building_resource_offsets
	var resource_ids: PackedStringArray = catalog.building_resource_ids
	var resources: PackedInt32Array = catalog.building_production_resource_ids
	var quantities: PackedInt64Array = catalog.building_production_resource_quantities
	var modes: PackedInt32Array = catalog.building_production_resource_modes
	var result := {}
	for edge in range(int(offsets[building]), int(offsets[building + 1])):
		result[String(resource_ids[int(resources[edge])])] = {
			"quantity": int(quantities[edge]),
			"mode": int(modes[edge]),
		}
	return result


func _metric_equals(row: Dictionary, key: String, expected: int) -> bool:
	return int(row.get(key, 0)) == expected


func _minimum_building_count(input_quantity: int, output_per_building: int) -> int:
	if input_quantity <= 0 or output_per_building <= 0:
		return 0
	return (input_quantity + output_per_building - 1) / output_per_building


func _definition_by_id(definitions: Array[Dictionary], technology_id: String) -> Dictionary:
	for definition in definitions:
		if String(definition.get("id", "")) == technology_id:
			return definition
	return {}


func _has_binding(definition: Dictionary, kind: int, binding_id: String) -> bool:
	for binding in definition.get("expected_bindings", []):
		if int(binding.get("kind", -1)) == kind \
				and String(binding.get("id", "")) == binding_id:
			return true
	return false


func _content_effect(definition: Dictionary, binding_kind: int,
		effect_id: String) -> Dictionary:
	for effect in definition.get("content_effects", []):
		if int(effect.get("binding_kind", -1)) == binding_kind \
				and String(effect.get("id", "")) == effect_id:
			return effect
	return {}


func _support_building_ids(definition: Dictionary) -> PackedStringArray:
	var result := PackedStringArray()
	for building in definition.get("support_buildings", []):
		result.append(String(building.get("id", "")))
	return result


func _compiled_modifier_values(catalog: Dictionary, technology: int,
		stat_key: String) -> PackedFloat64Array:
	var result := PackedFloat64Array()
	if technology < 0:
		return result
	var offsets: PackedInt32Array = catalog.technology_modifier_term_offsets
	var stats: PackedStringArray = catalog.technology_modifier_term_stat_keys
	var values: PackedFloat64Array = catalog.technology_modifier_term_values
	if technology + 1 >= offsets.size():
		return result
	for index in range(int(offsets[technology]), int(offsets[technology + 1])):
		if String(stats[index]) == stat_key:
			result.append(float(values[index]))
	return result
