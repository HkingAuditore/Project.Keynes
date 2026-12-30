extends "res://tests/family/family_founding_offer_runtime_test.gd"

## Exercise actual cohort migration, pending branch proposals, conserved whole-
## branch transfer, later arrivals, and both pending/resolved save boundaries.
const SPLIT_SEED := 261017
var _foreign_target := false
var _fixture_cells := 2

func _init() -> void:
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	catalog.erase("ok")
	_prepare_catalog(catalog)
	_test_split_choice(catalog)
	_test_split_policy_absorb_and_retain(catalog)
	_test_newly_acquired_player_cell(catalog)
	print("=== family split choice runtime: %d failures ===" % failures)
	quit(0 if failures == 0 else 1)

func _split_profile() -> Dictionary:
	var profile := _profile("PLAYER")
	profile.family_milestone_populations = PackedInt64Array([1000000])
	profile.notable_person_runtime_mode = "ACTIVE"
	return profile

func _split_world(catalog: Dictionary) -> Object:
	var ext := _new_ext(catalog)
	_configure_country(ext, catalog, SPLIT_SEED)
	ext.configure_economy(catalog, _split_profile(), 2, SPLIT_SEED)
	ext.start_runtime_worker({"simulation_thread_mode": "OFF", "economy_production_writer": "compact_slice"})
	return ext

