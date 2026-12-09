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

## 清单允许出现的顶层字段。写错名字（比如 require）不会静默失效：
## 不在表里的键会收到 W_FIELD_UNKNOWN，作者当场就能发现拼写错误。
## 这里刻意只收"有行为"的字段——声明了却什么都不做的字段，对外部作者是错误承诺。
const KNOWN_FIELDS := [
	"schema", "id", "name", "version", "content_version", "game", "api",
	"save_impact", "requires", "optional", "load_after", "load_before",
	"incompatibilities", "patches", "files", "entry",
]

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

	# entry 是包内脚本入口。强制放在 res://mod_scripts/<包id>/ 下：
	# pck 挂载后与基础内容平铺在同一个 res://，不加前缀的话，一个包就能覆盖游戏自身的脚本。
	# 文件是否存在要等挂载后才知道，那一步在 load_all 里做。
	var entry = m.get("entry", null)
	if entry != null and str(entry) != "":
		var path := str(entry)
		var pid := str(m.get("id", ""))
		if not path.begins_with("res://mod_scripts/%s/" % pid):
			issues.append(_issue("E_ENTRY_PATH", where,
				"entry 必须放在 res://mod_scripts/%s/ 下：%s" % [pid, path]))
		elif not path.ends_with(".gd"):
			issues.append(_issue("E_ENTRY_PATH", where,
				"entry 目前只支持 GDScript：%s" % path))

	var caps = m.get("capabilities", null)
	if caps != null:
		issues.append(_issue("W_FIELD_UNKNOWN", where,
			"capabilities 不再是清单字段（它没有任何行为，已移除）；请删掉这一项", "warning"))

	for key in m:
		if not KNOWN_FIELDS.has(str(key)) and str(key) != "capabilities":
			issues.append(_issue("W_FIELD_UNKNOWN", where,
				"未知字段 %s 已忽略（是不是拼错了？）" % str(key), "warning"))

	for key in ["requires", "optional", "load_after", "load_before", "incompatibilities"]:
		var val = m.get(key, [])
		if not (val is Array):
			issues.append(_issue("E_LIST", where, "%s 必须是数组" % key))
			continue
		for dep in val:
			if not _id_regex().search(str(dep)):
				issues.append(_issue("E_DEP_FORMAT", where, "%s 里的 id 不合法：%s" % [key, dep]))
			elif str(dep) == str(m.get("id", "")) and key != "incompatibilities":
				issues.append(_issue("E_DEP_SELF", where, "%s 不能包含自己" % key))

	# 含 patch 的包必然改 base_hash，不能中途加入。
	# 注意 patches 是作者自述：装载器无法验证 pck 里到底改了哪些文件，
	# 所以它只用来把 save_impact 抬到 state，不当作可信输入。
	var patch_count = m.get("patches", 0)
	if (patch_count is int or patch_count is float) and int(patch_count) > 0 \
			and str(m.get("save_impact", "")) != "state":
		issues.append(_issue("E_PATCH_IMPACT", where,
			"声称改了既有内容的包必须声明 save_impact=state"))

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

	# entry 的存在性没法在这里查：校验发生在挂载之前，那时还看不见 pck 里的文件。
	# 由 load_all 在挂载后实例化入口脚本时校验（E_ENTRY_MISSING）。

	return issues


