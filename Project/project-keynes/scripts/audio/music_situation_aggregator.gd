extends RefCounted
class_name MusicSituationAggregator

## Presentation-only situation reader for adaptive music.
##
## This object never advances simulation state and never writes economy/climate
## data.  It consumes committed event/snapshot data, keeps a bounded near-camera
## sample, and exposes normalized targets for GameAudioService.

const LOCAL_SAMPLE_CAP := 64
const LOCAL_REFRESH_SECONDS := 0.5
const FMOD_WRITE_THRESHOLD := 0.02
const FMOD_WRITE_INTERVAL_SECONDS := 0.25
const CRISIS_IMPULSE_SECONDS := 16.0
const TENSION_ATTACK_SECONDS := 1.5
const TENSION_RELEASE_SECONDS := 6.0
const TENSION_URGENT_THRESHOLD := 0.68
const TENSION_ENTER_THRESHOLD := 0.58
const TENSION_EXIT_THRESHOLD := 0.44
const WAR_ATTACK_SECONDS := 1.2
const WAR_RELEASE_SECONDS := 10.0
const WAR_ENTER_THRESHOLD := 0.45
const WAR_EXIT_THRESHOLD := 0.25
const CEREMONY_ENTER_THRESHOLD := 0.50
const CEREMONY_EXIT_THRESHOLD := 0.30
const CEREMONY_DECAY_SECONDS := 40.0
const PROSPERITY_ENTER_ACTIVITY := 0.55
const PROSPERITY_EXIT_ACTIVITY := 0.42
const PROSPERITY_ENTER_TENSION_MAX := 0.45
const PROSPERITY_EXIT_TENSION_MAX := 0.52
## 最短状态保持时长接近一首完整乐曲（120~150s），避免局势在阈值附近波动时频繁切歌。
const STATE_MIN_HOLD_SECONDS := 120.0

const MUSIC_STATE_EXPLORE := 0
const MUSIC_STATE_PROSPERITY := 1
const MUSIC_STATE_TENSION := 2
const MUSIC_STATE_WAR := 3
const MUSIC_STATE_CEREMONY := 4

const ECONOMY_EVENT_CONSTRUCTION_COMPLETED := 5
const ECONOMY_EVENT_TRADE_ARRIVED := 13
const ECONOMY_EVENT_POPULATION_CHANGED := 16

## Military tension coupling (design §19.2). Military facts live on the gameplay
## event bus (types 40..47), so music reads them through the same consumer as the
## social-pressure facts. Values are additive tension impulses that decay at
## CRISIS_IMPULSE_SECONDS, not levels: a battle spike should pass, a war should
## linger through its duration.
const MILITARY_WAR_DECLARED_TENSION := 0.45
const MILITARY_BATTLE_TENSION := 0.30
const MILITARY_BATTLE_WIN_TENSION := 0.10
const MILITARY_CONTROL_CHANGED_TENSION := 0.20
const MILITARY_ARMY_DESTROYED_TENSION := 0.40
const MILITARY_ANNEXED_TENSION := 1.0
const MILITARY_CONVOY_TENSION := 0.15
const MILITARY_LEVY_TENSION := 0.20
const MILITARY_WAR_ENDED_RELEASE := 0.35
## Cap so a long campaign cannot pin tension at 1.0 forever.
const MILITARY_WAR_TENSION_CAP := 0.35
## Standing floor while the player has at least one active war in the committed
## military snapshot (0.25 / 0.35 ~= 0.71 > 0.45 war-state threshold).
const MILITARY_WAR_ACTIVE_PRESSURE := 0.25

const SITUATION_STRIDE := 8
const SITUATION_FOOD := 0
const SITUATION_INDUSTRY := 1
const SITUATION_CONSUMER := 2
const SITUATION_DISCONTENT := 3
const SITUATION_DROUGHT := 4
const SITUATION_FLOOD := 5
const SITUATION_UNEMPLOYMENT := 6
const SITUATION_OPENINGS := 7

var _runtime_host = null
var _generator = null
var _player_controller = null
var _economy = null
var _military = null
var _event_bus = null
var _situation_cache = null
var _map = null
var _camera = null

var _configured := false
var _consumer_id: StringName = &"pk_music_situation"
var _gameplay_event_cursor := -1
var _economy_consumer_id: StringName = &"pk_music_situation_economy"
var _player_country_handle := 0
var _player_country_slot := -1
var _fog_enabled := false

var _social_pressure := 0.5
var _weather_pressure := 0.0
var _local_pressure := 0.0
var _military_pressure := 0.0
var _player_at_war := false
var _war_declaration_urgent := false
var _active_war_count := 0
var _prosperity_score := 0.0
var _prosperity_impulse := 0.0
var _activity := 0.0
var _crisis_impulse := 0.0
var _tension_target := 0.275
var _tension_value := 0.275
var _war_target := 0.0
var _war_value := 0.0
var _ceremony_value := 0.0
var _music_state := MUSIC_STATE_EXPLORE
var _state_hold_remaining := 0.0
var _baseline_population := -1
var _last_tension_sent := -1.0
var _last_war_sent := -1.0
var _last_ceremony_sent := -1.0
var _last_state_sent := -1
var _time_since_fmod_write := 999.0
var _local_query_due := 0.0
var _local_dirty := true
var _last_world_rect := Rect2()
var _last_camera_zoom := -1.0
var _last_view_center := Vector2(INF, INF)
var _last_commit_day := -1
var _last_query_ms := 0.0
var _query_count := 0
var _candidate_count := 0
var _sampled_cells := 0
var _local_busy := false
var _fallback_pressure_seeded := false

