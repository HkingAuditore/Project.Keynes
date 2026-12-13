extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

## M1-W03: publish_day used to swap Military._published before _latest_commit.
## Abort exactly after preparing D2: even a reader that never pumps display
## frames must still see the complete D1 publication, not the staged D2 core.
const ABORT_POINT := "day.commit.military_prepared"


func _run() -> void:
	await _run_world(false, true)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var scenario := MilitaryScenario.new(host, _expect)
	if not await scenario.ready(MAX_SLICES_PER_DAY):
		return {}
	var ext := scenario.ext
	_expect("real worker, not inline", not host._native_daily_inline_active)
	clock.set_speed(SPEED)
	_publish_day(host, clock, 1)
	var settled := await _wait_golden_read_boundary(host, scenario.economy, 1)
	_expect("D1 reaches the normal commit boundary", settled)
	if not settled:
		return {}
	var first: Dictionary = ext.poll_runtime_commit(0, false)
	var report: Dictionary = ext.get_military_report()
	var archive: PackedByteArray = ext.encode_military_state()
	var progress: PackedInt64Array = ext.capture_military_event_progress()
	_expect("D1 exposes both views", first.get("committed_day") == 1 and report.get("published_day") == 1
		and not archive.is_empty() and progress.size() == 3)
	_expect("arm the pre-swap fault", ext.arm_runtime_fault_injection(ABORT_POINT))
	_publish_day(host, clock, 2)
	var started := Time.get_ticks_usec()
	var status: Dictionary = ext.get_runtime_thread_report()
	while status.get("simulation_host_state") != "FAULTED" and ext.runtime_committed_day() == 1 \
			and Time.get_ticks_usec() - started < HOLD_WATCHDOG_USEC:
		OS.delay_usec(1000)
		status = ext.get_runtime_thread_report()
	_expect("abort after D2 frame preparation", status.get("simulation_host_state") == "FAULTED"
		and status.get("fault_code") == "fault_injected:" + ABORT_POINT)
	var after: Dictionary = ext.poll_runtime_commit(0, false)
	var visible: Dictionary = ext.get_military_report()
	_expect("no global swap", after.get("committed_day") == 1 and after.get("generation") == first.get("generation"))
	_expect("no early military frame", visible.get("published_day") == 1
		and visible.get("published_revision") == report.get("published_revision")
		and ext.get_military_daily_result().get("day_index") == 1)
	_expect("archive and event cursor still belong to D1", ext.encode_military_state() == archive
		and ext.capture_military_event_progress() == progress)
	return {}
