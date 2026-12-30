extends "res://tests/economy/economy_stratum_save_restore_test.gd"

## Rebellion chain pacing. A failed action must not advance the stage: the
## simulation continues and the next event only opens when organization reaches
## the next gate (Victoria-style). Successful actions buy a cooldown, and only a
## final-stage failure loses the city immediately.
##
## The native row is seeded through the same public PKEC fixture the save test
## uses; nothing here reaches into runtime internals.

const CELL := 1
const FAILED_REVIEW_DAYS := 10
const STAGE_2_GATE_Q16 := 29491
const STAGE_3_GATE_Q16 := 40632
const STAGE_4_GATE_Q16 := 51118
const FULL_ORGANIZATION_Q16 := 65535
const Rebellion = preload("res://scripts/politics/stratum_rebellion_content.gd")


func _run() -> void:
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	if not _check("catalog compiles", bool(catalog.get("ok", false))):
		return
	var profile := _native_profile(false, 1)
	profile.market_cycle_days = 1
	var base := _configured(catalog, profile)
	if base == null:
		return
	var signature: int = (catalog.signature_keys as PackedStringArray).find("unemployed|default")
	var profession: int = (catalog.profession_ids as PackedStringArray).find("unemployed")
	if not _check("unemployed fixture ids exist", signature >= 0 and profession >= 0):
		return
	var boot: Dictionary = base.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 1]),
		"signature_ids": PackedInt32Array([signature, signature]),
		"population": PackedInt64Array([100, 100]),
		"funds": PackedInt64Array([10000000, 10000000])}, {})
	if not _check("base bootstraps", bool(boot.get("ok", false))):
		return
	_run_day(base, 0)
	var original := _capture(base, false)
	var country := _capture(base, true)
	if not _check("fixture captures", not original.is_empty() and not country.is_empty()):
		return
	var schema := original[0].decode_u16(4)

	_organization_builds_gradually(catalog, profile, country, original, schema, profession)
	_first_stage_for_every_profession(catalog, profile)
	_country_warning_counts_cells(catalog, profile, country, original, schema)
	_capital_protection(catalog, profile, country, original, schema, profession)
	_organization_gates_match_thresholds(catalog, profile, country, original, schema, profession)
	_restored_long_interval_returns_to_normal(catalog, profile, country, original, schema, profession)
	_failed_action_does_not_escalate(catalog, profile, country, original, schema, profession)
	_final_stage_failure_loses_the_city(catalog, profile, country, original, schema, profession)
	_final_stage_amnesty_failure_loses_the_city(catalog, profile, country, original, schema, profession)
	_success_starts_cooldown(catalog, profile, country, original, schema, profession)
	_last_city_clear_is_explicit(catalog, profile, country, original, schema, profession)
	_vanished_profession_row_is_pruned(catalog, profile, country, original, schema, profession)
	_natural_deescalation_and_trauma_decay(catalog, profile, country, original, schema, profession)
	_merchant_screenshot_scenario_deescalates_and_cleans_up(catalog, profile)
	_offer_tooltips_match_the_rules()
	_instances.clear()
	print("=== stratum chain pacing: %d checks, %d failures ===" % [_checks, _failures])


