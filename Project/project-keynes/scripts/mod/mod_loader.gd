## Mod 加载器骨架：扫描 → 校验 → 排序 → 挂载。
##
## 目录布局（manifest 必须在 pck 外面）：
##     mods/
##       keynes.example/
##         manifest.json      先读它，才知道要不要挂、排第几
##         pack.pck           内容；manifest.files 的 sha256 覆盖它
##
## 为什么清单不能放进 pck：挂载后 pck 内的文件与基础内容平铺在同一个 res://，
## 无法再按来源区分；而且决定"挂不挂"本身就发生在挂载之前。
##
## 本类只做装载。内容身份与存档兼容在 `mod_content_identity.gd`，冲突检测用它的
## `collect_conflicts()`。这里不读存档、不写存档、不碰模拟。
##
## 用法：
##     const Loader := preload("res://scripts/mod/mod_loader.gd")
##     var report := Loader.load_all(["user://mods"])
##     if report.errors > 0:
##         for issue in report.issues:
##             push_error("%s %s: %s" % [issue.code, issue.where, issue.message])
extends RefCounted

const SCHEMA_VERSION := 1
const API_VERSION := 1
const MANIFEST_NAME := "manifest.json"
const PACK_NAME := "pack.pck"

const SAVE_IMPACTS := ["none", "additive", "state"]
const CAPABILITIES := ["data", "ui", "localization"]

const SEMVER_RE := "^\\d+\\.\\d+\\.\\d+$"
const ID_RE := "^[a-z0-9_]+(\\.[a-z0-9_]+)+$"

static var _semver: RegEx
static var _id: RegEx


## 扫描若干根目录，读回每个子目录的清单。
## 返回 [{"dir": String, "manifest": Dictionary, "issues": Array, "root_index": int}]
## root_index 是该目录在 roots 里的位置：越靠前优先级越高（同名文件最终由它生效）。
static func scan(roots: Array) -> Array:
	var entries: Array = []
	for root_i in roots.size():
		var root = roots[root_i]
		var da := DirAccess.open(str(root))
		if da == null:
			continue
		var dirs := da.get_directories()
		dirs.sort()
		for name in dirs:
			var dir := str(root).path_join(name)
			var entry := {"dir": dir, "manifest": {}, "issues": [], "root_index": root_i}
			var mpath := dir.path_join(MANIFEST_NAME)
			if not FileAccess.file_exists(mpath):
				entry.issues.append(_issue("E_MANIFEST_MISSING", mpath, "缺少 manifest.json"))
				entries.append(entry)
				continue
			var json := JSON.new()
			if json.parse(FileAccess.get_file_as_string(mpath)) != OK:
				entry.issues.append(_issue("E_MANIFEST_JSON", mpath,
					"JSON 解析失败（第 %d 行）：%s" % [
						json.get_error_line(), json.get_error_message()]))
				entries.append(entry)
				continue
			if not (json.data is Dictionary):
				entry.issues.append(_issue("E_MANIFEST_TYPE", mpath, "顶层必须是对象"))
				entries.append(entry)
				continue
			entry.manifest = json.data
			entries.append(entry)
	return entries


