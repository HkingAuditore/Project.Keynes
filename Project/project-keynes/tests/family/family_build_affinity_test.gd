extends "res://tests/family/family_founding_offer_runtime_test.gd"
## Paired policy experiment. Same world and legal catalog for both draws;
## only the integer drafting modifiers are disabled in the control.
func _run() -> void:
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("compile", catalog.get("ok", false))
	if failures: return
	catalog.erase("ok")
	_prepare_catalog(catalog)
	var neutral := catalog.duplicate(true)
	for i in range(6, 10): neutral.family_build_policy[i] = 0
	# Change just the fixture sector, not jobs, yields, identity or eligibility.
	var workshop := catalog.duplicate(true)
	var workshop_control := neutral.duplicate(true)
	var group: int = catalog.building_type_ids.find("gathering_ground")
	for variant: Dictionary in [workshop, workshop_control]:
		variant.building_economic_sectors[group] = 2
	var industry_hits := [0, 0]
	var dual := [0, 0]
	var samples := 1000 if OS.get_environment("PK_DRAFT_MATRIX") == "1" else 60
	var hits := [0, 0]
	var seen := {}
	var control := {}
	for i in samples:
		fixture_terrain = 29 if i % 3 == 0 else 0
		fixture_river = i % 3 == 1
		fixture_all_tech = i % 10 != 4
		var starter := i % 2 == 0
		var factory := i % 4 < 2
		for arm in 2:
			var config: Dictionary = [workshop_control, workshop][arm] if factory else [neutral, catalog][arm]
			var identities := {}
			var ext := _boot(config, "PLAYER", 20 if starter else 600, 270000 + i, starter)
			if ext == null:
				_expect("boot %d" % i, false)
				return
			var report := {} if starter else _run_day(ext, 0)
			var offers: Array = ext.get_family_founding_offers(0, 1).get("offers", [])
			if offers.size() != 1 or offers[0].candidates.size() != 3:
				print("offer=", offers, " reason=", report.get("reason"), " done=", report.get("done"), " eligible=", ext.get_family_cell_snapshot(0,0,32))
				_expect("opening %d" % i, false)
				return
			for card: Dictionary in offers[0].candidates:
				var keys: PackedStringArray = card.effect_keys
				if keys.is_empty() or keys.size() > 2:
					_expect("effect count %d" % i, false)
					return
				if identities.has(card.stable_id) or (keys.size() == 2 and keys[0] == keys[1]):
					_expect("duplicate identity or ability %d" % i, false)
					return
				identities[card.stable_id] = true
				dual[arm] += int(keys.size() == 2)
				industry_hits[arm] += int(factory and "family.effect.trade_sparks_industry" in keys)
				if arm == 0: control[card.stable_id] = [keys.size(), card.trait_keys]
				elif control.get(card.stable_id) != [keys.size(), card.trait_keys]:
					_expect("policy perturbed identity, traits or count %d" % i, false)
					return
				var local := false
				for key in keys:
					var id: int = catalog.family_effect_keys.find(key)
					if id < 0 or not catalog.family_effect_random_pool_eligible[id] or (not fixture_all_tech and catalog.family_effect_prerequisite_offsets[id] != catalog.family_effect_prerequisite_offsets[id + 1]):
						_expect("ineligible %s seed %d" % [key, i], false)
						return
					for edge in range(catalog.family_effect_exclusion_offsets[id], catalog.family_effect_exclusion_offsets[id + 1]):
						if catalog.family_effect_keys[catalog.family_effect_exclusions[edge]] in keys:
							_expect("excluded pair %d" % i, false)
							return
					if arm: seen[key] = true
					local = local or (key == "family.effect.valley_farm" and fixture_terrain == 29) or (key == "family.effect.shared_water" and (fixture_terrain == 29 or fixture_river))
				hits[arm] += int(local)
	print("paired draft samples=", samples, " control=", hits[0], " guided=", hits[1], " distinct=", seen.size(), " manufacturing=", industry_hits, " dual=", dual)
	if samples == 1000:
		_expect("higher overall site match rate", hits[1] + industry_hits[1] > hits[0] + industry_hits[0])
		_expect("higher geographical match rate", hits[1] > hits[0])
		_expect("non-agricultural options retained", seen.size() > 10)
