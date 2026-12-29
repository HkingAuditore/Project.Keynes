extends "res://scripts/audio/game_audio_music_player.gd"

## Era suites and transitions for the GameAudio autoload.

## 石器时代交互式配乐组曲（v5 多地域轮播 + 独立局势平滑交叉过渡：荒原晨曦0s / 原野迁徙150.55s / 岩洞先民301.1s + 繁荣/紧张/战争）。
const STONE_AGE_SUITE_EVENT := "event:/Music/StoneAge/Suite"
const STONE_AGE_INTRO_MS := 0
const STONE_AGE_SECTION_MS := {
	0: 0,
	1: 0,
	2: 150550,
	3: 301100,
}

## 农耕时代交互式配乐组曲（v5 多地域轮播 + 独立局势平滑交叉过渡：探索曲1东亚0s / 曲2地中海150.55s / 曲3大河301.1s + 繁荣/紧张/战争）。
const AGRARIAN_AGE_SUITE_EVENT := "event:/Music/AgrarianAge/Suite"
const AGRARIAN_AGE_INTRO_MS := 0
const AGRARIAN_AGE_SECTION_MS := {
	0: 0,
	1: 0,
	2: 150550,
	3: 301100,
}

## 王国时代交互式配乐组曲（v5 多地域轮播 + 独立局势平滑交叉过渡：欧洲宫廷0s / 东方雅乐150.55s / 丝路行省301.1s + 繁荣/紧张/战争）。
const KINGDOM_AGE_SUITE_EVENT := "event:/Music/KingdomAge/Suite"
const KINGDOM_AGE_INTRO_MS := 0
const KINGDOM_AGE_SECTION_MS := {
	0: 0,
	1: 0,
	2: 150550,
	3: 301100,
}

## 帝国时代交互式配乐组曲（v5 多地域轮播 + 独立局势平滑交叉过渡：帝国苍穹0s / 四海交汇150.55s / 帝国黄昏301.1s + 繁荣/紧张/战争）。
const EMPIRE_AGE_SUITE_EVENT := "event:/Music/EmpireAge/Suite"
const EMPIRE_AGE_INTRO_MS := 0
const EMPIRE_AGE_SECTION_MS := {
	0: 0,
	1: 0,
	2: 150550,
	3: 301100,
}

var _stone_age_pop_tier := 0
var _agrarian_age_pop_tier := 0
var _kingdom_age_pop_tier := 0
var _empire_age_pop_tier := 0
const WORLD_SOUNDSCAPE_EVENT := "event:/Ambience/WorldSoundscape"
const _SOUNDSCAPE_PARAMS := {
	"ocean": "AmbOcean",
	"grassland": "AmbGrassland",
	"mountain": "AmbMountain",
	"jungle": "AmbJungle",
	"city": "AmbCity",
	"road": "AmbRoad",
	"frontline": "AmbFrontline",
	"rain": "AmbRain",
	"storm": "AmbStorm",
	"snow": "AmbSnow",
}

var _last_population_count := 0
var _handoff_tween: Tween = null
var _soundscape_inst: int = 0
var _soundscape_desc: int = 0
var _soundscape_weights := {
	"ocean": 0.0,
	"grassland": 0.0,
	"mountain": 0.0,
	"jungle": 0.0,
	"city": 0.0,
	"road": 0.0,
	"frontline": 0.0,
	"rain": 0.0,
	"storm": 0.0,
	"snow": 0.0,
}


## 时代升级礼乐与新时代主音乐尾韵无缝交棒：
## 礼乐独奏转调期间将新时代主音乐实例静音待命，待礼乐进入最后 ~2.6s 持续目标主和弦尾韵时
## 将新时代主音乐平滑淡入，避免两首曲子从第 0 秒硬叠打架。
func _schedule_transition_handoff_fade(delay_sec: float = 7.2, fade_sec: float = 2.4) -> void:
	if _native != null or _music == 0:
		return
	if _handoff_tween != null and is_instance_valid(_handoff_tween):
		_handoff_tween.kill()
		_handoff_tween = null
	var target_inst: int = _music
	ClassDB.class_call_static("StudioEventInstance", "set_volume", target_inst, 0.0)
	_handoff_tween = create_tween()
	_handoff_tween.tween_interval(maxf(0.0, delay_sec))
	_handoff_tween.tween_method(func(v: float) -> void:
		if _music == target_inst and target_inst != 0:
			ClassDB.class_call_static("StudioEventInstance", "set_volume", target_inst, v)
	, 0.0, 1.0, maxf(0.2, fade_sec)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


const MODERN_ERA_SUITE_EVENTS := {
	4: "event:/Music/ExplorationAge/Suite",
	5: "event:/Music/EnlightenmentAge/Suite",
	6: "event:/Music/SteamAge/Suite",
	7: "event:/Music/ElectricAge/Suite",
	8: "event:/Music/AtomicAge/Suite",
	9: "event:/Music/InformationAge/Suite",
	10: "event:/Music/IntelligenceAge/Suite",
}
const MODERN_ERA_SECTION_MS := {
	0: 0,
	1: 0,
	2: 150550,
	3: 301100,
}


## 时代推进驱动音乐。覆盖全 11 个时代（0 石器 .. 10 智能）的 v5 多地域轮播 + 局势平滑切换组曲。
## 首次进入会话时，若菜单已播放目标组曲则延续时间轴，否则从起点起播；
## 会话内时代升级（_era_index >= 0 且晋升）时先独奏 10s 同调转调升级礼乐，再在尾韵处平滑淡入新时代主音乐。
func set_era(era_index: int) -> bool:
	if era_index < 0:
		return false
	var clamped := clampi(era_index, 0, ERA_BANK_NAMES.size() - 1)
	var target_key := _era_suite_key(clamped)
	if (_music != 0 or (_native != null and _native.music.playing)) and _music_key == target_key:
		# 菜单组曲尚未绑定国家时代；接管时只认领时代，避免再次 seek 到引子。
		_era_index = clamped
		return true
	var prev_tension := _last_tension
	var prev_war := _last_war
	var prev_ceremony := _last_ceremony
	var prev_music_state := _last_music_state
	var prev_activity := _last_activity
	var advancing := _era_index >= 0 and clamped > _era_index
	var from_intro := not advancing
	if advancing:
		var transition := _era_transition_key(clamped)
		if not transition.is_empty():
			play_transition(transition)
	var ok := false
	match clamped:
		0:
			ok = play_stone_age_suite(from_intro, 0.0, _last_camera_zoom_ratio, 0)
		1:
			ok = play_agrarian_age_suite(from_intro, 0.0, _last_camera_zoom_ratio, 0)
		2:
			ok = play_kingdom_age_suite(from_intro, 0.0, _last_camera_zoom_ratio, 0)
		3:
			ok = play_empire_age_suite(from_intro, 0.0, _last_camera_zoom_ratio, 0)
		_:
			ok = play_modern_era_suite(clamped, from_intro, 0.0, _last_camera_zoom_ratio, 0)
	if ok:
		_era_index = clamped
		if advancing:
			_schedule_transition_handoff_fade()
		if _last_population_count > 0:
			update_active_suite_population_count(_last_population_count)
		set_active_suite_emotion(prev_tension, prev_war, prev_ceremony, true)
		set_active_suite_music_state(prev_music_state, prev_activity, true)
	return ok


func play_modern_era_suite(era_index: int, from_intro: bool = true, population_ratio: float = 0.0,
		camera_zoom_ratio: float = 0.5, loop_section: int = 0) -> bool:
	var clamped := clampi(era_index, 4, 10)
	if _native != null:
		return _play_native_suite(clamped, from_intro, loop_section)
	if status != "ready":
		return false
	if not _ensure_era_bank(clamped):
		return false
	var event_path: String = String(MODERN_ERA_SUITE_EVENTS.get(clamped, ""))
	var description := _music_description(event_path)
	if description == 0:
		return false
	var target_key := _era_suite_key(clamped)
	var created := _music == 0 or _music_key != target_key
	if created:
		stop_music()
		_music = int(ClassDB.class_call_static("StudioEventDescription", "create_instance", description))
		if _music == 0:
			return false
		_music_key = target_key
	var pop := clampf(population_ratio, 0.0, 1.0)
	var zoom := clampf(camera_zoom_ratio, 0.0, 1.0)
	var section := clampi(loop_section, 0, 3)
	_last_camera_zoom_ratio = zoom
	var start_ms: int = 0 if from_intro else int(MODERN_ERA_SECTION_MS.get(section, 0))
	ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name", _music, "Population", pop, created)
	ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name", _music, "CameraZoom", zoom, created)
	ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name", _music, "LoopSection", float(section), true)
	ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name", _music, "Tension", _last_tension, created)
	ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name", _music, "War", _last_war, created)
	ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name", _music, "Ceremony", _last_ceremony, created)
	if created:
		_apply_music_volume(_music)
		if int(ClassDB.class_call_static("StudioEventInstance", "start", _music)) != 0:
			stop_music()
			return false
	if created or section > 0:
		_ensure_suite_timeline_start(_music, start_ms)
	return true


func set_modern_era_loop_section(loop_section: int, jump_to_section: bool = false) -> bool:
	if _music == 0 or status != "ready":
		return false
	var clamped := clampi(loop_section, 0, 3)
	var ok := int(ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name",
		_music, "LoopSection", float(clamped), true)) == 0
	if ok and jump_to_section and clamped > 0:
		jump_stone_age_timeline_ms(int(MODERN_ERA_SECTION_MS.get(clamped, 0)))
	return ok


