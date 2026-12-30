extends Node2D
class_name PlayerGame

const MAIN_MENU_SCENE_PATH := "res://scenes/main_menu.tscn"
# Web 自动测试跟车节点（URL autotest=1 才启用）。preload 避免依赖 class_name 缓存。
const WebAutotestScript = preload("res://scripts/game/web_autotest.gd")
const GraphicsQualitySettings = preload("res://scripts/game/graphics_quality_settings.gd")
const SessionDiagnosticsScript = preload("res://scripts/diagnostics/session_diagnostics.gd")
const DawnChaptersScript = preload("res://scripts/game/dawn_chapters.gd")
const DawnChapterBootstrapScript = preload("res://scripts/game/dawn_chapter_bootstrap.gd")
const DEFAULT_DAY_NIGHT_ENABLED := true

# 桌面玩家场景默认高画质；mobile/web 由 GameSettings.render_quality 驱动
# 编译期 MOBILE_QUALITY_* + 运行期 visual_quality（auto→LOW）。
@export_range(0, 2, 1) var visual_quality: int = 2
@export_range(0, 2, 1) var mobile_quality_tier: int = 0
@export var perf_sampler_enabled: bool = false
# 正式玩家会话固定从昼夜循环开始；运行中仍可通过顶栏或 GM 面板切换。
# 不导出该字段，避免编辑器场景覆盖或热重载残值把新会话静默改成永昼。
var day_night_enabled: bool = DEFAULT_DAY_NIGHT_ENABLED

@onready var _renderer: HexRenderer = $"%WorldRoot/HexRenderer"
@onready var _camera: MapCamera = $MapCamera
@onready var _highlight: CellHighlight = $"%WorldRoot/CellHighlight"
@onready var _cell_highlight_set = $"%WorldRoot/CellHighlightSet"
## Peace-window overlays: candidate outline and the picked draft, separate sets
## so a cession pick never repaints the candidates behind it.
@onready var _peace_candidate_set = $"%WorldRoot/PeaceCandidateSet"
@onready var _peace_draft_set = $"%WorldRoot/PeaceDraftSet"
@onready var _map_overlay: DataOverlayLayer = $"%WorldRoot/DataOverlayLayer"
@onready var _district_hover_layer = $"%WorldRoot/DistrictHoverLayer"
@onready var _colonization_route: ColonizationRouteLayer = $"%WorldRoot/ColonizationRouteLayer"
@onready var _map_activity = $"%WorldRoot/MapActivityLayer"
@onready var _trade_activity = $"%WorldRoot/TradeActivityLayer"
@onready var _cell_situations = $UI/UIRoot/HUDLayer/CellSituationLayer
@onready var _decision_markers: DecisionMarkerLayer = $UI/UIRoot/HUDLayer/DecisionMarkerLayer
@onready var _world_clock: WorldClock = $WorldClock
@onready var _runtime_host: WorldRuntimeHost = $RuntimeHost
@onready var _ui_manager: GameUIManager = $UI
@onready var _player_controller = $PlayerController

## 本次场景的会话请求（new_game 或 load_game），供失败面板「重试」原样重放。
## 重试必须重建**同一个**会话：换成随机世界会把存档的 PKCN/领土恢复进另一张图。
var _session_request: Dictionary = {}


func _enter_tree() -> void:
	if OS.has_feature("web") and not is_node_ready():
		$"%WorldRoot/HexRenderer".defer_scene_setup = true


func _ready() -> void:
	if OS.has_feature("mobile"):
		PKLog.enabled = false
	# Web 自动测试：先挂跟车节点再配置运行时，这样连"会话配置失败"也能被超时抓到。
	_attach_web_autotest()
	var modals := _ui_manager.get_node("UIRoot/ModalLayer")
	var loading := modals.get_node("WorldLoadingOverlay") as WorldLoadingOverlay
	%WorldRoot.bind_loading_backdrop(loading, %EraIndicator)
	_ui_manager.annual_backdrop_ready.connect(%WorldRoot.register_backdrop)
	%WorldRoot.register_backdrop(modals.get_node_or_null("AnnualReportWorkspace/Desk"))
	$MapViewport.configure($MapOutput/MapImage, _camera)
	$SettlementLabelViewport.configure($MapViewport, $UI/UIRoot/HUDLayer/SettlementLabelImage)
	$SettlementLabelViewport.set_always_presenting(true)
	_runtime_host.set_settlement_label_present($SettlementLabelViewport)
	$MapViewport.map_view_drawn.connect(_player_controller.refresh_selected_map_view)
	var flow: Node = _game_flow()
	_session_request = flow.consume_request() if flow != null else {}
	if _session_request.is_empty():
		_session_request = {"kind": "new_game", "config": NewGameConfig.create_default().to_dictionary()}
	SessionDiagnosticsScript.record_breadcrumb("player_scene_ready", {
		"kind": String(_session_request.get("kind", "")),
	})
	# 先接手加载页和请求，入树与图层创建分帧时也不能把加载耗时计入首日天气。
	var clock_was_processing := _world_clock.is_processing()
	_world_clock.set_process(false)
	var frames = _runtime_host._session_frames
	if _renderer.defer_scene_setup:
		# configure() normally stops polling synchronously. Wait for the first
		# published world before starting runtime frame and heartbeat sampling.
		_runtime_host.set_process(false)
		if _session_request.get("kind") == "load_game":
			loading.set_restoring(true)
			loading.show_message("正在重开旧图")
		loading.set_layout_state(_session_request.get("config", {}).get("base", {}))
		await _renderer.finish_deferred_setup(frames)
		if frames.canceled or is_queued_for_deletion():
			return
	_configure_runtime()
	_connect_signals()
	loading.retry_requested.connect(_retry_session)
	loading.return_requested.connect(_return_from_loading_failure)
	if not _prepare_session(loading):
		_world_clock.set_process(clock_was_processing)
		return
	await frames.next_frame()
	await frames.next_frame()
	if frames.canceled or is_queued_for_deletion():
		return
	_world_clock.set_process(clock_was_processing)
	await _runtime_host.generate_world(-1, _ui_manager.map_safe_area())


