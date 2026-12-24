class_name SaveRepository
extends RefCounted

const ContainerReader = preload("res://scripts/game/save_container_reader.gd")
const FORMAT_VERSION := ContainerReader.FORMAT_VERSION
const MAGIC := "PKSV"
const LEGACY_FORMAT_REASON := ContainerReader.LEGACY_FORMAT_REASON
const TECHNOLOGY_INDUSTRY_REVISION := 2
const LEGACY_TECHNOLOGY_INDUSTRY_REVISION := 1
const LEGACY_INDUSTRY_REASON := "该存档使用旧产业科技规则，无法载入当前版本。请新建游戏或从兼容版本继续。"
const SAVE_DIR := "user://saves"
const SLOT_IDS := ["manual_1", "manual_2", "manual_3", "autosave"]
var _save_dir: String


## 诊断用存档目录重定向。给定一份玩家 .pksv 后，复现工具把它拷进一个临时目录再
## 指向这里，这样"加载玩家存档续跑"不需要覆盖玩家自己的槽位。仅调试构建生效，
## 导出的正式版本永远用 SAVE_DIR。
const SAVE_DIR_OVERRIDE_ENV := "PK_SAVE_DIR"


func _init(save_dir: String = "") -> void:
	if save_dir.is_empty():
		save_dir = SAVE_DIR
		if OS.is_debug_build():
			var override := OS.get_environment(SAVE_DIR_OVERRIDE_ENV).strip_edges()
			if not override.is_empty():
				save_dir = override
				print("[save-repository] slot directory overridden to %s" % override)
	_save_dir = save_dir


## Header-only by default. Full checks run in the background or on actual load.
func list_slots(validate_sections: bool = false) -> Array:
	_ensure_directory()
	var slots: Array = []
	for slot_id in SLOT_IDS:
		var path := _slot_path(slot_id)
		var read := _read_container(path, false, validate_sections)
		if not bool(read.get("ok", false)):
			var backup := _read_container(path + ".bak", false, validate_sections)
			if _use_backup(read, backup):
				read = backup
		var header: Dictionary = read.get("header", {})
		var format_version := int(read.get("format_version", -1))
		if format_version < 0:
			format_version = _peek_format_version(path)
			if format_version < 0:
				format_version = _peek_format_version(path + ".bak")
		var exists := FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")
		slots.append({
			"slot_id": slot_id,
			"exists": exists,
			"integrity_checked": validate_sections and bool(read.get("ok", false)),
			"loadable": bool(read.get("ok", false)) and _compatible(header),
			"incompatible": exists and (not bool(read.get("ok", false)) or not _compatible(header)),
			"format_version": format_version,
			"reason": _reason_for(read, header),
			"difficulty": int(header.get("difficulty", -1)),
			"country_name": String(header.get("country_name", "")),
			"day": int(header.get("day", 0)),
			"seed": int(header.get("seed", 0)),
			"width": int(header.get("width", 0)),
			"height": int(header.get("height", 0)),
			"saved_at": String(header.get("saved_at", "")),
			"technology_industry_revision": _technology_industry_revision(header),
			"provider_manifest": header.get("provider_manifest", []),
		})
	return slots


func verify_slots_background(completion: Array) -> void:
	completion.append(list_slots(true))


## GDScript 直接赋值共享可变引用。经原生属性取回独立的写时复制句柄，
## 源数组以后被修改也不会影响后台读取，捕获时无需复制整个字节区。
static func snapshot_bytes(data: PackedByteArray) -> PackedByteArray:
	var buffer := StreamPeerBuffer.new()
	buffer.data_array = data
	return buffer.data_array


## 单段原生数据保留写时复制快照。其他结构仍在安全边界整体序列化。
static func freeze_hash_payload(index: int, sections: Dictionary) -> Dictionary:
	if sections.size() == 1 and not sections.is_typed():
		var key = sections.keys()[0]
		if key is String and sections[key] is PackedByteArray:
			return {"manifest_index": index, "section_id": key, "bytes": snapshot_bytes(sections[key])}
	return {"manifest_index": index, "bytes": var_to_bytes(sections)}


