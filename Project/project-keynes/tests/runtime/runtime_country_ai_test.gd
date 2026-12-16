extends SceneTree

## Country AI contract test on the synchronous Country slice path:
## real technology catalog, three countries (slot 0 is the player), the
## default AI catalog. Covers player exclusion, determinism, PROBE inertness
## and a mid-run pkai save/restore that must match the uninterrupted run.

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryAiCatalogScript = preload("res://scripts/country/country_ai_catalog.gd")
const ModifierCatalogScript = preload("res://scripts/modifier/modifier_catalog.gd")
const EffectCatalogScript = preload("res://scripts/effect/effect_catalog.gd")
const CELLS := 9
const AI_SOURCE := 4
const QUOTE_CACHE_LIMIT := 4096
const DAYS := 60
const RESTORE_DAY := 25

var failures := 0
var checks := 0
var _catalog: Dictionary = {}
var _hunting := -1

func _init() -> void:
	_run()
	print("runtime country AI: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)

func _run() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		_fail("DCWorldExt unavailable")
		return
	OS.set_environment(CountryAiCatalogScript.MODE_ENV, "")
	OS.set_environment(CountryAiCatalogScript.DIFFICULTY_ENV, "")
	var self_test_ext := DCWorldExt.new()
	_expect("country AI native self-test", self_test_ext.has_method("runtime_country_ai_self_test")
		and bool(self_test_ext.runtime_country_ai_self_test()))
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	_catalog = compiled.duplicate(true)
	_catalog.erase("ok")
	for mask in [PackedByteArray([0, 1]), "invalid"]:
		var invalid_map: Dictionary = self_test_ext.configure_country(
			_catalog, {"country_water_mask": mask}, CELLS, 17)
		_expect("invalid country water mask rejected", not invalid_map.ok and
			invalid_map.reason in ["country_water_mask_invalid", "country_water_mask_size_mismatch"])
	_hunting = (compiled.technology_ids as PackedStringArray).find("tech.hunting")
	var ai_compiled: Dictionary = CountryAiCatalogScript.load_default().compile_native_catalog(4242)
	_expect("default AI catalog compiles", bool(ai_compiled.get("ok", false)))
	if not bool(ai_compiled.get("ok", false)):
		return
	var ai_catalog: Dictionary = ai_compiled.catalog

	var invalid := ai_catalog.duplicate(true)
	invalid.ai_policy = "HYBRID"
	invalid.ai_model = PackedByteArray([1, 2, 3])
	_expect("truncated classifier rejected", not bool(self_test_ext.configure_country_ai(invalid).get("ok", true)))
	invalid.ai_policy = "UNKNOWN"
	_expect("unknown policy rejected", not bool(self_test_ext.configure_country_ai(invalid).get("ok", true)))
	_check_guarded(ai_catalog)
	if OS.has_environment("PK_TEST_MODEL_DIR"):
		_check_model_restore(ai_catalog, OS.get_environment("PK_TEST_MODEL_DIR"))

	var unarmed := _world(ai_catalog, false)
	_run_days(unarmed.ext, 1, 10)
	var unarmed_report: Dictionary = unarmed.ext.get_country_ai_report()
	_expect("AI without player handles stays unarmed and silent",
		not bool(unarmed_report.get("armed", true))
		and int(unarmed_report.get("commands_emitted", -1)) == 0)

	_test_land_snapshot(ai_catalog)
	var a := _world(ai_catalog, true)
	var b := _world(ai_catalog, true)
	var blob := PackedByteArray()
	for day in range(1, DAYS + 1):
		_run_days(a.ext, day, day)
		_run_days(b.ext, day, day)
		if day == RESTORE_DAY:
			blob = a.ext.encode_country_ai_state()
	var report_a: Dictionary = a.ext.get_country_ai_report()
	var report_b: Dictionary = b.ext.get_country_ai_report()
	_expect("AI controls exactly the two foreign countries",
		int(report_a.get("controlled", 0)) == 2 and int(report_a.get("excluded", 0)) == 1)
	_expect("AI emitted commands and none were rejected",
		int(report_a.get("commands_emitted", 0)) > 0
		and int(report_a.get("commands_rejected", -1)) == 0)
	_expect("same seed yields identical AI state and command stream",
		int(report_a.state_hash) == int(report_b.state_hash)
		and int(report_a.command_hash) == int(report_b.command_hash))
	var scan_settings := ai_catalog.duplicate(true)
	scan_settings.ai_survey = true
	var scanned := _world(scan_settings, true)
	_run_days(scanned.ext, 1, DAYS)
	var scan_report: Dictionary = scanned.ext.get_country_ai_report()
	_expect("input survey preserves RULES memory, commands and continuation",
		scan_report.state_hash == report_a.state_hash and scan_report.command_hash == report_a.command_hash
		and scanned.ext.encode_country_ai_state() == a.ext.encode_country_ai_state())
	scan_settings.ai_branch_day = 22
	scan_settings.ai_branch_slot = 1
	scan_settings.ai_branch_action = 0
	var conflict: Dictionary = scanned.ext.configure_country_ai(scan_settings)
	_expect("input survey rejects interventions atomically", not conflict.ok
		and conflict.code == "ai_survey_conflict" and scanned.ext.encode_country_ai_state() == a.ext.encode_country_ai_state())
	var decisions: Array = a.ext.poll_country_ai_decisions(0, 4096).get("decisions", [])
	var player_touched := false
	var modules := {}
	for row in decisions:
		player_touched = player_touched or int(row.handle) == int(a.handles[0])
		modules[String(row.module)] = true
	_expect("player country never receives an AI decision", not player_touched)
	_expect("strategy, research and tax modules all ran",
		modules.has("strategy") and modules.has("research") and modules.has("tax"))
	var player_tax: Dictionary = a.ext.get_country_tax_policy_snapshot(int(a.handles[0]))
	var foreign_tax: Dictionary = a.ext.get_country_tax_policy_snapshot(int(a.handles[1]))
	_expect("player tax defaults untouched, foreign defaults set by personality",
		int((player_tax.default_rates as PackedInt32Array)[0]) == 0
		and int((foreign_tax.default_rates as PackedInt32Array)[0]) > 0)
	var player_research: Dictionary = a.ext.get_country_research_snapshot(int(a.handles[0]))
	var foreign_research: Dictionary = a.ext.get_country_research_snapshot(int(a.handles[1]))
	_expect("foreign research queue is planned, player queue is empty",
		_queued_count(foreign_research) > 0 and _queued_count(player_research) == 0)
	var snapshot: Dictionary = a.ext.get_country_ai_country_snapshot(int(a.handles[1]))
	_expect("per-country AI snapshot exposes personality and agenda",
		bool(snapshot.get("ok", false)) and not String(snapshot.get("personality", "")).is_empty()
		and not String(snapshot.get("agenda", "")).is_empty())
	var records: Array = a.ext.drain_country_ai_record_rows(4096).get("rows", [])
	_expect("country_ai_record rows are produced per think", records.size() > 0)

	# Save at RESTORE_DAY, reload into a world that reached the same Country
	# state, continue, and compare with the uninterrupted run.
	var c := _world(ai_catalog, true)
	_run_days(c.ext, 1, RESTORE_DAY)
	var reconfigured: Dictionary = c.ext.configure_country_ai(ai_catalog)
	c.ext.set_country_ai_topology(_line_neighbors(), PackedInt32Array())
	var restored: Dictionary = c.ext.restore_country_ai_state(blob)
	# committed_day is the last think day, so it may trail the save day.
	_expect("pkai restores into a reconfigured runtime",
		bool(reconfigured.get("ok", false)) and bool(restored.get("ok", false))
		and int(restored.get("committed_day", -1)) > RESTORE_DAY - 5
		and int(restored.get("committed_day", -1)) <= RESTORE_DAY)
	_run_days(c.ext, RESTORE_DAY + 1, DAYS)
	var report_c: Dictionary = c.ext.get_country_ai_report()
	_expect("save/load continuation matches the uninterrupted AI state",
		int(report_c.state_hash) == int(report_a.state_hash))
	_expect("save/load continuation matches Country research and tax outcomes",
		_queued_count(c.ext.get_country_research_snapshot(int(c.handles[2])))
			== _queued_count(a.ext.get_country_research_snapshot(int(a.handles[2])))
		and (c.ext.get_country_tax_policy_snapshot(int(c.handles[2])).default_rates as PackedInt32Array)
			== (a.ext.get_country_tax_policy_snapshot(int(a.handles[2])).default_rates as PackedInt32Array))
	var other_catalog := ai_catalog.duplicate(true)
	other_catalog["seed"] = 4243
	var mismatched := _world(other_catalog, false)
	var rejected: Dictionary = mismatched.ext.restore_country_ai_state(blob)
	_expect("pkai from another catalog is rejected", not bool(rejected.get("ok", true))
		and String(rejected.get("code", "")) == "catalog_hash_mismatch")

	var probe_catalog := ai_catalog.duplicate(true)
	probe_catalog["mode"] = "PROBE"
	var probe := _world(probe_catalog, true)
	_run_days(probe.ext, 1, 20)
	var probe_report: Dictionary = probe.ext.get_country_ai_report()
	var probe_tax: Dictionary = probe.ext.get_country_tax_policy_snapshot(int(probe.handles[1]))
	_expect("PROBE records decisions but changes no Country state",
		int(probe_report.get("countries_thought", 0)) > 0
		and int(probe_report.get("commands_emitted", -1)) == 0
		and int((probe_tax.default_rates as PackedInt32Array)[0]) == 0
		and _queued_count(probe.ext.get_country_research_snapshot(int(probe.handles[1]))) == 0)
	_run_ai_colonization_regression(false)
	_run_ai_colonization_regression(true)


func _run_ai_colonization_regression(overflow_cache: bool) -> void:
	var colonizer := CountryAiCatalogScript.load_default()
	colonizer.think_days = 1
	# Keep research procurement out of this two-day colonization fixture.
	colonizer.research_min_share_bp = 0
	colonizer.research_max_share_bp = 0
	colonizer.colonize_days = 1
	colonizer.colonize_min_reserve_days = 0
	colonizer.colonize_min_country_population = 1
	colonizer.colonize_min_population_per_cell = 0
	colonizer.colonize_essentials_floor = 0.0
	colonizer.colonize_hungry_share_max = 1.0
	var ai_compiled: Dictionary = colonizer.compile_native_catalog(73023)
	_expect("colonization AI catalog compiles", bool(ai_compiled.get("ok", false)))
	if not bool(ai_compiled.get("ok", false)):
		return
	var territory := PackedInt32Array([AI_SOURCE])
	if overflow_cache:
		# Give each additional cell a caravan quote. The first source, which
		# also has the only family, is emitted before the cache can roll over.
		territory.append_array(PackedInt32Array(range(AI_SOURCE + 1,
			AI_SOURCE + QUOTE_CACHE_LIMIT + 3)))
	var cell_count := territory[-1] + 2 if overflow_cache else CELLS
	var neighbors := _colonization_tree_neighbors(cell_count) if overflow_cache else _line_neighbors()
	var world := _world(ai_compiled.catalog, true, cell_count, territory)
	var ext: Object = world.ext
	var country_handle := int(world.handles[1])
	var map := MapData.new(cell_count, 1)
	for cell_index in range(cell_count):
		var cell := HexCell.new(cell_index, 0)
		cell.terrain = TerrainType.TERRAIN.PLAIN
		cell.base_terrain = cell.terrain
		cell.landform = LandformType.LF.PLAIN
		cell.base_landform = cell.landform
		map.set_cell(cell)
	map._build_indices()
	map._neighbor_indices = neighbors
	map.init_soa_from_bake()
	map.visible_arr.fill(1)
	map.explored_arr.fill(1)
	map.vision_revision = 2
	_expect("AI colonization map binds", bool(ext.bind_map_data(map)))
	var modifier_catalog: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	modifier_catalog.erase("ok")
	_expect("AI colonization modifier runtime configures",
		bool(ext.configure_modifiers(modifier_catalog, cell_count).get("ok", false)))
	var effect_catalog := EffectCatalogScript.new()
	_expect("AI colonization effect runtime configures",
		bool(ext.configure_effects(effect_catalog.compile_native_catalog()).get("ok", false)))
	var economy_catalog := _catalog.duplicate(true)
	var birth_rates: PackedInt64Array = economy_catalog.signature_birth_rate_q32
	birth_rates.fill(0)
	economy_catalog.signature_birth_rate_q32 = birth_rates
	var profile: Dictionary = load(
		"res://data/economy/default_economy.tres").to_native_profile()
	profile.family_runtime_mode = "ACTIVE"
	profile.family_founding_choice_mode = "AUTO"
	profile.family_min_founder_people = 20
	profile.starvation_death_rate_q32 = 0
	_expect("AI colonization economy configures", bool(ext.configure_economy(
		economy_catalog, profile, cell_count, 73023).get("ok", false)))
	var player_visible := PackedByteArray()
	if not overflow_cache:
		player_visible = _install_player_fog(ext, map.base_terrain_arr, neighbors)
		if player_visible.is_empty():
			return
	var signatures: PackedStringArray = economy_catalog.signature_keys
	var forager := signatures.find("forager|default")
	var merchant := signatures.find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize(cell_count * (economy_catalog.good_ids as PackedStringArray).size())
	stock.fill(1000000)
	var buildings := PackedInt64Array([1])
	var building_type := (economy_catalog.building_type_ids as PackedStringArray).find(
		"gathering_ground")
	var source_cells := PackedInt32Array([AI_SOURCE, AI_SOURCE])
	var source_signatures := PackedInt32Array([forager, merchant])
	var source_population := PackedInt64Array([500, 20])
	var source_funds := PackedInt64Array([1000000000, 1000000000])
	for i in range(1, territory.size()):
		source_cells.append(territory[i])
		source_signatures.append(merchant)
		source_population.append(100)
		source_funds.append(1000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": source_cells,
		"signature_ids": source_signatures,
		"population": source_population,
		"funds": source_funds,
		"forced_named_cells": PackedInt32Array([AI_SOURCE]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([AI_SOURCE]),
		"building_type_ids": PackedInt32Array([building_type]),
		"building_owner_signature_ids": PackedInt32Array([forager]),
		"building_counts": buildings,
		"founder_family_cells": PackedInt32Array([AI_SOURCE]),
		"founder_family_building_type_ids": PackedInt32Array([building_type]),
		"founder_family_owner_signature_ids": PackedInt32Array([forager]),
	})
	_expect("AI source family bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		print("AI colonization economy bootstrap=", boot)
		return
	var values := PackedInt32Array()
	values.resize(cell_count)
	values.fill(65536)
	ext.set_country_ai_topology(neighbors, values)
	var player_handles := PackedInt64Array([int(world.handles[0])])
	ext.set_country_ai_excluded_handles(player_handles)
	_expect("opening Country day commits", bool(ext.run_country_slice(
		{"day_index": 0, "tick_index": 0}).get("ok", false)))
	_expect("opening economy day publishes the colonization digest",
		_run_economy_day(ext, 0))
	var ai_day: Dictionary = ext.run_country_slice({"day_index": 1, "tick_index": 1})
	_expect("AI colonization decision commits and Country is ready for Economy",
		bool(ai_day.get("country_ai_committed", false)) and not ext.country_should_run(1))
	var decision_report: Dictionary = ext.get_country_ai_report()
	_expect("fixed seed produces an AI colonization intent",
		int(decision_report.get("colonization_intents", 0)) > 0)
	if overflow_cache:
		var quotes: Dictionary = ext.get_family_colonization_quotes(
			country_handle, AI_SOURCE - 1, 0, -1, 0, 8)
		_expect("one inquiry offers more candidates than the quote cache can hold (%s, %d)"
			% [quotes.get("code", "ok"), int(quotes.get("total", 0))],
			bool(quotes.get("ok", false)) and int(quotes.get("total", 0)) > QUOTE_CACHE_LIMIT)
	var economy_done := _run_economy_day(ext, 1)
	var expeditions: Dictionary = ext.get_family_expeditions(country_handle, 0, 64)
	var receipts: Dictionary = ext.get_family_colonization_receipts(
		country_handle, 0, 64)
	var receipt_rows: Array = receipts.get("receipts", [])
	var scenario := "quote cache overflow" if overflow_cache else "player fog"
	_expect("%s: effective day creates an AI expedition from the selected source (%s)"
		% [scenario, str(receipt_rows)], economy_done and int(expeditions.get("total", 0)) == 1
		and expeditions.source_cells[0] == AI_SOURCE)
	_expect("accepted AI command receipt names its owning country",
		int(receipts.get("count", 0)) > 0 and not receipt_rows.is_empty()
		and int(receipt_rows.back().get("settled_day", -1)) == 1
		and String(receipt_rows.back().get("code", "")) in ["STARTED", "PREPARING"])
	if overflow_cache:
		# ECP2 owns the procurement queue and its sequence. Restoring PKAI
		# must not enqueue a duplicate research policy into that checkpoint.
		var before: Dictionary = ext.capture_economy_ecp2(0)
		var saved: PackedByteArray = ext.encode_country_ai_state()
		_test_economy_archive(ext, saved)
		var restored: Dictionary = ext.restore_country_ai_state(saved)
		var after: Dictionary = ext.capture_economy_ecp2(0)
		_expect("PKAI restore leaves ECP2 procurement continuation untouched",
			before.ok and restored.ok and after.ok and before.bytes == after.bytes)
	if not overflow_cache and int(expeditions.get("total", 0)) == 1:
		_expect("the AI's destination is also outside player sight",
			player_visible[expeditions.target_cells[0]] == 0)


func _test_economy_archive(ext: Object, saved: PackedByteArray) -> void:
	# Walk PKAW 4, including variable-length pending expedition intents.
	var cursor := 12 + saved.decode_u32(8)
	var intents := saved.decode_u32(cursor)
	cursor += 4
	for i in intents:
		cursor += 44 + 4 * saved.decode_u32(cursor + 40)
	cursor += 4 + 16 * saved.decode_u32(cursor) + 8
	var first := cursor + 28 # presence, CAD3, revision, day, count
	_expect("PKAW 4 contains PKAI 7 and a committed CAD3 sample",
		saved.decode_u32(4) == 4 and saved.decode_u32(16) == 7
		and saved.decode_u32(cursor) == 1 and saved.decode_u32(cursor + 4) == 0x33444143
		and saved.decode_u32(first - 4) >= 2)
	if first + 282 > saved.size():
		_fail("missing economy rows")
		return
	# Corrupt one semantic field at a time, then repair the outer checksum.
	# Each row has 96 bytes of core fields followed by 45 market bytes.
	for field in ["version", "inner", "inner_v5", "missing", "presence", "order", "observed", "requested"]:
		var changed := saved.duplicate()
		match field:
			"version": changed.encode_u32(4, 3)
			"inner": changed.encode_u32(16, 6)
			"inner_v5": changed.encode_u32(16, 5)
			"missing": changed.resize(cursor + 8)
			"presence": changed.encode_u32(cursor, 0)
			"order": changed.encode_u64(first + 141, saved.decode_u64(first))
			"observed": changed[first + 96] = 2
			"requested": changed.encode_s64(first + 117, -1)
		var checksum := -3750763034362895579
		for i in changed.size() - 8:
			checksum = (checksum ^ changed[i]) * 1099511628211
		changed.encode_s64(changed.size() - 8, checksum)
		var expected := "pkai_wrapper_version_unsupported" if field == "version" else "pkai_digest_invalid"
		if field in ["inner", "inner_v5"]:
			expected = "pkai_version_unsupported"
		var rejected: Dictionary = ext.restore_country_ai_state(changed)
		_expect("reject invalid AI archive field atomically: " + field,
			not rejected.ok and rejected.code == expected and ext.encode_country_ai_state() == saved)


func _install_player_fog(ext: Object, terrain: PackedByteArray,
		neighbors: PackedInt32Array) -> PackedByteArray:
	var captured: Dictionary = ext.capture_runtime_inputs({"generation": 1, "day": 0,
		"terrain": terrain, "neighbor_indices": neighbors})
	# Attach the native host while keeping the test's synchronous day steps.
	ext.advance_runtime_pulse(0, 0.0, 1.0, 0)
	var height := PackedByteArray()
	height.resize(terrain.size())
	var block := height.duplicate()
	block.fill(255)
	var offsets := PackedInt32Array()
	offsets.resize(terrain.size() + 1)
	var seeded: Dictionary = ext.configure_vision_research({
		"cell_count": terrain.size(), "neighbor_indices": neighbors,
		"view_height": height, "view_block": block, "signal_offsets": offsets,
		"occupancy": offsets.slice(0, terrain.size()), "world_day": 0,
		"player_start_cell": 0, "fog_available": true, "fog_enabled": true,
	})
	var frame: Dictionary = ext.get_runtime_vision_frame(-1)
	var visible: PackedByteArray = frame.get("physical_visible", PackedByteArray())
	var hides_ai := bool(captured.get("ok", false)) and bool(seeded.get("ok", false)) \
		and bool(frame.get("fog_enabled", false)) and visible.size() == terrain.size() \
		and visible[0] == 1 and visible[AI_SOURCE] == 0
	_expect("native player fog hides the AI source", hides_ai)
	return visible if hides_ai else PackedByteArray()


func _colonization_tree_neighbors(cell_count: int) -> PackedInt32Array:
	# A shallow tree keeps more than 4096 sources reachable without long routes.
	var neighbors := PackedInt32Array()
	neighbors.resize(cell_count * 6)
	neighbors.fill(-1)
	neighbors[(AI_SOURCE - 1) * 6 + 2] = AI_SOURCE
	neighbors[AI_SOURCE * 6 + 5] = AI_SOURCE - 1
	for cell in range(AI_SOURCE + 1, cell_count - 1):
		var child := cell - AI_SOURCE - 1
		var parent := AI_SOURCE + (child >> 1)
		var direction := child % 2
		neighbors[parent * 6 + direction] = cell
		neighbors[cell * 6 + direction + 3] = parent
	return neighbors


func _run_economy_day(ext: Object, day: int) -> bool:
	var report: Dictionary = {}
	for tick in range(2048):
		report = ext.run_economy_slice({"day_index": day,
			"tick_index": day * 1000 + tick})
		if bool(report.get("fatal", false)):
			print("AI colonization economy day failed day=", day,
				" reason=", report.get("fatal_reason", ""))
			return false
		if bool(report.get("done", false)):
			return int(report.get("last_committed_day", -1)) == day
	print("AI colonization economy day did not finish day=", day)
	return false


func _check_guarded(catalog: Dictionary) -> void:
	var settings := catalog.duplicate(true)
	settings.ai_policy = "GUARDED"
	settings.ai_model = FileAccess.get_file_as_bytes(CountryAiFacade.GUARDED_MODEL)
	_expect("guarded Tiny asset pinned", FileAccess.get_sha256(CountryAiFacade.GUARDED_MODEL) == CountryAiFacade.GUARDED_SHA)
	var original := _world(settings, true)
	_run_days(original.ext, 1, 10)
	var blob: PackedByteArray = original.ext.encode_country_ai_state()
	var resumed := _world(settings, true)
	_run_days(resumed.ext, 1, 10)
	_expect("guarded matching restore", bool(resumed.ext.restore_country_ai_state(blob).ok))
	_run_days(original.ext, 11, 20)
	_run_days(resumed.ext, 11, 20)
	_expect("guarded continuation equality", original.ext.encode_country_ai_state() == resumed.ext.encode_country_ai_state())
	var other := _world(catalog, true)
	var before: PackedByteArray = other.ext.encode_country_ai_state()
	var rejected: Dictionary = other.ext.restore_country_ai_state(blob)
	_expect("guarded cannot resume as rules", not rejected.ok and rejected.code == "pkai_model_mismatch" and other.ext.encode_country_ai_state() == before)
	settings.ai_model[32] ^= 1
	_expect("guarded rejects corrupt weights atomically", not other.ext.configure_country_ai(settings).ok and other.ext.encode_country_ai_state() == before)


func _check_model_restore(catalog: Dictionary, directory: String) -> void:
	var settings := catalog.duplicate(true)
	settings.ai_policy = "HYBRID"
	settings.ai_model = FileAccess.get_file_as_bytes(directory.path_join("tiny.pkml"))
	var original := _world(settings, true)
	_run_days(original.ext, 1, 10)
	var blob: PackedByteArray = original.ext.encode_country_ai_state()
	for mode in ["SHADOW", "HYBRID"]:
		var scan_settings := settings.duplicate(true)
		scan_settings.ai_policy = mode
		scan_settings.ai_survey = true
		var conflict: Dictionary = original.ext.configure_country_ai(scan_settings)
		_expect("input survey rejects " + mode, not conflict.ok and conflict.code == "ai_survey_conflict"
			and original.ext.encode_country_ai_state() == blob)
	var resumed := _world(settings, true)
	_run_days(resumed.ext, 1, 10)
	_expect("matching model restores", bool(resumed.ext.restore_country_ai_state(blob).ok))
	_run_days(original.ext, 11, 20)
	_run_days(resumed.ext, 11, 20)
	_expect("model continuation byte equality", original.ext.encode_country_ai_state() == resumed.ext.encode_country_ai_state())
	for variant in ["RULES", "SHADOW", "HYBRID"]:
		settings.ai_policy = variant
		if variant == "HYBRID":
			settings.ai_model = FileAccess.get_file_as_bytes(directory.path_join("small.pkml"))
		var other := _world(settings, true)
		var before: PackedByteArray = other.ext.encode_country_ai_state()
		var rejected: Dictionary = other.ext.restore_country_ai_state(blob)
		_expect("mismatched model or mode rejected atomically: " + variant,
			not bool(rejected.ok) and rejected.code == "pkai_model_mismatch" and other.ext.encode_country_ai_state() == before)
	var corrupt := blob.duplicate()
	corrupt[corrupt.size() - 1] ^= 1
	_expect("trailing archive corruption rejected", not bool(resumed.ext.restore_country_ai_state(corrupt).ok))


func _test_land_snapshot(ai_catalog: Dictionary) -> void:
	var world := _world(ai_catalog, true)
	var ext = world.ext
	var values := PackedInt32Array()
	values.resize(CELLS)
	values.fill(53307)
	ext.set_country_ai_topology(_line_neighbors(), values)
	var original: PackedByteArray = ext.encode_country_ai_state()
	var original_hash: int = ext.get_country_ai_report().state_hash
	values[0] = 48040
	ext.set_country_ai_topology(_line_neighbors(), values)
	var before: PackedByteArray = ext.encode_country_ai_state()
	_expect("changed land suitability changes AI continuation and hash",
		before != original and ext.get_country_ai_report().state_hash != original_hash)
	var end := 12 + original.decode_u32(8)
	for index in [end - 12, end - 12 - 4 * CELLS]:
		var broken := original.duplicate()
		broken[index] ^= 1
		_expect("reject damaged land values or length before installation",
			not ext.restore_country_ai_state(broken).ok and ext.encode_country_ai_state() == before)
	_expect("restore original suitability instead of current climate estimates",
		ext.restore_country_ai_state(original).ok and ext.encode_country_ai_state() == original
		and ext.get_country_ai_report().state_hash == original_hash)


func _world(ai_catalog: Dictionary, arm: bool, cell_count: int = CELLS,
		foreign_territory: PackedInt32Array = PackedInt32Array([AI_SOURCE])) -> Dictionary:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(cell_count)
	var profile := {"country_runtime_mode": "ACTIVE",
		"starting_technology_ids": PackedStringArray(["tech.hunting"])}
	var configured: Dictionary = ext.configure_country(_catalog, profile, cell_count, 17)
	var country_starts := [0, AI_SOURCE, cell_count - 1]
	var territory_cells := PackedInt32Array([country_starts[0]])
	territory_cells.append_array(foreign_territory)
	territory_cells.append(country_starts[2])
	var packet := {
		"country_ids": PackedStringArray(["country.player", "country.foreign.001", "country.foreign.002"]),
		"country_names": PackedStringArray(["Player", "Foreign A", "Foreign B"]),
		"country_cash": PackedInt64Array([2500000000000, 2500000000000, 2500000000000]),
		"territory_offsets": PackedInt32Array([0, 1, territory_cells.size() - 1, territory_cells.size()]),
		"territory_cells": territory_cells,
		"technology_offsets": PackedInt32Array([0, 1, 2, 3]),
		"technology_indices": PackedInt32Array([_hunting, _hunting, _hunting]),
		"treasury_offsets": PackedInt32Array([0, 0, 0, 0]),
		"treasury_good_indices": PackedInt32Array(),
		"treasury_quantities": PackedInt64Array(),
	}
	# Discover the whole tree so availability is decided by prerequisites and
	# research conditions alone, like a mid-game country.
	var technology_count := (_catalog.technology_ids as PackedStringArray).size()
	var discovered := PackedInt32Array()
	var discovered_offsets := PackedInt32Array([0])
	for _country in range(3):
		for index in range(technology_count):
			discovered.append(index)
		discovered_offsets.append(discovered.size())
	packet["discovered_technology_offsets"] = discovered_offsets
	packet["discovered_technology_indices"] = discovered
	# Research conditions read observed signals; without any, nothing past the
	# starting technology is ever available and the AI has nothing to queue.
	var signal_count := (_catalog.get("research_signal_ids", PackedStringArray()) as PackedStringArray).size()
	var signal_offsets := PackedInt32Array([0])
	var signal_indices := PackedInt32Array()
	var signal_cells := PackedInt32Array()
	var signal_days := PackedInt64Array()
	for country_cell in country_starts:
		for signal_index in range(signal_count):
			signal_indices.append(signal_index)
			signal_cells.append(country_cell)
			signal_days.append(0)
		signal_offsets.append(signal_indices.size())
	packet["research_signal_offsets"] = signal_offsets
	packet["research_signal_indices"] = signal_indices
	packet["research_signal_cells"] = signal_cells
	packet["research_signal_days"] = signal_days
	var water := PackedByteArray()
	water.resize(cell_count)
	var bootstrapped: Dictionary = ext.bootstrap_country(packet, water)
	if not bool(configured.get("ok", false)) or not bool(bootstrapped.get("ok", false)):
		_fail("country world setup failed: %s %s" % [str(configured), str(bootstrapped)])
	var handles := PackedInt64Array()
	for cell in country_starts:
		handles.append(int(ext.get_country_cell_summary(cell).get("country_handle", 0)))
	var ai_configured: Dictionary = ext.configure_country_ai(ai_catalog)
	if not bool(ai_configured.get("ok", false)):
		_fail("AI configure failed: %s" % str(ai_configured))
	if cell_count == CELLS:
		ext.set_country_ai_topology(_line_neighbors(), PackedInt32Array())
	if arm:
		ext.set_country_ai_excluded_handles(PackedInt64Array([handles[0]]))
	return {"ext": ext, "handles": handles}


func _run_days(ext: Object, first: int, last: int) -> void:
	for day in range(first, last + 1):
		var result: Dictionary = ext.run_country_slice({"day_index": day, "tick_index": day})
		if not bool(result.get("ok", false)):
			_fail("country slice failed day=%d %s" % [day, str(result)])
			return


func _line_neighbors() -> PackedInt32Array:
	var out := PackedInt32Array()
	for cell in range(CELLS):
		out.append_array(PackedInt32Array([
			cell + 1 if cell + 1 < CELLS else -1, -1, -1,
			cell - 1 if cell > 0 else -1, -1, -1]))
	return out


func _queued_count(research: Dictionary) -> int:
	var count := 0
	for state in research.get("technology_states", PackedInt32Array()):
		if int(state) == 3:
			count += 1
	return count


func _expect(label: String, ok: bool) -> void:
	checks += 1
	if not ok:
		_fail(label)

func _fail(label: String) -> void:
	failures += 1
	push_error("[FAIL] " + label)
