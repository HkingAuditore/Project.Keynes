extends Node

## Runtime OTA update coordinator mounted at `/root/OtaUpdater`.
## Responsibilities:
## 1. Runs a 30-second startup stability window and clears OtaBootstrap's crash counter.
## 2. Checks updates.json + updates.json.sig in the background (with Ed25519 verification).
## 3. Downloads verified patch .pck into user://ota/patches/, cleans old patches, and emits signals.

signal check_completed(decision: Dictionary)
signal patch_download_progress(received_bytes: int, total_bytes: int)
signal patch_ready(patch_info: Dictionary)
signal native_update_available(update_info: Dictionary)
signal update_failed(reason: String)

const ManifestGate := preload("res://scripts/ota/ota_manifest_gate.gd")
const OTA_PATCHES_DIR := "user://ota/patches"
const OTA_STAGING_DIR := "user://ota/staging"
const OTA_STATE_PATH := "user://ota/state.json"
const STABILITY_WINDOW_SEC := 30.0
const AUTO_CHECK_DELAY_SEC := 6.0

var _busy := false
var _last_decision: Dictionary = {}
var _active_http: HTTPRequest = null


func _ready() -> void:
	if OS.has_feature("web") or DisplayServer.get_name() == "headless":
		return
	if OS.get_environment("PK_DISABLE_OTA") == "1":
		return
	_start_stability_timer()
	_schedule_auto_check()


func _start_stability_timer() -> void:
	var bootstrap := get_node_or_null("/root/OtaBootstrap")
	if bootstrap == null or String(bootstrap.get("active_patch_version")).is_empty():
		return
	var timer := get_tree().create_timer(STABILITY_WINDOW_SEC)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(bootstrap) and bootstrap.has_method("mark_boot_verified"):
			bootstrap.call("mark_boot_verified")
	)


func _schedule_auto_check() -> void:
	var meta := _build_meta()
	if String(meta.get("update_base_url", "")).is_empty():
		return
	var timer := get_tree().create_timer(AUTO_CHECK_DELAY_SEC)
	timer.timeout.connect(func() -> void:
		if is_inside_tree():
			check_for_updates()
	)


func current_platform_key() -> String:
	if OS.has_feature("windows"):
		return "windows-x64"
	if OS.has_feature("macos"):
		return "macos-universal"
	if OS.has_feature("linux"):
		return "linux-x64"
	if OS.has_feature("android"):
		return "android-arm64"
	if OS.has_feature("ios"):
		return "ios"
	return "unknown"


func last_decision() -> Dictionary:
	return _last_decision.duplicate(true)


func check_for_updates() -> void:
	if _busy:
		return
	var meta := _build_meta()
	var base_url := String(meta.get("update_base_url", "")).strip_edges().trim_suffix("/")
	var pubkey_hex := String(meta.get("ed25519_public_key_hex", "")).strip_edges()
	var channel := String(meta.get("channel", "production")).strip_edges()
	if base_url.is_empty() or pubkey_hex.is_empty():
		return

	_busy = true
	var manifest_url := "%s/ota/%s/updates.json" % [base_url, channel]
	var sig_url := "%s/ota/%s/updates.json.sig" % [base_url, channel]
	var manifest_resp := await _http_get_bytes(manifest_url, 15.0)
	if not bool(manifest_resp.get("ok", false)):
		_fail("manifest_fetch_failed:%s" % String(manifest_resp.get("reason", "")))
		return

	var sig_resp := await _http_get_bytes(sig_url, 15.0)
	if not bool(sig_resp.get("ok", false)):
		_fail("signature_fetch_failed:%s" % String(sig_resp.get("reason", "")))
		return

	var raw_manifest: PackedByteArray = manifest_resp["body"]
	var sig_hex := (sig_resp["body"] as PackedByteArray).get_string_from_utf8().strip_edges()
	if not ManifestGate.verify_manifest_signature(raw_manifest, sig_hex, pubkey_hex):
		_fail("manifest_signature_invalid")
		return

	var parsed = JSON.parse_string(raw_manifest.get_string_from_utf8())
	if not (parsed is Dictionary):
		_fail("manifest_json_invalid")
		return

	var local_info := _local_info()
	var state := _read_state()
	var allow_loopback := OS.get_environment("PK_OTA_ALLOW_LOOPBACK") == "1"
	var decision := ManifestGate.evaluate_manifest(parsed, local_info, state, allow_loopback)
	_last_decision = decision
	check_completed.emit(decision)

	if not bool(decision.get("ok", false)):
		_fail("manifest_rejected:%s" % String(decision.get("reason", "")))
		return

	var action := String(decision.get("action", "none"))
	if action == "native_update":
		_busy = false
		native_update_available.emit(decision)
		return
	if action != "patch":
		_busy = false
		return

	await _download_and_stage_patch(decision)


