extends "res://tests/support/runtime_narrative_scenario.gd"

const Rebellion = preload("res://scripts/politics/stratum_rebellion_content.gd")
const Events = preload("res://scripts/data_core/gameplay_event_bus.gd")
const OLD_OWNER := 4294967296
var _seed_stage := 0
var _petition: Dictionary


# Seed only the initial organization through the public save boundary, before the
# worker starts. Economy produces the escalation facts and settles real choices.
class UnrestHost extends WorldRuntimeHost:
	var initial_stage := 0
	var rebel_cell := -1
	var initialized := false

	func _start_runtime_executor() -> void:
		# An empty claim reverts to neutral land on the following day. Use an
		# inhabited settlement and transfer it before the first economic review.
		rebel_cell = current_map().country_slot_arr.find(1)
		initialized = rebel_cell >= 0 and (initial_stage == 0 or _seed_row())
		super._start_runtime_executor()

	func _seed_row() -> bool:
		var economy = _generator.get_economy_facade()
		var ext: Object = economy.world_ext()
		var capital := initial_stage <= 2
		var cell := int(_generator.gameplay_start_report().cell) if capital else rebel_cell
		var profession: int = economy.profession_ids().find("forager")
		if profession < 0 or not ext.get_population_cell_snapshot(cell).profession_ids.has(profession):
			return false
		var chunks: Array[PackedByteArray] = []
		if not ext.begin_economy_save(1048576).get("ok", false):
			return false
		var seeded := false
		while true:
			var chunk: PackedByteArray = ext.read_economy_save_chunk(1048576)
			if chunk.is_empty():
				break
			if chunk.decode_u16(6) == 37 and chunk.size() == 16:
				chunk.resize(16 + 34)
				chunk.encode_u32(8, 1)
				chunk.encode_u32(12, 34)
				chunk.encode_s32(16, cell)
				chunk.encode_u16(20, profession)
				chunk.encode_u16(26, 65535)
				chunk.encode_u16(30, 60000)
				chunk[34] = initial_stage
				chunk[35] = 3 if capital else 1
				chunk.encode_s32(36, 2 if capital else 4)
				seeded = true
			chunks.append(chunk)
		if not ext.end_economy_save().ok or not seeded or not ext.begin_economy_restore().ok:
			return false
		for chunk in chunks:
			if not ext.feed_economy_restore_chunk(chunk).ok:
				return false
		return ext.end_economy_restore().ok


func _create_host() -> WorldRuntimeHost:
	var host := UnrestHost.new()
	host.initial_stage = _seed_stage
	return host


func _run() -> void:
	_expect("stage one can be ignored",
		Rebellion.actions_for_stage(1).has(Rebellion.ACTION_IGNORE))
	_expect("stage four offers abandonment",
		Rebellion.actions_for_stage(4).has(Rebellion.ACTION_ABANDON))
	if await _start_story({}):
		await _check_independence()
	await _close_story()
	_seed_stage = 1
	if await _start_story({"last_popup_day": 0, "stratum_unrest": {
			"last_soft_popup_day": 0, "needs_player_recovery": false}}):
		await _check_capital()
	await _close_story()
	if not _petition.is_empty():
		await _check_stale_choice()
	_seed_stage = 2
	if await _start_story({"last_popup_day": 0, "stratum_unrest": {"last_soft_popup_day": 0}}):
		await _check_recovered_petition()
	await _close_story()
	_seed_stage = 3
	for disable_pauses in [false, true]:
		if await _start_story({"stratum_unrest": {"needs_player_recovery": false},
				"scheduled_events": [{"due_day": 2, "event_id": "evt.ages.first_seed"}]}):
			await _check_stage4_mandatory_crisis(disable_pauses)
		await _close_story()
	print("stratum unrest executor: %d checks, %d failures" % [_checks, _failures])
	call_deferred("quit", 0 if _failures == 0 else 1)


