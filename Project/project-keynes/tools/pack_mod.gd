## 作者侧打包工具（命令行壳）：真正的打包逻辑在 `scripts/mod/mod_packer.gd`。
##
## 源码目录结构：
##     my_mod/
##       manifest.json          作者手写；files 由本工具回填
##       data/goods/coffee.tres  -> res://data/goods/coffee.tres
##       assets/ui/coffee.png    -> res://assets/ui/coffee.png
##       locale/zh.csv           -> res://locale/zh.csv
##       scripts/main.gd         -> res://mod_scripts/<包id>/main.gd（脚本入口）
##       config.json             -> res://mod_config/<包id>/defaults.json（默认配置）
##
## 用法：
##     godot --headless --path <project> --script res://tools/pack_mod.gd \
##         -- --src=res://mod_src/my_mod --out=user://mods/my_mod
##
## 退出码：0 成功；1 失败（清单缺失 / 没有可打包内容 / pck 写入失败）。
extends SceneTree

const Packer = preload("res://scripts/mod/mod_packer.gd")


func _initialize() -> void:
	var src := ""
	var out := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--src="):
			src = arg.substr("--src=".length())
		elif arg.begins_with("--out="):
			out = arg.substr("--out=".length())

	if src.is_empty() or out.is_empty():
		printerr("[pack-mod] 用法：-- --src=<dir> --out=<dir>")
		quit(1)
		return

	var result := Packer.pack(src, out)
	if not bool(result.get("ok", false)):
		printerr("[pack-mod] ", result.get("error", "打包失败"))
		quit(1)
		return

	print("[pack-mod] %s -> %s" % [result.pack_id, out])
	print("[pack-mod] 文件 %d 个，pck %d bytes，sha256 %s%s" % [
		result.files, result.bytes, result.sha256,
		("，脚本入口 " + str(result.entry)) if not str(result.entry).is_empty() else ""])
	if bool(result.get("has_unused_scripts", false)):
		printerr("[pack-mod] 警告：有 scripts/ 但没有 scripts/main.gd，本次不会设置 entry")
	quit(0)
