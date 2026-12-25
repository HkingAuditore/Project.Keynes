extends SceneTree

## Headless verification for Phase 1 OTA bootstrap, Ed25519 native verification,
## and OtaManifestGate refusal cases.

const ManifestGate := preload("res://scripts/ota/ota_manifest_gate.gd")

var _failures := 0
var _checks := 0


func _init() -> void:
	call_deferred("_run")


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("[FAIL] %s" % label)
	else:
		print("[PASS] %s" % label)


func _base_local() -> Dictionary:
	return {
		"native_version": "0.5.0",
		"native_version_code": 500,
		"native_abi_hash": "a".repeat(64),
		"platform": "windows-x64",
	}


func _valid_manifest() -> Dictionary:
	return {
		"schemaVersion": 1,
		"channel": "production",
		"native": {
			"version": "0.5.0",
			"versionCode": 500,
			"minSupportedVersionCode": 400,
			"platforms": {},
		},
		"patches": {
			"0.5.0": {
				"patchVersion": "0.5.1",
				"patchCode": 1,
				"requiredAbiHash": "a".repeat(64),
				"force": false,
				"contentHash": "b".repeat(64),
				"artifacts": {
					"windows-x64": {
						"url": "https://cdn.example.com/ota/patches/0.5.0/windows-x64/patch-0.5.1.pck",
						"sha256": "c".repeat(64),
						"size": 1024,
						"fileName": "patch-0.5.1.pck",
					}
				},
			}
		},
	}


func _run() -> void:
	# 1. Verify OtaBootstrap dynamically mounted all core services
	while not root.has_node("OtaUpdater"):
		await root.child_entered_tree
	for svc_name in ["OtaBootstrap", "GameSettings", "GameAudio", "GameSave", "GameFlow", "OtaUpdater"]:
		_expect("core service mounted: %s" % svc_name, root.has_node(svc_name))

	# 2. Verify NativeOtaCrypto RFC 8032 Ed25519 accept + refuse
	_expect("NativeOtaCrypto class registered", ClassDB.class_exists("NativeOtaCrypto"))
	if ClassDB.class_exists("NativeOtaCrypto"):
		var pk_hex := "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c"
		var sig_hex := "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00"
		var msg := PackedByteArray([0x72])
		_expect("Ed25519 accepts RFC 8032 vector",
			ManifestGate.verify_manifest_signature(msg, sig_hex, pk_hex))
		var bad_msg := PackedByteArray([0x73])
		_expect("Ed25519 refuses tampered message",
			not ManifestGate.verify_manifest_signature(bad_msg, sig_hex, pk_hex))
		_expect("Ed25519 refuses empty pubkey",
			not ManifestGate.verify_manifest_signature(msg, sig_hex, ""))
		_expect("Ed25519 refuses truncated signature",
			not ManifestGate.verify_manifest_signature(msg, sig_hex.substr(0, 64), pk_hex))

	# 3. Valid patch decision
	var ok_res := ManifestGate.evaluate_manifest(_valid_manifest(), _base_local(), {})
	_expect("valid manifest selects patch",
		bool(ok_res.get("ok", false)) and String(ok_res.get("action", "")) == "patch")

	# 4. Refusal cases
	var bad_schema := _valid_manifest()
	bad_schema["schemaVersion"] = 99
	_expect("refuses unsupported schemaVersion",
		not bool(ManifestGate.evaluate_manifest(bad_schema, _base_local(), {}).get("ok", false)))

	var bad_abi := _valid_manifest()
	bad_abi["patches"]["0.5.0"]["requiredAbiHash"] = "f".repeat(64)
	var abi_res := ManifestGate.evaluate_manifest(bad_abi, _base_local(), {})
	_expect("refuses ABI mismatch",
		not bool(abi_res.get("ok", false)) and String(abi_res.get("reason", "")) == "abi_mismatch")

	var bl_res := ManifestGate.evaluate_manifest(_valid_manifest(), _base_local(), {
		"blacklisted_patches": ["0.5.1"]
	})
	_expect("refuses blacklisted patch",
		not bool(bl_res.get("ok", false)) and String(bl_res.get("reason", "")) == "patch_blacklisted")

	var bad_url := _valid_manifest()
	bad_url["patches"]["0.5.0"]["artifacts"]["windows-x64"]["url"] = "http://evil.example.com/patch.pck"
	_expect("refuses non-HTTPS URL",
		not bool(ManifestGate.evaluate_manifest(bad_url, _base_local(), {}).get("ok", false)))

	var bad_sha := _valid_manifest()
	bad_sha["patches"]["0.5.0"]["artifacts"]["windows-x64"]["sha256"] = "not-a-sha256"
	_expect("refuses malformed SHA-256",
		not bool(ManifestGate.evaluate_manifest(bad_sha, _base_local(), {}).get("ok", false)))

	var bad_fname := _valid_manifest()
	bad_fname["patches"]["0.5.0"]["artifacts"]["windows-x64"]["fileName"] = "../escape.pck"
	_expect("refuses path traversal filename",
		not bool(ManifestGate.evaluate_manifest(bad_fname, _base_local(), {}).get("ok", false)))

	# 5. Forced native update when local versionCode < minSupportedVersionCode
	var force_native := _valid_manifest()
	force_native["native"]["versionCode"] = 600
	force_native["native"]["minSupportedVersionCode"] = 550
	var fn_res := ManifestGate.evaluate_manifest(force_native, _base_local(), {})
	_expect("forces native update when below minSupportedVersionCode",
		bool(fn_res.get("ok", false)) and String(fn_res.get("action", "")) == "native_update" and bool(fn_res.get("force", false)))

	# 6. Phase 3: Store URL allowlist refusal + save/diagnostics OTA metadata
	var updater_script := load("res://scripts/ota/ota_updater.gd")
	_expect("store URL accepts TestFlight",
		bool(updater_script.call("is_allowed_store_url", "https://testflight.apple.com/join/abc")))
	_expect("store URL refuses arbitrary http",
		not bool(updater_script.call("is_allowed_store_url", "http://evil.example.com/app")))
	_expect("store URL refuses javascript scheme",
		not bool(updater_script.call("is_allowed_store_url", "javascript:alert(1)")))

	var save_sections := load("res://scripts/game/save_state_sections.gd")
	var hdr: Dictionary = save_sections.call("capture_header", 1, 42, "test", [])
	_expect("save header includes native_version", hdr.has("native_version"))
	_expect("save header includes patch_version", hdr.has("patch_version"))
	_expect("save header includes content_hash", hdr.has("content_hash"))

	var diag := SessionDiagnostics.current_session()
	_expect("session diagnostics includes ota block", diag.has("ota") and (diag["ota"] is Dictionary))

	print("ota_gate_and_rollback_test: %d/%d checks passed" % [_checks - _failures, _checks])
	quit(0 if _failures == 0 else 1)