func _prepare_session(loading: WorldLoadingOverlay) -> bool:
	var req_kind := String(_session_request.get("kind", ""))
	var configure_detail := {"kind": req_kind}
	if req_kind == "load_game":
		configure_detail["slot_id"] = String(_session_request.get("slot_id", ""))
	SessionDiagnosticsScript.record_breadcrumb("session_configure_start", configure_detail)
	var result := _runtime_host.configure_session(_session_request)
	if not bool(result.get("ok", false)):
		var flow: Node = _game_flow()
		if flow != null:
			flow.report_player_start_failure(result)
		WebAutotestScript.report_failure("session_config_failed", result)
		loading.show_failure_detailed(String(result.get("message", "会话初始化失败。")),
			String(result.get("code", "")))
		return false
	var session_base: Dictionary = _runtime_host.session_config().get("base", {})
	SessionDiagnosticsScript.record_breadcrumb("session_configure_done", {
		"kind": req_kind,
		"width": int(session_base.get("map_width", 0)),
		"height": int(session_base.get("map_height", 0)),
		"seed": int(session_base.get("initial_seed", 0)),
	})
	_push_visual_toggles()
	loading.set_restoring(req_kind == "load_game")
	_ui_manager.show_loading("正在生成世界...")
	loading.set_layout_state(session_base)
	return true


func _return_from_loading_failure() -> void:
	var flow: Node = _game_flow()
	if flow != null:
		flow.return_to_main_menu()
	else:
		get_tree().change_scene_to_file(MAIN_MENU_SCENE_PATH)


## Web 自动测试：见 scripts/game/web_autotest.gd。只在 URL 带 autotest=1 时挂节点，
## 普通会话零节点、零轮询（严格增量），也不改动任何既有信号连接。
func _attach_web_autotest() -> void:
	if not WebAutotestScript.enabled():
		return
	var soak := WebAutotestScript.new()
	soak.configure(_runtime_host, _world_clock)
	add_child(soak)


func _configure_runtime() -> void:
	_map_overlay.set_alpha(0.58)
	_renderer.cell_highlight = _highlight
	_runtime_host.configure(_renderer, _camera, _world_clock, _map_overlay)
	_ui_manager.publication_views = _runtime_host._presentation
	_ui_manager.set_diagnostics_source(_runtime_host)
	_ui_manager.bind_gm_sun_camera(_camera)
	_ui_manager.bind_player_camera(_camera)
	_player_controller.configure(_camera, _highlight, _runtime_host, _world_clock, _ui_manager)
	# 近景告警图标的点击拾取：军务档案/选格之前先让这一层拦一次（用户 11-23 接线）。
	_player_controller.set_cell_situation_picker(_cell_situations.pick_cell_at_screen)
	# 阶层不满按格推给近景告警层（用户 11-23 第二行接线）。
	_ui_manager.population_discontent_changed.connect(_cell_situations.set_population_discontent)
	# Injected after configure so the single-cell selection highlight and the
	# many-cell card overlay stay independent: selecting a hex must not wipe the
	# card's hits, and showing a card's hits must not move the selection.
	_player_controller.set_cell_highlight_set(_cell_highlight_set)
	_player_controller.set_peace_highlight_sets(_peace_candidate_set, _peace_draft_set)
	_ui_manager.set_colonization_route_layer(_colonization_route)
	if _district_hover_layer != null:
		_district_hover_layer.configure(get_viewport(), _camera, _ui_manager.map_safe_area, _map_overlay.get_mode)
		_ui_manager.set_district_hover_layer(_district_hover_layer)
	var save: Node = _game_save()
	if save != null:
		save.bind_runtime(_runtime_host, _world_clock, _player_controller)
	var era_session: Dictionary = _player_controller.register_era_session(save)
	if not bool(era_session.get("ok", false)):
		push_error("时代会话初始化失败：%s" % era_session.get("code", "module_invalid"))


func _connect_signals() -> void:
	_runtime_host.map_fields_received.connect($MapViewport.receive_day)
	_runtime_host.map_texture_published.connect($MapViewport.stage_map)
	_runtime_host.presentation_reset.connect($MapViewport.reset)
	_runtime_host.world_ready.connect(_on_world_ready)
	_runtime_host.world_generation_failed.connect(_on_world_generation_failed)
	_runtime_host.generation_progress.connect(_ui_manager.set_generation_progress)
	_runtime_host.gm_toggle_changed.connect(_on_gm_runtime_toggle_changed)
	_runtime_host.player_confirmation_updated.connect(_on_player_confirmation_updated)
	_player_controller.selection_changed.connect(_runtime_host.set_selected_cell)
	_player_controller.regeneration_requested.connect(_regenerate_world)
	_ui_manager.fit_requested.connect(_on_fit_requested)
	_ui_manager.regenerate_requested.connect(_on_regenerate_requested)
	_ui_manager.day_night_toggled.connect(_on_day_night_toggled)
	_ui_manager.map_overlay_requested.connect(_runtime_host.set_map_overlay)
	_ui_manager.map_overlay_cleared.connect(_runtime_host.clear_map_overlay)
	_ui_manager.return_main_menu_requested.connect(_request_return_main_menu)
	_ui_manager.exit_game_requested.connect(_request_exit_game)
	var settings: Node = _game_settings()
	if settings != null:
		settings.follow_map_camera(_camera, _world_clock)
		if not settings.settings_changed.is_connected(_on_settings_changed):
			settings.settings_changed.connect(_on_settings_changed)