## 单个包的字段校验。返回 issue 数组。
static func validate_manifest(m: Dictionary, where: String) -> Array:
	var issues: Array = []

	for key in ["schema", "id", "name", "version", "content_version", "game",
			"api", "save_impact"]:
		if not m.has(key):
			issues.append(_issue("E_FIELD_MISSING", where, "缺少字段 %s" % key))

	if m.get("schema", 0) != SCHEMA_VERSION:
		issues.append(_issue("E_SCHEMA", where, "schema 必须是 %d" % SCHEMA_VERSION))

	if not _id_regex().search(str(m.get("id", ""))):
		issues.append(_issue("E_ID_FORMAT", where, "id 必须是 vendor.name 形式的小写标识"))

	if not _semver_regex().search(str(m.get("version", ""))):
		issues.append(_issue("E_VERSION", where, "version 必须是 major.minor.patch"))

	var cv = m.get("content_version", null)
	if not (cv is int or cv is float) or int(cv) < 0:
		issues.append(_issue("E_CONTENT_VERSION", where, "content_version 必须是非负整数"))

	var game = m.get("game", null)
	if not (game is Dictionary):
		issues.append(_issue("E_GAME", where, "game 必须是 {min, max}"))
	else:
		var lo = _parse_range(str(game.get("min", "")))
		var hi = _parse_range(str(game.get("max", "")))
		if lo.is_empty() or hi.is_empty():
			issues.append(_issue("E_GAME_RANGE", where, "game.min / game.max 格式不对"))
		elif lo[0] > hi[0] or (lo[0] == hi[0] and lo[1] > hi[1]):
			issues.append(_issue("E_GAME_RANGE", where, "game.min 不能高于 game.max"))
		else:
			# 声明了兼容范围就要真的比对。读不到游戏版本（开发构建没配
			# application/config/version）时跳过，不猜、也不误报。
			var current := str(ProjectSettings.get_setting(
				"application/config/version", "")).strip_edges()
			if not current.is_empty():
				var cur := _parse_range(current)
				if not cur.is_empty() and (cur[0] < lo[0] or cur[0] > hi[0]
						or (cur[0] == lo[0] and cur[1] < lo[1])
						or (cur[0] == hi[0] and cur[1] > hi[1])):
					issues.append(_issue("E_GAME_VERSION", where,
						"包声明适配 %s..%s，当前游戏是 %s" % [
							str(game.get("min")), str(game.get("max")), current]))

	if m.get("api", -1) != API_VERSION:
		issues.append(_issue("E_API", where, "api 必须是 %d（不做兼容猜测）" % API_VERSION))

	if not SAVE_IMPACTS.has(str(m.get("save_impact", ""))):
		issues.append(_issue("E_SAVE_IMPACT", where, "save_impact 只能是 %s" % [SAVE_IMPACTS]))

	var caps = m.get("capabilities", [])
	if not (caps is Array) or _has_unknown(caps, CAPABILITIES):
		issues.append(_issue("E_CAPABILITY", where, "capabilities 只能取 %s" % [CAPABILITIES]))

	for key in ["requires", "optional", "load_after"]:
		var val = m.get(key, [])
		if not (val is Array):
			issues.append(_issue("E_LIST", where, "%s 必须是数组" % key))
			continue
		for dep in val:
			if not _id_regex().search(str(dep)):
				issues.append(_issue("E_DEP_FORMAT", where, "%s 里的 id 不合法：%s" % [key, dep]))

	# 含 patch 的包必然改 base_hash，不能中途加入。
	var patch_count = m.get("patches", 0)
	if (patch_count is int or patch_count is float) and int(patch_count) > 0 \
			and str(m.get("save_impact", "")) != "state":
		issues.append(_issue("E_PATCH_IMPACT", where,
			"含 patch 的包必须声明 save_impact=state"))

	return issues


## 校验包内文件与入口。dir 是包目录（manifest 与 pck 同级）。
static func validate_files(dir: String, m: Dictionary) -> Array:
	var issues: Array = []
	var files = m.get("files", [])
	if not (files is Array):
		return [_issue("E_FILES", dir, "files 必须是数组")]

	for item in files:
		if not (item is Dictionary) or not item.has("path"):
			issues.append(_issue("E_FILES_ITEM", dir, "files 每项必须含 path"))
			continue
		var path := dir.path_join(str(item["path"]))
		if str(item["path"]).find("*") >= 0:
			issues.append(_issue("E_FILES_GLOB", dir,
				"装载期不支持通配符，请写明具体文件：%s" % item["path"]))
			continue
		if not FileAccess.file_exists(path):
			issues.append(_issue("E_FILE_MISSING", dir, "找不到文件：%s" % item["path"]))
			continue
		var expected := str(item.get("sha256", ""))
		if expected.is_empty():
			continue
		var actual := FileAccess.get_sha256(path)
		if actual.to_lower() != expected.to_lower():
			issues.append(_issue("E_HASH_MISMATCH", path,
				"sha256 不符：期望 %s，实际 %s" % [expected, actual]))

	var entry = m.get("entry", null)
	if entry is String and not entry.is_empty() and not FileAccess.file_exists(dir.path_join(entry)):
		issues.append(_issue("E_ENTRY_MISSING", dir, "entry 不存在：%s" % entry))

	return issues


