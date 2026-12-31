class_name LogExportService
extends RefCounted

## 完整日志导出与分享服务：
## - PC 端：将完整诊断信息与完整 godot.log 汇总落盘到日志目录，并在存在 `.pkinc` 事故包时一并打包为 `.zip`，然后直接打开日志文件夹；
## - Android 端：导出完整日志（有事故包时连同 `.pkinc` 打包为 `.zip`）并通过 FileProvider + Intent.ACTION_SEND 唤起系统分享面板；
## - 其他平台（如 Web）：降级为剪贴板复制。

const SessionDiagnosticsScript = preload("res://scripts/diagnostics/session_diagnostics.gd")
const IncidentBundleScript = preload("res://scripts/game/incident_bundle.gd")
const DEFAULT_LOG_DIR := "user://logs"
const DEFAULT_CHOOSER_TITLE := "分享 Project.Keynes 诊断日志"
const DEFAULT_MAX_INCIDENTS := 10
const MAX_INCIDENT_TOTAL_BYTES := 5 * 1024 * 1024
const MAX_EXTRA_LOG_BYTES := 2 * 1024 * 1024
const FLAG_GRANT_READ_URI_PERMISSION := 1


static func is_android_platform() -> bool:
	return OS.get_name() == "Android" or OS.has_feature("android")


static func resolve_log_dir(log_dir_override: String = "") -> String:
	var raw := log_dir_override.strip_edges()
	if raw.is_empty():
		var log_path := String(
			ProjectSettings.get_setting("debug/file_logging/log_path", "user://logs/godot.log")
		).strip_edges()
		if log_path.is_empty():
			log_path = "user://logs/godot.log"
		raw = log_path.get_base_dir()
		if raw.is_empty():
			raw = DEFAULT_LOG_DIR
	return ProjectSettings.globalize_path(raw).simplify_path()


static func collect_log_files(log_dir: String, active_log_name: String = "") -> Array[Dictionary]:
	return SessionDiagnosticsScript.collect_sorted_log_files(log_dir, active_log_name)


static func resolve_incidents_dir(incidents_dir_override: String = "") -> String:
	var raw := incidents_dir_override.strip_edges()
	if raw.is_empty():
		return IncidentBundleScript.incidents_dir()
	return ProjectSettings.globalize_path(raw).simplify_path()


static func resolve_share_mime_type(file_path: String) -> String:
	if file_path.to_lower().ends_with(".zip"):
		return "application/zip"
	return "text/plain"


static func collect_incident_files(
		incidents_dir_path: String = "",
		max_count: int = DEFAULT_MAX_INCIDENTS,
		max_total_bytes: int = MAX_INCIDENT_TOTAL_BYTES) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if max_count <= 0 or max_total_bytes <= 0:
		return result
	var dir_path := resolve_incidents_dir(incidents_dir_path)
	if not DirAccess.dir_exists_absolute(dir_path):
		return result
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return result
	var candidates: Array[Dictionary] = []
	dir.list_dir_begin()
	var name := dir.get_next()
	while not name.is_empty():
		if not dir.current_is_dir() \
				and name.ends_with(".pkinc") \
				and not name.contains("/") \
				and not name.contains("\\"):
			var full_path := dir_path.path_join(name)
			var size := _file_byte_size(full_path)
			if size > 0:
				candidates.append({
					"name": name,
					"path": full_path,
					"bytes": size,
					"mtime": FileAccess.get_modified_time(full_path),
				})
		name = dir.get_next()
	dir.list_dir_end()
	if candidates.is_empty():
		return result
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var mt_a := int(a.get("mtime", 0))
		var mt_b := int(b.get("mtime", 0))
		if mt_a != mt_b:
			return mt_a > mt_b
		return String(a.get("name", "")) > String(b.get("name", ""))
	)
	var total_bytes := 0
	for entry in candidates:
		if result.size() >= max_count:
			break
		var entry_bytes := int(entry.get("bytes", 0))
		if entry_bytes <= 0 or entry_bytes > max_total_bytes:
			continue
		if total_bytes + entry_bytes > max_total_bytes:
			continue
		result.append(entry)
		total_bytes += entry_bytes
	return result


