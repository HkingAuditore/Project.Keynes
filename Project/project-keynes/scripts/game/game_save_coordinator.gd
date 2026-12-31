extends Node

const ArchiveContract = preload("res://scripts/game/save_archive_contract.gd")
const ExecutionContract = preload("res://scripts/game/save_execution_contract.gd")
const SaveSections = preload("res://scripts/game/save_state_sections.gd")
const BoundaryChecks = preload("res://scripts/game/save_boundary_checks.gd")
const NativeWorld = preload("res://scripts/data_core/native_world.gd")
const EconomyDisplay = preload("res://scripts/economy/economy_facade_display.gd")
signal save_completed(slot_id: String, result: Dictionary)
signal load_completed(slot_id: String, result: Dictionary)
signal _slot_verification_completed(slots: Array)

const REQUIRED_SECTIONS := ArchiveContract.REQUIRED_SECTIONS
const PKMI_SCHEMA := ArchiveContract.PKMI_SCHEMA
const SaveRepositoryScript = preload("res://scripts/game/save_repository.gd")
const ModuleRegistry = preload("res://scripts/game/runtime_module_registry.gd")
const WorldStateModules = preload("res://scripts/game/world_state_modules.gd")
const PksrBundleHeaderScript = preload("res://scripts/game/pksr_bundle_header.gd")
const TECHNOLOGY_INDUSTRY_PROVIDER_ID := ArchiveContract.TECHNOLOGY_INDUSTRY_PROVIDER_ID
const TECHNOLOGY_INDUSTRY_REVISION := ArchiveContract.TECHNOLOGY_INDUSTRY_REVISION
const EXECUTION_CONTRACT_KEY := ArchiveContract.EXECUTION_CONTRACT_KEY
const EXECUTION_CONTRACT_PROVIDER_ID := ArchiveContract.EXECUTION_CONTRACT_PROVIDER_ID
const EXECUTION_CONTRACT_PAYLOAD_CODE := ArchiveContract.EXECUTION_CONTRACT_PAYLOAD_CODE
const EXECUTION_CONTRACT_MANIFEST_CODE := ArchiveContract.EXECUTION_CONTRACT_MANIFEST_CODE

const DawnChapters = preload("res://scripts/game/dawn_chapters.gd")
var dawn_profile := ""
var dawn_source := ""
var _ordinary_repository = SaveRepositoryScript.new()
var _repository = _ordinary_repository
var _runtime_host: Node  # 具体宿主和生成器类型会让菜单提前加载整套世界脚本。
var _world_clock: WorldClock
var _player_controller
var _pending_load: Dictionary = {}
var _pending_view: Dictionary = {}
var _runtime_generation := 0
var _last_autosave_year := -1
var _last_autosave_season_key := -1
var _autosave_enabled := true
var _autosave_frequency := "year"
var _busy := false
var _slot_verification_active := false
var _providers: Array = []
var _provider_entries: Array = []
var _provider_registration_error: Dictionary = {}
var _economy_format: Dictionary = {}
var _cached_economy_catalog_hash: int = 0
var _cached_easter_egg_economy_catalog_hash: int = 0
var _next_runtime_save_request_id: int = 1


func _ready() -> void:
	_register_providers()
	var gs := get_node_or_null("/root/GameSettings")
	if gs == null: return
	var initial_settings: Dictionary = gs.values()
	_autosave_enabled = bool(initial_settings.get("autosave_enabled", true))
	_autosave_frequency = gs.normalize_autosave_frequency(initial_settings.get("autosave_frequency", "year"))
	var settings_callback := Callable(self, "_on_settings_changed")
	if not gs.settings_changed.is_connected(settings_callback):
		gs.settings_changed.connect(settings_callback)


func dawn_repository(profile: String):
	if profile.is_empty():
		return _ordinary_repository
	assert(profile in ["campaign", "practice"] or profile in DawnChapters.CHECKPOINTS)
	return SaveRepositoryScript.new(_ordinary_repository._save_dir.path_join("dawn").path_join(profile))


func dawn_slots(profile: String) -> Array:
	return _filter_compatible_slots(dawn_repository(profile).list_slots(), true)


