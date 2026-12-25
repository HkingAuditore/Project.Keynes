class_name LogExportService
extends RefCounted

## 完整日志导出与分享服务：
## - PC 端：将完整诊断信息与完整 godot.log 汇总落盘到日志目录，并直接打开日志文件夹；
## - Android 端：导出完整日志文本并通过 FileProvider + Intent.ACTION_SEND 唤起系统分享面板；
## - 其他平台（如 Web）：降级为剪贴板复制。

const SessionDiagnosticsScript = preload("res://scripts/diagnostics/session_diagnostics.gd")
const DEFAULT_LOG_DIR := "user://logs"
const DEFAULT_CHOOSER_TITLE := "分享 Project.Keynes 诊断日志"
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
		var latest := log_entries[0]
		var latest_content := FileAccess.get_file_as_string(String(latest.get("path", "")))
		_append_full_log_section(sections, "full_log", latest)
		var latest_is_sparse := latest_content.strip_edges().is_empty() \
			or latest_content.split("\n", false).size() < 5
		if (prev_abnormal or prev_unclean or latest_is_sparse) and log_entries.size() >= 2:
			_append_full_log_section(sections, "previous_full_log", log_entries[1])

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
			"error": "无法写入导出日志文件（err=%d）：%s" % [FileAccess.get_open_error(), bundle_path],
		}
	f.store_string("\n".join(sections) + "\n")
	f.flush()
	f.close()
	return {
		"ok": true,
		"log_dir": log_dir,
		"bundle_path": bundle_path,
		"file_name": file_name,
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
			"error": String(bundle.get("error", "导出日志失败")),
		}

	var bundle_path := String(bundle.get("bundle_path", ""))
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
			share_res = (sharer_val as Callable).call(bundle_path, chooser_title)
		else:
			share_res = _share_file_android(bundle_path, chooser_title)
		return {
			"ok": bool(share_res.get("ok", false)),
			"action": "android_share",
			"log_dir": log_dir,
			"bundle_path": bundle_path,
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
			"bundle_path": bundle_path,
			"error": "" if err == OK else "打开日志文件夹失败（err=%d）" % err,
		}

	# Web 或其他无本地文件管理器/系统分享面板的环境：降级到剪贴板
	var content := FileAccess.get_file_as_string(bundle_path)
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(content)
	return {
		"ok": true,
		"action": "clipboard_fallback",
		"log_dir": log_dir,
		"bundle_path": bundle_path,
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
	intent.setType("text/plain")
	intent.putExtra("android.intent.extra.STREAM", uri)
	intent.putExtra("android.intent.extra.SUBJECT", global_file_path.get_file())
	intent.addFlags(FLAG_GRANT_READ_URI_PERMISSION)

	var chooser = intent_cls.createChooser(intent, chooser_title)
	if chooser == null:
		return {"ok": false, "error": "Intent.createChooser 返回空"}
	chooser.addFlags(FLAG_GRANT_READ_URI_PERMISSION)
	activity.startActivity(chooser)
	return {"ok": true, "error": ""}