static func export_full_diagnostics_bundle(options: Dictionary = {}) -> Dictionary:
	var log_dir := resolve_log_dir(String(options.get("log_dir_override", "")))
	var mk := DirAccess.make_dir_recursive_absolute(log_dir)
	if mk != OK and not DirAccess.dir_exists_absolute(log_dir):
		return {
			"ok": false,
			"log_dir": log_dir,
			"bundle_path": "",
			"error": "无法创建日志目录（err=%d）：%s" % [mk, log_dir],
		}

	var sections := PackedStringArray()
	sections.append("=== Project.Keynes 完整诊断日志 ===")
	sections.append("generated_at_utc: %s" % Time.get_datetime_string_from_system(true))
	sections.append("os: %s (%s)" % [OS.get_name(), OS.get_version()])
	sections.append("log_dir: %s" % log_dir)

	var extra_title := String(options.get("extra_title", "")).strip_edges()
	var extra_body := String(options.get("extra_body", "")).strip_edges()
	if not extra_body.is_empty():
		sections.append("")
		sections.append("[%s]" % (extra_title if not extra_title.is_empty() else "failure_detail"))
		sections.append(extra_body)

	var prev_session := SessionDiagnosticsScript.previous_session()
	var prev_abnormal := SessionDiagnosticsScript.is_abnormal_session(prev_session)
	var prev_unclean := SessionDiagnosticsScript.is_unclean_exit(prev_session)
	if not prev_session.is_empty():
		sections.append("")
		sections.append("[previous_session] abnormal=%s unclean_exit=%s" % [str(prev_abnormal), str(prev_unclean)])
		sections.append(JSON.stringify(prev_session, "  ", true))

	var cur_session := SessionDiagnosticsScript.current_session()
	if not cur_session.is_empty():
		cur_session.erase("log_dir_override")
		if cur_session.has("device") and cur_session["device"] is Dictionary:
			var dev := (cur_session["device"] as Dictionary).duplicate(true)
			dev["memory_mb"] = SessionDiagnosticsScript.collect_memory_info()
			cur_session["device"] = dev
		sections.append("")
		sections.append("[current_session]")
		sections.append(JSON.stringify(cur_session, "  ", true))

	var exit_reasons: Array = []
	if options.has("android_exit_reasons") and options["android_exit_reasons"] is Array:
		exit_reasons = options["android_exit_reasons"]
	else:
		exit_reasons = SessionDiagnosticsScript.collect_android_exit_reasons(5)
	if not exit_reasons.is_empty():
		sections.append("")
		sections.append("[android_exit_reasons]")
		sections.append(JSON.stringify(exit_reasons, "  ", true))

	var active_log_name := String(options.get("active_log_name", ""))
	var log_entries := collect_log_files(log_dir, active_log_name)
	if not log_entries.is_empty():
		sections.append("")
		sections.append("[available_logs] count=%d" % log_entries.size())
		for i in mini(log_entries.size(), 10):
			var entry: Dictionary = log_entries[i]
			sections.append("  [%d] %s bytes=%d mtime=%d" % [
				i,
				String(entry.get("name", "")),
				int(entry.get("bytes", 0)),
				int(entry.get("mtime", 0)),
			])
		var latest := log_entries[0]
		_append_full_log_section(sections, "full_log", latest)
		# Always attach the previous rotated log regardless of whether the prior
		# session stopped at menu: players often reopen once before exporting.
		if log_entries.size() >= 2:
			_append_full_log_section(sections, "previous_full_log", log_entries[1])
		# Also attach one older rotated log when within size cap so a crash followed
		# by two menu launches still keeps its original log in the exported bundle.
		if log_entries.size() >= 3:
			var older := log_entries[2]
			var older_bytes := int(older.get("bytes", _file_byte_size(String(older.get("path", "")))))
			if older_bytes <= MAX_EXTRA_LOG_BYTES:
				_append_full_log_section(sections, "older_full_log", older)
			else:
				sections.append("")
				sections.append("[older_full_log] skipped file=%s bytes=%d (exceeds %d)" % [
					String(older.get("name", "")), older_bytes, MAX_EXTRA_LOG_BYTES])

	var stamp := Time.get_datetime_string_from_system(false, true)
	stamp = stamp.replace(":", "-").replace("T", "_").replace(" ", "_")
	var file_name := "project_keynes_log_%s.txt" % stamp
	var bundle_path := log_dir.path_join(file_name)
	var f := FileAccess.open(bundle_path, FileAccess.WRITE)
	if f == null:
		return {
			"ok": false,
			"log_dir": log_dir,
			"bundle_path": "",
			"archive_path": "",
			"share_path": "",
			"export_format": "txt",
			"incident_dir": "",
			"incident_paths": [],
			"incident_count": 0,
			"archive_error": "",
			"error": "无法写入导出日志文件（err=%d）：%s" % [FileAccess.get_open_error(), bundle_path],
		}
	f.store_string("\n".join(sections) + "\n")
	f.flush()
	f.close()

	var include_incidents := bool(options.get("include_incidents", true))
	var incident_dir := resolve_incidents_dir(String(options.get("incidents_dir_override", "")))
	var max_incidents := int(options.get("max_incidents", DEFAULT_MAX_INCIDENTS))
	var incident_entries: Array[Dictionary] = []
	if include_incidents:
		incident_entries = collect_incident_files(incident_dir, max_incidents)

	var archive_path := ""
	var archive_file_name := ""
	var archive_error := ""
	var incident_paths: Array[String] = []
	if not incident_entries.is_empty():
		var zip_name := "project_keynes_diag_%s.zip" % stamp
		var candidate_zip_path := log_dir.path_join(zip_name)
		var pack_res := _pack_diagnostics_zip(candidate_zip_path, bundle_path, file_name, incident_entries)
		if bool(pack_res.get("ok", false)):
			archive_path = candidate_zip_path
			archive_file_name = zip_name
			for entry in incident_entries:
				incident_paths.append(String(entry.get("path", "")))
		else:
			archive_error = String(pack_res.get("error", "打包诊断压缩包失败"))

	var share_path := archive_path if not archive_path.is_empty() else bundle_path
	var export_format := "zip" if not archive_path.is_empty() else "txt"
	return {
		"ok": true,
		"log_dir": log_dir,
		"bundle_path": bundle_path,
		"file_name": file_name,
		"archive_path": archive_path,
		"archive_file_name": archive_file_name,
		"share_path": share_path,
		"export_format": export_format,
		"incident_dir": incident_dir,
		"incident_paths": incident_paths,
		"incident_count": incident_paths.size(),
		"archive_error": archive_error,
		"error": "",
	}


