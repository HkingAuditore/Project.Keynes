extends SceneTree

## Population-milestone family founding: player-owned cells open a 1-of-3
## offer that waits for a choice; AUTO mode and non-player cells pick natively.

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const ModifierCatalogScript = preload("res://scripts/modifier/modifier_catalog.gd")

var failures := 0
var fixture_terrain := 0
var fixture_river := false
var fixture_all_tech := true


func _init() -> void:
	_run()
	quit(0 if failures == 0 else 1)


func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		failures += 1


func _run() -> void:
	print("=== family founding offer runtime test ===")
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	_prepare_catalog(catalog)
	_test_player_offer_waits_and_resolves(catalog)
	_test_auto_mode_founds_without_offer(catalog)
	_test_starter_offer_waits_and_resolves(catalog)
	_test_small_cohort_opens_no_offer(catalog)
	for selected in [false, true]:
		_test_offer_survives_save_restore(catalog, selected)
	print("=== family founding offer runtime test: %s ===" % [
		"PASS" if failures == 0 else "FAIL (%d)" % failures])


func _prepare_catalog(catalog: Dictionary) -> void:
	var building_id := (catalog.building_type_ids as PackedStringArray).find(
		"gathering_ground")
	var target_margins: PackedInt32Array = catalog.building_target_operating_margin_q16
	target_margins[building_id] = 0
	catalog.building_target_operating_margin_q16 = target_margins
	var output_offsets: PackedInt32Array = catalog.building_output_offsets
	var output_quantities: PackedInt64Array = catalog.building_output_quantities
	output_quantities[int(output_offsets[building_id])] = 7000000000
	catalog.building_output_quantities = output_quantities
	var construction_days: PackedInt32Array = catalog.building_construction_days
	construction_days.fill(30)
	catalog.building_construction_days = construction_days


func _profile(mode: String) -> Dictionary:
	var profile: Dictionary = load(
		"res://data/economy/default_economy.tres").to_native_profile()
	profile.family_runtime_mode = "ACTIVE"
	profile.family_review_days = 1
	profile.family_milestone_populations = PackedInt64Array([100, 200, 500])
	profile.family_min_founder_people = 30
	profile.family_founding_choice_mode = mode
	profile.notable_person_runtime_mode = "ACTIVE"
	profile.starvation_death_rate_q32 = 0
	return profile


func _boot(catalog: Dictionary, mode: String, owner_people: int, seed: int,
		starter: bool = false) -> Object:
	var building_id := (catalog.building_type_ids as PackedStringArray).find(
		"gathering_ground")
	var owner_sig := (catalog.signature_keys as PackedStringArray).find(
		"forager|default")
	var merchant_sig := (catalog.signature_keys as PackedStringArray).find(
		"merchant|default")
	var ext := _new_ext(catalog)
	if not _configure_country(ext, catalog, seed):
		return null
	var config: Dictionary = ext.configure_economy(catalog, _profile(mode), 1, seed)
	if not bool(config.get("ok", false)):
		push_error(str(config))
		return null
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(100000000)
	var population_packet := {
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([owner_sig, merchant_sig]),
		"population": PackedInt64Array([owner_people, 140]),
		"funds": PackedInt64Array([1000000000000000, 1000000000000000]),
	}
	var market_packet := {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([building_id]),
		"building_owner_signature_ids": PackedInt32Array([owner_sig]),
		# One owner post per forager keeps the whole cohort in the owner
		# signature instead of re-sorting surplus foragers into other jobs.
		"building_counts": PackedInt64Array([owner_people]),
	}
	if starter:
		population_packet["forced_named_cells"] = PackedInt32Array([0])
		market_packet["founder_family_cells"] = PackedInt32Array([0])
		market_packet["founder_family_building_type_ids"] = PackedInt32Array([building_id])
		market_packet["founder_family_owner_signature_ids"] = PackedInt32Array([owner_sig])
	var boot: Dictionary = ext.bootstrap_economy(population_packet, market_packet)
	if not bool(boot.get("ok", false)):
		push_error(str(boot))
		return null
	return ext