func _download_and_stage_patch(decision: Dictionary) -> void:
	var url := String(decision.get("url", ""))
	var expected_sha := String(decision.get("sha256", "")).to_lower()
	var file_name := String(decision.get("file_name", ""))
	if not ManifestGate.is_safe_patch_filename(file_name):
		_fail("unsafe_patch_filename")
		return

	var staging_abs := ProjectSettings.globalize_path(OTA_STAGING_DIR)
	var patches_abs := ProjectSettings.globalize_path(OTA_PATCHES_DIR)
	DirAccess.make_dir_recursive_absolute(staging_abs)
	DirAccess.make_dir_recursive_absolute(patches_abs)

	var tmp_file := staging_abs.path_join(file_name + ".tmp")
	var dl := await _http_download_file(url, tmp_file, 120.0)
	if not bool(dl.get("ok", false)):
		DirAccess.remove_absolute(tmp_file)
		_fail("patch_download_failed:%s" % String(dl.get("reason", "")))
		return

	var actual_sha := _sha256_file(tmp_file)
	if actual_sha != expected_sha:
		DirAccess.remove_absolute(tmp_file)
		_fail("patch_sha256_mismatch")
		return

	var final_path := patches_abs.path_join(file_name)
	if FileAccess.file_exists(final_path):
		DirAccess.remove_absolute(final_path)
	var rename_err := DirAccess.rename_absolute(tmp_file, final_path)
	if rename_err != OK:
		DirAccess.remove_absolute(tmp_file)
		_fail("patch_install_rename_failed")
		return

	var state := _read_state()
	state["pending_patch"] = {
		"patch_version": String(decision.get("patch_version", "")),
		"patch_code": int(decision.get("patch_code", 0)),
		"file_name": file_name,
		"sha256": expected_sha,
		"required_abi_hash": String(decision.get("required_abi_hash", "")),
		"content_hash": String(decision.get("content_hash", "")),
	}
	state["boot_attempts"] = 0
	_write_state(state)
	_cleanup_old_patches(state)

	_busy = false
	patch_ready.emit(decision)


func _cleanup_old_patches(state: Dictionary) -> void:
	var keep := {}
	var active_name := String(state.get("active_patch", {}).get("file_name", ""))
	var pending_name := String(state.get("pending_patch", {}).get("file_name", ""))
	if not active_name.is_empty():
		keep[active_name] = true
	if not pending_name.is_empty():
		keep[pending_name] = true

	var patches_abs := ProjectSettings.globalize_path(OTA_PATCHES_DIR)
	var dir := DirAccess.open(patches_abs)
	if dir == null:
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.ends_with(".pck") and not keep.has(fname):
			DirAccess.remove_absolute(patches_abs.path_join(fname))
		fname = dir.get_next()
	dir.list_dir_end()


func _http_get_bytes(url: String, timeout_sec: float) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = timeout_sec
	add_child(http)
	_active_http = http
	var err := http.request(url)
	if err != OK:
		http.queue_free()
		_active_http = null
		return {"ok": false, "reason": "request_error_%d" % err}
	var res: Array = await http.request_completed
	http.queue_free()
	_active_http = null
	var result_code := int(res[0])
	var http_code := int(res[1])
	var body: PackedByteArray = res[3]
	if result_code != HTTPRequest.RESULT_SUCCESS or http_code < 200 or http_code >= 300:
		return {"ok": false, "reason": "http_%d_res_%d" % [http_code, result_code]}
	return {"ok": true, "body": body}


func _http_download_file(url: String, target_path: String, timeout_sec: float) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = timeout_sec
	http.download_file = target_path
	add_child(http)
	_active_http = http
	var err := http.request(url)
	if err != OK:
		http.queue_free()
		_active_http = null
		return {"ok": false, "reason": "request_error_%d" % err}
	var res: Array = await http.request_completed
	patch_download_progress.emit(http.get_downloaded_bytes(), http.get_body_size())
	http.queue_free()
	_active_http = null
	var result_code := int(res[0])
	var http_code := int(res[1])
	if result_code != HTTPRequest.RESULT_SUCCESS or http_code < 200 or http_code >= 300:
		return {"ok": false, "reason": "http_%d_res_%d" % [http_code, result_code]}
	return {"ok": true}


func _fail(reason: String) -> void:
	_busy = false
	push_warning("[ota-updater] %s" % reason)
	update_failed.emit(reason)


