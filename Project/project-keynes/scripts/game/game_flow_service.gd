extends Node

signal request_changed(kind: String)
signal player_start_failed(result: Dictionary)

const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"
const PLAYER_GAME_SCENE := "res://scenes/player_game.tscn"
const TransitionFrames = preload("res://scripts/geography/loading_frame_gate.gd")
const NativeWorld = preload("res://scripts/data_core/native_world.gd")
const ResourceRequest = preload("res://scripts/game/loading_resource_request.gd")
const SessionDiagnosticsScript = preload("res://scripts/diagnostics/session_diagnostics.gd")

const WorldPack = preload("res://scripts/game/web_world_pack.gd")
const GraphicsQualitySettings = preload("res://scripts/game/graphics_quality_settings.gd")
var _world_pack := WorldPack.new()
var terrain_pack := WorldPack.new("terrain_materials")
var _pending_request: Dictionary = {}
var _session: Dictionary = {}
var _transition_id := 0
var _transition_active := false
var _transition_layer: CanvasLayer
var _quitting := false
var _transition_frames = TransitionFrames.new()


func _ready() -> void:
	get_tree().auto_accept_quit = false
	SessionDiagnosticsScript.begin_session()
	_world_pack.begin()
	_prefetch_terrain()
	# 最早能跑到的应用代码（autoload 先于主场景）。用它把「引擎/wasm 启动」与
	# 「菜单构建」分开：`boot` → `menu_ready` → `ready`（进世界）。
	WebTelemetry.emit("boot", {"engine_msec": Time.get_ticks_msec()})
	WebTelemetry.flush()
	# Opt in from a desktop command line or a dedicated mobile export preset.
	if get_tree().root.get_node("GameSettings").coast_pan_requested():
		var probe := load("res://scripts/diagnostics/coast_pan.gd") as GDScript
		get_tree().root.call_deferred("add_child", probe.new())

	_attach_headless_runner("PK_GAME_SAVE_ROUNDTRIP_TEST",
		"res://tests/game/game_save_roundtrip_test.gd")
	# 旧存档续跑：把别的构建写出的存档放进 PK_SAVE_DIR，在已运行的会话里换入，
	# 验证 CLM2/ECP2/ECP1 的旧布局仍可恢复。见 tests/game/legacy_save_continuation_test.gd。
	_attach_headless_runner("PK_LEGACY_SAVE_CONTINUITY",
		"res://tests/game/legacy_save_continuation_test.gd")
	# 存档回放复现入口。见 tests/headless_save_replay.gd 与
	# tools/runtime/Invoke-SaveReplay.ps1。
	_attach_headless_runner("PK_SAVE_REPLAY",
		"res://tests/game/headless_save_replay.gd")
	# 故障快照只读加载入口（--load-forensics），见 tests/game/headless_forensics_load.gd。
	_attach_headless_runner("PK_FORENSICS_LOAD",
		"res://tests/game/headless_forensics_load.gd")
	_attach_headless_runner("PK_FAMILY_PROBE",
		"res://tests/family/family_economy_probe.gd")
	_attach_headless_runner("PK_COLONIZATION_PROBE",
		"res://tests/country/colonization_probe.gd")
	# 新开局日历冻结的复现入口：走真实 begin_new_game + 泵帧，见
	# tests/probes/_tmp_autoplay.gd（PK_AUTOPLAY_PROBE=1）。
	_attach_headless_runner("PK_AUTOPLAY_PROBE",
		"res://tests/probes/_tmp_autoplay.gd")
	# 跨年（第二年 1 月 1 日）卡死复现入口：见 tests/probes/_tmp_year_rollover_probe.gd。
	_attach_headless_runner("PK_YEAR_ROLLOVER_PROBE",
		"res://tests/probes/_tmp_year_rollover_probe.gd")
	_attach_headless_runner("PK_CONSTRUCTION_PROBE",
		"res://tests/probes/_tmp_construction_probe.gd")


func _attach_headless_runner(env_name: String, script_path: String) -> void:
	if OS.get_environment(env_name) != "1":
		return
	var runner_script = load(script_path)
	if runner_script == null:
		push_error("[game-flow] headless runner missing: %s" % script_path)
		return
	get_tree().root.call_deferred("add_child", runner_script.new() as Node)