static func export_and_present_logs(options: Dictionary = {}) -> Dictionary:
	var bundle := export_full_diagnostics_bundle(options)
	var log_dir := String(bundle.get("log_dir", ""))
	if not bool(bundle.get("ok", false)):
		return {
			"ok": false,
			"action": "export_failed",
			"log_dir": log_dir,
			"bundle_path": "",
			"log_path": "",
			"archive_path": "",
			"share_path": "",
			"export_format": "txt",
			"incident_count": 0,
			"incident_paths": [],
			"archive_error": "",
			"error": String(bundle.get("error", "导出日志失败")),
		}

	var log_path := String(bundle.get("bundle_path", ""))
	var archive_path := String(bundle.get("archive_path", ""))
	var share_path := String(bundle.get("share_path", log_path))
	var export_format := String(bundle.get("export_format", "txt"))
	var incident_paths: Array = bundle.get("incident_paths", [])
	var incident_count := int(bundle.get("incident_count", incident_paths.size()))
	var archive_error := String(bundle.get("archive_error", ""))
	var platform := String(options.get("platform_override", "")).strip_edges().to_lower()
	if platform.is_empty():
		if is_android_platform():
			platform = "android"
		elif OS.has_feature("web"):
			platform = "web"
		else:
			platform = "desktop"

	if platform == "android":
		var chooser_title := String(options.get("chooser_title", DEFAULT_CHOOSER_TITLE))
		var sharer_val = options.get("android_sharer", Callable())
		var share_res: Dictionary
		if sharer_val is Callable and (sharer_val as Callable).is_valid():
			share_res = (sharer_val as Callable).call(share_path, chooser_title)
		else:
			share_res = _share_file_android(share_path, chooser_title)
		return {
			"ok": bool(share_res.get("ok", false)),
			"action": "android_share",
			"log_dir": log_dir,
			"bundle_path": share_path,
			"log_path": log_path,
			"archive_path": archive_path,
			"share_path": share_path,
			"export_format": export_format,
			"incident_count": incident_count,
			"incident_paths": incident_paths,
			"archive_error": archive_error,
			"error": String(share_res.get("error", "")),
		}

	if platform == "desktop":
		var opener_val = options.get("shell_opener", Callable())
		var err: Error = OK
		if opener_val is Callable and (opener_val as Callable).is_valid():
			err = int((opener_val as Callable).call(log_dir)) as Error
		else:
			err = OS.shell_open(log_dir)
		return {
			"ok": err == OK,
			"action": "open_dir",
			"log_dir": log_dir,
			"bundle_path": share_path,
			"log_path": log_path,
			"archive_path": archive_path,
			"share_path": share_path,
			"export_format": export_format,
			"incident_count": incident_count,
			"incident_paths": incident_paths,
			"archive_error": archive_error,
			"error": "" if err == OK else "打开日志文件夹失败（err=%d）" % err,
		}

	# Web 或其他无本地文件管理器/系统分享面板的环境：降级到剪贴板
	var content := FileAccess.get_file_as_string(log_path)
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(content)
	return {
		"ok": true,
		"action": "clipboard_fallback",
		"log_dir": log_dir,
		"bundle_path": log_path,
		"log_path": log_path,
		"archive_path": archive_path,
		"share_path": share_path,
		"export_format": "txt",
		"incident_count": incident_count,
		"incident_paths": incident_paths,
		"archive_error": archive_error,
		"error": "",
	}


