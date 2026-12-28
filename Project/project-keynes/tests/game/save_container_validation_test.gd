extends SceneTree

const Reader = preload("res://scripts/game/save_container_reader.gd")
const Repository = preload("res://scripts/game/save_repository.gd")
const TEST_DIR := "user://test_save_container_validation"
var checks := 0
var failures := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	const Contract = preload("res://scripts/game/save_archive_contract.gd")
	for level in range(WorldDifficulty.COUNT):
		var config := {"base": {"difficulty": level}}
		var scope := int(WorldDifficulty.preset(level).market_scope)
		_expect("matching rules", Contract.world_rules_match(config, {"difficulty": level, "market_scope": scope}))
		_expect("reject mixed market", not Contract.world_rules_match(config, {"difficulty": level, "market_scope": 1 - scope}))
		_expect("reject different difficulty", not Contract.world_rules_match(config, {"difficulty": (level + 1) % 4, "market_scope": scope}))
	_expect("reject missing rules", not Contract.world_rules_match({}, {}))
	_expect("reject unknown difficulty", not Contract.world_rules_match({"base": {"difficulty": 4}}, {"difficulty": 4, "market_scope": 0}))
	_cleanup()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))
	var bytes := PackedByteArray([1, 2, 3])
	var compressed := bytes.compress(FileAccess.COMPRESSION_ZSTD)
	var header := {"magic": "PKSV", "format_version": Reader.FORMAT_VERSION, "sections": [{
		"id": "preview", "offset": 0, "length": compressed.size(),
		"uncompressed_length": bytes.size(), "sha256": Reader.sha256(bytes)}]}
	_write(header, compressed)
	_expect("valid file can load", bool(Reader.read_container(_path(), true).ok))
	for invalid in [{"difficulty": {}}, {"difficulty": null, "market_scope": 0},
			{"difficulty": -1, "market_scope": 0}, {"difficulty": 4, "market_scope": 0},
			{"difficulty": 1.5, "market_scope": 0}, {"difficulty": 1, "market_scope": 0},
			{"difficulty": 2, "market_scope": 0}, {"difficulty": 3, "market_scope": 0}, {"market_scope": 1},
			{"difficulty": 3, "market_scope": "1"}, {"difficulty": 1, "market_scope": false}]:
		var mixed := header.duplicate(true)
		mixed.merge(invalid, true)
		_reject("invalid world rule header %s" % invalid, mixed, compressed)
	for level in range(WorldDifficulty.COUNT):
		var valid := header.duplicate(true)
		valid.merge({"difficulty": level, "market_scope": WorldDifficulty.preset(level).market_scope})
		_write(valid, compressed)
		_expect("valid JSON rules load for difficulty %d" % level, Reader.read_container(_path(), true).ok)
	var bad := header.duplicate(true)
	bad.sections[0].uncompressed_length = Reader.MAX_SECTION_BYTES + 1
	_reject("oversized decompression", bad, compressed)
	bad = header.duplicate(true)
	bad.sections[0].length = 9223372036854775807
	_reject("overflowing encoded length", bad, compressed)
	for value in [-1, 0.5, "0", null, true, {}, []]:
		bad = header.duplicate(true)
		bad.sections[0].offset = value
		_reject("invalid offset type/value", bad, compressed)
	bad = header.duplicate(true)
	bad.sections.append(bad.sections[0].duplicate(true))
	_reject("duplicate section identity", bad, compressed)
	bad.sections[1].id = "second"
	_reject("overlapping payload ranges", bad, compressed)
	bad = header.duplicate(true)
	bad.sections[0].length = compressed.size() + 1
	_reject("truncated payload", bad, compressed)
	bad = header.duplicate(true)
	bad.sections[0].sha256 = "q".repeat(64)
	_reject("invalid digest", bad, compressed)
	bad = header.duplicate(true)
	bad.sections = [null]
	_reject("non-object table entry", bad, compressed)
	bad = header.duplicate(true)
	bad.sections = {}
	_reject("non-array table", bad, compressed)
	bad = header.duplicate(true)
	bad.country_name = {}
	_reject("malformed display metadata", bad, compressed)
	bad = header.duplicate(true)
	bad.provider_manifest = [{"provider_id": "pkcn", "schema_version": [], "sections": []}]
	_reject("malformed provider metadata", bad, compressed)
	bad = header.duplicate(true)
	bad.sections[0].uncompressed_length = 0
	_reject("empty decoded section with encoded payload", bad, compressed)
	bad = header.duplicate(true)
	bad.sections.clear()
	for i in range(3):
		var entry: Dictionary = header.sections[0].duplicate(true)
		entry.id = "part_%d" % i
		entry.offset = i
		entry.length = 1
		entry.uncompressed_length = Reader.MAX_SECTION_BYTES
		bad.sections.append(entry)
	_reject("excessive combined decoded size", bad, compressed)
	var file := FileAccess.open(_path(), FileAccess.WRITE)
	file.store_buffer("PKSV".to_ascii_buffer())
	file.store_32(Reader.FORMAT_VERSION)
	file.store_32(Reader.MAX_HEADER_BYTES + 1)
	file.close()
	_expect("oversized header rejected before allocation", Reader.read_container(_path()).get("code") == "save_header_invalid")
	_test_legacy_autosave()
	_benchmark_listing()
	_cleanup()
	print("save container validation: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)

func _reject(label: String, header: Dictionary, payload: PackedByteArray) -> void:
	_write(header, payload)
	_expect(label + " (metadata)", not bool(Reader.read_container(_path()).ok))
	_expect(label + " (full load)", not bool(Reader.read_container(_path(), true).ok))
	_expect(label + " (preview)", not bool(Reader.read_container(_path(), false, false, "preview").ok))

func _test_legacy_autosave() -> void:
	var repository = Repository.new(TEST_DIR)
	for suffix in ["", ".bak"]:
		var path := TEST_DIR.path_join("autosave.pksv" + suffix)
		var old := FileAccess.open(path, FileAccess.WRITE)
		old.store_buffer("PKSV".to_ascii_buffer())
		old.store_32(Reader.FORMAT_VERSION - 1)
		old.store_32(2)
		old.store_buffer("{}".to_ascii_buffer())
		old.close()
		var original := FileAccess.get_file_as_bytes(path)
		var listing: Array = repository.list_slots().filter(func(row): return row.slot_id == "autosave")
		_expect("legacy slot is visibly incompatible", listing.size() == 1 and listing[0].incompatible
			and not listing[0].loadable and Reader.LEGACY_FORMAT_REASON in listing[0].reason
			and listing[0].format_version == Reader.FORMAT_VERSION - 1)
		_expect("legacy container refused before payload decoding",
			Reader.read_container(path, true).code == "save_format_version_incompatible"
			and repository.load_slot("autosave").code == "save_format_version_incompatible"
			and repository.load_preview("autosave").code == "save_format_version_incompatible")
		var invalid := repository.write_slot("autosave", {"day": -1}, {"payload": PackedByteArray([1])})
		_expect("invalid replacement leaves the old slot visible", invalid.code == "save_header_invalid"
			and repository.load_slot("autosave").code == "save_format_version_incompatible")
		var saved := repository.write_slot("autosave", {"day": 22}, {"preview": PackedByteArray([1])})
		_expect("legacy autosave and backup are protected", saved.ok
			and FileAccess.get_file_as_bytes(path) == original)
		var reopened := Repository.new(TEST_DIR)
		_expect("new autosave is visible on restart", reopened.load_slot("autosave").ok
			and reopened.load_preview("autosave").ok and reopened.list_slots(true).back().day == 22)
		_reset_test_directory()

	var primary := TEST_DIR.path_join("autosave.pksv")
	for suffix in ["", ".bak"]:
		var file := FileAccess.open(primary + suffix, FileAccess.WRITE)
		file.store_buffer("PKSV".to_ascii_buffer())
		file.store_32(Reader.FORMAT_VERSION - 1)
		file.store_32(0)
		file.close()
	var legacy := FileAccess.get_file_as_bytes(primary)
	var first := repository.write_slot("autosave", {"day": 22}, {"payload": PackedByteArray([1])})
	var second := repository.write_slot("autosave", {"day": 23}, {"payload": PackedByteArray([2])})
	_expect("both legacy files survive current backup rotation", first.ok and second.ok
		and FileAccess.get_file_as_bytes(primary) == legacy
		and FileAccess.get_file_as_bytes(primary + ".bak") == legacy
		and Reader.read_container(second.path + ".bak").header.day == 22
		and repository.load_slot("autosave").header.day == 23)
	if second.ok:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(second.path))
		var recovered := Repository.new(TEST_DIR)
		_expect("current backup wins over legacy primary", recovered.load_slot("autosave").header.day == 22)
		var next := recovered.write_slot("autosave", {"day": 24}, {"payload": PackedByteArray([3])})
		_expect("only remaining current backup survives a new save", next.ok
			and FileAccess.file_exists(second.path + ".bak")
			and Reader.read_container(second.path + ".bak").header.day == 22)
	_reset_test_directory()
	var future := FileAccess.open(primary, FileAccess.WRITE)
	future.store_buffer("PKSV".to_ascii_buffer())
	future.store_32(Reader.FORMAT_VERSION + 1)
	future.close()
	var before := FileAccess.get_file_as_bytes(primary)
	var denied := repository.write_slot("autosave", {}, {"payload": PackedByteArray([1])})
	_expect("future autosave is protected", denied.code == "autosave_version_incompatible"
		and FileAccess.get_file_as_bytes(primary) == before)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(primary))