func _era_suite_key(era_index: int) -> StringName:
	match clampi(era_index, 0, 10):
		0: return &"stone_age_suite"
		1: return &"agrarian_age_suite"
		2: return &"kingdom_age_suite"
		3: return &"empire_age_suite"
		4: return &"exploration_age_suite"
		5: return &"enlightenment_age_suite"
		6: return &"steam_age_suite"
		7: return &"electric_age_suite"
		8: return &"atomic_age_suite"
		9: return &"information_age_suite"
		_: return &"intelligence_age_suite"


func _era_transition_key(era_index: int) -> StringName:
	match era_index:
		1: return &"trans_stone_to_agrarian"
		2: return &"trans_agrarian_to_kingdom"
		3: return &"trans_kingdom_to_empire"
		4: return &"trans_empire_to_exploration"
		5: return &"trans_exploration_to_enlightenment"
		6: return &"trans_enlightenment_to_steam"
		7: return &"trans_steam_to_electric"
		8: return &"trans_electric_to_atomic"
		9: return &"trans_atomic_to_information"
		10: return &"trans_information_to_intelligence"
	return &""


## 根据玩家国家当前总人口更新当前激活时代组曲的 Population 参数（带各时代专属双阈值滞回防抖）。
func update_active_suite_population_count(pop_count: int) -> float:
	_last_population_count = maxi(0, pop_count)
	if _native != null:
		# Population variants only exist inside the FMOD suites; the portable full
		# mix is a single authored layer. Never fall through to FMOD on Android.
		return 0.0
	match _music_key:
		&"stone_age_suite":
			return update_stone_age_population_count(_last_population_count)
		&"agrarian_age_suite":
			return update_agrarian_age_population_count(_last_population_count)
		&"kingdom_age_suite":
			return update_kingdom_age_population_count(_last_population_count)
		&"empire_age_suite":
			return update_empire_age_population_count(_last_population_count)
	return 0.0


## 设置当前激活时代组曲的「拉近/拉远地图变体」连续参数 CameraZoom (0.0=拉近聚落近景 .. 0.5=标准中景 .. 1.0=拉远大陆苍穹)。
func set_active_suite_camera_zoom(zoom_out_ratio: float, ignore_seek_speed: bool = false) -> bool:
	_last_camera_zoom_ratio = clampf(zoom_out_ratio, 0.0, 1.0)
	if _native != null:
		return false
	match _music_key:
		&"stone_age_suite":
			return set_stone_age_camera_zoom(_last_camera_zoom_ratio, ignore_seek_speed)
		&"agrarian_age_suite":
			return set_agrarian_age_camera_zoom(_last_camera_zoom_ratio, ignore_seek_speed)
		&"kingdom_age_suite":
			return set_kingdom_age_camera_zoom(_last_camera_zoom_ratio, ignore_seek_speed)
		&"empire_age_suite":
			return set_empire_age_camera_zoom(_last_camera_zoom_ratio, ignore_seek_speed)
	return false


## 当前时代组曲的情绪层控制（Tension / War / Ceremony 全时代透传）。
func set_active_suite_emotion(tension: float, war: float, ceremony: float,
		ignore_seek_speed: bool = false) -> bool:
	if _native != null:
		return false
	if _music == 0 or not String(_music_key).ends_with("_age_suite"):
		return false
	var values := {
		"Tension": clampf(tension, 0.0, 1.0),
		"War": clampf(war, 0.0, 1.0),
		"Ceremony": clampf(ceremony, 0.0, 1.0),
	}
	var ok := true
	for parameter_name in values:
		ok = int(ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name", _music,
			parameter_name, float(values[parameter_name]), ignore_seek_speed)) == 0 and ok
	_last_tension = values["Tension"]
	_last_war = values["War"]
	_last_ceremony = values["Ceremony"]
	return ok


