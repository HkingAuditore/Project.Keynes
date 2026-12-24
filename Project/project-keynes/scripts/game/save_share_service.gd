class_name SaveShareService
extends RefCounted

const SaveRepositoryScript = preload("res://scripts/game/save_repository.gd")
const ArchiveContract = preload("res://scripts/game/save_archive_contract.gd")
const MANUAL_SLOT_IDS := ["manual_1", "manual_2", "manual_3"]
const MAX_IMPORT_FILE_BYTES := 256 * 1024 * 1024
const PKSV_FILTER := "*.pksv ; Project.Keynes 存档"


static func is_web() -> bool:
	return OS.has_feature("web")


static func is_mobile() -> bool:
	return OS.has_feature("android") or OS.has_feature("ios")


static func has_native_file_dialog() -> bool:
	return DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)


static func is_manual_slot(slot_id: String) -> bool:
	return slot_id in MANUAL_SLOT_IDS


static func slot_display_name(slot_id: String) -> String:
	if slot_id == "autosave":
		return "自动存档"
	if slot_id.begins_with("manual_"):
		return "手动存档 %s" % slot_id.trim_prefix("manual_")
	return slot_id


static func export_slot_bytes(save_service, slot_id: String) -> Dictionary:
	if save_service == null:
		return _error("save_service_missing", "存档服务不可用。")
	if _is_service_busy(save_service):
		return _error("save_busy", "已有存档请求正在处理。")
	var repository = _resolve_repository(save_service)
	if repository == null:
		return _error("save_service_missing", "存档仓库不可用。")
	var exported: Dictionary = repository.read_slot_raw_bytes(slot_id)
	if not bool(exported.get("ok", false)):
		return exported
	var compatibility := _check_coordinator_compatibility(save_service, exported.get("header", {}), PackedByteArray())
	if not bool(compatibility.get("ok", false)):
		return compatibility
	return exported


static func import_slot_bytes(tree: SceneTree, save_service, slot_id: String,
		raw_bytes: PackedByteArray) -> Dictionary:
	if not is_manual_slot(slot_id):
		return _error("slot_invalid", "只能导入到手动存档槽位。")
	if save_service == null:
		return _error("save_service_missing", "存档服务不可用。")
	if _is_service_busy(save_service):
		return _error("save_busy", "已有存档请求正在处理。")
	var repository = _resolve_repository(save_service)
	if repository == null:
		return _error("save_service_missing", "存档仓库不可用。")
	var validated: Dictionary = repository.validate_import_bytes(raw_bytes)
	if not bool(validated.get("ok", false)):
		return validated
	var compatibility := _check_coordinator_compatibility(
		save_service,
		validated.get("header", {}),
		validated.get("pkmi_bytes", PackedByteArray()))
	if not bool(compatibility.get("ok", false)):
		return compatibility
	var change: Dictionary = repository.begin_slot_change(slot_id, false)
	if not bool(change.get("ok", false)):
		return change
	var result: Dictionary = repository.import_slot_bytes(slot_id, raw_bytes)
	if change.has("ticket"):
		if tree == null:
			return _error("save_persistence_failed", "无法完成浏览器存档同步。")
		_set_service_busy(save_service, true)
		result = await SaveRepositoryScript.commit_web_slot(tree, change, result)
		_set_service_busy(save_service, false)
	return result


static func write_export_file(target_path: String, raw_bytes: PackedByteArray) -> Dictionary:
	var cleaned := target_path.strip_edges()
	if cleaned.is_empty():
		return _error("export_path_invalid", "导出路径无效。")
	if raw_bytes.is_empty():
		return _error("save_truncated", "存档内容为空，无法导出。")
	if not cleaned.begins_with("content://") and not cleaned.to_lower().ends_with(".pksv"):
		cleaned += ".pksv"
	var file := FileAccess.open(cleaned, FileAccess.WRITE)
	if file == null:
		return _error("export_write_failed", "无法写入导出文件：%s" % cleaned.get_file())
	file.store_buffer(raw_bytes)
	file.flush()
	file.close()
	return {
		"ok": true,
		"code": "ok",
		"message": "已导出存档：%s" % cleaned.get_file(),
		"path": cleaned,
		"filename": cleaned.get_file(),
	}


