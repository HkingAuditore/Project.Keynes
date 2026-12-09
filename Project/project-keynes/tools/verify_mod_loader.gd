## 自检：`mod_loader.gd` 的扫描 / 校验 / 排序 / 挂载。
##
##     godot --headless --path Project/project-keynes \
##         --script res://tools/verify_mod_loader.gd
##
## 全部素材写在 user://verify_mods/，跑完自动清理，不碰工程内文件。
## 退出码：0 = 全通过，1 = 有失败。
extends SceneTree

const Loader = preload("res://scripts/mod/mod_loader.gd")

const ROOT := "user://verify_mods"

var _fail := 0
var _total := 0


func _initialize() -> void:
	_reset()

	_test_scan()
	_test_manifest_fields()
	_test_deps_and_order()
	_test_file_checks()
	_test_mount()

	_reset()
	print("\n%d / %d 通过" % [_total - _fail, _total])
	quit(1 if _fail > 0 else 0)


func _test_scan() -> void:
	_make_pack("ok", {})
	DirAccess.make_dir_recursive_absolute(ROOT.path_join("nomanifest"))

	var entries := Loader.scan([ROOT])
	var by_name := {}
	for e in entries:
		by_name[str(e.dir).get_file()] = e

	_ok("scan/有效包无 issue", _codes(by_name["ok"].issues), "")
	_ok("scan/缺清单", _codes(by_name["nomanifest"].issues), "E_MANIFEST_MISSING")

	DirAccess.make_dir_recursive_absolute(ROOT.path_join("badjson"))
	var f := FileAccess.open(ROOT.path_join("badjson/manifest.json"), FileAccess.WRITE)
	f.store_string("{")
	f.close()
	var again := Loader.scan([ROOT])
	_ok("scan/坏 JSON", _codes(_entry_issues(again, "badjson")), "E_MANIFEST_JSON")


func _test_manifest_fields() -> void:
	var cases := {
		"nofield": [{"save_impact": null}, "E_FIELD_MISSING,E_SAVE_IMPACT"],
		"badid": [{"id": "NoDot"}, "E_ID_FORMAT"],
		"badver": [{"version": "1.0"}, "E_VERSION"],
		"badapi": [{"api": 2}, "E_API"],
		"badrange": [{"game": {"min": "1.0.0", "max": "0.9.x"}}, "E_GAME_RANGE"],
		"badimpact": [{"save_impact": "maybe"}, "E_SAVE_IMPACT"],
		"badcap": [{"capabilities": ["data", "magic"]}, "E_CAPABILITY"],
		"patchimpact": [{"patches": 2}, "E_PATCH_IMPACT"],
	}
	for name in cases:
		var overrides: Dictionary = cases[name][0]
		var want: String = cases[name][1]
		_make_pack(name, overrides)
		var entries := Loader.scan([ROOT])
		var entry := _entry(entries, name)
		var issues := Loader.validate_manifest(entry.manifest, name)
		_ok("manifest/%s" % name, _codes(issues), want)


func _test_deps_and_order() -> void:
	_make_pack("first", {"id": "acme.first"})
	_make_pack("second", {"id": "acme.second", "requires": ["acme.first"]})
	_make_pack("missing", {"id": "acme.missing", "requires": ["acme.absent"]})
	_make_pack("loop_a", {"id": "acme.loop_a", "requires": ["acme.loop_b"]})
	_make_pack("loop_b", {"id": "acme.loop_b", "requires": ["acme.loop_a"]})

	var entries := Loader.scan([ROOT])
	var resolved := Loader.resolve_order(entries)
	_ok("order/被依赖者在前", _order_of(resolved.order, "acme.first", "acme.second"), "true")
	_ok("order/缺依赖", _codes(resolved.issues), "E_DEP_CYCLE,E_DEP_MISSING")

	var only_two := Loader.resolve_order([
		_entry(entries, "first"), _entry(entries, "second")])
	_ok("order/只有两个包时无 issue", _codes(only_two.issues), "")
	_ok("order/顺序稳定", str(only_two.order), '["acme.first", "acme.second"]')


func _test_file_checks() -> void:
	var dir := _make_pack("files", {"id": "acme.files"})
	var data := FileAccess.open(dir.path_join("payload.json"), FileAccess.WRITE)
	data.store_string('{"id":"acme.files.thing"}')
	data.close()
	var sha := FileAccess.get_sha256(dir.path_join("payload.json"))

	var good := Loader.validate_files(dir, {"files": [
		{"path": "payload.json", "sha256": sha}]})
	_ok("files/哈希一致", _codes(good), "")

	var bad := Loader.validate_files(dir, {"files": [
		{"path": "payload.json", "sha256": "0".repeat(64)}]})
	_ok("files/哈希不符", _codes(bad), "E_HASH_MISMATCH")

	var glob := Loader.validate_files(dir, {"files": [{"path": "*.json"}]})
	_ok("files/装载期不支持通配符", _codes(glob), "E_FILES_GLOB")

	var gone := Loader.validate_files(dir, {"files": [{"path": "nope.json"}]})
	_ok("files/文件缺失", _codes(gone), "E_FILE_MISSING")

	var no_entry := Loader.validate_files(dir, {"entry": "mod.gd"})
	_ok("files/入口缺失", _codes(no_entry), "E_ENTRY_MISSING")


