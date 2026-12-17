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
	var compiled := TechnologyCatalog.compile_native_catalog()
	var ok := bool(compiled.get("ok", false))
	var affected := 0
	for row in TechnologyCatalog.public_definitions(compiled):
		var condition: Dictionary = row.get("reveal_condition", {})
		if not str(condition).contains("development.national_output."):
			continue
		affected += 1
		var trade: Dictionary = condition
		if int(condition.get("operator", 0)) == 1:
			ok = ok and condition.children.size() == 2 and int(condition.children[0].kind) == 0
			trade = condition.children[1]
		ok = ok and int(trade.get("operator", 0)) == 2 and str(trade).contains("development.trade.")
		ok = ok and str(trade.get("children", [])).contains("development.national_output.")
	ok = ok and affected == 16
	print("national market technology: %d reveal alternatives, valid=%s" % [affected, ok])
	_expect("all sixteen reveal conditions keep their original path", ok)