func _test_player_offer_waits_and_resolves(catalog: Dictionary) -> void:
	# Leave an eligible anonymous household after the first family's 70% cap.
	var ext := _boot(catalog, "PLAYER", 600, 261001)
	_expect("player fixture boots", ext != null)
	if ext == null:
		return
	var families_before := int(ext.get_family_cell_snapshot(0, 0, 64).get("total", 0))
	_run_day(ext, 0)
	var offers: Dictionary = ext.get_family_founding_offers(0, 16)
	var rows: Array = offers.get("offers", [])
	_expect("player milestone opens exactly one offer",
		bool(offers.get("ok", false)) and int(offers.get("total", 0)) == 1)
	if rows.is_empty():
		return
	var offer: Dictionary = rows[0]
	var place: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("opening an offer reserves exactly one district place", place.get("family_reserved", -1) == 1
		and place.get("family_remaining", -1) == 3 - families_before)
	var candidates: Array = offer.get("candidates", [])
	var surnames := {}
	var stable_ids := {}
	var founders_ok := true
	for card in candidates:
		surnames[String(card.get("surname_id", ""))] = true
		stable_ids[int(card.get("stable_id", 0))] = true
		founders_ok = founders_ok and int(card.get("founders", 0)) > 0
	_expect("offer carries distinct candidate houses",
		candidates.size() > 0 and stable_ids.size() == candidates.size()
		and surnames.size() == candidates.size())
	_expect("every candidate brings positive founders", founders_ok)
	_expect("offer is OPEN, player-owned, at a positive milestone",
		String(offer.get("status", "")) == "OPEN"
		and bool(offer.get("player_choice", false))
		and int(offer.get("milestone_population", 0)) > 0)
	_expect("no family appears before the player chooses",
		int(ext.get_family_cell_snapshot(0, 0, 64).get("total", 0)) == families_before)
	_run_day(ext, 1)
	var still: Dictionary = ext.get_family_founding_offers(0, 16)
	_expect("pending offer is not duplicated while waiting",
		int(still.get("total", 0)) == 1 and int((still.offers[0] as Dictionary).get(
			"offer_id", 0)) == int(offer.get("offer_id", 0)))
	var stale: Dictionary = ext.submit_family_founding_choice(
		int(offer.get("offer_id", 0)), int(offer.get("generation", 0)) + 1, 1, 1, 1)
	_expect("stale generation is rejected",
		not bool(stale.get("ok", true))
		and String(stale.get("reason", "")) == "family_founding_offer_stale")
	var chosen: Dictionary = candidates[1]
	var submit: Dictionary = ext.submit_family_founding_choice(
		int(offer.get("offer_id", 0)), int(offer.get("generation", 0)), 1, 1, 2)
	_expect("valid choice is queued", bool(submit.get("ok", false)))
	var pending: Dictionary = ext.get_family_founding_offers(0, 16)
	_expect("submission does not double-reserve the district place",
		ext.get_market_cell_snapshot(0).get("family_reserved", -1) == 1)
	_expect("queued choice reports SELECTED_PENDING",
		String((pending.offers[0] as Dictionary).get("status", "")) == "SELECTED_PENDING")
	var duplicate: Dictionary = ext.submit_family_founding_choice(
		int(offer.get("offer_id", 0)), int(offer.get("generation", 0)), 0, 1, 3)
	_expect("second choice for the same offer is rejected",
		not bool(duplicate.get("ok", true)))
	_run_day(ext, 2)
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	var stable_list: PackedInt64Array = families.get("stable_ids", PackedInt64Array())
	_expect("chosen house is founded with its offered identity",
		stable_list.has(int(chosen.get("stable_id", 0))))
	var others_absent := true
	for index in [0, 2]:
		others_absent = others_absent and not stable_list.has(
			int((candidates[index] as Dictionary).get("stable_id", 0)))
	_expect("the two unchosen houses never appear", others_absent)
	_expect("resolved offer leaves the pending list",
		int(ext.get_family_founding_offers(0, 16).get("total", -1)) == 0)
	# The next milestone is reviewed on the following FAMILY_COMMIT.
	_run_day(ext, 3)
	var after: Dictionary = ext.get_family_founding_offers(0, 16)
	var next_rows: Array = after.get("offers", [])
	_expect("next milestone opens a fresh offer after resolution",
		next_rows.size() == 1 and int((next_rows[0] as Dictionary).get(
			"milestone_population", 0)) == 200
		and int((next_rows[0] as Dictionary).get("offer_id", 0))
			!= int(offer.get("offer_id", 0)))


