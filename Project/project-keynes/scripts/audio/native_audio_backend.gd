extends Node
## Portable full-mix playback for Web and Android. Windows keeps the interactive
## FMOD suites; PK_AUDIO_FORCE_NATIVE=1 / --audio-native force this backend there
## for local smoke tests.
##
## Godot's Web audio driver resumes its AudioContext on the first user gesture.
## Android additionally gets explicit lifecycle handling: the app going to the
## background (or losing focus) pauses music and stops one-shots; coming back
## resumes the exact same playback position.

const ROOT := "res://assets/audio/native/"
const ERAS := [&"stone", &"agrarian", &"kingdom", &"empire", &"exploration", &"enlightenment",
	&"steam", &"electric", &"atomic", &"information", &"intelligence"]
const STATE_SUFFIXES := ["", "_state_prosperity", "_state_tension", "_state_war"]
const ERA_CUES := [&"building_complete", &"trade", &"territory_expand", &"population_grow", &"war_declared",
	&"battle_clash", &"battle_victory", &"battle_defeat", &"peace_treaty", &"diplomacy_envoy",
	&"family_turn", &"family_seal", &"family_link"]
const MAX_VOICES := 12
## 代码内置环境音衰减系数（约 -5.2 dB），避免海浪等环境底床盖过音乐与音效。
const AMBIENCE_GAIN_TRIM := 0.55
const MAX_STEREO_PAN := 0.85
## 常规曲尾交棒提前量与等功率交叉淡化时长（秒）。
const HANDOFF_LEAD_SECONDS := 4.5
const HANDOFF_XFADE_SECONDS := 4.0
const URGENT_XFADE_SECONDS := 2.8

var music: AudioStreamPlayer
var _music_xfade: AudioStreamPlayer
var _music_xfade_tween: Tween = null
var music_key := &""
var _voices: Array[AudioStreamPlayer] = []
var _voice_is_music: Array[bool] = []
var _voice_is_ambience: Array[bool] = []
var _voice_panners: Array[AudioEffectPanner] = []
var _music_volume := 1.0
var _sfx_volume := 1.0
var _ambience_volume := 0.7
var _streams: Dictionary = {}
## 已经报过「缺失」的路径。只用来把重复的警告压成一条，**不缓存失败结果**：
## 音乐包异步挂载后仍会重新 load，语义不变。
var _warned_missing: Dictionary = {}
var _next_voice := 0
## [web-music-defer 2026-11-01] Web 把音乐拆成 `music_<era>.pck` / `music_trans.pck`，
## 首屏不再背 17.7 MB。这里记录"因为包还没挂上而没放成"的请求，挂载完成后重放。
## 注意：`_stream()` **不缓存失败**（只缓存成功的 stream），所以重试天然安全；
## 缺的只是"谁来重试"，由下面的 pending 字段提供。
var _music_loader: Node = null
var _pending_suite := -1
var _active_era := -1
var _music_state := 0
var _pending_music_state := -1
var _last_music_pos := -1.0
var _explore_position := 0.0
var _ambience_players: Dictionary = {}
var _ambience_panners: Dictionary = {}
var _ambience_weights: Dictionary = {}
var _ambience_pans: Dictionary = {}
var _ambience_detail_timer := 0.0
var _pending_from_intro := true
var _pending_section := 0
var _pending_cue_path := ""
## True between APPLICATION_PAUSED/FOCUS_OUT and APPLICATION_RESUMED/FOCUS_IN.
## Also exposed to tests through pause_for_lifecycle()/resume_from_lifecycle().
var _lifecycle_paused := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	music = _player("Music")
	music.volume_db = _linear_to_volume_db(_music_volume)
	_music_xfade = _player("MusicXfade")
	_music_xfade.volume_db = _linear_to_volume_db(0.0)
	for index in MAX_VOICES:
		var voice_bus := StringName("PK_SfxVoice_%d" % index)
		_voice_panners.append(_ensure_panner_bus(voice_bus))
		var voice := _player("Effect%d" % index, voice_bus)
		voice.volume_db = _linear_to_volume_db(_sfx_volume)
		_voices.append(voice)
		_voice_is_music.append(false)
		_voice_is_ambience.append(false)
	if OS.has_feature("web"):
		var script: Variant = load("res://scripts/audio/web_music_stream.gd")
		if script != null:
			_music_loader = script.new()
			_music_loader.name = "WebMusicStream"
			add_child(_music_loader)


