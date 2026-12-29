extends SceneTree

const SessionDiagnosticsScript = preload("res://scripts/diagnostics/session_diagnostics.gd")
const TerrainHorizonScript = preload("res://scripts/rendering/renderer_terrain_horizon.gd")
const VisualTileSetScript = preload("res://scripts/rendering/visual_tile_set.gd")
const VisualTileLayoutScript = preload("res://scripts/rendering/visual_tile_layout.gd")


func _init() -> void:
	var ok := true
	ok = _test_abnormal_exit_and_report() and ok
	ok = _test_clean_exit_not_abnormal() and ok
	ok = _test_visual_tile_deferred_compute_alloc() and ok
	ok = _test_proc_memory_parsers_and_refusal() and ok
	ok = _test_load_chain_breadcrumbs_capacity_and_log_flush() and ok
	if ok:
		print("[session_diagnostics_test] PASS")
		quit(0)
	else:
		push_error("[session_diagnostics_test] FAIL")
		quit(1)


func _test_abnormal_exit_and_report() -> bool:
	var tmp_dir := "user://_tmp_session_diag_test"
	var log_dir := tmp_dir.path_join("logs")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(log_dir))
	var diag_path := tmp_dir.path_join("last_session_diag.json")

	var log1 := FileAccess.open(log_dir.path_join("godot_2026-12-03_01.log"), FileAccess.WRITE)
	log1.store_string("line1\n[visual-tiles/horizon] compute start\nprev_crash_marker\n")
	log1.close()
	var log2 := FileAccess.open(log_dir.path_join("godot_2026-12-03_02.log"), FileAccess.WRITE)
	log2.store_string("current_session_boot_log\n")
	log2.close()

	SessionDiagnosticsScript.begin_session(diag_path, log_dir)
	SessionDiagnosticsScript.mark_creating_map("new_game", {"width": 100, "height": 64, "seed": 42})
	SessionDiagnosticsScript.record_breadcrumb("visual_tiles_baked", {"layers": 12})

	# 模拟上次在 creating_map 阶段崩溃后重启
	SessionDiagnosticsScript.begin_session(diag_path, log_dir)
	if not SessionDiagnosticsScript.has_previous_abnormal_exit():
		push_error("expected abnormal exit to be detected")
		return false
	var summary := SessionDiagnosticsScript.previous_crash_summary_text()
	if not summary.contains("visual_tiles_baked"):
		push_error("summary missing last stage: %s" % summary)
		return false
	var report := SessionDiagnosticsScript.build_clipboard_report(log_dir)
	if not report.contains("visual_tiles_baked") or not report.contains("prev_crash_marker"):
		push_error("clipboard report missing expected stage or previous log tail")
		return false
	SessionDiagnosticsScript.acknowledge_previous_abnormal_exit()
	if SessionDiagnosticsScript.has_previous_abnormal_exit():
		push_error("abnormal exit flag should clear after acknowledge")
		return false
	return true


func _test_clean_exit_not_abnormal() -> bool:
	var diag_path := "user://_tmp_session_diag_test/clean_diag.json"
	SessionDiagnosticsScript.begin_session(diag_path)
	SessionDiagnosticsScript.mark_creating_map("new_game", {"width": 60, "height": 40})
	SessionDiagnosticsScript.mark_running("first_frame_ok")
	SessionDiagnosticsScript.begin_session(diag_path)
	if SessionDiagnosticsScript.has_previous_abnormal_exit():
		push_error("running session should not trigger abnormal creating_map alert")
		return false
	if not SessionDiagnosticsScript.is_unclean_exit(SessionDiagnosticsScript.previous_session()):
		push_error("running session without clean exit should be marked unclean_exit")
		return false
	SessionDiagnosticsScript.mark_exited_cleanly("quit_game")
	SessionDiagnosticsScript.begin_session(diag_path)
	if SessionDiagnosticsScript.is_unclean_exit(SessionDiagnosticsScript.previous_session()):
		push_error("cleanly exited session should not be marked unclean_exit")
		return false
	return true