func _first_stage_for_every_profession(source: Dictionary, base_profile: Dictionary) -> void:
	# One real economic update per profession. For cell 1, the stage-zero draws
	# on these days are 2640..3276 / 65536, below the 5% cap at full grievance.
	# Keep residents in place, so no profession disappears before its draw.
	var catalog := source.duplicate(true)
	catalog.signature_birth_rate_q32.fill(0)
	catalog.signature_death_rate_q32.fill(0)
	var profile := base_profile.duplicate()
	profile.employment_mobility_daily_q16 = 0
	profile.carrying_k_habitat_ref = 100000
	profile.carrying_k_floor = 100000
	var days := {
		"agricultural_worker": 11, "apprentice": 37, "artisan": 30, "engineer": 80,
		"forager": 237, "industrial_worker": 22, "industrialist": 114, "landlord": 8,
		"manager": 205, "merchant": 273, "miner": 137, "researcher": 50, "scholar": 246,
		"serf": 104, "soldier": 37, "state_office": 25, "subsistence_farmer": 57,
		"tenant_farmer": 34, "unemployed": 171,
	}
	var ids: PackedStringArray = catalog.profession_ids
	for profession in ids.size():
		var key := ids[profession]
		var sig := (catalog.signature_keys as PackedStringArray).find(key + "|default")
		if not _check("first-stage vector exists for " + key, days.has(key) and sig >= 0):
			return
		var base := _configured(catalog, profile)
		if base == null:
			return
		# A 25% soldier share keeps a wrapped 0.30 weight below the cap too.
		var soldiers := key == "soldier"
		var other := (catalog.signature_keys as PackedStringArray).find("unemployed|default")
		var boot: Dictionary = base.bootstrap_economy({
			"cell_indices": PackedInt32Array([0, CELL, CELL] if soldiers else [0, CELL]),
			"signature_ids": PackedInt32Array([sig, sig, other] if soldiers else [sig, sig]),
			"population": PackedInt64Array([100, 25, 75] if soldiers else [100, 100]),
			"funds": PackedInt64Array([0, 0, 0] if soldiers else [0, 0])}, {})
		if not _check("bootstrap " + key, boot.get("ok", false) and _run_day(base, 0).get("done", false)):
			return
		var original := _capture(base, false)
		var ext := _seeded(catalog, profile, _capture(base, true), original,
			original[0].decode_u16(4), profession, 0, FULL_ORGANIZATION_Q16, 1, 0, 0)
		if ext == null:
			return
		var report := _run_day(ext, days[key])
		var matches: Array = ext.get_cell_mobilization_snapshot(CELL).rows.filter(
			func(row): return row.profession == profession)
		_check("natural stage 0 to 1 for " + key, report.get("done", false)
			and matches.size() == 1 and matches[0].stage == 1
			and matches[0].next_check_day == days[key] + 14)
		if key == "unemployed":
			_sustained_grievance(base, profession)
		_instances.erase(ext)
		_instances.erase(base)


func _sustained_grievance(base: Object, profession: int) -> void:
	# Continue the original zero-funds world, without installing any stage or
	# organization. Both cities have the same population and living conditions.
	var transitions: Array[int] = []
	var previous := 0
	for day in range(1, 280):
		if not _run_day(base, day).get("done", false):
			_check("sustained grievance commits day %d" % day, false)
			return
		for row in base.get_cell_mobilization_snapshot(CELL).rows:
			if row.profession == profession and row.stage != previous:
				transitions.append(row.stage)
				previous = row.stage
	_check("unassisted unrest reaches armed revolt in order", transitions == [1, 2, 3, 4])
	var capital: Array = base.get_cell_mobilization_snapshot(0).rows
	_check("the equally aggrieved capital reaches only stage three", capital.any(func(row):
		return row.profession == profession and row.stage == 3 and (row.flags & 10) == 2))


func _country_warning_counts_cells(catalog: Dictionary, profile: Dictionary,
		country: Array[PackedByteArray], original: Array[PackedByteArray], schema: int) -> void:
	var ext := _target(catalog, profile, country)
	var rows := _row(0, 0, 2, 33000, 3, 99)
	rows.append_array(_row(CELL, 0, 3, 50000, 1, 99))
	rows.append_array(_row(CELL, 1, 4, 60000, 1, 99))
	if ext == null or not _restore_pkec(ext, _replace_mobilization(original, rows, schema), "two strata in one city"):
		return
	var summary: Dictionary = ext.get_country_mobilization_summary(0)
	_check("stage counts retain separate professions", summary.get("stage_counts") == PackedInt32Array([0, 0, 1, 1, 1]))
	_check("only one territory is in danger", summary.get("unrest_cell_count", -1) == 1)
	_check("unknown country is refused", not ext.get_country_mobilization_summary(-1).get("ok", true))