## 挂载完成后重放"当前时代那首"。
func _on_suite_pack_ready() -> void:
	if _pending_suite < 0:
		return
	var era := _pending_suite
	_pending_suite = -1
	play_suite(era, _pending_from_intro, _pending_section)


## 挂载完成后重放过场音效。
func _on_transitions_pack_ready() -> void:
	var path := _pending_cue_path
	_pending_cue_path = ""
	if path.is_empty():
		return
	_one_shot(path, true)


func _request_suite_pack(era: int) -> void:
	if not OS.has_feature("web") or _music_loader == null:
		return
	_pending_suite = era
	_music_loader.ensure_pack(String(ERAS[clampi(era, 0, ERAS.size() - 1)]),
		Callable(self, "_on_suite_pack_ready"))


func _request_transitions_pack(path: String) -> void:
	if not OS.has_feature("web") or _music_loader == null:
		return
	_pending_cue_path = path
	_music_loader.ensure_pack("trans", Callable(self, "_on_transitions_pack_ready"))


func _ensure_panner_bus(bus_name: StringName) -> AudioEffectPanner:
	var bus_idx := AudioServer.get_bus_index(bus_name)
	if bus_idx < 0:
		bus_idx = AudioServer.get_bus_count()
		AudioServer.add_bus(bus_idx)
		AudioServer.set_bus_name(bus_idx, bus_name)
		AudioServer.set_bus_send(bus_idx, &"Master")
	for fx_idx in AudioServer.get_bus_effect_count(bus_idx):
		var existing := AudioServer.get_bus_effect(bus_idx, fx_idx)
		if existing is AudioEffectPanner:
			return existing as AudioEffectPanner
	var panner := AudioEffectPanner.new()
	panner.pan = 0.0
	AudioServer.add_bus_effect(bus_idx, panner)
	return panner


func _player(player_name: String, bus_name: StringName = &"Master") -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = player_name
	# Decode music as a stream instead of expanding minutes of audio into Web samples.
	player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	player.bus = bus_name
	add_child(player)
	return player


func _stream(path: String) -> AudioStreamOggVorbis:
	if _streams.has(path):
		return _streams[path] as AudioStreamOggVorbis
	if not ResourceLoader.exists(path):
		# 同一路径只报一次，避免音乐包挂载前按帧刷屏（原生 Web 实测单局 430 条）。
		# 仍然每次都重试：包一旦挂上，下一次调用就能正常加载。
		if not _warned_missing.has(path):
			_warned_missing[path] = true
			push_warning("[audio] Missing portable audio: " + path)
		return null
	var stream := load(path) as AudioStreamOggVorbis
	if stream != null:
		_streams[path] = stream
		_warned_missing.erase(path)
	return stream


func play_suite(era: int, from_intro: bool = true, section: int = 0) -> bool:
	var index := clampi(era, 0, ERAS.size() - 1)
	var key := StringName(String(ERAS[index]) + "_age_suite")
	if music_key == key and (music.playing or music.stream_paused):
		return true
	var stream := _stream(ROOT + "music/" + String(ERAS[index]) + ".ogg")
	if stream == null:
		# Web：这首时代曲在独立 pck 里，异步拉取，挂载后重放（_on_suite_pack_ready）。
		_pending_from_intro = from_intro
		_pending_section = section
		_request_suite_pack(index)
		return false
	stop_music()
	stream.loop = true
	stream.loop_offset = 0.0
	music.stream = stream
	music_key = key
	var start: float = (clampi(section, 1, 3) - 1) * stream.get_length() / 3.0
	_active_era = index
	music.volume_db = _linear_to_volume_db(_music_volume)
	music.play(start)
	# If a suite is requested while the app is in the background, remember it but
	# do not leak audio until the next foreground resume.
	music.stream_paused = _lifecycle_paused
	return true


