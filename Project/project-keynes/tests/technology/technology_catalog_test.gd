extends SceneTree

const TechnologyCatalogScript = preload("res://scripts/economy/technology_catalog.gd")
const ModifierCatalogScript = preload("res://scripts/modifier/modifier_catalog.gd")
const NetworkPresentation = preload("res://scripts/technology/technology_network_presentation.gd")

func _init() -> void:
	var catalog: Dictionary = TechnologyCatalogScript.compile_native_catalog()
	assert(bool(catalog.get("ok", false)), str(catalog))
	var modifier_catalog: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	assert(bool(modifier_catalog.get("ok", false)), str(modifier_catalog))
	var profile_stat_count := 0
	for stat_index in range((modifier_catalog.stat_keys as PackedStringArray).size()):
		var stat_key := String(modifier_catalog.stat_keys[stat_index])
		if not stat_key.begins_with("country.climate.profile."):
			continue
		profile_stat_count += 1
		assert(int(modifier_catalog.stat_domains[stat_index]) == 1)
		assert(float(modifier_catalog.stat_min_values[stat_index]) >= 0.0)
		assert(float(modifier_catalog.stat_max_values[stat_index]) >
			float(modifier_catalog.stat_min_values[stat_index]))
		assert(float(modifier_catalog.stat_max_values[stat_index]) <= 1.0)
		assert(int(modifier_catalog.stat_persistable[stat_index]) == 1)
	assert(profile_stat_count > 0)
	var technology_count := (catalog.technology_ids as PackedStringArray).size()
	var starter_count := (catalog.starter_eligible_technology_ids as PackedStringArray).size()
	var era_metadata: Array = TechnologyCatalogScript.public_era_metadata()
	assert(technology_count > 0)
	for technology_id in catalog.technology_ids as PackedStringArray:
		assert(String(technology_id).begins_with("tech."))
		assert(not String(technology_id).begins_with("tech.application."))
	assert((catalog.starting_technology_ids as PackedStringArray).is_empty())
	assert(starter_count > 0)
	assert((catalog.starter_eligible_technology_ids as PackedStringArray).has("tech.early_trade"))
	assert(not (catalog.starter_eligible_technology_ids as PackedStringArray).has(
		"tech.early_knowledge_institution"))
	for starter_id in ["tech.gathering", "tech.hunting", "tech.early_trade",
			"tech.gold_panning", "tech.surface_silver_collection",
			"tech.hide_scraping", "tech.deadwood_collection"]:
		assert((catalog.starter_eligible_technology_ids as PackedStringArray).has(starter_id),
			starter_id)
	for leftover_id in ["tech.early_knowledge_institution", "tech.stone_knapping",
			"tech.freshwater_fishing", "tech.wild_flax_collection",
			"tech.oral_memory_practice", "tech.turf_cutting"]:
		var leftover_index := (catalog.technology_ids as PackedStringArray).find(leftover_id)
		assert(leftover_index >= 0)
		assert(not (catalog.starter_eligible_technology_ids as PackedStringArray).has(leftover_id))
		assert(int(catalog.technology_costs[leftover_index]) > 0)
		assert(not String(catalog.technology_effect_recipe_ids[leftover_index]).is_empty())
	assert((catalog.technology_era_ids_ordered as PackedStringArray).size() == era_metadata.size())
	assert((catalog.technology_domain_ids as PackedStringArray).size() == 4)
	assert((catalog.technology_effect_profile_ids as PackedStringArray).size() == technology_count)
	assert((catalog.technology_effect_recipe_ids as PackedStringArray).size() == technology_count)
	assert((catalog.technology_effect_recipe_versions as PackedInt32Array).size() == technology_count)
	assert((catalog.technology_knowledge_basis_json as PackedStringArray).size() == technology_count)
	assert((catalog.technology_route_tag_offsets as PackedInt32Array).size() == technology_count + 1)
	assert((catalog.technology_research_route_offsets as PackedInt32Array).size() == technology_count + 1)
	assert((catalog.research_route_ids as PackedStringArray).has(
		"research_route.flint_identification.knowledge_institution"))
	assert((catalog.research_route_ids as PackedStringArray).size() > 600)
	var gathering_index := (catalog.technology_ids as PackedStringArray).find("tech.gathering")
	var institution_index := (catalog.technology_ids as PackedStringArray).find(
		"tech.early_knowledge_institution")
	var oral_index := (catalog.technology_ids as PackedStringArray).find(
		"tech.oral_memory_practice")
	var flint_index := (catalog.technology_ids as PackedStringArray).find(
		"tech.flint_identification")
	assert(gathering_index >= 0 and institution_index >= 0)
	assert(institution_index < gathering_index, "思考必须是第一个科技")
	assert(oral_index > institution_index)
	for resource_id in ["tech.iron_ore_identification", "tech.coal_outcrop_identification"]:
		var resource_index := (catalog.technology_ids as PackedStringArray).find(resource_id)
		assert(resource_index > institution_index)
		var prerequisite_begin := int(catalog.technology_prerequisite_offsets[resource_index])
		var prerequisite_end := int(catalog.technology_prerequisite_offsets[resource_index + 1])
		assert((catalog.technology_prerequisites as PackedInt32Array).slice(
			prerequisite_begin, prerequisite_end).has(institution_index),
			"resource discovery must not bypass the first research institution: %s" % resource_id)
	assert(flint_index >= 0)
	assert(int(catalog.technology_costs[oral_index]) > 0)
	assert((catalog.research_route_ids as PackedStringArray).size() ==
		(catalog.research_route_display_names as PackedStringArray).size())
	assert((catalog.research_route_ids as PackedStringArray).size() ==
		(catalog.research_route_types as PackedStringArray).size())
	assert((catalog.research_route_ids as PackedStringArray).size() ==
		(catalog.research_route_descriptions as PackedStringArray).size())
	assert((catalog.research_route_condition_offsets as PackedInt32Array).size() ==
		(catalog.research_route_ids as PackedStringArray).size() + 1)
	assert((catalog.technology_research_condition_offsets as PackedInt32Array).size() == technology_count + 1)
	assert((catalog.technology_reveal_condition_offsets as PackedInt32Array).size() == technology_count + 1)
	assert((catalog.technology_modifier_term_offsets as PackedInt32Array).size() == technology_count + 1)
	assert((catalog.technology_node_roles as PackedStringArray).size() == technology_count)
	assert((catalog.technology_primary_route_tags as PackedStringArray).size() == technology_count)
	assert((catalog.technology_layout_lanes as PackedStringArray).size() == technology_count)
	assert((catalog.technology_starter_capability_offsets as PackedInt32Array).size() == technology_count + 1)
	assert((catalog.technology_entry_milestone_indices as PackedInt32Array).size() == technology_count)
	# Research eligibility is compiled as one condition stream, including the
	# ordinary hard prerequisite for natural observation.
	var natural_observation_index := (catalog.technology_ids as PackedStringArray).find(
		"tech.natural_observation")
	var natural_begin := int((catalog.technology_research_condition_offsets as PackedInt32Array)[natural_observation_index])
	var natural_end := int((catalog.technology_research_condition_offsets as PackedInt32Array)[natural_observation_index + 1])
	assert(natural_end > natural_begin)
	assert((catalog.technology_research_condition_ops as PackedInt32Array)[natural_begin]
		== TechnologyCatalogScript.CONDITION_PUSH_TECH_COMPLETED)
	var writing_index := (catalog.technology_ids as PackedStringArray).find("tech.writing")
	var agrarian_milestone_index := (catalog.technology_ids as PackedStringArray).find(
		"tech.agrarian_society")
	var kingdom_milestone_index := (catalog.technology_ids as PackedStringArray).find(
		"tech.kingdom_administration")
	assert(writing_index >= 0 and agrarian_milestone_index >= 0 and kingdom_milestone_index >= 0)
	# 时代闸只放行下一时代：王国时代的普通节点要求农耕里程碑，石器/农耕不设闸。
	var stone_ordinary_index := (catalog.technology_ids as PackedStringArray).find("tech.hunting")
	assert(stone_ordinary_index >= 0)
	assert(int((catalog.technology_entry_milestone_indices as PackedInt32Array)[writing_index])
		== agrarian_milestone_index)
	assert(int((catalog.technology_entry_milestone_indices as PackedInt32Array)[stone_ordinary_index])
		== -1)
	var agrarian_ordinary_index := (catalog.technology_ids as PackedStringArray).find(
		"tech.household_landholding")
	assert(agrarian_ordinary_index >= 0)
	assert(int((catalog.technology_entry_milestone_indices as PackedInt32Array)[agrarian_ordinary_index])
		== -1)
	assert(int((catalog.technology_entry_milestone_indices as PackedInt32Array)[kingdom_milestone_index])
		== agrarian_milestone_index)
	assert(_research_condition_refs_tech(catalog, writing_index, agrarian_milestone_index))
	assert(_research_condition_refs_tech(catalog, kingdom_milestone_index, agrarian_milestone_index))
	assert((catalog.technology_era_entry_milestone_indices as PackedInt32Array).size() == 11)
	var definitions: Array = TechnologyCatalogScript.public_definitions()
	assert(definitions.size() == technology_count)
	assert(String(catalog.technology_display_names[0]) == "思考")
	assert(String((definitions[0] as Dictionary).display_name) == "思考")
	var hunting_position := (catalog.technology_ids as PackedStringArray).find("tech.hunting")
	assert(hunting_position >= 0)
	var hunting_summary := String((definitions[hunting_position] as Dictionary).effect_summary)
	# v5 之后同类解锁合并成一句：「解锁物资：毛皮、野味、生皮」。
	for expected_part in ["解锁物资：", "野味", "生皮",
			"解锁建筑：狩猎营地", "可利用资源：野生动物"]:
		assert(hunting_summary.contains(expected_part), expected_part)
	for era_position in range(era_metadata.size()):
		var era: Dictionary = era_metadata[era_position]
		assert(int(era.candidate_required) > 0)
		assert((era.milestone_candidate_ids as PackedStringArray).size() >=
			int(era.candidate_required))
	var researchable := 0
	var milestones := 0
	var milestone_position := 0
	var recipe_ids := {}
	var modifier_stats: PackedStringArray = catalog.technology_modifier_term_stat_keys
	# 480 research terms + 33 era-advancement buffs on the 11 milestone tokens.
	assert(modifier_stats.size() > 480)
	var geography_terms := 0
	var climate_terms := 0
	var geography_technologies := {}
	var climate_technologies := {}
	for technology_index in range(technology_count):
		var term_begin := int(catalog.technology_modifier_term_offsets[technology_index])
		var term_end := int(catalog.technology_modifier_term_offsets[technology_index + 1])
		assert(term_end - term_begin <= 6)
		for term_index in range(term_begin, term_end):
			var stat := String(modifier_stats[term_index])
			if stat.begins_with("country.output.terrain.") \
					or stat.begins_with("country.output.landform."):
				geography_terms += 1
				geography_technologies[technology_index] = true
			elif stat.begins_with("country.climate."):
				climate_terms += 1
				climate_technologies[technology_index] = true
	# v5：地理通道从 3 节点 4 term 扩到覆盖全部产业支线
	assert(geography_terms >= 40)
	assert(geography_technologies.size() >= 30)
	assert(climate_terms >= 56)
	assert(climate_technologies.size() >= 28)
	var authored_summaries := {}
	for node: Dictionary in TechnologyCatalogScript._network_payload().nodes:
		authored_summaries[String(node.id)] = String(node.get("effect_summary", ""))
	for i in range(catalog.technology_ids.size()):
		var public_definition: Dictionary = definitions[i]
		assert(String(public_definition.display_name) \
			== String(catalog.technology_display_names[i]))
		assert(String(catalog.technology_effect_summaries[i]) \
			== String(authored_summaries[String(catalog.technology_ids[i])]))
		assert(String(public_definition.effect_summary) \
			== NetworkPresentation.effect_summary(public_definition))
		assert(not String(public_definition.display_name).is_empty())
		assert(not String(public_definition.display_name).begins_with("tech."))
		var public_route_tags: PackedStringArray = public_definition.route_tags
		var public_route_names: PackedStringArray = public_definition.route_display_names
		assert(public_route_names.size() == public_route_tags.size())
		for route_index in range(public_route_tags.size()):
			var route_parts := String(public_route_tags[route_index]).split(".", false)
			assert(route_parts.size() == 3)
			assert(TechnologyCatalogScript.ROUTE_CATEGORY_NAMES_ZH.has(route_parts[1]))
			assert(TechnologyCatalogScript.ROUTE_VALUE_NAMES_ZH.has(route_parts[2]))
			assert(String(public_route_names[route_index]) \
				!= String(public_route_tags[route_index]))
			assert(not String(public_route_names[route_index]).contains("route."))
		assert(not String(catalog.technology_effect_profile_ids[i]).is_empty())
		assert(String(public_definition.node_role) in ["identification", "handling",
			"production_system", "power_scale", "institution", "applied_method", "milestone"])
		assert(not String(public_definition.layout_lane).is_empty())
		var is_milestone := (int(catalog.technology_flags[i]) \
			& TechnologyCatalogScript.FLAG_MILESTONE) != 0
		var era_position := (catalog.technology_era_ids_ordered as PackedStringArray).find(
			String(catalog.technology_era_ids[i]))
		assert(era_position >= 0)
		# 时代闸只放行下一时代：普通节点在时代 ≥ 2 时要求上一时代里程碑；
		# 里程碑节点保持内部时代令牌判据。
		var expected_entry := int(catalog.technology_era_entry_milestone_indices[era_position]) \
			if is_milestone or era_position >= 2 else -1
		assert(int(catalog.technology_entry_milestone_indices[i]) == expected_entry)
		var expected_entry_id := "" if expected_entry < 0 \
			else String((catalog.technology_ids as PackedStringArray)[expected_entry])
		assert(String(public_definition.era_entry_milestone_id) == expected_entry_id)
		var is_starting := (int(catalog.technology_flags[i]) \
			& TechnologyCatalogScript.FLAG_STARTING) != 0
		var recipe_id := String(catalog.technology_effect_recipe_ids[i])
		if is_starting:
			assert(int(catalog.technology_costs[i]) == 0)
			assert(recipe_id.is_empty())
			assert(int(catalog.technology_effect_recipe_versions[i]) == 0)
			assert(int(catalog.technology_modifier_term_offsets[i + 1]) \
				== int(catalog.technology_modifier_term_offsets[i]))
		else:
			# Authored zero costs are possible on regional technologies. They
			# still consume the minimum unit of research progress.
			assert(int(public_definition.cost_points_scaled) == maxi(1, int(catalog.technology_costs[i])))
			researchable += 1
			assert(not recipe_id.is_empty() and not recipe_ids.has(recipe_id))
			recipe_ids[recipe_id] = true
			assert(int(catalog.technology_effect_recipe_versions[i]) == 1)
		assert(int(catalog.technology_route_tag_offsets[i + 1])
			- int(catalog.technology_route_tag_offsets[i]) >= 1)
		if (int(catalog.technology_flags[i]) & 2) != 0:
			milestones += 1
			var authored_era: Dictionary = era_metadata[milestone_position]
			assert(int(catalog.technology_milestone_required_counts[i]) ==
				int(authored_era.candidate_required))
			assert(int(catalog.technology_milestone_offsets[i + 1]) -
				int(catalog.technology_milestone_offsets[i]) ==
				(authored_era.milestone_candidate_ids as PackedStringArray).size())
			milestone_position += 1
	assert(researchable == technology_count - starter_count)
	assert(milestones == era_metadata.size())
	assert(recipe_ids.size() == technology_count - starter_count)
	for retired_crop_bundle in ["tech.maize_cultivation", "tech.wheat_cultivation",
			"tech.rice_cultivation", "tech.potato_cultivation",
			"tech.cotton_cultivation", "tech.flax_cultivation"]:
		assert((catalog.technology_ids as PackedStringArray).find(retired_crop_bundle) < 0,
			retired_crop_bundle)
	var maximum_hard_prerequisites := 0
	for i in range(technology_count):
		maximum_hard_prerequisites = maxi(maximum_hard_prerequisites,
			int(catalog.technology_prerequisite_offsets[i + 1])
			- int(catalog.technology_prerequisite_offsets[i]))
	assert(maximum_hard_prerequisites > 0 and maximum_hard_prerequisites <= 20)
	assert(modifier_stats.size() > 0)
	assert((catalog.technology_network_roles as PackedStringArray).size() \
		== technology_count)
	assert((catalog.technology_anchor_kinds as PackedStringArray).size() \
		== technology_count)
	var visual_edges: Array = catalog.technology_visual_edges
	assert(visual_edges.size() <= 4000)
	var visual_kind_counts := {"hard": 0, "alternative": 0, "application": 0, "branch": 0,
		"milestone_candidate": 0}
	for edge in visual_edges:
		var kind := String((edge as Dictionary).get("kind", ""))
		assert(visual_kind_counts.has(kind))
		visual_kind_counts[kind] += 1
		if kind == "alternative":
			assert(not String((edge as Dictionary).get("route_id", "")).is_empty())
	assert(int(visual_kind_counts.milestone_candidate) ==
		int(catalog.technology_milestone_candidates.size()))
	assert(int(visual_kind_counts.alternative) > 0)
	var authored_branch_edges := 0
	for definition_value in definitions:
		authored_branch_edges += (definition_value as Dictionary).get(
			"branch_successor_ids", PackedStringArray()).size()
	assert(int(visual_kind_counts.branch) == authored_branch_edges)
	for formal_id in ["tech.atmospheric_engine", "tech.geographic_information_systems"]:
		var formal_index := (catalog.technology_ids as PackedStringArray).find(formal_id)
		assert(formal_index >= 0)
		var formal_term_count := int(catalog.technology_modifier_term_offsets[formal_index + 1]) \
			- int(catalog.technology_modifier_term_offsets[formal_index])
		assert(formal_term_count >= 1 and formal_term_count <= 6)
	var signals: PackedStringArray = catalog.research_signal_ids
	assert(signals.has("development.population.100_90d"))
	assert(signals.has("development.commodity_crop_facilities_4_180d"))
	for resource_id in ["timber", "stone", "fertile_soil", "arable_land", "paddy_land",
			"plantation_land", "pasture", "coal", "oil", "natural_gas", "copper_ore",
			"iron_ore", "gold_ore", "silver_ore", "salt", "saltpeter", "rare_earth",
			"clay", "wild_game", "marine_fish", "bauxite", "limestone", "silica_sand",
			"phosphate_rock", "tin_ore", "lead_ore", "zinc_ore", "manganese_ore",
			"sulfur", "flint", "freshwater_fish"]:
		assert(signals.has("resource.%s" % resource_id), resource_id)
	for signal_id in ["bio.maize", "bio.wheat", "bio.rice", "bio.potato", "bio.horse",
			"bio.cotton", "bio.flax", "bio.spice", "bio.rubber",
			"breakthrough.maize_selection", "breakthrough.dryland_adaptation",
			"breakthrough.hydraulic_engineering", "breakthrough.metalworking",
			"breakthrough.printing", "breakthrough.steam_power",
			"breakthrough.electrification", "breakthrough.industrial_organization",
			"breakthrough.automation", "breakthrough.climate_modeling"]:
		assert(signals.has(signal_id), signal_id)
	print("[PASS] authoritative technology catalog: %d definitions / %d researchable" % [
		technology_count, technology_count - starter_count])
	quit(0)


