## 作者侧打包工具：把 mod 源码目录打成加载器认识的 `pack.pck`。
##
## 源码目录结构（`data/` 与 `assets/` 会按原路径进入 pck）：
##     my_mod/
##       manifest.json          作者手写；files / entry 由本工具回填
##       data/goods/coffee.tres  -> res://data/goods/coffee.tres
##       assets/ui/coffee.png    -> res://assets/ui/coffee.png
##
## 产物：
##     <out>/manifest.json      已回填 files=[{path:"pack.pck", sha256:...}]
##     <out>/pack.pck
##
## 为什么内容要落在 res://data/*：游戏的目录扫描是写死路径的，模组必须与基础内容
## 同路径才能被现有 EconomyCatalog / Effect / Technology 编译器看到。
##
## 用法：
##     godot --headless --path <project> --script res://tools/pack_mod.gd \
##         -- --src=res://mod_src/my_mod --out=user://mods/my_mod
##
## 退出码：0 成功；1 失败（清单缺失 / 没有可打包内容 / pck 写入失败）。
extends SceneTree

const MANIFEST := "manifest.json"
const PACK := "pack.pck"
## 只有这些顶层目录会进包，避免把 .git / 草稿打进去。
const INCLUDE := ["data", "assets", "locale"]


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

	var manifest_path := src.path_join(MANIFEST)
	if not FileAccess.file_exists(manifest_path):
		printerr("[pack-mod] 找不到清单：", manifest_path)
		quit(1)
		return

	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(manifest_path)) != OK or not (json.data is Dictionary):
		printerr("[pack-mod] 清单解析失败：", manifest_path)
		quit(1)
		return
	var manifest: Dictionary = (json.data as Dictionary).duplicate(true)

	var pack_id := str(manifest.get("id", ""))
	if pack_id.is_empty():
		printerr("[pack-mod] 清单缺少 id")
		quit(1)
		return

	DirAccess.make_dir_recursive_absolute(out)
	var pck_path := out.path_join(PACK)
	if FileAccess.file_exists(pck_path):
		DirAccess.remove_absolute(pck_path)

	var files := _collect(src)
	if files.is_empty():
		printerr("[pack-mod] %s 下没有可打包的内容（期望 %s 之一）" % [src, str(INCLUDE)])
		quit(1)
		return

	var packer := PCKPacker.new()
	if packer.pck_start(pck_path, 32) != OK:
		printerr("[pack-mod] pck_start 失败：", pck_path)
		quit(1)
		return

	var added := 0
	for relative in files:
		var target := "res://" + relative
		var err := packer.add_file(target, ProjectSettings.globalize_path(src.path_join(relative)))
		if err != OK:
			printerr("[pack-mod] add_file 失败：", relative, " err=", err)
			quit(1)
			return
		added += 1

	if packer.flush() != OK:
		printerr("[pack-mod] flush 失败：", pck_path)
		quit(1)
		return

	# 回填清单：加载器只认 pack.pck 的哈希，不认源码文件的哈希。
	var sha := FileAccess.get_sha256(pck_path)
	manifest["files"] = [{"path": PACK, "sha256": sha}]
	manifest.erase("entry")   # 数据包不含可执行入口
	var out_manifest := out.path_join(MANIFEST)
	var f := FileAccess.open(out_manifest, FileAccess.WRITE)
	f.store_string(JSON.stringify(manifest, "  ", false) + "\n")
	f.close()

	print("[pack-mod] %s -> %s" % [pack_id, out])
	print("[pack-mod] 文件 %d 个，pck %d bytes，sha256 %s" % [
		added, FileAccess.get_file_as_bytes(pck_path).size(), sha])
	quit(0)


## 递归列出 include 目录下的所有文件（相对 src 的路径，用 / 分隔）。
func _collect(src: String) -> PackedStringArray:
	var out := PackedStringArray()
	for top in INCLUDE:
		var dir := src.path_join(top)
		if DirAccess.dir_exists_absolute(dir):
			_walk(dir, top, out)
	out.sort()
	return out


func _walk(dir: String, prefix: String, out: PackedStringArray) -> void:
	var da := DirAccess.open(dir)
	if da == null:
		return
	for file_name in da.get_files():
		if file_name.ends_with(".uid") or file_name.ends_with(".import"):
			continue
		out.append(prefix.path_join(file_name))
	for sub in da.get_directories():
		_walk(dir.path_join(sub), prefix.path_join(sub), out)
