extends "res://tests/family/family_market_recovery_test.gd"
## Fixed player choices from the shipped catalogs. Only geography, resources,
## weather and market inputs are fixtures; never grant an ability or prestige.
var catalog: Dictionary
var effects: Dictionary
var mods: Dictionary
var profile: Dictionary

func _run_all() -> void:
	_compile_pool()
	if not _failures: _canals()
	if not _failures: _loom()
	if not _failures: _diaspora()
	print("family full pool: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))


func _pick(ext: Object, cell: int, index: int, key: String, day: int, order: int) -> void:
	for offer in ext.get_family_founding_offers(0, 16).offers:
		if offer.cell != cell: continue
		_expect("%s: three options, correct milestone" % key, offer.candidates.size() == 3
			and offer.starter == (day == 0) and (day == 0 or offer.milestone_population == 100))
		if _failures: return
		var keys: PackedStringArray = offer.candidates[index].effect_keys
		_expect("day %d cell %d option %d: %s" % [day, cell, index + 1, keys], "family.effect." + key in keys)
		if _failures: return
		var ack: Dictionary = ext.submit_family_founding_choice(offer.offer_id, offer.generation, index, day, order)
		_expect("%s accepted for day %d" % [key, day], ack.get("ok", false) and ack.effective_day == day)
		return
	_expect("missing offer: %s on day %d" % [key, day], false)


func _advance(ext: Object, day: int) -> bool:
	if _failures: return false
	var r := _step_day(ext, day)
	if not r.done or r.get("fatal", false) or r.population_error or r.money_error or r.goods_error:
		_expect("settlement and ledger conservation day %d" % day, false)
	return not _failures


func _canals() -> void:
	var ext := _boot_canals()
	_pick(ext, 0, 1, "shared_water", 0, 1)
	_pick(ext, 1, 1, "valley_farm", 0, 2)
	var rain: int = ext.register_component(&"cell_weather_precip", 0, 1, false)
	for day in 98:
		ext.write_f32_range(rain, 0, PackedFloat32Array([int(day == 96), 0]))
		if not _advance(ext, day): return
		if day < 95: continue
		var water := _house(ext, 0, "shared_water")
		var farm := _house(ext, 1, "valley_farm")
		if _failures: return
		var row := _rule(ext, farm, 1, "canals")
		if _failures: return
		_verify_assist(ext, 0, water, farm, "联渠共耕", day == 96)
		_expect("day %d: neighboring water %d bp" % [day, row.water_bp], water != farm and row.floodplain
			and row.water_bp == (300 if day == 96 else 0) and row.provider == (water if day == 96 else 0)
			and row.provider_cell == (0 if day == 96 else -1))


func _verify_assist(ext: Object, cell: int, source: int, target: int, combo: String, linked: bool) -> void:
	var country := int(ext.get_country_cell_summary(cell).country_handle)
	var page: Dictionary = ext.get_country_family_registry(country)
	var rows: Array = page.get("branches", []).duplicate(true)
	var found := false
	for branch: Dictionary in rows:
		branch.name = str(branch.family_handle)
		branch.city = str(branch.cell)
	preload("res://scripts/family/family_build_copy.gd").attach_assists(rows, page.day)
	for branch: Dictionary in rows:
		if branch.family_handle != source or branch.cell != cell: continue
		var matches := 0
		for aid: Dictionary in branch.build.get("assists", []):
			if aid.name == str(target) and aid.combo == combo: matches += 1
		found = matches == int(linked)
	_expect("%s day %d provider link %s" % [combo, page.day, linked], found)


func _house(ext: Object, cell: int, key: String) -> int:
	for h in ext.get_family_cell_snapshot(cell, 0, 16).family_handles:
		if "family.effect." + key in ext.get_family_branch_effects(h, cell).effect_definition_keys: return h
	_expect("missing active house: " + key, false)
	return 0


func _rule(ext: Object, house: int, cell: int, key: String) -> Dictionary:
	for row in ext.get_family_branch_effects(house, cell).build.rows:
		if row.rule_id == key and row.beneficiary == house and not row.projected: return row
	_expect("missing actual rule: " + key, false)
	return {}


func _loom() -> void:
	var ext := _boot_loom()
	_pick(ext, 1, 1, "crossroads_emporium", 0, 1)
	var arrivals := 0
	var boosted := 0
	for day in 190:
		if day == 2: _pick(ext, 1, 2, "trade_sparks_industry", 2, 2)
		if not _advance(ext, day): return
		if day < 3: continue
		var provider := _house(ext, 1, "crossroads_emporium")
		var house := _house(ext, 1, "trade_sparks_industry")
		if _failures: return
		var row := _rule(ext, house, 1, "loom")
		if _failures: return
		var events: Dictionary = ext.poll_gameplay_events({"consumer_id":&"pool", "after_event_id":0, "max_events":512, "type":7})
		var now := int(events.cell_idx.count(1))
		# The day-71 arrival settles before that day's promotion is published.
		# It must not receive retroactive credit from the new branch state.
		if day > 71: boosted += now - arrivals
		var linked := day >= 71
		if day in [70,71,189]: _verify_assist(ext, 1, provider, house, "商路织造", linked)
		var credit := now + boosted
		if house == provider or row.provider != (provider if linked else 0) or now < arrivals \
				or row.delta != (2 if linked else 1) or row.threshold != 15 or row.progress != credit % 15 \
				or row.stacks != floori(credit / 15.0):
			_expect("day %d: real shipment credit %d %s" % [day, now, row], false)
			return
		arrivals = now
		if day in [55, 71, 95, 183, 189]: print("day %d arrivals=%d boosted=%d " % [day, now, boosted], row)
		if day == 189:
			_expect("48 shipments, 29 boosted, five layers with shared expiry", now == 48 and boosted == 29
				and row.cap == 5 and row.stacks == 5 and row.progress == 2 and row.expiry_day == 273)


func _diaspora() -> void:
	var ext := _boot_diaspora()
	_pick(ext, 0, 1, "colonial_tribute", 0, 1)
	for day in 190:
		if day == 2: _pick(ext, 0, 2, "expansionism", 2, 2)
		if not _advance(ext, day): return
		if day != 103 and day != 189: continue
		var house := _house(ext, 0, "colonial_tribute")
		var peer := _house(ext, 0, "expansionism")
		if _failures: return
		var row := _rule(ext, house, 0, "diaspora")
		if _failures: return
		_verify_assist(ext, 0, peer, house, "同乡远拓", day == 189)
		_expect("day %d: %d days before dispatch" % [day, row.duration_days], house != peer and row.stacks == 0
			and row.provider == (peer if day == 189 else 0) and row.duration_days == (270 if day == 189 else 240))
		if day == 189 and not _failures: _claim(ext, house, peer)


func _claim(ext: Object, house: int, peer: int) -> void:
	var country := int(ext.get_country_cell_summary(0).country_handle)
	var quotes: Dictionary = ext.get_family_colonization_quotes(country, 2, house, 0, 0, 64)
	_expect("unowned territory quote", quotes.get("total") == 1 and quotes.kind == "colonize")
	if _failures: return
	var start: Dictionary = ext.start_family_colonization(country, house, 0, 2, 1, quotes.quote_tokens[0], 189, 3)
	_expect("one resident departs for day 193", start.get("ok", false) and start.arrival_day == 193)
	if _failures: return
	for day in range(190, start.arrival_day + 1):
		if not _advance(ext, day): return
		_claim_step(ext, day)
		var row := _rule(ext, house, 0, "diaspora")
		if _failures: return
		if day == start.arrival_day: print(day, " ", row)
		if day < start.arrival_day:
			_expect("no advance award", row.stacks == 0)
		else:
			_expect("claim awards one layer for 270 days", row.provider == peer and row.stacks == 1
				and row.expiry_day == day + 270 and ext.get_population_cell_snapshot(2).population == 1)
	if not _advance(ext, 194): return
	var settled := _rule(ext, house, 0, "diaspora")
	_expect("no repeat on the next committed day", not settled.is_empty() and settled.stacks == 1
		and settled.expiry_day == 463 and not ext.get_family_expeditions(country, 0, 64).expedition_handles.has(start.expedition_handle))


func _compile_pool() -> void:
	catalog = EconomyCatalogScript.compile_native_catalog()
	effects = EffectDomainCatalogScript.build().compile_native_catalog()
	mods = ModifierCatalogScript.load_default().compile_native_catalog()
	for data in [catalog, effects, mods]:
		_expect("official catalog compiled", data.get("ok", false))
		data.erase("ok")
	profile = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.family_founding_choice_mode = "PLAYER"


func _boot_canals() -> Object:
	var ext := _setup_world(catalog, effects, mods, 2, 61, "PLAYER", [0, 1], [0], 14, false,
		PackedStringArray(["tech.gathering"]), 29, profile)
	_bootstrap_multi_cell_founder(ext, catalog, 2, 0, "gathering_ground", "gathering_ground", 220, 220, 80, true)
	return ext


func _boot_loom() -> Object:
	var techs := PackedStringArray(["tech.early_trade", "tech.gathering", "tech.wild_flax_collection",
		"tech.fiber_twisting", "tech.stone_tools"])
	var ext := _setup_world(catalog, effects, mods, 3, 91, "PLAYER", [0, 1, 2], [1], 14, false, techs, 2, profile, 1)
	bootstrap_markets(ext, catalog, true, 2500, 300)
	return ext


func _boot_diaspora() -> Object:
	var ext := _setup_world(catalog, effects, mods, 3, 49, "PLAYER", [0], [0], 14, false,
		PackedStringArray(["tech.gathering"]), 2, profile, 2)
	var map: Object = _map_stubs.back()
	map.explored_arr = PackedByteArray([1, 1, 1])
	map.visible_arr = PackedByteArray([1, 1, 1])
	var owner := int(catalog.signature_keys.find("forager|default"))
	var merchant := int(catalog.signature_keys.find("merchant|default"))
	var camp := int(catalog.building_type_ids.find("gathering_ground"))
	var stock := PackedInt64Array()
	stock.resize(3 * catalog.good_ids.size())
	stock.fill(100000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices":PackedInt32Array([0, 0]), "signature_ids":PackedInt32Array([owner, merchant]),
		"population":PackedInt64Array([500, 100]), "funds":PackedInt64Array([1000000000000000, 1000000000000000]),
		"forced_named_cells":PackedInt32Array([0])}, {
		"stock":stock, "building_cells":PackedInt32Array([0]), "building_type_ids":PackedInt32Array([camp]),
		"building_owner_signature_ids":PackedInt32Array([owner]), "building_counts":PackedInt64Array([400]),
		"founder_family_cells":PackedInt32Array([0]), "founder_family_building_type_ids":PackedInt32Array([camp]),
		"founder_family_owner_signature_ids":PackedInt32Array([owner])})
	_expect("one origin and two open cells", boot.get("ok", false))
	return ext


func _claim_step(ext: Object, day: int) -> void:
	ext.dispatch_effect_native_economy()
	ext.dispatch_effect_native_country()
	ext.run_country_slice({"day_index":day})
	ext.ack_effect_native_country()
	ext.dispatch_effect_native_economy()
	ext.ack_effect_native_economy()
