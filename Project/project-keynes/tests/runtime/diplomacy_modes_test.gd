extends "res://tests/support/runtime_narrative_scenario.gd"

## 同一局外交在五种运行方式下逐日一致：后台、内联、慢速、快进（一次放行多日）、高负载。
## 使用生产节奏，不固定任何计时。
##   godot --headless --path Project/project-keynes -s res://tests/runtime/diplomacy_modes_test.gd

const DAYS := 30
const LEAP := [[14, 20], [25, 29]] # 快进时整段放行的日子，段内没有命令，也没有要玩家确认的事

var _mode := "background"
var _military
var _other := 0


class InlineHost extends WorldRuntimeHost:
	func _native_daily_inline_requested() -> bool:
		return true


func _create_host() -> WorldRuntimeHost:
	return InlineHost.new() if _mode == "inline" else WorldRuntimeHost.new()


func _run() -> void:
	OS.set_environment("PK_GOLDEN_DOMAINS", "1")
	var args := OS.get_cmdline_user_args()
	if args.size() == 1 and args[0] == "--burn":
		while true:
			pass
	var expected := {}
	for mode in ["background", "inline", "slow", "fast", "load"]:
		_mode = mode
		var burners: Array[int] = []
		if mode == "load":
			for _index in OS.get_processor_count() + 2:
				burners.append(OS.create_process(OS.get_executable_path(), PackedStringArray(["--headless", "--path",
					ProjectSettings.globalize_path("res://"), "--script", get_script().resource_path, "--", "--burn"])))
			await create_timer(6.0).timeout
		var started := Time.get_ticks_msec()
		var rows := await _play()
		for pid in burners:
			_expect("load was applied for the whole run", OS.is_process_running(pid))
			OS.kill(pid)
		print("MODE %s days=%d ms=%d last=%s" % [mode, rows.size(), Time.get_ticks_msec() - started, str(rows.get(DAYS, {})).left(160)])
		if mode == "background":
			expected = rows
			_expect("the reference game used treaties, money and war", rows.size() == DAYS and _seen.size() == 4)
			continue
		var days := DAYS - (10 if mode == "fast" else 0)
		_expect("%s sampled %d of %d days" % [mode, rows.size(), days], rows.size() == days)
		for day in rows:
			var same := true
			for key in expected[day]:
				if rows[day][key] != expected[day][key]:
					print("  first difference: %s day %d %s\n   want %s\n   got  %s" % [mode, day, key, expected[day][key], rows[day][key]])
					same = false
					break
			if not same:
				_expect("%s matches the background run" % mode, false)
				break
		_expect("%s compared to the last day" % mode, rows.has(DAYS) and rows[DAYS] == expected[DAYS])
	_finish()


var _seen := {}


func _play() -> Dictionary:
	var rows := {}
	if not await _start_story({}, ["evt.envoy.tribute"]):
		return rows
	story_clock.set_speed(1.0 if _mode == "slow" else 100.0)
	_expect("%s runs where it should" % _mode, story_host._native_daily_inline_active == (_mode == "inline"))
	_military = story_host.get_generator().get_military_facade()
	for cell in story_host.current_map().cell_count():
		var handle := int(story_ext.get_country_cell_summary(cell).get("country_handle", 0))
		if handle != 0 and handle != story_player:
			_other = handle
			break
	while story_day < DAYS:
		if _mode == "background" and not story_service.active_offer().is_empty():
			print("  day %d waits for %s" % [story_day, story_service.active_offer().get("event_id")])
		var next := story_day + 1
		for span in LEAP:
			if _mode == "fast" and next == span[0]:
				next = span[1]
		if next > story_day + 1:
			_publish_day(story_host, story_clock, next)
			if not await _wait_golden_read_boundary(story_host, story_economy, next):
				_expect("fast forward reaches day %d, waiting for %s" % [next, story_ext.get_runtime_thread_report().get(
					"simulation_worker_blocker", "")], false)
				print("  offer: %s" % story_service.active_offer().get("event_id", "none"))
				break
			story_day = next
			story_service.consume_committed()
		elif not await _advance_story(next):
			break
		var row := await _summary(story_host, story_ext, story_day)
		row["military"] = str(int(_military.report().get("state_hash", 0)))
		row["story"] = var_to_str(story_service.active_offer()).sha256_text()
		row["relation"] = var_to_str(_relation())
		rows[story_day] = row
		_script_for(story_day)
	await _close_story()
	return rows


func _script_for(day: int) -> void:
	match day:
		2: _order(_other, "diplomacy.alliance", {"other": story_player, "enabled": true})
		5: _order(story_player, "diplomacy.set_trade_stance", {"other": _other, "count": 0})
		8: _order(story_player, "diplomacy.send_gift", {"other": _other, "count": 2})
		12: _order(story_player, "diplomacy.alliance", {"other": _other, "enabled": false})
		21: _order(_other, "war.declare_forced", {"other": story_player})
	if bool(_relation().get("alliance", false)): _seen["treaty"] = true
	if int(_relation().get("tariff_default_bp", 0)) == 5000: _seen["trade"] = true
	if (_relation().get("history", []) as Array).any(func(row): return int(row.kind) == 7): _seen["gift"] = true
	if String(_relation().get("war_reason", "")) == "war_already_active": _seen["war"] = true
	if not story_service.active_offer().is_empty():
		_choose_story(0)


func _order(country: int, op: String, extra: Dictionary) -> void:
	var row := {"op": op, "country": country}
	row.merge(extra)
	_expect("%s admitted" % op, bool(_military.submit([row]).get("ok", false)))


func _relation() -> Dictionary:
	return _military.country_snapshot(story_player).get("diplomacy", {}).get(_other & 0xffffffff, {})