var _diagnostics := _default_diagnostics(0.36)

static func _default_diagnostics(tension_val: float) -> Dictionary:
	return {
		"tension": tension_val, "activity": 0.0, "social_pressure": 0.5,
		"weather_pressure": 0.0, "local_pressure": 0.0, "military_pressure": 0.0,
		"at_war": false, "active_war_count": 0, "near_weight": 0.0,
		"sampled_cells": 0, "candidate_cells": 0, "last_query_ms": 0.0,
		"query_count": 0, "local_busy": false, "source_day": -1,
	}


func configure(runtime_host, generator, player_controller) -> void:
	_runtime_host = runtime_host
	_generator = generator
	_player_controller = player_controller
	_map = runtime_host.current_map() if runtime_host != null and runtime_host.has_method("current_map") else null
	_camera = player_controller._camera if player_controller != null and "_camera" in player_controller else null
	var ui_manager = player_controller._ui_manager if player_controller != null and "_ui_manager" in player_controller else null
	_situation_cache = ui_manager.get_node_or_null("UIRoot/HUDLayer/CellSituationLayer") \
		if ui_manager != null and ui_manager.has_method("get_node_or_null") else null
	_economy = generator.get_economy_facade() if generator != null and generator.has_method("get_economy_facade") else null
	_military = player_controller.get_military_facade() \
		if player_controller != null and player_controller.has_method("get_military_facade") \
		else (generator.get_military_facade() if generator != null and generator.has_method("get_military_facade") else null)
	_event_bus = generator.get_gameplay_event_bus() if generator != null and generator.has_method("get_gameplay_event_bus") else null
	_player_country_handle = int(player_controller.get_player_country_handle()) \
		if player_controller != null and player_controller.has_method("get_player_country_handle") else 0
	_player_country_slot = int(runtime_host.player_country_slot()) \
		if runtime_host != null and runtime_host.has_method("player_country_slot") else -1
	_fog_enabled = bool(runtime_host.is_fog_of_war_enabled()) \
		if runtime_host != null and runtime_host.has_method("is_fog_of_war_enabled") else false
	_social_pressure = 0.5
	_weather_pressure = 0.0
	_local_pressure = 0.0
	_military_pressure = 0.0
	_player_at_war = false
	_war_declaration_urgent = false
	_active_war_count = 0
	_prosperity_score = 0.0
	_prosperity_impulse = 0.0
	_activity = 0.0
	_crisis_impulse = 0.0
	_tension_target = 0.36
	_tension_value = 0.36
	_war_target = 0.0
	_war_value = 0.0
	_ceremony_value = 0.0
	_music_state = MUSIC_STATE_EXPLORE
	_state_hold_remaining = STATE_MIN_HOLD_SECONDS
	_baseline_population = -1
	_last_tension_sent = -1.0
	_last_war_sent = -1.0
	_last_ceremony_sent = -1.0
	_last_state_sent = -1
	_time_since_fmod_write = 999.0
	_local_query_due = 0.0
	_last_commit_day = -1
	_gameplay_event_cursor = -1
	_last_query_ms = 0.0
	_query_count = 0
	_candidate_count = 0
	_sampled_cells = 0
	_fallback_pressure_seeded = false
	_diagnostics = _default_diagnostics(_tension_value)
	_configured = _map != null and _generator != null
	_local_dirty = true
	_seed_initial_social_pressure()
	_refresh_military_war_state()


func refresh_global_from_commit() -> void:
	if not _configured:
		return
	_map = _runtime_host.current_map() if _runtime_host != null and _runtime_host.has_method("current_map") else _map
	_player_country_slot = int(_runtime_host.player_country_slot()) \
		if _runtime_host != null and _runtime_host.has_method("player_country_slot") else _player_country_slot
	_fog_enabled = bool(_runtime_host.is_fog_of_war_enabled()) \
		if _runtime_host != null and _runtime_host.has_method("is_fog_of_war_enabled") else _fog_enabled
	_refresh_military_war_state()
	_consume_gameplay_events()
	_consume_economy_events()
	_refresh_player_prosperity()
	_refresh_weather_pressure()
	if _world_clock_day() >= 0:
		_last_commit_day = _world_clock_day()
	_diagnostics["source_day"] = _last_commit_day
	_local_dirty = true
	_recompute_tension_target()