func _check_independence() -> void:
	_expect("fixture owns the original country", story_player == OLD_OWNER)
	var rebel_cell := (story_host as UnrestHost).rebel_cell
	var country = story_host.get_generator().get_country_facade()
	var claim: Dictionary = country.transfer_territory(rebel_cell, story_player, 2, 994644, true)
	_expect("the future rebel cell is claimed on day 2",
		bool(claim.get("ok", false)) and int(claim.get("effective_day", -1)) == 2)
	if not await _advance_story(2):
		return
	var bus := story_host.get_generator().get_gameplay_event_bus()
	var fact: Dictionary = bus.publish_event(Events.EVENT_STRATUM_MOBILIZATION, rebel_cell, 4,
		0, Events.SOURCE_GDSCRIPT, 8, Events.PAYLOAD_STRATUM_MOBILIZATION_V1,
		4, 3, story_economy.profession_ids().find("unemployed"), 0)
	_expect("the independent-cell fact is admitted", int(fact.get("published", 0)) == 1)
	if not await _advance_story(5):
		return
	var state := story_ext.capture_gameplay_narrative()
	var pending: Array = state.get("stratum_unrest", {}).get("pending_independence", [])
	_expect("the executor sends the creation request exactly once",
		pending.size() == 1 and bool(pending[0].get("submitted", false)))
	_expect("the old owner still holds the cell before the request settles",
		int(country.cell_summary(rebel_cell).get("country_handle", 0)) == story_player)
	if not await _advance_story(6):
		return
	var rebel: Dictionary = country.cell_summary(rebel_cell)
	_expect("the territory changes on day 6 and has a stable rebel identity",
		int(rebel.get("country_handle", 0)) > story_player
		and country.snapshot(int(rebel.get("country_handle", 0))).get("country_id") == "rebel.%d.4" % rebel_cell)
	state = story_ext.capture_gameplay_narrative()
	_expect("the executor removes the settled independence request",
		state.get("stratum_unrest", {}).get("pending_independence", []).is_empty())
	if not await _advance_story(8):
		return
	var war: Dictionary = story_ext.poll_gameplay_events({"type": 40})
	var military = story_host.get_generator().get_military_facade()
	var report: Dictionary = military.country_snapshot(story_player)
	_expect("the old sovereign declares war and the facts carry day 7",
		war.get("tick") == PackedInt64Array([7])
		and int(report.get("wars_active", 0)) == 1)
	_expect("the independence notification does not stop by default",
		not story_service.has_active_offer())


func _check_capital() -> void:
	_expect("capital fixture restored", (story_host as UnrestHost).initialized)
	var decisions: Array = []
	story_service.choice_resolved.connect(func(record): decisions.append(record.offer_id))
	var bus := story_host.get_generator().get_gameplay_event_bus()
	var profession := story_economy.profession_ids().find("forager")
	var fact: Dictionary = bus.publish_event(Events.EVENT_STRATUM_MOBILIZATION, story_cell, 1,
		0, Events.SOURCE_GDSCRIPT, 3, Events.PAYLOAD_STRATUM_MOBILIZATION_V1, 1, 0, profession, 0)
	_expect("capital discontent fact admitted", fact.get("published") == 1)
	if not await _advance_story(1): return
	_expect("discontent is recorded even during cooldown without an offer",
		_story_records().size() == 1 and _story_records()[0].event_id == "unrest.stage.1"
		and not story_service.has_active_offer())
	if not await _advance_story(2): return
	var petition := story_service.active_offer()
	_petition = petition.duplicate(true)
	_expect("capital petition is actionable during cooldown", petition.get("event_id") == "evt.rebellion.stage_2"
		and petition.cell_idx == story_cell and petition.options.size() == 3
		and String(story_host.player_confirmation_view().get("reason", "")).is_empty())
	if not await _advance_story(14): return
	var strike := story_service.active_offer()
	_expect("strike replaces its unanswered petition and has no abandonment option",
		strike.get("event_id") == "evt.rebellion.stage_3" and strike.meta.actions == [0, 1, 2]
		and story_service.ready_queue().is_empty())
	# The display also includes unrelated population and technology notices.
	var records := story_service.chronicle_for_display(story_cell).filter(
		func(row): return String(row.event_id).begins_with("unrest.stage."))
	_expect("all three stages have a localized entry, once each", records.size() == 3
		and records[0].event_id == "unrest.stage.3" and records[1].event_id == "unrest.stage.2"
		and records[2].event_id == "unrest.stage.1" and String(records[0].title).contains("采猎渔民")
		and records[0].notice_only and records[0].record_id > records[1].record_id
		and records[0].day == 14 and records[1].day == 2 and records[2].day == 1)
	_expect("stage notices do not report a player choice", decisions.is_empty())
	# Subscribe the HUD to the published economy view at today's boundary.
	MobilizationCategoryModel.unrest_count(story_economy, story_player)
	if not petition.is_empty():
		var stale := story_controller.request_command(&"narrative.choose", {
			"offer_id": petition.offer_id, "offer_generation": petition.offer_generation, "option_index": 0})
		_expect("superseded petition is refused", not stale.get("ok", true))
	var illegal: Dictionary = bus.publish_event(Events.EVENT_STRATUM_MOBILIZATION, story_cell, 15,
		0, Events.SOURCE_GDSCRIPT, 9, Events.PAYLOAD_STRATUM_MOBILIZATION_V1, 4, 3, profession, 0)
	_expect("invalid capital independence reaches the ownership check", illegal.get("published") == 1)
	if not await _advance_story(15): return
	_expect("the capital appears in the published HUD warning",
		MobilizationCategoryModel.unrest_count(story_economy, story_player) == 1)
	var saved := story_ext.capture_gameplay_narrative()
	_expect("capital never enters the independence queue or a crisis", saved.stratum_unrest.pending_independence.is_empty()
		and saved.active_offer.get("event_id") == "evt.rebellion.stage_3" and saved.chronicle.size() == 3)
	_expect("important interventions preserve the ordinary event interval", saved.last_popup_day == 0)
	if strike.is_empty(): return
	await _choose_story(2)
	if not await _advance_story(16): return
	var answers := _story_records().filter(func(r): return r.get("offer_id") == strike.offer_id)
	_expect("strike can be resolved", answers.size() == 1 and answers[0].chosen_option_index == 2
		and not answers[0].has("effect_failures") and decisions == [strike.offer_id])