static func provider_digest(payload: Dictionary) -> String:
	var data: PackedByteArray = payload.bytes
	if not payload.has("section_id"):
		return _sha256(data)
	var key: String = payload.section_id
	# 用引擎生成字典和键的编码，仅替换尾部数组长度。按同一对齐余数
	# 实测小样本，编码规则变化时退回完整序列化，不改变旧存档哈希。
	var prefix := var_to_bytes({key: PackedByteArray()})
	var padding := PackedByteArray()
	padding.resize((4 - data.size() % 4) % 4)
	padding.fill(0)
	var sample := PackedByteArray([1, 2, 3, 4, 5, 6, 7])
	sample.resize(4 + data.size() % 4)
	if prefix.size() < 4:
		return _sha256(var_to_bytes({key: data}))
	prefix.encode_u32(prefix.size() - 4, sample.size())
	if prefix + sample + padding != var_to_bytes({key: sample}):
		return _sha256(var_to_bytes({key: data}))
	prefix.encode_u32(prefix.size() - 4, data.size())
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(prefix)
	if not data.is_empty():
		context.update(data)
	if not padding.is_empty():
		context.update(padding)
	return context.finish().hex_encode()


## Only frozen byte arrays cross the worker boundary. The coordinator keeps
## _busy until the verified rename and, on Web, the final IDB transaction.
func write_frozen_slot(tree: SceneTree, slot_id: String, header: Dictionary, sections: Dictionary,
		provider_hash_payloads: Array, background: bool) -> Dictionary:
	if not background:
		var result := write_slot(slot_id, header, sections)
		sections.clear()
		return result
	var completion: Array[Dictionary] = []
	var task := WorkerThreadPool.add_task(write_slot_background.bind(slot_id, header, sections,
		completion, provider_hash_payloads, true), false, "Write PKSV save")
	if task < 0:
		return _error("save_writer_failed", "无法启动后台存档写入。")
	while not WorkerThreadPool.is_task_completed(task):
		await tree.process_frame
	var task_error := WorkerThreadPool.wait_for_task_completion(task)
	sections.clear()
	if task_error != OK or completion.is_empty():
		return _error("save_writer_failed", "后台存档写入未完成。")
	return completion[0]


func begin_slot_change(slot_id: String, deleting: bool) -> Dictionary:
	if not OS.has_feature("web"):
		return {"ok": true}
	if deleting and (slot_id not in SLOT_IDS or slot_id == "autosave"):
		return _error("slot_invalid", "只能删除手动存档。")
	var bridge := Engine.get_singleton("JavaScriptBridge")
	var storage: Object = bridge.get_interface("__pkSaveSync") if bridge != null else null
	if storage == null:
		push_error("[save] Missing Web save bridge. Run patch_web_pack.py --save-sync-only on the Web export.")
		return _error("save_bridge_missing", "当前网页版本缺少存档组件，请刷新后重试。")
	var path := ProjectSettings.globalize_path(_slot_path(slot_id, true))
	var ticket: Object = storage.begin(path, deleting)
	if ticket == null:
		return _error("save_persistence_failed", "浏览器未能打开存档，请检查存储权限和可用空间。")
	return {"ok": true, "storage": storage, "ticket": ticket}


static func commit_web_slot(tree: SceneTree, change: Dictionary, result: Dictionary) -> Dictionary:
	var receipt: Object = change.storage.commit(change.ticket, result.ok)
	while receipt != null and receipt.pending:
		await tree.process_frame
	if result.ok and (receipt == null or not receipt.ok):
		return _error("save_persistence_failed", "浏览器未能写入存档，请检查存储权限和可用空间。")
	return result


## WorkerThreadPool 入口：调用方先把全部 section 冻结为 PackedByteArray。
## completion 只由此任务写，调用方在 wait_for_task_completion 后读取。
func write_slot_background(slot_id: String, header_fields: Dictionary,
		sections: Dictionary, completion: Array[Dictionary],
		provider_hash_payloads: Array = [], consume_hash_payloads: bool = false) -> void:
	var header := header_fields.duplicate(true)
	var manifest: Array = header.get("provider_manifest", [])
	var seen := {}
	for payload in provider_hash_payloads:
		if not payload is Dictionary or not payload.get("manifest_index") is int:
			completion.append(_error("save_provider_hash_invalid", "Provider hash payload is invalid."))
			return
		var index: int = payload.manifest_index
		if index < 0 or index >= manifest.size() or seen.has(index) \
				or not payload.get("bytes") is PackedByteArray:
			completion.append(_error("save_provider_hash_invalid", "Provider hash payload is invalid."))
			return
		if payload.has("section_id"):
			var ids = manifest[index].get("sections", [])
			if not payload.section_id is String or ids.size() != 1 or ids[0] != payload.section_id:
				completion.append(_error("save_provider_hash_invalid", "Provider section is invalid."))
				return
		seen[index] = true
		var state_hash := provider_digest(payload)
		if payload.has("expected_hash") and state_hash != String(payload.expected_hash):
			completion.append(_error("save_provider_hash_mismatch", "Provider hash differs from the boundary reference."))
			return
		manifest[index]["state_hash"] = state_hash
	# Only the coordinator transfers exclusive ownership of these byte copies.
	# Free them before compression and read-back allocate their working buffers.
	if consume_hash_payloads:
		provider_hash_payloads.clear()
	completion.append(write_slot(slot_id, header, sections))


