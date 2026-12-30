extends RefCounted

const Repository = preload("res://scripts/game/save_repository.gd")
const ArchiveContract = preload("res://scripts/game/save_archive_contract.gd")
const NativeWorld = preload("res://scripts/data_core/native_world.gd")
const ModuleRegistry = preload("res://scripts/game/runtime_module_registry.gd")
const WorldStateModules = preload("res://scripts/game/world_state_modules.gd")

## Builds and registers the save section providers and their context.


static func _collect_sections(owner, saved_paused: bool, saved_speed: float,
		native_bundle: Dictionary, defer_provider_hashes: bool = false) -> Dictionary:
	return _collect_sections_impl(owner, saved_paused, saved_speed, native_bundle, defer_provider_hashes)


static func _game_flow() -> Node:
	var loop := Engine.get_main_loop()
	return loop.root.get_node_or_null("GameFlow") if loop is SceneTree else null


static func _ota_metadata() -> Dictionary:
	var loop := Engine.get_main_loop()
	var boot: Node = (loop as SceneTree).root.get_node_or_null("OtaBootstrap") if loop is SceneTree else null
	if boot == null:
		return {"native_version": "", "patch_version": "", "content_hash": ""}
	return {
		"native_version": String(boot.get("native_version")),
		"patch_version": String(boot.get("active_patch_version")),
		"content_hash": String(boot.get("active_content_hash")),
	}


static func capture_header(day: int, seed: int, reason: String, manifest: Array) -> Dictionary:
	var flow := _game_flow()
	var config: Dictionary = flow.session().get("new_game_config", {}) if flow != null else {}
	var base: Dictionary = config.get("base", {})
	var country: Dictionary = config.get("country", {})
	var ota := _ota_metadata()
	return {
		"difficulty": int(base.get("difficulty", WorldDifficulty.DEFAULT)),
		"market_scope": int(WorldDifficulty.preset(int(base.get("difficulty", WorldDifficulty.DEFAULT))).market_scope),
		"country_name": String(country.get("name", "未知国家")),
		"day": day,
		"seed": int(base.get("initial_seed", seed)),
		"width": int(base.get("map_width", 0)),
		"height": int(base.get("map_height", 0)),
		"saved_at": Time.get_datetime_string_from_system(true),
		"reason": reason,
		"technology_industry_revision": ArchiveContract.TECHNOLOGY_INDUSTRY_REVISION,
		"native_version": String(ota["native_version"]),
		"patch_version": String(ota["patch_version"]),
		"content_hash": String(ota["content_hash"]),
		"provider_manifest": manifest,
	}


static func decode_campaign(providers: Array, bytes_by_id: Dictionary, header: Dictionary) -> Dictionary:
	var decoded := {}
	for provider in providers:
		var unpacked: Dictionary = provider.decode_sections(bytes_by_id)
		if not bool(unpacked.get("ok", false)): return unpacked
		decoded.merge(unpacked.sections)
	if not ArchiveContract.world_rules_match(decoded.get("new_game_config"), header):
		return ArchiveContract.result(false, "world_rules_incompatible", "存档难度或市场规则不一致，无法载入。")
	if not ArchiveContract.council_matches(header.get("provider_manifest", []), decoded):
		return ArchiveContract.result(false, "council_archive_mismatch", "施政记录与存档版本、日期或已读进度不符。")
	return {"ok":true, "sections":decoded}


static func freeze_sections(sections: Dictionary) -> Dictionary:
	var frozen := {}
	for section_id in sections:
		var section = sections[section_id]
		frozen[section_id] = Repository.snapshot_bytes(section) if section is PackedByteArray else var_to_bytes(section)
	sections.clear()
	return frozen


