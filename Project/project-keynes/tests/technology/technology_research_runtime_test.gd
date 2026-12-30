extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryFacadeScript = preload("res://scripts/country/country_facade.gd")
const ModifierFacadeScript = preload("res://scripts/modifier/modifier_facade.gd")
const TechnologyCatalogScript = preload("res://scripts/economy/technology_catalog.gd")
const ModifierCatalogScript = preload("res://scripts/modifier/modifier_catalog.gd")

var _failures := 0
var _modifier_catalog: Dictionary

func _init() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		print("[SKIP] DCWorldExt unavailable")
		quit()
		return
	_modifier_catalog = ModifierCatalogScript.load_default().compile_native_catalog()
	_expect("research modifier catalog compiles", _modifier_catalog.get("ok", false))
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(compiled.get("ok", false)))
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	var facade = CountryFacadeScript.new()
	var profile := load("res://data/country/default_country.tres")
	_expect("country research configures", bool(facade.configure(
		ext, 1, 42, profile, compiled, null, _modifier_catalog).get("ok", false)))
	var goods: PackedStringArray = compiled.good_ids
	var points_good := goods.find("technology_points")
	var ids: PackedStringArray = compiled.technology_ids
	var gathering := ids.find("tech.gathering")
	var stone_knapping := ids.find("tech.stone_knapping")
	var settled_knowledge := ids.find("tech.settled_knowledge")
	var milestone_candidates: PackedInt32Array = compiled.technology_milestone_candidates
	var milestone_offsets: PackedInt32Array = compiled.technology_milestone_offsets
	for era in TechnologyCatalogScript.public_era_metadata():
		var milestone_index := ids.find(era.milestone_id)
		_expect("milestone exists for %s" % era.id, milestone_index >= 0)
		if milestone_index < 0:
			continue
		var actual := PackedStringArray()
		for offset in range(milestone_offsets[milestone_index], milestone_offsets[milestone_index + 1]):
			actual.append(ids[milestone_candidates[offset]])
		_expect("milestone thresholds and candidates match %s" % era.id,
			actual == era.milestone_candidate_ids and
			int(compiled.technology_milestone_required_counts[milestone_index]) == era.candidate_required)
	var previous_maize := ids.find("tech.wild_maize_collection")
	var previous_maritime := ids.find("tech.fishing_boats")
	var early_knowledge := ids.find("tech.early_knowledge_institution")
	var maize_propagation := ids.find("tech.maize_propagation")
	var household_production := ids.find("tech.household_production")
	var magnetic_navigation := ids.find("tech.magnetic_navigation")
	var capability_offsets: PackedInt32Array = compiled.technology_runtime_capability_offsets
	var capability_tags: PackedStringArray = compiled.technology_runtime_capability_tags
	var magnetic_capabilities := capability_tags.slice(
		capability_offsets[magnetic_navigation], capability_offsets[magnetic_navigation + 1])
	_expect("magnetic navigation compiles remote observation capability",
		magnetic_capabilities.has("research.observe_visible_foreign"))
	var kiln_firing := ids.find("tech.kiln_firing")
	var packet := {
		"country_ids": PackedStringArray(["country.test"]),
		"country_names": PackedStringArray(["测试国"]),
		"country_cash": PackedInt64Array([100000000]),
		"territory_offsets": PackedInt32Array([0, 1]),
		"territory_cells": PackedInt32Array([0]),
		# Research eligibility comes from completed technology prerequisites.
		# Signals may reveal another node, but never substitute for this chain.
		"technology_offsets": PackedInt32Array([0, 8]),
		"technology_indices": PackedInt32Array([
			gathering, stone_knapping, settled_knowledge,
			previous_maize, previous_maritime, early_knowledge,
			maize_propagation, household_production]),
		"treasury_offsets": PackedInt32Array([0, 1]),
		"treasury_good_indices": PackedInt32Array([points_good]),
		"treasury_quantities": PackedInt64Array([10000]),
	}
	_expect("country research bootstraps", bool(facade.bootstrap(
		PackedByteArray([0]), packet).get("ok", false)))
	var handle := int(facade.cell_summary(0).country_handle)
	_expect("dense completed-technology query is O(1) and handle-safe",
		facade.has_completed_technology(handle, gathering) and
		not facade.has_completed_technology(handle, magnetic_navigation))
	_expect("discovery inspiration queues", bool(facade.discover_research_signal(
		handle, &"resource.arable_land", 0, 1, 0, 1).get("ok", false))
		and bool(facade.discover_research_signal(
			handle, &"landform.coast", 0, 1, 0, 2).get("ok", false))
		and bool(facade.discover_research_signal(
			handle, &"resource.silica_sand", 0, 1, 0, 3).get("ok", false))
		and bool(facade.discover_research_signal(
			handle, &"resource.clay", 0, 1, 0, 4).get("ok", false))
		and bool(facade.discover_research_signal(
			handle, &"breakthrough.kiln_temperature", 0, 1, 0, 5).get("ok", false))
		# tech.maize_garden_horticulture now reveals on the crop itself and carries
		# a practice route: the fixture must have seen maize and own the
		# grain-practice achievement, otherwise its queue entry never advances and
		# the allocation assertions below would measure a stalled domain.
		and bool(facade.discover_research_signal(
			handle, &"bio.maize", 0, 1, 0, 6).get("ok", false))
		and bool(facade.discover_research_signal(
			handle, &"development.grain_practice_800_180d", 0, 1, 0, 7).get(
			"ok", false)))
	_expect("discovery inspiration commits", bool(ext.run_country_slice(
		{"day_index": 0}).get("done", false)))
	var revealed_snapshot: Dictionary = facade.research_snapshot(handle)
	_expect("inspiration reveals but cannot bypass a hard prerequisite",
		int(revealed_snapshot.technology_states[kiln_firing]) == 1)
	_expect("weights queue atomically", bool(facade.set_research_weights(
		handle, PackedInt32Array([7000, 3000, 0, 0]), 1, 10).get("ok", false))
		and bool(facade.enqueue_research(handle, &"tech.maize_garden_horticulture",
			0, -1, 1, 11).get("ok", false))
		and bool(facade.enqueue_research(handle, &"tech.ground_stone_tools",
			1, -1, 1, 12).get("ok", false)))
	_expect("invalid research weights fail before command enqueue",
		not bool(facade.set_research_weights(
			handle, PackedInt32Array([7000, 3000, 1, 0]), 1, 13).get("ok", true))
		and not bool(facade.set_research_weights(
			handle, PackedInt32Array([10001, -1, 0, 0]), 1, 14).get("ok", true)))
	var territory_generation_before := int(
		ext.get_country_report().get("territory_generation", -1))
	var research_generation_before := int(
		ext.get_country_report().get("research_generation", -1))
	var result: Dictionary = ext.run_country_slice({"day_index": 1})
	_expect("research day commits", bool(result.get("ok", false))
		and bool(result.get("done", false)))
	_expect("research-only day never publishes territory",
		int(result.get("territory_generation", -2)) == territory_generation_before
		and int(result.get("research_generation", -1)) > research_generation_before
		and not bool(result.get("published_to_slot", true)))
	_expect("research remainder distribution has a fixed four-domain bound",
		int(result.get("research_remainder_iterations", -1)) <= 3)
	_expect("research hot-loop diagnostics are present",
		result.has("research_activation_ms")
		and result.has("research_allocation_ms")
		and result.has("research_effect_ack_ms")
		and result.has("research_discovery_ms")
		and result.has("research_modifier_ms")
		and result.has("research_report_ms")
		and result.has("research_countries_scanned")
		and result.has("research_active_countries")
		and result.has("research_pending_checks")
		and result.has("research_discovery_checks")
		and result.has("research_modifier_queries")
		and result.has("research_modifier_cache_hits"))
	var snapshot: Dictionary = facade.research_snapshot(handle)
	var seasonal := ids.find("tech.maize_garden_horticulture")
	var composite := ids.find("tech.ground_stone_tools")
	_expect("10 points at 70/30 are exactly 7/3",
		int(snapshot.technology_progress[seasonal]) == 7000
		and int(snapshot.technology_progress[composite]) == 3000
		and int(snapshot.technology_points_stock) == 0
		and int(snapshot.consumed_total) == 10000)
	_expect("completed core prerequisites permit research",
		int(snapshot.technology_states[previous_maize]) == 5
		and int(snapshot.technology_states[previous_maritime]) == 5
		and int(snapshot.technology_progress[seasonal]) == 7000
		and int(snapshot.technology_progress[composite]) == 3000)
	_expect("queue removal preserves progress", bool(facade.remove_research(
		handle, &"tech.maize_garden_horticulture", 2, 20).get("ok", false)))
	ext.run_country_slice({"day_index": 2})
	snapshot = facade.research_snapshot(handle)
	_expect("sparse progress survives dequeue",
		int(snapshot.technology_progress[seasonal]) == 7000)
	var save_begin: Dictionary = ext.begin_country_save(4096)
	var chunks: Array[PackedByteArray] = []
	while true:
		var chunk: PackedByteArray = ext.read_country_save_chunk(4096)
		if chunk.is_empty():
			break
		chunks.append(chunk)
	var save_end: Dictionary = ext.end_country_save()
	var restored_ext: Object = ClassDB.instantiate("DCWorldExt")
	restored_ext.create_entities(1)
	var restored_facade = CountryFacadeScript.new()
	restored_facade.configure(restored_ext, 1, 42, profile, compiled, null, _modifier_catalog)
	restored_facade.bootstrap(PackedByteArray([0]), packet)
	restored_ext.begin_country_restore()
	for chunk in chunks:
		restored_ext.feed_country_restore_chunk(chunk)
	var restore_end: Dictionary = restored_ext.end_country_restore()
	var restored_handle := int(restored_facade.cell_summary(0).country_handle)
	var restored_snapshot: Dictionary = restored_facade.research_snapshot(restored_handle)
	_expect("PKCN preserves sparse progress queues policy and hash",
		bool(save_begin.get("ok", false)) and int(save_begin.schema_version) == 23
		and bool(save_end.get("ok", false)) and bool(restore_end.get("ok", false))
		and int(restored_snapshot.technology_progress[seasonal]) == 7000
		and restored_snapshot.queue_technology_indices == snapshot.queue_technology_indices
		and restored_snapshot.domain_weights_bp == snapshot.domain_weights_bp
		and int(restored_ext.get_country_state_hash()) == int(ext.get_country_state_hash()))
	var incompatible_catalog := compiled.duplicate(true)
	incompatible_catalog["technology_content_binding_hash"] = int(
		compiled.technology_content_binding_hash) + 1
	var incompatible_ext: Object = ClassDB.instantiate("DCWorldExt")
	incompatible_ext.create_entities(1)
	var incompatible_facade = CountryFacadeScript.new()
	incompatible_facade.configure(incompatible_ext, 1, 42, profile, incompatible_catalog, null, _modifier_catalog)
	incompatible_facade.bootstrap(PackedByteArray([0]), packet)
	incompatible_ext.begin_country_restore()
	for chunk in chunks:
		incompatible_ext.feed_country_restore_chunk(chunk)
	var incompatible_restore: Dictionary = incompatible_ext.end_country_restore()
	_expect("content binding changes reject PKCN with catalog_hash_mismatch",
		not bool(incompatible_restore.get("ok", false)) and String(
			incompatible_restore.get("reason", "")) == "catalog_hash_mismatch")
	var trigger_incompatible_catalog := compiled.duplicate(true)
	trigger_incompatible_catalog["technology_trigger_definition_hash"] = int(
		compiled.technology_trigger_definition_hash) + 1
	var trigger_incompatible_ext: Object = ClassDB.instantiate("DCWorldExt")
	trigger_incompatible_ext.create_entities(1)
	var trigger_incompatible_facade = CountryFacadeScript.new()
	trigger_incompatible_facade.configure(trigger_incompatible_ext, 1, 42, profile,
		trigger_incompatible_catalog, null, _modifier_catalog)
	trigger_incompatible_facade.bootstrap(PackedByteArray([0]), packet)
	trigger_incompatible_ext.begin_country_restore()
	for chunk in chunks:
		trigger_incompatible_ext.feed_country_restore_chunk(chunk)
	var trigger_incompatible_restore: Dictionary = \
		trigger_incompatible_ext.end_country_restore()
	_expect("Trigger definition changes reject PKCN with catalog_hash_mismatch",
		not bool(trigger_incompatible_restore.get("ok", false)) and String(
			trigger_incompatible_restore.get("reason", "")) == "catalog_hash_mismatch")
	_expect_strict_flax_reveal(compiled, profile, ids)
	_expect_equal_weight_progress_accumulates(compiled, profile, packet, ids)
	_expect_elevated_cost_progress_roundtrip(compiled, profile, ids)
	print("technology research runtime: %s" % ("PASS" if _failures == 0 else "FAIL"))
	quit(0 if _failures == 0 else 1)


