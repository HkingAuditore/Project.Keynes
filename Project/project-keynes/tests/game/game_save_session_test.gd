extends SceneTree

class WaitingHost extends WorldRuntimeHost:
	var waiting := false
	func begin_state_capture() -> Dictionary:
		return {"ok": true}
	func annual_reports_waiting_for_year(_year: int) -> bool:
		return waiting

class HeldRepository extends RefCounted:
	var gate := Semaphore.new()
	var runs := 0
	func verify_slots_background(completion: Array) -> void:
		runs += 1
		gate.wait()
		completion.append([{"slot_id": "manual_1", "loadable": false, "integrity_checked": true}])

class MilitarySlot extends RefCounted:
	var manifest := [{"provider_id": "technology_industry", "schema_version": 2},
		{"provider_id": "pkmi", "schema_version": 7, "sections": ["pkmi"]}]
	var payload := PackedByteArray()
	func load_slot(_slot: String) -> Dictionary:
		return {"ok": true, "header": {"provider_manifest": manifest}, "section_bytes": {"pkmi": payload}}
	func list_slots() -> Array:
		return [{"loadable": true, "provider_manifest": manifest}]

class RefuseDecode extends RefCounted:
	var touched := false
	func decode_sections(_bytes: Dictionary) -> Dictionary:
		touched = true
		return {"ok": false}

var verifications: Array = []

