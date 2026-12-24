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
