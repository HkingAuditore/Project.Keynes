extends Node

const PopulationProbe = preload("res://tests/audio/population_threshold_probe.gd")

var _failed := false


func _ready() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	print("[agrarian-age-fmod-test] ", "PASS " if ok else "FAIL ", message)
	_failed = _failed or not ok


func _run() -> void:
	await get_tree().process_frame
	var audio := get_tree().root.get_node("GameAudio")
	if audio.status == "platform_disabled":
		# 本平台没有打包音频后端（见 addons/FmodGodot/UPSTREAM.md），跳过而不是失败。
		print("[SKIP] audio backend is not packaged for this platform")
		get_tree().quit(0)
		return
	_check(audio.status == "ready", "FMOD backend ready")
	if audio.status != "ready":
		get_tree().quit(1)
		return

	var settings := get_tree().root.get_node_or_null("GameSettings")
	var before: Dictionary = settings.values() if settings != null else {}
	if settings != null:
		settings.update({"master_volume": 0.0}, false)

	# 0. Era Advancement Transition (Stone Age -> Agrarian Age) verification
	_check(audio.play_stone_to_agrarian_transition(), "play Era Transition event:/Music/Transition/era_stone_to_agrarian")
	_check(audio.advance_stone_to_agrarian_suite(0.45, 0.5, false), "advance_stone_to_agrarian_suite orchestration")

	# 1. Start Agrarian Age Suite from Intro (0.0s)
	_check(audio.play_agrarian_age_suite(true, 0.0, 0.5, 0), "start Agrarian Age suite from Intro (0.0s)")
	await get_tree().create_timer(0.65).timeout
	var d0: Dictionary = audio.diagnostics()
	_check(bool(d0.get("music_playing", false)) and d0.get("music_key") == &"agrarian_age_suite", "Agrarian Age suite playing")
	_check(int(d0.get("timeline_ms", 0)) > 50 and int(d0.get("timeline_ms", 0)) < 2500,
		"Intro timeline advancing (%d ms)" % int(d0.get("timeline_ms", 0)))
	_check(audio.set_active_suite_emotion(0.65, 0.8, 0.9, true),
		"Agrarian Age Tension accepts legacy suite emotion API")
	var tension_readback: Dictionary = audio.diagnostics()
	_check(absf(float(tension_readback.get("tension", 0.0)) - 0.65) < 0.01,
		"Agrarian Age Tension parameter readback")
	_check(absf(float(tension_readback.get("war", 0.0)) - 0.8) < 0.01
			and absf(float(tension_readback.get("ceremony", 0.0)) - 0.9) < 0.01,
		"Agrarian Age forwards War/Ceremony parameters")

	# 2. Population thresholds and hysteresis are discovered from the live service.
	var tier_one_entry := PopulationProbe.find_entry(audio, &"update_agrarian_age_population_count", 1)
	var tier_one_exit := PopulationProbe.find_exit(audio, &"update_agrarian_age_population_count", tier_one_entry, 1)
	var tier_two_entry := PopulationProbe.find_entry(audio, &"update_agrarian_age_population_count", 2)
	var tier_two_exit := PopulationProbe.find_exit(audio, &"update_agrarian_age_population_count", tier_two_entry, 2)
	var r0: float = audio.update_agrarian_age_population_count(0)
	var r1: float = audio.update_agrarian_age_population_count(tier_one_entry)
	_check(tier_one_entry > 0 and PopulationProbe.tier(audio) == 1 and r1 > r0,
		"live service enters tier 1 at its discovered boundary")
	_check(tier_one_exit >= 0 and tier_one_exit < tier_one_entry,
		"live service exposes a lower tier-1 exit boundary")
	var r2: float = audio.update_agrarian_age_population_count(tier_two_entry)
	_check(tier_two_entry > tier_one_entry and PopulationProbe.tier(audio) == 2 and r2 > r1,
		"live service enters tier 2 above tier 1")
	_check(tier_two_exit >= 0 and tier_two_exit < tier_two_entry,
		"live service exposes a lower tier-2 exit boundary")
	_check(audio.set_agrarian_age_population(0.92, true), "set Population=0.92 immediate")
	_check(absf(float(audio.diagnostics().get("population", 0.0)) - 0.92) < 0.01, "Population parameter readback")

	# 3. Camera Zoom-In (0.0) & Zoom-Out (1.0) verification
	_check(audio.set_agrarian_age_camera_zoom(0.0, true), "set CameraZoom=0.0 (close-up paddy & millstone)")
	_check(absf(float(audio.diagnostics().get("camera_zoom", 0.5)) - 0.0) < 0.01, "CameraZoom=0.0 readback")
	_check(audio.set_agrarian_age_camera_zoom(1.0, true), "set CameraZoom=1.0 (macro plain & celestial calendar)")
	_check(absf(float(audio.diagnostics().get("camera_zoom", 0.5)) - 1.0) < 0.01, "CameraZoom=1.0 readback")

	# 4. Conditional Loop Region A (Track 1 East Asia: 0.0s .. 150.05s) wrap verification
	_check(audio.set_agrarian_age_loop_section(1, true), "select Loop A / Track 1 East Asia (0.0s)")
	_check(audio.jump_agrarian_age_timeline_ms(149650), "jump near end of Track 1 (149650 ms)")
	await get_tree().create_timer(0.85).timeout
	var pos_a := int(audio.diagnostics().get("timeline_ms", 0))
	_check(pos_a >= 0 and pos_a < 1800, "Track 1 conditional region wrapped back to 0.0s (pos=%d ms)" % pos_a)

	# 5. AoE4-style MusicState quantized interlude transition (Explore -> War) + v4 Era SFX
	_check(audio.set_agrarian_age_loop_section(0, false), "release LoopSection lock for MusicState")
	_check(audio.set_active_suite_music_state(3, 0.8, true), "trigger MusicState=War (3)")
	_check(audio.play_event_cue(&"building_complete"), "play v4 era-layered building_complete SFX")
	_check(audio.play_event_cue(&"war_declared"), "play v4 war_declared SFX")

	audio.stop_music()
	if settings != null:
		settings.update(before, false)
	print("AGRARIAN_AGE_FMOD_TEST_OK=", not _failed)
	get_tree().quit(1 if _failed else 0)