func play_music(key: StringName) -> bool:
	if key == &"hall":
		return play_suite(0)
	for index in ERAS.size():
		if key == StringName(String(ERAS[index]) + "_age_suite"):
			return play_suite(index)
	for index in ["dark", "feudal", "castle", "imperial"].size():
		if String(key).begins_with("explore_" + ["dark", "feudal", "castle", "imperial"][index] + "_"):
			return play_suite(index, false)
	return false


func set_music_state(state: int, immediate: bool = true) -> bool:
	if _active_era < 0:
		return false
	var target := clampi(state, 0, STATE_SUFFIXES.size() - 1) if state != 4 else 1
	if target == _music_state:
		_pending_music_state = -1
		return true
	if target != 0 and _state_stream(target) == null:
		return false
	var urgent := immediate or target == 3 or _music_state == 3
	if not urgent:
		_pending_music_state = target
		return true
	_pending_music_state = -1
	if _music_state == 0:
		_explore_position = music.get_playback_position()
	return _play_state_track(target, URGENT_XFADE_SECONDS)


func _state_stream(state: int) -> AudioStreamOggVorbis:
	return _stream(ROOT + "music/" + String(ERAS[_active_era]) + STATE_SUFFIXES[state] + ".ogg")


func _play_state_track(target: int, xfade_sec: float = HANDOFF_XFADE_SECONDS) -> bool:
	var stream := _state_stream(target)
	if stream == null:
		return false
	stream.loop = true
	stream.loop_offset = 0.0
	var start := _explore_position if target == 0 else 0.0
	if _music_xfade_tween != null and is_instance_valid(_music_xfade_tween):
		_music_xfade_tween.kill()
		_music_xfade_tween = null
	if _music_xfade != null and music.playing and is_inside_tree():
		# 等功率交叉淡化（sin/cos 曲线），避免线性交叉中点 -3 dB 能量塌陷。
		var old_player := music
		var new_player := _music_xfade
		music = new_player
		_music_xfade = old_player
		new_player.stream = stream
		new_player.volume_db = _linear_to_volume_db(0.0)
		new_player.play(start)
		new_player.stream_paused = _lifecycle_paused
		var duration := maxf(0.4, xfade_sec)
		_music_xfade_tween = create_tween()
		_music_xfade_tween.tween_method(func(t: float) -> void:
			var angle := clampf(t, 0.0, 1.0) * PI * 0.5
			if is_instance_valid(new_player):
				new_player.volume_db = _linear_to_volume_db(sin(angle) * _music_volume)
			if is_instance_valid(old_player):
				old_player.volume_db = _linear_to_volume_db(cos(angle) * _music_volume)
		, 0.0, 1.0, duration)
		_music_xfade_tween.tween_callback(func() -> void:
			if is_instance_valid(old_player) and old_player != music:
				old_player.stop()
		)
	else:
		music.stream = stream
		music.volume_db = _linear_to_volume_db(_music_volume)
		_music_xfade.stop()
		music.play(start)
		music.stream_paused = _lifecycle_paused
	_music_state = target
	_last_music_pos = start
	return true


func _poll_pending_music_state() -> void:
	if _pending_music_state < 0 or _active_era < 0 or music == null or not music.playing or music.stream == null:
		return
	var pos := music.get_playback_position()
	var prev_pos := _last_music_pos
	_last_music_pos = pos
	var length := music.stream.get_length()
	var wrapped := prev_pos >= 0.0 and pos < prev_pos - 5.0
	var in_tail := false
	if _music_state == 0 and length > 240.0:
		# 探索完整轨包含 3 首拼接曲，允许在每首单曲的尾声自然交棒。
		var seg := length / 3.0
		for i in range(1, 4):
			var boundary := seg * float(i)
			if pos >= boundary - HANDOFF_LEAD_SECONDS and pos <= boundary + 0.5:
				in_tail = true
				break
	else:
		in_tail = length > HANDOFF_LEAD_SECONDS and pos >= length - HANDOFF_LEAD_SECONDS
	if wrapped or in_tail:
		var target := _pending_music_state
		_pending_music_state = -1
		if _music_state == 0:
			_explore_position = pos
		_play_state_track(target, HANDOFF_XFADE_SECONDS)