func _test_split_choice(catalog: Dictionary) -> void:
	var ext := _split_world(catalog)
	var owner := (catalog.signature_keys as PackedStringArray).find("forager|default")
	var merchant := (catalog.signature_keys as PackedStringArray).find("merchant|default")
	var building := (catalog.building_type_ids as PackedStringArray).find("gathering_ground")
	var stock := PackedInt64Array()
	stock.resize(_fixture_cells * (catalog.good_ids as PackedStringArray).size())
	stock.fill(100000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([owner, merchant]),
		"population": PackedInt64Array([600, 100]),
		"funds": PackedInt64Array([1000000000000000, 1000000000000000]),
	}, {
		"founder_family_cells": PackedInt32Array([0]),
		"founder_family_building_type_ids": PackedInt32Array([building]),
		"founder_family_owner_signature_ids": PackedInt32Array([owner]),
		"stock": stock,
		"building_cells": PackedInt32Array([0, 1]),
		"building_type_ids": PackedInt32Array([building, building]),
		"building_owner_signature_ids": PackedInt32Array([owner, owner]),
		"building_counts": PackedInt64Array([300, 300]),
	})
	_expect("split fixture bootstraps", bool(boot.get("ok", false)))
	var starters: Array = ext.get_family_founding_offers(0, 16).offers
	_expect("player receives one starter offer", starters.size() == 1 and starters[0].kind == "STARTER"
		and starters[0].candidates.size() == 3)
	if starters.size() != 1 or starters[0].candidates.size() != 3: return
	var starter: Dictionary = starters[0]
	var choice: Dictionary = ext.submit_family_founding_choice(starter.offer_id, starter.generation, 1, 0, 1)
	_expect("starter queues without creating the parent", choice.get("ok", false)
		and ext.get_family_cell_snapshot(0, 0, 64).total == 0)
	_expect("starter day conserves ledgers", _conserved(_run_day(ext, 0)))
	var initial: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	_expect("fixture has one starter family", int(initial.get("total", 0)) == 1)
	if int(initial.get("total", 0)) == 0:
		print("bootstrap diagnostic=", boot)
		return
	var parent := int(initial.family_handles[0])
	var parent_traits := _trait_key_set(ext.get_family_traits(parent))
	_expect("committed parent matches the chosen starter", initial.stable_ids[0] == starter.candidates[1].stable_id
		and _owns_proposal(ext, 0, parent, starter.candidates[1])
		and ext.get_family_founding_offers(0, 16).total == 0)
	var surname := String(initial.surnames[0])
	# Move half the staffed cohort: both branches retain members above the split threshold.
	_move_owner(ext, owner, 150, 5, 2)
	var report := _run_day(ext, 1)
	_expect("migration day conserves ledgers", _conserved(report))
	var offers: Dictionary = ext.get_family_founding_offers(0, 16)
	_expect("player branch opens a split proposal", int(offers.get("total", 0)) == 1)
	if int(offers.get("total", 0)) != 1:
		print("offers=", offers, " branches=", ext.get_family_branches(parent, 0, 64))
		return
	var offer: Dictionary = offers.offers[0]
	var cards: Array = offer.candidates
	_expect("three proposals preserve the surname and reference the parent",
		String(offer.get("kind", "")) == "SPLIT" and cards.size() == 3
		and int(offer.get("source_family_handle", 0)) == parent
		and cards.all(func(card: Dictionary) -> bool: return String(card.get("surname", "")) == surname))
	_expect("default split deduplicates newly added traits across the three cards",
		_no_duplicate_added_traits(parent_traits, cards))
	var before: Dictionary = ext.get_family_cell_snapshot(1, 0, 64)
	_expect("pending proposals create no new family", int(before.total) == 1
		and int(before.family_handles[0]) == parent)
	var restored := _roundtrip(ext, catalog)
	_expect("pending split survives save and restore", int(restored.get_family_founding_offers(0, 16).get("total", 0)) == 1
		and restored.get_family_founding_offers(0, 16).offers[0] == offer)
	ext = restored
	_run_day(ext, 2)
	_expect("waiting neither auto-splits nor duplicates the proposal",
		int(ext.get_family_founding_offers(0, 16).get("total", 0)) == 1
		and int(ext.get_family_cell_snapshot(1, 0, 64).family_handles[0]) == parent)
	var submit: Dictionary = ext.submit_family_founding_choice(int(offer.offer_id), int(offer.generation), 1, 15, 3)
	_expect("split choice is accepted", bool(submit.get("ok", false)))
	report = _run_day(ext, 3)
	_expect("split selection conserves ledgers", _conserved(report))
	var after: Dictionary = ext.get_family_cell_snapshot(1, 0, 64)
	var chosen: Dictionary = cards[1]
	_expect("whole local branch has one chosen identity and keeps its surname",
		int(after.total) == 1 and int(after.stable_ids[0]) == int(chosen.stable_id)
		and String(after.surnames[0]) == surname and int(after.family_handles[0]) != parent)
	var child := int(after.family_handles[0])
	_expect("child effects match the frozen proposal",
		_owns_proposal(ext, 1, child, chosen))
	var origin: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	_expect("parent remains in the original city", (origin.family_handles as PackedInt64Array).has(parent))
	_expect("resolved split leaves no pending offer", int(ext.get_family_founding_offers(0, 16).get("total", -1)) == 0)
	var traits: Dictionary = ext.get_family_traits(child)
	var actual_traits := {}
	var chosen_traits := {}
	for i in (traits.get("trait_keys", PackedStringArray()) as PackedStringArray).size():
		actual_traits[String(traits.trait_keys[i])] = int(traits.strength_q16[i])
	for i in (chosen.get("trait_keys", PackedStringArray()) as PackedStringArray).size():
		chosen_traits[String(chosen.trait_keys[i])] = int(chosen.trait_strength_q16[i])
	_expect("chosen traits match the frozen proposal", not actual_traits.is_empty() and actual_traits == chosen_traits)
	ext = _roundtrip(ext, catalog)
	_move_owner(ext, owner, 40, 20, 4)
	report = _run_day(ext, 4)
	_expect("later parent arrivals conserve ledgers", _conserved(report))
	after = ext.get_family_cell_snapshot(1, 0, 64)
	_expect("later parent arrivals keep their identity alongside the independent child",
		int(after.total) == 2 and (after.family_handles as PackedInt64Array).has(parent)
		and (after.family_handles as PackedInt64Array).has(child)
		and int(ext.get_family_founding_offers(0, 16).get("total", -1)) == 0)
	ext = _roundtrip(ext, catalog)
	after = ext.get_family_cell_snapshot(1, 0, 64)
	_expect("parent and child remain separate after save and restore",
		int(after.total) == 2 and (after.family_handles as PackedInt64Array).has(parent)
		and (after.family_handles as PackedInt64Array).has(child))

# The registry includes dormant cores, unlike the active branch modifier view.
func _trait_key_set(snapshot: Dictionary) -> Dictionary:
	var out := {}
	for k in (snapshot.get("trait_keys", PackedStringArray()) as PackedStringArray):
		out[String(k)] = true
	return out

func _effect_key_set(keys: PackedStringArray) -> Dictionary:
	var out := {}
	for k in keys:
		out[String(k)] = true
	return out