## Music_v5 组曲在 FMOD 工程 Metadata/Event 里的单曲与状态区终点（毫秒）。
## explore_ends 为 3 首探索曲各自的终点，用于单曲尾声自然交棒与当前曲目索引追踪；
## state_ends 顺序为 [探索总终点, 繁荣/庆典终点, 紧张终点, 战争终点]。
const FMOD_SUITE_TIMELINE_MS := {
	&"stone_age_suite": {
		"explore_ends": [150047, 298094, 446141],
		"state_ends": [446141, 582168, 703201, 839228],
	},
	&"agrarian_age_suite": {
		"explore_ends": [150047, 298094, 446141],
		"state_ends": [446141, 582168, 703201, 839228],
	},
	&"kingdom_age_suite": {
		"explore_ends": [150047, 298094, 446089],
		"state_ends": [446089, 582168, 703201, 839228],
	},
	&"empire_age_suite": {
		"explore_ends": [150047, 298094, 446141],
		"state_ends": [446141, 582168, 703201, 839228],
	},
	&"exploration_age_suite": {
		"explore_ends": [150047, 298120, 446167],
		"state_ends": [446167, 582246, 703279, 839306],
	},
	&"enlightenment_age_suite": {
		"explore_ends": [144790, 285730, 424570],
		"state_ends": [424570, 558060, 675450, 810500],
	},
	&"steam_age_suite": {
		"explore_ends": [144890, 285530, 428620],
		"state_ends": [428620, 561520, 676910, 804250],
	},
	&"electric_age_suite": {
		"explore_ends": [144990, 285630, 420870],
		"state_ends": [420870, 552660, 670410, 797610],
	},
	&"atomic_age_suite": {
		"explore_ends": [136890, 276080, 414570],
		"state_ends": [414570, 545660, 657200, 785740],
	},
	&"information_age_suite": {
		"explore_ends": [142640, 279980, 421170],
		"state_ends": [421170, 548810, 665510, 789900],
	},
	&"intelligence_age_suite": {
		"explore_ends": [143640, 284990, 423130],
		"state_ends": [423130, 547370, 654960, 785400],
	},
}
## 尾声自然交棒提前量（毫秒）：在当前单曲最后 4.5s 触发 FMOD 交叉淡化，让前曲尾韵自然托起新曲。
const FMOD_HANDOFF_LEAD_MS := 4500
## 回绕兜底阈值（毫秒）：若帧卡顿导致错过尾声窗口，FMOD 内部回绕造成时间轴倒退超过 5s 时立刻交棒。
const FMOD_WRAP_DETECT_DROP_MS := 5000


func _process(delta: float) -> void:
	super._process(delta)
	if _native == null and _music != 0 and not _lifecycle_paused and FMOD_SUITE_TIMELINE_MS.has(_music_key):
		_poll_fmod_suite_handoff()


## 驱动离散音乐状态与活跃度：
## - 紧急切入/切出战争 (state == 3) 或显式 ignore_seek_speed 时，立刻触发平滑交叉淡化；
## - 常规局势切换（探索 / 繁荣 / 紧张 / 庆典）不打断正在播放的乐曲，排入 _pending_suite_state，
##   等当前单曲播放至尾声自然交棒（含回绕兜底），避免音乐放到一半被重置。
func set_active_suite_music_state(state: int, activity: float = -1.0,
		ignore_seek_speed: bool = false) -> bool:
	var clamped_state := clampi(state, 0, 4)
	_last_music_state = clamped_state
	if activity >= 0.0:
		_last_activity = clampf(activity, 0.0, 1.0)
	var urgent := ignore_seek_speed or clamped_state == 3 or _active_suite_state == 3
	if _native != null:
		return _native.set_music_state(clamped_state, urgent)
	if _music == 0:
		return false
	if activity >= 0.0:
		ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name", _music,
			"Activity", _last_activity, urgent)
	if not FMOD_SUITE_TIMELINE_MS.has(_music_key) or urgent:
		_pending_suite_state = -1
		return _commit_fmod_music_state(clamped_state, urgent)
	var active_track := 1 if _active_suite_state == 4 else _active_suite_state
	var target_track := 1 if clamped_state == 4 else clamped_state
	if target_track == active_track:
		_pending_suite_state = -1
		return true
	_pending_suite_state = clamped_state
	return true


func _commit_fmod_music_state(target_state: int, immediate: bool) -> bool:
	if _music == 0:
		return false
	var prev_active := _active_suite_state
	if target_state == 0 and prev_active != 0:
		_explore_entry_index = (_explore_entry_index + 1) % 3
		ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name", _music,
			"ExploreEntry", float(_explore_entry_index), true)
	var ok := int(ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name", _music,
		"MusicState", float(target_state), immediate)) == 0
	if ok:
		_active_suite_state = target_state
		_last_suite_timeline_ms = -1
		_handoff_lock_until_ms = Time.get_ticks_msec() + 4000
	return ok


func _poll_fmod_suite_handoff() -> void:
	if Time.get_ticks_msec() < _handoff_lock_until_ms:
		return
	var pos_ms := int(ClassDB.class_call_static("StudioEventInstance", "get_timeline_position", _music))
	if pos_ms < 0:
		return
	var meta: Dictionary = FMOD_SUITE_TIMELINE_MS[_music_key]
	var explore_ends: Array = meta["explore_ends"]
	var state_ends: Array = meta["state_ends"]
	if _active_suite_state == 0 and pos_ms < int(state_ends[0]):
		_update_explore_entry_from_timeline(pos_ms, explore_ends)
	var prev_pos := _last_suite_timeline_ms
	_last_suite_timeline_ms = pos_ms
	if _pending_suite_state < 0:
		return
	if int(round(float(ClassDB.class_call_static("StudioEventInstance", "get_parameter_by_name",
			_music, "LoopSection")))) != 0:
		return
	if _is_suite_handoff_ready(_active_suite_state, pos_ms, prev_pos, explore_ends, state_ends):
		var target := _pending_suite_state
		_pending_suite_state = -1
		_commit_fmod_music_state(target, true)