func refresh_local_from_view(world_rect: Rect2, camera_zoom: float) -> void:
	if not _configured or _economy == null or not _economy.has_method("cell_situation_snapshot"):
		return
	var now := _clock_seconds()
	var center := world_rect.get_center()
	var zoom_changed := _last_camera_zoom < 0.0 or absf(camera_zoom - _last_camera_zoom) > 0.01
	var view_changed := _last_world_rect != world_rect or _last_view_center.distance_squared_to(center) > 16.0
	_last_camera_zoom = camera_zoom
	_last_world_rect = world_rect
	_last_view_center = center
	if now < _local_query_due and not (_local_dirty or zoom_changed or view_changed):
		return
	_local_query_due = now + LOCAL_REFRESH_SECONDS
	_local_dirty = false
	var near_weight := near_weight_for_camera_zoom(camera_zoom)
	_diagnostics["near_weight"] = near_weight
	if near_weight <= 0.001:
		_local_pressure = 0.0
		_sampled_cells = 0
		_diagnostics["local_pressure"] = 0.0
		_diagnostics["sampled_cells"] = 0
		_recompute_tension_target()
		return

	if _situation_cache != null and _situation_cache.has_method("music_situation_snapshot"):
		var cached: Dictionary = _situation_cache.music_situation_snapshot(_player_country_slot)
		if bool(cached.get("ok", false)) and not cached.get("cell_indices", PackedInt32Array()).is_empty() \
				and float(cached.get("cache_age_seconds", 999.0)) <= 1.0:
			_local_pressure = _aggregate_local_pressure(cached)
			_sampled_cells = int(cached.get("cell_indices", PackedInt32Array()).size())
			_candidate_count = _sampled_cells
			_last_query_ms = 0.0
			_diagnostics["last_query_ms"] = 0.0
			_diagnostics["cache_source"] = "cell_situation_layer"
			_diagnostics["sampled_cells"] = _sampled_cells
			_diagnostics["candidate_cells"] = _candidate_count
			_diagnostics["local_pressure"] = _local_pressure
			_recompute_tension_target()
			return

	var candidates := _build_local_candidates(world_rect)
	_candidate_count = candidates.size()
	_diagnostics["candidate_cells"] = _candidate_count
	if candidates.is_empty():
		_local_pressure = 0.0
		_sampled_cells = 0
		_diagnostics["local_pressure"] = 0.0
		_diagnostics["sampled_cells"] = 0
		_recompute_tension_target()
		return

	var started := Time.get_ticks_usec()
	_local_busy = true
	var packet: Dictionary = _economy.cell_situation_snapshot(candidates)
	_last_query_ms = float(Time.get_ticks_usec() - started) / 1000.0
	_query_count += 1
	_local_busy = false
	_diagnostics["last_query_ms"] = _last_query_ms
	_diagnostics["query_count"] = _query_count
	_diagnostics["local_busy"] = false
	if not bool(packet.get("ok", false)) or not bool(packet.get("committed", false)):
		_diagnostics["local_busy"] = bool(packet.get("busy", false))
		return
	_local_pressure = _aggregate_local_pressure(packet)
	_sampled_cells = int(packet.get("cell_indices", PackedInt32Array()).size())
	_diagnostics["local_pressure"] = _local_pressure
	_diagnostics["sampled_cells"] = _sampled_cells
	_recompute_tension_target()


func process_audio_update(delta: float) -> Dictionary:
	if not _configured:
		return diagnostics()
	var step := maxf(delta, 0.0)
	_crisis_impulse = maxf(0.0, _crisis_impulse - step / CRISIS_IMPULSE_SECONDS)
	_prosperity_impulse = maxf(0.0, _prosperity_impulse - step / (CRISIS_IMPULSE_SECONDS * 2.0))
	var activity_target_val := clampf(_prosperity_score + _prosperity_impulse, 0.0, 1.0)
	var activity_alpha := 1.0 - exp(-step / 4.0)
	_activity = lerpf(_activity, activity_target_val, clampf(activity_alpha, 0.0, 1.0))
	# Military pressure is a slow burn: while at war it holds a standing floor
	# so war music stays active between battles; battle spikes decay smoothly
	# across WAR_RELEASE_SECONDS instead of vanishing in ~2.8s.
	var war_floor := MILITARY_WAR_ACTIVE_PRESSURE if _player_at_war else 0.0
	var pressure_decay := step * (MILITARY_WAR_TENSION_CAP / maxf(WAR_RELEASE_SECONDS, 0.01))
	_military_pressure = maxf(war_floor, _military_pressure - pressure_decay)
	_ceremony_value = maxf(0.0, _ceremony_value - step / CEREMONY_DECAY_SECONDS)
	_war_target = clampf(_military_pressure / maxf(MILITARY_WAR_TENSION_CAP, 0.01), 0.0, 1.0)
	_recompute_tension_target()
	if _camera != null and _camera.has_method("current_world_view_rect"):
		var camera_zoom_ratio := 0.5
		if _player_controller != null and _player_controller.has_method("music_camera_zoom_ratio"):
			camera_zoom_ratio = float(_player_controller.music_camera_zoom_ratio())
		refresh_local_from_view(_camera.current_world_view_rect(), camera_zoom_ratio)
	_time_since_fmod_write += step
	var target := _tension_target
	var time_constant := TENSION_ATTACK_SECONDS if target > _tension_value else TENSION_RELEASE_SECONDS
	var alpha := 1.0 - exp(-step / maxf(time_constant, 0.001))
	_tension_value = lerpf(_tension_value, target, clampf(alpha, 0.0, 1.0))
	var war_tc := WAR_ATTACK_SECONDS if _war_target > _war_value else WAR_RELEASE_SECONDS
	var war_alpha := 1.0 - exp(-step / maxf(war_tc, 0.001))
	_war_value = lerpf(_war_value, _war_target, clampf(war_alpha, 0.0, 1.0))
	_update_music_state(step)
	_diagnostics["tension"] = _tension_value
	_diagnostics["war"] = _war_value
	_diagnostics["ceremony"] = _ceremony_value
	_diagnostics["music_state"] = _music_state
	_diagnostics["activity"] = _activity
	var changed := absf(_tension_value - _last_tension_sent) >= FMOD_WRITE_THRESHOLD \
			or absf(_war_value - _last_war_sent) >= FMOD_WRITE_THRESHOLD \
			or absf(_ceremony_value - _last_ceremony_sent) >= FMOD_WRITE_THRESHOLD \
			or _music_state != _last_state_sent
	if changed or _time_since_fmod_write >= FMOD_WRITE_INTERVAL_SECONDS:
		_diagnostics["tension_write_due"] = true
	else:
		_diagnostics["tension_write_due"] = false
	return diagnostics()