static func _collect_sections_impl(owner, saved_paused: bool, saved_speed: float,
		native_bundle: Dictionary, defer_provider_hashes: bool = false) -> Dictionary:
	var generator: RefCounted = owner._runtime_host.generator()
	var context: Dictionary = owner._provider_context(owner._runtime_host, generator, saved_paused, saved_speed)
	context["native_runtime_bundle"] = native_bundle.get("bytes", PackedByteArray())
	context["native_country_pkcn"] = native_bundle.get("country_pkcn", PackedByteArray())
	context["native_economy_ecp2"] = native_bundle.get("economy_ecp2", PackedByteArray())
	context["native_pkmi"] = native_bundle.get("pkmi", PackedByteArray())
	context["native_pknr"] = native_bundle.get("pknr", PackedByteArray())
	var sections := {}
	var provider_manifest: Array = []
	var provider_hash_payloads: Array = []
	var profile_save := OS.get_environment("PK_SAVE_PROFILE") == "1"
	var verify_provider_hashes := OS.get_environment("PK_SAVE_PROVIDER_HASH_VERIFY") == "1"
	for provider in owner._providers:
		var profile_start := Time.get_ticks_usec() if profile_save else 0
		var available: Dictionary = provider.can_save(context)
		if not bool(available.get("ok", false)):
			return available
		var written: Dictionary = provider.write_sections(context)
		if not bool(written.get("ok", false)):
			return written
		var provider_sections: Dictionary = written.get("sections", {})
		for section_id in provider_sections:
			if sections.has(section_id):
				return ArchiveContract.result(false, "save_provider_duplicate_section",
					"多个 provider 写入了 section：%s" % section_id)
			sections[section_id] = provider_sections[section_id]
		context.current_provider_sections = provider_sections
		var profile_hash_start := Time.get_ticks_usec() if profile_save else 0
		var manifest: Dictionary = provider.manifest_entry(context, not defer_provider_hashes)
		if defer_provider_hashes:
			# 在安全边界冻结与原 state_hash 完全相同的 Variant 字节；
			# 后台只读私有字节，不能再访问 provider、Node 或活跃世界。
			var payload := Repository.freeze_hash_payload(provider_manifest.size(), provider_sections)
			if verify_provider_hashes:
				payload["expected_hash"] = provider.state_hash(context)
			provider_hash_payloads.append(payload)
		provider_manifest.append(manifest)
		if profile_save:
			print("[save-provider-cost] id=%s capture_ms=%.3f manifest_ms=%.3f" % [
				provider.provider_id(), float(profile_hash_start - profile_start) / 1000.0,
				float(Time.get_ticks_usec() - profile_hash_start) / 1000.0])
	provider_manifest.append({
		"provider_id": ArchiveContract.TECHNOLOGY_INDUSTRY_PROVIDER_ID,
		"schema_version": ArchiveContract.TECHNOLOGY_INDUSTRY_REVISION,
		"sections": PackedStringArray(),
		"content_hash": "",
	})
	for required in ArchiveContract.REQUIRED_SECTIONS:
		if not sections.has(required):
			return ArchiveContract.result(false, "save_provider_missing", "运行时缺少 provider：%s" % required)
	return {"ok": true, "code": "ok", "message": "", "sections": sections,
		"provider_manifest": provider_manifest, "provider_hash_payloads": provider_hash_payloads}



static func _economy_checkpoint_format(owner) -> Dictionary:
	if not owner._economy_format.is_empty():
		return owner._economy_format
	owner._economy_format = {"schema_version": 53, "abi_version": 2, "hash_version": 1}
	if ClassDB.class_exists("DCWorldExt"):
		var probe: DCWorldExt = NativeWorld.create()
		if probe != null:
			owner._economy_format = probe.get_economy_checkpoint_format()
	return owner._economy_format



static func _register_providers(owner) -> void:
	var registered: Dictionary = owner._install_provider_entries(WorldStateModules.builtins(
		int(owner._economy_checkpoint_format().schema_version), ArchiveContract.PKMI_SCHEMA))
	if not bool(registered.ok):
		owner._provider_registration_error = registered
		push_error(String(registered.message))



static func _install_provider_entries(owner, entries: Array) -> Dictionary:
	var resolved := ModuleRegistry.resolve(entries)
	if not bool(resolved.ok):
		return resolved
	owner._provider_entries = entries.duplicate()
	owner._providers = resolved.modules
	owner._provider_registration_error.clear()
	return {"ok": true, "code": "ok"}


## Register a new persistent module at composition time, before binding a game.
## The module supplies its own callbacks; the coordinator needs no new branch.
static func register_state_module(owner, provider, restore_after: PackedStringArray) -> Dictionary:
	if is_instance_valid(owner._runtime_host) or owner._busy or not owner._pending_load.is_empty():
		return ArchiveContract.result(false, "module_registration_session_active", "请在进入游戏前登记模块。")
	var candidate: Array = owner._provider_entries.duplicate()
	var entry := ModuleRegistry.state_entry(provider, restore_after)
	if entry.is_empty():
		return ArchiveContract.result(false, "module_descriptor_invalid", "模块缺少保存接口。")
	# Player presentation is installed after every business module, including
	# extensions unknown to the built-in composition.
	for index in candidate.size():
		if String(candidate[index].id) == "player_session":
			candidate[index] = candidate[index].duplicate(true)
			candidate[index].after.append(String(entry.id))
	candidate.append(entry)
	return owner._install_provider_entries(candidate)



static func _provider_context(owner, host: Node, generator: RefCounted,
		saved_paused: bool, saved_speed: float) -> Dictionary:
	return {
		"host": host,
		"generator": generator,
		"world": generator.get_data_core_world() if generator != null else null,
		"event_bus": generator.get_gameplay_event_bus() if generator != null else null,
		"saved_paused": saved_paused,
		"saved_speed": saved_speed,
		"clock": owner._world_clock,
		"session": _game_flow().session() if _game_flow() != null else {},
		"set_session": _game_flow().set_session if _game_flow() != null else Callable(),
		"player": owner._player_controller,
		"viewport": owner.get_viewport(),
		"clock_restored": Callable(owner, "_clock_restored"),
		"set_pending_view": Callable(owner, "_set_pending_view"),
	}
