extends SceneTree

const SessionDiagnosticsScript = preload("res://scripts/diagnostics/session_diagnostics.gd")
const LogExportServiceScript = preload("res://scripts/diagnostics/log_export_service.gd")


func _init() -> void:
	var ok := true
	ok = _test_full_bundle_untruncated() and ok
	ok = _test_desktop_open_dir_and_refusal() and ok
	ok = _test_android_share_and_refusal() and ok
	ok = _test_active_godot_log_ordering_and_exit_reasons() and ok
	ok = _test_incident_bundle_packaging_and_refusal() and ok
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
		"incidents_dir_override": "user://_tmp_nonexistent_incidents_dir",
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
		"incidents_dir_override": "user://_tmp_nonexistent_incidents_dir",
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


func _test_active_godot_log_ordering_and_exit_reasons() -> bool:
	var tmp_dir := "user://_tmp_log_export_ordering_test"
	var log_dir := tmp_dir.path_join("logs")
	var abs_log_dir := ProjectSettings.globalize_path(log_dir)
	DirAccess.make_dir_recursive_absolute(abs_log_dir)
	var diag_path := tmp_dir.path_join("last_session_diag.json")

	# 清理旧文件，避免残留干扰
	for old_entry in LogExportServiceScript.collect_log_files(abs_log_dir):
		DirAccess.remove_absolute(String(old_entry["path"]))

	# 模拟 Godot 重启轮转：旧日志名字典序大于 godot.log，且 mtime 相同
	var rotated := FileAccess.open(log_dir.path_join("godot2026-12-25T11.54.50.log"), FileAccess.WRITE)
	rotated.store_string("prev_session_crash_line\n")
	rotated.close()
	var active := FileAccess.open(log_dir.path_join("godot.log"), FileAccess.WRITE)
	active.store_string("")
	active.close()

	var ordered := LogExportServiceScript.collect_log_files(abs_log_dir, "godot.log")
	if ordered.size() < 2 \
			or String(ordered[0]["name"]) != "godot.log" \
			or String(ordered[1]["name"]) != "godot2026-12-25T11.54.50.log":
		push_error("active godot.log should sort first, got: %s" % str(ordered))
		return false

	# 即使上一次是干净退出（menu），当前 godot.log 为空时也应附带 previous_full_log
	SessionDiagnosticsScript.begin_session(diag_path, log_dir)
	SessionDiagnosticsScript.mark_exited_cleanly("quit_clean")
	SessionDiagnosticsScript.begin_session(diag_path, log_dir)

	var bundle := LogExportServiceScript.export_full_diagnostics_bundle({
		"log_dir_override": log_dir,
		"incidents_dir_override": "user://_tmp_nonexistent_incidents_dir",
		"active_log_name": "godot.log",
		"android_exit_reasons": [
			{
				"reason_code": 3,
				"reason": "LOW_MEMORY",
				"pss_mb": 1820.5,
				"rss_mb": 2100.0,
				"description": "lmk killed",
			}
		],
	})
	if not bool(bundle.get("ok", false)):
		push_error("ordering bundle export failed: %s" % str(bundle))
		return false
	var content := FileAccess.get_file_as_string(String(bundle["bundle_path"]))
	if not content.contains("[full_log] file=godot.log") \
			or not content.contains("[previous_full_log] file=godot2026-12-25T11.54.50.log") \
			or not content.contains("prev_session_crash_line") \
			or not content.contains("[android_exit_reasons]") \
			or not content.contains("LOW_MEMORY"):
		push_error("ordering/exit_reasons bundle content mismatch")
		return false

	# 模拟玩家崩溃后连续重启两次停在主菜单（当前日志 >= 5 行，previous_session 为 menu）：
	# 仍应附带 [previous_full_log] 与 [older_full_log] 以及 [available_logs]。
	var older_crash := FileAccess.open(log_dir.path_join("godot2026-12-25T10.00.00.log"), FileAccess.WRITE)
	older_crash.store_string("older_crash_session_marker\n")
	older_crash.close()
	var menu_active := FileAccess.open(log_dir.path_join("godot.log"), FileAccess.WRITE)
	menu_active.store_string("boot_1\nboot_2\nboot_3\nboot_4\nboot_5\nboot_6\nboot_7\nboot_8\n")
	menu_active.close()
	SessionDiagnosticsScript.begin_session(diag_path, log_dir)
	SessionDiagnosticsScript.mark_menu("boot")
	SessionDiagnosticsScript.begin_session(diag_path, log_dir)
	var menu_bundle := LogExportServiceScript.export_full_diagnostics_bundle({
		"log_dir_override": log_dir,
		"incidents_dir_override": "user://_tmp_nonexistent_incidents_dir",
		"active_log_name": "godot.log",
	})
	if not bool(menu_bundle.get("ok", false)):
		push_error("menu bundle export failed: %s" % str(menu_bundle))
		return false
	var menu_content := FileAccess.get_file_as_string(String(menu_bundle["bundle_path"]))
	if not menu_content.contains("[available_logs]") \
			or not menu_content.contains("[previous_full_log]") \
			or not menu_content.contains("[older_full_log]") \
			or not menu_content.contains("older_crash_session_marker"):
		push_error("menu export should still attach previous_full_log and older_full_log")
		return false
	return true