func _update_music_state(step: float) -> void:
	_state_hold_remaining = maxf(0.0, _state_hold_remaining - step)
	var desired := desired_music_state(_tension_value, _war_value, _ceremony_value, _activity, _music_state)
	if desired == _music_state:
		if _music_state == MUSIC_STATE_WAR:
			_war_declaration_urgent = false
		return
	var war_urgent := desired == MUSIC_STATE_WAR and (_player_at_war or _war_declaration_urgent)
	var tension_urgent := desired == MUSIC_STATE_TENSION and _tension_value >= TENSION_URGENT_THRESHOLD \
		and _music_state != MUSIC_STATE_WAR
	var war_ended := _music_state == MUSIC_STATE_WAR and not _player_at_war and _war_value < WAR_EXIT_THRESHOLD
	if war_urgent or tension_urgent or war_ended or _state_hold_remaining <= 0.0:
		_music_state = desired
		_state_hold_remaining = STATE_MIN_HOLD_SECONDS
		if desired == MUSIC_STATE_WAR:
			_war_declaration_urgent = false


static func desired_music_state(tension: float, war: float, ceremony: float, activity: float,
		current_state: int = MUSIC_STATE_EXPLORE) -> int:
	if war >= WAR_ENTER_THRESHOLD:
		return MUSIC_STATE_WAR
	if current_state == MUSIC_STATE_WAR and war >= WAR_EXIT_THRESHOLD:
		return MUSIC_STATE_WAR
	if ceremony >= CEREMONY_ENTER_THRESHOLD:
		return MUSIC_STATE_CEREMONY
	if current_state == MUSIC_STATE_CEREMONY and ceremony >= CEREMONY_EXIT_THRESHOLD:
		return MUSIC_STATE_CEREMONY
	if tension >= TENSION_ENTER_THRESHOLD:
		return MUSIC_STATE_TENSION
	if current_state == MUSIC_STATE_TENSION and tension >= TENSION_EXIT_THRESHOLD:
		return MUSIC_STATE_TENSION
	if current_state == MUSIC_STATE_PROSPERITY \
			and activity >= PROSPERITY_EXIT_ACTIVITY and tension < PROSPERITY_EXIT_TENSION_MAX:
		return MUSIC_STATE_PROSPERITY
	if activity >= PROSPERITY_ENTER_ACTIVITY and tension < PROSPERITY_ENTER_TENSION_MAX:
		return MUSIC_STATE_PROSPERITY
	return MUSIC_STATE_EXPLORE


func tension_target() -> float:
	return _tension_target


func activity_target() -> float:
	return _activity


func music_state() -> int:
	return _music_state


func consume_tension_write() -> float:
	_last_tension_sent = _tension_value
	_last_war_sent = _war_value
	_last_ceremony_sent = _ceremony_value
	_last_state_sent = _music_state
	_time_since_fmod_write = 0.0
	_diagnostics["tension_write_due"] = false
	return _tension_value


func diagnostics() -> Dictionary:
	var out := _diagnostics.duplicate(false)
	out["tension_target"] = _tension_target
	out["tension"] = _tension_value
	out["war"] = _war_value
	out["ceremony"] = _ceremony_value
	out["music_state"] = _music_state
	out["activity"] = _activity
	out["at_war"] = _player_at_war
	out["active_war_count"] = _active_war_count
	out["crisis_impulse"] = _crisis_impulse
	out["configured"] = _configured
	return out


static func social_pressure_score(level: int) -> float:
	return clampf(1.0 - float(clampi(level, 0, 4)) / 4.0, 0.0, 1.0)


static func near_weight_for_camera_zoom(camera_zoom: float) -> float:
	return smoothstep(0.60, 0.35, clampf(camera_zoom, 0.0, 1.0))


static func aggregate_risk_values(values: PackedFloat32Array) -> float:
	if values.is_empty():
		return 0.0
	var sorted := Array(values)
	sorted.sort()
	var sum := 0.0
	for value in sorted:
		sum += clampf(float(value), 0.0, 1.0)
	var p90_index := clampi(ceili(float(sorted.size()) * 0.90) - 1, 0, sorted.size() - 1)
	return clampf(0.7 * float(sorted[p90_index]) + 0.3 * sum / float(sorted.size()), 0.0, 1.0)


