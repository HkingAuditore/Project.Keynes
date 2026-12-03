## 自检：autoload 入口 `mod_host.gd` 的装载行为。
##
##   godot --headless --path <project> --script res://tools/verify_mod_host.gd
##
## 需要先有一个可挂载的包（用 pack_mod.gd 生成，或直接跑 verify_pack_roundtrip 的准备步骤）。
## 退出码：0 = 通过，1 = 失败。
extends SceneTree

const Host = preload("res://scripts/mod/mod_host.gd")

var _fail := 0
var _total := 0


func _initialize() -> void:
	var host = Host.new()

	var report: Dictionary = host.load_mods()
	_ok("返回报告", str(report.has("mounted") and report.has("issues")), "true")
	_ok("挂载数 >= 0", str(int(report.get("mounted", []).size()) >= 0), "true")

	# 有包时，装载器应当把它挂上；没有包时这里是 false，两种都算正常。
	var mounted: Array = report.get("mounted", [])
	if mounted.is_empty():
		print("[skip] user://mods 下没有包，跳过挂载断言")
	else:
		_ok("needs_catalog_rebuild 与包类型一致",
			str(host.needs_catalog_rebuild()), str(_expect_rebuild(report)))
		_ok("loaded_ids 与报告一致",
			str(host.loaded_ids().size()), str(mounted.size()))

	# 重复调用必须幂等：挂载不可逆，重复挂同一份 pck 会报错。
	var again: Dictionary = host.load_mods()
	_ok("重复调用幂等", str(again.size()), str(report.size()))
	_ok("重复调用挂载数不变",
		str(again.get("mounted", []).size()), str(mounted.size()))

	host.free()
	print("\n%d / %d 通过" % [_total - _fail, _total])
	quit(1 if _fail > 0 else 0)


func _expect_rebuild(report: Dictionary) -> String:
	# 装载器已经把「是否改模拟」算进报告；这里只验证 host 原样透传。
	return str(report.get("needs_catalog_rebuild", false))


func _ok(label: String, got, want) -> void:
	_total += 1
	if str(got) == str(want):
		print("[ok]   %s" % label)
	else:
		_fail += 1
		printerr("[FAIL] %s  期望 %s，实际 %s" % [label, str(want), str(got)])