func _test_incident_bundle_packaging_and_refusal() -> bool:
	var tmp_dir := "user://_tmp_log_export_incidents_test"
	var log_dir := tmp_dir.path_join("logs")
	var inc_dir := tmp_dir.path_join("incidents")
	var abs_log_dir := ProjectSettings.globalize_path(log_dir)
	var abs_inc_dir := ProjectSettings.globalize_path(inc_dir)
	DirAccess.make_dir_recursive_absolute(abs_log_dir)
	DirAccess.make_dir_recursive_absolute(abs_inc_dir)

	# 清理旧文件
	for old_dir in [abs_log_dir, abs_inc_dir]:
		var d := DirAccess.open(old_dir)
		if d != null:
			d.list_dir_begin()
			var n := d.get_next()
			while not n.is_empty():
				if not d.current_is_dir():
					DirAccess.remove_absolute(old_dir.path_join(n))
				n = d.get_next()
			d.list_dir_end()

	# 写入 1 个日志
	var log_f := FileAccess.open(log_dir.path_join("godot.log"), FileAccess.WRITE)
	log_f.store_string("incident_export_log_marker\n")
	log_f.close()

	# 写入 3 个合法 .pkinc + 应该被拒收的垃圾项（非 .pkinc / 0 字节 / 子目录）
	var inc_payload_a := "PKINC_PAYLOAD_A_20261230_190611".to_utf8_buffer()
	var inc_payload_b := "PKINC_PAYLOAD_B_20261230_190612".to_utf8_buffer()
	var inc_payload_c := "PKINC_PAYLOAD_C_20261230_190613".to_utf8_buffer()
	var f_a := FileAccess.open(inc_dir.path_join("20261230_190611_goods_conservation_failed.pkinc"), FileAccess.WRITE)
	f_a.store_buffer(inc_payload_a)
	f_a.close()
	var f_b := FileAccess.open(inc_dir.path_join("20261230_190612_money_conservation_failed.pkinc"), FileAccess.WRITE)
	f_b.store_buffer(inc_payload_b)
	f_b.close()
	var f_c := FileAccess.open(inc_dir.path_join("20261230_190613_population_conservation_failed.pkinc"), FileAccess.WRITE)
	f_c.store_buffer(inc_payload_c)
	f_c.close()

	var f_empty := FileAccess.open(inc_dir.path_join("20261230_190614_empty.pkinc"), FileAccess.WRITE)
	f_empty.close()
	var f_txt := FileAccess.open(inc_dir.path_join("20261230_190615_note.txt"), FileAccess.WRITE)
	f_txt.store_string("not a pkinc")
	f_txt.close()
	DirAccess.make_dir_recursive_absolute(abs_inc_dir.path_join("20261230_190616_dir.pkinc"))

	# 1. 拒收测试：非法目录 / max_count=0
	if not LogExportServiceScript.collect_incident_files("user://_tmp_missing_incidents").is_empty():
		push_error("missing incidents dir should return empty")
		return false
	if not LogExportServiceScript.collect_incident_files(inc_dir, 0).is_empty():
		push_error("max_count=0 should return empty")
		return false
	if LogExportServiceScript.resolve_share_mime_type("a/b/diag.zip") != "application/zip":
		push_error("zip mime type mismatch")
		return false
	if LogExportServiceScript.resolve_share_mime_type("a/b/log.txt") != "text/plain":
		push_error("txt mime type mismatch")
		return false

	# 2. 过滤与数量上限测试（只留最新的 2 个有效 .pkinc）
	var collected := LogExportServiceScript.collect_incident_files(inc_dir, 2)
	if collected.size() != 2:
		push_error("expected 2 filtered incidents, got %s" % str(collected))
		return false
	var collected_names: Array[String] = []
	for item in collected:
		collected_names.append(String(item.get("name", "")))
	if collected_names.has("20261230_190614_empty.pkinc") \
			or collected_names.has("20261230_190615_note.txt") \
			or collected_names.has("20261230_190616_dir.pkinc"):
		push_error("invalid incident entries were not filtered out: %s" % str(collected_names))
		return false

	# 3. 整合打包 + Android 分享路径验证
	var shared_paths: Array[String] = []
	var res := LogExportServiceScript.export_and_present_logs({
		"log_dir_override": log_dir,
		"incidents_dir_override": inc_dir,
		"max_incidents": 2,
		"platform_override": "android",
		"android_sharer": func(path: String, _title: String) -> Dictionary:
			shared_paths.append(path)
			return {"ok": FileAccess.file_exists(path), "error": ""},
	})
	if not bool(res.get("ok", false)):
		push_error("integrated export failed: %s" % str(res))
		return false
	if String(res.get("export_format", "")) != "zip" or int(res.get("incident_count", 0)) != 2:
		push_error("expected zip with 2 incidents, got: %s" % str(res))
		return false
	var zip_path := String(res.get("archive_path", ""))
	if shared_paths.size() != 1 or shared_paths[0] != zip_path or not zip_path.ends_with(".zip"):
		push_error("android sharer should receive archive zip: %s vs %s" % [str(shared_paths), zip_path])
		return false

	var reader := ZIPReader.new()
	if reader.open(zip_path) != OK:
		push_error("failed to open exported zip: %s" % zip_path)
		return false
	var files := reader.get_files()
	var log_name := String(res.get("log_path", "")).get_file()
	if not files.has(log_name):
		reader.close()
		push_error("zip missing log txt %s, files=%s" % [log_name, str(files)])
		return false
	var unzipped_log := reader.read_file(log_name).get_string_from_utf8()
	if not unzipped_log.contains("incident_export_log_marker"):
		reader.close()
		push_error("unzipped log content mismatch")
		return false
	var inc_entry_c := "incidents/20261230_190613_population_conservation_failed.pkinc"
	if not files.has(inc_entry_c) or reader.read_file(inc_entry_c) != inc_payload_c:
		reader.close()
		push_error("zip missing or corrupted incident %s, files=%s" % [inc_entry_c, str(files)])
		return false
	if files.has("incidents/20261230_190614_empty.pkinc") \
			or files.has("incidents/20261230_190615_note.txt") \
			or files.has("incidents/20261230_190616_dir.pkinc"):
		reader.close()
		push_error("zip included refused entries: %s" % str(files))
		return false
	reader.close()
	return true