func _consume_gameplay_events() -> void:
	if _event_bus == null or not _event_bus.has_method("poll_events"):
		return
	var batch: Dictionary = _event_bus.poll_events(_consumer_id, 128, 0, false, _gameplay_event_cursor)
	var count := int(batch.get("count", 0))
	if count <= 0:
		return
	_gameplay_event_cursor = int(batch.get("last_event_id", _gameplay_event_cursor))
	var types: PackedInt32Array = batch.get("type", PackedInt32Array())
	var entity_handles: PackedInt64Array = batch.get("entity_handle", PackedInt64Array())
	var cell_indices: PackedInt32Array = batch.get("cell_idx", PackedInt32Array())
	var payload_i0: PackedInt32Array = batch.get("payload_i0", PackedInt32Array())
	var payload_i1: PackedInt32Array = batch.get("payload_i1", PackedInt32Array())
	var payload_i3: PackedInt32Array = batch.get("payload_i3", PackedInt32Array())
	for index in range(count):
		var event_type := int(types[index]) if index < types.size() else 0
		var cell_idx := int(cell_indices[index]) if index < cell_indices.size() else -1
		var handle := int(entity_handles[index]) if index < entity_handles.size() else 0
		if event_type == GameplayEventBus.EVENT_ECONOMY_SOCIAL_PRESSURE:
			if not _is_player_cell(cell_idx):
				continue
			var level := int(payload_i0[index]) if index < payload_i0.size() else 2
			var previous := int(payload_i3[index]) if index < payload_i3.size() else level
			_social_pressure = social_pressure_score(level)
			if level < previous:
				_crisis_impulse = maxf(_crisis_impulse, 0.75)
		elif event_type == GameplayEventBus.EVENT_WEATHER_OBSERVED:
			if not _is_player_cell(cell_idx):
				continue
			_crisis_impulse = maxf(_crisis_impulse, 0.35)
		elif event_type >= GameplayEventBus.MILITARY_EVENT_TYPE_MIN \
				and event_type <= GameplayEventBus.MILITARY_EVENT_TYPE_MAX:
			_consume_military_event(event_type, cell_idx, payload_i0, payload_i1, payload_i3, index)
		elif event_type in [GameplayEventBus.EVENT_ECONOMY_CONSTRUCTION_COMPLETED,
				GameplayEventBus.EVENT_ECONOMY_TRADE_ARRIVED]:
			if not _is_player_cell(cell_idx):
				continue
			# Modest positive momentum from player-owned construction/trade; cannot
			# trigger Prosperity on its own without strong underlying economic health.
			_prosperity_impulse = minf(0.18, _prosperity_impulse + 0.06)
		elif event_type == GameplayEventBus.EVENT_TECHNOLOGY_ADOPTED:
			if _player_country_handle <= 0 or handle != _player_country_handle:
				continue
			# 普通科技研发已有独立 tech_research 音效，不再触发 Ceremony 强行打断探索播放列表 48s。
			_prosperity_impulse = minf(0.22, _prosperity_impulse + 0.10)


## Military facts raise the score's tension (war declared / battle / annihilation)
## or let it settle (war ended). Only events involving the player's country affect
## the player's soundtrack; AI-vs-AI conflicts are ignored.
func _consume_military_event(event_type: int, cell_idx: int,
		payload_i0: PackedInt32Array, payload_i1: PackedInt32Array, payload_i3: PackedInt32Array,
		index: int) -> void:
	var matches_player := _military_event_matches_player(payload_i0, index)
	var matches_player_i1 := _military_event_matches_player(payload_i1, index)
	var involves_player := matches_player or matches_player_i1 or _is_player_cell(cell_idx)
	if not involves_player:
		return
	var tree := Engine.get_main_loop() as SceneTree
	var audio: Node = tree.root.get_node_or_null("GameAudio") if tree != null and tree.root != null else null
	var event_pos := _cell_world_pos(cell_idx)
	match event_type:
		GameplayEventBus.EVENT_MILITARY_WAR_DECLARED:
			_crisis_impulse = maxf(_crisis_impulse, MILITARY_WAR_DECLARED_TENSION)
			_military_pressure = maxf(_military_pressure, MILITARY_WAR_TENSION_CAP)
			_war_declaration_urgent = true
			if (matches_player or matches_player_i1) and audio != null and audio.has_method("play_event_cue"):
				audio.play_event_cue(&"war_declared", event_pos)
		GameplayEventBus.EVENT_MILITARY_WAR_ENDED:
			if not _player_at_war:
				_military_pressure = maxf(0.0, _military_pressure - MILITARY_WAR_ENDED_RELEASE)
			_crisis_impulse = maxf(_crisis_impulse, 0.08)
			_ceremony_value = maxf(_ceremony_value, 0.85)
			if (matches_player or matches_player_i1) and audio != null and audio.has_method("play_event_cue"):
				audio.play_event_cue(&"peace_treaty", event_pos)
		GameplayEventBus.EVENT_MILITARY_BATTLE_RESOLVED:
			_crisis_impulse = maxf(_crisis_impulse,
				MILITARY_BATTLE_WIN_TENSION if matches_player else MILITARY_BATTLE_TENSION)
			# Only an active war sustains War music; stray skirmishes or late
			# battle reports in peacetime should not hijack the soundtrack.
			if _player_at_war:
				_military_pressure = minf(MILITARY_WAR_TENSION_CAP, _military_pressure + 0.18)
			if audio != null and audio.has_method("play_event_cue"):
				if matches_player:
					audio.play_event_cue(&"battle_victory", event_pos)
				elif matches_player_i1:
					audio.play_event_cue(&"battle_defeat", event_pos)
		GameplayEventBus.EVENT_MILITARY_ARMY_DESTROYED:
			_crisis_impulse = maxf(_crisis_impulse, MILITARY_ARMY_DESTROYED_TENSION)
			if (matches_player or matches_player_i1) and audio != null and audio.has_method("play_event_cue"):
				audio.play_event_cue(&"battle_clash", event_pos)
		GameplayEventBus.EVENT_MILITARY_CELL_CONTROL_CHANGED:
			# Only settlement-scale flips are worth a spike; empty wilderness
			# control changes happen constantly on a long front.
			var tier := int(payload_i3[index]) if index < payload_i3.size() else 0
			if tier >= 1:
				_crisis_impulse = maxf(_crisis_impulse, MILITARY_CONTROL_CHANGED_TENSION)
		GameplayEventBus.EVENT_MILITARY_COUNTRY_ANNEXED:
			_crisis_impulse = maxf(_crisis_impulse, MILITARY_ANNEXED_TENSION)
		GameplayEventBus.EVENT_MILITARY_CONVOY_INTERCEPTED:
			_crisis_impulse = maxf(_crisis_impulse, MILITARY_CONVOY_TENSION)
			if (matches_player or matches_player_i1) and audio != null and audio.has_method("play_event_cue"):
				audio.play_event_cue(&"battle_clash", event_pos)
		GameplayEventBus.EVENT_MILITARY_LEVY_APPLIED:
			_crisis_impulse = maxf(_crisis_impulse, MILITARY_LEVY_TENSION)


