extends SceneTree

## 实践驱动科技演化专项回归测试：
## 1. TriggerRuntime::CUMULATIVE_DURATION（累计实践天数：中断不清零、不达标不推进、非法聚合器拒绝）
## 2. NativeCountryRuntime 单项科技实践加速（practice_bonuses：无实践 1.0x、有实践 1.5x、上限 +60%、非法配置拒绝）

const TriggerCatalogScript = preload("res://scripts/trigger/trigger_catalog.gd")
const DevelopmentAchievementCatalogScript = preload(
	"res://scripts/research/development_achievement_catalog.gd")

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures.append(label)


func _batch(days: PackedInt64Array, countries: PackedInt64Array,
		values: PackedInt64Array, metric_index: int, id_base: int, coverage: int = 1) -> Dictionary:
	var count := countries.size()
	var ids := PackedInt64Array()
	var source_ids := PackedInt32Array()
	var types := PackedInt32Array()
	var schemas := PackedInt32Array()
	var groups := PackedInt64Array()
	var p0 := PackedInt64Array()
	var p1 := PackedInt64Array()
	var zeros := PackedInt64Array()
	for index in range(count):
		ids.append(id_base + index)
		source_ids.append(1)
		types.append(17)
		schemas.append(10)
		groups.append(index + 1)
		p0.append(metric_index)
		p1.append(coverage)
		zeros.append(0)
	return {"count": count, "event_ids": ids, "source_ids": source_ids,
		"days": days, "event_types": types, "payload_schemas": schemas,
		"entity_handles": countries, "group_handles": groups, "values": values,
		"payload_i0": p0, "payload_i1": p1, "payload_i2": zeros, "payload_i3": zeros}


func _completed_for(ext: Object, country: int, era_idx: int, metric_index: int) -> int:
	var raw: Dictionary = ext.get_development_progress(country, era_idx)
	var ids: PackedInt32Array = raw.get("metric_ids", PackedInt32Array())
	var cursor := ids.find(metric_index)
	if cursor < 0:
		return -1
	return int((raw.get("completed", PackedInt32Array()) as PackedInt32Array)[cursor])


