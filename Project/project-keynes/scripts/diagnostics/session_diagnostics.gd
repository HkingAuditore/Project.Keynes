class_name SessionDiagnostics
extends RefCounted

const RENDER_MODES := ["0 正常", "1 纯色六边形", "2 陆地＋纯色水面", "3 陆地＋水面", "4 加建筑和植被", "5 加天气和迷雾"]
const TERRAIN_LAYER := 1 << 19
static var render_mode := 0


static func valid_render_mode(value: Variant) -> int:
	return value if value is int and value >= 0 and value < RENDER_MODES.size() else 0


static func isolate_environment() -> bool:
	return render_mode >= 1 and render_mode <= 4


const DEFAULT_DIAG_PATH := "user://last_session_diag.json"
const LOG_DIR := "user://logs"
const SCHEMA_VERSION := 1
const MAX_BREADCRUMBS := 16
const MAX_LOG_TAIL_LINES := 80
const MAX_REPORT_CHARS := 14000

const STATE_MENU := "menu"
const STATE_CREATING_MAP := "creating_map"
const STATE_RUNNING := "running"
const STATE_EXITED_CLEANLY := "exited_cleanly"

static var _initialized := false
static var _diag_path := DEFAULT_DIAG_PATH
static var _current_session: Dictionary = {}
static var _previous_session: Dictionary = {}
static var _previous_abnormal_exit := false
static var _abnormal_prompt_acknowledged := false


static func begin_session(path_override: String = "", log_dir_override: String = "") -> void:
	_diag_path = DEFAULT_DIAG_PATH if path_override.is_empty() else path_override
	_previous_session = _read_json_file(_diag_path)
	_previous_abnormal_exit = is_abnormal_session(_previous_session)
	_abnormal_prompt_acknowledged = false
	_initialized = true
	var now_utc := Time.get_datetime_string_from_system(true)
	_current_session = {
		"schema_version": SCHEMA_VERSION,
		"session_id": "%s_%d" % [now_utc, Time.get_ticks_usec()],
		"started_at_utc": now_utc,
		"updated_at_utc": now_utc,
		"uptime_msec": Time.get_ticks_msec(),
		"state": STATE_MENU,
		"stage": "boot",
		"stage_detail": {},
		"device": collect_device_profile(),
		"map_params": {},
		"tile_layout": {},
		"breadcrumbs": [],
	}
	if not log_dir_override.is_empty():
		_current_session["log_dir_override"] = log_dir_override
	_append_breadcrumb("boot", {})
	_persist_current()


static func is_abnormal_session(record: Dictionary) -> bool:
	if record.is_empty():
		return false
	return String(record.get("state", "")) == STATE_CREATING_MAP


static func is_unclean_exit(record: Dictionary) -> bool:
	if record.is_empty():
		return false
	var state := String(record.get("state", ""))
	return state == STATE_CREATING_MAP or state == STATE_RUNNING


static func has_previous_abnormal_exit() -> bool:
	return _previous_abnormal_exit and not _abnormal_prompt_acknowledged


static func acknowledge_previous_abnormal_exit() -> void:
	_abnormal_prompt_acknowledged = true


static func previous_session() -> Dictionary:
	return _previous_session.duplicate(true)


static func current_session() -> Dictionary:
	return _current_session.duplicate(true)


static func mark_creating_map(kind: String, map_params: Dictionary = {}) -> void:
	_ensure_started()
	_current_session["state"] = STATE_CREATING_MAP
	var params := map_params.duplicate(true)
	params["kind"] = kind
	var settings := _current_settings()
	params["render_quality"] = str(settings.get("render_quality", "unknown"))
	render_mode = 0
	if OS.has_feature("render_probe"):
		render_mode = valid_render_mode(settings.get("render_probe"))
		params["render_probe"] = RENDER_MODES[render_mode]
		print("[render-probe] ", RENDER_MODES[render_mode])
	_current_session["map_params"] = params
	_current_session["tile_layout"] = {}
	_set_stage("begin_%s" % kind, params)


static func record_breadcrumb(stage: String, detail: Dictionary = {}) -> void:
	_ensure_started()
	_set_stage(stage, detail)