func _cell_world_pos(cell_idx: int) -> Vector2:
	if _map == null or cell_idx < 0 or not _map.has_method("cell_at"):
		return Vector2.INF
	var cell = _map.cell_at(cell_idx)
	if cell == null:
		return Vector2.INF
	var hex_size := float(_runtime_host.hex_size) if _runtime_host != null else 22.0
	var pos := HexUtils.cube_to_world(cell.q, cell.r, hex_size)
	var tree := Engine.get_main_loop() as SceneTree
	var cam := tree.root.get_viewport().get_camera_2d() if tree != null and tree.root != null and tree.root.get_viewport() != null else null
	if cam != null:
		var wrap_width := float(_map.width) * sqrt(3.0) * hex_size
		pos = HexUtils.nearest_display_world(pos, cam.global_position.x, wrap_width)
	return pos


## Military payloads name countries by dense slot in i0, while the player is
## tracked as a handle. Slots cannot be compared to handles; the runtime host's
## player slot is the only comparable identity here.
func _military_event_matches_player(payload_i0: PackedInt32Array, index: int) -> bool:
	if _player_country_slot < 0 or index >= payload_i0.size():
		return false
	return int(payload_i0[index]) == _player_country_slot


func _is_player_cell(cell_idx: int) -> bool:
	if _map == null or _player_country_slot < 0 or cell_idx < 0:
		return false
	if cell_idx >= _map.country_slot_arr.size():
		return false
	return int(_map.country_slot_arr[cell_idx]) == _player_country_slot


func _consume_economy_events() -> void:
	if _economy == null or not _economy.has_method("poll_events"):
		return
	var batch: Dictionary = _economy.poll_events(_economy_consumer_id, 128, 0)
	var count := int(batch.get("count", 0))
	if count <= 0:
		return
	var kinds: PackedInt32Array = batch.get("kind", PackedInt32Array())
	var cells: PackedInt32Array = batch.get("cell", PackedInt32Array())
	for index in range(count):
		var cell_idx := int(cells[index]) if index < cells.size() else -1
		if not _is_player_cell(cell_idx):
			continue
		var kind := int(kinds[index]) if index < kinds.size() else 0
		if kind in [ECONOMY_EVENT_CONSTRUCTION_COMPLETED,
				ECONOMY_EVENT_TRADE_ARRIVED]:
			_prosperity_impulse = minf(0.18, _prosperity_impulse + 0.05)


