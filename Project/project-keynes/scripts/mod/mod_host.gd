extends Node
## 内容包装载入口（autoload）：启动时扫描 mods 目录并挂载。
##
## 只负责"让包进来"这一件事：扫描、校验、排序、挂载都在 `scripts/mod/mod_loader.gd`，
## 玩家侧的开关与顺序在 `scripts/mod/mod_settings.gd`。
## 它不参与模拟、不读存档、不改任何域的状态；删掉这条 autoload，游戏行为回到原样。
##
## 关闭方式：删除 `project.godot` 的 `[autoload]` 里 `ModHost` 这一行，或清空 mods 目录。

const Loader = preload("res://scripts/mod/mod_loader.gd")
const Settings = preload("res://scripts/mod/mod_settings.gd")

## 按优先级扫描：越靠前优先级越高。`user://` 在前，加载器会让它后挂载，
## 从而覆盖随包分发的 `res://mods`；同 id 也保留 `user://` 版本。
const ROOTS := ["user://mods", "res://mods"]

## 自检可以把扫描根指到临时目录，不去动玩家真实的 mods 目录。
static var roots_override: Array = []

## 装载报告落盘位置。导出成游戏后没有控制台可看，作者与玩家只能靠这份文件。
const LOG_PATH := "user://mods.log"
## 超过这个大小就轮转成 mods.log.1，避免反复启动把磁盘写满。
const LOG_MAX_BYTES := 256 * 1024

var _report: Dictionary = {}
var _mounted: PackedStringArray = PackedStringArray()
var _scripts: Array = []
var _settings: Dictionary = {"disabled": [], "order": []}
var _loaded := false


func _ready() -> void:
	load_mods()
	# 脚本包的 ready 放到下一帧：此时其它 autoload 已经就绪，
	# 且所有包都已挂载完，脚本里访问别的内容包不会踩空。
	if not _scripts.is_empty():
		call_deferred("_notify_ready")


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
	for root in (roots_override if not roots_override.is_empty() else ROOTS):
		if DirAccess.dir_exists_absolute(root):
			roots.append(root)

	_settings = Settings.load_settings()
	_report = Loader.load_all(roots, {
		"disabled": _settings.get("disabled", []),
		"order": _settings.get("order", []),
		"host": self,
	})
	_mounted = PackedStringArray(_report.get("mounted", []))
	_scripts = _report.get("scripts", [])

	for issue in _report.get("issues", []):
		var line := "%s %s: %s" % [
			str(issue.get("code", "")), str(issue.get("where", "")), str(issue.get("message", ""))]
		if str(issue.get("severity", "error")) == "error":
			push_error("[mod] " + line)
		else:
			push_warning("[mod] " + line)

	print("[mod] 挂载 %d 个内容包%s；需要重建目录：%s" % [
		_mounted.size(), _mounted_summary(), "是" if needs_catalog_rebuild() else "否"])
	_write_log(roots)

	if needs_catalog_rebuild():
		_disable_prebaked_catalogs()
	return _report


func _notify_ready() -> void:
	for script in _scripts:
		if is_instance_valid(script) and script.has_method("on_mod_ready"):
			script.call("on_mod_ready")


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


# ---------------------------------------------------------------- 玩家侧设置

func settings() -> Dictionary:
	return _settings.duplicate(true)


## 改设置后需要重启才生效：pck 只能挂、不能卸，这是引擎限制，不是省事。
## 返回是否写盘成功；调用方负责提示用户重启。
func set_disabled(pid: String, disabled: bool) -> bool:
	_settings = Settings.with_disabled(_settings, pid, disabled)
	return Settings.save_settings(_settings)


func move_in_order(pid: String, delta: int) -> bool:
	var known: Array = []
	for key in _report.get("order", []):
		known.append(str(key))
	for key in _report.get("mounted", []):
		if not known.has(str(key)):
			known.append(str(key))
	_settings = Settings.with_moved(_settings, pid, delta, known)
	return Settings.save_settings(_settings)


func save_settings() -> bool:
	return Settings.save_settings(_settings)


# ---------------------------------------------------------------- 给脚本包的 API