func _parent_effect_keys(ext: Object, cell: int, handle: int) -> PackedStringArray:
	var country := int(ext.get_country_cell_summary(cell).country_handle)
	for row in ext.get_country_family_registry(country).branches:
		if row.family_handle == handle and row.cell == cell:
			return PackedStringArray(row.effect_keys)
	return PackedStringArray()

func _no_duplicate_added_traits(parent_traits: Dictionary, cards: Array) -> bool:
	var seen_added := {}
	for card: Dictionary in cards:
		for k in (card.get("trait_keys", PackedStringArray()) as PackedStringArray):
			var key := String(k)
			if parent_traits.has(key):
				continue
			if seen_added.has(key):
				return false
			seen_added[key] = true
	return true

func _setup_split_policy_fixture(catalog: Dictionary, seed_value: int) -> Dictionary:
	_fixture_cells = 2
	_foreign_target = false
	var ext := _new_ext(catalog)
	_configure_country(ext, catalog, seed_value)
	ext.configure_economy(catalog, _split_profile(), 2, seed_value)
	ext.start_runtime_worker({"simulation_thread_mode": "OFF", "economy_production_writer": "compact_slice"})
	var owner := (catalog.signature_keys as PackedStringArray).find("forager|default")
	var merchant := (catalog.signature_keys as PackedStringArray).find("merchant|default")
	var building := (catalog.building_type_ids as PackedStringArray).find("gathering_ground")
	var stock := PackedInt64Array()
	stock.resize(_fixture_cells * (catalog.good_ids as PackedStringArray).size())
	stock.fill(100000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([owner, merchant]),
		"population": PackedInt64Array([600, 100]),
		"funds": PackedInt64Array([1000000000000000, 1000000000000000]),
	}, {
		"founder_family_cells": PackedInt32Array([0]),
		"founder_family_building_type_ids": PackedInt32Array([building]),
		"founder_family_owner_signature_ids": PackedInt32Array([owner]),
		"stock": stock,
		"building_cells": PackedInt32Array([0, 1]),
		"building_type_ids": PackedInt32Array([building, building]),
		"building_owner_signature_ids": PackedInt32Array([owner, owner]),
		"building_counts": PackedInt64Array([300, 300]),
	})
	if not bool(boot.get("ok", false)):
		return {}
	var starter: Dictionary = ext.get_family_founding_offers(0, 16).offers[0]
	ext.submit_family_founding_choice(starter.offer_id, starter.generation, 0, 0, 1)
	_run_day(ext, 0)
	var initial: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(initial.get("total", 0)) != 1:
		return {}
	return {"ext": ext, "parent": int(initial.family_handles[0]), "owner": owner}

func _open_split_with_policy(catalog: Dictionary, seed_value: int, policy_flag: int) -> Dictionary:
	var fx := _setup_split_policy_fixture(catalog, seed_value)
	if fx.is_empty():
		return {}
	var ext: Object = fx.ext
	var parent: int = fx.parent
	var owner: int = fx.owner
	var submitted: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([23]), # COMMAND_FAMILY_SET_SPLIT_POLICY
		"effective_days": PackedInt64Array([1]),
		"sequences": PackedInt64Array([2]),
		"target_handles": PackedInt64Array([parent]),
		"i32_0": PackedInt32Array([policy_flag]),
		"i32_1": PackedInt32Array([0]),
		"i64_0": PackedInt64Array([192 if policy_flag == 2 else 0]),
		"i64_1": PackedInt64Array([0]),
	})
	if not bool(submitted.get("ok", false)):
		return {}
	_run_day(ext, 1)
	var parent_traits := _trait_key_set(ext.get_family_traits(parent))
	var parent_effects := _effect_key_set(_parent_effect_keys(ext, 0, parent))
	_move_owner(ext, owner, 150, 5, 3)
	_run_day(ext, 2)
	var offers: Dictionary = ext.get_family_founding_offers(0, 16)
	if int(offers.get("total", 0)) != 1:
		return {}
	return {
		"offer": offers.offers[0],
		"parent_traits": parent_traits,
		"parent_effects": parent_effects,
	}