func _on_world_ready(
		map: MapData,
		world_data: WorldData,
		generator: MapGenerator,
		view_adapter: DCViewAdapter
) -> void:
	if (OS.get_environment("PK_DEMO_CAPTURE").strip_edges() == "1"
			or OS.get_cmdline_args().has("--demo-capture")) \
			and ResourceLoader.exists("res://scripts/tools/demo_capture.gd"):
		var demo_script = load("res://scripts/tools/demo_capture.gd")
		if demo_script != null:
			var demo_capture: Node = demo_script.new()
			demo_capture.configure(self)
			add_child(demo_capture)
	var ready_t0 := Time.get_ticks_usec()
	$MapViewport.bind_map(map, maxi(0, _runtime_host.received_worker_day()))
	_player_controller.refresh_country_binding()
	_player_controller.clear_selection()
	_map_activity.configure(map, _camera, _runtime_host, _player_controller,
		generator.get_economy_facade(), _world_clock, _colonization_route,
		_renderer.country_border_layer())
	_trade_activity.configure(map, _camera, _runtime_host, _player_controller,
		generator.get_economy_facade(), _world_clock)
	_trade_activity.set_quality(visual_quality)
	# ---- Military layers
	# Manager lives on RuntimeHost (created at renderer bind); it needs the
	# world/map/camera/clock, which are all valid only here.
	if _runtime_host.military_map_layers != null:
		_runtime_host.military_map_layers.configure(map, world_data, _camera,
			_world_clock, _runtime_host)
		_ui_manager._sync_military_map_toolbar()
	_cell_situations.configure(map, _camera, _runtime_host,
		generator.get_economy_facade(), view_adapter)
	_decision_markers.bind_session(map, _camera, _runtime_host, _player_controller, _ui_manager)
	_renderer.configure_trade_visuals(_trade_activity, world_data)
	if _runtime_host.military_map_layers != null \
			and _runtime_host.military_map_layers.token_layer != null:
		_renderer.configure_military_visuals(
			_runtime_host.military_map_layers.token_layer,
			_runtime_host.military_map_layers.convoy_layer)
	_ui_manager.set_world_context(
		map, generator, view_adapter, _world_clock,
		_runtime_host.sea_level, _runtime_host.hex_size)
	if _district_hover_layer != null:
		var sr: Dictionary = generator.gameplay_start_report() if generator != null and generator.has_method("gameplay_start_report") else {}
		var sc := int(sr.get("cell", -1)) if bool(sr.get("ok", false)) else -1
		var p_slot := int(map.country_slot_arr[sc]) if (sc >= 0 and sc < map.country_slot_arr.size()) else -1
		_district_hover_layer.bind_world(map, generator.get_country_facade(), _world_clock,
			_runtime_host.hex_size, _map_overlay._wrap_period_x, p_slot)
	_ui_manager.set_world_summary(map.width, map.height, map.cell_count(), _runtime_host.last_seed())
	print("[player-ready-step] UI context %.1fms" % [float(Time.get_ticks_usec()-ready_t0)/1000.0])
	SessionDiagnosticsScript.record_breadcrumb("ui_context_ready", {
		"map_covered": %WorldRoot.covered_by_ui(), "visual_quality": visual_quality,
	})
	var frames = _runtime_host._session_frames
	await frames.next_frame()
	if frames.canceled:
		return
	_player_controller.sync_ui()
	var start_report: Dictionary = generator.gameplay_start_report() \
		if generator != null and generator.has_method("gameplay_start_report") else {}
	if bool(start_report.get("ok", false)):
		if not _runtime_host.is_loading_session():
			var start_cell := map.cell_at(int(start_report.get("cell", -1)))
			if start_cell != null:
				await frames.next_frame()
				if frames.canceled:
					return
				var select_t0 := Time.get_ticks_usec()
				_player_controller.select_cell(start_cell)
				print("[player-ready-step] select %.1fms" % [float(Time.get_ticks_usec()-select_t0)/1000.0])
		var flow: Node = _game_flow()
		if flow != null and not _runtime_host.is_loading_session():
			flow.set_session({
				"new_game_config": _runtime_host.session_config(),
				"player_country_id": "country.player",
				"player_country_handle": _player_controller.get_player_country_handle(),
				"start_cell": int(start_report.get("cell", -1)),
				"precious_resource": String(start_report.get("precious_resource", "")),
			})
	elif not _runtime_host.is_loading_session():
		var flow: Node = _game_flow()
		if flow != null:
			flow.report_player_start_failure({"ok": false, "code": "player_start_result_missing"})
	var save: Node = _game_save()
	if save != null:
		save.apply_pending_view(map)
	var guide_home := int(start_report.get("cell", _player_controller.clan_guide.home))
	if guide_home >= 0 and guide_home < map.cell_count():
		var book = preload("res://scenes/ui/clan_guide_book.tscn").instantiate()
		book.attach(_ui_manager, _player_controller, guide_home)
		var session_base: Dictionary = _runtime_host.session_config().get("base", {})
		var dawn_start_chapter := DawnChaptersScript.start_chapter(session_base)
		if not _runtime_host.is_loading_session() and DawnChaptersScript.is_dawn(session_base) and dawn_start_chapter > 0:
			await DawnChapterBootstrapScript.prepare(
				self, _runtime_host, _player_controller, _world_clock, _ui_manager, dawn_start_chapter)
			if frames.canceled:
				return

	_ui_manager.hide_loading()
	SessionDiagnosticsScript.record_breadcrumb("world_ready", {
		"cells": map.cell_count() if map != null else 0,
	})
	if DisplayServer.get_name() == "headless":
		SessionDiagnosticsScript.mark_running("world_ready_headless")


