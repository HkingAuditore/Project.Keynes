extends SceneTree

const AggregatorScript = preload("res://scripts/audio/music_situation_aggregator.gd")
const AudioPlatformScript = preload("res://scripts/audio/game_audio_platform.gd")
const AudioServiceScript = preload("res://scripts/audio/game_audio_service.gd")

var _failed := false


func _init() -> void:
	_check(is_equal_approx(AggregatorScript.social_pressure_score(4), 0.0),
		"social pressure level 4 is calm")
	_check(is_equal_approx(AggregatorScript.social_pressure_score(0), 1.0),
		"social pressure level 0 is maximum tension")
	_check(is_equal_approx(AggregatorScript.near_weight_for_camera_zoom(0.60), 0.0),
		"far camera disables local weight")
	_check(is_equal_approx(AggregatorScript.near_weight_for_camera_zoom(0.35), 1.0),
		"near camera enables local weight")
	var risks := PackedFloat32Array([0.0, 0.2, 0.4, 0.8, 1.0])
	var aggregate := AggregatorScript.aggregate_risk_values(risks)
	_check(aggregate > 0.65 and aggregate < 0.90,
		"local risk combines P90 and mean")
	_check(AggregatorScript.aggregate_risk_values(PackedFloat32Array()) == 0.0,
		"empty local sample is neutral")
	_check(AggregatorScript.desired_music_state(0.1, 0.0, 0.0, 0.1) == AggregatorScript.MUSIC_STATE_EXPLORE,
		"calm situation maps to Explore state")
	_check(AggregatorScript.desired_music_state(0.2, 0.0, 0.0, 0.6) == AggregatorScript.MUSIC_STATE_PROSPERITY,
		"high activity with calm tension maps to Prosperity state")
	_check(AggregatorScript.desired_music_state(0.7, 0.0, 0.0, 0.2) == AggregatorScript.MUSIC_STATE_TENSION,
		"high tension maps to Tension state")
	_check(AggregatorScript.desired_music_state(0.6, 0.6, 0.0, 0.5) == AggregatorScript.MUSIC_STATE_WAR,
		"war pressure takes priority and maps to War state")
	_check(AggregatorScript.desired_music_state(0.2, 0.0, 0.7, 0.3) == AggregatorScript.MUSIC_STATE_CEREMONY,
		"high ceremony maps to Ceremony state")
	# Hysteresis bands keep active state tracks from thrashing around entry thresholds.
	_check(AggregatorScript.desired_music_state(0.50, 0.0, 0.0, 0.2, AggregatorScript.MUSIC_STATE_EXPLORE) == AggregatorScript.MUSIC_STATE_EXPLORE,
		"mid tension below entry threshold stays in Explore")
	_check(AggregatorScript.desired_music_state(0.50, 0.0, 0.0, 0.2, AggregatorScript.MUSIC_STATE_TENSION) == AggregatorScript.MUSIC_STATE_TENSION,
		"mid tension above exit threshold sustains Tension")
	_check(AggregatorScript.desired_music_state(0.48, 0.0, 0.0, 0.48, AggregatorScript.MUSIC_STATE_PROSPERITY) == AggregatorScript.MUSIC_STATE_PROSPERITY,
		"hysteresis band sustains Prosperity without snapping back to Explore")
	_check(AggregatorScript.desired_music_state(0.1, 0.0, 0.38, 0.2, AggregatorScript.MUSIC_STATE_CEREMONY) == AggregatorScript.MUSIC_STATE_CEREMONY,
		"hysteresis band sustains Ceremony without cutting out immediately")
	var opening_score := AggregatorScript.prosperity_score_from_summary({
		"ok": true, "population": 200, "resident_population": 200,
		"owner_employed": 40, "employee_employed": 60,
		"satisfaction_q16": int(0.55 * 65536.0),
		"income_per_day": 100, "expense_per_day": 100,
		"utilization_q16": int(0.45 * 65536.0),
		"building_suspended_units": 0,
	}, 200)
	_check(opening_score < 0.55, "idle opening summary stays below Prosperity threshold")
	var booming_score := AggregatorScript.prosperity_score_from_summary({
		"ok": true, "population": 360, "resident_population": 360,
		"owner_employed": 90, "employee_employed": 210,
		"satisfaction_q16": int(0.84 * 65536.0),
		"income_per_day": 280, "expense_per_day": 200,
		"utilization_q16": int(0.80 * 65536.0),
		"building_suspended_units": 0,
	}, 200)
	_check(booming_score >= 0.55, "booming player economy crosses Prosperity threshold")
	_test_active_player_war_count()
	_test_war_music_lifecycle()
	_test_tension_music_lifecycle()
	_test_suite_handoff_window()
	_test_map_event_zoom_attenuation()
	print("MUSIC_SITUATION_AGGREGATOR_TEST_OK=", not _failed)
	quit(1 if _failed else 0)