func write_slot(slot_id: String, header_fields: Dictionary, sections: Dictionary) -> Dictionary:
	if slot_id not in SLOT_IDS:
		return _error("slot_invalid", "存档槽位无效。")
	var path := _slot_path(slot_id, true)
	if slot_id == "autosave":
		for suffix in ["", ".bak"]:
			var existing := _peek_format_version(path + String(suffix))
			if existing >= 0 and existing != FORMAT_VERSION:
				return _error("autosave_version_incompatible", "已保留其他版本的自动存档，请使用手动存档。")
	_ensure_directory()
	var section_table: Array = []
	var has_runtime := sections.has("simulation_runtime")
	var section_count := sections.size() + (0 if has_runtime else 1)
	if section_count > ContainerReader.MAX_SECTIONS:
		return _error("save_too_large", "存档数据数量超过容量限制。")
	var total_bytes := 0
	var blocks: Array[PackedByteArray] = []
	var offset := 0
	var section_ids := sections.keys()
	# PKSV v2 always carries the runtime section.  Low-level repository tests and
	# legacy callers may omit it; an empty section keeps the container shape
	# valid while the runtime coordinator supplies the authoritative payload.
	if not has_runtime:
		section_ids.append("simulation_runtime")
	section_ids.sort()
	for raw_id in section_ids:
		if not raw_id is String or raw_id.is_empty():
			return _error("save_section_table_invalid", "存档数据名称无效。")
		var section_id := String(raw_id)
		var raw_value = sections[raw_id] if sections.has(raw_id) else PackedByteArray()
		var bytes: PackedByteArray = raw_value if raw_value is PackedByteArray \
			else var_to_bytes(raw_value)
		if bytes.size() > ContainerReader.MAX_SECTION_BYTES \
				or bytes.size() > ContainerReader.MAX_TOTAL_BYTES - total_bytes:
			return _error("save_too_large", "存档数据超过容量限制。")
		total_bytes += bytes.size()
		var compressed: PackedByteArray = PackedByteArray() if bytes.is_empty() \
			else bytes.compress(FileAccess.COMPRESSION_ZSTD)
		section_table.append({
			"id": section_id,
			"offset": offset,
			"length": compressed.size(),
			"uncompressed_length": bytes.size(),
			"sha256": _sha256(bytes),
		})
		blocks.append(compressed)
		offset += compressed.size()
	var header := header_fields.duplicate(true)
	header.merge({
		"magic": MAGIC,
		"format_version": FORMAT_VERSION,
		"technology_industry_revision": TECHNOLOGY_INDUSTRY_REVISION,
		"application_version": ProjectSettings.get_setting("application/config/version", "dev"),
		"generator_hash": compatibility_hash(),
		"sections": section_table,
	}, true)
	var header_bytes := JSON.stringify(header).to_utf8_buffer()
	if header_bytes.size() > ContainerReader.MAX_HEADER_BYTES:
		return _error("save_too_large", "存档头超过容量限制。")
	# Validate the on-disk JSON types, including packed provider section arrays.
	var encoded_header = JSON.parse_string(header_bytes.get_string_from_utf8())
	if not encoded_header is Dictionary:
		return _error("save_header_invalid", "存档头无法编码。")
	var checked := ContainerReader.validate_header(encoded_header, offset)
	if not bool(checked.ok):
		return checked
	var temp_path := path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return _error("save_open_failed", "无法创建临时存档文件。")
	file.store_buffer(MAGIC.to_ascii_buffer())
	file.store_32(FORMAT_VERSION)
	file.store_32(header_bytes.size())
	file.store_buffer(header_bytes)
	for block in blocks:
		file.store_buffer(block)
	file.flush()
	file.close()
	# Release compressed blocks before read-back verification, and validate
	# sections streaming one-by-one without retaining all decompressed payloads.
	blocks.clear()
	var verified := _read_container(temp_path, false, true)
	if not bool(verified.get("ok", false)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temp_path))
		return _error("save_verify_failed", "临时存档校验失败：%s" % String(verified.get("message", "")))
	var absolute := ProjectSettings.globalize_path(path)
	var absolute_temp := ProjectSettings.globalize_path(temp_path)
	var absolute_backup := ProjectSettings.globalize_path(path + ".bak")
	var had_primary := FileAccess.file_exists(path)
	if had_primary:
		if FileAccess.file_exists(path + ".bak"):
			DirAccess.remove_absolute(absolute_backup)
		var backup_error := DirAccess.rename_absolute(absolute, absolute_backup)
		if backup_error != OK:
			return _error("save_backup_failed", "无法备份旧存档。")
	var replace_error := DirAccess.rename_absolute(absolute_temp, absolute)
	if replace_error != OK:
		if had_primary:
			DirAccess.rename_absolute(absolute_backup, absolute)
		return _error("save_replace_failed", "无法替换存档文件。")
	return {"ok": true, "code": "ok", "message": "", "path": path, "header": header}


