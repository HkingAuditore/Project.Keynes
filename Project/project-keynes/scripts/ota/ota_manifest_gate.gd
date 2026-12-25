extends RefCounted

## Pure validation & decision gate for OTA updates.json manifests.
## Every refusal path is explicit so unit tests can assert rejected inputs.

const SUPPORTED_SCHEMA_VERSION := 1


static func is_valid_sha256_hex(value: String) -> bool:
	var s := value.strip_edges().to_lower()
	if s.length() != 64:
		return false
	for i in s.length():
		var c := s.unicode_at(i)
		var is_hex := (c >= 48 and c <= 57) or (c >= 97 and c <= 102)
		if not is_hex:
			return false
	return true


static func is_allowed_download_url(url: String, allow_loopback_http: bool = false) -> bool:
	var u := url.strip_edges()
	if u.begins_with("https://") and u.length() > 8:
		return true
	if allow_loopback_http and (u.begins_with("http://127.0.0.1") or u.begins_with("http://localhost")):
		return true
	return false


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
			or c == 45 or c == 46 or c == 95
		if not ok:
			return false
	return true


static func verify_manifest_signature(raw_bytes: PackedByteArray, sig_hex: String, pubkey_hex: String) -> bool:
	if raw_bytes.is_empty():
		return false
	var clean_sig := sig_hex.strip_edges()
	var clean_pub := pubkey_hex.strip_edges()
	if clean_sig.length() != 128 or clean_pub.length() != 64:
		return false
	if not ClassDB.class_exists("NativeOtaCrypto"):
		return false
	return bool(ClassDB.class_call_static("NativeOtaCrypto", "verify_ed25519_hex", raw_bytes, clean_sig, clean_pub))


static func evaluate_manifest(manifest: Dictionary, local_info: Dictionary, state: Dictionary,
		allow_loopback_http: bool = false) -> Dictionary:
	if manifest.is_empty():
		return _refuse("empty_manifest")
	if int(manifest.get("schemaVersion", 0)) != SUPPORTED_SCHEMA_VERSION:
		return _refuse("unsupported_schema_version")

	var local_ver := String(local_info.get("native_version", ""))
	var local_code := int(local_info.get("native_version_code", 0))
	var local_abi := String(local_info.get("native_abi_hash", ""))
	var platform_key := String(local_info.get("platform", ""))
	if local_ver.is_empty() or local_code <= 0 or platform_key.is_empty():
		return _refuse("invalid_local_info")

	var native_block = manifest.get("native", {})
	if native_block is Dictionary and not native_block.is_empty():
		var remote_code := int(native_block.get("versionCode", 0))
		var min_supported := int(native_block.get("minSupportedVersionCode", 0))
		if remote_code > local_code:
			var force_native := local_code < min_supported
			var platforms: Dictionary = native_block.get("platforms", {})
			var plat_info: Dictionary = platforms.get(platform_key, {})
			if force_native:
				return {
					"ok": true,
					"action": "native_update",
					"force": true,
					"reason": "native_below_min_supported",
					"native_version": String(native_block.get("version", "")),
					"native_version_code": remote_code,
					"release_notes": String(native_block.get("releaseNotes", "")),
					"platform_info": plat_info,
				}
			# Non-forced native update: still surface native update info, unless a
			# compatible patch exists for the current baseline below.
			var patch_decision := _evaluate_patch(manifest, local_ver, local_abi, platform_key, state, allow_loopback_http)
			if String(patch_decision.get("action", "none")) == "patch":
				patch_decision["native_update_available"] = true
				patch_decision["native_version"] = String(native_block.get("version", ""))
				patch_decision["native_platform_info"] = plat_info
				return patch_decision
			return {
				"ok": true,
				"action": "native_update",
				"force": false,
				"reason": "newer_native_available",
				"native_version": String(native_block.get("version", "")),
				"native_version_code": remote_code,
				"release_notes": String(native_block.get("releaseNotes", "")),
				"platform_info": plat_info,
			}

	return _evaluate_patch(manifest, local_ver, local_abi, platform_key, state, allow_loopback_http)


static func _evaluate_patch(manifest: Dictionary, local_ver: String, local_abi: String,
		platform_key: String, state: Dictionary, allow_loopback_http: bool) -> Dictionary:
	var patches = manifest.get("patches", {})
	if not (patches is Dictionary) or not patches.has(local_ver):
		return {"ok": true, "action": "none", "force": false, "reason": "no_patch_for_baseline"}

	var entry = patches.get(local_ver, {})
	if not (entry is Dictionary) or entry.is_empty():
		return _refuse("invalid_patch_entry")

	var patch_ver := String(entry.get("patchVersion", ""))
	var patch_code := int(entry.get("patchCode", 0))
	var required_abi := String(entry.get("requiredAbiHash", ""))
	if patch_ver.is_empty() or patch_code <= 0:
		return _refuse("invalid_patch_version")

	if required_abi.is_empty() or local_abi.is_empty() or required_abi != local_abi:
		return _refuse("abi_mismatch")

	var blacklisted: Array = state.get("blacklisted_patches", [])
	if patch_ver in blacklisted:
		return _refuse("patch_blacklisted")

	var active_patch: Dictionary = state.get("active_patch", {})
	var pending_patch: Dictionary = state.get("pending_patch", {})
	var current_code := maxi(int(active_patch.get("patch_code", 0)), int(pending_patch.get("patch_code", 0)))
	if patch_code <= current_code:
		return {"ok": true, "action": "none", "force": false, "reason": "already_up_to_date"}

	var artifacts = entry.get("artifacts", {})
	if not (artifacts is Dictionary) or not artifacts.has(platform_key):
		return _refuse("missing_platform_artifact")

	var artifact = artifacts.get(platform_key, {})
	if not (artifact is Dictionary):
		return _refuse("invalid_platform_artifact")

	var url := String(artifact.get("url", ""))
	var sha256 := String(artifact.get("sha256", "")).to_lower()
	var file_name := String(artifact.get("fileName", "patch-%s.pck" % patch_ver))
	if not is_allowed_download_url(url, allow_loopback_http):
		return _refuse("invalid_download_url")
	if not is_valid_sha256_hex(sha256):
		return _refuse("invalid_artifact_sha256")
	if not is_safe_patch_filename(file_name):
		return _refuse("unsafe_patch_filename")

	return {
		"ok": true,
		"action": "patch",
		"force": bool(entry.get("force", false)),
		"reason": "patch_available",
		"patch_version": patch_ver,
		"patch_code": patch_code,
		"required_abi_hash": required_abi,
		"content_hash": String(entry.get("contentHash", "")),
		"release_notes": String(entry.get("releaseNotes", "")),
		"url": url,
		"sha256": sha256,
		"size": int(artifact.get("size", 0)),
		"file_name": file_name,
	}


static func _refuse(reason: String) -> Dictionary:
	return {"ok": false, "action": "none", "force": false, "reason": reason}