func _test_visual_tile_deferred_compute_alloc() -> bool:
	var layout = VisualTileLayoutScript.resolve(
		Rect2(0.0, 0.0, 400.0, 300.0), 400.0, "low", true,
		{"generation_id": 1, "hex_size": 22.0}
	)
	if layout.mode == VisualTileLayoutScript.MODE_LEGACY:
		return true
	var tiles = VisualTileSetScript.new()
	if not tiles.initialize_empty(layout, false):
		push_error("initialize_empty(false) failed: %s" % tiles.fallback_reason)
		return false
	if tiles.horizon != null or tiles.gi_occluder != null or tiles.gi_sky != null \
			or tiles.horizon_dir0 != null or tiles.horizon_dir1 != null:
		push_error("compute fields should be null when allocate_compute_fields=false")
		return false
	if tiles.height == null or tiles.terrain_normal == null:
		push_error("static fields should still be allocated")
		return false
	if not tiles.ensure_compute_fields_allocated():
		push_error("ensure_compute_fields_allocated failed")
		return false
	if tiles.horizon == null or tiles.gi_occluder == null or tiles.gi_sky == null \
			or tiles.horizon_dir0 == null or tiles.horizon_dir1 == null:
		push_error("compute fields should be allocated after ensure_compute_fields_allocated")
		return false
	if not TerrainHorizonScript.is_horizon_enabled(null) and not OS.has_feature("mobile"):
		push_error("desktop should keep horizon enabled")
		return false
	return true


func _test_proc_memory_parsers_and_refusal() -> bool:
	var meminfo_sample := "MemTotal:       7864320 kB\nMemFree:         524288 kB\nMemAvailable:   2097152 kB\n"
	var parsed_mem := SessionDiagnosticsScript.parse_proc_meminfo(meminfo_sample)
	if not is_equal_approx(float(parsed_mem.get("physical_mb", 0.0)), 7680.0) \
			or not is_equal_approx(float(parsed_mem.get("free_mb", 0.0)), 512.0) \
			or not is_equal_approx(float(parsed_mem.get("available_mb", 0.0)), 2048.0):
		push_error("parse_proc_meminfo mismatch: %s" % str(parsed_mem))
		return false

	var status_sample := "Name:\tproject-keynes\nVmSize:\t4194304 kB\nVmHWM:\t1048576 kB\nVmRSS:\t614400 kB\n"
	var parsed_status := SessionDiagnosticsScript.parse_proc_status(status_sample)
	if not is_equal_approx(float(parsed_status.get("process_rss_mb", 0.0)), 600.0) \
			or not is_equal_approx(float(parsed_status.get("process_peak_rss_mb", 0.0)), 1024.0) \
			or not is_equal_approx(float(parsed_status.get("process_vsize_mb", 0.0)), 4096.0):
		push_error("parse_proc_status mismatch: %s" % str(parsed_status))
		return false

	# 必须拒绝畸形/负值/非 kB 单位输入
	var bad_meminfo := "MemTotal: -1024 kB\nMemFree: not_a_num kB\nMemAvailable: 2048 MB\n"
	var rejected_mem := SessionDiagnosticsScript.parse_proc_meminfo(bad_meminfo)
	if not rejected_mem.is_empty():
		push_error("parse_proc_meminfo should refuse invalid input, got: %s" % str(rejected_mem))
		return false
	var bad_status := "VmRSS:\nVmHWM: -5 kB\nVmSize: 100 bytes\n"
	var rejected_status := SessionDiagnosticsScript.parse_proc_status(bad_status)
	if not rejected_status.is_empty():
		push_error("parse_proc_status should refuse invalid input, got: %s" % str(rejected_status))
		return false

	# 模拟 Android 上 OS.get_memory_info() 全为 0，应自动回退到 /proc/meminfo 与 /proc/self/status
	var combined := SessionDiagnosticsScript.collect_memory_info({
		"os_memory_info": {"physical": 0, "free": 0, "available": 0, "stack": 8388608},
		"proc_meminfo_text": meminfo_sample,
		"proc_status_text": status_sample,
	})
	if not is_equal_approx(float(combined.get("physical_mb", 0.0)), 7680.0) \
			or not is_equal_approx(float(combined.get("available_mb", 0.0)), 2048.0) \
			or not is_equal_approx(float(combined.get("process_rss_mb", 0.0)), 600.0) \
			or not is_equal_approx(float(combined.get("stack_mb", 0.0)), 8.0) \
			or not combined.has("godot_static_mb"):
		push_error("collect_memory_info Android fallback failed: %s" % str(combined))
		return false

	# API level 解析与拒绝非法输入
	if SessionDiagnosticsScript.parse_android_api_level("34.compiler10211645") != 34 \
			or SessionDiagnosticsScript.parse_android_api_level("30") != 30 \
			or SessionDiagnosticsScript.parse_android_api_level("") != 0 \
			or SessionDiagnosticsScript.parse_android_api_level("abc") != 0 \
			or SessionDiagnosticsScript.parse_android_api_level("-34") != 0 \
			or SessionDiagnosticsScript.parse_android_api_level("0.1") != 0:
		push_error("parse_android_api_level failed")
		return false

	if SessionDiagnosticsScript.android_exit_reason_name(3) != "LOW_MEMORY" \
			or SessionDiagnosticsScript.android_exit_reason_name(5) != "CRASH_NATIVE" \
			or SessionDiagnosticsScript.android_exit_reason_name(6) != "ANR" \
			or SessionDiagnosticsScript.android_exit_reason_name(10) != "USER_REQUESTED" \
			or SessionDiagnosticsScript.android_exit_reason_name(99) != "UNKNOWN_99":
		push_error("android_exit_reason_name mismatch")
		return false

	var heartbeat := SessionDiagnosticsScript.collect_runtime_memory_summary()
	if OS.get_name() == "Windows" and (heartbeat.avail_mb != -1.0 or heartbeat.static_mb < 0.0):
		push_error("Windows heartbeat must only sample engine counters")
		return false
	var suffix := SessionDiagnosticsScript.format_heartbeat_memory_suffix({
		"static_mb": 120.5, "rss_mb": -1.0, "avail_mb": 2048.0, "vram_mb": 0.0
	})
	if suffix != "static_mb=120.5 avail_mb=2048.0":
		push_error("format_heartbeat_memory_suffix unexpected: %s" % suffix)
		return false
	return true


