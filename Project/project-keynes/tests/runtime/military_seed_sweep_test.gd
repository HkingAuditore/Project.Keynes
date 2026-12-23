extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

## One hands-off world. The player country gives no orders and nobody is
## granted money, land or troops; PK_SWEEP_TECHS may hand every country the
## same technologies so that later eras can be sampled without 100 years.
## A natural start puts countries out of reach of each other for years, so
## PK_SWEEP_BORDER=1 opens on the populated three-country border instead and
## leaves all three armies, the player's included, to the military AI.
## tools/ci/military_seed_sweep.py runs many seeds and reads the output lines.
const SNAPSHOT_EVERY := 30
const CampaignWorld := preload("res://tests/runtime/military_campaign_world.gd")
var _border := _setting("PK_SWEEP_BORDER", "") == "1"
var _seed := int(_setting("PK_SWEEP_SEED", "1"))
var _days := int(_setting("PK_SWEEP_DAYS", "1095"))
var _era := 0
var _gate_sequence := 990000
var _gates_answered := {}
var _dismissed_ideology := 0
var _eras := int(_setting("PK_SWEEP_ERA", "0"))
var _techs := _setting("PK_SWEEP_TECHS", "").split(",", false)


static func _setting(key: String, fallback: String) -> String:
	var value := OS.get_environment(key)
	return fallback if value.is_empty() else value


# Same conditions as golden_day_hash_test, but waiting on the clock: twelve
# worlds share the machine, and a fixed frame budget gave up while a day was
# still running. Load must change how long we wait, never what we record.
func _wait_golden_read_boundary(host: WorldRuntimeHost, economy, day: int) -> bool:
	var started := Time.get_ticks_msec()
	for _slice in range(200000):
		host._process(0.0)
		var runtime: Dictionary = host.get_generator().get_runtime_thread_report()
		var modifier: Dictionary = economy.world_ext().get_modifier_report()
		var at_read_boundary: bool = (not host._native_environment_active
			or host._native_daily_inline_active
			or runtime.get("simulation_host_state") == "PAUSED")
		if host._runtime_commit_day == day \
				and int(runtime.get("simulation_committed_day", -1)) == day \
				and int(runtime.get("worker_day_inflight", -1)) == 0 \
				and at_read_boundary \
				and int(host._modifier_worker_snapshot_generation) == int(runtime.get(
					"modifier_pod_snapshot_generation", -1)) \
				and int(modifier.get("current_day", -1)) == day:
			return true
		if Time.get_ticks_msec() - started > 120000:
			print("SWEEP_BOUNDARY_TIMEOUT day=", day, " host=", host._runtime_commit_day,
				" worker=", runtime.get("simulation_committed_day"), " state=", runtime.get("simulation_host_state"),
				" inflight=", runtime.get("worker_day_inflight"), " blocker=", runtime.get("simulation_worker_blocker"),
				" faults=", runtime.get("worker_fault_count"))
			return false
		await process_frame
	return false


func _run() -> void:
	var result := await _run_world(false, true)
	_expect("seed %d ran %d days" % [_seed, _days], result.get("day") == _days)
	_finish()


func _background_config() -> NewGameConfig:
	if _border:
		var border := CampaignWorld.campaign_config(super._background_config())
		border.base.initial_seed = _seed
		return border
	var config := NewGameConfig.create_default()
	config.country.name = "Sweep"
	config.country.foreign_count = int(_setting("PK_SWEEP_COUNTRIES", "8"))
	config.base.initial_seed = _seed
	return config


func _create_host() -> WorldRuntimeHost:
	if not _border: return super._create_host()
	var world := CampaignWorld.new()
	world.everyone_is_ai = true
	return world


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var generator := host.get_generator()
	var economy: EconomyFacade = generator.get_economy_facade()
	var country: CountryFacade = generator.get_country_facade()
	var military: MilitaryFacade = generator.get_military_facade()
	var map := host.current_map()
	var handles := {}
	for cell in map.cell_count():
		var slot := int(map.country_slot_arr[cell])
		if slot >= 0 and not handles.has(slot):
			handles[slot] = int(country.cell_summary(cell).country_handle)
	var cursor := 0
	var contacts := {}
	clock.set_speed(SPEED)
	for day in range(1, _days + 1):
		_dismiss_annual_reports(host, day)
		_clear_player_gates(host, day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, economy, day):
			print("SWEEP_STOPPED=", JSON.stringify(host.player_confirmation_view()))
			return {"day": day - 1}
		if day == 1:
			var sequence := 960000
			var techs := Array(_techs)
			var ids: PackedStringArray = country.native_catalog().technology_ids
			for milestone in CountryFacade.era_milestone_indices().slice(0, _eras + 1): techs.append(ids[milestone])
			for slot in handles:
				for tech in techs:
					sequence += 1
					var receipt := country.grant_technology(handles[slot], StringName(tech), 2, sequence, true)
					_expect("%s granted to %d: %s" % [tech, slot, receipt.get("code", "")], receipt.get("ok", false))
		for event in military.poll_events(cursor, 4096):
			cursor = maxi(cursor, int(event.id))
			if int(event.type) in [40, 41, 43, 44, 45]:
				print("SWEEP_EVENT=", JSON.stringify({"day": event.day, "type": event.type, "war": event.war_id,
					"cell": event.cell, "i": [event.i0, event.i1, event.i2, event.i3], "value": event.value}))
		var today := {}
		var frames := {}
		for slot in handles: frames[slot] = military.country_snapshot(handles[slot])
		for slot in handles:
			var frame: Dictionary = frames[slot]
			for row in frame.get("engagements", []):
				var key := "%d:%d:%d:%d" % [row.war_id, row.cell_a, row.cell_b, row.start_day]
				# Heads in reach on both sides when the fight began.
				var odds: Array = contacts[key].slice(5) if contacts.has(key) else \
					[_present(military, frames, handles, row, true), _present(military, frames, handles, row, false)]
				today[key] = [row.war_id, row.attacker_slot, row.defender_slot, row.start_day, row.progress_q16] + odds
			if str(day) in _setting("PK_SWEEP_DUMP", "").split(","):
				print("SWEEP_DUMP=", JSON.stringify({"day": day, "slot": slot, "fronts": frame.get("fronts", []),
					"corps": frame.get("corps", []), "armies": military.armies(handles[slot])}))
			if day == 1 or day % SNAPSHOT_EVERY == 0 or day == _days:
				_era = country.current_era_index(handles[slot])
				_print_country(day, slot, frame, country.snapshot(handles[slot]))
		for key in contacts:
			if not today.has(key):
				print("SWEEP_CONTACT=", JSON.stringify({"end": day, "key": key, "row": contacts[key]}))
		contacts = today
	for key in contacts:
		print("SWEEP_CONTACT=", JSON.stringify({"end": -1, "key": key, "row": contacts[key]}))
	return {"day": _days}