func play_cue(category: String, cue: StringName, era: int = 0, gain: float = 1.0, pitch: float = 1.0, pan: float = 0.0) -> bool:
	var resolved_cue := cue
	var effective_pan := clampf(pan, -MAX_STEREO_PAN, MAX_STEREO_PAN) if category != "ui" else 0.0
	if category == "ui":
		match cue:
			&"hover", &"sweep", &"tile_paint":
				resolved_cue = &"tick"
			&"tile_select":
				resolved_cue = &"click"
	var base := ROOT + category + "/" + String(resolved_cue)
	if resolved_cue in ERA_CUES:
		var variant := ROOT + "events/" + String(resolved_cue) + "_%d_%d.ogg" % [clampi(era, 0, 3), randi_range(0, 2)]
		if not ResourceLoader.exists(variant):
			variant = ROOT + "events/" + String(resolved_cue) + "_0_%d.ogg" % randi_range(0, 2)
		if ResourceLoader.exists(variant):
			return _one_shot(variant, false, gain, pitch, effective_pan)
	if category == "ui" and String(resolved_cue).begins_with("family_turn_"):
		var variant := ROOT + "events/family_turn_0_%s.ogg" % String(resolved_cue).get_slice("_", 2)
		if ResourceLoader.exists(variant):
			return _one_shot(variant, false, gain, pitch, 0.0)
	if category == "ui":
		var variant := base + "_%d.ogg" % randi_range(1, 2)
		if ResourceLoader.exists(variant) and randf() < 0.67:
			return _one_shot(variant, false, gain, pitch, 0.0)
	return _one_shot(base + ".ogg", false, gain, pitch, effective_pan)


func play_transition(event_path: String) -> bool:
	var cue := event_path.get_file()
	var aliases := {"trans_explore_feudal": "stone_to_agrarian",
		"trans_explore_castle": "agrarian_to_kingdom", "trans_explore_imperial": "kingdom_to_empire",
		"era_stone_to_agrarian": "stone_to_agrarian",
		"era_agrarian_to_kingdom": "agrarian_to_kingdom", "era_kingdom_to_empire": "kingdom_to_empire"}
	var transition: String = String(aliases.get(cue, cue.trim_prefix("era_")))
	if not aliases.has(cue) and not cue.begins_with("era_"):
		return false
	var path := ROOT + "music/trans_" + transition + ".ogg"
	var played := _one_shot(path, true)
	if not played:
		# Web：过场音效在 music_trans.pck 里，异步拉取后重放。
		_request_transitions_pack(path)
	return played


func _one_shot(path: String, is_music: bool = false, gain: float = 1.0, pitch: float = 1.0, pan: float = 0.0, use_ambience_volume: bool = false) -> bool:
	if _lifecycle_paused:
		return false
	var stream := _stream(path)
	if stream == null:
		return false
	# Reuse idle voices first; bound the mixer even when events arrive in a burst.
	var voice_index := _next_voice
	for index in _voices.size():
		if not _voices[index].playing:
			voice_index = index
			break
	var voice := _voices[voice_index]
	_next_voice = (voice_index + 1) % MAX_VOICES
	_voice_is_music[voice_index] = is_music
	_voice_is_ambience[voice_index] = use_ambience_volume
	if voice_index < _voice_panners.size() and _voice_panners[voice_index] != null:
		_voice_panners[voice_index].pan = clampf(pan, -MAX_STEREO_PAN, MAX_STEREO_PAN)
	var base_volume := (_ambience_volume * AMBIENCE_GAIN_TRIM) if use_ambience_volume \
		else (_music_volume if is_music else _sfx_volume)
	voice.stop()
	voice.stream_paused = false
	voice.volume_db = _linear_to_volume_db(base_volume * gain)
	voice.pitch_scale = clampf(pitch, 0.5, 2.0)
	voice.stream = stream
	voice.play()
	return true


