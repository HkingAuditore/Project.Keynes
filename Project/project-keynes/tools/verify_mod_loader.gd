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
	_test_mount_gating()
	_test_root_priority()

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

	# game 声明了兼容范围就要和当前游戏版本真的比对；开发构建读不到版本时跳过。
	ProjectSettings.set_setting("application/config/version", "0.9.1")
	var in_range := _entry(Loader.scan([ROOT]), "ok")
	_ok("version/范围内放行",
		_codes(Loader.validate_manifest(in_range.manifest, "ok")), "")
	var out_of_range: Dictionary = (in_range.manifest as Dictionary).duplicate(true)
	out_of_range["game"] = {"min": "0.11.0", "max": "0.12.x"}
	_ok("version/超范围拒绝",
		_codes(Loader.validate_manifest(out_of_range, "range")), "E_GAME_VERSION")
	ProjectSettings.set_setting("application/config/version", "")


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
	var mm := Loader.mods_map(Loader.scan([ROOT]), report.mounted)
	_ok("mount/mods_map 只含已挂载", str(mm.has("acme.mounted") and not mm.has("acme.nopack")), "true")
	_ok("mount/改模拟的包要求重建目录", str(report.needs_catalog_rebuild), "true")

	var skin_root := "user://verify_skin_mods"
	_rm_rf(skin_root)
	DirAccess.make_dir_recursive_absolute(skin_root)
	var skin_dir := _make_pack("skin", {"id": "acme.skin", "save_impact": "none"}, skin_root)
	_make_pck(skin_dir.path_join("pack.pck"), "res://verify_skin_probe.txt")
	_ok("mount/纯展示包不要求重建",
		str(Loader.load_all([skin_root]).needs_catalog_rebuild), "false")
	_rm_rf(skin_root)


## 清单和 pck 都合法、但必需依赖缺失：必须拦下不挂，而不是先挂上再炸。
## 依赖链要传递：依赖包被拦下时，上层也不能挂。
func _test_mount_gating() -> void:
	var gate_root := "user://verify_gate_mods"
	_rm_rf(gate_root)
	DirAccess.make_dir_recursive_absolute(gate_root)
	var dep_dir := _make_pack("needsdep", {"id": "acme.needsdep", "requires": ["acme.absent"]}, gate_root)
	_make_pck(dep_dir.path_join("pack.pck"), "res://verify_gate_probe.txt")

	var report := Loader.load_all([gate_root])
	_ok("gate/缺必需依赖不挂载", str(report.mounted.has("acme.needsdep")), "false")
	_ok("gate/给出跳过原因", _has_code(report.issues, "W_PACK_NOT_MOUNTED", "acme.needsdep"), "true")
	_rm_rf(gate_root)

	# 传递依赖：bad 的哈希不符被拦 → 依赖它的 top 也不能挂。
	DirAccess.make_dir_recursive_absolute(gate_root)
	var bad_dir := _make_pack("bad", {"id": "acme.bad", "files": [
		{"path": "pack.pck", "sha256": "0".repeat(64)}]}, gate_root)
	_make_pck(bad_dir.path_join("pack.pck"), "res://verify_gate_bad.txt")
	var top_dir := _make_pack("top", {"id": "acme.top", "requires": ["acme.bad"]}, gate_root)
	_make_pck(top_dir.path_join("pack.pck"), "res://verify_gate_top.txt")

	var chain := Loader.load_all([gate_root])
	_ok("gate/坏依赖本身不挂", str(chain.mounted.has("acme.bad")), "false")
	_ok("gate/依赖坏包的也不挂", str(chain.mounted.has("acme.top")), "false")
	_rm_rf(gate_root)


## roots 越靠前优先级越高：必须比后面的根更晚挂载，才能覆盖同名文件
## （load_resource_pack 是后来者覆盖）。同根同 id 才算重复包。
func _test_root_priority() -> void:
	var high := "user://verify_root_high"
	var low := "user://verify_root_low"
	_rm_rf(high)
	_rm_rf(low)
	DirAccess.make_dir_recursive_absolute(high)
	DirAccess.make_dir_recursive_absolute(low)

	# 不同 id、同名文件：字母序 high < low 是反的，若按 id 排会得到错误结果。
	var low_dir := _make_pack("aaa", {"id": "acme.aaa", "save_impact": "none"}, low)
	_make_pck_text(low_dir.path_join("pack.pck"), "res://verify_override_probe.txt", "LOW")
	var high_dir := _make_pack("zzz", {"id": "acme.zzz", "save_impact": "none"}, high)
	_make_pck_text(high_dir.path_join("pack.pck"), "res://verify_override_probe.txt", "HIGH")

	var report := Loader.load_all([high, low])
	_ok("root/高优先级后挂载", str(report.order), '["acme.aaa", "acme.zzz"]')
	var f := FileAccess.open("res://verify_override_probe.txt", FileAccess.READ)
	_ok("root/高优先级覆盖同名文件", f.get_as_text() if f != null else "<null>", "HIGH")

	# 同 id 跨根：算覆盖（warning），高优先级版本胜出，而不是两个都拒。
	_rm_rf(high)
	_rm_rf(low)
	DirAccess.make_dir_recursive_absolute(high)
	DirAccess.make_dir_recursive_absolute(low)
	_make_pack("same", {"id": "acme.same", "save_impact": "none"}, low)
	_make_pack("same", {"id": "acme.same", "save_impact": "none"}, high)
	var high_pack := _entry(Loader.scan([high]), "same")
	_make_pck_text(str(high_pack.dir).path_join("pack.pck"), "res://verify_same_high.txt", "HIGH")
	var low_pack := _entry(Loader.scan([low]), "same")
	_make_pck_text(str(low_pack.dir).path_join("pack.pck"), "res://verify_same_low.txt", "LOW")
	var dup := Loader.load_all([high, low])
	_ok("root/同 id 跨根算覆盖", _has_code(dup.issues, "W_PACK_OVERRIDDEN", "acme.same"), "true")
	_ok("root/同 id 跨根只挂一个", str(dup.mounted.size()), "1")
	var high_only := FileAccess.file_exists("res://verify_same_high.txt")
	_ok("root/同 id 跨根保留高优先级", str(high_only), "true")
	_rm_rf(high)
	_rm_rf(low)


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
	_make_pck_text(path, inner_path, "verify\n")


func _make_pck_text(path: String, inner_path: String, text: String) -> void:
	var tmp := "user://__verify_tmp.txt"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_string(text)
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