func _build_meta() -> Dictionary:
	var bootstrap := get_node_or_null("/root/OtaBootstrap")
	if bootstrap != null:
		var meta = bootstrap.get("build_meta")
		if meta is Dictionary:
			return meta
	return {}


func _local_info() -> Dictionary:
	var bootstrap := get_node_or_null("/root/OtaBootstrap")
	return {
		"native_version": String(bootstrap.get("native_version")) if bootstrap != null else "",
		"native_version_code": int(bootstrap.get("native_version_code")) if bootstrap != null else 0,
		"native_abi_hash": String(bootstrap.get("native_abi_hash")) if bootstrap != null else "",
		"platform": current_platform_key(),
	}


func _read_state() -> Dictionary:
	if not FileAccess.file_exists(OTA_STATE_PATH):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(OTA_STATE_PATH))
	return parsed if parsed is Dictionary else {}


func _write_state(state: Dictionary) -> void:
	var abs_path := ProjectSettings.globalize_path(OTA_STATE_PATH)
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var tmp := abs_path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(state, "  "))
	f.flush()
	f.close()
	if DirAccess.rename_absolute(tmp, abs_path) != OK and FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)
		DirAccess.rename_absolute(tmp, abs_path)


static func is_allowed_store_url(url: String) -> bool:
	var u := url.strip_edges()
	return u.begins_with("itms-apps://") \
		or u.begins_with("https://apps.apple.com/") \
		or u.begins_with("https://testflight.apple.com/") \
		or u.begins_with("https://play.google.com/")


func trigger_native_update(update_info: Dictionary) -> Dictionary:
	var plat_info: Dictionary = update_info.get("platform_info", {})
	if OS.has_feature("ios"):
		var store_url := String(plat_info.get("testflightUrl", ""))
		if store_url.is_empty():
			store_url = String(plat_info.get("storeUrl", ""))
		if not is_allowed_store_url(store_url):
			return {"ok": false, "reason": "invalid_ios_store_url"}
		OS.shell_open(store_url)
		return {"ok": true, "mode": "ios_store"}

	if OS.has_feature("android"):
		var apk_url := String(plat_info.get("apkUrl", ""))
		var apk_sha := String(plat_info.get("apkSha256", "")).to_lower()
		var allow_loopback := OS.get_environment("PK_OTA_ALLOW_LOOPBACK") == "1"
		if not ManifestGate.is_allowed_download_url(apk_url, allow_loopback):
			return {"ok": false, "reason": "invalid_apk_url"}
		if not ManifestGate.is_valid_sha256_hex(apk_sha):
			return {"ok": false, "reason": "invalid_apk_sha256"}
		_download_and_install_android_apk.call_deferred(apk_url, apk_sha)
		return {"ok": true, "mode": "android_in_app"}

	return {"ok": false, "reason": "unsupported_platform_for_in_app_native"}


func _download_and_install_android_apk(apk_url: String, expected_sha: String) -> void:
	if _busy:
		return
	_busy = true
	var apk_dir := ProjectSettings.globalize_path("user://ota_apk")
	DirAccess.make_dir_recursive_absolute(apk_dir)
	var tmp_apk := apk_dir.path_join("update.apk.tmp")
	var final_apk := apk_dir.path_join("update.apk")

	var dl := await _http_download_file(apk_url, tmp_apk, 300.0)
	if not bool(dl.get("ok", false)):
		DirAccess.remove_absolute(tmp_apk)
		_fail("apk_download_failed:%s" % String(dl.get("reason", "")))
		return

	if _sha256_file(tmp_apk) != expected_sha:
		DirAccess.remove_absolute(tmp_apk)
		_fail("apk_sha256_mismatch")
		return

	if FileAccess.file_exists(final_apk):
		DirAccess.remove_absolute(final_apk)
	if DirAccess.rename_absolute(tmp_apk, final_apk) != OK:
		DirAccess.remove_absolute(tmp_apk)
		_fail("apk_rename_failed")
		return

	_busy = false
	if Engine.has_singleton("PkAndroidUpdater"):
		var plugin := Engine.get_singleton("PkAndroidUpdater")
		if not bool(plugin.call("canRequestPackageInstalls")):
			plugin.call("openInstallPermissionSettings")
			return
		plugin.call("installApk", final_apk)
	else:
		OS.shell_open(apk_url)


static func _sha256_file(abs_path: String) -> String:
	var ctx := HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		return ""
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return ""
	while not f.eof_reached():
		var chunk := f.get_buffer(65536)
		if chunk.size() > 0:
			ctx.update(chunk)
	f.close()
	return ctx.finish().hex_encode().to_lower()