static func read_import_file(source_path: String) -> Dictionary:
	var cleaned := source_path.strip_edges()
	if cleaned.is_empty():
		return _error("import_path_invalid", "未选择存档文件。")
	var file := FileAccess.open(cleaned, FileAccess.READ)
	if file == null:
		return _error("import_open_failed", "无法打开所选存档文件。")
	var length := file.get_length()
	if length <= 0:
		file.close()
		return _error("save_truncated", "所选存档文件为空。")
	if length > MAX_IMPORT_FILE_BYTES:
		file.close()
		return _error("save_too_large", "所选存档文件超过容量限制。")
	var raw_bytes := file.get_buffer(length)
	file.close()
	return {
		"ok": true,
		"code": "ok",
		"message": "",
		"bytes": raw_bytes,
		"path": cleaned,
		"filename": cleaned.get_file(),
	}


static func export_slot_interactive(host: Node, save_service, slot_id: String) -> Dictionary:
	if host == null or not host.is_inside_tree():
		return _error("ui_unavailable", "界面尚未就绪，请稍后重试。")
	var exported := export_slot_bytes(save_service, slot_id)
	if not bool(exported.get("ok", false)):
		return exported
	var raw_bytes: PackedByteArray = exported.get("bytes", PackedByteArray())
	var filename := String(exported.get("suggested_filename", "ProjectKeynes.pksv"))
	if is_web():
		return _export_web(raw_bytes, filename)
	if has_native_file_dialog():
		var picked := await _pick_path_native(
			host.get_tree(),
			"导出存档",
			_default_share_dir(),
			filename,
			DisplayServer.FILE_DIALOG_MODE_SAVE_FILE)
		if bool(picked.get("cancelled", false)):
			return picked
		if not bool(picked.get("ok", false)):
			return picked
		return write_export_file(String(picked.get("path", "")), raw_bytes)
	if is_mobile():
		return _export_mobile_fallback(raw_bytes, filename)
	var fallback := await _pick_path_dialog(host, "导出存档", filename, FileDialog.FILE_MODE_SAVE_FILE)
	if bool(fallback.get("cancelled", false)):
		return fallback
	if not bool(fallback.get("ok", false)):
		return fallback
	return write_export_file(String(fallback.get("path", "")), raw_bytes)


static func import_slot_interactive(host: Node, save_service, slot_id: String) -> Dictionary:
	if host == null or not host.is_inside_tree():
		return _error("ui_unavailable", "界面尚未就绪，请稍后重试。")
	if not is_manual_slot(slot_id):
		return _error("slot_invalid", "只能导入到手动存档槽位。")
	if save_service == null:
		return _error("save_service_missing", "存档服务不可用。")
	if _is_service_busy(save_service):
		return _error("save_busy", "已有存档请求正在处理。")
	var raw_bytes := PackedByteArray()
	if is_web():
		var web_read := await _pick_bytes_web(host.get_tree())
		if bool(web_read.get("cancelled", false)) or not bool(web_read.get("ok", false)):
			return web_read
		raw_bytes = web_read.get("bytes", PackedByteArray())
	else:
		var picked: Dictionary
		if has_native_file_dialog():
			picked = await _pick_path_native(
				host.get_tree(),
				"导入存档（.pksv）",
				_default_share_dir(),
				"",
				DisplayServer.FILE_DIALOG_MODE_OPEN_FILE)
		else:
			picked = await _pick_path_dialog(host, "导入存档（.pksv）", "", FileDialog.FILE_MODE_OPEN_FILE)
		if bool(picked.get("cancelled", false)) or not bool(picked.get("ok", false)):
			return picked
		var read := read_import_file(String(picked.get("path", "")))
		if not bool(read.get("ok", false)):
			return read
		raw_bytes = read.get("bytes", PackedByteArray())
	var imported := await import_slot_bytes(host.get_tree(), save_service, slot_id, raw_bytes)
	if not bool(imported.get("ok", false)):
		return imported
	var header: Dictionary = imported.get("header", {})
	var cname := String(header.get("country_name", "")).strip_edges()
	var summary := "「%s」" % cname if not cname.is_empty() else "存档"
	imported["message"] = "已导入%s到%s，可直接加载。" % [summary, slot_display_name(slot_id)]
	return imported


