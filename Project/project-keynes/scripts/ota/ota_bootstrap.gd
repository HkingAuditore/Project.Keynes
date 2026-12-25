extends Node

## Minimal, zero-business-dependency autoload that mounts a verified local OTA
## patch `.pck` BEFORE any gameplay/UI scripts or core services are loaded.
##
## IMPORTANT: Do NOT `preload()` any game script in this file, otherwise that
## script is compiled from the base pack before `load_resource_pack()` runs.

signal services_ready

const BUILD_META_PATH := "res://data/ota_build_meta.json"
const NATIVE_MANIFEST_PATH := "res://data/native_binding_manifest.json"
const OTA_ROOT_DIR := "user://ota"
const OTA_PATCHES_DIR := "user://ota/patches"
const OTA_STATE_PATH := "user://ota/state.json"
const MAX_BOOT_ATTEMPTS := 2

const CORE_SERVICES: Array = [
	{"name": "GameSettings", "path": "res://scripts/game/game_settings_service.gd"},
	{"name": "GameAudio", "path": "res://scripts/audio/game_audio_service.gd"},
	{"name": "GameSave", "path": "res://scripts/game/game_save_coordinator.gd"},
	{"name": "GameFlow", "path": "res://scripts/game/game_flow_service.gd"},
	{"name": "OtaUpdater", "path": "res://scripts/ota/ota_updater.gd"},
]

var build_meta: Dictionary = {}
var native_version: String = "0.1.0-dev"
var native_version_code: int = 1
var native_abi_hash: String = ""
var active_patch_version: String = ""
var active_patch_file: String = ""
var active_content_hash: String = ""
var rolled_back_patch: String = ""
var boot_status: String = "base"
var services_mounted: bool = false


func _enter_tree() -> void:
	_load_build_meta()
	if not OS.has_feature("web") and OS.get_environment("PK_DISABLE_OTA_BOOT") != "1":
		_try_mount_local_patch()
	call_deferred("_mount_core_services")


func _load_build_meta() -> void:
	build_meta = _read_json_file(BUILD_META_PATH)
	native_version = String(build_meta.get("native_version", "0.1.0-dev"))
	native_version_code = int(build_meta.get("native_version_code", 1))
	native_abi_hash = String(build_meta.get("native_abi_hash", ""))
	if native_abi_hash.is_empty():
		native_abi_hash = _sha256_file(NATIVE_MANIFEST_PATH)


func _try_mount_local_patch() -> void:
	var state := _read_json_file(OTA_STATE_PATH)
	if state.is_empty():
		return

	var candidate: Dictionary = state.get("pending_patch", {})
	var is_pending := not candidate.is_empty()
	if not is_pending:
		candidate = state.get("active_patch", {})
	if candidate.is_empty():
		return

	var patch_ver := String(candidate.get("patch_version", ""))
	var file_name := String(candidate.get("file_name", ""))
	var expected_sha := String(candidate.get("sha256", "")).to_lower()
	var required_abi := String(candidate.get("required_abi_hash", ""))

	var blacklisted: Array = state.get("blacklisted_patches", [])
	if patch_ver.is_empty() or patch_ver in blacklisted:
		boot_status = "skipped_blacklisted"
		return

	if not is_safe_patch_filename(file_name):
		boot_status = "rejected_unsafe_filename"
		push_warning("[ota-boot] rejected unsafe patch filename: %s" % file_name)
		return

	if not required_abi.is_empty() and not native_abi_hash.is_empty() and required_abi != native_abi_hash:
		boot_status = "rejected_abi_mismatch"
		push_warning("[ota-boot] ABI mismatch: patch=%s local=%s" % [required_abi, native_abi_hash])
		return

	var attempts := int(state.get("boot_attempts", 0))
	if attempts >= MAX_BOOT_ATTEMPTS:
		rolled_back_patch = patch_ver
		boot_status = "rolled_back"
		push_warning("[ota-boot] patch %s exceeded %d boot attempts; rolling back to base." % [patch_ver, MAX_BOOT_ATTEMPTS])
		if not (patch_ver in blacklisted):
			blacklisted.append(patch_ver)
		state["blacklisted_patches"] = blacklisted
		state["pending_patch"] = {}
		state["active_patch"] = {}
		state["boot_attempts"] = 0
		_write_json_file(OTA_STATE_PATH, state)
		return

	var patch_path := OTA_PATCHES_DIR.path_join(file_name)
	if not FileAccess.file_exists(patch_path):
		boot_status = "missing_patch_file"
		return

	if not expected_sha.is_empty():
		var actual_sha := _sha256_file(patch_path)
		if actual_sha != expected_sha:
			boot_status = "rejected_sha256_mismatch"
			push_warning("[ota-boot] SHA-256 mismatch for %s" % patch_path)
			return

	# Persist incremented attempt counter BEFORE mounting so a hard crash is caught on next launch.
	state["boot_attempts"] = attempts + 1
	if is_pending:
		state["active_patch"] = candidate
		state["pending_patch"] = {}
	_write_json_file(OTA_STATE_PATH, state)

	var mounted := ProjectSettings.load_resource_pack(patch_path, true)
	if not mounted:
		boot_status = "mount_failed"
		push_warning("[ota-boot] load_resource_pack failed: %s" % patch_path)
		return

	active_patch_version = patch_ver
	active_patch_file = file_name
	active_content_hash = String(candidate.get("content_hash", ""))
	boot_status = "patch_mounted"
	print("[ota-boot] mounted patch=%s file=%s" % [active_patch_version, active_patch_file])


