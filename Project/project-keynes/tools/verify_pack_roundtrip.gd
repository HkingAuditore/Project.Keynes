## 端到端自检：打包 → 校验 → 挂载 → 内容可见。
##
## 先跑打包：
##   godot --headless --path <project> --script res://tools/pack_mod.gd \
##       -- --src=user://mod_src/acme.more --out=user://mods/acme.more
## 再跑本脚本：
##   godot --headless --path <project> --script res://tools/verify_pack_roundtrip.gd
##
## 退出码：0 = 全通过，1 = 有失败，2 = 没找到打包产物。
extends SceneTree

const Loader = preload("res://scripts/mod/mod_loader.gd")

const ROOT := "user://mods"
const PACK_ID := "acme.more"
const CONTENT := "res://data/goods/coffee_probe.tres"

var _fail := 0
var _total := 0


func _initialize() -> void:
	var dir := ROOT.path_join(PACK_ID)
	if not FileAccess.file_exists(dir.path_join("pack.pck")):
		printerr("[verify-pack] 没有产物，先跑 pack_mod.gd：", dir)
		quit(2)
		return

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

	print("\n%d / %d 通过" % [_total - _fail, _total])
	quit(1 if _fail > 0 else 0)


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