func use_dawn_profile(profile: String, source := "") -> bool:
	if _busy or profile not in ["", "campaign", "practice"]:
		return false
	if not source.is_empty():
		if profile.is_empty() or not source.begins_with("checkpoint/") \
				or source.trim_prefix("checkpoint/") not in DawnChapters.CHECKPOINTS:
			return false
	_repository = dawn_repository(profile)
	dawn_profile = profile
	dawn_source = source
	return true


func save_dawn_checkpoint(chapter: int) -> Dictionary:
	if dawn_profile != "campaign" or chapter < 0 or chapter >= DawnChapters.CHECKPOINTS.size():
		return _result(false, "invalid_chapter", "无法保存该章节。")
	return await _save("autosave", "dawn_checkpoint", dawn_repository(DawnChapters.CHECKPOINTS[chapter]))


func list_slots() -> Array:
	return _filter_compatible_slots(_repository.list_slots())


func list_slots_verified() -> Array:
	if OS.has_feature("web"):
		# Single-threaded exports verify at load; never decompress the list on UI.
		return list_slots()
	if _slot_verification_active:
		return _filter_compatible_slots(await _slot_verification_completed)
	_slot_verification_active = true
	var completion: Array = []
	var task := WorkerThreadPool.add_task(_repository.verify_slots_background.bind(completion),
		false, "Verify PKSV slots")
	var slots: Array = []
	if task >= 0:
		while not WorkerThreadPool.is_task_completed(task):
			await get_tree().process_frame
		var error := WorkerThreadPool.wait_for_task_completion(task)
		if error == OK and not completion.is_empty():
			slots = completion[0]
	if slots.is_empty():
		slots = _repository.list_slots()
		for slot in slots:
			if bool(slot.get("loadable", false)):
				slot.loadable = false
				slot.reason = "无法完成存档检查，请重新打开此列表。"
	_slot_verification_active = false
	_slot_verification_completed.emit(slots)
	return _filter_compatible_slots(slots)


func _filter_compatible_slots(slots: Array, require_economy_catalog_stamp: bool = false) -> Array:
	var running_contract := _running_execution_contract()
	var has_loadable := false
	for slot in slots:
		if bool(slot.get("loadable", false)):
			has_loadable = true
			break
	var running_economy_hash := _running_economy_catalog_hash() if has_loadable else 0
	for slot in slots:
		if not bool(slot.get("loadable", false)):
			continue
		var manifest = slot.get("provider_manifest", [])
		if _manifest_industry_revision(manifest) != TECHNOLOGY_INDUSTRY_REVISION:
			slot.loadable = false
			slot.incompatible = bool(slot.get("exists", false))
			slot.reason = SaveRepositoryScript.LEGACY_INDUSTRY_REASON
		elif _legacy_military_manifest(manifest):
			slot.loadable = false
			slot.incompatible = bool(slot.get("exists", false))
			slot.reason = ArchiveContract.LEGACY_MILITARY_REASON
		elif not _manifest_compatible(manifest):
			slot.loadable = false
			slot.incompatible = bool(slot.get("exists", false))
			slot.reason = "存档需要的游戏系统或数据版本与当前游戏不兼容。"
		else:
			var econ := _economy_catalog_verdict(manifest, running_economy_hash,
				require_economy_catalog_stamp, not require_economy_catalog_stamp)
			if not bool(econ.get("ok", false)):
				slot.loadable = false
				slot.incompatible = bool(slot.get("exists", false))
				slot.reason = "%s: %s" % [String(econ.get("code", "")),
					String(econ.get("message", ""))]
				continue
			# Plan 11.5. The slot list reads the HEADER only, so `state_present`
			# is unknowable here; it never decides the flag (an unstamped entry is
			# deferred, not refused), only how the deferral is worded. A stamped
			# entry that differs from the live runtime is refused here early, so
			# the pause menu does not offer a load that cannot succeed.
			var contract := _execution_contract_verdict(manifest, running_contract, true)
			if not bool(contract.get("ok", false)):
				slot.loadable = false
				slot.incompatible = bool(slot.get("exists", false))
				# The tooltip carries the CODE as well as the sentence, so a
				# refusal is greppable from a screenshot of the pause menu.
				slot.reason = "%s: %s" % [String(contract.get("code", "")),
					String(contract.get("message", ""))]
	return slots