func _capital_protection(catalog: Dictionary, profile: Dictionary,
		country: Array[PackedByteArray], original: Array[PackedByteArray],
		schema: int, profession: int) -> void:
	var ext := _target(catalog, profile, country)
	var row := _row(0, profession, 3, FULL_ORGANIZATION_Q16, 3, 1)
	row.encode_u16(12, 0)
	if ext == null or not _restore_pkec(ext, _replace_mobilization(original, row, schema), "capital at stage 3"):
		return
	_check("capital review commits", _run_day(ext, 1).get("done", false))
	var before: Dictionary = ext.get_cell_mobilization_snapshot(0).rows[0]
	_check("capital stays at protest even above both armed revolt gates",
		before.stage == 3 and before.mobilization_q16 >= STAGE_4_GATE_Q16
		and (before.flags & 10) == 2 and before.next_check_day == 11)
	_check("capital abandonment refused", not ext.apply_mobilization_result(0, profession, 5, true))
	_check("rejection leaves the capital unchanged", ext.get_cell_mobilization_snapshot(0).rows[0] == before)


func _organization_builds_gradually(catalog: Dictionary, profile: Dictionary,
		country: Array[PackedByteArray], original: Array[PackedByteArray],
		schema: int, profession: int) -> void:
	var ext := _seeded(catalog, profile, country, original, schema, profession, 0, 0)
	if ext == null:
		return
	var report := _run_day(ext, 1)
	_check("the first day of organization commits", bool(report.get("done", false)))
	var organization := int(_snapshot(ext).get("mobilization_q16", -1))
	# Even a fully aggrieved profession gains at most 65535 / 180 on day one.
	_check("natural organization rises at the 180-day rate", organization > 0 and organization <= 364)


func _organization_gates_match_thresholds(catalog: Dictionary, profile: Dictionary,
		country: Array[PackedByteArray], original: Array[PackedByteArray],
		schema: int, profession: int) -> void:
	# This city has enough mobilization power. Verify the lowered stage 2-4
	# gates (45% / 62% / 78%) and that nonzero satisfaction (15%) with zero
	# trauma can still cross the stage-4 gate, as well as the last fixed-point
	# step to full organization.
	var cases := [
		[1, 26214, 1, 0, FULL_ORGANIZATION_Q16],
		[1, STAGE_2_GATE_Q16, 2, 0, FULL_ORGANIZATION_Q16],
		[2, 36045, 2, 0, FULL_ORGANIZATION_Q16],
		[2, STAGE_3_GATE_Q16, 3, 0, FULL_ORGANIZATION_Q16],
		[3, 47186, 3, 0, FULL_ORGANIZATION_Q16],
		[3, STAGE_4_GATE_Q16, 4, 0, FULL_ORGANIZATION_Q16],
		[3, STAGE_4_GATE_Q16 - 10, 4, 9830, 0],
		[3, FULL_ORGANIZATION_Q16 - 1, 4, 0, FULL_ORGANIZATION_Q16],
	]
	for scenario in cases:
		var stage: int = scenario[0]
		var initial: int = scenario[1]
		var expected_stage: int = scenario[2]
		var initial_sat: int = scenario[3]
		var trauma: int = scenario[4]
		var ext := _seeded(catalog, profile, country, original, schema, profession,
			stage, initial, 1, 1, initial_sat, trauma)
		if ext == null:
			return
		var report := _run_day(ext, 1)
		_check("stage %d threshold review commits" % stage, bool(report.get("done", false)))
		var row := _snapshot(ext)
		_check("stage %d starting at %d Q16 (sat=%d, trauma=%d) reaches stage %d" % [
			stage, initial, initial_sat, trauma, expected_stage],
			int(row.get("stage", -1)) == expected_stage)
		if initial == FULL_ORGANIZATION_Q16 - 1:
			_check("natural accumulation can reach full organization",
				int(row.get("mobilization_q16", -1)) == FULL_ORGANIZATION_Q16)


