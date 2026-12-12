extends "res://tests/family/family_founding_offer_runtime_test.gd"

## Exercise the actual player offer rather than the automatic grant fallback.
func _run() -> void:
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("compile", bool(catalog.get("ok", false)))
	if failures: return
	catalog.erase("ok")
	_prepare_catalog(catalog)
	var empty := 0
	var dual := 0
	var samples := 1000 if OS.get_environment("PK_DRAFT_MATRIX") == "1" else 16
	for i in samples:
		var starter := i % 2 == 0
		var ext := _boot(catalog, "PLAYER", 20 if starter else 600, 270000 + i, starter)
		if ext == null:
			_expect("bootstrap %d" % i, false)
			return
		if not starter: _run_day(ext, 0)
		var offers: Array = ext.get_family_founding_offers(0, 1).get("offers", [])
		if offers.size() != 1 or offers[0].candidates.size() != 3:
			_expect("three candidates %d" % i, false)
			return
		var ids := {}
		for card: Dictionary in offers[0].candidates:
			ids[card.stable_id] = true
			var keys: PackedStringArray = card.effect_keys
			empty += int(keys.is_empty())
			dual += int(keys.size() == 2)
			if keys.size() > 2 or (keys.size() == 2 and keys[0] == keys[1]):
				_expect("invalid pair %s" % str(keys), false)
		if ids.size() != 3: _expect("duplicate identity", false)
	print("draft: samples=%d empty=%d dual=%d" % [samples, empty, dual])
	_expect("all player cards have a core effect", empty == 0)
	if samples == 1000:
		_expect("20% dual target with sampling margin", dual >= 510 and dual <= 690)
	_test_pool(catalog)

func _test_pool(catalog: Dictionary) -> void:
	for invalid in [PackedInt32Array([1]), PackedInt32Array([1,15,300,200,30,15,40,70,30,40,101])]:
		var broken := catalog.duplicate(true)
		broken.family_build_policy = invalid
		var probe := _new_ext(broken)
		_expect("policy fixture country", _configure_country(probe, broken, 42))
		var result: Dictionary = probe.configure_economy(broken, _profile("PLAYER"), 1, 42)
		_expect("reject invalid build policy", not result.get("ok", true) and result.get("reason") == "family_build_policy_invalid")
	for single in [false, true]:
		var pool := catalog.duplicate(true)
		for i in pool.family_effect_keys.size():
			if pool.family_effect_source_kinds[i] != 1: continue
			if single and pool.family_effect_keys[i] == "family.effect.birth_plenty": continue
			pool.family_effect_source_kinds[i] = 0
			pool.family_effect_random_pool_eligible[i] = 0
		var ext := _boot(pool, "PLAYER", 20, 55, true)
		if ext == null:
			_expect("limited catalog boots", false)
			return
		var offer: Dictionary = ext.get_family_founding_offers(0, 1).offers[0]
		if single:
			_expect("one legal effect retains all three choices", offer.candidates.size() == 3)
			for card in offer.candidates:
				_expect("no illegal pair or empty fallback", card.effect_keys == PackedStringArray(["family.effect.birth_plenty"]))
		else:
			_expect("empty pool waits without phantom cards", offer.status == "WAIT_POOL" and offer.candidates.is_empty() and offer.reason == "family_effect_pool_unavailable")
			var rejected: Dictionary = ext.submit_family_founding_choice(offer.offer_id, offer.generation, 0, 1, 1)
			_expect("waiting offer cannot be chosen", not rejected.get("ok", true))