func _update_explore_entry_from_timeline(pos_ms: int, explore_ends: Array) -> void:
	if explore_ends.size() < 3:
		return
	# 相邻探索曲存在 2000ms 交叉重叠（Loop_B_Start = end_A - 2000），按曲目起点界定当前曲号。
	if pos_ms < int(explore_ends[0]) - 2000:
		_explore_entry_index = 0
	elif pos_ms < int(explore_ends[1]) - 2000:
		_explore_entry_index = 1
	else:
		_explore_entry_index = 2


static func _is_suite_handoff_ready(active_state: int, pos_ms: int, prev_pos_ms: int,
		explore_ends: Array, state_ends: Array) -> bool:
	if prev_pos_ms >= 0 and pos_ms < prev_pos_ms - FMOD_WRAP_DETECT_DROP_MS:
		return true
	var track_idx := 1 if active_state == 4 else clampi(active_state, 0, 3)
	if track_idx == 0:
		for end_val in explore_ends:
			var end_ms := int(end_val)
			if pos_ms >= end_ms - FMOD_HANDOFF_LEAD_MS and pos_ms <= end_ms + 500:
				return true
		return false
	if track_idx >= state_ends.size():
		return true
	var state_end := int(state_ends[track_idx])
	return pos_ms >= state_end - FMOD_HANDOFF_LEAD_MS and pos_ms <= state_end + 500


## 启动石器时代交互式配乐组曲。
## from_intro=true 时从 0.0s「刚进入游戏 · 荒原初醒」引子开始，播完自动滑入 12.8s..60.8s 常态循环；
## from_intro=false 时直接从 12.8s 常态循环起点切入。
func play_stone_age_suite(from_intro: bool = true, population_ratio: float = 0.0,
		camera_zoom_ratio: float = 0.5, loop_section: int = 0) -> bool:
	if _native != null:
		return _play_native_suite(0, from_intro, loop_section)
	if status != "ready":
		return false
	if not _ensure_era_bank(0):
		return false
	var description := _music_description(STONE_AGE_SUITE_EVENT)
	if description == 0:
		return false
	var created := _music == 0 or _music_key != &"stone_age_suite"
	if created:
		stop_music()
		_music = int(ClassDB.class_call_static("StudioEventDescription", "create_instance", description))
		if _music == 0:
			return false
		_music_key = &"stone_age_suite"
		_music_parameterized = false
		set_stone_age_population(population_ratio, true)
		set_stone_age_camera_zoom(camera_zoom_ratio, true)
		set_stone_age_loop_section(loop_section, false)
		_apply_music_volume(_music)
		if int(ClassDB.class_call_static("StudioEventInstance", "start", _music)) != 0:
			stop_music()
			return false
	else:
		set_stone_age_population(population_ratio, false)
		set_stone_age_camera_zoom(camera_zoom_ratio, false)
		set_stone_age_loop_section(loop_section, false)
	if created or loop_section > 0:
		var start_ms: int = STONE_AGE_INTRO_MS if from_intro else int(STONE_AGE_SECTION_MS.get(clampi(loop_section, 0, 3), 12800))
		_ensure_suite_timeline_start(_music, start_ms)
	return true


## 设置石器时代「人口阈值变体」连续参数 Population (0.0 .. 1.0)。
##   0.00 ~ 0.18: 零散采集者（仅基础骨笛/陶埙/石磬）
##   0.32 ~ 0.50: 聚落初成（部落兽皮帧鼓、木柷、果壳摇铃、猎弓低音律动渐入）
##   0.68 ~ 1.00: 氏族繁盛（氏族多声部呼麦/人声吟唱 + 高音双骨笛华彩对位渐入）
func set_stone_age_population(ratio: float, ignore_seek_speed: bool = false) -> bool:
	if _native != null:
		return false
	if _music == 0 or _music_key != &"stone_age_suite":
		return false
	return int(ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name",
		_music, "Population", clampf(ratio, 0.0, 1.0), ignore_seek_speed)) == 0


## 根据真实聚落人口数更新 Population 参数（内置双阈值滞回防抖，防止阈值边缘反复进出）：
##   Tier 1 (聚落律动轨): 满 300 人进入，跌破 240 人退出
##   Tier 2 (氏族繁盛轨): 满 800 人进入，跌破 680 人退出
func update_stone_age_population_count(pop_count: int) -> float:
	var p := maxi(0, pop_count)
	match _stone_age_pop_tier:
		0:
			if p >= 800:
				_stone_age_pop_tier = 2
			elif p >= 300:
				_stone_age_pop_tier = 1
		1:
			if p >= 800:
				_stone_age_pop_tier = 2
			elif p < 240:
				_stone_age_pop_tier = 0
		2:
			if p < 240:
				_stone_age_pop_tier = 0
			elif p < 680:
				_stone_age_pop_tier = 1
	var target_ratio := 0.0
	match _stone_age_pop_tier:
		0:
			target_ratio = clampf(float(p) / 300.0 * 0.16, 0.0, 0.16)
		1:
			target_ratio = clampf(0.42 + float(p - 240) / 560.0 * 0.10, 0.40, 0.52)
		2:
			target_ratio = clampf(0.84 + float(p - 680) / 520.0 * 0.16, 0.84, 1.0)
	set_stone_age_population(target_ratio, false)
	return target_ratio


## 设置石器时代「拉近/拉远地图变体」连续参数 CameraZoom (0.0 .. 1.0)。
##   0.00 (拉近地图): 近景篝火木柴噼啪 + 燧石打制石器 + 近场陶罐手鼓 + 高频清脆提亮
##   0.50 (标准中景): 均衡室内乐混音
##   1.00 (拉远地图): 高空旷野苍穹风声 + 远古泛音云层 + 大陆地平线低音 + 远景柔化滤波
func set_stone_age_camera_zoom(zoom_out_ratio: float, ignore_seek_speed: bool = false) -> bool:
	if _native != null:
		return false
	if _music == 0 or _music_key != &"stone_age_suite":
		return false
	return int(ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name",
		_music, "CameraZoom", clampf(zoom_out_ratio, 0.0, 1.0), ignore_seek_speed)) == 0


## 设置石器时代常态循环段落 LoopSection (0=三段自动轮转 A→B→C, 1=锁定循环A, 2=锁定循环B, 3=锁定循环C)。
func set_stone_age_loop_section(section: int, jump_immediately: bool = true) -> bool:
	if _native != null:
		return false
	if _music == 0 or _music_key != &"stone_age_suite":
		return false
	var clamped := clampi(section, 0, 3)
	var ok := int(ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name",
		_music, "LoopSection", float(clamped), true)) == 0
	if jump_immediately and clamped >= 1:
		jump_stone_age_timeline_ms(int(STONE_AGE_SECTION_MS.get(clamped, 12800)))
	return ok