func _test_load_chain_breadcrumbs_capacity_and_log_flush() -> bool:
	if not bool(ProjectSettings.get_setting("application/run/flush_stdout_on_print", false)):
		push_error("application/run/flush_stdout_on_print must be true so release crash logs flush")
		return false
	var diag_path := "user://_tmp_session_diag_test/load_chain_diag.json"
	SessionDiagnosticsScript.begin_session(diag_path)
	SessionDiagnosticsScript.mark_creating_map("load_game", {"slot_id": "manual_1"})
	var stages := [
		"transition_native_world_create",
		"transition_native_world_ready",
		"transition_scene_loaded",
		"transition_catalogs_ready",
		"transition_scene_change_start",
		"player_scene_ready",
		"session_configure_start",
		"session_configure_done",
		"map_generate_start",
		"map_generate_done",
		"save_restore_start",
		"save_restore_done",
		"visual_tiles_baked",
		"ui_context_ready",
		"world_ready",
	]
	for st in stages:
		SessionDiagnosticsScript.record_breadcrumb(st, {"probe": st})
	var cur := SessionDiagnosticsScript.current_session()
	var crumbs: Array = cur.get("breadcrumbs", [])
	# boot + begin_load_game + 15 stages = 17 breadcrumbs; must all fit without evicting boot.
	if crumbs.size() != stages.size() + 2:
		push_error("expected %d breadcrumbs, got %d" % [stages.size() + 2, crumbs.size()])
		return false
	if String((crumbs[0] as Dictionary).get("stage", "")) != "boot" \
			or String((crumbs[1] as Dictionary).get("stage", "")) != "begin_load_game" \
			or String((crumbs[crumbs.size() - 1] as Dictionary).get("stage", "")) != "world_ready":
		push_error("breadcrumb chain truncated or misordered: %s" % str(crumbs))
		return false
	return true