var failures := 0
var checks := 0
var save_result: Dictionary = {}

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	# Load after autoload registration: the coordinator uses GameSettings/GameFlow.
	var service = load("res://tests/game/fixtures/session_save_coordinator.gd").new()
	root.add_child(service)
	service._register_providers()
	var first := WorldClock.new()
	first.auto_start = false
	var second := WorldClock.new()
	second.auto_start = false
	root.add_child(first)
	root.add_child(second)
	first.set_process(false)
	second.set_process(false)
	var host := WaitingHost.new()
	service.bind_runtime(host, first, null)
	service._last_autosave_year = 10
	service.bind_runtime(host, second, null)
	second.year_changed.emit(1)
	await process_frame
	_expect("new game saves year one despite previous year ten", service.autosaves == ["year_1"])
	var generation: int = service._runtime_generation
	service.bind_runtime(host, second, null)
	_expect("rebinding the same session is idempotent", service._runtime_generation == generation)
	first.year_changed.emit(99)
	await process_frame
	_expect("old clock is disconnected", service.autosaves.size() == 1 and service._last_autosave_year == 1)
	second.year_changed.emit(2)
	service.bind_runtime(host, first, null)
	await process_frame
	_expect("deferred old-session autosave is cancelled", service.autosaves.size() == 1)
	host.waiting = true
	first.year_changed.emit(1)
	await process_frame
	service.bind_runtime(host, second, null)
	host.waiting = false
	await process_frame
	await process_frame
	_expect("autosave waiting for annual reports cannot cross sessions", service.autosaves.size() == 1)
	second.paused = true
	_start_manual_save(service)
	await process_frame
	first.paused = false
	first.speed_multiplier = 7.0
	service.bind_runtime(host, first, null)
	await process_frame
	await process_frame
	_expect("boundary wait is cancelled on session change", save_result.get("code") == "save_session_changed")
	_expect("cancelled save leaves new clock unchanged", not first.paused and first.speed_multiplier == 7.0)
	_expect("cancelled capture releases busy state", not service._busy)
	var clock_provider = _provider(service, "world_clock")
	var restored: Dictionary = clock_provider.restore_sections({"world_clock": {
		"schema": "WorldClock", "version": 1, "current_day": 365.0 * 8,
		"last_day": 365 * 8, "last_year": 8}}, service._provider_context(host, null, true, 1.0))
	_expect("loading aligns autosave marker with saved year", bool(restored.ok) and service._last_autosave_year == 8)
	_expect("loading aligns autosave season marker with saved day", bool(restored.ok) and service._last_autosave_season_key == 32)
	first.free()
	_expect("scene exit releases runtime references", service._world_clock == null and service._runtime_host == null)
	var missing: Dictionary = await service.request_manual_save("manual_1")
	_expect("save outside a game returns an error safely", missing.get("code") == "save_runtime_missing")
	_check_military_preflight(service)
	var repository := HeldRepository.new()
	service._repository = repository
	_verify_slots(service)
	_verify_slots(service)
	await process_frame
	repository.gate.post()
	while verifications.size() < 2:
		await process_frame
	_expect("concurrent menu requests share one verification job", repository.runs == 1)
	_expect("all waiters receive completed verification", bool(verifications[0][0].integrity_checked) and bool(verifications[1][0].integrity_checked))
	await _check_autosave_frequencies(service, host)
	service.free()
	second.free()
	host.free()
	print("save session: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)

func _verify_slots(service) -> void:
	verifications.append(await service.list_slots_verified())

func _start_manual_save(service) -> void:
	save_result = await service.request_manual_save("manual_1")

func _expect(label: String, condition: bool) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("[FAIL] " + label)


func _provider(service, id: String):
	for provider in service._providers:
		if String(provider.provider_id()) == id:
			return provider
	return null


func _check_autosave_frequencies(service, host) -> void:
	var clock := WorldClock.new()
	clock.auto_start = false
	root.add_child(clock)
	clock.set_process(false)
	var old_clock := WorldClock.new()
	old_clock.auto_start = false
	root.add_child(old_clock)
	old_clock.set_process(false)

	# Rebinding disconnects season_changed on the old clock.
	service.bind_runtime(host, old_clock, null)
	service.bind_runtime(host, clock, null)
	service.autosaves.clear()
	service._autosave_enabled = true
	service._autosave_frequency = "season"
	old_clock._last_day = 92
	old_clock.season_changed.emit(1)
	await process_frame
	_expect("old clock season_changed is disconnected", service.autosaves.is_empty())

	# year_2 saves only on even years.
	service.autosaves.clear()
	service._autosave_frequency = "year_2"
	service._last_autosave_year = 0
	for y in [1, 2, 3, 4]:
		clock.year_changed.emit(y)
	await process_frame
	_expect("year_2 saves on years 2 and 4 only", service.autosaves == ["year_2", "year_4"])

	# year_5 saves only on multiples of 5.
	service.autosaves.clear()
	service._autosave_frequency = "year_5"
	service._last_autosave_year = 0
	for y in [1, 2, 3, 4, 5, 6, 10]:
		clock.year_changed.emit(y)
	await process_frame
	_expect("year_5 saves on years 5 and 10 only", service.autosaves == ["year_5", "year_10"])

	# season saves on seasons 1..3 and delegates season 0 rollover to year_changed.
	service.autosaves.clear()
	service._autosave_frequency = "season"
	service._last_autosave_year = 0
	service._last_autosave_season_key = 0
	clock._last_day = 92
	clock.season_changed.emit(1)
	clock._last_day = 183
	clock.season_changed.emit(2)
	clock._last_day = 274
	clock.season_changed.emit(3)
	clock._last_day = 365
	clock.season_changed.emit(0)
	clock.year_changed.emit(1)
	await process_frame
	_expect("season saves each season without double-saving year rollover",
		service.autosaves == ["year_0_season_1", "year_0_season_2", "year_0_season_3", "year_1"])

	# Disabled mode advances both markers without writing.
	service.autosaves.clear()
	service._autosave_enabled = false
	clock._last_day = 457
	clock.season_changed.emit(1)
	clock.year_changed.emit(2)
	await process_frame
	_expect("disabled autosave advances markers without saving",
		service.autosaves.is_empty() and service._last_autosave_season_key == 5 and service._last_autosave_year == 2)

	# Switching from year to season mid-game does not retroactively save current season.
	service.autosaves.clear()
	service._autosave_enabled = true
	service._autosave_frequency = "year"
	clock._last_day = 830 # year 2, season 1
	clock.season_changed.emit(1)
	service._autosave_frequency = "season"
	clock.season_changed.emit(1)
	await process_frame
	_expect("switching to season mid-game waits for next season",
		service.autosaves.is_empty() and service._last_autosave_season_key == 9)

	service._autosave_frequency = "year"
	old_clock.free()
	clock.free()


func _check_military_preflight(service) -> void:
	var slot := MilitarySlot.new()
	service._repository = slot
	var ext := DCWorldExt.new()
	var config := {"units": [{"id": "militia", "militia": true, "attack": 0.5,
		"defense": 0.6, "speed": 1.0, "training_days": 0}], "state_buildings": []}
	_expect("military archive fixture configures", ext.configure_military(config, 42).ok)
	var current: PackedByteArray = ext.encode_military_state()
	var size := current.size()
	current.resize(size + 28)
	current.encode_u32(size, 0x314a444d)
	_expect("fixture starts with a real current envelope", service.ArchiveContract.military_archive_error(current).is_empty())
	var menu: Dictionary = service.list_slots()[0]
	_expect("menu marks incompatible save unavailable", not menu.loadable and menu.reason == "该存档无法使用。")
	var providers: Array = service._providers
	var probe := RefuseDecode.new()
	service._providers = [probe]
	slot.payload = current.duplicate()
	slot.payload.encode_u32(16, 7)
	var old: Dictionary = service.prepare_load("manual_1")
	_expect("old version refuses before decoding any provider", not old.ok and old.code == "pkmi_version_incompatible"
		and old.message == "该存档无法使用。" and not probe.touched and service._pending_load.is_empty())
	slot.manifest[1].schema_version = service.ArchiveContract.PKMI_SCHEMA
	var forged: Dictionary = service.prepare_load("manual_1")
	_expect("current header cannot hide old payload", not forged.ok and forged.code == "pkmi_version_incompatible"
		and forged.message == "该存档无法使用。" and not probe.touched and service._pending_load.is_empty())
	slot.payload = current.slice(0, 12)
	var truncated: Dictionary = service.prepare_load("manual_1")
	_expect("truncation is not a migration prompt", not truncated.ok and truncated.code == "pkmi_bad_envelope"
		and "不完整" in truncated.message and not probe.touched and service._pending_load.is_empty())
	service._providers = providers