func update_soundscape(weights: Dictionary, zoom: float, pans: Dictionary = {}) -> bool:
	var proximity := lerpf(1.0, 0.15, clampf(zoom, 0.0, 1.0))
	for key in weights:
		var weight := clampf(float(weights[key]), 0.0, 1.0) * proximity
		_ambience_weights[key] = weight
		var pan := float(_ambience_pans.get(key, 0.0))
		if pans.has(key):
			pan = clampf(float(pans[key]), -1.0, 1.0) * MAX_STEREO_PAN
		_ambience_pans[key] = pan
		if not _ambience_players.has(key) and weight > 0.001:
			var stream := _stream(ROOT + "ambience/" + String(key) + ".ogg")
			if stream == null:
				continue
			var bus_name := StringName("PK_Amb_" + String(key))
			_ambience_panners[key] = _ensure_panner_bus(bus_name)
			var player := _player("Ambience_" + String(key), bus_name)
			stream.loop = true
			player.stream = stream
			player.volume_db = _linear_to_volume_db(weight * _ambience_volume * AMBIENCE_GAIN_TRIM)
			player.play()
			_ambience_players[key] = player
		if _ambience_players.has(key):
			_ambience_players[key].volume_db = _linear_to_volume_db(weight * _ambience_volume * AMBIENCE_GAIN_TRIM)
		if _ambience_panners.has(key) and _ambience_panners[key] != null:
			_ambience_panners[key].pan = pan
	return true


func stop_soundscape() -> void:
	for player in _ambience_players.values():
		player.stop()
		player.queue_free()
	_ambience_players.clear()
	_ambience_weights.clear()
	_ambience_pans.clear()


func _process(delta: float) -> void:
	if _lifecycle_paused:
		return
	_poll_pending_music_state()
	if _ambience_weights.is_empty():
		return
	_ambience_detail_timer -= delta
	if _ambience_detail_timer > 0.0:
		return
	_ambience_detail_timer = randf_range(6.0, 12.0)
	var biome: String = ""
	var best := 0.0
	for key in _ambience_weights:
		if float(_ambience_weights[key]) > best:
			biome = String(key)
			best = float(_ambience_weights[key])
	if best > 0.05:
		var base_pan := float(_ambience_pans.get(biome, 0.0))
		var detail_pan := clampf(base_pan + randf_range(-0.15, 0.15), -MAX_STEREO_PAN, MAX_STEREO_PAN)
		_one_shot(ROOT + "ambience/" + biome + "_%d.ogg" % randi_range(0, 1), false, best, 1.0, detail_pan, true)


static func _linear_to_volume_db(linear: float) -> float:
	return linear_to_db(maxf(clampf(linear, 0.0, 1.0), 0.0001))


## Settings own the Godot Master bus on native platforms. GameSettings applies the
## same linear -> dB conversion, so both writers are absolute and idempotent; never
## use linear values here or the two would multiply.
func apply_settings(values: Dictionary) -> void:
	_music_volume = clampf(float(values.get("music_volume", 1.0)), 0.0, 1.0)
	_sfx_volume = clampf(float(values.get("sfx_volume", 1.0)), 0.0, 1.0)
	_ambience_volume = clampf(float(values.get("ambience_volume", 0.7)), 0.0, 1.0)
	if music != null:
		music.volume_db = _linear_to_volume_db(_music_volume)
	for index in _voices.size():
		var is_music := index < _voice_is_music.size() and _voice_is_music[index]
		var is_ambience := index < _voice_is_ambience.size() and _voice_is_ambience[index]
		var base_volume := (_ambience_volume * AMBIENCE_GAIN_TRIM) if is_ambience \
			else (_music_volume if is_music else _sfx_volume)
		_voices[index].volume_db = _linear_to_volume_db(base_volume)
	for key in _ambience_players:
		_ambience_players[key].volume_db = _linear_to_volume_db(float(_ambience_weights.get(key, 0.0)) * _ambience_volume * AMBIENCE_GAIN_TRIM)
	var master := AudioServer.get_bus_index("Master")
	if master < 0:
		return
	var linear := clampf(float(values.get("master_volume", 0.8)), 0.0, 1.0)
	AudioServer.set_bus_volume_db(master, linear_to_db(maxf(linear, 0.0001)))
	AudioServer.set_bus_mute(master, linear <= 0.0 or bool(values.get("master_muted", false)))