func _mount_core_services() -> void:
	var root := get_tree().root
	for entry in CORE_SERVICES:
		var node_name := String(entry["name"])
		if root.has_node(node_name):
			continue
		var script_path := String(entry["path"])
		var res = ResourceLoader.load(script_path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if res == null:
			push_error("[ota-boot] failed to load core service script: %s" % script_path)
			continue
		var instance: Node = res.new()
		instance.name = node_name
		root.add_child(instance)
	services_mounted = true
	services_ready.emit()


func mark_boot_verified() -> void:
	var state := _read_json_file(OTA_STATE_PATH)
	if state.is_empty():
		return
	if int(state.get("boot_attempts", 0)) != 0:
		state["boot_attempts"] = 0
		state["verified_patch_version"] = active_patch_version
		_write_json_file(OTA_STATE_PATH, state)


func trigger_rollback(reason: String) -> void:
	if active_patch_version.is_empty():
		return
	var state := _read_json_file(OTA_STATE_PATH)
	var blacklisted: Array = state.get("blacklisted_patches", [])
	if not (active_patch_version in blacklisted):
		blacklisted.append(active_patch_version)
	state["blacklisted_patches"] = blacklisted
	state["pending_patch"] = {}
	state["active_patch"] = {}
	state["boot_attempts"] = 0
	state["last_rollback_reason"] = reason
	_write_json_file(OTA_STATE_PATH, state)
	rolled_back_patch = active_patch_version
	boot_status = "rolled_back"
	push_warning("[ota-boot] triggered rollback for patch=%s reason=%s" % [active_patch_version, reason])


static func is_safe_patch_filename(file_name: String) -> bool:
	if file_name.is_empty() or file_name.length() > 128:
		return false
	if not file_name.ends_with(".pck"):
		return false
	if file_name.contains("/") or file_name.contains("\\") or file_name.contains(".."):
		return false
	if file_name.contains(":") or file_name.begins_with("."):
		return false
	for i in file_name.length():
		var c := file_name.unicode_at(i)
		var ok := (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) \
			or c == 45 or c == 46 or c == 95 # - . _
		if not ok:
			return false
	return true


static func _sha256_file(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var ctx := HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	while not file.eof_reached():
		var chunk := file.get_buffer(65536)
		if chunk.size() > 0:
			ctx.update(chunk)
	file.close()
	return ctx.finish().hex_encode().to_lower()


static func _read_json_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text.strip_edges().is_empty():
		return {}
	var parsed = JSON.parse_string(text)
	return parsed if parsed is Dictionary else {}


static func _write_json_file(path: String, data: Dictionary) -> bool:
	var abs_path := ProjectSettings.globalize_path(path)
	var dir_path := abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir_path):
		DirAccess.make_dir_recursive_absolute(dir_path)
	var tmp_path := abs_path + ".tmp"
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(data, "  "))
	file.flush()
	file.close()
	var err := DirAccess.rename_absolute(tmp_path, abs_path)
	if err != OK and FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)
		err = DirAccess.rename_absolute(tmp_path, abs_path)
	return err == OK