func load_preview(slot_id: String) -> Dictionary:
	return _repository.load_preview(slot_id)


func bind_runtime(host: Node, clock: WorldClock,
		player_controller) -> void:
	if is_instance_valid(_world_clock) and _runtime_host == host \
			and _world_clock == clock and _player_controller == player_controller:
		return
	_disconnect_runtime_clock()
	_runtime_generation += 1
	_runtime_host = host
	_world_clock = clock
	_player_controller = player_controller
	_pending_view.clear()
	if is_instance_valid(clock):
		var start_day := maxi(0, maxi(clock._last_day, clock.day_index()))
		_last_autosave_year = clock.year_index()
		_last_autosave_season_key = clock.year_index_for_day(start_day) * 4 \
			+ clock.season_index_for_day(start_day)
		clock.season_changed.connect(_on_season_changed.bind(_runtime_generation))
		clock.year_changed.connect(_on_year_changed.bind(_runtime_generation))
		clock.tree_exiting.connect(_on_runtime_exiting.bind(_runtime_generation))
	else:
		_last_autosave_year = -1
		_last_autosave_season_key = -1


func _disconnect_runtime_clock() -> void:
	if not is_instance_valid(_world_clock):
		return
	var season_callback := _on_season_changed.bind(_runtime_generation)
	var year_callback := _on_year_changed.bind(_runtime_generation)
	var exit_callback := _on_runtime_exiting.bind(_runtime_generation)
	if _world_clock.season_changed.is_connected(season_callback):
		_world_clock.season_changed.disconnect(season_callback)
	if _world_clock.year_changed.is_connected(year_callback):
		_world_clock.year_changed.disconnect(year_callback)
	if _world_clock.tree_exiting.is_connected(exit_callback):
		_world_clock.tree_exiting.disconnect(exit_callback)


func _on_runtime_exiting(generation: int) -> void:
	if generation != _runtime_generation:
		return
	_disconnect_runtime_clock()
	_runtime_generation += 1
	_runtime_host = null
	_world_clock = null
	_player_controller = null
	_pending_view.clear()
	_last_autosave_year = -1
	_last_autosave_season_key = -1
	# An already frozen background write still owns _busy until it finishes.


func _session_active(generation: int) -> bool:
	return generation == _runtime_generation and is_instance_valid(_runtime_host) \
		and is_instance_valid(_world_clock) and not _runtime_host.is_session_closing()


func wait_for_pending_io() -> void:
	# Frozen writes belong to the repository, so scene cancellation must not
	# discard them. Application quit waits for their actual write/verify result.
	while _busy or _slot_verification_active:
		await get_tree().process_frame


func _session_cancelled() -> Dictionary:
	return _result(false, "save_session_changed", "游戏已切换，本次存档请求已取消。")


func request_manual_save(slot_id: String) -> Dictionary:
	if slot_id not in ["manual_1", "manual_2", "manual_3"]:
		return _result(false, "slot_invalid", "手动存档槽位无效。")
	return await _save(slot_id, "manual")


func request_autosave(reason: String) -> Dictionary:
	return await _save("autosave", reason)


func is_autosave_enabled() -> bool:
	return _autosave_enabled


func get_autosave_frequency() -> String:
	return _autosave_frequency


func set_autosave_frequency(frequency: String) -> Dictionary:
	var gs := get_node_or_null("/root/GameSettings")
	var normalized: String = gs.normalize_autosave_frequency(frequency) if gs != null else frequency
	if normalized == _autosave_frequency: return _result(true, "ok", "")
	var updated: Dictionary = gs.update({"autosave_frequency": normalized}) if gs != null else {"ok": true}
	if not bool(updated.get("ok", false)): return updated
	_autosave_frequency = normalized
	return _result(true, "ok", "")


## 开关经 GameSettings 持久化；settings_changed 信号会回同步 _autosave_enabled，
## 这里直接赋值只是让读写路径不依赖信号时序。
func set_autosave_enabled(enabled: bool) -> Dictionary:
	if enabled == _autosave_enabled: return _result(true, "ok", "")
	var gs := get_node_or_null("/root/GameSettings")
	var updated: Dictionary = gs.update({"autosave_enabled": enabled}) if gs != null else {"ok": true}
	if not bool(updated.get("ok", false)): return updated
	_autosave_enabled = enabled
	return _result(true, "ok", "")