## Compute true national prosperity (0..1) from the player's committed economy summary:
## requires genuinely high satisfaction, strong employment, income surplus, and active
## production (plus growth beyond the opening baseline). Idle opening turns stay in Explore.
static func prosperity_score_from_summary(summary: Dictionary, baseline_population: int = 0) -> float:
	if not bool(summary.get("ok", true)):
		return 0.0
	var pop := int(summary.get("population", 0))
	if pop <= 0:
		return 0.0
	var satisfaction := clampf(float(summary.get("satisfaction_q16", 0)) / 65536.0, 0.0, 1.0)
	if satisfaction < 0.60:
		return 0.0
	var resident := float(summary.get("resident_population", pop))
	var employed := float(summary.get("owner_employed", 0)) + float(summary.get("employee_employed", 0))
	var employment_rate := clampf(employed / maxf(resident, 1.0), 0.0, 1.0)
	var income := float(summary.get("income_per_day", 0))
	var expense := float(summary.get("expense_per_day", 0))
	var surplus_ratio := income / maxf(expense, 1.0) if income > 0.0 else 0.0
	var utilization := clampf(float(summary.get("utilization_q16", 0)) / 65536.0, 0.0, 1.0)
	var suspended := int(summary.get("building_suspended_units", 0))

	var sat_score := clampf(inverse_lerp(0.60, 0.88, satisfaction), 0.0, 1.0)
	var emp_score := clampf(inverse_lerp(0.55, 0.90, employment_rate), 0.0, 1.0)
	var surplus_score := clampf(inverse_lerp(1.02, 1.35, surplus_ratio), 0.0, 1.0)
	var util_score := clampf(inverse_lerp(0.45, 0.85, utilization), 0.0, 1.0)
	var growth_bonus := 0.0
	if baseline_population > 0 and pop > baseline_population:
		growth_bonus = clampf(float(pop - baseline_population) / float(maxi(baseline_population, 100)) * 0.5, 0.0, 0.15)
	var penalty := minf(0.25, float(maxi(0, suspended)) * 0.05)
	return clampf(
		0.40 * sat_score + 0.25 * emp_score + 0.20 * surplus_score + 0.15 * util_score
		+ growth_bonus - penalty,
		0.0, 1.0)


func _refresh_player_prosperity() -> void:
	if _economy == null or _player_country_handle <= 0 \
			or not _economy.has_method("country_economy_overview"):
		return
	var summary: Dictionary = _economy.country_economy_overview(_player_country_handle, "summary")
	if not bool(summary.get("ok", false)):
		return
	var pop := int(summary.get("population", 0))
	if _baseline_population < 0 and pop > 0:
		_baseline_population = pop
	_prosperity_score = prosperity_score_from_summary(summary, _baseline_population)
	var sat := clampf(float(summary.get("satisfaction_q16", 0)) / 65536.0, 0.0, 1.0)
	if sat > 0.0:
		_social_pressure = 1.0 - sat
	_diagnostics["prosperity_score"] = _prosperity_score


static func active_player_war_count(snapshot: Dictionary, player_slot: int) -> int:
	if not bool(snapshot.get("ok", false)):
		return 0
	var slot := player_slot if player_slot >= 0 else int(snapshot.get("country_slot", -1))
	if slot < 0:
		return 0
	var count := 0
	for war in snapshot.get("wars", []):
		if not (war is Dictionary):
			continue
		if war.has("active") and not bool(war.get("active", false)):
			continue
		var attacker := int(war.get("attacker_slot", -1))
		var defender := int(war.get("defender_slot", -1))
		if attacker == slot or defender == slot:
			count += 1
	return count


func _refresh_military_war_state() -> void:
	if _military == null:
		if _player_controller != null and _player_controller.has_method("get_military_facade"):
			_military = _player_controller.get_military_facade()
		elif _generator != null and _generator.has_method("get_military_facade"):
			_military = _generator.get_military_facade()
	if _military == null or _player_country_handle <= 0 \
			or not _military.has_method("country_snapshot"):
		return
	if _military.has_method("is_configured") and not _military.is_configured():
		return
	var snap: Dictionary = _military.country_snapshot(_player_country_handle)
	if not bool(snap.get("ok", false)):
		return
	_active_war_count = active_player_war_count(snap, _player_country_slot)
	_player_at_war = _active_war_count > 0
	if _player_at_war:
		_military_pressure = maxf(_military_pressure, MILITARY_WAR_ACTIVE_PRESSURE)
	_diagnostics["at_war"] = _player_at_war
	_diagnostics["active_war_count"] = _active_war_count


static func player_territory_weather_pressure(country_slots: PackedInt32Array,
		weather_types: PackedByteArray, weather_intensities: PackedFloat32Array,
		player_slot: int) -> float:
	if player_slot < 0:
		return 0.0
	var n := mini(country_slots.size(), mini(weather_types.size(), weather_intensities.size()))
	if n <= 0:
		return 0.0
	var risks := PackedFloat32Array()
	for idx in range(n):
		if int(country_slots[idx]) != player_slot:
			continue
		var wt := int(weather_types[idx])
		var severe := wt == WeatherType.WT.STORM or wt == WeatherType.WT.BLIZZARD \
			or wt == WeatherType.WT.DROUGHT or wt == WeatherType.WT.HEATWAVE \
			or wt == WeatherType.WT.MONSOON
		risks.append(clampf(float(weather_intensities[idx]), 0.0, 1.0) if severe else 0.0)
	return aggregate_risk_values(risks)


func _refresh_weather_pressure() -> void:
	if _map != null and "country_slot_arr" in _map and "weather_type_arr" in _map \
			and "weather_intensity_arr" in _map and not _map.weather_type_arr.is_empty():
		_weather_pressure = player_territory_weather_pressure(
			_map.country_slot_arr, _map.weather_type_arr, _map.weather_intensity_arr,
			_player_country_slot)
	else:
		_weather_pressure = 0.0
	_diagnostics["weather_pressure"] = _weather_pressure


