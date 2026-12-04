extends SceneTree

const SessionDiagnosticsScript = preload("res://scripts/diagnostics/session_diagnostics.gd")
const LogExportServiceScript = preload("res://scripts/diagnostics/log_export_service.gd")


func _init() -> void:
	var ok := true
	ok = _test_full_bundle_untruncated() and ok
	ok = _test_desktop_open_dir_and_refusal() and ok
	ok = _test_android_share_and_refusal() and ok
	if ok:
		print("[log_export_service_test] PASS")
		quit(0)
	else:
		push_error("[log_export_service_test] FAIL")
		quit(1)


func _test_full_bundle_untruncated() -> bool:
	var tmp_dir := "user://_tmp_log_export_test"
	var log_dir := tmp_dir.path_join("logs")
	var abs_log_dir := ProjectSettings.globalize_path(log_dir)
	DirAccess.make_dir_recursive_absolute(abs_log_dir)
	var diag_path := tmp_dir.path_join("last_session_diag.json")

	# 构造超过旧剪贴板上限（80 行 / 14000 字符）的完整日志，验证导出文件不截断
	var big_lines := PackedStringArray()
	for i in range(250):
		big_lines.append("line_%03d: %s" % [i, "x".repeat(80)])
	var log_prev := FileAccess.open(log_dir.path_join("godot_2026-12-03_01.log"), FileAccess.WRITE)
	log_prev.store_string("prev_head_marker\n" + "\n".join(big_lines) + "\nprev_tail_marker\n")
	log_prev.close()

	var log_cur := FileAccess.open(log_dir.path_join("godot_2026-12-04_01.log"), FileAccess.WRITE)
	log_cur.store_string("cur_head_marker\ncur_tail_marker\n")
	log_cur.close()

	SessionDiagnosticsScript.begin_session(diag_path, log_dir)
	SessionDiagnosticsScript.mark_creating_map("new_game", {"width": 120, "height": 80, "seed": 7})
	SessionDiagnosticsScript.record_breadcrumb("visual_tiles_baked", {"layers": 8})
	SessionDiagnosticsScript.begin_session(diag_path, log_dir)

	var bundle := LogExportServiceScript.export_full_diagnostics_bundle({
		"log_dir_override": log_dir,
		"extra_title": "map_generation_failure",
		"extra_body": "stage=native_base\nreason=test_failure",
	})
	if not bool(bundle.get("ok", false)):
		push_error("bundle export failed: %s" % String(bundle.get("error", "")))
		return false
	var bundle_path := String(bundle.get("bundle_path", ""))
	if bundle_path.is_empty() or not FileAccess.file_exists(bundle_path):
		push_error("bundle file missing: %s" % bundle_path)
		return false
	var content := FileAccess.get_file_as_string(bundle_path)
	if not content.contains("stage=native_base") \
			or not content.contains("prev_head_marker") \
			or not content.contains("prev_tail_marker") \
			or not content.contains("cur_head_marker") \
			or not content.contains("cur_tail_marker"):
		push_error("exported bundle missing expected sections or truncated")
		return false
	if content.length() < 20000:
		push_error("expected untruncated bundle (>20000 chars), got %d" % content.length())
		return false
	return true


func _test_desktop_open_dir_and_refusal() -> bool:
	var log_dir := "user://_tmp_log_export_test/desktop_logs"
	var opened_paths: Array[String] = []
	var res := LogExportServiceScript.export_and_present_logs({
		"log_dir_override": log_dir,
		"platform_override": "desktop",
		"shell_opener": func(path: String) -> Error:
			opened_paths.append(path)
			return OK,
	})
	if not bool(res.get("ok", false)) or String(res.get("action", "")) != "open_dir":
		push_error("desktop open_dir failed: %s" % str(res))
		return false
	if opened_paths.size() != 1 or opened_paths[0] != ProjectSettings.globalize_path(log_dir).simplify_path():
		push_error("unexpected shell_opener target: %s" % str(opened_paths))
		return false

	var bad := LogExportServiceScript.export_and_present_logs({
		"log_dir_override": log_dir,
		"platform_override": "desktop",
		"shell_opener": func(_path: String) -> Error:
			return ERR_CANT_OPEN,
	})
	if bool(bad.get("ok", false)):
		push_error("desktop open_dir should fail when shell_opener returns ERR_CANT_OPEN")
		return false
	return true


func _test_android_share_and_refusal() -> bool:
	var log_dir := "user://_tmp_log_export_test/android_logs"
	var shared_files: Array[String] = []
	var res := LogExportServiceScript.export_and_present_logs({
		"log_dir_override": log_dir,
		"platform_override": "android",
		"android_sharer": func(path: String, _title: String) -> Dictionary:
			shared_files.append(path)
			return {"ok": FileAccess.file_exists(path), "error": ""},
	})
	if not bool(res.get("ok", false)) or String(res.get("action", "")) != "android_share":
		push_error("android share failed: %s" % str(res))
		return false
	if shared_files.size() != 1 or not FileAccess.file_exists(shared_files[0]):
		push_error("android sharer did not receive existing file: %s" % str(shared_files))
		return false

	var bad := LogExportServiceScript.export_and_present_logs({
		"log_dir_override": log_dir,
		"platform_override": "android",
		"android_sharer": func(_path: String, _title: String) -> Dictionary:
			return {"ok": false, "error": "share_unavailable"},
	})
	if bool(bad.get("ok", false)) or String(bad.get("error", "")) != "share_unavailable":
		push_error("android share should propagate failure: %s" % str(bad))
		return false
	return true
