## 内容身份：base_hash / ext_hash 与存档兼容判定。
##
## 分工（重要）：本类**不做资源序列化**。单条指纹由加载器用既有的
## `loading_catalog_context._hash_value()` 算出（项目已用它做 catalog 输入哈希），
## 本类只负责三件事：类型分级、聚合、判定。
## 这样全项目只有一套序列化口径，"catalog 哈希"与"内容身份"不会因为两套编码而漂移。
##
## 口径与 `loader/content_identity.py` 完全一致，对照向量见 `tools/identity_vectors.json`。
##
## 用法：
##     const Identity := preload("res://scripts/mod/mod_content_identity.gd")
##     var base_hash := Identity.aggregate("base", base_fps)
##     var ext_hash := Identity.aggregate("ext", ext_fps)
##     var verdict := Identity.check_compat(record, base_hash, ext_fps, current_mods)
extends RefCounted

## 身份块格式版本。mod_meta 是**追加**字段：老记录没有它，判定时跳过对应用检查，
## 因此不需要升版本——升版本会让 Python 参考实现与 tools/identity_vectors.json 全部失效。
const IDENTITY_VERSION := 1

## 展示型：不进任何哈希，随时可加。
const L0_KINDS := ["ui", "loc", "localization", "icon", "font", "texture", "string"]
## 追加型：只进 ext_hash，可中途加。
const L1_KINDS := ["goods", "good", "building", "buildings", "tech", "technology",
	"event", "events", "ideology", "modifier", "recipe", "profession",
	"need", "terrain", "resource"]
## 状态型：随基础包，不可中途加。
const L2_KINDS := ["state", "native", "module", "save"]


## 返回 {"level": "L0"|"L1"|"L2", "known": bool}。
## 未知类型按 L2 处理——保守，宁可拒绝也不静默放行。
static func classify_kind(kind: String) -> Dictionary:
	var k := kind.strip_edges().to_lower()
	if L0_KINDS.has(k):
		return {"level": "L0", "known": true}
	if L1_KINDS.has(k):
		return {"level": "L1", "known": true}
	if L2_KINDS.has(k):
		return {"level": "L2", "known": true}
	return {"level": "L2", "known": false}


## 带域前缀的确定性聚合哈希；与插入顺序无关。
## 布局：domain \n (id | fp \n)*，与 Python 侧逐字节一致。
static func aggregate(domain: String, fps: Dictionary) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(domain.to_utf8_buffer())
	ctx.update("\n".to_utf8_buffer())
	var keys: Array = fps.keys()
	keys.sort()
	for key in keys:
		ctx.update(str(key).to_utf8_buffer())
		ctx.update("|".to_utf8_buffer())
		ctx.update(str(fps[key]).to_utf8_buffer())
		ctx.update("\n".to_utf8_buffer())
	return ctx.finish().hex_encode()


## 构造写进存档的身份块。mods 形如 {"pack.id": "none|additive|state"}；
## meta 形如 {"pack.id": {"version": "0.1.0", "content_version": 1}}。
##
## meta 只在带原生状态的包上真正参与判定：state 包的内容版本一变，
## 它写进存档的那段状态就可能换了结构，旧档不能硬读。
static func make_record(base_hash: String, ext_fps: Dictionary, mods: Dictionary,
		build_id: String, meta: Dictionary = {}) -> Dictionary:
	var entries: Array = []
	var keys: Array = ext_fps.keys()
	keys.sort()
	for key in keys:
		entries.append("%s|%s" % [str(key), str(ext_fps[key])])

	var mod_block := {}
	var mod_ids: Array = mods.keys()
	mod_ids.sort()
	for key in mod_ids:
		mod_block[str(key)] = str(mods[key])

	var meta_block := {}
	var meta_ids: Array = meta.keys()
	meta_ids.sort()
	for key in meta_ids:
		var item = meta[key]
		if not (item is Dictionary):
			continue
		meta_block[str(key)] = {
			"version": str(item.get("version", "")),
			"content_version": int(item.get("content_version", 0)),
		}

	return {
		"identity_version": IDENTITY_VERSION,
		"build_id": build_id,
		"base_hash": base_hash,
		"ext_hash": aggregate("ext", ext_fps),
		"ext_entries": entries,
		"mods": mod_block,
		"mod_meta": meta_block,
	}


## 解析 ext_entries（["id|fp", ...]）为 {id: fp}。
static func parse_entries(raw) -> Dictionary:
	var out := {}
	if raw is not Array:
		return out
	for item in raw:
		var text := str(item)
		var cut := text.find("|")
		if cut < 0:
			continue
		out[text.substr(0, cut)] = text.substr(cut + 1)
	return out


