extends SceneTree

## Unit tests for the PKSV economy_catalog_hash manifest pre-flight gate.
## Covers both accepted inputs and every refused input class.

const ArchiveContract = preload("res://scripts/game/save_archive_contract.gd")
const ExecutionContract = preload("res://scripts/game/save_execution_contract.gd")


class FakeOwner:
	extends RefCounted
	var _runtime_host = null
	var _cached_economy_catalog_hash: int = 0
	var _cached_easter_egg_economy_catalog_hash: int = 0

	func _contract_value(value) -> int:
		return ExecutionContract._contract_value(value)


class FakeFacade:
	extends RefCounted
	var _catalog: Dictionary = {}

	func _init(catalog: Dictionary) -> void:
		_catalog = catalog

	func is_configured() -> bool:
		return true

	func native_catalog() -> Dictionary:
		return _catalog


class FakeGenerator:
	extends RefCounted
	var _facade: FakeFacade

	func _init(facade: FakeFacade) -> void:
		_facade = facade

	func get_economy_facade() -> FakeFacade:
		return _facade


class FakeHost:
	extends RefCounted
	var _generator: FakeGenerator

	func _init(generator: FakeGenerator) -> void:
		_generator = generator

	func generator() -> FakeGenerator:
		return _generator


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

	# 7. Crowdfunding easter-egg variant hash is accepted on cold-start ordinary checks,
	#    refused when variant is disallowed, and bogus hashes remain refused.
	var cold_owner := FakeOwner.new()
	var base_hash := ExecutionContract._running_economy_catalog_hash(cold_owner)
	var egg_hash := ExecutionContract._running_easter_egg_economy_catalog_hash(cold_owner)
	_expect(base_hash > 0 and egg_hash > 0 and base_hash != egg_hash,
		"base and easter-egg economy catalog hashes are distinct positive values")
	var egg_manifest := [{
		"provider_id": ArchiveContract.ECONOMY_CATALOG_PROVIDER_ID,
		"schema_version": 60,
		ArchiveContract.ECONOMY_CATALOG_HASH_KEY: str(egg_hash),
	}]
	var v_egg_cold: Dictionary = ExecutionContract._economy_catalog_verdict(
		cold_owner, egg_manifest, base_hash, false, true)
	_expect(bool(v_egg_cold.get("ok", false))
		and v_egg_cold.get("detail") == "economy_catalog_matches_easter_egg",
		"cold-start ordinary check accepts easter-egg variant save")
	var v_egg_disallowed: Dictionary = ExecutionContract._economy_catalog_verdict(
		cold_owner, egg_manifest, base_hash, false, false)
	_expect(not bool(v_egg_disallowed.get("ok", true))
		and v_egg_disallowed.get("detail") == "economy_catalog_differs",
		"exact base check refuses easter-egg variant save when disallowed")
	var v_bad_with_variant: Dictionary = ExecutionContract._economy_catalog_verdict(
		cold_owner, bad_manifest, base_hash, false, true)
	_expect(not bool(v_bad_with_variant.get("ok", true))
		and v_bad_with_variant.get("detail") == "economy_catalog_differs",
		"bogus hash still refused even when easter-egg variant is allowed")

	# Only the exact pre-industrialization profile may cross each migration.
	var old_base := good_manifest.duplicate(true)
	old_base[0]["schema_version"] = 75
	old_base[0][ArchiveContract.ECONOMY_CATALOG_HASH_KEY] = "18202174357807097"
	var old_egg := old_base.duplicate(true)
	old_egg[0][ArchiveContract.ECONOMY_CATALOG_HASH_KEY] = "55408614375524039"
	_expect(ExecutionContract._economy_catalog_verdict(cold_owner, old_base, base_hash).ok,
		"ordinary industry save migrates to the current base catalog")
	_expect(ExecutionContract._economy_catalog_verdict(cold_owner, old_egg, base_hash, false, true).ok,
		"cold preflight allows the known crowdfunding migration")
	_expect(ExecutionContract._economy_catalog_verdict(cold_owner, old_egg, egg_hash).ok,
		"decoded crowdfunding configuration selects its own migration")
	_expect(not ExecutionContract._economy_catalog_verdict(cold_owner, old_egg, base_hash).ok
		and not ExecutionContract._economy_catalog_verdict(cold_owner, old_base, egg_hash).ok,
		"industry migration rejects crossed configurations")
	_expect(not ExecutionContract._economy_catalog_verdict(cold_owner, old_base, base_hash, true).ok,
		"tutorial still requires an exact catalog")
	old_base[0]["schema_version"] = 74
	_expect(not ExecutionContract._economy_catalog_verdict(cold_owner, old_base, base_hash).ok,
		"unknown industry schema is refused")

	# 8. An active easter-egg world must not poison _cached_economy_catalog_hash,
	#    so base saves remain loadable both in-game and after returning to main menu.
	var live_owner := FakeOwner.new()
	var egg_live_host := FakeHost.new(FakeGenerator.new(FakeFacade.new({
		"catalog_hash": egg_hash,
		"family_culture_group_ids": PackedStringArray(["han", "patron"]),
	})))
	live_owner._runtime_host = egg_live_host
	var resolved_base := ExecutionContract._running_economy_catalog_hash(live_owner)
	_expect(resolved_base == base_hash,
		"live easter-egg world does not poison base economy catalog hash")
	_expect(live_owner._cached_easter_egg_economy_catalog_hash == egg_hash,
		"live easter-egg world caches its hash in easter-egg slot")
	var base_manifest := [{
		"provider_id": ArchiveContract.ECONOMY_CATALOG_PROVIDER_ID,
		"schema_version": 60,
		ArchiveContract.ECONOMY_CATALOG_HASH_KEY: str(base_hash),
	}]
	var v_base_in_egg_game: Dictionary = ExecutionContract._economy_catalog_verdict(
		live_owner, base_manifest, resolved_base, false, true)
	_expect(bool(v_base_in_egg_game.get("ok", false)),
		"base save remains compatible while inside an easter-egg game")
	var v_egg_in_egg_game: Dictionary = ExecutionContract._economy_catalog_verdict(
		live_owner, egg_manifest, resolved_base, false, true)
	_expect(bool(v_egg_in_egg_game.get("ok", false)),
		"easter-egg save remains compatible while inside an easter-egg game")

	print("economy_catalog_manifest_gate_test: %d failures" % _failures)
	quit(0 if _failures == 0 else 1)
