extends SceneTree

const GraphicsQualitySettings := preload("res://scripts/game/graphics_quality_settings.gd")
const GraphicsOptionsScene := preload("res://scenes/ui/graphics_quality_options.tscn")

class BenchmarkSettings extends "res://scripts/game/game_settings_service.gd":
	func coast_pan_requested() -> bool:
		return true


var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var boot := root.get_node_or_null("OtaBootstrap")
	if boot != null and not boot.services_mounted:
		await boot.services_ready
	var service := root.get_node_or_null("GameSettings")
	_expect("settings autoload is available", service != null)
	if service == null:
		_finish()
		return
	var updated: Dictionary = service.update({
		"window_mode": "windowed",
		"resolution_width": 1366,
		"resolution_height": 768,
		"vsync": false,
		"render_quality": "medium",
		"render_probe": 3,
		"ui_scale_percent": 125,
		"master_volume": 0.35,
		"music_volume": 0.6,
		"sfx_volume": 0.45,
		"ambience_volume": 0.55,
	}, true)
	_expect("settings persist", bool(updated.get("ok", false)) \
		and FileAccess.file_exists("user://settings.cfg"))
	var cfg := ConfigFile.new()
	_expect("settings file is readable", cfg.load("user://settings.cfg") == OK)
	_expect("all global settings are written", \
		String(cfg.get_value("settings", "window_mode", "")) == "windowed" \
		and int(cfg.get_value("settings", "resolution_width", 0)) == 1366 \
		and int(cfg.get_value("settings", "resolution_height", 0)) == 768 \
		and not bool(cfg.get_value("settings", "vsync", true)) \
		and String(cfg.get_value("settings", "render_quality", "")) == "medium" \
		and int(cfg.get_value("settings", "ui_scale_percent", 0)) == 125 \
		and is_equal_approx(float(cfg.get_value("settings", "master_volume", 0.0)), 0.35) \
		and is_equal_approx(float(cfg.get_value("settings", "music_volume", 0.0)), 0.6) \
		and is_equal_approx(float(cfg.get_value("settings", "sfx_volume", 0.0)), 0.45) \
		and is_equal_approx(float(cfg.get_value("settings", "ambience_volume", 0.0)), 0.55) \
		and not cfg.has_section_key("settings", "master_muted"))

	var original := FileAccess.get_file_as_bytes("user://settings.cfg")
	var benchmark := BenchmarkSettings.new()
	var benchmark_save := benchmark.save_settings()
	_expect("benchmark has an in-memory profile and cannot persist over existing settings",
		benchmark_save.ok and benchmark_save.code == "coast_pan_ephemeral"
		and FileAccess.get_file_as_bytes("user://settings.cfg") == original)
	benchmark.free()

	service._settings = service.DEFAULTS.duplicate(true)
	_expect("saved settings reload", bool(service.load_settings().get("ok", false)) \
		and service.values().window_mode == "windowed" \
		and service.values().render_quality == "medium" \
		and service.values().render_probe == 3 \
		and int(service.values().ui_scale_percent) == 125 \
		and is_equal_approx(float(service.values().music_volume), 0.6) \
		and is_equal_approx(float(service.values().sfx_volume), 0.45) \
		and is_equal_approx(float(service.values().ambience_volume), 0.55))
	service.update({
		"window_mode": "invalid",
		"resolution_width": 100,
		"resolution_height": 10000,
		"render_quality": "ultra",
		"ui_scale_percent": 90,
		"master_volume": 4.0,
		"music_volume": -0.5,
		"sfx_volume": 2.5,
		"ambience_volume": -0.2,
	}, false)
	var validated: Dictionary = service.values()
	for invalid in [-1, 6, "2", true, 1.5, null]:
		service.update({"render_probe": invalid}, false)
		_expect("invalid render probe falls back to normal", service.values().render_probe == 0)
	_expect("invalid enums fall back", validated.window_mode == "borderless" \
		and validated.render_quality == "auto" and int(validated.ui_scale_percent) == 100)
	_expect("numeric settings clamp", int(validated.resolution_width) == 800 \
		and int(validated.resolution_height) == 4320 \
		and is_equal_approx(float(validated.master_volume), 1.0) \
		and is_equal_approx(float(validated.music_volume), 0.0) \
		and is_equal_approx(float(validated.sfx_volume), 1.0) \
		and is_equal_approx(float(validated.ambience_volume), 0.0))
	_check_audio_migration_and_form(service)
	_check_autosave_frequency(service)
	_check_advisor_setting(service)
	_check_graphics_options(service)
	_check_map_frame_limit(service)
	_check_global_ai_preference(service)
	_finish()