## 包自己的配置（默认值 + 用户覆盖）。没有配置文件的包返回空字典。
func mod_config(pid: String) -> Dictionary:
	return Loader.read_config(pid)


## 指定的包这次是否真的挂上了。脚本之间互相探测用这个，别去猜。
func is_loaded(pid: String) -> bool:
	return _mounted.has(pid)


## 本次装载的问题列表（含 warning）。做诊断面板/反馈按钮时直接取。
func issues() -> Array:
	return _report.get("issues", []).duplicate(true)


func log_path() -> String:
	return ProjectSettings.globalize_path(LOG_PATH)


# ---------------------------------------------------------------- 装载报告落盘

## 把这一轮装载的完整结果追加到 user://mods.log。
## 内容刻意做成"人可以直接读"：时间、扫描到的根、每个包挂了没有、每条问题。
## 报告里没写进日志的东西，作者在玩家机器上就永远看不到。
func _write_log(roots: Array) -> void:
	_rotate_log_if_needed()
	# READ_WRITE 要求文件已存在，首次启动必须用 WRITE 建出来。
	var existed := FileAccess.file_exists(LOG_PATH)
	var f := FileAccess.open(LOG_PATH,
		FileAccess.READ_WRITE if existed else FileAccess.WRITE)
	if f == null:
		push_warning("[mod] 无法写入 %s，装载日志只留在控制台" % LOG_PATH)
		return
	if existed:
		f.seek_end()

	var stamp := Time.get_datetime_string_from_system(false, true)
	f.store_line("")
	f.store_line("=== %s | Godot %s | 扫描根 %s" % [
		stamp, Engine.get_version_info().get("string", "?"),
		"、".join(PackedStringArray(roots)) if not roots.is_empty() else "（无）"])
	if roots.is_empty():
		f.store_line("未发现 mods 目录，跳过扫描")
		f.close()
		return

	var names: Dictionary = _report.get("names", {})
	var mounted: Array = _report.get("mounted", [])
	var order: Array = _report.get("order", [])
	if order.is_empty():
		f.store_line("没有扫描到任何内容包")
	else:
		f.store_line("发现 %d 个包，挂载 %d 个" % [order.size(), mounted.size()])
		for pid in order:
			var label := str(names.get(pid, ""))
			var state := "已挂载" if mounted.has(pid) else "未挂载"
			f.store_line("  [%s] %s%s" % [state, pid,
				("（%s）" % label) if not label.is_empty() else ""])

	var issues: Array = _report.get("issues", [])
	if issues.is_empty():
		f.store_line("无问题")
	else:
		f.store_line("问题 %d 条：" % issues.size())
		for issue in issues:
			f.store_line("  %s %s %s: %s" % [
				str(issue.get("severity", "error")).to_upper(),
				str(issue.get("code", "")), str(issue.get("where", "")),
				str(issue.get("message", ""))])
	f.store_line("需要重建目录：%s" % ("是" if needs_catalog_rebuild() else "否"))
	f.close()

	print("[mod] 装载日志：%s" % log_path())


func _rotate_log_if_needed() -> void:
	if not FileAccess.file_exists(LOG_PATH):
		return
	var f := FileAccess.open(LOG_PATH, FileAccess.READ)
	if f == null:
		return
	var size := f.get_length()
	f.close()
	if size <= LOG_MAX_BYTES:
		return
	var backup := LOG_PATH + ".1"
	if FileAccess.file_exists(backup):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(backup))
	DirAccess.rename_absolute(
		ProjectSettings.globalize_path(LOG_PATH), ProjectSettings.globalize_path(backup))


func _mounted_summary() -> String:
	if _mounted.is_empty():
		return ""
	var names: Dictionary = _report.get("names", {})
	var parts: Array = []
	for pid in _mounted:
		var label := str(names.get(pid, ""))
		parts.append(pid if label.is_empty() else "%s（%s）" % [pid, label])
	return "（%s）" % "、".join(PackedStringArray(parts))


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
		"names": {},
		"scripts": [],
		"issues": [],
		"errors": 0,
		"needs_catalog_rebuild": false,
	}
