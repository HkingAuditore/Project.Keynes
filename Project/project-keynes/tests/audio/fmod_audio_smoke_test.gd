extends Node

var _failed := false
func _ready() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	print("[fmod-test] ", "PASS " if ok else "FAIL ", message)
	_failed = _failed or not ok

func _run() -> void:
	await get_tree().process_frame
	var audio := get_tree().root.get_node("GameAudio")
	if audio.status == "platform_disabled":
		# 本平台没有打包音频后端（见 addons/FmodGodot/UPSTREAM.md），跳过而不是失败。
		print("[SKIP] audio backend is not packaged for this platform")
		get_tree().quit(0)
		return
	_check(audio.status == "ready", "backend ready")
	if audio.status != "ready":
		get_tree().quit(1)
		return
	_check(audio.play_prototype(0.8), "start persistent music and set tension")
	for cue in audio.UI_EVENTS:
		_check(audio.play_ui(cue), "play and release UI one-shot: " + String(cue))
	var settings := get_tree().root.get_node_or_null("GameSettings")
	var before: Dictionary = settings.values() if settings != null else {}
	if settings != null:
		settings.update({"master_volume": 0.25, "music_volume": 0.6, "sfx_volume": 0.4, "ambience_volume": 0.35}, false)
	else:
		audio.apply_settings({"master_volume": 0.25, "music_volume": 0.6, "sfx_volume": 0.4, "ambience_volume": 0.35})
	var snapshot: Dictionary = audio.diagnostics()
	_check(snapshot.banks == 4, "four banks loaded")
	_check(absf(snapshot.tension - 0.8) < 0.001, "parameter readback")
	_check(absf(snapshot.master_volume - 0.25) < 0.001 and not snapshot.master_muted, "settings reach FMOD Master")
	_check(absf(snapshot.music_volume - 0.6) < 0.001 and absf(snapshot.sfx_volume - 0.4) < 0.001
		and absf(snapshot.ambience_volume - 0.35) < 0.001,
		"music, sfx, and ambience volumes reach FMOD")
	if settings != null:
		settings.update({"master_volume": 0.0}, false)
	else:
		audio.apply_settings({"master_volume": 0.0})
	_check(audio.diagnostics().master_muted, "zero master volume mutes FMOD Master")
	_check(audio.set_tension(9.0), "clamp tension input")
	_check(absf(audio.diagnostics().tension - 1.0) < 0.001, "clamp readback")
	await get_tree().create_timer(8.4).timeout
	var looped: Dictionary = audio.diagnostics()
	_check(int(looped.ui_voices) == 0, "all UI one-shots finished and released")
	_check(looped.timeline_ms > 0 and looped.timeline_ms < 2000, "eight-second loop wraps")

	# Lifecycle pause/resume: Master bus pauses in place, one-shots are suppressed,
	# timeline freezes while backgrounded, and resumes on foreground.
	_check(audio.pause_for_lifecycle("smoke") == true, "pause_for_lifecycle pauses FMOD Master")
	_check(audio.pause_for_lifecycle("smoke_dup") == false, "pause_for_lifecycle is idempotent")
	var paused_diag: Dictionary = audio.diagnostics()
	_check(bool(paused_diag.lifecycle_paused) and bool(paused_diag.master_paused),
		"diagnostics report lifecycle_paused and master_paused")
	_check(audio.play_ui(&"click") == false, "UI one-shots are blocked while backgrounded")
	var paused_ms: int = int(paused_diag.timeline_ms)
	await get_tree().create_timer(0.35).timeout
	var still_paused_ms: int = int(audio.diagnostics().timeline_ms)
	_check(abs(still_paused_ms - paused_ms) <= 40,
		"FMOD timeline frozen while paused (%d -> %d)" % [paused_ms, still_paused_ms])
	_check(audio.resume_from_lifecycle("smoke") == true, "resume_from_lifecycle resumes FMOD Master")
	_check(audio.resume_from_lifecycle("smoke_dup") == false, "resume_from_lifecycle is idempotent")
	var resumed_diag: Dictionary = audio.diagnostics()
	_check(not bool(resumed_diag.lifecycle_paused) and not bool(resumed_diag.master_paused),
		"diagnostics clear lifecycle_paused and master_paused")
	await get_tree().create_timer(0.35).timeout
	var resumed_ms: int = int(audio.diagnostics().timeline_ms)
	_check(resumed_ms > paused_ms + 150,
		"FMOD timeline advances after resume (%d -> %d)" % [paused_ms, resumed_ms])

	# Real SceneTree notification propagation (Android background & desktop focus-out).
	get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	await get_tree().process_frame
	_check(bool(audio.diagnostics().master_paused), "APPLICATION_PAUSED pauses FMOD Master")
	get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_RESUMED)
	await get_tree().process_frame
	_check(not bool(audio.diagnostics().master_paused), "APPLICATION_RESUMED resumes FMOD Master")
	get_tree().root.propagate_notification(NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	await get_tree().process_frame
	_check(not bool(audio.diagnostics().master_paused), "WM_WINDOW_FOCUS_OUT (e.g. OptionButton popup) does not pause FMOD Master")
	get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await get_tree().process_frame
	_check(bool(audio.diagnostics().master_paused), "APPLICATION_FOCUS_OUT pauses FMOD Master")
	get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	await get_tree().process_frame
	_check(not bool(audio.diagnostics().master_paused), "APPLICATION_FOCUS_IN resumes FMOD Master")

	audio.stop_music()
	_check(not audio.diagnostics().music_playing, "persistent instance released")
	if settings != null:
		settings.update(before,false)
	print("FMOD_AUDIO_TEST_OK=", not _failed)
	get_tree().quit(1 if _failed else 0)