func _test_active_player_war_count() -> void:
	_check(AggregatorScript.active_player_war_count({"ok": false, "wars": [
		{"attacker_slot": 0, "defender_slot": 1},
	]}, 0) == 0,
		"non-ok military snapshot reports zero active wars")
	var snap := {
		"ok": true,
		"country": 101,
		"country_slot": 2,
		"wars": [
			{"active": false, "attacker_slot": 2, "defender_slot": 1},
			{"attacker_slot": 0, "defender_slot": 1},
			{"attacker_slot": 2, "defender_slot": 3},
			{"attacker_slot": 4, "defender_slot": 2},
			{"attacker": 1, "defender": 2},
		],
	}
	_check(AggregatorScript.active_player_war_count(snap, 2) == 2,
		"counts canonical active wars where player is attacker or defender and ignores inactive or AI-only wars")
	_check(AggregatorScript.active_player_war_count(snap, -1) == 2,
		"falls back to snapshot country_slot rather than the country handle")


class _StubMap extends RefCounted:
	var country_slot_arr := PackedInt32Array([0, 1, 2])
	var visible_arr := PackedByteArray([1, 1, 1])
	var weather_type_arr := PackedByteArray([WeatherType.WT.CLEAR, WeatherType.WT.CLEAR, WeatherType.WT.CLEAR])
	var weather_intensity_arr := PackedFloat32Array([0.0, 0.0, 0.0])
	var width := 3
	var height := 1
	func cell_count() -> int:
		return 3


class _StubEventBus extends RefCounted:
	var _events: Array[Dictionary] = []
	var _next_id := 1
	func push(event_type: int, i0: int, i1: int, cell_idx: int = -1, entity_handle: int = 0) -> void:
		_events.append({
			"id": _next_id,
			"type": event_type,
			"handle": entity_handle,
			"i0": i0,
			"i1": i1,
			"cell": cell_idx,
		})
		_next_id += 1
	func poll_events(_consumer_id: StringName, _limit: int, _mask: int, _include_old: bool, cursor: int) -> Dictionary:
		var types := PackedInt32Array()
		var handles := PackedInt64Array()
		var cells := PackedInt32Array()
		var p0 := PackedInt32Array()
		var p1 := PackedInt32Array()
		var p3 := PackedInt32Array()
		var last_id := cursor
		for ev in _events:
			if int(ev["id"]) <= cursor:
				continue
			types.append(int(ev["type"]))
			handles.append(int(ev.get("handle", 0)))
			cells.append(int(ev["cell"]))
			p0.append(int(ev["i0"]))
			p1.append(int(ev["i1"]))
			p3.append(0)
			last_id = int(ev["id"])
		return {
			"count": types.size(),
			"last_event_id": last_id,
			"type": types,
			"entity_handle": handles,
			"cell_idx": cells,
			"payload_i0": p0,
			"payload_i1": p1,
			"payload_i3": p3,
		}


class _StubMilitary extends RefCounted:
	var wars: Array = []
	var player_slot := 0
	func is_configured() -> bool:
		return true
	func country_snapshot(country: int) -> Dictionary:
		return {
			"ok": true,
			"country": country,
			"country_slot": player_slot,
			"wars": wars,
		}


class _StubGenerator extends RefCounted:
	var event_bus: _StubEventBus
	var military: _StubMilitary
	func get_economy_facade():
		return null
	func get_gameplay_event_bus():
		return event_bus
	func get_military_facade():
		return military