func _test_mount() -> void:
	var dir := _make_pack("mounted", {"id": "acme.mounted"})
	_make_pck(dir.path_join("pack.pck"), "res://verify_mod_probe.txt")

	_make_pack("nopack", {"id": "acme.nopack"})

	var report := Loader.load_all([ROOT])
	_ok("mount/挂载成功", str(report.mounted.has("acme.mounted")), "true")
	_ok("mount/缺 pck 报错", _has_code(report.issues, "E_PACK_MISSING", "nopack"), "true")
	_ok("mount/包内文件可见", str(FileAccess.file_exists("res://verify_mod_probe.txt")), "true")
	_ok("mount/mods_map", str(Loader.mods_map(Loader.scan([ROOT])).size() > 0), "true")
	_ok("mount/改模拟的包要求重建目录", str(report.needs_catalog_rebuild), "true")

	var skin_root := "user://verify_skin_mods"
	_rm_rf(skin_root)
	DirAccess.make_dir_recursive_absolute(skin_root)
	var skin_dir := _make_pack("skin", {"id": "acme.skin", "save_impact": "none"}, skin_root)
	_make_pck(skin_dir.path_join("pack.pck"), "res://verify_skin_probe.txt")
	_ok("mount/纯展示包不要求重建",
		str(Loader.load_all([skin_root]).needs_catalog_rebuild), "false")
	_rm_rf(skin_root)


# ---------------------------------------------------------------- 素材

func _make_pack(name: String, overrides: Dictionary, root: String = ROOT) -> String:
	var dir := root.path_join(name)
	DirAccess.make_dir_recursive_absolute(dir)
	var m := {
		"schema": 1,
		"id": "acme." + name,
		"name": name,
		"version": "1.0.0",
		"content_version": 1,
		"game": {"min": "0.9.0", "max": "0.10.x"},
		"api": 1,
		"save_impact": "additive",
		"capabilities": ["data"],
		"requires": [],
		"optional": [],
		"load_after": [],
		"files": [],
	}
	for key in overrides:
		if overrides[key] == null:
			m.erase(key)
		else:
			m[key] = overrides[key]
	var f := FileAccess.open(dir.path_join("manifest.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(m))
	f.close()
	return dir


func _make_pck(path: String, inner_path: String) -> void:
	var tmp := "user://__verify_tmp.txt"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_string("verify\n")
	f.close()
	var packer := PCKPacker.new()
	packer.pck_start(path, 32)
	packer.add_file(inner_path, ProjectSettings.globalize_path(tmp))
	packer.flush()
	DirAccess.remove_absolute(tmp)


func _reset() -> void:
	_rm_rf(ROOT)
	DirAccess.make_dir_recursive_absolute(ROOT)


func _rm_rf(path: String) -> void:
	var da := DirAccess.open(path)
	if da == null:
		return
	for sub in da.get_directories():
		_rm_rf(path.path_join(sub))
	for file_name in da.get_files():
		DirAccess.remove_absolute(path.path_join(file_name))
	DirAccess.remove_absolute(path)


# ---------------------------------------------------------------- 断言

func _entry(entries: Array, name: String) -> Dictionary:
	for e in entries:
		if str(e.dir).get_file() == name:
			return e
	return {}


func _entry_issues(entries: Array, name: String) -> Array:
	var e := _entry(entries, name)
	return e.get("issues", [])


func _order_of(order: Array, first: String, second: String) -> String:
	var i := order.find(first)
	var j := order.find(second)
	return str(i >= 0 and j >= 0 and i < j)


func _has_code(issues: Array, code: String, where_part: String) -> String:
	for issue in issues:
		if str(issue.get("code")) == code and str(issue.get("where")).find(where_part) >= 0:
			return "true"
	return "false"


func _codes(issues: Array) -> String:
	var parts: Array = []
	for issue in issues:
		if str(issue.get("severity", "error")) != "error":
			continue
		parts.append(str(issue.get("code", "")))
	parts.sort()
	return ",".join(PackedStringArray(parts))


func _ok(label: String, got, want) -> void:
	_total += 1
	if str(got) == str(want):
		print("[ok]   %s" % label)
	else:
		_fail += 1
		printerr("[FAIL] %s  期望 %s，实际 %s" % [label, str(want), str(got)])
