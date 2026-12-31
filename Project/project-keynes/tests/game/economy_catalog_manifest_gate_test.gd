extends SceneTree

## Unit tests for the PKSV economy_catalog_hash manifest pre-flight gate.
## Covers both accepted inputs and every refused input class.

const ArchiveContract = preload("res://scripts/game/save_archive_contract.gd")
const ExecutionContract = preload("res://scripts/game/save_execution_contract.gd")


class FakeOwner:
	extends RefCounted
	var _runtime_host = null
	var _cached_economy_catalog_hash: int = 0

	func _contract_value(value) -> int:
		return ExecutionContract._contract_value(value)


var _failures := 0


func _expect(ok: bool, label: String) -> void:
	if ok:
		print("[PASS] %s" % label)
	else:
		_failures += 1
		printerr("[FAIL] %s" % label)


func _init() -> void:
	var owner := FakeOwner.new()
	var running_hash := 12345678901234567

	# 1. Matching hash passes for both ordinary and tutorial saves.
	var good_manifest := [{
		"provider_id": ArchiveContract.ECONOMY_CATALOG_PROVIDER_ID,
		"schema_version": 60,
		ArchiveContract.ECONOMY_CATALOG_HASH_KEY: str(running_hash),
	}]
	var v_match_ord: Dictionary = ExecutionContract._economy_catalog_verdict(owner, good_manifest, running_hash, false)
	_expect(bool(v_match_ord.get("ok", false)) and v_match_ord.get("detail") == "economy_catalog_matches",
		"matching hash accepted for ordinary save")
	var v_match_dawn: Dictionary = ExecutionContract._economy_catalog_verdict(owner, good_manifest, running_hash, true)
	_expect(bool(v_match_dawn.get("ok", false)) and v_match_dawn.get("detail") == "economy_catalog_matches",
		"matching hash accepted for dawn save")

	# 2. Mismatched hash MUST be refused for both ordinary and dawn saves.
	var bad_manifest := [{
		"provider_id": ArchiveContract.ECONOMY_CATALOG_PROVIDER_ID,
		"schema_version": 60,
		ArchiveContract.ECONOMY_CATALOG_HASH_KEY: "999999999999",
	}]
	var v_diff_ord: Dictionary = ExecutionContract._economy_catalog_verdict(owner, bad_manifest, running_hash, false)
	_expect(not bool(v_diff_ord.get("ok", true))
		and v_diff_ord.get("code") == ArchiveContract.ECONOMY_CATALOG_MANIFEST_CODE
		and v_diff_ord.get("detail") == "economy_catalog_differs",
		"mismatched hash refused for ordinary save")
	var v_diff_dawn: Dictionary = ExecutionContract._economy_catalog_verdict(owner, bad_manifest, running_hash, true)
	_expect(not bool(v_diff_dawn.get("ok", true))
		and v_diff_dawn.get("code") == ArchiveContract.ECONOMY_CATALOG_MANIFEST_CODE,
		"mismatched hash refused for dawn save")

	# 3. Unstamped archive (legacy pre-stamp) defers for ordinary saves, MUST be refused for dawn saves.
	var unstamped_manifest := [{
		"provider_id": ArchiveContract.ECONOMY_CATALOG_PROVIDER_ID,
		"schema_version": 60,
	}]
	var v_unstamped_ord: Dictionary = ExecutionContract._economy_catalog_verdict(owner, unstamped_manifest, running_hash, false)
	_expect(bool(v_unstamped_ord.get("ok", false)) and bool(v_unstamped_ord.get("deferred", false)),
		"unstamped legacy archive defers for ordinary save")
	var v_unstamped_dawn: Dictionary = ExecutionContract._economy_catalog_verdict(owner, unstamped_manifest, running_hash, true)
	_expect(not bool(v_unstamped_dawn.get("ok", true))
		and v_unstamped_dawn.get("detail") == "economy_catalog_unstated",
		"unstamped legacy archive refused for dawn save")

	# 4. Malformed / zero hash MUST be refused for dawn saves.
	var zero_manifest := [{
		"provider_id": ArchiveContract.ECONOMY_CATALOG_PROVIDER_ID,
		"schema_version": 60,
		ArchiveContract.ECONOMY_CATALOG_HASH_KEY: "not_a_number",
	}]
	var v_zero_dawn: Dictionary = ExecutionContract._economy_catalog_verdict(owner, zero_manifest, running_hash, true)
	_expect(not bool(v_zero_dawn.get("ok", true))
		and v_zero_dawn.get("detail") == "economy_catalog_unstated",
		"malformed hash refused for dawn save")

	# 5. Missing ecp2 provider MUST be refused when require_stamped=true.
	var v_missing_dawn: Dictionary = ExecutionContract._economy_catalog_verdict(owner, [], running_hash, true)
	_expect(not bool(v_missing_dawn.get("ok", true))
		and v_missing_dawn.get("detail") == "economy_catalog_no_provider",
		"missing ecp2 provider refused for dawn save")

	# 6. Prebaked economy hash helper refuses when disk load is disallowed or snapshots are missing.
	LoadingCatalogCache.invalidate()
	_expect(ExecutionContract._prebaked_economy_catalog_hash(owner, false) == 0,
		"prebaked helper returns 0 when cache is empty and disk load is disallowed")
	_expect(ExecutionContract._prebaked_economy_catalog_hash(owner, true, "res://data/nonexistent_catalog_dir/") == 0,
		"prebaked helper returns 0 for missing snapshot directory")
	var prebaked_hash := ExecutionContract._prebaked_economy_catalog_hash(owner, true)
	_expect(prebaked_hash > 0,
		"prebaked helper reads positive catalog_hash from valid loading_catalog_v1 snapshots")

	print("economy_catalog_manifest_gate_test: %d failures" % _failures)
	quit(0 if _failures == 0 else 1)