func _recompute_tension_target() -> void:
	var global_tension := clampf(
		0.72 * _social_pressure + 0.28 * _weather_pressure + 0.25 * _crisis_impulse,
		0.0, 1.0)
	# War is a standing condition, not an impulse: blend it after the impulse
	# term so an ongoing campaign keeps the score elevated between battles.
	global_tension = clampf(maxf(global_tension, global_tension * 0.55 \
		+ _military_pressure), 0.0, 1.0)
	var near_weight := float(_diagnostics.get("near_weight", 0.0))
	_tension_target = lerpf(global_tension,
		clampf(0.75 * global_tension + 0.25 * _local_pressure, 0.0, 1.0),
		near_weight)
	_diagnostics["social_pressure"] = _social_pressure
	_diagnostics["weather_pressure"] = _weather_pressure
	_diagnostics["military_pressure"] = _military_pressure
	_diagnostics["tension_target"] = _tension_target


func _aggregate_local_pressure(packet: Dictionary) -> float:
	var severity: PackedInt32Array = packet.get("severity_q16", PackedInt32Array())
	var cell_count := int(packet.get("cell_indices", PackedInt32Array()).size())
	if cell_count <= 0 or severity.size() < cell_count * SITUATION_STRIDE:
		return 0.0
	var values := PackedFloat32Array()
	values.resize(cell_count)
	for cell_index in range(cell_count):
		var base := cell_index * SITUATION_STRIDE
		var risk := 0.0
		for kind in range(SITUATION_STRIDE):
			risk = maxf(risk, float(severity[base + kind]) / 65535.0)
		values[cell_index] = clampf(risk, 0.0, 1.0)
	return aggregate_risk_values(values)


func _build_local_candidates(world_rect: Rect2) -> PackedInt32Array:
	var out := PackedInt32Array()
	if _map == null or _player_country_slot < 0:
		return out
	var hex_size := float(_runtime_host.hex_size) if _runtime_host != null else 22.0
	var start := world_rect.position - Vector2(hex_size * 2.0, hex_size * 2.0)
	var end := world_rect.end + Vector2(hex_size * 2.0, hex_size * 2.0)
	var first_row := maxi(0, floori(start.y / (hex_size * 1.5)) - 1)
	var last_row := mini(_map.height - 1, ceili(end.y / (hex_size * 1.5)) + 1)
	var column_step := sqrt(3.0) * hex_size
	var seen := {}
	for row in range(first_row, last_row + 1):
		var shift := 0.5 * float(row & 1)
		var first_col := floori(start.x / column_step - shift) - 1
		var last_col := ceili(end.x / column_step - shift) + 1
		for col in range(first_col, last_col + 1):
			var cube := HexUtils.offset_to_cube(posmod(col, _map.width), row)
			var cell = _map.get_cell_by_cube(cube)
			if cell == null or seen.has(cell.index):
				continue
			seen[cell.index] = true
			if not _can_sample_cell(int(cell.index)):
				continue
			out.append(int(cell.index))
	if out.size() <= LOCAL_SAMPLE_CAP:
		return out
	# Center-first sampling keeps the audio response tied to what the player sees.
	var center := world_rect.get_center()
	var distances := {}
	for cell_index in out:
		var cell = _map.cell_at(int(cell_index))
		var pos := HexUtils.cube_to_world(cell.q, cell.r, hex_size)
		distances[int(cell_index)] = pos.distance_squared_to(center)
	var sorted: Array = Array(out)
	sorted.sort_custom(func(a, b):
		return distances[a] < distances[b] if distances[a] != distances[b] else a < b)
	var capped := PackedInt32Array()
	for cell_index in sorted.slice(0, LOCAL_SAMPLE_CAP):
		capped.append(int(cell_index))
	return capped


func _can_sample_cell(cell_index: int) -> bool:
	if _map == null or cell_index < 0 or cell_index >= _map.cell_count():
		return false
	if cell_index >= _map.country_slot_arr.size() or int(_map.country_slot_arr[cell_index]) != _player_country_slot:
		return false
	if not _fog_enabled:
		return true
	return cell_index < _map.visible_arr.size() and _map.visible_arr[cell_index] != 0


func _seed_initial_social_pressure() -> void:
	if _fallback_pressure_seeded or _economy == null or not _economy.has_method("country_class_opinion_snapshot"):
		return
	_fallback_pressure_seeded = true
	var snapshot: Dictionary = _economy.country_class_opinion_snapshot()
	var handles: PackedInt64Array = snapshot.get("country_handles", PackedInt64Array())
	var satisfaction: PackedInt32Array = snapshot.get("satisfaction_q16", PackedInt32Array())
	for index in range(handles.size()):
		if int(handles[index]) != _player_country_handle or index >= satisfaction.size():
			continue
		var sat := clampf(float(satisfaction[index]) / 65535.0, 0.0, 1.0)
		_social_pressure = 1.0 - sat
		_diagnostics["social_pressure"] = _social_pressure
		return


func _world_clock_day() -> int:
	if _player_controller != null and "_world_clock" in _player_controller and _player_controller._world_clock != null:
		return int(_player_controller._world_clock.day_index())
	return -1


func _clock_seconds() -> float:
	return float(Time.get_ticks_msec()) / 1000.0
