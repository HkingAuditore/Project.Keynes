## 端到端自检：打包 → 校验 → 挂载 → 内容可见 → 脚本入口 → 配置落地。
##
## 自己造源码目录、自己打包，不依赖任何手工准备：
##   godot --headless --path <project> --script res://tools/verify_pack_roundtrip.gd
##
## 退出码：0 = 全通过，1 = 有失败。
extends SceneTree

const Loader = preload("res://scripts/mod/mod_loader.gd")
const Packer = preload("res://scripts/mod/mod_packer.gd")
const Settings = preload("res://scripts/mod/mod_settings.gd")

const SRC := "user://verify_pack_src"
const ROOT := "user://verify_pack_mods"
const PACK_ID := "acme.probe"
const CONTENT := "res://data/goods/verify_probe.tres"
const SCRIPT := "res://mod_scripts/acme.probe/main.gd"

var _fail := 0
var _total := 0


func _initialize() -> void:
	_clean()
	DirAccess.make_dir_recursive_absolute(ROOT)
	_make_source()

	var packed: Dictionary = Packer.pack(SRC.path_join(PACK_ID), ROOT.path_join(PACK_ID))
	_ok("打包成功", str(packed.get("ok", false)), "true")
	if not bool(packed.get("ok", false)):
		printerr("[verify-pack] ", packed.get("error", ""))
		_finish()
		return
	_ok("自动接上脚本入口", str(packed.get("entry", "")), SCRIPT)
	_ok("打包文件数（内容 + 脚本 + 配置）", str(int(packed.get("files", 0))), "3")

	var dir := ROOT.path_join(PACK_ID)
	var entries := Loader.scan([ROOT])
	var entry := {}
	for e in entries:
		if str(e.dir).get_file() == PACK_ID:
			entry = e
			break
	_ok("清单被读到", str(not entry.is_empty()), "true")

	var issues := Loader.validate_manifest(entry.manifest, dir.path_join("manifest.json"))
	_ok("清单无 error", _codes(issues), "")
	_ok("pck 哈希吻合", _codes(Loader.validate_files(dir, entry.manifest)), "")

	var report := Loader.load_all([ROOT])
	_ok("挂载成功", str(report.mounted.has(PACK_ID)), "true")
	_ok("改模拟 → 要求重建目录", str(report.needs_catalog_rebuild), "true")
	_ok("内容进入 res://", str(FileAccess.file_exists(CONTENT)), "true")

	var res := ResourceLoader.load(CONTENT) if ResourceLoader.exists(CONTENT) else null
	_ok("内容可被 ResourceLoader 解析", str(res != null), "true")

	# 脚本入口：清单里的 entry 指向 res://mod_scripts/<id>/main.gd，挂载后应被实例化。
	var scripts: Array = report.scripts if report.has("scripts") else []
	_ok("脚本入口被实例化", str(scripts.size()), "1")
	if scripts.size() == 1:
		_ok("on_mod_load 收到包 id", str(scripts[0].get("got_id")), PACK_ID)

	# 配置：包内 config.json 应落到 user://mod_config/<id>.json 并可读。
	var cfg_path := "user://mod_config/%s.json" % PACK_ID
	_ok("默认配置落地", str(FileAccess.file_exists(cfg_path)), "true")
	var cfg: Dictionary = Loader.read_config(PACK_ID)
	_ok("配置可读", str(cfg.get("speed", 0.0)), "1.5")

	_finish()


func _make_source() -> void:
	var dir := SRC.path_join(PACK_ID)
	DirAccess.make_dir_recursive_absolute(dir.path_join("data/goods"))
	DirAccess.make_dir_recursive_absolute(dir.path_join("scripts"))

	var manifest := {
		"schema": 1, "id": PACK_ID, "name": "打包自检", "version": "1.0.0",
		"content_version": 1, "game": {"min": "0.0.1", "max": "9.9.x"},
		"api": 1, "save_impact": "additive", "requires": [], "optional": [],
		"load_after": [], "load_before": [], "incompatibilities": [], "files": [],
	}
	_write(dir.path_join("manifest.json"), JSON.stringify(manifest, "  ", false) + "\n")
	_write(dir.path_join("data/goods/verify_probe.tres"),
		'[gd_resource type="Resource" format=3]\n\n[resource]\n')
	_write(dir.path_join("scripts/main.gd"),
		"extends RefCounted\nvar got_id := \"\"\n" +
		"func on_mod_load(ctx: Dictionary) -> void:\n\tgot_id = str(ctx.get(\"id\", \"\"))\n")
	_write(dir.path_join("config.json"), '{"speed": 1.5}\n')


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _clean() -> void:
	for path in [SRC, ROOT]:
		_rm_rf(path)
	for leftover in ["user://mod_config/%s.json" % PACK_ID]:
		if FileAccess.file_exists(leftover):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(leftover))


func _rm_rf(path: String) -> void:
	var da := DirAccess.open(path)
	if da == null:
		return
	for sub in da.get_directories():
		_rm_rf(path.path_join(sub))
	for file_name in da.get_files():
		DirAccess.remove_absolute(path.path_join(file_name))
	DirAccess.remove_absolute(path)


func _codes(issues: Array) -> String:
	var parts: Array = []
	for issue in issues:
		if str(issue.get("severity", "error")) != "error":
			continue
		parts.append(str(issue.get("code", "")))
	parts.sort()
	return ",".join(PackedStringArray(parts))


func _finish() -> void:
	_clean()
	print("\n%d / %d 通过" % [_total - _fail, _total])
	quit(1 if _fail > 0 else 0)


func _ok(label: String, got, want) -> void:
	_total += 1
	if str(got) == str(want):
		print("[ok]   %s" % label)
	else:
		_fail += 1
		printerr("[FAIL] %s  期望 %s，实际 %s" % [label, str(want), str(got)])
