extends Node

const PopulationProbe = preload("res://tests/audio/population_threshold_probe.gd")

var _failed := false


func _ready() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	print("[stone-age-fmod-test] ", "PASS " if ok else "FAIL ", message)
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

	# 1. Start Stone Age Suite from Intro (0.0s)
	_check(audio.play_stone_age_suite(true, 0.0, 0.5, 0), "start Stone Age suite from Intro (0.0s)")
	await get_tree().create_timer(0.65).timeout
	var d0: Dictionary = audio.diagnostics()
	_check(bool(d0.get("music_playing", false)) and d0.get("music_key") == &"stone_age_suite", "Stone Age suite playing")
	_check(int(d0.get("timeline_ms", 0)) > 50 and int(d0.get("timeline_ms", 0)) < 2500,
		"Intro timeline advancing (%d ms)" % int(d0.get("timeline_ms", 0)))
	_check(audio.set_active_suite_emotion(0.65, 0.8, 0.9, true),
		"Stone Age Tension accepts legacy suite emotion API")
	var tension_readback: Dictionary = audio.diagnostics()
	_check(absf(float(tension_readback.get("tension", 0.0)) - 0.65) < 0.01,
		"Stone Age Tension parameter readback")
	_check(absf(float(tension_readback.get("war", 0.0)) - 0.8) < 0.01
			and absf(float(tension_readback.get("ceremony", 0.0)) - 0.9) < 0.01,
		"Stone Age forwards War/Ceremony parameters")

	# 2. Population thresholds and hysteresis are discovered from the live service.
	var tier_one_entry := PopulationProbe.find_entry(audio, &"update_stone_age_population_count", 1)
	var tier_one_exit := PopulationProbe.find_exit(audio, &"update_stone_age_population_count", tier_one_entry, 1)
	var tier_two_entry := PopulationProbe.find_entry(audio, &"update_stone_age_population_count", 2)
	var tier_two_exit := PopulationProbe.find_exit(audio, &"update_stone_age_population_count", tier_two_entry, 2)
	var r0: float = audio.update_stone_age_population_count(0)
	var r1: float = audio.update_stone_age_population_count(tier_one_entry)
	_check(tier_one_entry > 0 and PopulationProbe.tier(audio) == 1 and r1 > r0,
		"live service enters tier 1 at its discovered boundary")
	_check(tier_one_exit >= 0 and tier_one_exit < tier_one_entry,
		"live service exposes a lower tier-1 exit boundary")
	var r2: float = audio.update_stone_age_population_count(tier_two_entry)
	_check(tier_two_entry > tier_one_entry and PopulationProbe.tier(audio) == 2 and r2 > r1,
		"live service enters tier 2 above tier 1")
	_check(tier_two_exit >= 0 and tier_two_exit < tier_two_entry,
		"live service exposes a lower tier-2 exit boundary")
	_check(audio.set_stone_age_population(0.95, true), "set Population=0.95 immediate")
	_check(absf(float(audio.diagnostics().get("population", 0.0)) - 0.95) < 0.01, "Population parameter readback")

	# 3. Camera Zoom-In (0.0) & Zoom-Out (1.0) verification
	_check(audio.set_stone_age_camera_zoom(0.0, true), "set CameraZoom=0.0 (close-up settlement)")
	_check(absf(float(audio.diagnostics().get("camera_zoom", 0.5)) - 0.0) < 0.01, "CameraZoom=0.0 readback")
	_check(audio.set_stone_age_camera_zoom(1.0, true), "set CameraZoom=1.0 (macro world)")
	_check(absf(float(audio.diagnostics().get("camera_zoom", 0.5)) - 1.0) < 0.01, "CameraZoom=1.0 readback")

	# 4. Conditional Loop Region A (Track 1 Steppe Flute: 0.0s .. 150.05s) wrap verification
	_check(audio.set_stone_age_loop_section(1, true), "select Loop A / Track 1 (0.0s)")
	_check(audio.jump_stone_age_timeline_ms(149650), "jump near end of Track 1 (149650 ms)")
	await get_tree().create_timer(0.85).timeout
	var pos_a := int(audio.diagnostics().get("timeline_ms", 0))
	_check(pos_a >= 0 and pos_a < 1800, "Track 1 conditional region wrapped back to 0.0s (pos=%d ms)" % pos_a)

	# 5. Full Explore Playlist (0.0s .. 446.14s) wrap verification
	_check(audio.set_stone_age_loop_section(0, false), "select Full Explore Playlist (0)")
	_check(audio.jump_stone_age_timeline_ms(445750), "jump near end of Full Explore Playlist (445750 ms)")
	await get_tree().create_timer(0.85).timeout
	var pos_full := int(audio.diagnostics().get("timeline_ms", 0))
	_check(pos_full >= 0 and pos_full < 1800, "Full Explore Playlist wrapped from 446.14s to 0.0s (pos=%d ms)" % pos_full)

	# 6. Situation states switch immediately and returning to Explore rotates tracks 2 & 3.
	_check(audio.set_active_suite_music_state(3, 0.2, true), "enter War state (3)")
	await get_tree().create_timer(3.2).timeout
	_check(int(audio.diagnostics().get("music_state", -1)) == 3,
		"War starts immediately instead of waiting for the exploration playlist loop")
	_check(audio.set_active_suite_music_state(0, 0.2, true), "leave War for Explore")
	await get_tree().create_timer(3.2).timeout
	var d_ret1: Dictionary = audio.diagnostics()
	var pos_ret1 := int(d_ret1.get("timeline_ms", 0))
	_check(int(d_ret1.get("music_state", -1)) == 0 and int(d_ret1.get("explore_entry", -1)) == 1 \
			and pos_ret1 >= 147500 and pos_ret1 < 160000,
		"first return to Explore lands on Track 2 (entry=%d pos=%d ms)" % [int(d_ret1.get("explore_entry", -1)), pos_ret1])

	_check(audio.set_active_suite_music_state(2, 0.2, true), "enter Tension state (2)")
	await get_tree().create_timer(3.2).timeout
	_check(int(audio.diagnostics().get("music_state", -1)) == 2,
		"Tension takes over immediately from Explore")
	_check(audio.set_active_suite_music_state(2, 0.2, true), "repeat the same situation update")
	await get_tree().create_timer(0.2).timeout
	_check(int(audio.diagnostics().get("music_state", -1)) == 2,
		"sustained Tension remains on its state loop")
	_check(audio.set_active_suite_music_state(0, 0.2, true), "leave Tension for Explore")
	await get_tree().create_timer(3.2).timeout
	var d_ret2: Dictionary = audio.diagnostics()
	var pos_ret2 := int(d_ret2.get("timeline_ms", 0))
	_check(int(d_ret2.get("explore_entry", -1)) == 2 and pos_ret2 >= 295500 and pos_ret2 < 310000,
		"second return to Explore lands on Track 3 (entry=%d pos=%d ms)" % [int(d_ret2.get("explore_entry", -1)), pos_ret2])

	# 7. WorldSoundscape accepts frontline & weather (rain/storm/snow) BGS layer parameters without errors
	_check(audio.update_world_soundscape({"frontline": 0.85, "rain": 0.7, "storm": 0.5, "snow": 0.6, "grassland": 0.4}, 0.25, true),
		"WorldSoundscape starts and updates AmbFrontline/AmbRain/AmbStorm/AmbSnow parameters")
	audio.stop_world_soundscape()

	audio.stop_music()
	if settings != null:
		settings.update(before, false)
	print("STONE_AGE_FMOD_TEST_OK=", not _failed)
	get_tree().quit(1 if _failed else 0)
