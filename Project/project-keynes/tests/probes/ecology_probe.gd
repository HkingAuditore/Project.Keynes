extends Node
## 生态端到端探针：真实新开局验证监控、退化/修复、存档往返。
##
##   PK_SAVE_DIR=<临时目录> godot --headless --path Project/project-keynes \
##       res://tests/probes/ecology_probe.tscn

const TIMEOUT_SEC := 240
const SAVE_DIR_ENV := "PK_SAVE_DIR"

var _deadline_ms := 0
var _fail := 0


func _ready() -> void:
	if get_tree().current_scene == self:
		get_tree().current_scene = null
	call_deferred("_run")


func _run() -> void:
	if OS.get_environment(SAVE_DIR_ENV).is_empty():
		print("[ecology-probe] 拒绝运行：请用 %s 指向临时目录" % SAVE_DIR_ENV)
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
	var begun: Dictionary = flow.begin_new_game(config)
	if not bool(begun.get("ok", false)):
		get_tree().quit(2)
		return

	var service = null
	for frame in range(60 * 240):
		await get_tree().process_frame
		for node in get_tree().root.find_children("EcologyService", "", true, false):
			if node.is_ready():
				service = node
				break
		if service != null:
			break
		if Time.get_ticks_msec() > _deadline_ms:
			break
	if service == null:
		_fail += 1
		print("[ecology-probe] FAIL 找不到 EcologyService")
		get_tree().quit(3)
		return
	_check("生态服务已绑定", bool(service.is_ready()))
	var cells: Array = service.status()["cells"]
	print("[ecology-probe] monitored=%d" % cells.size())
	_ok_or_fail("监控了地块", cells.size() > 0)

	# 造一个退化→修复周期（驱动的开采/修复量由探针直接注入）。
	var cell := int(cells[0]["cell"])
	service.record(cell, 10000000, 0)
	service.run_cycle()
	_ok_or_fail("开采后生态下降", service.stock_of(cell) < 10000)
	service.record(cell, 0, 2000000)
	service.run_cycle()
	_ok_or_fail("修复后生态回升", service.stock_of(cell) > 0)

	# 存档往返。
	var payload: Dictionary = service.export_save()
	_eq_or_fail("存档 schema", int(payload.get("schema", 0)), 1)
	_ok_or_fail("读档恢复", bool(service.import_save(payload).get("ok", false)))
	_eq_or_fail("读档后存量不变", service.stock_of(cell), int(payload["cells"][str(cell)]["stock"]))

	print("[ecology-probe] RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 5)


func _ok_or_fail(label: String, condition: bool) -> void:
	_check(label, condition)


func _eq_or_fail(label: String, got: Variant, want: Variant) -> void:
	_check("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)


func _check(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_fail += 1