class _StubRuntimeHost extends RefCounted:
	var map := _StubMap.new()
	var slot := 0
	var hex_size := 22.0
	func current_map():
		return map
	func player_country_slot() -> int:
		return slot
	func is_fog_of_war_enabled() -> bool:
		return false


class _StubPlayerController extends RefCounted:
	var military: _StubMilitary
	var _camera = null
	var _ui_manager = null
	func get_player_country_handle() -> int:
		return 101
	func get_military_facade():
		return military


func _advance(agg, seconds: float, step: float = 0.05) -> void:
	var remaining := seconds
	while remaining > 0.0:
		var dt := minf(step, remaining)
		agg.process_audio_update(dt)
		remaining -= dt


func _test_war_music_lifecycle() -> void:
	var host := _StubRuntimeHost.new()
	var bus := _StubEventBus.new()
	var mil := _StubMilitary.new()
	var gen := _StubGenerator.new()
	gen.event_bus = bus
	gen.military = mil
	var ctrl := _StubPlayerController.new()
	ctrl.military = mil

	# 1. AI-only war must not trigger player war music.
	mil.wars = [{"attacker_slot": 1, "defender_slot": 2}]
	var agg = AggregatorScript.new()
	agg.configure(host, gen, ctrl)
	bus.push(GameplayEventBus.EVENT_MILITARY_WAR_DECLARED, 1, 2)
	agg.refresh_global_from_commit()
	_advance(agg, 3.0)
	_check(agg.music_state() != AggregatorScript.MUSIC_STATE_WAR,
		"AI-only war does not enter War music state")

	# 2. Single player war declaration event (even without snapshot wars) crosses War threshold.
	mil.wars = []
	var agg_event_only = AggregatorScript.new()
	agg_event_only.configure(host, gen, ctrl)
	bus.push(GameplayEventBus.EVENT_MILITARY_WAR_DECLARED, 0, 1)
	agg_event_only.refresh_global_from_commit()
	_advance(agg_event_only, 1.5)
	_check(agg_event_only.music_state() == AggregatorScript.MUSIC_STATE_WAR,
		"single player WAR_DECLARED event crosses threshold into War music state")

	# 3. Active war in committed military snapshot sustains War music across 60s without new events
	#    (covers cold load into an ongoing war and lulls between battles).
	mil.wars = [
		{"attacker_slot": 0, "defender_slot": 1},
		{"attacker_slot": 2, "defender_slot": 0},
	]
	var agg_ongoing = AggregatorScript.new()
	agg_ongoing.configure(host, gen, ctrl)
	_check(int(agg_ongoing.diagnostics().get("active_war_count", 0)) == 2,
		"committed military country snapshot supplies the ongoing war count")
	_advance(agg_ongoing, 2.0)
	_check(agg_ongoing.music_state() == AggregatorScript.MUSIC_STATE_WAR,
		"active war in committed snapshot enters War music state without needing a fresh event")
	_advance(agg_ongoing, 60.0)
	_check(agg_ongoing.music_state() == AggregatorScript.MUSIC_STATE_WAR,
		"ongoing war stays in War music state after 60s lull between battles")

	# 4. Ending one war while another remains active keeps War music playing.
	mil.wars = [
		{"attacker_slot": 2, "defender_slot": 0},
	]
	bus.push(GameplayEventBus.EVENT_MILITARY_WAR_ENDED, 0, 1)
	agg_ongoing.refresh_global_from_commit()
	_advance(agg_ongoing, 5.0)
	_check(agg_ongoing.music_state() == AggregatorScript.MUSIC_STATE_WAR,
		"ending one war while another is still active keeps War music state")

	# 5. Ending all wars releases War music smoothly without waiting full hold duration.
	mil.wars = []
	bus.push(GameplayEventBus.EVENT_MILITARY_WAR_ENDED, 2, 0)
	agg_ongoing.refresh_global_from_commit()
	_advance(agg_ongoing, 15.0)
	_check(agg_ongoing.music_state() != AggregatorScript.MUSIC_STATE_WAR,
		"ending all wars exits War music state smoothly")