func _test_auto_mode_founds_without_offer(catalog: Dictionary) -> void:
	var ext := _boot(catalog, "AUTO", 240, 261002)
	_expect("auto fixture boots", ext != null)
	if ext == null:
		return
	var families_before := int(ext.get_family_cell_snapshot(0, 0, 64).get("total", 0))
	_run_day(ext, 0)
	var report: Dictionary = ext.get_economy_report() \
		if ext.has_method("get_economy_report") else {}
	_expect("AUTO mode leaves no pending offer",
		int(ext.get_family_founding_offers(0, 16).get("total", -1)) == 0)
	_expect("AUTO mode founds a family at the first milestone",
		int(ext.get_family_cell_snapshot(0, 0, 64).get("total", 0)) > families_before)
	if not report.is_empty():
		_expect("AUTO resolution is counted",
			int(report.get("family_offers_auto_resolved", 0)) >= 1)


func _test_starter_offer_waits_and_resolves(catalog: Dictionary) -> void:
	var ext := _boot(catalog, "PLAYER", 20, 261005, true)
	_expect("starter fixture boots", ext != null)
	if ext == null:
		return
	_expect("starter bootstrap does not create a family before choice",
		int(ext.get_family_cell_snapshot(0, 0, 64).get("total", 0)) == 0)
	var offers: Dictionary = ext.get_family_founding_offers(0, 16)
	var rows: Array = offers.get("offers", [])
	_expect("starter bootstrap opens one starter offer",
		int(offers.get("total", 0)) == 1
		and String((rows[0] as Dictionary).get("kind", "")) == "STARTER")
	if rows.is_empty():
		return
	var offer: Dictionary = rows[0]
	var place: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("opening an offer reserves exactly one district place", place.get("family_reserved", -1) == 1
		and place.get("family_remaining", -1) == 3)
	var candidates: Array = offer.get("candidates", [])
	_expect("starter offer still has three family candidates",
		candidates.size() == 3)
	var choice: Dictionary = ext.submit_family_founding_choice(
		int(offer.get("offer_id", 0)), int(offer.get("generation", 0)), 1, 0, 1)
	_expect("starter family choice is queued", bool(choice.get("ok", false)))
	_run_day(ext, 0)
	_expect("starter family is created only after choice",
		int(ext.get_family_cell_snapshot(0, 0, 64).get("total", 0)) == 1
		and int(ext.get_family_founding_offers(0, 16).get("total", 0)) == 0)

	_expect("committed national registry is bound", ext.has_method("get_country_family_registry"))
	if not ext.has_method("get_country_family_registry"): return
	var country := int(ext.get_country_cell_summary(0).country_handle)
	var registry: Dictionary = ext.get_country_family_registry(country)
	_expect("registry rejects an absent country", not ext.get_country_family_registry(0).get("ok", true))
	_expect("registry excludes foreign branches", ext.get_country_family_registry(country + 1).get("branches", []).is_empty())
	_expect("registry reflects only committed starter", registry.get("ok", false) and registry.country_handle == country and registry.branches.size() == 1)
	if not registry.get("branches", []).is_empty():
		var row: Dictionary = registry.branches[0]
		var local: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
		_expect("city dispatchable reflects the same branch, not total house population",
			local.get("dispatchable_populations", PackedInt64Array()) == PackedInt64Array([row.dispatchable]))
		var branches: Dictionary = ext.get_family_branches(row.family_handle, 0, 64)
		_expect("cell page exposes resident branch population distinct from dispatch permission",
			local.has("local_populations") and local.local_populations == branches.populations and local.local_populations[0] >= row.dispatchable)
		_expect("national row matches the sealed identity and branch", row.stable_id == candidates[1].stable_id and row.cell == 0 and row.branch_count == 1 and row.build.stable_id == row.stable_id and row.build.day == registry.day)
		for key in candidates[1].effect_keys:
			_expect("national row retains owned core " + key, key in row.effect_keys)
		_expect("repeated registry read is pure", ext.get_country_family_registry(country) == registry)


func _test_small_cohort_opens_no_offer(catalog: Dictionary) -> void:
	# 20 owner-signature people cannot supply 30 founders even though the cell
	# (160 people) crosses the 100 milestone.
	var ext := _boot(catalog, "PLAYER", 20, 261003)
	_expect("small fixture boots", ext != null)
	if ext == null:
		return
	_run_day(ext, 0)
	_expect("no offer when no candidate can bring 30 founders",
		int(ext.get_family_founding_offers(0, 16).get("total", -1)) == 0)