func _restored_long_interval_returns_to_normal(catalog: Dictionary, profile: Dictionary,
		country: Array[PackedByteArray], original: Array[PackedByteArray],
		schema: int, profession: int) -> void:
	var ext := _seeded(catalog, profile, country, original, schema, profession, 1, 62000, 1, 240)
	if ext == null:
		return
	var report := _run_day(ext, 1)
	_check("the first day after restore commits", bool(report.get("done", false)))
	var row := _snapshot(ext)
	_check("the restored 240-day delay returns to the stage-one review date",
		int(row.get("stage", -1)) == 1 and int(row.get("next_check_day", -1)) == 14)

	report = _run_day(ext, 14)
	_check("the restored review day commits", bool(report.get("done", false)))
	row = _snapshot(ext)
	_check("both gates can still trigger natural escalation on the normal review day",
		int(row.get("stage", -1)) == 2 and int(row.get("next_check_day", -1)) == 26)


func _failed_action_does_not_escalate(catalog: Dictionary, profile: Dictionary,
		country: Array[PackedByteArray], original: Array[PackedByteArray],
		schema: int, profession: int) -> void:
	var initial_organization := [19661, STAGE_2_GATE_Q16, STAGE_3_GATE_Q16]
	var failed_action_increase := [1311, 1966, 2621]
	for index in initial_organization.size():
		var stage := index + 1
		var initial: int = initial_organization[index]
		var ext := _seeded(catalog, profile, country, original, schema, profession, stage, initial)
		if ext == null:
			return
		var applied: bool = ext.apply_mobilization_result(CELL, profession, 2, false)
		var row := _snapshot(ext)
		_check("stage %d failed crackdown applies" % stage, applied)
		_check("stage %d failure keeps the current stage and ownership" % stage,
			int(row.get("stage", -1)) == stage and int(row.get("flags", 0)) & 8 == 0)
		_check("stage %d failure adds the smaller organization increase" % stage,
			int(row.get("mobilization_q16", -1)) == initial + failed_action_increase[index])
		_check("stage %d failure schedules the next review ten days out" % stage,
			int(row.get("next_check_day", -1)) == FAILED_REVIEW_DAYS)

		if stage == 3:
			var report := _run_day(ext, FAILED_REVIEW_DAYS)
			_check("stage-three failure reaches its scheduled review", bool(report.get("done", false)))
			row = _snapshot(ext)
			_check("the failed crackdown cannot carry stage three through the next gate",
				int(row.get("stage", -1)) == 3 and int(row.get("mobilization_q16", -1)) < STAGE_4_GATE_Q16
				and int(row.get("next_check_day", -1)) == FAILED_REVIEW_DAYS * 2)


func _final_stage_failure_loses_the_city(catalog: Dictionary, profile: Dictionary,
		country: Array[PackedByteArray], original: Array[PackedByteArray],
		schema: int, profession: int) -> void:
	var ext := _seeded(catalog, profile, country, original, schema, profession, 4, 60000)
	if ext == null:
		return
	var applied: bool = ext.apply_mobilization_result(CELL, profession, 2, false)
	var row := _snapshot(ext)
	_check("final-stage crackdown failure applies", applied)
	_check("final-stage crackdown failure marks the cell for independence",
		int(row.get("stage", -1)) == 4 and (int(row.get("flags", 0)) & 8) != 0)