func begin_new_game(config: NewGameConfig) -> Dictionary:
	if _transition_active:
		return _result(false,"transition_pending","正在准备游戏。")
	if config == null:
		return _result(false, "new_game_config_missing", "缺少新游戏配置。")
	var validation := config.validate()
	if not bool(validation.get("ok", false)):
		return validation
	_pending_request = {
		"kind": "new_game",
		"config": config.to_dictionary(),
	}
	var cfg_dict: Dictionary = _pending_request["config"]
	var base_cfg: Dictionary = cfg_dict.get("base", {})
	SessionDiagnosticsScript.mark_creating_map("new_game", {
		"width": int(base_cfg.get("width", cfg_dict.get("width", 0))),
		"height": int(base_cfg.get("height", cfg_dict.get("height", 0))),
		"seed": int(base_cfg.get("seed", cfg_dict.get("seed", 0))),
	})
	request_changed.emit("new_game")
	var error := _queue_player_scene()
	if error != OK:
		_pending_request.clear()
		return _result(false, "scene_change_failed", "无法进入游戏场景。")
	return _result(true, "ok", "")


func begin_load_game(slot_id: String) -> Dictionary:
	if _transition_active:
		return _result(false,"transition_pending","正在准备游戏。")
	if slot_id not in ["manual_1", "manual_2", "manual_3", "autosave"]:
		return _result(false, "slot_invalid", "存档槽位无效。")
	_pending_request = {"kind": "load_game", "slot_id": slot_id}
	SessionDiagnosticsScript.mark_creating_map("load_game", {"slot_id": slot_id})
	request_changed.emit("load_game")
	var error := _queue_player_scene()
	if error != OK:
		_pending_request.clear()
		return _result(false, "scene_change_failed", "无法进入游戏场景。")
	return _result(true, "ok", "")


func peek_request() -> Dictionary:
	return _pending_request.duplicate(true)


func consume_request() -> Dictionary:
	var request := _pending_request.duplicate(true)
	_pending_request.clear()
	request_changed.emit("")
	return request


func set_session(context: Dictionary) -> void:
	_session = context.duplicate(true)


func session() -> Dictionary:
	return _session.duplicate(true)


func player_scene_transition_active() -> bool:
	return _transition_active


func report_player_start_failure(result: Dictionary) -> void:
	player_start_failed.emit(result)


func clear_session() -> void:
	_session.clear()


func return_to_main_menu() -> Dictionary:
	if _quitting:
		return _result(false, "application_closing", "游戏正在关闭。")
	_transition_id += 1
	_transition_frames.cancel()
	_transition_active = true
	if is_instance_valid(_transition_layer):
		_transition_layer.queue_free()
	_pending_request.clear()
	_session.clear()
	SessionDiagnosticsScript.mark_menu("return_to_menu")
	_finish_menu_transition.call_deferred(_transition_id)
	return {"ok": true, "code": "transition_accepted", "pending": true, "message": ""}


func _close_world_sessions() -> Dictionary:
	for host in get_tree().get_nodes_in_group(&"world_sessions"):
		if not is_instance_valid(host):
			continue
		var result: Dictionary = await host.close_world()
		if not bool(result.get("ok", false)):
			return result
	return {"ok": true}


func _finish_menu_transition(id: int) -> void:
	var closed := await _close_world_sessions()
	if id != _transition_id:
		return
	if not bool(closed.get("ok", false)):
		_transition_active = false
		push_error("[game-flow] world close failed: %s" % str(closed))
		return
	var error := get_tree().change_scene_to_file(MAIN_MENU_SCENE)
	_transition_active = false
	if error != OK:
		push_error("[game-flow] main menu transition failed: %s" % error)


func _prefetch_terrain() -> void:
	if terrain_pack.mounted:
		return
	var settings := get_tree().root.get_node("GameSettings")
	var graphics := GraphicsQualitySettings.resolve(settings.values(), DCFeatureFlags.is_limited_render_platform())
	if graphics.render_quality != "low":
		# This pack is optional. Mount it as soon as possible, without blocking
		# the transition on a slow connection or an offline cache miss.
		await terrain_pack.ensure(TransitionFrames.new(), func(): return not _quitting)


