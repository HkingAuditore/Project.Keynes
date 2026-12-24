extends SceneTree

const RepositoryScript = preload("res://scripts/game/save_repository.gd")
const ShareService = preload("res://scripts/game/save_share_service.gd")
const PauseMenuScene = preload("res://scenes/ui/pause_menu.tscn")
const TEST_DIR := "user://test_save_share_slots"
const TRANSFER_DIR := "user://test_save_share_transfer"

var _checks := 0
var _failures := 0


class MockCoordinator:
	extends Node
	var _repository
	var _busy := false
	var reject_reason := ""

	func _init(repo) -> void:
		_repository = repo

	func list_slots() -> Array:
		return _repository.list_slots()

	func list_slots_verified() -> Array:
		return _repository.list_slots(true)

	func _filter_compatible_slots(slots: Array) -> Array:
		if not reject_reason.is_empty():
			for slot in slots:
				slot.loadable = false
				slot.reason = reject_reason
		return slots


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_cleanup()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TRANSFER_DIR))
	var repository = RepositoryScript.new(TEST_DIR)
	var coordinator := MockCoordinator.new(repository)
	root.add_child(coordinator)

	_test_filename_sanitization()
	await _test_export_import_roundtrip(repository, coordinator)
	await _test_overwrite_preserves_backup(repository, coordinator)
	await _test_refused_inputs(repository, coordinator)
	await _test_pause_menu_share_pages(coordinator)

	coordinator.free()
	_cleanup()
	print("save share: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _test_filename_sanitization() -> void:
	var name1: String = RepositoryScript.build_export_filename("manual_1", {
		"country_name": "法兰西 / 帝国:*?\"<>|",
		"day": 365,
	})
	_expect("filename ends with .pksv", name1.ends_with(".pksv"))
	for bad in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]:
		_expect("filename strips illegal char %s" % bad, not name1.contains(bad))
	var name2: String = RepositoryScript.build_export_filename("autosave", {
		"country_name": "   ...   ",
		"day": -5,
	})
	_expect("empty country falls back safely", name2 == "ProjectKeynes_save_day0_autosave.pksv")


func _test_export_import_roundtrip(repository, coordinator) -> void:
	var sections := {
		"config": {"version": 1, "country": "大明"},
		"bytes": PackedByteArray([9, 8, 7, 6, 5]),
		"preview": PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]),
	}
	var written: Dictionary = repository.write_slot("manual_1", {
		"country_name": "大明", "day": 88, "seed": 1234,
		"width": 60, "height": 40, "saved_at": "2026-12-24T11:00:00",
	}, sections)
	_expect("seed slot write succeeds", bool(written.ok))

	var exported: Dictionary = ShareService.export_slot_bytes(coordinator, "manual_1")
	_expect("export manual_1 succeeds", bool(exported.get("ok", false))
		and not (exported.get("bytes", PackedByteArray()) as PackedByteArray).is_empty())
	var file_path := ProjectSettings.globalize_path(TRANSFER_DIR).path_join("shared_no_ext")
	var saved_file: Dictionary = ShareService.write_export_file(file_path, exported.bytes)
	_expect("write_export_file appends .pksv extension",
		bool(saved_file.get("ok", false)) and String(saved_file.get("path", "")).ends_with(".pksv"))

	var read_back: Dictionary = ShareService.read_import_file(String(saved_file.path))
	_expect("read_import_file matches exported bytes",
		bool(read_back.get("ok", false)) and read_back.bytes == exported.bytes)

	var imported: Dictionary = await ShareService.import_slot_bytes(self, coordinator, "manual_2", read_back.bytes)
	_expect("import into empty manual_2 succeeds", bool(imported.get("ok", false)))
	var loaded: Dictionary = repository.load_slot("manual_2")
	_expect("imported slot loads identically",
		bool(loaded.get("ok", false))
		and bytes_to_var(loaded.section_bytes.config).country == "大明"
		and loaded.section_bytes.bytes == sections.bytes)
	_expect("imported slot preview matches",
		repository.load_preview("manual_2").get("bytes", PackedByteArray()) == sections.preview)

	# Autosave can be exported, but never imported over.
	_expect("write autosave succeeds", bool(repository.write_slot("autosave", {
		"country_name": "秦", "day": 15, "seed": 7,
		"width": 40, "height": 28, "saved_at": "2026-12-24T11:10:00",
	}, sections).ok))
	var auto_export: Dictionary = ShareService.export_slot_bytes(coordinator, "autosave")
	_expect("export autosave succeeds", bool(auto_export.get("ok", false)))