func _test_cumulative_trigger() -> void:
	print("[1/2] TriggerRuntime CUMULATIVE_DURATION")
	var definitions: Array[Dictionary] = DevelopmentAchievementCatalogScript.definitions()
	var metric_index := -1
	var qualifier := -1
	for i in range(definitions.size()):
		if String(definitions[i].get("signal_id", "")) == "development.practice.agrarian_share_35_180d":
			metric_index = i
			qualifier = int(definitions[i].get("qualifier_threshold", -1))
			break
	_expect("agrarian_share_35_180d definition exists", metric_index >= 0 and qualifier > 0)

	var catalog: Resource = TriggerCatalogScript.load_default()
	var compiled: Dictionary = catalog.compile_native_catalog()
	_expect("trigger catalog compiles with CUMULATIVE_DURATION", bool(compiled.get("ok", false)))

	# Refusal check: invalid aggregator 99 must be rejected
	var bad_compiled := compiled.duplicate(true)
	var bad_aggs: PackedInt32Array = (bad_compiled["aggregators"] as PackedInt32Array).duplicate()
	bad_aggs[0] = 99
	bad_compiled["aggregators"] = bad_aggs
	var bad_ext := DCWorldExt.new()
	_expect("invalid aggregator 99 is refused", not bool(bad_ext.configure_triggers(bad_compiled).get("ok", false)))

	var ext := DCWorldExt.new()
	_expect("triggers configure cleanly", bool(ext.configure_triggers(compiled).get("ok", false)))

	# Country 101: 90 qualified days -> 30 unqualified days (winter dip) -> 90 qualified days => completes!
	# Country 102: 210 unqualified days => never completes!
	var next_id := 1
	for day in range(1, 211):
		var c1_val := qualifier if (day <= 90 or day > 120) else (qualifier - 100)
		var c2_val := qualifier - 100
		ext.submit_trigger_events(_batch(
			PackedInt64Array([day, day]),
			PackedInt64Array([101, 102]),
			PackedInt64Array([c1_val, c2_val]),
			metric_index, next_id, 1))
		next_id += 2
		ext.run_trigger_daily(day)
		if day == 120:
			_expect("country 101 not yet complete during winter dip (day 120)",
				_completed_for(ext, 101, 1, metric_index) == 0)

	_expect("country 101 completes at 180 cumulative days despite 30-day gap",
		_completed_for(ext, 101, 1, metric_index) == 1)
	_expect("country 102 below qualifier never completes",
		_completed_for(ext, 102, 1, metric_index) == 0)

	# Excess-scale acceleration on CUMULATIVE_DURATION:
	# - Country 103 at 2x qualifier completes 180d target in 90 days (not at day 89).
	# - Country 104 at 10x qualifier is capped at 4x -> completes 180d target in 45 days (not at day 44).
	for day in range(1, 91):
		ext.submit_trigger_events(_batch(
			PackedInt64Array([day, day]),
			PackedInt64Array([103, 104]),
			PackedInt64Array([qualifier * 2, qualifier * 10]),
			metric_index, next_id, 1))
		next_id += 2
		ext.run_trigger_daily(day)
		if day == 44:
			_expect("country 104 (10x, capped 4x) not complete at day 44",
				_completed_for(ext, 104, 1, metric_index) == 0)
		elif day == 45:
			_expect("country 104 (10x, capped 4x) completes at day 45",
				_completed_for(ext, 104, 1, metric_index) == 1)
		elif day == 89:
			_expect("country 103 (2x) not complete at day 89",
				_completed_for(ext, 103, 1, metric_index) == 0)
	_expect("country 103 (2x) completes at day 90",
		_completed_for(ext, 103, 1, metric_index) == 1)


func _minimal_country_catalog(bonus_offsets: PackedInt32Array,
		bonus_signals: PackedInt32Array, bonus_bp: PackedInt32Array) -> Dictionary:
	return {
		"good_ids": PackedStringArray(["technology_points"]),
		"profession_ids": PackedStringArray(["worker"]),
		"building_type_ids": PackedStringArray(["workshop"]),
		"technology_points_good_id": 0,
		"technology_catalog_identity_hash": 1001,
		"technology_content_binding_hash": 1002,
		"technology_trigger_definition_hash": 1003,
		"technology_ids": PackedStringArray(["tech.base", "tech.target"]),
		"technology_domain_indices": PackedInt32Array([0, 0]),
		"technology_costs": PackedInt64Array([1000, 10000]),
		"technology_prerequisite_offsets": PackedInt32Array([0, 0, 1]),
		"technology_prerequisites": PackedInt32Array([0]),
		"technology_milestone_offsets": PackedInt32Array([0, 0, 0]),
		"technology_milestone_candidates": PackedInt32Array(),
		"technology_milestone_required_counts": PackedInt32Array([0, 0]),
		"technology_entry_milestone_indices": PackedInt32Array([-1, -1]),
		"technology_era_milestone_indices": PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
		"technology_flags": PackedInt32Array([1, 0]),
		"technology_modifier_definition_keys": PackedStringArray(["", ""]),
		"research_signal_ids": PackedStringArray(["sig.practice_a", "sig.practice_b"]),
		"research_signal_requires_provenance": PackedByteArray([0, 0]),
		"technology_research_condition_offsets": PackedInt32Array([0, 0, 0]),
		"technology_research_condition_ops": PackedInt32Array(),
		"technology_research_condition_refs": PackedInt32Array(),
		"technology_research_condition_values": PackedInt64Array(),
		"technology_reveal_condition_offsets": PackedInt32Array([0, 0, 0]),
		"technology_reveal_condition_ops": PackedInt32Array(),
		"technology_reveal_condition_refs": PackedInt32Array(),
		"technology_reveal_condition_values": PackedInt64Array(),
		"technology_reveal_signal_offsets": PackedInt32Array([0, 0, 0]),
		"technology_reveal_signal_technologies": PackedInt32Array(),
		"technology_practice_bonus_offsets": bonus_offsets,
		"technology_practice_bonus_signal_indices": bonus_signals,
		"technology_practice_bonus_bp": bonus_bp,
		"political_regime_ids": PackedStringArray(["early_clan"]),
		"political_regime_capability_bits": PackedInt32Array([1]),
	}