## 一组包的交叉检查 + 拓扑排序。
## options: {disabled: [id...], order: [id...]}
##   disabled —— 玩家在设置里关掉的包：不参与排序，依赖它的包也不能挂；
##   order    —— 玩家手动指定的相对顺序（软约束，依赖永远优先）。
## 返回 {"order": [id...], "issues": [...]}
##
## 约束分两类，处理方式不同：
##   硬约束 requires：缺失直接报错；成环也是错误——排不出安全顺序，挂了会炸。
##   软约束 optional / load_after / load_before / 玩家顺序：只影响先后，成环时忽略它们重排一次，
##     给 warning 就行。顺序写错不该让整个包集全部失效。
static func resolve_order(entries: Array, options: Dictionary = {}) -> Dictionary:
	var issues: Array = []
	var disabled := {}
	for raw in options.get("disabled", []):
		disabled[str(raw)] = true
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

	# after[pid] = {必须排在我前面的 id: true}
	var after_hard := {}
	var after_soft := {}
	for pid in by_id:
		after_hard[pid] = {}
		after_soft[pid] = {}

	for pid in by_id:
		var m: Dictionary = by_id[pid].manifest
		for dep in _ids(m, "requires"):
			if dep == pid:
				issues.append(_issue("E_DEP_SELF", pid, "不能依赖自己"))
			elif disabled.has(dep):
				issues.append(_issue("E_DEP_DISABLED", pid,
					"必需依赖 %s 已被玩家关掉" % dep))
			elif not by_id.has(dep):
				issues.append(_issue("E_DEP_MISSING", pid, "缺少必需依赖：%s" % dep))
			else:
				after_hard[pid][dep] = true
		# optional：装了就排它后面（与主流装载器一致），没装是正常情况、不报错。
		for key in ["optional", "load_after"]:
			for dep in _ids(m, key):
				if dep != pid and by_id.has(dep) and not disabled.has(dep):
					after_soft[pid][dep] = true
		# load_before：我要求排在对方之前，等价于"对方必须排在我之后"。
		for dep in _ids(m, "load_before"):
			if dep != pid and by_id.has(dep) and not disabled.has(dep):
				after_soft[dep][pid] = true

	# 玩家手动顺序：只是"相对顺序"偏好，链式连边即可；与依赖冲突时依赖优先。
	var hint: Array = []
	for raw in options.get("order", []):
		var hid := str(raw)
		if by_id.has(hid) and not disabled.has(hid) and not hint.has(hid):
			hint.append(hid)
	for i in range(hint.size() - 1):
		after_soft[str(hint[i + 1])][str(hint[i])] = true

	# 关掉的包不参与排序，但要留在报告里。
	for pid in disabled.keys():
		if by_id.has(pid):
			by_id.erase(pid)
			after_hard.erase(pid)
			after_soft.erase(pid)

	# 同一个包自己要求"既排它之后、又排它之前"：清单自相矛盾，多半是作者写错。
	for pid in by_id:
		var m: Dictionary = by_id[pid].manifest
		var wants_after := {}
		for key in ["requires", "optional", "load_after"]:
			for dep in _ids(m, key):
				wants_after[dep] = true
		var muddled: Array = []
		for dep in _ids(m, "load_before"):
			if wants_after.has(dep):
				muddled.append(dep)
		if muddled.is_empty():
			continue
		muddled.sort()
		issues.append(_issue("E_ORDER_CONFLICT", pid,
			"对 %s 同时要求了「排在之前」和「排在之后」" % "、".join(PackedStringArray(muddled))))

	# 跨包的硬约束与软约束打架时，依赖优先，丢掉冲突的软约束——
	# 否则它会变成"循环依赖"，把整组包都拦下，代价远大于顺序偏好没实现。
	for pid in by_id:
		for dep in after_soft[pid].keys():
			if after_hard[dep].has(pid):
				after_soft[pid].erase(dep)
				issues.append(_issue("W_ORDER_IGNORED", pid,
					"顺序要求与 %s 的依赖关系冲突，已按依赖排序" % dep, "warning"))

	# 不兼容：单向声明即可让双方都不可用，作者不用两边都写。
	var seen_pairs := {}
	for pid in by_id:
		for bad in _ids(by_id[pid].manifest, "incompatibilities"):
			if bad == pid or not by_id.has(bad):
				continue
			var pair := [pid, bad]
			pair.sort()
			var key := "%s|%s" % [pair[0], pair[1]]
			if seen_pairs.has(key):
				continue
			seen_pairs[key] = true
			issues.append(_issue("E_INCOMPATIBLE", pid, "与 %s 互不兼容，两个包都不能装" % bad))
			issues.append(_issue("E_INCOMPATIBLE", bad, "与 %s 互不兼容，两个包都不能装" % pid))

	var result := _kahn(by_id, after_hard, after_soft, rank)
	if result.order.size() != by_id.size():
		# 软约束成环：丢掉软约束再排一次。硬约束仍然满足，只是顺序偏好没实现。
		var hard_only := _kahn(by_id, after_hard, {}, rank)
		if hard_only.order.size() == by_id.size():
			var stuck: Array = []
			for pid in by_id:
				if not result.order.has(pid):
					stuck.append(pid)
			stuck.sort()
			issues.append(_issue("W_SOFT_CYCLE", "、".join(PackedStringArray(stuck)),
				"optional / load_after / load_before 互相成环，已忽略这些顺序要求", "warning"))
			result = hard_only
		else:
			var stuck_hard: Array = []
			for pid in by_id:
				if not hard_only.order.has(pid):
					stuck_hard.append(pid)
			stuck_hard.sort()
			issues.append(_issue("E_DEP_CYCLE", "、".join(PackedStringArray(stuck_hard)),
				"存在循环依赖，无法排序"))

	return {"order": result.order, "issues": issues}