func _test_overwrite_preserves_backup(repository, coordinator) -> void:
	var sections_b := {
		"config": {"version": 1, "country": "新国"},
		"bytes": PackedByteArray([42, 43, 44]),
		"preview": PackedByteArray([1, 2, 3, 4]),
	}
	repository.write_slot("manual_3", {
		"country_name": "新国", "day": 200, "seed": 99,
		"width": 40, "height": 28, "saved_at": "2026-12-24T11:20:00",
	}, sections_b)
	var exp_b: Dictionary = ShareService.export_slot_bytes(coordinator, "manual_3")
	var overwritten: Dictionary = await ShareService.import_slot_bytes(self, coordinator, "manual_2", exp_b.bytes)
	_expect("import overwrite into manual_2 succeeds", bool(overwritten.get("ok", false)))
	_expect("overwritten manual_2 has new country",
		bytes_to_var(repository.load_slot("manual_2").section_bytes.config).country == "新国")
	_corrupt_last_byte("manual_2.pksv")
	var recovered: Dictionary = repository.load_slot("manual_2")
	_expect("corrupting overwritten slot recovers previous backup",
		bool(recovered.get("ok", false))
		and bytes_to_var(recovered.section_bytes.config).country == "大明")
	# Restore clean manual_2 for subsequent tests.
	await ShareService.import_slot_bytes(self, coordinator, "manual_2", exp_b.bytes)


func _test_refused_inputs(repository, coordinator) -> void:
	var valid_export: Dictionary = ShareService.export_slot_bytes(coordinator, "manual_1")
	var valid_bytes: PackedByteArray = valid_export.bytes

	# Refuse non-manual slots and path traversal.
	for bad_slot in ["autosave", "manual_4", "", "../manual_1", "manual_1.pksv"]:
		var res: Dictionary = await ShareService.import_slot_bytes(self, coordinator, bad_slot, valid_bytes)
		_expect("refuse import to invalid slot '%s'" % bad_slot,
			not bool(res.get("ok", true)) and String(res.get("code", "")) == "slot_invalid")

	# Refuse empty, truncated, bad magic, legacy v1, checksum-corrupted bytes.
	var legacy_v1 := PackedByteArray()
	legacy_v1.append_array("PKSV".to_ascii_buffer())
	legacy_v1.resize(12)
	legacy_v1.encode_u32(4, 1)
	legacy_v1.encode_u32(8, 0)

	var corrupted := valid_bytes.duplicate()
	corrupted[corrupted.size() - 1] = corrupted[corrupted.size() - 1] ^ 0xff

	var bad_magic := valid_bytes.duplicate()
	bad_magic[0] = 0x58

	var bad_payloads := [
		["empty", PackedByteArray()],
		["truncated", PackedByteArray([80, 75, 83, 86])],
		["bad_magic", bad_magic],
		["legacy_v1", legacy_v1],
		["corrupted_checksum", corrupted],
	]
	for entry in bad_payloads:
		var label := String(entry[0])
		var payload: PackedByteArray = entry[1]
		var res: Dictionary = await ShareService.import_slot_bytes(self, coordinator, "manual_1", payload)
		_expect("refuse bad payload (%s)" % label, not bool(res.get("ok", true)))

	# Refuse incompatible generator_hash.
	var bad_gen := _rewrite_header_bytes(valid_bytes, false)
	var gen_res: Dictionary = await ShareService.import_slot_bytes(self, coordinator, "manual_1", bad_gen)
	_expect("refuse incompatible generator_hash",
		not bool(gen_res.get("ok", true)) and String(gen_res.get("code", "")) == "save_incompatible")

	# Refuse legacy industry revision.
	var bad_ind := _rewrite_header_bytes(valid_bytes, true)
	var ind_res: Dictionary = await ShareService.import_slot_bytes(self, coordinator, "manual_1", bad_ind)
	_expect("refuse legacy industry revision",
		not bool(ind_res.get("ok", true))
		and String(ind_res.get("code", "")) == "technology_industry_revision_incompatible")

	# Refuse when coordinator rejects manifest compatibility.
	coordinator.reject_reason = "不兼容的模拟契约"
	var coord_res: Dictionary = await ShareService.import_slot_bytes(self, coordinator, "manual_1", valid_bytes)
	_expect("refuse when coordinator rejects compatibility",
		not bool(coord_res.get("ok", true)) and String(coord_res.get("message", "")).contains("不兼容的模拟契约"))
	coordinator.reject_reason = ""

	# Refuse when coordinator is busy.
	coordinator._busy = true
	_expect("refuse export while busy",
		String(ShareService.export_slot_bytes(coordinator, "manual_1").get("code", "")) == "save_busy")
	_expect("refuse import while busy",
		String((await ShareService.import_slot_bytes(self, coordinator, "manual_1", valid_bytes)).get("code", "")) == "save_busy")
	coordinator._busy = false

	# Refuse invalid file IO paths.
	_expect("refuse empty export path", not bool(ShareService.write_export_file("   ", valid_bytes).get("ok", true)))
	_expect("refuse missing import file", not bool(ShareService.read_import_file(
		ProjectSettings.globalize_path(TRANSFER_DIR).path_join("does_not_exist.pksv")).get("ok", true)))

	# Ensure manual_1 was untouched by all refused imports and no .tmp files remain.
	var intact: Dictionary = repository.load_slot("manual_1")
	_expect("manual_1 remains intact after all refused imports",
		bool(intact.get("ok", false))
		and bytes_to_var(intact.section_bytes.config).country == "大明")
	var leftover_tmp := false
	for fname in DirAccess.get_files_at(TEST_DIR):
		if String(fname).ends_with(".tmp"):
			leftover_tmp = true
	_expect("no leftover .tmp files after refused imports", not leftover_tmp)