func _check_autosave_frequency(service: Node) -> void:
	_expect("default autosave frequency is year",
		String(service.DEFAULTS.get("autosave_frequency", "")) == "year")
	var saved: Dictionary = service.update({"autosave_enabled": true, "autosave_frequency": "year_5"}, true)
	_expect("autosave frequency persists", bool(saved.get("ok", false)))
	var cfg := ConfigFile.new()
	_expect("autosave frequency written to settings.cfg",
		cfg.load("user://settings.cfg") == OK
		and String(cfg.get_value("settings", "autosave_frequency", "")) == "year_5")
	service._settings = service.DEFAULTS.duplicate(true)
	_expect("autosave frequency reloads",
		bool(service.load_settings().get("ok", false))
		and String(service.values().get("autosave_frequency", "")) == "year_5")
	for invalid in ["", "daily", "year_3", 123, null]:
		service.update({"autosave_frequency": invalid}, false)
		_expect("invalid autosave frequency falls back to year",
			String(service.values().get("autosave_frequency", "")) == "year")
	_expect("autosave year intervals match options",
		service.autosave_year_interval("season") == 1
		and service.autosave_year_interval("year") == 1
		and service.autosave_year_interval("year_2") == 2
		and service.autosave_year_interval("year_5") == 5
		and service.autosave_year_interval("year_10") == 10)
	var form := preload("res://scenes/ui/game_settings_form.tscn").instantiate() as BoxContainer
	root.add_child(form)
	form.configure({"autosave_enabled": false, "autosave_frequency": "year_5"}, false)
	var option := form.find_child("AutosaveFrequency", true, false) as OptionButton
	_expect("form displays off when autosave disabled",
		option != null and String(option.get_selected_metadata()) == "off")
	var off_payload: Dictionary = form.build_payload()
	_expect("selecting off disables autosave without overwriting frequency",
		off_payload.has("autosave_enabled") and not bool(off_payload.autosave_enabled)
		and not off_payload.has("autosave_frequency"))
	form.configure({"autosave_enabled": true, "autosave_frequency": "season"}, false)
	_expect("form reflects configured autosave frequency",
		String(option.get_selected_metadata()) == "season")
	option.select(4) # year_5
	var freq_payload: Dictionary = form.build_payload()
	_expect("selecting frequency enables autosave and writes frequency",
		bool(freq_payload.get("autosave_enabled", false))
		and String(freq_payload.get("autosave_frequency", "")) == "year_5")
	form.free()
	service.update({"autosave_enabled": true, "autosave_frequency": "year"}, false)


func _check_advisor_setting(service: Node) -> void:
	_expect("advisor is enabled by default",
		bool(service.DEFAULTS.get("advisor_enabled", false)))
	var saved: Dictionary = service.update({"advisor_enabled": false}, true)
	_expect("advisor_enabled persists", bool(saved.get("ok", false)))
	var cfg := ConfigFile.new()
	_expect("advisor_enabled written to settings.cfg",
		cfg.load("user://settings.cfg") == OK
		and cfg.has_section_key("settings", "advisor_enabled")
		and not bool(cfg.get_value("settings", "advisor_enabled", true)))
	service._settings = service.DEFAULTS.duplicate(true)
	_expect("advisor_enabled reloads",
		bool(service.load_settings().get("ok", false))
		and not bool(service.values().get("advisor_enabled", true)))
	var form := preload("res://scenes/ui/game_settings_form.tscn").instantiate() as BoxContainer
	root.add_child(form)
	var toggle := form.find_child("AdvisorEnabled", true, false) as CheckBox
	form.configure({"advisor_enabled": false}, false)
	_expect("form reflects disabled advisor toggle", toggle != null and not toggle.button_pressed)
	_expect("form payload emits advisor_enabled false",
		not bool(form.build_payload().get("advisor_enabled", true)))
	toggle.button_pressed = true
	_expect("form payload emits advisor_enabled true after toggle",
		bool(form.build_payload().get("advisor_enabled", false)))
	form.free()
	service.update({"advisor_enabled": true}, false)