## 跳转当前音乐事件的时间轴毫秒位置（用于试听台直接切入 Intro 或各段循环）。
func jump_stone_age_timeline_ms(timeline_ms: int) -> bool:
	_timeline_jump_seq += 1
	if _native != null:
		return false
	if _music == 0:
		return false
	return int(ClassDB.class_call_static("StudioEventInstance", "set_timeline_position",
		_music, maxi(0, timeline_ms))) == 0


## 启动农耕时代交互式配乐组曲。
## from_intro=true 时从 0.0s「刚进入游戏 · 晨曦开犁」引子开始，播完自动滑入 12.0s..57.0s 常态循环；
## from_intro=false 时直接从 12.0s 常态循环起点切入。
func play_agrarian_age_suite(from_intro: bool = true, population_ratio: float = 0.0,
		camera_zoom_ratio: float = 0.5, loop_section: int = 0) -> bool:
	if _native != null:
		return _play_native_suite(1, from_intro, loop_section)
	if status != "ready":
		return false
	if not _ensure_era_bank(1):
		return false
	var description := _music_description(AGRARIAN_AGE_SUITE_EVENT)
	if description == 0:
		return false
	var created := _music == 0 or _music_key != &"agrarian_age_suite"
	if created:
		stop_music()
		_music = int(ClassDB.class_call_static("StudioEventDescription", "create_instance", description))
		if _music == 0:
			return false
		_music_key = &"agrarian_age_suite"
		_music_parameterized = false
		set_agrarian_age_population(population_ratio, true)
		set_agrarian_age_camera_zoom(camera_zoom_ratio, true)
		set_agrarian_age_loop_section(loop_section, false)
		_apply_music_volume(_music)
		if int(ClassDB.class_call_static("StudioEventInstance", "start", _music)) != 0:
			stop_music()
			return false
	else:
		set_agrarian_age_population(population_ratio, false)
		set_agrarian_age_camera_zoom(camera_zoom_ratio, false)
		set_agrarian_age_loop_section(loop_section, false)
	if created or loop_section > 0:
		var start_ms: int = AGRARIAN_AGE_INTRO_MS if from_intro else int(AGRARIAN_AGE_SECTION_MS.get(clampi(loop_section, 0, 3), 12000))
		_ensure_suite_timeline_start(_music, start_ms)
	return true


## 设置农耕时代「人口阈值变体」连续参数 Population (0.0 .. 1.0)。
##   0.00 ~ 0.18: 初始农庄（仅竹笛/排箫/五弦古瑟/陶埙/青铜古铃）
##   0.32 ~ 0.50: 灌溉村落（春耕社祭土鼓、竹梆春杵、谷物沙锤、低音拨弦律动渐入）
##   0.68 ~ 1.00: 宗族城邑（丰收社祭人声合唱 + 青铜编铃华彩 + 高音双笛芦笙渐入）
func set_agrarian_age_population(ratio: float, ignore_seek_speed: bool = false) -> bool:
	if _native != null:
		return false
	if _music == 0 or _music_key != &"agrarian_age_suite":
		return false
	return int(ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name",
		_music, "Population", clampf(ratio, 0.0, 1.0), ignore_seek_speed)) == 0


## 根据农耕时代聚落人口数更新 Population 参数（内置双阈值滞回防抖）：
##   Tier 1 (灌溉村落律动轨): 满 600 人进入，跌破 480 人退出
##   Tier 2 (宗族城邑繁盛轨): 满 1600 人进入，跌破 1360 人退出
func update_agrarian_age_population_count(pop_count: int) -> float:
	var p := maxi(0, pop_count)
	match _agrarian_age_pop_tier:
		0:
			if p >= 1600:
				_agrarian_age_pop_tier = 2
			elif p >= 600:
				_agrarian_age_pop_tier = 1
		1:
			if p >= 1600:
				_agrarian_age_pop_tier = 2
			elif p < 480:
				_agrarian_age_pop_tier = 0
		2:
			if p < 480:
				_agrarian_age_pop_tier = 0
			elif p < 1360:
				_agrarian_age_pop_tier = 1
	var target_ratio := 0.0
	match _agrarian_age_pop_tier:
		0:
			target_ratio = clampf(float(p) / 600.0 * 0.16, 0.0, 0.16)
		1:
			target_ratio = clampf(0.42 + float(p - 480) / 1120.0 * 0.10, 0.40, 0.52)
		2:
			target_ratio = clampf(0.84 + float(p - 1360) / 1040.0 * 0.16, 0.84, 1.0)
	set_agrarian_age_population(target_ratio, false)
	return target_ratio


## 设置农耕时代「拉近/拉远地图变体」连续参数 CameraZoom (0.0 .. 1.0)。
##   0.00 (拉近地图): 水渠潺潺流水 + 石磨碾谷与连枷脱粒 + 田间晨鸟 + 高频清脆提亮
##   0.50 (标准中景): 丝竹田园室内乐均衡混音
##   1.00 (拉远地图): 沃野季风麦浪 + 天文历法星穹泛音 + 黄土地脉共鸣 + 远景柔化滤波
func set_agrarian_age_camera_zoom(zoom_out_ratio: float, ignore_seek_speed: bool = false) -> bool:
	if _native != null:
		return false
	if _music == 0 or _music_key != &"agrarian_age_suite":
		return false
	return int(ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name",
		_music, "CameraZoom", clampf(zoom_out_ratio, 0.0, 1.0), ignore_seek_speed)) == 0


## 设置农耕时代常态循环段落 LoopSection (0=三段自动轮转 A→B→C, 1=锁定循环A, 2=锁定循环B, 3=锁定循环C)。
func set_agrarian_age_loop_section(section: int, jump_immediately: bool = true) -> bool:
	if _native != null:
		return false
	if _music == 0 or _music_key != &"agrarian_age_suite":
		return false
	var clamped := clampi(section, 0, 3)
	var ok := int(ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name",
		_music, "LoopSection", float(clamped), true)) == 0
	if jump_immediately and clamped >= 1:
		jump_agrarian_age_timeline_ms(int(AGRARIAN_AGE_SECTION_MS.get(clamped, 12000)))
	return ok


## 跳转农耕时代音乐事件的时间轴毫秒位置。
func jump_agrarian_age_timeline_ms(timeline_ms: int) -> bool:
	return jump_stone_age_timeline_ms(timeline_ms)


