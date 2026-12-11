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
	_test_optional_and_conflicts()
	_test_disabled()
	_test_file_checks()
	_test_mount()
	_test_mount_gating()
	_test_entry_scripts()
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
		"patchimpact": [{"patches": 2}, "E_PATCH_IMPACT"],
		"anentry": [{"entry": "res://mod_scripts/elsewhere/main.gd"}, "E_ENTRY_PATH"],
		"badentry": [{"entry": "res://mod_scripts/anentry/main.txt"}, "E_ENTRY_PATH"],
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

	# 字段名拼错不能静默失效——外部作者最容易踩这个坑。
	_make_pack("typo", {"requiers": ["acme.absent"]})
	_ok("manifest/未知字段给 warning",
		_warn_codes(Loader.validate_manifest(_entry(Loader.scan([ROOT]), "typo").manifest, "typo")),
		"W_FIELD_UNKNOWN")


## optional 是"装了才排后面"的软约束，load_before 是反向软约束；
## incompatibilities 让双方都不可用；软约束成环只降级，不让整组包挂掉。
func _test_optional_and_conflicts() -> void:
	# optional：被依赖的 id 故意排在后面，只有真的用了 optional 才会排对。
	var optional_root := "user://verify_optional_mods"
	_rm_rf(optional_root)
	DirAccess.make_dir_recursive_absolute(optional_root)
	var lib := _make_pack("lib", {"id": "acme.zlib", "save_impact": "none"}, optional_root)
	_make_pck_text(lib.path_join("pack.pck"), "res://verify_optional_lib.txt", "1")
	var user := _make_pack("user", {"id": "acme.auser", "save_impact": "none",
		"optional": ["acme.zlib"]}, optional_root)
	_make_pck_text(user.path_join("pack.pck"), "res://verify_optional_user.txt", "1")
	var report := Loader.load_all([optional_root])
	_ok("optional/装了可选依赖就排在其后",
		_order_of(report.order, "acme.zlib", "acme.auser"), "true")

	var alone := _make_pack("alone", {"id": "acme.alone", "save_impact": "none",
		"optional": ["acme.ghost"]}, optional_root)
	_make_pck_text(alone.path_join("pack.pck"), "res://verify_optional_alone.txt", "1")
	var again := Loader.load_all([optional_root])
	_ok("optional/没装不报错", _has_code(again.issues, "E_DEP_MISSING", "acme.alone"), "false")
	_rm_rf(optional_root)

	# load_before：我是 acme.zfirst，要求排在 acme.asecond 之前（字母序是反的）。
	var before_root := "user://verify_before_mods"
	_rm_rf(before_root)
	DirAccess.make_dir_recursive_absolute(before_root)
	var first := _make_pack("first", {"id": "acme.zfirst", "save_impact": "none",
		"load_before": ["acme.asecond"]}, before_root)
	_make_pck_text(first.path_join("pack.pck"), "res://verify_before_first.txt", "1")
	var second := _make_pack("second", {"id": "acme.asecond", "save_impact": "none"}, before_root)
	_make_pck_text(second.path_join("pack.pck"), "res://verify_before_second.txt", "1")
	_ok("load_before/反向顺序生效",
		_order_of(Loader.load_all([before_root]).order, "acme.zfirst", "acme.asecond"), "true")
	_rm_rf(before_root)

	# incompatibilities：单向声明即可让双方都不可用。
	var conflict_root := "user://verify_conflict_mods"
	_rm_rf(conflict_root)
	DirAccess.make_dir_recursive_absolute(conflict_root)
	var left := _make_pack("left", {"id": "acme.left", "save_impact": "none",
		"incompatibilities": ["acme.right"]}, conflict_root)
	_make_pck_text(left.path_join("pack.pck"), "res://verify_conflict_left.txt", "1")
	var right := _make_pack("right", {"id": "acme.right", "save_impact": "none"}, conflict_root)
	_make_pck_text(right.path_join("pack.pck"), "res://verify_conflict_right.txt", "1")
	var clash := Loader.load_all([conflict_root])
	_ok("conflict/声明方不挂", str(clash.mounted.has("acme.left")), "false")
	_ok("conflict/被声明方也不挂", str(clash.mounted.has("acme.right")), "false")
	_ok("conflict/两边都报", str(_count_code(clash.issues, "E_INCOMPATIBLE")), "2")
	_rm_rf(conflict_root)

	# 顺序自相矛盾：同一个包既要求排在对方之后、又要求排在对方之前。
	var contradiction_root := "user://verify_order_conflict"
	_rm_rf(contradiction_root)
	DirAccess.make_dir_recursive_absolute(contradiction_root)
	var muddled := _make_pack("muddled", {"id": "acme.muddled", "save_impact": "none",
		"load_after": ["acme.other"], "load_before": ["acme.other"]}, contradiction_root)
	_make_pck_text(muddled.path_join("pack.pck"), "res://verify_muddled.txt", "1")
	var other := _make_pack("other", {"id": "acme.other", "save_impact": "none"}, contradiction_root)
	_make_pck_text(other.path_join("pack.pck"), "res://verify_other.txt", "1")
	_ok("order/自相矛盾要报错",
		_has_code(Loader.load_all([contradiction_root]).issues, "E_ORDER_CONFLICT", "acme.muddled"),
		"true")
	_rm_rf(contradiction_root)

	# 软约束成环：只是顺序偏好实现不了，不该把包全拦下。
	var cycle_root := "user://verify_soft_cycle"
	_rm_rf(cycle_root)
	DirAccess.make_dir_recursive_absolute(cycle_root)
	var one := _make_pack("one", {"id": "acme.one", "save_impact": "none",
		"load_after": ["acme.two"]}, cycle_root)
	_make_pck_text(one.path_join("pack.pck"), "res://verify_cycle_one.txt", "1")
	var two := _make_pack("two", {"id": "acme.two", "save_impact": "none",
		"load_after": ["acme.one"]}, cycle_root)
	_make_pck_text(two.path_join("pack.pck"), "res://verify_cycle_two.txt", "1")
	var cycled := Loader.load_all([cycle_root])
	_ok("order/软约束成环只警告", str(_count_code(cycled.issues, "E_DEP_CYCLE")), "0")
	_ok("order/软约束成环仍全部挂载", str(cycled.mounted.size()), "2")
	_ok("order/软约束成环给出提示", str(_count_code(cycled.issues, "W_SOFT_CYCLE")), "1")
	_rm_rf(cycle_root)