func _final_stage_amnesty_failure_loses_the_city(catalog: Dictionary, profile: Dictionary,
		country: Array[PackedByteArray], original: Array[PackedByteArray],
		schema: int, profession: int) -> void:
	var ext := _seeded(catalog, profile, country, original, schema, profession, 4, 60000)
	if ext == null:
		return
	var applied: bool = ext.apply_mobilization_result(CELL, profession, 4, false)
	var row := _snapshot(ext)
	_check("final-stage amnesty failure applies", applied)
	_check("final-stage amnesty failure uses the same independence rule",
		int(row.get("stage", -1)) == 4 and (int(row.get("flags", 0)) & 8) != 0)


func _success_starts_cooldown(catalog: Dictionary, profile: Dictionary,
		country: Array[PackedByteArray], original: Array[PackedByteArray],
		schema: int, profession: int) -> void:
	var ext := _seeded(catalog, profile, country, original, schema, profession, 2, 45000)
	if ext == null:
		return
	var applied: bool = ext.apply_mobilization_result(CELL, profession, 2, true)
	var row := _snapshot(ext)
	var cooldown := int(row.get("cooldown_until_day", -1))
	_check("successful crackdown applies", applied)
	_check("successful crackdown lowers the stage", int(row.get("stage", -1)) == 1)
	_check("successful crackdown opens a 180-day cooldown", cooldown == 180)
	_check("successful crackdown does not re-check before the cooldown ends",
		int(row.get("next_check_day", -1)) == cooldown)


func _last_city_clear_is_explicit(catalog: Dictionary, profile: Dictionary,
		country: Array[PackedByteArray], original: Array[PackedByteArray],
		schema: int, profession: int) -> void:
	var ext := _seeded(catalog, profile, country, original, schema, profession, 4, 60000, 9)
	if ext == null:
		return
	var before := _snapshot(ext)
	var cleared: int = ext.clear_cell_mobilization_independence(CELL)
	var after := _snapshot(ext)
	_check("last-city clear reports the cleared row", cleared == 1)
	_check("last-city clear removes the independence bit",
		(int(before.get("flags", 0)) & 8) != 0 and
		(int(after.get("flags", 0)) & 8) == 0)
	_check("last-city clear keeps the chain stage", int(after.get("stage", -1)) == 4)


func _vanished_profession_row_is_pruned(catalog: Dictionary, profile: Dictionary,
		country: Array[PackedByteArray], original: Array[PackedByteArray],
		schema: int, active_profession: int) -> void:
	var ids: PackedStringArray = catalog.profession_ids
	var vanished_profession := -1
	for idx in ids.size():
		if idx != active_profession:
			vanished_profession = idx
			break
	if not _check("alternate profession exists for orphan-row test", vanished_profession >= 0):
		return
	var ext := _seeded(catalog, profile, country, original, schema, vanished_profession, 1, 25000)
	if ext == null:
		return
	var before_sit: Dictionary = ext.get_cell_situation_snapshot(PackedInt32Array([CELL]))
	var before_stages: PackedInt32Array = before_sit.get("mobilization_stage", PackedInt32Array())
	_check("seeded vanished-profession row initially shows stage 1 on map situation",
		before_stages.size() == 1 and int(before_stages[0]) == 1)
	var report := _run_day(ext, 1)
	_check("orphan-row cleanup day commits", bool(report.get("done", false)))
	var after_rows: Array = ext.get_cell_mobilization_snapshot(CELL).get("rows", [])
	var vanished_remaining := false
	for raw in after_rows:
		if int((raw as Dictionary).get("profession", -1)) == vanished_profession:
			vanished_remaining = true
	_check("vanished profession mobilization row is erased on day commit", not vanished_remaining)
	var after_sit: Dictionary = ext.get_cell_situation_snapshot(PackedInt32Array([CELL]))
	var after_stages: PackedInt32Array = after_sit.get("mobilization_stage", PackedInt32Array())
	_check("map situation mobilization stage clears after orphan row is erased",
		after_stages.size() == 1 and int(after_stages[0]) == 0)

	# A row already marked pending independence (flags & 8) must stay until cleared.
	var pending_ext := _seeded(catalog, profile, country, original, schema,
		vanished_profession, 4, 60000, 9)
	if pending_ext == null:
		return
	var pending_report := _run_day(pending_ext, 1)
	_check("pending-independence preservation day commits", bool(pending_report.get("done", false)))
	var pending_rows: Array = pending_ext.get_cell_mobilization_snapshot(CELL).get("rows", [])
	var pending_found := false
	for raw in pending_rows:
		var row: Dictionary = raw
		if int(row.get("profession", -1)) == vanished_profession and (int(row.get("flags", 0)) & 8) != 0:
			pending_found = true
	_check("pending-independence row is not pruned before explicit clear", pending_found)