func _on_settings_changed(settings: Dictionary) -> void:
	_autosave_enabled = bool(settings.get("autosave_enabled", true))
	var gs := get_node_or_null("/root/GameSettings")
	var raw_freq = settings.get("autosave_frequency", "year")
	_autosave_frequency = gs.normalize_autosave_frequency(raw_freq) if gs != null else String(raw_freq)


func load_slot(slot_id: String) -> Dictionary:
	return prepare_load(slot_id)


func delete_manual_slot(slot_id: String) -> Dictionary:
	if _busy:
		return _result(false, "save_busy", "已有存档请求正在处理。")
	var change: Dictionary = _repository.begin_slot_change(slot_id, true)
	if not change.ok:
		return change
	var result: Dictionary = _repository.delete_manual_slot(slot_id)
	if change.has("ticket"):
		_busy = true
		result = await SaveRepositoryScript.commit_web_slot(get_tree(), change, result)
		_busy = false
	return result


func prepare_load(slot_id: String) -> Dictionary:
	if not _provider_registration_error.is_empty():
		return _provider_registration_error
	if _busy:
		return _result(false, "save_busy", "已有存档请求正在处理。")
	# 个人章首检查点只作为载入来源，后续写入归当前战役或练习目录。
	var source = _repository
	if dawn_source.begins_with("checkpoint/"):
		source = dawn_repository(dawn_source.trim_prefix("checkpoint/"))
	dawn_source = ""
	var container: Dictionary = source.load_slot(slot_id)
	if not bool(container.get("ok", false)):
		return container
	var manifest = container.header.get("provider_manifest", [])
	if _manifest_industry_revision(manifest) != TECHNOLOGY_INDUSTRY_REVISION:
		return _result(false, "technology_industry_revision_incompatible",
			SaveRepositoryScript.LEGACY_INDUSTRY_REASON)
	if _legacy_military_manifest(manifest):
		return _result(false, "pkmi_version_incompatible", ArchiveContract.LEGACY_MILITARY_REASON)
	var bytes_by_id: Dictionary = container.get("section_bytes", {})
	var military_error := ArchiveContract.military_archive_error(bytes_by_id.get("pkmi", PackedByteArray()))
	if not military_error.is_empty():
		return _result(false, military_error, ArchiveContract.LEGACY_MILITARY_REASON \
			if military_error == "pkmi_version_incompatible" else "军事存档不完整，未加载任何模块。")
	if not _manifest_compatible(manifest):
		return _result(false, "save_provider_incompatible",
			"存档版本与当前游戏不兼容，无法读取。")
	var econ := _economy_catalog_verdict(manifest, _running_economy_catalog_hash(),
		not dawn_profile.is_empty(), dawn_profile.is_empty())
	if not bool(econ.get("ok", false)):
		return _result(false, String(econ.get("code", ArchiveContract.ECONOMY_CATALOG_MANIFEST_CODE)),
			String(econ.get("message", "")))
	# Plan 11.5. This runs in the session request, before a world exists, so the
	# running contract usually reads 0 here and the verdict defers; the refusal
	# for a certified mismatch is `restore_prepared_game`, which re-decides with
	# the live runtime and still precedes every provider restore.
	var contract := _execution_contract_verdict(manifest, _running_execution_contract(),
		_pkid_state_present(bytes_by_id))
	if not bool(contract.get("ok", false)):
		return _result(false, String(contract.get("code", EXECUTION_CONTRACT_MANIFEST_CODE)),
			String(contract.get("message", "")))
	var unpacked := SaveSections.decode_campaign(_providers, bytes_by_id, container.header)
	if not unpacked.ok: return unpacked
	var decoded: Dictionary = unpacked.sections
	var uses_easter_egg := bool(decoded.get("new_game_config", {}).get("base", {}).get(
		"crowdfunding_easter_egg", false))
	var expected_econ_hash := _running_easter_egg_economy_catalog_hash() if uses_easter_egg \
		else _running_economy_catalog_hash()
	var exact_econ := _economy_catalog_verdict(manifest, expected_econ_hash,
		not dawn_profile.is_empty(), false)
	if not bool(exact_econ.get("ok", false)):
		return _result(false, String(exact_econ.get("code", ArchiveContract.ECONOMY_CATALOG_MANIFEST_CODE)),
			String(exact_econ.get("message", "")))
	_pending_load = {
		"slot_id": slot_id,
		"header": container.header,
		"sections": decoded,
		"execution_contract": contract,
	}
	return {"ok": true, "code": "ok", "message": "", "bundle": _pending_load.duplicate(true),
		"config": decoded.new_game_config}


