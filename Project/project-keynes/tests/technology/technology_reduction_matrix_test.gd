extends "res://tests/economy/economy_rebalance_contract_test.gd"

# Each one-cell nation has collected every technology through a different era.
const KEYS := ["country.production.input_factor", "country.research.cost_factor", "country.construction.cost_factor", "country.construction.time_factor", "country.population.death_factor"]
const TARGETS := [
	[1, 1, 3, 2, 1],
	[2, 2, 6, 4, 3],
	[3, 3.5, 10.5, 6, 4.5],
	[4, 5, 15, 8, 6],
	[6, 8, 22, 12, 9],
	[8, 14, 28, 17, 14],
	[11, 18, 38, 28, 22],
	[15, 23, 45, 40, 36],
	[17, 27, 50, 49, 52],
	[18, 31, 54, 54, 60],
	[19, 33, 57, 57, 64],
]


func _init() -> void:
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	var eras: PackedStringArray = catalog.technology_era_ids_ordered
	var count := eras.size()
	_expect("all eras present", count == TARGETS.size())
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(count)
	var mods := ModifierFacadeScript.new()
	mods.configure(ext, count)
	var effects: Resource = EffectDomainCatalogScript.build()
	ext.configure_effects(effects.compile_native_catalog())
	var country := CountryFacadeScript.new()
	var cfg := country.configure(ext, count, 9401, load("res://data/country/default_country.tres"),
		catalog, null, mods.compiled_catalog())
	_expect("configure", cfg.get("ok", false))
	var ids := PackedStringArray()
	var offsets := PackedInt32Array([0])
	var indices := PackedInt32Array()
	var water := PackedByteArray()
	var cash := PackedInt64Array()
	for era in count:
		ids.append("country.curve_%d" % era)
		water.append(0)
		cash.append(100000000)
		for tech in catalog.technology_ids.size():
			var rank := eras.find(catalog.technology_era_ids[tech])
			if rank >= 0 and rank <= era:
				indices.append(tech)
		offsets.append(indices.size())
	var boot := country.bootstrap(water, {
		"country_ids": ids, "country_names": ids, "country_cash": cash,
		"territory_offsets": PackedInt32Array(range(count + 1)),
		"territory_cells": PackedInt32Array(range(count)),
		"technology_offsets": offsets, "technology_indices": indices,
	})
	_expect("bootstrap %s" % boot.get("reason", ""), boot.get("ok", false))
	if _failures:
		quit(1)
		return
	# This fixture queues 2964 modifiers. Check every settlement batch,
	# including the empty publication following the last partial batch.
	var total := 0
	var report: Dictionary = ext.run_country_slice({"day_index": 0})
	_expect("country day 0", report.get("done", false))
	var settled := false
	for step in range(4):
		var batch: Dictionary
		# One slice can evaluate a single candidate. Drain the actual work
		# queue before acknowledging a block of native transactions.
		for candidate in range(1024):
			batch = ext.run_effect_daily(0)
			if not batch.get("ok", false) or batch.get("done", false):
				break
		_expect("evaluation batch %d" % step, batch.get("ok", false))
		var sent: Dictionary = ext.dispatch_effect_native_modifier()
		var n := int(sent.get("submitted_transactions", -1))
		_expect("dispatch batch %d" % step, sent.get("ok", false) and n >= 0)
		ext.run_modifier_daily(0)
		var ack: Dictionary = ext.ack_effect_native_modifier()
		_expect("all transactions settled batch %d" % step, ack.get("ok", false)
			and ack.get("acknowledged") == n and ack.get("rejected") == 0 and ack.get("pending") == 0)
		total += n
		print("batch ",step," ",batch.get("reason", ""), " submitted=",n)
		if batch.get("done", false) and n == 0:
			settled = true
			break
	_expect("all technology transactions acknowledged", settled and total == 2964)
	for era in count:
		var handle := country.country_handle_for_cell(era)
		_expect("country handle", handle != 0)
		for j in KEYS.size():
			var factor := float(ext.evaluate_modifier_stat(1, handle, 0, KEYS[j], 1.0))
			var actual := 100.0 * (1.0 - factor)
			_expect("%s %s %.5f%%" % [eras[era], KEYS[j], actual],
				absf(actual - float(TARGETS[era][j])) <= 1.0)
	print("Reduction matrix checks=%d failures=%d" % [_checks, _failures])
	quit(int(_failures > 0))