func _test_offer_survives_save_restore(catalog: Dictionary, selected: bool) -> void:
	var ext := _boot(catalog, "PLAYER", 240, 261004)
	if ext == null:
		_expect("save fixture boots", false)
		return
	_run_day(ext, 0)
	var before: Dictionary = ext.get_family_founding_offers(0, 16)
	_expect("published offer precedes checkpoint", before.get("total", 0) == 1)
	if before.get("total", 0) != 1: return
	var offer: Dictionary = before.offers[0]
	if selected:
		var accepted: Dictionary = ext.submit_family_founding_choice(offer.offer_id, offer.generation, 1, 1, 1)
		_expect("selected offer queues before saving", accepted.get("ok", false))
		before = ext.get_family_founding_offers(0, 16)
	var hash_before := int(ext.get_economy_state_hash())
	var save_begin: Dictionary = ext.begin_economy_save(4096)
	_expect("PKEC save begins", bool(save_begin.get("ok", false))
		and int(save_begin.get("schema_version", 0)) > 0)
	var chunks: Array[PackedByteArray] = []
	for _i in 4096:
		var chunk: PackedByteArray = ext.read_economy_save_chunk(4096)
		if chunk.is_empty():
			break
		chunks.append(chunk)
	_expect("save completes", bool(ext.end_economy_save().get("ok", false)))
	var restored := _new_ext(catalog)
	_configure_country(restored, catalog, 261004)
	restored.configure_economy(catalog, _profile("PLAYER"), 1, 261004)
	restored.begin_economy_restore()
	var chunks_ok := true
	for chunk in chunks:
		chunks_ok = chunks_ok and bool(
			restored.feed_economy_restore_chunk(chunk).get("ok", false))
	var restore_end: Dictionary = restored.end_economy_restore()
	_expect("restore accepts founding section", chunks_ok
		and bool(restore_end.get("ok", false)))
	if not bool(restore_end.get("ok", false)):
		print("restore end diagnostic=", restore_end)
	_expect("state hash round-trips with a pending offer",
		int(restored.get_economy_state_hash()) == hash_before)
	var after: Dictionary = restored.get_family_founding_offers(0, 16)
	_expect("pending offer and its cards survive restore",
		int(after.get("total", 0)) == int(before.get("total", -1))
		and int(after.get("total", 0)) == 1
		and str((after.offers[0] as Dictionary).get("candidates"))
			== str((before.offers[0] as Dictionary).get("candidates")))

	if after.get("total", 0) != 1: return
	_expect("restored status and reservation match", after.offers[0].status == before.offers[0].status
		and restored.get_market_cell_snapshot(0).family_reserved == 1)
	if selected:
		_reject_damaged_choices(restored, chunks, offer, hash_before)
	else:
		for world in [ext, restored]:
			var choice: Dictionary = world.submit_family_founding_choice(offer.offer_id, offer.generation, 1, 1, 1)
			_expect("same choice after open checkpoint", choice.get("ok", false))
	for day in range(1, 9):
		for world in [ext, restored]:
			var report := _run_calendar_day(world, day)
			_expect("day %d settles and conserves" % day, report.get("done", false) and not report.get("fatal", false)
				and report.goods_error == 0 and report.money_error == 0 and report.population_error == 0)
		_expect("day %d state hash equals uninterrupted timeline (selected=%s)" % [day, selected],
			ext.get_economy_state_hash() == restored.get_economy_state_hash())
	_expect("selected identity actually founded", restored.get_family_cell_snapshot(0, 0, 16).total > 0)


var _modifier_fixture: Dictionary = {}


func _new_ext(catalog: Dictionary) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	if _modifier_fixture.is_empty():
		_modifier_fixture = ModifierCatalogScript.load_default().compile_native_catalog()
		_modifier_fixture.erase("ok")
	ext.configure_modifiers(_modifier_fixture, 1)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(sid, 0, PackedFloat32Array([0.5]))
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation",
			&"cell_is_water", &"cell_has_river", &"cell_weather_type", &"cell_cover"]:
		var sid: int = ext.register_component(slot_name, 2, 1, false)
		var value := fixture_terrain if slot_name == &"cell_terrain" else (int(fixture_river) if slot_name == &"cell_has_river" else 0)
		ext.write_u8_range(sid, 0, PackedByteArray([value]))
	for i in range((catalog.building_resource_ids as PackedStringArray).size()):
		var reserve_sid: int = ext.register_component(StringName(
			(catalog.building_resource_reserve_slots as PackedStringArray)[i]), 0, 1, false)
		var extra_sid: int = ext.register_component(StringName(
			(catalog.building_resource_extra_slots as PackedStringArray)[i]), 0, 1, false)
		ext.write_f32_range(reserve_sid, 0, PackedFloat32Array([1000000.0]))
		ext.write_f32_range(extra_sid, 0, PackedFloat32Array([0.0]))
	return ext