func restore_prepared_game(host: Node) -> Dictionary:
	if not _provider_registration_error.is_empty():
		return _provider_registration_error
	if _pending_load.is_empty() or host == null:
		return _result(false, "load_not_prepared", "没有待恢复的存档。")
	var sections: Dictionary = _pending_load.sections
	var generator: RefCounted = host.generator()
	if generator == null:
		return _result(false, "load_runtime_missing", "地图尚未载入。")
	# Plan 11.5, the authoritative whole-package gate: the world now exists, so
	# the running contract is a real number and this refusal still precedes every
	# `provider.restore_sections` call, i.e. it refuses before anything mutates.
	var header: Dictionary = _pending_load.get("header", {})
	var contract := _execution_contract_verdict(header.get("provider_manifest", []),
		_running_execution_contract(host), _pkid_state_present(sections))
	if not bool(contract.get("ok", false)):
		push_warning("[save/restore] execution contract refused code=%s detail=%s saved=%d running=%d"
			% [String(contract.get("code", "")), String(contract.get("detail", "")),
				int(contract.get("saved", 0)), int(contract.get("running", 0))])
		return _result(false, String(contract.get("code", EXECUTION_CONTRACT_MANIFEST_CODE)),
			String(contract.get("message", "")))
	if bool(contract.get("deferred", false)):
		# NOT silent: the manifest could not certify the identity, so the PKID
		# payload is the authority for it. Recorded here so a load log always says
		# which layer made the call.
		push_warning("[save/restore] execution contract deferred to the PKID payload detail=%s"
			% String(contract.get("detail", "")))
	var context := _provider_context(host, generator, false, 0.0)
	for provider in _providers:
		var provider_result: Dictionary = provider.restore_sections(sections, context)
		if not bool(provider_result.get("ok", false)):
			return provider_result
	if not generator.has_method("finalize_save_restore_runtime"):
		return _result(false, "load_runtime_finalize_missing",
			"地图未能完成读档，请重试。")
	var finalized: Dictionary = generator.finalize_save_restore_runtime()
	if not bool(finalized.get("ok", false)):
		return _result(false, "load_runtime_finalize_failed",
			String(finalized.get("reason", "读档后调度器初始化失败。")))
	if not host.has_method("finalize_save_restore_visuals"):
		return _result(false, "load_visual_finalize_missing",
			"地图未能完成读档，请重试。")
	var visual_finalized: Dictionary = host.finalize_save_restore_visuals()
	var vision: Dictionary = visual_finalized.get("vision", {})
	if not bool(vision.get("ok", false)):
		# The visual finalize knows WHY it refused (e.g. `start_cell_drift`: the
		# regenerated world is not the saved world). Propagate that code and the
		# numeric detail so the load-failure report says what is actually wrong
		# instead of the generic "player country could not be bound".
		var vision_code := String(vision.get("code", ""))
		if vision_code.is_empty():
			vision_code = "load_visual_finalize_failed"
		var vision_failure := _result(false, vision_code,
			String(vision.get("reason", "读档后视野重建失败。")))
		var vision_detail := String(vision.get("detail", ""))
		if not vision_detail.is_empty():
			vision_failure["detail"] = vision_detail
		return vision_failure
	var slot_id := String(_pending_load.slot_id)
	_pending_load.clear()
	var result := _result(true, "ok", "")
	load_completed.emit(slot_id, result)
	return result


func pending_era_advancement() -> Dictionary:
	var state: Variant = _pending_view.get("era_advancement", {})
	return state if state is Dictionary else {}