## 一组包的交叉检查 + 拓扑排序。
## 返回 {"order": [id...], "issues": [...]}
static func resolve_order(entries: Array) -> Dictionary:
	var issues: Array = []
	var by_id := {}
	for entry in entries:
		var pid := str(entry.manifest.get("id", ""))
		if pid.is_empty():
			continue
		if by_id.has(pid):
			# 不同根目录里的同 id 是"高优先级来源覆盖低优先级"的正常用法，保留先扫描到的那个；
			# 同一个根里撞 id 才是真的重复，两个都不挂。
			if int(by_id[pid].get("root_index", 0)) != int(entry.get("root_index", 0)):
				issues.append(_issue("W_PACK_OVERRIDDEN", pid,
					"高优先级来源覆盖同 id 的包（保留 %s）" % str(by_id[pid].get("dir", "")),
					"warning"))
			else:
				issues.append(_issue("E_PACK_DUPLICATE", pid, "同一个包 id 出现了两次"))
			continue
		by_id[pid] = entry

	# 挂载先后决定同名文件谁生效：load_resource_pack(replace_files=true) 是后来者覆盖。
	# roots 越靠前优先级越高（user:// 在 res:// 之前），所以 rank 取负的 root_index，
	# 让高优先级来源排在后面挂载。
	# 同 id 的情况不靠这里：扫描按 roots 顺序，resolve 保留先见到的那个，高优先级胜出。
	var rank := {}
	for pid in by_id:
		rank[pid] = -int(by_id[pid].get("root_index", 0))

	var deps := {}
	for pid in by_id:
		var m: Dictionary = by_id[pid].manifest
		var requires = m.get("requires", [])
		var after = m.get("load_after", [])
		if not (requires is Array):
			requires = []
		if not (after is Array):
			after = []
		var need: Array = []
		for dep in requires + after:
			var d := str(dep)
			if d == pid:
				issues.append(_issue("E_DEP_SELF", pid, "不能依赖自己"))
				continue
			if not by_id.has(d):
				if requires.has(dep):
					issues.append(_issue("E_DEP_MISSING", pid, "缺少必需依赖：%s" % d))
				continue
			need.append(d)
		deps[pid] = need

	var indegree := {}
	var dependents := {}
	for pid in by_id:
		indegree[pid] = deps[pid].size()
		dependents[pid] = []
	for pid in deps:
		for d in deps[pid]:
			dependents[d].append(pid)

	# Kahn，稳定输出：每轮按"安装来源优先级 + id"排序取就绪节点。
	# 依赖关系永远优先于来源优先级；同层才比较 res/user。
	var ready: Array = []
	for pid in by_id:
		if int(indegree[pid]) == 0:
			ready.append(pid)
	_sort_ready(ready, rank)

	var order: Array = []
	while not ready.is_empty():
		var pid = ready.pop_front()
		order.append(pid)
		var unlocked: Array = []
		for waiter in dependents[pid]:
			indegree[waiter] = int(indegree[waiter]) - 1
			if int(indegree[waiter]) == 0:
				unlocked.append(waiter)
		if not unlocked.is_empty():
			ready.append_array(unlocked)
			_sort_ready(ready, rank)

	if order.size() != by_id.size():
		var stuck: Array = []
		for pid in by_id:
			if not order.has(pid):
				stuck.append(pid)
		stuck.sort()
		issues.append(_issue("E_DEP_CYCLE", "、".join(PackedStringArray(stuck)),
			"存在循环依赖，无法排序"))

	return {"order": order, "issues": issues}