## Preserve the failure of the file that exists. A missing primary with an
## incompatible backup must be listed the same way it is diagnosed on load.
static func _use_backup(primary: Dictionary, backup: Dictionary) -> bool:
	return backup.get("ok", false) or primary.get("code") == "save_missing"


func load_slot(slot_id: String) -> Dictionary:
	if slot_id not in SLOT_IDS:
		return _error("slot_invalid", "存档槽位无效。")
	var path := _slot_path(slot_id)
	var result := _read_container(path, true)
	if not bool(result.get("ok", false)):
		var backup := _read_container(path + ".bak", true)
		if _use_backup(result, backup):
			result = backup
	if not bool(result.get("ok", false)):
		return result
	if not _compatible(result.header):
		if _technology_industry_revision(result.header) != TECHNOLOGY_INDUSTRY_REVISION:
			return _error("technology_industry_revision_incompatible", LEGACY_INDUSTRY_REASON)
		return _error("save_incompatible", "存档由不兼容的生成器或版本创建。")
	result["slot_id"] = slot_id
	return result


func load_preview(slot_id: String) -> Dictionary:
	if slot_id not in SLOT_IDS:
		return _error("slot_invalid", "存档槽位无效。")
	var path := _slot_path(slot_id)
	var result := _read_section(path, "preview", false)
	if not bool(result.get("ok", false)):
		var backup := _read_section(path + ".bak", "preview", false)
		if _use_backup(result, backup):
			result = backup
	return result


func delete_manual_slot(slot_id: String) -> Dictionary:
	if slot_id not in ["manual_1", "manual_2", "manual_3"]:
		return _error("slot_invalid", "只能删除手动存档。")
	for suffix in ["", ".bak", ".tmp"]:
		var path: String = _slot_path(slot_id) + String(suffix)
		if FileAccess.file_exists(path):
			var error := DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
			if error != OK:
				return _error("save_delete_failed", "无法删除存档。")
	return {"ok": true, "code": "ok", "message": ""}


static func build_export_filename(slot_id: String, header: Dictionary) -> String:
	var country := String(header.get("country_name", "")).strip_edges()
	var safe_country := _sanitize_filename_segment(country, 32)
	if safe_country.is_empty():
		safe_country = "save"
	var day_num := maxi(0, int(header.get("day", 0)))
	var safe_slot := _sanitize_filename_segment(slot_id, 16)
	if safe_slot.is_empty():
		safe_slot = "slot"
	return "ProjectKeynes_%s_day%d_%s.pksv" % [safe_country, day_num, safe_slot]


