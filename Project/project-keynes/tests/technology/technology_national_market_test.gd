extends "res://tests/economy/economy_shared_market_test.gd"

const CountryTools = preload("res://tests/country/country_test_helper.gd")
const Achievements = preload("res://scripts/research/development_achievement_catalog.gd")
const TriggerRules = preload("res://scripts/trigger/trigger_catalog.gd")


func _run() -> void:
	_check_catalog()
	var compiled := EconomyCatalogScript.compile_native_catalog()
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var metrics := Achievements.compile_native_catalog(catalog.research_signal_ids)
	_sustain_output(compiled, catalog, metrics)
	var measured := _measure_output(compiled, catalog, metrics, WorldDifficulty.MarketScope.NATIONAL)
	var regional := _measure_output(compiled, catalog, metrics, WorldDifficulty.MarketScope.ADMIN_DISTRICT)
	_expect("both workshops produce the same goods", measured >= 10000 * Achievements.GOODS_SCALE and measured == regional)
	var ids: PackedStringArray = metrics.development_metric_ids
	var definitions := Achievements.definitions()
	for row in [[100, 180], [1000, 360], [10000, 720]]:
		var metric := ids.find("development.national_output.%d_%dd" % row)
		if metric < 0:
			_expect("missing output gate", false)
			continue
		var era := Achievements.ERA_IDS.find(definitions[metric].era_id)
		_check_duration(metric, era, row[0] * Achievements.GOODS_SCALE, row[1], measured)


# A stocked workshop produces a single good. The raw development events must
# match that output, even though no trade has occurred.
func _measure_output(compiled: Dictionary, catalog: Dictionary, metrics: Dictionary, scope: int) -> int:
	var ext := _new_ext(compiled, 2)
	var profile := _economy_profile(false)
	profile.market_scope = scope
	_expect("workshop country", CountryTools.configure_all_technologies(ext, catalog, 2, 4410))
	_expect("workshop economy", ext.configure_economy(catalog, profile, 2, 4410).get("ok", false))
	_expect("trade connections available", _capture_line_trade_topology(ext, 2))
	var artisan := (catalog.signature_keys as PackedStringArray).find("artisan|default")
	var merchant := (catalog.signature_keys as PackedStringArray).find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize(2 * catalog.good_ids.size())
	stock.fill(1000000000)
	var good := (catalog.good_ids as PackedStringArray).find("paper")
	stock[good] = 0
	stock[good + catalog.good_ids.size()] = 0
	var boot: Dictionary = ext.bootstrap_economy({"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([artisan, merchant]), "population": PackedInt64Array([400, 10]),
		"funds": PackedInt64Array([100000000000, 100000000000])}, {"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([catalog.building_type_ids.find("rag_paper_workshop")]),
		"building_owner_signature_ids": PackedInt32Array([artisan]), "building_counts": PackedInt64Array([200])})
	_expect("workshop bootstrap", boot.get("ok", false))
	if not boot.get("ok", false): return 0
	var report := _advance_day(ext, 0)
	_expect("conserved production without dispatch", report.done and not report.fatal and report.goods_error == 0
		and report.money_error == 0 and report.population_error == 0 and report.trade_orders_dispatched == 0)
	var facts: Dictionary = ext.poll_gameplay_events({"consumer_id": &"production_metric", "after_event_id": 0,
		"max_events": 512, "type": 17})
	var produced := int(ext.get_market_cell_snapshot(0).local_output[good])
	var found := {}
	var trades := 0
	for i in facts.payload_i0.size():
		var id := String(metrics.development_metric_ids[facts.payload_i0[i]])
		if id.begins_with("development.national_output."):
			found[id] = true
			_expect("scope %d %s" % [scope, id], facts.value_i64[i] == (produced if scope == 0 else 0)
				and facts.payload_i1[i] == 1)
		elif id.begins_with("development.trade."):
			trades += 1
			_expect("no invented trade for " + id, facts.value_i64[i] == 0)
	_expect("observed trade counters", trades > 0)
	_expect("all three production metrics observed", found.size() == 3)
	return produced