func _natural_deescalation_and_trauma_decay(catalog: Dictionary, profile: Dictionary,
		country: Array[PackedByteArray], original: Array[PackedByteArray],
		schema: int, profession: int) -> void:
	# 1. Stage 2 hysteresis: slightly below 45% (29491) but above 40% (26214) stays stage 2.
	var ext_hyst := _seeded(catalog, profile, country, original, schema, profession,
		2, 28500, 1, 999, 65535, 0)
	if ext_hyst == null:
		return
	var r_hyst := _run_day(ext_hyst, 10)
	_check("hysteresis day commits", bool(r_hyst.get("done", false)))
	var row_hyst := _snapshot(ext_hyst)
	_check("stage 2 within hysteresis band does not prematurely drop",
		int(row_hyst.get("stage", -1)) == 2)

	# 2. Stage 2 below 40% (26214) drops to stage 1 even while post-action cooldown is active,
	#    and keeps cooldown intact.
	var ext_cool := _target(catalog, profile, country)
	if ext_cool == null:
		return
	var cool_row := _row(CELL, profession, 2, 25000, 1, 180)
	cool_row.encode_u16(12, 65535)
	cool_row.encode_s32(24, 180) # cooldown_until_day
	cool_row.encode_s32(28, 0)   # last_event_day
	if not _restore_pkec(ext_cool, _replace_mobilization(original, cool_row, schema), "seed cooldown stage 2"):
		return
	_run_day(ext_cool, 1)
	_check("natural de-escalation waits for the 10-day spacing after last event",
		int(_snapshot(ext_cool).get("stage", -1)) == 2)
	_run_day(ext_cool, 10)
	var after_cool := _snapshot(ext_cool)
	_check("stage 2 below hysteresis gate steps down during cooldown and preserves cooldown",
		int(after_cool.get("stage", -1)) == 1 and int(after_cool.get("cooldown_until_day", -1)) == 180)

	# 3. Stage 1 must NOT de-escalate while satisfaction EMA is still below 50%.
	var ext_low_sat := _seeded(catalog, profile, country, original, schema, profession,
		1, 15000, 1, 999, 26214, 0)
	if ext_low_sat == null:
		return
	_run_day(ext_low_sat, 10)
	_check("stage 1 with low satisfaction stays aggrieved even at low organization",
		int(_snapshot(ext_low_sat).get("stage", -1)) == 1)

	# 4. Pending independence (flags & 8) blocks natural de-escalation.
	var ext_indep := _target(catalog, profile, country)
	if ext_indep == null:
		return
	var indep_row := _row(CELL, profession, 4, 10000, 9, 999)
	indep_row.encode_u16(12, 65535)
	indep_row.encode_s32(28, 0)
	if not _restore_pkec(ext_indep, _replace_mobilization(original, indep_row, schema), "seed pending independence"):
		return
	_run_day(ext_indep, 10)
	_check("pending independence locks stage 4 against natural de-escalation",
		int(_snapshot(ext_indep).get("stage", -1)) == 4 and (int(_snapshot(ext_indep).get("flags", 0)) & 8) != 0)

	# 5. Trauma decays deterministically and small values reach exact zero.
	var ext_trauma := _seeded(catalog, profile, country, original, schema, profession,
		0, 10000, 1, 0, 40000, 1000)
	if ext_trauma == null:
		return
	_run_day(ext_trauma, 1)
	var after_trauma := _snapshot(ext_trauma)
	_check("trauma decays over time",
		int(after_trauma.get("trauma_q16", -1)) > 0 and int(after_trauma.get("trauma_q16", 9999)) < 1000)
	var ext_tail := _seeded(catalog, profile, country, original, schema, profession,
		0, 10000, 1, 0, 40000, 1)
	if ext_tail == null:
		return
	_run_day(ext_tail, 1)
	var after_tail := _snapshot(ext_tail)
	_check("tiny trauma decays all the way to zero without rounding tail",
		after_tail.is_empty() or int(after_tail.get("trauma_q16", -1)) == 0)

	# 6. AI natural de-escalation must not trigger repression (no trauma/cooldown).
	var ext_ai := _target(catalog, profile, country)
	if ext_ai == null:
		return
	var ai_row := _row(CELL, profession, 2, 20000, 0, 999)
	ai_row.encode_u16(12, 65535)
	ai_row.encode_s32(28, 0)
	if not _restore_pkec(ext_ai, _replace_mobilization(original, ai_row, schema), "seed ai de-escalation"):
		return
	_run_day(ext_ai, 10)
	var after_ai := _snapshot(ext_ai)
	_check("AI natural de-escalation lowers stage without repression trauma or cooldown",
		int(after_ai.get("stage", -1)) == 1 and int(after_ai.get("trauma_q16", -1)) == 0
		and int(after_ai.get("cooldown_until_day", -1)) == 0)


