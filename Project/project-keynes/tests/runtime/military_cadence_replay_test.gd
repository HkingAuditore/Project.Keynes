extends "res://tests/runtime/background_daily_military_replay_test.gd"

## D21 RUNNING 是日提交读边界；SAVE_PENDING 是执行器构建存档包的边界。
## 分开记录，不在两者之间补帧、重发请求或延长原有切片上限。
const TopBar = preload("res://scripts/ui/components/player_top_bar.gd")
const WATCH_DAYS := [21, 32, 39, 42, 43, 44, 58, 59]


# 独立线程不占用存档写入所需的 WorkerThreadPool 槽位。只共享停止信号和计数。
class LoadProbe extends RefCounted:
	var thread := Thread.new()
	var stop := Semaphore.new()
	var lock := Mutex.new()
	var blocks := 0

	func run() -> void:
		var data := PackedByteArray()
		data.resize(256 * 1024)
		var ctx := HashingContext.new()
		while not stop.try_wait():
			if ctx.start(HashingContext.HASH_SHA256) != OK or ctx.update(data) != OK:
				return
			data[0] = ctx.finish()[0]
			lock.lock()
			blocks += 1
			lock.unlock()

	func count() -> int:
		lock.lock()
		var value := blocks
		lock.unlock()
		return value


var _loads: Array[LoadProbe] = []
var _leg := ""
var _saving_day := -1
var _save_start := 0
var _save_blocks := 0
var _saved_days: Array[int] = []


func _blocks() -> int:
	var total := 0
	for load_probe in _loads:
		total += load_probe.count()
	return total


func _sample_replay_days(host: WorldRuntimeHost, clock: WorldClock, restored_day: int,
		slot_index: int, checkpoints: bool) -> Array:
	_leg = "checkpoint" if checkpoints else ("resume-%d" % restored_day if restored_day else "direct")
	var stressed := checkpoints or restored_day > 0
	var service := root.get_node("GameSave")
	if restored_day > 0:
		_expect("冷载槽位及首日游标 D%d" % restored_day, _checkpoint_days().find(restored_day) == slot_index
			and host._runtime_commit_day == restored_day and clock._runtime_calendar_through == restored_day)
	if checkpoints:
		_expect("启用后台存档写入", OS.get_environment("PK_SAVE_SYNC_WRITE") != "1")
		service.connect("save_completed", _on_checkpoint_saved)
	if stressed:
		for i in 2:
			var probe := LoadProbe.new()
			var started := probe.thread.start(probe.run)
			_expect("启动独立负载线程 %d" % i, started == OK)
			if started == OK:
				_loads.append(probe)
	print("CADENCE_REPLAY_BEGIN leg=", _leg, " pid=", OS.get_process_id(), " workers=", _loads.size())
	var rows := await super._sample_replay_days(host, clock, restored_day, slot_index, checkpoints)
	for probe in _loads:
		probe.stop.post()
	for probe in _loads:
		probe.thread.wait_to_finish()
		_expect("负载线程实际执行", probe.count() > 0)
	_loads.clear()
	if checkpoints:
		service.disconnect("save_completed", _on_checkpoint_saved)
		_expect("三个手动槽位均在并发下完成", _saved_days == [20, 31, 57] and _saving_day == -1)
	var last := 57 if checkpoints else 80
	_expect("%s 完整续跑到 D%d" % [_leg, last], rows.size() == last - restored_day)
	for i in rows.size():
		var day := restored_day + i + 1
		_expect("%s 连续完整 D%d" % [_leg, day], rows[i].get("day") == day
			and rows[i].get("pkmi", "").length() == 64)
	return rows


func _publish_day(host: WorldRuntimeHost, clock: WorldClock, day: int) -> void:
	var speed := 1.0 if _leg == "direct" else float(TopBar.SPEED_PRESETS.max())
	clock.set_speed(speed)
	if day == 1:
		_expect("新局显示从 -1 开始", clock._runtime_calendar_through == -1 and host._runtime_commit_day == -1)
		clock._process_runtime_calendar(1.0 / speed)
	_expect("%s 后台时钟 D%d" % [_leg, day], not host._native_daily_inline_active and not clock.paused
		and clock.speed_multiplier == (1.0 if _leg == "direct" else 10.0)
		and clock._runtime_calendar_through == day - 1 and (day == 1 or host._runtime_commit_day == day - 1))
	clock._process_runtime_calendar(0.5 / speed)
	_expect("半日未越界 D%d" % day, clock._runtime_calendar_through == day - 1)
	clock._process_runtime_calendar(0.5 / speed)
	_expect("整日只放行 D%d" % day, clock._runtime_calendar_through == day)


func _wait_golden_read_boundary(host: WorldRuntimeHost, economy, day: int) -> bool:
	var started := Time.get_ticks_usec()
	var before := _blocks()
	var settled := await super._wait_golden_read_boundary(host, economy, day)
	if not settled or day in WATCH_DAYS:
		_trace(host, "read", day, started, before, settled)
	return settled


func _military_archive_hash(host: WorldRuntimeHost) -> String:
	var day := host._runtime_commit_day
	var started := Time.get_ticks_usec()
	var before := _blocks()
	var digest := await super._military_archive_hash(host)
	if digest.is_empty() or day in WATCH_DAYS or day in MILITARY_CHECKPOINT_DAYS:
		_trace(host, "pkmi", day, started, before, not digest.is_empty())
	if _leg != "direct":
		_expect("后台存档窗口有实际竞争 D%d" % day, _blocks() > before)
	return digest


func _trace(host: WorldRuntimeHost, phase: String, day: int, started: int, before: int, ok: bool) -> void:
	var elapsed := Time.get_ticks_usec() - started
	var work := _blocks() - before
	var report := host.get_generator().get_runtime_thread_report()
	print("CADENCE_REPLAY leg=", _leg, " phase=", phase, " day=", day, " ok=", ok,
		" us=", elapsed, " blocks=", work, " display=", host._runtime_commit_day,
		" worker=", report.get("simulation_committed_day"), " state=", report.get("simulation_host_state"),
		" inflight=", report.get("worker_day_inflight"), " blocker=", report.get("simulation_worker_blocker"),
		" faults=", report.get("worker_fault_count"))


func _check_checkpoint(host: WorldRuntimeHost, scenario: RefCounted, day: int) -> void:
	super._check_checkpoint(host, scenario, day)
	_expect("上个存档已经结束 D%d" % day, _saving_day == -1)
	_saving_day = day
	_save_start = Time.get_ticks_usec()
	_save_blocks = _blocks()


func _on_checkpoint_saved(slot_id: String, result: Dictionary) -> void:
	var work := _blocks() - _save_blocks
	var index := MILITARY_CHECKPOINT_DAYS.find(_saving_day)
	_expect("并发手动存档 D%d" % _saving_day, index >= 0 and slot_id == SLOTS[index]
		and result.get("ok", false) and work > 0)
	print("CADENCE_REPLAY_SAVE day=", _saving_day, " slot=", slot_id, " ok=", result.get("ok"),
		" us=", Time.get_ticks_usec() - _save_start, " blocks=", work)
	_saved_days.append(_saving_day)
	_saving_day = -1
