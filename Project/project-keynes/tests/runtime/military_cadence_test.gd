extends "res://tests/runtime/military_schedule_matrix_test.gd"

## M1-A01～03：原矩阵直接投递日期，未经过时钟累计，也未对每个负载日请求后台存档。
## 复用 D80 回放的读边界、动员断言、PKMI + MDJ1 逐字节校验及原切片上限。
const CADENCES := ["normal", "fast", "slow_display", "busy", "combined"]
const COMMIT_FIELDS := ["business_hash", "golden", "military_archive_hash", "military_state_hash",
	"military_event_cursor", "military_event_tick", "military_events_forwarded"]
var _issued: Array = []
var _competition: Array[int] = []


func _run() -> void:
	OS.set_environment("PK_GOLDEN_DOMAINS", "1")
	var baseline: Array = []
	for cadence in CADENCES:
		_mode = cadence
		_issued = []
		print("MILITARY_CADENCE_BEGIN ", _mode)
		var rows := await _replay(0, 0, false)
		_join_competition()
		_expect("%s 完整 D1–80" % _mode, rows.size() == 80 and not _issued.is_empty())
		if _failures != 0:
			break
		if _mode == "normal":
			baseline = rows
		for i in rows.size():
			var row: Dictionary = rows[i]
			_expect("%s 日期和完整存档 D%d" % [_mode, i + 1], row.day == i + 1 and row.pkmi.length() == 64)
			if row != baseline[i]:
				for key in row:
					if row[key] != baseline[i].get(key):
						print("MILITARY_CADENCE_DIFF ", _mode, " D", i + 1, " ", key,
							" expected=", baseline[i].get(key), " actual=", row[key])
				_expect("%s 逐日一致 D%d" % [_mode, i + 1], false)
				break
		if _failures != 0:
			break
		print("MILITARY_CADENCE_OK ", _mode, " 80 ", _digest(rows))
	_finish()


func _replay_scenario(host: WorldRuntimeHost, restored_day: int) -> MilitaryScenario:
	var scenario := super._replay_scenario(host, restored_day)
	_issued = scenario.commands
	return scenario


func _start_competition() -> void:
	if _mode in ["busy", "combined"]:
		for i in 2:
			var task := WorkerThreadPool.add_task(_compete)
			_expect("后台负载任务已提交", task >= 0)
			if task >= 0:
				_competition.append(task)


func _join_competition() -> void:
	for task in _competition:
		_expect("后台负载任务已结束", WorkerThreadPool.wait_for_task_completion(task) == OK)
	_competition.clear()


func _publish_day(host: WorldRuntimeHost, clock: WorldClock, day: int) -> void:
	var fast := _mode in ["fast", "combined"]
	var speed := float(TopBar.SPEED_PRESETS.max()) if fast else 1.0
	clock.set_speed(speed)
	# 初始显示游标为 -1，而后台已经提交 D0。首个时钟日请求 D0，
	# 不能把它当作 D1，也不能人为改写任一游标。
	var displayed_before := host._runtime_commit_day
	if day == 1:
		_expect("开局显示未消费 D0", displayed_before == -1 and clock._runtime_calendar_through == -1)
		clock._process_runtime_calendar(1.0 / speed)
		_expect("初始日只对齐后台 D0", clock._runtime_calendar_through == 0 and host._runtime_commit_day == -1)
	else:
		_expect("上日已显示 D%d" % day, displayed_before == day - 1)
	_expect("%s 后台日历起点 D%d" % [_mode, day], not host._native_daily_inline_active
		and not clock.paused and clock.speed_multiplier == (10.0 if fast else 1.0)
		and clock._runtime_calendar_through == day - 1)
	_start_competition()
	# 两个半日脉冲，首个不得越界，第二个恰好提交一天；不依赖墙钟决定命令日期。
	clock._process_runtime_calendar(0.5 / speed)
	_expect("半日未提前放行 D%d" % day, clock._runtime_calendar_through == day - 1)
	clock._process_runtime_calendar(0.5 / speed)
	_expect("整日恰好放行 D%d" % day, clock._runtime_calendar_through == day)
	if _mode in ["slow_display", "combined"]:
		var before := Engine.get_process_frames()
		OS.delay_msec(HOLD_MSEC)
		_expect("停泵期间前台未推进 D%d" % day, Engine.get_process_frames() == before
			and host._runtime_commit_day == displayed_before)


func _military_archive_hash(host: WorldRuntimeHost) -> String:
	_start_competition()
	var digest := await super._military_archive_hash(host)
	_join_competition()
	return digest


func _summary(host: WorldRuntimeHost, ext: Object, day: int) -> Dictionary:
	_join_competition()
	var row := await super._summary(host, ext, day)
	var runtime := host.get_generator().get_runtime_thread_report()
	var report: Dictionary = ext.get_military_report()
	var result: Dictionary = ext.get_military_daily_result()
	var skipped: bool = result.get("path") == "native_military_skip"
	_expect("军事执行归属 D%d" % day, runtime.get("whole_graph_requested", false)
		and not runtime.get("native_daily_inline", true) and report.get("published_day") == day
		and result.get("day_index") == day and result.get("ok", false)
		and ((skipped and day not in [6, 7, 19, 28]) or (result.get("path") == "native_military_background"
			and report.get("background_day") == day and report.get("last_step_day") == day)))
	if _expect_round_trip_report(runtime):
		var steps: Dictionary = runtime.main_simulation_steps_by_day.get(day, {})
		for step in steps:
			if String(step).begins_with("military_"):
				_expect("前台无军事步骤 %s D%d" % [step, day], steps[step] == 0)
	var legacy = host.get_generator().get_military_daily_job()
	_expect("兼容调度器未执行军事日结 D%d" % day, legacy != null and legacy._last_day == -1
		and legacy._last_report.is_empty())
	var batch: Array = host._runtime_last_commit.get("days", [])
	_expect("单日完整提交 D%d" % day, batch.size() == 1 and batch[0].get("day") == day
		and batch[0].has_all(COMMIT_FIELDS) and batch[0].business_hash != 0
		and batch[0].military_archive_hash != 0 and batch[0].military_state_hash != 0
		and batch[0].golden.get("ready", false) and batch[0].golden.get("day") == day)
	if batch.size() == 1:
		for field in COMMIT_FIELDS:
			row[field] = batch[0].get(field)
	row["commands"] = _issued.duplicate(true)
	row["path"] = result.get("path")
	return row