func _research_condition_refs_tech(catalog: Dictionary, technology_index: int,
		referenced_index: int) -> bool:
	var offsets: PackedInt32Array = catalog.technology_research_condition_offsets
	var ops: PackedInt32Array = catalog.technology_research_condition_ops
	var refs: PackedInt32Array = catalog.technology_research_condition_refs
	for cursor in range(offsets[technology_index], offsets[technology_index + 1]):
		if int(ops[cursor]) == TechnologyCatalogScript.CONDITION_PUSH_TECH_COMPLETED \
				and int(refs[cursor]) == referenced_index:
			return true
	return false


func _assert_prerequisite(catalog: Dictionary, technology_id: String,
		prerequisite_id: String) -> void:
	var ids: PackedStringArray = catalog.technology_ids
	var technology_index := ids.find(technology_id)
	var prerequisite_index := ids.find(prerequisite_id)
	assert(technology_index >= 0 and prerequisite_index >= 0)
	var offsets: PackedInt32Array = catalog.technology_prerequisite_offsets
	var prerequisites: PackedInt32Array = catalog.technology_prerequisites
	var found := false
	for edge in range(offsets[technology_index], offsets[technology_index + 1]):
		found = found or int(prerequisites[edge]) == prerequisite_index
	assert(found, "%s requires %s" % [technology_id, prerequisite_id])


func _assert_modifier_at_least(catalog: Dictionary, technology_id: String,
		stat_key: String, minimum: float) -> void:
	var technology_index := (catalog.technology_ids as PackedStringArray).find(technology_id)
	assert(technology_index >= 0)
	var offsets: PackedInt32Array = catalog.technology_modifier_term_offsets
	var stats: PackedStringArray = catalog.technology_modifier_term_stat_keys
	var values: PackedFloat64Array = catalog.technology_modifier_term_values
	var found := false
	for edge in range(offsets[technology_index], offsets[technology_index + 1]):
		if String(stats[edge]) == stat_key and float(values[edge]) >= minimum:
			found = true
			break
	assert(found, "%s missing strong %s modifier" % [technology_id, stat_key])