## 单独播放「石器时代 ──► 农耕时代」时代升级礼乐过渡曲《破晓定居 · 迈入农耕》(9.6s)。
##   0.0s .. 2.4s: 告别荒原（D 调远古骨角号 + 石磬滚奏 + 陶埙）
##   2.4s .. 4.5s: 破晓铸铜（五弦古瑟刮奏转入 D 大调属和弦 + 第一声先秦青铜古铃 + 土鼓渐强滚奏）
##   4.5s .. 9.6s: 万象更新（辉煌解决至 G 五声田园大调，社祭丰收合唱 + 青铜编铃 + 竹笛排箫齐鸣）
func play_stone_to_agrarian_transition() -> bool:
	return play_transition(&"trans_stone_to_agrarian")


## 执行「石器时代 ──► 农耕时代」完整时代升级音乐演出：
##   1. 立即奏响时代升级过渡曲 `event:/Music/Transition/era_stone_to_agrarian`
##   2. 将旧的石器时代音乐淡出，并平滑切入农耕时代交互式组曲 `event:/Music/AgrarianAge/Suite`
func advance_stone_to_agrarian_suite(population_ratio: float = 0.04,
		camera_zoom_ratio: float = 0.5, from_intro: bool = false) -> bool:
	if status != "ready":
		return false
	var trans_ok := play_stone_to_agrarian_transition()
	var suite_ok := play_agrarian_age_suite(from_intro, population_ratio, camera_zoom_ratio, 0)
	if trans_ok and suite_ok:
		_schedule_transition_handoff_fade()
	return trans_ok and suite_ok


## 启动王国时代交互式配乐组曲 (53.20s @ 85.7 BPM, C 雅乐宫调)。
## from_intro=true 时从 0.0s「刚进入游戏 · 钟鸣鼎食」引子开始，播完自动滑入 11.2s..53.2s 常态循环；
## from_intro=false 时直接从 11.2s 常态循环起点切入。
func play_kingdom_age_suite(from_intro: bool = true, population_ratio: float = 0.0,
		camera_zoom_ratio: float = 0.5, loop_section: int = 0) -> bool:
	if _native != null:
		return _play_native_suite(2, from_intro, loop_section)
	if status != "ready":
		return false
	if not _ensure_era_bank(2):
		return false
	var description := _music_description(KINGDOM_AGE_SUITE_EVENT)
	if description == 0:
		return false
	var created := _music == 0 or _music_key != &"kingdom_age_suite"
	if created:
		stop_music()
		_music = int(ClassDB.class_call_static("StudioEventDescription", "create_instance", description))
		if _music == 0:
			return false
		_music_key = &"kingdom_age_suite"
		_music_parameterized = false
		set_kingdom_age_population(population_ratio, true)
		set_kingdom_age_camera_zoom(camera_zoom_ratio, true)
		set_kingdom_age_loop_section(loop_section, false)
		_apply_music_volume(_music)
		if int(ClassDB.class_call_static("StudioEventInstance", "start", _music)) != 0:
			stop_music()
			return false
	else:
		set_kingdom_age_population(population_ratio, false)
		set_kingdom_age_camera_zoom(camera_zoom_ratio, false)
		set_kingdom_age_loop_section(loop_section, false)
	if created or loop_section > 0:
		var start_ms: int = KINGDOM_AGE_INTRO_MS if from_intro else int(KINGDOM_AGE_SECTION_MS.get(clampi(loop_section, 0, 3), 16000))
		_ensure_suite_timeline_start(_music, start_ms)
	return true


## 设置王国时代「人口阈值变体」连续参数 Population (0.0 .. 1.0)。
func set_kingdom_age_population(ratio: float, ignore_seek_speed: bool = false) -> bool:
	if _native != null:
		return false
	if _music == 0 or _music_key != &"kingdom_age_suite":
		return false
	return int(ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name",
		_music, "Population", clampf(ratio, 0.0, 1.0), ignore_seek_speed)) == 0


## 根据王国时代城邦人口数更新 Population 参数（双阈值滞回防抖）：
##   Tier 1 (筑城首府律动轨): 满 1500 人进入，跌破 1200 人退出
##   Tier 2 (王畿盛世合唱轨): 满 4000 人进入，跌破 3400 人退出
func update_kingdom_age_population_count(pop_count: int) -> float:
	var p := maxi(0, pop_count)
	match _kingdom_age_pop_tier:
		0:
			if p >= 4000:
				_kingdom_age_pop_tier = 2
			elif p >= 1500:
				_kingdom_age_pop_tier = 1
		1:
			if p >= 4000:
				_kingdom_age_pop_tier = 2
			elif p < 1200:
				_kingdom_age_pop_tier = 0
		2:
			if p < 1200:
				_kingdom_age_pop_tier = 0
			elif p < 3400:
				_kingdom_age_pop_tier = 1
	var target_ratio := 0.0
	match _kingdom_age_pop_tier:
		0:
			target_ratio = clampf(float(p) / 1500.0 * 0.16, 0.0, 0.16)
		1:
			target_ratio = clampf(0.42 + float(p - 1200) / 2800.0 * 0.10, 0.40, 0.52)
		2:
			target_ratio = clampf(0.84 + float(p - 3400) / 2600.0 * 0.16, 0.84, 1.0)
	set_kingdom_age_population(target_ratio, false)
	return target_ratio


## 设置王国时代「拉近/拉远地图变体」连续参数 CameraZoom (0.0 .. 1.0)。
func set_kingdom_age_camera_zoom(zoom_out_ratio: float, ignore_seek_speed: bool = false) -> bool:
	if _native != null:
		return false
	if _music == 0 or _music_key != &"kingdom_age_suite":
		return false
	return int(ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name",
		_music, "CameraZoom", clampf(zoom_out_ratio, 0.0, 1.0), ignore_seek_speed)) == 0


## 设置王国时代常态循环段落 LoopSection (0=三段自动轮转, 1..3=锁定对应 50 秒循环块)。
func set_kingdom_age_loop_section(section: int, jump_immediately: bool = false) -> bool:
	if _native != null:
		return false
	if _music == 0 or _music_key != &"kingdom_age_suite":
		return false
	var clamped := clampi(section, 0, 3)
	var ok := int(ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name",
		_music, "LoopSection", float(clamped), false)) == 0
	if jump_immediately and clamped >= 1:
		jump_kingdom_age_timeline_ms(int(KINGDOM_AGE_SECTION_MS.get(clamped, 11200)))
	return ok


func jump_kingdom_age_timeline_ms(timeline_ms: int) -> bool:
	return jump_stone_age_timeline_ms(timeline_ms)


## 单独播放「农耕时代 ──► 王国时代」时代升级礼乐过渡曲《铸鼎立邦 · 礼乐初成》(9.6s)。
func play_agrarian_to_kingdom_transition() -> bool:
	return play_transition(&"trans_agrarian_to_kingdom")