## 拓扑排序本体。hard 与 soft 都算边；同层按「来源优先级 + id」取，保证全序稳定。
static func _kahn(by_id: Dictionary, after_hard: Dictionary, after_soft: Dictionary,
		rank: Dictionary) -> Dictionary:
	var indegree := {}
	var dependents := {}
	for pid in by_id:
		indegree[pid] = 0
		dependents[pid] = []
	for pid in by_id:
		var seen := {}
		# 用 get 而不是下标：软约束重排那一次会传一张空表进来。
		for dep in after_hard.get(pid, {}).keys() + after_soft.get(pid, {}).keys():
			if dep == pid or seen.has(dep) or not by_id.has(dep):
				continue
			seen[dep] = true
			indegree[pid] = int(indegree[pid]) + 1
			dependents[dep].append(pid)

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
	return {"order": order}


## 读一个 id 列表字段，非法值（非数组、元素不是字符串）直接跳过——
## 格式问题已经在 validate_manifest 报过，这里不重复刷屏。
static func _ids(m: Dictionary, key: String) -> Array:
	var out: Array = []
	var raw = m.get(key, [])
	if not (raw is Array):
		return out
	for item in raw:
		var text := str(item)
		if not text.is_empty():
			out.append(text)
	return out


## 实例化包内入口脚本。契约只看方法，不强制继承：作者可以 extends 项目里的
## `mod_entry.gd`，也可以自带基类，只要实现了 on_mod_load / on_mod_ready。
static func _instantiate_entry(pid: String, path: String, issues: Array):
	if not ResourceLoader.exists(path):
		issues.append(_issue("E_ENTRY_MISSING", pid,
			"挂载后找不到入口脚本 %s（pck 里是否漏打了？）" % path))
		return null
	var res = load(path)
	if res == null or not (res is GDScript):
		issues.append(_issue("E_ENTRY_TYPE", pid, "%s 不是 GDScript" % path))
		return null
	var instance = (res as GDScript).new()
	if instance == null:
		issues.append(_issue("E_ENTRY_TYPE", pid,
			"%s 无法实例化：入口脚本必须 extends RefCounted 或 Node" % path))
		return null
	if not instance.has_method("on_mod_load"):
		issues.append(_issue("E_ENTRY_CONTRACT", pid,
			"%s 缺少 on_mod_load(ctx)" % path))
		return null
	return instance