func _check_stale_choice() -> void:
	# Restore a sealed, paid reply to a petition that is no longer current.
	# The economy row in this world is at stage one, not stage two.
	var pending := {"offer_id": _petition.offer_id, "offer_generation": _petition.offer_generation,
		"option_index": 0, "effective_day": 1, "country": OLD_OWNER}
	if await _start_story({"active_offer": _petition, "pending_choice": pending,
			"next_offer_id": _petition.offer_id + 1, "next_offer_generation": _petition.offer_generation + 1,
			"scheduled_events": [{"due_day": 1, "event_id": "evt.ages.first_seed"}],
			"stratum_unrest": {"needs_player_recovery": false}}):
		if await _advance_story(1):
			var records := _story_records()
			_expect("stale sealed replies cannot pay for an obsolete intervention", records.size() == 1
				and records[0].get("effect_failures") == PackedStringArray(["mobilization_choice_stale"])
				and not records[0].has("pending_economy_effects"))
			var normal := story_service.active_offer()
			_expect("an ordinary marker is awaiting a response", normal.get("event_id") == "evt.ages.first_seed")
			if await _advance_story(2):
				var petition := story_service.active_offer()
				_expect("new petition takes priority without blocking the calendar",
					petition.get("event_id") == "evt.rebellion.stage_2" and petition.response_deadline_day == 62
					and story_service.ready_queue().size() == 1 and story_service.ready_queue()[0] == normal
					and String(story_host.player_confirmation_view().get("reason", "")).is_empty())
				if petition.get("event_id") == "evt.rebellion.stage_2":
					await _choose_story(2)
					if await _advance_story(3):
						_expect("the earlier marker returns with its original deadline", story_service.active_offer() == normal)
	await _close_story()


func _check_recovered_petition() -> void:
	if not await _advance_story(1): return
	var recovered := story_service.active_offer()
	_expect("recovery offers the capital petition without inventing a transition",
		recovered.get("event_id") == "evt.rebellion.stage_2" and recovered.cell_idx == story_cell
		and recovered.response_deadline_day == 61 and _story_records().is_empty())
	if recovered.is_empty(): return
	await _choose_story(0)
	if not await _advance_story(3): return
	var decisions := _story_records().filter(func(row): return row.get("offer_id") == recovered.offer_id)
	_expect("a paid concession remains actionable after recovery", decisions.size() == 1
		and decisions[0].resolved_day == 2 and decisions[0].chosen_option_index == 0
		and not decisions[0].has("effect_failures"))