func _test_split_policy_absorb_and_retain(catalog: Dictionary) -> void:
	# retain_lineage (flag=1): prestige 0/I keeps round(total * 70%) traits, adds 0 traits/effects.
	var retain := _open_split_with_policy(catalog, SPLIT_SEED + 1, 1)
	_expect("retain_lineage split fixture opens offer", not retain.is_empty())
	if not retain.is_empty():
		var p_traits: Dictionary = retain.parent_traits
		var p_effects: Dictionary = retain.parent_effects
		var expected_keep: int = maxi(0, (p_traits.size() * 70 + 50) / 100)
		var retain_ok := true
		for card: Dictionary in retain.offer.candidates:
			var c_traits: PackedStringArray = card.get("trait_keys", PackedStringArray())
			var c_effects: PackedStringArray = card.get("effect_keys", PackedStringArray())
			if c_traits.size() != expected_keep:
				retain_ok = false
			for t in c_traits:
				if not p_traits.has(String(t)):
					retain_ok = false
			for e in c_effects:
				if not p_effects.has(String(e)):
					retain_ok = false
		_expect("retain_lineage tier 0/I keeps round(70%) parent traits and adds nothing", retain_ok)
		var saw_retained_effect := false
		for offset in range(1, 6):
			var r := _open_split_with_policy(catalog, SPLIT_SEED + 200 + offset, 1)
			if r.is_empty():
				continue
			for card: Dictionary in r.offer.candidates:
				for e in (card.get("effect_keys", PackedStringArray()) as PackedStringArray):
					if r.parent_effects.has(String(e)):
						saw_retained_effect = true
		_expect("retain_lineage retains dormant parent effects", saw_retained_effect)
	# absorb_all (flag=2): prestige 0/I keeps all parent content and adds exactly 1 trait OR effect.
	var saw_trait_gain := false
	var saw_effect_gain := false
	var absorb_ok := true
	var dedup_ok := true
	for offset in range(1, 6):
		var absorb := _open_split_with_policy(catalog, SPLIT_SEED + 100 + offset, 2)
		if absorb.is_empty():
			absorb_ok = false
			continue
		var p_traits: Dictionary = absorb.parent_traits
		var p_effects: Dictionary = absorb.parent_effects
		var cards: Array = absorb.offer.candidates
		if cards.size() != 3:
			absorb_ok = false
			continue
		if not _no_duplicate_added_traits(p_traits, cards):
			dedup_ok = false
		for card: Dictionary in cards:
			var c_traits := _trait_key_set({"trait_keys": card.get("trait_keys", PackedStringArray())})
			var c_effects := _effect_key_set(PackedStringArray(card.get("effect_keys", PackedStringArray())))
			if c_traits.size() > 64:
				absorb_ok = false
			for t in p_traits.keys():
				if not c_traits.has(t):
					absorb_ok = false
			for e in p_effects.keys():
				if not c_effects.has(e):
					absorb_ok = false
			var dt := c_traits.size() - p_traits.size()
			var de := c_effects.size() - p_effects.size()
			if dt + de != 1 or dt < 0 or de < 0:
				print("absorb diag offset=", offset, " dt=", dt, " de=", de,
					" p_t=", p_traits.size(), " c_t=", c_traits.size(),
					" p_e=", p_effects.keys(), " c_e=", c_effects.keys())
				absorb_ok = false
			if dt == 1:
				saw_trait_gain = true
			if de == 1:
				saw_effect_gain = true
	_expect("absorb_all tier 0/I retains parent content and adds exactly 1 trait or effect", absorb_ok)
	_expect("absorb_all tier 0/I can roll both new traits and new effects", saw_trait_gain and saw_effect_gain)
	if not (saw_trait_gain and saw_effect_gain):
		print("absorb saw_trait_gain=", saw_trait_gain, " saw_effect_gain=", saw_effect_gain)
	_expect("absorb_all deduplicates newly added traits across the three cards", dedup_ok)

func _owns_proposal(ext: Object, cell: int, handle: int, proposal: Dictionary) -> bool:
	var country := int(ext.get_country_cell_summary(cell).country_handle)
	for row in ext.get_country_family_registry(country).branches:
		if row.family_handle == handle and row.cell == cell:
			return row.stable_id == proposal.stable_id and PackedStringArray(row.effect_keys) == PackedStringArray(proposal.effect_keys)
	return false