func _test_country_practice_acceleration() -> void:
	print("[2/2] NativeCountryRuntime practice_bonuses")
	var profile: Resource = ResourceLoader.load("res://data/country/default_country.tres", "Resource")
	var native_profile: Dictionary = profile.to_native_profile()
	native_profile["starting_technology_ids"] = PackedStringArray(["tech.base"])

	# Refusal checks: invalid bp (0 or > 6000) and out-of-range signal index must be refused
	var bad_bp_ext := DCWorldExt.new()
	bad_bp_ext.create_entities(2)
	var bad_bp_res: Dictionary = bad_bp_ext.configure_country(
		_minimal_country_catalog(PackedInt32Array([0, 0, 1]), PackedInt32Array([0]), PackedInt32Array([0])),
		native_profile, 2, 11)
	_expect("practice bonus with bp=0 is refused", not bool(bad_bp_res.get("ok", false)))

	var bad_cap_ext := DCWorldExt.new()
	bad_cap_ext.create_entities(2)
	var bad_cap_res: Dictionary = bad_cap_ext.configure_country(
		_minimal_country_catalog(PackedInt32Array([0, 0, 1]), PackedInt32Array([0]), PackedInt32Array([7000])),
		native_profile, 2, 11)
	_expect("practice bonus with bp=7000 (>6000) is refused", not bool(bad_cap_res.get("ok", false)))

	var bad_sig_ext := DCWorldExt.new()
	bad_sig_ext.create_entities(2)
	var bad_sig_res: Dictionary = bad_sig_ext.configure_country(
		_minimal_country_catalog(PackedInt32Array([0, 0, 1]), PackedInt32Array([99]), PackedInt32Array([2500])),
		native_profile, 2, 11)
	_expect("practice bonus with unknown signal index is refused", not bool(bad_sig_res.get("ok", false)))

	# Positive check: tech.target gets +40% from sig.practice_a and +30% from sig.practice_b (capped at +60%)
	var ext := DCWorldExt.new()
	ext.create_entities(3)
	var cfg: Dictionary = ext.configure_country(
		_minimal_country_catalog(
			PackedInt32Array([0, 0, 2]),
			PackedInt32Array([0, 1]),
			PackedInt32Array([4000, 3000])),
		native_profile, 3, 17)
	if not bool(cfg.get("ok", false)):
		print("  cfg error: ", cfg)
	_expect("valid practice_bonuses catalog configures cleanly", bool(cfg.get("ok", false)))

	var boot: Dictionary = ext.bootstrap_country({
		"country_ids": PackedStringArray(["c.plain", "c.one_sig", "c.capped"]),
		"country_names": PackedStringArray(["无实践", "单实践", "上限实践"]),
		"country_cash": PackedInt64Array([0, 0, 0]),
		"territory_offsets": PackedInt32Array([0, 1, 2, 3]),
		"territory_cells": PackedInt32Array([0, 1, 2]),
		"treasury_offsets": PackedInt32Array([0, 1, 2, 3]),
		"treasury_good_indices": PackedInt32Array([0, 0, 0]),
		"treasury_quantities": PackedInt64Array([1000, 1000, 1000]),
	}, PackedByteArray([0, 0, 0]))
	_expect("bootstrap 3 countries", bool(boot.get("ok", false)))

	var h0 := int(ext.get_country_cell_summary(0).get("country_handle", 0))
	var h1 := int(ext.get_country_cell_summary(1).get("country_handle", 0))
	var h2 := int(ext.get_country_cell_summary(2).get("country_handle", 0))
	_expect("country handles valid", h0 > 0 and h1 > 0 and h2 > 0)

	# Day 1: discover practice signals (h1 gets sig 0 +40%, h2 gets sig 0+1 +60% cap) and reveal tech.target
	const CountryFacadeScript = preload("res://scripts/country/country_facade.gd")
	var day1_batch: Dictionary = preload("res://scripts/country/country_command_batch.gd").pack([
		{"opcode": CountryFacadeScript.Opcode.DISCOVER_COUNTRY_SIGNAL, "target_handle": h1, "effective_day": 1, "sequence": 1, "signal": 0, "cell": 1, "value": 4},
		{"opcode": CountryFacadeScript.Opcode.DISCOVER_COUNTRY_SIGNAL, "target_handle": h2, "effective_day": 1, "sequence": 2, "signal": 0, "cell": 2, "value": 4},
		{"opcode": CountryFacadeScript.Opcode.DISCOVER_COUNTRY_SIGNAL, "target_handle": h2, "effective_day": 1, "sequence": 3, "signal": 1, "cell": 2, "value": 4},
	], true, 1)
	ext.submit_country_commands(day1_batch)
	var run1: Dictionary = ext.run_country_slice({"day_index": 1})
	# Day 2: enqueue tech.target (idx 1) for all 3 countries and spend their 1000 treasury points
	var day2_batch: Dictionary = preload("res://scripts/country/country_command_batch.gd").pack([
		{"opcode": CountryFacadeScript.Opcode.ENQUEUE_RESEARCH, "target_handle": h0, "effective_day": 2, "sequence": 4, "technology": 1, "domain": 0, "position": 0},
		{"opcode": CountryFacadeScript.Opcode.ENQUEUE_RESEARCH, "target_handle": h1, "effective_day": 2, "sequence": 5, "technology": 1, "domain": 0, "position": 0},
		{"opcode": CountryFacadeScript.Opcode.ENQUEUE_RESEARCH, "target_handle": h2, "effective_day": 2, "sequence": 6, "technology": 1, "domain": 0, "position": 0},
	], true, 1)
	ext.submit_country_commands(day2_batch)
	var run_res: Dictionary = ext.run_country_slice({"day_index": 2})
	if not bool(run1.get("ok", false)) or not bool(run_res.get("ok", false)):
		print("  run1=", run1.get("fatal_reason"), " run2=", run_res.get("fatal_reason"))
	_expect("country research slice runs", bool(run_res.get("ok", false)))

	var p0: PackedInt64Array = ext.get_country_research_snapshot(h0).get("technology_progress", PackedInt64Array())
	var p1: PackedInt64Array = ext.get_country_research_snapshot(h1).get("technology_progress", PackedInt64Array())
	var p2: PackedInt64Array = ext.get_country_research_snapshot(h2).get("technology_progress", PackedInt64Array())
	var prog0 := int(p0[1]) if p0.size() > 1 else -1
	var prog1 := int(p1[1]) if p1.size() > 1 else -1
	var prog2 := int(p2[1]) if p2.size() > 1 else -1
	print("  progress: plain=%d one_sig(+40%%)=%d capped(+60%%)=%d" % [prog0, prog1, prog2])
	_expect("plain country advances by 1000 (1.0x)", prog0 == 1000)
	_expect("one-signal country advances by 1400 (1.4x)", prog1 == 1400)
	_expect("two-signal country caps at 1600 (1.6x, not 1.7x)", prog2 == 1600)


func _run() -> void:
	_test_cumulative_trigger()
	_test_country_practice_acceleration()
	print("technology_practice_acceleration_test: %s" % ("PASS" if _failures.is_empty() else "FAIL"))
	quit(0 if _failures.is_empty() else 1)
