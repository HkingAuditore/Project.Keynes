extends SceneTree

const RepositoryScript = preload("res://scripts/game/save_repository.gd")
const TEST_DIR := "user://test_game_flow_saves"
var _checks := 0
var _failures := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_cleanup()
	var repository = RepositoryScript.new(TEST_DIR)
	var empty_slots: Array = repository.list_slots()
	_expect("empty repository exposes four empty slots", empty_slots.size() == 4 \
		and not bool(empty_slots[0].exists) and not bool(empty_slots[3].exists))
	var sections := {
		"config": {"version": 1, "country": "Test"},
		"bytes": PackedByteArray([1, 2, 3, 4]),
		"preview": PackedByteArray([137, 80, 78, 71]),
	}
	var written: Dictionary = repository.write_slot("manual_1", {
		"country_name": "Test", "day": 12, "seed": 42, "width": 40, "height": 28,
		"saved_at": "test",
	}, sections)
	_expect("write succeeds", bool(written.ok))
	_expect("new save declares technology industry revision 2",
		int(written.header.get("technology_industry_revision", 0)) == 2)
	var loaded: Dictionary = repository.load_slot("manual_1")
	_expect("load succeeds", bool(loaded.ok))
	_expect("variant section round trips", bytes_to_var(loaded.section_bytes.config).country == "Test")
	_expect("raw section round trips", loaded.section_bytes.bytes == PackedByteArray([1, 2, 3, 4]))
	_expect("single preview section loads without decoding the container",
		repository.load_preview("manual_1").get("bytes", PackedByteArray()) == sections.preview)
	var slots: Array = repository.list_slots()
	_expect("four fixed slots", slots.size() == 4)
	_expect("metadata visible", bool(slots[0].loadable) and String(slots[0].country_name) == "Test")
	_write_legacy_format("manual_2.pksv")
	var legacy_format_slots: Array = repository.list_slots()
	_expect("PKSV v1 stays listed as explicitly incompatible",
		bool(legacy_format_slots[1].exists) and not bool(legacy_format_slots[1].loadable) \
		and bool(legacy_format_slots[1].incompatible) \
		and int(legacy_format_slots[1].format_version) == 1 \
		and String(legacy_format_slots[1].reason).contains("PKSV v1"))
	var legacy_format_load: Dictionary = repository.load_slot("manual_2")
	_expect("PKSV v1 is rejected without deleting it",
		not bool(legacy_format_load.get("ok", true)) \
		and String(legacy_format_load.get("code", "")) == "save_format_version_incompatible" \
		and int(legacy_format_load.get("format_version", -1)) == 1 \
		and FileAccess.file_exists("%s/manual_2.pksv" % TEST_DIR))

	var replacement := sections.duplicate(true)
	replacement.config.country = "Replacement"
	_expect("overwrite succeeds", bool(repository.write_slot("manual_1", {
		"country_name": "Replacement", "day": 13, "seed": 43,
		"width": 40, "height": 28, "saved_at": "replacement",
	}, replacement).ok))
	_corrupt_last_byte("manual_1.pksv")
	var recovered: Dictionary = repository.load_slot("manual_1")
	_expect("corrupt replacement recovers the last verified backup",
		bool(recovered.get("ok", false)) \
		and bytes_to_var(recovered.section_bytes.config).country == "Test")

	repository.write_slot("manual_2", written.header, sections)
	_rewrite_legacy_industry_header("manual_2.pksv")
	var legacy_slots := repository.list_slots()
	_expect("legacy industry save stays visible and disabled",
		bool(legacy_slots[1].exists) and not bool(legacy_slots[1].loadable) \
		and String(legacy_slots[1].reason).contains("旧产业科技规则"))
	_expect("missing industry revision is reported as revision 1",
		int(legacy_slots[1].technology_industry_revision) == 1)
	_expect("legacy industry save preview remains readable",
		repository.load_preview("manual_2").get("bytes", PackedByteArray()) \
		== sections.preview)
	var legacy_load := repository.load_slot("manual_2")
	_expect("legacy industry save is rejected before load",
		not bool(legacy_load.get("ok", false)) \
		and String(legacy_load.get("code", "")) \
		== "technology_industry_revision_incompatible")
	repository.write_slot("manual_3", written.header, sections)
	_rewrite_incompatible_header("manual_3.pksv")
	_expect("native-incompatible save preview remains readable",
		repository.load_preview("manual_3").get("bytes", PackedByteArray()) \
		== sections.preview)
	repository.write_slot("autosave", written.header, sections)
	_corrupt_last_byte("autosave.pksv")
	var pending_slots := repository.list_slots()
	_expect("header listing does not claim payload verification",
		bool(pending_slots[3].loadable) and not bool(pending_slots[3].integrity_checked))
	var completion: Array = []
	var verify_task := WorkerThreadPool.add_task(repository.verify_slots_background.bind(completion))
	while not WorkerThreadPool.is_task_completed(verify_task):
		await process_frame
	WorkerThreadPool.wait_for_task_completion(verify_task)
	var invalid_slots: Array = completion[0]
	_expect("legacy save stays visible and disabled",
		bool(invalid_slots[1].exists) and not bool(invalid_slots[1].loadable) \
		and not String(invalid_slots[1].reason).is_empty())
	_expect("incompatible save stays visible and disabled",
		bool(invalid_slots[2].exists) and not bool(invalid_slots[2].loadable) \
		and not String(invalid_slots[2].reason).is_empty())
	_expect("checksum-corrupt save stays visible and disabled",
		bool(invalid_slots[3].exists) and not bool(invalid_slots[3].loadable) \
		and not String(invalid_slots[3].reason).is_empty())
	await _check_background_provider_hash(repository, written.header)
	_cleanup()
	print("save repository: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _check_background_provider_hash(repository, original_header: Dictionary) -> void:
	var source_sections := {"bytes": PackedByteArray([0, 1, 127, 128, 255])}
	var payload := var_to_bytes(source_sections)
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(payload)
	var expected := hashing.finish().hex_encode()
	var header := original_header.duplicate(true)
	header["provider_manifest"] = [{"provider_id": "test", "schema_version": 1,
		"sections": PackedStringArray(["bytes"]), "state_hash": ""}]
	var frozen := {"bytes": source_sections.bytes}
	var completion: Array[Dictionary] = []
	var borrowed := [{"manifest_index": 0, "bytes": payload, "expected_hash": expected}]
	var task := WorkerThreadPool.add_task(repository.write_slot_background.bind(
		"manual_3", header, frozen, completion,
		borrowed))
	while not WorkerThreadPool.is_task_completed(task):
		await process_frame
	_expect("background provider hash task completes", WorkerThreadPool.wait_for_task_completion(task) == OK)
	_expect("borrowed hash payloads remain available", borrowed.size() == 1 and borrowed[0].bytes == payload)
	var loaded: Dictionary = repository.load_slot("manual_3")
	_expect("background provider hash preserves the boundary reference",
		not completion.is_empty() and bool(completion[0].get("ok", false)) \
		and bool(loaded.get("ok", false)) \
		and String(loaded.header.provider_manifest[0].state_hash) == expected \
		and loaded.section_bytes.bytes == source_sections.bytes)
	_expect("background provider hash keeps caller metadata private",
		String(header.provider_manifest[0].state_hash).is_empty())
	completion.clear()
	var owned := borrowed.duplicate()
	var owned_task := WorkerThreadPool.add_task(repository.write_slot_background.bind(
		"manual_3", header, frozen, completion, owned, true))
	while not WorkerThreadPool.is_task_completed(owned_task):
		await process_frame
	var task_status := WorkerThreadPool.wait_for_task_completion(owned_task)
	_expect("transferred hash payloads are released and save remains readable",
		task_status == OK and owned.is_empty() and borrowed.size() == 1 \
		and not completion.is_empty() and bool(completion[0].get("ok", false)) \
		and repository.load_slot("manual_3").section_bytes.bytes == source_sections.bytes)
	completion.clear()
	repository.write_slot_background("manual_3", header, frozen, completion,
		[{"manifest_index": 0, "bytes": payload, "expected_hash": "invalid"}])
	_expect("provider hash mismatch fails before replacing a verified slot",
		not bool(completion[0].get("ok", true)) \
		and String(completion[0].get("code", "")) == "save_provider_hash_mismatch" \
		and String(repository.load_slot("manual_3").header.provider_manifest[0].state_hash) == expected)
	for size in [0, 1, 2, 3, 4, 255, 256, 65537, 1048578]:
		var data := PackedByteArray()
		data.resize(size)
		data.fill(173)
		var key := "存档🌍%d" % size
		var input := {key: data}
		var reference: String = RepositoryScript._sha256(var_to_bytes(input))
		var part: Dictionary = repository.freeze_hash_payload(0, input)
		input[key].append(1)
		_expect("single-section snapshot keeps original length %d" % size,
			part.get("section_id") == key and part.bytes.size() == size and data.size() == size + 1)
		_expect("streamed hash matches frozen Variant %d" % size,
			repository.provider_digest(part) == reference)
	for other in [{}, {"a": {}}, {"a": payload, "b": payload}, {42: payload}, {&"a": payload}]:
		var whole: Dictionary = repository.freeze_hash_payload(0, other)
		_expect("non-binary or compound provider uses full serialization",
			not whole.has("section_id") and whole.bytes == var_to_bytes(other))
	var typed: Dictionary[String, PackedByteArray] = {"a": payload}
	var serialized: Dictionary = repository.freeze_hash_payload(0, typed)
	_expect("typed dictionary retains its encoding", not serialized.has("section_id") and
		serialized.bytes == var_to_bytes(typed))
	var streamed: Dictionary = repository.freeze_hash_payload(0, source_sections)
	streamed["expected_hash"] = expected
	var raw: PackedByteArray = source_sections.bytes
	var mutable_source := {"bytes": raw}
	var save_sections = load("res://scripts/game/save_state_sections.gd")
	var isolated: Dictionary = save_sections.freeze_sections(mutable_source)
	raw[0] = 222
	_expect("frozen section and digest survive later writes", mutable_source.is_empty() and
		isolated.bytes[0] == 0 and streamed.bytes[0] == 0)
	completion.clear()
	var transfer := [streamed]
	var stream_task := WorkerThreadPool.add_task(repository.write_slot_background.bind(
		"manual_3", header, isolated, completion, transfer, true))
	while not WorkerThreadPool.is_task_completed(stream_task):
		await process_frame
	_expect("streamed task completed and released bytes",
		WorkerThreadPool.wait_for_task_completion(stream_task) == OK and transfer.is_empty())
	_expect("streamed hash survives reload", completion[0].ok and
		repository.load_slot("manual_3").header.provider_manifest[0].state_hash == expected)
	for bad in [[null], [{"manifest_index": "0", "bytes": payload}], [streamed, streamed], [{"manifest_index": 0, "bytes": payload, "section_id": 4}],
			[{"manifest_index": 0, "bytes": payload, "section_id": "wrong"}],
			[{"manifest_index": 0}], [{"bytes": payload}], [{"manifest_index": 0, "bytes": []}]]:
		completion.clear()
		repository.write_slot_background("manual_3", header, frozen, completion, bad)
		_expect("invalid hash input rejected", completion[0].code == "save_provider_hash_invalid")


func _cleanup() -> void:
	var absolute := ProjectSettings.globalize_path(TEST_DIR)
	if DirAccess.dir_exists_absolute(absolute):
		for file_name in DirAccess.get_files_at(TEST_DIR):
			DirAccess.remove_absolute(absolute.path_join(file_name))
		DirAccess.remove_absolute(absolute)


func _corrupt_last_byte(file_name: String) -> void:
	var path := "%s/%s" % [TEST_DIR, file_name]
	var file := FileAccess.open(path, FileAccess.READ_WRITE)
	if file == null or file.get_length() <= 0:
		return
	file.seek(file.get_length() - 1)
	var value := file.get_8()
	file.seek(file.get_length() - 1)
	file.store_8(value ^ 0xff)
	file.close()


func _write_truncated(file_name: String) -> void:
	var file := FileAccess.open("%s/%s" % [TEST_DIR, file_name], FileAccess.WRITE)
	if file != null:
		file.store_buffer(PackedByteArray([80, 75, 83, 86]))
		file.close()


func _write_legacy_format(file_name: String) -> void:
	var file := FileAccess.open("%s/%s" % [TEST_DIR, file_name], FileAccess.WRITE)
	if file == null:
		return
	file.store_buffer("PKSV".to_ascii_buffer())
	file.store_32(1)
	file.store_32(0)
	file.close()


func _rewrite_incompatible_header(file_name: String) -> void:
	_rewrite_header(file_name, false)


func _rewrite_legacy_industry_header(file_name: String) -> void:
	_rewrite_header(file_name, true)


func _rewrite_header(file_name: String, erase_industry_revision: bool) -> void:
	var path := "%s/%s" % [TEST_DIR, file_name]
	var source := FileAccess.open(path, FileAccess.READ)
	if source == null or source.get_length() < 12:
		return
	var magic := source.get_buffer(4)
	var version := source.get_32()
	var header_length := source.get_32()
	var header = JSON.parse_string(source.get_buffer(header_length).get_string_from_utf8())
	if not header is Dictionary:
		return
	var payload := source.get_buffer(source.get_length() - source.get_position())
	source.close()
	if erase_industry_revision:
		header.erase("technology_industry_revision")
	else:
		header.generator_hash = "0".repeat(64)
	var header_bytes := JSON.stringify(header).to_utf8_buffer()
	var output := FileAccess.open(path, FileAccess.WRITE)
	output.store_buffer(magic)
	output.store_32(version)
	output.store_32(header_bytes.size())
	output.store_buffer(header_bytes)
	output.store_buffer(payload)
	output.close()


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("[FAIL] %s" % label)