func _move_owner(ext: Object, signature: int, count: int, day: int, sequence: int) -> void:
	var cohorts: Dictionary = ext.get_population_cell_snapshot(0)
	var signatures: PackedInt32Array = cohorts.signature_ids
	var index := signatures.find(signature)
	_expect("source owner cohort exists", index >= 0)
	if index < 0:
		return
	var submitted: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([7]), "effective_days": PackedInt64Array([day]),
		"sequences": PackedInt64Array([sequence]),
		"target_handles": PackedInt64Array([int(cohorts.handles[index])]),
		"i32_0": PackedInt32Array([1]), "i32_1": PackedInt32Array([0]),
		"i64_0": PackedInt64Array([count]), "i64_1": PackedInt64Array([0]),
	})
	_expect("migration command queues", bool(submitted.get("ok", false)))
	if not bool(submitted.get("ok", false)): print("migration diagnostic=", submitted)

func _roundtrip(ext: Object, catalog: Dictionary) -> Object:
	var before := int(ext.get_economy_state_hash())
	ext.begin_economy_save(4096)
	var chunks: Array[PackedByteArray] = []
	for i in 4096:
		var chunk: PackedByteArray = ext.read_economy_save_chunk(4096)
		if chunk.is_empty(): break
		chunks.append(chunk)
	_expect("split save completes", bool(ext.end_economy_save().get("ok", false)))
	var restored := _split_world(catalog)
	restored.begin_economy_restore()
	var valid := true
	for chunk in chunks:
		valid = valid and bool(restored.feed_economy_restore_chunk(chunk).get("ok", false))
	var end: Dictionary = restored.end_economy_restore()
	_expect("split restore preserves state hash", valid and bool(end.get("ok", false))
		and int(restored.get_economy_state_hash()) == before)
	if not bool(end.get("ok", false)): print("restore diagnostic=", end)
	return restored

func _conserved(report: Dictionary) -> bool:
	return bool(report.get("done", false)) and not bool(report.get("fatal", false)) \
		and int(report.get("population_error", 1)) == 0 and int(report.get("money_error", 1)) == 0 \
		and int(report.get("goods_error", 1)) == 0

func _test_newly_acquired_player_cell(catalog: Dictionary) -> void:
	_fixture_cells = 3
	_foreign_target = true
	var ext := _new_ext(catalog)
	_configure_country(ext, catalog, SPLIT_SEED)
	_foreign_target = false
	var profile := _profile("PLAYER")
	ext.configure_economy(catalog, profile, 3, SPLIT_SEED)
	ext.start_runtime_worker({"simulation_thread_mode": "OFF", "economy_production_writer": "compact_slice"})
	var owner := (catalog.signature_keys as PackedStringArray).find("forager|default")
	var merchant := (catalog.signature_keys as PackedStringArray).find("merchant|default")
	var building := (catalog.building_type_ids as PackedStringArray).find("gathering_ground")
	var stock := PackedInt64Array()
	stock.resize(_fixture_cells * (catalog.good_ids as PackedStringArray).size())
	stock.fill(100000000)
	ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([1, 1]), "signature_ids": PackedInt32Array([owner, merchant]),
		"population": PackedInt64Array([240, 140]),
		"funds": PackedInt64Array([1000000000000000, 1000000000000000]),
	}, {"stock": stock, "building_cells": PackedInt32Array([1]),
		"building_type_ids": PackedInt32Array([building]),
		"building_owner_signature_ids": PackedInt32Array([owner]),
		"building_counts": PackedInt64Array([240])})
	var opening: Dictionary = ext.run_economy_slice({"day_index": 0, "tick_index": 0, "slice_budget_ms": 0.1})
	_expect("territory fixture pauses inside a frozen economy epoch", not bool(opening.get("done", false)))
	var country := int(ext.get_country_cell_summary(0).country_handle)
	var facade := CountryFacade.new()
	facade._world_ext = ext
	facade._configured = true
	var queued := facade.submit([{"opcode": 3, "effective_day": 0, "sequence": 91,
		"target_handle": country, "cell": 1}])
	var claimed: Dictionary = ext.run_country_slice({"day_index": 0})
	_expect("Country transfers the foreign cell after economy begins", bool(queued.get("ok", false))
		and bool(claimed.get("ok", false)) and int(ext.get_country_cell_summary(1).country_handle) == country)
	var report := _run_day(ext, 0)
	_expect("newly acquired player's ordinary family waits for support", _conserved(report)
		and int(ext.get_family_cell_snapshot(1, 0, 64).get("total", -1)) == 0
		and int(ext.get_family_founding_offers(0, 16).get("total", 0)) == 1)
	if not _conserved(report) or int(ext.get_family_founding_offers(0, 16).get("total", 0)) != 1:
		print("claim diagnostic=", {"fatal": report.get("fatal"), "reason": report.get("reason"),
			"population_error": report.get("population_error"), "money_error": report.get("money_error"),
			"goods_error": report.get("goods_error"), "done": report.get("done"),
			"offers": ext.get_family_founding_offers(0, 16), "families": ext.get_family_cell_snapshot(1, 0, 64)})