func _expect_strict_flax_reveal(compiled: Dictionary, profile: Resource,
		ids: PackedStringArray) -> void:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	var facade = CountryFacadeScript.new()
	_expect("strict flax country configures", bool(facade.configure(
		ext, 1, 43, profile, compiled, null, _modifier_catalog).get("ok", false)))
	var packet := {
		"country_ids": PackedStringArray(["country.flax"]),
		"country_names": PackedStringArray(["亚麻门槛测试国"]),
		"country_cash": PackedInt64Array([0]),
		"territory_offsets": PackedInt32Array([0, 1]),
		"territory_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, 0]),
		"technology_indices": PackedInt32Array(),
		"treasury_offsets": PackedInt32Array([0, 0]),
		"treasury_good_indices": PackedInt32Array(),
		"treasury_quantities": PackedInt64Array(),
	}
	_expect("strict flax country bootstraps", bool(facade.bootstrap(
		PackedByteArray([0]), packet).get("ok", false)))
	var handle := int(facade.cell_summary(0).country_handle)
	var flax_identification := ids.find("tech.flax_identification")
	_expect("unrelated bast fiber queues", bool(facade.discover_research_signal(
		handle, &"bio.bast_fiber", 0, 1, 0, 1).get("ok", false)))
	_expect("unrelated bast fiber commits", bool(ext.run_country_slice(
		{"day_index": 0}).get("done", false)))
	var snapshot: Dictionary = facade.research_snapshot(handle)
	_expect("bast fiber does not reveal flax identification",
		int(snapshot.technology_states[flax_identification]) == 0)
	_expect("flax contact queues", bool(facade.discover_research_signal(
		handle, &"contact.flax", 0, 1, 1, 2).get("ok", false)))
	_expect("flax contact commits", bool(ext.run_country_slice(
		{"day_index": 1}).get("done", false)))
	snapshot = facade.research_snapshot(handle)
	_expect("flax contact reveals the identification node",
		int(snapshot.technology_states[flax_identification]) == 1)


