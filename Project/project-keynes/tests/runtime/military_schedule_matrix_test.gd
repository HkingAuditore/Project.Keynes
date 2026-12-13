extends "res://tests/runtime/military_mobilization_replay_test.gd"

## Keep the command boundaries identical. Batch only the windows in which
## neither the player nor the fixture needs another decision.
const TopBar = preload("res://scripts/ui/components/player_top_bar.gd")
const LAST := 34
const BATCH_START := [14, 20, 24, 30]
var _mode := "normal"


func _run() -> void:
	OS.set_environment("PK_GOLDEN_DOMAINS", "1")
	var baseline := await _run_world(false, true)
	for mode in ["fast", "slow_display", "batch", "busy"]:
		_mode = mode
		var run := await _run_world(false, true)
		_expect("%s: identical admitted commands and dates" % mode, run.get("commands") == baseline.get("commands"))
		if run.get("days", []).size() != LAST or baseline.get("days", []).size() != LAST:
			_expect("%s: all daily records available" % mode, false)
			break
		for i in LAST:
			if run.days[i] != baseline.days[i]:
				print("SCHEDULE_DIFFERENCE ", mode, " D", i + 1, " expected=", baseline.days[i], " actual=", run.days[i])
				_expect("%s: daily hashes agree D%d" % [mode, i + 1], false)
				break
		for day in run.frames:
			_expect("%s: full military publication D%d" % [mode, day], baseline.frames.get(day) == run.frames[day])
	_finish()


static func _compete() -> void:
	# Finite, thread-local workload: no shared game data or engine singletons.
	var buffer := PackedByteArray()
	buffer.resize(256 * 1024)
	for i in 128:
		buffer[i] = i
		var hash_ctx := HashingContext.new()
		hash_ctx.start(HashingContext.HASH_SHA256)
		hash_ctx.update(buffer)
		hash_ctx.finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var scenario := Recovery.new(host, _expect, 0)
	if not await scenario.ready(MAX_SLICES_PER_DAY):
		return {}
	clock.set_speed(1.0 if _mode == "normal" else TopBar.SPEED_PRESETS.max())
	var days := []
	var frames := {}
	var day := 1
	while day <= LAST:
		scenario.issue_for_day(day)
		var through := day + 2 if _mode == "batch" and day in BATCH_START else day
		var tasks := []
		if _mode == "busy":
			for i in 2:
				tasks.append(WorkerThreadPool.add_task(_compete))
		if through != day:
			var hold := _run_hold(host, through)
			_expect("batch reached D%d without a display frame" % through, hold.at_limit and hold.worker_healthy
				and hold.process_frames == 0 and hold.committed_during_hold == 3 and hold.display_after == day - 1)
		else:
			_publish_day(host, clock, day)
			if _mode == "slow_display":
				OS.delay_msec(100)
		var settled := await _wait_golden_read_boundary(host, scenario.economy, through)
		for task in tasks:
			WorkerThreadPool.wait_for_task_completion(task)
		_expect("%s settles D%d" % [_mode, through], settled)
		if not settled:
			break
		var batch: Array = host._runtime_last_commit.get("days", [])
		_expect("%s retains all commits through D%d" % [_mode, through], batch.size() == through - day + 1)
		for record in batch:
			var golden: Dictionary = record.get("golden", {})
			_expect("complete hash D%d" % record.day, record.day == days.size() + 1 and record.business_hash != 0
				and golden.get("ready", false) and golden.get("day") == record.day)
			_expect("military archive and event progress D%d" % record.day,
				record.get("military_archive_hash", 0) != 0 and record.get("military_state_hash", 0) != 0
				and record.has_all(["military_event_cursor", "military_event_tick", "military_events_forwarded"]))
			days.append([record.day, record.business_hash, golden, record.get("military_archive_hash"),
				record.get("military_state_hash"), record.get("military_event_cursor"),
				record.get("military_event_tick"), record.get("military_events_forwarded")])
		await scenario.collect_day(through, MAX_SLICES_PER_DAY)
		var archive := scenario.ext.encode_military_state()
		_expect("nonempty published PKMI D%d" % through, not archive.is_empty())
		frames[through] = [archive, scenario.ext.capture_military_event_progress(),
			scenario._military.country_snapshot(scenario._player).get("war_summaries", [])]
		day = through + 1
	print("MILITARY_SCHEDULE mode=", _mode, " speed=", clock.speed_multiplier, " days=", days.size(), " frames=", frames.size())
	return {"commands": scenario.commands, "days": days, "frames": frames}