static func record_tile_layout(layout) -> void:
	_ensure_started()
	if layout == null:
		return
	var summary := {
		"mode": String(layout.mode),
		"profile": String(layout.profile),
		"grid_size": "%dx%d" % [int(layout.grid_size.x), int(layout.grid_size.y)],
		"layers": int(layout.layer_count),
		"layer_size": "%dx%d" % [int(layout.layer_size.x), int(layout.layer_size.y)],
		"effective_texels_per_hex": snappedf(float(layout.effective_texels_per_hex), 0.01),
		"estimated_resident_mb": snappedf(float(layout.estimated_resident_bytes) / 1048576.0, 0.1),
		"estimated_peak_mb": snappedf(float(layout.estimated_peak_bytes) / 1048576.0, 0.1),
		"degradation_reason": String(layout.degradation_reason),
		"fallback_reason": String(layout.fallback_reason),
	}
	_current_session["tile_layout"] = summary
	_set_stage("visual_tiles_layout", summary)


static func mark_running(stage: String = "first_frame_ok", detail: Dictionary = {}) -> void:
	_ensure_started()
	_current_session["state"] = STATE_RUNNING
	_set_stage(stage, detail)


static func mark_menu(stage: String = "menu_ready", detail: Dictionary = {}) -> void:
	_ensure_started()
	_current_session["state"] = STATE_MENU
	_set_stage(stage, detail)


static func mark_exited_cleanly(stage: String = "quit_clean") -> void:
	if not _initialized:
		return
	_current_session["state"] = STATE_EXITED_CLEANLY
	_set_stage(stage, {})


static func previous_crash_summary_text() -> String:
	if _previous_session.is_empty():
		return ""
	var stage := String(_previous_session.get("stage", "unknown"))
	var updated := String(_previous_session.get("updated_at_utc", ""))
	var device: Dictionary = _previous_session.get("device", {})
	var model := String(device.get("model_name", ""))
	var gpu := String(device.get("video_adapter", ""))
	var params: Dictionary = _previous_session.get("map_params", {})
	var map_desc := ""
	if params.has("width") and params.has("height"):
		map_desc = "%sx%s (quality=%s)" % [
			str(params.get("width", "?")),
			str(params.get("height", "?")),
			String(params.get("render_quality", "?")),
		]
	var lines := PackedStringArray([
		"上次建图未能完成，最后到达阶段：%s" % stage,
	])
	if params.has("render_probe"):
		lines.append("渲染诊断：%s" % params.render_probe)
	if not map_desc.is_empty():
		lines.append("地图配置：%s" % map_desc)
	if not model.is_empty() or not gpu.is_empty():
		lines.append("设备：%s / %s" % [model if not model.is_empty() else String(device.get("os_name", "?")), gpu])
	if not updated.is_empty():
		lines.append("时间(UTC)：%s" % updated)
	return "\n".join(lines)


static func collect_device_profile() -> Dictionary:
	var mem_info: Dictionary = {}
	if OS.has_method("get_memory_info"):
		var raw: Dictionary = OS.get_memory_info()
		for key in raw:
			var val = raw[key]
			if val is int or val is float:
				mem_info[String(key) + "_mb"] = snappedf(float(val) / 1048576.0, 1.0)
	var profile := {
		"os_name": OS.get_name(),
		"os_version": OS.get_version(),
		"model_name": OS.get_model_name(),
		"processor_name": OS.get_processor_name(),
		"processor_count": OS.get_processor_count(),
		"is_mobile": OS.has_feature("mobile"),
		"is_web": OS.has_feature("web"),
		"is_debug": OS.is_debug_build(),
		"rendering_method": RenderingServer.get_current_rendering_method(),
		"video_adapter": RenderingServer.get_video_adapter_name(),
		"video_vendor": RenderingServer.get_video_adapter_vendor(),
		"video_api_version": RenderingServer.get_video_adapter_api_version(),
		"memory_mb": mem_info,
		"render_quality": _current_render_quality(),
	}
	return profile