static func _export_web(raw_bytes: PackedByteArray, filename: String) -> Dictionary:
	var bridge := Engine.get_singleton("JavaScriptBridge")
	if bridge == null:
		return _error("web_bridge_missing", "浏览器下载接口不可用。")
	bridge.call("download_buffer", raw_bytes, filename, "application/octet-stream")
	return {
		"ok": true,
		"code": "ok",
		"message": "已开始下载存档：%s" % filename,
		"filename": filename,
	}


static func _pick_bytes_web(tree: SceneTree) -> Dictionary:
	var bridge := Engine.get_singleton("JavaScriptBridge")
	if bridge == null:
		return _error("web_bridge_missing", "浏览器文件选择接口不可用。")
	var state := {"done": false, "status": "cancelled", "payload": "", "name": ""}
	var on_done = bridge.call("create_callback", func(args: Array) -> void:
		state.status = String(args[0]) if args.size() > 0 else "cancelled"
		state.payload = String(args[1]) if args.size() > 1 else ""
		state.name = String(args[2]) if args.size() > 2 else ""
		state.done = true)
	var window: Object = bridge.call("get_interface", "window")
	if window == null:
		return _error("web_bridge_missing", "无法访问浏览器窗口。")
	window.set("__pkImportSaveDone", on_done)
	var js := """
		(function() {
			var cb = window.__pkImportSaveDone;
			delete window.__pkImportSaveDone;
			if (!cb) return;
			var finished = false;
			function finish(status, payload, name) {
				if (finished) return;
				finished = true;
				window.removeEventListener('focus', onFocus);
				if (input.parentNode) input.parentNode.removeChild(input);
				cb(status, payload || '', name || '');
			}
			var input = document.createElement('input');
			input.type = 'file';
			input.accept = '.pksv,application/octet-stream';
			input.style.display = 'none';
			function onFocus() {
				setTimeout(function() {
					if (!finished && (!input.files || input.files.length === 0)) {
						finish('cancelled', '', '');
					}
				}, 500);
			}
			input.addEventListener('cancel', function() { finish('cancelled', '', ''); });
			input.addEventListener('change', function() {
				var file = input.files && input.files[0];
				if (!file) { finish('cancelled', '', ''); return; }
				if (file.size <= 0) { finish('empty', '', file.name || ''); return; }
				if (file.size > %d) { finish('too_large', '', file.name || ''); return; }
				var reader = new FileReader();
				reader.onerror = function() { finish('read_error', '', file.name || ''); };
				reader.onload = function() {
					var res = String(reader.result || '');
					var comma = res.indexOf(',');
					var b64 = comma >= 0 ? res.slice(comma + 1) : '';
					finish(b64 ? 'ok' : 'read_error', b64, file.name || '');
				};
				reader.readAsDataURL(file);
			});
			document.body.appendChild(input);
			window.addEventListener('focus', onFocus);
			input.click();
		})();
	""" % MAX_IMPORT_FILE_BYTES
	bridge.call("eval", js, true)
	while not bool(state.done):
		await tree.process_frame
	# Keep callback reference alive until await completes.
	if on_done == null:
		pass
	match String(state.status):
		"ok":
			var bytes := Marshalls.base64_to_raw(String(state.payload))
			if bytes.is_empty():
				return _error("import_decode_failed", "无法解码浏览器读取的存档文件。")
			return {"ok": true, "code": "ok", "message": "", "bytes": bytes, "filename": String(state.name)}
		"empty":
			return _error("save_truncated", "所选存档文件为空。")
		"too_large":
			return _error("save_too_large", "所选存档文件超过容量限制。")
		"read_error":
			return _error("import_open_failed", "浏览器未能读取所选存档文件。")
		_:
			return _cancelled()