## 执行「农耕时代 ──► 王国时代」完整时代升级音乐演出。
func advance_agrarian_to_kingdom_suite(population_ratio: float = 0.04,
		camera_zoom_ratio: float = 0.5, from_intro: bool = false) -> bool:
	if status != "ready":
		return false
	var trans_ok := play_agrarian_to_kingdom_transition()
	var suite_ok := play_kingdom_age_suite(from_intro, population_ratio, camera_zoom_ratio, 0)
	if trans_ok and suite_ok:
		_schedule_transition_handoff_fade()
	return trans_ok and suite_ok


## 启动帝国时代交互式配乐组曲（Intro + 三段 50 秒循环，F 大调交响调式）。
## from_intro=true 时从 0.0s 引子开始，随后进入 15.0s..165.0s 常态循环；
## from_intro=false 时直接从 15.0s 常态循环起点切入。
func play_empire_age_suite(from_intro: bool = true, population_ratio: float = 0.0,
		camera_zoom_ratio: float = 0.5, loop_section: int = 0) -> bool:
	if _native != null:
		return _play_native_suite(3, from_intro, loop_section)
	if status != "ready":
		return false
	if not _ensure_era_bank(3):
		return false
	var description := _music_description(EMPIRE_AGE_SUITE_EVENT)
	if description == 0:
		return false
	var created := _music == 0 or _music_key != &"empire_age_suite"
	if created:
		stop_music()
		_music = int(ClassDB.class_call_static("StudioEventDescription", "create_instance", description))
		if _music == 0:
			return false
		_music_key = &"empire_age_suite"
		_music_parameterized = false
		set_empire_age_population(population_ratio, true)
		set_empire_age_camera_zoom(camera_zoom_ratio, true)
		set_empire_age_loop_section(loop_section, false)
		_apply_music_volume(_music)
		if int(ClassDB.class_call_static("StudioEventInstance", "start", _music)) != 0:
			stop_music()
			return false
	else:
		set_empire_age_population(population_ratio, false)
		set_empire_age_camera_zoom(camera_zoom_ratio, false)
		set_empire_age_loop_section(loop_section, false)
	if created or loop_section > 0:
		var start_ms: int = EMPIRE_AGE_INTRO_MS if from_intro else int(EMPIRE_AGE_SECTION_MS.get(clampi(loop_section, 0, 3), 15000))
		_ensure_suite_timeline_start(_music, start_ms)
	return true


## 设置帝国时代「人口阈值变体」连续参数 Population (0.0 .. 1.0)。
func set_empire_age_population(ratio: float, ignore_seek_speed: bool = false) -> bool:
	if _native != null:
		return false
	if _music == 0 or _music_key != &"empire_age_suite":
		return false
	return int(ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name",
		_music, "Population", clampf(ratio, 0.0, 1.0), ignore_seek_speed)) == 0


## 根据帝国时代大都会人口数更新 Population 参数（双阈值滞回防抖）：
##   Tier 1 (繁华都护府律动轨): 满 4000 人进入，跌破 3200 人退出
##   Tier 2 (盛世帝京交响合唱轨): 满 10000 人进入，跌破 8500 人退出
func update_empire_age_population_count(pop_count: int) -> float:
	var p := maxi(0, pop_count)
	match _empire_age_pop_tier:
		0:
			if p >= 10000:
				_empire_age_pop_tier = 2
			elif p >= 4000:
				_empire_age_pop_tier = 1
		1:
			if p >= 10000:
				_empire_age_pop_tier = 2
			elif p < 3200:
				_empire_age_pop_tier = 0
		2:
			if p < 3200:
				_empire_age_pop_tier = 0
			elif p < 8500:
				_empire_age_pop_tier = 1
	var target_ratio := 0.0
	match _empire_age_pop_tier:
		0:
			target_ratio = clampf(float(p) / 4000.0 * 0.16, 0.0, 0.16)
		1:
			target_ratio = clampf(0.42 + float(p - 3200) / 6800.0 * 0.10, 0.40, 0.52)
		2:
			target_ratio = clampf(0.84 + float(p - 8500) / 6500.0 * 0.16, 0.84, 1.0)
	set_empire_age_population(target_ratio, false)
	return target_ratio


## 设置帝国时代「拉近/拉远地图变体」连续参数 CameraZoom (0.0 .. 1.0)。
func set_empire_age_camera_zoom(zoom_out_ratio: float, ignore_seek_speed: bool = false) -> bool:
	if _native != null:
		return false
	if _music == 0 or _music_key != &"empire_age_suite":
		return false
	return int(ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name",
		_music, "CameraZoom", clampf(zoom_out_ratio, 0.0, 1.0), ignore_seek_speed)) == 0


## 设置帝国时代常态循环段落 LoopSection (0=三段自动轮转, 1..3=锁定对应 50 秒循环块)。
func set_empire_age_loop_section(section: int, jump_immediately: bool = false) -> bool:
	if _native != null:
		return false
	if _music == 0 or _music_key != &"empire_age_suite":
		return false
	var clamped := clampi(section, 0, 3)
	var ok := int(ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name",
		_music, "LoopSection", float(clamped), false)) == 0
	if jump_immediately and clamped >= 1:
		jump_empire_age_timeline_ms(int(EMPIRE_AGE_SECTION_MS.get(clamped, 10400)))
	return ok


func jump_empire_age_timeline_ms(timeline_ms: int) -> bool:
	return jump_stone_age_timeline_ms(timeline_ms)


## 单独播放「王国时代 ──► 帝国时代」时代升级礼乐过渡曲《四海一统 · 万邦来朝》(9.6s)。
func play_kingdom_to_empire_transition() -> bool:
	return play_transition(&"trans_kingdom_to_empire")


## 执行「王国时代 ──► 帝国时代」完整时代升级音乐演出。
func advance_kingdom_to_empire_suite(population_ratio: float = 0.04,
		camera_zoom_ratio: float = 0.5, from_intro: bool = false) -> bool:
	if status != "ready":
		return false
	var trans_ok := play_kingdom_to_empire_transition()
	var suite_ok := play_empire_age_suite(from_intro, population_ratio, camera_zoom_ratio, 0)
	if trans_ok and suite_ok:
		_schedule_transition_handoff_fade()
	return trans_ok and suite_ok