static func build_clipboard_report(log_dir_override: String = "") -> String:
	_ensure_started()
	var sections := PackedStringArray()
	sections.append("=== Project.Keynes 诊断报告 ===")
	sections.append("generated_at_utc: %s" % Time.get_datetime_string_from_system(true))
	if not _previous_session.is_empty():
		sections.append("")
		sections.append("[previous_session] abnormal=%s unclean_exit=%s" % [
			str(_previous_abnormal_exit), str(is_unclean_exit(_previous_session))])
		sections.append(JSON.stringify(_previous_session, "  ", true))
	sections.append("")
	sections.append("[current_session]")
	var cur := _current_session.duplicate(true)
	cur.erase("log_dir_override")
	sections.append(JSON.stringify(cur, "  ", true))
	var effective_log_dir := log_dir_override
	if effective_log_dir.is_empty():
		effective_log_dir = String(_current_session.get("log_dir_override", LOG_DIR))
	var log_tail := _read_recent_log_tail(effective_log_dir,
		_previous_abnormal_exit or is_unclean_exit(_previous_session))
	if not log_tail.is_empty():
		sections.append("")
		sections.append("[recent_log_tail]")
		sections.append(log_tail)
	var full_text := "\n".join(sections)
	if full_text.length() > MAX_REPORT_CHARS:
		full_text = full_text.substr(0, MAX_REPORT_CHARS) + "\n... [truncated]"
	return full_text


static func _ensure_started() -> void:
	if not _initialized:
		begin_session()


static func _set_stage(stage: String, detail: Dictionary) -> void:
	var now_utc := Time.get_datetime_string_from_system(true)
	_current_session["stage"] = stage
	_current_session["stage_detail"] = detail.duplicate(true)
	_current_session["updated_at_utc"] = now_utc
	_current_session["uptime_msec"] = Time.get_ticks_msec()
	if _current_session.has("device") and _current_session["device"] is Dictionary:
		(_current_session["device"] as Dictionary)["render_quality"] = _current_render_quality()
	_append_breadcrumb(stage, detail)
	_persist_current()


static func _append_breadcrumb(stage: String, detail: Dictionary) -> void:
	var list: Array = _current_session.get("breadcrumbs", [])
	var entry := {
		"stage": stage,
		"t_ms": Time.get_ticks_msec(),
	}
	if not detail.is_empty():
		entry["detail"] = detail.duplicate(true)
	list.append(entry)
	while list.size() > MAX_BREADCRUMBS:
		list.remove_at(0)
	_current_session["breadcrumbs"] = list


static func _persist_current() -> void:
	if _diag_path.is_empty():
		return
	var file := FileAccess.open(_diag_path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(_current_session, "  ", true))
	file.flush()
	file.close()


static func _read_json_file(path: String) -> Dictionary:
	if path.is_empty() or not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text.strip_edges().is_empty():
		return {}
	var parsed = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed
	return {}


static func _current_render_quality() -> String:
	return str(_current_settings().get("render_quality", "unknown"))


static func _current_settings() -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return {}
	var settings := tree.root.get_node_or_null("GameSettings")
	if settings == null or not settings.has_method("values"):
		return {}
	return settings.call("values")


static func _read_recent_log_tail(log_dir: String, prefer_previous: bool) -> String:
	var dir := DirAccess.open(log_dir)
	if dir == null:
		return ""
	var entries: Array[Dictionary] = []
	dir.list_dir_begin()
	var name := dir.get_next()
	while not name.is_empty():
		if not dir.current_is_dir() and name.ends_with(".log"):
			var full_path := log_dir.path_join(name)
			entries.append({
				"path": full_path,
				"name": name,
				"mtime": FileAccess.get_modified_time(full_path),
			})
		name = dir.get_next()
	dir.list_dir_end()
	if entries.is_empty():
		return ""
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["mtime"]) != int(b["mtime"]):
			return int(a["mtime"]) > int(b["mtime"])
		return String(a["name"]) > String(b["name"])
	)
	var target: Dictionary = entries[1] if (prefer_previous and entries.size() >= 2) else entries[0]
	var target_path := String(target["path"])
	var content := FileAccess.get_file_as_string(target_path)
	if content.is_empty():
		return ""
	var lines := content.split("\n")
	var start_idx := maxi(0, lines.size() - MAX_LOG_TAIL_LINES)
	var tail := PackedStringArray(["# file: %s" % String(target["name"])])
	for i in range(start_idx, lines.size()):
		tail.append(lines[i])
	return "\n".join(tail)
