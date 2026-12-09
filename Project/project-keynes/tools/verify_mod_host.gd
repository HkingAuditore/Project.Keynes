## 自检：autoload 入口 `mod_host.gd` 的装载行为。
##
##   godot --headless --path <project> --script res://tools/verify_mod_host.gd
##
## 自己造包并把扫描根指到临时目录，不碰玩家真实的 mods 目录。
## 退出码：0 = 通过，1 = 失败。
extends SceneTree

const Host = preload("res://scripts/mod/mod_host.gd")
const Loader = preload("res://scripts/mod/mod_loader.gd")
const Settings = preload("res://scripts/mod/mod_settings.gd")

const ROOT := "user://verify_host_mods"
const CFG := "user://verify_host_mods.cfg"

var _fail := 0
var _total := 0


func _initialize() -> void:
	# 自检写到临时设置文件，不碰玩家真实的 mods.cfg。
	Settings.config_path = CFG
	_rm_rf(ROOT)
	DirAccess.make_dir_recursive_absolute(ROOT)

	# 一个纯展示包 + 一个改模拟的包：用来验证 needs_catalog_rebuild 的口径。
	_make_pack("skin", "acme.skin", "none")
	_make_pack("sim", "acme.sim", "additive")
	Host.roots_override = [ROOT]

	var host = Host.new()
	var report: Dictionary = host.load_mods()
	_ok("返回报告", str(report.has("mounted") and report.has("issues")), "true")
	_ok("两个包都挂上", str(int(report.get("mounted", []).size())), "2")
	_ok("needs_catalog_rebuild 与包类型一致",
		str(host.needs_catalog_rebuild()), str(_expect_rebuild(report)))
	_ok("loaded_ids 与报告一致",
		str(host.loaded_ids().size()), str(int(report.get("mounted", []).size())))
	_ok("报告带包名", str(str(report.get("names", {}).get("acme.sim", ""))), "模拟包")

	# 重复调用必须幂等：挂载不可逆，重复挂同一份 pck 会报错。
	var again: Dictionary = host.load_mods()
	_ok("重复调用幂等", str(again.size()), str(report.size()))
	_ok("重复调用挂载数不变",
		str(again.get("mounted", []).size()), str(report.get("mounted", []).size()))

	# 关掉一个包：重启后（等价于新建 host）它不该再挂上。
	_ok("写设置成功", str(host.set_disabled("acme.sim", true)), "true")
	var fresh = Host.new()
	var after: Dictionary = fresh.load_mods()
	_ok("关掉的包不再挂载", str(after.get("mounted", []).has("acme.sim")), "false")
	_ok("关掉的包在报告里有说明",
		str(_has_code(fresh.issues(), "W_PACK_DISABLED", "acme.sim")), "true")
	_ok("重启后重建判断随之变化", str(fresh.needs_catalog_rebuild()), "false")
	fresh.free()
	host.set_disabled("acme.sim", false)

	host.free()
	Host.roots_override = []
	_rm_rf(ROOT)
	if FileAccess.file_exists(CFG):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))
	Settings.config_path = "user://mods.cfg"
	print("\n%d / %d 通过" % [_total - _fail, _total])
	quit(1 if _fail > 0 else 0)


func _expect_rebuild(report: Dictionary) -> String:
	# 装载器已经把「是否改模拟」算进报告；这里只验证 host 原样透传。
	return str(report.get("needs_catalog_rebuild", false))


func _make_pack(name: String, pid: String, impact: String) -> void:
	var dir := ROOT.path_join(name)
	DirAccess.make_dir_recursive_absolute(dir)
	var manifest := {
		"schema": 1, "id": pid, "name": "模拟包" if impact != "none" else "展示包",
		"version": "1.0.0", "content_version": 1,
		"game": {"min": "0.0.1", "max": "9.9.x"}, "api": 1,
		"save_impact": impact, "requires": [], "optional": [],
		"load_after": [], "load_before": [], "incompatibilities": [], "files": [],
	}
	var f := FileAccess.open(dir.path_join("manifest.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(manifest))
	f.close()

	var tmp := "user://__verify_host.txt"
	var t := FileAccess.open(tmp, FileAccess.WRITE)
	t.store_string("verify\n")
	t.close()
	var packer := PCKPacker.new()
	packer.pck_start(dir.path_join("pack.pck"), 32)
	packer.add_file("res://verify_host_%s.txt" % name, ProjectSettings.globalize_path(tmp))
	packer.flush()
	DirAccess.remove_absolute(tmp)


func _has_code(issues: Array, code: String, where_part: String) -> bool:
	for issue in issues:
		if str(issue.get("code", "")) == code and str(issue.get("where", "")).find(where_part) >= 0:
			return true
	return false


func _rm_rf(path: String) -> void:
	var da := DirAccess.open(path)
	if da == null:
		return
	for sub in da.get_directories():
		_rm_rf(path.path_join(sub))
	for file_name in da.get_files():
		DirAccess.remove_absolute(path.path_join(file_name))
	DirAccess.remove_absolute(path)


func _ok(label: String, got, want) -> void:
	_total += 1
	if str(got) == str(want):
		print("[ok]   %s" % label)
	else:
		_fail += 1
		printerr("[FAIL] %s  期望 %s，实际 %s" % [label, str(want), str(got)])
