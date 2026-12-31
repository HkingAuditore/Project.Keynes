@tool
extends EditorPlugin

## 导出时把预烘快照打进包。
##
## 关键背景：_export_begin 跑在编辑器进程里，此时 ScriptServer 的 scripting 是关闭的，
## 非 @tool 脚本挂到 Resource 上只会得到占位实例，.tres 里未显式存储的属性（脚本默认
## 值）一律读成 null。所以**不能**在这里调用 baker.bake()：economy_catalog.gd:91 的
## `need.use_tags as PackedStringArray` 会直接抛 “Invalid cast” 让 bake 返回
## ERR_INVALID_DATA（历史现象），而且即使绕过也会烘出默认值变成 0 的错误快照。
##
## 现在的策略：
##   1) 先校验 sources.json 与当前源文件的 sha256 是否一致（编辑器内可做，不加载资源）；
##   2) 不一致就拉起独立的 headless 子进程跑 tools/prebake_loading_catalogs.gd 重烘
##      （OS.execute 同步阻塞，符合 _export_begin 不能 await / 不能用线程的约束）；
##   3) 仍然不一致时 push_error 给出可直接照抄的命令，并且**不写 {}**——继续打包磁盘上
##      已有的快照，至少让导出包能启动，但必须明确告警：导出包跳过源指纹校验，会直接
##      信任旧快照（可能导致主菜单与局内/源码版本经济目录哈希不一致，进而存档无法载入）；
##   4) 校验通过后用 add_file() 把 7 个快照打进 pck。
##
## 正常流程里预烘已经在 scripts/Build-Web.cmd 里先跑过，这里只会走第 1、4 步。

const BAKE_SCRIPT := "res://tools/loading_catalog_bake.gd"