# Besides the annual report, the player country can be held at an ideology or
# family offer. A hands-off world lets the first candidate found its family and
# dismisses the ideology draw exactly as the panel's later button does.
func _clear_player_gates(host: WorldRuntimeHost, day: int) -> void:
	var view: Dictionary = host.player_confirmation_view()
	var generation := int(view.get("ideology_generation", 0))
	if generation > 0 and generation != _dismissed_ideology:
		if bool(host.submit_player_confirmation("dismiss_ideology", generation).get("ok", false)):
			_dismissed_ideology = generation
	var ext = host.get_generator().get_data_core_world_ext()
	if ext == null or not ext.has_method("get_family_founding_offers"):
		return
	var listing: Dictionary = ext.get_family_founding_offers(0, 16)
	if not bool(listing.get("ok", false)):
		return
	for row in listing.get("offers", []):
		var offer: Dictionary = row
		var offer_id := int(offer.get("offer_id", 0))
		if String(offer.get("status", "")) != "OPEN" or not bool(offer.get("player_choice", false)):
			continue
		if offer_id <= 0 or _gates_answered.has(offer_id) or offer.get("candidates", []).is_empty():
			continue
		_gate_sequence += 1
		var reply: Dictionary = ext.submit_family_founding_choice(
			offer_id, int(offer.get("generation", 0)), 0, day, _gate_sequence)
		if bool(reply.get("ok", false)):
			_gates_answered[offer_id] = true
			print("SWEEP_GATE=", JSON.stringify({"day": day, "family": offer_id}))


func _present(military: MilitaryFacade, frames: Dictionary, handles: Dictionary, row: Dictionary, attacker: bool) -> int:
	var slot: int = row.attacker_slot if attacker else row.defender_slot
	var heads := 0
	for army in military.armies(handles.get(slot, 0)):
		if int(army.cell) in [row.cell_a, row.cell_b]: heads += int(army.headcount)
	if attacker: return heads
	for cell in [row.cell_a, row.cell_b]:
		for lot in military.cell_snapshot(cell).get("garrison_lots", []):
			if int(lot.country_slot) == slot: heads += int(lot.count)
	return heads


func _print_country(day: int, slot: int, frame: Dictionary, state: Dictionary) -> void:
	var wars := []
	for war in frame.get("wars", []):
		wars.append([war.war_id, war.attacker_slot, war.defender_slot, war.start_day, war.score_q16,
			war.attacker_losses, war.defender_losses])
	var fronts := []
	for line in frame.get("fronts", []):
		if line.active: fronts.append([line.front_id, line.war_id, line.order])
	print("SWEEP_COUNTRY=", JSON.stringify({"day": day, "slot": slot, "land": state.get("territory_count", 0),
		"cash": state.get("cash", 0), "heads": frame.get("soldiers_total", 0), "field": frame.get("soldiers_in_armies", 0),
		"target": frame.get("effective_target", 0), "corps": frame.get("corps", []).size(),
		"barracks": frame.get("barracks", []).size(), "posts": frame.get("post_count", 0),
		"budget": frame.get("target_value", 0) if frame.get("target_mode", 0) == 1 else 0,
		"per_soldier": frame.get("per_soldier_cost", 0), "muster": frame.get("local_muster_limit", 0),
		"arrears": frame.get("budget_wage_arrears", 0) + frame.get("budget_upkeep_arrears", 0),
		"paid_30": frame.get("spend_payroll_30", 0) + frame.get("spend_procurement_30", 0) + frame.get("spend_upkeep_30", 0),
		"wars": wars, "fronts": fronts, "era": _era}))