static func _append_full_log_section(sections: PackedStringArray, section_name: String, entry: Dictionary) -> void:
	var path := String(entry.get("path", ""))
	var name := String(entry.get("name", ""))
	var content := FileAccess.get_file_as_string(path)
	sections.append("")
	sections.append("[%s] file=%s bytes=%d" % [section_name, name, content.length()])
	if content.is_empty():
		sections.append("(empty)")
	else:
		sections.append(content.rstrip("\r\n"))


static func _pack_diagnostics_zip(
		zip_path: String,
		log_path: String,
		log_entry_name: String,
		incident_entries: Array[Dictionary]) -> Dictionary:
	var packer := ZIPPacker.new()
	var open_err := packer.open(zip_path)
	if open_err != OK:
		return {"ok": false, "error": "创建诊断压缩包失败（err=%d）：%s" % [open_err, zip_path]}
	var log_bytes := FileAccess.get_file_as_bytes(log_path)
	var write_err := _zip_write_bytes(packer, log_entry_name, log_bytes)
	if not write_err.is_empty():
		packer.close()
		DirAccess.remove_absolute(zip_path)
		return {"ok": false, "error": write_err}
	for entry in incident_entries:
		var inc_path := String(entry.get("path", ""))
		var inc_name := String(entry.get("name", ""))
		var inc_bytes := FileAccess.get_file_as_bytes(inc_path)
		if inc_bytes.is_empty():
			packer.close()
			DirAccess.remove_absolute(zip_path)
			return {"ok": false, "error": "读取事故包失败：%s" % inc_path}
		write_err = _zip_write_bytes(packer, "incidents/%s" % inc_name, inc_bytes)
		if not write_err.is_empty():
			packer.close()
			DirAccess.remove_absolute(zip_path)
			return {"ok": false, "error": write_err}
	var close_err := packer.close()
	if close_err != OK:
		DirAccess.remove_absolute(zip_path)
		return {"ok": false, "error": "关闭诊断压缩包失败（err=%d）：%s" % [close_err, zip_path]}
	return {"ok": true, "error": ""}


static func _zip_write_bytes(packer: ZIPPacker, entry_name: String, data: PackedByteArray) -> String:
	var start_err := packer.start_file(entry_name)
	if start_err != OK:
		return "zip_start_file_failed:%s:%d" % [entry_name, start_err]
	var write_err := packer.write_file(data)
	if write_err != OK:
		return "zip_write_file_failed:%s:%d" % [entry_name, write_err]
	var close_err := packer.close_file()
	if close_err != OK:
		return "zip_close_file_failed:%s:%d" % [entry_name, close_err]
	return ""


static func _file_byte_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	var size := int(f.get_length())
	f.close()
	return size


static func _share_file_android(global_file_path: String, chooser_title: String) -> Dictionary:
	if not Engine.has_singleton("AndroidRuntime"):
		return {"ok": false, "error": "AndroidRuntime 单例不可用"}
	var android_runtime = Engine.get_singleton("AndroidRuntime")
	if android_runtime == null:
		return {"ok": false, "error": "AndroidRuntime 实例为空"}
	var activity = android_runtime.getActivity()
	if activity == null:
		return {"ok": false, "error": "无法获取 Android Activity"}

	var java_file_cls := JavaClassWrapper.wrap("java.io.File")
	var file_provider_cls := JavaClassWrapper.wrap("androidx.core.content.FileProvider")
	var intent_cls := JavaClassWrapper.wrap("android.content.Intent")
	if java_file_cls == null or file_provider_cls == null or intent_cls == null:
		return {"ok": false, "error": "Android Java 类加载失败"}

	var java_file = java_file_cls.File(global_file_path)
	if java_file == null:
		return {"ok": false, "error": "创建 java.io.File 失败"}

	var authority := "%s.fileprovider" % String(activity.getPackageName())
	var uri = file_provider_cls.getUriForFile(activity, authority, java_file)
	if uri == null:
		return {"ok": false, "error": "FileProvider.getUriForFile 返回空（authority=%s）" % authority}

	var intent = intent_cls.Intent("android.intent.action.SEND")
	if intent == null:
		return {"ok": false, "error": "创建 Intent.ACTION_SEND 失败"}
	intent.setType(resolve_share_mime_type(global_file_path))
	intent.putExtra("android.intent.extra.STREAM", uri)
	intent.putExtra("android.intent.extra.SUBJECT", global_file_path.get_file())
	intent.addFlags(FLAG_GRANT_READ_URI_PERMISSION)

	var chooser = intent_cls.createChooser(intent, chooser_title)
	if chooser == null:
		return {"ok": false, "error": "Intent.createChooser 返回空"}
	chooser.addFlags(FLAG_GRANT_READ_URI_PERMISSION)
	activity.startActivity(chooser)
	return {"ok": true, "error": ""}
