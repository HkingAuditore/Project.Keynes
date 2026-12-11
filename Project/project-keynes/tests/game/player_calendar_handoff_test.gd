extends "res://tests/support/runtime_narrative_scenario.gd"

const COMMAND_ID := 550001


func _run() -> void:
	if await _start_story({"scheduled_events": [
		{"due_day": 2, "event_id": "evt.ages.first_seed", "chain_id": "first"},
		{"due_day": 2, "event_id": "evt.ages.first_grave", "chain_id": "second"},
	]}):
		await _check_handoff()
	await _close_story()
	print("player calendar handoff: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _check_handoff() -> void:
	var days: Array[int] = []
	var receipts: Array[int] = []
	story_host.simulation_day_records.connect(func(records: Array) -> void:
		for row: Dictionary in records:
			days.append(int(row.day))
			for receipt: Dictionary in row.receipts:
				if int(receipt.request_id) == COMMAND_ID:
					receipts.append(int(receipt.effective_day)))
	var admission: Dictionary = story_ext.submit_runtime_command({"request_id": COMMAND_ID,
		"producer_id": 2, "requested_day": 2, "domain": 1, "opcode": 1})
	_expect("a future command is admitted for day 2", admission.get("ok", false)
		and int(admission.get("effective_day", -1)) == 2)
	story_clock.set_speed(50.0)
	story_clock.pause(false)
	# The real bound calendar receives four additional days of elapsed time. An
	# unanswered offer no longer stops it, so every admitted day commits.
	var through := story_clock._runtime_calendar_through + 4
	story_clock._process(0.08)
	_expect("50x releases the elapsed days", through > 2
		and story_host._calendar_admitted_through == through)
	if not await _settled_at(through):
		return
	_expect("days and command receipt arrive once and in order",
		days.size() == through and receipts == [2])
	_expect("the pending offer publishes without stopping the calendar",
		story_service.active_offer().get("chain_id") == "first"
		and String(story_host.player_confirmation_view().get("reason", "")).is_empty()
		and not story_clock.paused)
	# The player answers later; the choice still lands on its own effective day.
	story_clock.pause(true)
	var halted := story_host._calendar_admitted_through
	story_clock._process(0.1)
	_expect("manual pause stops calendar admission", story_clock.paused
		and story_host._calendar_admitted_through == halted)
	if not await _answer_story("first", through + 1):
		return
	_expect("the next offer takes over once the first is settled",
		story_service.active_offer().get("chain_id") == "second")
	if not await _answer_story("second", through + 2):
		return
	_expect("both choices resolve on their own effective days",
		story_ext.runtime_committed_day() == through + 2)
	# The bound calendar only re-arms once the clock runs again, so read the
	# admitted day after the first 1x tick rather than while still paused.
	story_clock.set_speed(1.0)
	story_clock.pause(false)
	story_clock._process(0.5)
	# The first 1x tick only re-arms the bound calendar; the admitted day is
	# still cleared until a whole day of elapsed time has accumulated.
	var resumed := story_clock._runtime_calendar_through
	_expect("1x keeps fractional time until one full day",
		resumed > 0 and story_host._calendar_admitted_through == -1)
	story_clock._process(0.5)
	_expect("1x releases only the next day", story_host._calendar_admitted_through == resumed + 1)
	if await _settled_at(resumed + 1):
		_expect("the display calendar follows the complete last committed day",
			story_clock.day_index() == resumed + 2)
		_expect("resume preserves all daily records and the original one-time receipt",
			days.size() == resumed + 1 and receipts == [2])


func _settled_at(day: int) -> bool:
	var settled := await _wait_golden_read_boundary(story_host, story_economy, day)
	_expect("background and display both reach day %d" % day, settled)
	if settled:
		story_day = day
		story_service.consume_committed()
	return settled


func _answer_story(chain: String, day: int) -> bool:
	var offer := story_service.active_offer()
	var expected: bool = offer.get("chain_id") == chain
	_expect("the published offer is %s" % chain, expected)
	if not expected:
		return false
	var answer := _choose_story(0)
	if not answer.get("ok", false) or not await _settled_at(day):
		return false
	var chronicle := _story_records()
	_expect("the accepted %s choice takes effect on day %d" % [chain, day],
		not chronicle.is_empty() and chronicle[0].get("chain_id") == chain
		and int(chronicle[0].get("resolved_day", -1)) == day)
	return true