func _expect_equal_weight_progress_accumulates(compiled: Dictionary, profile: Resource,
		packet: Dictionary, ids: PackedStringArray) -> void:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	var facade = CountryFacadeScript.new()
	_expect("equal-weight country configures", bool(facade.configure(
		ext, 1, 42, profile, compiled, null, _modifier_catalog).get("ok", false)))
	_expect("equal-weight country bootstraps", bool(facade.bootstrap(
		PackedByteArray([0]), packet).get("ok", false)))
	var handle := int(facade.cell_summary(0).country_handle)
	_expect("equal-weight discovery queues", bool(facade.discover_research_signal(
		handle, &"resource.arable_land", 0, 1, 0, 1).get("ok", false))
		and bool(facade.discover_research_signal(
			handle, &"landform.coast", 0, 1, 0, 2).get("ok", false))
		and bool(facade.discover_research_signal(
			handle, &"resource.silica_sand", 0, 1, 0, 3).get("ok", false))
		# Crop sighting + practice achievement gate tech.maize_garden_horticulture.
		and bool(facade.discover_research_signal(
			handle, &"bio.maize", 0, 1, 0, 4).get("ok", false))
		and bool(facade.discover_research_signal(
			handle, &"development.grain_practice_800_180d", 0, 1, 0, 5).get(
			"ok", false)))
	_expect("equal-weight discovery commits", bool(ext.run_country_slice(
		{"day_index": 0}).get("done", false)))
	_expect("equal-weight enqueue keeps default 25/25/25/25", bool(facade.enqueue_research(
		handle, &"tech.maize_garden_horticulture", 0, -1, 1, 10).get("ok", false)))
	_expect("equal-weight day 1 commits", bool(ext.run_country_slice(
		{"day_index": 1}).get("done", false)))
	var seasonal := ids.find("tech.maize_garden_horticulture")
	var day1: Dictionary = facade.research_snapshot(handle)
	_expect("equal weights give the only queued domain the whole treasury",
		int(day1.technology_progress[seasonal]) == 10000
		and int(day1.technology_points_stock) == 0
		and int(day1.deferred_unallocated_points) == 0
		and int(day1.consumed_total) == 10000)
	_expect("equal-weight day 2 commits", bool(ext.run_country_slice(
		{"day_index": 2}).get("done", false)))
	var day2: Dictionary = facade.research_snapshot(handle)
	_expect("empty treasury does not add further progress",
		int(day2.technology_progress[seasonal]) == 10000
		and int(day2.technology_points_stock) == 0
		and int(day2.deferred_unallocated_points) == 0
		and int(day2.consumed_total) == 10000)


