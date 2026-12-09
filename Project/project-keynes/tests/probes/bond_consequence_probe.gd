extends Node
## 主权违约后果回归探针：
## 1) 新增 modifier 定义能被原生日录真实编译（stat / operation / domain 合法）
## 2) default 事件 -> queue_apply（正确的定义、目标、时长）
## 3) 债清后 -> queue_remove
## 4) facade 不可用时优雅退化
## 纯逻辑，不建世界；退出码 0 = 全部通过。

const BindingScript = preload("res://scripts/economy/bonds/bond_consequence_binding.gd")

var _fails: Array = []


class StubFacade extends Node:
	var applied: Array = []
	var removed: Array = []
	var configured := true
	var rows: Array = []

	func is_configured() -> bool:
		return configured

	func queue_apply(key, target, source, duration, stacks, day, producer, magnitude) -> int:
		applied.append({"key": String(key), "target": target, "source": source,
			"duration": int(duration), "stacks": int(stacks), "day": int(day),
			"producer": int(producer), "magnitude": int(magnitude)})
		return 1000 + applied.size()

	func queue_remove(handle: int, domain: int, day: int, producer: int) -> int:
		removed.append({"handle": handle, "domain": domain, "day": day,
			"producer": producer})
		return 2000 + removed.size()

	func list_for_target(_domain: int, _handle: int, _stat_key: StringName) -> Dictionary:
		var handles := PackedInt64Array()
		var types := PackedInt64Array()
		for row in rows:
			handles.append(int(row["handle"]))
			types.append(int(row["type"]))
		return {"handles": handles, "source_types": types}


class StubBonds extends Node:
	signal settled(event: Dictionary)
	var status_value: Dictionary = {}

	func status() -> Dictionary:
		return status_value

	func emit_kind(kind: String, day: int) -> void:
		settled.emit({"kind": kind, "day": day})


func _ready() -> void:
	call_deferred("_run")


func _expect(ok: bool, label: String) -> void:
	if not ok:
		_fails.append(label)


func _run() -> void:
	# --- 1) 真实目录编译 ---
	var catalog = load("res://data/modifiers/default_modifier_catalog.tres")
	var compiled: Dictionary = await catalog.compile_native_catalog()
	_expect(bool(compiled.get("ok", false)), "modifier 目录编译失败")
	var keys: PackedStringArray = compiled.get("definition_keys", PackedStringArray())
	var idx := keys.find("country.sovereign_default_penalty")
	_expect(idx >= 0, "缺少 country.sovereign_default_penalty 定义")
	if idx >= 0:
		var domains: PackedInt32Array = compiled.get("definition_domains", PackedInt32Array())
		var policies: PackedInt32Array = compiled.get("definition_policies", PackedInt32Array())
		var stacks: PackedInt32Array = compiled.get("definition_max_stacks", PackedInt32Array())
		var durations: PackedInt32Array = compiled.get("definition_default_duration", PackedInt32Array())
		_expect(int(domains[idx]) == 1, "违约定义不在国家域")
		_expect(int(policies[idx]) == 1, "违约定义不是 UniqueSource（幂等失效）")
		_expect(int(stacks[idx]) == 1, "违约定义 max_stacks != 1")
		_expect(int(durations[idx]) == 360, "违约定义时长不是 360 天")

	# --- 2) 违约事件施加 ---
	var facade := StubFacade.new()
	add_child(facade)
	var bonds := StubBonds.new()
	add_child(bonds)
	bonds.status_value = {"outstanding": 500000}
	var clock_script := GDScript.new()
	clock_script.source_code = """extends Node
func day_index() -> int:
    return 120
"""
	clock_script.reload()
	var clock: Node = Node.new()
	clock.set_script(clock_script)
	add_child(clock)

	var binding: Node = BindingScript.new()
	add_child(binding)
	binding.configure(facade, bonds, 7, clock)

	bonds.emit_kind("default", 120)
	_expect(facade.applied.size() == 1, "违约未入队 modifier")
	if facade.applied.size() > 0:
		var cmd: Dictionary = facade.applied[0]
		_expect(String(cmd.get("key", "")) == "country.sovereign_default_penalty",
			"modifier 定义键错误")
		_expect(int((cmd.get("target", {}) as Dictionary).get("entity_handle", 0)) == 7,
			"modifier 目标国家句柄错误")
		_expect(int(cmd.get("duration", 0)) == 360, "modifier 时长不是 360 天")
		_expect(int((cmd.get("source", {}) as Dictionary).get("type", 0)) == 0x424F4E44,
			"modifier source type 错误（无法按来源撤销）")

	var st0: Dictionary = binding.status()
	_expect(bool(st0.get("ok", false)), "binding 未就绪")

	# --- 3) 债清后撤销 ---
	facade.rows = [{"handle": 55, "type": 0x424F4E44},
		{"handle": 56, "type": 0x5245474D}]
	var st1: Dictionary = binding.status()
	_expect(bool(st1.get("active", false)), "有违约行但 status.active=false")
	_expect(int(st1.get("rows", 0)) == 1, "违约行数不是 1（应按 source 过滤）")
	_expect(int(st1.get("days_left", -1)) == 360, "剩余天数应为 360")
	bonds.status_value = {"outstanding": 0}
	bonds.emit_kind("paid", 150)
	_expect(facade.removed.size() == 1, "债清后未撤销违约行")
	if facade.removed.size() > 0:
		_expect(int(facade.removed[0]["handle"]) == 55, "撤销了非违约来源的 modifier")

	# --- 4) facade 不可用时优雅退化 ---
	facade.configured = false
	_expect(not binding.apply_penalty(), "facade 不可用时仍尝试施加")
	_expect(String(binding.status().get("reason", "")) == "modifier_runtime_unavailable",
		"退化原因未上报")

	if _fails.is_empty():
		print("[bond-consequence-probe] PASS 全部断言：定义编译/违约施加/债清撤销/退化")
		get_tree().quit(0)
	else:
		for fail in _fails:
			push_error("[bond-consequence-probe] FAIL " + fail)
		get_tree().quit(1)