func _queue_player_scene() -> Error:
	var overlay_scene := load("res://scenes/ui/world_loading_overlay.tscn") as PackedScene
	if overlay_scene == null:
		return ERR_CANT_OPEN
	_prefetch_terrain()
	var request: ResourceRequest
	if _world_pack.mounted:
		request = ResourceRequest.new(PLAYER_GAME_SCENE, "PackedScene")
		if request.start_error != OK:
			return request.start_error
	_transition_active = true
	_transition_id += 1
	_transition_frames.cancel()
	_transition_frames = TransitionFrames.new()
	# Replace the previous failure panel only once the new request was accepted.
	# It lives on the root viewport and would otherwise outlive the menu scene.
	if is_instance_valid(_transition_layer):
		_transition_layer.queue_free()
	_transition_layer = CanvasLayer.new()
	_transition_layer.layer = 100
	# 先把 overlay 挂到（尚未入树的）CanvasLayer 上，再整体 deferred 入树。
	# 直接 `root.add_child()` 在"调用方正在 _ready 里建子节点"时会报
	# `Parent node is busy setting up children, add_child() failed`——自动测试/
	# 命令行开局正是从 main_menu._ready 直接调进来的，会因为这一行整局不启动
	# （表现为：只打了 autotest_start，之后什么都没有，停在菜单）。
	var overlay := overlay_scene.instantiate() as WorldLoadingOverlay
	_transition_layer.add_child(overlay)
	overlay.set_restoring(_pending_request.get("kind") == "load_game")
	overlay.show_message("正在创建世界")
	overlay.set_layout_state((_pending_request.get("config",{}) as Dictionary).get("base",{}))
	var id := _transition_id
	overlay.return_requested.connect(func() -> void:
		if id == _transition_id:
			return_to_main_menu())
	overlay.retry_requested.connect(func() -> void:
		if id == _transition_id and not _transition_active:
			_queue_player_scene())
	get_tree().root.add_child.call_deferred(_transition_layer)
	call_deferred("_finish_player_scene_transition",_transition_id,overlay,_transition_frames,request)
	return OK