func _expect_elevated_cost_progress_roundtrip(compiled: Dictionary, profile: Resource,
		ids: PackedStringArray) -> void:
	# Pottery kilns era-reward penalty multiplies country.research.cost_factor above 1.0,
	# so sparse progress can legally exceed the catalog base cost. Restore must
	# accept that ceiling instead of rejecting with research_progress_invalid.
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	var modifiers = ModifierFacadeScript.new()
	_expect("elevated-cost modifiers configure", bool(modifiers.configure(
		ext, 1).get("ok", false)))
	var facade = CountryFacadeScript.new()
	_expect("elevated-cost country configures", bool(facade.configure(
		ext, 1, 9044, profile, compiled, null, _modifier_catalog).get("ok", false)))
	var points_good := (compiled.good_ids as PackedStringArray).find("technology_points")
	var gathering := ids.find("tech.gathering")
	var stone_knapping := ids.find("tech.stone_knapping")
	var settled_knowledge := ids.find("tech.settled_knowledge")
	var previous_maize := ids.find("tech.wild_maize_collection")
	var previous_maritime := ids.find("tech.fishing_boats")
	var early_knowledge := ids.find("tech.early_knowledge_institution")
	var maize_propagation := ids.find("tech.maize_propagation")
	var household_production := ids.find("tech.household_production")
	var seasonal := ids.find("tech.maize_garden_horticulture")
	var base_cost := int(compiled.technology_costs[seasonal])
	# Stay strictly between base catalog cost and elevated effective cost so the
	# node remains in-progress and the country save boundary stays idle.
	var elevated_budget := base_cost + 1000
	var packet := {
		"country_ids": PackedStringArray(["country.elevated"]),
		"country_names": PackedStringArray(["抬高科研成本测试国"]),
		"country_cash": PackedInt64Array([100000000]),
		"territory_offsets": PackedInt32Array([0, 1]),
		"territory_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, 8]),
		"technology_indices": PackedInt32Array([
			gathering, stone_knapping, settled_knowledge,
			previous_maize, previous_maritime, early_knowledge,
			maize_propagation, household_production]),
		"treasury_offsets": PackedInt32Array([0, 1]),
		"treasury_good_indices": PackedInt32Array([points_good]),
		"treasury_quantities": PackedInt64Array([elevated_budget]),
	}
	_expect("elevated-cost country bootstraps", bool(facade.bootstrap(
		PackedByteArray([0]), packet).get("ok", false)))
	var handle := int(facade.cell_summary(0).country_handle)
	var apply_request: int = modifiers.queue_apply(
		&"era_reward.agrarian.pottery_kilns.modifier",
		{"domain": 1, "scope": 2, "entity_handle": handle, "group_handle": 0},
		{"type": 90, "id": 1}, -1, 1, 0)
	_expect("elevated-cost era penalty queues", apply_request > 0)
	_expect("elevated-cost era penalty commits", bool(ext.run_modifier_daily(0).get(
		"ok", false)) and bool(modifiers.get_command_result(apply_request).get(
		"ok", false)))
	var cost_factor := float(ext.evaluate_modifier_stat(
		1, handle, 0, "country.research.cost_factor", 1.0))
	_expect("pottery kilns era penalty raises research cost_factor", cost_factor > 1.0)
	_expect("elevated-cost discovery queues", bool(facade.discover_research_signal(
		handle, &"resource.arable_land", 0, 1, 0, 1).get("ok", false))
		# Same fixture requirement as above: the crop sighting reveals the node,
		# the practice achievement lets research advance.
		and bool(facade.discover_research_signal(
			handle, &"bio.maize", 0, 1, 0, 2).get("ok", false))
		and bool(facade.discover_research_signal(
			handle, &"development.grain_practice_800_180d", 0, 1, 0, 3).get(
			"ok", false)))
	_expect("elevated-cost discovery commits", bool(ext.run_country_slice(
		{"day_index": 0}).get("done", false)))
	_drain_modifier_idle(ext, 0)
	_expect("elevated-cost enqueue", bool(facade.set_research_weights(
		handle, PackedInt32Array([10000, 0, 0, 0]), 1, 10).get("ok", false))
		and bool(facade.enqueue_research(handle, &"tech.maize_garden_horticulture",
			0, -1, 1, 11).get("ok", false)))
	_expect("elevated-cost research day commits", bool(ext.run_country_slice(
		{"day_index": 1}).get("done", false)))
	_drain_modifier_idle(ext, 1)
	var snapshot: Dictionary = facade.research_snapshot(handle)
	var progress := int(snapshot.technology_progress[seasonal])
	_expect("elevated cost_factor allows progress above catalog base cost",
		progress > base_cost and int(snapshot.technology_states[seasonal]) == 3)
	var save_begin: Dictionary = ext.begin_country_save(4096)
	var chunks: Array[PackedByteArray] = []
	while true:
		var chunk: PackedByteArray = ext.read_country_save_chunk(4096)
		if chunk.is_empty():
			break
		chunks.append(chunk)
	var save_end: Dictionary = ext.end_country_save()
	var restored_ext: Object = ClassDB.instantiate("DCWorldExt")
	restored_ext.create_entities(1)
	var restored_modifiers = ModifierFacadeScript.new()
	restored_modifiers.configure(restored_ext, 1)
	var restored_facade = CountryFacadeScript.new()
	restored_facade.configure(restored_ext, 1, 9044, profile, compiled, null, _modifier_catalog)
	restored_facade.bootstrap(PackedByteArray([0]), packet)
	restored_ext.begin_country_restore()
	for chunk in chunks:
		restored_ext.feed_country_restore_chunk(chunk)
	var restore_end: Dictionary = restored_ext.end_country_restore()
	var restored_handle := int(restored_facade.cell_summary(0).country_handle)
	var restored_snapshot: Dictionary = restored_facade.research_snapshot(
		restored_handle)
	_expect("elevated-cost PKCN round-trip accepts progress above base cost",
		bool(save_begin.get("ok", false)) and bool(save_end.get("ok", false))
		and bool(restore_end.get("ok", false))
		and int(restored_snapshot.technology_progress[seasonal]) == progress
		and int(restored_ext.get_country_state_hash()) == int(
			ext.get_country_state_hash()))


func _drain_modifier_idle(ext: Object, day: int) -> void:
	if not ext.has_method("modifier_should_run"):
		return
	for _pass in range(8):
		if not bool(ext.modifier_should_run(day)):
			return
		ext.run_modifier_daily(day)


func _expect(label: String, condition: bool) -> void:
	if condition:
		print("  [PASS] %s" % label)
	else:
		_failures += 1
		push_error("[FAIL] %s" % label)