func apply_pending_view(map: MapData) -> void:
	if _pending_view.is_empty():
		return
	if _player_controller != null:
		_player_controller.restore_view_state(map, _pending_view)
	_pending_view.clear()


func _save(slot_id: String, reason: String, destination = null) -> Dictionary:
	var repository = _repository if destination == null else destination
	if not _provider_registration_error.is_empty():
		return _provider_registration_error
	if _busy:
		return _result(false, "save_busy", "已有存档请求正在处理。")
	var generation := _runtime_generation
	if not _session_active(generation):
		return _result(false, "save_runtime_missing", "游戏尚未就绪。")
	var change: Dictionary = repository.begin_slot_change(slot_id, false)
	if not change.ok:
		return change
	var capture: Dictionary = _runtime_host.begin_state_capture()
	if not bool(capture.get("ok", false)):
		return _result(false, "save_runtime_not_ready", "游戏仍在准备或关闭中，暂时无法保存。")
	_busy = true
	var was_paused := _world_clock.paused
	var previous_speed := _world_clock.speed_multiplier
	# Threaded Web exports use the same frozen PKSV writer as native builds.
	# Keep the synchronous fallback for single-threaded browsers.
	var background_write := (not OS.has_feature("web") or OS.has_feature("threads")) \
		and OS.get_environment("PK_SAVE_SYNC_WRITE") != "1"
	var defer_provider_hashes := background_write \
		and OS.get_environment("PK_SAVE_PROVIDER_HASH_SYNC") != "1"
	_profile_save_window(true)
	_world_clock.pause(true)
	_runtime_host._sync_runtime_worker_clock()
	var boundary: Dictionary = await _wait_for_safe_boundary(generation)
	if not bool(boundary.get("ok", false)):
		_restore_clock_mode(was_paused, previous_speed, generation)
		_busy = false
		return boundary
	var runtime_bundle := await _capture_native_runtime_bundle(generation)
	if not bool(runtime_bundle.get("ok", false)):
		_restore_clock_mode(was_paused, previous_speed, generation)
		_busy = false
		return runtime_bundle
	_runtime_host._consume_runtime_commit_if_ready()
	if not _runtime_host.synchronize_environment_display_for_save():
		_restore_clock_mode(was_paused, previous_speed, generation)
		_busy = false
		return _result(false, "save_environment_display_failed", "未能同步已结算的地图环境，已取消保存。")
	var ext = _runtime_host.generator().get_data_core_world_ext()
	if ext != null:
		var resources := EconomyDisplay.apply_published_resources(ext)
		var species := BioOccupancyDailySystem.apply_published_occupancy(ext)
		var vision: Dictionary = _runtime_host.synchronize_vision_display_for_save()
		if not bool(vision.get("ok", false)):
			_restore_clock_mode(was_paused, previous_speed, generation)
			_busy = false
			return _result(false, "save_vision_writeback_failed", "视野未能写入地图，已取消保存。")
		if not bool(resources.get("ok", false)) or not bool(species.get("ok", false)):
			_restore_clock_mode(was_paused, previous_speed, generation)
			_busy = false
			return _result(false, "save_ecology_writeback_failed", "资源或物种未能写入地图，已取消保存。")
	var collected := _collect_sections(was_paused, previous_speed, runtime_bundle, defer_provider_hashes)
	if not bool(collected.get("ok", false)):
		_restore_clock_mode(was_paused, previous_speed, generation)
		_busy = false
		return collected
	# provider 可能返回含运行时 PackedArray 的 Dictionary；在恢复时钟之前
	# 序列化成私有字节，后台任务不能再读 Node、facade 或活跃的世界容器。
	var header := SaveSections.capture_header(_world_clock.day_index(), _runtime_host.last_seed(),
		reason, collected.provider_manifest)
	var frozen_sections := SaveSections.freeze_sections(collected.sections)
	if background_write:
		_restore_clock_mode(was_paused, previous_speed, generation)
	var result: Dictionary = await repository.write_frozen_slot(get_tree(), slot_id, header,
		frozen_sections, collected.get("provider_hash_payloads", []), background_write)
	if not background_write:
		_restore_clock_mode(was_paused, previous_speed, generation)
	if change.has("ticket"):
		result = await SaveRepositoryScript.commit_web_slot(get_tree(), change, result)
	_busy = false
	save_completed.emit(slot_id, result)
	return result