func _test_tension_music_lifecycle() -> void:
	# 1. Weather outside player territory (or mild rain/fog inside) does not raise weather pressure.
	var slots := PackedInt32Array([0, 0, 1, 2])
	var types := PackedByteArray([WeatherType.WT.RAIN, WeatherType.WT.FOG, WeatherType.WT.STORM, WeatherType.WT.BLIZZARD])
	var intensities := PackedFloat32Array([0.9, 0.8, 1.0, 1.0])
	_check(is_equal_approx(AggregatorScript.player_territory_weather_pressure(slots, types, intensities, 0), 0.0),
		"foreign storms and mild player rain/fog produce zero weather pressure")

	var severe_types := PackedByteArray([WeatherType.WT.BLIZZARD, WeatherType.WT.STORM, WeatherType.WT.CLEAR, WeatherType.WT.CLEAR])
	var severe_intensities := PackedFloat32Array([0.85, 0.80, 0.0, 0.0])
	var severe_wp := AggregatorScript.player_territory_weather_pressure(slots, severe_types, severe_intensities, 0)
	_check(severe_wp > 0.75, "severe weather on player territory raises weather pressure")

	# 2. Severe social unrest alone reaches Tension without needing weather or near-camera zoom.
	var host := _StubRuntimeHost.new()
	var bus := _StubEventBus.new()
	var mil := _StubMilitary.new()
	var gen := _StubGenerator.new()
	gen.event_bus = bus
	gen.military = mil
	var ctrl := _StubPlayerController.new()
	ctrl.military = mil

	var agg = AggregatorScript.new()
	agg.configure(host, gen, ctrl)
	# Level 0 social pressure (score=1.0) + deterioration crisis impulse crosses urgent threshold immediately.
	bus.push(GameplayEventBus.EVENT_ECONOMY_SOCIAL_PRESSURE, 0, 0, 0)
	agg.refresh_global_from_commit()
	_advance(agg, 4.0)
	_check(agg.music_state() == AggregatorScript.MUSIC_STATE_TENSION,
		"severe social unrest enters Tension state promptly without waiting 48s or needing weather")

	# 3. Even after crisis impulse fully decays, persistent level-0 social pressure stays in Tension.
	_advance(agg, 60.0)
	_check(agg.music_state() == AggregatorScript.MUSIC_STATE_TENSION,
		"persistent severe social pressure sustains Tension state after crisis impulse decays")

	# 4. Distant storm on non-player cells does not trigger Tension for a calm player.
	var calm_bus := _StubEventBus.new()
	var calm_gen := _StubGenerator.new()
	calm_gen.event_bus = calm_bus
	calm_gen.military = mil
	var agg_calm = AggregatorScript.new()
	host.map.weather_type_arr = PackedByteArray([WeatherType.WT.CLEAR, WeatherType.WT.STORM, WeatherType.WT.BLIZZARD])
	host.map.weather_intensity_arr = PackedFloat32Array([0.0, 1.0, 1.0])
	agg_calm.configure(host, calm_gen, ctrl)
	agg_calm.refresh_global_from_commit()
	_advance(agg_calm, 55.0)
	_check(agg_calm.music_state() == AggregatorScript.MUSIC_STATE_EXPLORE,
		"distant storms outside player territory keep calm player in Explore state")

	# 5. Adopting a normal technology must not interrupt Explore into Ceremony for 48s.
	calm_bus.push(GameplayEventBus.EVENT_TECHNOLOGY_ADOPTED, 0, 0, -1, 101)
	agg_calm.refresh_global_from_commit()
	_advance(agg_calm, 2.0)
	_check(agg_calm.music_state() == AggregatorScript.MUSIC_STATE_EXPLORE,
		"adopting a regular technology keeps Explore playlist playing instead of cutting to Ceremony")

	# 6. Stray battle resolution events in peacetime must not hijack music into War.
	mil.wars = []
	var peace_bus := _StubEventBus.new()
	var peace_gen := _StubGenerator.new()
	peace_gen.event_bus = peace_bus
	peace_gen.military = mil
	var agg_peace = AggregatorScript.new()
	host.map.weather_type_arr = PackedByteArray([WeatherType.WT.CLEAR, WeatherType.WT.CLEAR, WeatherType.WT.CLEAR])
	host.map.weather_intensity_arr = PackedFloat32Array([0.0, 0.0, 0.0])
	agg_peace.configure(host, peace_gen, ctrl)
	peace_bus.push(GameplayEventBus.EVENT_MILITARY_BATTLE_RESOLVED, 0, 1, 0)
	peace_bus.push(GameplayEventBus.EVENT_MILITARY_BATTLE_RESOLVED, 0, 1, 0)
	agg_peace.refresh_global_from_commit()
	_advance(agg_peace, 5.0)
	_check(agg_peace.music_state() != AggregatorScript.MUSIC_STATE_WAR,
		"peacetime battle reports do not trigger War music state")

	# 7. War-ended Ceremony spike must respect the hold timer when not exiting War.
	peace_bus.push(GameplayEventBus.EVENT_MILITARY_WAR_ENDED, 0, 1, 0)
	agg_peace.refresh_global_from_commit()
	_advance(agg_peace, 2.0)
	_check(agg_peace.music_state() == AggregatorScript.MUSIC_STATE_EXPLORE,
		"peace treaty ceremony does not preempt Explore before minimum hold expires")