# Hold the observed rate constant in Trigger, alongside a below-threshold and
# an interrupted run. This isolates qualification from later production choices.
func _check_duration(metric: int, era: int, threshold: int, days: int, measured: int) -> void:
	var ext := DCWorldExt.new()
	var catalog := TriggerRules.new().compile_native_catalog()
	_expect("configured production trigger", ext.configure_triggers(catalog).get("ok", false))
	var countries := PackedInt64Array([4294967297, 4294967298, 4294967299])
	var zeros := PackedInt64Array([0, 0, 0])
	for day in days:
		var first := 3 * day + 1
		var submitted: Dictionary = ext.submit_trigger_events({
			"count": 3, "event_ids": PackedInt64Array([first, first + 1, first + 2]),
			"source_ids": PackedInt32Array([1, 1, 1]), "days": PackedInt64Array([day, day, day]),
			"event_types": PackedInt32Array([17, 17, 17]), "payload_schemas": PackedInt32Array([10, 10, 10]),
			"entity_handles": countries, "group_handles": PackedInt64Array([1, 2, 3]),
			"values": PackedInt64Array([threshold, threshold - 1, 0 if day == days / 2 else measured]),
			"payload_i0": PackedInt64Array([metric, metric, metric]), "payload_i1": PackedInt64Array([1, 1, 1]),
			"payload_i2": zeros, "payload_i3": zeros})
		if submitted.accepted != 3 or not ext.run_trigger_daily(day).get("ok", false):
			_expect("all daily samples accepted", false)
			return
		if day < days - 2: continue
		for country in countries:
			var result: Dictionary = ext.get_development_progress(country, era)
			var index := (result.metric_ids as PackedInt32Array).find(metric)
			var expected := int(day == days - 1 and country == countries[0])
			_expect("metric %d day %d country %d" % [metric, day + 1, country],
				index >= 0 and result.completed[index] == expected)


# Missing trade evidence must never be substituted for a hard technology prerequisite.
func _check_catalog() -> void:
	const ROUTE_ALTERNATIVES := {
		"tech.oasis_craft_guilds": "development.national_output.100_180d",
		"tech.caravan_water_rights": "development.national_output.100_180d",
		"tech.steppe_caravan_corridor": "development.national_output.100_180d",
		"tech.steppe_soil_lease": "development.national_output.100_180d",
		"tech.oasis_caravan_junction": "development.national_output.100_180d",
		"tech.entrepot_port": "development.national_output.100_180d",
		"tech.export_led_industry": "development.national_output.1000_360d",
		"tech.port_hinterland_grid": "development.national_output.1000_360d",
	}
	var compiled := TechnologyCatalog.compile_native_catalog()
	var ok := bool(compiled.get("ok", false))
	var affected := 0
	var routes_checked := 0
	for row in TechnologyCatalog.public_definitions(compiled):
		var condition: Dictionary = row.get("reveal_condition", {})
		if str(condition).contains("development.national_output."):
			affected += 1
			var trade: Dictionary = condition
			if int(condition.get("operator", 0)) == 1:
				ok = ok and condition.children.size() == 2 and int(condition.children[0].kind) == 0
				trade = condition.children[1]
			ok = ok and int(trade.get("operator", 0)) == 2 and str(trade).contains("development.trade.")
			ok = ok and str(trade.get("children", [])).contains("development.national_output.")
		if ROUTE_ALTERNATIVES.has(row.id):
			var routes: Array = row.get("research_routes", [])
			var route_text := str(routes)
			var expected_alt := String(ROUTE_ALTERNATIVES[row.id])
			var has_trade := route_text.contains("development.trade.") or route_text.contains("maritime_trade_share")
			var has_alt := route_text.contains(expected_alt)
			ok = ok and routes.size() == 1 and has_trade and has_alt
			routes_checked += 1
	ok = ok and affected == 21 and routes_checked == ROUTE_ALTERNATIVES.size()
	print("national market technology: %d reveal alternatives, %d route alternatives, valid=%s" % [
		affected, routes_checked, ok])
	_expect("all reveal and route alternatives keep their original trade path", ok)


