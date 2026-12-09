extends Node
## 生态世界联动回归探针：
## 真实储量下降 -> 生态 stock 同步下降 + 原生再生减益；
## 储量回升 -> 退化解除 + 减益撤销；修复投入 -> 再生增益。
## 退出码 0 = 全部通过。

const EcologyScript = preload("res://scripts/ecology/ecology_service.gd")

var _fails: Array = []


class StubFacade extends Node:
	var applied: Array = []
	var removed: Array = []
	var rows: Array = []

	func is_configured() -> bool:
		return true

	func queue_apply(key, target, source, duration, stacks, day, producer, magnitude) -> int:
		applied.append({"key": String(key), "target": target, "source": source,
			"duration": int(duration), "day": int(day), "magnitude": int(magnitude)})
		return 900 + applied.size()

	func queue_remove(handle: int, domain: int, day: int, producer: int) -> int:
		removed.append({"handle": handle, "domain": domain})
		return 950 + removed.size()

	func list_for_target(_domain: int, _handle: int, _key: StringName) -> Dictionary:
		var handles := PackedInt64Array()
		var groups := PackedInt64Array()
		var types := PackedInt64Array()
		for row in rows:
			handles.append(int(row["handle"]))
			groups.append(int(row["group"]))
			types.append(int(row["type"]))
		return {"ok": true, "handles": handles, "group_handles": groups,
			"source_types": types}


class StubBonds extends Node:
	signal settled(event: Dictionary)
	var status_value: Dictionary = {}
	func status() -> Dictionary:
		return status_value


func _ready() -> void:
	call_deferred("_run")


func _expect(ok: bool, label: String) -> void:
	if not ok:
		_fails.append(label)


func _run() -> void:
	var map_script := GDScript.new()
	map_script.source_code = """extends Node
var res_timber_reserve_arr: PackedFloat32Array = PackedFloat32Array([10000.0, 10000.0])
var res_fertile_soil_reserve_arr: PackedFloat32Array = PackedFloat32Array([10000.0, 10000.0])
"""
	map_script.reload()
	var map: Node = Node.new()
	map.set_script(map_script)
	add_child(map)

	var clock_script := GDScript.new()
	clock_script.source_code = """extends Node
signal day_changed(day: int)
var day := 10
func day_index() -> int:
    return day
func season_index() -> int:
    return 3
"""
	clock_script.reload()
	var clock: Node = Node.new()
	clock.set_script(clock_script)
	add_child(clock)

	var facade := StubFacade.new()
	add_child(facade)
	var eco: Node = EcologyScript.new()
	add_child(eco)
	eco.bind(clock, null)
	eco.monitor(0)
	eco.bind_world(map, facade)

	var st0: Dictionary = eco.status()
	_expect(bool(st0.get("world_linked", false)), "未接上真实世界")
	_expect(eco.stock_of(0) == 10000, "初始 stock 应为 10000")

	# 真实储量掉到 30%：图表 stock 必须同步下降，并施加再生减益。
	map.res_timber_reserve_arr[0] = 3000.0
	map.res_fertile_soil_reserve_arr[0] = 3000.0
	var report: Dictionary = eco.run_cycle(11)
	_expect(eco.stock_of(0) <= 3100, "真实储量下降后 stock 未同步")
	_expect(eco.is_degraded(0), "30% 储量未判定退化")
	_expect(facade.applied.size() == 1, "退化未施加原生再生减益")
	if facade.applied.size() > 0:
		var cmd: Dictionary = facade.applied[0]
		_expect(String(cmd.get("key", "")) == "economy.city.resource.regen_factor.cut",
			"用错了再生减益定义")
		_expect(int((cmd.get("target", {}) as Dictionary).get("group_handle", -1)) == 0,
			"减益没有落在正确地块")
		# 冬季系数 1.2：severity≈0.7 -> magnitude≈0.72*65536≈47185
		# 用区间而非精确值，避免自然恢复 +5bp 带来的微小偏移。
		var magnitude := int(cmd.get("magnitude", 0))
		_expect(magnitude > 45000 and magnitude < 49000,
			"四时系数未进入减益幅度（实得 %d）" % magnitude)

	# 恢复储量到 70%：退化解除，减益撤销。
	facade.rows = [{"handle": 77, "group": 0, "type": 0x45434F4C}]
	map.res_timber_reserve_arr[0] = 7000.0
	map.res_fertile_soil_reserve_arr[0] = 7000.0
	eco.run_cycle(12)
	_expect(not eco.is_degraded(0), "储量 70% 后仍判定退化")
	_expect(facade.removed.size() == 1, "恢复后未撤销再生减益")

	# 修复投入：提交再生增益（不手改原生数组）。
	eco.record(0, 0, 50000)
	eco.run_cycle(13)
	_expect(facade.applied.size() == 2, "修复投入未提交再生增益")
	if facade.applied.size() > 1:
		_expect(String(facade.applied[1].get("key", "")) == "economy.city.resource.regen_factor",
			"修复用了错误的增益定义")

	if _fails.is_empty():
		print("[eco-world-probe] PASS 真实储量联动/四时幅度/减益撤销/修复增益")
		get_tree().quit(0)
	else:
		for fail in _fails:
			push_error("[eco-world-probe] FAIL " + fail)
		get_tree().quit(1)