func stop_music() -> void:
	if _music_xfade_tween != null and is_instance_valid(_music_xfade_tween):
		_music_xfade_tween.kill()
		_music_xfade_tween = null
	music.stop()
	if _music_xfade != null:
		_music_xfade.stop()
	music_key = &""
	_pending_suite = -1
	_active_era = -1
	_music_state = 0
	_pending_music_state = -1
	_last_music_pos = -1.0
	_explore_position = 0.0


## Android is the platform that wants lifecycle muting. The forced-native Windows
## test path enables it too so the notification handler can be exercised without a
## device; Web keeps its old behaviour (music continues while the tab is in the
## background).
func _lifecycle_enabled() -> bool:
	return OS.has_feature("android") or OS.get_environment("PK_AUDIO_FORCE_NATIVE") == "1"


func _notification(what: int) -> void:
	# A notification can theoretically arrive before _ready() creates the players.
	if music == null or not _lifecycle_enabled():
		return
	# 只响应应用级失焦/退后台；不监听 WM_WINDOW_FOCUS_OUT/IN，避免 OptionButton/PopupMenu 等子窗口抢焦点时误停音乐。
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			pause_for_lifecycle("notification:%d" % what)
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			resume_from_lifecycle("notification:%d" % what)


## Pause music in place and drop short one-shots. Returns true when music was
## actually playing (useful for tests/logs).
func pause_for_lifecycle(reason: String = "") -> bool:
	if music == null or _lifecycle_paused:
		return false
	_lifecycle_paused = true
	var was_playing := music.playing and not music.stream_paused
	if music.playing:
		music.stream_paused = true
	for voice in _voices:
		if voice.playing:
			voice.stop()
	# Verbose: lifecycle notifications are engine/platform dependent and must not
	# look like a failure when a host does not deliver them (see report).
	print_verbose("[audio] lifecycle=pause reason=%s music_playing=%s" % [reason, was_playing])
	return was_playing


## Resume the exact stream position that was paused. Returns true when music is
## playing again.
func resume_from_lifecycle(reason: String = "") -> bool:
	if music == null or not _lifecycle_paused:
		return false
	_lifecycle_paused = false
	# AudioStreamPlayer.playing turns false while stream_paused is set (Godot
	# suspends the playback), so unpause unconditionally instead of gating on it.
	if music.stream_paused:
		music.stream_paused = false
	print_verbose("[audio] lifecycle=resume reason=%s music_playing=%s pos=%.2f" % [
		reason, music.playing, music.get_playback_position()])
	return music.playing


func is_lifecycle_paused() -> bool:
	return _lifecycle_paused


func diagnostics() -> Dictionary:
	var voices := 0
	for voice in _voices:
		if voice.playing:
			voices += 1
	var master := AudioServer.get_bus_index("Master")
	return {"status": "ready", "backend": "native", "engine_backend": "godot", "mix": "full_mix",
		"platform": OS.get_name(), "banks": 0,
		"music_playing": music.playing, "music_key": music_key, "ui_voices": voices,
		"lifecycle_paused": _lifecycle_paused, "music_stream_paused": music.stream_paused,
		"master_volume": db_to_linear(AudioServer.get_bus_volume_db(master)),
		"master_muted": AudioServer.is_bus_mute(master),
		"music_volume": _music_volume,
		"sfx_volume": _sfx_volume,
		"ambience_volume": _ambience_volume,
		"ambience_pans": _ambience_pans.duplicate(),
		"timeline_ms": roundi(music.get_playback_position() * 1000.0)}