func _on_world_generation_failed(reason: String) -> void:
	# autotest 会话：把生成失败原因码立刻推进事件流（非 autotest 时是 no-op）。
	# 结构化的 stage/reason 由 host 挂在 last_world_generation_error 上，一并上报。
	var host_error: Dictionary = _runtime_host.last_world_generation_error \
		if _runtime_host != null else {}
	SessionDiagnosticsScript.mark_menu("world_generation_failed", {
		"stage": String(host_error.get("stage", "")),
		"reason": String(host_error.get("reason", "")),
	})
	WebAutotestScript.report_failure("world_generation_failed", {
		"message": reason,
		"stage": String(host_error.get("stage", "")),
		"reason": String(host_error.get("reason", "")),
	})
	# 失败面板升级：摘要（一行中文）+ 可滚动/可全选的完整详情 + "复制详情" + 落盘。
	var overlay := _ui_manager.get_node("UIRoot/ModalLayer/WorldLoadingOverlay") as WorldLoadingOverlay
	if overlay == null:
		return
	var detail := _runtime_host.last_world_generation_error_text() \
		if _runtime_host != null else ""
	overlay.show_failure_detailed(reason, detail)


func _on_fit_requested() -> void:
	_runtime_host.fit_camera(_ui_manager.map_safe_area())


func _on_regenerate_requested() -> void:
	_regenerate_world()


## 失败面板「重试」：**原样重放本场景的会话请求**，绝不另生成一张世界。
##
## 旧实现直接 `generate_world(0)`，那条路径把 0 解析成随机 seed（map_generator.gd
## generate()），却不重新 `configure_session`、也不清 `_pending_load_bundle`：
## 读档失败后点重试 = 把存档的 PKCN/领土恢复进一张随机世界，视野收尾必然报
## 「读档后无法绑定玩家国家，视野不可解算」（同版本、稳定复现）。
func _retry_session() -> void:
	_player_controller.clear_selection()
	_ui_manager.show_loading("正在重试...")
	await get_tree().process_frame
	var loading := _ui_manager.get_node("UIRoot/ModalLayer/WorldLoadingOverlay") as WorldLoadingOverlay
	if not _prepare_session(loading):
		return
	await get_tree().process_frame
	await get_tree().process_frame
	await _runtime_host.generate_world(-1, _ui_manager.map_safe_area())


## 调试入口：重掷一张新世界（失败面板的重试不走这里）。
##
## 必须先把新 seed 写进会话 config 再生成，否则「存档记录的 seed」无法复现
## 「实际生成的世界」，下次读档会在 start_cell_drift 处必然失败。
func _regenerate_world() -> void:
	# 重生成期间保留全局音乐，世界就绪后由 PlayerController 同步时代。
	_player_controller.clear_selection()
	_ui_manager.show_loading("正在重生成世界...")
	await get_tree().process_frame
	var config: Dictionary = _runtime_host.session_config().duplicate(true)
	if config.is_empty():
		config = NewGameConfig.create_default().to_dictionary()
	var base = config.get("base", {})
	if base is Dictionary:
		# 显式掷一个新的非零 seed 并写进 config。不能用 0：NewGameConfig.validate()
		# 要求 1..MAX_SEED，生成期的「0=随机」（cfg.seed != 0 else randi()）只适用
		# 于绕过 validate 的开发生成路径。
		(base as Dictionary)["initial_seed"] = NewGameConfig.random_seed()
	var rerolled_request := {"kind": "new_game", "config": config}
	var prepared: Dictionary = _runtime_host.configure_session(rerolled_request)
	if not bool(prepared.get("ok", false)):
		_ui_manager.show_loading(String(prepared.get("message", "会话初始化失败。")))
		return
	_session_request = rerolled_request.duplicate(true)
	await get_tree().process_frame
	await _runtime_host.generate_world(-1, _ui_manager.map_safe_area())


func _on_day_night_toggled(enabled: bool) -> void:
	day_night_enabled = enabled
	_runtime_host.set_day_night_enabled(enabled)
	_ui_manager.set_day_night_enabled(enabled)


func _on_gm_runtime_toggle_changed(toggle_id: String, enabled: bool) -> void:
	if toggle_id == "simulation.paused":
		_player_controller.sync_ui()
	elif toggle_id == "visual.day_night":
		day_night_enabled = enabled


func _on_player_confirmation_updated(view: Dictionary) -> void:
	if _ui_manager != null:
		# Required responses still need a visible surface while GM hides the HUD.
		_ui_manager.set_era_ceremony_suppressed(
			bool(view.hide_popups) or bool(view.get("suppress_event_popups", false)))
		_ui_manager.set_all_ui_suppressed(bool(view.hide_popups) and String(view.reason).is_empty())