func _test_pause_menu_share_pages(coordinator) -> void:
	var real_save := root.get_node_or_null("GameSave")
	if real_save != null:
		real_save.name = "GameSaveReal"
	coordinator.name = "GameSave"

	var menu := PauseMenuScene.instantiate() as PauseMenu
	root.add_child(menu)
	menu.visible = true

	menu._show_save()
	var export_entry := _find_button(menu, "导出存档")
	_expect("pause save page exposes export button", export_entry != null)
	export_entry.pressed.emit()
	_expect("export page sets current page to export", menu._current_page == "export")
	_expect("export page lists occupied manual_1 enabled",
		_find_button(menu, "手动存档 1 · 大明 · %s" % WorldClock.date_text_for_day(88)) != null)
	_expect("go_back from export returns to save", menu.go_back() and menu._current_page == "save")

	menu._show_load()
	var import_entry := _find_button(menu, "导入存档")
	_expect("pause load page exposes import button", import_entry != null)
	import_entry.pressed.emit()
	_expect("import page sets current page to import", menu._current_page == "import")
	var slot1_btn := _find_button(menu, "手动存档 1 · 大明 · %s" % WorldClock.date_text_for_day(88))
	_expect("import page lists manual_1", slot1_btn != null)
	slot1_btn.pressed.emit()
	_expect("clicking occupied slot in import page opens overwrite confirm",
		menu._current_page == "confirm_import" and _find_button(menu, "选择文件并覆盖") != null)
	_expect("go_back from confirm_import returns to import", menu.go_back() and menu._current_page == "import")
	_expect("go_back from import returns to load", menu.go_back() and menu._current_page == "load")

	menu.free()
	coordinator.name = "MockCoordinator"
	if real_save != null:
		real_save.name = "GameSave"


func _rewrite_header_bytes(raw: PackedByteArray, erase_industry: bool) -> PackedByteArray:
	var header_len := raw.decode_u32(8)
	var header_json := raw.slice(12, 12 + header_len).get_string_from_utf8()
	var header: Dictionary = JSON.parse_string(header_json)
	if erase_industry:
		header.erase("technology_industry_revision")
	else:
		header["generator_hash"] = "0".repeat(64)
	var new_header := JSON.stringify(header).to_utf8_buffer()
	var out := PackedByteArray()
	out.append_array(raw.slice(0, 8))
	var len_buf := PackedByteArray()
	len_buf.resize(4)
	len_buf.encode_u32(0, new_header.size())
	out.append_array(len_buf)
	out.append_array(new_header)
	out.append_array(raw.slice(12 + header_len))
	return out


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


func _find_button(node: Node, text_value: String) -> Button:
	if node is Button:
		var button := node as Button
		if button.text == text_value:
			return button
		var label := button.get_node_or_null("Row/Label") as Label
		if label != null and label.text == text_value:
			return button
	for child in node.get_children():
		var found := _find_button(child, text_value)
		if found != null:
			return found
	return null


func _cleanup() -> void:
	for dir_path in [TEST_DIR, TRANSFER_DIR]:
		var absolute := ProjectSettings.globalize_path(dir_path)
		if DirAccess.dir_exists_absolute(absolute):
			for file_name in DirAccess.get_files_at(dir_path):
				DirAccess.remove_absolute(absolute.path_join(file_name))
			DirAccess.remove_absolute(absolute)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("[FAIL] %s" % label)