func _benchmark_listing() -> void:
	var repository = Repository.new(TEST_DIR)
	var bytes := PackedByteArray()
	bytes.resize(16 * 1024 * 1024)
	bytes.fill(42)
	for slot in Repository.SLOT_IDS:
		_expect("benchmark fixture writes", bool(repository.write_slot(slot, {}, {"payload": bytes}).ok))
	var started := Time.get_ticks_usec()
	var slots: Array = repository.list_slots()
	var header_usec := Time.get_ticks_usec() - started
	started = Time.get_ticks_usec()
	var verified: Array = repository.list_slots(true)
	var full_usec := Time.get_ticks_usec() - started
	_expect("header and verified lists expose same valid slots", slots.size() == verified.size() and bool(verified[0].integrity_checked) and not bool(slots[0].integrity_checked))
	print("save listing (four 16 MiB payloads): headers=%.3f ms full=%.3f ms" % [header_usec / 1000.0, full_usec / 1000.0])

func _write(header: Dictionary, payload: PackedByteArray) -> void:
	var file := FileAccess.open(_path(), FileAccess.WRITE)
	var encoded := JSON.stringify(header).to_utf8_buffer()
	file.store_buffer("PKSV".to_ascii_buffer())
	file.store_32(Reader.FORMAT_VERSION)
	file.store_32(encoded.size())
	file.store_buffer(encoded)
	file.store_buffer(payload)
	file.close()

func _path() -> String:
	return TEST_DIR.path_join("malformed.pksv")

func _reset_test_directory() -> void:
	_cleanup()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_DIR))

func _cleanup() -> void:
	for file in DirAccess.get_files_at(TEST_DIR) if DirAccess.dir_exists_absolute(TEST_DIR) else []:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR.path_join(file)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIR))

func _expect(label: String, condition: bool) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("[FAIL] " + label)