func _unhandled_key_input(event: InputEvent) -> void:
	# Compatibility entry point for existing smoke tests and embedded tools.
	# Production input is received by PlayerController directly.
	_player_controller.handle_input(event)


func _request_return_main_menu() -> void:
	var save: Node = _game_save()
	var result: Dictionary = await save.request_autosave("return_to_main_menu") \
		if save != null else {"ok": false, "message": "存档服务尚未就绪。"}
	if bool(result.get("ok", false)):
		var flow: Node = _game_flow()
		if flow != null:
			flow.return_to_main_menu()
	else:
		_ui_manager.show_exit_save_failure("menu", result)


func _request_exit_game() -> void:
	var save: Node = _game_save()
	var result: Dictionary = await save.request_autosave("exit") \
		if save != null else {"ok": false, "message": "存档服务尚未就绪。"}
	if bool(result.get("ok", false)):
		var flow: Node = _game_flow()
		if flow != null:
			flow.quit_game()
	else:
		_ui_manager.show_exit_save_failure("exit", result)


func _push_visual_toggles() -> void:
	if _renderer == null:
		return
	var settings: Node = _game_settings()
	var quality_values: Dictionary = settings.values() if settings != null else {}
	var quality_setting := String(quality_values.get("render_quality", "auto"))
	var mobile := OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios") \
		or DCFeatureFlags.is_mobile_web()
	var graphics := GraphicsQualitySettings.resolve(quality_values, mobile)
	# 默认触摸档保留 2x 抗锯齿来抑制地图边缘闪烁；显式低档关闭额外采样。
	var msaa := msaa_for_quality(quality_setting, _touch_profile())
	var viewport := get_viewport()
	if viewport != null:
		viewport.msaa_2d = msaa
	visual_quality = _resolved_visual_quality(quality_setting)
	# mobile/web：编译期 MOBILE_QUALITY_* 档必须在 set_visual_quality 之前推送。
	if DCFeatureFlags.uses_shader_quality_tier() and _renderer.has_method("set_mobile_quality_tier"):
		_renderer.set_mobile_quality_tier(_shader_quality_define_from_setting(quality_setting))
	if _renderer.has_method("set_visual_quality"):
		_renderer.set_visual_quality(visual_quality)
	# [terrain-materials-runtime 2026-11-25] 地面材质贴图采样从 visual_quality 上拆开：
	# web 中画质关掉材质 tile 采样而 vq 仍为 1（USE_PBR_BRDF / USE_LINEAR_LIGHTING /
	# USE_FILMIC_TONEMAP 全部保留）；桌面全档、Web 低/高画质行为不变。
	if _renderer.has_method("set_terrain_materials_enabled"):
		_renderer.set_terrain_materials_enabled(_resolved_terrain_materials(quality_setting))
	_renderer.set_graphics_details(graphics)
	$MapViewport.apply_render_scale(_renderer, int(graphics["map_render_scale"]), mobile, msaa)
	if _trade_activity != null:
		_trade_activity.set_quality(visual_quality)
	if _renderer.has_method("set_perf_sampler_enabled"):
		_renderer.set_perf_sampler_enabled(perf_sampler_enabled)
	_runtime_host.set_day_night_enabled(day_night_enabled)
	_ui_manager.set_day_night_enabled(day_night_enabled)
	_apply_render_debug_overrides()
	$MapViewport.set_bloom_quality(visual_quality, mobile, DCFeatureFlags.is_web())


## [render-qa 2026-11-02] 画质特性二分的临时开关（QA 专用，只在 user://pk_debug.cfg
## 存在时生效，正常玩家没有这个文件 ⇒ 完全 no-op）。
##
##   [render]
##   visual_quality = 0|1|2   # 覆盖 PBR/线性光照/ACES 这些运行期档位
##   hide = "vegetation,maximpostor,fog,weather"   # vegetation 排除整组植被，其余按节点名子串匹配
##
## 用途：不重新导出就能在真机上逐项关掉渲染层量 fps，定位 LOW→MID 的台阶在哪。
func _apply_render_debug_overrides() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://pk_debug.cfg") != OK:
		return
	if cfg.has_section_key("render", "tier_override"):
		# 把编译期档位强制成 LOW/MID/HIGH，用来分离"编译期 #define 开销"和
		# "运行期 uniform 开销"：设置仍按玩家档位，只有 shader 前缀被改写。
		var tier_name := String(cfg.get_value("render", "tier_override")).strip_edges()
		if tier_name != "" and _renderer.has_method("set_mobile_quality_tier"):
			_renderer.set_mobile_quality_tier(tier_name)
	if cfg.has_section_key("render", "visual_quality"):
		var forced := int(cfg.get_value("render", "visual_quality"))
		if forced >= 0 and forced <= 2 and forced != visual_quality:
			visual_quality = forced
			if _renderer.has_method("set_visual_quality"):
				_renderer.set_visual_quality(forced)
			if _trade_activity != null:
				_trade_activity.set_quality(forced)
	if cfg.has_section_key("render", "terrain_cell_field"):
		_renderer.terrain_cell_field_enabled = bool(cfg.get_value("render", "terrain_cell_field"))
	if cfg.has_section_key("render", "split_land_water"):
		_renderer.split_land_water_passes = bool(cfg.get_value("render", "split_land_water"))
	var needles := DCFeatureFlags.render_debug_hidden_layers(cfg)
	if not needles.is_empty():
		_set_layers_hidden(_renderer, needles)