## 关掉一个包（而不是删目录）：自己不挂，依赖它的也不能挂。
func _test_disabled() -> void:
	var root := "user://verify_disabled_mods"
	_rm_rf(root)
	DirAccess.make_dir_recursive_absolute(root)
	var base := _make_pack("base", {"id": "acme.base", "save_impact": "none"}, root)
	_make_pck_text(base.path_join("pack.pck"), "res://verify_disabled_base.txt", "1")
	var child := _make_pack("child", {"id": "acme.child", "requires": ["acme.base"]}, root)
	_make_pck_text(child.path_join("pack.pck"), "res://verify_disabled_child.txt", "1")

	var report := Loader.load_all([root], {"disabled": ["acme.base"]})
	_ok("disabled/关掉的包不挂载", str(report.mounted.has("acme.base")), "false")
	_ok("disabled/给出关闭提示", str(_count_code(report.issues, "W_PACK_DISABLED")), "1")
	_ok("disabled/依赖它的也不能挂", str(report.mounted.has("acme.child")), "false")
	_ok("disabled/原因是依赖被关",
		_has_code(report.issues, "E_DEP_DISABLED", "acme.child"), "true")
	_rm_rf(root)


## 脚本入口：挂载后才能解析，所以路径校验在前、实例化在后。
func _test_entry_scripts() -> void:
	var root := "user://verify_script_mods"
	_rm_rf(root)
	DirAccess.make_dir_recursive_absolute(root)
	var dir := _make_pack("scripted", {"id": "acme.scripted",
		"entry": "res://mod_scripts/acme.scripted/main.gd"}, root)
	_make_pck_text(dir.path_join("pack.pck"),
		"res://mod_scripts/acme.scripted/main.gd",
		"extends RefCounted\nvar loaded := false\nvar got_id := \"\"\n" +
		"func on_mod_load(ctx: Dictionary) -> void:\n\tloaded = true\n" +
		"\tgot_id = str(ctx.get(\"id\", \"\"))\n")
	var report := Loader.load_all([root])
	var scripts: Array = report.scripts if report.has("scripts") else []
	_ok("entry/实例化并挂上", str(scripts.size()), "1")
	if scripts.size() == 1:
		_ok("entry/on_mod_load 被调用", str(scripts[0].get("loaded")), "true")
		_ok("entry/ctx 带包 id", str(scripts[0].get("got_id")), "acme.scripted")
	_ok("entry/脚本包给信任提示", str(_count_code(report.issues, "W_SCRIPT_TRUST")), "1")
	_rm_rf(root)

	# 契约不符：缺 on_mod_load
	DirAccess.make_dir_recursive_absolute(root)
	var bad := _make_pack("badscript", {"id": "acme.badscript",
		"entry": "res://mod_scripts/acme.badscript/main.gd"}, root)
	_make_pck_text(bad.path_join("pack.pck"),
		"res://mod_scripts/acme.badscript/main.gd",
		"extends RefCounted\nvar x := 1\n")
	_ok("entry/缺契约要报错",
		_has_code(Loader.load_all([root]).issues, "E_ENTRY_CONTRACT", "acme.badscript"), "true")
	_rm_rf(root)

	# 清单声明了 entry，但 pck 里没打进去
	DirAccess.make_dir_recursive_absolute(root)
	var ghost := _make_pack("ghostentry", {"id": "acme.ghostentry",
		"entry": "res://mod_scripts/acme.ghostentry/main.gd"}, root)
	_make_pck_text(ghost.path_join("pack.pck"), "res://verify_ghost.txt", "1")
	_ok("entry/包内缺失要报错",
		_has_code(Loader.load_all([root]).issues, "E_ENTRY_MISSING", "acme.ghostentry"), "true")
	_rm_rf(root)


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
		"requires": [],
		"optional": [],
		"load_after": [],
		"load_before": [],
		"incompatibilities": [],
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


func _warn_codes(issues: Array) -> String:
	var parts: Array = []
	for issue in issues:
		if str(issue.get("severity", "error")) != "warning":
			continue
		parts.append(str(issue.get("code", "")))
	parts.sort()
	return ",".join(PackedStringArray(parts))


func _count_code(issues: Array, code: String) -> int:
	var count := 0
	for issue in issues:
		if str(issue.get("code", "")) == code:
			count += 1
	return count


func _ok(label: String, got, want) -> void:
	_total += 1
	if str(got) == str(want):
		print("[ok]   %s" % label)
	else:
		_fail += 1
		printerr("[FAIL] %s  期望 %s，实际 %s" % [label, str(want), str(got)])
