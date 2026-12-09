## 自检：用 `tools/identity_vectors.json` 的对照向量验证 `mod_content_identity.gd`。
##
## 向量由 `loader/gen_identity_vectors.py` 从 Python 参考实现导出，
## 所以这个脚本实际上是在验证「两套实现逐字节一致」。
##
## 跑法（先确认两个文件已放进项目）：
##     godot --headless --path Project/project-keynes \
##         --script res://tools/verify_content_identity.gd
##
## 自定义向量路径：
##     godot --headless --path Project/project-keynes \
##         --script res://tools/verify_content_identity.gd -- --vectors=res://tools/other.json
##
## 退出码：0 = 全通过，1 = 有失败，2 = 向量读不到或解析失败。
extends SceneTree

const IMPL = preload("res://scripts/mod/mod_content_identity.gd")

const DEFAULT_VECTORS := "res://tools/identity_vectors.json"

var _fail := 0
var _total := 0


func _initialize() -> void:
	var path := DEFAULT_VECTORS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--vectors="):
			path = arg.substr("--vectors=".length())

	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		printerr("[vectors] 读不到：%s" % path)
		quit(2)
		return
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		printerr("[vectors] 解析失败：%s" % path)
		quit(2)
		return

	_check_aggregate(parsed.get("aggregate", []))
	_check_classify(parsed.get("classify", []))
	_check_compat(parsed.get("compat", []))
	_check_conflicts()
	_check_roundtrip()

	print("\n%d / %d 通过" % [_total - _fail, _total])
	quit(1 if _fail > 0 else 0)


func _check_aggregate(cases: Array) -> void:
	for i in cases.size():
		var item: Dictionary = cases[i]
		var fps: Dictionary = item.get("fps", {})
		_ok("aggregate#%d/%s/%d条" % [i, str(item.get("domain")), fps.size()],
			IMPL.aggregate(str(item.get("domain", "")), fps),
			str(item.get("expected", "")))


func _check_classify(cases: Array) -> void:
	for i in cases.size():
		var item: Dictionary = cases[i]
		var got: Dictionary = IMPL.classify_kind(str(item.get("kind", "")))
		_ok("classify#%d/%s/level" % [i, str(item.get("kind"))],
			got.get("level"), str(item.get("level")))
		_ok("classify#%d/%s/known" % [i, str(item.get("kind"))],
			got.get("known"), bool(item.get("known", false)))


func _check_compat(cases: Array) -> void:
	for i in cases.size():
		var item: Dictionary = cases[i]
		var name := str(item.get("name", str(i)))
		var verdict: Dictionary = IMPL.check_compat(
			item.get("record", {}),
			str(item.get("base_hash", "")),
			item.get("fps", {}),
			item.get("mods", {}))
		_ok("compat/%s/action" % name, verdict.get("action"), str(item.get("action")))
		_ok("compat/%s/code" % name, verdict.get("code"), str(item.get("code")))


func _check_conflicts() -> void:
	var base_ids := {"goods.wheat": true}

	_ok("conflicts/撞基础内容",
		_codes(IMPL.collect_conflicts(base_ids,
			[{"id": "acme.one", "ids": ["goods.wheat"]}])),
		"E_ID_COLLIDES_BASE")

	_ok("conflicts/两个包撞同一 id",
		_codes(IMPL.collect_conflicts(base_ids, [
			{"id": "acme.one", "ids": ["acme.one.coffee"]},
			{"id": "acme.two", "ids": ["acme.one.coffee"]},
		])),
		"E_ID_COLLIDES_PACK")

	_ok("conflicts/缺命名空间前缀",
		_codes(IMPL.collect_conflicts(base_ids,
			[{"id": "acme.one", "ids": ["other.thing"]}])),
		"W_ID_NAMESPACE")

	_ok("conflicts/正常包无告警",
		_codes(IMPL.collect_conflicts(base_ids,
			[{"id": "acme.one", "ids": ["acme.one.coffee"]}])),
		"")


func _check_roundtrip() -> void:
	var base_hash := "a".repeat(64)
	var fps := {
		"acme.more.tea": "fedcba9876543210",
		"acme.more.coffee": "0123456789abcdef",
	}
	var record: Dictionary = IMPL.make_record(base_hash, fps, {"acme.more": "additive"}, "b1")
	_ok("roundtrip/ext_entries 已排序", str(record.get("ext_entries")),
		'["acme.more.coffee|0123456789abcdef", "acme.more.tea|fedcba9876543210"]')
	_ok("roundtrip/ext_hash", str(record.get("ext_hash")), IMPL.aggregate("ext", fps))

	var verdict: Dictionary = IMPL.check_compat(record, base_hash, fps, {"acme.more": "additive"})
	_ok("roundtrip/读自己的记录", verdict.get("action"), "load")

	var grown := fps.duplicate()
	grown["acme.more.silk"] = "1122334455667788"
	verdict = IMPL.check_compat(record, base_hash, grown,
		{"acme.more": "additive", "acme.other": "additive"})
	_ok("roundtrip/新增内容需重建", verdict.get("code"), "REBUILD_EXT")


func _codes(issues: Array) -> String:
	var parts: Array = []
	for issue in issues:
		parts.append(str(issue.get("code", "")))
	return ",".join(PackedStringArray(parts))


func _ok(label: String, got, want) -> void:
	_total += 1
	if str(got) == str(want):
		print("[ok]   %s" % label)
	else:
		_fail += 1
		printerr("[FAIL] %s  期望 %s，实际 %s" % [label, str(want), str(got)])