func _set_layers_hidden(root: Node, needles: PackedStringArray) -> void:
	if root == null:
		return
	for child in root.get_children():
		# 植被由 HexRenderer 直接调用和排队，在创建时按同一配置排除。
		if child is ShrubLayer or child is VegetationFamilyLayer:
			continue
		if DCFeatureFlags.render_debug_hides_layer(child.name, needles):
			var item := child as CanvasItem
			if item != null:
				item.visible = false
			# 只设 visible=false 不会停掉 _process：层的实例更新（每帧重算
			# MultiMesh 变换/预算）照跑。二分"CPU 侧层开销"时必须一起停。
			child.set_process(false)
			child.set_physics_process(false)
			continue
		_set_layers_hidden(child, needles)
	var weather_layer := _renderer.get_node_or_null("WeatherLayer")
	if weather_layer != null and weather_layer.has_method("set_visual_quality"):
		weather_layer.set_visual_quality(visual_quality)


func _on_settings_changed(_settings: Dictionary) -> void:
	_push_visual_toggles()


func _resolved_visual_quality(quality: String) -> int:
	match quality:
		"low":
			return 0
		"medium":
			return 1
		"high":
			return 2
		_:
			# auto：原生移动端与移动浏览器默认 LOW；桌面与 PC-Web 默认 HIGH。
			return 0 if DCFeatureFlags.is_limited_render_platform() else 2


## [terrain-materials-runtime 2026-11-25] 档位 → 是否允许采样地面材质贴图
## （terrain_material_tex 的 4 层 biome tile + layer4 micro）。
## 只在移动浏览器中画质翻 false；桌面与 PC-Web 中画质继续返回 true。
## 验证走 GM diagnostics.terrain_materials（world_runtime_gm_adapter_part1.gd:610-612）。
func _resolved_terrain_materials(quality: String) -> bool:
	return not (quality == "medium" and DCFeatureFlags.is_mobile_web())


static func msaa_for_quality(_quality: String, _touch: bool) -> Viewport.MSAA:
	return Viewport.MSAA_DISABLED


func _mobile_quality_tier_to_define(tier: int) -> String:
	match tier:
		0:
			return "MOBILE_QUALITY_LOW"
		1:
			return "MOBILE_QUALITY_MID"
		2:
			return "MOBILE_QUALITY_HIGH"
		_:
			return "MOBILE_QUALITY_MID"


func _shader_quality_define_from_setting(quality: String) -> String:
	# Web 编译期宏与菜单预热对齐，运行期通过 visual_quality 选择光照与植被细节。
	if OS.has_feature("web"):
		return "MOBILE_QUALITY_LOW"
	# 原生移动端的光照和水面细节由宏裁剪，显式中/高档需要切换程序。
	var tier_override := OS.get_environment("PK_MOBILE_SHADER_TIER").strip_edges()
	if tier_override == "":
		var debug_cfg := ConfigFile.new()
		if debug_cfg.load("user://pk_debug.cfg") == OK:
			tier_override = String(debug_cfg.get_value("render", "mobile_shader_tier", "")).strip_edges()
	if tier_override != "":
		return tier_override
	match quality:
		"medium":
			return "MOBILE_QUALITY_MID"
		"high":
			return "MOBILE_QUALITY_HIGH"
		_:
			return "MOBILE_QUALITY_LOW"


func _game_flow() -> Node:
	return get_node_or_null("/root/GameFlow")


func _game_save() -> Node:
	return get_node_or_null("/root/GameSave")


func _game_settings() -> Node:
	return get_node_or_null("/root/GameSettings")


## ─── 运行时哨兵（安卓"卡死"取证）──────────────────────────────────────
## 玩家只看到"卡死"，日志里却什么都没有。这两行用最小成本把三种情况分开：
##   [heartbeat] 正常刷新 → 主线程活着，看 day 是否前进判断仿真是否在跑；
##   [stall]     单帧 ≥2s → 主线程被阻塞（渲染/原生调用），frame_ms 就是阻塞时长；
##   两者都没有        → 主线程被彻底卡死（死循环/死锁），最后一条日志就是现场。
const SENTINEL_HEARTBEAT_MS := 5000
const SENTINEL_STALL_MS := 2000
var _sentinel_started_ms := 0
var _sentinel_last_ms := 0
var _sentinel_frames := 0
var _sentinel_stall_count := 0
## 调试截图：`PK_SCREENSHOT_AFTER_MS=15000` 时在进入世界 15 秒后存一张 PNG 到 user://，
## 用于在没有真机/远控的环境里核对"游戏内 HUD 在手机尺寸下长什么样"。正式包不受影响。
var _sentinel_shot_times: Array[int] = []
var _sentinel_shot_done := false
## PK_UI_SHOT_PANEL 的一次性状态（见 _process 里的 ui-shot-panel 段）。
var _ui_shot_panel_done := false
var _ui_shot_panel_opened := false
var _ui_shot_panel_ms := 0


