extends Node
## 全国缺口清单端到端探针：真实新开局确认清单能从市场快照产出。
##
##   PK_SAVE_DIR=<临时目录> godot --headless --path Project/project-keynes \
##       res://tests/probes/shortage_probe.tscn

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
		print("[shortage-probe] 拒绝运行：请用 %s 指向临时目录" % SAVE_DIR_ENV)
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
		for node in get_tree().root.find_children("ShortageService", "", true, false):
			if node.is_ready():
				service = node
				break
		if service != null:
			break
		if Time.get_ticks_msec() > _deadline_ms:
			break
	if service == null:
		_fail += 1
		print("[shortage-probe] FAIL 找不到 ShortageService")
		get_tree().quit(3)
		return
	_check("缺口服务已绑定", bool(service.is_ready()))

	# 反复刷新直到经济快照就绪（清单可能为空——开局未必有缺口，属正常）。
	# day 推进按 CPU 时间预算进行，headless 下速度有波动；用墙钟超时兜底，
	# 不能只靠固定帧数，否则会因推进慢而偶发失败。
	var rows: Array = []
	for attempt in 60 * 300:
		await get_tree().process_frame
		if attempt % 30 == 0:
			FamilyUnlock.try_unlock(get_tree().root)
		if attempt % 20 == 0:
			service.refresh()
			rows = service.shortage_list()
			if int(service._day) >= 2:
				break
		if Time.get_ticks_msec() > _deadline_ms:
			break
	var status: Dictionary = service.status()
	print("[shortage-probe] status=%s rows=%d" % [JSON.stringify(status), rows.size()])
	if rows.size() > 0:
		print("[shortage-probe] top=%s" % JSON.stringify(rows[0]))
	_check("服务跑到经济就绪", int(service._day) >= 2)
	_check("零存档段", not service.has_method("export_save"))
	# 清单有序：urgency 降序。
	var sorted := true
	for i in range(1, rows.size()):
		if float(rows[i - 1]["urgency"]) < float(rows[i]["urgency"]):
			sorted = false
	_check("清单按紧急度降序", sorted)

	print("[shortage-probe] RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 5)


func _check(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_fail += 1