# A large market consumes the prepared food. Forward the actual production
# events through Trigger and Effect, without injecting research evidence.
func _sustain_output(compiled: Dictionary, catalog: Dictionary, metrics: Dictionary) -> void:
	const NETWORK_DEPENDENTS := ["tech.platform_coordination", "tech.digital_marketplaces"]
	var locked := PackedStringArray()
	var reveal_days := {}
	var ids: PackedStringArray = metrics.development_metric_ids
	var deadlines := {}
	for row in [[100, 180], [1000, 360], [10000, 720]]:
		var key := "development.national_output.%d_%dd" % row
		deadlines[ids.find(key)] = row[1]
	for row in TechnologyCatalog.public_definitions(TechnologyCatalog.compile_native_catalog()):
		var condition := str(row.get("reveal_condition", {}))
		for metric in deadlines:
			if condition.contains(ids[metric]):
				locked.append(row.id)
				reveal_days[row.id] = deadlines[metric]
	_expect("each affected node has a production threshold", reveal_days.size() == 21)
	var ext := _new_ext(compiled, 2)
	var profile := _economy_profile(false)
	profile.market_scope = WorldDifficulty.MarketScope.NATIONAL
	_expect("kitchen country", CountryTools.configure_all_technologies(ext, catalog, 2, 4410, PackedByteArray(), locked))
	_expect("kitchen economy", ext.configure_economy(catalog, profile, 2, 4410).get("ok", false))
	_expect("trade connections available", _capture_line_trade_topology(ext, 2))
	var artisan := (catalog.signature_keys as PackedStringArray).find("artisan|default")
	var merchant := (catalog.signature_keys as PackedStringArray).find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize(2 * catalog.good_ids.size())
	stock.fill(1_000_000_000_000)
	var good := (catalog.good_ids as PackedStringArray).find("prepared_staples")
	stock[good] = 0
	stock[good + catalog.good_ids.size()] = 0
	var boot: Dictionary = ext.bootstrap_economy({"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([artisan, merchant]), "population": PackedInt64Array([16_000, 150_000]),
		"funds": PackedInt64Array([10_000_000_000_000, 10_000_000_000_000])}, {"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([catalog.building_type_ids.find("staple_kitchen")]),
		"building_owner_signature_ids": PackedInt32Array([artisan]), "building_counts": PackedInt64Array([1200])})
	_expect("kitchen bootstrap", boot.get("ok", false))
	if not boot.get("ok", false): return
	var mods: Dictionary = preload("res://scripts/modifier/modifier_catalog.gd").load_default().compile_native_catalog()
	_expect("modifier catalog", ext.configure_modifiers(mods, 4).ok)
	var effects := preload("res://scripts/effect/effect_domain_catalog.gd").build()
	_expect("effect catalog", ext.configure_effects(effects.compile_native_catalog()).ok)
	_expect("trigger catalog", ext.configure_triggers(TriggerRules.load_default().compile_native_catalog()).ok)
	var country := int(ext.get_country_cell_summary(0).country_handle)
	var latest := 0
	for day in 720:
		var rep := _advance_day(ext, day)
		if not rep.done or rep.fatal or rep.goods_error or rep.money_error \
				or rep.population_error or rep.trade_orders_dispatched:
			_expect("kitchen conserves all assets and has no trade on day %d" % day, false)
			return
		var facts: Dictionary = ext.poll_gameplay_events({"consumer_id": &"production_metric",
			"after_event_id": latest, "max_events": 512, "type": 17})
		latest = facts.last_event_id
		for i in facts.payload_i0.size():
			var metric := int(facts.payload_i0[i])
			if not deadlines.has(metric): continue
			if not _forward_production_sample(ext, facts, i, day):
				_expect("accept production day %d" % day, false)
				return
		if not ext.run_trigger_daily(day).ok:
			_expect("production trigger processes day %d" % day, false)
			return
		var fired: Dictionary = ext.handoff_trigger_effects(8)
		var due := int(day + 1 in [180, 360, 720])
		if not fired.ok or fired.handed_off != due:
			_expect("deliver each production signal once, on its due day %d" % (day + 1), false)
			return
		if fired.handed_off:
			_expect("dispatch production signal", ext.dispatch_effect_native_country().submitted_commands == 1)
			_expect("commit production signal", ext.run_country_slice({"day_index": day + 1}).ok)
			_expect("acknowledge production signal", ext.ack_effect_native_country().acknowledged == 1)
		if day + 1 in [179, 180, 359, 360, 719, 720]:
			var signals: PackedInt32Array = ext.get_country_research_signal_snapshot(country).signal_ids
			for metric in deadlines:
				_expect("day %d signal %s" % [day + 1, ids[metric]],
					signals.has(metrics.development_metric_signal_indices[metric]) == (day + 1 >= deadlines[metric]))
			var states: PackedInt32Array = ext.get_country_research_snapshot(country).technology_states
			for id in locked:
				var visible: bool = day + 1 >= reveal_days[id] and id not in NETWORK_DEPENDENTS
				_expect("day %d visibility %s" % [day + 1, id], (states[catalog.technology_ids.find(id)] != 0) == visible)
	_check_network_prerequisite(ext, country, catalog.technology_ids, NETWORK_DEPENDENTS)