func _wait_for_safe_boundary(generation: int = -1) -> Dictionary:
	return await BoundaryChecks.wait_for_safe_boundary(self, _runtime_generation if generation < 0 else generation)


func _boundary_diagnostics() -> Dictionary:
	return BoundaryChecks._boundary_diagnostics(self)


func _can_save() -> Dictionary:
	return BoundaryChecks._can_save(self)


func _worker_idle_blocker(thread: Dictionary) -> String:
	return BoundaryChecks._worker_idle_blocker(thread)


func _collect_sections(saved_paused: bool, saved_speed: float,
		native_bundle: Dictionary, defer_provider_hashes: bool = false) -> Dictionary:
	return SaveSections._collect_sections(self, saved_paused, saved_speed, native_bundle, defer_provider_hashes)


func _economy_checkpoint_format() -> Dictionary:
	return SaveSections._economy_checkpoint_format(self)


func _register_providers() -> void:
	SaveSections._register_providers(self)


func _install_provider_entries(entries: Array) -> Dictionary:
	return SaveSections._install_provider_entries(self, entries)


func register_state_module(provider, restore_after: PackedStringArray) -> Dictionary:
	return SaveSections.register_state_module(self, provider, restore_after)


func _provider_context(host: Node, generator: RefCounted,
		saved_paused: bool, saved_speed: float) -> Dictionary:
	return SaveSections._provider_context(self, host, generator, saved_paused, saved_speed)


func _manifest_compatible(raw_manifest) -> bool:
	return ExecutionContract._manifest_compatible(self, raw_manifest)


func _legacy_military_manifest(raw_manifest) -> bool:
	var entry := _manifest_entry_for(raw_manifest, "pkmi")
	var version := int(entry.get("schema_version", -1))
	return version > 0 and version < PKMI_SCHEMA


func _manifest_industry_revision(raw_manifest) -> int:
	return ExecutionContract._manifest_industry_revision(raw_manifest)


func _running_execution_contract(host = null) -> int:
	return ExecutionContract._running_execution_contract(self, host)


func _contract_from_report(report) -> int:
	return ExecutionContract._contract_from_report(self, report)


func _contract_value(value) -> int:
	return ExecutionContract._contract_value(value)


static func _manifest_entry_for(raw_manifest, provider_id: String) -> Dictionary:
	return ExecutionContract._manifest_entry_for(raw_manifest, provider_id)


static func _pkid_state_present(sections) -> bool:
	return ExecutionContract._pkid_state_present(sections)


func _execution_contract_verdict(raw_manifest, running: int,
		state_present: bool) -> Dictionary:
	return ExecutionContract._execution_contract_verdict(self, raw_manifest, running, state_present)


func _contract_verdict(ok: bool, detail: String, running: int, saved: int,
		deferred: bool) -> Dictionary:
	return ExecutionContract._contract_verdict(self, ok, detail, running, saved, deferred)


func _contract_verdict_message(detail: String, running: int, saved: int) -> String:
	return ExecutionContract._contract_verdict_message(detail, running, saved)


func _running_economy_catalog_hash(host = null) -> int:
	return ExecutionContract._running_economy_catalog_hash(self, host)


func _running_easter_egg_economy_catalog_hash(host = null) -> int:
	return ExecutionContract._running_easter_egg_economy_catalog_hash(self, host)


func _economy_catalog_verdict(raw_manifest, running: int,
		require_stamped: bool = false, allow_easter_egg_variant: bool = false) -> Dictionary:
	return ExecutionContract._economy_catalog_verdict(self, raw_manifest, running,
		require_stamped, allow_easter_egg_variant)


func _capture_native_runtime_bundle(generation: int = -1) -> Dictionary:
	return await BoundaryChecks.capture_native_runtime_bundle(self, _runtime_generation if generation < 0 else generation)


func _valid_native_runtime_bundle(bytes: PackedByteArray,
		polled: Dictionary = {}) -> bool:
	# PKSR v4 contains the immutable runtime envelope. The container section hash
	# is checked by SaveRepository; the header contract lives in PksrBundleHeader
	# so it stays next to the offsets it depends on.
	return PksrBundleHeaderScript.valid(bytes, polled)