func _test_suite_handoff_window() -> void:
	var stone_meta: Dictionary = AudioServiceScript.FMOD_SUITE_TIMELINE_MS[&"stone_age_suite"]
	var explore_ends: Array = stone_meta["explore_ends"]
	var state_ends: Array = stone_meta["state_ends"]
	_check(AggregatorScript.STATE_MIN_HOLD_SECONDS >= 120.0,
		"minimum state hold matches full track duration instead of cutting at 48s")
	_check(not AudioServiceScript._is_suite_handoff_ready(0, 60000, 59500, explore_ends, state_ends),
		"Explore mid-track position refuses premature handoff")
	_check(AudioServiceScript._is_suite_handoff_ready(0, 147000, 146500, explore_ends, state_ends),
		"Explore track 1 tail window allows natural handoff")
	_check(AudioServiceScript._is_suite_handoff_ready(0, 295000, 294500, explore_ends, state_ends),
		"Explore track 2 tail window allows natural handoff")
	_check(not AudioServiceScript._is_suite_handoff_ready(2, 640000, 639500, explore_ends, state_ends),
		"Tension mid-track position refuses premature handoff")
	_check(AudioServiceScript._is_suite_handoff_ready(2, 700000, 699500, explore_ends, state_ends),
		"Tension tail window allows natural handoff")
	_check(AudioServiceScript._is_suite_handoff_ready(2, 583500, 702500, explore_ends, state_ends),
		"wraparound drop triggers fallback handoff so state never stalls")


func _test_map_event_zoom_attenuation() -> void:
	var near_build: float = AudioPlatformScript.map_event_zoom_gain(&"building_complete", 0.0, 0.0)
	var mid_build: float = AudioPlatformScript.map_event_zoom_gain(&"building_complete", 0.5, 0.0)
	var far_build: float = AudioPlatformScript.map_event_zoom_gain(&"building_complete", 1.0, 0.0)
	_check(is_equal_approx(near_build, 1.0), "map event at close zoom center plays at full gain")
	_check(mid_build < near_build and far_build < mid_build and is_equal_approx(far_build, 0.22),
		"building_complete attenuates monotonically as camera zooms out")
	var offcenter_build: float = AudioPlatformScript.map_event_zoom_gain(&"building_complete", 0.2, 1.5)
	var center_build: float = AudioPlatformScript.map_event_zoom_gain(&"building_complete", 0.2, 0.0)
	_check(offcenter_build < center_build, "off-center map event is quieter than viewport center")
	var far_expand: float = AudioPlatformScript.map_event_zoom_gain(&"territory_expand", 1.0)
	_check(far_expand > far_build and is_equal_approx(far_expand, 0.35),
		"regional map event retains higher far-zoom floor than local building cue")
	_check(is_equal_approx(AudioPlatformScript.map_event_zoom_gain(&"tech_research", 1.0, 2.0), 1.0),
		"non-map UI/state event cue stays unaffected by camera zoom")


func _check(ok: bool, message: String) -> void:
	print("[music-situation] ", "PASS " if ok else "FAIL ", message)
	_failed = _failed or not ok