func _check_audio_migration_and_form(service: Node) -> void:
	var legacy_cfg := ConfigFile.new()
	legacy_cfg.set_value("settings", "master_volume", 0.8)
	legacy_cfg.set_value("settings", "master_muted", true)
	_expect("legacy muted fixture is written", legacy_cfg.save("user://settings.cfg") == OK)
	service._settings = service.DEFAULTS.duplicate(true)
	_expect("legacy muted settings migrate master_volume to 0",
		bool(service.load_settings().get("ok", false))
		and is_equal_approx(float(service.values().master_volume), 0.0)
		and is_equal_approx(float(service.values().music_volume), 1.0)
		and is_equal_approx(float(service.values().sfx_volume), 1.0) \
		and is_equal_approx(float(service.values().ambience_volume), 0.7))
	service.apply()
	var master := AudioServer.get_bus_index("Master")
	_expect("zero master volume mutes Master bus", master < 0 or AudioServer.is_bus_mute(master))
	service.update({"master_volume": 0.5, "music_volume": 0.4, "sfx_volume": 0.7, "ambience_volume": 0.6}, false)
	_expect("non-zero master volume unmutes Master bus", master < 0 or not AudioServer.is_bus_mute(master))
	var form := preload("res://scenes/ui/game_settings_form.tscn").instantiate() as BoxContainer
	_expect("shared settings form exposes master/music/sfx/ambience sliders without mute checkbox",
		form.find_child("Volume", true, false) is HSlider
		and form.find_child("MusicVolume", true, false) is HSlider
		and form.find_child("SfxVolume", true, false) is HSlider
		and form.find_child("AmbienceVolume", true, false) is HSlider
		and form.find_child("Mute", true, false) == null)
	form.free()


func _check_global_ai_preference(service: Node) -> void:
	service.update({"ai_narrative_enabled": true}, false)
	var menu := preload("res://scenes/ui/pause_menu.tscn").instantiate() as PauseMenu
	root.add_child(menu)
	var controller := PlayerController.new()
	var manager := GameUIManager.new()
	manager._pause_menu = menu
	manager.set_player_controller(controller)
	menu._show_ai_settings()
	var control := menu._rows.get_child(0).get_node("Column/Enabled") as CheckButton
	_expect("global AI form reads the global preference with an unbound session",
		control.button_pressed and service.values().ai_narrative_enabled)
	manager.free()
	controller.free()
	menu.free()


