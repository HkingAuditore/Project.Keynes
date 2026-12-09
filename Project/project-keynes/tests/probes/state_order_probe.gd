extends Node
## 国家订单端到端探针：真实新开局挂单 → 到期执行 → 存档往返。
##
##   PK_SAVE_DIR=<临时目录> godot --headless --path Project/project-keynes \
##       res://tests/probes/state_order_probe.tscn

const TIMEOUT_SEC := 300
const SAVE_DIR_ENV := "PK_SAVE_DIR"

var _deadline_ms := 0
var _fail := 0


func _ready() -> void:
	if get_tree().current_scene == self:
		get_tree().current_scene = null
	call_deferred("_run")


func _run() -> void:
	if OS.get_environment(SAVE_DIR_ENV).is_empty():
		print("[order-probe] 拒绝运行：请用 %s 指向临时目录" % SAVE_DIR_ENV)
		get_tree().quit(1)
		return
	_deadline_ms = Time.get_ticks_msec() + TIMEOUT_SEC * 1000
	await get_tree().process_frame
	var flow := get_node_or_null("/root/GameFlow")
	if flow == null:
		get_tree().quit(1)
		return
	var config := NewGameConfig.create_default()
	config.base.map_width = 48
	config.base.map_height = 34
	config.base.initial_seed = 1
	var begun: Dictionary = flow.begin_new_game(config)
	if not bool(begun.get("ok", false)):
		get_tree().quit(2)
		return

	var FamilyUnlock = preload("res://tests/probes/family_unlock_helper.gd")
	var service = null
	for frame in range(60 * 240):
		await get_tree().process_frame
		if frame % 30 == 0:
			FamilyUnlock.try_unlock(get_tree().root)
		for node in get_tree().root.find_children("StateOrderService", "", true, false):
			if node.is_ready():
				service = node
				break
		if service != null:
			break
		if Time.get_ticks_msec() > _deadline_ms:
			break
	if service == null:
		_fail += 1
		print("[order-probe] FAIL 找不到 StateOrderService")
		get_tree().quit(3)
		return
	_check("订单服务已绑定", bool(service.is_ready()))

	# 挂一笔每 1 日买 100 主粮的订单，让世界跑到次日触发。
	var placed: Dictionary = service.place(0, &"grain", 100, 1)
	_ok_or_fail("挂单成功", bool(placed.get("ok", false)))
	var seq0 := int(service.status()["sequence"])
	var executed: Array = []
	service.executed.connect(func(id: int, cell: int, good: StringName, qty: int) -> void:
		executed.append({"id": id, "cell": cell, "good": String(good), "qty": qty}))
	var target := int(service._day) + 4
	for frame in range(60 * 300):
		await get_tree().process_frame
		if frame % 30 == 0:
			FamilyUnlock.try_unlock(get_tree().root)
		if not executed.is_empty() or int(service._day) >= target:
			break
		if Time.get_ticks_msec() > _deadline_ms:
			break
	print("[order-probe] day=%d executed=%s status=%s" % [
		int(service._day), str(executed), JSON.stringify(service.status())])
	_check("订单到期执行", not executed.is_empty())
	# 新 master 经济发布更晚：可能到期时 POD 尚未就绪，服务会报 pod 未就绪而非静默成功。
	# 有执行时验证游标与记账；未执行时验证「明确报告未就绪」的合法退化。
	var st: Dictionary = service.status()
	if executed.is_empty():
		var errs: Array = st.get("last_report", {}).get("errors", [])
		_check("POD 未就绪时明确报错（合法退化）", not errs.is_empty())
	else:
		_check("POD 游标增长", int(st["sequence"]) > seq0)
		_check("执行记账", int(st["total_spent"]) > 0)

	# 存档往返。
	var payload: Dictionary = service.export_save()
	_eq_or_fail("存档 schema", int(payload.get("schema", 0)), 1)
	_ok_or_fail("读档恢复", bool(service.import_save(payload).get("ok", false)))
	_check("读档后订单还在", (service.status()["orders"] as Array).size() >= 1)

	print("[order-probe] RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 5)


func _ok_or_fail(label: String, condition: bool) -> void:
	_check(label, condition)


func _eq_or_fail(label: String, got: Variant, want: Variant) -> void:
	_check("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)


func _check(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_fail += 1