func read_slot_raw_bytes(slot_id: String) -> Dictionary:
	if slot_id not in SLOT_IDS:
		return _error("slot_invalid", "存档槽位无效。")
	var primary_path := _slot_path(slot_id)
	var backup_path := primary_path + ".bak"
	var chosen_path := primary_path
	var read := _read_container(primary_path, false, true)
	if not bool(read.get("ok", false)):
		var backup := _read_container(backup_path, false, true)
		if _use_backup(read, backup):
			read = backup
			chosen_path = backup_path
	if not bool(read.get("ok", false)):
		return read
	if not _compatible(read.header):
		if _technology_industry_revision(read.header) != TECHNOLOGY_INDUSTRY_REVISION:
			return _error("technology_industry_revision_incompatible", LEGACY_INDUSTRY_REASON)
		return _error("save_incompatible", "存档由不兼容的生成器或版本创建，无法导出。")
	var file := FileAccess.open(chosen_path, FileAccess.READ)
	if file == null:
		return _error("save_open_failed", "无法读取存档文件。")
	var raw_bytes := file.get_buffer(file.get_length())
	file.close()
	if raw_bytes.is_empty():
		return _error("save_truncated", "存档文件为空。")
	return {
		"ok": true,
		"code": "ok",
		"message": "",
		"slot_id": slot_id,
		"bytes": raw_bytes,
		"header": read.header,
		"format_version": int(read.get("format_version", FORMAT_VERSION)),
		"suggested_filename": build_export_filename(slot_id, read.header),
	}


func validate_import_bytes(raw_bytes: PackedByteArray) -> Dictionary:
	if raw_bytes.is_empty():
		return _error("save_truncated", "导入的文件为空。")
	if raw_bytes.size() < 12:
		return _error("save_truncated", "导入的存档已截断。")
	if raw_bytes.size() > ContainerReader.MAX_TOTAL_BYTES:
		return _error("save_too_large", "导入的存档超过容量限制。")
	_ensure_directory()
	var probe_path := "%s/.import_probe_%d_%d.pksv.tmp" % [_save_dir, Time.get_ticks_usec(), randi()]
	var file := FileAccess.open(probe_path, FileAccess.WRITE)
	if file == null:
		return _error("save_open_failed", "无法创建临时校验文件。")
	file.store_buffer(raw_bytes)
	file.flush()
	file.close()
	var verified := _read_container(probe_path, false, true)
	var pkmi_bytes := PackedByteArray()
	if bool(verified.get("ok", false)):
		var pkmi_read := _read_section(probe_path, "pkmi", false)
		if bool(pkmi_read.get("ok", false)):
			pkmi_bytes = pkmi_read.get("bytes", PackedByteArray())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(probe_path))
	if not bool(verified.get("ok", false)):
		return verified
	if not _compatible(verified.header):
		if _technology_industry_revision(verified.header) != TECHNOLOGY_INDUSTRY_REVISION:
			return _error("technology_industry_revision_incompatible", LEGACY_INDUSTRY_REASON)
		return _error("save_incompatible", "导入的存档与当前游戏版本不兼容。")
	return {
		"ok": true,
		"code": "ok",
		"message": "",
		"header": verified.header,
		"format_version": int(verified.get("format_version", FORMAT_VERSION)),
		"pkmi_bytes": pkmi_bytes,
	}


func import_slot_bytes(slot_id: String, raw_bytes: PackedByteArray) -> Dictionary:
	if slot_id not in ["manual_1", "manual_2", "manual_3"]:
		return _error("slot_invalid", "只能导入到手动存档槽位。")
	if raw_bytes.is_empty():
		return _error("save_truncated", "导入的文件为空。")
	if raw_bytes.size() < 12:
		return _error("save_truncated", "导入的存档已截断。")
	if raw_bytes.size() > ContainerReader.MAX_TOTAL_BYTES:
		return _error("save_too_large", "导入的存档超过容量限制。")
	_ensure_directory()
	var path := _slot_path(slot_id, true)
	var temp_path := path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return _error("save_open_failed", "无法创建临时导入文件。")
	file.store_buffer(raw_bytes)
	file.flush()
	file.close()
	var verified := _read_container(temp_path, false, true)
	if not bool(verified.get("ok", false)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temp_path))
		return verified
	if not _compatible(verified.header):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temp_path))
		if _technology_industry_revision(verified.header) != TECHNOLOGY_INDUSTRY_REVISION:
			return _error("technology_industry_revision_incompatible", LEGACY_INDUSTRY_REASON)
		return _error("save_incompatible", "导入的存档与当前游戏版本不兼容。")
	var absolute := ProjectSettings.globalize_path(path)
	var absolute_temp := ProjectSettings.globalize_path(temp_path)
	var absolute_backup := ProjectSettings.globalize_path(path + ".bak")
	var had_primary := FileAccess.file_exists(path)
	if had_primary:
		if FileAccess.file_exists(path + ".bak"):
			DirAccess.remove_absolute(absolute_backup)
		var backup_error := DirAccess.rename_absolute(absolute, absolute_backup)
		if backup_error != OK:
			DirAccess.remove_absolute(absolute_temp)
			return _error("save_backup_failed", "无法备份原存档。")
	var replace_error := DirAccess.rename_absolute(absolute_temp, absolute)
	if replace_error != OK:
		if had_primary:
			DirAccess.rename_absolute(absolute_backup, absolute)
		return _error("save_replace_failed", "无法替换目标存档槽位。")
	return {
		"ok": true,
		"code": "ok",
		"message": "",
		"slot_id": slot_id,
		"path": path,
		"header": verified.header,
	}