## 扫描 + 校验 + 排序 + 挂载。这是给游戏入口调的唯一函数。
## 返回 {"order": Array, "mounted": Array, "issues": Array, "errors": int}
static func load_all(roots: Array) -> Dictionary:
	var entries := scan(roots)
	var issues: Array = []

	for entry in entries:
		if entry.manifest.is_empty():
			issues.append_array(entry.issues)
			continue
		var where := str(entry.dir).path_join(MANIFEST_NAME)
		var found := validate_manifest(entry.manifest, where)
		found.append_array(validate_files(str(entry.dir), entry.manifest))
		entry.issues = found
		issues.append_array(found)

	var resolved := resolve_order(entries)
	issues.append_array(resolved.issues)

	# 校验未通过的包一律不挂载：坏包挂上去只会把错误推到更远的地方。
	var blocked := {}
	for entry in entries:
		for issue in entry.issues:
			if str(issue.get("severity", "error")) == "error":
				blocked[str(entry.manifest.get("id", ""))] = true
				break
	# 跨包检查（缺必需依赖、同根重复 id）也要拦住挂载：
	# 依赖缺失的包挂上去，运行时只会炸在更远的地方。
	for issue in resolved.issues:
		if str(issue.get("severity", "error")) != "error":
			continue
		var culprit := str(issue.get("where", ""))
		if issue.get("code", "") in ["E_DEP_MISSING", "E_PACK_DUPLICATE"]:
			blocked[culprit] = true

	# 依赖链传递：必需依赖没挂上，依赖它的包也不能挂——否则等于挂了个半套内容。
	# 只沿 requires 传播；load_after 只是排序偏好，缺了不影响正确性。
	var by_id := {}
	for entry in entries:
		var eid := str(entry.manifest.get("id", ""))
		if not eid.is_empty() and not by_id.has(eid):
			by_id[eid] = entry
	var changed := true
	while changed:
		changed = false
		for pid in by_id:
			if blocked.has(pid):
				continue
			var req = by_id[pid].manifest.get("requires", [])
			if not (req is Array):
				continue
			for dep in req:
				if blocked.has(str(dep)):
					blocked[pid] = true
					changed = true
					break

	var mounted: Array = []
	for pid in resolved.order:
		var entry: Dictionary = {}
		for candidate in entries:
			if str(candidate.manifest.get("id", "")) == pid:
				entry = candidate
				break
		if blocked.has(pid):
			issues.append(_issue("W_PACK_NOT_MOUNTED", pid,
				"校验未通过，跳过挂载", "warning"))
			continue
		var pack_path := str(entry.dir).path_join(PACK_NAME)
		if not FileAccess.file_exists(pack_path):
			issues.append(_issue("E_PACK_MISSING", str(entry.dir),
				"缺少 %s（内容必须打成 pck 才能挂载）" % PACK_NAME))
			continue
		var ok := ProjectSettings.load_resource_pack(
			ProjectSettings.globalize_path(pack_path), true)
		if ok:
			mounted.append(pid)
		else:
			issues.append(_issue("E_PACK_MOUNT", pack_path, "load_resource_pack 失败"))

	var errors := 0
	for issue in issues:
		if str(issue.get("severity", "error")) == "error":
			errors += 1

	# 预烘快照是 Mod 的第二个拦路点：导出包里快照无条件命中，不会重新编译。
	# 只要挂了改模拟的包，调用方就必须跳过快照；注意 invalidate() 不够——
	# prepare() 会重新读同一份快照并再次命中。要么根本不调 prepare，
	# 要么把 directory 指到模组自己的快照目录。
	var rebuild := false
	for pid in mounted:
		for entry in entries:
			if str(entry.manifest.get("id", "")) == pid:
				if str(entry.manifest.get("save_impact", "additive")) != "none":
					rebuild = true
				break

	return {
		"order": resolved.order,
		"mounted": mounted,
		"issues": issues,
		"errors": errors,
		"needs_catalog_rebuild": rebuild,
	}


## 已挂载包的 mods 字典，直接喂给内容身份。
## 只看 mounted：校验没过或被依赖拦下的包不能进身份，否则存档会记着"装过一个根本没生效的包"。
static func mods_map(entries: Array, mounted: Array) -> Dictionary:
	var out := {}
	for entry in entries:
		var pid := str(entry.manifest.get("id", ""))
		if pid.is_empty() or not mounted.has(pid):
			continue
		out[pid] = str(entry.manifest.get("save_impact", "additive"))
	return out


# ---------------------------------------------------------------- 小工具

## 就绪队列排序：先按来源（res:// 随包 < user:// 玩家），同来源再按 id。
## 排序键必须全序，否则同一组包的挂载顺序会不稳，确定性回放跟着失真。
static func _sort_ready(ready: Array, rank: Dictionary) -> void:
	ready.sort_custom(func(a, b):
		var ra := int(rank.get(a, 0))
		var rb := int(rank.get(b, 0))
		if ra != rb:
			return ra < rb
		return str(a) < str(b))


static func _semver_regex() -> RegEx:
	if _semver == null:
		_semver = RegEx.new()
		_semver.compile(SEMVER_RE)
	return _semver


static func _id_regex() -> RegEx:
	if _id == null:
		_id = RegEx.new()
		_id.compile(ID_RE)
	return _id


## "0.10.x" -> [0, 10]
static func _parse_range(text: String) -> Array:
	var parts := text.split(".")
	if parts.size() < 2 or parts.size() > 3:
		return []
	if not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return []
	if parts.size() == 3:
		var tail := parts[2]
		if not tail.is_valid_int() and tail != "x" and tail != "*":
			return []
	return [int(parts[0]), int(parts[1])]


static func _has_unknown(values: Array, allowed: Array) -> bool:
	for v in values:
		if not allowed.has(str(v)):
			return true
	return false


static func _issue(code: String, where: String, message: String,
		severity: String = "error") -> Dictionary:
	return {"code": code, "where": where, "message": message, "severity": severity}