static func _pick_path_native(tree: SceneTree, title: String, current_dir: String,
		filename: String, mode: DisplayServer.FileDialogMode) -> Dictionary:
	var state := {"done": false, "ok": false, "path": ""}
	var err := DisplayServer.file_dialog_show(
		title,
		current_dir,
		filename,
		false,
		mode,
		PackedStringArray([PKSV_FILTER]),
		func(status: bool, selected_paths: PackedStringArray, _filter_index: int) -> void:
			state.ok = status and not selected_paths.is_empty()
			state.path = String(selected_paths[0]) if state.ok else ""
			state.done = true)
	if err != OK:
		return _error("file_dialog_failed", "无法打开系统文件选择器。")
	while not bool(state.done):
		await tree.process_frame
	if not bool(state.ok) or String(state.path).strip_edges().is_empty():
		return _cancelled()
	return {"ok": true, "code": "ok", "message": "", "path": String(state.path)}


static func _pick_path_dialog(host: Node, title: String, filename: String,
		mode: FileDialog.FileMode) -> Dictionary:
	var dialog := FileDialog.new()
	dialog.title = title
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.filters = PackedStringArray([PKSV_FILTER])
	var start_dir := _default_share_dir()
	if not start_dir.is_empty() and DirAccess.dir_exists_absolute(start_dir):
		dialog.current_dir = start_dir
	if not filename.is_empty():
		dialog.current_file = filename
	var state := {"done": false, "ok": false, "path": ""}
	dialog.file_selected.connect(func(path: String) -> void:
		state.ok = true
		state.path = path
		state.done = true)
	dialog.canceled.connect(func() -> void:
		state.done = true)
	host.add_child(dialog)
	dialog.popup_centered_ratio(0.65)
	while not bool(state.done) and is_instance_valid(dialog):
		await host.get_tree().process_frame
	if is_instance_valid(dialog):
		dialog.queue_free()
	if not bool(state.ok) or String(state.path).strip_edges().is_empty():
		return _cancelled()
	return {"ok": true, "code": "ok", "message": "", "path": String(state.path)}


static func _export_mobile_fallback(raw_bytes: PackedByteArray, filename: String) -> Dictionary:
	var dir := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if dir.is_empty() or not DirAccess.dir_exists_absolute(dir):
		dir = ProjectSettings.globalize_path("user://exports")
		DirAccess.make_dir_recursive_absolute(dir)
	var written := write_export_file(dir.path_join(filename), raw_bytes)
	if bool(written.get("ok", false)):
		written["message"] = "已导出存档到：%s" % String(written.get("path", filename))
	return written


static func _default_share_dir() -> String:
	var downloads := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	if not downloads.is_empty() and DirAccess.dir_exists_absolute(downloads):
		return downloads
	var docs := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if not docs.is_empty() and DirAccess.dir_exists_absolute(docs):
		return docs
	return ProjectSettings.globalize_path("user://saves")


static func _resolve_repository(save_service):
	if save_service is SaveRepositoryScript:
		return save_service
	if save_service is Object and "_repository" in save_service:
		return save_service.get("_repository")
	return null


static func _is_service_busy(save_service) -> bool:
	return save_service is Object and "_busy" in save_service and bool(save_service.get("_busy"))


static func _set_service_busy(save_service, busy: bool) -> void:
	if save_service is Object and "_busy" in save_service:
		save_service.set("_busy", busy)


static func _check_coordinator_compatibility(save_service, header: Dictionary,
		pkmi_bytes: PackedByteArray) -> Dictionary:
	if not pkmi_bytes.is_empty():
		var military_error := ArchiveContract.military_archive_error(pkmi_bytes)
		if not military_error.is_empty():
			return _error(military_error, ArchiveContract.LEGACY_MILITARY_REASON
				if military_error == "pkmi_version_incompatible" else "存档中的军事数据已损坏或版本不兼容。")
	if save_service != null and save_service.has_method("_filter_compatible_slots"):
		var probe := [{
			"slot_id": "manual_1",
			"exists": true,
			"loadable": true,
			"incompatible": false,
			"reason": "",
			"provider_manifest": header.get("provider_manifest", []),
		}]
		var filtered: Array = save_service.call("_filter_compatible_slots", probe)
		if not filtered.is_empty() and not bool(filtered[0].get("loadable", false)):
			return _error("save_incompatible", String(filtered[0].get("reason", "存档与当前游戏版本不兼容。")))
	return {"ok": true, "code": "ok", "message": ""}


static func _cancelled() -> Dictionary:
	return {"ok": false, "code": "cancelled", "cancelled": true, "message": ""}


static func _error(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "cancelled": false, "message": message}
