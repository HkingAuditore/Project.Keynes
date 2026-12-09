extends Node
## 内容包装载入口（autoload）：启动时扫描 mods 目录并挂载。
##
## 只负责"让包进来"这一件事：扫描、校验、排序、挂载都在 `scripts/mod/mod_loader.gd`。
## 它不参与模拟、不读存档、不改任何域的状态；删掉这条 autoload，游戏行为回到原样。
##
## 关闭方式：删除 `project.godot` 的 `[autoload]` 里 `ModHost` 这一行，或清空 mods 目录。

const Loader = preload("res://scripts/mod/mod_loader.gd")

## 按优先级扫描：越靠前优先级越高。`user://` 在前，加载器会让它后挂载，
## 从而覆盖随包分发的 `res://mods`；同 id 也保留 `user://` 版本。
const ROOTS := ["user://mods", "res://mods"]

var _report: Dictionary = {}
var _mounted: PackedStringArray = PackedStringArray()
var _loaded := false


func _ready() -> void:
	load_mods()


## 扫描并挂载。重复调用只生效一次（挂载不可逆，重复挂同一份 pck 会报错）。
func load_mods() -> Dictionary:
	if _loaded:
		return _report
	_loaded = true

	if OS.has_feature("web"):
		# 浏览器里没有可写的 user://，也没有本地文件系统；Web 版不支持内容包。
		_report = _empty_report()
		return _report

	var roots: Array = []
	for root in ROOTS:
		if DirAccess.dir_exists_absolute(root):
			roots.append(root)
	if roots.is_empty():
		_report = _empty_report()
		return _report

	_report = Loader.load_all(roots)
	_mounted = PackedStringArray(_report.get("mounted", []))

	for issue in _report.get("issues", []):
		var line := "%s %s: %s" % [
			str(issue.get("code", "")), str(issue.get("where", "")), str(issue.get("message", ""))]
		if str(issue.get("severity", "error")) == "error":
			push_error("[mod] " + line)
		else:
			push_warning("[mod] " + line)

	print("[mod] 挂载 %d 个内容包%s；需要重建目录：%s" % [
		_mounted.size(),
		("（%s）" % ", ".join(_mounted)) if not _mounted.is_empty() else "",
		"是" if needs_catalog_rebuild() else "否"])

	if needs_catalog_rebuild():
		_disable_prebaked_catalogs()
	return _report


## 改了模拟内容的包会让预烘快照过期。把开关写在缓存自己身上，而不是逐个调用点判断：
## `prepare()` 有多个调用方（会话启动、地图生成），漏掉任何一处都会静默复用旧目录。
## 用 load 而不是 preload，是为了让这一层可以单独关掉——缓存不存在时模组仍能挂载。
func _disable_prebaked_catalogs() -> void:
	var cache := load("res://scripts/game/loading_catalog_cache.gd")
	if cache == null:
		push_warning("[mod] 找不到预烘快照缓存，跳过停用步骤")
		return
	cache.invalidate()
	cache.bypass_prebake = true
	push_warning("[mod] 已停用预烘快照，本次启动改由源编译器构建目录（新开游戏多 4–5 秒）")


## 最近一次装载报告，供设置页 / 诊断使用。
func report() -> Dictionary:
	return _report.duplicate(true)


func mod_count() -> int:
	return _mounted.size()


func loaded_ids() -> PackedStringArray:
	return _mounted.duplicate()


## 挂载了会影响模拟的内容包时为真：调用方必须跳过预烘快照，改为现场编译目录。
## 见 `LoadingCatalogCache.prepare()` 的调用点与 `docs/modding.md` 的说明。
func needs_catalog_rebuild() -> bool:
	return bool(_report.get("needs_catalog_rebuild", false))


func _empty_report() -> Dictionary:
	return {
		"order": [],
		"mounted": [],
		"issues": [],
		"errors": 0,
		"needs_catalog_rebuild": false,
	}
