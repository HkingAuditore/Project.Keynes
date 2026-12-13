extends "res://tests/runtime/golden_day_hash_test.gd"

# One process per treatment. Never write to player slots or reuse a running world.
static func experiment_config(seed: int) -> NewGameConfig:
	var config := NewGameConfig.create_default()
	config.country.foreign_count = 3
	config.base.map_width = 40
	config.base.map_height = 28
	config.base.initial_seed = seed
	config.base.num_continents = 2
	config.base.continent_size = 0.9
	config.base.sea_level = 0.42
	config.base.river_count = 8
	return config


# Match country_ai_perf: no scripted player commands. The inherited driver
# still requires the exact previous day's published family view.
func _auto_choose_family_offer() -> bool:
	return false


func _run() -> void:
	var saves := root.get_node("GameSave")
	var directory := OS.get_environment("PK_SAVE_DIR")
	if not OS.is_debug_build() or not directory.is_absolute_path() or not FileAccess.file_exists(directory.path_join(".ai-experiment")) or saves._repository._save_dir != directory:
		quit(2)
		return
	saves._autosave_enabled = false
	var survey := OS.get_environment("PK_AI_SURVEY") == "1"
	var resume := OS.has_environment("PK_AI_BRANCH_DAY")
	var day0 := int(OS.get_environment("PK_AI_DAY"))
	var config := experiment_config(int(OS.get_environment("PK_AI_SEED")))
	var clock := WorldClock.new()
	clock.auto_start = false
	root.add_child(clock)
	clock.set_process(false)
	clock._rng.seed = 150015
	var host := WorldRuntimeHost.new()
	host.runtime_economy_auto_pod_active = true
	root.add_child(host)
	host.configure(null, null, clock)
	root.get_node("GameFlow").set_session({"new_game_config": config.to_dictionary()})
	var request := {"kind": "new_game", "config": config.to_dictionary()}
	if resume:
		request = {"kind": "load_game", "slot_id": "manual_3"}
	if not host.configure_session(request).get("ok", false):
		quit(3)
		return
	saves.bind_runtime(host, clock, null)
	await host.generate_world()
	var generator := host.get_generator()
	if generator == null:
		quit(4)
		return
	var economy = generator.get_economy_facade()
	var ai = generator.get_country_ai_facade()
	clock.pause(false)
	var stop := day0 + 90 if resume or OS.get_environment("PK_AI_VERIFY_WINDOW") == "1" else day0
	for day in range(day0 if resume else 1, stop + 1):
		var report := await _run_day(host, economy, clock, day)
		if not report.get("done", false) or report.get("fatal", false) or not await _wait_golden_read_boundary(host, economy, day):
			push_error("AI branch failed at day %d: %s" % [day, report])
			quit(5)
			return
		for _slice in range(MAX_SLICES_PER_DAY):
			host._process(0.0)
			if host._runtime_commit_day == day:
				break
			await process_frame
		if host._runtime_commit_day != day:
			quit(6)
			return
		for row in ai.drain_record_rows(4096):
			if survey:
				print("AI_SURVEY=" + JSON.stringify(row))
			elif int(row.slot) == int(OS.get_environment("PK_AI_SLOT")) and int(row.day) in [day0, day0+30, day0+90]:
				print("AI_SAMPLE=" + JSON.stringify(row))
		if not survey and not resume and day == day0 - 1:
			# Save first, then observe the unbroken rules timeline at intervention.
			var saved: Dictionary = await saves.request_manual_save("manual_3")
			_expect("write AI snapshot", bool(saved.get("ok", false)))
	_expect("no scripted player family choices", _family_invites == 0 and _family_sequence == 0)
	_expect("close AI branch", bool((await host.close_world()).get("ok", false)))
	saves.bind_runtime(null, null, null)
	host.free()
	clock.free()
	_finish()
