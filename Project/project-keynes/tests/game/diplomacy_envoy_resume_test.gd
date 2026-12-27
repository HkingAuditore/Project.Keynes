extends "res://tests/support/runtime_narrative_scenario.gd"

## 来使在每个等候阶段存档，另起进程读档，再与原世界逐日比较八日的
## 军事存档字节、叙事存档和本国外交发布。
##   godot --headless --path Project/project-keynes -s res://tests/game/diplomacy_envoy_resume_test.gd

const COMPARE_DAYS := 8
const PREFIX := "ENVOY_RESUME="
## 阶段：命令已递交、来使展示中、答复已封存、礼金在途
const STAGES := {4: "ordered", 6: "shown", 7: "answered", 14: "paying"}

var _military
var _other := 0


func _run() -> void:
	OS.set_environment("PK_GOLDEN_DOMAINS", "1")
	var directory := OS.get_environment("PK_SAVE_DIR")
	if directory.is_empty():
		directory = ProjectSettings.globalize_path("user://test_envoy_resume_%d" % OS.get_process_id())
		OS.set_environment("PK_SAVE_DIR", directory)
	# OTA 启动器在延迟调用里按顺序挂载 GameSave 和 GameFlow。
	while not root.has_node("GameFlow"):
		await root.child_entered_tree
	root.get_node("GameSave")._repository = preload("res://scripts/game/save_repository.gd").new(directory)
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--resume":
		print(PREFIX + JSON.stringify(await _resume(args[1].to_int())))
		return _finish()
	var rows := await _live()
	for day in STAGES:
		var output := []
		var status := OS.execute(OS.get_executable_path(), PackedStringArray(["--headless", "--path",
			ProjectSettings.globalize_path("res://"), "--script", get_script().resource_path, "--", "--resume", str(day)]), output, true)
		var actual := ""
		for line in String(output[0]).split("\n"):
			if line.begins_with(PREFIX):
				actual = line.trim_suffix("\r").trim_prefix(PREFIX)
		var expected := JSON.stringify(rows.slice(day, day + COMPARE_DAYS))
		_expect("%s: eight days after a cold load match" % STAGES[day], status == 0 and actual == expected)
		if actual != expected:
			var file := FileAccess.open(directory.path_join("resume-%d.log" % day), FileAccess.WRITE)
			file.store_string(String(output[0]))
			var got = JSON.parse_string(actual)
			for index in mini(COMPARE_DAYS, got.size() if got is Array else 0):
				for key in rows[day + index]:
					var live_text := JSON.stringify(JSON.parse_string(JSON.stringify(rows[day + index][key])))
					if live_text != JSON.stringify(got[index][key]):
						print("  first difference: day %d %s\n   live %s\n   cold %s" % [day + index + 1, key,
							JSON.stringify(rows[day + index][key]).left(6000), JSON.stringify(got[index][key]).left(6000)])
						return _finish()
	_finish()


func _live() -> Array:
	var rows := []
	if not await _start_story({}, ["evt.envoy.tribute"]):
		return rows
	root.get_node("GameFlow").set_session({"new_game_config": _background_config().to_dictionary()})
	root.get_node("GameSave").bind_runtime(story_host, story_clock, story_controller)
	_bind()
	for day in range(1, STAGES.keys().max() + COMPARE_DAYS + 1):
		await _advance_story(day)
		_script_for(day)
		rows.append(_row())
		if STAGES.has(day):
			_check_stage(STAGES[day])
			var saved: Dictionary = await root.get_node("GameSave").request_manual_save("manual_%d" % (STAGES.keys().find(day) + 1)) \
				if STAGES.keys().find(day) < 3 else await root.get_node("GameSave").request_autosave("envoy")
			_expect("saves while %s: %s" % [STAGES[day], saved.get("code", "")], bool(saved.get("ok", false)))
	root.get_node("GameSave").bind_runtime(null, null, null)
	await _close_story()
	return rows