func _check_graphics_options(service: Node) -> void:
	var older_file := ConfigFile.new()
	older_file.set_value("settings", "render_quality", "medium")
	_expect("legacy fixture is written", older_file.save("user://settings.cfg") == OK)
	_expect("legacy settings load successfully", service.load_settings().get("ok", false))
	_expect("settings file from before individual controls still loads",
		service.values().render_quality == "medium" and not service.values().graphics_custom)
	var desktop := GraphicsQualitySettings.resolve({}, false)
	var mobile := GraphicsQualitySettings.resolve({}, true)
	_expect("desktop automatic uses full detail and follows the display",
		desktop.render_quality == "high" and desktop.map_render_scale == 100 \
		and desktop.fog_render_scale == 100 and desktop.cloud_shadow and desktop.frame_rate_limit == 0)
	_expect("mobile automatic defaults to 85% terrain and half-size fog",
		mobile.render_quality == "low" and mobile.map_render_scale == 85 \
		and mobile.fog_render_scale == 50 and not mobile.cloud_shadow and mobile.frame_rate_limit == GraphicsQualitySettings.ADAPTIVE_FPS)
	_expect("mobile clarity options include 65% and 50%",
		GraphicsQualitySettings.is_supported_value("map_render_scale", 65) \
		and GraphicsQualitySettings.is_supported_value("map_render_scale", 50))
	var legacy := GraphicsQualitySettings.resolve({"render_quality": "medium"}, true)
	_expect("an existing preset remains valid without new fields",
		legacy.render_quality == "medium" and legacy.water_detail == 1
		and legacy.map_render_scale == 90 and legacy.fog_render_scale == 50)
	var mobile_high := GraphicsQualitySettings.resolve({"render_quality": "high"}, true)
	_expect("mobile high detail raises map and fog render scales for visible tier separation",
		mobile_high.water_detail == 2 and mobile_high.map_render_scale == 100 and mobile_high.fog_render_scale == 75)

	var options := GraphicsOptionsScene.instantiate()
	root.add_child(options)
	options.configure({"render_quality": "medium"}, true)
	var preset := options.get_node("RenderQuality") as OptionButton
	var water := options.get_node("WaterDetail") as OptionButton
	water.select(2)
	water.item_selected.emit(2)
	var draft: Dictionary = options.settings_payload()
	_expect("changing one field starts a custom profile from the displayed preset",
		preset.get_selected_metadata() == "custom" and draft.graphics_custom \
		and draft.render_quality == "medium" and draft.water_detail == 2 \
		and draft.fog_render_scale == legacy.fog_render_scale \
		and draft.vegetation_detail == legacy.vegetation_detail)
	preset.select(1)
	preset.item_selected.emit(1)
	var expected := {"render_quality": "low", "graphics_custom": false}
	if OS.has_feature("render_probe"):
		var probe := options.get_node("RenderProbe") as OptionButton
		_expect("all probe modes available", probe.item_count == 6)
		probe.select(2)
		expected["render_probe"] = 2
	else:
		_expect("normal builds hide render diagnostics", not options.has_node("RenderProbe"))
	_expect("selecting a preset again resets the individual values in the form",
		options.settings_payload() == expected \
		and water.get_selected_metadata() == 0)
	options.free()

	draft.frame_rate_limit = 30
	draft.map_render_scale = 85
	draft.fog_render_scale = 75
	draft.cloud_shadow = true
	_expect("custom settings and frame cap apply",
		bool(service.update(draft).get("ok", false)) and Engine.max_fps == 30)
	service._settings = service.DEFAULTS.duplicate(true)
	_expect("custom settings survive reload", bool(service.load_settings().get("ok", false)) \
		and GraphicsQualitySettings.resolve(service.values(), true).map_render_scale == 85
		and GraphicsQualitySettings.resolve(service.values(), true).fog_render_scale == 75 \
		and GraphicsQualitySettings.resolve(service.values(), true).water_detail == 2 \
		and GraphicsQualitySettings.resolve(service.values(), true).cloud_shadow)
	service.update({"map_render_scale": 82, "cloud_shadow": 7}, false)
	var fallbacks := GraphicsQualitySettings.resolve(service.values(), true)
	_expect("unsupported individual settings fall back to their base preset",
		fallbacks.map_render_scale == legacy.map_render_scale and not fallbacks.cloud_shadow \
		and fallbacks.water_detail == 2)
	service.update({"render_quality": "high"}, false)
	_expect("older preset callers can still leave custom mode", not service.values().graphics_custom)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("[FAIL] %s" % label)


func _finish() -> void:
	print("game settings service: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)

func _check_map_frame_limit(service: Node) -> void:
	var camera := MapCamera.new()
	root.add_child(camera)
	var clock := WorldClock.new()
	service.update({"graphics_custom": true, "frame_rate_limit": GraphicsQualitySettings.ADAPTIVE_FPS}, false)
	service.follow_map_camera(camera)
	_expect("running simulation stays at 30 fps while the map is still", Engine.max_fps == 30)
	clock.pause(true)
	service._process(0.0)
	_expect("paused stationary map uses 30 fps", Engine.max_fps == 30)
	clock.pause(false)
	service._process(0.0)
	_expect("resuming without navigation stays at 30 fps", Engine.max_fps == 30)
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	service._input(touch)
	_expect("touch immediately requests 60 fps", Engine.max_fps == 60)
	touch.index = 1
	service._input(touch)
	touch.index = 0
	touch.pressed = false
	service._input(touch)
	_expect("second finger keeps interactive rate", Engine.max_fps == 60)
	touch.index = 1
	service._input(touch)
	_expect("reading after release returns to 30 fps while simulation runs", Engine.max_fps == 30)
	clock.pause(true)
	service._process(0.0)
	_expect("paused reading returns to 30 fps", Engine.max_fps == 30)
	clock.pause(false)
	service._process(0.0)
	camera._pan_anim_active = true
	service._process(0.0)
	_expect("camera animation keeps 60 fps", Engine.max_fps == 60)
	camera._pan_anim_active = false
	for limit in [30, 60, 0]:
		service.update({"graphics_custom": true, "frame_rate_limit": limit}, false)
		_expect("fixed option %d ignores adaptive pacing" % limit,
			Engine.max_fps == limit and not service.is_processing_input())
	service.update({"graphics_custom": true, "frame_rate_limit": GraphicsQualitySettings.ADAPTIVE_FPS}, false)
	camera.free()
	clock.free()
	_expect("leaving the map releases its idle cap", Engine.max_fps == 60 and not service.is_processing())
