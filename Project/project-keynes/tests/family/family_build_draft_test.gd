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