func diagnostics() -> Dictionary:
	if _native != null:
		return _native.diagnostics()
	if status != "ready":
		return {"status": status, "backend": backend}
	ClassDB.class_call_static("StudioSystem", "flush_commands", _system)
	var ui_voices := 0
	for description in _ui_descriptions.values():
		ui_voices += int(ClassDB.class_call_static("StudioEventDescription", "get_instance_count", description))
	var active_pop_tier := _stone_age_pop_tier
	match _music_key:
		&"agrarian_age_suite":
			active_pop_tier = _agrarian_age_pop_tier
		&"kingdom_age_suite":
			active_pop_tier = _kingdom_age_pop_tier
		&"empire_age_suite":
			active_pop_tier = _empire_age_pop_tier
	return {"status": status, "backend": backend, "banks": _banks.size() + _era_banks.size(),
		"era_banks": _era_banks.size(), "music_playing": _music != 0,
		"music_key": _music_key,
		"ui_voices": ui_voices,
		"spatial": _spatial_enabled,
		"master_volume": ClassDB.class_call_static("StudioBus", "get_volume", _master),
		"master_muted": ClassDB.class_call_static("StudioBus", "get_mute", _master),
		"master_paused": bool(ClassDB.class_call_static("StudioBus", "get_paused", _master)) if _master != 0 else false,
		"lifecycle_paused": _lifecycle_paused,
		"mixer_suspended": _mixer_suspended,
		"music_volume": ClassDB.class_call_static("StudioEventInstance", "get_volume", _music) if _music != 0 else _music_volume,
		"sfx_volume": _sfx_volume,
		"ambience_volume": _ambience_volume,
		"tension": ClassDB.class_call_static("StudioEventInstance", "get_parameter_by_name", _music, "Tension") if _music != 0 else 0.0,
		"war": ClassDB.class_call_static("StudioEventInstance", "get_parameter_by_name", _music, "War") if _music != 0 else 0.0,
		"ceremony": ClassDB.class_call_static("StudioEventInstance", "get_parameter_by_name", _music, "Ceremony") if _music != 0 else 0.0,
		"music_state": int(round(float(ClassDB.class_call_static("StudioEventInstance", "get_parameter_by_name", _music, "MusicState")))) if _music != 0 else 0,
		"active_suite_state": _active_suite_state,
		"pending_suite_state": _pending_suite_state,
		"explore_entry": int(round(float(ClassDB.class_call_static("StudioEventInstance", "get_parameter_by_name", _music, "ExploreEntry")))) if _music != 0 else 0,
		"population": ClassDB.class_call_static("StudioEventInstance", "get_parameter_by_name", _music, "Population") if _music != 0 else 0.0,
		"camera_zoom": ClassDB.class_call_static("StudioEventInstance", "get_parameter_by_name", _music, "CameraZoom") if _music != 0 else 0.5,
		"loop_section": int(round(float(ClassDB.class_call_static("StudioEventInstance", "get_parameter_by_name", _music, "LoopSection")))) if _music != 0 else 0,
		"pop_tier": active_pop_tier,
		"stone_pop_tier": _stone_age_pop_tier,
		"agrarian_pop_tier": _agrarian_age_pop_tier,
		"kingdom_pop_tier": _kingdom_age_pop_tier,
		"empire_pop_tier": _empire_age_pop_tier,
		"timeline_ms": ClassDB.class_call_static("StudioEventInstance", "get_timeline_position", _music) if _music != 0 else 0}


func _on_audio_volumes_updated() -> void:
	super._on_audio_volumes_updated()
	_apply_ambience_volume(_soundscape_inst)


## 启动镜头空间声景（6 路生态/人文无缝循环 BGS + 左右声场散射点状 SE）。
func start_world_soundscape() -> bool:
	if _native != null:
		return status == "ready"
	if status != "ready":
		return false
	if _soundscape_inst != 0:
		return true
	if _soundscape_desc == 0:
		_soundscape_desc = int(ClassDB.class_call_static("StudioSystem", "get_event", _system, WORLD_SOUNDSCAPE_EVENT))
	if _soundscape_desc == 0:
		return false
	_soundscape_inst = int(ClassDB.class_call_static("StudioEventDescription", "create_instance", _soundscape_desc))
	if _soundscape_inst == 0:
		return false
	_apply_ambience_volume(_soundscape_inst)
	ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name", _soundscape_inst, "CameraZoom", _last_camera_zoom_ratio, true)
	for key in _SOUNDSCAPE_PARAMS.keys():
		ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name", _soundscape_inst, _SOUNDSCAPE_PARAMS[key], float(_soundscape_weights.get(key, 0.0)), true)
	ClassDB.class_call_static("StudioEventInstance", "start", _soundscape_inst)
	return true


## 停止镜头空间声景（平滑淡出）。
func stop_world_soundscape() -> void:
	if _native != null:
		_native.stop_soundscape()
	if _soundscape_inst != 0:
		ClassDB.class_call_static("StudioEventInstance", "stop", _soundscape_inst, 0)
		ClassDB.class_call_static("StudioEventInstance", "release", _soundscape_inst)
		_soundscape_inst = 0


## 更新空间声景各生态/人文权重（ocean/grassland/mountain/jungle/city/road，均在 0..1）、
## 镜头缩放比与可选的各生态水平声像（-1.0 左 .. +1.0 右）。
func update_world_soundscape(weights: Dictionary, camera_zoom_ratio: float = -1.0, ignore_seek_speed: bool = false, pans: Dictionary = {}) -> bool:
	if _native != null:
		if camera_zoom_ratio >= 0.0:
			_last_camera_zoom_ratio = clampf(camera_zoom_ratio, 0.0, 1.0)
		return _native.update_soundscape(weights, _last_camera_zoom_ratio, pans)
	if status != "ready":
		return false
	if _soundscape_inst == 0 and not start_world_soundscape():
		return false
	if camera_zoom_ratio >= 0.0:
		_last_camera_zoom_ratio = clampf(camera_zoom_ratio, 0.0, 1.0)
	ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name", _soundscape_inst, "CameraZoom", _last_camera_zoom_ratio, ignore_seek_speed)
	for key in _SOUNDSCAPE_PARAMS.keys():
		if weights.has(key):
			var v := clampf(float(weights[key]), 0.0, 1.0)
			_soundscape_weights[key] = v
			ClassDB.class_call_static("StudioEventInstance", "set_parameter_by_name", _soundscape_inst, _SOUNDSCAPE_PARAMS[key], v, ignore_seek_speed)
	return true


func _exit_tree() -> void:
	if _lifecycle_paused or _mixer_suspended:
		resume_from_lifecycle("exit_tree")
	stop_world_soundscape()
	stop_music()
	_release_banks()