static func _sanitize_filename_segment(raw: String, max_len: int) -> String:
	var out := ""
	for i in range(raw.length()):
		var ch := raw[i]
		var code := raw.unicode_at(i)
		if code < 32 or code == 127 or ch in "\\/:*?\"<>|":
			out += "_"
		elif ch == " " or ch == "\t":
			out += "_"
		else:
			out += ch
	out = out.strip_edges()
	while out.begins_with(".") or out.begins_with("_"):
		out = out.substr(1)
	while out.ends_with(".") or out.ends_with("_"):
		out = out.substr(0, out.length() - 1)
	if out.length() > max_len:
		out = out.substr(0, max_len)
	return out


static func compatibility_hash() -> String:
	# Provider manifests and native schema readers own PKCN/PKEC/PKCM/PKGP
	# compatibility; keep the container hash stable so legacy saves can migrate.
	var input := "project-keynes|generator-v1|datacore-schema|pkcn|pkec-v19"
	return _sha256(input.to_utf8_buffer())


func _read_container(path: String, read_sections: bool,
		validate_sections: bool = false) -> Dictionary:
	return ContainerReader.read_container(path, read_sections, validate_sections)


func _read_section(path: String, section_id: String,
		require_compatibility: bool = true) -> Dictionary:
	var result := ContainerReader.read_container(path, false, false, section_id)
	if bool(result.get("ok", false)) and require_compatibility and not _compatible(result.header):
		return _error("save_incompatible", "存档版本不兼容。")
	return result


func _compatible(header: Dictionary) -> bool:
	return int(header.get("format_version", -1)) == FORMAT_VERSION \
		and String(header.get("generator_hash", "")) == compatibility_hash() \
		and _technology_industry_revision(header) == TECHNOLOGY_INDUSTRY_REVISION


func _reason_for(read: Dictionary, header: Dictionary) -> String:
	if not bool(read.get("ok", false)):
		return String(read.get("message", "存档损坏。"))
	if _technology_industry_revision(header) != TECHNOLOGY_INDUSTRY_REVISION:
		return LEGACY_INDUSTRY_REASON
	return "" if _compatible(header) else "存档版本或生成器不兼容。"


func _technology_industry_revision(header: Dictionary) -> int:
	return int(header.get("technology_industry_revision",
		LEGACY_TECHNOLOGY_INDUSTRY_REVISION))


func _slot_path(slot_id: String, writing: bool = false) -> String:
	var path := "%s/%s.pksv" % [_save_dir, slot_id]
	if slot_id != "autosave":
		return path
	# 旧档与其备份原位保留。新版首次写入成功前，列表仍可说明旧档不兼容。
	var current := "%s/autosave.v%d.pksv" % [_save_dir, FORMAT_VERSION]
	if FileAccess.file_exists(current) or FileAccess.file_exists(current + ".bak"):
		return current
	if writing:
		var primary := _peek_format_version(path)
		var backup := _peek_format_version(path + ".bak")
		if primary > FORMAT_VERSION or backup > FORMAT_VERSION:
			return path
		if (primary >= 0 and primary < FORMAT_VERSION) or (backup >= 0 and backup < FORMAT_VERSION):
			return current
	return path


func _peek_format_version(path: String) -> int:
	if not FileAccess.file_exists(path):
		return -1
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 8:
		return -1
	if file.get_buffer(4).get_string_from_ascii() != MAGIC:
		return -1
	return file.get_32()


func _ensure_directory() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_save_dir))


static func _error(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message}


static func _sha256(bytes: PackedByteArray) -> String:
	return ContainerReader.sha256(bytes)