func _merchant_screenshot_scenario_deescalates_and_cleans_up(
		catalog: Dictionary, base_profile: Dictionary) -> void:
	# Reproduces the player report: a merchant (peacetime floor = 12%) with high
	# satisfaction in a stocked market must drop from stage 1 to stage 0 once
	# organization falls below 25%, and its row must be cleaned up near its floor
	# instead of staying stuck at stage 1 forever.
	var merchant_sig: int = (catalog.signature_keys as PackedStringArray).find("merchant|default")
	var merchant_prof: int = (catalog.profession_ids as PackedStringArray).find("merchant")
	if not _check("merchant fixture ids exist", merchant_sig >= 0 and merchant_prof >= 0):
		return
	var profile := base_profile.duplicate(true)
	profile.market_cycle_days = 1
	profile.employment_mobility_daily_q16 = 0
	profile.carrying_k_habitat_ref = 100000
	profile.carrying_k_floor = 100000
	profile.carrying_surplus_elasticity_q16 = 0
	profile.carrying_sat_elasticity_q16 = 0
	var merchant_catalog := catalog.duplicate(true)
	var births: PackedInt64Array = merchant_catalog.signature_birth_rate_q32
	var deaths: PackedInt64Array = merchant_catalog.signature_death_rate_q32
	births.fill(0)
	deaths.fill(0)
	merchant_catalog.signature_birth_rate_q32 = births
	merchant_catalog.signature_death_rate_q32 = deaths
	var ext := _configured(merchant_catalog, profile)
	if ext == null:
		return
	var good_count: int = (merchant_catalog.good_ids as PackedStringArray).size()
	var stock := PackedInt64Array()
	stock.resize(CELLS * good_count)
	stock.fill(1000000000000)
	var base_prices: PackedInt32Array = merchant_catalog.good_default_price
	var prices := PackedInt32Array()
	prices.resize(CELLS * good_count)
	for cell in CELLS:
		for good in good_count:
			prices[cell * good_count + good] = base_prices[good]
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 1]),
		"signature_ids": PackedInt32Array([merchant_sig, merchant_sig]),
		"population": PackedInt64Array([100, 100]),
		"funds": PackedInt64Array([20000000000, 20000000000])},
		{"stock": stock, "price": prices})
	if not _check("stocked merchant fixture bootstraps", bool(boot.get("ok", false))):
		print("merchant boot=", boot)
		return
	_run_day(ext, 0)
	var original := _capture(ext, false)
	var country := _capture(ext, true)
	if not _check("merchant fixture captures", not original.is_empty() and not country.is_empty()):
		return
	var schema := original[0].decode_u16(4)
	var target := _target(merchant_catalog, profile, country)
	if target == null:
		return
	# Seed merchant stuck at stage 1, mob = 18000 (~27.5%), ema = 49807 (~76%).
	var stuck := _row(CELL, merchant_prof, 1, 18000, 1, 999)
	stuck.encode_u16(12, 49807)
	stuck.encode_s32(28, 0)
	if not _restore_pkec(target, _replace_mobilization(original, stuck, schema), "seed stuck merchant"):
		return
	for day in range(1, 20):
		_run_day(target, day)
	var mid_row := _snapshot(target)
	_check("satisfied merchant de-escalates from stage 1 to stage 0",
		mid_row.is_empty() or int(mid_row.get("stage", -1)) == 0)
	for day in range(20, 120):
		_run_day(target, day)
	var end_row := _snapshot(target)
	_check("satisfied merchant row is pruned once settled near its 12% floor",
		end_row.is_empty())