func _check_stage4_mandatory_crisis(disable_pauses: bool) -> void:
	var host := story_host as UnrestHost
	_expect("inhabited crisis fixture restored", host.initialized)
	var country = story_host.get_generator().get_country_facade()
	var claim: Dictionary = country.transfer_territory(host.rebel_cell, story_player, 1, 994645, true)
	_expect("crisis cell is claimed before the first economic review",
		bool(claim.get("ok", false)) and int(claim.get("effective_day", -1)) == 1)
	if not await _advance_story(2):
		return
	_expect("normal event floats on the map without blocking",
		story_service.active_offer().get("event_id") == "evt.ages.first_seed"
		and String(story_host.player_confirmation_view().get("reason", "")).is_empty())
	# Even if the player turns off all pause categories, Stage 4 rebellion still blocks.
	if disable_pauses:
		var mask_res: Dictionary = story_service.update_event_pause_mask(0)
		_expect("pause mask update is admitted for day 3",
			bool(mask_res.get("ok", false)) and int(mask_res.get("effective_day", -1)) == 3)
	if not await _advance_story(4):
		return
	var crisis: Dictionary = story_service.active_offer()
	var facts := story_ext.poll_gameplay_events({"type": Events.EVENT_STRATUM_MOBILIZATION})
	_expect("economy emitted stage four on day four", facts.tick == PackedInt64Array([4])
		and facts.payload_i0 == PackedInt32Array([4]))
	_expect("stage 4 crisis preempts the unanswered normal offer immediately",
		crisis.get("event_id") == "evt.rebellion.crisis"
		and bool(crisis.get("rebellion_offer", false)))
	_expect("a single-city crisis names the settlement and profession",
		crisis.get("settlement_name", "多地") != "多地" and "采猎渔民" in String(crisis.get("body_text", "")))
	_expect("stage 4 crisis blocks the simulation executor",
		String(story_host.player_confirmation_view().get("reason", "")) == "narrative_choice_required")
	# Attempting to advance calendar while crisis is unanswered must not move the committed day.
	_expect("the player requested advancement through day ten", story_host._admit_runtime_calendar(11) == 10)
	for _i in range(12):
		story_host._process(0.0)
		await process_frame
	_expect("unanswered stage 4 crisis holds the committed day at 4",
		story_ext.runtime_committed_day() == 4
		and story_service.active_offer().get("event_id") == "evt.rebellion.crisis")
	# Return to single-day admission before answering so the worker cannot
	# consume the rest of the ten-day horizon before we inspect day five.
	story_clock.set_speed(1.0)
	story_host._sync_runtime_worker_clock()
	var choice: Dictionary = story_controller.request_command(&"narrative.choose", {
		"offer_id": int(crisis.get("offer_id", 0)),
		"offer_generation": int(crisis.get("offer_generation", 1)),
		"option_index": 0 if disable_pauses else 2,
	})
	_expect("player choice for stage 4 crisis is admitted for day 5",
		bool(choice.get("ok", false)) and int(choice.get("effective_day", -1)) == 5)
	if not await _advance_story(5):
		return
	_expect("choosing a crisis policy unblocks and advances to day 5",
		story_ext.runtime_committed_day() == 5
		and String(story_host.player_confirmation_view().get("reason", "")).is_empty())
	var records := _story_records()
	_expect("crisis resolution is recorded on day 5",
		not records.is_empty() and records[0].get("event_id") == "evt.rebellion.crisis"
		and int(records[0].get("resolved_day", -1)) == 5 and not records[0].has("effect_failures")
		and records[0].get("crisis_results", []).size() == 1)
	if not disable_pauses:
		_expect("the interrupted normal event retains its deadline", story_service.active_offer().get("event_id") == "evt.ages.first_seed"
			and story_service.active_offer().get("response_deadline_day") == 62)
		if not await _advance_story(8): return
		_expect("abandonment creates a new sovereign", country.cell_summary(host.rebel_cell).get("country_id")
			== "rebel.%d.5" % host.rebel_cell)