## 判定这份存档能不能在当前内容下读。
## 顺序刻意固定：基础内容 → 追加内容 → 包集合 → 包的内容版本，先报最根本的问题。
## meta 是当前装上那些包的 {"version", "content_version"}，只对 state 包参与判定。
## 返回 {"action": "load"|"rebuild"|"reject", "code": String, "messages": Array}
static func check_compat(record: Dictionary, base_hash: String, ext_fps: Dictionary,
		current_mods: Dictionary, meta: Dictionary = {}) -> Dictionary:
	if int(record.get("identity_version", -1)) != IDENTITY_VERSION:
		return _verdict("reject", "REJECT_RECORD_VERSION", [
			"存档身份版本 %s 不受支持（当前 %d）" % [
				str(record.get("identity_version", "缺失")), IDENTITY_VERSION]])

	var recorded_base := str(record.get("base_hash", ""))
	if recorded_base != base_hash:
		return _verdict("reject", "REJECT_BASE_CHANGED", [
			"基础内容已变化：存档 %s… 当前 %s…" % [
				recorded_base.substr(0, 12), base_hash.substr(0, 12)],
			"已修改或删除既有条目（含 patch），模拟结果无法保证一致"])

	var saved := parse_entries(record.get("ext_entries", []))
	var removed: Array = []
	for cid in saved:
		if not ext_fps.has(cid):
			removed.append(cid)
	if not removed.is_empty():
		removed.sort()
		return _verdict("reject", "REJECT_EXT_REMOVED", [
			"%d 条追加内容在当前内容里找不到：%s" % [removed.size(), _sample(removed)],
			"存档里已有它们参与模拟，移除会让存量数据失去定义"])

	var modified: Array = []
	for cid in saved:
		if ext_fps.has(cid) and str(ext_fps[cid]) != str(saved[cid]):
			modified.append(cid)
	if not modified.is_empty():
		modified.sort()
		return _verdict("reject", "REJECT_EXT_MODIFIED", [
			"%d 条追加内容被改写：%s" % [modified.size(), _sample(modified)],
			"追加条目一经写入存档就不可改；要改请新开一个 id"])

	var recorded_mods := _normalize_mods(record)
	var missing_state: Array = []
	for pid in recorded_mods:
		if str(recorded_mods[pid]) == "state" and not current_mods.has(pid):
			missing_state.append(pid)
	if not missing_state.is_empty():
		missing_state.sort()
		return _verdict("reject", "REJECT_MOD_STATEFUL_MISSING", [
			"缺少带原生状态的包：%s" % "、".join(PackedStringArray(missing_state)),
			"这类包的存档段没有替代品，移除后无法解释已有数据"])

	# state 包的内容版本变了，等于它写进存档的那段状态可能换了结构。
	# 这里不猜"能不能兼容"：补 bug 不该动 content_version，动了就是要迁档。
	var recorded_meta = record.get("mod_meta", {})
	var changed_meta: Array = []
	if recorded_meta is Dictionary:
		for pid in recorded_mods:
			if str(recorded_mods[pid]) != "state":
				continue
			var before = recorded_meta.get(pid, null)
			var now = meta.get(pid, null)
			if not (before is Dictionary) or not (now is Dictionary):
				continue
			if int(before.get("content_version", 0)) != int(now.get("content_version", 0)):
				changed_meta.append("%s（%s → %s）" % [pid,
					str(before.get("content_version", "?")),
					str(now.get("content_version", "?"))])
	if not changed_meta.is_empty():
		changed_meta.sort()
		return _verdict("reject", "REJECT_MOD_CONTENT_CHANGED", [
			"%d 个带原生状态的包内容版本变了：%s" % [
				changed_meta.size(), _sample(changed_meta)],
			"状态结构可能已变，旧档不能硬读；请提供迁移或新开档"])

	var messages: Array = []
	if aggregate("ext", ext_fps) != str(record.get("ext_hash", "")):
		messages.append("追加内容有新增，派生缓存需要重建")
		return _verdict("rebuild", "REBUILD_EXT", messages)

	var added := 0
	var gone := 0
	for pid in current_mods:
		if not recorded_mods.has(pid):
			added += 1
	for pid in recorded_mods:
		if not current_mods.has(pid):
			gone += 1
	if added > 0 or gone > 0:
		messages.append("包集合变化（+%d / -%d），但模拟内容未变" % [added, gone])

	return _verdict("load", "OK", messages)


## 冲突检测。base_ids 形如 {"goods.wheat": true}；
## packs 形如 [{"id": "acme.more", "ids": ["acme.more.coffee"]}]。
static func collect_conflicts(base_ids: Dictionary, packs: Array) -> Array:
	var issues: Array = []
	var owner := {}
	for pack in packs:
		var pack_id := str(pack.get("id", ""))
		var vendor := pack_id.get_slice(".", 0)
		for raw in pack.get("ids", []):
			var cid := str(raw)
			if base_ids.has(cid):
				issues.append(_issue("E_ID_COLLIDES_BASE", pack_id,
					"%s 与基础内容冲突；改既有条目请用 patch" % cid))
				continue
			if owner.has(cid):
				issues.append(_issue("E_ID_COLLIDES_PACK", pack_id,
					"%s 已被 %s 定义" % [cid, owner[cid]]))
				continue
			owner[cid] = pack_id
			if not cid.begins_with(vendor + "."):
				issues.append(_issue("W_ID_NAMESPACE", pack_id,
					"%s: 建议以 %s. 前缀命名" % [cid, vendor], "warning"))
	return issues


static func _normalize_mods(record: Dictionary) -> Dictionary:
	var raw = record.get("mods", null)
	if raw is Dictionary:
		var out := {}
		for key in raw:
			out[str(key)] = str(raw[key])
		return out
	# 老记录只有 id 列表：按最保守的 state 处理，宁可拒绝。
	var legacy := {}
	for pid in record.get("mod_set", []):
		legacy[str(pid)] = "state"
	return legacy


static func _sample(ids: Array) -> String:
	var head: Array = []
	for i in mini(ids.size(), 5):
		head.append(str(ids[i]))
	var text := "、".join(PackedStringArray(head))
	return text + ("…" if ids.size() > 5 else "")


static func _verdict(action: String, code: String, messages: Array) -> Dictionary:
	return {"action": action, "code": code, "messages": messages}


static func _issue(code: String, where: String, message: String,
		severity: String = "error") -> Dictionary:
	return {"code": code, "where": where, "message": message, "severity": severity}