## 包的默认配置写在 pck 里的 `res://mod_config/<id>/defaults.json`（路径带 id，不会互相覆盖）；
## 首次装载复制到 `user://mod_config/<id>.json`，之后以用户文件为准。
## 没有默认配置的包返回空串，不算错误：纯内容包本来就不需要配置。
static func ensure_user_config(pid: String) -> String:
	var user_path := "user://mod_config/%s.json" % pid
	if FileAccess.file_exists(user_path):
		return user_path
	var defaults := "res://mod_config/%s/defaults.json" % pid
	if not FileAccess.file_exists(defaults):
		return ""
	DirAccess.make_dir_recursive_absolute("user://mod_config")
	var f := FileAccess.open(user_path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(FileAccess.get_file_as_string(defaults))
	f.close()
	return user_path


## 读一个包的配置：默认值打底，用户文件覆盖。JSON 坏了就退回默认值并给出提示，
## 不要因为玩家手改坏一个文件就让包整个不工作。
static func read_config(pid: String, issues: Array = []) -> Dictionary:
	var out := {}
	var defaults := "res://mod_config/%s/defaults.json" % pid
	if FileAccess.file_exists(defaults):
		var base = _parse_json(FileAccess.get_file_as_string(defaults))
		if base is Dictionary:
			out = (base as Dictionary).duplicate(true)
	var user_path := ensure_user_config(pid)
	if user_path.is_empty() or not FileAccess.file_exists(user_path):
		return out
	var over = _parse_json(FileAccess.get_file_as_string(user_path))
	if not (over is Dictionary):
		issues.append(_issue("W_CONFIG_BROKEN", user_path,
			"配置文件不是合法 JSON 对象，本次使用默认值", "warning"))
		return out
	for key in over:
		out[key] = over[key]
	return out


static func _parse_json(text: String):
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


## 扫描 + 校验 + 排序 + 挂载。这是给游戏入口调的唯一函数。
## options: {disabled, order, host} —— 见 resolve_order；host 会作为 ctx.host 传给脚本包。
## 返回 {"order", "mounted", "names", "issues", "errors", "needs_catalog_rebuild", "scripts"}
static func load_all(roots: Array, options: Dictionary = {}) -> Dictionary:
	var entries := scan(roots)
	var issues: Array = []
	var disabled := {}
	for raw in options.get("disabled", []):
		disabled[str(raw)] = true

	for entry in entries:
		if entry.manifest.is_empty():
			issues.append_array(entry.issues)
			continue
		var where := str(entry.dir).path_join(MANIFEST_NAME)
		var found := validate_manifest(entry.manifest, where)
		found.append_array(validate_files(str(entry.dir), entry.manifest))
		entry.issues = found
		issues.append_array(found)

	var resolved := resolve_order(entries, options)
	issues.append_array(resolved.issues)

	# 校验未通过的包一律不挂载：坏包挂上去只会把错误推到更远的地方。
	var blocked := {}
	for entry in entries:
		for issue in entry.issues:
			if str(issue.get("severity", "error")) == "error":
				blocked[str(entry.manifest.get("id", ""))] = true
				break
	# 跨包检查（缺必需依赖、依赖被关掉、同根重复 id、互不兼容、顺序自相矛盾）也要拦住挂载：
	# 这些包挂上去，运行时只会炸在更远的地方。
	for issue in resolved.issues:
		if str(issue.get("severity", "error")) != "error":
			continue
		var culprit := str(issue.get("where", ""))
		if issue.get("code", "") in [
				"E_DEP_MISSING", "E_DEP_DISABLED", "E_PACK_DUPLICATE",
				"E_INCOMPATIBLE", "E_ORDER_CONFLICT"]:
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
	var scripts: Array = []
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
		if not ok:
			issues.append(_issue("E_PACK_MOUNT", pack_path, "load_resource_pack 失败"))
			continue
		mounted.append(pid)

		# 挂上之后才看得见包内文件：入口脚本与默认配置都在这一步处理。
		ensure_user_config(pid)
		var entry_path := str(entry.manifest.get("entry", ""))
		if entry_path.is_empty():
			continue
		var script = _instantiate_entry(pid, entry_path, issues)
		if script == null:
			continue
		scripts.append(script)
		issues.append(_issue("W_SCRIPT_TRUST", pid,
			"内容包带脚本入口，能执行任意代码；只装信得过的来源", "warning"))
		if script.has_method("on_mod_load"):
			script.call("on_mod_load", {
				"id": pid,
				"dir": str(entry.dir),
				"manifest": entry.manifest,
				"host": options.get("host", null),
			})

	# 玩家关掉的包要在报告里说明白，不能凭空消失。
	var order_seen := {}
	for pid in resolved.order:
		order_seen[pid] = true
	for entry in entries:
		var did := str(entry.manifest.get("id", ""))
		if did.is_empty() or order_seen.has(did):
			continue
		if disabled.has(did):
			issues.append(_issue("W_PACK_DISABLED", did,
				"已在设置里关闭，未参与排序与挂载", "warning"))

	var errors := 0
	for issue in issues:
		if str(issue.get("severity", "error")) == "error":
			errors += 1

	# 预烘快照是 Mod 的第二个拦路点：导出包里快照无条件命中，不会重新编译。
	# 只要挂了改模拟的包，调用方就必须跳过快照；注意 invalidate() 不够——
	# prepare() 会重新读同一份快照并再次命中。要么根本不调 prepare，
	# 要么把 directory 指到模组自己的快照目录。
	var rebuild := false
	var names := {}
	for pid in mounted:
		for entry in entries:
			if str(entry.manifest.get("id", "")) == pid:
				if str(entry.manifest.get("save_impact", "additive")) != "none":
					rebuild = true
				names[pid] = str(entry.manifest.get("name", ""))
				break

	return {
		"order": resolved.order,
		"mounted": mounted,
		"names": names,
		"scripts": scripts,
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


## 已挂载包的版本信息，与 mods_map 一起写进存档身份。
## content_version 只在"内容结构变了"时才该变——补 bug 不动它。
static func mods_meta(entries: Array, mounted: Array) -> Dictionary:
	var out := {}
	for entry in entries:
		var pid := str(entry.manifest.get("id", ""))
		if pid.is_empty() or not mounted.has(pid):
			continue
		out[pid] = {
			"version": str(entry.manifest.get("version", "")),
			"content_version": int(entry.manifest.get("content_version", 0)),
		}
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


static func _issue(code: String, where: String, message: String,
		severity: String = "error") -> Dictionary:
	return {"code": code, "where": where, "message": message, "severity": severity}