func _check_network_prerequisite(ext: Object, country: int, ids: PackedStringArray, dependents: Array) -> void:
	# Only the missing hard prerequisite is granted. The production proof must persist.
	var networked := ids.find("tech.networked_computing")
	var grant := {"opcode": CountryFacadeScript.Opcode.GRANT_TECHNOLOGY, "handle": country,
		"day": 721, "sequence": 901, "aux": networked}
	_expect("grant networked computing", ext.submit_country_commands(_commands([grant])).ok)
	_expect("commit prerequisite", ext.run_country_slice({"day_index": 721}).ok)
	var pending: PackedInt32Array = ext.get_country_research_snapshot(country).technology_states
	_expect("networked computing pending before effect delivery", pending[networked] == 4)
	for id in dependents:
		_expect("pending prerequisite keeps hidden " + id, pending[ids.find(id)] == 0)
	_expect("register prerequisite effects", ext.run_effect_daily(721).ok)
	ext.dispatch_effect_native_modifier()
	ext.dispatch_effect_native_gameplay()
	_expect("apply modifiers", ext.run_modifier_daily(721).ok)
	ext.ack_effect_native_modifier()
	ext.run_gameplay_effects(721)
	ext.ack_effect_native_gameplay()
	_expect("activate prerequisite", ext.run_country_slice({"day_index": 722}).ok)
	var final_states: PackedInt32Array = ext.get_country_research_snapshot(country).technology_states
	_expect("networked computing is active", final_states[networked] == 5)
	for id in dependents:
		_expect("completed prerequisite reveals " + id, final_states[ids.find(id)] != 0)


func _forward_production_sample(ext: Object, facts: Dictionary, i: int, day: int) -> bool:
	var submitted: Dictionary = ext.submit_trigger_events({
		"event_ids": PackedInt64Array([facts.event_id[i]]), "source_ids": PackedInt32Array([facts.source[i]]),
		"days": PackedInt64Array([day]), "event_types": PackedInt32Array([facts.type[i]]),
		"payload_schemas": PackedInt32Array([facts.payload_schema[i]]), "entity_handles": PackedInt64Array([facts.entity_handle[i]]),
		"group_handles": PackedInt64Array([facts.cell_idx[i]]), "values": PackedInt64Array([facts.value_i64[i]]),
		"payload_i0": PackedInt64Array([facts.payload_i0[i]]), "payload_i1": PackedInt64Array([facts.payload_i1[i]]),
		"payload_i2": PackedInt64Array([facts.payload_i2[i]]), "payload_i3": PackedInt64Array([facts.payload_i3[i]])})
	return submitted.get("accepted", 0) == 1