class CatalogExport extends EditorExportPlugin:
	## add_file() 注入过的快照路径。_export_file() 对这些路径调用 skip()，
	## 否则 all_resources 预设会把同一路径再写一遍 → APK 里出现两个同名 ZIP entry
	## （assets/data/loading_catalog_v1/*.res），apksigner 直接
	## ApkFormatException: Multiple ZIP entries with the same name 拒绝签名。
	var _injected: Dictionary = {}

	func _get_name() -> String:
		return "LoadingCatalogPrebake"

	func _export_begin(_features: PackedStringArray,_debug: bool,_path: String,_flags: int) -> void:
		# 同一编辑器会话可能连续导多个平台；上一次的注入清单不能带到这一次，
		# 否则本次 add_file() 提前 return 时 skip() 会把正常资源也删掉。
		_injected.clear()
		if _features.has("web"):
			var planner = load("res://tools/web_scene_prefetch.gd").new()
			for scene in ["res://scenes/player_game.tscn", "res://scenes/ui/annual_report_workspace.tscn"]:
				var plan: PackedStringArray = planner.prefetch_plan(scene)
				add_file(scene + ".prefetch", "\n".join(plan).to_utf8_buffer(), false)
				print("[loading] Web script prefetch %s: %d" % [scene, plan.size()])
		var baker = load(BAKE_SCRIPT)
		if baker == null:
			push_error("[loading-catalog] 无法加载 %s，导出将没有预烘快照。请检查脚本是否被改名/删除。" % BAKE_SCRIPT)
			return
		var status: Dictionary = baker.manifest_status()
		if not bool(status.get("fresh", false)):
			push_warning("[loading-catalog] 导出前快照过期：%s；尝试拉起独立进程重烘……" % String(status.get("reason", "")))
			var run: Dictionary = baker.run_prebake_subprocess()
			for line in String(run.get("output", "")).split("\n"):
				if line.contains("[loading-catalog]"):
					print(line)
			if not bool(run.get("ok", false)):
				push_error("[loading-catalog] 导出内预烘失败（exit=%d，%d ms）：\n%s" % [
					int(run.get("exit_code", -1)), int(run.get("elapsed_ms", 0)),
					String(run.get("output", ""))])
			status = baker.manifest_status()
		if not bool(status.get("fresh", false)):
			push_error("[loading-catalog] 预烘失败，导出继续使用磁盘上的旧快照。注意：导出包会跳过源指纹校验并直接加载旧快照，可能与当前脚本/数据不一致并引发存档 economy_catalog_hash_manifest_mismatch！请先手动运行：\n%s\n失败原因：%s" % [
				String(baker.prebake_command()), String(status.get("reason", ""))])
		else:
			print("[loading-catalog] 快照校验通过：%d 条源指纹，打包 7 个快照文件。" % int(status.get("entries", 0)))
		var snapshots: Dictionary = baker.snapshot_status()
		if not bool(snapshots.get("ok", false)):
			push_error("[loading-catalog] 快照文件缺失：%s。请先运行：\n%s" % [
				", ".join(snapshots.get("missing", [])), String(baker.prebake_command())])
			return
		for filename in baker.SNAPSHOT_FILES:
			var path: String = "res://data/loading_catalog_v1/"+str(filename)
			add_file(path,FileAccess.get_file_as_bytes(path),false)
			_injected[path] = true

	## 正常资源导出会把这些快照再选一次；skip() 让 add_file() 成为唯一来源，
	## 保证每个路径在 APK/PCK 里只出现一次。_injected 只在 add_file() 真正执行后
	## 才有值，所以快照缺失、_export_begin 提前 return 时不会误删文件。
	func _export_file(path: String, _type: String, features: PackedStringArray) -> void:
		if _injected.has(path):
			skip()
		elif should_compact_shader(path, features):
			var shader_source := FileAccess.get_file_as_string(path)
			var stripped := compact_shader(shader_source)
			if stripped.length() < shader_source.length():
				add_file(path, stripped.to_utf8_buffer(), false)
				skip()
		elif should_compact(path, features):
			var source := FileAccess.get_file_as_string(path)
			var compact := compact_catalog(source)
			if compact.length() < source.length():
				add_file(path, compact.to_utf8_buffer(), false)
				skip()

	static func should_compact_shader(path: String, features: PackedStringArray) -> bool:
		return path.begins_with("res://shaders/") and path.get_extension() in ["gdshader", "gdshaderinc"] and (
				features.has("web") or features.has("android") or features.has("ios"))

	# 保留换行、行内注释和可执行行。含续行、块注释或许可声明的文件原样导出。
	static func compact_shader(source: String) -> String:
		if source.contains("/*") or source.contains("\\\n") or source.contains("\\\r"):
			return source
		var lower := source.to_lower()
		for notice in ["copyright", "spdx", "license", "licence", "©", "版权", "许可"]:
			if lower.contains(notice):
				return source
		var comments := RegEx.create_from_string(r"(?m)^[ \t]*//[^\r\n]*")
		return comments.sub(source, "", true)

	static func should_compact(path: String, features: PackedStringArray) -> bool:
		return path in ["res://data/technology/technology_network.json",
				"res://data/economy/family_official_buffs.json"] and (
				features.has("web") or features.has("android") or features.has("ios"))

	# Only remove JSON whitespace outside strings. Re-serializing parsed values
	# would rewrite number tokens, escapes and potentially dictionary order.
	static func compact_catalog(source: String) -> String:
		if JSON.new().parse(source) != OK:
			return source
		var bytes := source.to_utf8_buffer()
		var quoted := false
		var escaped := false
		var written := 0
		for i in bytes.size():
			var ch := bytes[i]
			if escaped:
				escaped = false
			elif quoted and ch == 92: # Backslash
				escaped = true
			elif ch == 34: # Double quote
				quoted = not quoted
			elif not quoted and (ch == 32 or ch == 9 or ch == 10 or ch == 13):
				continue
			bytes[written] = ch
			written += 1
		bytes.resize(written)
		return bytes.get_string_from_utf8()

var _catalog_export: CatalogExport

func _enter_tree() -> void:
	_catalog_export=CatalogExport.new()
	add_export_plugin(_catalog_export)

func _exit_tree() -> void:
	remove_export_plugin(_catalog_export)