func _new_ext(catalog: Dictionary) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(_fixture_cells)
	var modifier_catalog: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	modifier_catalog.erase("ok")
	ext.configure_modifiers(modifier_catalog, _fixture_cells)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		var arr := PackedFloat32Array()
		arr.resize(_fixture_cells)
		arr.fill(0.5)
		ext.write_f32_range(sid, 0, arr)
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation",
			&"cell_is_water", &"cell_has_river", &"cell_weather_type", &"cell_cover"]:
		var sid: int = ext.register_component(slot_name, 2, 1, false)
		var arr := PackedByteArray()
		arr.resize(_fixture_cells)
		arr.fill(0)
		ext.write_u8_range(sid, 0, arr)
	for i in range((catalog.building_resource_ids as PackedStringArray).size()):
		var reserve_sid: int = ext.register_component(StringName(
			(catalog.building_resource_reserve_slots as PackedStringArray)[i]), 0, 1, false)
		var extra_sid: int = ext.register_component(StringName(
			(catalog.building_resource_extra_slots as PackedStringArray)[i]), 0, 1, false)
		var res_arr := PackedFloat32Array()
		res_arr.resize(_fixture_cells)
		res_arr.fill(1000000.0)
		var ext_arr := PackedFloat32Array()
		ext_arr.resize(_fixture_cells)
		ext_arr.fill(0.0)
		ext.write_f32_range(reserve_sid, 0, res_arr)
		ext.write_f32_range(extra_sid, 0, ext_arr)
	return ext


func _configure_country(ext: Object, catalog: Dictionary, seed: int) -> bool:
	var technology_indices := PackedInt32Array()
	technology_indices.resize((catalog.technology_ids as PackedStringArray).size())
	for index in range(technology_indices.size()):
		technology_indices[index] = index
	var technology_count := technology_indices.size()
	if _foreign_target:
		technology_indices.append_array(technology_indices.duplicate())
	var configured: Dictionary = ext.configure_country(catalog, {
		"country_runtime_mode": "ACTIVE",
		"starting_technology_ids": catalog.technology_ids,
	}, _fixture_cells, seed)
	if not bool(configured.get("ok", false)):
		return false
	var booted := bool(ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.family_founding_test", "country.foreign"]) if _foreign_target else PackedStringArray(["country.family_founding_test"]),
		"country_names": PackedStringArray(["立族测试国", "外国"]) if _foreign_target else PackedStringArray(["立族测试国"]),
		"country_cash": PackedInt64Array([0, 0]) if _foreign_target else PackedInt64Array([0]),
		"territory_offsets": PackedInt32Array([0, 1, 3]) if _foreign_target else PackedInt32Array([0, 2]),
		"territory_cells": PackedInt32Array([0, 1, 2]) if _foreign_target else PackedInt32Array([0, 1]),
		"technology_offsets": PackedInt32Array([0, technology_count, technology_count * 2]) if _foreign_target else PackedInt32Array([0, technology_count]),
		"technology_indices": technology_indices,
		"treasury_offsets": PackedInt32Array([0, 0, 0]) if _foreign_target else PackedInt32Array([0, 0]),
		"treasury_good_indices": PackedInt32Array(),
		"treasury_quantities": PackedInt64Array(),
	}, PackedByteArray([0, 0, 0]) if _foreign_target else PackedByteArray([0, 0])).get("ok", false))
	if not booted or _foreign_target:
		return booted
	var adjacent := PackedInt32Array([1,-1,-1,-1,-1,-1,-1,-1,-1,0,-1,-1])
	var empty := PackedByteArray([0, 0])
	return bool(ext.capture_country_district_topology(adjacent, PackedByteArray([4,4]), empty, empty, empty).get("ok", false))