func _finish_player_scene_transition(id: int, overlay: WorldLoadingOverlay, frames,
		request: ResourceRequest) -> void:
	await frames.next_frame()
	if id != _transition_id:
		if request != null:
			request.cancel_web()
		return
	SessionDiagnosticsScript.record_breadcrumb("transition_native_world_create")
	var ext: DCWorldExt = NativeWorld.create()
	if ClassDB.class_exists("DCWorldExt") and ext == null:
		if request != null:
			request.cancel_web()
		var native_error := NativeWorld.last_error()
		var missing: PackedStringArray = native_error.get("missing", PackedStringArray())
		var preview := PackedStringArray()
		for i in mini(missing.size(), 20):
			preview.append(String(missing[i]))
		var suffix := ", …" if missing.size() > preview.size() else ""
		# 标题行给玩家看，方法清单留在可复制的详情区与日志里。
		_fail_player_scene_transition(overlay, String(native_error.get("reason", "native_world_unavailable")),
			"游戏组件版本不匹配，无法启动。请更新或重新安装游戏。",
			"缺少 %d 个方法（%s%s）" % [missing.size(), ", ".join(preview), suffix])
		return
	SessionDiagnosticsScript.record_breadcrumb("transition_native_world_ready", {"has_ext": ext != null})
	var t_step := Time.get_ticks_msec()
	if request == null:
		overlay.show_message("正在加载地图美术资源")
		# Overlap prebaked catalog load (in boot PCK) with world_visuals.pck download.
		await LoadingCatalogCache.prepare(ext, frames)
		if id != _transition_id:
			return
		WebTelemetry.emit("transition_step", {"step": "catalogs_overlap", "dur": Time.get_ticks_msec() - t_step})
		t_step = Time.get_ticks_msec()
		var ready_pack := await _world_pack.ensure(frames, func(): return id == _transition_id)
		if id != _transition_id:
			return
		if not ready_pack:
			_fail_player_scene_transition(overlay, "world_pack_failed", "地图资源加载失败，请检查网络后重试。")
			return
		WebTelemetry.emit("transition_step", {"step": "world_pack_wait", "dur": Time.get_ticks_msec() - t_step})
		t_step = Time.get_ticks_msec()
		request = ResourceRequest.new(PLAYER_GAME_SCENE, "PackedScene")
		if request.start_error != OK:
			_fail_player_scene_transition(overlay, "player_scene_load_failed", "游戏场景载入失败。")
			return
		overlay.show_message("正在创建世界")
	overlay.set_progress("preparing", 0.02)
	while id == _transition_id and not request.finished:
		overlay.set_progress("preparing", lerpf(0.02, 0.15, request.progress))
		await frames.next_frame()
	if id != _transition_id:
		request.cancel_web()
		return
	var scene := request.result as PackedScene
	if scene == null:
		_fail_player_scene_transition(overlay, "player_scene_load_failed", "游戏场景载入失败。")
		return
	var scene_load_dur := Time.get_ticks_msec() - t_step
	WebTelemetry.emit("transition_step", {"step": "player_scene_load", "dur": scene_load_dur})
	SessionDiagnosticsScript.record_breadcrumb("transition_scene_loaded", {"dur_ms": scene_load_dur})
	t_step = Time.get_ticks_msec()
	overlay.set_progress("preparing", 0.15)
	await LoadingCatalogCache.prepare(ext, frames)
	if id!=_transition_id:return
	var catalogs_dur := Time.get_ticks_msec() - t_step
	WebTelemetry.emit("transition_step", {"step": "catalogs_ready", "dur": catalogs_dur})
	SessionDiagnosticsScript.record_breadcrumb("transition_catalogs_ready", {"dur_ms": catalogs_dur})
	t_step = Time.get_ticks_msec()
	if WebShaderWarmup.is_running():
		overlay.set_progress("正在准备地图着色器", 0.15)
		await WebShaderWarmup.await_ready(self)
		if id != _transition_id:
			return
		WebTelemetry.emit("transition_step", {"step": "shader_wait", "dur": Time.get_ticks_msec() - t_step})
		t_step = Time.get_ticks_msec()
	var closed := await _close_world_sessions()
	if id != _transition_id:
		return
	if not bool(closed.get("ok", false)):
		_fail_player_scene_transition(overlay, "previous_world_close_failed", "上一局游戏尚未关闭，请重试。", str(closed))
		return
	SessionDiagnosticsScript.record_breadcrumb("transition_scene_change_start")
	var error: Error
	if OS.has_feature("web"):
		error = await _install_web_player(scene, frames)
		if id != _transition_id or frames.canceled:
			return
	else:
		error = get_tree().change_scene_to_packed(scene)
	if error != OK:
		_fail_player_scene_transition(overlay, "scene_change_failed", "无法进入游戏场景。", error_string(error))
		return
	WebTelemetry.emit("transition_step", {"step": "scene_change", "dur": Time.get_ticks_msec() - t_step})
	await frames.next_frame()
	await frames.next_frame()
	if id != _transition_id:
		return
	if is_instance_valid(_transition_layer):
		_transition_layer.queue_free()
	_transition_active = false


func _install_web_player(scene: PackedScene, frames) -> Error:
	# Keep the loading screen on the old scene while constructing the player.
	# Inserting the full HUD in the same frame also runs all its ready handlers.
	var player := scene.instantiate()
	if player == null:
		return ERR_CANT_CREATE
	await frames.next_frame()
	if frames.canceled:
		player.free()
		return ERR_SKIP
	var error := get_tree().change_scene_to_node(player)
	if error != OK:
		player.free()
	return error


func _fail_player_scene_transition(overlay: WorldLoadingOverlay, code: String,
		message: String, detail: String = "") -> void:
	_transition_active = false
	overlay.show_failure_detailed(message, detail)
	var result := _result(false, code, message)
	result["detail"] = detail
	report_player_start_failure(result)


func quit_game() -> void:
	if _quitting:
		return
	_quitting = true
	_transition_id += 1
	_transition_frames.cancel()
	_transition_active = true
	var closed := await _close_world_sessions()
	if not bool(closed.get("ok", false)):
		_quitting = false
		_transition_active = false
		push_error("[game-flow] world close failed: %s" % str(closed))
		return
	SessionDiagnosticsScript.mark_exited_cleanly("quit_game")
	var save_service := get_node_or_null(^"/root/GameSave")
	if save_service != null:
		await save_service.wait_for_pending_io()
	await ResourceRequest.wait_for_pending(get_tree())
	get_tree().quit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_game()


static func _result(ok: bool, code: String, message: String) -> Dictionary:
	return {"ok": ok, "code": code, "message": message}
