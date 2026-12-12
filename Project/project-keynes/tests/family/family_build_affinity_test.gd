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
	var samples := 1000 if OS.get_environment("PK_DRAFT_MATRIX") == "1" else 60
	var hits := [0, 0]
	var seen := {}
	var control := {}
	for i in samples:
		fixture_terrain = 29 if i % 3 == 0 else 0
		fixture_river = i % 3 == 1
		fixture_all_tech = i % 10 != 4
		var starter := i % 2 == 0
		for arm in 2:
			var ext := _boot(neutral if arm == 0 else catalog, "PLAYER", 20 if starter else 600, 270000 + i, starter)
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
	print("paired draft samples=", samples, " control=", hits[0], " guided=", hits[1], " distinct=", seen.size())
	if samples == 1000:
		_expect("higher geographical match rate", hits[1] > hits[0])
		_expect("non-agricultural options retained", seen.size() > 10)
