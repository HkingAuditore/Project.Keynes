## 打包器：把作者源码目录打成装载器认识的 `pack.pck` + 回填好的 `manifest.json`。
##
## 独立成类是为了让 CLI（`tools/pack_mod.gd`）和自检（`tools/verify_pack_roundtrip.gd`）
## 用同一套路径规则——两处各写一遍，迟早会漂移。
##
## 路径规则：
##     data/ assets/ locale/   -> 同名 res:// 路径（必须与基础内容同路径才能被编译器看到）
##     scripts/                -> res://mod_scripts/<包id>/（带前缀，避免覆盖游戏自身脚本）
##     config.json             -> res://mod_config/<包id>/defaults.json
extends RefCounted

const MANIFEST := "manifest.json"
const PACK := "pack.pck"
const INCLUDE := ["data", "assets", "locale"]


## 返回 {ok: bool, error: String, pack_id, files: int, bytes: int, sha256: String, entry: String}
static func pack(src: String, out: String) -> Dictionary:
	var manifest_path := src.path_join(MANIFEST)
	if not FileAccess.file_exists(manifest_path):
		return _fail("找不到清单：%s" % manifest_path)

	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(manifest_path)) != OK \
			or not (json.data is Dictionary):
		return _fail("清单解析失败：%s" % manifest_path)
	var manifest: Dictionary = (json.data as Dictionary).duplicate(true)

	var pack_id := str(manifest.get("id", ""))
	if pack_id.is_empty():
		return _fail("清单缺少 id")

	var files := collect(src, pack_id)
	if files.is_empty():
		return _fail("%s 下没有可打包的内容（期望 %s / scripts / config.json 之一）" % [
			src, str(INCLUDE)])

	DirAccess.make_dir_recursive_absolute(out)
	var pck_path := out.path_join(PACK)
	if FileAccess.file_exists(pck_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(pck_path))

	var packer := PCKPacker.new()
	if packer.pck_start(pck_path, 32) != OK:
		return _fail("pck_start 失败：%s" % pck_path)
	for item in files:
		var err := packer.add_file(str(item.target),
			ProjectSettings.globalize_path(src.path_join(str(item.rel))))
		if err != OK:
			return _fail("add_file 失败：%s err=%d" % [item.rel, err])
	if packer.flush() != OK:
		return _fail("flush 失败：%s" % pck_path)

	# 有 scripts/main.gd 就自动接上入口；作者显式写了 entry 则以清单为准。
	var entry := str(manifest.get("entry", ""))
	var has_scripts := DirAccess.dir_exists_absolute(src.path_join("scripts"))
	if entry.is_empty() and FileAccess.file_exists(src.path_join("scripts/main.gd")):
		entry = "res://mod_scripts/%s/main.gd" % pack_id
		manifest["entry"] = entry

	var sha := FileAccess.get_sha256(pck_path)
	manifest["files"] = [{"path": PACK, "sha256": sha}]
	var f := FileAccess.open(out.path_join(MANIFEST), FileAccess.WRITE)
	if f == null:
		return _fail("写不了清单：%s" % out.path_join(MANIFEST))
	f.store_string(JSON.stringify(manifest, "  ", false) + "\n")
	f.close()

	return {
		"ok": true,
		"error": "",
		"pack_id": pack_id,
		"files": files.size(),
		"bytes": FileAccess.get_file_as_bytes(pck_path).size(),
		"sha256": sha,
		"entry": entry,
		"has_unused_scripts": has_scripts and entry.is_empty(),
	}


## [{"rel": 源相对路径, "target": pck 内 res:// 路径}]
static func collect(src: String, pack_id: String) -> Array:
	var out: Array = []
	for top in INCLUDE:
		var dir := src.path_join(top)
		if DirAccess.dir_exists_absolute(dir):
			_walk(dir, top, "res://" + top, out)
	var scripts := src.path_join("scripts")
	if DirAccess.dir_exists_absolute(scripts):
		_walk(scripts, "scripts", "res://mod_scripts/%s" % pack_id, out)
	if FileAccess.file_exists(src.path_join("config.json")):
		out.append({"rel": "config.json",
			"target": "res://mod_config/%s/defaults.json" % pack_id})
	out.sort_custom(func(a, b): return str(a.target) < str(b.target))
	return out


static func _walk(dir: String, prefix: String, target_prefix: String, out: Array) -> void:
	var da := DirAccess.open(dir)
	if da == null:
		return
	for file_name in da.get_files():
		# .uid / .import 是编辑器产物，不进包。
		if file_name.ends_with(".uid") or file_name.ends_with(".import"):
			continue
		out.append({
			"rel": prefix.path_join(file_name),
			"target": target_prefix.path_join(file_name),
		})
	for sub in da.get_directories():
		_walk(dir.path_join(sub), prefix.path_join(sub), target_prefix.path_join(sub), out)


static func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message, "pack_id": "", "files": 0,
		"bytes": 0, "sha256": "", "entry": "", "has_unused_scripts": false}