func _resume(day: int) -> Array:
	var index := STAGES.keys().find(day)
	story_clock = WorldClock.new()
	story_clock.auto_start = false
	root.add_child(story_clock)
	story_clock.set_process(false)
	story_host = _create_host()
	story_host.runtime_economy_auto_pod_active = true
	root.add_child(story_host)
	story_host.configure(null, null, story_clock)
	story_controller = PlayerController.new()
	root.add_child(story_controller)
	story_controller.configure(null, null, story_host, story_clock, null)
	story_service = story_controller.narrative_service()
	var authored := story_service.catalog()
	story_service._catalog = NarrativeEventCatalog.new()
	story_service._catalog.register_event(authored.get_event(&"evt.envoy.tribute"))
	root.get_node("GameFlow").set_session({"new_game_config": _background_config().to_dictionary()})
	var slot := "manual_%d" % (index + 1) if index < 3 else "autosave"
	var configured := story_host.configure_session({"kind": "load_game", "slot_id": slot})
	_expect("resume configures", bool(configured.get("ok", false)))
	root.get_node("GameSave").bind_runtime(story_host, story_clock, story_controller)
	await story_host.generate_world()
	_expect("resume is ready", story_host.is_runtime_ready_for_ticks())
	story_economy = story_host.get_generator().get_economy_facade()
	story_ext = story_economy.world_ext()
	story_cell = int(story_host.get_generator().gameplay_start_report().get("cell", -1))
	story_player = int(story_ext.get_country_cell_summary(story_cell).get("country_handle", 0))
	story_host.simulation_committed.disconnect(story_controller._on_simulation_committed)
	story_service.offer_ready.disconnect(story_controller.narrative_flow()._on_service_offer_ready)
	story_clock.set_speed(100.0)
	story_service.consume_committed()
	_bind()
	# 已封存的答复允许后台先走一天，存档可能落在次日。
	story_day = story_ext.runtime_committed_day()
	_expect("the save holds this day or the next", story_day in [day, day + 1])
	var rows := []
	if story_day > day:
		rows.append(_row())
	for next in range(story_day + 1, day + COMPARE_DAYS + 1):
		await _advance_story(next)
		_script_for(next)
		rows.append(_row())
	root.get_node("GameSave").bind_runtime(null, null, null)
	await _close_story()
	return rows


func _bind() -> void:
	_military = story_host.get_generator().get_military_facade()
	for cell in story_host.current_map().cell_count():
		var handle := int(story_ext.get_country_cell_summary(cell).get("country_handle", 0))
		if handle != 0 and handle != story_player:
			_other = handle
			return


## 两个世界在相同日期递交相同命令。
func _script_for(day: int) -> void:
	match day:
		4: _military.submit([{"op": "diplomacy.alliance", "country": _other, "other": story_player, "enabled": true}])
		7: _choose_story(0)
		13: _military.submit([{"op": "diplomacy.send_gift", "country": story_player, "other": _other, "count": 1}])


func _check_stage(stage: String) -> void:
	var relation := _relation()
	match stage:
		"ordered": _expect("order waits, no envoy yet", int(relation.envoys) == 0)
		"shown": _expect("the envoy is on stage", not story_service.active_offer().is_empty() and int(relation.envoys) == 1)
		"answered": _expect("the answer is sealed, not yet signed", not bool(relation.alliance))
		"paying": _expect("money is on the way", String(relation.gift_reason) == "gift_on_the_way")


func _relation() -> Dictionary:
	return _military.country_snapshot(story_player).get("diplomacy", {}).get(_other & 0xffffffff, {})


func _row() -> Dictionary:
	return {"military": str(int(_military.report().get("state_hash", 0))),
		"narrative": var_to_str(story_ext.capture_narrative_state() if story_ext.has_method("capture_narrative_state")
			else story_service._view).sha256_text(),
		"relation": var_to_str(_relation()), "alliance": _relation().get("alliance"),
		"opinion": _relation().get("opinion"), "envoys": _relation().get("envoys")}