func _offer_tooltips_match_the_rules() -> void:
	var early := Rebellion.build(1, "匠户", "测试城", [2], {}, [0])
	var early_hint := String(early.options[0].tooltip_hint)
	_check("early crackdown tooltip does not promise immediate independence",
		early_hint.contains("组织度上涨") and not early_hint.contains("脱离"))
	var final_def := Rebellion.build(4, "匠户", "测试城", [2], {}, [0])
	_check("final crackdown tooltip warns about independence",
		String(final_def.options[0].tooltip_hint).contains("脱离"))
	var ignored := Rebellion.build(1, "匠户", "测试城", [3], {}, [0])
	_check("ignore tooltip no longer claims the stage advances",
		not String(ignored.options[0].tooltip_hint).contains("阶段"))


func _seeded(catalog: Dictionary, profile: Dictionary, country: Array[PackedByteArray],
		original: Array[PackedByteArray], schema: int, profession: int, stage: int,
		mob: int, flags: int = 1, next_check_day: int = 0,
		initial_satisfaction: int = -1, trauma: int = 0) -> Object:
	var ext := _target(catalog, profile, country)
	if ext == null:
		return null
	var row := _row(CELL, profession, stage, mob, flags, next_check_day)
	if initial_satisfaction >= 0:
		row.encode_u16(12, initial_satisfaction)
	row.encode_u16(32, trauma)
	if not _restore_pkec(ext, _replace_mobilization(original, row, schema), "seed stage %d" % stage):
		return null
	return ext


func _snapshot(ext: Object) -> Dictionary:
	var snap: Dictionary = ext.get_cell_mobilization_snapshot(CELL)
	var rows: Array = snap.get("rows", [])
	return rows[0] if not rows.is_empty() else {}


func _row(cell: int, profession: int, stage: int, mob: int, flags: int,
		next_check_day: int) -> PackedByteArray:
	var payload := PackedByteArray()
	payload.resize(ROW_BYTES)
	payload.encode_s32(0, cell)
	payload.encode_u16(4, profession)
	payload.encode_s32(6, 0)
	payload.encode_u16(10, mob)
	payload.encode_u16(12, mob)
	payload.encode_u16(14, 26214)
	payload.encode_u16(16, 30000)
	payload[18] = stage
	payload[19] = flags
	payload.encode_s32(20, next_check_day)
	payload.encode_s32(24, 0)
	payload.encode_s32(28, 0)
	payload.encode_u16(32, 0)
	return payload