func _configure_country(ext: Object, catalog: Dictionary, seed: int) -> bool:
	var technology_indices := PackedInt32Array()
	var techs: PackedStringArray = catalog.technology_ids if fixture_all_tech else PackedStringArray()
	technology_indices.resize(techs.size())
	for index in range(technology_indices.size()):
		technology_indices[index] = index
	var configured: Dictionary = ext.configure_country(catalog, {
		"country_runtime_mode": "ACTIVE",
		"starting_technology_ids": techs,
	}, 1, seed)
	if not bool(configured.get("ok", false)):
		return false
	return bool(ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.family_founding_test"]),
		"country_names": PackedStringArray(["立族测试国"]),
		"country_cash": PackedInt64Array([0]),
		"territory_offsets": PackedInt32Array([0, 1]),
		"territory_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, technology_indices.size()]),
		"technology_indices": technology_indices,
		"treasury_offsets": PackedInt32Array([0, 0]),
		"treasury_good_indices": PackedInt32Array(),
		"treasury_quantities": PackedInt64Array(),
	}, PackedByteArray([0])).get("ok", false))


func _run_day(ext: Object, day: int) -> Dictionary:
	return _run_calendar_day(ext, day * 5)


func _run_calendar_day(ext: Object, simulation_day: int) -> Dictionary:
	var report := {}
	for slice in 512:
		report = ext.run_economy_slice({
			"day_index": simulation_day,
			"tick_index": simulation_day * 1000 + slice,
		})
		if bool(report.get("done", false)):
			return report
	return report


# PKEC 76 section 35. This fixture has one pending offer, no completed
# milestones and one queued choice. Keep the envelope valid for each error.
func _reject_damaged_choices(world: Object, chunks: Array, offer: Dictionary, expected_hash: int) -> void:
	const Checkpoint = preload("res://tests/economy/market_checkpoint.gd")
	for index in chunks.size():
		var frame: PackedByteArray = chunks[index]
		if frame.decode_u16(6) != 35: continue
		const CARD := 16 + 37 + 55
		var traits := CARD + 48 + 4 * frame.decode_u32(CARD + 44)
		var second := traits + 4 + 8 * frame.decode_u32(traits)
		var choice := frame.size() - 41
		var shape: bool = frame.decode_u32(8) == 3 and frame[53] == 2 and frame[choice] == 3 \
			and frame.decode_s64(CARD) == offer.candidates[0].stable_id \
			and frame.decode_s64(second) == offer.candidates[1].stable_id
		_expect("single founding choice frame has expected records", shape)
		if not shape: return
		var expected := {
			"duplicate_identity": "restore_family_founding_candidate_invalid",
			"invalid_parent": "restore_family_split_identity_invalid",
			"stale_generation": "restore_family_founding_choice_invalid",
			"invalid_index": "restore_family_founding_choice_invalid",
			"duplicate_choice": "save_family_founding_header_invalid",
			"orphan": "restore_family_founding_choice_orphan",
		}
		for fault in expected:
			var bad := frame.duplicate()
			match fault:
				"duplicate_identity": bad.encode_s64(second, frame.decode_s64(CARD))
				"invalid_parent": bad.encode_s64(CARD - 9, 4294967399)
				"stale_generation": bad.encode_u32(choice + 9, offer.generation + 1)
				"invalid_index": bad.encode_s32(choice + 13, offer.candidates.size())
				"orphan": bad.encode_s64(choice + 1, offer.offer_id + 99)
				"duplicate_choice":
					bad.append_array(frame.slice(choice))
					bad.encode_u32(8, 4)
					bad.encode_u32(12, bad.size() - 16)
					bad.encode_u32(33, 2)
			var damaged := chunks.duplicate()
			damaged[index] = bad
			var result := Checkpoint.restore_economy(world, damaged)
			_expect("reject %s without changing the active offer (%s)" % [fault, result.get("reason")],
				not result.get("ok", true) and result.get("reason") == expected[fault]
				and world.get_economy_state_hash() == expected_hash
				and world.get_market_cell_snapshot(0).family_reserved == 1)
		return
	_expect("founding frame present", false)