func _profile_save_window(active: bool) -> void:
	if _runtime_host == null or _runtime_host.generator() == null:
		return
	var ext = _runtime_host.generator().get_data_core_world_ext()
	if ext != null:
		ext.profile_runtime_save_window(active)


func _restore_clock_mode(was_paused: bool, previous_speed: float, generation: int) -> void:
	if not _session_active(generation):
		return
	_profile_save_window(false)
	_runtime_host.end_state_capture()
	_world_clock.speed_multiplier = previous_speed
	_world_clock.pause(was_paused)


func _on_season_changed(season: int, generation: int = -1) -> void:
	if generation < 0:
		generation = _runtime_generation
	if not _session_active(generation):
		return
	var day := maxi(0, maxi(_world_clock._last_day, _world_clock.day_index()))
	var season_year := _world_clock.year_index_for_day(day)
	var season_key := season_year * 4 + clampi(season, 0, 3)
	if season_key <= 0 or season_key <= _last_autosave_season_key:
		return
	_last_autosave_season_key = season_key
	if not _autosave_enabled or _autosave_frequency != "season":
		# 禁用或非每季档期间仍推进季度标记：切回每季档后从下一个完整季度开始存档，
		# 而不是立刻补写当前季度。
		return
	# 跨年（season == 0）由 _on_year_changed 统一触发，避免同日双存并确保年度报告已就绪。
	if season == 0:
		return
	call_deferred("_autosave_season", season_year, season, season_key, generation)


func _autosave_season(year: int, season: int, season_key: int, generation: int) -> void:
	if not _session_active(generation):
		return
	if not _autosave_enabled or _autosave_frequency != "season":
		return
	var result := await request_autosave("year_%d_season_%d" % [year, season])
	if _session_active(generation) and not bool(result.get("ok", false)):
		_last_autosave_season_key = season_key - 1


func _on_year_changed(year: int, generation: int = -1) -> void:
	if generation < 0:
		generation = _runtime_generation
	if not _session_active(generation):
		return
	# Year 0 is the clock's initial publication, not a completed game year.
	if year <= 0 or year <= _last_autosave_year:
		return
	_last_autosave_year = year
	if not _autosave_enabled:
		# 禁用期间仍推进年份标记：重新启用后从下一个完整年份开始存档，
		# 而不是在开关切回的那一刻立刻补写一次。
		return
	var gs := get_node_or_null("/root/GameSettings")
	var interval: int = gs.autosave_year_interval(_autosave_frequency) if gs != null else 1
	if year % interval != 0:
		return
	call_deferred("_autosave_year", year, generation)


func _autosave_year(year: int, generation: int) -> void:
	if not _session_active(generation):
		return
	# The annual grant is part of this checkpoint, including an unread report.
	var deadline: int = Time.get_ticks_msec() + 30000
	while _session_active(generation) and _runtime_host.annual_reports_waiting_for_year(year):
		if Time.get_ticks_msec() >= deadline or _runtime_host.is_runtime_fault_paused():
			_last_autosave_year = year - 1
			return
		await get_tree().process_frame
	if not _session_active(generation):
		return
	var result := await request_autosave("year_%d" % year)
	if _session_active(generation) and not bool(result.get("ok", false)):
		# A busy boundary is retried on the next committed day through the player
		# host; the year marker prevents duplicate completed writes.
		_last_autosave_year = year - 1


static func _result(ok: bool, code: String, message: String) -> Dictionary:
	return ArchiveContract.result(ok, code, message)


func _clock_restored(year: int) -> void:
	_last_autosave_year = year
	if is_instance_valid(_world_clock):
		var day := maxi(0, maxi(_world_clock._last_day, _world_clock.day_index()))
		_last_autosave_season_key = _world_clock.year_index_for_day(day) * 4 \
			+ _world_clock.season_index_for_day(day)
	else:
		_last_autosave_season_key = year * 4

## Preserve the precise save-boundary condition for failure diagnostics.
static func _blocked_result(code: String, message: String, condition: String) -> Dictionary:
	return ArchiveContract.blocked_result(code, message, condition)

func _set_pending_view(view: Dictionary) -> void:
	_pending_view = view