func _process(delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _sentinel_started_ms == 0:
		_sentinel_started_ms = now
		_sentinel_last_ms = now
		# 支持逗号列表：PK_SCREENSHOT_AFTER_MS="12000,45000" 会在两个时间点各存一张。
		var shot_env := OS.get_environment("PK_SCREENSHOT_AFTER_MS").strip_edges()
		if not shot_env.is_empty():
			for part in shot_env.split(","):
				var ms := int(part.strip_edges().to_int())
				if ms > 0:
					_sentinel_shot_times.append(ms)
			_sentinel_shot_times.sort()
	while not _sentinel_shot_times.is_empty() \
			and now - _sentinel_started_ms >= _sentinel_shot_times[0]:
		var shot_ms: int = _sentinel_shot_times.pop_front()
		_capture_debug_screenshot(shot_ms)
	# [ui-shot-panel 2026-11-02] 无真机也能核对"某个面板在手机尺寸下长什么样"：
	#   PK_UI_SHOT_PANEL=gm | country | country:economy
	#   PK_UI_SHOT_DELAY_MS=18000   （进入世界后多久打开面板并截图，默认 18 秒）
	# 打开面板后等一帧再截，避免截到布局还没结算的中间态。正式包不设这些变量 ⇒ 不生效。
	if not _ui_shot_panel_done:
		var panel_spec := OS.get_environment("PK_UI_SHOT_PANEL").strip_edges()
		if not panel_spec.is_empty():
			var delay_ms := int(OS.get_environment("PK_UI_SHOT_DELAY_MS").strip_edges().to_int())
			if delay_ms <= 0:
				delay_ms = 18000
			if _ui_shot_panel_opened:
				if now - _ui_shot_panel_ms >= 250:
					_capture_debug_screenshot(-1, "panel_%s" % panel_spec.replace(":", "_"))
					_ui_shot_panel_done = true
			elif now - _sentinel_started_ms >= delay_ms and _ui_manager != null:
				_ui_shot_panel_opened = true
				_ui_shot_panel_ms = now
				if panel_spec == "gm":
					_ui_manager.toggle_gm_panel()
				elif panel_spec.begins_with("country"):
					var chapter := panel_spec.get_slice(":", 1) if panel_spec.contains(":") else ""
					_ui_manager.open_country_section("economy", chapter)
				else:
					# 其它国家事务页签：PK_UI_SHOT_PANEL=technology | military | economy …
					_ui_manager.open_country_section(panel_spec, "")
				print("[ui-shot] opened panel=%s" % panel_spec)
	_sentinel_frames += 1
	var frame_ms := int(round(delta * 1000.0))
	if frame_ms >= SENTINEL_STALL_MS:
		_sentinel_stall_count += 1
		print("[stall] frame_ms=%d day=%s speed=%.2f stalls=%d" % [
			frame_ms, str(_current_day()), _current_speed(), _sentinel_stall_count])
	var elapsed := now - _sentinel_last_ms
	if elapsed < SENTINEL_HEARTBEAT_MS:
		return
	var fps := float(_sentinel_frames) * 1000.0 / maxf(float(elapsed), 1.0)
	var eco := _economy_probe()
	var clock_paused := _world_clock.paused if _world_clock != null else true
	var confirm_reason := ""
	if _runtime_host != null and _runtime_host.has_method("player_confirmation_view"):
		confirm_reason = String(_runtime_host.player_confirmation_view().get("reason", ""))
	var mem_suffix := SessionDiagnosticsScript.format_heartbeat_memory_suffix(
		SessionDiagnosticsScript.collect_runtime_memory_summary()
	)
	var mem_part := "" if mem_suffix.is_empty() else (" " + mem_suffix)
	print("[heartbeat] day=%s speed=%.2f paused=%s confirm=%s fps=%.1f stalls=%d scale=%.3f eco_day=%s graph=%s window=%dx%d%s" % [
		str(_current_day()), _current_speed(), str(clock_paused), confirm_reason, fps, _sentinel_stall_count,
		_ui_scale(), str(eco["eco_day"]), str(eco["graph"]),
		DisplayServer.window_get_size().x, DisplayServer.window_get_size().y, mem_part])
	if not clock_paused and _current_speed() > 0.0:
		_print_runtime_day_probe(int(_current_day()), confirm_reason)
	# 主线程在跑、日期在涨、经济日结却停住 → 这是"经济不动"的唯一可判定信号。
	# 连续 3 天不推进就打一行，日志里一眼能看到卡在哪一侧。
	var day := int(_current_day())
	if day > 3 and not bool(eco.get("stale", false)) and int(eco["eco_day"]) >= 0 and day - int(eco["eco_day"]) > 3:
		# 新增的 6 项全部来自同一次 report()（每 5 秒一次，绝不进每帧）。
		# 值域出处：gdext/src/economy_runtime_diagnostics.cpp:1498-1519（epoch_active/
		# sample_day/last_committed_day/stage）、:2371（newest_state_day）、
		# :3069-3070（fatal/fatal_reason）、:3180（market_runtime_mode）。
		# 判「should_run 静默返回 false」只看这一组：
		#   fatal=false + epoch_active=false + last_committed_day < day → 经济没被排上。
		#   market_runtime_mode != ACTIVE 或 last_committed_day >= day 时直接坐实。
		print("[economy-stall] day=%d eco_day=%d graph=%s paused=%s speed=%.2f fatal=%s fatal_reason=%s stage=%s epoch_active=%s sample_day=%d last_committed_day=%d market_runtime_mode=%s" % [
			day, int(eco["eco_day"]), str(eco["graph"]),
			str(_world_clock.paused if _world_clock != null else true), _current_speed(),
			str(eco["fatal"]), str(eco["fatal_reason"]), str(eco["stage"]),
			str(eco["epoch_active"]), int(eco["sample_day"]),
			int(eco["last_committed_day"]), str(eco["market_runtime_mode"])])
	_sentinel_last_ms = now
	_sentinel_frames = 0


var _probe_missing_noted := false


## 某一步已经停了 2 秒以上就打一行。年报/叙事这种界面上已经写明的确认不再重复。
func _print_runtime_day_probe(day: int, confirm_reason: String) -> void:
	if _runtime_host == null or not _runtime_host.has_method("get_generator"):
		return
	var generator = _runtime_host.get_generator()
	if generator == null or not generator.has_method("get_data_core_world_ext"):
		return
	var ext = generator.get_data_core_world_ext()
	if ext == null or not ext.has_method("runtime_day_probe"):
		if not _probe_missing_noted:
			_probe_missing_noted = true
			print("[day-probe] runtime_day_probe missing")
		return
	var probe: Dictionary = ext.runtime_day_probe()
	var age := int(probe.get("age_ms", 0))
	if age < 2000:
		return
	var phase := str(probe.get("phase", ""))
	if phase == "player_wait" and not confirm_reason.is_empty():
		return
	print("[day-probe] day=%d phase=%s domain=%s held_ms=%d stall=0x%x missing=0x%x econ_day=%d econ=%s/%s econ_ms=%d confirm=%s" % [
		day, phase, str(probe.get("domain", "")), age,
		int(probe.get("stall_mask", 0)), int(probe.get("missing_mask", 0)),
		int(probe.get("econ_day", -1)), str(probe.get("econ_stage", "")),
		str(probe.get("econ_substage", "")), int(probe.get("econ_age_ms", 0)),
		confirm_reason])


## 经济日结水位 + 原生图是否在跑。失败时返回 -1 / false，绝不抛错（哨兵不能拖垮主循环）。
func _economy_probe() -> Dictionary:
	# 冻结定案用的标量。除 newest_state_day 外全是 report() 里现成的字段，与 eco_day
	# 同一个字典取，不额外付第二次跨语言搬运。只在心跳（SENTINEL_HEARTBEAT_MS=5s）
	# 里调，绝不进每帧。默认值保证宿主缺失时下面那行 print 不炸。
	var out := {"eco_day": -1, "graph": false, "fatal": false,
		"fatal_reason": "", "stage": "?", "epoch_active": false,
		"sample_day": -1, "last_committed_day": -1,
		"market_runtime_mode": "?", "stale": false}
	if _runtime_host == null or not _runtime_host.has_method("get_generator"):
		return out
	var generator = _runtime_host.get_generator()
	if generator == null:
		return out
	if generator.has_method("runtime_graph_active"):
		out["graph"] = bool(generator.runtime_graph_active())
	if generator.has_method("get_economy_facade"):
		var facade = generator.get_economy_facade()
		if facade != null and facade.has_method("report"):
			var report: Dictionary = facade.report()
			var pending := bool(report.get("report_boundary_pending", false))
			var audit_day := int(report.get("committed_audit_day", -1))
			var eco_day := maxi(int(report.get("newest_state_day", -1)), audit_day)
			# 读边界锁被后台模拟线程占住时，report() 返回的是旧缓存。
			# 若带回了无锁原子 committed_audit_day，仍可用于推进日历闸门与真实滞后判定；
			# 否则该样本陈旧，绝不能喂给日历闸门或触发 economy-stall 误报。
			var sample_fresh := (not pending) or (audit_day >= 0)
			out["eco_day"] = eco_day
			out["stale"] = not sample_fresh
			# 方案 A：把经济已结算日喂给日历闸门（world_clock.gd set_economy_settled_day）。
			# 这里就是 5 秒心跳，不进每帧。
			if _world_clock != null and sample_fresh:
				_world_clock.set_economy_settled_day(eco_day)
			out["fatal"] = bool(report.get("fatal", false))
			out["fatal_reason"] = str(report.get("fatal_reason", ""))
			out["stage"] = str(report.get("stage", "?"))
			out["epoch_active"] = bool(report.get("epoch_active", false))
			out["sample_day"] = int(report.get("sample_day", -1))
			out["last_committed_day"] = maxi(int(report.get("last_committed_day", -1)), audit_day)
			out["market_runtime_mode"] = str(report.get("market_runtime_mode", "?"))
	return out


func _capture_debug_screenshot(shot_ms: int = 0, tag: String = "") -> void:
	var image := get_viewport().get_texture().get_image()
	if image == null:
		print("[screenshot] capture failed")
		return
	var suffix := "" if tag.is_empty() else "_" + tag
	var path := "user://debug_shot_%d_at%dms%s.png" % [Time.get_ticks_msec(), shot_ms, suffix]
	var err := image.save_png(path)
	print("[screenshot] %s err=%d size=%dx%d" % [path, err, image.get_width(), image.get_height()])


func _current_day() -> int:
	return _world_clock.day_index() if _world_clock != null else -1


func _current_speed() -> float:
	return _world_clock.speed_multiplier if _world_clock != null else 0.0


func _ui_scale() -> float:
	var settings := _game_settings()
	if settings != null and settings.has_method("ui_scaling"):
		var scaling = settings.call("ui_scaling")
		if scaling != null and scaling.has_method("total_scale"):
			return float(scaling.call("total_scale"))
	return 1.0


## 当前是否是触摸档（手机/平板）。桌面恒 false，用于把移动端专用的渲染开关隔离开。
func _touch_profile() -> bool:
	var settings := _game_settings()
	if settings != null and settings.has_method("ui_scaling"):
		var scaling = settings.call("ui_scaling")
		if scaling != null and scaling.has_method("is_touch_profile"):
			return bool(scaling.call("is_touch_profile"))
	return false
